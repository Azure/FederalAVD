BeforeAll {
    $ErrorActionPreference = 'Stop'
    $repoRoot = Split-Path -Path $PSScriptRoot -Parent
    $optimizerPath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\scripts\Optimize-AVDImage.ps1'
    $optimizerReadmePath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\scripts\README.md'
    $imageBuildReadmePath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\README.md'
    $imageBuildGuidePath = Join-Path -Path $repoRoot -ChildPath 'docs\solutions\image-build\plan.md'
    $sysprepPath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\scripts\Invoke-Sysprep.ps1'
    $generalizeVmPath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\modules\generalizeVm.bicep'
    $oneDriveArtifactPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\artifacts\Configure-OneDrivePolicy'
    $oneDriveScriptPath = Join-Path -Path $oneDriveArtifactPath -ChildPath 'Configure-OneDrivePolicy.ps1'
    $oneDriveReadmePath = Join-Path -Path $oneDriveArtifactPath -ChildPath 'README.md'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $bicepPath = Join-Path $repoRoot 'deployments\imageBuild\imageBuild.bicep'
    $armPath = Join-Path $repoRoot 'deployments\imageBuild\imageBuild.json'
    $formPath = Join-Path $repoRoot 'deployments\imageBuild\uiFormDefinition.json'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $cleanupScriptPath = Join-Path $repoRoot 'deployments\imageBuild\scripts\Remove-ImageBuildResources.ps1'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $restartScriptPath = Join-Path $repoRoot 'deployments\imageBuild\scripts\Restart-Vm.ps1'
    $customizeModulePath = Join-Path $repoRoot 'deployments\imageBuild\modules\customizeImage.bicep'
    function New-TestVmInstanceView {
        param (
            [string]$PowerState,
            [string]$AgentState
        )

        [pscustomobject]@{
            statuses = @(
                [pscustomobject]@{ code = $PowerState }
            )
            vmAgent = [pscustomobject]@{
                statuses = @(
                    [pscustomobject]@{ code = $AgentState }
                )
            }
        }
    }
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $cleanupRunCommandsScriptPath = Join-Path $repoRoot 'deployments\imageBuild\scripts\Remove-ImageBuildRunCommands.ps1'
    $batchModulePath = Join-Path $repoRoot 'deployments\imageBuild\modules\applyCustomizationsBatch.bicep'
    $customizeModulePath = Join-Path $repoRoot 'deployments\imageBuild\modules\customizeImage.bicep'
}

Describe 'Image Build existing definition feature handling' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
        $source = Get-Content -LiteralPath $bicepPath -Raw
        $featureDeclarations = [regex]::Match($source, '(?ms)^var existingImageDefinitionFeatures = .*?(?=\r?\n\r?\nvar galleryImageDefinitionHyperVGeneration)').Value
        $securityDeclaration = [regex]::Match($source, '(?ms)^var effectiveGalleryImageDefinitionSecurityType = .*?(?=\r?\nvar effectiveGalleryImageDefinitionSku)').Value
        $vmFeatureDeclarations = [regex]::Match($source, '(?ms)^var vmAcceleratedNetworking = .*?(?=\r?\n\r?\n// \* Prerequisite)').Value
        $hibernationExpression = [regex]::Match($source, '(?ms)hibernationEnabled: (?<expression>.*?)\r?\n\s+location:').Groups['expression'].Value
        $versionDeclaration = [regex]::Match($source, '(?ms)^var imageVersionName = .*?(?=\r?\n\r?\nvar defaultLocalImageVersionTargetRegions)').Value
        foreach ($expression in @($featureDeclarations, $securityDeclaration, $vmFeatureDeclarations, $hibernationExpression, $versionDeclaration)) {
            if ([string]::IsNullOrWhiteSpace($expression)) { throw 'Image Build feature or version expression not found.' }
        }
    }

    It 'evaluates existing features and custom version with a <Definition> definition' -TestCases @(
        @{ Definition = 'populated'; Features = "features: [{ name: 'SecurityType', value: 'TrustedLaunch' }, { name: 'IsAcceleratedNetworkSupported', value: 'True' }, { name: 'DiskControllerTypes', value: 'SCSI, NVMe' }, { name: 'IsHibernateSupported', value: 'True' }]"; Minor = 2; Count = 4; Security = 'TrustedLaunch'; Accelerated = $true; Controller = 'NVMe'; Hibernation = $true; Version = '1.2.3' }
        @{ Definition = 'without features'; Features = ''; Minor = -1; Count = 0; Security = 'Standard'; Accelerated = $false; Controller = 'SCSI'; Hibernation = $false; Version = '2026.1226.0001' }
    ) {
        param($Features, $Minor, $Count, $Security, $Accelerated, $Controller, $Hibernation, $Version)
        $fixture = Join-Path $TestDrive 'image-build-features.bicep'
        [IO.File]::WriteAllLines($fixture, @(
            "targetScope = 'local'"
            "var imageDefinitionResourceId = 'existing'"
            "var existingImageDefinition = { properties: { $Features } }"
            "var normalizedImageDefinitionSecurityType = 'Standard'"
            'var imageDefinitionIsHibernateSupported = false'
            'var imageDefinitionIsAcceleratedNetworkSupported = false'
            'var imageDefinitionIsHigherStoragePerformanceSupported = false'
            $featureDeclarations
            $securityDeclaration
            $vmFeatureDeclarations
            "var autoImageVersionName = '2026.1226.0001'"
            'var imageMajorVersion = 1'
            "var imageMinorVersion = $Minor"
            'var imagePatch = 3'
            $versionDeclaration
            "output encodedResults string = base64(string({ features: imageDefinitionFeatures, security: effectiveGalleryImageDefinitionSecurityType, accelerated: vmAcceleratedNetworking, controller: vmDiskControllerType, hibernation: $hibernationExpression, version: imageVersionName }))"
        ))
        $result = Invoke-TestNamingVectors -TemplateFile $fixture
        @($result.features.value).Count | Should -Be $Count
        if ($Count -gt 0) {
            @($result.features.value.name) | Should -Be @('SecurityType', 'IsAcceleratedNetworkSupported', 'DiskControllerTypes', 'IsHibernateSupported')
            @($result.features.value.value) | Should -Be @('TrustedLaunch', 'True', 'SCSI, NVMe', 'True')
        }
        $result.security.value | Should -Be $Security
        $result.accelerated.value | Should -Be $Accelerated
        $result.controller.value | Should -Be $Controller
        $result.hibernation.value | Should -Be $Hibernation
        $result.version.value | Should -Be $Version
    }
}

