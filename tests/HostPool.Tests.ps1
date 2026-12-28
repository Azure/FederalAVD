BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formCases = @(
        @{
            Name = 'standard host pool'
            Path = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'
        }
        @{
            Name = 'session hosts add-on'
            Path = Join-Path $repoRoot 'deployments\add-ons\sessionHosts\uiFormDefinition.json'
        }
        @{
            Name = 'session host replacer add-on'
            Path = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json'
        }
    )
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $repoRoot = Split-Path -Parent $PSScriptRoot
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $formCases = @(
        @{
            Name = 'standard host pool'
            Path = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'
        }
        @{
            Name = 'session hosts add-on'
            Path = Join-Path $repoRoot 'deployments\add-ons\sessionHosts\uiFormDefinition.json'
        }
        @{
            Name = 'session host replacer add-on'
            Path = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json'
        }
    )
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $standardFormPath = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'
    $standardBicepPath = Join-Path $repoRoot 'deployments\hostpools\hostpool.bicep'
    $standardTemplatePath = Join-Path $repoRoot 'deployments\hostpools\hostpool.json'
    $automatedFormPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
    $automatedBicepPath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep'
    $standardCorePath = $standardBicepPath
    $automatedCorePath = $automatedBicepPath
    $hostPoolNamingPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\naming\internal.bicep'
    $standardControlPlanePath = Join-Path $repoRoot 'deployments\hostpools\modules\control-plane\controlPlane.bicep'
    $automatedControlPlanePath = Join-Path $repoRoot 'deployments\automatedHostPools\modules\controlPlane.bicep'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $standardFormPath = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'

    function Get-NativeObjectFieldBinding([string] $Expression, [string] $Property) {
        return Get-CuiObjectBinding $Expression $Property
    }

    function Get-StandardPortalNetworkingBindings($Parameters) {
        $result = $Parameters | ConvertTo-Json -Depth 100 | ConvertFrom-Json
        foreach ($pair in @(
            @{ Key = 'operationsPrivateEndpointSubnetResourceId'; Old = 'keyVaultPrivateEndpointSubnetResourceId' }
            @{ Key = 'hostPoolResourcesPrivateEndpointSubnetResourceId'; Old = 'storagePrivateEndpointSubnetResourceId' }
        )) {
            $result | Add-Member -NotePropertyName $pair.Old -NotePropertyValue (
                $Parameters.($pair.Key))
        }
        foreach ($pair in @(
            @{ Key = 'azureBackupPrivateDnsZoneResourceId'; Old = 'backup' }; @{ Key = 'azureBlobPrivateDnsZoneResourceId'; Old = 'blob' }
            @{ Key = 'azureFilesPrivateDnsZoneResourceId'; Old = 'file' }; @{ Key = 'azureKeyVaultPrivateDnsZoneResourceId'; Old = 'vault' }
            @{ Key = 'azureQueuePrivateDnsZoneResourceId'; Old = 'queue' }
        )) {
            $result | Add-Member -NotePropertyName "$($pair.Old)PrivateDnsZoneResourceId" -NotePropertyValue (
                $Parameters.($pair.Key))
        }
        return $result
    }
}

Describe 'Host-pool availability-zone controls' {
    Context '<Name>' -ForEach $formCases {
        BeforeAll {
            $formCase = $_
            $form = Get-Content -LiteralPath $formCase.Path -Raw | ConvertFrom-Json
            $hostsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'hosts' }
            $resourceSkusApi = $hostsStep.elements | Where-Object { $_.name -eq 'resourceSkusApi' }
            $specs = $hostsStep.elements | Where-Object { $_.name -eq 'specs' }
            $genericSize = $specs.elements | Where-Object { $_.name -eq 'sizeGeneric' }
            $availability = $hostsStep.elements | Where-Object { $_.name -eq 'availability' }
            $availabilityOption = $availability.elements | Where-Object { $_.name -eq 'availability' }
            $availabilityZones = $availability.elements | Where-Object { $_.name -eq 'availabilityZones' }
        }

        It 'projects advertised and restricted zones from the SKU API' {
            $availabilityZones.constraints.allowedValues | Should -Match 'resourceSkusApi\.value'
            $availabilityZones.constraints.allowedValues | Should -Match 'locationInfo'
            $availabilityZones.constraints.allowedValues | Should -Match "restriction\.type, 'Zone'"
            $availabilityZones.constraints.allowedValues | Should -Not -Match 'transformed\.'
        }

        It 'keeps availability options populated and filters restricted zone choices' {
            $availabilityOption.constraints.allowedValues | Should -Match 'resourceSkusApi\.value'
            $availabilityOption.constraints.allowedValues | Should -Match "restriction\.type, 'Zone'"
            $availabilityOption.defaultValue | Should -Match "restriction\.type, 'Zone'"
            $availabilityZones.constraints.allowedValues | Should -Match "(sku\.restrictedZones|restriction\.type, 'Zone')"
            $availabilityZones.defaultValue | Should -Match "(sku\.restrictedZones|restriction\.type, 'Zone')"
        }

        It 'uses an API-backed searchable VM-size dropdown' {
            $genericSize.type | Should -Be 'Microsoft.Common.DropDown'
            $genericSize.filter | Should -Be $true
            $genericSize.constraints.allowedValues | Should -Match "resourceSkusApi\.transformed\.(genericVMSizes|vmSizes)"
            ($resourceSkusApi.request.transforms.PSObject.Properties.Value -join "`n") | Should -Match 'description:join'
            (Get-Content -LiteralPath $formCase.Path -Raw) | Should -Not -Match 'Microsoft\.Compute\.SizeSelector'
        }

        It 'preserves the availabilityZones deployment output' {
            $form.view.outputs.parameters.availabilityZones | Should -Match 'availabilityZones'
            $form.view.outputs.parameters.virtualMachineSize | Should -Match 'sizeGeneric'
    }
}
}













