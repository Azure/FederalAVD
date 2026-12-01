BeforeAll {
    $corePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.Core.psm1'
    Import-Module $corePath -Force
}

AfterAll { Remove-Module SessionHostReplacer.Core -Force }

Describe 'SHR recovery and image batch structured observability' {
    BeforeEach {
        Clear-ShrLogContext
        $global:shrRecoveryTelemetryMessages = @()
        $script:recoveryTelemetryState = @{
            Id = ('a' * 32)
            Status = 'Running'
            BatchNumber = 2
            ExpansionBlocked = $false
            LastProgressUtc = '2026-11-25T01:00:00Z'
            ProgressTimeoutHours = 24
            ScheduleWaitStartedUtc = '2026-11-25T02:00:00Z'
            AwaitingImageBatch = $false
            LastImageChangeRequestId = ('b' * 32)
            LastImageChangeRejectedId = ('c' * 32)
            LastError = 'SECRET-ERROR'
            ImageChangeError = 'SECRET-IMAGE-ERROR'
            PendingImageChangeRequestId = 'SECRET-PENDING-ID'
            UnrecognizedState = @{ Password = 'SECRET-PASSWORD' }
        }
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Core { $true }
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Core {
            param($Message)
            $global:shrRecoveryTelemetryMessages += $Message
        }
    }
    AfterEach {
        Clear-ShrLogContext
        Remove-Variable shrRecoveryTelemetryMessages -Scope Global
    }

    It 'reports expansion-blocked Running as recovery rather than ordinary <EventName>' -TestCases @(
        @{ EventName = 'Progress' }
        @{ EventName = 'Waiting' }
        @{ EventName = 'ProgressStalled' }
        @{ EventName = 'Checkpoint' }
    ) {
        param($EventName)
        $script:recoveryTelemetryState.ExpansionBlocked = $true
        $script:recoveryTelemetryState.AwaitingImageBatch = $true
        Write-ShrEvent -Event $EventName -State $script:recoveryTelemetryState -Metrics @{
            RunningDeployments = 1; InDrain = 2; NewHostsSafeToProceed = $false
        }
        $data = ($global:shrRecoveryTelemetryMessages[-1] -split ' \| ', 2)[1] | ConvertFrom-Json
        $data.SchemaVersion | Should -Be 1
        $data.Event | Should -Be $EventName
        $data.Status | Should -Be 'Running'
        $data.Phase | Should -Be 'ExpansionBlockedRecovery'
        $data.Reason | Should -Be 'New expansion is blocked after the no-progress threshold; checkpointed recovery continues.'
        $data.ExpansionBlocked | Should -BeTrue
        $data.AwaitingImageBatch | Should -BeTrue
    }

    It 'identifies fresh image-batch authority waits for <EventName>' -TestCases @(
        @{ EventName = 'Progress' }
        @{ EventName = 'Waiting' }
        @{ EventName = 'ImageTargetChanged' }
    ) {
        param($EventName)
        $script:recoveryTelemetryState.AwaitingImageBatch = $true
        Write-ShrEvent -Event $EventName -State $script:recoveryTelemetryState -Metrics @{ InDrain = 2 }
        $data = ($global:shrRecoveryTelemetryMessages[-1] -split ' \| ', 2)[1] | ConvertFrom-Json
        $data.Phase | Should -Be 'WaitingForImageBatchAuthorization'
        $data.Reason | Should -Be 'The approved image target requires fresh scheduled initiation authority before its next batch can start.'
        $data.Status | Should -Be 'Running'
        $data.ExpansionBlocked | Should -BeFalse
        $data.AwaitingImageBatch | Should -BeTrue
    }

    It 'retains terminal status precedence for <Status>' -TestCases @(
        @{ Status = 'Completed' }
        @{ Status = 'NeedsAttention' }
        @{ Status = 'Superseded' }
    ) {
        param($Status)
        $script:recoveryTelemetryState.Status = $Status
        $script:recoveryTelemetryState.ExpansionBlocked = $true
        $script:recoveryTelemetryState.AwaitingImageBatch = $true
        Write-ShrEvent -Event Progress -State $script:recoveryTelemetryState
        $data = ($global:shrRecoveryTelemetryMessages[-1] -split ' \| ', 2)[1] | ConvertFrom-Json
        $data.Phase | Should -Be $Status
    }

    It 'emits only explicitly allowlisted scalar recovery fields without IDs in Reason' {
        $script:recoveryTelemetryState.ExpansionBlocked = $true
        Write-ShrEvent -Event Progress -State $script:recoveryTelemetryState
        $text = $global:shrRecoveryTelemetryMessages[-1]
        $data = ($text -split ' \| ', 2)[1] | ConvertFrom-Json
        $text | Should -Match '"LastProgressUtc":"2026-11-25T01:00:00Z"'
        $data.ProgressTimeoutHours | Should -Be 24
        $text | Should -Match '"ScheduleWaitStartedUtc":"2026-11-25T02:00:00Z"'
        $data.LastImageChangeRequestId | Should -Be ('b' * 32)
        $data.LastImageChangeRejectedId | Should -Be ('c' * 32)
        $data.Reason | Should -Not -Match '[abc]{32}|SECRET'
        $text | Should -Not -Match 'SECRET|LastError|ImageChangeError|PendingImageChangeRequestId|UnrecognizedState|Password'
        $data.ExpansionBlocked | Should -BeOfType [bool]
        $data.ProgressTimeoutHours | Should -BeOfType [long]
        $data.AwaitingImageBatch | Should -BeOfType [bool]
    }

    It 'leaves ordinary Running phase selection intact without recovery flags' {
        Write-ShrEvent -Event Progress -State $script:recoveryTelemetryState -Metrics @{ InDrain = 2 }
        $data = ($global:shrRecoveryTelemetryMessages[-1] -split ' \| ', 2)[1] | ConvertFrom-Json
        $data.Phase | Should -Be 'Draining'
        $data.ExpansionBlocked | Should -BeFalse
        $data.AwaitingImageBatch | Should -BeFalse
    }
}