Describe 'ImageBuild script regression checks' {
    It 'validates AVD image optimization' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $optimizerPath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\scripts\Optimize-AVDImage.ps1'
        $optimizerReadmePath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\scripts\README.md'
        $imageBuildReadmePath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\README.md'
        $imageBuildGuidePath = Join-Path -Path $repoRoot -ChildPath 'docs\solutions\image-build\plan.md'
        $sysprepPath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\scripts\Invoke-Sysprep.ps1'
        $generalizeVmPath = Join-Path -Path $repoRoot -ChildPath 'deployments\imageBuild\modules\generalizeVm.bicep'
        $oneDriveArtifactPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\artifacts\Configure-OneDrivePolicy'
        $oneDriveScriptPath = Join-Path -Path $oneDriveArtifactPath -ChildPath 'Configure-OneDrivePolicy.ps1'
        $oneDriveReadmePath = Join-Path -Path $oneDriveArtifactPath -ChildPath 'README.md'

        foreach ($scriptPath in @($optimizerPath, $sysprepPath, $oneDriveScriptPath)) {
            $tokens = $null
            $parseErrors = $null
            [Management.Automation.Language.Parser]::ParseFile(
                $scriptPath,
                [ref]$tokens,
                [ref]$parseErrors
            ) | Out-Null

            if ($parseErrors.Count -gt 0) {
                throw "$(Split-Path -Path $scriptPath -Leaf) has $($parseErrors.Count) PowerShell parse error(s)."
            }
            if (Get-Content -LiteralPath $scriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
                throw "$(Split-Path -Path $scriptPath -Leaf) contains non-ASCII content."
            }
        }

        $sysprepText = Get-Content -LiteralPath $sysprepPath -Raw
        foreach ($expectedText in @(
            'Disable-SystemDriveBitLocker -TimeoutMinutes 60',
            'Disable-BitLocker -MountPoint $SystemDrive',
            "VolumeStatus -eq 'FullyDecrypted'",
            'Assert-SystemDriveDecrypted',
            'Waiting up to 30 minutes with 60-second diagnostics.',
            'Write-SysprepHeartbeat -ProcessId $Pi.dwProcessId',
            'Write-SysprepDiagnostics -ProcessId $Pi.dwProcessId',
            'Sysprep registry state: CleanupState=',
            'System32\Sysprep\Panther\setupact.log',
            'System32\Sysprep\Panther\setuperr.log',
            'Timed out after 30 minutes waiting for sysprep to complete.'
        )) {
            if (-not $sysprepText.Contains($expectedText)) {
                throw "Invoke-Sysprep.ps1 is missing required timeout diagnostics: $expectedText"
            }
        }
        if ($sysprepText.IndexOf('Write-SysprepDiagnostics -ProcessId $Pi.dwProcessId') -gt
            $sysprepText.IndexOf('throw $WaitFailureMessage')) {
            throw 'Invoke-Sysprep.ps1 must capture diagnostics before throwing a timeout or wait failure.'
        }
        if ($sysprepText.IndexOf('Disable-SystemDriveBitLocker -TimeoutMinutes 60') -gt
            $sysprepText.IndexOf('$Services =')) {
            throw 'Invoke-Sysprep.ps1 must start operating system volume decryption before service preparation.'
        }
        if ($sysprepText.LastIndexOf('Assert-SystemDriveDecrypted') -gt
            $sysprepText.IndexOf('$CreateOk = [SysprepLauncher]::CreateProcessAsUser')) {
            throw 'Invoke-Sysprep.ps1 must verify the operating system volume before creating the Sysprep process.'
        }
        $generalizeVmText = Get-Content -LiteralPath $generalizeVmPath -Raw
        if ($generalizeVmText -notmatch "resource sysprep[\s\S]*?timeoutInSeconds: 10800") {
            throw 'The Sysprep Run Command must allow enough time for operating system volume decryption and Sysprep.'
        }

        $optimizerText = Get-Content -LiteralPath $optimizerPath -Raw
        $optimizerExpectations = @(
            "[ValidateSet('None', 'NonPersistent', 'Persistent')]",
            "`$RunFullOptimization = `$OptimizationProfile -in @('NonPersistent', 'Persistent')",
            "`$RunNonPersistentSections = `$OptimizationProfile -eq 'NonPersistent'",
            "Set-Service -Name 'defragsvc' -StartupType Manual",
            "`$ssCadence = if (`$OptimizationProfile -eq 'Persistent') { 30 } else { 1 }",
            "Set-PolicyValue -Path `$ssPolicyPath -Name 'AllowStorageSenseGlobal' -Value 1",
            "Set-PolicyValue -Path `$ssPolicyPath -Name 'AllowStorageSenseTemporaryFilesCleanup' -Value 1",
            "Set-PolicyValue -Path `$ssPolicyPath -Name 'ConfigStorageSenseRecycleBinCleanupThreshold' -Value 30",
            "Set-PolicyValue -Path `$ssPolicyPath -Name 'ConfigStorageSenseDownloadsCleanupThreshold' -Value 0",
            "Set-PolicyValue -Path `$ssPolicyPath -Name 'ConfigStorageSenseCloudContentDehydrationThreshold' -Value 30",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableCloudOptimizedContent' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent' -Value 1",
            "Set-PolicyValue -Path `$searchPath -Name 'EnableDynamicContentInWSB' -Value 0"
        )
        foreach ($expectedText in $optimizerExpectations) {
            if (-not $optimizerText.Contains($expectedText)) {
                throw "Optimize-AVDImage.ps1 is missing required behavior: $expectedText"
            }
        }
        $airGappedSection = [regex]::Match(
            $optimizerText,
            '(?s)# SECTION 7 - Air-Gapped / Restricted Network Settings.*?# end if AirGapped - Section 7'
        ).Value
        foreach ($expectedText in @(
            'if (-not $RunFullOptimization) {',
            "Set-PolicyValue -Path `$airGappedSearchPath -Name 'DisableWebSearch' -Value 1",
            "Set-PolicyValue -Path `$airGappedSearchPath -Name 'ConnectedSearchUseWeb' -Value 0",
            "Set-PolicyValue -Path `$airGappedSearchPath -Name 'EnableDynamicContentInWSB' -Value 0",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableWindowsConsumerFeatures' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableCloudOptimizedContent' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DODownloadMode' -Value 99",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Maps' -Name 'AutoDownloadAndUpdateMapData' -Value 0",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Messaging' -Name 'AllowMessageSync' -Value 0",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Speech' -Name 'AllowSpeechModelUpdate' -Value 0",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice' -Name 'AllowFindMyDevice' -Value 0",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\StorageHealth' -Name 'AllowDiskHealthModelUpdates' -Value 0",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'NoCloudApplicationNotification' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Device Metadata' -Name 'PreventDeviceMetadataFromNetwork' -Value 1",
            "Set-PolicyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\CurrentVersion\Software Protection Platform' -Name 'NoGenTicket' -Value 1",
            "Set-PolicyValue -Path `$airGappedUserCloudContent -Name 'DisableWindowsSpotlightFeatures' -Value 1",
            "Set-PolicyValue -Path `$airGappedUserCloudContent -Name 'DisableTailoredExperiencesWithDiagnosticData' -Value 1"
        )) {
            if (-not $airGappedSection.Contains($expectedText)) {
                throw "Optimize-AVDImage.ps1 air-gapped mode is missing required behavior: $expectedText"
            }
        }
        if ($airGappedSection -notmatch '(?s)if \(-not \$RunNonPersistentSections\) \{\s+Set-PolicyValue .*?Windows Error Reporting.*?-Name ''Disabled''.*?-Name ''DontSendAdditionalData''') {
            throw 'Optimize-AVDImage.ps1 air-gapped mode does not avoid duplicate nonpersistent WER policy writes.'
        }
        if ($optimizerText -match "(?m)^\s*Set-PolicyValue .*?-Name 'AllowTelemetry' -Value 0") {
            throw 'Optimize-AVDImage.ps1 disables required diagnostic data used by Intune reporting.'
        }
        if ($optimizerText -match "(?m)^\s*Set-PolicyValue .*PreventNetworkTrafficPreUserSignIn") {
            throw 'Optimize-AVDImage.ps1 enables PreventNetworkTrafficPreUserSignIn, which conflicts with silent OneDrive configuration.'
        }

        $oneDriveText = Get-Content -LiteralPath $oneDriveScriptPath -Raw
        $oneDriveExpectations = @(
            '[Nullable[int]]$WarningMinDiskSpaceLimitInMB',
            '[Nullable[int]]$MinDiskSpaceLimitInMB',
            '$null -ne $MinDiskSpaceLimitInMB',
            '$null -ne $WarningMinDiskSpaceLimitInMB',
            '$MinDiskSpaceLimitInMB -gt $WarningMinDiskSpaceLimitInMB',
            "'SilentAccountConfig' -RegistryType DWORD -RegistryData 1",
            "'FilesOnDemandEnabled' -RegistryType DWORD -RegistryData 1",
            "'KFMSilentOptIn' -RegistryType String -RegistryData `$TenantID",
            "'KFMBlockOptOut' -RegistryType DWORD -RegistryData 1",
            "'WarningMinDiskSpaceLimitInMB' -RegistryType DWORD -RegistryData `$WarningMinDiskSpaceLimitInMB",
            "'MinDiskSpaceLimitInMB' -RegistryType DWORD -RegistryData `$MinDiskSpaceLimitInMB",
            "'UseShellAppRuntimeRemoteApp' -RegistryType DWORD -RegistryData (@{ Enabled = 1; Disabled = 0 }[`$RemoteAppShell])"
        )
        foreach ($expectedText in $oneDriveExpectations) {
            if (-not $oneDriveText.Contains($expectedText)) {
                throw "Configure-OneDrivePolicy.ps1 is missing required behavior: $expectedText"
            }
        }

        $vdiOptimizationGuide = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\image-build\reference-vdi-optimization.md') -Raw
        foreach ($expectedText in @('Storage cleanup', 'daily cadence', 'monthly cadence', 'defragsvc', 'Recycle Bin threshold')) {
            if (-not $vdiOptimizationGuide.Contains($expectedText)) {
                throw "The VDI optimization guide is missing required guidance: $expectedText"
            }
        }

        $imageBuildReadme = Get-Content -LiteralPath $imageBuildReadmePath -Raw
        if (-not $vdiOptimizationGuide.Contains('`defragsvc` to Manual')) {
            throw 'The VDI optimization guide does not document the Optimize Drives Manual startup type.'
        }
        if ($imageBuildReadme.Contains('Disables Superfetch/SysMain, Optimize Drives')) {
            throw 'The imageBuild README still claims that Optimize Drives is disabled.'
        }

        $imageBuildGuide = Get-Content -LiteralPath $imageBuildGuidePath -Raw
        if (-not $imageBuildGuide.Contains('[OneDrive, FSLogix, and Storage Sense](../../add-ons/fslogix-storage/plan.md#onedrive-fslogix-and-storage-sense)')) {
            throw 'The image-build guide is missing the OneDrive, FSLogix, and Storage Sense guide link.'
        }
        $oneDriveGuide = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\add-ons\fslogix-storage\plan.md') -Raw
        foreach ($expectedText in @('## OneDrive, FSLogix, and Storage Sense', '### How Profile Space Is Reclaimed', '### KFM Rollout Checklist')) {
            if (-not $oneDriveGuide.Contains($expectedText)) {
                throw "The OneDrive, FSLogix, and Storage Sense guide is missing required guidance: $expectedText"
            }
        }

        $oneDriveReadme = Get-Content -LiteralPath $oneDriveReadmePath -Raw
        foreach ($expectedText in @('Microsoft Entra', 'Files On-Demand', 'FSLogix VHD disk compaction', 'Unsynchronized local', 'WarningMinDiskSpaceLimitInMB', 'MinDiskSpaceLimitInMB')) {
            if (-not $oneDriveReadme.Contains($expectedText)) {
                throw "The OneDrive KFM README is missing required guidance: $expectedText"
            }
        }
        foreach ($staleText in @('Connect-AzureAD', 'Update-LocalGPOTextFile', 'teams-on-avd', 'Files stored in OneDrive, not in FSLogix profile')) {
            if ($oneDriveReadme.Contains($staleText)) {
                throw "The OneDrive KFM README contains stale or inaccurate guidance: $staleText"
            }
        }
    }
}