Describe 'AVD workspace ownership contract' {
    BeforeAll {
        $standardFormJson = Get-Content -LiteralPath $standardFormPath -Raw
        $automatedFormJson = Get-Content -LiteralPath $automatedFormPath -Raw
        $standardBicep = Get-Content -LiteralPath $standardBicepPath -Raw
        $standardTemplate = Get-Content -LiteralPath $standardTemplatePath -Raw | ConvertFrom-Json
        $automatedBicep = Get-Content -LiteralPath $automatedBicepPath -Raw
        $namingModule = Get-Content -LiteralPath $hostPoolNamingPath -Raw
        $standardControlPlane = Get-Content -LiteralPath $standardControlPlanePath -Raw
        $automatedControlPlane = Get-Content -LiteralPath $automatedControlPlanePath -Raw
    }

    It 'keeps host-pool-specific workspace naming exclusive to the dedicated PoC' {
        $namingModule | Should -Match "resourceName\(convention, 'hostWorkspace', abbreviation, identifier,"
        $namingModule | Should -Match 'resourceGroupControlPlane: hostPoolControlPlaneGroup\(convention, identifier, context, abbreviation\)'
        foreach ($orchestrator in @($standardBicep, $automatedBicep)) {
            $orchestrator | Should -Not -Match 'workspaceCreationScope'
            $orchestrator | Should -Not -Match 'createHostPoolSpecificWorkspace'
            $orchestrator | Should -Match 'workspaceName: naming\.sharedWorkspaceName'
            $orchestrator | Should -Match 'workspaceResourceGroupName: naming\.sharedResourceGroupControlPlane'
            $orchestrator | Should -Match 'createWorkspaceResourceGroup: true'
        }
        ((Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json).view.outputs.parameters.PSObject.Properties.Name -join ',') |
            Should -Not -Match 'workspaceCreationScope'
        ((Get-Content -LiteralPath $automatedFormPath -Raw | ConvertFrom-Json).view.outputs.parameters.PSObject.Properties.Name -join ',') |
            Should -Not -Match 'workspaceCreationScope'
        $pocBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpoolPoc\hostpoolPoc.bicep') -Raw
        $pocBicep | Should -Match 'workspaceName: naming\.workspaceName'
        $pocBicep | Should -Match 'workspaceResourceGroupName: resourceGroupName'
        $automatedParameters = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\parameters\automatedHostPools\example.automatedHostPool.parameters.json') -Raw |
            ConvertFrom-Json
        ($automatedParameters.parameters.PSObject.Properties.Name -join ',') | Should -Not -Match 'workspaceCreationScope'
    }

    It 'uses one production control-plane resource group across personas' {
        $namingModule | Should -Match 'resourceGroupControlPlane: hostPoolControlPlaneGroup\(convention, identifier, context, abbreviation\)'
        $namingModule | Should -Match 'sharedResourceGroupControlPlane: hostPoolControlPlaneGroup\(convention, identifier, context, abbreviation\)'
        $namingModule | Should -Match "resourceName\(convention, 'controlPlaneResourceGroup', abbreviation, identifier,"
        $namingModule | Should -Not -Match "'\$\{identifier\}\$\{cnv_delimiter\}control\$\{cnv_delimiter\}plane'"
        $standardBicep | Should -Match 'var effectiveControlPlaneResourceGroup = naming\.resourceGroupControlPlane'
        $automatedBicep | Should -Match 'name: naming\.resourceGroupControlPlane'
        $automatedBicep | Should -Match 'resourceGroupName: naming\.resourceGroupControlPlane'
    }

    It 'takes an adopted control-plane resource group from the workspace ID and checks its subscription' {
        $namingModule | Should -Match "toLower\(split\(context.existingFeedWorkspaceResourceId, '/'\)\[2\]\) == toLower\(context.sharedServicesSubscriptionId\)"
        $namingModule | Should -Match "\? split\(context.existingFeedWorkspaceResourceId, '/'\)\[4\]"
        $namingModule | Should -Match "fail\('The existing feed workspace subscription must match the target control-plane subscription\.'\)"
    }

    It 'does not create or retag the existing workspace resource group when adopting it' {
        foreach ($orchestrator in @($standardBicep, $automatedBicep)) {
            $orchestrator | Should -Match "module controlPlaneResourceGroup '\.\./shared/modules/resourceModules/resources/resourceGroups/deploy\.bicep' = if \(createFeedWorkspace\)"
        }
        $automatedTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json') -Raw | ConvertFrom-Json
        foreach ($template in @($standardTemplate, $automatedTemplate)) {
            $template.resources.controlPlaneResourceGroup.condition | Should -Be "[variables('createFeedWorkspace')]"
        }
    }

    It 'retains persona-specific resource names and a separate consolidated PoC resource group' {
        foreach ($variable in @('hostPoolName', 'desktopApplicationGroupName', 'scalingPlanName')) {
            $namingModule | Should -Match "$($variable): resourceName\(convention, '[^']+', abbreviation, identifier,"
        }
        $namingModule | Should -Match "resourceGroupConsolidated: resourceName\(convention, 'consolidatedResourceGroup', storage.vmLocationAbbreviation, identifier,"
        $namingModule | Should -Match "resourceGroupHosts: resourceName\(convention, 'hostsResourceGroup', storage.vmLocationAbbreviation, identifier,"
        $namingModule | Should -Match "resourceName\(convention, 'storageResourceGroup', abbreviation, identifier,"
        $pocBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpoolPoc\hostpoolPoc.bicep') -Raw
        $pocBicep | Should -Match 'var resourceGroupName = naming\.resourceGroupConsolidated'
        $pocBicep | Should -Match 'workspaceResourceGroupName: resourceGroupName'
        $pocBicep | Should -Not -Match 'naming\.(resourceGroupControlPlane|sharedResourceGroupControlPlane)'
    }

    It 'imports the proper central bundle directly without a nested naming deployment in every generated consumer' {
        foreach ($relativePath in @(
            'deployments\hostpools\hostpool.json'
            'deployments\automatedHostPools\automatedHostPool.json'
            'deployments\hostpoolPoc\hostpoolPoc.json'
            'deployments\add-ons\fslogixStorage\main.json'
        )) {
            $template = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw | ConvertFrom-Json
            ($template.resources.PSObject.Properties.Name -contains 'naming') | Should -Be $false
            $bundle = if ($relativePath -like '*fslogixStorage*') { 'fslogixNames' } else { 'hostPoolNames' }
            $template.variables.naming | Should -Match "__bicep\.$bundle\("
            $members = $template.functions | Where-Object namespace -eq '__bicep'
            ($members.members.PSObject.Properties.Name -contains $bundle) | Should -Be $true
            if ($bundle -eq 'fslogixNames') {
                ($members.members.PSObject.Properties.Name -contains 'hostPoolNames') | Should -Be $false
            }
        }
    }

    It 'composes shared capabilities directly without nesting the Shared Services entry template' {
        $standardBicep | Should -Not -Match "module sharedServices '../sharedServices/sharedServices.bicep'"
        $standardBicep | Should -Not -Match 'hostPoolCore\.bicep'
        $standardBicep | Should -Match "module controlPlane 'modules/control-plane/controlPlane.bicep'"
        $standardBicep | Should -Match "module sharedMonitoring '../shared/modules/orchestration/monitoring/monitoring.bicep'"
        $standardBicep | Should -Match "module sharedKeyVault '../shared/modules/orchestration/keyVaults/keyVaults.bicep'"
        $standardBicep | Should -Match "module sharedAvdWorkspace '../shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep'"
        $standardBicep | Should -Match "module sharedFilesBackup '../shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep'"
        $automatedBicep | Should -Not -Match "module sharedServices '../sharedServices/sharedServices.bicep'"
        $automatedBicep | Should -Not -Match 'automatedHostPoolCore\.bicep'
        $automatedBicep | Should -Match "module controlPlane 'modules/controlPlane.bicep'"
        $automatedBicep | Should -Match "module sharedMonitoring '../shared/modules/orchestration/monitoring/monitoring.bicep'"
        $automatedBicep | Should -Match "module sharedKeyVault '../shared/modules/orchestration/keyVaults/keyVaults.bicep'"
        $automatedBicep | Should -Match "module sharedAvdWorkspace '../shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep'"
        $automatedBicep | Should -Match "module sharedFilesBackup '../shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep'"
    }

    It 'passes the desktop friendly name to application groups in compiled control planes' {
        foreach ($relativePath in @(
            'deployments\hostpools\hostpool.json'
            'deployments\hostpoolPoc\hostpoolPoc.json'
            'deployments\automatedHostPools\automatedHostPool.json'
        )) {
            $template = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw | ConvertFrom-Json
            $applicationGroup = $template.resources.controlPlane.properties.template.resources.applicationGroup
            $applicationGroup.properties.parameters.friendlyName.value | Should -Be "[parameters('desktopFriendlyName')]"
            $applicationGroup.properties.template.parameters.friendlyName.defaultValue | Should -Be ''
        }
        $standardTemplate.resources.controlPlane.properties.parameters.desktopFriendlyName.value |
            Should -Be "[parameters('desktopFriendlyName')]"
    }

    It 'keeps Shared Services backup PEs independent of new Key Vault PEs' {
        $standardBicep | Should -Match 'var sharedPrivateEndpoint = backupPrivateEndpoint && deploySharedFilesBackup'
        $automatedBicep | Should -Match 'var effectiveBackupPrivateEndpoint = deploySharedFilesBackup && backupPrivateEndpoint'
        $standardBicep | Should -Match 'privateEndpoint: sharedPrivateEndpoint'
        $automatedBicep | Should -Match 'privateEndpoint: effectiveBackupPrivateEndpoint'
        $standardBicep | Should -Match 'privateEndpoint: keyVaultPrivateEndpoint'
        $automatedBicep | Should -Match 'keyVaultPrivateEndpoint: effectiveKeyVaultPrivateEndpoint'
    }

    It 'skips the shared Key Vault orchestration when both vaults are existing or unnecessary' {
        foreach ($orchestrator in @($standardBicep, $automatedBicep)) {
            $orchestrator |
                Should -Match 'var keyVaultDeployment = resolveKeyVaultDeployment\('
            $orchestrator |
                Should -Match "module sharedKeyVault '../shared/modules/orchestration/keyVaults/keyVaults\.bicep' = if \(createKeyVault\)"
            $orchestrator |
                Should -Match 'sharedKeyVault!\.outputs\.keyVaultResourceId'
            $orchestrator | Should -Match 'var createKeyVault = keyVaultDeployment\.createKeyVault'
        }
    }

    It 'keeps module outputs out of existing Key Vault resource identities' {
        $standardBicep |
            Should -Match "resource existingCredentialsKeyVault '.+' existing = if \(!empty\(existingCredentialsKeyVaultResourceId\)\)"

        foreach ($resourceName in @('existingCredentialsKeyVault')) {
            $resource = $standardTemplate.resources.$resourceName
            ($resource.condition | Out-String) | Should -Not -Match "reference\('sharedKeyVault'\)"
            ($resource.subscriptionId | Out-String) | Should -Not -Match "reference\('sharedKeyVault'\)"
            ($resource.resourceGroup | Out-String) | Should -Not -Match "reference\('sharedKeyVault'\)"
            ($resource.name | Out-String) | Should -Not -Match "reference\('sharedKeyVault'\)"
        }
    }

    It 'does not emit indexed vault dependencies for <ModuleName>' -TestCases @(
        @{ ModuleName = 'cvmDiskCmk' }
        @{ ModuleName = 'fslogix' }
        @{ ModuleName = 'sessionHosts' }
    ) {
        param($ModuleName)

        $dependencies = $standardTemplate.resources.$ModuleName.dependsOn
        ($dependencies -join "`n") | Should -Not -Match 'existingKeyVaults'
        $dependencies | Should -Contain 'sharedKeyVault'
    }

    It 'keeps shared workspace and feed endpoint deployment out of both cores' {
        $standardControlPlane | Should -Not -Match 'module feedWorkspace_pe'
        $standardControlPlane | Should -Not -Match 'module globalWorkspace'
        $automatedControlPlane | Should -Not -Match 'module workspaceFeedPrivateEndpoint'
        $automatedControlPlane | Should -Not -Match 'module globalWorkspace'
        (Get-Content -LiteralPath $standardCorePath -Raw) | Should -Match 'existingFeedWorkspaceResourceId: sharedWorkspaceResourceId'
        (Get-Content -LiteralPath $automatedCorePath -Raw) | Should -Match 'existingFeedWorkspaceResourceId: effectiveFeedWorkspaceResourceId'
    }

    It 'does not redeploy existing workspaces unless feed networking is explicitly managed' {
        foreach ($orchestrator in @($standardBicep, $automatedBicep)) {
            $orchestrator | Should -Match "var createFeedWorkspace = empty\(existingFeedWorkspaceResourceId\)"
            $orchestrator |
                Should -Match "var manageFeedWorkspace = createFeedWorkspace \|\| contains\(\['FeedAndHostPool', 'All'\], avdPrivateLinkPrivateRoutes\)"
            $orchestrator |
                Should -Match "module sharedAvdWorkspace '../shared/modules/orchestration/avdWorkspace/avdWorkspace\.bicep' = if \(manageFeedWorkspace\)"
            $orchestrator | Should -Match 'manageWorkspace: manageFeedWorkspace'
            $orchestrator |
                Should -Match '(sharedWorkspaceResourceId|effectiveFeedWorkspaceResourceId) = manageFeedWorkspace\s+\? sharedAvdWorkspace!\.outputs\.workspaceResourceId\s+: existingFeedWorkspaceResourceId'
            $orchestrator |
                Should -Match 'output workspaceFeedPrivateEndpointResourceId string = manageFeedWorkspace\s+\? sharedAvdWorkspace!\.outputs\.workspaceFeedPrivateEndpointResourceId\s+:'
            $orchestrator |
                Should -Match 'output globalFeedWorkspaceResourceId string = manageFeedWorkspace\s+\? sharedAvdWorkspace!\.outputs\.globalWorkspaceResourceId\s+: existingGlobalFeedResourceId'
            $orchestrator |
                Should -Match 'output globalFeedPrivateEndpointResourceId string = manageFeedWorkspace\s+\? sharedAvdWorkspace!\.outputs\.globalFeedPrivateEndpointResourceId\s+:'
        }
    }

    It 'allows the orchestrators to manage feed and global Private Link explicitly' {
        $standardFormJson | Should -Match 'explicitly authorizes the deployment'
        $automatedFormJson | Should -Match 'explicitly authorizes the deployment'
        $standardFormJson | Should -Match '"value": "FeedAndHostPool"'
        $standardFormJson | Should -Match '"value": "All"'
        $automatedFormJson | Should -Match '"value": "FeedAndHostPool"'
        $automatedFormJson | Should -Match '"value": "All"'
    }

    It 'warns before managing feed Private Link on an existing workspace' {
        $standardFormJson | Should -Match '"name": "existingWorkspaceOwnership"'
        $automatedFormJson | Should -Match '"name": "existingWorkspaceOwnership"'
        $standardFormJson | Should -Match '"style": "Warning"'
        $automatedFormJson | Should -Match '"style": "Warning"'
        $standardFormJson | Should -Match 'Carefully review changes to this existing workspace'
        $automatedFormJson | Should -Match 'Carefully review changes to this existing workspace'
        $standardFormJson | Should -Match "existingWorkspaceOwnership[\s\S]{0,500}avdPrivateLinkConfig, 'HostPool'"
        $automatedFormJson | Should -Match "existingWorkspaceOwnership[\s\S]{0,500}privateRoutes, 'HostPool'"
        $standardFormJson | Should -Match 'can affect feed download and client connectivity for every host pool registered to it'
        $automatedFormJson | Should -Match 'can affect feed download and client connectivity for every host pool registered to it'
        $standardFormJson | Should -Match 'Confirm ownership and coordinate the change before continuing'
        $automatedFormJson | Should -Match 'Confirm ownership and coordinate the change before continuing'
    }

    It 'surfaces global-feed detection and its naming limitation' {
        $standardFormJson | Should -Match '"name": "infoBox1"'
        $automatedFormJson | Should -Match '"name": "existingGlobalFeedInfo"'
        $standardFormJson | Should -Match 'reuses its resource ID instead of creating another global-feed workspace'
        $automatedFormJson | Should -Match 'reuses its resource ID instead of creating another global-feed workspace'
        $standardFormJson | Should -Match '"name": "globalFeedCreationWarning"'
        $automatedFormJson | Should -Match '"name": "globalFeedCreationWarning"'
        $standardFormJson | Should -Match 'Automatic detection recognizes workspaces that follow the FederalAVD global-feed naming convention'
        $automatedFormJson | Should -Match 'Automatic detection recognizes workspaces that follow the FederalAVD global-feed naming convention'
        $standardFormJson | Should -Match 'Verify that no global private endpoint exists elsewhere before continuing'
        $automatedFormJson | Should -Match 'Verify that no global private endpoint exists elsewhere before continuing'
    }

    It 'does not manage a global-feed workspace that was supplied as existing' {
        $standardBicep | Should -Match "manageGlobalWorkspace: avdPrivateLinkPrivateRoutes == 'All' && empty\(existingGlobalFeedResourceId\)"
        $automatedBicep | Should -Match "manageGlobalWorkspace: avdPrivateLinkPrivateRoutes == 'All' && empty\(existingGlobalFeedResourceId\)"
    }

    It 'passes monitoring to shared workspace orchestration' {
        $standardBicep | Should -Match 'logAnalyticsWorkspaceResourceId: sharedLogAnalyticsWorkspaceResourceId'
        $automatedBicep | Should -Match 'logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId'
    }

    It 'passes global endpoint networking whenever a new global workspace is required' {
        $standardOutputs = (Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json).view.outputs.parameters
        $standardOutputs = Get-StandardPortalNetworkingBindings $standardOutputs
        $automatedOutputs = (Get-Content -LiteralPath $automatedFormPath -Raw | ConvertFrom-Json).view.outputs.parameters
        $automatedOutputs = Get-StandardPortalNetworkingBindings $automatedOutputs

        foreach ($outputs in @($standardOutputs, $automatedOutputs)) {
            $outputs.existingGlobalFeedResourceId | Should -Match "empty\(filter\(.+contains\(.+global-feed"
            $globalSubnet = $outputs.globalFeedPrivateEndpointSubnetResourceId
            $globalSubnet | Should -Match 'avdPrivateLink'
            $globalSubnet | Should -Not -Match 'createOption'
            $globalSubnet | Should -Not -Match 'enablePrivateDNSIntegration'
            $outputs.globalFeedPrivateDnsZoneResourceId | Should -Match 'enablePrivateDNSIntegration'
            $outputs.globalFeedPrivateDnsZoneResourceId | Should -Not -Match 'createOption'
        }
    }

    It 'passes feed endpoint settings for new and existing workspaces' {
        $standardOutputs = (Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json).view.outputs.parameters
        $standardOutputs = Get-StandardPortalNetworkingBindings $standardOutputs
        $automatedOutputs = (Get-Content -LiteralPath $automatedFormPath -Raw | ConvertFrom-Json).view.outputs.parameters
        $automatedOutputs = Get-StandardPortalNetworkingBindings $automatedOutputs

        foreach ($outputs in @($standardOutputs, $automatedOutputs)) {
            $feedSubnet = $outputs.workspaceFeedPrivateEndpointSubnetResourceId
            $feedSubnet | Should -Match 'HostPool'
            $feedSubnet | Should -Not -Match 'createOption'
            $outputs.workspaceFeedPublicNetworkAccess | Should -Match 'HostPool'
            $outputs.workspaceFeedPublicNetworkAccess | Should -Not -Match 'createOption'
        }
    }
}

