BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $sharedPolicyPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\vmApplications.bicep'
    $sharedDefinitionPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\modules\vmApplications.policyDefinition.bicep'
    $sharedMonitoringPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\monitoring.bicep'
    $sharedGuestAttestationPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\guestAttestation.bicep'
    $sharedManagedDiskPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\managedDiskNetworkAccess.bicep'
    $sharedAuthoringPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\docs\AUTHORING.md'
    $automatedPolicyPath = Join-Path $repoRoot 'deployments\automatedHostPools\policy\main.bicep'
    $addOnPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostPolicy\main.bicep'
    $formPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostPolicy\uiFormDefinition.json'
    $examplePath = Join-Path $repoRoot 'customer-examples\parameters\add-ons\sessionHostPolicy.parameters.json'
    $templateSpecsPath = Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'
}

Describe 'SessionHost script regression checks' {
    It 'validates Initialize-SessionHost validation' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $scriptPath = Join-Path -Path $repoRoot -ChildPath 'deployments\shared\scripts\Initialize-SessionHost.ps1'
        $scriptContent = Get-Content -LiteralPath $scriptPath -Raw

        $tokens = $null
        $parseErrors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count -gt 0) {
            throw "Initialize-SessionHost.ps1 has $($parseErrors.Count) PowerShell parse error(s)."
        }
        if (Get-Content -LiteralPath $scriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
            throw 'Initialize-SessionHost.ps1 contains non-ASCII content.'
        }

        $downloadFunction = $ast.Find({
                param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Get-InstallerFromUrl'
            }, $true)
        if (-not $downloadFunction) {
            throw 'Get-InstallerFromUrl was not found.'
        }

        $downloadFunctionText = $downloadFunction.Extent.Text
        if ($downloadFunctionText -notmatch '\[int\]\$MaxAttempts\s*=\s*3') {
            throw 'Installer downloads do not default to three attempts.'
        }
        if ($downloadFunctionText -notmatch '\[int\]\$TimeoutSeconds\s*=\s*120') {
            throw 'Installer downloads do not have the expected bounded timeout.'
        }
        if ($downloadFunctionText -notmatch 'Invoke-WebRequest[\s\S]*-TimeoutSec\s+\$TimeoutSeconds') {
            throw 'Installer downloads do not apply the bounded timeout.'
        }
        if ($downloadFunctionText -notmatch 'For\s*\(\$Attempt\s*=\s*1;\s*\$Attempt\s*-le\s*\$MaxAttempts') {
            throw 'Installer downloads do not retry up to MaxAttempts.'
        }
        if ($downloadFunctionText -notmatch 'Remove-Item\s+-Path\s+\$DestinationPath') {
            throw 'Installer downloads do not remove partial files after failed attempts.'
        }
        if ($downloadFunctionText -notmatch 'Start-Sleep\s+-Seconds\s+\$RetryDelaySeconds') {
            throw 'Installer downloads do not delay between attempts.'
        }

        if ($scriptContent -notmatch 'Write-Error\s+-Message\s+"Initialization failed:') {
            throw 'Initialization failures are not surfaced in Run Command output.'
        }
    }
}














Describe 'Session-host FSLogix antivirus exclusions' {
    It 'omits temporary VHDX exclusions while retaining FSLogix directories in <RelativePath>' -TestCases @(
        @{ RelativePath = 'deployments\shared\scripts\Initialize-SessionHost.ps1' }
        @{ RelativePath = 'deployments\automatedHostPools\scripts\Initialize-SessionHost.ps1' }
    ) {
        param($RelativePath)
        $source = Get-Content -LiteralPath (Join-Path $repoRoot $RelativePath) -Raw
        $parseErrors = $null
        $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0
        $source | Should -Not -Match '[^\x00-\x7F]'
        $assignments = @($ast.FindAll({
            param($node)
            $node -is [Management.Automation.Language.AssignmentStatementAst] -and
                $node.Left.Extent.Text -eq '$LocalPathExclusions'
        }, $true))
        $assignments.Count | Should -Be 1
        $paths = & ([scriptblock]::Create($assignments[0].Extent.Text + "`n`$LocalPathExclusions"))
        $paths.Count | Should -Be 3
        $paths | Should -Contain "$env:ProgramData\FSLogix"
        $paths | Should -Contain "$env:ProgramFiles\FSLogix\Apps"
        $paths | Should -Contain "$env:SystemDrive\Users\*\AppData\Local\FSLogix"
        $source.Contains('"$env:SystemRoot\Temp\*\*.vhdx"') | Should -BeFalse
        $source.Contains('"$env:SystemDrive\Users\*\AppData\Local\Temp\*\*.vhdx"') | Should -BeFalse
    }
}

