BeforeAll {
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $standardFormPath = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'
    $bicepPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $orchestratorPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $armPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json'
    $policyAdapterPath = Join-Path $repoRoot 'deployments\automatedHostPools\policy\main.bicep'
    $availabilitySetAdapterPath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\availabilitySet.bicep'
    $availabilitySetPolicyPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\modules\virtualMachine-availabilitySet.policyDefinition.bicep'
    $creationSettings = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\creationSettings.bicep') -Raw
    $controlPlaneModulePath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\controlPlane.bicep'
    $readmePath = Join-Path $repoRoot 'deployments\automatedHostPools\README.md'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $policyAdapterPath = Join-Path $repoRoot 'deployments\automatedHostPools\policy\main.bicep'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $bicepPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    function Get-DynamicScheduleColumns {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $controlPlane = $form.view.properties.steps | Where-Object { $_.name -eq 'controlPlane' }
        $dynamicScaling = $controlPlane.elements | Where-Object { $_.name -eq 'dynamicScaling' }
        $scheduleGrid = $dynamicScaling.elements | Where-Object { $_.name -eq 'schedules' }
        return @($scheduleGrid.constraints.columns)
    }
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $readmePath = Join-Path $repoRoot 'deployments\automatedHostPools\README.md'
    $bicepPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $armPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json'
    $exampleParametersPath = Join-Path $repoRoot 'customer-examples\parameters\automatedHostPools\example.automatedHostPool.parameters.json'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $entryTemplatePath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $permissionsPath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\permissions.bicep'
    $readmePath = Join-Path $repoRoot 'deployments\automatedHostPools\README.md'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $entryTemplatePath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $controlPlanePath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\controlPlane.bicep'
    $readmePath = Join-Path $repoRoot 'deployments\automatedHostPools\README.md'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $policyPath = Join-Path $repoRoot 'deployments\automatedHostPools\policy\main.bicep'
    $entryTemplatePath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $controlPlanePath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\controlPlane.bicep'
    $permissionsPath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\permissions.bicep'
    $policyDefinitionPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy\modules\vmApplications.policyDefinition.bicep'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $armPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $bicepPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $armPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json'
    $updateScriptPath = Join-Path $repoRoot 'deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
}

Describe 'Automated host-pool mandatory credential vault choice' {
    It 'offers only create or existing above secrets and keeps encryption choices aligned' {
        $form = Get-Content $formPath -Raw | ConvertFrom-Json
        $standardForm = Get-Content $standardFormPath -Raw | ConvertFrom-Json
        $credentials = (($form.view.properties.steps | Where-Object name -eq hosts).elements | Where-Object name -eq credentials)
        $source = $credentials.elements | Where-Object name -eq source
        $selector = $credentials.elements | Where-Object name -eq keyVault
        $source.constraints.required | Should -BeTrue
        @($source.constraints.allowedValues.value) | Should -Be @('create', 'existing')
        $source.defaultValue | Should -Be 'Create the Shared AVD Service Key Vault and Create the Following Secrets'
        $credentials.elements[0].name | Should -Be 'source'
        $selector.constraints.required | Should -BeTrue
        $state = @{ hosts = @{ identity = @{ machineIdentity = 'ActiveDirectoryDomainServices' }; credentials = @{
            source = 'create'; keyVault = @{ id = '/vault/existing' }
            virtualMachineAdminUserName = 'test-admin'; virtualMachineAdminPassword = 'test-only-value'
            domainJoinUserPrincipalName = 'test-join@example.test'; domainJoinUserPassword = 'test-only-value'
        } } }
        foreach ($choice in @('create', 'existing')) {
            $state.hosts.credentials.source = $choice
            Invoke-CuiExpression $selector.visible $state | Should -Be ($choice -eq 'existing')
            Invoke-CuiExpression $form.view.outputs.parameters.credentialsKeyVaultResourceId $state |
                Should -Be $(if ($choice -eq 'existing') { '/vault/existing' } else { '' })
            foreach ($name in @('virtualMachineAdminUserName', 'virtualMachineAdminPassword', 'domainJoinUserPrincipalName', 'domainJoinUserPassword')) {
                $field = $credentials.elements | Where-Object name -eq $name
                $field.constraints.required | Should -BeTrue
                Invoke-CuiExpression $field.visible $state | Should -Be ($choice -eq 'create')
                Invoke-CuiExpression $form.view.outputs.parameters.$name $state |
                    Should -Be $(if ($choice -eq 'create') { $state.hosts.credentials[$name] } else { '' })
            }
        }
        $automatedChoice = ((($form.view.properties.steps | Where-Object name -eq zeroTrust).elements | Where-Object name -eq keyManagement).elements | Where-Object name -eq useExistingEncryptionKv)
        $standardChoice = ((($standardForm.view.properties.steps | Where-Object name -eq zeroTrust).elements | Where-Object name -eq keyManagement).elements | Where-Object name -eq useExistingEncryptionKv)
        $automatedChoice.label | Should -Be $standardChoice.label
        $automatedChoice.defaultValue | Should -Be $standardChoice.defaultValue
        @($automatedChoice.constraints.allowedValues.label) | Should -Be @($standardChoice.constraints.allowedValues.label)
        @($automatedChoice.constraints.allowedValues.value) | Should -Be @($standardChoice.constraints.allowedValues.value)
    }
}

Describe 'Automated host-pool optional session desktop friendly name' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $template = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $controlPlane = $form.view.properties.steps | Where-Object name -eq 'controlPlane'
        $workspace = $controlPlane.elements | Where-Object name -eq 'workspace'
        $friendlyName = $workspace.elements | Where-Object name -eq 'desktopFriendlyName'
        $controlPlaneTemplate = $template.resources.controlPlane.properties.template
        $helperTemplate = $template.resources.deploymentHelper.properties.template
    }

    It 'allows the Portal field to be blank while retaining its maximum length validation' {
        $friendlyName.constraints.required | Should -Be $false
        $friendlyName.defaultValue | Should -Be ''
        $friendlyName.constraints.validations[0].isValid |
            Should -Be "[lessOrEquals(length(steps('controlPlane').workspace.desktopFriendlyName), 20)]"
        $form.view.outputs.parameters.desktopFriendlyName |
            Should -Be "[steps('controlPlane').workspace.desktopFriendlyName]"
    }

    It 'allows deployment parameters to omit the name or explicitly supply an empty string' {
        $parameter = $template.parameters.desktopFriendlyName
        $parameter.type | Should -Be 'string'
        ($parameter.PSObject.Properties.Name -contains 'defaultValue') | Should -Be $true
        $parameter.defaultValue | Should -Be ''
        ($parameter.PSObject.Properties.Name -contains 'minLength') | Should -Be $false
        $parameter.maxLength | Should -Be 20
    }

    It 'passes optional and supplied names unchanged to both deployment modules' {
        foreach ($moduleName in @('controlPlane', 'deploymentHelper')) {
            $template.resources.$moduleName.properties.parameters.desktopFriendlyName.value |
                Should -Be "[parameters('desktopFriendlyName')]"
        }
        $controlPlaneTemplate.parameters.desktopFriendlyName.defaultValue | Should -Be ''
        $controlPlaneTemplate.resources.applicationGroup.properties.parameters.friendlyName.value |
            Should -Be "[parameters('desktopFriendlyName')]"
    }

    It 'skips the SessionDesktop update and its helper permissions when the name is empty' {
        $controlPlaneTemplate.resources.updateDesktopFriendlyName.condition |
            Should -Be "[not(empty(parameters('desktopFriendlyName')))]"
        $helperTemplate.variables.roleAssignmentsControlPlane |
            Should -Match "^\[if\(not\(empty\(parameters\('desktopFriendlyName'\)\)\)"
        $helperTemplate.variables.roleAssignmentsControlPlane | Should -Match 'createArray\(\)\)\]$'
        $applicationGroupTemplate = $controlPlaneTemplate.resources.applicationGroup.properties.template
        $applicationGroupTemplate.resources.applicationGroup.properties.friendlyName |
            Should -Be "[if(not(empty(parameters('friendlyName'))), parameters('friendlyName'), null())]"
    }
}