Describe 'Standard host-pool Private DNS visibility' {
    BeforeAll {
        $form = Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json
        $zeroTrust = $form.view.properties.steps | Where-Object name -eq zeroTrust
    }

    It 'keeps each DNS namespace in the common PaaS placement independently of AVD' {
        foreach ($pair in @(
            @{ Zone = 'filePrivateDnsZone'; Key = 'azureFilesPrivateDnsZoneResourceId' }
            @{ Zone = 'vaultPrivateDnsZone'; Key = 'azureKeyVaultPrivateDnsZoneResourceId' }
            @{ Zone = 'backupPrivateDnsZone'; Key = 'azureBackupPrivateDnsZoneResourceId' }
            @{ Zone = 'blobPrivateDnsZone'; Key = 'azureBlobPrivateDnsZoneResourceId' }
            @{ Zone = 'queuePrivateDnsZone'; Key = 'azureQueuePrivateDnsZoneResourceId' }
        )) {
            $section = $zeroTrust.elements | Where-Object name -eq paasConnectivity
            @($section.elements | Where-Object name -eq $pair.Zone).Count | Should -Be 1
            $form.view.outputs.parameters.($pair.Key) |
                Should -Match "paasConnectivity\.$($pair.Zone)"
            $section.visible | Should -Not -Match 'avdPrivateLink'
        }
    }

    It 'gates Backup, Queue and Blob DNS with the shared integration checkbox' {
        $backup = $zeroTrust.elements | Where-Object name -eq paasConnectivity
        $mandatory = $backup.elements | Where-Object name -eq backupPrivateDnsZone
        $mandatory.constraints.required | Should -BeTrue
        $mandatory.visible | Should -Match 'enablePrivateDNSIntegration'
        ($backup.elements | Where-Object name -eq queuePrivateDnsZone).visible | Should -Match 'paasConnectivity\.enablePrivateDNSIntegration'
        ($backup.elements | Where-Object name -eq blobPrivateDnsZone).visible | Should -Match 'paasConnectivity\.enablePrivateDNSIntegration'
        Get-Content -LiteralPath $standardBicepPath -Raw | Should -Match 'var blobPrivateDnsZoneResourceId = azureBlobPrivateDnsZoneResourceId'
    }

    It 'keeps placement sections flat and rejects removed topology references' {
        foreach ($section in $zeroTrust.elements | Where-Object name -match 'Networking$|^paasConnectivity$') {
            $section.elements.type | Should -Not -Contain 'Microsoft.Common.Section'
        }
        $raw = $form | ConvertTo-Json -Depth 100
        $raw | Should -Not -Match "steps\('zeroTrust'\)\.(privateEndpoints|privateEndpointSubnets|privateEndpointChoices|storagePrivateNetworking|keyVaultPrivateNetworking)\."
    }
}