Describe 'SHR typed transient failure evidence' {
    It 'classifies HTTP <Status> as transient=<Expected> without losing status evidence' -TestCases @(
        @{ Status = 408; Expected = $true }
        @{ Status = 429; Expected = $true }
        @{ Status = 500; Expected = $true }
        @{ Status = 502; Expected = $true }
        @{ Status = 503; Expected = $true }
        @{ Status = 504; Expected = $true }
        @{ Status = 400; Expected = $false }
        @{ Status = 401; Expected = $false }
        @{ Status = 403; Expected = $false }
        @{ Status = 404; Expected = $false }
        @{ Status = 409; Expected = $false }
        @{ Status = 501; Expected = $false }
    ) {
        param($Status, $Expected)
        $exception = [Exception]::new('HTTP failure; no status in message.')
        $exception | Add-Member Response ([pscustomobject]@{ StatusCode = [Net.HttpStatusCode]$Status })
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'http', 'NotSpecified', $null)
        Get-ShrHttpStatusCode -ErrorRecord $record | Should -Be $Status
        Test-ShrTransientFailure -ErrorRecord $record | Should -Be $Expected
        [int]$record.Exception.Response.StatusCode | Should -Be $Status
    }

    It 'accepts typed <Kind> failures including relevant inner exceptions' -TestCases @(
        @{ Kind = 'Http' }
        @{ Kind = 'Timeout' }
        @{ Kind = 'Canceled' }
        @{ Kind = 'WebTimeout' }
        @{ Kind = 'WebConnect' }
        @{ Kind = 'Inner' }
        @{ Kind = 'Aggregate' }
    ) {
        param($Kind)
        $exception = switch ($Kind) {
            Http { [Net.Http.HttpRequestException]::new('transport') }
            Timeout { [TimeoutException]::new('transport') }
            Canceled { [Threading.Tasks.TaskCanceledException]::new('transport') }
            WebTimeout { [Net.WebException]::new('transport', [Net.WebExceptionStatus]::Timeout) }
            WebConnect { [Net.WebException]::new('transport', [Net.WebExceptionStatus]::ConnectFailure) }
            Inner { [Exception]::new('wrapper', [Net.Http.HttpRequestException]::new('transport')) }
            Aggregate { [AggregateException]::new('wrapper', [TimeoutException]::new('transport')) }
        }
        Test-ShrTransientFailure $exception | Should -BeTrue
        Get-ShrHttpStatusCode $exception | Should -BeNullOrEmpty
    }

    It 'rejects arbitrary strings and nontransport exception <Kind>' -TestCases @(
        @{ Kind = 'String' }
        @{ Kind = 'Exception' }
        @{ Kind = 'IO' }
        @{ Kind = 'Argument' }
        @{ Kind = 'Canceled' }
        @{ Kind = 'WebTrust' }
        @{ Kind = 'WebProtocol' }
    ) {
        param($Kind)
        $failure = switch ($Kind) {
            String { 'HTTP 503 timeout connection reset' }
            Exception { [Exception]::new('HTTP 503 timeout connection reset') }
            IO { [IO.IOException]::new('HTTP 503 timeout connection reset') }
            Argument { [ArgumentException]::new('timeout') }
            Canceled { [OperationCanceledException]::new('canceled by caller') }
            WebTrust { [Net.WebException]::new('certificate', [Net.WebExceptionStatus]::TrustFailure) }
            WebProtocol { [Net.WebException]::new('HTTP 503', [Net.WebExceptionStatus]::ProtocolError) }
        }
        Test-ShrTransientFailure $failure | Should -BeFalse
        Get-ShrHttpStatusCode $failure | Should -BeNullOrEmpty
    }

    It 'gives permanent HTTP status precedence over transport wrappers' {
        $inner = [Net.Http.HttpRequestException]::new('permanent', $null, [Net.HttpStatusCode]::Forbidden)
        $exception = [TimeoutException]::new('wrapper', $inner)
        Get-ShrHttpStatusCode -Exception $exception | Should -Be 403
        Test-ShrTransientFailure -Exception $exception | Should -BeFalse
    }

    It 'does not let a transient aggregate sibling conceal permanent HTTP evidence' {
        $exception = [AggregateException]::new([Exception[]]@(
            [TimeoutException]::new('transient'),
            [Net.Http.HttpRequestException]::new('permanent', $null, [Net.HttpStatusCode]::BadRequest)
        ))
        Test-ShrTransientFailure $exception | Should -BeFalse
    }

    It 'honors storage status evidence in exception Data for HTTP <Status>' -TestCases @(
        @{ Status = 429; Expected = $true }
        @{ Status = 503; Expected = $true }
        @{ Status = 403; Expected = $false }
        @{ Status = 409; Expected = $false }
    ) {
        param($Status, $Expected)
        $exception = [InvalidOperationException]::new('storage operation failed')
        $exception.Data['StatusCode'] = $Status
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'storage', 'NotSpecified', $null)
        Get-ShrHttpStatusCode -ErrorRecord $record | Should -Be $Status
        Test-ShrTransientFailure -ErrorRecord $record | Should -Be $Expected
    }

    It 'never classifies marked ownership conflicts as transient even with inner transport errors' {
        $exception = [InvalidOperationException]::new('ownership lost', [TimeoutException]::new('transport'))
        $exception.Data['ShrOwnershipConflict'] = $true
        $exception.Data['StatusCode'] = 503
        Test-ShrTransientFailure -ErrorRecord $exception | Should -BeFalse
        $wrapper = [TimeoutException]::new('outer transport', $exception)
        Test-ShrTransientFailure -ErrorRecord $wrapper | Should -BeFalse
        Get-ShrHttpStatusCode -ErrorRecord $exception | Should -Be 503
    }
}