Describe 'Automated host-pool AVD Private Link virtual networks' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $controlPlaneModule = Get-Content -LiteralPath $controlPlaneModulePath -Raw
        $standardControlPlaneModule = Get-Content -LiteralPath (
            Join-Path $repoRoot 'deployments\hostpools\modules\control-plane\controlPlane.bicep'
        ) -Raw
        $sharedWorkspaceModule = Get-Content -LiteralPath (
            Join-Path $repoRoot 'deployments\shared\modules\orchestration\avdWorkspace\avdWorkspace.bicep'
        ) -Raw
    }

    It 'keeps only the host-pool connection virtual network in the automated core' {
        $controlPlaneModule | Should -Match "resource hostPoolPrivateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if"
        $controlPlaneModule | Should -Match 'location: hostPoolPrivateEndpointVirtualNetwork!\.location'
        $controlPlaneModule | Should -Not -Match 'indexOf\('
        $controlPlaneModule | Should -Not -Match 'workspaceFeedPrivateEndpoint'
        $controlPlaneModule | Should -Not -Match 'globalFeedPrivateEndpoint'
    }

    It 'keeps only the host-pool connection virtual network in the standard core' {
        $standardControlPlaneModule | Should -Match "resource hostPoolPrivateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if"
        $standardControlPlaneModule | Should -Match 'location: hostPoolPrivateEndpointVirtualNetwork!\.location'
        $standardControlPlaneModule | Should -Not -Match 'indexOf\('
        $standardControlPlaneModule | Should -Not -Match 'workspaceFeedPrivateEndpoint'
        $standardControlPlaneModule | Should -Not -Match 'globalFeedPrivateEndpoint'
    }

    It 'uses independent conditional workspace feed and global-feed virtual networks in Shared Services' {
        $sharedWorkspaceModule | Should -Match "resource workspaceFeedVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if"
        $sharedWorkspaceModule | Should -Match "resource globalFeedVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if"
        $sharedWorkspaceModule | Should -Not -Match 'indexOf\('
    }

    It 'matches the standard form Private Link subsection headers' {
        $zeroTrustStep = $form.view.properties.steps | Where-Object { $_.name -eq 'zeroTrust' }
        $privateLink = $zeroTrustStep.elements | Where-Object { $_.name -eq 'avdPrivateLink' }
        $textBlocks = @($privateLink.elements | Where-Object { $_.type -eq 'Microsoft.Common.TextBlock' })

        ($textBlocks.options.text -contains 'Remote Session Connections') | Should -Be $true
        ($textBlocks.options.text -contains 'Workspace Feed') | Should -Be $true
        ($textBlocks.options.text -contains 'Global Feed') | Should -Be $true
        ($textBlocks | Where-Object { $_.name -eq 'hostPoolHeader' }).visible |
            Should -Be "[steps('zeroTrust').avdPrivateLink.enablePrivateLink]"
        ($textBlocks | Where-Object { $_.name -eq 'workspaceFeedHeader' }).visible |
            Should -Be "[and(steps('zeroTrust').avdPrivateLink.enablePrivateLink, not(equals(steps('zeroTrust').avdPrivateLink.privateRoutes, 'HostPool')))]"
        ($textBlocks | Where-Object { $_.name -eq 'globalFeedHeader' }).visible |
            Should -Match "equals\(steps\('zeroTrust'\)\.avdPrivateLink\.privateRoutes, 'All'\)"
    }
}

Describe 'Automated host-pool Private DNS visibility' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $zeroTrustStep = $form.view.properties.steps | Where-Object { $_.name -eq 'zeroTrust' }
        $paas = $zeroTrustStep.elements | Where-Object { $_.name -eq 'paasConnectivity' }
        $avd = $zeroTrustStep.elements | Where-Object { $_.name -eq 'avdPrivateLink' }
    }

    It 'removes Restricted Backup choices and derives endpoint creation from Private connectivity' {
        $zeroTrustStep.elements.name | Should -Not -Contain 'backupNetworking'
        $paas.elements.name | Should -Not -Contain 'backupConnectivity'
        $form.view.outputs.parameters.deployPrivateEndpoints | Should -Match "scenario, 'Private'"
        $form.view.outputs.parameters.PSObject.Properties.Name | Should -Not -Contain 'paasNetworking'
    }

    It 'gates PaaS DNS discovery by active PaaS consumers independently of AVD' {
    $shared = $zeroTrustStep.elements | Where-Object name -eq paasConnectivity
    $shared.visible | Should -Not -Match 'avdPrivateLink'
    ($shared.elements | Where-Object name -eq privateDNSZonesApi).condition | Should -Match 'paasConnectivity\.privateDNSZonesSubscription\.id'
    ($shared.elements | Where-Object name -eq privateDNSZonesApi).condition | Should -Not -Match 'avdPrivateLink'
}

    It 'owns Key Vault DNS independently and ignores storage CMK when Azure Files is not created' {
        $networking = $zeroTrustStep.elements | Where-Object name -eq 'paasConnectivity'
        $keyVault = $networking.elements | Where-Object name -eq 'vaultPrivateDnsZone'
        $keyVault.visible | Should -Match 'paasConnectivity\.scenario'
        $keyVault.visible | Should -Match 'paasConnectivity\.enablePrivateDNSIntegration'
        $keyVault.visible | Should -Match ([regex]::Escape("and(equals(steps('profiles').profileSolution, 'FSLogix'), steps('profiles').deployStorage, contains(steps('profiles').storage.service, 'AzureFiles'))"))
        $keyVault.visible | Should -Not -Match 'deployBackupPrivateEndpoints'
    }

    It 'ignores hidden storage choices when FSLogix is not the active profile solution' {
        foreach ($element in @($paas) + @($paas.elements)) {
            foreach ($property in @('visible', 'condition')) {
                $expression = $element.$property
                if ($expression -like "*steps('profiles').deployStorage*") {
                    $expression | Should -Match "equals\(steps\('profiles'\)\.profileSolution, 'FSLogix'\)"
                }
            }
        }
        $form.view.outputs.parameters.fslogixKeyManagementStorage | Should -Be "[if(and(equals(steps('profiles').profileSolution, 'FSLogix'), steps('profiles').deployStorage, contains(steps('profiles').storage.service, 'AzureFiles')), steps('zeroTrust').keyManagement.keyManagementStorage, 'PlatformManaged')]"
    }

    It 'keeps PaaS zone outputs aligned with the corresponding selector visibility' {
    foreach ($name in @('backupPrivateDnsZone', 'blobPrivateDnsZone', 'queuePrivateDnsZone')) {
        $selector = $paas.elements | Where-Object name -eq $name
        $selector | Should -Not -BeNullOrEmpty
        $outputName = switch ($name) {
            backupPrivateDnsZone { 'azureBackupPrivateDnsZoneResourceId' }
            blobPrivateDnsZone { 'azureBlobPrivateDnsZoneResourceId' }
            queuePrivateDnsZone { 'azureQueuePrivateDnsZoneResourceId' }
        }
        $form.view.outputs.parameters.$outputName | Should -Match ([regex]::Escape("steps('zeroTrust').paasConnectivity.$name"))
        $selector.constraints.required | Should -Be ($name -ne 'queuePrivateDnsZone')
    }
    foreach ($name in @('fslogixPrivateEndpointSubnetResourceId', 'operationsPrivateEndpointSubnetResourceId')) {
        $form.view.outputs.parameters.$name |
            Should -Match 'paasConnectivity\.subnet\.id'
    }
}

    It 'shows connection DNS for every enabled AVD route but global DNS only for a new global endpoint' {
        $checkbox = $avd.elements | Where-Object name -eq 'enablePrivateDNSIntegration'
        $connection = $avd.elements | Where-Object name -eq 'avdPrivateDnsZone'
        $globalFeed = $avd.elements | Where-Object name -eq 'globalFeedPrivateDnsZone'
        $checkbox.visible | Should -Be "[steps('zeroTrust').avdPrivateLink.enablePrivateLink]"
        $checkbox.label | Should -Be 'Enable AVD Private DNS Zone Integration'
        $connection.label | Should -Be 'Azure Virtual Desktop (connection / feed)'
        $connection.visible | Should -Be "[and(steps('zeroTrust').avdPrivateLink.enablePrivateLink, steps('zeroTrust').avdPrivateLink.enablePrivateDNSIntegration)]"
        $globalFeed.visible | Should -Match "equals\(steps\('zeroTrust'\)\.avdPrivateLink\.privateRoutes, 'All'\)"
        $globalFeed.visible | Should -Match 'enablePrivateDNSIntegration'
        $globalFeed.visible | Should -Match "contains\(steps\('controlPlane'\)\.workspacesApi, 'value'\)"
        $globalFeed.visible | Should -Match "equals\(string\(steps\('controlPlane'\)\.workspacesApi\.value\), 'null'\)"
        $condition = $globalFeed.visible.Substring(1, $globalFeed.visible.Length - 2)
        $form.view.outputs.parameters.globalFeedPrivateDnsZoneResourceId | Should -Be "[if($condition, if(empty(steps('zeroTrust').avdPrivateLink.globalFeedPrivateDnsZone), '', steps('zeroTrust').avdPrivateLink.globalFeedPrivateDnsZone), '')]"
    }

    It 'uses a PaaS DNS subscription and an independently overridable inherited AVD subscription' {
    $shared = $zeroTrustStep.elements | Where-Object name -eq paasConnectivity
    $subscription = $shared.elements | Where-Object name -eq privateDNSZonesSubscription
    $subscription.defaultValue | Should -Be "[steps('basics').subscription.displayName]"
    $subscription.constraints.required | Should -BeTrue
    ($avd.elements | Where-Object name -eq privateDNSZonesSubscription).defaultValue |
        Should -Match 'paasConnectivity\.privateDNSZonesSubscription\.displayName'
    ($avd.elements | Where-Object name -eq privateDNSZonesSubscription).defaultValue |
        Should -Match ([regex]::Escape("steps('basics').subscription.displayName"))
    ($avd.elements | Where-Object name -eq privateDNSZonesApi).request.path |
        Should -Be "[concat(steps('zeroTrust').avdPrivateLink.privateDNSZonesSubscription.id, '/providers/Microsoft.Network/privateDnsZones?api-version=2018-09-01')]"
}

    It 'gates subnet discovery together with each placement selector' {
    $formToCheck = if ($standardForm) { $standardForm } else { $form }
    $zero = $formToCheck.view.properties.steps | Where-Object name -eq zeroTrust
    foreach ($section in $zero.elements | Where-Object name -match 'Networking$|^paasConnectivity$') {
        $api = $section.elements | Where-Object name -eq subnetsApi
        $selector = $section.elements | Where-Object name -eq virtualNetwork
        $api | Should -Not -BeNullOrEmpty
        $api.condition | Should -Match ([regex]::Escape("not(empty(steps('zeroTrust').$($section.name).virtualNetwork.id))"))
        $api.request.path | Should -Match '^\[concat\('
        $selector.constraints.required | Should -BeTrue
    }
}
}