Describe 'OneDrive organization policy configuration' {
    BeforeAll {
        $tokens = $null
        $parseErrors = $null
        $oneDriveAst = [Management.Automation.Language.Parser]::ParseFile(
            $oneDriveScriptPath, [ref]$tokens, [ref]$parseErrors
        )
        $definitions = $oneDriveAst.FindAll({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst]
        }, $false)
        foreach ($definition in $definitions) {
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        function Set-ItemProperty {
            [CmdletBinding()]
            param($Path, $Name, $Value, $Type, [switch]$Force)
            throw 'Live registry writes are forbidden in OneDrive policy tests.'
        }
        $configuration = $oneDriveAst.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.IfStatementAst] -and
            $_.Extent.Text.StartsWith('If ($TenantID -and')
        }
        $configurePolicy = [scriptblock]::Create($configuration.Extent.Text)
        $remoteAppConfiguration = $oneDriveAst.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.IfStatementAst] -and
            $_.Extent.Text.StartsWith("If (`$RemoteAppShell -ne 'Unchanged')")
        }
        $configureRemoteApp = [scriptblock]::Create($remoteAppConfiguration.Extent.Text)
        $flushPolicy = ($definitions | Where-Object Name -eq 'Invoke-PolicyUpdate').Body.GetScriptBlock()
        $tenantStatements = $oneDriveAst.EndBlock.Statements | Where-Object {
            $_.Extent.Text.StartsWith('$TenantId = ([guid]') -or
            $_.Extent.Text.StartsWith('[string[]]$AllowedTenantIds')
        }
        $normalizeTenants = [scriptblock]::Create(
            (($tenantStatements.Extent.Text -join "`n") + "`n" + '$AllowedTenantIds')
        )
        $parameterProbe = [scriptblock]::Create(
            "[CmdletBinding()]`n$($oneDriveAst.ParamBlock.Extent.Text)`n`$true"
        )
    }

    BeforeEach {
        $TenantId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        $AdditionalAllowedTenantIds = @()
        $AllowedTenantIds = @($TenantId, 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb')
        $personalNamespacePath = 'HKLM:\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
        $ResetPolicy = @()
        $WarningMinDiskSpaceLimitInMB = $null
        $MinDiskSpaceLimitInMB = $null
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $script:_PolQueue = [System.Collections.Generic.List[hashtable]]::new()
        Mock Write-Log {}
        Mock Invoke-PolicyUpdate {}
        Mock Test-Path { throw 'Unexpected registry access.' } -ParameterFilter {
            $Path -like 'HKLM:*' -or $LiteralPath -like 'HKLM:*'
        }
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $personalNamespacePath }
        Mock New-Item { throw 'Unexpected registry access.' } -ParameterFilter {
            $Path -like 'HKLM:*'
        }
        Mock New-Item {} -ParameterFilter { $Path -eq $personalNamespacePath }
        Mock New-ItemProperty { throw 'Unexpected registry access.' }
        Mock New-ItemProperty {} -ParameterFilter {
            $Path -eq $personalNamespacePath -and $Name -eq 'System.IsPinnedToNameSpaceTree' -and
                $Value -eq 0 -and $PropertyType -eq 'DWord'
        }
        Mock Get-Item { throw 'Unexpected registry access.' } -ParameterFilter {
            $Path -like 'HKLM:*' -or $LiteralPath -like 'HKLM:*'
        }
        Mock Get-Item {
            $key = [pscustomobject]@{}
            $key | Add-Member -MemberType ScriptMethod -Name GetValueNames -Value { @('System.IsPinnedToNameSpaceTree') }
            $key
        } -ParameterFilter { $LiteralPath -eq $personalNamespacePath }
        Mock Remove-ItemProperty { throw 'Unexpected registry access.' }
        Mock Remove-ItemProperty {} -ParameterFilter {
            $LiteralPath -eq $personalNamespacePath -and $Name -eq 'System.IsPinnedToNameSpaceTree'
        }
    }

    It 'validates every supplied tenant GUID before the artifact can make changes' {
        foreach ($arguments in @(
            @{ TenantId = 'not-a-guid' }
            @{ TenantId = [guid]::Empty.ToString() }
            @{ TenantId = $TenantId; AdditionalAllowedTenantIds = @('invalid') }
        )) {
            $rejected = $false
            $previousPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Stop'
                & $parameterProbe @arguments
            }
            catch [System.Management.Automation.ParameterBindingException] {
                $rejected = $true
            }
            finally {
                $ErrorActionPreference = $previousPreference
            }
            $rejected | Should -Be $true
        }
        (& $parameterProbe -TenantId $TenantId -AdditionalAllowedTenantIds $AllowedTenantIds) | Should -Be $true
    }

    It 'includes the KFM tenant and normalizes and deduplicates additional tenant IDs' {
        (@(& $normalizeTenants) -join ',') | Should -Be $TenantId
        $TenantId = '{AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA}'
        $AdditionalAllowedTenantIds = @(
            'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            'BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB'
            'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
        )
        $actual = @(& $normalizeTenants)
        ($actual -join ',') | Should -Be 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa,bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
    }

    It 'emits exact machine notification and wizard policies while preserving existing KFM and Files On-Demand' {
        & $configurePolicy
        foreach ($case in @(
            @{ Name = 'SilentAccountConfig'; Type = 4; Value = 1 }
            @{ Name = 'FilesOnDemandEnabled'; Type = 4; Value = 1 }
            @{ Name = 'KFMBlockOptOut'; Type = 4; Value = 1 }
            @{ Name = 'KFMSilentOptInWithNotification'; Type = 4; Value = 0 }
            @{ Name = 'KFMSilentOptIn'; Type = 1; Value = $TenantId }
            @{ Name = 'KFMOptInWithWizard'; Type = 1; Value = $TenantId }
        )) {
            $entries = @($script:_PolQueue | Where-Object {
                $_.Scope -eq 'Computer' -and $_.Key -eq 'SOFTWARE\Policies\Microsoft\OneDrive' -and $_.Name -eq $case.Name
            })
            $entries.Count | Should -Be 1
            $entries[0].Type | Should -Be $case.Type
            if ($case.Type -eq 4) {
                [BitConverter]::ToUInt32($entries[0].Data, 0) | Should -Be $case.Value
            } else {
                [Text.Encoding]::Unicode.GetString($entries[0].Data).TrimEnd([char]0) | Should -Be $case.Value
            }
        }
        Assert-MockCalled Invoke-PolicyUpdate -Times 1 -Exactly -Scope It
    }

    It 'writes the allowed tenant IDs as machine REG_SZ list entries and blocks personal sync only in User policy' {
        & $configurePolicy
        $list = @($script:_PolQueue | Where-Object { $_.Key -eq 'SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList' })
        @($list | Where-Object Name -eq '**DelVals.').Count | Should -Be 1
        foreach ($id in $AllowedTenantIds) {
            $entry = @($list | Where-Object Name -eq $id)
            $entry.Count | Should -Be 1
            $entry[0].Scope | Should -Be 'Computer'
            $entry[0].Type | Should -Be 1
            [Text.Encoding]::Unicode.GetString($entry[0].Data).TrimEnd([char]0) | Should -Be $id
        }
        $personal = @($script:_PolQueue | Where-Object Name -eq 'DisablePersonalSync')
        $personal.Count | Should -Be 1
        $personal[0].Scope | Should -Be 'User'
        $personal[0].Key | Should -Be 'SOFTWARE\Policies\Microsoft\OneDrive'
        $personal[0].Type | Should -Be 4
        [BitConverter]::ToUInt32($personal[0].Data, 0) | Should -Be 1
    }

    It 'copies templates before configuration and restricts direct registry writes to the guarded Explorer customization' {
        $statements = @($oneDriveAst.EndBlock.Statements.Extent.Text)
        $statements.IndexOf('Copy-OneDrivePolicyTemplates') | Should -BeGreaterThan -1
        $statements.IndexOf('Copy-OneDrivePolicyTemplates') |
            Should -BeLessThan $statements.IndexOf($configuration.Extent.Text)
        $namespaceAssignment = @($oneDriveAst.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.AssignmentStatementAst] -and
                $_.Left.Extent.Text -eq '$personalNamespacePath'
        })
        $namespaceAssignment.Count | Should -Be 1
        $namespaceAssignment[0].Right.Extent.Text |
            Should -BeExactly "'HKLM:\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'"
        $registryWrites = @($oneDriveAst.FindAll({
            param($node)
            $node -is [Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -in @('Set-ItemProperty', 'New-ItemProperty')
        }, $true))
        @($registryWrites | Where-Object { $_.Extent.Text -match '(?i)software\\policies' }).Count | Should -Be 0
        @($registryWrites | Where-Object { $_.GetCommandName() -eq 'Set-ItemProperty' }).Count | Should -Be 0
        $newWrites = @($registryWrites | Where-Object { $_.GetCommandName() -eq 'New-ItemProperty' })
        $newWrites.Count | Should -Be 1
        $newWrites[0].Extent.Text | Should -Match 'New-ItemProperty -Path \$personalNamespacePath -Name ''System\.IsPinnedToNameSpaceTree'' -Value 0\b'
        $guard = @($configuration.FindAll({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and
                $node.Clauses[0].Item1.Extent.Text -eq "'DisablePersonalSync' -notin `$ResetPolicy"
        }, $true))
        $guard.Count | Should -Be 1
        $newWrites[0].Extent.StartOffset | Should -BeGreaterThan $guard[0].Extent.StartOffset
        $newWrites[0].Extent.EndOffset | Should -BeLessOrEqual $guard[0].Extent.EndOffset
        $updates = @($configuration.FindAll({
            param($node)
            $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Invoke-PolicyUpdate'
        }, $true))
        $updates.Count | Should -Be 1
        $newWrites[0].Extent.StartOffset | Should -BeGreaterThan $updates[0].Extent.EndOffset
    }

    It 'writes the exact TerminalServer ADMX policy for RemoteApp <State>' -TestCases @(
        @{ State = 'Enabled'; Value = 1 }
        @{ State = 'Disabled'; Value = 0 }
        @{ State = 'Unchanged'; Value = $null }
        @{ State = 'NotConfigured'; Value = $null }
    ) {
        param($State, $Value)
        $RemoteAppShell = $State
        & $configureRemoteApp
        if ($State -in @('Enabled', 'Disabled', 'NotConfigured')) {
            $script:_PolQueue.Count | Should -Be 1
            $entry = $script:_PolQueue[0]
            $entry.Scope | Should -Be 'Computer'
            $entry.Key | Should -Be 'SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'
            if ($State -eq 'NotConfigured') {
                $entry.Name | Should -Be '**Del.UseShellAppRuntimeRemoteApp'
                $entry.Type | Should -Be 1
            } else {
                $entry.Name | Should -Be 'UseShellAppRuntimeRemoteApp'
                $entry.Type | Should -Be 4
                [BitConverter]::ToUInt32($entry.Data, 0) | Should -Be $Value
            }
            Assert-MockCalled Invoke-PolicyUpdate -Times 1 -Exactly -Scope It
        }
        else {
            $script:_PolQueue.Count | Should -Be 0
            Assert-MockCalled Invoke-PolicyUpdate -Times 0 -Exactly -Scope It
        }
    }

    Context 'Installed OneDrive template discovery' {
        BeforeEach {
            $savedEnvironment = @{}
            foreach ($name in @('ProgramW6432', 'ProgramFiles', 'ProgramFiles(x86)', 'WINDIR')) {
                $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            }
            $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $env:ProgramFiles = Join-Path $fixtureRoot 'Program Files'
            $env:ProgramW6432 = $env:ProgramFiles
            ${env:ProgramFiles(x86)} = Join-Path $fixtureRoot 'Program Files (x86)'
            $env:WINDIR = Join-Path $fixtureRoot 'Windows'
            $destinationAdmx = Join-Path $env:WINDIR 'PolicyDefinitions\OneDrive.admx'
            $destinationAdml = Join-Path $env:WINDIR 'PolicyDefinitions\en-us\OneDrive.adml'
            function New-TestOneDriveTemplates {
                param(
                    [string]$Root,
                    [string]$Language = '',
                    [string]$Version = '26.218.1108.0004',
                    [switch]$WithoutAdmx,
                    [switch]$WithoutAdml
                )
                $install = Join-Path $Root 'Microsoft OneDrive'
                $adm = Join-Path $install "$Version\adm"
                $languagePath = if ($Language) { Join-Path $adm $Language } else { $adm }
                $null = New-Item -Path $languagePath -ItemType Directory -Force
                if (-not $WithoutAdmx) {
                    Set-Content -LiteralPath (Join-Path $adm 'OneDrive.admx') -Value "ADMX from $Root"
                }
                if (-not $WithoutAdml) {
                    Set-Content -LiteralPath (Join-Path $languagePath 'OneDrive.adml') -Value "ADML from $Root"
                }
            }
        }

        AfterEach {
            foreach ($name in $savedEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name])
            }
        }

        It 'copies a matching pair from <Location> with ADML in <Language>' -TestCases @(
            @{ Location = 'ProgramFiles'; Language = '' }
            @{ Location = 'ProgramFiles'; Language = 'en-us' }
            @{ Location = 'ProgramFiles'; Language = 'en' }
            @{ Location = 'ProgramFiles(x86)'; Language = '' }
            @{ Location = 'ProgramFiles(x86)'; Language = 'en-us' }
            @{ Location = 'ProgramFiles(x86)'; Language = 'en' }
        ) {
            param($Location, $Language)
            $root = [Environment]::GetEnvironmentVariable($Location)
            New-TestOneDriveTemplates -Root $root -Language $Language
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdmx -Raw).Trim() | Should -Be "ADMX from $root"
            (Get-Content -LiteralPath $destinationAdml -Raw).Trim() | Should -Be "ADML from $root"
        }

        It 'prefers the English ADML beside the ADMX over alternate language subfolders' {
            New-TestOneDriveTemplates -Root $env:ProgramFiles
            $languageDir = Join-Path $env:ProgramFiles 'Microsoft OneDrive\26.218.1108.0004\adm\en-us'
            $null = New-Item -Path $languageDir -ItemType Directory -Force
            Set-Content -LiteralPath (Join-Path $languageDir 'OneDrive.adml') -Value 'alternate layout'
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdml -Raw).Trim() |
                Should -Be "ADML from $env:ProgramFiles"
        }

        It 'selects the numerically newest complete version across both install roots without an executable' {
            New-TestOneDriveTemplates -Root $env:ProgramFiles -Version '26.9.1108.0004'
            New-TestOneDriveTemplates -Root ${env:ProgramFiles(x86)} -Version '26.10.1108.0004'
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdmx -Raw).Trim() |
                Should -Be "ADMX from ${env:ProgramFiles(x86)}"
            (Get-Content -LiteralPath $destinationAdml -Raw).Trim() |
                Should -Be "ADML from ${env:ProgramFiles(x86)}"
            Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDrive.exe') |
                Should -BeFalse
        }

        It 'skips a newer folder missing <Missing> and copies both files from the older complete version' -TestCases @(
            @{ Missing = 'ADMX' }
            @{ Missing = 'ADML' }
        ) {
            param($Missing)
            New-TestOneDriveTemplates -Root $env:ProgramFiles -Version '26.9.1108.0004'
            New-TestOneDriveTemplates -Root $env:ProgramFiles -Version '26.10.1108.0004' -WithoutAdmx:($Missing -eq 'ADMX') -WithoutAdml:($Missing -eq 'ADML')
            $olderAdm = Join-Path $env:ProgramFiles 'Microsoft OneDrive\26.9.1108.0004\adm'
            Set-Content -LiteralPath (Join-Path $olderAdm 'OneDrive.admx') -Value 'older ADMX'
            Set-Content -LiteralPath (Join-Path $olderAdm 'OneDrive.adml') -Value 'older ADML'
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdmx -Raw).Trim() | Should -Be 'older ADMX'
            (Get-Content -LiteralPath $destinationAdml -Raw).Trim() | Should -Be 'older ADML'
        }

        It 'ignores non-version folders and numeric names that cannot be parsed as versions' {
            foreach ($name in @('Update', '26.999.9999.0004.backup', '999999999999.1.1.1', '26.999')) {
                New-TestOneDriveTemplates -Root $env:ProgramFiles -Version $name
            }
            New-TestOneDriveTemplates -Root ${env:ProgramFiles(x86)}
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdmx -Raw).Trim() |
                Should -Be "ADMX from ${env:ProgramFiles(x86)}"
        }

        It 'does not combine an ADMX and ADML from different incomplete versions' {
            New-TestOneDriveTemplates -Root $env:ProgramFiles -Version '26.9.1108.0004' -WithoutAdmx
            New-TestOneDriveTemplates -Root $env:ProgramFiles -Version '26.10.1108.0004' -WithoutAdml
            { Copy-OneDrivePolicyTemplates } | Should -Throw '*were not found*'
        }

        It 'checks native Program Files from a 32-bit PowerShell environment' {
            $env:ProgramW6432 = Join-Path $fixtureRoot 'Native Program Files'
            $env:ProgramFiles = ${env:ProgramFiles(x86)}
            New-TestOneDriveTemplates -Root $env:ProgramW6432
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdmx -Raw).Trim() |
                Should -Be "ADMX from $env:ProgramW6432"
        }

        It 'tries x86 when the native installation is missing its <Missing> template' -TestCases @(
            @{ Missing = 'ADMX' }
            @{ Missing = 'ADML' }
        ) {
            param($Missing)
            New-TestOneDriveTemplates -Root $env:ProgramFiles -WithoutAdmx:($Missing -eq 'ADMX') -WithoutAdml:($Missing -eq 'ADML')
            New-TestOneDriveTemplates -Root ${env:ProgramFiles(x86)}
            Copy-OneDrivePolicyTemplates
            (Get-Content -LiteralPath $destinationAdmx -Raw).Trim() |
                Should -Be "ADMX from ${env:ProgramFiles(x86)}"
            (Get-Content -LiteralPath $destinationAdml -Raw).Trim() |
                Should -Be "ADML from ${env:ProgramFiles(x86)}"
        }

        It 'rejects missing <Missing> even when old destination templates exist' -TestCases @(
            @{ Missing = 'ADMX' }
            @{ Missing = 'ADML' }
        ) {
            param($Missing)
            New-TestOneDriveTemplates -Root $env:ProgramFiles -WithoutAdmx:($Missing -eq 'ADMX') -WithoutAdml:($Missing -eq 'ADML')
            $null = New-Item -Path (Split-Path $destinationAdml) -ItemType Directory -Force
            Set-Content -LiteralPath $destinationAdmx -Value 'stale ADMX'
            Set-Content -LiteralPath $destinationAdml -Value 'stale ADML'
            { Copy-OneDrivePolicyTemplates } | Should -Throw '*were not found*'
            $script:_PolQueue.Count | Should -Be 0
        }

        It 'rejects an installation with only a non-English ADML' {
            New-TestOneDriveTemplates -Root $env:ProgramFiles -Language 'de'
            { Copy-OneDrivePolicyTemplates } | Should -Throw '*were not found*'
        }

        It 'fails explicitly when OneDrive is not installed' {
            { Copy-OneDrivePolicyTemplates } | Should -Throw '*Install or repair OneDrive*'
        }

        It 'propagates template copy failures instead of configuring policy' {
            New-TestOneDriveTemplates -Root $env:ProgramFiles
            Mock Copy-Item { throw 'Template copy denied' }
            { Copy-OneDrivePolicyTemplates } | Should -Throw '*Template copy denied*'
            $script:_PolQueue.Count | Should -Be 0
        }
    }

    It 'replaces stale allowlist entries on reruns while preserving unrelated machine and user policies' {
        $originalSystemRoot = $env:SystemRoot
        try {
            $env:SystemRoot = Join-Path $TestDrive 'Windows'
            $machinePol = Join-Path $env:SystemRoot 'System32\GroupPolicy\Machine\Registry.pol'
            $userPol = Join-Path $env:SystemRoot 'System32\GroupPolicy\User\Registry.pol'
            $staleId = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
            Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList' -RegistryValue $staleId -RegistryType String -RegistryData $staleId
            Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\OtherApplication' -RegistryValue 'Preserved' -RegistryType DWORD -RegistryData 1
            Set-PolicyRegistryValue -Scope User -RegistryKeyPath 'SOFTWARE\Policies\OtherApplication' -RegistryValue 'Preserved' -RegistryType DWORD -RegistryData 1
            & $flushPolicy
            & $configurePolicy
            & $flushPolicy
            $machine = Read-PRegFile -Path $machinePol
            @($machine | Where-Object Name -eq $staleId).Count | Should -Be 0
            @($machine | Where-Object Name -eq 'Preserved').Count | Should -Be 1
            @($machine | Where-Object Name -eq 'DisablePersonalSync').Count | Should -Be 0
            $user = Read-PRegFile -Path $userPol
            @($user | Where-Object Name -eq 'DisablePersonalSync').Count | Should -Be 1
            @($user | Where-Object Name -eq 'Preserved').Count | Should -Be 1
            $count = $machine.Count
            & $configurePolicy
            & $flushPolicy
            (Read-PRegFile -Path $machinePol).Count | Should -Be $count
            $AllowedTenantIds = @($TenantId)
            & $configurePolicy
            & $flushPolicy
            $machine = Read-PRegFile -Path $machinePol
            @($machine | Where-Object Name -eq 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb').Count | Should -Be 0
            @($machine | Where-Object Name -eq $TenantId).Count | Should -Be 1
        }
        finally {
            $env:SystemRoot = $originalSystemRoot
        }
    }
}

