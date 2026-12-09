BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $addonPath = Join-Path $repoRoot 'deployments\add-ons\imageValidation'
    $template = Get-Content (Join-Path $addonPath 'main.json') -Raw | ConvertFrom-Json
    $form = Get-Content (Join-Path $addonPath 'uiFormDefinition.json') -Raw | ConvertFrom-Json
    $vmSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/validation'
    $integrationSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/integration'
    $endpointSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/storage'
    $appEndpointSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/app'
    $network = $form.view.properties.steps | Where-Object name -eq networking
    $storage = $network.elements | Where-Object name -eq storageServiceEndpointAccess
    $inbound = $network.elements | Where-Object name -eq inboundAccess
    $namingStep = $form.view.properties.steps | Where-Object name -eq namingAndTags
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')

    function New-ImageValidationFixture([string]$Mode = 'Private') {
        @{
            basics = @{scope=@{
                resourceGroup=@{mode='New';value=@{name='rg-imgv';location='westus2';resourceId='/subscriptions/test-subscription/resourceGroups/rg-imgv'}}
                subscription=@{subscriptionId='test-subscription'};location=@{name='eastus'}
            }}
            virtualMachine = @{
                general=@{size='Standard_D4s_v5';bootDiagnostics=$true}
                image=@{licenseType='Windows_Client';versionsApi=@{transformed=@{list=@(@{value='/gallery/images/image/versions/1.0.0'})}}}
                credentials=@{keyVault=@{id='/credentials/vault'}}
                network=@{subnet=$vmSubnet;privateIPAddress='10.0.0.4';acceleratedNetworking=$true}
                security=@{securityType='TrustedLaunch';secureBoot=$true;vTpm=$true;integrityMonitoring=$true}
                disk=@{controllerType='SCSI';encryptionAtHost=$true;encryptionType='EncryptionAtRestWithPlatformKey'}
                customizations=@{addCustomScripts=$false}
            }
            functionApp = @{
                general=@{existingAppServicePlan=$false;appServicePlanSku='P0v3';schedule='0 0 21 * * *';timeZone='UTC'}
                encryption=@{vaultMode='New';existingVault=@{id='/subscriptions/security/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/existing-enc'}}
                monitoring=@{enableMonitoring='enabled';workspace=@{id='/workspace'};privateLinkScope=@{id='/scope'}}
            }
            networking = @{
                enablePublicAccess=$false;enableVnetIntegration=$true
                inboundAccess=@{restrictPublicAccess=$true;enablePrivateEndpoint=$true;enablePrivateDNSIntegration=$true;privateEndpointSubnet=@{id=$appEndpointSubnet};websitesPrivateDnsZone='/dns/websites'}
                outboundAccess=@{functionAppOutboundSubnet=$integrationSubnet}
                storageServiceEndpointAccess=@{scenario=$Mode;privateEndpointSubnet=@{id=$endpointSubnet};enablePrivateDNSIntegration=$true;blobPrivateDnsZone='/dns/blob';vaultPrivateDnsZone='/dns/vault';storageServiceEndpointSubnets=@($integrationSubnet)}
            }
            namingAndTags = @{
                validationNames=@{virtualMachine='vm-imgv';diskEncryptionSet='des-imgv'}
                infrastructureNaming=@{
                    identifier='';enableCustomNames=$true;enableCustomAbbreviations=$false
                    applicationInsightsNameOverride='appi-imgv';appServicePlanNameOverride='asp-imgv';functionAppNameOverride='fa-imgv'
                    keyVaultNameOverride='kv-imgv';storageAccountNameOverride='stimgv';userAssignedIdentityNameOverride='id-imgv'
                    diskNameOverride='disk-imgv';networkInterfaceNameOverride='nic-imgv';templateSpecNameOverride='ts-imgv'
                }
                tagsSection=@{tags=@{'Microsoft.Compute/virtualMachines'=@{Purpose='Validation'}}}
            }
        }
    }
}