Describe 'Automated host-pool Shared Services create-or-adopt controls' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $orchestrator = Get-Content -LiteralPath $orchestratorPath -Raw
        $profilesStep = $form.view.properties.steps | Where-Object { $_.name -eq 'profiles' }
        $storage = $profilesStep.elements | Where-Object { $_.name -eq 'storage' }
        $operations = $form.view.properties.steps | Where-Object { $_.name -eq 'operationsAndMonitoring' }
        $backup = $operations.elements | Where-Object { $_.name -eq 'backup' }
        $zeroTrustStep = $form.view.properties.steps | Where-Object { $_.name -eq 'zeroTrust' }
        $keyManagement = $zeroTrustStep.elements | Where-Object { $_.name -eq 'keyManagement' }
        $privateEndpoints = $zeroTrustStep.elements | Where-Object { $_.name -eq 'paasConnectivity' }
    }

    It 'creates or adopts the shared FSLogix backup vault and policy' {
        $registerBackup = $backup.elements | Where-Object { $_.name -eq 'registerBackup' }
        $useExistingVault = $backup.elements | Where-Object { $_.name -eq 'useExistingRecoveryServicesVault' }
        $backupRetention = $backup.elements | Where-Object { $_.name -eq 'backupRetentionDays' }
        $vaultSelector = $backup.elements | Where-Object { $_.name -eq 'recoveryServicesVault' }

        $registerBackup.label | Should -Be 'Enable FSLogix Profile Azure Files Backup'
        $registerBackup.defaultValue | Should -BeTrue
        $useExistingVault.defaultValue | Should -Be $false
        $backupRetention.visible | Should -Match 'not\(steps'
        $vaultSelector.visible | Should -Match 'useExistingRecoveryServicesVault'
        $vaultSelector.constraints.required | Should -Match 'useExistingRecoveryServicesVault'
        $form.view.outputs.parameters.enableFSLogixBackup | Should -Match 'registerBackup'
        $form.view.outputs.parameters.existingFilesBackupVaultResourceId | Should -Match 'useExistingRecoveryServicesVault'
        $orchestrator | Should -Match 'param enableFSLogixBackup bool = false'
        $orchestrator | Should -Match "module sharedFilesBackup '../shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep'"
        $orchestrator | Should -Match 'createVault: true'
        $orchestrator | Should -Match 'var effectiveFilesBackupVaultResourceId = fslogixBackupIsRequested'
        $orchestrator | Should -Match 'sharedFilesBackup!\.outputs\.recoveryServicesVaultResourceId'
        $orchestrator | Should -Match 'recoveryServicesVaultResourceId: effectiveFilesBackupVaultResourceId'
    }

    It 'creates or adopts one encryption Key Vault for disk and FSLogix CMK consumers' {
        $useExistingKeyVault = $keyManagement.elements | Where-Object { $_.name -eq 'useExistingEncryptionKv' }
        $keyVaultSelector = $keyManagement.elements | Where-Object { $_.name -eq 'existingEncryptionKeyVault' }
        $retention = $keyManagement.elements | Where-Object { $_.name -eq 'keyVaultRetentionInDays' }

        $useExistingKeyVault.defaultValue | Should -Be 'Create a new shared AVD Key Vault'
        $useExistingKeyVault.type | Should -Be 'Microsoft.Common.DropDown'
        $useExistingKeyVault.constraints.required | Should -BeTrue
        @($useExistingKeyVault.constraints.allowedValues.value) | Should -Be @($false, $true)
        $keyVaultSelector.visible | Should -Match 'useExistingEncryptionKv'
        $keyVaultSelector.constraints.required | Should -Match 'useExistingEncryptionKv'
        $retention.visible | Should -Match 'not\(steps'
        $form.view.outputs.parameters.encryptionKeyVaultResourceId | Should -Match 'useExistingEncryptionKv'
        $form.view.outputs.parameters.fslogixEncryptionKeyVaultResourceId | Should -Match 'useExistingEncryptionKv'
        $orchestrator | Should -Match 'var existingSharedEncryptionKeyVaultResourceId'
        $orchestrator | Should -Match 'createKeyVault: createKeyVault'
        $orchestrator | Should -Match 'requireCmkProtection: keyVaultDeployment\.requireCmkProtection'
        $orchestrator | Should -Match 'keyVaultResourceId: effectiveFSLogixEncryptionKeyVaultResourceId'
        $orchestrator | Should -Match 'keyVaultResourceId: effectiveDiskEncryptionKeyVaultResourceId'
        $orchestrator | Should -Match "credentialsKeyVaultSecretBaseUri = 'https://\$\{last\(.+\)\}\$\{environment\(\)\.suffixes\.keyvaultDns\}/secrets'"
        $orchestrator | Should -Match "encryptionKeyVaultUri: deployFslogixStorageCmk[\s\S]+?\$\{environment\(\)\.suffixes\.keyvaultDns\}/'"
        $orchestrator | Should -Not -Match "\}\.\$\{environment\(\)\.suffixes\.keyvaultDns\}"
    }

    It 'retains common PaaS placement defaults with independent service overrides' {
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'operationsVirtualNetwork' }).Count | Should -Be 0
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'operationsSubnet' }).Count | Should -Be 0
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'virtualNetwork' }).Count | Should -Be 1
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'vaultPrivateDnsZone' }).Count | Should -Be 1
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'backupPrivateDnsZone' }).Count | Should -Be 1
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'blobPrivateDnsZone' }).Count | Should -Be 1
        @($privateEndpoints.elements | Where-Object { $_.name -eq 'queuePrivateDnsZone' }).Count | Should -Be 1
        $form.view.outputs.parameters.deployPrivateEndpoints | Should -Match "scenario, 'Private'"
        $form.view.outputs.parameters.operationsPrivateEndpointSubnetResourceId | Should -Match 'paasConnectivity\.subnet'
        $form.view.outputs.parameters.azureKeyVaultPrivateDnsZoneResourceId | Should -Match 'vaultPrivateDnsZone'
        $form.view.outputs.parameters.fslogixPrivateEndpointSubnetResourceId | Should -Match 'paasConnectivity\.subnet\.id'
        $form.view.outputs.parameters.PSObject.Properties.Name | Should -Not -Contain 'keyVaultPrivateEndpointSubnetResourceId'
        $form.view.outputs.parameters.azureBackupPrivateDnsZoneResourceId | Should -Match 'backupPrivateDnsZone'
        $orchestrator | Should -Match 'param deployPrivateEndpoints bool = true'
        $orchestrator | Should -Match "param operationsPrivateEndpointSubnetResourceId string = ''"
        $orchestrator | Should -Match 'privateEndpointSubnetResourceId: backupPrivateEndpointSubnet'
        $orchestrator | Should -Match 'keyVaultPrivateEndpointSubnetResourceId: keyVaultPrivateEndpointSubnet'
        $orchestrator | Should -Match 'vaultPrivateDnsZoneResourceId: vaultPrivateDnsZoneResourceId'
        $orchestrator | Should -Match 'backupPrivateDnsZoneResourceId: backupPrivateDnsZoneResourceId'
    }
}

