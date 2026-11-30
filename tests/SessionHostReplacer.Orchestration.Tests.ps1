BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $functionRoot = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions'
    $runPath = Join-Path $functionRoot 'run.ps1'
    $modulePath = Join-Path $functionRoot 'Modules\SessionHostReplacer\SessionHostReplacer.psd1'
    function New-OrchestrationTestHost {
        param (
            [Parameter(Mandatory = $true)]
            [string] $Name,
            [string] $ImageVersion = '1.0.0',
            [string] $Status = 'Available',
            [bool] $AllowNewSession = $true
        )

        [PSCustomObject]@{
            SessionHostName = $Name
            VMName = $Name
            FQDN = "$Name.contoso.test"
            ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/$Name"
            ImageDefinition = '/subscriptions/test/resourceGroups/images/providers/Microsoft.Compute/galleries/gallery/images/avd'
            ImageVersion = $ImageVersion
            Status = $Status
            AllowNewSession = $AllowNewSession
            Sessions = 0
            IncludeInAutomation = $true
            ShutdownTimestamp = $null
            PendingDrainTimeStamp = $null
            IsUnavailable = $false
            HostId = $null
            HostGroupId = $null
            Zones = @('1')
            Tags = @{}
            SessionHostHealthCheckResults = @(
                [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
            )
        }
    }
    function New-OrchestrationDeploymentState {
        [PSCustomObject]@{
            LastDeploymentName = ''
            LastDeploymentCount = 0
            LastDeploymentNeeded = 0
            LastDeploymentPercentage = 0
            LastStatus = 'None'
            LastTimestamp = '2026-09-20T00:00:00Z'
            ConsecutiveSuccesses = 0
            CurrentPercentage = 20
            TargetSessionHostCount = 10
            LastImageVersion = '1.0.0'
            LastTotalToReplace = 10
            PendingHostMappings = '{}'
            ActiveMaintenanceRequestId = ''
            CompletedMaintenanceRequestId = ''
            MaintenanceWindowEndUtc = ''
        }
    }
    function Copy-OrchestrationValue {
        param ($Value)

        $Value | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    }
    function Invoke-OrchestrationCycle {
        param ([int] $RunNumber)

        $global:shrSimulation.RunNumber = $RunNumber
        if (-not $global:shrSimulation.Context) {
            $global:shrSimulation.Context = @{
                Id = 'orchestration-test'
                Image = $null
                BatchHostNames = $null
                InitiationExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(5).ToString('o')
            }
        }
        $global:shrSimulation.CycleResult = @{ Completed = $false }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $global:shrSimulation.Context -CycleResult $global:shrSimulation.CycleResult
    }
}