Describe 'Common host-pool UI form behavior' {
    BeforeAll {
        $standardForm = Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json
        $automatedForm = Get-Content -LiteralPath $automatedFormPath -Raw | ConvertFrom-Json
        $automatedBicep = Get-Content -LiteralPath $automatedCorePath -Raw
        $standardFormJson = Get-Content -LiteralPath $standardFormPath -Raw
        $standardBicep = Get-Content -LiteralPath $standardCorePath -Raw

        $standardControlPlane = $standardForm.view.properties.steps | Where-Object { $_.name -eq 'controlPlane' }
        $standardWorkspaceApi = $standardControlPlane.elements | Where-Object { $_.name -eq 'workspacesApi' }
        $standardWorkspaceSection = $standardControlPlane.elements | Where-Object { $_.name -eq 'workspace' }
        $standardExistingWorkspace = $standardWorkspaceSection.elements | Where-Object { $_.name -eq 'existingWorkspace' }
        $standardScalingPlan = $standardControlPlane.elements | Where-Object { $_.name -eq 'scalingPlan' }
        $standardPooledSchedules = $standardScalingPlan.elements | Where-Object { $_.name -eq 'pooledSchedules' }
        $standardOutputs = $standardForm.view.outputs.parameters
        $standardProfiles = $standardForm.view.properties.steps | Where-Object { $_.name -eq 'userProfiles' }
        $standardAzureFiles = $standardProfiles.elements | Where-Object { $_.name -eq 'azureFiles' }
        $standardStorageRedundancy = $standardAzureFiles.elements | Where-Object { $_.name -eq 'storageRedundancy' }
        $standardStorageRedundancyWarning = $standardAzureFiles.elements |
            Where-Object { $_.name -eq 'storageRedundancyWarning' }

        $automatedControlPlane = $automatedForm.view.properties.steps | Where-Object { $_.name -eq 'controlPlane' }
        $automatedWorkspaceSection = $automatedControlPlane.elements | Where-Object { $_.name -eq 'workspace' }
        $automatedExistingWorkspace = $automatedWorkspaceSection.elements | Where-Object { $_.name -eq 'existingWorkspace' }

        $automatedProfiles = $automatedForm.view.properties.steps | Where-Object { $_.name -eq 'profiles' }
        $automatedStorage = $automatedProfiles.elements | Where-Object { $_.name -eq 'storage' }
        $automatedStorageService = $automatedStorage.elements | Where-Object { $_.name -eq 'service' }
        $automatedStorageRedundancy = $automatedStorage.elements | Where-Object { $_.name -eq 'storageRedundancy' }
        $automatedStorageRedundancyWarning = $automatedStorage.elements |
            Where-Object { $_.name -eq 'storageRedundancyWarning' }

        $automatedOperations = $automatedForm.view.properties.steps | Where-Object { $_.name -eq 'operationsAndMonitoring' }
        $automatedMonitoring = $automatedOperations.elements | Where-Object { $_.name -eq 'monitoring' }
        $automatedEnableMonitoring = $automatedMonitoring.elements | Where-Object { $_.name -eq 'enableMonitoring' }

        $automatedProfiles = $automatedForm.view.properties.steps | Where-Object { $_.name -eq 'profiles' }
        $entraKerberosInfoBox = $automatedProfiles.elements | Where-Object { $_.name -eq 'entraKerberosInfoBox' }
    }

    It 'configures the scaling plan exclusion tag without applying it to every session host' {
        $standardBicep | Should -Match 'scalingPlanExclusionTag: scalingPlanExclusionTag'
        $standardBicep | Should -Match 'tags: tags'
        $standardBicep | Should -Not -Match "var exclusionTag ="
        $standardBicep | Should -Not -Match "var hostTags ="
        $standardBicep | Should -Not -Match 'tags: hostTags'
    }

    It 'groups common PaaS placement before independent AVD Private Link in both forms' {
    foreach ($current in @($standardForm, $automatedForm)) {
        $names = @(($current.view.properties.steps | Where-Object name -eq zeroTrust).elements.name)
        foreach ($section in @('paasConnectivity')) {
            $index = [array]::IndexOf($names, $section)
            $index | Should -BeGreaterOrEqual 0
            $index | Should -BeLessThan ([array]::IndexOf($names, 'avdPrivateLink'))
        }
        $names | Should -Not -Contain 'paasPlacement'
    }
}

    It 'uses scope-specific DNS labels and respects separate AVD integration in both forms' {
        foreach ($case in @(
            @{ Form = $standardForm; Connection = 'wvdPrivateLinkDnsZone'; PaaSDnsLabel = 'Integrate private DNS zones'; Output = $standardForm.view.outputs.parameters.avdPrivateDnsZoneResourceId; SubscriptionStep = 'zeroTrust'; SubscriptionControls = @('avdPrivateLink', 'privateDNSZonesSubscription') }
            @{ Form = $automatedForm; Connection = 'avdPrivateDnsZone'; PaaSDnsLabel = 'Integrate private DNS zones'; Output = $automatedForm.view.outputs.parameters.avdPrivateDnsZoneResourceId; SubscriptionStep = 'zeroTrust'; SubscriptionControls = @('avdPrivateLink', 'privateDNSZonesSubscription') }
        )) {
            $zeroTrust = $case.Form.view.properties.steps | Where-Object name -eq 'zeroTrust'
            $paas = $zeroTrust.elements | Where-Object name -eq 'paasConnectivity'
            $avd = $zeroTrust.elements | Where-Object name -eq 'avdPrivateLink'
            ($paas.elements | Where-Object name -eq 'enablePrivateDNSIntegration').label |
                Should -Be $case.PaaSDnsLabel
            ($avd.elements | Where-Object name -eq 'enablePrivateDNSIntegration').label |
                Should -Be 'Enable AVD Private DNS Zone Integration'
            $connection = $avd.elements | Where-Object name -eq $case.Connection
            $connection.label | Should -Be 'Azure Virtual Desktop (connection / feed)'
            $condition = $connection.visible.Substring(1, $connection.visible.Length - 2)
            $case.Output |
                Should -Be "[if($condition, if(empty(steps('zeroTrust').avdPrivateLink.$($case.Connection)), '', steps('zeroTrust').avdPrivateLink.$($case.Connection)), '')]"
            $subscriptionExpression = "steps('$($case.SubscriptionStep)').$($case.SubscriptionControls -join '.')"
            $subscriptionControl = $case.Form.view.properties.steps | Where-Object name -eq $case.SubscriptionStep
            foreach ($name in $case.SubscriptionControls) {
                $subscriptionControl = $subscriptionControl.elements | Where-Object name -eq $name
                @($subscriptionControl).Count | Should -Be 1
            }
            $api = $avd.elements | Where-Object name -eq privateDNSZonesApi
            $api.condition |
                Should -Match 'avdPrivateLink\.enablePrivateDNSIntegration'
            $api.request.path |
                Should -Be "[concat($subscriptionExpression.id, '/providers/Microsoft.Network/privateDnsZones?api-version=2018-09-01')]"
        }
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

    It 'maps every standard and automated form output to an entry-template parameter' {
        foreach ($case in @(
            @{ Form = $standardForm; Bicep = $standardBicep }
            @{ Form = $automatedForm; Bicep = $automatedBicep }
        )) {
            $parameters = @([regex]::Matches($case.Bicep, '(?m)^param\s+(\w+)\s') | ForEach-Object { $_.Groups[1].Value })
            foreach ($name in $case.Form.view.outputs.parameters.PSObject.Properties.Name) {
                ($parameters -contains $name) | Should -Be $true
            }
        }
    }

    It 'aligns new Azure Files redundancy defaults with session-host zone availability' {
        $standardStorageRedundancy.defaultValue |
            Should -Match "availability\.availability, 'AvailabilityZones'"
        $automatedStorageRedundancy.defaultValue |
            Should -Match "availability\.option, 'AvailabilityZones'"
        foreach ($control in @($standardStorageRedundancy, $automatedStorageRedundancy)) {
            $control.defaultValue | Should -Match 'storageSkusApi\.transformed\.skus'
            $control.defaultValue | Should -Match 'Select an available SKU'
        }

        $standardStorageRedundancyWarning.visible | Should -Match "availability\.availability, 'AvailabilityZones'"
        $standardStorageRedundancyWarning.visible | Should -Match "storageRedundancy, 'LocallyRedundant'"
        $automatedStorageRedundancyWarning.visible | Should -Match "availability\.option, 'AvailabilityZones'"
        $automatedStorageRedundancyWarning.visible | Should -Match "storageRedundancy, 'LocallyRedundant'"
    }

    It 'outputs a selected standard workspace without rechecking API results' {
        $standardOutputs.existingFeedWorkspaceResourceId | Should -Be "[if(equals(steps('controlPlane').workspace.createOption, 'update'), steps('controlPlane').workspace.existingWorkspace, '')]"
        $standardOutputs.workspaceFriendlyName | Should -Be "[if(equals(steps('controlPlane').workspace.createOption, 'update'), '', steps('controlPlane').naming.workspaceFriendlyName)]"
        $standardOutputs.existingFeedWorkspaceResourceId | Should -Not -Match 'workspacesApi'
    }

    It 'requires an explicit existing workspace selection in both forms' {
        $standardExistingWorkspace.PSObject.Properties.Name | Should -Not -Match 'defaultValue'
        $automatedExistingWorkspace.PSObject.Properties.Name | Should -Not -Match 'defaultValue'
        $standardExistingWorkspace.constraints.required | Should -Be $true
        $automatedExistingWorkspace.constraints.required | Should -Be $true
    }

    It 'uses the current workspace list API in the standard form' {
        $standardWorkspaceApi.request.path | Should -Match 'api-version=2024-04-03'
        $standardWorkspaceApi.request.path | Should -Not -Match '2022-02-10-preview'
    }

    It 'does not require interaction with pooled scaling dropdowns that have effective defaults' {
        $dropdownsWithDefaults = @(
            'rampUpLoadBalancingAlgorithm'
            'peakLoadBalancingAlgorithm'
            'rampDownLoadBalancingAlgorithm'
            'rampDownForceLogoffUsers'
            'rampDownStopHostsWhen'
            'offPeakLoadBalancingAlgorithm'
        )

        foreach ($id in $dropdownsWithDefaults) {
            $column = $standardPooledSchedules.constraints.columns | Where-Object { $_.id -eq $id }
            $column.element.constraints.required | Should -Be $false
        }

        ($standardPooledSchedules.constraints.columns | Where-Object { $_.id -eq 'daysOfWeek' }).element.constraints.required |
            Should -Be $true
    }

    It 'normalizes omitted standard pooled scaling dropdowns like the automated host pool' {
        $standardBicep | Should -Match "schedule\.\?rampUpLoadBalancingAlgorithm \?\? 'BreadthFirst'"
        $standardBicep | Should -Match "schedule\.\?peakLoadBalancingAlgorithm \?\? 'BreadthFirst'"
        $standardBicep | Should -Match "schedule\.\?rampDownLoadBalancingAlgorithm \?\? 'DepthFirst'"
        $standardBicep | Should -Match 'schedule\.\?rampDownForceLogoffUsers \?\? false'
        $standardBicep | Should -Match "schedule\.\?rampDownStopHostsWhen \?\? 'ZeroSessions'"
        $standardBicep | Should -Match "schedule\.\?offPeakLoadBalancingAlgorithm \?\? 'DepthFirst'"
    }

    It 'matches the selected standard VM SKU exactly for capabilities and zones' {
        $standardFormJson | Should -Not -Match "\(sku\) => contains\(sku\.name, if\(equals\(steps\('hosts'\)\.security\.securityType"
        $standardFormJson | Should -Match "\(sku\) => equals\(sku\.name, if\(equals\(steps\('hosts'\)\.security\.securityType"
    }

    It 'enables automated AVD Insights monitoring by default' {
        $automatedEnableMonitoring.defaultValue | Should -Be $true
    }

    It 'defaults automated FSLogix storage to Azure Files with Premium media' {
        $automatedStorageService.defaultValue | Should -Be 'Azure Files'
        $media = $automatedStorage.elements | Where-Object name -EQ 'profileStorageTier'
        $media.defaultValue | Should -Be 'Premium SSD'
        $media.defaultValue | Should -BeIn $media.constraints.allowedValues.label
        $automatedForm.view.outputs.parameters.fslogixStorageService | Should -Match "'AzureFiles'"
        $automatedBicep | Should -Match "param fslogixStorageService string = 'AzureFiles'"
        $automatedBicep | Should -Match "param fslogixProfileStorageTier string = 'Premium'"
    }

    It 'links automated Entra Kerberos guidance to the selected identity model' {
        $entraKerberosInfoBox.options.uri | Should -Match 'EntraKerberos-CloudOnly'
        $entraKerberosInfoBox.options.uri | Should -Match 'entra-kerberos-cloud-only\.md'
        $entraKerberosInfoBox.options.uri | Should -Match 'entra-kerberos-hybrid\.md'
    }
}

Describe 'FSLogix Storage add-on Portal initialization' {
    BeforeAll {
        $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\uiFormDefinition.json') -Raw |
            ConvertFrom-Json
        $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.json') -Raw |
            ConvertFrom-Json
        $policy = Get-TestNamingPolicy
    }

    It 'preserves optional host-pool naming inheritance without reading the policy control during startup' {
        $form.view.outputs.parameters.namingConvention |
            Should -Be "[if(and(equals(steps('scope').storagePurpose.storageAssociation, 'ExistingHostPool'), not(empty(coalesce(steps('scope').storagePurpose.hostPoolProps.tags.hpNamingConvention, ''))), steps('tagsAndNaming').naming.useHostPoolNamingConvention), parse(steps('scope').storagePurpose.hostPoolProps.tags.hpNamingConvention), parse('{}'))]"
        ($form.view.outputs | ConvertTo-Json -Depth 100) | Should -Not -Match 'federalAvdNamingPolicy'
    }

    It 'retains canonical deployment defaults and the object-valued naming parameter' {
        $schema = $template.parameters.namingConvention
        while ($schema.'$ref') {
            $schema = $template.definitions.($schema.'$ref'.Split('/')[-1])
        }
        $schema.type | Should -Be 'object'
        ($template.parameters.namingConvention.defaultValue | ConvertTo-Json -Compress) |
            Should -Be ($policy.defaults | ConvertTo-Json -Compress)
        foreach ($name in $form.view.outputs.parameters.PSObject.Properties.Name) {
            ($name -in @($template.parameters.PSObject.Properties.Name)) | Should -Be $true
        }
    }

    It 'initializes the editable shared-storage identifier with a policy-aligned literal default' {
        $step = $form.view.properties.steps | Where-Object name -eq 'tagsAndNaming'
        $naming = $step.elements | Where-Object name -eq 'naming'
        $identifier = $naming.elements | Where-Object name -eq 'sharedStorageIdentifier'
        $identifier.defaultValue | Should -Be $policy.identifiers.sharedFslogix
        $identifier.defaultValue | Should -Not -Match '^\['
    }
}

Describe 'FSLogix Storage add-on redundancy behavior' {
    BeforeAll {
        $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\uiFormDefinition.json') -Raw |
            ConvertFrom-Json
        $scopeStep = $form.view.properties.steps | Where-Object { $_.name -eq 'scope' }
        $storageSkusApi = $scopeStep.elements | Where-Object { $_.name -eq 'storageSkusApi' }
        $storageStep = $form.view.properties.steps | Where-Object { $_.name -eq 'storage' }
        $storageRedundancy = $storageStep.elements | Where-Object { $_.name -eq 'storageRedundancy' }
        $storageRedundancyWarning = $storageStep.elements |
            Where-Object { $_.name -eq 'storageRedundancyWarning' }
    }

    It 'queries tier-specific Azure Files ZRS SKUs for the selected scope' {
        $storageSkusApi.condition | Should -Match 'resourceScope\.subscription\.id'
        $storageSkusApi.condition | Should -Match 'resourceScope\.location'
        $storageSkusApi.request.path | Should -Match 'Microsoft\.Storage/skus\?api-version=2021-09-01'
        $storageSkusApi.request.transforms.standardZrs | Should -Match "name == 'Standard_ZRS'"
        $storageSkusApi.request.transforms.standardZrs | Should -Match "kind == 'StorageV2'"
        $storageSkusApi.request.transforms.standardZrs | Should -Match "restrictions\[\?type == 'Location'\]"
        $storageSkusApi.request.transforms.premiumZrs | Should -Match "name == 'Premium_ZRS'"
        $storageSkusApi.request.transforms.premiumZrs | Should -Match "kind == 'FileStorage'"
        $storageSkusApi.request.transforms.premiumZrs | Should -Match "restrictions\[\?type == 'Location'\]"
    }

    It 'defaults to ZRS and offers it only when the selected tier supports it in the region' {
        $storageRedundancy.defaultValue | Should -Match "'Zone Redundant'.*'Locally Redundant'"
        $storageRedundancy.defaultValue | Should -Match 'Select an available SKU'
        $storageRedundancy.defaultValue | Should -Match "profileStorageTier, 'Premium'"
        $storageRedundancy.defaultValue | Should -Match 'storageSkusApi\.transformed\.(premiumZrs|standardZrs)'
        $storageRedundancy.defaultValue | Should -Match 'sku\.locations'
        $storageRedundancy.defaultValue | Should -Not -Match 'tryGet|coalesce'
        $storageRedundancy.constraints.allowedValues | Should -Match 'ZoneRedundant'
        $storageRedundancy.constraints.allowedValues | Should -Match 'storageSkusApi\.transformed\.(premiumZrs|standardZrs)'
        $storageRedundancy.constraints.allowedValues | Should -Not -Match 'tryGet|coalesce'
    }

    It 'warns only when ZRS is available and LRS is selected' {
        $storageRedundancyWarning.options.style | Should -Be 'Warning'
        $storageRedundancyWarning.visible | Should -Match "storageRedundancy, 'LocallyRedundant'"
        $storageRedundancyWarning.visible | Should -Match 'storageSkusApi\.transformed\.(premiumZrs|standardZrs)'
        $storageRedundancyWarning.visible | Should -Match 'sku\.locations'
        $storageRedundancyWarning.visible | Should -Not -Match 'tryGet|coalesce'
        $form.view.outputs.parameters.fslogixProfileStorageRedundancy | Should -Match 'storageRedundancy'
    }
}




Describe 'Standard host-pool FSLogix storage prefix' {
    It 'allows only an optional lowercase alphanumeric prefix up to 13 characters' {
        $form = Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json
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

Describe 'Host-pool workspace-dependent Private Link defaults' {
    BeforeDiscovery {
        $privateLinkFormCases = @(
            @{
                Name = 'standard host pool'
                Directory = 'hostpools'
                Routes = 'avdPrivateLinkConfig'
                Access = 'hostpoolPublicNetworkAccess'
                ExistingRouteLabel = 'Only remote session connections use private routes'
                NewRouteLabel = 'Feed download and remote session connections use private routes'
                ExistingAccessLabel = 'Enabled For Clients Only'
                NewAccessLabel = 'Enabled'
            }
            @{
                Name = 'automated host pool'
                Directory = 'automatedHostPools'
                Routes = 'privateRoutes'
                Access = 'hostPoolPublicNetworkAccess'
                ExistingRouteLabel = 'Remote session connections only'
                NewRouteLabel = 'Feed download and remote session connections'
                ExistingAccessLabel = 'Enabled for clients only'
                NewAccessLabel = 'Enabled for private and public routes'
            }
        )
    }

    Context '<Name>' -ForEach $privateLinkFormCases {
        BeforeAll {
            $case = $_
            $formPath = Join-Path (Split-Path -Parent $PSScriptRoot) "deployments\$($case.Directory)\uiFormDefinition.json"
            $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
            $zeroTrust = $form.view.properties.steps | Where-Object { $_.name -eq 'zeroTrust' }
            $privateLink = $zeroTrust.elements | Where-Object { $_.name -eq 'avdPrivateLink' }
            $choiceSectionName = 'avdPrivateLink'
            $choiceSection = $zeroTrust.elements | Where-Object name -eq $choiceSectionName
            $routes = $choiceSection.elements | Where-Object { $_.name -eq $case.Routes }
            $access = $privateLink.elements | Where-Object { $_.name -eq $case.Access }
        }

        It 'uses exact display labels for existing and new workspace defaults' {
            $routes.defaultValue | Should -Be "[if(equals(steps('controlPlane').workspace.createOption, 'update'), '$($case.ExistingRouteLabel)', '$($case.NewRouteLabel)')]"
            $access.defaultValue | Should -Be $case.ExistingAccessLabel
            ($access.constraints.allowedValues | Where-Object label -CEQ $access.defaultValue).value | Should -Be 'EnabledForClientsOnly'
            $feedAccessName = if ($case.Directory -eq 'hostpools') { 'feedWorkspacePublicNetworkAccess' } else { 'workspacePublicNetworkAccess' }
            $feedAccess = $privateLink.elements | Where-Object name -eq $feedAccessName
            ($feedAccess.constraints.allowedValues | Where-Object label -CEQ $feedAccess.defaultValue).value | Should -Be 'Enabled'
            ($privateLink.elements | Where-Object name -eq enablePrivateLink).defaultValue | Should -BeTrue
        }

        It 'maps existing workspace routes to remote sessions and retains clients-only access as an explicit choice' {
            @($routes.constraints.allowedValues | Where-Object { $_.label -ceq $case.ExistingRouteLabel }).Count | Should -Be 1
            @($access.constraints.allowedValues | Where-Object { $_.label -ceq $case.ExistingAccessLabel }).Count | Should -Be 1
            ($routes.constraints.allowedValues | Where-Object { $_.label -ceq $case.ExistingRouteLabel }).value | Should -Be 'HostPool'
            ($access.constraints.allowedValues | Where-Object { $_.label -ceq $case.ExistingAccessLabel }).value | Should -Be 'EnabledForClientsOnly'
        }

        It 'maps new workspace routes to feed and remote sessions and retains public access as an explicit choice' {
            @($routes.constraints.allowedValues | Where-Object { $_.label -ceq $case.NewRouteLabel }).Count | Should -Be 1
            @($access.constraints.allowedValues | Where-Object { $_.label -ceq $case.NewAccessLabel }).Count | Should -Be 1
            ($routes.constraints.allowedValues | Where-Object { $_.label -ceq $case.NewRouteLabel }).value | Should -Be 'FeedAndHostPool'
            ($access.constraints.allowedValues | Where-Object { $_.label -ceq $case.NewAccessLabel }).value | Should -Be 'Enabled'
        }

        It 'retains all three routing and public-access choices without workspace filtering' {
            @($routes.constraints.allowedValues).Count | Should -Be 3
            ($routes.constraints.allowedValues.value | Sort-Object) -join ',' | Should -Be 'All,FeedAndHostPool,HostPool'
            @($access.constraints.allowedValues).Count | Should -Be 3
            ($access.constraints.allowedValues.value | Sort-Object) -join ',' | Should -Be 'Disabled,Enabled,EnabledForClientsOnly'
        }

        It 'keeps parameter-file defaults aligned with public clients and private session hosts' {
            $entryName = if ($case.Directory -eq 'hostpools') { 'hostpool' } else { 'automatedHostPool' }
            $templatePath = Join-Path (Split-Path -Parent $formPath) "$entryName.json"
            $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
            $template.parameters.hostPoolPublicNetworkAccess.defaultValue | Should -Be "[if(equals(parameters('avdPrivateLinkPrivateRoutes'), 'None'), 'Enabled', 'EnabledForClientsOnly')]"
            $template.parameters.workspaceFeedPublicNetworkAccess.defaultValue | Should -Be 'Enabled'
        }

        It 'preserves explicit selections and the Private Link-disabled output behavior' {
            $form.view.outputs.parameters.avdPrivateLinkPrivateRoutes |
                Should -Be "[if(steps('zeroTrust').$choiceSectionName.enablePrivateLink, steps('zeroTrust').$choiceSectionName.$($case.Routes), 'None')]"
            $form.view.outputs.parameters.hostPoolPublicNetworkAccess |
                Should -Be "[if(steps('zeroTrust').$choiceSectionName.enablePrivateLink, steps('zeroTrust').avdPrivateLink.$($case.Access), 'Enabled')]"
    }
}
}

Describe 'Standard host-pool optional session host naming overrides' {
    BeforeAll {
        $formPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'deployments\hostpools\uiFormDefinition.json'
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $namingStep = $form.view.properties.steps | Where-Object { $_.name -eq 'tagsAndNaming' }
        $naming = $namingStep.elements | Where-Object { $_.name -eq 'naming' }
        $toggle = $naming.elements | Where-Object { $_.name -eq 'customizeSessionHostNaming' }
        $patternControlNames = @('vmNameConvOverride', 'diskNameConvOverride', 'nicNameConvOverride')
    }

    It 'makes custom VM, disk and NIC patterns opt-in' {
        $toggle.type | Should -Be 'Microsoft.Common.CheckBox'
        $toggle.PSObject.Properties['defaultValue'] | Should -BeNullOrEmpty
        $toggle.constraints.required | Should -Be $false
    }

    It 'shows all three pattern boxes only when customization is enabled' {
        foreach ($controlName in $patternControlNames) {
            $control = $naming.elements | Where-Object { $_.name -eq $controlName }
            $control.visible | Should -Be "[steps('tagsAndNaming').naming.customizeSessionHostNaming]"
            $control.constraints.required | Should -Be $true
            ($control.constraints | ConvertTo-Json -Depth 10) | Should -Match 'SHNAME'
        }
    }

    It 'ignores hidden stale patterns and delegates unchecked or empty overrides to the shared defaults' {
        foreach ($controlName in $patternControlNames) {
            $guardedValue = "if(or(not(steps('tagsAndNaming').naming.customizeSessionHostNaming),empty(steps('tagsAndNaming').naming.$controlName)),'',steps('tagsAndNaming').naming.$controlName)"
            ($form.view.outputs.parameters.namingConvention -replace '\s+', '') | Should -Match ([regex]::Escape($guardedValue))
        }
    }
}

Describe 'Session host resource naming defaults' {
    It 'uses stable shared defaults independent of resource type abbreviations' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $sharedNaming = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\shared\modules\orchestration\naming\internal.bicep') -Raw

        $sharedNaming | Should -Match 'virtualMachineNameConv:.*: namingPolicy.patterns.virtualMachine'
        $sharedNaming | Should -Match 'virtualMachineDiskNameConv:.*: namingPolicy.patterns.osDisk'
        $sharedNaming | Should -Match 'virtualMachineNicNameConv:.*: namingPolicy.patterns.nic'
        $policy = Get-TestNamingPolicy
        $policy.patterns.virtualMachine | Should -Be 'SHNAME'
        $policy.patterns.osDisk | Should -Be 'SHNAME-osdisk'
        $policy.patterns.nic | Should -Be 'SHNAME-nic'
    }

    It 'uses the same defaults in the Session Hosts template' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $sessionHostsBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHosts\main.bicep') -Raw

        $sessionHostsBicep | Should -Match "(?m)^param virtualMachineNameConv string = 'SHNAME'"
        $sessionHostsBicep | Should -Match "(?m)^param virtualMachineDiskNameConv string = 'SHNAME-osdisk'"
        $sessionHostsBicep | Should -Match "(?m)^param virtualMachineNicNameConv string = 'SHNAME-nic'"
    }

    It 'uses the same defaults in the Session Host Replacer template' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $sessionHostReplacerBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.bicep') -Raw

        $sessionHostReplacerBicep | Should -Match "(?m)^param virtualMachineNameConv string = 'SHNAME'"
        $sessionHostReplacerBicep | Should -Match "(?m)^param virtualMachineDiskNameConv string = 'SHNAME-osdisk'"
        $sessionHostReplacerBicep | Should -Match "(?m)^param virtualMachineNicNameConv string = 'SHNAME-nic'"
    }

    It 'uses the same defaults in the standard host pool form' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $standardForm = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json') -Raw | ConvertFrom-Json
        $standardNamingStep = $standardForm.view.properties.steps | Where-Object { $_.name -eq 'tagsAndNaming' }
        $standardNamingSection = $standardNamingStep.elements | Where-Object { $_.name -eq 'naming' }
        $vmControl = $standardNamingSection.elements | Where-Object { $_.name -eq 'vmNameConvOverride' }
        $diskControl = $standardNamingSection.elements | Where-Object { $_.name -eq 'diskNameConvOverride' }
        $nicControl = $standardNamingSection.elements | Where-Object { $_.name -eq 'nicNameConvOverride' }

        $vmControl.defaultValue | Should -Be 'SHNAME'
        $diskControl.defaultValue | Should -Be 'SHNAME-osdisk'
        $nicControl.defaultValue | Should -Be 'SHNAME-nic'
        $vmControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
        $diskControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
        $nicControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
    }

    It 'preserves tag precedence in the Session Hosts form fallbacks' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $sessionHostsForm = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHosts\uiFormDefinition.json') -Raw | ConvertFrom-Json
        $sessionHostsAdvancedStep = $sessionHostsForm.view.properties.steps | Where-Object { $_.name -eq 'advanced' }
        $sessionHostsNamingSection = $sessionHostsAdvancedStep.elements | Where-Object { $_.name -eq 'sessionHostNaming' }
        $vmControl = $sessionHostsNamingSection.elements | Where-Object { $_.name -eq 'virtualMachineNameConvOverride' }
        $diskControl = $sessionHostsNamingSection.elements | Where-Object { $_.name -eq 'diskNameConvOverride' }
        $nicControl = $sessionHostsNamingSection.elements | Where-Object { $_.name -eq 'networkInterfaceNameConvOverride' }

        $vmControl.defaultValue | Should -Be "[coalesce(steps('basics').hostsRGProps.tags.virtualMachineNameConv, 'SHNAME')]"
        $diskControl.defaultValue | Should -Be "[coalesce(steps('basics').hostsRGProps.tags.virtualMachineDiskNameConv, 'SHNAME-osdisk')]"
        $nicControl.defaultValue | Should -Be "[coalesce(steps('basics').hostsRGProps.tags.virtualMachineNicNameConv, 'SHNAME-nic')]"
        $vmControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
        $diskControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
        $nicControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
    }

    It 'preserves tag precedence in the Session Host Replacer form fallbacks' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $sessionHostReplacerForm = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json') -Raw | ConvertFrom-Json
        $sessionHostReplacerAdvancedStep = $sessionHostReplacerForm.view.properties.steps | Where-Object { $_.name -eq 'advanced' }
        $sessionHostReplacerNamingSection = $sessionHostReplacerAdvancedStep.elements | Where-Object { $_.name -eq 'sessionHostNaming' }
        $vmControl = $sessionHostReplacerNamingSection.elements | Where-Object { $_.name -eq 'virtualMachineNameConvOverride' }
        $diskControl = $sessionHostReplacerNamingSection.elements | Where-Object { $_.name -eq 'diskNameConvOverride' }
        $nicControl = $sessionHostReplacerNamingSection.elements | Where-Object { $_.name -eq 'networkInterfaceNameConvOverride' }

        $vmControl.defaultValue | Should -Be "[coalesce(steps('basics').hostsRGProps.tags.virtualMachineNameConv, 'SHNAME')]"
        $diskControl.defaultValue | Should -Be "[coalesce(steps('basics').hostsRGProps.tags.virtualMachineDiskNameConv, 'SHNAME-osdisk')]"
        $nicControl.defaultValue | Should -Be "[coalesce(steps('basics').hostsRGProps.tags.virtualMachineNicNameConv, 'SHNAME-nic')]"
        $vmControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
        $diskControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
        $nicControl.PSObject.Properties['placeholder'] | Should -BeNullOrEmpty
    }
}