Describe 'Automated host-pool Availability Set placement' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $standardForm = Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json
        $formJson = Get-Content -LiteralPath $formPath -Raw
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $policyAdapter = Get-Content -LiteralPath $policyAdapterPath -Raw
        $availabilitySetAdapter = Get-Content -LiteralPath $availabilitySetAdapterPath -Raw
        $availabilitySetPolicy = Get-Content -LiteralPath $availabilitySetPolicyPath -Raw
        $plan = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\automated-host-pools\plan.md') -Raw
        $hostsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'hosts' }
        $hostDetails = $hostsStep.elements | Where-Object { $_.name -eq 'hostDetails' }
        $availabilitySection = $hostsStep.elements | Where-Object { $_.name -eq 'availability' }
        $standardHostsStep = $standardForm.view.properties.steps | Where-Object { $_.name -eq 'hosts' }
        $standardAvailabilitySection = $standardHostsStep.elements | Where-Object { $_.name -eq 'availability' }
        $sessionHostCount = $hostDetails.elements | Where-Object { $_.name -eq 'sessionHostCount' }
        $availabilityOption = $availabilitySection.elements | Where-Object { $_.name -eq 'option' }
        $standardAvailabilityOption = $standardAvailabilitySection.elements | Where-Object { $_.name -eq 'availability' }
    }

    It 'offers managed Availability Sets and maps the selection to the template' {
        $availabilityOption.constraints.allowedValues | Should -Match 'Availability Sets'
        $availabilityOption.constraints.allowedValues | Should -Match 'AvailabilitySets'
        $availabilityOption.constraints.allowedValues | Should -Match 'No infrastructure redundancy required'
        $availabilityOption.constraints.allowedValues | Should -Match "if\(empty\(filter\("
        $availabilityOption.constraints.allowedValues | Should -Not -Match "concat\(if\(empty\(filter\("
        $availabilityOption.constraints.allowedValues | Should -Match 'parse\(''\[\{"label":"Availability Sets"'
        $availabilityOption.defaultValue | Should -Match "'Availability Sets', 'Availability Zones'"
        $standardAvailabilityOption.defaultValue | Should -Match "'Availability Sets', 'Availability Zones'"
        $formJson | Should -Match '"availability"\s*:\s*"\[steps\(''hosts''\)\.availability\.option\]"'
        $arm.parameters.availability.allowedValues.Count | Should -Be 3
        ($arm.parameters.availability.allowedValues -contains 'AvailabilitySets') | Should -Be $true
    }

    It 'creates one managed Availability Set and excludes zones' {
        $bicep | Should -Match "var deployAvailabilitySet = availability == 'AvailabilitySets' && availabilitySetCapacityIsValid"
        $bicep | Should -Match "module availabilitySet 'modules/availabilitySet.bicep' = if \(deployAvailabilitySet\) \{"
        $bicep | Should -Not -Match 'deploy: deployAvailabilitySet'
        $availabilitySetAdapter | Should -Match "module availabilitySet .* = \{"
        $availabilitySetAdapter | Should -Not -Match '(?m)^param deploy bool$'
        $availabilitySetAdapter | Should -Match "../../shared/modules/resourceModules/compute/availabilitySets/deploy.bicep"
        $availabilitySetAdapter | Should -Match "replace\(nameConvention, '-##', ''\)"
        $availabilitySetAdapter | Should -Not -Match '\[for '
        $availabilitySetAdapter | Should -Not -Match 'padLeft\('
        $availabilitySetAdapter | Should -Match 'output resourceId string'
        $bicep | Should -Match 'Availability Zones and an Availability Set are mutually exclusive'
        $bicep | Should -Match "availabilityConfigurationIsValid && availability == 'AvailabilityZones'"
        $bicep | Should -Match '\? sort\(availabilityZones, \(a, b\) => a < b\)'
        $plan | Should -Match 'create one managed Availability Set'
        $plan | Should -Match 'mutually exclusive'
    }

    It 'assigns every VM to the single set through one fail-closed Modify policy assignment' {
        $availabilitySetPolicy | Should -Match "field: 'Microsoft.Compute/virtualMachines/availabilitySet.id'"
        $availabilitySetPolicy | Should -Match "conflictEffect: 'deny'"
        $availabilitySetPolicy | Should -Match "operation: 'AddOrReplace'"
        $availabilitySetPolicy | Should -Match "parameters\(\\'availabilitySetResourceId\\'\)"
        $availabilitySetPolicy | Should -Not -Match 'availabilitySetResourceIds'
        $availabilitySetPolicy | Should -Not -Match 'first\(skip\('
        $availabilitySetPolicy | Should -Not -Match 'last\(split\(field\('
        $creationSettings | Should -Match "module availabilitySetPolicyDefinition .* = if \(!empty\(availabilitySetResourceId\)\)"
        $creationSettings | Should -Match "!empty\(availabilitySetResourceId\) \? \[\{\s+name: 'avd-sh-availability-set'"
        $creationSettings | Should -Match "name: 'avd-sh-availability-set'"
        $creationSettings | Should -Match "policyDefinitionResourceId: subscriptionResourceId\('Microsoft.Authorization/policyDefinitions', availabilitySetDefinitionName\)"
        $creationSettings | Should -Match "value: 'Modify'"
        $policyAdapter | Should -Match "module creationSettingsPolicy '.+/creationSettings.bicep'"
        $policyAdapter | Should -Match 'availabilitySetResourceId: availabilitySetResourceId'
        $policyAdapter | Should -Not -Match 'availabilitySetResourceIds'
        $bicep | Should -Match "availabilitySetResourceId: deployAvailabilitySet \? availabilitySet!\.outputs\.resourceId : ''"
        $plan | Should -Match 'before the Compute\s+resource provider processes each VM creation request'
    }

    It 'validates single-set capacity including update headroom' {
        $sessionHostCount.max | Should -Match 'AvailabilitySets.*200.*1000'
        $bicep | Should -Not -Match '@maxValue\(200\)[\r\n]+param sessionHostCount'
        $bicep | Should -Match 'var availabilitySetCapacityIsValid'
        $bicep | Should -Match 'maximumSessionHostCapacity \+ updateMaxVmsRemoved <= 200'
        $bicep | Should -Match "Availability Sets require deleteOriginalVm to be true"
        $bicep | Should -Match 'use Availability Zones when supported or select no infrastructure redundancy'
        $bicep | Should -Match 'dynamicScalingMaximumHostPoolSizes'
        $bicep | Should -Match 'schedule.rampUpMaximumHostPoolSize'
        $bicep | Should -Match 'schedule.rampDownMaximumHostPoolSize'
        $formJson | Should -Match 'Enter a positive whole number.'
        ($arm.parameters.sessionHostCount.PSObject.Properties.Name -contains 'maxValue') | Should -Be $false
        $plan | Should -Match 'plus `updateMaxVmsRemoved` to be no greater than\s+200'
    }

    It 'warns in the form and uses the correct static or dynamic capacity source' {
        $formJson | Should -Match '"name": "availabilitySetCapacityWarning"'
        $formJson | Should -Match 'Session Host Update creates replacement VMs before deleting the originals'
        $formJson | Should -Match '"name": "availabilitySetStaticCapacityError"'
        $formJson | Should -Match 'select Availability Zones when supported or No infrastructure redundancy required'
        $formJson | Should -Match "add\(steps\('hosts'\)\.hostDetails\.sessionHostCount, steps\('operationsAndMonitoring'\)\.updates\.maxVmsRemoved\)"
        $formJson | Should -Match '"name": "availabilitySetDynamicCapacityError"'
        $formJson | Should -Match "not\(empty\(filter\(steps\('controlPlane'\)\.dynamicScaling\.schedules"
        $formJson | Should -Not -Match "max\(concat\(map\(steps\('controlPlane'\)\.dynamicScaling\.schedules"
        $formJson | Should -Match "schedule\.rampUpMaximumHostPoolSize"
        $formJson | Should -Match "schedule\.rampDownMaximumHostPoolSize"
        $formJson | Should -Match '"deleteOriginalVm": "\[if\(equals\(steps\(''hosts''\)\.availability\.option, ''AvailabilitySets''\), true,'
    }
}




