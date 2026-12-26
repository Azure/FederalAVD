BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'SessionHostReplacer.TestHelpers.ps1')
    $directory = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer'
    $source = Get-Content (Join-Path $directory 'main.bicep') -Raw
    $template = Get-Content (Join-Path $directory 'main.json') -Raw | ConvertFrom-Json -Depth 100
    $form = Get-Content (Join-Path $directory 'uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
    $step = $form.view.properties.steps | Where-Object name -eq networking
    $sections = @{}
    foreach ($element in $step.elements) { $sections[$element.name] = $element }
    $virtualNetwork = $sections.virtualNetworkSelection.elements | Where-Object name -eq virtualNetwork
    $outputs = $form.view.outputs.parameters
    $networkingModule = [IO.Path]::GetRelativePath($TestDrive,
        (Join-Path $repoRoot 'deployments\shared\modules\orchestration\networking\scenarios.bicep')).Replace('\', '/')
    $base = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/shared/subnets'
    function Invoke-ReplacerNetworkVector {
        param(
            [string]$Policy = '{}',
            [string]$StoragePlacement = "$base/storage",
            [string]$AppPlacement = "$base/app",
            [string]$Outbound = "$base/outbound"
        )
        $declarations = @"
targetScope = 'local'
import { functionAppPaasNetworkingType, resolveFunctionAppNetworking, requirePrivateEndpointSubnet } from '$networkingModule'
param infrastructureNetworkingConfig functionAppPaasNetworkingType = $Policy
param privateEndpointSubnetResourceIds object = { storage: '$StoragePlacement', functionApp: '$AppPlacement' }
param functionAppDelegatedSubnetResourceId string = '$Outbound'
"@
        foreach ($name in @('resolvedNetworking', 'storagePrivateEndpoint', 'functionAppPrivateEndpoint',
            'storagePublicNetworkAccess', 'storageServiceEndpointSubnetResourceIds',
            'functionAppPublicNetworkAccess', 'functionAppServiceEndpointSubnetResourceIds',
            'storagePrivateEndpointSubnetResourceId', 'functionAppPrivateEndpointSubnetResourceId',
            'functionAppOutboundSubnetResourceId')) {
            $match = [regex]::Match($source, "(?ms)^var $name = .*?(?=^var |\z)")
            if (-not $match.Success) { throw "Cannot extract SHR guard $name" }
            $declarations += "`n$($match.Value.Trim())`n"
        }
        $declarations += @"
output encodedResults string = base64(string({ results: {
  networking: resolvedNetworking
  storageAccess: storagePublicNetworkAccess
  storageSources: storageServiceEndpointSubnetResourceIds
  appSources: functionAppServiceEndpointSubnetResourceIds
  storagePlacement: storagePrivateEndpointSubnetResourceId
  appPlacement: functionAppPrivateEndpointSubnetResourceId
  outbound: functionAppOutboundSubnetResourceId
} }))
"@
        $path = Join-Path $TestDrive 'shr-network.bicep'
        [IO.File]::WriteAllText($path, $declarations)
        (Invoke-TestNamingVectors -TemplateFile $path).results.value
    }
    function Get-ReplacerSchema($Schema) {
        if ($Schema.'$ref') { return $template.definitions.($Schema.'$ref'.Replace('#/definitions/', '')) }
        $Schema
    }
}

Describe 'Session Host Replacer Portal networking walkthrough' {
    BeforeEach {
        $fixture = @{ basics = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } } }
        Set-ShrFormNetworking $fixture
        Set-CuiValue $fixture "steps('networking').outboundAccess.functionAppOutboundSubnet" "$base/outbound"
        Set-CuiValue $fixture "steps('networking').inboundAccess.privateEndpointSubnet.id" "$base/app"
        Set-CuiValue $fixture "steps('networking').inboundAccess.enablePrivateDNSIntegration" $true
        Set-CuiValue $fixture "steps('networking').inboundAccess.websitesPrivateDnsZone" '/dns/websites'
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.privateEndpointSubnet.id" "$base/storage"
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.enablePrivateDNSIntegration" $true
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.blobPrivateDnsZone" '/dns/blob'
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.tablePrivateDnsZone" '/dns/table'
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.storageServiceEndpointSubnets" @("$base/outbound", '')
        Set-CuiValue $fixture "steps('networking').inboundAccess.functionAppServiceEndpointSubnets" @("$base/operators", '')
    }

    It 'walks public access, inbound access, outbound integration and connected Storage without a global preset' {
        $order = @($step.elements.name)
        $order | Should -Not -Contain 'paasConnectivity'
        $order | Should -Not -Contain 'privateEndpointSubnets'
        foreach ($pair in @(
            @('enablePublicAccess', 'enableVnetIntegration'), @('enableVnetIntegration', 'virtualNetworkSelection'),
            @('virtualNetworkSelection', 'inboundAccess'), @('inboundAccess', 'outboundAccess'),
            @('outboundAccess', 'storageServiceEndpointAccess')
        )) {
            [array]::IndexOf($order, $pair[0]) | Should -BeLessThan ([array]::IndexOf($order, $pair[1]))
        }
        $sections.inboundAccess.label | Should -Be 'Function App and SCM Inbound Access'
        $sections.outboundAccess.label | Should -Be 'Outbound Access'
        $sections.storageServiceEndpointAccess.label | Should -Be 'Runtime Storage Access'
        $step.elements.name | Should -Not -Contain 'functionAppPermittedIPs'
        $order | Should -Not -Contain 'functionAppAccess'
        $sections.inboundAccess.elements.name | Should -Not -Contain 'virtualNetwork'
        $sections.outboundAccess.elements.name | Should -Not -Contain 'enableVnetIntegration'
        $sections.outboundAccess.elements.name | Should -Not -Contain 'virtualNetwork'
        $sections.outboundAccess.elements[0].name | Should -Be 'functionAppOutboundSubnet'
        $sections.outboundAccess.elements.name | Should -Not -Contain 'virtualNetworkInfo'
        $sections.storageServiceEndpointAccess.elements.name | Should -Not -Contain 'requirements'
        $outboundVnet = $virtualNetwork
        $outboundVnet.toolTip | Should -Match 'all app and runtime Storage private endpoint subnets'
        $sections.storageServiceEndpointAccess.elements.name | Should -Not -Contain 'enablePrivateEndpoint'
        $sections.storageServiceEndpointAccess.elements.name | Should -Not -Contain 'publicNetworkAccess'
        $scenario = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq scenario
        $scenario.type | Should -Be 'Microsoft.Common.DropDown'
        Invoke-CuiExpression $scenario.defaultValue @{} | Should -Be 'Private - private endpoints'
        ((Invoke-CuiExpression $scenario.constraints.allowedValues @{}).value -join ',') | Should -Be 'Public,Restricted,Private'
        ($form | ConvertTo-Json -Depth 100) | Should -Not -Match '\.paasConnectivity\.scenario'
    }

    It 'shows inbound DNS subscription and zone controls only for an active private endpoint with Azure DNS integration' {
        $subscription = $sections.inboundAccess.elements | Where-Object name -eq privateDnsSubscription
        $zone = $sections.inboundAccess.elements | Where-Object name -eq websitesPrivateDnsZone
        $api = $sections.inboundAccess.elements | Where-Object name -eq privateDnsZonesApi
        $subscription.type | Should -Be 'Microsoft.Common.DropDown'
        Set-CuiValue $fixture "steps('networking').inboundAccess.privateDnsSubscription.subscriptionId" 'central-dns'
        foreach ($integration in @($true, $false)) {
            foreach ($public in @($true, $false)) {
                foreach ($endpoint in @($true, $false)) {
                    foreach ($dns in @($true, $false)) {
                        Set-CuiValue $fixture "steps('networking').enableVnetIntegration" $integration
                        Set-CuiValue $fixture "steps('networking').enablePublicAccess" $public
                        Set-CuiValue $fixture "steps('networking').inboundAccess.enablePrivateEndpoint" $endpoint
                        Set-CuiValue $fixture "steps('networking').inboundAccess.enablePrivateDNSIntegration" $dns
                        $expected = $integration -and -not $public -and $endpoint -and $dns
                        foreach ($control in @($subscription, $zone)) {
                            Invoke-CuiExpression $control.visible $fixture | Should -Be $expected
                            Invoke-CuiExpression $control.constraints.required $fixture | Should -Be $expected
                        }
                        Invoke-CuiExpression $api.condition $fixture | Should -Be $expected
                        $exportedDns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture
                        $exportedDns.websites | Should -Be $(if ($expected) { '/dns/websites' } else { '' })
                    }
                }
            }
        }
    }

    It 'defaults the inbound DNS dropdown to its deployment label and preserves cross-subscription discovery' {
        $subscription = $sections.inboundAccess.elements | Where-Object name -eq privateDnsSubscription
        $api = $sections.inboundAccess.elements | Where-Object name -eq privateDnsZonesApi
        Set-CuiValue $fixture "steps('basics').subscription.displayName" 'Deployment'
        Set-CuiValue $fixture "steps('basics').subscription.subscriptionId" 'test'
        Set-CuiValue $fixture "steps('basics').subscriptionsApi.value" @(
            @{ displayName = 'Deployment'; subscriptionId = 'test'; id = '/subscriptions/test' }
            @{ displayName = 'Central DNS'; subscriptionId = 'central-dns'; id = '/subscriptions/central-dns' }
        )
        Invoke-CuiExpression $subscription.defaultValue $fixture | Should -Be 'Deployment (test)'
        $choices = Invoke-CuiExpression $subscription.constraints.allowedValues $fixture -PortalLambdaScope
        $choices.label | Should -Be @('Deployment (test)', 'Central DNS (central-dns)')
        $choices.value.subscriptionId | Should -Be @('test', 'central-dns')
        Set-CuiValue $fixture "steps('networking').inboundAccess.privateDnsSubscription" $choices[1].value
        Invoke-CuiExpression $api.condition $fixture | Should -BeTrue
        Invoke-CuiExpression $api.request.path $fixture | Should -Be '/subscriptions/central-dns/providers/Microsoft.Network/privateDnsZones?api-version=2018-09-01'
        $fixture.basics.subscription.id | Should -Be '/subscriptions/test'
    }

    It 'keeps operator guidance in tooltips and relies on required selection validation' {
        $step.elements.name | Should -Not -Contain 'functionAppServiceEndpointAccess'
        $access = $sections.inboundAccess
        $access.elements.name | Should -Not -Contain 'advancedNetworkingInfo'
        $access.elements.name | Should -Not -Contain 'operatorAccessInfo'
        $scope = $access.elements | Where-Object name -eq restrictPublicAccess
        $scope.toolTip | Should -Match 'Advanced IP/CIDR rules require a parameter file'
        $selector = $access.elements | Where-Object name -eq functionAppServiceEndpointSubnets
        $selector.toolTip | Should -Match 'does not enable service endpoints'
        $selector.toolTip | Should -Match 'AzureCloud allowance remains'
        $selector.toolTip | Should -Match 'Authentication is required'
        $selector.toolTip | Should -Match 'Microsoft.Network read permissions'
        $sections.enablePublicAccess.label | Should -Be 'Function App public access'
        $sections.enablePublicAccess.toolTip | Should -Match 'does not need public HTTP access for routine cycles'
        $sections.enableVnetIntegration.label | Should -Be 'Outbound VNet integration'
        $sections.enableVnetIntegration.toolTip | Should -Match 'Routes all Function App outbound traffic'
        $sections.enableVnetIntegration.toolTip | Should -Match 'Private or Restricted runtime Storage'
        $sections.storageServiceEndpointAccess.elements | Where-Object name -eq scenario | Select-Object -ExpandProperty toolTip | Should -Match 'AzureServices trusted-services bypass remains'
        $scope.type | Should -Be 'Microsoft.Common.DropDown'
        $scope.defaultValue | Should -Be 'Selected operator subnets'
        foreach ($choice in $scope.constraints.allowedValues) { $choice.description | Should -Not -BeNullOrEmpty }
        foreach ($public in @($true, $false)) {
            foreach ($restricted in @($true, $false)) {
                Set-ShrFormNetworking $fixture -AppPublic $public -RestrictedApp $restricted
                Invoke-CuiExpression $selector.visible $fixture | Should -Be ($public -and $restricted)
                Invoke-CuiExpression $selector.constraints.required $fixture | Should -Be ($public -and $restricted)
            }
        }
        foreach ($name in @('operatorSubnetInstructions', 'privateEndpointPublicAccessInfo', 'inventoryStatus', 'noEligibleSubnetsInfo', 'emptyAllowlistWarning')) {
            $access.elements.name | Should -Not -Contain $name
        }
        foreach ($name in @('publicAccessWarning', 'inventoryPageWarning')) {
            $message = $access.elements | Where-Object name -eq $name
            $message.type | Should -Be 'Microsoft.Common.InfoBox'
            Invoke-CuiExpression $message.visible @{} | Should -BeFalse
        }
    }

    It 'defaults restricted Storage to the previously selected eligible outbound subnet' {
        $selector = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq storageServiceEndpointSubnets
        $warning = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq outboundSubnetWarning
        $vnetId = $base -replace '/subnets$', ''
        $remoteVnetId = $vnetId -replace '/shared$', '/remote'
        $operatorVnetId = $vnetId -replace '/shared$', '/operators'
        Set-ShrFormNetworking $fixture -StorageMode EnabledWithRestrictions
        (Invoke-CuiExpression $selector.defaultValue @{}).Count | Should -Be 0
        (Invoke-CuiExpression $selector.defaultValue $fixture).Count | Should -Be 0
        Set-CuiValue $fixture "steps('networking').virtualNetworkSelection.virtualNetwork.id" $vnetId
        $status = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq inventoryStatus
        Invoke-CuiExpression $status.visible $fixture | Should -BeTrue
        Set-CuiValue $fixture "steps('networking').serviceEndpointVirtualNetworksApi.transformed.loaded" $true
        Set-CuiValue $fixture "steps('networking').serviceEndpointVirtualNetworksApi.transformed.vnets" @(
            @{ id = $vnetId; location = 'eastus' }
            @{ id = $operatorVnetId; location = 'eastus' }
            @{ id = $remoteVnetId; location = 'westus' }
        )
        Set-CuiValue $fixture "steps('networking').serviceEndpointVirtualNetworksApi.transformed.subnets" @(
            foreach ($name in @('outbound', 'outbound-two', 'operators')) {
                @{ name = $name; id = "$base/$name"; properties = @{
                    serviceEndpoints = @(@{ service = 'Microsoft.Storage' })
                } }
            }
            @{ name = 'no-endpoint'; id = "$base/no-endpoint"; properties = @{ serviceEndpoints = @() } }
            @{ name = 'global'; id = "$base/global"; properties = @{
                serviceEndpoints = @(@{ service = 'Microsoft.Storage.Global' })
            } }
            @{ name = 'outside'; id = "$remoteVnetId/subnets/outside"; properties = @{
                serviceEndpoints = @(@{ service = 'Microsoft.Storage.Global' })
            } }
            @{ name = 'wrong-region'; id = "$remoteVnetId/subnets/wrong-region"; properties = @{
                serviceEndpoints = @(@{ service = 'Microsoft.Storage' })
            } }
            @{ name = 'outbound'; id = "$operatorVnetId/subnets/outbound"; properties = @{
                serviceEndpoints = @(@{ service = 'Microsoft.Storage' })
            } }
        )
        Set-CuiValue $fixture "steps('basics').location.name" 'eastus'
        Invoke-CuiExpression $status.visible $fixture | Should -BeFalse
        $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
        $choices.value | Should -Contain "$operatorVnetId/subnets/outbound"
        $choices.value | Should -Contain "$remoteVnetId/subnets/outside"
        $choices.value | Should -Not -Contain "$remoteVnetId/subnets/wrong-region"
        $choices.value | Should -Not -Contain "$base/no-endpoint"
        ($choices | Where-Object value -eq "$operatorVnetId/subnets/outbound").label | Should -Be 'operators | outbound'
        foreach ($case in @(
            @{ Id = "$base/outbound"; Label = 'shared | outbound' }
            @{ Id = "$base/outbound-two"; Label = 'shared | outbound-two' }
            @{ Id = "$base/outbound".ToUpperInvariant(); Label = 'shared | outbound' }
            @{ Id = "$base/global"; Label = 'shared | global' }
        )) {
            Set-CuiValue $fixture "steps('networking').outboundAccess.functionAppOutboundSubnet" $case.Id
            $defaults = Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope
            $defaults.Count | Should -Be 1
            $defaults[0] | Should -Be $case.Label
            $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
            $matching = @($choices | Where-Object { $_.label -eq $defaults[0] })
            $matching.Count | Should -Be 1
            ,$matching[0].value | Should -BeOfType [string]
            $matching[0].value.ToLowerInvariant() | Should -Be $case.Id.ToLowerInvariant()
        }
        foreach ($id in @("$base/no-endpoint", "$remoteVnetId/subnets/wrong-region", "$base/missing", '')) {
            Set-CuiValue $fixture "steps('networking').outboundAccess.functionAppOutboundSubnet" $id
            (Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope).Count | Should -Be 0
            if ($id) { Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue }
        }
        Set-CuiValue $fixture "steps('networking').outboundAccess.functionAppOutboundSubnet" "$base/outbound"
        foreach ($mode in @('Disabled', 'Enabled')) {
            Set-ShrFormNetworking $fixture -StorageMode $mode
            (Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope).Count | Should -Be 0
        }
        Set-ShrFormNetworking $fixture -StorageMode EnabledWithRestrictions -Integration $false
        (Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope).Count | Should -Be 0
        Set-ShrFormNetworking $fixture -StorageMode EnabledWithRestrictions
        $selectedSubnets = @("$base/outbound", "$operatorVnetId/subnets/outbound", "$remoteVnetId/subnets/outside")
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.storageServiceEndpointSubnets" $selectedSubnets
        Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be @('shared | outbound')
        $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture -PortalLambdaScope
        $network.storage.serviceEndpointSubnetResourceIds | Should -Be $selectedSubnets
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('networking').outboundAccess.functionAppOutboundSubnet" "$base/outbound-two"
        Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be @('shared | outbound-two')
        $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture -PortalLambdaScope
        $network.storage.serviceEndpointSubnetResourceIds | Should -Be $selectedSubnets
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
        Set-CuiValue $fixture "steps('networking').virtualNetworkSelection.virtualNetwork.id" "$vnetId-other"
        (Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope).Count | Should -Be 0
        (Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope).value | Should -Contain "$operatorVnetId/subnets/outbound"
    }

    It 'keeps secure typed defaults before any controls initialize' {
        $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig @{} -PortalLambdaScope
        @($network.Keys | Sort-Object) | Should -Be @('functionApp', 'storage')
        foreach ($family in @('storage', 'functionApp')) {
            $network[$family].publicNetworkAccess | Should -Be 'Disabled'
            $network[$family].privateEndpoint | Should -BeTrue
            ,$network[$family].permittedIPs | Should -BeOfType [array]
            ,$network[$family].serviceEndpointSubnetResourceIds | Should -BeOfType [array]
        }
        foreach ($value in (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds @{}).Values) {
            $value | Should -BeExactly ''
        }
        foreach ($value in (Invoke-CuiExpression $outputs.privateDnsZoneResourceIds @{}).Values) {
            $value | Should -BeExactly ''
        }
        Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId @{} | Should -BeExactly ''
        Invoke-CuiExpression $sections.subnetsApi.condition @{} | Should -BeFalse
        Invoke-CuiExpression $sections.subnetsApi.request.path @{} | Should -Not -BeNullOrEmpty
    }

    It 'exports independent app and Storage policies through toggles and preset changes' {
        foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
            foreach ($legacyStoragePe in @($false, $true)) {
                foreach ($appPe in @($false, $true)) {
                    foreach ($appPublic in @($false, $true)) {
                        foreach ($restricted in @($false, $true)) {
                            Set-ShrFormNetworking $fixture -StorageMode $mode `
                                -AppPrivateEndpoint $appPe -AppPublic $appPublic -RestrictedApp $restricted
                            Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.enablePrivateEndpoint" $legacyStoragePe
                            Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.publicNetworkAccess" 'Enabled'
                            $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture -PortalLambdaScope
                            $network.storage.publicNetworkAccess | Should -Be $mode
                            $network.storage.privateEndpoint | Should -Be ($mode -eq 'Disabled')
                            $network.functionApp.privateEndpoint | Should -Be ($appPe -and -not $appPublic)
                            $network.functionApp.publicNetworkAccess | Should -Be $(if (-not $appPublic) {
                                'Disabled'
                            } elseif ($restricted) { 'EnabledWithRestrictions' } else { 'Enabled' })
                            $network.storage.serviceEndpointSubnetResourceIds.Count | Should -Be ([int]($mode -eq 'EnabledWithRestrictions'))
                            $network.functionApp.serviceEndpointSubnetResourceIds.Count | Should -Be ([int]($appPublic -and $restricted))
                            $placement = Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture
                            $placement.storage | Should -Be $(if ($mode -eq 'Disabled') { "$base/storage" } else { '' })
                            $placement.functionApp | Should -Be $(if ($appPe -and -not $appPublic) { "$base/app" } else { '' })
                        }
                    }
                }
            }
        }
    }

    It 'matches the Portal creation rule for both public access scopes and clears stale app endpoint choices' {
        $toggle = $sections.inboundAccess.elements | Where-Object name -eq enablePrivateEndpoint
        $toggle.type | Should -Be 'Microsoft.Common.CheckBox'
        $subnet = $sections.inboundAccess.elements | Where-Object name -eq privateEndpointSubnet
        foreach ($restricted in @($true, $false)) {
            Set-ShrFormNetworking $fixture -AppPublic $true -RestrictedApp $restricted
            Invoke-CuiExpression $sections.inboundAccess.visible $fixture | Should -BeTrue
            Invoke-CuiExpression $toggle.visible $fixture | Should -BeFalse
            $toggle.constraints.required | Should -Not -Be $true
            Invoke-CuiExpression $subnet.visible $fixture | Should -BeFalse
            Invoke-CuiExpression $subnet.constraints.required $fixture | Should -BeFalse
            (Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture).websites | Should -Be ''
            (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).functionApp | Should -Be ''
            (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).storage | Should -Be "$base/storage"
            Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId $fixture | Should -Be "$base/outbound"
        }
        Set-CuiValue $fixture "steps('networking').enablePublicAccess" $false
        Invoke-CuiExpression $sections.inboundAccess.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $toggle.visible $fixture | Should -BeTrue
        $toggle.defaultValue | Should -BeTrue
        Invoke-CuiExpression $subnet.visible $fixture | Should -BeTrue
    }

    It 'defaults the Storage DNS dropdown from the shared subscription inventory without changing the selected scope' {
        $basics = $form.view.properties.steps | Where-Object name -eq basics
        $subscriptionsApi = $basics.elements | Where-Object name -eq subscriptionsApi
        $subscriptionsApi.request.method | Should -Be 'GET'
        $subscriptionsApi.request.path | Should -Be '/subscriptions?api-version=2022-12-01'
        $selector = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq privateDnsSubscription
        $zonesApi = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq privateDnsZonesApi
        $warning = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq subscriptionInventoryPageWarning
        $selector.type | Should -Be 'Microsoft.Common.DropDown'
        $selector.label | Should -Be 'Storage private DNS subscription'
        $selector.filter | Should -BeTrue
        Invoke-CuiExpression $selector.defaultValue @{} | Should -Be ''
        $subscriptions = @(
            @{ displayName = 'Shared "name"\DNS'; id = '/subscriptions/first'; subscriptionId = 'first' }
            @{ displayName = 'Shared "name"\DNS'; id = '/subscriptions/second'; subscriptionId = 'second' }
        )
        Set-CuiValue $fixture "steps('basics').subscriptionsApi.value" $subscriptions
        Set-CuiValue $fixture "steps('basics').subscription" $subscriptions[0]
        $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
        $choices.Count | Should -Be 2
        $choices[0].label | Should -Not -Be $choices[1].label
        $choices[0].value.subscriptionId | Should -Be 'first'
        $choices[1].value.subscriptionId | Should -Be 'second'
        Invoke-CuiExpression $selector.defaultValue $fixture | Should -Be $choices[0].label
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.privateDnsSubscription" $choices[1].value
        Invoke-CuiExpression $zonesApi.condition $fixture | Should -BeTrue
        Invoke-CuiExpression $zonesApi.request.path $fixture |
            Should -Be '/subscriptions/second/providers/Microsoft.Network/privateDnsZones?api-version=2018-09-01'
        Set-CuiValue $fixture "steps('basics').subscription" $subscriptions[1]
        Invoke-CuiExpression $selector.defaultValue $fixture | Should -Be $choices[1].label
        Set-CuiValue $fixture "steps('basics').subscription" $subscriptions[0]
        Invoke-CuiExpression $zonesApi.request.path $fixture |
            Should -Be '/subscriptions/second/providers/Microsoft.Network/privateDnsZones?api-version=2018-09-01'
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('basics').subscriptionsApi.nextLink" '/subscriptions?nextPage=2'
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
        foreach ($mode in @('Enabled', 'EnabledWithRestrictions')) {
            Set-ShrFormNetworking $fixture -StorageMode $mode
            Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        }
        Set-ShrFormNetworking $fixture
        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.enablePrivateDNSIntegration" $false
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('basics').subscriptionsApi.value" @()
        (Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope).Count | Should -Be 0
    }

    It 'shows each DNS subscription and zone selector only for its active private endpoint with DNS integration enabled' {
        foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
            foreach ($integration in @($true, $false)) {
                foreach ($public in @($true, $false)) {
                    foreach ($appEndpoint in @($true, $false)) {
                        Set-ShrFormNetworking $fixture -StorageMode $mode -Integration $integration -AppPublic $public -AppPrivateEndpoint $appEndpoint
                        foreach ($family in @(
                            @{ Section = 'inboundAccess'; Active = ($integration -and -not $public -and $appEndpoint); Zones = @('websites') }
                            @{ Section = 'storageServiceEndpointAccess'; Active = ($integration -and $mode -eq 'Disabled'); Zones = @('blob', 'table') }
                        )) {
                            $section = $sections[$family.Section]
                            $subscription = $section.elements | Where-Object name -eq privateDnsSubscription
                            $api = $section.elements | Where-Object name -eq privateDnsZonesApi
                            foreach ($enabled in @($true, $false)) {
                                $prefix = "steps('networking').$($family.Section)"
                                Set-CuiValue $fixture "$prefix.enablePrivateDNSIntegration" $enabled
                                $expected = $family.Active -and $enabled
                                Invoke-CuiExpression $subscription.visible $fixture | Should -Be $expected
                                if ($subscription.type -eq 'Microsoft.Common.DropDown') {
                                    Invoke-CuiExpression $subscription.constraints.required $fixture | Should -Be $expected
                                }
                                Set-CuiValue $fixture "$prefix.privateDnsSubscription.subscriptionId" ''
                                Invoke-CuiExpression $api.condition $fixture | Should -BeFalse
                                Set-CuiValue $fixture "$prefix.privateDnsSubscription.subscriptionId" 'dns-subscription'
                                Invoke-CuiExpression $api.condition $fixture | Should -Be $expected
                                $bindings = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture
                                foreach ($zone in $family.Zones) {
                                    $control = $section.elements | Where-Object name -eq "${zone}PrivateDnsZone"
                                    Invoke-CuiExpression $control.visible $fixture | Should -Be $expected
                                    $bindings[$zone] | Should -Be $(if ($expected) { "/dns/$zone" } else { '' })
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    It 'lets outbound integration drive Storage choices and clears stale private or restricted selections when Off' {
        $integration = $sections.enableVnetIntegration
        $integration.type | Should -Be 'Microsoft.Common.CheckBox'
        $integration.defaultValue | Should -BeTrue
        $scenario = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq scenario
        $vnet = $virtualNetwork
        $outbound = $sections.outboundAccess.elements | Where-Object name -eq functionAppOutboundSubnet
        foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
            foreach ($enabled in @($true, $false)) {
                Set-ShrFormNetworking $fixture -StorageMode $mode -Integration $enabled
                $options = @(Invoke-CuiExpression $scenario.constraints.allowedValues $fixture)
                ($options.value -join ',') | Should -Be $(if ($enabled) { 'Public,Restricted,Private' } else { 'Public' })
                Invoke-CuiExpression $scenario.defaultValue $fixture |
                    Should -Be $(if ($enabled) { 'Private - private endpoints' } else { 'Public - all networks' })
                Invoke-CuiExpression $vnet.visible $fixture | Should -Be $enabled
                Invoke-CuiExpression $sections.virtualNetworkSelection.visible $fixture | Should -Be $enabled
                Invoke-CuiExpression $sections.outboundAccess.visible $fixture | Should -Be $enabled
                foreach ($choice in $options) { $choice.description | Should -Not -BeNullOrEmpty }
                Invoke-CuiExpression $vnet.constraints.required $fixture | Should -Be $enabled
                Invoke-CuiExpression $outbound.visible $fixture | Should -Be $enabled
                Invoke-CuiExpression $outbound.constraints.required $fixture | Should -Be $enabled
                $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture
                $network.storage.publicNetworkAccess | Should -Be $(if ($enabled) { $mode } else { 'Enabled' })
                $network.storage.privateEndpoint | Should -Be ($enabled -and $mode -eq 'Disabled')
                $network.storage.serviceEndpointSubnetResourceIds.Count | Should -Be ([int]($enabled -and $mode -eq 'EnabledWithRestrictions'))
                if (-not $enabled) {
                    (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).storage | Should -Be ''
                    $dns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture
                    $dns.blob | Should -Be ''
                    $dns.table | Should -Be ''
                    Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId $fixture | Should -Be ''
                    $privateSubnet = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq privateEndpointSubnet
                    Invoke-CuiExpression $privateSubnet.visible $fixture | Should -BeFalse
                }
            }
        }
        $encoded = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture | ConvertTo-Json -Depth 10 -Compress
        $vector = Invoke-ReplacerNetworkVector -Policy "json('$encoded')" -Outbound '' -StoragePlacement ''
        $vector.storageAccess | Should -Be 'Enabled'
        $vector.networking.functionApp.privateEndpoint | Should -BeFalse
    }

    It 'uses one selected VNet for every placement subnet and gates discovery with integration' {
        Set-ShrFormNetworking $fixture -StorageMode Disabled -AppPrivateEndpoint $false -Integration $false
        $vnet = $virtualNetwork
        $inboundSubnet = $sections.inboundAccess.elements | Where-Object name -eq privateEndpointSubnet
        $vnet.constraints.allowedValues | Should -Match 'virtualNetworksApi\.value'
        $vnet.constraints.allowedValues | Should -Match 'equals\(vnet.location, steps'
        $sections.inboundAccess.elements.name | Should -Not -Contain 'subnetsApi'
        Invoke-CuiExpression $sections.subnetsApi.request.path @{} | Should -Not -BeNullOrEmpty
        Invoke-CuiExpression $vnet.visible $fixture | Should -BeFalse
        Invoke-CuiExpression $sections.virtualNetworksApi.condition $fixture | Should -BeFalse
        Invoke-CuiExpression $sections.subnetsApi.condition $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('networking').inboundAccess.enablePrivateEndpoint" $true
        Invoke-CuiExpression $vnet.visible $fixture | Should -BeFalse
        $toggle = $sections.inboundAccess.elements | Where-Object name -eq enablePrivateEndpoint
        Invoke-CuiExpression $toggle.visible $fixture | Should -BeFalse
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).functionApp | Should -Be ''
        (Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture).websites | Should -Be ''
        Set-CuiValue $fixture "steps('networking').virtualNetworkSelection.virtualNetwork.id" '/vnets/shared'
        Invoke-CuiExpression $sections.subnetsApi.condition $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('networking').enableVnetIntegration" $true
        Invoke-CuiExpression $vnet.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $vnet.constraints.required $fixture | Should -BeTrue
        Invoke-CuiExpression $sections.virtualNetworksApi.condition $fixture | Should -BeTrue
        Invoke-CuiExpression $sections.subnetsApi.condition $fixture | Should -BeTrue
        Invoke-CuiExpression $sections.subnetsApi.request.path $fixture | Should -Be '/vnets/shared/subnets?api-version=2022-05-01'
        Set-CuiValue $fixture "steps('networking').virtualNetworkSelection.virtualNetwork.id" '/vnets/shared-two'
        Invoke-CuiExpression $sections.subnetsApi.request.path $fixture | Should -Be '/vnets/shared-two/subnets?api-version=2022-05-01'
        Set-CuiValue $fixture "steps('networking').subnetsApi.value" @(
            @{ name = 'private-endpoints'; id = '/vnets/shared-two/subnets/pe'; properties = @{ delegations = @() } }
            @{ name = 'outbound'; id = '/vnets/shared-two/subnets/outbound'; properties = @{
                delegations = @(@{ properties = @{ serviceName = 'Microsoft.Web/serverFarms' } })
            } }
        )
        $choices = @(Invoke-CuiExpression $inboundSubnet.constraints.allowedValues $fixture)
        $choices.Count | Should -Be 1
        $choices[0].value.id | Should -Be '/vnets/shared-two/subnets/pe'
        $outboundSubnet = $sections.outboundAccess.elements | Where-Object name -eq functionAppOutboundSubnet
        $choices = @(Invoke-CuiExpression $outboundSubnet.constraints.allowedValues $fixture)
        $choices.Count | Should -Be 1
        $choices[0].value | Should -Be '/vnets/shared-two/subnets/outbound'
        $storageSubnet = $sections.storageServiceEndpointAccess.elements | Where-Object name -eq privateEndpointSubnet
        $choices = @(Invoke-CuiExpression $storageSubnet.constraints.allowedValues $fixture)
        $choices.Count | Should -Be 1
        $choices[0].value.id | Should -Be '/vnets/shared-two/subnets/pe'
    }

    It 'allows headless operation and fails closed for empty restricted operator selections' {
        foreach ($selection in @(@{ Missing = $true }, @{ Value = $null }, @{ Value = @() }, @{ Value = @('') })) {
            Set-ShrFormNetworking $fixture -StorageMode EnabledWithRestrictions -AppPrivateEndpoint $false -AppPublic $true
            if ($selection.Missing) { $fixture.networking.inboundAccess.Remove('functionAppServiceEndpointSubnets') } else {
                Set-CuiValue $fixture "steps('networking').inboundAccess.functionAppServiceEndpointSubnets" $selection.Value
            }
            $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture -PortalLambdaScope
            $network.functionApp.publicNetworkAccess | Should -Be 'Disabled'
            $network.storage.publicNetworkAccess | Should -Be 'EnabledWithRestrictions'
            $selector = $sections.inboundAccess.elements | Where-Object name -eq functionAppServiceEndpointSubnets
            Invoke-CuiExpression $selector.constraints.required $fixture | Should -BeTrue
        }
        Set-CuiValue $fixture "steps('networking').enablePublicAccess" $false
        $sections.inboundAccess.elements.name | Should -Not -Contain 'headlessInfo'
        ($sections.inboundAccess.elements | Where-Object name -eq enablePrivateEndpoint).toolTip | Should -Match 'private inbound path'
        ($sections.inboundAccess.elements | Where-Object name -eq enablePrivateEndpoint).toolTip | Should -Match 'Timer-driven replacement does not require inbound HTTP access'
        $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture -PortalLambdaScope
        $serialized = ConvertTo-Json -InputObject $network -Depth 10 -Compress
        $vector = Invoke-ReplacerNetworkVector -Policy "json('$serialized')" -AppPlacement '' -StoragePlacement ''
        $vector.networking.functionApp.privateEndpoint | Should -BeFalse
        $vector.storageSources | Should -Be @("$base/outbound")
    }

    It 'gates each DNS family and its subscription independently and clears inactive IDs' {
        foreach ($storagePe in @($false, $true)) {
            foreach ($appPe in @($false, $true)) {
                foreach ($storageDns in @($false, $true)) {
                    foreach ($appDns in @($false, $true)) {
                        Set-ShrFormNetworking $fixture -StorageMode $(if ($storagePe) { 'Disabled' } else { 'Enabled' }) -AppPrivateEndpoint $appPe
                        Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.enablePrivateDNSIntegration" $storageDns
                        Set-CuiValue $fixture "steps('networking').inboundAccess.enablePrivateDNSIntegration" $appDns
                        $dns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture
                        $dns.blob | Should -Be $(if ($storagePe -and $storageDns) { '/dns/blob' } else { '' })
                        $dns.table | Should -Be $(if ($storagePe -and $storageDns) { '/dns/table' } else { '' })
                        $dns.websites | Should -Be $(if ($appPe -and $appDns) { '/dns/websites' } else { '' })
                    }
                }
            }
        }
    }

    It 'keeps sealed contracts and resource-specific module adapters without aliases' {
        $placement = Get-ReplacerSchema $template.parameters.privateEndpointSubnetResourceIds
        $placement.additionalProperties | Should -BeFalse
        @($placement.properties.PSObject.Properties.Name | Sort-Object) | Should -Be @('functionApp', 'storage')
        # Added enableCloudKerberosTicketRetrieval (d4169e25) and fslogixShardOptions (f2e09be7).
        @($template.parameters.PSObject.Properties).Count | Should -Be 110
        $policy = Get-ReplacerSchema $template.parameters.infrastructureNetworkingConfig
        $policy.additionalProperties | Should -BeFalse
        foreach ($case in @(
            @{ Old = 'zoneRedundant'; New = 'appServicePlanZoneRedundant' }
            @{ Old = 'privateLinkScopeResourceId'; New = 'azureMonitorPrivateLinkScopeResourceId' }
            @{ Old = 'tagScalingPlanExclusionTag'; New = 'tagScalingPlanExclusion' }
            @{ Old = 'functionAppNetworkingConfig'; New = 'infrastructureNetworkingConfig' }
        )) {
            $template.parameters.PSObject.Properties.Name | Should -Not -Contain $case.Old
            $outputs.ContainsKey($case.New) | Should -BeTrue
        }
        foreach ($name in $outputs.Keys) { $template.parameters.PSObject.Properties.Name | Should -Contain $name }
        foreach ($family in @('storage', 'functionApp')) {
            $template.resources.functionApp.properties.parameters."${family}PrivateEndpointSubnetResourceId".value |
                Should -Be "[variables('${family}PrivateEndpointSubnetResourceId')]"
        }
        $source | Should -Match "name: 'Tag_ScalingPlanExclusionTag'\s+value: tagScalingPlanExclusion\b"
    }

    It 'preserves timer scheduling, SCM rules, cloud allowances and Table-only state storage' {
        foreach ($code in @('functionCode', 'workerCode')) {
            $template.resources.$code.properties.template.variables.triggerBinding.type | Should -Be 'timerTrigger'
        }
        $app = $template.resources.functionApp.properties.template
        $app.resources.functionApp.properties.siteConfig.scmIpSecurityRestrictionsUseMain | Should -BeTrue
        $app.variables.azureCloudRestriction[0].ipAddress | Should -Be 'AzureCloud'
        $template.resources.functionApp.properties.parameters.enableQueueStorage.value | Should -BeFalse
        $template.resources.functionApp.properties.parameters.enableTableStorage.value | Should -BeTrue
        $info = $sections.outboundAccess.elements | Where-Object name -eq outboundConnectivityInfo
        $info.options.text | Should -Match 'Azure Resource Manager.*authentication.*Microsoft Graph.*monitoring'
        $info.options.text | Should -Not -Match '^\['
        $monitoring = ($form.view.properties.steps | Where-Object name -eq monitoring).elements
        ($monitoring | Where-Object name -eq recoveryAccessInfo).options.text | Should -Match 'Table data permissions'
    }
}

Describe 'Session Host Replacer deployment connectivity guards' {
    It 'rejects Microsoft.Web subnet restrictions with an app private endpoint but retains supported advanced policies' {
        $policy = @{ functionApp = @{
            publicNetworkAccess = 'EnabledWithRestrictions'
            serviceEndpointSubnetResourceIds = @("$base/operators")
        } }
        $encoded = $policy | ConvertTo-Json -Depth 10 -Compress
        { Invoke-ReplacerNetworkVector -Policy "json('$encoded')" } |
            Should -Throw '*Microsoft.Web*cannot*combined*'
        $policy.functionApp.privateEndpoint = $false
        $encoded = $policy | ConvertTo-Json -Depth 10 -Compress
        (Invoke-ReplacerNetworkVector -Policy "json('$encoded')").appSources | Should -Be @("$base/operators")
        $policy.functionApp.privateEndpoint = $true
        $policy.functionApp.serviceEndpointSubnetResourceIds = @()
        $policy.functionApp.permittedIPs = @('203.0.113.10')
        $encoded = $policy | ConvertTo-Json -Depth 10 -Compress
        (Invoke-ReplacerNetworkVector -Policy "json('$encoded')").networking.functionApp.privateEndpoint | Should -BeTrue
        $policy.functionApp.publicNetworkAccess = 'Enabled'
        $encoded = $policy | ConvertTo-Json -Depth 10 -Compress
        (Invoke-ReplacerNetworkVector -Policy "json('$encoded')").networking.functionApp.privateEndpoint | Should -BeTrue
    }

    It 'accepts independent or shared private endpoint subnets and optional public-only integration' {
        $result = Invoke-ReplacerNetworkVector
        $result.storagePlacement | Should -Be "$base/storage"
        $result.appPlacement | Should -Be "$base/app"
        $result = Invoke-ReplacerNetworkVector -StoragePlacement "$base/common" -AppPlacement "$base/common"
        $result.storagePlacement | Should -Be $result.appPlacement
        $result = Invoke-ReplacerNetworkVector -Policy "{ storage: { publicNetworkAccess: 'Enabled', privateEndpoint: false }, functionApp: { publicNetworkAccess: 'Disabled', privateEndpoint: true } }" -Outbound ''
        $result.outbound | Should -Be ''
        $result.appPlacement | Should -Be "$base/app"
    }

    It 'rejects disabled Storage public access without private endpoints' {
        { Invoke-ReplacerNetworkVector -Policy "{ storage: { publicNetworkAccess: 'Disabled', privateEndpoint: false } }" } |
            Should -Throw '*requires storage private endpoints*'
    }

    It 'rejects missing outbound integration for private or subnet-restricted Storage' {
        { Invoke-ReplacerNetworkVector -Outbound '' } | Should -Throw '*required to reach private or*subnet-restricted runtime Storage*'
        { Invoke-ReplacerNetworkVector -Policy "{ storage: { publicNetworkAccess: 'EnabledWithRestrictions', privateEndpoint: false, serviceEndpointSubnetResourceIds: ['$base/outbound'] } }" -Outbound '' } |
            Should -Throw '*required to reach private or*subnet-restricted runtime Storage*'
    }

    It 'rejects missing selected endpoint placement and integration sharing its subnet' {
        { Invoke-ReplacerNetworkVector -StoragePlacement '' } | Should -Throw '*privateEndpointSubnetResourceIds.storage is required*'
        { Invoke-ReplacerNetworkVector -AppPlacement '' } | Should -Throw '*privateEndpointSubnetResourceIds.functionApp is required*'
        { Invoke-ReplacerNetworkVector -StoragePlacement "$base/outbound" } | Should -Throw '*separate delegated subnet*'
        { Invoke-ReplacerNetworkVector -AppPlacement "$base/outbound" } | Should -Throw '*separate delegated subnet*'
    }
}