Describe 'Standard host-pool PoC form' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $pocFormPath = Join-Path $repoRoot 'deployments\hostpoolPoc\uiFormDefinition.json'
        $hostPoolTemplatePath = Join-Path $repoRoot 'deployments\hostpoolPoc\hostpoolPoc.json'
        $pocBicepPath = Join-Path $repoRoot 'deployments\hostpoolPoc\hostpoolPoc.bicep'
        $publisherPath = Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'
        $quickStartPath = Join-Path $repoRoot 'docs\get-started\README.md'
        $hostPoolReadmePath = Join-Path $repoRoot 'deployments\hostpoolPoc\README.md'
        $pocParametersPath = Join-Path $repoRoot 'customer-examples\parameters\hostpoolPoc\poc.hostpoolPoc.parameters.json'
        $azureFilesBicepPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\fslogix\modules\azureFiles.bicep'
        $pocFormJson = Get-Content -LiteralPath $pocFormPath -Raw
        $pocForm = Get-Content -LiteralPath $pocFormPath -Raw | ConvertFrom-Json
        $hostPoolTemplateJson = Get-Content -LiteralPath $hostPoolTemplatePath -Raw
        $hostPoolTemplate = $hostPoolTemplateJson | ConvertFrom-Json
        $pocBicep = Get-Content -LiteralPath $pocBicepPath -Raw
        $azureFilesBicep = Get-Content -LiteralPath $azureFilesBicepPath -Raw
        $pocOutputs = $pocForm.view.outputs.parameters
    }

    It 'uses the complete subscription deployment output contract' {
        $basicsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'basics' }
        $scope = $basicsStep.elements | Where-Object { $_.name -eq 'scope' }

        $scope.type | Should -Be 'Microsoft.Common.ResourceScope'
        $pocForm.view.outputs.kind | Should -Be 'Subscription'
        $pocForm.view.outputs.subscriptionId | Should -Be "[steps('basics').scope.subscription.id]"
        $pocForm.view.outputs.location | Should -Be "[steps('basics').scope.location.name]"
    }

    It 'uses the streamlined three-step experience' {
        @($pocForm.view.properties.steps).Count | Should -Be 3
        ($pocForm.view.properties.steps.name -join ',') | Should -Be 'basics,sessionHosts,options'
    }

    It 'requires desktop access groups on the first page' {
        $basicsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'basics' }
        $groupPicker = $basicsStep.elements | Where-Object { $_.name -eq 'groupPickerBlade' }
        $groupSelector = $basicsStep.elements | Where-Object { $_.name -eq 'groupSelector' }

        $groupPicker.type | Should -Be 'Microsoft.Solutions.BladeInvokeControl'
        $groupPicker.bladeReference.parameters.selectionMinimum | Should -Be 1
        $groupSelector.type | Should -Be 'Microsoft.Common.Selector'
        $groupSelector.constraints.required | Should -Be $true
        $groupSelector.value | Should -Be "[steps('basics').groupPickerBlade.transformed.groups]"
        $pocOutputs.appGroupSecurityGroups |
            Should -Be "[steps('basics').groupPickerBlade.transformed.groups]"
    }

    It 'describes the PoC as a disposable demo that ends before pilot or production' {
        $flowContent = @(
            $pocFormJson
            Get-Content -LiteralPath $quickStartPath -Raw
            Get-Content -LiteralPath $hostPoolReadmePath -Raw
            Get-Content -LiteralPath $pocParametersPath -Raw
        ) -join "`n"

        $flowContent | Should -Match '(?i)\bdisposable\b'
        $flowContent | Should -Match '(?i)\btear (?:it|this deployment|the PoC) down\b'
        $flowContent | Should -Match '(?i)\bpilot\b'
        $flowContent | Should -Match '(?i)start a new'
        $flowContent | Should -Match '(?i)full AVD Host Pool'
    }

    It 'warns that common Azure Policy guardrails may deny the PoC' {
        $basicsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'basics' }
        $policyWarning = $basicsStep.elements |
            Where-Object { $_.name -eq 'policyCompatibilityWarning' }
        $quickStart = Get-Content -LiteralPath $quickStartPath -Raw
        $pocReadme = Get-Content -LiteralPath $hostPoolReadmePath -Raw

        $policyWarning.type | Should -Be 'Microsoft.Common.InfoBox'
        $policyWarning.options.style | Should -Be 'Warning'
        $policyWarning.options.text | Should -Match '(?i)Azure Policy guardrails'
        $policyWarning.options.text | Should -Match '(?i)may deny this deployment'
        $policyWarning.options.text | Should -Match '(?i)Do not weaken production guardrails'
        $quickStart | Should -Match '(?i)blocked by policy in regulated subscriptions'
        $quickStart | Should -Match '(?i)Do not weaken production policies'
        $pocReadme | Should -Match '(?i)Azure Policy guardrails'
        $pocReadme | Should -Match '(?i)may deny the deployment'
        $pocReadme | Should -Match '(?i)Do not weaken production guardrails'
    }

    It 'fixes the isolated PoC ownership and security posture' {
        $pocBicep | Should -Match "identitySolution: 'EntraId'"
        $pocBicep | Should -Match "availability: 'None'"
        $pocBicep | Should -Match 'encryptionAtHost: false'
        $pocBicep | Should -Match "hostPoolRDPProperties: 'enablerdsaadauth:i:1;'"
        $pocBicep | Should -Match 'deployScalingPlan: false'
        $pocBicep | Should -Match 'deployRecoveryServices: false'
        $pocBicep | Should -Match 'deployBackupPrivateEndpoints: false'
        $pocBicep | Should -Match "avdPrivateLinkPrivateRoutes: 'None'"
        $pocBicep | Should -Match 'workspaceResourceGroupName: resourceGroupName'
    }

    It 'defaults optional profiles on and monitoring off' {
        $optionsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'options' }
        $fslogix = $optionsStep.elements | Where-Object { $_.name -eq 'deployFSLogixStorage' }
        $monitoring = $optionsStep.elements | Where-Object { $_.name -eq 'enableMonitoring' }

        $fslogix.type | Should -Be 'Microsoft.Common.CheckBox'
        $fslogix.defaultValue | Should -BeTrue
        $monitoring.type | Should -Be 'Microsoft.Common.CheckBox'
        $monitoring.defaultValue | Should -BeFalse
        $pocBicep | Should -Match 'var sessionHostCount = deployFSLogixStorage \? 2 : 1'

        $sessionHostsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'sessionHosts' }
        @($sessionHostsStep.elements | Where-Object { $_.name -eq 'sessionHostCount' }).Count | Should -Be 0
    }

    It 'uses Standard SSD for PoC session-host OS disks' {
        $hostPoolTemplate.variables.osDiskSku | Should -Be 'StandardSSD_LRS'
        $hostPoolTemplate.variables.vmConfigurationTags.vmOSDiskType | Should -Be "[variables('osDiskSku')]"
        $hostPoolTemplate.variables.hostPoolVmTemplate.osDiskType | Should -Be "[variables('osDiskSku')]"
        $hostPoolTemplate.resources.sessionHosts.properties.parameters.diskSku.value | Should -Be "[variables('osDiskSku')]"
    }

    It 'forwards resource-type tags from the Portal to PoC modules' {
        $optionsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'options' }
        $tagsSection = $optionsStep.elements | Where-Object { $_.name -eq 'tags' }
        $tagControl = $tagsSection.elements | Where-Object { $_.name -eq 'resourceTags' }

        $tagControl.type | Should -Be 'Microsoft.Common.TagsByResource'
        foreach ($type in @(
            'Microsoft.Resources/resourceGroups', 'Microsoft.Network/virtualNetworks',
            'Microsoft.Network/networkSecurityGroups', 'Microsoft.Network/publicIPAddresses',
            'Microsoft.Network/natGateways', 'Microsoft.Network/networkInterfaces',
            'Microsoft.Compute/virtualMachines', 'Microsoft.DesktopVirtualization/Workspaces',
            'Microsoft.DesktopVirtualization/hostPools', 'Microsoft.DesktopVirtualization/applicationGroups',
            'Microsoft.Storage/storageAccounts', 'Microsoft.OperationalInsights/workspaces',
            'Microsoft.Insights/dataCollectionEndpoints', 'Microsoft.Insights/dataCollectionRules'
        )) {
            $tagControl.resources | Should -Contain $type
        }
        $pocOutputs.tags | Should -Be "[steps('options').tags.resourceTags]"
        $selectedTags = @{
            'Microsoft.Resources/resourceGroups' = @{ Environment = 'PoC' }
            'Microsoft.Compute/virtualMachines' = @{ Owner = 'Operations' }
        }
        $submittedTags = Invoke-CuiExpression $pocOutputs.tags @{ options = @{ tags = @{ resourceTags = $selectedTags } } }
        $submittedTags['Microsoft.Resources/resourceGroups'].Environment | Should -Be 'PoC'
        $submittedTags['Microsoft.Compute/virtualMachines'].Owner | Should -Be 'Operations'
        $hostPoolTemplate.parameters.tags.type | Should -Be 'object'
        @($hostPoolTemplate.parameters.tags.defaultValue.PSObject.Properties).Count | Should -Be 0
        $hostPoolTemplate.resources.resourceGroup.properties.parameters.tags.value | Should -Match "parameters\('tags'\)"
        foreach ($module in @('network', 'monitoring', 'workspace', 'controlPlane', 'fslogix', 'sessionHosts')) {
            $hostPoolTemplate.resources.$module.properties.parameters.tags.value | Should -Be "[parameters('tags')]"
        }
    }

    It 'skips the deployment helper and NTFS ACL step for storage-account-key authentication' {
        $standardBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\hostpool.bicep') -Raw
        $fslogixStorageAddonBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.bicep') -Raw

        $azureFilesBicep | Should -Match "(?s)module SetNTFSPermissions [^\r\n]* = \[\s*for role in storageRoles: if \(identitySolution != 'EntraId'\)"
        $standardBicep | Should -Match "var createDeploymentVm = \(deployFSLogixStorage && identitySolution != 'EntraId'\)"
        $fslogixStorageAddonBicep | Should -Match "var deploymentVirtualMachineRequired = identitySolution != 'EntraId'"
        $fslogixStorageAddonBicep | Should -Match 'module deploymentHelper .* = if \(deployDeploymentVirtualMachine\)'
        $fslogixStorageAddonBicep | Should -Match 'module cleanupDeploymentHelper .* = if \(deployDeploymentVirtualMachine\)'
        $pocBicep | Should -Not -Match 'module deploymentResourceGroup'
        $pocBicep | Should -Not -Match 'module deploymentHelper'
        $pocBicep | Should -Not -Match 'module cleanupDeploymentHelper'
        $pocBicep | Should -Match "deploymentUserAssignedIdentityClientId: ''"
        $pocBicep | Should -Match "deploymentVirtualMachineName: ''"
    }

    It 'explains the streamlined PoC decisions at each step' {
        $allElements = @($pocForm.view.properties.steps | ForEach-Object { $_.elements })
        $infoBoxes = @($allElements | Where-Object { $_.type -eq 'Microsoft.Common.InfoBox' })
        $infoText = $infoBoxes.options.text -join "`n"

        $infoBoxes.Count | Should -BeGreaterThan 5
        $infoText | Should -Match 'Microsoft Entra security groups'
        $infoText | Should -Match 'private session-host subnet'
        $infoText | Should -Match 'NAT Gateway'
        $infoText | Should -Match 'do not receive public IP addresses'
        $infoText | Should -Match 'latest available Windows 11 multi-session SKU'
        $infoText | Should -Match 'FSLogix profile containers'
        $infoText | Should -Match 'two session hosts'
        $infoText | Should -Match 'Windows Credential Manager'
        $infoText | Should -Match 'AVD Insights'
        $infoText | Should -Match 'disposable demonstration environment'
        $infoText | Should -Match 'delete the consolidated PoC resource group'
        $infoUris = $infoBoxes.options.uri -join "`n"
        $infoUris | Should -Match 'azure/nat-gateway/nat-overview'
        $infoUris | Should -Match 'azure/virtual-desktop/configure-single-sign-on'
        $infoUris | Should -Match 'fslogix/overview-what-is-fslogix'
        $infoUris | Should -Match 'azure/virtual-desktop/insights'
    }

    It 'limits VM sizes to region-available 4-vCPU D4s and D4as SKUs' {
        $sessionHostsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'sessionHosts' }
        $vmSizesApi = $sessionHostsStep.elements | Where-Object { $_.name -eq 'vmSizesApi' }
        $vmSize = $sessionHostsStep.elements | Where-Object { $_.name -eq 'virtualMachineSize' }

        $vmSizesApi.request.path | Should -Match 'Microsoft\.Compute/skus'
        $vmSizesApi.request.path | Should -Match '\$filter=location eq'
        $vmSizesApi.request.transforms.sizes | Should -Match "starts_with\(name, 'Standard_D4s_'\)"
        $vmSizesApi.request.transforms.sizes | Should -Match "starts_with\(name, 'Standard_D4as_'\)"
        $vmSizesApi.request.transforms.sizes | Should -Match "name == 'vCPUs'"
        $vmSizesApi.request.transforms.sizes | Should -Match "== '4'"
        $vmSizesApi.request.transforms.sizes | Should -Match "type == 'Location'"
        $vmSizesApi.request.transforms.sizes | Should -Match "name == 'MemoryGB'"
        $vmSize.type | Should -Be 'Microsoft.Common.DropDown'
        $vmSize.multiLine | Should -Be $true
        $vmSize.filter | Should -Be $true
        $vmSize.constraints.allowedValues | Should -Be "[steps('sessionHosts').vmSizesApi.transformed.sizes]"
    }

    It 'selects the latest region-available Office 365 marketplace SKU' {
        $sessionHostsStep = $pocForm.view.properties.steps | Where-Object { $_.name -eq 'sessionHosts' }
        $skuApi = $sessionHostsStep.elements | Where-Object { $_.name -eq 'office365SkusApi' }

        $skuApi.type | Should -Be 'Microsoft.Solutions.ArmApiControl'
        $skuApi.condition | Should -Match "steps\('basics'\)\.scope\.subscription\.id"
        $skuApi.condition | Should -Match "steps\('basics'\)\.scope\.location\.name"
        $skuApi.request.path | Should -Match '/publishers/MicrosoftWindowsDesktop/artifacttypes/vmimage/offers/office-365/skus'
        $skuApi.request.transforms.latest | Should -Match 'starts_with\(name, `win11`\)'
        $skuApi.request.transforms.latest | Should -Match 'contains\(name, `avd`\)'
        $skuApi.request.transforms.latest | Should -Match 'contains\(name, `m365`\)'
        $skuApi.request.transforms.latest | Should -Match 'sort_by'
        $skuApi.request.transforms.latest | Should -Match 'reverse'
        $skuApi.request.transforms.latest | Should -Match '\|\[0\]'
        $pocBicep | Should -Match "imagePublisher: 'MicrosoftWindowsDesktop'"
        $pocBicep | Should -Match "imageOffer: 'office-365'"
        $pocOutputs.imageSku | Should -Be "[steps('sessionHosts').office365SkusApi.transformed.latest]"
    }

    It 'maps every form output and every required input to the host-pool template' {
        $templateParameterNames = @($hostPoolTemplate.parameters.PSObject.Properties.Name)
        $outputNames = @($pocOutputs.PSObject.Properties.Name)
        $unmappedOutputs = @($outputNames | Where-Object { $_ -notin $templateParameterNames })
        $requiredParameters = @(
            $hostPoolTemplate.parameters.PSObject.Properties |
                Where-Object { -not $_.Value.PSObject.Properties['defaultValue'] } |
                ForEach-Object { $_.Name }
        )
        $missingRequiredParameters = @($requiredParameters | Where-Object { $_ -notin $outputNames })

        $unmappedOutputs | Should -BeNullOrEmpty
        $missingRequiredParameters | Should -BeNullOrEmpty
        $sampleParameters = Get-Content -LiteralPath $pocParametersPath -Raw | ConvertFrom-Json
        @($sampleParameters.parameters.PSObject.Properties.Name | Where-Object { $_ -notin $templateParameterNames }) |
            Should -BeNullOrEmpty
    }

    It 'publishes the dedicated PoC template with the dedicated PoC form' {
        $publisher = Get-Content -LiteralPath $publisherPath -Raw

        $publisher | Should -Match '\[bool\]\$createHostPoolPoc = \$false'
        $publisher | Should -Match "Purpose = 'hostpool-poc'"
        $policy = Get-TestNamingPolicy
        $policy.templateSpecs.hostPoolPoc | Should -Be 'hostpool-poc'
        $publisher | Should -Match "DisplayName = 'AVD Standard PoC'"
        $publisher | Should -Match 'deployments\\hostpoolPoc\\hostpoolPoc\.json'
        $publisher | Should -Match 'deployments\\hostpoolPoc\\uiFormDefinition\.json'
    }

    It 'creates a private NAT-backed network in the consolidated PoC resource group' {
        $hostPoolBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\hostpool.bicep') -Raw

        $hostPoolBicep | Should -Not -Match 'deployStandaloneNetwork'
        $hostPoolBicep | Should -Not -Match 'standaloneNetwork'
        $pocBicep | Should -Match "module resourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy\.bicep'"
        $pocBicep | Should -Match "module network '../networking/modules/vnet-sub-module\.bicep'"
        ([regex]::Matches(
            $pocBicep,
            "resourceId\(\s*subscription\(\)\.subscriptionId,\s*resourceGroupName,"
        )).Count | Should -Be 3
        $pocBicep | Should -Match "defaultRouting: 'nat'"
        $networkBicep = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\networking\modules\vnetResources.bicep') -Raw
        $networkBicep | Should -Match 'defaultOutboundAccess: false'
        $pocBicep | Should -Not -Match 'defaultOutboundAccess:'
        $pocBicep | Should -Match 'vnetResourceGroupName: resourceGroupName'
        $pocBicep | Should -Match 'subnetResourceId: sessionHostSubnetResourceId'
        $pocBicep | Should -Match 'publicIPName:'
        $pocBicep | Should -Match 'natGatewayName:'
        $pocOutputs.PSObject.Properties.Name | Should -Not -Contain 'virtualNetworkResourceId'
        $pocOutputs.PSObject.Properties.Name | Should -Not -Contain 'subnetResourceId'
        $pocOutputs.PSObject.Properties.Name | Should -Not -Contain 'storageServiceEndpointSubnetResourceIds'
        $pocBicep | Should -Match 'storageServiceEndpointSubnetResourceIds: configureStorageServiceEndpoint \? \[sessionHostSubnetResourceId\] : \[\]'
        $pocFormJson | Should -Not -Match '"name": "subnet"'

        $pocParameters = Get-Content -LiteralPath $pocParametersPath -Raw | ConvertFrom-Json
        ($pocParameters.parameters.PSObject.Properties.Name -notcontains 'deployStandaloneNetwork') |
            Should -Be $true
        ($pocParameters.parameters.PSObject.Properties.Name -notcontains 'virtualMachineSubnetResourceId') |
            Should -Be $true
        $hostPoolBicep | Should -Not -Match 'resourceGroupOrganization'
        $hostPoolBicep | Should -Not -Match 'consolidatedResourceGroup'
    }

    It 'does not emit invalid private-endpoint virtual network collection references' {
        $hostPoolTemplateJson | Should -Not -Match 'privateEndpointVirtualNetworks'
        $hostPoolTemplateJson |
            Should -Not -Match "indexOf\(variables\('privateEndpointVirtualNetworkResourceIds'\)"
    }
}