Describe 'Session-host MSI failure propagation' {
    BeforeAll {
        $scriptPath = Join-Path $repoRoot 'deployments\shared\scripts\Initialize-SessionHost.ps1'
        $ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$null)
        $function = $ast.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Invoke-MsiWithRetry'
        }, $true)
        . ([scriptblock]::Create($function.Extent.Text))
        function Write-Log { param($Message, $Category) }
    }

    BeforeEach {
        $script:msiExitCodes = @(0)
        $script:msiInvocationCount = 0
        $script:installationContinued = $false
        Mock Write-Log {}
        Mock Start-Sleep {}
        Mock Start-Process {
            $exitCode = $script:msiExitCodes[$script:msiInvocationCount]
            $script:msiInvocationCount++
            [pscustomobject]@{ ExitCode = $exitCode }
        }
    }

    It 'preserves successful MSI exit code <ExitCode>' -TestCases @(
        @{ ExitCode = 0 }
        @{ ExitCode = 3010 }
    ) {
        param($ExitCode)
        $script:msiExitCodes = @($ExitCode)
        Invoke-MsiWithRetry -DisplayName 'Test installer' -ArgumentList @('/i', 'test.msi') -LogPath 'test-msi.log' |
            Should -Be $ExitCode
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'stops subsequent installation work on MSI exit code <ExitCode>' -TestCases @(
        @{ ExitCode = 1603 }
        @{ ExitCode = 1619 }
    ) {
        param($ExitCode)
        $script:msiExitCodes = @($ExitCode)
        {
            Invoke-MsiWithRetry -DisplayName 'Test installer' -ArgumentList @('/i', 'test.msi') -LogPath 'test-msi.log'
            $script:installationContinued = $true
        } | Should -Throw "*Test installer*Exit code $ExitCode*test-msi.log*"
        $script:installationContinued | Should -Be $false
        Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $Category -eq 'Error' }
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'retries an installer-busy result before succeeding' {
        $script:msiExitCodes = @(1618, 0)
        Invoke-MsiWithRetry -DisplayName 'Test installer' -ArgumentList @('/i', 'test.msi') -LogPath 'test-msi.log' |
            Should -Be 0
        Should -Invoke Start-Process -Times 2 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 30 }
    }

    It 'fails after 20 installer-busy attempts with the MSI log path' {
        $script:msiExitCodes = @(1618) * 20
        {
            Invoke-MsiWithRetry -DisplayName 'Test installer' -ArgumentList @('/i', 'test.msi') -LogPath 'test-msi.log'
        } | Should -Throw '*20 attempts*1618*test-msi.log*'
        Should -Invoke Start-Process -Times 20 -Exactly
        Should -Invoke Start-Sleep -Times 19 -Exactly
    }

    It 'propagates process-launch errors without retrying' {
        Mock Start-Process { throw 'MSI process launch failed' }
        {
            Invoke-MsiWithRetry -DisplayName 'Test installer' -ArgumentList @('/i', 'test.msi') -LogPath 'test-msi.log'
        } | Should -Throw '*MSI process launch failed*'
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }
}