Describe 'SHR bounded requests through normal ARM and Graph helpers' {
    BeforeAll {
        InModuleScope SessionHostReplacer.Core {
            function script:Assert-ShrWorkerLease {}
        }
    }
    BeforeEach {
        $global:shrTransientRequest = @{
            Calls = @()
            Sleeps = @()
            Logs = @()
            Failure = [Net.Http.HttpRequestException]::new('original transport failure')
            Failures = 1
            LeaseChecks = 0
            LoseOnCheck = 0
            NextPage = $false
            InvalidCollection = $false
        }
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Core { 'test-pool' }
        Mock Get-AccessToken -ModuleName SessionHostReplacer.Core { 'dod-token' }
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Core {
            param($Message, $Level)
            $global:shrTransientRequest.Logs += @{ Message = $Message; Level = $Level }
        }
        Mock Start-Sleep -ModuleName SessionHostReplacer.Core {
            param($Seconds)
            $global:shrTransientRequest.Sleeps += $Seconds
        }
        Mock Assert-ShrWorkerLease -ModuleName SessionHostReplacer.Core {
            $global:shrTransientRequest.LeaseChecks++
            if ($global:shrTransientRequest.LoseOnCheck -eq $global:shrTransientRequest.LeaseChecks) {
                throw [InvalidOperationException]::new('ownership or invocation budget lost')
            }
        }
        Mock Invoke-RestMethod -ModuleName SessionHostReplacer.Core {
            param($Uri, $Method, $TimeoutSec, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds)
            $state = $global:shrTransientRequest
            $timeout = if ($null -ne $ConnectionTimeoutSeconds) { $ConnectionTimeoutSeconds } else { $TimeoutSec }
            $state.Calls += @{ Uri = $Uri; Method = $Method; Timeout = $timeout; OperationTimeout = $OperationTimeoutSeconds }
            if ($state.Calls.Count -le $state.Failures) { throw $state.Failure }
            if ($state.InvalidCollection) { return @{ unexpected = 'not a collection' } }
            if ($state.NextPage -and $Uri -notlike '*page=2*') {
                return [pscustomobject]@{ value = @('first'); nextLink = 'https://management.example.test/items?page=2' }
            }
            return [pscustomobject]@{ value = @('success') }
        }
    }
    AfterEach { Remove-Variable shrTransientRequest -Scope Global }
    AfterAll {
        InModuleScope SessionHostReplacer.Core {
            Remove-Item Function:\Assert-ShrWorkerLease
        }
    }

    It 'retries GET once and succeeds through <Helper>' -TestCases @(
        @{ Helper = 'ARM' }
        @{ Helper = 'ARMWrapper' }
        @{ Helper = 'Graph' }
        @{ Helper = 'GraphWrapper' }
    ) {
        param($Helper)
        $result = switch ($Helper) {
            ARM { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' }
            ARMWrapper { Invoke-AzureRestMethodWithRetry -ARMToken test-token -Method Get -Uri 'https://management.example.test/items' }
            Graph { Invoke-GraphRestMethod -GraphToken test-token -Method Get -Uri 'https://graph.microsoft.com/v1.0/devices' }
            GraphWrapper { Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.com' -GraphToken test-token -Method Get -Uri '/v1.0/devices' -ClientId test-client }
        }
        $global:shrTransientRequest.Calls.Count | Should -Be 2
        $global:shrTransientRequest.Sleeps | Should -HaveCount 1
        $global:shrTransientRequest.Sleeps[0] | Should -Be 1
        $global:shrTransientRequest.Calls[0].Timeout | Should -BeGreaterThan 0
        $global:shrTransientRequest.Calls[0].Timeout | Should -BeLessOrEqual 10
        if ((Get-Command Invoke-RestMethod).Parameters.ContainsKey('OperationTimeoutSeconds')) {
            $global:shrTransientRequest.Calls[0].OperationTimeout | Should -Be $global:shrTransientRequest.Calls[0].Timeout
        }
        $result | Should -Not -BeNullOrEmpty
    }

    It 'never replays transient <Method> through <Helper>' -TestCases @(
        foreach ($helper in @('ARM', 'ARMWrapper', 'Graph', 'GraphWrapper')) {
            foreach ($method in @('Post', 'Put', 'Patch', 'Delete')) {
                @{ Helper = $helper; Method = $method }
            }
        }
    ) {
        param($Helper, $Method)
        $failure = $null
        try {
            switch ($Helper) {
                ARM { Invoke-AzureRestMethod -ARMToken test-token -Method $Method -Uri 'https://management.example.test/items' }
                ARMWrapper { Invoke-AzureRestMethodWithRetry -ARMToken test-token -Method $Method -Uri 'https://management.example.test/items' }
                Graph { Invoke-GraphRestMethod -GraphToken test-token -Method $Method -Uri 'https://graph.microsoft.com/v1.0/devices' }
                GraphWrapper { Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.com' -GraphToken test-token -Method $Method -Uri '/v1.0/devices' -ClientId test-client }
            }
        } catch { $failure = $_ }
        [object]::ReferenceEquals($failure.Exception, $global:shrTransientRequest.Failure) | Should -BeTrue
        $global:shrTransientRequest.Calls.Count | Should -Be 1
        $global:shrTransientRequest.Sleeps | Should -HaveCount 0
    }

    It 'caps total GET attempts without nesting the legacy wrapper retry loop' {
        $global:shrTransientRequest.Failures = 100
        {
            Invoke-AzureRestMethodWithRetry -ARMToken test-token -Method Get -Uri 'https://management.example.test/items' -MaxRetries 100
        } | Should -Throw '*original transport failure*'
        $global:shrTransientRequest.Calls.Count | Should -Be 3
        $global:shrTransientRequest.Sleeps | Should -HaveCount 2
        @($global:shrTransientRequest.Logs | Where-Object { $_.Level -eq 'Error' -and $_.Message -like '*retries exhausted*' }).Count | Should -Be 1
    }

    It 'honors an explicit single-attempt GET budget' {
        {
            Invoke-AzureRestMethodWithRetry -ARMToken test-token -Method Get -Uri 'https://management.example.test/items' -MaxRetries 1
        } | Should -Throw '*original transport failure*'
        $global:shrTransientRequest.Calls.Count | Should -Be 1
        $global:shrTransientRequest.Sleeps | Should -HaveCount 0
    }

    It 'honors bounded Retry-After <Seconds> without retrying before the server allows' -TestCases @(
        @{ Seconds = 3; Attempts = 2; Sleeps = 1 }
        @{ Seconds = 10; Attempts = 2; Sleeps = 1 }
        @{ Seconds = 15; Attempts = 2; Sleeps = 1 }
        @{ Seconds = 16; Attempts = 1; Sleeps = 0 }
        @{ Seconds = 60; Attempts = 1; Sleeps = 0 }
    ) {
        param($Seconds, $Attempts, $Sleeps)
        $exception = [Exception]::new('throttled')
        $exception | Add-Member Response ([pscustomobject]@{
            StatusCode = 429; Headers = @{ 'Retry-After' = [string]$Seconds }
        })
        $global:shrTransientRequest.Failure = $exception
        try { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' | Out-Null }
        catch { [object]::ReferenceEquals($_.Exception, $exception) | Should -BeTrue }
        $global:shrTransientRequest.Calls.Count | Should -Be $Attempts
        $global:shrTransientRequest.Sleeps | Should -HaveCount $Sleeps
        if ($Sleeps) { $global:shrTransientRequest.Sleeps[0] | Should -Be $Seconds }
    }

    It 'allows a third GET attempt after two slow failures exhaust the former 15-second budget' {
        Mock Invoke-RestMethod -ModuleName SessionHostReplacer.Core {
            $state = $global:shrTransientRequest
            $state.Calls += @{ Uri = 'https://management.example.test/items' }
            if ($state.Calls.Count -le 2) {
                [Threading.Thread]::Sleep(7500)
                throw $state.Failure
            }
            return [pscustomobject]@{ value = @('success') }
        }
        $elapsed = [Diagnostics.Stopwatch]::StartNew()
        $result = Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items'
        $result | Should -Be 'success'
        $elapsed.Elapsed.TotalSeconds | Should -BeGreaterOrEqual 15
        $global:shrTransientRequest.Calls.Count | Should -Be 3
        $global:shrTransientRequest.Sleeps | Should -HaveCount 2
    }

    It 'logs safe endpoint/status/request ID evidence from <HeaderKind> headers without request secrets' -TestCases @(
        @{ HeaderKind = 'Dictionary' }
        @{ HeaderKind = 'Typed' }
        @{ HeaderKind = 'InnerException' }
    ) {
        param($HeaderKind)
        $response = $null
        try {
            $exception = [Exception]::new('SECRET-RESPONSE-BODY')
            if ($HeaderKind -eq 'Typed') {
                $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::ServiceUnavailable)
                [void]$response.Headers.TryAddWithoutValidation('request-id', 'request-123')
            } else {
                $response = [pscustomobject]@{
                    StatusCode = 503; Headers = @{ 'x-ms-request-id' = 'request-123' }
                }
            }
            $exception | Add-Member Response $response
            if ($HeaderKind -eq 'InnerException') {
                $exception = [Exception]::new('SECRET-WRAPPER', $exception)
            }
            $global:shrTransientRequest.Failure = $exception
            $global:shrTransientRequest.Failures = 100
            {
                Invoke-AzureRestMethod -ARMToken SECRET-TOKEN `
                    -Uri 'https://user:SECRET-PASSWORD@management.example.test/items?sig=SECRET-QUERY' `
                    -AdditionalHeaders @{ 'X-Test-Header' = 'SECRET-HEADER' }
            } | Should -Throw
            $messages = $global:shrTransientRequest.Logs.Message -join "`n"
            $messages | Should -Match 'Endpoint=https://management.example.test/items; HTTP=503;'
            $messages | Should -Match 'RequestId=request-123'
            $messages | Should -Match 'attempt limit reached'
            $messages | Should -Not -Match 'SECRET|sig=|user:'
        } finally {
            if ($response -is [IDisposable]) { $response.Dispose() }
        }
    }

    It 'distinguishes a server delay deferral from attempt exhaustion and missing HTTP evidence' {
        $global:shrTransientRequest.Failure = [Net.Http.HttpRequestException]::new('transport')
        { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' -MaxRetries 1 } |
            Should -Throw '*transport*'
        $global:shrTransientRequest.Logs[-1].Message | Should -Match 'HTTP=unavailable \(transport failure\)'
        $global:shrTransientRequest.Logs = @()
        $exception = [Exception]::new('throttled')
        $exception | Add-Member Response ([pscustomobject]@{ StatusCode = 429; Headers = @{ 'Retry-After' = '60' } })
        $global:shrTransientRequest.Failure = $exception
        $global:shrTransientRequest.Failures = 100
        { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' } | Should -Throw '*throttled*'
        $global:shrTransientRequest.Logs[-1].Message | Should -Match 'Retry-After exceeds the 15-second delay limit'
        $global:shrTransientRequest.Logs[-1].Message | Should -Match 'HTTP=429'
    }

    It 'honors typed HTTP response Retry-After dates beyond the local budget by deferring' {
        $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::ServiceUnavailable)
        try {
            $response.Headers.RetryAfter = [Net.Http.Headers.RetryConditionHeaderValue]::new([DateTimeOffset]::UtcNow.AddMinutes(1))
            $exception = [Exception]::new('unavailable')
            $exception | Add-Member Response $response
            $global:shrTransientRequest.Failure = $exception
            { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' } | Should -Throw '*unavailable*'
            $global:shrTransientRequest.Calls.Count | Should -Be 1
            $global:shrTransientRequest.Sleeps | Should -HaveCount 0
        } finally { $response.Dispose() }
    }

    It 'does not retry after ownership or invocation budget checks fail at check <Check>' -TestCases @(
        @{ Check = 1; Sleeps = 0 }
        @{ Check = 2; Sleeps = 1 }
    ) {
        param($Check, $Sleeps)
        $global:shrTransientRequest.LoseOnCheck = $Check
        { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' } | Should -Throw '*ownership or invocation budget lost*'
        $global:shrTransientRequest.Calls.Count | Should -Be 1
        $global:shrTransientRequest.Sleeps | Should -HaveCount $Sleeps
    }

    It 'never retries permanent HTTP failures' {
        $exception = [Net.Http.HttpRequestException]::new('forbidden', $null, [Net.HttpStatusCode]::Forbidden)
        $global:shrTransientRequest.Failure = $exception
        { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' } | Should -Throw '*forbidden*'
        $global:shrTransientRequest.Calls.Count | Should -Be 1
    }

    It 'retains GCCH-to-DoD authentication fallback through <Helper>' -TestCases @(
        @{ Helper = 'Graph' }
        @{ Helper = 'GraphWrapper' }
    ) {
        param($Helper)
        $global:shrTransientRequest.Failure = [Net.Http.HttpRequestException]::new('forbidden', $null, [Net.HttpStatusCode]::Forbidden)
        if ($Helper -eq 'Graph') {
            Invoke-GraphRestMethod -GraphToken test-token -Method Delete -Uri 'https://graph.microsoft.us/v1.0/devices/old-id' | Out-Null
        } else {
            Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.us' -GraphToken test-token -Method Delete -Uri '/v1.0/devices/old-id' -ClientId test-client | Out-Null
        }
        $global:shrTransientRequest.Calls.Count | Should -Be 2
        $global:shrTransientRequest.Calls[1].Uri | Should -Be 'https://dod-graph.microsoft.us/v1.0/devices/old-id'
        $global:shrTransientRequest.Sleeps | Should -HaveCount 0
        $global:shrTransientRequest.LeaseChecks | Should -Be 2
        Should -Invoke Get-AccessToken -ModuleName SessionHostReplacer.Core -Times 1 -Exactly
    }

    It 'does not retry or hide malformed collection envelopes' {
        $global:shrTransientRequest.Failures = 0
        $global:shrTransientRequest.InvalidCollection = $true
        { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' -RequireCollection } | Should -Throw '*Invalid collection response*'
        $global:shrTransientRequest.Calls.Count | Should -Be 1
    }

    It 'retries a failing page without replaying successful collection pages' {
        $global:shrTransientRequest.Failures = 0
        $global:shrTransientRequest.NextPage = $true
        Mock Invoke-RestMethod -ModuleName SessionHostReplacer.Core {
            param($Uri)
            $state = $global:shrTransientRequest
            $state.Calls += @{ Uri = $Uri }
            if ($state.Calls.Count -eq 1) {
                return [pscustomobject]@{ value = @('first'); nextLink = 'https://management.example.test/items?page=2' }
            }
            if ($state.Calls.Count -eq 2) { throw $state.Failure }
            return [pscustomobject]@{ value = @('second') }
        }
        $result = @(Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' -RequireCollection)
        $result | Should -HaveCount 2
        $result[0] | Should -Be 'first'
        $result[1] | Should -Be 'second'
        $global:shrTransientRequest.Calls.Count | Should -Be 3
        $global:shrTransientRequest.Calls[1].Uri | Should -Be $global:shrTransientRequest.Calls[2].Uri
    }
}

Describe 'SHR managed identity token request resilience' {
    BeforeAll {
        $savedIdentityEndpoint = $env:IDENTITY_ENDPOINT
        $savedIdentityHeader = $env:IDENTITY_HEADER
        $env:IDENTITY_ENDPOINT = 'http://127.0.0.1:12345/msi/token'
        $env:IDENTITY_HEADER = 'SECRET-IDENTITY-HEADER'
        InModuleScope SessionHostReplacer.Core {
            function script:Assert-ShrWorkerLease { param([switch] $BudgetOnly) }
        }
    }
    BeforeEach {
        $global:shrTokenRequest = @{
            Calls = @(); Guards = @(); Logs = @(); Sleeps = @()
            Failures = 1; ExpireOnGuard = 0; Token = 'test-access-token'
            Failure = [Net.Http.HttpRequestException]::new('temporary identity failure')
        }
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Core { 'test-client' }
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Core {
            param($Message, $Level)
            $global:shrTokenRequest.Logs += @{ Message = $Message; Level = $Level }
        }
        Mock Assert-ShrWorkerLease -ModuleName SessionHostReplacer.Core {
            param([switch] $BudgetOnly)
            $state = $global:shrTokenRequest
            $state.Guards += $BudgetOnly.IsPresent
            if (-not $BudgetOnly) { throw 'Unexpected recursive Table ownership read during token acquisition' }
            if ($state.ExpireOnGuard -eq $state.Guards.Count) {
                throw [TimeoutException]::new('SHR invocation budget reached')
            }
        }
        Mock Start-Sleep -ModuleName SessionHostReplacer.Core {
            param($Seconds)
            $global:shrTokenRequest.Sleeps += $Seconds
        }
        Mock Invoke-RestMethod -ModuleName SessionHostReplacer.Core {
            param($Uri, $Headers, $TimeoutSec, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds, $DisableKeepAlive)
            $state = $global:shrTokenRequest
            $timeout = if ($null -ne $ConnectionTimeoutSeconds) { $ConnectionTimeoutSeconds } else { $TimeoutSec }
            $state.Calls += @{
                Uri = $Uri; Headers = $Headers; Timeout = $timeout
                OperationTimeout = $OperationTimeoutSeconds; DisableKeepAlive = $DisableKeepAlive
            }
            if ($state.Calls.Count -le $state.Failures) { throw $state.Failure }
            return @{ access_token = $state.Token }
        }
    }
    AfterEach { Remove-Variable shrTokenRequest -Scope Global }
    AfterAll {
        $env:IDENTITY_ENDPOINT = $savedIdentityEndpoint
        $env:IDENTITY_HEADER = $savedIdentityHeader
        InModuleScope SessionHostReplacer.Core { Remove-Item Function:\Assert-ShrWorkerLease }
    }

    It 'retries token reads for <Audience> with <Identity> identity and bounded transport timeouts' -TestCases @(
        @{ Audience = 'https://management.azure.com'; Identity = 'system'; Resource = 'https://management.azure.com/' }
        @{ Audience = 'https://graph.microsoft.us/'; Identity = 'user'; Resource = 'https://graph.microsoft.us' }
        @{ Audience = 'https://storage.table.core.windows.net/'; Identity = 'configured'; Resource = 'https://storage.table.core.windows.net' }
    ) {
        param($Audience, $Identity, $Resource)
        $token = switch ($Identity) {
            system { Get-AccessToken -ResourceUri $Audience -ClientId '' }
            user { Get-AccessToken -ResourceUri $Audience -ClientId test-client }
            configured { Get-AccessToken -ResourceUri $Audience }
        }
        $token | Should -Be 'test-access-token'
        $global:shrTokenRequest.Calls.Count | Should -Be 2
        $global:shrTokenRequest.Guards | Should -Not -Contain $false
        foreach ($call in $global:shrTokenRequest.Calls) {
            $call.Uri | Should -Match ([regex]::Escape("?resource=$Resource"))
            $call.Headers['X-IDENTITY-HEADER'] | Should -Be 'SECRET-IDENTITY-HEADER'
            $call.Timeout | Should -BeGreaterThan 0
            $call.Timeout | Should -BeLessOrEqual 10
            $call.DisableKeepAlive | Should -BeTrue
            if ((Get-Command Invoke-RestMethod).Parameters.ContainsKey('OperationTimeoutSeconds')) {
                $call.OperationTimeout | Should -Be $call.Timeout
            }
            if ($Identity -eq 'system') { $call.Uri | Should -Not -Match 'client_id=' }
            else { $call.Uri | Should -Match 'client_id=test-client' }
        }
        ($global:shrTokenRequest.Logs.Message -join "`n") | Should -Not -Match 'SECRET|access-token|client_id=|resource='
    }

    It 'preserves exhausted token failure identity and limits attempts' {
        $global:shrTokenRequest.Failures = 100
        $failure = $null
        try { Get-AccessToken -ResourceUri 'https://management.azure.com' -ClientId '' }
        catch { $failure = $_ }
        [object]::ReferenceEquals($failure.Exception, $global:shrTokenRequest.Failure) | Should -BeTrue
        $global:shrTokenRequest.Calls.Count | Should -Be 3
        $global:shrTokenRequest.Sleeps | Should -HaveCount 2
        $global:shrTokenRequest.Logs[-1].Message | Should -Match 'Endpoint=http://127.0.0.1:12345/msi/token'
    }

    It 'recovers from transient HTTP <Status> at the managed identity endpoint' -TestCases @(
        @{ Status = 429 }; @{ Status = 503 }
    ) {
        param($Status)
        $global:shrTokenRequest.Failure = [Net.Http.HttpRequestException]::new('identity unavailable', $null, [Net.HttpStatusCode]$Status)
        Get-AccessToken -ResourceUri 'https://management.azure.com' -ClientId '' | Should -Be 'test-access-token'
        $global:shrTokenRequest.Calls.Count | Should -Be 2
        $global:shrTokenRequest.Sleeps | Should -HaveCount 1
    }

    It 'does not retry HTTP <Status> token permission or configuration failures' -TestCases @(
        @{ Status = 400 }; @{ Status = 401 }; @{ Status = 403 }
    ) {
        param($Status)
        $global:shrTokenRequest.Failure = [Net.Http.HttpRequestException]::new('identity denied', $null, [Net.HttpStatusCode]$Status)
        { Get-AccessToken -ResourceUri 'https://graph.microsoft.com' -ClientId '' } | Should -Throw '*identity denied*'
        $global:shrTokenRequest.Calls.Count | Should -Be 1
        $global:shrTokenRequest.Sleeps | Should -HaveCount 0
    }

    It 'stops token acquisition when the invocation budget expires at guard <Guard>' -TestCases @(
        @{ Guard = 1; Calls = 0 }; @{ Guard = 2; Calls = 1 }; @{ Guard = 3; Calls = 1 }
    ) {
        param($Guard, $Calls)
        $global:shrTokenRequest.ExpireOnGuard = $Guard
        { Get-AccessToken -ResourceUri 'https://management.azure.com' -ClientId '' } | Should -Throw '*invocation budget reached*'
        $global:shrTokenRequest.Calls.Count | Should -Be $Calls
    }

    It 'rejects a successful identity response with invalid token <InvalidToken>' -TestCases @(
        @{ InvalidToken = $null }; @{ InvalidToken = '' }; @{ InvalidToken = ' ' }; @{ InvalidToken = 123 }
    ) {
        param($InvalidToken)
        $global:shrTokenRequest.Failures = 0
        $global:shrTokenRequest.Token = $InvalidToken
        { Get-AccessToken -ResourceUri 'https://management.azure.com' -ClientId '' } | Should -Throw '*returned no access token*'
        $global:shrTokenRequest.Calls.Count | Should -Be 1
    }
}

Describe 'SHR error logging preserves the original request exception' {
    BeforeEach {
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Core { 'test-pool' }
        Mock Start-Sleep -ModuleName SessionHostReplacer.Core {}
        $global:shrOriginalFailure = [Net.Http.HttpRequestException]::new('original failure', $null, [Net.HttpStatusCode]::ServiceUnavailable)
        Mock Invoke-RestMethod -ModuleName SessionHostReplacer.Core { throw $global:shrOriginalFailure }
    }
    AfterEach { Remove-Variable shrOriginalFailure -Scope Global }

    It 'writes a nonterminating error even with ErrorActionPreference Stop' {
        $ErrorActionPreference = 'Stop'
        $errors = @()
        Write-LogEntry -Message 'logged failure' -Level Error -ErrorVariable +errors 2>$null
        $errors | Should -HaveCount 1
        $errors[0].Exception.Message | Should -Be '[test-pool] logged failure'
    }

    It 'preserves exception identity and status after exhausted <Helper> retries under Stop' -TestCases @(
        @{ Helper = 'ARM' }
        @{ Helper = 'Graph' }
        @{ Helper = 'GraphWrapper' }
    ) {
        param($Helper)
        $ErrorActionPreference = 'Stop'
        $failure = $null
        try {
            switch ($Helper) {
                ARM { Invoke-AzureRestMethod -ARMToken test-token -Uri 'https://management.example.test/items' 2>$null }
                Graph { Invoke-GraphRestMethod -GraphToken test-token -Method Get -Uri 'https://graph.microsoft.com/v1.0/devices' 2>$null }
                GraphWrapper { Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.com' -GraphToken test-token -Method Get -Uri '/v1.0/devices' -ClientId test-client 2>$null }
            }
        } catch { $failure = $_ }
        [object]::ReferenceEquals($failure.Exception, $global:shrOriginalFailure) | Should -BeTrue
        Get-ShrHttpStatusCode $failure | Should -Be 503
        Should -Invoke Invoke-RestMethod -ModuleName SessionHostReplacer.Core -Times 3 -Exactly
    }
}