Describe 'Standard host-pool session-host sign-in role' {
    BeforeAll {
        $form = Get-Content -LiteralPath $standardFormPath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $identity = (($form.view.properties.steps | Where-Object name -eq hosts).elements | Where-Object name -eq identity)
        $identityElements = @($identity.elements)
        $machineIdentityIndex = [array]::IndexOf(@($identityElements.name), 'machineIdentity')
        $roleControl = $identityElements | Where-Object name -eq sessionHostLoginRole
        $customRoleApi = $identityElements | Where-Object name -eq sessionHostLoginRolesApi
        $customRoleControl = $identityElements | Where-Object name -eq existingSessionHostLoginRole
        $emptyRolesInfo = $identityElements | Where-Object name -eq sessionHostLoginRoleUnavailable
        $outputs = $form.view.outputs.parameters
        $bicep = Get-Content -LiteralPath $standardBicepPath -Raw
        $assignmentModule = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\modules\rbac\vmUserLoginAssignments.bicep') -Raw
        $loginRoleDefinitionModule = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\modules\rbac\sessionHostLoginRoleDefinition.bicep') -Raw
        $roleAssignmentResourceModule = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\shared\modules\resourceModules\authorization\roleAssignments\resourceGroup\deploy.bicep') -Raw
    }

    It 'places an Entra-only role choice after join type and defaults to the built-in role label' {
        $roleControl.label | Should -Be 'Session Host Sign-in Role'
        $roleControl.defaultValue | Should -Be 'Virtual Machine User Login (built-in)'
        $roleControl.visible | Should -Be "[equals(steps('hosts').identity.machineIdentity, 'EntraID')]"
        $machineIdentityIndex | Should -BeLessThan ([array]::IndexOf(@($identityElements.name), 'sessionHostLoginRole'))
        $roleControl.constraints.allowedValues.value | Should -Be @('VirtualMachineUserLogin', 'CreateCustomRole', 'ExistingCustomRole')
        $roleControl.constraints.allowedValues.label[0] | Should -Be $roleControl.defaultValue
    }

    It 'queries subscription custom roles only for Existing and maps the Bicep outputs' {
        $customRoleApi.condition | Should -Be "[and(equals(steps('hosts').identity.machineIdentity, 'EntraID'), equals(steps('hosts').identity.sessionHostLoginRole, 'ExistingCustomRole'))]"
        $customRoleApi.request.path | Should -Match "steps\('hosts'\)\.scope\.subscription\.id.*Microsoft\.Authorization/roleDefinitions\?api-version=2022-04-01"
        $customRoleControl.constraints.required | Should -Be "[and(equals(steps('hosts').identity.machineIdentity, 'EntraID'), equals(steps('hosts').identity.sessionHostLoginRole, 'ExistingCustomRole'))]"
        $outputs.sessionHostLoginRole | Should -Match "'VirtualMachineUserLogin'"
        $outputs.existingSessionHostLoginRoleId | Should -Match "steps\('hosts'\)\.identity\.existingSessionHostLoginRole"
        $outputs.existingSessionHostLoginRoleId | Should -Match "'ExistingCustomRole'"
    }

    It 'filters custom roles by the VM login data action and reports an empty eligible list' {
        $allowedExpression = $customRoleControl.constraints.allowedValues
        $customRoleApi.request.transforms.customRoles | Should -Be "value[?properties.type=='CustomRole']"
        $allowedExpression | Should -Match 'sessionHostLoginRolesApi\.transformed\.customRoles'
        $allowedExpression | Should -Match "toLower\(string\(role\.properties\.permissions\)\)"
        $allowedExpression | Should -Match 'microsoft\.compute/virtualmachines/login/action'
        $emptyRolesInfo.visible | Should -Match 'sessionHostLoginRolesApi\.transformed\.customRoles'
        $emptyRolesInfo.visible | Should -Match 'empty\(filter\('
        $emptyRolesInfo.options.style | Should -Be 'Warning'
        $emptyRolesInfo.options.text | Should -Match 'No custom role in this subscription'

        $steps = @{
            hosts = @{
                identity = @{
                    machineIdentity = 'EntraID'
                    sessionHostLoginRole = 'ExistingCustomRole'
                    sessionHostLoginRolesApi = @{
                        transformed = @{
                            customRoles = @(
                                @{
                                    id = '/subscriptions/sub/roleDefinitions/eligible'
                                    properties = @{
                                        type = 'CustomRole'
                                        roleName = 'Eligible Login Role'
                                        permissions = @(@{ dataActions = @('Microsoft.Compute/virtualMachines/login/action') })
                                    }
                                }
                                @{
                                    id = '/subscriptions/sub/roleDefinitions/read-only'
                                    properties = @{
                                        type = 'CustomRole'
                                        roleName = 'Read-only Role'
                                        permissions = @(@{ dataActions = @('Microsoft.Compute/virtualMachines/read') })
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
        $eligibleRoles = @(Invoke-CuiExpression $allowedExpression $steps)
        $eligibleRoles | Should -HaveCount 1
        $eligibleRoles[0].label | Should -Be 'Eligible Login Role'
        $eligibleRoles[0].value | Should -Be '/subscriptions/sub/roleDefinitions/eligible'
        Invoke-CuiExpression $emptyRolesInfo.visible $steps | Should -BeFalse

        $steps.hosts.identity.sessionHostLoginRolesApi.transformed.customRoles = @($steps.hosts.identity.sessionHostLoginRolesApi.transformed.customRoles[1])
        Invoke-CuiExpression $emptyRolesInfo.visible $steps | Should -BeTrue
    }

    It 'requires an existing role ID only for the ExistingCustomRole Entra choice' {
        $bicep | Should -Match "param existingSessionHostLoginRoleId string = ''"
        $bicep | Should -Match 'sessionHostLoginRole != ''ExistingCustomRole'' \|\| !empty\(existingSessionHostLoginRoleId\)'
        $bicep | Should -Match "fail\('existingSessionHostLoginRoleId is required when Entra-joined hosts use ExistingCustomRole\.'\)"
        $bicep | Should -Match 'sessionHostLoginRoleConfigurationIsValid && deploymentVmDomainJoinIsValid \? virtualMachinesLocation'
    }

    It 'creates the minimal subscription role only for the selected Entra custom-role option' {
        $bicep | Should -Match "module sessionHostLoginRoleDefinition .* = if \(!contains\(identitySolution, 'DomainServices'\) && sessionHostLoginRole == 'CreateCustomRole'\)"
        $loginRoleDefinitionModule | Should -Match "targetScope = 'subscription'"
        $loginRoleDefinitionModule | Should -Match "name: guid\(subscription\(\)\.id, 'SessionHostLogin'\)"
        $loginRoleDefinitionModule | Should -Match "roleName: 'Session Host User Login \(\$\{subscription\(\)\.subscriptionId\}\)'"
        $loginRoleDefinitionModule | Should -Match 'Least-privilege role for regular-user sign-in to Microsoft Entra joined session hosts\.'
        $loginRoleDefinitionModule | Should -Match "assignableScopes: \[subscription\(\)\.id\]"
        $loginRoleDefinitionModule | Should -Match "'Microsoft.Compute/virtualMachines/login/action'"
        $loginRoleDefinitionModule | Should -Match 'output roleDefinitionId string = sessionHostLoginRoleDefinition\.id'
    }

    It 'preserves the built-in role ID and deterministic assignment name input' {
        $assignmentModule.Contains("param roleDefinitionId string = 'fb879df8-f326-4884-b1cf-06f3ad86be52'") | Should -BeTrue
        $bicep.Contains("sessionHostLoginRole == 'VirtualMachineUserLogin'") | Should -BeTrue
        $bicep.Contains("'fb879df8-f326-4884-b1cf-06f3ad86be52'") | Should -BeTrue
        $assignmentModule.Contains('roleDefinitionId: roleDefinitionId') | Should -BeTrue
        $roleAssignmentResourceModule.Contains('name: guid(resourceGroup().id, principalId, roleDefinitionIdVar)') | Should -BeTrue
        $bicep.Contains("contains(toLower(existingSessionHostLoginRoleId), '/providers/microsoft.authorization/roledefinitions/')") | Should -BeTrue
        $bicep.Contains('subscriptionResourceId(''Microsoft.Authorization/roleDefinitions'', last(split(existingSessionHostLoginRoleId, ''/'')))') | Should -BeTrue
    }
}

Describe 'Standard host-pool Entra SSO RDP properties' {
    BeforeAll {
        $standardBicep = Get-Content -LiteralPath $standardBicepPath -Raw
        $standardTemplate = Get-Content -LiteralPath $standardTemplatePath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $hostPoolDeploymentDoc = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\host-pools\reference.md') -Raw
        $quickStartDoc = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\get-started\README.md') -Raw
        $hostPoolReadme = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\README.md') -Raw
        $controlPlaneDeployment = $standardTemplate.resources.controlPlane

        function Invoke-ArmTemplateAst {
            param(
                $Node,
                [hashtable] $Parameters,
                [hashtable] $Variables,
                [hashtable] $LambdaVariables = @{}
            )

            switch ($Node.Kind) {
                literal { return ,$Node.Value }
                call {
                    if ($Node.Name -eq 'if') {
                        $condition = Invoke-ArmTemplateAst -Node $Node.Arguments[0] -Parameters $Parameters -Variables $Variables -LambdaVariables $LambdaVariables
                        $branch = if ($condition) { 1 } else { 2 }
                        return ,(Invoke-ArmTemplateAst -Node $Node.Arguments[$branch] -Parameters $Parameters -Variables $Variables -LambdaVariables $LambdaVariables)
                    }
                    if ($Node.Name -eq 'lambda') {
                        return ,@{
                            Kind = 'armLambda'
                            Parameter = (Invoke-ArmTemplateAst -Node $Node.Arguments[0] -Parameters $Parameters -Variables $Variables -LambdaVariables $LambdaVariables)
                            Body = $Node.Arguments[1]
                        }
                    }
                    $arguments = [System.Collections.Generic.List[object]]::new()
                    foreach ($argument in $Node.Arguments) {
                        $arguments.Add((Invoke-ArmTemplateAst -Node $argument -Parameters $Parameters -Variables $Variables -LambdaVariables $LambdaVariables))
                    }
                    switch ($Node.Name) {
                        parameters { return ,$Parameters[$arguments[0]] }
                        variables { return ,(Invoke-ArmTemplateExpression -Expression $Variables[$arguments[0]] -Parameters $Parameters -Variables $Variables -LambdaVariables $LambdaVariables) }
                        lambdaVariables {
                            if (-not $LambdaVariables.ContainsKey($arguments[0])) {
                                throw "Unresolved ARM lambda variable: $($arguments[0])"
                            }
                            return ,$LambdaVariables[$arguments[0]]
                        }
                        trim { return ([string] $arguments[0]).Trim() }
                        split { return ,@(([string] $arguments[0]).Split([string] $arguments[1])) }
                        join { return (@($arguments[0]) -join [string] $arguments[1]) }
                        toLower { return ([string] $arguments[0]).ToLowerInvariant() }
                        contains { return (([string] $arguments[0]).IndexOf([string] $arguments[1], [StringComparison]::Ordinal) -ge 0) }
                        startsWith { return ([string] $arguments[0]).StartsWith([string] $arguments[1], [StringComparison]::OrdinalIgnoreCase) }
                        empty { return (Test-CuiEmpty $arguments[0]) }
                        not { return (-not [bool] $arguments[0]) }
                        or { return (@($arguments | Where-Object { [bool] $_ }).Count -gt 0) }
                        format {
                            $formatArgs = @($arguments | Select-Object -Skip 1)
                            return [string]::Format([string] $arguments[0], [object[]] $formatArgs)
                        }
                        map {
                            $lambda = $arguments[1]
                            $result = [System.Collections.Generic.List[object]]::new()
                            foreach ($item in @($arguments[0])) {
                                $scope = $LambdaVariables.Clone()
                                $scope[$lambda.Parameter] = $item
                                $result.Add((Invoke-ArmTemplateAst -Node $lambda.Body -Parameters $Parameters -Variables $Variables -LambdaVariables $scope))
                            }
                            return ,$result.ToArray()
                        }
                        filter {
                            $lambda = $arguments[1]
                            $result = [System.Collections.Generic.List[object]]::new()
                            foreach ($item in @($arguments[0])) {
                                $scope = $LambdaVariables.Clone()
                                $scope[$lambda.Parameter] = $item
                                if ([bool] (Invoke-ArmTemplateAst -Node $lambda.Body -Parameters $Parameters -Variables $Variables -LambdaVariables $scope)) {
                                    $result.Add($item)
                                }
                            }
                            return ,$result.ToArray()
                        }
                        default { throw "Unsupported ARM template function: $($Node.Name)" }
                    }
                }
                default { throw "Unexpected ARM AST node kind: $($Node.Kind)" }
            }
        }

        function Invoke-ArmTemplateExpression {
            param(
                [string] $Expression,
                [hashtable] $Parameters,
                [hashtable] $Variables,
                [hashtable] $LambdaVariables = @{}
            )
            if (-not $Expression.StartsWith('[')) { return $Expression }
            return ,(Invoke-ArmTemplateAst -Node (ConvertTo-CuiAst $Expression) -Parameters $Parameters -Variables $Variables -LambdaVariables $LambdaVariables)
        }
    }

    It 'computes and forwards effectiveHostPoolRDPProperties in source and compiled ARM' {
        $standardBicep | Should -Match 'var effectiveHostPoolRDPProperties ='
        $standardBicep | Should -Match 'hostPoolRDPProperties:\s*effectiveHostPoolRDPProperties'
        $standardTemplate.variables.ContainsKey('normalizedHostPoolRDPProperties') | Should -BeTrue
        $standardTemplate.variables.ContainsKey('hostPoolRDPPropertyEntries') | Should -BeTrue
        $standardTemplate.variables.ContainsKey('hasExplicitEntraSsoRdpProperty') | Should -BeTrue
        $standardTemplate.variables.ContainsKey('effectiveHostPoolRDPProperties') | Should -BeTrue
        $controlPlaneDeployment | Should -Not -BeNullOrEmpty
        $controlPlaneDeployment.properties.parameters.hostPoolRDPProperties.value |
            Should -Be "[variables('effectiveHostPoolRDPProperties')]"
    }

    It 'documents automatic Entra SSO RDP behavior, opt-out, and standard vs automated host-pool scope' {
        $hostPoolDeploymentDoc | Should -Match 'automatically adds `enablerdsaadauth:i:1;`'
        $hostPoolDeploymentDoc | Should -Match '`enablerdsaadauth:i:0;`'
        $hostPoolDeploymentDoc | Should -Match 'refresh their client resources'
        $hostPoolDeploymentDoc | Should -Match 'Windows Cloud Login'
        $quickStartDoc | Should -Match 'standard host pools \(Paths B and C\) add `enablerdsaadauth:i:1;` automatically'
        $quickStartDoc | Should -Match 'AVD Automated Host Pool\*\* option \(Commercial-only\) still requires adding `enablerdsaadauth:i:1` manually'
        $hostPoolReadme | Should -Match 'Single-line semicolon-delimited RDP properties'
        $hostPoolReadme | Should -Match '`enablerdsaadauth:i:1;` is appended automatically unless an entry already starts with `enablerdsaadauth:`'
    }

    It 'evaluates effectiveHostPoolRDPProperties for <Name>' -TestCases @(
        @{ Name = 'EntraId empty'; Identity = 'EntraId'; InputRdp = ''; Expected = 'enablerdsaadauth:i:1;' }
        @{ Name = 'EntraKerberos-Hybrid empty'; Identity = 'EntraKerberos-Hybrid'; InputRdp = ''; Expected = 'enablerdsaadauth:i:1;' }
        @{ Name = 'EntraKerberos-CloudOnly empty'; Identity = 'EntraKerberos-CloudOnly'; InputRdp = ''; Expected = 'enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId whitespace only'; Identity = 'EntraId'; InputRdp = '   '; Expected = 'enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId semicolons only'; Identity = 'EntraId'; InputRdp = ' ; ; '; Expected = 'enablerdsaadauth:i:1;' }
        @{ Name = 'ADDS empty unchanged'; Identity = 'ActiveDirectoryDomainServices'; InputRdp = ''; Expected = '' }
        @{ Name = 'ADDS custom trailing semicolon unchanged'; Identity = 'ActiveDirectoryDomainServices'; InputRdp = 'redirectclipboard:i:0;'; Expected = 'redirectclipboard:i:0;' }
        @{ Name = 'ADDS custom without trailing semicolon unchanged'; Identity = 'ActiveDirectoryDomainServices'; InputRdp = 'redirectclipboard:i:0'; Expected = 'redirectclipboard:i:0' }
        @{ Name = 'EntraDS empty unchanged'; Identity = 'EntraDomainServices'; InputRdp = ''; Expected = '' }
        @{ Name = 'EntraDS custom trailing semicolon unchanged'; Identity = 'EntraDomainServices'; InputRdp = 'redirectclipboard:i:0;'; Expected = 'redirectclipboard:i:0;' }
        @{ Name = 'EntraDS custom without trailing semicolon unchanged'; Identity = 'EntraDomainServices'; InputRdp = 'redirectclipboard:i:0'; Expected = 'redirectclipboard:i:0' }
        @{ Name = 'EntraId custom without trailing semicolon'; Identity = 'EntraId'; InputRdp = 'redirectclipboard:i:0'; Expected = 'redirectclipboard:i:0;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId custom with trailing semicolon'; Identity = 'EntraId'; InputRdp = 'redirectclipboard:i:0;'; Expected = 'redirectclipboard:i:0;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraKerberos-Hybrid multiple custom properties'; Identity = 'EntraKerberos-Hybrid'; InputRdp = 'use multimon:i:1; redirectclipboard:i:0;'; Expected = 'use multimon:i:1;redirectclipboard:i:0;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId property value containing semicolons'; Identity = 'EntraId'; InputRdp = 'drivestoredirect:s:C:;D:;'; Expected = 'drivestoredirect:s:C:;D:;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId duplicate trailing semicolons'; Identity = 'EntraId'; InputRdp = 'redirectclipboard:i:0;;'; Expected = 'redirectclipboard:i:0;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraKerberos-CloudOnly targetisaadjoined preserved and SSO added'; Identity = 'EntraKerberos-CloudOnly'; InputRdp = 'targetisaadjoined:i:1;'; Expected = 'targetisaadjoined:i:1;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId explicit enabled with semicolon preserved'; Identity = 'EntraId'; InputRdp = 'enablerdsaadauth:i:1;'; Expected = 'enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId explicit enabled without semicolon preserved'; Identity = 'EntraId'; InputRdp = 'enablerdsaadauth:i:1'; Expected = 'enablerdsaadauth:i:1' }
        @{ Name = 'EntraId mixed-case explicit enabled preserved'; Identity = 'EntraId'; InputRdp = 'redirectclipboard:i:0; EnableRdsAadAuth:i:1;'; Expected = 'redirectclipboard:i:0; EnableRdsAadAuth:i:1;' }
        @{ Name = 'EntraId explicit disabled with semicolon preserved'; Identity = 'EntraId'; InputRdp = 'enablerdsaadauth:i:0;'; Expected = 'enablerdsaadauth:i:0;' }
        @{ Name = 'EntraId explicit disabled without semicolon preserved'; Identity = 'EntraId'; InputRdp = 'enablerdsaadauth:i:0'; Expected = 'enablerdsaadauth:i:0' }
        @{ Name = 'EntraId uppercase explicit disabled preserved'; Identity = 'EntraId'; InputRdp = 'redirectclipboard:i:0; ENABLERDSAADAUTH:i:0;'; Expected = 'redirectclipboard:i:0; ENABLERDSAADAUTH:i:0;' }
        @{ Name = 'EntraId explicit disabled with targetisaadjoined preserved'; Identity = 'EntraId'; InputRdp = 'enablerdsaadauth:i:0;targetisaadjoined:i:1;'; Expected = 'enablerdsaadauth:i:0;targetisaadjoined:i:1;' }
        @{ Name = 'EntraId substring prefix false positive rejected'; Identity = 'EntraId'; InputRdp = 'custom_enablerdsaadauth:i:0;'; Expected = 'custom_enablerdsaadauth:i:0;enablerdsaadauth:i:1;' }
        @{ Name = 'EntraId non-delimited substring value false positive rejected'; Identity = 'EntraId'; InputRdp = 'alternate shell:s:enablerdsaadauth:i:0;'; Expected = 'alternate shell:s:enablerdsaadauth:i:0;enablerdsaadauth:i:1;' }
    ) {
        param($Name, $Identity, $InputRdp, $Expected)

        $actual = Invoke-ArmTemplateExpression `
            -Expression $standardTemplate.variables.effectiveHostPoolRDPProperties `
            -Parameters @{
                identitySolution = $Identity
                hostPoolRDPProperties = $InputRdp
            } `
            -Variables $standardTemplate.variables

        $actual | Should -BeExactly $Expected
    }
}
