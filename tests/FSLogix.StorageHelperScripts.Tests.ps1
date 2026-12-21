Describe 'Storage helper source validation' {
    BeforeAll {
        $scripts = Join-Path (Split-Path -Parent $PSScriptRoot) 'deployments\shared\scripts'
    }

    It 'keeps <Name> ASCII-only and parseable' -TestCases @(
        @{ Name = 'Configure-StorageAccountforADDS.ps1' }
        @{ Name = 'Configure-StorageAccountforEntraHybrid.ps1' }
        @{ Name = 'Update-StorageAccountApplicationManifest.ps1' }
        @{ Name = 'Grant-StorageAccountApplicationConsent.ps1' }
        @{ Name = 'Set-NtfsPermissionsAzureFiles.ps1' }
        @{ Name = 'Set-NtfsPermissionsNetApp.ps1' }
    ) {
        param($Name)
        $path = Join-Path $scripts $Name
        $text = Get-Content -LiteralPath $path -Raw
        $text | Should -Not -Match '[^\x00-\x7F]'
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0
    }

    It 'merges the cloud group tag with existing application tags' {
        $path = Join-Path $scripts 'Update-StorageAccountApplicationManifest.ps1'
        $text = Get-Content -LiteralPath $path -Raw

        $text | Should -Match '\$currentApp = Invoke-GraphApiWithRetry'
        $text | Should -Match '\$tags = @\(\$currentApp\.tags'
        $text | Should -Match '\$tags \+= "kdc_enable_cloud_group_sids"'
        $text | Should -Not -Match '\$tags = @\("kdc_enable_cloud_group_sids"\)'
    }

}

Describe 'Storage Graph endpoint fallback in <Name>' -ForEach @(
    @{ Name = 'Update-StorageAccountApplicationManifest.ps1' }
    @{ Name = 'Grant-StorageAccountApplicationConsent.ps1' }
) {
    BeforeAll {
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) "deployments\shared\scripts\$Name"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $functions = $ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }
        . ([scriptblock]::Create(($functions.Extent.Text -join "`n")))
    }

    BeforeEach {
        $script:graphRequests = [Collections.Generic.List[object]]::new()
        $script:tokenRequests = [Collections.Generic.List[string]]::new()
        $script:primaryStatus = 401
        $script:alternateStatus = 0
        $script:missingToken = $false
        Mock Invoke-RestMethod {
            param($Uri, $Method, $Headers, $Body)
            if ($Uri -like 'http://169.254.169.254/*') {
                $script:tokenRequests.Add($Uri)
                if ($script:missingToken) { return @{} }
                return @{ access_token = 'dod-fixture-token' }
            }
            $script:graphRequests.Add([pscustomobject]@{
                Uri = $Uri; Method = $Method; Body = $Body; Authorization = $Headers.Authorization
            })
            $status = if ($Uri -like 'https://dod-graph.microsoft.us/*') { $script:alternateStatus } else { $script:primaryStatus }
            if ($status) {
                $failure = [Exception]::new("Graph fixture failure $status")
                $failure | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = $status })
                throw $failure
            }
            return @{ id = 'graph-fixture-result' }
        }
    }

    It 'uses a fresh DoD audience token after status <Status> and preserves the request' -TestCases @(
        @{ Status = 401 }
        @{ Status = 403 }
    ) {
        param($Status)
        $script:primaryStatus = $Status
        $body = '{"tags":["kdc_enable_cloud_group_sids"]}'
        $result = Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.us/' -AccessToken 'primary-fixture-token' `
            -ClientId 'fixture-identity' -Method Patch -Uri '/v1.0/applications/fixture' -Body $body -WarningAction SilentlyContinue
        $result.id | Should -Be 'graph-fixture-result'
        $script:graphRequests.Uri | Should -Be @(
            'https://graph.microsoft.us/v1.0/applications/fixture'
            'https://dod-graph.microsoft.us/v1.0/applications/fixture'
        )
        $script:graphRequests.Authorization | Should -Be @('Bearer primary-fixture-token', 'Bearer dod-fixture-token')
        foreach ($request in $script:graphRequests) {
            $request.Method | Should -Be 'Patch'
            $request.Body | Should -Be $body
        }
        $script:tokenRequests.Count | Should -Be 1
        $script:tokenRequests[0] | Should -Be 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://dod-graph.microsoft.us&client_id=fixture-identity'
    }

    It 'does not request another token when the original endpoint succeeds' {
        $script:primaryStatus = 0
        $result = Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.us' -AccessToken 'primary-fixture-token' `
            -ClientId 'fixture-identity' -Method Get -Uri '/v1.0/applications'
        $result.id | Should -Be 'graph-fixture-result'
        $script:graphRequests.Count | Should -Be 1
        $script:tokenRequests.Count | Should -Be 0
    }

    It 'propagates terminal status <Status> without inappropriate fallback' -TestCases @(
        @{ Status = 400; Endpoint = 'https://graph.microsoft.us'; Attempts = 1 }
        @{ Status = 500; Endpoint = 'https://graph.microsoft.us'; Attempts = 1 }
        @{ Status = 401; Endpoint = 'https://graph.microsoft.com'; Attempts = 1 }
        @{ Status = 403; Endpoint = 'https://graph.microsoft.us'; Attempts = 2 }
    ) {
        param($Status, $Endpoint, $Attempts)
        $script:primaryStatus = $Status
        $script:alternateStatus = $Status
        {
            Invoke-GraphApiWithRetry -GraphEndpoint $Endpoint -AccessToken 'primary-fixture-token' `
                -ClientId 'fixture-identity' -Method Get -Uri '/v1.0/applications' -ErrorAction Stop
        } | Should -Throw '*Graph API call failed*'
        $script:graphRequests.Count | Should -Be $Attempts
    }

    It 'fails explicitly when IMDS returns no alternate token' {
        $script:missingToken = $true
        {
            Invoke-GraphApiWithRetry -GraphEndpoint 'https://graph.microsoft.us' -AccessToken 'primary-fixture-token' `
                -ClientId 'fixture-identity' -Method Get -Uri '/v1.0/applications' -ErrorAction Stop
        } | Should -Throw '*Failed to obtain access token*'
        $script:graphRequests.Count | Should -Be 1
        $script:tokenRequests.Count | Should -Be 1
    }
}