Describe 'Image Build regional replication behavior' {
    It 'rejects regional exclusion inputs instead of silently ignoring them' {
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $regionType = $arm.definitions.imageVersionTargetRegionInputType

        $arm.parameters.imageVersionTargetRegions.items.'$ref' |
            Should -Be '#/definitions/imageVersionTargetRegionInputType'
        $regionType.additionalProperties | Should -Be $false
        @($regionType.properties.PSObject.Properties.Name) -contains 'excludeFromLatest' | Should -Be $false
        @($regionType.properties.PSObject.Properties.Name | Sort-Object) | Should -Be @(
            'confidentialVMDiskEncryptionSetResourceId'
            'diskEncryptionSetResourceId'
            'name'
            'regionalReplicaCount'
            'storageAccountType'
        )
    }

    It 'omits regional exclusions from compiled <Destination> publishing inputs' -TestCases @(
        @{ Destination = 'primary' }
        @{ Destination = 'remote' }
    ) {
        param($Destination)

        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $regions = if ($Destination -eq 'primary') {
            $arm.resources.captureImage.properties.parameters.imageVersionReplicationRegions
        }
        else {
            $arm.resources.remoteImageVersion.properties.parameters.targetRegions
        }
        $regions | Should -Not -BeNullOrEmpty
        $serializedRegions = $regions | ConvertTo-Json -Depth 100 -Compress
        $serializedRegions | Should -Not -Match 'excludeFromLatest'
        $serializedRegions | Should -Match 'regionalReplicaCount'
        $serializedRegions | Should -Match 'storageAccountType'
        $serializedRegions | Should -Match 'encryption'
    }

    It 'preserves configurable version-level exclusions in both galleries' {
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $capture = $arm.resources.captureImage
        $primaryVersion = $capture.properties.template.resources.imageVersion
        $remoteVersion = $arm.resources.remoteImageVersion

        $arm.parameters.imageVersionExcludeFromLatest.defaultValue | Should -Be $false
        $arm.parameters.remoteImageVersionExcludeFromLatest.defaultValue | Should -Be $false
        $capture.properties.parameters.imageVersionExcludeFromLatest.value |
            Should -Be "[parameters('imageVersionExcludeFromLatest')]"
        $primaryVersion.properties.parameters.excludeFromLatest.value |
            Should -Be "[parameters('imageVersionExcludeFromLatest')]"
        $remoteVersion.properties.parameters.excludeFromLatest.value |
            Should -Be "[parameters('remoteImageVersionExcludeFromLatest')]"
        foreach ($version in @($primaryVersion, $remoteVersion)) {
            $version.properties.template.resources.version.properties.publishingProfile.excludeFromLatest |
                Should -Be "[parameters('excludeFromLatest')]"
            $version.properties.template.resources.version.properties.publishingProfile.targetRegions |
                Should -Not -Match 'excludeFromLatest'
            $version.properties.template.variables | ConvertTo-Json -Depth 100 -Compress |
                Should -Not -Match 'excludeFromLatest'
        }
    }

    It 'limits the primary Compute Gallery to the deployment subscription and region' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $prereqs = $form.view.properties.steps | Where-Object { $_.name -eq 'prereqs' }
        $gallerySection = $prereqs.elements | Where-Object { $_.name -eq 'gallery' }
        $gallerySelector = $gallerySection.elements | Where-Object { $_.name -eq 'gallery' }

        $gallerySelector.options.filter.subscription | Should -Be 'onBasics'
        $gallerySelector.options.filter.location | Should -Be 'onBasics'
    }

    It 'does not persistently add a remote-gallery region to primary-gallery targets' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $bicep | Should -Not -Match 'var imageVersionReplicationRegions = empty\(remoteComputeGalleryResourceId\)'
        $bicep | Should -Match 'imageVersionReplicationRegions: localImageVersionTargetRegionsWithEncryption'
        $bicep | Should -Not -Match 'initialLocalImageVersionTargetRegions'
    }

    It 'keeps the generated capture target-regions expression below the ARM limit' {
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $expression = $arm.resources.captureImage.properties.parameters.imageVersionReplicationRegions

        $expression.Length | Should -BeLessThan 81920
    }

    It 'captures the remote gallery version from the build source with source and remote targets' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $bicep | Should -Match "module remoteImageVersion[\s\S]*?location: computeLocation"
        $bicep | Should -Match 'var remoteImageVersionTargetRegions = map\(defaultRemoteImageVersionTargetRegions'
        $bicep | Should -Match 'var defaultRemoteImageVersionTargetRegions = \[[\s\S]*?name: computeLocation[\s\S]*?name: remoteLocation'
    }

    It 'does not use an encrypted gallery image version as the remote source' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $bicep | Should -Not -Match 'sourceId: captureImage\.outputs\.imageVersionId'
        $bicep | Should -Not -Match 'removeRemoteSourceBridgeReplica'
        $bicep | Should -Match "sourceId: contains\(effectiveGalleryImageDefinitionSecurityType, 'Supported'\) \? captureImage\.outputs\.managedImageId : ''"
        $bicep | Should -Match "virtualMachineId: !contains\(effectiveGalleryImageDefinitionSecurityType, 'Supported'\) \? imageVm\.outputs\.resourceId : ''"
    }

    It 'supports regional standard and Confidential VM DES values' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $bicep | Should -Match 'diskEncryptionSetResourceId: string\?'
        $bicep | Should -Match 'confidentialVMDiskEncryptionSetResourceId: string\?'
        $bicep | Should -Match 'region\.\?diskEncryptionSetResourceId'
        $bicep | Should -Match 'region\.\?confidentialVMDiskEncryptionSetResourceId'
    }

    It 'collects regional DES selections in the replication grid' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $imageDest = $form.view.properties.steps | Where-Object { $_.name -eq 'imageDest' }
        $imageVersion = $imageDest.elements | Where-Object { $_.name -eq 'imageVersion' }
        $disasterRecovery = $imageDest.elements | Where-Object { $_.name -eq 'disasterRecovery' }
        $additionalRegionsChoice = $imageVersion.elements | Where-Object { $_.name -eq 'specifyAdditionalReplicaRegions' }
        $additionalReplicaRegions = $imageVersion.elements | Where-Object { $_.name -eq 'additionalReplicaRegions' }
        $remoteGalleryInfo = $disasterRecovery.elements | Where-Object { $_.name -eq 'infoDisasterRecovery' }
        $remoteGalleryChoice = $disasterRecovery.elements | Where-Object { $_.name -eq 'specifyRemoteGallery' }
        $columns = $additionalReplicaRegions.constraints.columns

        $additionalRegionsChoice.type | Should -Be 'Microsoft.Common.OptionsGroup'
        $additionalRegionsChoice.defaultValue | Should -Be 'No'
        @($additionalRegionsChoice.constraints.allowedValues).Count | Should -Be 2
        @($additionalRegionsChoice.constraints.allowedValues.value) -contains $true | Should -Be $true
        @($additionalRegionsChoice.constraints.allowedValues.value) -contains $false | Should -Be $true
        $additionalRegionsChoice.label | Should -Match 'primary Compute Gallery'
        $additionalReplicaRegions.label | Should -Be 'Additional Replica Regions'
        $replicaWarning = $imageVersion.elements | Where-Object { $_.name -eq 'repRegionsText' }
        $replicaWarning.type | Should -Be 'Microsoft.Common.InfoBox'
        $replicaWarning.options.style | Should -Be 'Warning'
        $replicaWarning.options.text | Should -Match 'cannot enforce'
        $replicaWarning.options.text | Should -Match 'region-to-DES mismatch'
        $remoteGalleryInfo.options.text | Should -Match 'primary Compute Gallery'
        $remoteGalleryInfo.options.text | Should -Match 'separate Compute Gallery'
        $remoteGalleryChoice.label | Should -Match 'separate Compute Gallery'

        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.type |
            Should -Be 'Microsoft.Common.DropDown'
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.type |
            Should -Be 'Microsoft.Common.DropDown'
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.multiLine |
            Should -Be $true
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.multiLine |
            Should -Be $true
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.constraints.required |
            Should -Match 'galleryImageVersionEncryptionType'
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.constraints.required |
            Should -Not -Match '\$rowIndex|additionalReplicaRegions'
        (($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.PSObject.Properties.Name -contains 'visible') |
            Should -Be $false
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Match 'diskEncryptionSetsApi\.transformed\.(customerManaged|doubleEncryption)'
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Match 'NotApplicable'
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Not -Match '\$rowIndex|additionalReplicaRegions'
        ($columns | Where-Object { $_.id -eq 'diskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Match 'Region:'
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.constraints.required |
            Should -Match 'EncryptedWithCmk'
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.constraints.required |
            Should -Not -Match '\$rowIndex|replicationRegions'
        (($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.PSObject.Properties.Name -contains 'visible') |
            Should -Be $false
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Match 'NotApplicable'
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Not -Match '\$rowIndex|additionalReplicaRegions'
        ($columns | Where-Object { $_.id -eq 'confidentialVMDiskEncryptionSetResourceId' }).element.constraints.allowedValues |
            Should -Match 'Region:'
        ($columns | Where-Object { $_.id -eq 'name' }).element.constraints.allowedValues |
            Should -Match "not\(equals\(toLower\(replace\(item, ' ', ''\)\), toLower\(steps\('basics'\)\.scope\.location\.name\)\)\)"
    }

    It 'places all encryption controls in active image version and disaster recovery sections' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $imageDest = $form.view.properties.steps | Where-Object { $_.name -eq 'imageDest' }
        $imageVersion = $imageDest.elements | Where-Object { $_.name -eq 'imageVersion' }
        $disasterRecovery = $imageDest.elements | Where-Object { $_.name -eq 'disasterRecovery' }

        @($imageDest.elements | Where-Object { $_.name -eq 'encryption' }).Count | Should -Be 0
        @($imageVersion.elements | Where-Object { $_.name -eq 'confidentialVMEncryptionType' }).Count | Should -Be 1
        @($imageVersion.elements | Where-Object { $_.name -eq 'existingConfidentialVMDiskEncryptionSetResourceId' }).Count | Should -Be 1
        @($disasterRecovery.elements | Where-Object { $_.name -eq 'existingRemoteConfidentialVMDiskEncryptionSetResourceId' }).Count | Should -Be 1
    }

    It 'selects one encryption type and filters primary and remote DES choices exactly' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $imageDest = $form.view.properties.steps | Where-Object { $_.name -eq 'imageDest' }
        $imageVersion = $imageDest.elements | Where-Object { $_.name -eq 'imageVersion' }
        $disasterRecovery = $imageDest.elements | Where-Object { $_.name -eq 'disasterRecovery' }
        $encryptionType = $imageVersion.elements | Where-Object { $_.name -eq 'galleryImageVersionEncryptionType' }
        $desApi = $imageVersion.elements | Where-Object { $_.name -eq 'diskEncryptionSetsApi' }
        $primaryDes = $imageVersion.elements | Where-Object { $_.name -eq 'existingDiskEncryptionSetResourceId' }
        $remoteDes = $disasterRecovery.elements | Where-Object { $_.name -eq 'existingRemoteDiskEncryptionSetResourceId' }

        $encryptionType.defaultValue | Should -Be 'Platform-managed key'
        @($encryptionType.constraints.allowedValues.value) | Should -Be @(
            'PlatformManaged'
            'EncryptionAtRestWithCustomerKey'
            'EncryptionAtRestWithPlatformAndCustomerKeys'
        )
        $desApi.condition | Should -Match "not\(empty\(steps\('basics'\)\.scope\.subscription\)\)"
        $desApi.request.path | Should -Match 'api-version=2024-03-02'
        $desApi.request.transforms.customerManaged | Should -Match "properties\.encryptionType == 'EncryptionAtRestWithCustomerKey'"
        $desApi.request.transforms.doubleEncryption | Should -Match "properties\.encryptionType == 'EncryptionAtRestWithPlatformAndCustomerKeys'"
        $desApi.request.transforms.confidentialVm | Should -Match "properties\.encryptionType == 'ConfidentialVmEncryptedWithCustomerKey'"
        $desApi.request.transforms.customerManaged | Should -Match 'sort_by\([\s\S]*?, &location\)'
        $desApi.request.transforms.doubleEncryption | Should -Match 'sort_by\([\s\S]*?, &location\)'
        $desApi.request.transforms.confidentialVm | Should -Match 'sort_by\([\s\S]*?, &location\)'
        $primaryDes.constraints.allowedValues | Should -Match 'imageVersion\.diskEncryptionSetsApi\.transformed\.customerManaged'
        $primaryDes.constraints.allowedValues | Should -Match 'imageVersion\.diskEncryptionSetsApi\.transformed\.doubleEncryption'
        $remoteDes.constraints.allowedValues | Should -Match 'imageVersion\.diskEncryptionSetsApi\.transformed\.customerManaged'
        $remoteDes.constraints.allowedValues | Should -Match 'imageVersion\.diskEncryptionSetsApi\.transformed\.doubleEncryption'
        $primaryDes.constraints.allowedValues | Should -Not -Match "not\(equals\(des\.properties\.encryptionType"
        $remoteDes.constraints.allowedValues | Should -Not -Match "not\(equals\(des\.properties\.encryptionType"
        $primaryDes.constraints.allowedValues | Should -Not -Match "steps\('prereqs'\)\.gallery\.gallery\.id"
    }

    It 'emits source and additional-region DES IDs through their respective inputs' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $outputs = $form.view.outputs.parameters
        $outputs.diskEncryptionSetResourceId | Should -Match 'existingDiskEncryptionSetResourceId'
        $outputs.confidentialVMDiskEncryptionSetResourceId | Should -Match 'existingConfidentialVMDiskEncryptionSetResourceId'
        $outputs.imageVersionTargetRegions | Should -Match 'diskEncryptionSetResourceId'
        $outputs.imageVersionTargetRegions | Should -Match 'confidentialVMDiskEncryptionSetResourceId'
        $outputs.imageVersionTargetRegions | Should -Match "galleryImageVersionEncryptionType, 'PlatformManaged'"
        $outputs.imageVersionTargetRegions | Should -Match "confidentialVMEncryptionType, 'EncryptedWithCmk'"
        $outputs.remoteConfidentialVMDiskEncryptionSetResourceId |
            Should -Match "contains\([\s\S]*?'Confidential'\), equals\(steps\('imageDest'\)\.imageVersion\.confidentialVMEncryptionType, 'EncryptedWithCmk'\)"
    }

    It 'emits top-level defaults and only optional grid rows through target regions' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $outputs = $form.view.outputs.parameters
        $targetRegionsOutput = $outputs.imageVersionTargetRegions

        $targetRegionsOutput | Should -Match "if\(equals\(steps\('imageDest'\)\.imageVersion\.specifyAdditionalReplicaRegions, true\), map"
        $targetRegionsOutput | Should -Not -Match "steps\('basics'\)\.scope\.location\.name"
        $targetRegionsOutput | Should -Match "steps\('imageDest'\)\.imageVersion\.replicaCount"
        $targetRegionsOutput | Should -Match "steps\('imageDest'\)\.imageVersion\.storageAccountType"
        $targetRegionsOutput | Should -Not -Match 'excludeFromLatest'
        @($outputs.PSObject.Properties.Name) -contains 'imageVersionDefaultReplicaCount' | Should -Be $true
        @($outputs.PSObject.Properties.Name) -contains 'imageVersionDefaultStorageAccountType' | Should -Be $true
        @($outputs.PSObject.Properties.Name) -contains 'imageVersionExcludeFromLatest' | Should -Be $true
        @($outputs.PSObject.Properties.Name) -contains 'diskEncryptionSetResourceId' | Should -Be $true
        @($outputs.PSObject.Properties.Name) -contains 'confidentialVMDiskEncryptionSetResourceId' | Should -Be $true
    }

    It 'maps every form output to an ARM input and emits every required input' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $formParameterNames = @($form.view.outputs.parameters.PSObject.Properties.Name)
        $armParameterNames = @($arm.parameters.PSObject.Properties.Name)
        $requiredArmParameterNames = @(
            $arm.parameters.PSObject.Properties |
                Where-Object { -not ($_.Value.PSObject.Properties.Name -contains 'defaultValue') } |
                Select-Object -ExpandProperty Name
        )

        @($formParameterNames | Where-Object { $_ -notin $armParameterNames }).Count | Should -Be 0
        @($requiredArmParameterNames | Where-Object { $_ -notin $formParameterNames }).Count | Should -Be 0
        @($armParameterNames | Where-Object { $_ -notin $formParameterNames } | Sort-Object) |
            Should -Be @(
                'deploymentPrefix'
                'timeStamp'
            )
    }

    It 'keeps existing regional objects compatible and normalizes form sentinels' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $targetRegionsOutput = $form.view.outputs.parameters.imageVersionTargetRegions

        $bicep | Should -Match 'diskEncryptionSetResourceId: string\?'
        $bicep | Should -Match 'confidentialVMDiskEncryptionSetResourceId: string\?'
        $bicep | Should -Match "region\.\?diskEncryptionSetResourceId \?\? \(toLower\(region\.name\) == toLower\(computeLocation\) \? diskEncryptionSetResourceId : ''\)"
        $bicep | Should -Match "region\.\?confidentialVMDiskEncryptionSetResourceId \?\? \(toLower\(region\.name\) == toLower\(computeLocation\)"
        $bicep | Should -Match 'imageVersionDefaultReplicaCount: imageVersionDefaultReplicaCount'
        $bicep | Should -Match 'imageVersionDefaultStorageAccountType: imageVersionDefaultStorageAccountType'
        $bicep | Should -Match 'imageVersionExcludeFromLatest: imageVersionExcludeFromLatest'
        $bicep | Should -Match 'diskEncryptionSetId: diskEncryptionSetResourceId'
        $bicep | Should -Match "fail\('imageVersionTargetRegions must contain each region only once\.'\)"
        $bicep | Should -Match 'name: toLower\(region\.name\) == toLower\(computeLocation\) \? computeLocation : region\.name'
        $bicep | Should -Match '!empty\(region\.diskEncryptionSetResourceId\) \|\| !empty\(galleryImageVersionConfidentialVMEncryptionType\)'
        $targetRegionsOutput | Should -Match "equals\(coalesce\(region\.diskEncryptionSetResourceId, ''\), 'NotApplicable'\)"
        $targetRegionsOutput | Should -Match "not\(equals\(coalesce\(region\.confidentialVMDiskEncryptionSetResourceId, ''\), 'NotApplicable'\)\)"
    }

    It 'matches the source region case-insensitively in the shared image-version module' {
        $modulePath = Join-Path $repoRoot 'deployments\shared\modules\resourceModules\compute\galleries\images\versions\deploy.bicep'
        $module = Get-Content -LiteralPath $modulePath -Raw

        $module | Should -Match 'toLower\(region\.name\) == toLower\(location\)'
    }

    It 'uses canonical enum spellings downstream' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw

        $bicep | Should -Match "'DoD'"
        $bicep | Should -Not -Match "(?-i)'DOD'"
        $bicep | Should -Match "'TrustedLaunchAndConfidentialVmSupported'[\s\S]*?'TrustedLaunchAndConfidentialVMSupported'"
        $bicep | Should -Match "imageDefinitionSecurityType == 'TrustedLaunchAndConfidentialVMSupported'[\s\S]*?'TrustedLaunchAndConfidentialVmSupported'"
        $bicep | Should -Match 'teamsCloudType: teamsCloudType'
    }
}