Describe 'Automated host-pool conditional policy capabilities' {
    BeforeAll {
        $policyAdapter = Get-Content -LiteralPath $policyAdapterPath -Raw
    }

    It 'does not deploy the fixed creation-settings initiative' {
        $policyAdapter | Should -Not -Match 'sessionHostCreationSettings'
        $policyAdapter | Should -Not -Match 'avd-sh-creation-settings'
    }

    It 'conditions creation-setting definitions and assignments on their capabilities' {
        $creationSettings | Should -Match 'var configureCompute = encryptionAtHost \|\| diskSizeGB > 0 \|\| enableOsDiskExpansion'
        $creationSettings | Should -Match "module sessionHostComputePolicyDefinition .* = if \(configureCompute\)"
        $creationSettings | Should -Match "encryptionAtHost \? \[\{\s+name: 'avd-sh-compute'"
        $creationSettings | Should -Match "configureOsDiskSizing \? \[\{\s+name: 'avd-sh-os-disk-sizing'"
        $creationSettings | Should -Match "module diskEncryptionSetPolicyDefinition .* = if \(!empty\(diskEncryptionSetResourceId\)\)"
        $creationSettings | Should -Match "!empty\(diskEncryptionSetResourceId\) \? \[\{\s+name: 'avd-sh-disk-encryption'"
        $creationSettings | Should -Match "module acceleratedNetworkingPolicyDefinition .* = if \(enableAcceleratedNetworking\)"
        $creationSettings | Should -Match "enableAcceleratedNetworking \? \[\{\s+name: 'avd-sh-accelerated-network'"
        $creationSettings | Should -Match "module availabilitySetPolicyDefinition .* = if \(!empty\(availabilitySetResourceId\)\)"
        $creationSettings | Should -Match "!empty\(availabilitySetResourceId\) \? \[\{\s+name: 'avd-sh-availability-set'"
        $creationSettings | Should -Not -Match 'manageVirtualMachineContributorRole|createRemediation'
        $policyAdapter | Should -Match 'dependsOn: \[policyIdentityVirtualMachineContributor\]'
        $policyAdapter | Should -Match 'enableOsDiskExpansion: true'
        $creationSettings | Should -Match 'param enableOsDiskExpansion bool = false'
    }

    It 'reuses capability modules for monitoring and managed-disk isolation' {
        $policyAdapter | Should -Match "module sessionHostSystemAssignedIdentityPolicyDefinition .* = if \(enableMonitoring\)"
        $policyAdapter | Should -Match 'assignSystemIdentityPolicy: true'
        $policyAdapter | Should -Match "module managedDiskNetworkAccessPolicyAssignment '.+/managedDiskNetworkAccess\.bicep' = if \(disableManagedDiskPublicNetworkAccess\)"
        $policyAdapter | Should -Not -Match 'policyIdentityDiskPoolOperator'
    }
}







Describe 'Automated host-pool dynamic scaling schedules' {
    It 'does not require interaction with dropdowns that have effective defaults' {
        $columns = Get-DynamicScheduleColumns
        $dropdownsWithDefaults = @(
            'rampUpLoadBalancingAlgorithm'
            'peakLoadBalancingAlgorithm'
            'rampDownLoadBalancingAlgorithm'
            'rampDownForceLogoffUsers'
            'rampDownStopHostsWhen'
            'offPeakLoadBalancingAlgorithm'
        )

        foreach ($id in $dropdownsWithDefaults) {
            $column = $columns | Where-Object { $_.id -eq $id }
            $column.element.constraints.required | Should -Be $false
        }

        ($columns | Where-Object { $_.id -eq 'daysOfWeek' }).element.constraints.required | Should -Be $true
    }

    It 'normalizes omitted dropdown values to their displayed defaults' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw

        $bicep | Should -Match "schedule\.\?rampUpLoadBalancingAlgorithm \?\? 'BreadthFirst'"
        $bicep | Should -Match "schedule\.\?peakLoadBalancingAlgorithm \?\? 'BreadthFirst'"
        $bicep | Should -Match "schedule\.\?rampDownLoadBalancingAlgorithm \?\? 'DepthFirst'"
        $bicep | Should -Match 'schedule\.\?rampDownForceLogoffUsers \?\? false'
        $bicep | Should -Match "schedule\.\?rampDownStopHostsWhen \?\? 'ZeroSessions'"
        $bicep | Should -Match "schedule\.\?offPeakLoadBalancingAlgorithm \?\? 'DepthFirst'"
    }

    It 'groups schedule columns by scaling period' {
        $columns = Get-DynamicScheduleColumns
        $expectedOrder = @(
            'name'
            'daysOfWeek'
            'rampUpStartTime'
            'rampUpLoadBalancingAlgorithm'
            'rampUpMinimumHostsPct'
            'rampUpCapacityThresholdPct'
            'rampUpMinimumHostPoolSize'
            'rampUpMaximumHostPoolSize'
            'peakStartTime'
            'peakLoadBalancingAlgorithm'
            'rampDownStartTime'
            'rampDownLoadBalancingAlgorithm'
            'rampDownMinimumHostsPct'
            'rampDownCapacityThresholdPct'
            'rampDownMinimumHostPoolSize'
            'rampDownMaximumHostPoolSize'
            'rampDownForceLogoffUsers'
            'rampDownWaitTimeMinutes'
            'rampDownNotificationMessage'
            'rampDownStopHostsWhen'
            'offPeakStartTime'
            'offPeakLoadBalancingAlgorithm'
        )

        ($columns.id -join ',') | Should -Be ($expectedOrder -join ',')
    }
}








Describe 'Automated host-pool ephemeral OS disk guidance' {
    BeforeAll {
        $formJson = Get-Content -LiteralPath $formPath -Raw
        $form = $formJson | ConvertFrom-Json
        $controlPlaneStep = $form.view.properties.steps | Where-Object { $_.name -eq 'controlPlane' }
        $hostsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'hosts' }
        $dynamicScaling = $controlPlaneStep.elements | Where-Object { $_.name -eq 'dynamicScaling' }
        $capacity = $hostsStep.elements | Where-Object { $_.name -eq 'capacity' }
        $scalingRecommendation = $dynamicScaling.elements | Where-Object { $_.name -eq 'ephemeralOsDiskRecommendation' }
        $ephemeralWarning = $capacity.elements | Where-Object { $_.name -eq 'ephemeralOsDiskAutoscalingWarning' }
        $placement = $capacity.elements | Where-Object { $_.name -eq 'ephemeralOsDiskPlacement' }
        $reference = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\automated-host-pools\reference.md') -Raw
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $exampleParameters = Get-Content -LiteralPath $exampleParametersPath -Raw | ConvertFrom-Json
        $articleUrl = 'https://learn.microsoft.com/en-us/azure/virtual-desktop/deploy/session-hosts/ephemeral-os-disks?tabs=portal#dynamic-autoscaling-recommendations'
    }

    It 'shows the Microsoft recommendation in the dynamic autoscaling section' {
        $scalingRecommendation.type | Should -Be 'Microsoft.Common.InfoBox'
        $scalingRecommendation.options.text | Should -Match 'offers only dynamic create/delete autoscaling'
        $scalingRecommendation.options.text | Should -Match 'does not offer a power-management-only scaling plan'
        $scalingRecommendation.options.text | Should -Match 'Ramp-up Min % and Ramp-down Min % to 100 in every schedule'
        $scalingRecommendation.options.text | Should -Match '100% in every phase'
        $scalingRecommendation.options.text | Should -Match 'Autoscaling is optional'
        $scalingRecommendation.options.uri | Should -Be $articleUrl
    }

    It 'warns when ephemeral OS disks are selected' {
        $ephemeralWarning.type | Should -Be 'Microsoft.Common.InfoBox'
        $ephemeralWarning.visible | Should -Be "[steps('hosts').capacity.useEphemeralOsDisk]"
        $ephemeralWarning.options.style | Should -Be 'Warning'
        $ephemeralWarning.options.text | Should -Match 'Dynamic Create/Delete Autoscaling'
        $ephemeralWarning.options.text | Should -Match 'not power-management-only scaling'
        $ephemeralWarning.options.text | Should -Match 'Do not attach a separate power-management-only scaling plan'
        $ephemeralWarning.options.text | Should -Match 'Autoscaling is optional'
        $ephemeralWarning.options.text | Should -Match 'Ramp-up Min % and Ramp-down Min % to 100 for every schedule'
        $ephemeralWarning.options.uri | Should -Be $articleUrl
    }

    It 'documents the parameter-file configuration and source recommendation' {
        $reference | Should -Match 'Autoscaling is optional'
        $reference | Should -Match 'does not offer a power-management-only scaling-plan'
        $reference | Should -Match 'Do not attach a separate power-management-only scaling plan'
        $reference | Should -Match 'Dynamic Autoscaling recommendations for ephemeral OS disks'
        $reference | Should -Match 'rampUpMinimumHostsPct[\s\S]*rampDownMinimumHostsPct'
        $reference | Should -Match '100% in every phase'
        $reference | Should -Match 'autoscale create and delete hosts instead of attempting to start and deallocate them'
        $reference | Should -Match ([regex]::Escape($articleUrl))
    }

    It 'translates the Compute resource-disk capability to the AVD TempDisk enum' {
        $placement.label | Should -Be 'Ephemeral OS Disk Storage'
        $placement.defaultValue | Should -Match "'Temporary Disk', 'OS Cache'"
        $placement.constraints.allowedValues | Should -Match '\"label\":\"Temporary Disk\"'
        $placement.constraints.allowedValues | Should -Match '\"label\":\"OS Cache\"'
        $placement.constraints.allowedValues | Should -Match '\"value\":\"TempDisk\"'
        $placement.constraints.allowedValues | Should -Match "equals\(placement.value, 'TempDisk'\)"
        $placement.constraints.allowedValues | Should -Match "ephemeralOsDiskPlacements\)\), 'ResourceDisk'\)"
        $formJson | Should -Match "equals\(steps\('hosts'\).capacity.ephemeralOsDiskPlacement, 'TempDisk'\), 'ResourceDisk'"
        $formJson | Should -Match '"ephemeralOsDiskPlacement"\s*:\s*"\[steps\(''hosts''\)\.capacity\.ephemeralOsDiskPlacement\]"'
    }

    It 'sends only AVD-supported placement values to Session Host Configuration' {
        $bicep | Should -Match "param ephemeralOsDiskPlacement string = 'TempDisk'"
        $bicep | Should -Match 'placement: any\(ephemeralOsDiskPlacement\)'
        $arm.parameters.ephemeralOsDiskPlacement.allowedValues.Count | Should -Be 2
        ($arm.parameters.ephemeralOsDiskPlacement.allowedValues -contains 'CacheDisk') | Should -Be $true
        ($arm.parameters.ephemeralOsDiskPlacement.allowedValues -contains 'TempDisk') | Should -Be $true
        ($arm.parameters.ephemeralOsDiskPlacement.allowedValues -contains 'ResourceDisk') | Should -Be $false
        $exampleParameters.parameters.ephemeralOsDiskPlacement.value | Should -Be 'TempDisk'
        $reference | Should -Match 'AVD Session Host Configuration API requires `TempDisk`'
        $reference | Should -Not -Match 'legacy alias'
    }
}






