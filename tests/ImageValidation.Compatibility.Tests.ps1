BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $addonPath = Join-Path $repoRoot 'deployments\add-ons\imageValidation'
    $source = Get-Content -LiteralPath (Join-Path $addonPath 'main.bicep') -Raw
    $template = Get-Content -LiteralPath (Join-Path $addonPath 'main.json') -Raw | ConvertFrom-Json
    $form = Get-Content -LiteralPath (Join-Path $addonPath 'uiFormDefinition.json') -Raw | ConvertFrom-Json
    $vmSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/validation'
    $integrationSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/integration'
    $endpointSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints'
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')

    function New-ImageValidationFixture([string]$Mode) {
        @{
            basics = @{ scope = @{ resourceGroup = 'rg-imgv'; subscription = @{ subscriptionId = 'test-subscription' } } }
            virtualMachine = @{
                general = @{ virtualMachine = 'vm-imgv'; size = 'Standard_D4s_v5'; bootDiagnostics = $true }
                image = @{ licenseType = 'Windows_Client'; versionsApi = @{ transformed = @{ list = @(@{ value = '/gallery/images/image/versions/1.0.0' }) } } }
                credentials = @{ keyVault = @{ id = '/credentials/vault' } }
                network = @{ subnet = $vmSubnet; privateIPAddress = '10.0.0.4'; acceleratedNetworking = $true }
                security = @{ securityType = 'TrustedLaunch'; secureBoot = $true; vTpm = $true; integrityMonitoring = $true }
                disk = @{ controllerType = 'SCSI'; encryptionAtHost = $true; encryptionType = 'EncryptionAtRestWithPlatformKey'; diskEncryptionSet = 'des-imgv' }
                customizations = @{ addCustomScripts = $false }
            }
            functionApp = @{
                general = @{ existingAppServicePlan = $false; appServicePlanSku = 'P0v3'; schedule = '0 0 21 * * *'; timeZone = 'UTC' }
                encryption = @{ vaultMode = 'New'; existingVault = @{ id = '/subscriptions/security/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/existing-enc' } }
                monitoring = @{ enableMonitoring = 'enabled'; workspace = @{ id = '/workspace' }; privateLinkScope = @{ id = '/scope' } }
            }
            networking = @{
                paasConnectivity = @{ scenario = $Mode }
                enableVnetIntegration = $Mode -ne 'Public'
                functionAppOutboundSubnet = $integrationSubnet
                privateEndpointSubnets = @{
                    privateEndpointSubnet = @{ id = $endpointSubnet }; enablePrivateDNSIntegration = $true
                    blobPrivateDnsZone = '/dns/blob'; websitesPrivateDnsZone = '/dns/websites'; vaultPrivateDnsZone = '/dns/vault'
                }
                storageServiceEndpointAccess = @{
                    storagePrivateEndpoint = $true; storagePublicNetworkAccess = 'EnabledWithRestrictions'
                    storagePermittedIPs = @(@{ ipAddress = '203.0.113.1' }); storageServiceEndpointSubnets = @($integrationSubnet)
                }
                functionAppServiceEndpointAccess = @{
                    functionAppPrivateEndpoint = $true; functionAppPublicNetworkAccess = 'EnabledWithRestrictions'
                    functionAppPrivateEndpointPermittedIPs = @(@{ ipAddress = '203.0.113.2' })
                    functionAppPermittedIPs = @(@{ ipAddress = '203.0.113.3' }); functionAppServiceEndpointSubnets = @($vmSubnet)
                }
                keyVaultServiceEndpointAccess = @{
                    keyVaultPrivateEndpoint = $true; keyVaultPublicNetworkAccess = 'EnabledWithRestrictions'
                    keyVaultPermittedIPs = @(@{ ipAddress = '203.0.113.4' }); keyVaultServiceEndpointSubnets = @($vmSubnet)
                }
            }
            advanced = @{
                infrastructureNaming = @{
                    identifier = ''; enableCustomNames = $true; enableCustomAbbreviations = $false
                    applicationInsightsNameOverride = 'appi-imgv'; appServicePlanNameOverride = 'asp-imgv'; functionAppNameOverride = 'fa-imgv'
                    keyVaultNameOverride = 'kv-imgv'; storageAccountNameOverride = 'stimgv'; userAssignedIdentityNameOverride = 'id-imgv'
                    diskNameOverride = 'disk-imgv'; networkInterfaceNameOverride = 'nic-imgv'; templateSpecNameOverride = 'ts-imgv'
                }
                tagsSection = @{ tags = @{ 'Microsoft.Compute/virtualMachines' = @{ Purpose = 'Validation' } } }
            }
        }
    }

}