Describe 'Image Build resource cleanup' {
    BeforeEach {
        $global:ImageBuildCleanupDeletedUris = @()
        $global:ImageBuildCleanupSleepSeconds = @()

        Mock Start-Sleep {
            param($Seconds)
            $global:ImageBuildCleanupSleepSeconds += $Seconds
        }
        Mock Invoke-RestMethod {
            param($Headers, $Method, $Uri)

            if ($Uri -like 'http://169.254.169.254/*') {
                return [pscustomobject]@{ access_token = 'test-token' }
            }
            if ($Method -eq 'DELETE') {
                $global:ImageBuildCleanupDeletedUris += $Uri
                return
            }

            throw "Unexpected REST request: $Method $Uri"
        }
    }

    AfterEach {
        Remove-Variable -Name ImageBuildCleanupDeletedUris -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name ImageBuildCleanupSleepSeconds -Scope Global -ErrorAction SilentlyContinue
    }

    It 'waits before deleting a deployment-created resource group' {
        & $cleanupScriptPath `
            -ResourceManagerUri 'https://management.azure.com/' `
            -ImageVmResourceId '/subscriptions/test/resourceGroups/test/providers/Microsoft.Compute/virtualMachines/image-vm' `
            -ManagementVmResourceId '/subscriptions/test/resourceGroups/test/providers/Microsoft.Compute/virtualMachines/management-vm' `
            -ResourceGroupId '/subscriptions/test/resourceGroups/test'

        $global:ImageBuildCleanupDeletedUris.Count | Should -Be 1
        $global:ImageBuildCleanupDeletedUris[0] | Should -Match '/subscriptions/test/resourceGroups/test\?api-version=2021-04-01$'
        $global:ImageBuildCleanupSleepSeconds.Count | Should -Be 1
        $global:ImageBuildCleanupSleepSeconds[0] | Should -BeGreaterThan 29
        $global:ImageBuildCleanupSleepSeconds[0] | Should -BeLessThan 31
    }

    It 'waits before deleting the management VM when reusing a resource group' {
        & $cleanupScriptPath `
            -ResourceManagerUri 'https://management.azure.com/' `
            -UserAssignedIdentityClientId '00000000-0000-0000-0000-000000000000' `
            -ImageVmResourceId '/subscriptions/test/resourceGroups/test/providers/Microsoft.Compute/virtualMachines/image-vm' `
            -ManagementVmResourceId '/subscriptions/test/resourceGroups/test/providers/Microsoft.Compute/virtualMachines/management-vm' `
            -ImageResourceId '/subscriptions/test/resourceGroups/test/providers/Microsoft.Compute/images/image'

        $global:ImageBuildCleanupDeletedUris.Count | Should -Be 3
        ($global:ImageBuildCleanupDeletedUris -join "`n") | Should -Match '/virtualMachines/image-vm\?api-version=2024-03-01'
        ($global:ImageBuildCleanupDeletedUris -join "`n") | Should -Match '/images/image\?api-version=2024-03-01'
        ($global:ImageBuildCleanupDeletedUris -join "`n") | Should -Match '/virtualMachines/management-vm\?forceDeletion=true&api-version=2024-03-01'
        $global:ImageBuildCleanupSleepSeconds.Count | Should -Be 1
        $global:ImageBuildCleanupSleepSeconds[0] | Should -BeGreaterThan 29
        $global:ImageBuildCleanupSleepSeconds[0] | Should -BeLessThan 31
    }

    It 'keeps deletion idempotent and removes obsolete cleanup mechanisms' {
        $content = Get-Content -LiteralPath $cleanupScriptPath -Raw

        $content | Should -Match '\$StatusCode -ne 404'
        $content | Should -Not -Match 'Register-ScheduledTask|DeferredConfigPath|\$RunCommandUri|\$ArmConfirmed'
    }

    It 'remains ASCII-only for ARM script embedding' {
        $characters = [System.IO.File]::ReadAllText($cleanupScriptPath).ToCharArray()
        @($characters | Where-Object { [int]$_ -gt 127 }).Count | Should -Be 0
    }
}