Describe 'Automated host-pool identity permissions' {
    BeforeAll {
        $entryTemplate = Get-Content -LiteralPath $entryTemplatePath -Raw
        $permissions = Get-Content -LiteralPath $permissionsPath -Raw
        $operate = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\automated-host-pools\operate.md') -Raw
        $reference = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\automated-host-pools\reference.md') -Raw
    }

    It 'assigns subscription roles to the Azure Virtual Desktop principal only when used' {
        $entryTemplate | Should -Match "module avdServicePrincipalRbac .* = if \(deployDynamicScalingPlan \|\| startVMOnConnect\)"
        $entryTemplate | Should -Match "scalingMethod: deployDynamicScalingPlan \? 'CreateDeletePowerManage' : 'None'"
        $entryTemplate | Should -Match 'avdServicePrincipalObjectId: deployDynamicScalingPlan \? avdServicePrincipalObjectId : '
        $operate | Should -Match 'Pregranting those subscription roles for an unused future feature would violate least\s+privilege'
    }

    It 'grants selected Disk Encryption Set access to each active VM creation identity' {
        $permissions | Should -Match 'principalId: principalId[\s\S]+Session Host Management VM requests'
        $permissions | Should -Match '!empty\(avdServicePrincipalObjectId\)[\s\S]+principalId: avdServicePrincipalObjectId[\s\S]+dynamic autoscale VM requests'
        $permissions | Should -Match 'roleDefinitionId: readerRoleId'
        $reference | Should -Match 'enterprise application additionally when dynamic autoscaling is enabled'
    }
}








Describe 'Automated host-pool deployment helper lifecycle' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $entryTemplate = Get-Content -LiteralPath $entryTemplatePath -Raw
        $controlPlane = Get-Content -LiteralPath $controlPlanePath -Raw
        $operate = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\automated-host-pools\operate.md') -Raw
        $operationsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'operationsAndMonitoring' }
        $deploymentVm = $operationsStep.elements | Where-Object { $_.name -eq 'deploymentVm' }
    }

    It 'always deploys and cleans up the temporary helper VM' {
        (@($deploymentVm.PSObject.Properties.Name) -notcontains 'visible') | Should -Be $true
        $form.view.outputs.parameters.deploymentVirtualMachineSize | Should -Be "[steps('operationsAndMonitoring').deploymentVm.size]"
        $entryTemplate | Should -Not -Match 'createDeploymentVm'
        $entryTemplate | Should -Match "module deploymentResourceGroup .* = \{"
        $entryTemplate | Should -Match "module deploymentHelper .* = \{"
        $entryTemplate | Should -Match "module cleanupDeploymentHelper .* = \{"
        $deploymentVm.elements[0].options.text | Should -Match 'AzureResourceManager service tag'
        $operate | Should -Match 'always creates a temporary deployment-helper VM'
    }

    It 'waits 90 seconds after host-pool RBAC before session-host validation' {
        $controlPlane | Should -Match "module rbacPropagationWait[\s\S]+name: 'RBAC-Propagation-Wait'"
        $controlPlane | Should -Match "script: 'Start-Sleep -Seconds 90'"
        $controlPlane | Should -Match 'rbacPropagationWait[\s\S]+dependsOn: \[hostPoolPermissions\]'
        $controlPlane | Should -Match 'sessionHostConfiguration[\s\S]+dependsOn: \[rbacPropagationWait\]'
        $controlPlane | Should -Match 'updateDesktopFriendlyName[\s\S]+dependsOn: \[rbacPropagationWait\]'
        $controlPlane | Should -Not -Match 'Wait-RbacPropagation\.ps1|Write-Output'
        $controlPlane | Should -Match 'timeoutInSeconds: 120[\s\S]+treatFailureAsDeploymentFailure: true'
        $operate | Should -Match 'waits 90 seconds'
    }

    It 'retains the inline 300-second policy propagation buffer and timeout' {
        $source = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\modules\waitForPolicyPropagation.bicep') -Raw
        $source | Should -Match 'var waitTimeoutInSeconds = 300'
        $source | Should -Match ([regex]::Escape("script: 'Start-Sleep -Seconds " + '${waitTimeoutInSeconds}' + "'"))
        $source | Should -Match 'timeoutInSeconds: waitTimeoutInSeconds \+ 30'
        $source | Should -Match 'treatFailureAsDeploymentFailure: true'
        $source | Should -Not -Match 'Wait-PolicyPropagation\.ps1|Write-Output'
    }
}