Describe 'Session-host agent source fallback' {
    BeforeAll {
        $scriptPath = Join-Path $repoRoot 'deployments\shared\scripts\Initialize-SessionHost.ps1'
        $source = Get-Content -LiteralPath $scriptPath -Raw
        $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$null)
        foreach ($helperName in @('Invoke-MsiWithRetry', 'Get-InstallerFromUrl', 'Get-LatestAgentInstaller')) {
            $helper = $ast.Find({
                param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $helperName
            }, $true)
            . ([scriptblock]::Create($helper.Extent.Text))
        }
        function Write-Log { param($Message, $Category) }
        $start = $source.IndexOf('$AgentInstalled = $false', [StringComparison]::Ordinal)
        $end = $source.IndexOf('# Wait for and start the boot loader service', $start, [StringComparison]::Ordinal)
        if ($start -lt 0 -or $end -lt 0) { throw 'Agent installation block was not found.' }
        $installAgent = [scriptblock]::Create($source.Substring($start, $end - $start))
    }

    BeforeEach {
        $AgentUrl = 'https://example.invalid/custom-agent.msi'
        $AgentBootLoaderUrl = 'https://example.invalid/bootloader.msi'
        $RegistrationToken = 'test-registration-token'
        $DownloadFolder = $TestDrive
        $script:agentEvents = [System.Collections.Generic.List[string]]::new()
        $script:urlDownloadSucceeds = $true
        $script:endpointDownloadSucceeds = $true
        $script:bootLoaderDownloadSucceeds = $true
        $script:agentMsiExitCodes = @(0)
        $script:agentMsiCalls = 0
        Mock Write-Log {}
        Mock Start-Sleep {}
        Mock Get-InstallerFromUrl {
            param($Url, $DestinationPath, $DisplayName)
            if ($DisplayName -eq 'RD Agent Boot Loader') {
                $script:agentEvents.Add('BootLoaderDownload')
                return $script:bootLoaderDownloadSucceeds
            }
            $script:agentEvents.Add('UrlDownload')
            return $script:urlDownloadSucceeds
        }
        Mock Get-LatestAgentInstaller {
            $script:agentEvents.Add('EndpointDownload')
            if ($script:endpointDownloadSucceeds) { Join-Path $TestDrive 'RDAgent.msi' }
        }
        Mock Start-Process {
            param($FilePath, $ArgumentList)
            if ($ArgumentList -contains "REGISTRATIONTOKEN=$RegistrationToken") {
                $script:agentEvents.Add('AgentInstall')
                $exitCode = $script:agentMsiExitCodes[$script:agentMsiCalls]
                $script:agentMsiCalls++
                return [pscustomobject]@{ ExitCode = $exitCode }
            }
            $script:agentEvents.Add('BootLoaderInstall')
            [pscustomobject]@{ ExitCode = 0 }
        }
    }

    It 'uses the provided <Kind> URL without endpoint discovery on MSI success <ExitCode>' -TestCases @(
        @{ Kind = 'custom'; Url = 'https://example.invalid/custom-agent.msi'; ExitCode = 0 }
        @{ Kind = 'default'; Url = 'https://go.microsoft.com/fwlink/?linkid=2310011'; ExitCode = 0 }
        @{ Kind = 'custom requiring restart'; Url = 'https://example.invalid/custom-agent.msi'; ExitCode = 3010 }
    ) {
        param($Kind, $Url, $ExitCode)
        $AgentUrl = $Url
        $script:agentMsiExitCodes = @($ExitCode)
        & $installAgent
        ($script:agentEvents -join ',') | Should -Be 'UrlDownload,AgentInstall,BootLoaderDownload,BootLoaderInstall'
        Should -Invoke Get-InstallerFromUrl -Times 1 -Exactly -ParameterFilter { $Url -eq $AgentUrl -and $DisplayName -eq 'RD Agent' }
        Should -Invoke Get-LatestAgentInstaller -Times 0 -Exactly
    }

    It 'falls back to the endpoint after a URL download failure' {
        $script:urlDownloadSucceeds = $false
        & $installAgent
        ($script:agentEvents -join ',') | Should -Be 'UrlDownload,EndpointDownload,AgentInstall,BootLoaderDownload,BootLoaderInstall'
    }

    It 'falls back to the endpoint after a thrown URL download error' {
        Mock Get-InstallerFromUrl { throw 'URL unavailable' } -ParameterFilter { $DisplayName -eq 'RD Agent' }
        & $installAgent
        ($script:agentEvents -join ',') | Should -Be 'EndpointDownload,AgentInstall,BootLoaderDownload,BootLoaderInstall'
    }

    It 'falls back to the endpoint after URL MSI exit code <ExitCode>' -TestCases @(
        @{ ExitCode = 1603 }
        @{ ExitCode = 1619 }
    ) {
        param($ExitCode)
        $script:agentMsiExitCodes = @($ExitCode, 0)
        & $installAgent
        ($script:agentEvents -join ',') | Should -Be 'UrlDownload,AgentInstall,EndpointDownload,AgentInstall,BootLoaderDownload,BootLoaderInstall'
    }

    It 'uses endpoint discovery directly when no URL is provided' {
        $AgentUrl = ''
        & $installAgent
        ($script:agentEvents -join ',') | Should -Be 'EndpointDownload,AgentInstall,BootLoaderDownload,BootLoaderInstall'
    }

    It 'stops before boot-loader work when both downloads fail' {
        $script:urlDownloadSucceeds = $false
        $script:endpointDownloadSucceeds = $false
        { & $installAgent } | Should -Throw '*Failed to download or install RD Agent from all available sources*'
        ($script:agentEvents -join ',') | Should -Be 'UrlDownload,EndpointDownload'
    }

    It 'stops before boot-loader work when both installations fail' {
        $script:agentMsiExitCodes = @(1603, 1603)
        { & $installAgent } | Should -Throw '*Failed to download or install RD Agent from all available sources*'
        ($script:agentEvents -join ',') | Should -Be 'UrlDownload,AgentInstall,EndpointDownload,AgentInstall'
    }

    It 'does not retry the agent when the boot-loader download fails' {
        $script:bootLoaderDownloadSucceeds = $false
        { & $installAgent } | Should -Throw '*Failed to download RD Agent Boot Loader*'
        ($script:agentEvents -join ',') | Should -Be 'UrlDownload,AgentInstall,BootLoaderDownload'
        Should -Invoke Get-LatestAgentInstaller -Times 0 -Exactly
    }
}