Describe 'Image Build restart stability' {
    BeforeEach {
        $global:RestartStabilityNow = [datetime]'2026-01-01T00:00:00Z'
        $global:RestartStabilityGetCount = 0
        $global:RestartStabilityPostCount = 0
        $global:RestartStabilityStates = @(
            (New-TestVmInstanceView -PowerState 'PowerState/running' -AgentState 'ProvisioningState/succeeded')
            (New-TestVmInstanceView -PowerState 'PowerState/stopped' -AgentState 'ProvisioningState/unavailable')
            (New-TestVmInstanceView -PowerState 'PowerState/running' -AgentState 'ProvisioningState/succeeded')
            (New-TestVmInstanceView -PowerState 'PowerState/running' -AgentState 'ProvisioningState/succeeded')
            (New-TestVmInstanceView -PowerState 'PowerState/running' -AgentState 'ProvisioningState/succeeded')
            (New-TestVmInstanceView -PowerState 'PowerState/running' -AgentState 'ProvisioningState/succeeded')
        )

        Mock Get-Date {
            $global:RestartStabilityNow = $global:RestartStabilityNow.AddSeconds(60)
            $global:RestartStabilityNow
        }
        Mock Start-Sleep {}
        Mock Invoke-WebRequest {
            param($Headers, $Method, $Uri)
            if ($Method -ne 'Post' -or $Uri -notmatch '/restart\?') {
                throw "Unexpected web request: $Method $Uri"
            }
            $global:RestartStabilityPostCount++
            [pscustomobject]@{ StatusCode = 200; Headers = @{} }
        }
        Mock Invoke-RestMethod {
            param($Headers, $Method, $Uri)

            if ($Uri -like 'http://169.254.169.254/*') {
                return [pscustomobject]@{ access_token = 'test-token' }
            }
            if ($Method -eq 'Get' -and $Uri -match '/instanceView\?') {
                $index = [Math]::Min($global:RestartStabilityGetCount, $global:RestartStabilityStates.Count - 1)
                $global:RestartStabilityGetCount++
                return $global:RestartStabilityStates[$index]
            }

            throw "Unexpected REST request: $Method $Uri"
        }
    }

    AfterEach {
        Remove-Variable -Name RestartStabilityNow -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name RestartStabilityGetCount -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name RestartStabilityPostCount -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name RestartStabilityStates -Scope Global -ErrorAction SilentlyContinue
    }

    It 'resets the stability timer when a follow-up reboot interrupts readiness' {
        $output = & $restartScriptPath `
            -ResourceManagerUri 'https://management.azure.com/' `
            -UserAssignedIdentityClientId '00000000-0000-0000-0000-000000000000' `
            -VmResourceId '/subscriptions/test/resourceGroups/test/providers/Microsoft.Compute/virtualMachines/image-vm' `
            -StableSeconds 180 `
            -ReadyTimeoutSeconds 900 `
            -PollIntervalSeconds 5

        $global:RestartStabilityPostCount | Should -Be 1
        $global:RestartStabilityGetCount | Should -Be 6
        ($output -join "`n") | Should -Match 'Resetting stability timer'
        ($output -join "`n") | Should -Match 'remained ready for 180 seconds'
    }

    It 'configures extended stabilization only for the post-update restart' {
        $content = Get-Content -LiteralPath $customizeModulePath -Raw
        $postUpdatesBlock = [regex]::Match(
            $content,
            "resource restartUpdates[\s\S]*?module conditionalRestartPostUpdates"
        ).Value

        $postUpdatesBlock | Should -Match "name: 'StableSeconds'[\s\S]*?value: '180'"
        $postUpdatesBlock | Should -Match "name: 'ReadyTimeoutSeconds'[\s\S]*?value: '1800'"
        $postUpdatesBlock | Should -Match 'timeoutInSeconds: 2100'
        $content | Should -Match "resource restartMicrosoftSoftware[\s\S]*?parameters: restartVMParameters"
        $content | Should -Match "resource restartCustomizations[\s\S]*?parameters: restartVMParameters"
    }
}