Describe 'Automated host-pool optional deployment VM domain join' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $template = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $operations = $form.view.properties.steps | Where-Object name -eq 'operationsAndMonitoring'
        $deploymentVm = $operations.elements | Where-Object name -eq 'deploymentVm'
        $domainJoin = $deploymentVm.elements | Where-Object name -eq 'domainJoin'
        $helperParameters = $template.resources.deploymentHelper.properties.parameters
    }

    It 'places an optional unchecked checkbox after size but hides it for mandatory NetApp joins' {
        $domainJoin.type | Should -Be 'Microsoft.Common.CheckBox'
        ($domainJoin.PSObject.Properties.Name -contains 'defaultValue') | Should -Be $false
        $domainJoin.constraints.required | Should -Not -Be $true
        $domainJoin.visible | Should -Be "[and(contains(steps('hosts').identity.machineIdentity, 'DomainServices'), not(and(equals(steps('profiles').profileSolution, 'FSLogix'), steps('profiles').deployStorage, startsWith(steps('profiles').storage.service, 'AzureNetAppFiles'))))]"
        $names = @($deploymentVm.elements.name)
        $names.IndexOf('domainJoin') | Should -Be ($names.IndexOf('size') + 1)
    }

    It 'defaults direct deployments to no optional join but forces the Portal NetApp join' {
        $template.parameters.domainJoinDeploymentVirtualMachine.type | Should -Be 'bool'
        $template.parameters.domainJoinDeploymentVirtualMachine.defaultValue | Should -Be $false
        $form.view.outputs.parameters.domainJoinDeploymentVirtualMachine |
            Should -Be "[and(contains(steps('hosts').identity.machineIdentity, 'DomainServices'), if(and(equals(steps('profiles').profileSolution, 'FSLogix'), steps('profiles').deployStorage, startsWith(steps('profiles').storage.service, 'AzureNetAppFiles')), true, steps('operationsAndMonitoring').deploymentVm.domainJoin))]"
    }

    It 'validates the requested domain join while preserving the existing NetApp requirement' {
        $template.variables.deploymentVmDomainJoinIsValid |
            Should -Match "not\(parameters\('domainJoinDeploymentVirtualMachine'\)\)"
        $template.variables.deploymentVmDomainJoinIsValid |
            Should -Match "and\(variables\('domainJoinRequired'\), not\(empty\(parameters\('domainName'\)\)\)\)"
        $template.variables.deploymentVmDomainJoinIsValid | Should -Match 'fail\('
        $helperParameters.domainJoinDeploymentVirtualMachine.value |
            Should -Be "[and(variables('deploymentVmDomainJoinIsValid'), or(parameters('domainJoinDeploymentVirtualMachine'), and(parameters('deployFSLogixStorage'), equals(variables('fslogixStorageSolution'), 'AzureNetAppFiles'))))]"
    }

    It 'reuses the existing domain, OU, and Key Vault credentials even without new FSLogix storage' {
        $helperParameters.domainName.value | Should -Be "[parameters('domainName')]"
        $helperParameters.ouPath.value | Should -Be "[parameters('organizationalUnitPath')]"
        $template.variables.fslogixDomainCredentialsRequired | Should -Match "contains\(parameters\('identitySolution'\), 'DomainServices'\)"
        $helperParameters.domainJoinUserPrincipalName |
            Should -Match "createObject\('reference',[\s\S]+'secretName',[\s\S]+parameters\('domainJoinUsernameSecretUri'\)"
        $helperParameters.domainJoinUserPassword |
            Should -Match "createObject\('reference',[\s\S]+'secretName',[\s\S]+parameters\('domainJoinPasswordSecretUri'\)"
    }
}









Describe 'Automated host-pool VM Application assignments' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $basicsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'basics' }
        $controlPlaneStep = $form.view.properties.steps | Where-Object { $_.name -eq 'controlPlane' }
        $hostsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'hosts' }
        $sessionHostLocation = $hostsStep.elements | Where-Object { $_.name -eq 'location' }
        $resourceSkusApi = $hostsStep.elements | Where-Object { $_.name -eq 'resourceSkusApi' }
        $availability = $hostsStep.elements | Where-Object { $_.name -eq 'availability' }
        $vmApplications = $hostsStep.elements | Where-Object { $_.name -eq 'vmApplications' }
        $applicationsApi = $vmApplications.elements | Where-Object { $_.name -eq 'applicationsApi' }
        $applicationsGrid = $vmApplications.elements | Where-Object { $_.name -eq 'applications' }
        $policySource = Get-Content -LiteralPath $policyPath -Raw
        $entryTemplateSource = Get-Content -LiteralPath $entryTemplatePath -Raw
        $controlPlaneSource = Get-Content -LiteralPath $controlPlanePath -Raw
        $permissionsSource = Get-Content -LiteralPath $permissionsPath -Raw
        $policyDefinitionSource = Get-Content -LiteralPath $policyDefinitionPath -Raw
    }

    It 'uses one deployment subscription selected on Basics' {
        @($basicsStep.elements | Where-Object { $_.name -eq 'subscription' }).Count | Should -Be 1
        @($controlPlaneStep.elements | ForEach-Object { @($_.elements) } | Where-Object { $_.name -eq 'subscription' }).Count | Should -Be 0
        (Get-Content -LiteralPath $formPath -Raw) | Should -Not -Match "steps\('controlPlane'\)\.scope\.subscription"
    }

    It 'uses a top-level Control Plane location as the Session Host default' {
        @($controlPlaneStep.elements | Where-Object { $_.name -eq 'controlPlaneLocation' }).Count | Should -Be 1
        @($controlPlaneStep.elements | Where-Object { $_.name -eq 'scope' }).Count | Should -Be 0
        $sessionHostLocation.defaultValue | Should -Be "[steps('controlPlane').controlPlaneLocation.displayName]"
        (Get-Content -LiteralPath $formPath -Raw) | Should -Not -Match "steps\('controlPlane'\)\.scope\.controlPlaneLocation"
    }

    It 'excludes subscription-restricted zones from availability choices' {
        $resourceSkusApi.request.transforms.vmSizes |
            Should -Match 'zones:sort_by\(locationInfo\[0\]\.zones \|\| `\[\]`, &@\)'
        $resourceSkusApi.request.transforms.vmSizes | Should -Match "restrictedZones:restrictions\[\?type == 'Zone'\]\.restrictionInfo\.zones"
        $availabilityOption = $availability.elements | Where-Object { $_.name -eq 'option' }
        $availabilityZones = $availability.elements | Where-Object { $_.name -eq 'availabilityZones' }
        $availabilityOption.defaultValue | Should -Match 'sku\.restrictedZones'
        $availabilityOption.constraints.allowedValues | Should -Match 'sku\.restrictedZones'
        $availabilityZones.defaultValue | Should -Match 'sku\.restrictedZones'
        $availabilityZones.constraints.allowedValues | Should -Match 'sku\.restrictedZones'
    }

    It 'offers latest Gallery application version references from ARM' {
        $applicationsApi.condition | Should -Be "[and(equals(steps('hosts').vmApplications.enableVmApplications, true), not(empty(steps('hosts').vmApplications.gallery)))]"
        $applicationsApi.request.method | Should -Be 'GET'
        $applicationsApi.request.path | Should -Match '/applications\?api-version=2024-03-03'
        $applicationsApi.request.transforms.list | Should -Be 'value|[*].{label:name, value:id}'
        $applicationsGrid.constraints.columns[0].element.constraints.allowedValues | Should -Match "steps\('hosts'\)\.vmApplications\.applicationsApi\.transformed\.list"
        $applicationsGrid.constraints.columns[0].element.constraints.allowedValues | Should -Match '/versions/latest'
        $form.view.outputs.parameters.sessionHostVmApplications | Should -Be "[steps('hosts').vmApplications.applications]"
        $form.view.outputs.parameters.sessionHostVmApplications | Should -Not -Match 'applicationsApi'
    }

    It 'shows a schema-compliant multi-row grid only when VM Applications are selected' {
        $applicationsGrid.visible | Should -Be "[equals(steps('hosts').vmApplications.enableVmApplications, true)]"
        $applicationsGrid.constraints.rows.count.min | Should -Be 1
        $applicationsGrid.constraints.rows.count.max | Should -Be 25
        @($applicationsGrid.constraints.columns[0].element.PSObject.Properties.Name) -notcontains 'multiLine' | Should -Be $true
        $applicationsGrid.constraints.columns[1].element.type | Should -Be 'Microsoft.Common.DropDown'
        @($applicationsGrid.constraints.columns[1].element.constraints.allowedValues.value) | Should -Be (1..25)
        @($applicationsGrid.constraints.columns[2].element.PSObject.Properties.Name) -notcontains 'toolTip' | Should -Be $true
        @($applicationsGrid.constraints.columns[2].element.PSObject.Properties.Name) -notcontains 'defaultValue' | Should -Be $true
        @($vmApplications.elements | Where-Object { $_.name -eq 'noApplicationsInfo' }).Count | Should -Be 0
    }

    It 'preserves the policy assignment object contract' {
        @($applicationsGrid.constraints.columns.id) | Should -Be @(
            'packageReferenceId'
            'order'
            'treatFailureAsDeploymentFailure'
        )
    }

    It 'accepts version paths and rejects duplicate application definitions in Bicep' {
        $policySource | Should -Match "contains\(toLower\(application.packageReferenceId\), '/versions/'\)"
        $policySource | Should -Match "lastIndexOf\(toLower\(application.packageReferenceId\), '/versions/'\)"
        $policySource | Should -Match 'cannot contain more than one version of the same application'
    }

    It 'accepts a resolved concrete version only when the assignment selects latest for the same application' {
        $policyDefinitionSource | Should -Match "equals: '\[current\(\\'configuredApplication\\'\)\.packageReferenceId\]'"
        $policyDefinitionSource | Should -Match "endsWith\(toLower\(current\(\\'configuredApplication\\'\)\.packageReferenceId\), \\'/versions/latest\\'\)"
        $policyDefinitionSource | Should -Match "lastIndexOf\(toLower\(current\(\\'configuredApplication\\'\)\.packageReferenceId\), \\'/versions/\\'\)"
        $policyDefinitionSource | Should -Match "length\(\\'/versions/\\'\)"
        $policyDefinitionSource | Should -Match "like: '\[concat\(substring\(current\(\\'configuredApplication\\'\)\.packageReferenceId, 0, add\("
        $policyDefinitionSource | Should -Match "component: 'VM Applications'[\s\S]+version: '1\.0\.1'"
    }

    It 'grants the host-pool identity gallery-scoped Reader access before host creation' {
        $entryTemplateSource | Should -Match 'sessionHostVmApplications: sessionHostVmApplications'
        $controlPlaneSource | Should -Match 'sessionHostVmApplications: sessionHostVmApplications'
        $permissionsSource | Should -Match 'var vmApplicationGalleryResourceIds = union\(map\('
        $permissionsSource | Should -Match "lastIndexOf\(toLower\(application.packageReferenceId\), '/applications/'\)"
        $permissionsSource | Should -Match "var readerRoleId = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'"
        $permissionsSource | Should -Match "module vmApplicationGalleryReaderRoles '.+/compute/galleries/roleAssignment.bicep'"
        $permissionsSource | Should -Match "galleryName: last\(split\(galleryResourceId, '/'\)\)"
        $controlPlaneSource | Should -Match "module rbacPropagationWait[\s\S]+name: 'RBAC-Propagation-Wait'[\s\S]+script: 'Start-Sleep -Seconds 90'[\s\S]+dependsOn: \[hostPoolPermissions\]"
        $controlPlaneSource | Should -Match 'module sessionHostConfiguration[\s\S]+dependsOn: \[rbacPropagationWait\]'
    }
}