Describe 'Image Validation parameter and naming compatibility' {
    It 'replaces legacy networking inputs while retaining naming overrides and unrelated parameters' {
        $expected = @(
            'acceleratedNetworking', 'applicationInsightsName', 'appServicePlanName', 'appServicePlanSku', 'appServicePlanResourceId'
            'artifactsContainerUri', 'artifactsUserAssignedIdentityResourceId', 'bootDiagnostics'
            'diskControllerType', 'diskEncryptionSetName', 'diskEncryptionType', 'diskName', 'encryptionAtHost', 'encryptionKeyVaultResourceId'
            'functionAppDelegatedSubnetResourceId', 'functionAppName', 'imageLicenseType', 'imageVersionResourceId'
            'integrityMonitoring', 'keyVaultName', 'keyVaultResourceId', 'location', 'logAnalyticsWorkspaceResourceId'
            'networkInterfaceName', 'privateLinkScopeResourceId', 'privateIPAddress', 'resourceGroupName', 'schedule'
            'secureBoot', 'securityType', 'storageAccountName', 'virtualMachineSubnetResourceId', 'tags', 'templateSpecName', 'timeZone'
            'userAssignedIdentityName', 'virtualMachineCustomizations', 'virtualMachineName', 'virtualMachineSize', 'vTpm'
            'identifier', 'namingConvention', 'namingResourceTypeCodes'
            'functionAppNetworkingConfig', 'keyVaultNetworkingConfig', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds'
        )
        @($template.parameters.PSObject.Properties.Name | Sort-Object) | Should -Be @($expected | Sort-Object)
        $template.parameters.virtualMachineSubnetResourceId.minLength | Should -Be 1
        $template.parameters.virtualMachineSubnetResourceId.PSObject.Properties.Name | Should -Not -Contain 'defaultValue'
        $appStep = $form.view.properties.steps | Where-Object name -eq functionApp
        @($appStep.elements.name) | Should -Be @('general', 'encryption', 'monitoring')
    }

    It 'clears hidden overrides with <Case> toggles without changing the explicit VM and group' -ForEach @(
        @{ Case = 'unchecked'; Toggle = $false }
        @{ Case = 'uninitialized'; Toggle = $null }
    ) {
        $fixture = New-ImageValidationFixture private
        $fixture.advanced.infrastructureNaming.enableCustomNames = $Toggle
        $fixture.advanced.infrastructureNaming.enableCustomAbbreviations = $Toggle
        foreach ($name in @(
            'applicationInsightsName', 'appServicePlanName', 'functionAppName', 'keyVaultName',
            'storageAccountName', 'userAssignedIdentityName', 'diskName', 'networkInterfaceName', 'templateSpecName'
        )) {
            Invoke-CuiExpression $form.view.outputs.parameters.$name $fixture | Should -Be ''
            $template.parameters.$name.defaultValue | Should -Be ''
        }
        $codes = Invoke-CuiExpression $form.view.outputs.parameters.namingResourceTypeCodes $fixture
        $codes.Count | Should -Be 0
        Invoke-CuiExpression $form.view.outputs.parameters.virtualMachineName $fixture | Should -Be 'vm-imgv'
        Invoke-CuiExpression $form.view.outputs.parameters.resourceGroupName $fixture | Should -Be 'rg-imgv'
    }

    It 'serializes custom abbreviations only when enabled and clears a hidden new-plan override' {
        $fixture = New-ImageValidationFixture private
        $fixture.advanced.infrastructureNaming.enableCustomAbbreviations = $true
        $naming = ($form.view.properties.steps | Where-Object name -eq advanced).elements | Where-Object name -eq infrastructureNaming
        foreach ($control in $naming.elements | Where-Object { $_.type -eq 'Microsoft.Common.TextBox' -and $_.name -notmatch 'Override$|^identifier$' }) {
            $fixture.advanced.infrastructureNaming[$control.name] = $control.defaultValue
        }
        $fixture.advanced.infrastructureNaming.functionApps = 'func'
        $codes = Invoke-CuiExpression $form.view.outputs.parameters.namingResourceTypeCodes $fixture
        $codes.functionApps | Should -Be 'func'
        $codes.keyVaults | Should -Be 'kv'
        $codes.Count | Should -Be 8
        $fixture.functionApp.general.existingAppServicePlan = $true
        $fixture.functionApp.general.appServicePlan = @{ id = '/existing/plan' }
        Invoke-CuiExpression $form.view.outputs.parameters.appServicePlanName $fixture | Should -Be ''
        Invoke-CuiExpression $form.view.outputs.parameters.appServicePlanResourceId $fixture | Should -Be '/existing/plan'
    }

    It 'validates explicit <Control> availability without treating a different existing resource as reusable' -ForEach @(
        @{ Control = 'functionApp'; Parameter = 'functionAppName'; ResourceType = 'Microsoft.Web/sites' }
        @{ Control = 'storage'; Parameter = 'storageAccountName'; ResourceType = 'Microsoft.Storage/storageAccounts' }
        @{ Control = 'keyVault'; Parameter = 'keyVaultName'; ResourceType = 'Microsoft.KeyVault/vaults' }
    ) {
        $fixture = New-ImageValidationFixture private
        $naming = ($form.view.properties.steps | Where-Object name -eq advanced).elements | Where-Object name -eq infrastructureNaming
        $controlDefinition = $naming.elements | Where-Object name -eq "${Parameter}Override"
        $validation = $controlDefinition.constraints.validations[-1].isValid
        $apiName = "${Control}CheckNameAvailabilityApi"
        $lookupName = "${Control}ExistingResourceApi"
        $fixture.advanced[$apiName] = $null
        $fixture.advanced[$lookupName] = $null
        Invoke-CuiExpression $validation $fixture | Should -BeFalse
        $fixture.advanced[$apiName] = @{ nameAvailable = $true }
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
        $fixture.advanced[$apiName] = @{ nameAvailable = $false }
        $name = $fixture.advanced.infrastructureNaming["${Parameter}Override"]
        $fixture.advanced[$lookupName] = @{ id = "/subscriptions/test-subscription/resourceGroups/rg-imgv/providers/$ResourceType/$name".ToUpperInvariant() }
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
        $fixture.advanced[$lookupName] = @{ id = "/subscriptions/other/resourceGroups/rg-imgv/providers/$ResourceType/$name" }
        Invoke-CuiExpression $validation $fixture | Should -BeFalse
        $fixture.advanced.infrastructureNaming["${Parameter}Override"] = ''
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
    }

    It 'emits compatible parameter types and selected topology for <Mode>' -ForEach @(
        @{ Mode = 'Private'; Access = 'Disabled'; Endpoint = $true }
        @{ Mode = 'Restricted'; Access = 'EnabledWithRestrictions'; Endpoint = $false }
        @{ Mode = 'Public'; Access = 'Enabled'; Endpoint = $false }
        @{ Mode = 'Custom'; Access = 'EnabledWithRestrictions'; Endpoint = $true }
    ) {
        $fixture = New-ImageValidationFixture $Mode
        $outputs = @{}
        foreach ($output in $form.view.outputs.parameters.PSObject.Properties) {
            $value = Invoke-CuiExpression $output.Value $fixture
            $outputs[$output.Name] = $value
            $parameter = $template.parameters.($output.Name)
            while ($parameter.'$ref') { $parameter = $template.definitions.(($parameter.'$ref' -split '/')[-1]) }
            $type = $parameter.type
            switch ($type) {
                string { $value | Should -BeOfType ([string]) }
                bool { $value | Should -BeOfType ([bool]) }
                array { ($value -is [array]) | Should -BeTrue }
                object { ($value -is [System.Collections.IDictionary]) | Should -BeTrue }
                default { throw "Unexpected parameter: $($output.Name)" }
            }
        }
        $outputs.virtualMachineSubnetResourceId | Should -Be $vmSubnet
        $outputs.functionAppDelegatedSubnetResourceId | Should -Be $(if ($Mode -eq 'Public') { '' } else { $integrationSubnet })
        foreach ($family in @('storage', 'functionApp')) {
            $outputs.functionAppNetworkingConfig[$family].publicNetworkAccess | Should -Be $Access
            $outputs.functionAppNetworkingConfig[$family].privateEndpoint | Should -Be $Endpoint
        }
        $outputs.keyVaultNetworkingConfig.publicNetworkAccess | Should -Be $Access
        $outputs.keyVaultNetworkingConfig.privateEndpoint | Should -Be $Endpoint
        $outputs.privateEndpointSubnetResourceIds.sharedResources | Should -Be $(if ($Endpoint) { $endpointSubnet } else { '' })
        foreach ($entry in @{ blob = '/dns/blob'; websites = '/dns/websites'; vault = '/dns/vault' }.GetEnumerator()) {
            $outputs.privateDnsZoneResourceIds[$entry.Key] | Should -Be $(if ($Endpoint) { $entry.Value } else { '' })
        }
        $outputs.privateLinkScopeResourceId | Should -Be '/scope'
        $outputs.diskEncryptionSetName | Should -Be ''
        @($outputs.virtualMachineCustomizations).Count | Should -Be 0
        $outputs.tags['Microsoft.Compute/virtualMachines'].Purpose | Should -Be 'Validation'
    }

    It 'reuses the selected vault and clears new-vault inputs for <Mode> networking' -ForEach @(
        @{ Mode = 'Private' }; @{ Mode = 'Restricted' }; @{ Mode = 'Public' }; @{ Mode = 'Custom' }
    ) {
        $fixture = New-ImageValidationFixture $Mode
        $fixture.functionApp.encryption.vaultMode = 'Existing'
        Invoke-CuiExpression $form.view.outputs.parameters.encryptionKeyVaultResourceId $fixture |
            Should -Be $fixture.functionApp.encryption.existingVault.id
        Invoke-CuiExpression $form.view.outputs.parameters.keyVaultResourceId $fixture | Should -Be '/credentials/vault'
        Invoke-CuiExpression $form.view.outputs.parameters.keyVaultName $fixture | Should -Be ''
        $config = Invoke-CuiExpression $form.view.outputs.parameters.keyVaultNetworkingConfig $fixture
        $config.Count | Should -Be 0
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        $dns.vault | Should -Be ''
        $network = $form.view.properties.steps | Where-Object name -eq networking
        $section = $network.elements | Where-Object name -eq keyVaultServiceEndpointAccess
        Invoke-CuiExpression $section.visible $fixture | Should -BeFalse
        $placement = $network.elements | Where-Object name -eq privateEndpointSubnets
        $vaultDns = $placement.elements | Where-Object name -eq vaultPrivateDnsZone
        Invoke-CuiExpression $vaultDns.visible $fixture | Should -BeFalse
        $advanced = $form.view.properties.steps | Where-Object name -eq advanced
        foreach ($name in @('keyVaultCheckNameAvailabilityApi', 'keyVaultExistingResourceApi')) {
            $api = $advanced.elements | Where-Object name -eq $name
            Invoke-CuiExpression $api.condition $fixture | Should -BeFalse
        }
        $naming = $advanced.elements | Where-Object name -eq infrastructureNaming
        Invoke-CuiExpression ($naming.elements | Where-Object name -eq keyVaultNameOverride).visible $fixture | Should -BeFalse
        if ($Mode -eq 'Custom') {
            $fixture.networking.enableVnetIntegration = $false
            foreach ($family in @('storage', 'functionApp')) {
                $fixture.networking["${family}ServiceEndpointAccess"]["${family}PrivateEndpoint"] = $false
                $fixture.networking["${family}ServiceEndpointAccess"]["${family}PublicNetworkAccess"] = 'Enabled'
            }
            Invoke-CuiExpression $placement.visible $fixture | Should -BeFalse
            $subnets = Invoke-CuiExpression $form.view.outputs.parameters.privateEndpointSubnetResourceIds $fixture
            $subnets.sharedResources | Should -Be ''
        }
    }

    It 'clears a stale reused-vault ID and restores new-vault controls for <Case> selection' -ForEach @(
        @{ Case = 'new'; Selection = 'New' }
        @{ Case = 'uninitialized'; Selection = $null }
    ) {
        $fixture = New-ImageValidationFixture Private
        $fixture.functionApp.encryption.vaultMode = $Selection
        Invoke-CuiExpression $form.view.outputs.parameters.encryptionKeyVaultResourceId $fixture | Should -Be ''
        Invoke-CuiExpression $form.view.outputs.parameters.keyVaultName $fixture | Should -Be 'kv-imgv'
        $network = $form.view.properties.steps | Where-Object name -eq networking
        $section = $network.elements | Where-Object name -eq keyVaultServiceEndpointAccess
        Invoke-CuiExpression $section.visible $fixture | Should -BeTrue
        $appStep = $form.view.properties.steps | Where-Object name -eq functionApp
        $encryption = $appStep.elements | Where-Object name -eq encryption
        $selector = $encryption.elements | Where-Object name -eq existingVault
        Invoke-CuiExpression $selector.visible $fixture | Should -BeFalse
        Invoke-CuiExpression $selector.constraints.required $fixture | Should -BeFalse
        $fixture.functionApp.encryption.vaultMode = 'Existing'
        Invoke-CuiExpression $selector.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $selector.constraints.required $fixture | Should -BeTrue
    }

    It 'keeps mixed service policies, restricted IP grids and selected DNS independent' {
        $fixture = New-ImageValidationFixture Custom
        $fixture.networking.storageServiceEndpointAccess.storagePrivateEndpoint = $false
        $fixture.networking.keyVaultServiceEndpointAccess.keyVaultPublicNetworkAccess = 'Enabled'
        $fixture.networking.keyVaultServiceEndpointAccess.keyVaultPrivateEndpoint = $false
        $app = Invoke-CuiExpression $form.view.outputs.parameters.functionAppNetworkingConfig $fixture
        $app.storage.privateEndpoint | Should -BeFalse
        $app.storage.permittedIPs | Should -Be @('203.0.113.1')
        $app.storage.serviceEndpointSubnetResourceIds | Should -Be @($integrationSubnet)
        $app.functionApp.privateEndpoint | Should -BeTrue
        $app.functionApp.permittedIPs | Should -Be @('203.0.113.2')
        @($app.functionApp.serviceEndpointSubnetResourceIds).Count | Should -Be 0
        $vault = Invoke-CuiExpression $form.view.outputs.parameters.keyVaultNetworkingConfig $fixture
        $vault.publicNetworkAccess | Should -Be Enabled
        $vault.privateEndpoint | Should -BeFalse
        @($vault.permittedIPs).Count | Should -Be 0
        @($vault.serviceEndpointSubnetResourceIds).Count | Should -Be 0
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        $dns.blob | Should -Be ''
        $dns.websites | Should -Be '/dns/websites'
        $dns.vault | Should -Be ''
        $fixture.networking.functionAppServiceEndpointAccess.functionAppPrivateEndpoint = $false
        $app = Invoke-CuiExpression $form.view.outputs.parameters.functionAppNetworkingConfig $fixture
        $app.functionApp.permittedIPs | Should -Be @('203.0.113.3')
        $app.functionApp.serviceEndpointSubnetResourceIds | Should -Be @($vmSubnet)
    }

    It 'clears stale hidden allowlists for <Mode> presets' -ForEach @(
        @{ Mode = 'Private' }
        @{ Mode = 'Public' }
    ) {
        $fixture = New-ImageValidationFixture $Mode
        $app = Invoke-CuiExpression $form.view.outputs.parameters.functionAppNetworkingConfig $fixture
        $vault = Invoke-CuiExpression $form.view.outputs.parameters.keyVaultNetworkingConfig $fixture
        foreach ($policy in @($app.storage, $app.functionApp, $vault)) {
            @($policy.permittedIPs).Count | Should -Be 0
            @($policy.serviceEndpointSubnetResourceIds).Count | Should -Be 0
        }
    }

    It 'keeps vault-only endpoint placement visible and clears DNS when external resolution is selected' {
        $fixture = New-ImageValidationFixture Custom
        $fixture.networking.enableVnetIntegration = $false
        foreach ($family in @('storage', 'functionApp')) {
            $fixture.networking["${family}ServiceEndpointAccess"]["${family}PrivateEndpoint"] = $false
            $fixture.networking["${family}ServiceEndpointAccess"]["${family}PublicNetworkAccess"] = 'Enabled'
        }
        $network = $form.view.properties.steps | Where-Object name -eq networking
        $placement = $network.elements | Where-Object name -eq privateEndpointSubnets
        Invoke-CuiExpression $placement.visible $fixture | Should -BeTrue
        $subnetApi = $network.elements | Where-Object name -eq subnetsApi
        $fixture.networking.virtualNetwork = @{ id = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet' }
        Invoke-CuiExpression $subnetApi.condition $fixture | Should -BeTrue
        $subnets = Invoke-CuiExpression $form.view.outputs.parameters.privateEndpointSubnetResourceIds $fixture
        $subnets.sharedResources | Should -Be $endpointSubnet
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        $dns.blob | Should -Be ''
        $dns.websites | Should -Be ''
        $dns.vault | Should -Be '/dns/vault'
        $fixture.networking.privateEndpointSubnets.enablePrivateDNSIntegration = $false
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        foreach ($value in $dns.Values) { $value | Should -Be '' }
    }

    It 'gates network inventories before subscription, VNet and DNS choices initialize' {
        $fixture = New-ImageValidationFixture Private
        $fixture.basics.scope.subscription.subscriptionId = $null
        $fixture.networking.virtualNetwork = $null
        $network = $form.view.properties.steps | Where-Object name -eq networking
        $apis = @($network.elements | Where-Object type -eq Microsoft.Solutions.ArmApiControl)
        $placement = $network.elements | Where-Object name -eq privateEndpointSubnets
        $apis += @($placement.elements | Where-Object type -eq Microsoft.Solutions.ArmApiControl)
        foreach ($api in $apis) {
            Invoke-CuiExpression $api.condition $fixture | Should -BeFalse
            Invoke-CuiExpression $api.request.path $fixture | Should -Not -BeNullOrEmpty
        }
    }

    It 'offers Key Vault service-endpoint subnets across regions and exposes incomplete inventories' {
        $fixture = New-ImageValidationFixture Restricted
        $fixture.basics.scope.location = @{ name = 'usgovvirginia' }
        $network = $form.view.properties.steps | Where-Object name -eq networking
        $section = $network.elements | Where-Object name -eq keyVaultServiceEndpointAccess
        $selector = $section.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        $status = $section.elements | Where-Object name -eq inventoryStatus
        Invoke-CuiExpression $status.visible $fixture | Should -BeTrue
        $options = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
        @($options).Count | Should -Be 0
        $vnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet'
        $fixture.networking.serviceEndpointVirtualNetworksApi = @{
            transformed = @{
                loaded = $true; vnets = @(@{ id = $vnet }); vnetRegions = "$vnet=usgovarizona"; nextLink = '/next-page'
                subnets = @(
                    @{ id = "$vnet/subnets/vault"; name = 'vault'; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.KeyVault' }) } }
                    @{ id = "$vnet/subnets/storage"; name = 'storage'; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.Storage' }) } }
                    @{ id = "$vnet/subnets/none"; name = 'none'; properties = @{} }
                )
            }
        }
        $options = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
        $options.Count | Should -Be 1
        $options[0].value | Should -Be "$vnet/subnets/vault"
        $options[0].description | Should -Match usgovarizona
        Invoke-CuiExpression $status.visible $fixture | Should -BeFalse
        $warning = $section.elements | Where-Object name -eq inventoryPageWarning
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
        $warning = $section.elements | Where-Object name -eq noEligibleSubnetsInfo
        Invoke-CuiExpression $warning.visible $fixture -PortalLambdaScope | Should -BeFalse
        $fixture.networking.serviceEndpointVirtualNetworksApi.transformed.subnets = @()
        Invoke-CuiExpression $warning.visible $fixture -PortalLambdaScope | Should -BeTrue
    }

    It 'adapts private endpoints, vault access, runtime subnet and RBAC without changing backend contracts' {
        $call = $template.resources.functionApp.properties
        foreach ($family in @('storage', 'functionApp')) {
            $call.parameters.("${family}PrivateEndpoint").value | Should -Be "[variables('resolvedNetworking').$family.privateEndpoint]"
            $call.parameters.("${family}PrivateEndpointSubnetResourceId") | Should -Match "variables\('sharedPrivateEndpointSubnetResourceId'\)"
        }
        $vault = $template.resources.keyVault
        $vault.properties.parameters.publicNetworkAccess.value | Should -Be "[variables('keyVaultNetworkAccess').publicNetworkAccess]"
        $vault.properties.parameters.networkAcls.value | Should -Be "[variables('keyVaultNetworkAcls')]"
        $template.resources.keyVaultPrivateEndpoint.condition | Should -Be "[variables('resolvedKeyVaultNetworking').privateEndpoint]"
        $call.parameters.functionAppAppSettings.value | Should -Match "'name', 'subnetResourceId', 'value', parameters\('virtualMachineSubnetResourceId'\)"
        $template.resources.virtualNetworkRoleAssignment.subscriptionId | Should -Be "[split(parameters('virtualMachineSubnetResourceId'), '/')[2]]"
        $template.resources.virtualNetworkRoleAssignment.resourceGroup | Should -Be "[split(parameters('virtualMachineSubnetResourceId'), '/')[4]]"
        $template.resources.virtualNetworkRoleAssignment.properties.parameters.virtualNetworkName.value | Should -Be "[split(parameters('virtualMachineSubnetResourceId'), '/')[8]]"
        $template.resources.functionApp.dependsOn | Should -Contain 'keys'
        foreach ($name in $call.parameters.PSObject.Properties.Name) {
            $call.template.parameters.PSObject.Properties.Name | Should -Contain $name
        }
    }
}