Describe 'Image Build Run Command capacity protection' {
    AfterEach {
        Remove-Variable -Name ImageBuildTestImageRunCommands -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name ImageBuildTestOrchestrationRunCommands -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name ImageBuildTestDeletedUris -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name ImageBuildTestImageGetCount -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name ImageBuildTestOrchestrationGetCount -Scope Global -ErrorAction SilentlyContinue
    }

    It 'waits for image commands but only queues orchestration command deletions' {
        $global:ImageBuildTestImageRunCommands = @(
            [pscustomobject]@{ name = 'customization-one' }
            [pscustomobject]@{ name = 'customization-two' }
        )
        $global:ImageBuildTestOrchestrationRunCommands = @(
            [pscustomobject]@{ name = 'previous-restart' }
            [pscustomobject]@{ name = 'current-cleanup' }
        )
        $global:ImageBuildTestDeletedUris = @()
        $global:ImageBuildTestImageGetCount = 0
        $global:ImageBuildTestOrchestrationGetCount = 0

        Mock Invoke-RestMethod {
            param($Headers, $Method, $Uri)

            if ($Uri -like 'http://169.254.169.254/*') {
                return [pscustomobject]@{ access_token = 'test-token' }
            }

            if ($Method -eq 'GET' -and $Uri -match '/virtualMachines/image-vm/runCommands') {
                $global:ImageBuildTestImageGetCount++
                return [pscustomobject]@{ value = @($global:ImageBuildTestImageRunCommands) }
            }
            if ($Method -eq 'GET' -and $Uri -match '/virtualMachines/orchestration-vm/runCommands') {
                $global:ImageBuildTestOrchestrationGetCount++
                return [pscustomobject]@{ value = @($global:ImageBuildTestOrchestrationRunCommands) }
            }
            if ($Method -eq 'DELETE') {
                $global:ImageBuildTestDeletedUris += $Uri
                if ($Uri -match '/virtualMachines/image-vm/runCommands/([^?]+)') {
                    $name = $Matches[1]
                    $global:ImageBuildTestImageRunCommands = @($global:ImageBuildTestImageRunCommands | Where-Object { $_.name -ne $name })
                }
                return
            }

            throw "Unexpected REST request: $Method $Uri"
        }

        & $cleanupRunCommandsScriptPath `
            -ResourceManagerUri 'https://management.azure.com/' `
            -SubscriptionId '00000000-0000-0000-0000-000000000000' `
            -ImageBuildResourceGroup 'image-build-rg' `
            -ImageVmName 'image-vm' `
            -OrchestrationVmName 'orchestration-vm' `
            -CurrentRunCommandName 'current-cleanup'

        $global:ImageBuildTestDeletedUris.Count | Should -Be 3
        ($global:ImageBuildTestDeletedUris -join "`n") | Should -Match '/virtualMachines/image-vm/runCommands/customization-one\?'
        ($global:ImageBuildTestDeletedUris -join "`n") | Should -Match '/virtualMachines/image-vm/runCommands/customization-two\?'
        ($global:ImageBuildTestDeletedUris -join "`n") | Should -Match '/virtualMachines/orchestration-vm/runCommands/previous-restart\?'
        ($global:ImageBuildTestDeletedUris -join "`n") | Should -Not -Match '/runCommands/current-cleanup\?'
        @($global:ImageBuildTestImageRunCommands).Count | Should -Be 0
        @($global:ImageBuildTestOrchestrationRunCommands).Count | Should -Be 2
        $global:ImageBuildTestImageGetCount | Should -Be 2
        $global:ImageBuildTestOrchestrationGetCount | Should -Be 1
    }

    It 'passes the active cleanup command name from every Bicep call site' {
        $batchModule = Get-Content -LiteralPath $batchModulePath -Raw
        $customizeModule = Get-Content -LiteralPath $customizeModulePath -Raw

        $batchModule | Should -Match "name: 'CurrentRunCommandName'[\s\S]*?value: removeRunCommandName"
        $customizeModule | Should -Match "name: 'CurrentRunCommandName'[\s\S]*?value: removeMicrosoftSoftwareRunCommandName"
    }

    It 'keeps customization batches below the Managed Run Command limit' {
        $customizeModule = Get-Content -LiteralPath $customizeModulePath -Raw
        $customizeModule | Should -Match 'var customizationBatchSize = 20'
    }

    It 'isolates customization deployment names by build VM, phase, batch, and full customizer name' {
        $batchModule = Get-Content -LiteralPath $batchModulePath -Raw
        $expectedName = 'name: ''${take(customization.name, 50)}-${uniqueString(resourceGroup().id, imageVmName, batchContext, string(batchIndex), customization.name)}'''
        $batchModule.Contains($expectedName) | Should -Be $true
        $batchModule | Should -Not -Match 'customizationDeploymentSuffix'
        $customizeModule = Get-Content -LiteralPath $customizeModulePath -Raw
        $customizeModule | Should -Match "batchContext: 'custom'"
        $customizeModule | Should -Match "batchContext: 'vdi'"
    }

    It 'compiles both customization phases to readable deployment names with a full-name hash' {
        $armTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\imageBuild\imageBuild.json') -Raw
        $expectedName = "[format('{0}-{1}', take(parameters('customizations')[copyIndex()].name, 50), uniqueString(resourceGroup().id, parameters('imageVmName'), parameters('batchContext'), string(parameters('batchIndex')), parameters('customizations')[copyIndex()].name))]"
        $namePattern = '"name":\s*"' + [regex]::Escape($expectedName) + '"'
        [regex]::Matches($armTemplate, $namePattern).Count | Should -Be 2
    }

    It 'preserves short readable names and bounds long deployment names at 64 characters' {
        foreach ($customizerName in @('windows-11-rsat', ('A' * 49), ('A' * 50), ('A' * 51), ('A' * 80))) {
            $prefixLength = [Math]::Min($customizerName.Length, 50)
            $deploymentName = '{0}-{1}' -f $customizerName.Substring(0, $prefixLength), '123456789abcd'
            ($deploymentName.Length -le 64) | Should -Be $true
            if ($customizerName.Length -le 50) {
                $deploymentName | Should -Be "$customizerName-123456789abcd"
            } else {
                $deploymentName.Length | Should -Be 64
            }
        }
    }
}