Describe 'Automated host-pool VM name prefix validation' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $hostsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'hosts' }
        $hostDetails = $hostsStep.elements | Where-Object { $_.name -eq 'hostDetails' }
        $prefix = $hostDetails.elements | Where-Object { $_.name -eq 'virtualMachineNamePrefix' }
    }

    It 'limits direct deployments to 10 characters' {
        $arm.parameters.virtualMachineNamePrefix.maxLength | Should -Be 10
        $arm.parameters.virtualMachineNamePrefix.metadata.description | Should -Match 'Maximum 10 characters'
    }

    It 'limits Form View input to 10 valid characters' {
        $lengthValidation = $prefix.constraints.validations | Where-Object { $_.isValid }
        $regexValidation = $prefix.constraints.validations | Where-Object { $_.regex }

        $lengthValidation.isValid | Should -Be "[lessOrEquals(length(steps('hosts').hostDetails.virtualMachineNamePrefix), 10)]"
        $lengthValidation.message | Should -Match 'cannot exceed 10 characters'
        $regexValidation.regex | Should -Be '^(?!-)(?!.*-$)(?![0-9]+$)[A-Za-z0-9-]+$'
        $regexValidation.message | Should -Match 'do not begin or end with a dash'
        'avdhost' | Should -Match $regexValidation.regex
        'avd-host' | Should -Match $regexValidation.regex
        'avdhost-' | Should -Not -Match $regexValidation.regex
    }
}




Describe 'Automated host-pool workspace selection' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $controlPlaneStep = $form.view.properties.steps | Where-Object { $_.name -eq 'controlPlane' }
        $workspaceSection = $controlPlaneStep.elements | Where-Object { $_.name -eq 'workspace' }
        $workspaceCreateOption = $workspaceSection.elements | Where-Object { $_.name -eq 'createOption' }
        $existingWorkspace = $workspaceSection.elements | Where-Object { $_.name -eq 'existingWorkspace' }
        $existingWorkspaceOutput = $form.view.outputs.parameters.existingFeedWorkspaceResourceId
    }

    It 'offers workspace resource IDs as dropdown values' {
        $existingWorkspace.constraints.allowedValues | Should -Match '"value":"'
        $existingWorkspace.constraints.allowedValues | Should -Match 'vdws\.id'
    }

    It 'uses the standard host-pool update option contract' {
        $workspaceCreateOption.defaultValue | Should -Be 'Update an existing Workspace'
        $workspaceCreateOption.constraints.required | Should -Be $true
        ($workspaceCreateOption.constraints.allowedValues | Where-Object { $_.value -eq 'update' }).Count | Should -Be 1
        $existingWorkspace.visible | Should -Match "workspace\.createOption, 'update'"
    }

    It 'outputs the selected workspace exactly like the standard host-pool form' {
        $existingWorkspace.PSObject.Properties.Name | Should -Not -Match 'defaultValue'
        $existingWorkspaceOutput | Should -Be "[if(equals(steps('controlPlane').workspace.createOption, 'update'), steps('controlPlane').workspace.existingWorkspace, '')]"
        $existingWorkspaceOutput | Should -Not -Match 'workspacesApi'
    }

    It 'matches the standard host-pool workspace parameter name' {
        ($form.view.outputs.parameters.PSObject.Properties.Name -join ',') | Should -Match '(^|,)existingFeedWorkspaceResourceId(,|$)'
    }
}







Describe 'Automated host-pool update logoff delay' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json
        $updateScript = Get-Content -LiteralPath $updateScriptPath -Raw
        $operationsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'operationsAndMonitoring' }
        $updatesSection = $operationsStep.elements | Where-Object { $_.name -eq 'updates' }
        $logoffDelay = $updatesSection.elements | Where-Object { $_.name -eq 'logOffDelayMinutes' }
    }

    It 'enforces the same 60-minute maximum in every deployment surface' {
        $logoffDelay.min | Should -Be 0
        $logoffDelay.max | Should -Be 60
        $bicep | Should -Match '@minValue\(0\)[\r\n]+@maxValue\(60\)[\r\n]+param updateLogOffDelayMinutes'
        $arm.parameters.updateLogOffDelayMinutes.minValue | Should -Be 0
        $arm.parameters.updateLogOffDelayMinutes.maxValue | Should -Be 60
        $updateScript | Should -Match '\[ValidateRange\(0, 60\)\][\r\n]+\s*\[int\]\$LogOffDelayMinutes'
        $updateScript | Should -Not -Match 'ValidateRange\(0, 10080\)'
        $updateScript | Should -Match '\$effectiveLogOffDelayMinutes -lt 0 -or \$effectiveLogOffDelayMinutes -gt 60'
        $form.view.outputs.parameters.updateLogOffDelayMinutes | Should -Be "[steps('operationsAndMonitoring').updates.logOffDelayMinutes]"
    }

    It 'explains future update behavior before monitoring settings' {
        $elementNames = @($operationsStep.elements.name)
        $updatesIndex = [array]::IndexOf($elementNames, 'updates')
        $monitoringIndex = [array]::IndexOf($elementNames, 'monitoring')
        $updateDefaultsInfo = $updatesSection.elements | Where-Object { $_.name -eq 'updateDefaultsInfo' }
        $failedCleanupInfo = $updatesSection.elements | Where-Object { $_.name -eq 'failedCleanupInfo' }

        $updatesSection.label | Should -Be 'Session Host Update and Cleanup'
        $updatesIndex | Should -BeGreaterThan -1
        $updatesIndex | Should -BeLessThan $monitoringIndex
        $updateDefaultsInfo.options.text | Should -Match 'do not start or schedule an update'
        $updateDefaultsInfo.options.text | Should -Match 'users who remain after the delay are signed out'
        $failedCleanupInfo.options.text | Should -Match 'provisioning a new or replacement host fails'
        $failedCleanupInfo.options.text | Should -Match 'does not control successful host replacement or user sessions'
    }
}




Describe 'Automated host-pool FSLogix storage prefix' {
    It 'allows only an optional lowercase alphanumeric prefix up to 13 characters' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $tagsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'tagsAndNaming' }
        $namingSection = $tagsStep.elements | Where-Object { $_.name -eq 'naming' }
        $prefix = $namingSection.elements | Where-Object { $_.name -eq 'fslogixStoragePrefixValue' }

        $prefix.constraints.required | Should -Be $false
        $prefix.constraints.regex | Should -Be '^[a-z0-9]{0,13}$'
        $prefix.toolTip | Should -Match 'lowercase letters or numbers'
        $prefix.constraints.validationMessage | Should -Match 'lowercase letters or numbers'
        '' | Should -Match $prefix.constraints.regex
        'fslogix123456' | Should -Match $prefix.constraints.regex
        'fslogix1234567' | Should -Not -Match $prefix.constraints.regex
        'fslogix-prefix' | Should -Not -Match $prefix.constraints.regex
        ([regex]::IsMatch('FSLOGIX', $prefix.constraints.regex)) | Should -Be $false
    }
}