Describe 'Shared session-host policy orchestration' {
    BeforeAll {
        $sharedPolicy = Get-Content -LiteralPath $sharedPolicyPath -Raw
        $sharedDefinition = Get-Content -LiteralPath $sharedDefinitionPath -Raw
        $sharedMonitoring = Get-Content -LiteralPath $sharedMonitoringPath -Raw
        $sharedGuestAttestation = Get-Content -LiteralPath $sharedGuestAttestationPath -Raw
        $sharedManagedDisk = Get-Content -LiteralPath $sharedManagedDiskPath -Raw
        $sharedAuthoring = Get-Content -LiteralPath $sharedAuthoringPath -Raw
        $automatedPolicy = Get-Content -LiteralPath $automatedPolicyPath -Raw
        $addOn = Get-Content -LiteralPath $addOnPath -Raw
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $example = Get-Content -LiteralPath $examplePath -Raw | ConvertFrom-Json
        $templateSpecs = Get-Content -LiteralPath $templateSpecsPath -Raw
    }

    It 'has one shared VM Application policy definition source' {
        $sharedDefinition | Should -Match "param policyDefinitionName string = 'avdSessionHostVmApplication-Modify'"
        @(
            Get-ChildItem -LiteralPath (Join-Path $repoRoot 'deployments') -Filter 'sessionHostVmApplication.policyDefinition.bicep' -Recurse
        ).Count | Should -Be 0
        @(
            Get-ChildItem -LiteralPath (Join-Path $repoRoot 'deployments') -Filter 'vmApplications.policyDefinition.bicep' -Recurse
        ).Count | Should -Be 1
    }

    It 'uses the shared orchestration from automated and standalone entry points' {
        $automatedPolicy | Should -Match "shared/modules/orchestration/sessionHostPolicy/vmApplications.bicep"
        $addOn | Should -Match "shared/modules/orchestration/sessionHostPolicy/vmApplications.bicep"
        $automatedPolicy | Should -Match "shared/modules/orchestration/sessionHostPolicy/monitoring.bicep"
        $addOn | Should -Match "shared/modules/orchestration/sessionHostPolicy/monitoring.bicep"
        $automatedPolicy | Should -Match "shared/modules/orchestration/sessionHostPolicy/guestAttestation.bicep"
        $addOn | Should -Match "shared/modules/orchestration/sessionHostPolicy/guestAttestation.bicep"
        $automatedPolicy | Should -Match "shared/modules/orchestration/sessionHostPolicy/managedDiskNetworkAccess.bicep"
        $addOn | Should -Match "shared/modules/orchestration/sessionHostPolicy/managedDiskNetworkAccess.bicep"
        $automatedPolicy | Should -Match 'sessionHostVmApplicationPolicyAssignmentResourceId'
    }

    It 'has one shared source for each extracted policy definition' {
        $expectedDefinitions = @(
            'azureMonitorAgent.policyDefinition.bicep'
            'configureSessionHost.policyDefinition.bicep'
            'guestAttestation.policyDefinition.bicep'
            'managedDiskNetworkAccess.policyDefinition.bicep'
            'monitoringAssociation.policyDefinition.bicep'
            'networkInterfaceAcceleratedNetworking.policyDefinition.bicep'
            'privateCustomization.policyDefinition.bicep'
            'sessionHostCompute.policyDefinition.bicep'
            'systemAssignedIdentity.policyDefinition.bicep'
            'virtualMachine-diskEncryptionSet.policyDefinition.bicep'
            'vmApplications.policyDefinition.bicep'
        )

        foreach ($definition in $expectedDefinitions) {
            @(
                Get-ChildItem -LiteralPath (Join-Path $repoRoot 'deployments') -Filter $definition -Recurse
            ).Count | Should -Be 1
        }
    }

    It 'keeps all policy implementation and authoring assets in the shared domain' {
        @(
            Get-ChildItem -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\policy') -Filter '*.bicep' -Recurse |
                Where-Object { $_.FullName -ne $automatedPolicyPath }
        ).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\policy\AUTHORING.md') | Should -Be $false
        $sharedAuthoring | Should -Match 'All policy definitions, initiatives, assignment helpers, and nested'
        $sharedAuthoring | Should -Match 'does not need multiple current consumers to belong here'
    }

    It 'uses deterministic assignment names' {
        $sharedPolicy | Should -Match "modules/vmApplicationsAssignment.bicep"
        $sharedPolicy | Should -Match "ownershipTagName = 'FederalAVD-SessionHostPolicy-Owner'"
        $sharedPolicy | Should -Match 'already managed by session-host policy owner'
        $assignmentModule = Get-Content -LiteralPath (Join-Path (Split-Path $sharedDefinitionPath) 'vmApplicationsAssignment.bicep') -Raw
        $assignmentModule | Should -Match "name: 'avd-sh-vm-applications'"
        $assignmentModule | Should -Not -Match 'Microsoft.PolicyInsights/remediations|createRemediation'
        $sharedMonitoring | Should -Match "name: 'avd-sh-monitor'"
        $sharedMonitoring | Should -Match "name: 'avd-sh-monitor-identity'"
        $sharedGuestAttestation | Should -Match "name: 'avd-sh-attest'"
        $sharedManagedDisk | Should -Match "name: 'avd-sh-managed-disk-network'"
    }

    It 'targets an explicit dedicated resource group' {
        $addOn | Should -Match 'param targetResourceGroupName string'
        $sharedPolicy | Should -Match 'param targetResourceGroupName string'
        $form.view.outputs.kind | Should -Be 'Subscription'
        $form.view.outputs.parameters.targetResourceGroupName | Should -Be "[steps('basics').targetResourceGroupName]"
    }

    It 'keeps Form View outputs aligned with the entry template' {
        $formParameterNames = @($form.view.outputs.parameters.PSObject.Properties.Name | Sort-Object)
        $templateParameterNames = @(
            [regex]::Matches($addOn, '(?m)^param\s+([A-Za-z0-9_]+)\s+') |
                ForEach-Object { $_.Groups[1].Value } |
                Sort-Object
        )
        $formParameterNames | Should -Be $templateParameterNames

        $policyStep = $form.view.properties.steps | Where-Object { $_.name -eq 'policySettings' }
        $applicationSettings = $policyStep.elements | Where-Object { $_.name -eq 'applicationSettings' }
        $platformSettings = $policyStep.elements | Where-Object { $_.name -eq 'platformSettings' }
        $grid = $applicationSettings.elements | Where-Object { $_.name -eq 'vmApplications' }
        @($grid.constraints.columns.id) | Should -Be @(
            'packageReferenceId'
            'order'
            'treatFailureAsDeploymentFailure'
        )
        @($grid.constraints.columns.element.type | Select-Object -Unique) |
            Should -Be 'Microsoft.Common.DropDown'

        @($applicationSettings.elements + $platformSettings.elements | Where-Object { $_.type -eq 'Microsoft.Common.CheckBox' } | ForEach-Object { $_.name }) |
            Should -Be @(
                'enableVmApplications'
                'enableMonitoring'
                'enableGuestAttestation'
                'enableManagedDiskNetworkAccess'
            )
        @($policyStep.elements.elements | Where-Object { $_.name -eq 'createRemediation' }).Count | Should -Be 0
        ($platformSettings.elements | Where-Object { $_.name -eq 'dataCollectionRule' }).constraints.required |
            Should -Be $true
    }

    It 'selects latest VM Applications from an Azure Compute Gallery' {
        $basicsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'basics' }
        $policyStep = $form.view.properties.steps | Where-Object { $_.name -eq 'policySettings' }
        $applicationSettings = $policyStep.elements | Where-Object { $_.name -eq 'applicationSettings' }
        $subscriptionsApi = $basicsStep.elements | Where-Object { $_.name -eq 'subscriptionsApi' }
        $gallerySubscription = $applicationSettings.elements | Where-Object { $_.name -eq 'gallerySubscription' }
        $galleriesApi = $applicationSettings.elements | Where-Object { $_.name -eq 'galleriesApi' }
        $applicationsApi = $applicationSettings.elements | Where-Object { $_.name -eq 'applicationsApi' }
        $grid = $applicationSettings.elements | Where-Object { $_.name -eq 'vmApplications' }

        $subscriptionsApi.request.path | Should -Be '/subscriptions?api-version=2022-12-01'
        $gallerySubscription.defaultValue | Should -Be "[steps('basics').resourceScope.subscription.displayName]"
        $gallerySubscription.constraints.allowedValues | Should -Match "steps\('basics'\)\.subscriptionsApi\.value"
        $galleriesApi.request.path | Should -Match '/providers/Microsoft\.Compute/galleries\?api-version=2024-03-03'
        $applicationsApi.request.path | Should -Match '/applications\?api-version=2024-03-03'
        $applicationsApi.request.transforms.list | Should -Be 'value|[*].{label:name, value:id}'
        $grid.constraints.columns[0].element.constraints.allowedValues | Should -Match "steps\('policySettings'\)\.applicationSettings\.applicationsApi\.transformed\.list"
        $grid.constraints.columns[0].element.constraints.allowedValues | Should -Match '/versions/latest'
    }

    It 'maps all four capabilities in the direct deployment example' {
        $example.parameters.vmApplications.value.Count | Should -Not -Be 0
        $example.parameters.enableMonitoring.value | Should -Be $true
        $example.parameters.dataCollectionRuleResourceId.value | Should -Match '/providers/Microsoft.Insights/dataCollectionRules/'
        $example.parameters.enableGuestAttestation.value | Should -Be $true
        $example.parameters.enableManagedDiskNetworkAccess.value | Should -Be $true
    }

    It 'does not expose session-host guest configuration' {
        $addOn | Should -Not -Match 'configureSessionHost|sessionHostConfiguration|FSLogix|virtualMachinesTimeZone'
        (@($form.view.outputs.parameters.PSObject.Properties.Name) -join ',') | Should -Not -Match 'configureFSLogix'
        (@($form.view.outputs.parameters.PSObject.Properties.Name) -join ',') | Should -Not -Match 'virtualMachinesTimeZone'
    }

    It 'registers the add-on for Template Spec publishing' {
        $templateSpecs | Should -Match "Purpose = 'session-host-policy'"
        $templateSpecs | Should -Match "FolderName = 'sessionHostPolicy'"
    }
}