Describe 'Image Validation SQM networking and naming compatibility' {
    It 'emits the selected <Mode> group name and creation flag independently of resource region' -ForEach @(
        @{Mode='New';Create=$true}; @{Mode='Existing';Create=$false}
    ) {
        $fixture = New-ImageValidationFixture
        $fixture.basics.scope.resourceGroup.mode = $Mode
        $scope = ($form.view.properties.steps | Where-Object name -eq basics).elements | Where-Object name -eq scope
        $info = $scope.elements | Where-Object name -eq existingResourceGroupInfo
        Invoke-CuiExpression $form.view.outputs.parameters.resourceGroupName $fixture | Should -Be rg-imgv
        Invoke-CuiExpression $form.view.outputs.parameters.createResourceGroup $fixture | Should -Be $Create
        Invoke-CuiExpression $form.view.outputs.location $fixture | Should -Be eastus
        Invoke-CuiExpression $info.visible $fixture | Should -Be (-not $Create)
        foreach ($control in @('functionApp','keyVault','storage')) {
            $api = $namingStep.elements | Where-Object name -eq "${control}ExistingResourceApi"
            Invoke-CuiExpression $api.condition $fixture | Should -BeTrue
            Invoke-CuiExpression $api.request.path $fixture | Should -Match '/resourceGroups/rg-imgv/providers/'
        }
    }

    It 'requires a selected group and suppresses existing-resource lookups on cold load' {
        $fixture = New-ImageValidationFixture
        $fixture.basics.scope.resourceGroup = $null
        $scope = ($form.view.properties.steps | Where-Object name -eq basics).elements | Where-Object name -eq scope
        $picker = $scope.elements | Where-Object name -eq resourceGroup
        Invoke-CuiExpression $picker.constraints.validations[0].isValid $fixture | Should -BeFalse
        Invoke-CuiExpression $form.view.outputs.parameters.createResourceGroup $fixture | Should -BeFalse
        foreach ($api in $namingStep.elements | Where-Object name -Like '*ExistingResourceApi') {
            Invoke-CuiExpression $api.condition $fixture | Should -BeFalse
            Invoke-CuiExpression $api.request.path $fixture | Should -Not -BeNullOrEmpty
        }
    }

    It 'emits typed parameters with independent SQM Storage <Mode> networking' -ForEach @(
        @{Mode='Private';Access='Disabled';Endpoint=$true}
        @{Mode='Restricted';Access='EnabledWithRestrictions';Endpoint=$false}
        @{Mode='Public';Access='Enabled';Endpoint=$false}
    ) {
        $fixture = New-ImageValidationFixture $Mode
        $outputs = @{}
        foreach ($output in $form.view.outputs.parameters.PSObject.Properties) {
            $value = Invoke-CuiExpression $output.Value $fixture
            $outputs[$output.Name] = $value
            $parameter = $template.parameters.($output.Name)
            $parameter | Should -Not -BeNullOrEmpty
            while ($parameter.'$ref') { $parameter = $template.definitions.(($parameter.'$ref' -split '/')[-1]) }
            switch ($parameter.type) {
                string { $value | Should -BeOfType ([string]) }
                bool { $value | Should -BeOfType ([bool]) }
                array { ($value -is [array]) | Should -BeTrue }
                object { ($value -is [Collections.IDictionary]) | Should -BeTrue }
                default { throw "Unexpected type for $($output.Name): $($parameter.type)" }
            }
        }
        $outputs.functionAppNetworkingConfig.storage.publicNetworkAccess | Should -Be $Access
        $outputs.functionAppNetworkingConfig.storage.privateEndpoint | Should -Be $Endpoint
        $outputs.functionAppNetworkingConfig.functionApp.publicNetworkAccess | Should -Be Disabled
        $outputs.functionAppNetworkingConfig.functionApp.privateEndpoint | Should -BeTrue
        ($outputs.keyVaultNetworkingConfig | ConvertTo-Json -Compress) | Should -Be ($outputs.functionAppNetworkingConfig.storage | ConvertTo-Json -Compress)
        $outputs.privateEndpointSubnetResourceIds.storage | Should -Be $(if ($Endpoint) {$endpointSubnet} else {''})
        $outputs.privateEndpointSubnetResourceIds.functionApp | Should -Be $appEndpointSubnet
        $outputs.privateDnsZoneResourceIds.blob | Should -Be $(if ($Endpoint) {'/dns/blob'} else {''})
        $outputs.privateDnsZoneResourceIds.vault | Should -Be $(if ($Endpoint) {'/dns/vault'} else {''})
        $outputs.privateDnsZoneResourceIds.websites | Should -Be '/dns/websites'
        $outputs.virtualMachineSubnetResourceId | Should -Be $vmSubnet
        $outputs.functionAppDelegatedSubnetResourceId | Should -Be $integrationSubnet
        $outputs.diskEncryptionSetName | Should -Be ''
    }

    It 'keeps SQM public inbound scope independent of Storage and outbound integration' -ForEach @(
        @{Restricted=$false;Expected='Enabled'}; @{Restricted=$true;Expected='EnabledWithRestrictions'}
    ) {
        $fixture = New-ImageValidationFixture Private
        $fixture.networking.enablePublicAccess = $true
        $fixture.networking.inboundAccess.restrictPublicAccess = $Restricted
        $fixture.networking.inboundAccess.functionAppServiceEndpointSubnets = @($vmSubnet)
        $config = Invoke-CuiExpression $form.view.outputs.parameters.functionAppNetworkingConfig $fixture
        $config.functionApp.publicNetworkAccess | Should -Be $Expected
        $config.functionApp.privateEndpoint | Should -BeFalse
        $config.storage.privateEndpoint | Should -BeTrue
        $endpoints = Invoke-CuiExpression $form.view.outputs.parameters.privateEndpointSubnetResourceIds $fixture
        $endpoints.storage | Should -Be $endpointSubnet
        $endpoints.functionApp | Should -Be ''
    }

    It 'clears stale private selections when SQM integration is off' {
        $fixture = New-ImageValidationFixture Private
        $fixture.networking.enableVnetIntegration = $false
        $config = Invoke-CuiExpression $form.view.outputs.parameters.functionAppNetworkingConfig $fixture
        $config.storage.publicNetworkAccess | Should -Be Enabled
        $config.storage.privateEndpoint | Should -BeFalse
        $config.functionApp.privateEndpoint | Should -BeFalse
        $endpoints = Invoke-CuiExpression $form.view.outputs.parameters.privateEndpointSubnetResourceIds $fixture
        foreach ($value in $endpoints.Values) { $value | Should -Be '' }
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        foreach ($value in $dns.Values) { $value | Should -Be '' }
        Invoke-CuiExpression $form.view.outputs.parameters.functionAppDelegatedSubnetResourceId $fixture | Should -Be ''
    }

    It 'ignores adopted vault settings and hides only the extra DNS selector for <Mode>' -ForEach @(
        @{Mode='Private'}; @{Mode='Restricted'}; @{Mode='Public'}
    ) {
        $fixture = New-ImageValidationFixture $Mode
        $fixture.functionApp.encryption.vaultMode = 'Existing'
        $config = Invoke-CuiExpression $form.view.outputs.parameters.keyVaultNetworkingConfig $fixture
        $config.Count | Should -Be 0
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        $dns.vault | Should -Be ''
        Invoke-CuiExpression ($storage.elements | Where-Object name -eq vaultPrivateDnsZone).visible $fixture | Should -BeFalse
        Invoke-CuiExpression $form.view.outputs.parameters.keyVaultName $fixture | Should -Be ''
        Invoke-CuiExpression $form.view.outputs.parameters.encryptionKeyVaultResourceId $fixture | Should -Be $fixture.functionApp.encryption.existingVault.id
        Invoke-CuiExpression $form.view.outputs.parameters.keyVaultResourceId $fixture | Should -Be '/credentials/vault'
    }

    It 'clears external DNS bindings independently for Storage/vault and Function inbound' {
        $fixture = New-ImageValidationFixture Private
        $fixture.networking.storageServiceEndpointAccess.enablePrivateDNSIntegration = $false
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        $dns.blob | Should -Be ''
        $dns.vault | Should -Be ''
        $dns.websites | Should -Be '/dns/websites'
        $fixture.networking.inboundAccess.enablePrivateDNSIntegration = $false
        $dns = Invoke-CuiExpression $form.view.outputs.parameters.privateDnsZoneResourceIds $fixture
        $dns.websites | Should -Be ''
    }

    It 'gates inventories before subscriptions, VNets and DNS initialize' {
        $apis = @($network.elements | Where-Object type -eq Microsoft.Solutions.ArmApiControl)
        $apis += @($network.elements | ForEach-Object {$_.elements} | Where-Object type -eq Microsoft.Solutions.ArmApiControl)
        foreach ($api in $apis) {
            Invoke-CuiExpression $api.condition @{} | Should -BeFalse
            Invoke-CuiExpression $api.request.path @{} | Should -Not -BeNullOrEmpty
        }
    }

    It 'excludes reserved subnets from SQM endpoint and service-endpoint inventories' {
        $fixture = New-ImageValidationFixture Restricted
        $vnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet'
        $subnets = @('normal','AzureBastionSubnet','azurefirewallsubnet','AzureFirewallManagementSubnet','GatewaySubnet','RouteServerSubnet') | ForEach-Object {
            @{name=$_;id="$vnet/subnets/$_";properties=@{delegations=@();serviceEndpoints=@(@{service='Microsoft.Storage'},@{service='Microsoft.Web'})}}
        }
        $fixture.networking.subnetsApi = @{value=$subnets}
        $fixture.networking.serviceEndpointVirtualNetworksApi = @{transformed=@{
            loaded=$true;vnets=@(@{id=$vnet;location='eastus'});vnetRegions="$vnet=eastus";subnets=$subnets
        }}
        foreach ($section in @($inbound,$storage)) {
            $selector = $section.elements | Where-Object name -eq privateEndpointSubnet
            $options = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
            @($options).Count | Should -Be 1
            $options[0].value.id | Should -Be "$vnet/subnets/normal"
        }
        $selector = $storage.elements | Where-Object name -eq storageServiceEndpointSubnets
        $options = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
        @($options).Count | Should -Be 1
        $options[0].value | Should -Be "$vnet/subnets/normal"
        foreach ($subnet in $subnets) { $subnet.properties.delegations=@(@{properties=@{serviceName='microsoft.web/SERVERFARMS'}}) }
        $selector = ($network.elements | Where-Object name -eq outboundAccess).elements | Where-Object name -eq functionAppOutboundSubnet
        $options = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
        @($options).Count | Should -Be 1
        $options[0].value | Should -Be "$vnet/subnets/normal"
    }

    It 'clears hidden optional naming values without changing explicit VM/group names' -ForEach @(
        @{Toggle=$false}; @{Toggle=$null}
    ) {
        $fixture = New-ImageValidationFixture
        $fixture.namingAndTags.infrastructureNaming.enableCustomNames = $Toggle
        $fixture.namingAndTags.infrastructureNaming.enableCustomAbbreviations = $Toggle
        foreach ($name in @('applicationInsightsName','appServicePlanName','functionAppName','keyVaultName','storageAccountName','userAssignedIdentityName','diskName','networkInterfaceName','templateSpecName')) {
            Invoke-CuiExpression $form.view.outputs.parameters.$name $fixture | Should -Be ''
        }
        Invoke-CuiExpression $form.view.outputs.parameters.virtualMachineName $fixture | Should -Be vm-imgv
        Invoke-CuiExpression $form.view.outputs.parameters.resourceGroupName $fixture | Should -Be rg-imgv
    }

    It 'emits custom resource-type abbreviations only when explicitly enabled' -ForEach @(
        @{Toggle=$true}; @{Toggle=$false}; @{Toggle=$null}
    ) {
        $fixture = New-ImageValidationFixture
        $fixture.namingAndTags.infrastructureNaming.enableCustomAbbreviations = $Toggle
        $codes = @{
            functionApps='fnx';appServicePlans='plx';applicationInsights='inx';templateSpecs='tsx'
            userAssignedIdentities='idx';privateEndpoints='pex';networkInterfaces='nix';keyVaults='kvx'
        }
        foreach ($name in $codes.Keys) { $fixture.namingAndTags.infrastructureNaming[$name] = $codes[$name] }
        $result = Invoke-CuiExpression $form.view.outputs.parameters.namingResourceTypeCodes $fixture
        if ($Toggle -eq $true) {
            $result.Count | Should -Be $codes.Count
            foreach ($name in $codes.Keys) { $result[$name] | Should -Be $codes[$name] }
        } else {
            $result.Count | Should -Be 0
        }
    }

    It 'validates explicit <Control> name availability or the exact same existing resource' -ForEach @(
        @{Control='functionApp';Parameter='functionAppName';ResourceType='Microsoft.Web/sites'}
        @{Control='storage';Parameter='storageAccountName';ResourceType='Microsoft.Storage/storageAccounts'}
        @{Control='keyVault';Parameter='keyVaultName';ResourceType='Microsoft.KeyVault/vaults'}
    ) {
        $fixture = New-ImageValidationFixture
        $naming = $namingStep.elements | Where-Object name -eq infrastructureNaming
        $controlDefinition = $naming.elements | Where-Object name -eq "${Parameter}Override"
        $validation = $controlDefinition.constraints.validations[-1].isValid
        $api = "${Control}CheckNameAvailabilityApi"
        $lookup = "${Control}ExistingResourceApi"
        Invoke-CuiExpression $validation $fixture | Should -BeFalse
        $fixture.namingAndTags[$api] = @{nameAvailable=$true}
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
        $fixture.namingAndTags[$api] = @{nameAvailable=$false}
        $name = $fixture.namingAndTags.infrastructureNaming["${Parameter}Override"]
        $fixture.namingAndTags[$lookup] = @{id="/subscriptions/test-subscription/resourceGroups/rg-imgv/providers/$ResourceType/$name".ToUpperInvariant()}
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
        $fixture.namingAndTags[$lookup] = @{id="/subscriptions/other/resourceGroups/rg-imgv/providers/$ResourceType/$name"}
        Invoke-CuiExpression $validation $fixture | Should -BeFalse
    }

    It 'wires independent endpoints and new-vault placement without changing VM subnet ownership' {
        $call = $template.resources.functionApp.properties.parameters
        $call.storagePrivateEndpointSubnetResourceId | Should -Match "variables\('storagePrivateEndpointSubnetResourceId'\)"
        $call.functionAppPrivateEndpointSubnetResourceId | Should -Match "variables\('functionAppPrivateEndpointSubnetResourceId'\)"
        $template.resources.keyVaultPrivateEndpoint.properties.parameters.subnetResourceId.value | Should -Be "[variables('storagePrivateEndpointSubnetResourceId')]"
        $template.resources.virtualNetworkRoleAssignment.properties.parameters.virtualNetworkName.value | Should -Be "[split(parameters('virtualMachineSubnetResourceId'), '/')[8]]"
        $template.resources.functionApp.dependsOn | Should -Contain keys
    }
}