Describe 'Session Host Replacer deterministic orchestration failures' {
    BeforeAll {
        Import-Module $modulePath -Force
        $actualReplacementPlan = (Get-Command Get-SessionHostReplacementPlan).ScriptBlock
    }

    BeforeEach {
        $global:shrSimulation = @{
            RunNumber = 0
            Mode = 'SideBySide'
            'LatestImage' = [PSCustomObject]@{
                Definition = '/subscriptions/test/resourceGroups/images/providers/Microsoft.Compute/galleries/gallery/images/avd'
                Version = '2.0.0'
                Date = [datetime]'2026-09-01T00:00:00Z'
            }
            Hosts = @(1..2 | ForEach-Object { New-OrchestrationTestHost -Name "avd-0$_" })
            DeploymentState = New-OrchestrationDeploymentState
            Plan = [PSCustomObject]@{
                PossibleDeploymentsCount = 0
                PossibleSessionHostDeleteCount = 0
                SessionHostsPendingDelete = @()
                ExistingSessionHostNames = @('avd-01', 'avd-02')
                TargetSessionHostCount = 2
                TotalSessionHostsToReplace = 0
                TotalFleetSessionHostsToReplace = 0
                ReplacementCandidates = @()
            }
            Readiness = [PSCustomObject]@{
                TotalNewHosts = 0
                AvailableCount = 0
                AvailablePercentage = 0
                SafeToProceed = $false
                Message = 'No new hosts to verify'
            }
            ScalingPlanTarget = [PSCustomObject]@{
                CapacityPercentage = $null
                ScalingPlanName = $null
                ScheduleName = $null
                Phase = $null
                Source = $null
            }
            FailDeploymentRuns = @()
            ReplicaLimit = 100
            ReplicaFailure = $false
            ReplicaQueries = @()
            AcceptedButThrowRuns = @()
            InterruptAfterDeletionRuns = @()
            DeploymentStatuses = @{}
            RunningDeployments = @{}
            FailedDeployments = @{}
            FailRequiredSave = $false
            FailPostDeploymentSaveRuns = @()
            FailCleanupRuns = @()
            FailPreflightRuns = @()
            VerificationResults = @{}
            DeploymentCalls = @()
            DeletionCalls = @()
            DeletionSafetyCalls = @()
            CleanupCalls = @()
            DirectoryCleanupCalls = @()
            VerificationCalls = @()
            SaveCalls = @()
            Logs = @()
            Snapshots = @()
        }

        $global:shrSettings = @{
            ReplacementMode = 'SideBySide'
            MaintenanceRequest = ''
            EnableShutdownRetention = $false
            MinimumDrainMinutes = 0
            DrainGracePeriodHours = 24
            MinimumCapacityPercentage = 80
            MaxDeletionsPerCycle = 2
            EnableProgressiveScaleUp = $false
            InitialDeploymentPercentage = 20
            ScaleUpIncrementPercentage = 20
            SuccessfulRunsBeforeScaleUp = 1
            MaxDeploymentBatchSize = 2
            MinimumHostIndex = 1
            ShutdownRetentionDays = 3
            TargetSessionHostCount = 2
            RemoveEntraDevice = $false
            RemoveIntuneDevice = $false
            VirtualMachinesSubscriptionId = 'test'
            VirtualMachinesResourceGroupName = 'hosts'
            HostPoolSubscriptionId = 'test'
            HostPoolResourceGroupName = 'hosts'
            HostPoolName = 'hp-test'
            ReplaceSessionHostOnNewImageVersionDelayDays = 0
            AllowImageVersionRollback = $false
            IncludeExcludedImageVersions = $false
            Tag_ScalingPlanExclusionTag = 'ScalingPlanExclusion'
            Tag_ShutdownTimestamp = 'AutoReplaceShutdownTimestamp'
            SessionHostParameters = @{
                ImageReference = @{
                    id = '/subscriptions/test/resourceGroups/images/providers/Microsoft.Compute/galleries/gallery/images/avd'
                }
                Location = 'eastus'
                IdentitySolution = 'ActiveDirectoryDomainServices'
                IntuneEnrollment = $false
            }
        }

        Mock Write-LogEntry {
            param ($Message, $StringValues)
            $global:shrSimulation.Logs += $Message
        }
        Mock Read-FunctionAppSetting {
            param ($SettingKey, [switch] $NoCache, [switch] $AsBoolean)
            $value = $global:shrSettings[$SettingKey]
            if ($AsBoolean) { return [bool]$value }
            return $value
        }
        Mock Write-ShrInventorySnapshot {
            param($Metrics, $Image, $State)
            $global:shrSimulation.Snapshots += @{
                Metrics = @{} + $Metrics
                Image = $Image
                State = $State
            }
        }
        Mock Write-ShrSettingsSnapshot {}
        Mock Get-ResourceManagerUri { 'https://management.azure.com' }
        Mock Get-GraphEndpoint { 'https://graph.microsoft.com' }
        Mock Get-AccessToken { 'test-token' }
        Mock Invoke-AzureRestMethod {
            @($global:shrSimulation.Hosts | ForEach-Object {
                [PSCustomObject]@{ name = $_.VMName; id = $_.ResourceId; tags = [PSCustomObject]$_.Tags }
            })
        }
        Mock Get-SessionHosts { @($global:shrSimulation.Hosts) }
        Mock Save-ShrContinuationCheckpoint {}
        Mock Get-DeploymentState { Copy-OrchestrationValue $global:shrSimulation.DeploymentState }
        Mock Save-DeploymentState {
            param ($DeploymentState, [switch] $RequireSuccess)
            $global:shrSimulation.SaveCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                Required = [bool]$RequireSuccess
                PendingHostMappings = $DeploymentState.PendingHostMappings
                LastDeploymentName = $DeploymentState.LastDeploymentName
            }
            if ($RequireSuccess -and $global:shrSimulation.FailRequiredSave) {
                throw 'simulated deployment-state write failure'
            }
            if ($RequireSuccess -and
                $global:shrSimulation.RunNumber -in $global:shrSimulation.FailPostDeploymentSaveRuns -and
                -not [string]::IsNullOrEmpty($DeploymentState.LastDeploymentName)) {
                throw 'simulated post-deployment state write failure'
            }
            $global:shrSimulation.DeploymentState = Copy-OrchestrationValue $DeploymentState
        }
        Mock Get-Deployments {
            @{
                RunningDeployments = @($global:shrSimulation.RunningDeployments[$global:shrSimulation.RunNumber] | Where-Object { $null -ne $_ })
                FailedDeployments = @($global:shrSimulation.FailedDeployments[$global:shrSimulation.RunNumber] | Where-Object { $null -ne $_ })
            }
        }
        Mock Get-LastDeploymentStatus {
            param ($DeploymentName)
            $status = $global:shrSimulation.DeploymentStatuses[$global:shrSimulation.RunNumber]
            if (-not $status) { return $null }
            if ($status -isnot [string]) { return $status }
            [PSCustomObject]@{
                Succeeded = $status -eq 'Succeeded'
                Failed = $status -eq 'Failed'
                Running = $status -eq 'Running'
            }
        }
        Mock Get-LatestImageVersion { $global:shrSimulation.LatestImage }
        Mock Get-ImageReplicaDeploymentLimit {
            param($Image, $Location)
            $global:shrSimulation.ReplicaQueries += @{ Version = $Image.Version; Location = $Location }
            if ($global:shrSimulation.ReplicaFailure) { throw 'Live regional replication unavailable' }
            $global:shrSimulation.ReplicaLimit
        }
        Mock Compare-ImageVersion { -1 }
        Mock Get-ScalingPlanCurrentTarget {
            $global:shrSimulation.ScalingPlanTarget
        }
        Mock Get-SessionHostReplacementPlan {
            $plan = $global:shrSimulation.Plan
            if ($plan -and -not $plan.PSObject.Properties['ReplacementCandidates']) {
                $plan | Add-Member NoteProperty ReplacementCandidates @($global:shrSimulation.Hosts)
            }
            if ($plan -and -not $plan.PSObject.Properties['TotalFleetSessionHostsToReplace']) {
                $plan | Add-Member NoteProperty TotalFleetSessionHostsToReplace $plan.TotalSessionHostsToReplace
            }
            $plan
        }
        Mock Test-NewSessionHostsAvailable { $global:shrSimulation.Readiness }
        Mock Get-SessionHostDeletionSafety {
            param (
                $ARMToken,
                $SessionHosts,
                $DeletionCandidates,
                $TargetSessionHostCount,
                $MinimumCapacityPercentage,
                $ReplacementMode,
                $ScalingPlanTarget
            )
            $global:shrSimulation.DeletionSafetyCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                ReplacementMode = $ReplacementMode
                Phase = $ScalingPlanTarget.Phase
                CandidateCount = @($DeletionCandidates).Count
            }
            [PSCustomObject]@{
                SafeCandidates = @($DeletionCandidates)
                OnlineHealthyHosts = @($SessionHosts | Where-Object {
                    $_.Status -eq 'Available' -and $_.AllowNewSession
                }).Count
                MinimumOnlineHealthyHosts = if ($TargetSessionHostCount -gt 0) { 1 } else { 0 }
                DestructiveOperationsFrozen = $false
                Reason = 'Simulated final safety check passed'
            }
        }
        Mock Deploy-SessionHosts {
            param (
                $NewSessionHostsCount,
                $ExistingSessionHostNames,
                $PreferredSessionHostNames,
                $PreferredHostProperties,
                $SessionHostParameters,
                [switch]$WaitForVMDeletion
            )
            $intent = $global:shrSimulation.Context.DeploymentIntent
            $status = $global:shrSimulation.DeploymentStatuses[$global:shrSimulation.RunNumber]
            if ($intent -and ($status -eq 'Succeeded' -or $status.Succeeded)) {
                # A durable accepted deployment waits for registration instead of submitting another PUT.
                return [PSCustomObject]@{
                    DeploymentName = $intent.Name
                    SessionHostNames = @($intent.HostNames)
                    SessionHostCount = @($intent.HostNames).Count
                }
            }
            $names = if ($PreferredSessionHostNames) { @($PreferredSessionHostNames) }
            elseif ($global:shrSimulation.DeploymentState.PendingHostMappings -ne '{}') {
                @(($global:shrSimulation.DeploymentState.PendingHostMappings | ConvertFrom-Json).PSObject.Properties.Name |
                    Where-Object { $_ -notin $ExistingSessionHostNames } | Sort-Object | Select-Object -First $NewSessionHostsCount)
            }
            elseif ($global:shrSimulation.AllocatedNames) { @($global:shrSimulation.AllocatedNames) }
            else { @('avd-new-01', 'avd-new-02') }
            Assert-SessionHostNamesAvailable -ARMToken token -SessionHosts @(
                $names | ForEach-Object {
                    [PSCustomObject]@{ SessionHostName = $_; ResourceId = Get-SessionHostVMResourceId -Name $_ }
                }
            )
            $global:shrSimulation.DeploymentCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                Count = $NewSessionHostsCount
                PreferredNames = $names
                WaitForVMDeletion = [bool]$WaitForVMDeletion
                ImageReference = Copy-OrchestrationValue $SessionHostParameters.ImageReference
            }
            if ($global:shrSimulation.RunNumber -in $global:shrSimulation.FailDeploymentRuns) {
                throw 'simulated deployment submission failure'
            }
            if ($global:shrSimulation.RunNumber -in $global:shrSimulation.AcceptedButThrowRuns) {
                throw 'simulated timeout after ARM accepted the deployment'
            }
            if ($global:shrSimulation.Context) {
                $global:shrSimulation.Context.DeploymentHostNames = @($names)
                $global:shrSimulation.Context.DeploymentIntent = @{
                    Name = "deployment-$($global:shrSimulation.RunNumber)"; HostNames = @($names)
                }
            }
            [PSCustomObject]@{
                DeploymentName = "deployment-$($global:shrSimulation.RunNumber)"
                SessionHostNames = $names
                SessionHostCount = $NewSessionHostsCount
            }
        }
        Mock Remove-SessionHosts {
            param ($SessionHostsPendingDelete, [switch]$DeferDeviceCleanup)
            $names = @($SessionHostsPendingDelete.SessionHostName)
            $global:shrSimulation.DeletionCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                Names = $names
                DeferDeviceCleanup = [bool]$DeferDeviceCleanup
            }
            $global:shrSimulation.Hosts = @($global:shrSimulation.Hosts | Where-Object {
                $_.SessionHostName -notin $names
            })
            if ($global:shrSimulation.RunNumber -in $global:shrSimulation.InterruptAfterDeletionRuns) {
                throw 'simulated function interruption after host removal'
            }
            if (-not $DeferDeviceCleanup) {
                Assert-SessionHostNamesAvailable -ARMToken token -SessionHosts @(
                    $names | ForEach-Object {
                        [PSCustomObject]@{ SessionHostName = $_; ResourceId = Get-SessionHostVMResourceId -Name $_ }
                    }
                )
            }
            [PSCustomObject]@{
                SuccessfulDeletions = $names
                SuccessfulShutdowns = @()
                FailedDeletions = @()
            }
        }
        Mock Remove-DeviceFromDirectories {
            param ($DeviceName)
            $global:shrSimulation.DirectoryCleanupCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                Name = $DeviceName
            }
        }
        Mock Get-SessionHostVMResourceId {
            param($Name)
            "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/$Name"
        }
        Mock Assert-SessionHostNamesAvailable {
            param($SessionHosts)
            if ($global:shrSimulation.RunNumber -in $global:shrSimulation.FailPreflightRuns) {
                throw 'Required directory cleanup failed; deployment batch is blocked.'
            }
            foreach ($hostToDeploy in $SessionHosts) {
                if (@($global:shrSimulation.Hosts | Where-Object {
                    $_.ResourceId -eq $hostToDeploy.ResourceId -and -not $_.IsUnavailable
                }).Count -gt 0) {
                    throw 'VM absence is not confirmed; deployment batch is blocked.'
                }
            }
            foreach ($hostToDeploy in $SessionHosts) {
                if ($global:shrSettings.RemoveEntraDevice -or $global:shrSettings.RemoveIntuneDevice -or
                    $global:shrSettings.SessionHostParameters.IdentitySolution -in @('EntraId', 'EntraKerberos-Hybrid', 'EntraKerberos-CloudOnly')) {
                    Remove-DeviceFromDirectories -DeviceName $hostToDeploy.SessionHostName
                }
            }
            $verification = Confirm-SessionHostDeletions -ARMToken token -SessionHosts $SessionHosts `
                -DeletedHostNames @($SessionHosts.SessionHostName)
            if ($verification.TotalHosts -ne $SessionHosts.Count -or @($verification.IncompleteHosts).Count -gt 0) {
                throw 'Required cleanup remains incomplete; deployment batch is blocked.'
            }
        }
        Mock Confirm-SessionHostDeletions {
            param ($DeletedHostNames)
            $global:shrSimulation.VerificationCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                Names = @($DeletedHostNames)
            }
            $configuredResult = $global:shrSimulation.VerificationResults[$global:shrSimulation.RunNumber]
            if ($configuredResult) { return $configuredResult }
            [PSCustomObject]@{
                TotalHosts = @($DeletedHostNames).Count
                VMsConfirmed = @($DeletedHostNames).Count
                EntraIDConfirmed = @($DeletedHostNames).Count
                IntuneConfirmed = @($DeletedHostNames).Count
                IncompleteHosts = @()
            }
        }
        Mock Remove-FailedDeploymentArtifacts {
            param ($FailedDeployments)
            $global:shrSimulation.CleanupCalls += [PSCustomObject]@{
                Run = $global:shrSimulation.RunNumber
                DeploymentName = $FailedDeployments[0].DeploymentName
                SessionHostNames = @($FailedDeployments[0].SessionHostNames)
            }
            if ($global:shrSimulation.RunNumber -in $global:shrSimulation.FailCleanupRuns) {
                throw 'simulated failed-deployment cleanup failure'
            }
        }
        Mock Update-HostPoolStatus {}
    }

    It 'finishes an existing same-image no-work cycle without waking or validating scaled-down hosts' {
        $global:shrSimulation.Hosts = @(
            New-OrchestrationTestHost -Name 'old-01' -ImageVersion '2.0.0'
            New-OrchestrationTestHost -Name 'old-02' -ImageVersion '2.0.0' -Status 'Shutdown'
            New-OrchestrationTestHost -Name 'old-03' -ImageVersion '2.0.0' -Status 'Shutdown' -AllowNewSession $false
        )
        $global:shrSettings.TargetSessionHostCount = 0
        $global:shrSimulation.DeploymentState.TargetSessionHostCount = 3
        $global:shrSimulation.DeploymentState.LastTotalToReplace = 0
        $global:shrSimulation.Plan.TargetSessionHostCount = 3
        $global:shrSimulation.ScalingPlanTarget = [PSCustomObject]@{
            Source = 'ScalingPlan'; CapacityPercentage = 10; Phase = 'OffPeak'
        }
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.CycleResult.Completed | Should -BeTrue
        $global:shrSimulation.DeploymentState.TargetSessionHostCount | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        Assert-MockCalled Test-NewSessionHostsAvailable -Times 0 -Exactly -Scope It
        Assert-MockCalled Invoke-AzureRestMethod -Times 0 -Exactly -Scope It -ParameterFilter { $Method -eq 'PATCH' }
        $global:shrSimulation.Snapshots.Count | Should -Be 1
        $snapshot = $global:shrSimulation.Snapshots[0]
        $snapshot.Metrics.TotalSessionHosts | Should -Be 3
        $snapshot.Metrics.TargetCount | Should -Be 3
        $snapshot.Metrics.NewHostsTotal | Should -Be 0
        $snapshot.Metrics.Status | Should -Be 'NoReplacementWork'

        $global:shrSimulation.LatestImage.Version = '3.0.0'
        $global:shrSimulation.Context = $null
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2; PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @(); ReplacementCandidates = $global:shrSimulation.Hosts
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 3; TotalSessionHostsToReplace = 3; TotalFleetSessionHostsToReplace = 3
        }
        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].Count | Should -Be 2
        $global:shrSimulation.DeploymentCalls[0].ImageReference.id | Should -Match '/versions/3\.0\.0$'
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
    }

    It 'keeps an empty replacement cohort open with <Guard> outstanding' -TestCases @(
        @{ Guard = 'recovery-mapping' }
        @{ Guard = 'deployment-tracking' }
        @{ Guard = 'old-host-scope' }
        @{ Guard = 'retirement-images' }
        @{ Guard = 'missing-vm' }
        @{ Guard = 'pending-drain' }
        @{ Guard = 'shutdown-retention' }
        @{ Guard = 'scaling-protection' }
    ) {
        param($Guard)
        $global:shrSimulation.Hosts | ForEach-Object { $_.ImageVersion = '2.0.0' }
        $global:shrSettings.TargetSessionHostCount = 0
        $global:shrSimulation.Context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @()
        }
        switch ($Guard) {
            'recovery-mapping' { $global:shrSimulation.DeploymentState.PendingHostMappings = '{"missing":{"VMName":"missing"}}' }
            'deployment-tracking' { $global:shrSimulation.DeploymentState.LastDeploymentName = 'prior-deployment' }
            'old-host-scope' { $global:shrSimulation.Context.BatchHostNames = @('old-host') }
            'retirement-images' { $global:shrSimulation.Context.RetirementImages = @(@{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '1.0.0' }) }
            'missing-vm' { $global:shrSimulation.Hosts[0].IsUnavailable = $true }
            'pending-drain' { $global:shrSimulation.Hosts[0].PendingDrainTimeStamp = [datetime]::UtcNow }
            'shutdown-retention' { $global:shrSimulation.Hosts[0].ShutdownTimestamp = [datetime]::UtcNow }
            'scaling-protection' { $global:shrSimulation.Hosts[0].Tags.ScalingPlanExclusion = 'SessionHostReplacer' }
        }
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.CycleResult.Completed | Should -BeFalse
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.Snapshots[-1].Metrics.Status | Should -Be 'WaitingForHealth'
        $global:shrSimulation.DeploymentState.TargetSessionHostCount | Should -Be 10
    }

    It 'publishes inventory and the pinned image while an ARM deployment is running' {
        $global:shrSimulation.Context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0' }
            BatchHostNames = @('avd-01')
        }
        $global:shrSimulation.RunningDeployments[1] = @([PSCustomObject]@{ DeploymentName = 'in-flight' })
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.Snapshots.Count | Should -Be 1
        $snapshot = $global:shrSimulation.Snapshots[0]
        $snapshot.Image.Version | Should -Be '2.0.0'
        $snapshot.Metrics.TotalSessionHosts | Should -Be 2
        $snapshot.Metrics.ToReplace | Should -Be 2
        $snapshot.Metrics.RunningDeployments | Should -Be 1
        $snapshot.Metrics.Status | Should -Be 'WaitingForDeployment'
        $global:shrSimulation.CycleResult.Completed | Should -BeFalse
    }

    It 'publishes blocked-readiness snapshots without releasing protected hosts' {
        $global:shrSimulation.Hosts | ForEach-Object {
            $_.ImageVersion = '2.0.0'
            $_.Status = 'Unavailable'
            $_.Tags.ScalingPlanExclusion = 'SessionHostReplacer'
        }
        $global:shrSimulation.Context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @('old'); DeploymentHostNames = @('avd-01', 'avd-02')
            DeploymentIntent = @{ Name = 'deployment'; HostNames = @('avd-01', 'avd-02') }
        }
        $global:shrSimulation.Readiness.TotalNewHosts = 2
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.CycleResult.Completed | Should -BeFalse
        $global:shrSimulation.Snapshots.Count | Should -Be 1
        $snapshot = $global:shrSimulation.Snapshots[0]
        $snapshot.Metrics.Status | Should -Be 'WaitingForHealth'
        $snapshot.Metrics.NewHostsTotal | Should -Be 2
        $snapshot.Metrics.NewHostsSafeToProceed | Should -BeFalse
        Assert-MockCalled Test-NewSessionHostsAvailable -Times 1 -Exactly -Scope It -ParameterFilter {
            @($RequiredHostNames).Count -eq 2 -and 'avd-01' -in $RequiredHostNames -and 'avd-02' -in $RequiredHostNames
        }
        Assert-MockCalled Invoke-AzureRestMethod -Times 0 -Exactly -Scope It -ParameterFilter { $Method -eq 'PATCH' }
    }

    It 'retains the original exception and publishes only an observation when planning fails' {
        Mock Get-Deployments { throw 'simulated deployment inventory failure' }
        { Invoke-OrchestrationCycle -RunNumber 1 } | Should -Throw '*simulated deployment inventory failure*'
        $global:shrSimulation.Snapshots.Count | Should -Be 1
        $global:shrSimulation.Snapshots[0].Metrics.Status | Should -Be 'Observing'
        $global:shrSimulation.CycleResult.Completed | Should -BeFalse
    }

    It 'blocks <Mode> before inventory or mutation when scaling protection reports <Source>' -TestCases @(
        @{ Mode = 'SideBySide'; Source = 'InvalidExclusionTag' }
        @{ Mode = 'DeleteFirst'; Source = 'InvalidExclusionTag' }
        @{ Mode = 'SideBySide'; Source = 'Error' }
        @{ Mode = 'DeleteFirst'; Source = 'Error' }
    ) {
        param($Mode, $Source)
        $global:shrSettings.ReplacementMode = $Mode
        $global:shrSettings.EnableShutdownRetention = $true
        $global:shrSimulation.ScalingPlanTarget = [pscustomobject]@{
            Source = $Source
            ErrorMessage = 'Scaling exclusion configuration must be corrected before retrying.'
        }
        { Invoke-OrchestrationCycle -RunNumber 1 } | Should -Throw -ExpectedMessage '*Scaling exclusion configuration must be corrected*'
        Assert-MockCalled Invoke-AzureRestMethod -Times 0 -Exactly -Scope It
        Assert-MockCalled Get-SessionHosts -Times 0 -Exactly -Scope It
        Assert-MockCalled Deploy-SessionHosts -Times 0 -Exactly -Scope It
        Assert-MockCalled Remove-SessionHosts -Times 0 -Exactly -Scope It
    }

    It 'requests exclusion repair during normal replacement' {
        Invoke-OrchestrationCycle -RunNumber 1
        Assert-MockCalled Get-ScalingPlanCurrentTarget -Times 1 -Exactly -Scope It -ParameterFilter {
            $RepairExclusionTag
        }
    }

    AfterAll {
        Remove-Variable shrSimulation -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable shrSettings -Scope Global -ErrorAction SilentlyContinue
        Remove-Module SessionHostReplacer -Force
    }

    It 'captures one scheduled continuation batch and pins its deployment to the selected exact image' {
        Mock Save-ShrContinuationCheckpoint {}
        $global:shrSimulation.AllocatedNames = @('avd-new-01')
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
            TotalFleetSessionHostsToReplace = 2
            ReplacementCandidates = @($global:shrSimulation.Hosts)
        }
        $context = @{
            Id = 'operation'; Image = $null; BatchHostNames = $null
            InitiationExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(5).ToString('o')
        }
        $result = @{ Completed = $false }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult $result
        $context.BatchHostNames.Count | Should -Be 1
        $context.BatchHostNames[0] | Should -Be 'avd-01'
        $context.BatchDeploymentLimit | Should -Be 1
        $context.Image.Version | Should -Be '2.0.0'
        $global:shrSimulation.DeploymentCalls[0].Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].ImageReference.id | Should -Match '/versions/2\.0\.0$'
        $result.Completed | Should -Be $false
    }

    It 'does not select a newly published image while completing a previously approved batch' {
        Mock Get-LatestImageVersion { throw 'must not select another image' }
        $global:shrSettings.TargetSessionHostCount = 0
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $global:shrSimulation.DeploymentState.TargetSessionHostCount = 2
        $global:shrSimulation.Hosts[0].ImageVersion = '2.0.0'
        $global:shrSimulation.Readiness.SafeToProceed = $true
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 0
            TotalFleetSessionHostsToReplace = 1
        }
        $context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @('avd-01')
            BatchDeploymentLimit = 1
        }
        $result = @{ Completed = $false }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult $result
        $result.Completed | Should -Be $true
        $global:shrSimulation.DeploymentState.TargetSessionHostCount | Should -Be 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        Assert-MockCalled Get-LatestImageVersion -Times 0 -Exactly -Scope It
        Assert-MockCalled Update-HostPoolStatus -Times 1 -Exactly -Scope It -ParameterFilter {
            $HostsToReplace -eq 1
        }
    }

    It 'blocks replacement planning and deployment when the live replica query fails' {
        $global:shrSimulation.ReplicaFailure = $true
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        Assert-MockCalled Get-SessionHostReplacementPlan -Times 0 -Exactly -Scope It
        ($global:shrSimulation.Logs -join "`n") | Should -Match 'IMAGE_REPLICA_CAP.*blocked.*Live regional replication unavailable'
    }

    It 'rechecks the pinned image on each continuation pass before planning' {
        Invoke-OrchestrationCycle -RunNumber 1
        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.ReplicaQueries.Count | Should -Be 2
        $global:shrSimulation.ReplicaQueries[0].Version | Should -Be '2.0.0'
        $global:shrSimulation.ReplicaQueries[1].Version | Should -Be '2.0.0'
        Assert-MockCalled Get-LatestImageVersion -Times 1 -Exactly -Scope It
        Assert-MockCalled Get-SessionHostReplacementPlan -Scope It -ParameterFilter {
            $ImageReplicaDeploymentLimit -eq 100
        }
    }

    It 'applies target <UpdatedTarget> from <TargetSetting> only at a scheduled SideBySide boundary' -TestCases @(
        @{ TargetSetting = 0; UpdatedTarget = 0; ExpectedTarget = 20; SecondBatchSize = 10; SecondBatchLimit = 10; MoreAllowed = $false }
        @{ TargetSetting = 20; UpdatedTarget = 20; ExpectedTarget = 20; SecondBatchSize = 10; SecondBatchLimit = 10; MoreAllowed = $false }
        @{ TargetSetting = 20; UpdatedTarget = 30; ExpectedTarget = 30; SecondBatchSize = 10; SecondBatchLimit = 10; MoreAllowed = $true }
        @{ TargetSetting = 20; UpdatedTarget = 19; ExpectedTarget = 19; SecondBatchSize = 7; SecondBatchLimit = 8; MoreAllowed = $true }
        @{ TargetSetting = 20; UpdatedTarget = 15; ExpectedTarget = 15; SecondBatchSize = 0; SecondBatchLimit = 0; MoreAllowed = $true }
        @{ TargetSetting = 20; UpdatedTarget = 0; ExpectedTarget = 20; SecondBatchSize = 10; SecondBatchLimit = 10; MoreAllowed = $false }
    ) {
        param($TargetSetting, $UpdatedTarget, $ExpectedTarget, $SecondBatchSize, $SecondBatchLimit, $MoreAllowed)
        Mock Save-ShrContinuationCheckpoint {}
        $global:shrSettings.TargetSessionHostCount = $TargetSetting
        $global:shrSettings.MaxDeploymentBatchSize = 10
        $global:shrSimulation.Hosts = @(1..20 | ForEach-Object {
            New-OrchestrationTestHost -Name "avd-$($_.ToString('00'))"
        })
        $global:shrSimulation.DeploymentState.TargetSessionHostCount = 20
        $global:shrSimulation.Context = @{
            Id = 'operation'; Image = $null; BatchHostNames = $null
            InitiationExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(5).ToString('o')
        }
        $global:shrSimulation.RealPlanner = $actualReplacementPlan
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Planning {
            param($SettingKey, [switch]$AsBoolean)
            if ($AsBoolean) { return [bool]$global:shrSettings[$SettingKey] }
            $global:shrSettings[$SettingKey]
        }
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning { $global:shrSimulation.Context }
        Mock Get-DeploymentState -ModuleName SessionHostReplacer.Planning { $global:shrSimulation.DeploymentState }
        Mock Get-VMPowerStates -ModuleName SessionHostReplacer.Planning {
            param($VMResourceIds)
            $states = @{}
            foreach ($id in $VMResourceIds) { $states[$id] = $false }
            $states
        }
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Planning {}
        Mock Get-SessionHostReplacementPlan {
            param($ARMToken, $SessionHosts, $RunningDeployments, $LatestImageVersion,
                $AllowImageVersionRollback, $ScalingPlanTarget, $MaintenanceMaxVmsRemoved,
                $MaintenanceAllowFullPoolOutage, $GraphToken, $RemoveEntraDevice, $RemoveIntuneDevice)
            & $global:shrSimulation.RealPlanner @PSBoundParameters
        }
        Mock Test-SessionHostScalingRelease {
            param($SessionHost)
            $SessionHost.ImageVersion -eq '2.0.0' -and $SessionHost.AllowNewSession
        }
        Mock Remove-SessionHosts {
            param($SessionHostsPendingDelete)
            foreach ($candidate in @($global:shrSimulation.Hosts | Where-Object {
                $_.SessionHostName -in $SessionHostsPendingDelete.SessionHostName
            })) {
                $candidate.AllowNewSession = $false
                $candidate.Sessions = 2
                $candidate.PendingDrainTimeStamp = [DateTimeOffset]::UtcNow.ToString('o')
            }
            [PSCustomObject]@{
                SuccessfulDeletions = @(); SuccessfulShutdowns = @(); FailedDeletions = @()
            }
        }
        $context = $global:shrSimulation.Context
        $global:shrSimulation.AllocatedNames = @(1..10 | ForEach-Object { "new-$($_.ToString('00'))" })
        $global:shrSimulation.RunNumber = 1
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult @{ Completed = $false }
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].Count | Should -Be 10
        $context.BatchHostNames.Count | Should -Be 10
        $context.DeploymentBatchReady | Should -Be $false
        $firstIntent = $context.DeploymentIntent | ConvertTo-Json -Depth 20 -Compress
        $global:shrSettings.TargetSessionHostCount = $UpdatedTarget

        $firstReplacements = @($global:shrSimulation.AllocatedNames | ForEach-Object {
            $newHost = New-OrchestrationTestHost -Name $_ -ImageVersion '2.0.0'
            $newHost.Tags.ScalingPlanExclusion = 'SessionHostReplacer'
            $newHost
        })
        $global:shrSimulation.Hosts += $firstReplacements
        $global:shrSimulation.Readiness.SafeToProceed = $true
        $global:shrSimulation.Readiness.TotalNewHosts = 10
        $global:shrSimulation.RunNumber = 2
        $global:shrSimulation.DeploymentStatuses[2] = 'Succeeded'
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult @{ Completed = $false }
        $context.DeploymentBatchReady | Should -Be $true
        $context.MoreDeploymentsAllowed | Should -Be $true
        @($firstReplacements | Where-Object { $_.Tags.ScalingPlanExclusion }).Count | Should -Be 0
        @($global:shrSimulation.Hosts | Where-Object { -not $_.AllowNewSession }).Count | Should -Be 10

        # Worker-only follow-up cannot expand the authorization.
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult @{ Completed = $false }
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $context.TargetCount | Should -Be 20
        ($context.DeploymentIntent | ConvertTo-Json -Depth 20 -Compress) | Should -Be $firstIntent

        $context.NextBatchAuthorization = @{
            Id = 'scheduled-second-batch'; ExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(5).ToString('o')
        }
        $global:shrSimulation.AllocatedNames = @(
            if ($SecondBatchSize -gt 0) {
                11..(10 + $SecondBatchSize) | ForEach-Object { "new-$($_.ToString('00'))" }
            }
        )
        $global:shrSimulation.RunNumber = 3
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult @{ Completed = $false }
        $expectedDeployments = if ($SecondBatchSize -gt 0) { 2 } else { 1 }
        $global:shrSimulation.DeploymentCalls.Count | Should -Be $expectedDeployments
        if ($SecondBatchSize -gt 0) {
            $global:shrSimulation.DeploymentCalls[1].Count | Should -Be $SecondBatchSize
        }
        else {
            ($context.DeploymentIntent | ConvertTo-Json -Depth 20 -Compress) | Should -Be $firstIntent
        }
        $context.BatchHostNames.Count | Should -Be (10 + $SecondBatchLimit)
        $context.BatchNumber | Should -Be $(if ($SecondBatchLimit -gt 0) { 2 } else { 1 })
        $context.TargetCount | Should -Be $ExpectedTarget
        $context.LastBatchAuthorizationId | Should -Be 'scheduled-second-batch'
        $context.DeploymentBatchReady | Should -Be ($SecondBatchSize -eq 0)
        @($global:shrSimulation.Hosts | Where-Object { $_.ImageVersion -eq '1.0.0' }).Count | Should -Be 20

        $global:shrSimulation.Hosts += @($global:shrSimulation.AllocatedNames | ForEach-Object {
            New-OrchestrationTestHost -Name $_ -ImageVersion '2.0.0'
        })
        $global:shrSimulation.Readiness.TotalNewHosts = 10 + $SecondBatchSize
        $global:shrSimulation.RunNumber = 4
        $global:shrSimulation.DeploymentStatuses[4] = 'Succeeded'
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult @{ Completed = $false }
        $global:shrSimulation.Hosts.Count | Should -Be (30 + $SecondBatchSize)
        $global:shrSimulation.DeploymentCalls.Count | Should -Be $expectedDeployments
        $context.DeploymentBatchReady | Should -Be $true
        $context.MoreDeploymentsAllowed | Should -Be $MoreAllowed
        if ($UpdatedTarget -eq 20) {
            $settledIntent = $context.DeploymentIntent | ConvertTo-Json -Depth 20 -Compress
            $global:shrSettings.TargetSessionHostCount = 30
            & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
                -ContinuationContext $context -CycleResult @{ Completed = $false }
            $context.MoreDeploymentsAllowed | Should -Be $true
            $context.TargetCount | Should -Be 20
            ($context.DeploymentIntent | ConvertTo-Json -Depth 20 -Compress) | Should -Be $settledIntent
            $global:shrSimulation.DeploymentCalls.Count | Should -Be 2
            $context.NextBatchAuthorization = @{
                Id = 'scheduled-growth-batch'; ExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(5).ToString('o')
            }
            $global:shrSimulation.AllocatedNames = @(21..30 | ForEach-Object { "new-$($_.ToString('00'))" })
            $global:shrSimulation.RunNumber = 5
            & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
                -ContinuationContext $context -CycleResult @{ Completed = $false }
            $global:shrSimulation.DeploymentCalls.Count | Should -Be 3
            $global:shrSimulation.DeploymentCalls[2].Count | Should -Be 10
            $context.TargetCount | Should -Be 30
            $context.BatchNumber | Should -Be 3
        }
    }

    It 'deploys the requested image on the next authorized batch while original hosts still have users' {
        $definition = $global:shrSimulation.LatestImage.Definition
        $replacement = New-OrchestrationTestHost -Name 'replacement-01' -ImageVersion '2.0.0'
        $global:shrSimulation.Hosts += $replacement
        $global:shrSimulation.Context = @{
            Id = 'image-transition'
            Image = @{ Definition = $definition; Version = '3.0.0'; Date = '2026-09-01T00:00:00Z' }
            DeploymentImage = @{ Definition = $definition; Version = '2.0.0' }
            RetirementImages = @(@{ Definition = $definition; Version = '2.0.0' })
            BatchHostNames = @('avd-01')
            BatchNumber = 1
            BatchDeploymentLimit = 1
            TargetCount = 2
            DeploymentIntent = @{ Name = 'old-deployment'; HostNames = @('replacement-01') }
            DeploymentHostNames = @('replacement-01')
            DeploymentBatchReady = $true
            MoreDeploymentsAllowed = $true
            AwaitingImageBatch = $true
        }
        $global:shrSimulation.Readiness.SafeToProceed = $true
        $global:shrSimulation.Readiness.TotalNewHosts = 1
        $global:shrSimulation.Plan.TotalSessionHostsToReplace = 1
        $global:shrSimulation.Plan.TotalFleetSessionHostsToReplace = 3
        $global:shrSimulation.Plan.PossibleDeploymentsCount = 1
        $global:shrSimulation.Plan.PossibleSessionHostDeleteCount = 1
        $global:shrSimulation.Plan.SessionHostsPendingDelete = @($global:shrSimulation.Hosts[0])
        $global:shrSimulation.Plan.ReplacementCandidates = @($global:shrSimulation.Hosts[1])
        $global:shrSimulation.AllocatedNames = @('replacement-02')
        Mock Test-ShrRetirementImagesAvailable { $global:shrSimulation.Readiness }
        Mock Remove-SessionHosts {
            param($SessionHostsPendingDelete)
            foreach ($hostEntry in $SessionHostsPendingDelete) {
                $hostEntry.AllowNewSession = $false
                $hostEntry.Sessions = 2
            }
            [PSCustomObject]@{ SuccessfulDeletions = @(); SuccessfulShutdowns = @(); FailedDeletions = @() }
        }
        $context = $global:shrSimulation.Context
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $context.DeploymentIntent.Name | Should -Be 'old-deployment'
        $context.DeploymentBatchReady | Should -BeTrue
        $global:shrSimulation.Plan.PossibleDeploymentsCount = 1
        $context.NextBatchAuthorization = @{
            Id = 'new-image-authorization'
            ExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(10).ToString('o')
        }
        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].ImageReference.id | Should -Be "$definition/versions/3.0.0"
        $context.DeploymentImage.Version | Should -Be '3.0.0'
        $context.RetirementImages[0].Version | Should -Be '2.0.0'
        $original = $global:shrSimulation.Hosts | Where-Object SessionHostName -EQ 'avd-01'
        $original.Sessions | Should -Be 2
        $original.AllowNewSession | Should -BeFalse
    }

    It 'does not delete another DeleteFirst host after changing targets until fresh scheduled authorization' {
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        foreach ($hostEntry in $global:shrSimulation.Hosts) { $hostEntry.ImageVersion = '2.0.0' }
        $definition = $global:shrSimulation.LatestImage.Definition
        $global:shrSimulation.Context = @{
            Id = 'delete-first-image-transition'
            Image = @{ Definition = $definition; Version = '3.0.0'; Date = '2026-09-01T00:00:00Z' }
            DeploymentImage = @{ Definition = $definition; Version = '2.0.0' }
            BatchHostNames = @('avd-01', 'avd-02')
            BatchNumber = 1
            BatchDeploymentLimit = 2
            TargetCount = 2
            DeploymentIntent = @{ Name = 'old-deployment'; HostNames = @('avd-01', 'avd-02') }
            DeploymentHostNames = @('avd-01', 'avd-02')
            DeploymentBatchReady = $true
            MoreDeploymentsAllowed = $true
            AwaitingImageBatch = $true
        }
        $global:shrSimulation.Readiness.SafeToProceed = $true
        $global:shrSimulation.Readiness.TotalNewHosts = 2
        $global:shrSimulation.Plan.TotalSessionHostsToReplace = 2
        $global:shrSimulation.Plan.TotalFleetSessionHostsToReplace = 2
        $global:shrSimulation.Plan.PossibleDeploymentsCount = 2
        $global:shrSimulation.Plan.PossibleSessionHostDeleteCount = 2
        $global:shrSimulation.Plan.SessionHostsPendingDelete = @($global:shrSimulation.Hosts)
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.Context.DeploymentIntent.Name | Should -Be 'old-deployment'
        $global:shrSimulation.DeploymentState.LastImageVersion | Should -Be '1.0.0'
        $global:shrSimulation.CycleResult.Completed | Should -BeTrue
    }

    It 'does not release unhealthy up-to-date hosts or mark their continuation complete' {
        $global:shrSimulation.Readiness.TotalNewHosts = 2
        $global:shrSimulation.Hosts | ForEach-Object {
            $_.ImageVersion = '2.0.0'
            $_.Status = 'Unavailable'
            $_.Tags.ScalingPlanExclusion = 'SessionHostReplacer'
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0; PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @(); TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 0; TotalFleetSessionHostsToReplace = 0
        }
        $context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @('avd-01'); BatchDeploymentLimit = 1
        }
        $result = @{ Completed = $false }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult $result
        $result.Completed | Should -Be $false
        $global:shrSimulation.Hosts[0].Tags.ScalingPlanExclusion | Should -Be 'SessionHostReplacer'
        Assert-MockCalled Invoke-AzureRestMethod -Times 0 -Exactly -Scope It -ParameterFilter { $Method -eq 'PATCH' }
    }

    It 'does not advance a SideBySide deployment batch with a <Blocker> gate' -TestCases @(
        @{ Blocker = 'health' }
        @{ Blocker = 'missing-registration' }
        @{ Blocker = 'running-deployment' }
        @{ Blocker = 'expired-authorization' }
        @{ Blocker = 'scaling-handoff' }
        @{ Blocker = 'pending-cleanup' }
    ) {
        param($Blocker)
        Mock Save-ShrContinuationCheckpoint {}
        Mock Test-SessionHostScalingRelease { $false }
        $newHost = New-OrchestrationTestHost -Name 'new-01' -ImageVersion '2.0.0'
        $global:shrSimulation.Hosts += $newHost
        $global:shrSimulation.Readiness.SafeToProceed = $true
        $global:shrSimulation.Readiness.TotalNewHosts = 1
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0; PossibleSessionHostDeleteCount = 1
            SessionHostsPendingDelete = @($global:shrSimulation.Hosts[0])
            ReplacementCandidates = @($global:shrSimulation.Hosts[0..1])
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 2; TotalSessionHostsToReplace = 1; TotalFleetSessionHostsToReplace = 2
        }
        $context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @('avd-01'); BatchDeploymentLimit = 1; BatchNumber = 1
            TargetCount = 2; DeploymentBatchReady = $true; MoreDeploymentsAllowed = $true
            DeploymentHostNames = @('new-01'); DeploymentIntent = @{ Name = 'first'; HostNames = @('new-01') }
            NextBatchAuthorization = @{ Id = 'next'; ExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(5).ToString('o') }
        }
        switch ($Blocker) {
            'health' { $global:shrSimulation.Readiness.SafeToProceed = $false }
            'missing-registration' { $global:shrSimulation.Hosts = @($global:shrSimulation.Hosts[0..1]) }
            'running-deployment' {
                $global:shrSimulation.RunningDeployments[0] = @(
                    [PSCustomObject]@{ DeploymentName = 'first'; SessionHostNames = @('new-01') }
                )
            }
            'expired-authorization' { $context.NextBatchAuthorization.ExpiresUtc = [DateTimeOffset]::UtcNow.AddMinutes(-1).ToString('o') }
            'scaling-handoff' { $newHost.Tags.ScalingPlanExclusion = 'SessionHostReplacer' }
            'pending-cleanup' { $context.CleanupIntent = @{ Hosts = @(@{ SessionHostName = 'old' }) } }
        }
        Mock Remove-SessionHosts {
            [PSCustomObject]@{ SuccessfulDeletions = @(); SuccessfulShutdowns = @(); FailedDeletions = @() }
        }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult @{ Completed = $false }
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $context.BatchNumber | Should -Be 1
        $context.LastBatchAuthorizationId | Should -BeNullOrEmpty
        $context.DeploymentIntent.Name | Should -Be 'first'
    }

    It 'does not report completion when exact-image validation prevents scaling handoff' {
        Mock Test-SessionHostScalingRelease { $false }
        $global:shrSimulation.Hosts | ForEach-Object {
            $_.ImageVersion = '2.0.0'
            $_.Tags.ScalingPlanExclusion = 'SessionHostReplacer'
        }
        $global:shrSimulation.Readiness.SafeToProceed = $true
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0; PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @(); TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 0; TotalFleetSessionHostsToReplace = 0
        }
        $context = @{
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @('avd-01'); BatchDeploymentLimit = 1
        }
        $result = @{ Completed = $false }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult $result
        $result.Completed | Should -Be $false
        $global:shrSimulation.Hosts[0].Tags.ScalingPlanExclusion | Should -Be 'SessionHostReplacer'
    }

    It 'does not start a new queued DeleteFirst batch during Peak' {
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.ScalingPlanTarget = [PSCustomObject]@{
            Source = 'ScalingPlan'; Phase = 'Peak'; ScalingPlanName = 'scaling'; CapacityPercentage = 50
        }
        $context = @{ Id = 'operation'; Image = $null; BatchHostNames = $null }
        Mock Save-ShrContinuationCheckpoint {}
        $result = @{ Completed = $false }
        & $runPath -Timer ([PSCustomObject]@{ IsPastDue = $false }) `
            -ContinuationContext $context -CycleResult $result
        $result.Completed | Should -Be $true
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $context.BatchHostNames | Should -BeNullOrEmpty
    }

    It 'SideBySide recovers a ghost despite image cooldown and retries the same name after cleanup failure' {
        $ghost = $global:shrSimulation.Hosts[0]
        $ghost.IsUnavailable = $true
        $ghost.ImageVersion = $null
        $global:shrSimulation.Hosts[1].ImageVersion = '2.0.0'
        $global:shrSettings.ReplaceSessionHostOnNewImageVersionDelayDays = 9999
        $global:shrSimulation.FailPreflightRuns = @(1)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @('avd-02')
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 1
        }

        $failure = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $failure = $_ }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Exception.Message | Should -Match 'Required directory cleanup failed'
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        ($global:shrSimulation.DeploymentState.PendingHostMappings | ConvertFrom-Json).'avd-01'.ResourceId |
            Should -Be $ghost.ResourceId

        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01')
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        ($global:shrSimulation.DeploymentState.PendingHostMappings | ConvertFrom-Json).'avd-01'.ResourceId |
            Should -Be $ghost.ResourceId
    }

    It 'DeleteFirst does not clear a ghost recovery mapping or delete another host' {
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.Hosts[0].IsUnavailable = $true
        $global:shrSimulation.Hosts[0].ImageVersion = $null
        $global:shrSimulation.DeploymentState.PendingHostMappings = '{"avd-01":{"VMName":"avd-01","ResourceId":"/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-01"}}'
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @('avd-02')
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 1
        }
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01')
        $global:shrSimulation.VerificationCalls[0].Names | Should -Be @('avd-01')
    }

    It 'DeleteFirst fills an administrator-deleted slot with required directory cleanup and no deletion of surviving hosts' {
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.SessionHostParameters.IdentitySolution = 'EntraId'
        $global:shrSettings.SessionHostParameters.IntuneEnrollment = $true
        $global:shrSimulation.Hosts = @(New-OrchestrationTestHost -Name avd-02 -ImageVersion '2.0.0')
        $global:shrSimulation.DeploymentState.TargetSessionHostCount = 0
        $global:shrSimulation.AllocatedNames = @('avd-01')
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @('avd-02')
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 0
        }
        $global:shrSimulation.FailPreflightRuns = @(1)
        $failure = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $failure = $_ }
        $failure | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0

        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01')
        $global:shrSimulation.DeploymentCalls[0].WaitForVMDeletion | Should -Be $false
        $global:shrSimulation.DirectoryCleanupCalls.Count | Should -Be 1
        $global:shrSimulation.DirectoryCleanupCalls[0].Name | Should -Be 'avd-01'
        $global:shrSimulation.VerificationCalls.Count | Should -Be 1
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
    }

    It 'SideBySide performs no deployment or deletion when ghost recovery cannot be checkpointed' {
        $global:shrSimulation.Hosts[0].IsUnavailable = $true
        $global:shrSimulation.FailRequiredSave = $true
        $failure = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $failure = $_ }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Exception.Message | Should -Match 'state write failure'
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DirectoryCleanupCalls.Count | Should -Be 0
    }

    It 'SideBySide fails closed on unreadable recovery state with progressive batching disabled' {
        $global:shrSimulation.DeploymentState.LastStatus = 'Error'
        $failure = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $failure = $_ }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Exception.Message | Should -Match 'recovery state could not be read'
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
    }

    It 'SideBySide waits for live AVD registration after ARM succeeds without redeploying or deleting' {
        $global:shrSimulation.DeploymentState.LastDeploymentName = 'deployment-previous'
        $global:shrSimulation.DeploymentState.PendingHostMappings = '{"avd-03":{"ResourceId":"/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-03"}}'
        $global:shrSimulation.Context = @{
            Id = 'accepted-deployment'
            Image = @{ Definition = $global:shrSimulation.LatestImage.Definition; Version = '2.0.0'; Date = '2026-09-01T00:00:00Z' }
            BatchHostNames = @('avd-01')
            BatchDeploymentLimit = 1
            DeploymentIntent = @{ Name = 'deployment-previous'; HostNames = @('avd-03') }
            DeploymentHostNames = @('avd-03')
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 1
            SessionHostsPendingDelete = @($global:shrSimulation.Hosts[0])
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 1
        }
        $global:shrSimulation.DeploymentStatuses[1] = [PSCustomObject]@{
            Succeeded = $true; Failed = $false; Running = $false; ProvisioningState = 'Succeeded'
        }
        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.VerificationCalls.Count | Should -Be 0
        $global:shrSimulation.CycleResult.Completed | Should -Be $false
        $global:shrSimulation.Context.DeploymentIntent.Name | Should -Be 'deployment-previous'
        ($global:shrSimulation.DeploymentState.PendingHostMappings | ConvertFrom-Json).'avd-03'.ResourceId |
            Should -Not -BeNullOrEmpty
    }

    It 'does not resolve a pending name against a live registration for a different VM' {
        $global:shrSimulation.DeploymentState.PendingHostMappings = '{"avd-01":{"ResourceId":"/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-01"}}'
        $global:shrSimulation.Hosts[0].ResourceId = '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-99'
        $failure = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $failure = $_ }
        $failure | Should -Not -BeNullOrEmpty
        $failure.Exception.Message | Should -Match 'different VM resource ID'
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DirectoryCleanupCalls.Count | Should -Be 0
    }

    It 'passes the default production exclusion policy to image selection' {
        Invoke-OrchestrationCycle -RunNumber 1
        Assert-MockCalled Get-LatestImageVersion -Times 1 -Exactly -Scope It -ParameterFilter {
            $IncludeExcludedImageVersions -eq $false
        }
    }

    It 'passes an explicitly enabled pilot exclusion policy to image selection' {
        $global:shrSettings.IncludeExcludedImageVersions = $true
        Invoke-OrchestrationCycle -RunNumber 1
        Assert-MockCalled Get-LatestImageVersion -Times 1 -Exactly -Scope It -ParameterFilter {
            $IncludeExcludedImageVersions -eq $true
        }
    }

    It 'SideBySide retries a failed deployment and never removes old hosts before replacements are ready' {
        $oldHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.FailDeploymentRuns = @(1)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @($oldHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $caughtError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $caughtError = $_ }
        if ($global:shrSimulation.DeploymentCalls.Count -eq 0) {
            throw "Deployment boundary was not reached. Error: $caughtError Logs: $($global:shrSimulation.Logs -join ' | ')"
        }
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $caughtError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0

        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 2
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0

        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $oldHosts
            ExistingSessionHostNames = @($oldHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }
        $global:shrSimulation.Readiness = [PSCustomObject]@{
            TotalNewHosts = 2
            AvailableCount = 1
            AvailablePercentage = 50
            SafeToProceed = $false
            Message = 'Only one replacement is ready'
        }

        Invoke-OrchestrationCycle -RunNumber 3
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0

        $global:shrSimulation.Readiness = [PSCustomObject]@{
            TotalNewHosts = 2
            AvailableCount = 2
            AvailablePercentage = 100
            SafeToProceed = $true
            Message = 'All replacements are ready'
        }

        Invoke-OrchestrationCycle -RunNumber 4
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeletionCalls[0].Names | Should -Be @('avd-01', 'avd-02')
    }

    It 'SideBySide walks through readiness, final safety, and removal during Peak' {
        $oldHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.ScalingPlanTarget = [PSCustomObject]@{
            CapacityPercentage = 100
            ScalingPlanName = 'weekday'
            ScheduleName = 'weekday'
            Phase = 'Peak'
            Source = 'ScalingPlan'
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $oldHosts
            ExistingSessionHostNames = @($oldHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }
        $global:shrSimulation.Readiness = [PSCustomObject]@{
            TotalNewHosts = 2
            AvailableCount = 2
            AvailablePercentage = 100
            SafeToProceed = $true
            Message = 'Peak replacement capacity is online'
        }

        Invoke-OrchestrationCycle -RunNumber 1

        $global:shrSimulation.DeletionSafetyCalls.Count | Should -Be 1
        $global:shrSimulation.DeletionSafetyCalls[0].ReplacementMode | Should -Be 'SideBySide'
        $global:shrSimulation.DeletionSafetyCalls[0].Phase | Should -Be 'Peak'
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeletionCalls[0].Names | Should -Be @('avd-01', 'avd-02')
        @($global:shrSimulation.Logs | Where-Object {
            $_ -like 'DeleteFirst destructive replacement is frozen*'
        }).Count | Should -Be 0
    }

    It 'DeleteFirst does not start a new destructive batch during the pre-RampUp freeze' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.ScalingPlanTarget = [PSCustomObject]@{
            CapacityPercentage = 50
            ScalingPlanName = 'weekday'
            ScheduleName = 'weekday'
            Phase = 'OffPeak->RampUp (look-ahead)'
            Source = 'ScalingPlan'
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = @($global:shrSimulation.Hosts)
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 1

        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
    }

    It 'MaintenanceWindow performs no destructive work before the one-time window' {
            $global:shrSimulation.Mode = 'DeleteFirst'
            $global:shrSettings.ReplacementMode = 'DeleteFirst'
            $global:shrSettings.MaintenanceRequest = @{
                requestId = '11111111-1111-1111-1111-111111111111'
                approvedImageVersion = '2.0.0'
                scheduledDateTimeUtc = [datetime]::UtcNow.AddHours(2).ToString('o')
                windowDurationMinutes = 240
                maxVmsRemoved = 1
                logOffDelayMinutes = 15
                logOffMessage = 'Save your work.'
                forceSignOut = $true
                allowFullPoolOutage = $false
            } | ConvertTo-Json -Compress
            $global:shrSimulation.Plan = [PSCustomObject]@{
                PossibleDeploymentsCount = 1
                PossibleSessionHostDeleteCount = 1
                SessionHostsPendingDelete = @($global:shrSimulation.Hosts[0])
                ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
                TargetSessionHostCount = 2
                TotalSessionHostsToReplace = 1
            }

            Invoke-OrchestrationCycle -RunNumber 1

            $global:shrSimulation.DeletionCalls.Count | Should -Be 0
            $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
            $global:shrSimulation.DeploymentState.ActiveMaintenanceRequestId | Should -Be ''
            $global:shrSimulation.DeploymentState.CompletedMaintenanceRequestId | Should -Be ''
        }

    It 'rejects a maintenance request on a SideBySide replacer' {
        $global:shrSettings.ReplacementMode = 'SideBySide'
        $global:shrSettings.MaintenanceRequest = @{
            requestId = '55555555-5555-5555-5555-555555555555'
            approvedImageVersion = '2.0.0'
            scheduledDateTimeUtc = [datetime]::UtcNow.AddMinutes(-5).ToString('o')
            windowDurationMinutes = 240
            maxVmsRemoved = 1
            logOffDelayMinutes = 15
            logOffMessage = 'Save your work.'
            forceSignOut = $true
            allowFullPoolOutage = $false
        } | ConvertTo-Json -Compress

        $caughtError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $caughtError = $_ }
        $caughtError.Exception.Message |
            Should -Be "Maintenance override requires configured ReplacementMode DeleteFirst. Found 'SideBySide'."
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
    }

    It 'limits pending DeleteFirst recovery without deleting more hosts or dropping mappings' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.ReplicaLimit = 20
        $global:shrSimulation.Hosts = @()
        $mappings = @{}
        foreach ($index in 1..21) {
            $name = 'avd-{0:d2}' -f $index
            $mappings[$name] = @{
                VMName = $name
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/$name"
            }
        }
        $global:shrSimulation.DeploymentState.PendingHostMappings = $mappings | ConvertTo-Json -Compress
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 21
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 21
            TotalSessionHostsToReplace = 21
        }

        Invoke-OrchestrationCycle -RunNumber 1

        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].Count | Should -Be 20
        @((($global:shrSimulation.DeploymentState.PendingHostMappings |
            ConvertFrom-Json).PSObject.Properties.Name)).Count | Should -Be 21
        Assert-MockCalled Deploy-SessionHosts -Times 1 -Exactly -Scope It -ParameterFilter {
            $ImageReplicaDeploymentLimit -eq 20 -and $NewSessionHostsCount -eq 20
        }
    }

    It 'scheduled maintenance suspends new DeleteFirst batches but allows pending recovery' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.MaintenanceRequest = @{
            requestId = '44444444-4444-4444-4444-444444444444'
            approvedImageVersion = '2.0.0'
            scheduledDateTimeUtc = [datetime]::UtcNow.AddHours(2).ToString('o')
            windowDurationMinutes = 240
            maxVmsRemoved = 1
            logOffDelayMinutes = 15
            logOffMessage = 'Save your work.'
            forceSignOut = $true
            allowFullPoolOutage = $false
        } | ConvertTo-Json -Compress
        $global:shrSimulation.Hosts = @()
        $global:shrSimulation.DeploymentState.PendingHostMappings = @{
            'avd-01' = @{
                VMName = 'avd-01'
                ResourceId = '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-01'
            }
        } | ConvertTo-Json -Compress
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 1
            TotalSessionHostsToReplace = 1
        }

        Invoke-OrchestrationCycle -RunNumber 1

        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01')
        $global:shrSimulation.DeploymentState.ActiveMaintenanceRequestId | Should -Be ''
    }

    It 'MaintenanceWindow replaces a one-host pool only with explicit full-outage authorization' {
            $global:shrSimulation.Mode = 'MaintenanceWindow'
            $global:shrSettings.ReplacementMode = 'DeleteFirst'
            $global:shrSettings.TargetSessionHostCount = 1
            $global:shrSimulation.Hosts = @(New-OrchestrationTestHost -Name 'avd-01')
            $global:shrSimulation.ScalingPlanTarget = [PSCustomObject]@{
                CapacityPercentage = $null
                ScalingPlanName = 'disabled-plan'
                ScheduleName = $null
                Phase = $null
                Source = 'Disabled'
            }
            $global:shrSimulation.Plan = [PSCustomObject]@{
                PossibleDeploymentsCount = 1
                PossibleSessionHostDeleteCount = 1
                SessionHostsPendingDelete = @($global:shrSimulation.Hosts)
                ExistingSessionHostNames = @('avd-01')
                TargetSessionHostCount = 1
                TotalSessionHostsToReplace = 1
            }
            $global:shrSettings.MaintenanceRequest = @{
                requestId = '22222222-2222-2222-2222-222222222222'
                approvedImageVersion = '2.0.0'
                scheduledDateTimeUtc = [datetime]::UtcNow.AddMinutes(-5).ToString('o')
                windowDurationMinutes = 240
                maxVmsRemoved = 1
                logOffDelayMinutes = 0
                logOffMessage = 'Save your work.'
                forceSignOut = $true
                allowFullPoolOutage = $true
            } | ConvertTo-Json -Compress

            Invoke-OrchestrationCycle -RunNumber 1

            Assert-MockCalled Get-ScalingPlanCurrentTarget -Times 1 -Exactly -Scope It -ParameterFilter {
                -not $RepairExclusionTag
            }
            $global:shrSimulation.DeletionCalls.Count | Should -Be 1
            $global:shrSimulation.DeletionCalls[0].Names | Should -Be @('avd-01')
            $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
            $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01')
            $global:shrSimulation.DeploymentState.ActiveMaintenanceRequestId |
                Should -Be '22222222-2222-2222-2222-222222222222'
    }

    It 'resumes the configured mode after a maintenance request completes' {
        $requestId = '33333333-3333-3333-3333-333333333333'
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.MaintenanceRequest = @{
            requestId = $requestId
            approvedImageVersion = '2.0.0'
            scheduledDateTimeUtc = [datetime]::UtcNow.AddMinutes(-30).ToString('o')
            windowDurationMinutes = 240
            maxVmsRemoved = 1
            logOffDelayMinutes = 15
            logOffMessage = 'Save your work.'
            forceSignOut = $true
            allowFullPoolOutage = $false
        } | ConvertTo-Json -Compress
        $global:shrSimulation.DeploymentState.CompletedMaintenanceRequestId = $requestId
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 1
            PossibleSessionHostDeleteCount = 1
            SessionHostsPendingDelete = @($global:shrSimulation.Hosts[0])
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 1
        }

        Invoke-OrchestrationCycle -RunNumber 1

        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01')
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
    }

    It 'blocks maintenance while a shutdown-retention VM exists' {
        $global:shrSimulation.Mode = 'MaintenanceWindow'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.Hosts[0].Tags = @{
            AutoReplaceShutdownTimestamp = '2026-10-01T00:00:00Z'
        }
        $global:shrSettings.MaintenanceRequest = @{
            requestId = '66666666-6666-6666-6666-666666666666'
            approvedImageVersion = '2.0.0'
            scheduledDateTimeUtc = [datetime]::UtcNow.AddMinutes(-5).ToString('o')
            windowDurationMinutes = 240
            maxVmsRemoved = 1
            logOffDelayMinutes = 15
            logOffMessage = 'Save your work.'
            forceSignOut = $true
            allowFullPoolOutage = $false
        } | ConvertTo-Json -Compress

        $caughtError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $caughtError = $_ }
        $caughtError.Exception.Message | Should -Match 'shutdown-retention VMs exist'
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
    }

    It 'preserves nonalphabetical planner priority through pending-mapping serialization and reload' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.MaxDeletionsPerCycle = 5
        $global:shrSettings.MaxDeploymentBatchSize = 5
        $global:shrSettings.TargetSessionHostCount = 5
        $priority = @('avd-05', 'avd-02', 'avd-04', 'avd-01', 'avd-03')
        $global:shrSimulation.Hosts = @($priority | ForEach-Object { New-OrchestrationTestHost -Name $_ })
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 5; PossibleSessionHostDeleteCount = 5
            SessionHostsPendingDelete = $global:shrSimulation.Hosts
            ExistingSessionHostNames = $priority; TargetSessionHostCount = 5; TotalSessionHostsToReplace = 5
        }
        $global:shrSimulation.FailDeploymentRuns = @(1)
        { Invoke-OrchestrationCycle -RunNumber 1 } | Should -Throw
        @((($global:shrSimulation.DeploymentState.PendingHostMappings |
            ConvertFrom-Json -AsHashtable).Keys)) | Should -Be $priority
        $global:shrSimulation.Plan.PossibleSessionHostDeleteCount = 0
        $global:shrSimulation.Plan.SessionHostsPendingDelete = @()
        $global:shrSimulation.Plan.ExistingSessionHostNames = @()
        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeploymentCalls[-1].PreferredNames | Should -Be $priority
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
    }

    It 'does not record a normal cleanup continuation yield as a progressive deployment failure' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2; PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $global:shrSimulation.Hosts
            ExistingSessionHostNames = @('avd-01', 'avd-02')
            TargetSessionHostCount = 2; TotalSessionHostsToReplace = 2
        }
        Mock Get-ShrWorkerState { @{ Id = 'cleanup-test' } }
        Mock Deploy-SessionHosts {
            $global:shrSimulation.BeforeYield = $global:shrSimulation.DeploymentState |
                ConvertTo-Json -Depth 20 | ConvertFrom-Json
            throw [TimeoutException]::new('VM cleanup is pending')
        }
        { Invoke-OrchestrationCycle -RunNumber 1 } | Should -Throw -ExpectedMessage '*VM cleanup is pending*'
        foreach ($field in @('ConsecutiveSuccesses', 'CurrentPercentage', 'LastStatus', 'LastDeploymentName')) {
            $global:shrSimulation.DeploymentState.$field | Should -Be $global:shrSimulation.BeforeYield.$field
        }
    }

    It 'DeleteFirst recovers an empty pool, retries only unresolved names, and performs no further deletion' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.FailDeploymentRuns = @(1)
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $caughtError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $caughtError = $_ }
        if ($global:shrSimulation.DeploymentCalls.Count -eq 0) {
            throw "Deployment boundary was not reached. Error: $caughtError Logs: $($global:shrSimulation.Logs -join ' | ')"
        }
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $caughtError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.Hosts.Count | Should -Be 0
        ($global:shrSimulation.DeploymentState.PendingHostMappings | ConvertFrom-Json).PSObject.Properties.Name.Count | Should -Be 2

        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }
        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[-1].PreferredNames | Should -Be @('avd-01', 'avd-02')

        $global:shrSimulation.Hosts += New-OrchestrationTestHost -Name 'avd-01' -ImageVersion '2.0.0'
        $global:shrSimulation.Plan.PossibleDeploymentsCount = 1
        Invoke-OrchestrationCycle -RunNumber 3
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[-1].PreferredNames | Should -Be @('avd-02')

        $global:shrSimulation.Hosts += New-OrchestrationTestHost -Name 'avd-02' -ImageVersion '2.0.0'
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 0
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @('avd-01', 'avd-02')
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 0
        }
        Invoke-OrchestrationCycle -RunNumber 4
        $global:shrSimulation.DeploymentState.PendingHostMappings | Should -Be '{}'
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
    }

    It 'DeleteFirst cleans up an asynchronously failed deployment and retries the exact unresolved hosts without deleting again' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentState.LastDeploymentName | Should -Be 'deployment-1'
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1

        $global:shrSimulation.DeploymentStatuses[2] = 'Failed'
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.CleanupCalls.Count | Should -Be 1
        $global:shrSimulation.CleanupCalls[0].DeploymentName | Should -Be 'deployment-1'
        $global:shrSimulation.CleanupCalls[0].SessionHostNames | Should -Be @('avd-01', 'avd-02')
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 2
        $global:shrSimulation.DeploymentCalls[-1].PreferredNames | Should -Be @('avd-01', 'avd-02')
        $global:shrSimulation.DeploymentState.PendingHostMappings | Should -Not -Be '{}'
    }

    It 'DeleteFirst does not redeploy after asynchronous failure until orphan cleanup succeeds' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentStatuses[2] = 'Failed'
        $global:shrSimulation.FailCleanupRuns = @(2)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $cleanupError = $null
        try { Invoke-OrchestrationCycle -RunNumber 2 } catch { $cleanupError = $_ }
        $cleanupError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.CleanupCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentState.LastDeploymentName | Should -Be 'deployment-1'

        $global:shrSimulation.DeploymentStatuses[3] = 'Failed'
        Invoke-OrchestrationCycle -RunNumber 3
        $global:shrSimulation.CleanupCalls.Count | Should -Be 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 2
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
    }

    It 'DeleteFirst does not submit or delete again while the previous deployment remains running' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentState.LastDeploymentName | Should -Be 'deployment-1'

        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }
        $global:shrSimulation.DeploymentStatuses[2] = 'Running'
        $global:shrSimulation.DeploymentStatuses[3] = 'Running'

        Invoke-OrchestrationCycle -RunNumber 2
        Invoke-OrchestrationCycle -RunNumber 3

        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentState.LastDeploymentName | Should -Be 'deployment-1'
    }

    It 'DeleteFirst does not clean up or redeploy hosts after ARM succeeds while AVD registration is pending' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $global:shrSettings.RemoveEntraDevice = $true
        $global:shrSettings.RemoveIntuneDevice = $true
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 1
        $global:shrSimulation.DeploymentStatuses[2] = 'Succeeded'
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 2

        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        @($global:shrSimulation.DirectoryCleanupCalls | Where-Object Run -eq 2).Count | Should -Be 0
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
    }

    It 'DeleteFirst discovers an accepted deployment after caller interruption and does not submit or delete again' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.AcceptedButThrowRuns = @(1)
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $submissionError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $submissionError = $_ }
        $submissionError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentState.LastDeploymentName | Should -Be ''

        $global:shrSimulation.RunningDeployments[2] = @(
            [PSCustomObject]@{
                DeploymentName = 'deployment-accepted'
                SessionHostNames = @('avd-01', 'avd-02')
                Timestamp = [datetime]'2026-09-20T00:00:00Z'
                Status = 'Running'
            }
        )
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        Invoke-OrchestrationCycle -RunNumber 2
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentState.PendingHostMappings | Should -Not -Be '{}'
    }

    It 'DeleteFirst recovers when the function is interrupted after host removal and before deployment submission' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.InterruptAfterDeletionRuns = @(1)
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $interruptionError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $interruptionError = $_ }
        $interruptionError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
        $global:shrSimulation.Hosts.Count | Should -Be 0
        $global:shrSimulation.DeploymentState.PendingHostMappings | Should -Not -Be '{}'

        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }
        Invoke-OrchestrationCycle -RunNumber 2

        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01', 'avd-02')
    }

    It 'DeleteFirst blocks hostname reuse when host registration is removed but the old VM still exists' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.InterruptAfterDeletionRuns = @(1)
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.VerificationResults[2] = [PSCustomObject]@{
            TotalHosts = 2
            VMsConfirmed = 1
            EntraIDConfirmed = 2
            IntuneConfirmed = 2
            IncompleteHosts = @(
                [PSCustomObject]@{
                    Name = 'avd-02'
                    VMConfirmed = $false
                    EntraIDConfirmed = $true
                    IntuneConfirmed = $true
                }
            )
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        try { Invoke-OrchestrationCycle -RunNumber 1 } catch {}
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $recoveryError = $null
        try { Invoke-OrchestrationCycle -RunNumber 2 } catch { $recoveryError = $_ }

        $recoveryError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.VerificationCalls.Count | Should -Be 1
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
    }

    It 'DeleteFirst does not duplicate an accepted deployment when its state save fails and replacement VMs exist' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.EnableProgressiveScaleUp = $true
        $global:shrSimulation.FailPostDeploymentSaveRuns = @(1)
        $initialHosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $stateSaveError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $stateSaveError = $_ }
        $stateSaveError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentState.LastDeploymentName | Should -Be ''
        $global:shrSimulation.DeploymentState.PendingHostMappings | Should -Not -Be '{}'

        $global:shrSimulation.VerificationResults[2] = [PSCustomObject]@{
            TotalHosts = 2
            VMsConfirmed = 0
            EntraIDConfirmed = 2
            IntuneConfirmed = 2
            IncompleteHosts = @(
                [PSCustomObject]@{ Name = 'avd-01'; VMConfirmed = $false; EntraIDConfirmed = $true; IntuneConfirmed = $true }
                [PSCustomObject]@{ Name = 'avd-02'; VMConfirmed = $false; EntraIDConfirmed = $true; IntuneConfirmed = $true }
            )
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $recoveryError = $null
        try { Invoke-OrchestrationCycle -RunNumber 2 } catch { $recoveryError = $_ }
        $recoveryError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
    }

    It 'DeleteFirst rechecks partial directory cleanup and blocks hostname reuse until all systems confirm deletion' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSettings.RemoveEntraDevice = $true
        $global:shrSettings.RemoveIntuneDevice = $true
        $initialHosts = @($global:shrSimulation.Hosts)
        $partialResult = [PSCustomObject]@{
            TotalHosts = 2
            VMsConfirmed = 2
            EntraIDConfirmed = 2
            IntuneConfirmed = 1
            IncompleteHosts = @(
                [PSCustomObject]@{
                    Name = 'avd-02'
                    VMConfirmed = $true
                    EntraIDConfirmed = $true
                    IntuneConfirmed = $false
                }
            )
        }
        $global:shrSimulation.VerificationResults[1] = $partialResult
        $global:shrSimulation.VerificationResults[2] = $partialResult
        $global:shrSimulation.VerificationResults[3] = [PSCustomObject]@{
            TotalHosts = 2
            VMsConfirmed = 2
            EntraIDConfirmed = 2
            IntuneConfirmed = 2
            IncompleteHosts = @()
        }
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $initialHosts
            ExistingSessionHostNames = @($initialHosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $firstError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $firstError = $_ }
        $firstError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0

        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 0
            SessionHostsPendingDelete = @()
            ExistingSessionHostNames = @()
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }
        $secondError = $null
        try { Invoke-OrchestrationCycle -RunNumber 2 } catch { $secondError = $_ }
        $secondError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.VerificationCalls.Count | Should -Be 2
        @($global:shrSimulation.DirectoryCleanupCalls | Where-Object Run -eq 2).Count | Should -Be 2
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0

        Invoke-OrchestrationCycle -RunNumber 3
        $global:shrSimulation.VerificationCalls.Count | Should -Be 3
        $global:shrSimulation.DeletionCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 1
        $global:shrSimulation.DeploymentCalls[0].PreferredNames | Should -Be @('avd-01', 'avd-02')
    }

    It 'DeleteFirst performs no destructive operation when the recovery checkpoint cannot be saved' {
        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.FailRequiredSave = $true
        $hosts = @($global:shrSimulation.Hosts)
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = $hosts
            ExistingSessionHostNames = @($hosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $caughtError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $caughtError = $_ }
        if (@($global:shrSimulation.SaveCalls | Where-Object Required).Count -eq 0) {
            throw "Required save boundary was not reached. Error: $caughtError Logs: $($global:shrSimulation.Logs -join ' | ')"
        }
        @($global:shrSimulation.SaveCalls | Where-Object Required).Count | Should -Be 1
        $caughtError | Should -Not -BeNullOrEmpty
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
    }

    It 'DeleteFirst fails closed when pending recovery mappings are invalid: <Value>' -TestCases @(
        @{ Value = '{invalid-json' }
        @{ Value = '[]' }
    ) {
        param ($Value)

        $global:shrSimulation.Mode = 'DeleteFirst'
        $global:shrSettings.ReplacementMode = 'DeleteFirst'
        $global:shrSimulation.DeploymentState.PendingHostMappings = $Value
        $global:shrSimulation.Plan = [PSCustomObject]@{
            PossibleDeploymentsCount = 2
            PossibleSessionHostDeleteCount = 2
            SessionHostsPendingDelete = @($global:shrSimulation.Hosts)
            ExistingSessionHostNames = @($global:shrSimulation.Hosts.SessionHostName)
            TargetSessionHostCount = 2
            TotalSessionHostsToReplace = 2
        }

        $caughtError = $null
        try { Invoke-OrchestrationCycle -RunNumber 1 } catch { $caughtError = $_ }
        if (-not $caughtError) {
            throw "Malformed recovery state did not fail closed. Mode: $($global:shrSettings.ReplacementMode) State: $($global:shrSimulation.DeploymentState.PendingHostMappings) Logs: $($global:shrSimulation.Logs -join ' | ')"
        }
        $global:shrSimulation.DeletionCalls.Count | Should -Be 0
        $global:shrSimulation.DeploymentCalls.Count | Should -Be 0
    }
}
