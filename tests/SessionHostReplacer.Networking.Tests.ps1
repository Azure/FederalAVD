BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $directory = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer'
    $template = Get-Content (Join-Path $directory 'main.json') -Raw | ConvertFrom-Json -Depth 100
    $source = Get-Content (Join-Path $directory 'main.bicep') -Raw
    $form = Get-Content (Join-Path $directory 'uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
    $outputs = $form.view.outputs.parameters
    $sections = @{}
    foreach ($section in ($form.view.properties.steps | Where-Object name -eq infrastructure).elements) {
        $sections[$section.name] = $section
    }
    $networkingModule = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot 'deployments\shared\modules\orchestration\networking\scenarios.bicep')).Replace('\', '/')
    $outboundExpression = [regex]::Match($source, '(?ms)^var functionAppOutboundSubnetResourceId = (.+?)(?=^\s*$)').Groups[1].Value.Trim()
    if (-not $outboundExpression) { throw 'Replacer outbound guard was not found in the entry source.' }

    function Invoke-ReplacerNetworkVector {
        param(
            [string]$Policy = '{}',
            [string]$Placement = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/shared/subnets/pe',
            [string]$Outbound = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/shared/subnets/outbound'
        )
        $fixture = Join-Path $TestDrive 'replacer-network-vector.bicep'
        [IO.File]::WriteAllText($fixture, @"
targetScope = 'local'
import { functionAppPaasNetworkingType, resolveFunctionAppNetworking, requirePrivateEndpointSubnet } from '$networkingModule'
param functionAppNetworkingConfig functionAppPaasNetworkingType = $Policy
param functionAppDelegatedSubnetResourceId string = '$Outbound'
var resolvedNetworking = resolveFunctionAppNetworking(functionAppNetworkingConfig)
var storagePrivateEndpoint = resolvedNetworking.storage.privateEndpoint
var functionAppOutboundSubnetResourceId = $outboundExpression
output encodedResults string = base64(string({ results: {
  networking: resolvedNetworking
  placement: requirePrivateEndpointSubnet('$Placement', storagePrivateEndpoint || resolvedNetworking.functionApp.privateEndpoint, 'sharedResources')
  outbound: functionAppOutboundSubnetResourceId
} }))
"@)
        (Invoke-TestNamingVectors -TemplateFile $fixture).results.value
    }

    function Get-ReplacerSchema($Schema) {
        if ($Schema.'$ref') { return $template.definitions.($Schema.'$ref'.Replace('#/definitions/', '')) }
        $Schema
    }
}

Describe 'Session Host Replacer typed networking' {
    BeforeEach {
        $fixture = @{}
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Private'
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.privateEndpointSubnet.id" '/placement/shared'
        Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $true
        Set-CuiValue $fixture "steps('infrastructure').functionAppOutboundSubnet" '/outbound/delegated'
        foreach ($family in @('storage', 'functionApp')) {
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PrivateEndpoint" $false
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PublicNetworkAccess" 'Enabled'
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PermittedIPs" @(@{ ipAddress = "203.0.113.10" }, @{ ipAddress = '' })
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}ServiceEndpointSubnets" @("/source/$family", '')
        }
        foreach ($zone in @('blob', 'table')) {
            Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.${zone}PrivateDnsZone" "/dns/$zone"
        }
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.websitesPrivateDnsZone" '/dns/websites'
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.enablePrivateDNSIntegration" $true
    }

    It 'consolidates service access and shared DNS without changing independent private/public visibility' {
        $names = @($sections.Keys)
        foreach ($family in @('storage', 'functionApp')) {
            $names | Should -Not -Contain "${family}PrivateNetworking"
            $names | Should -Not -Contain "${family}PublicNetworking"
            $service = $sections["${family}ServiceEndpointAccess"]
            @($service.elements | Where-Object type -eq Microsoft.Common.Section).Count | Should -Be 0
            $service.elements[0].name | Should -Be "${family}PrivateEndpoint"
        }
        $sections.storageServiceEndpointAccess.label | Should -Be 'Runtime Storage Network Access'
        $sections.functionAppServiceEndpointAccess.label | Should -Be 'Function App Network Access'
        $sections.privateEndpointSubnets.label | Should -Be 'Shared Private Endpoint Placement'
        $names | Should -Not -Contain 'privateDns'
        $sections.privateEndpointSubnets.elements.name | Should -Contain 'enablePrivateDNSIntegration'
        $step = $form.view.properties.steps | Where-Object name -eq infrastructure
        $order = @($step.elements.name)
        [array]::IndexOf($order, 'paasConnectivity') | Should -BeLessThan ([array]::IndexOf($order, 'enableVnetIntegration'))
        [array]::IndexOf($order, 'enableVnetIntegration') | Should -BeLessThan ([array]::IndexOf($order, 'virtualNetwork'))
        [array]::IndexOf($order, 'virtualNetwork') | Should -BeLessThan ([array]::IndexOf($order, 'subnetsApi'))
        [array]::IndexOf($order, 'subnetsApi') | Should -BeLessThan ([array]::IndexOf($order, 'functionAppOutboundSubnet'))
        [array]::IndexOf($order, 'functionAppOutboundSubnet') | Should -BeLessThan ([array]::IndexOf($order, 'privateEndpointSubnets'))
        [array]::IndexOf($order, 'privateEndpointSubnets') | Should -BeLessThan ([array]::IndexOf($order, 'storageServiceEndpointAccess'))
        [array]::IndexOf($order, 'storageServiceEndpointAccess') | Should -BeLessThan ([array]::IndexOf($order, 'functionAppServiceEndpointAccess'))
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Custom'
        Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPrivateEndpointPermittedIPs" @(@{ ipAddress = '198.51.100.10' })
        foreach ($storagePrivate in @($false, $true)) {
            foreach ($functionPrivate in @($false, $true)) {
                foreach ($storageMode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                    foreach ($functionMode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                        foreach ($pair in @(
                            @{ Family = 'storage'; Private = $storagePrivate; Mode = $storageMode }
                            @{ Family = 'functionApp'; Private = $functionPrivate; Mode = $functionMode }
                        )) {
                            $prefix = "steps('infrastructure').$($pair.Family)ServiceEndpointAccess"
                            Set-CuiValue $fixture "$prefix.$($pair.Family)PrivateEndpoint" $pair.Private
                            Set-CuiValue $fixture "$prefix.$($pair.Family)PublicNetworkAccess" $pair.Mode
                        }
                        $policy = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture
                        $policy.storage.privateEndpoint | Should -Be $storagePrivate
                        $policy.functionApp.privateEndpoint | Should -Be $functionPrivate
                        $policy.storage.publicNetworkAccess | Should -Be $storageMode
                        $policy.functionApp.publicNetworkAccess | Should -Be $functionMode
                        (Invoke-CuiExpression $sections.privateEndpointSubnets.visible $fixture) | Should -Be ($storagePrivate -or $functionPrivate)
                        foreach ($pair in @(
                            @{ Family = 'storage'; Private = $storagePrivate; Mode = $storageMode }
                            @{ Family = 'functionApp'; Private = $functionPrivate; Mode = $functionMode }
                        )) {
                            $service = $sections["$($pair.Family)ServiceEndpointAccess"]
                            $restricted = $pair.Mode -eq 'EnabledWithRestrictions'
                            $grid = $service.elements | Where-Object name -eq "$($pair.Family)PermittedIPs"
                            $subnets = $service.elements | Where-Object name -eq "$($pair.Family)ServiceEndpointSubnets"
                            $sourcesVisible = $restricted -and ($pair.Family -eq 'storage' -or -not $pair.Private)
                            (Invoke-CuiExpression $grid.visible $fixture) | Should -Be $sourcesVisible
                            (Invoke-CuiExpression $subnets.visible $fixture) | Should -Be $sourcesVisible
                        }
                        $privateGrid = $sections.functionAppServiceEndpointAccess.elements | Where-Object name -eq functionAppPrivateEndpointPermittedIPs
                        (Invoke-CuiExpression $privateGrid.visible $fixture) | Should -Be ($functionPrivate -and $functionMode -eq 'EnabledWithRestrictions')
                        if ($functionPrivate) { $policy.functionApp.serviceEndpointSubnetResourceIds.Count | Should -Be 0 }
                    }
                }
            }
        }
    }

    It 'retains private integration requirements and optional restricted integration before service access' {
        $sections.enableVnetIntegration.defaultValue | Should -BeTrue
        Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $null
        (Invoke-CuiExpression $sections.enableVnetIntegration.visible $fixture) | Should -BeFalse
        (Invoke-CuiExpression $sections.virtualNetwork.visible $fixture) | Should -BeTrue
        (Invoke-CuiExpression $sections.functionAppOutboundSubnet.visible $fixture) | Should -BeTrue
        Set-CuiValue $fixture "steps('infrastructure').virtualNetwork.id" ''
        (Invoke-CuiExpression $sections.subnetsApi.condition $fixture) | Should -BeFalse
        Set-CuiValue $fixture "steps('infrastructure').virtualNetwork.id" '/placement/vnet'
        (Invoke-CuiExpression $sections.subnetsApi.condition $fixture) | Should -BeTrue
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Restricted'
        (Invoke-CuiExpression $sections.enableVnetIntegration.visible $fixture) | Should -BeTrue
        foreach ($enabled in @($false, $true)) {
            Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $enabled
            (Invoke-CuiExpression $sections.virtualNetwork.visible $fixture) | Should -Be $enabled
            (Invoke-CuiExpression $sections.functionAppOutboundSubnet.visible $fixture) | Should -Be $enabled
            (Invoke-CuiExpression $sections.subnetsApi.condition $fixture) | Should -Be $enabled
        }
    }

    It 'exposes the explicit Function App networking name with three unchanged sealed objects' {
        @($template.parameters.PSObject.Properties).Count | Should -Be 108
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'paasNetworking'
        $outputs.ContainsKey('paasNetworking') | Should -BeFalse
        $outputs.ContainsKey('functionAppNetworkingConfig') | Should -BeTrue
        $source | Should -Match 'resolveFunctionAppNetworking\(functionAppNetworkingConfig\)'
        foreach ($name in @('functionAppNetworkingConfig', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
            (Get-ReplacerSchema $template.parameters.$name).additionalProperties | Should -BeFalse
            @($template.parameters.$name.defaultValue.PSObject.Properties).Count | Should -Be 0
        }
        $policy = Get-ReplacerSchema $template.parameters.functionAppNetworkingConfig
        @($policy.properties.PSObject.Properties.Name | Sort-Object) | Should -Be @('functionApp', 'privateEndpoint', 'publicNetworkAccess', 'storage')
        foreach ($family in @('storage', 'functionApp')) {
            (Get-ReplacerSchema $policy.properties.$family).additionalProperties | Should -BeFalse
            foreach ($suffix in @('PublicNetworkAccess', 'PermittedIPs', 'PrivateEndpoint', 'PrivateEndpointSubnetResourceId', 'ServiceEndpointSubnetResourceIds')) {
                $template.parameters.PSObject.Properties.Name | Should -Not -Contain "$family$suffix"
                $outputs.ContainsKey("$family$suffix") | Should -BeFalse
            }
        }
        (Get-ReplacerSchema $template.parameters.privateEndpointSubnetResourceIds).properties.PSObject.Properties.Name | Should -Be 'sharedResources'
        @((Get-ReplacerSchema $template.parameters.privateDnsZoneResourceIds).properties.PSObject.Properties.Name | Sort-Object) |
            Should -Be @('blob', 'table', 'websites')
        foreach ($name in $outputs.Keys) { $template.parameters.PSObject.Properties.Name | Should -Contain $name }
    }

    It 'keeps the scenario visible and defaults to private connectivity' {
        (Invoke-CuiExpression $sections.paasConnectivity.visible $fixture) | Should -BeTrue
        ($sections.paasConnectivity.elements | Where-Object name -eq scenario).defaultValue | Should -Be 'Private connectivity'
        $policy = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture
        foreach ($family in @('storage', 'functionApp')) {
            $policy[$family].privateEndpoint | Should -BeOfType [bool]
            $policy[$family].privateEndpoint | Should -BeTrue
            $policy[$family].publicNetworkAccess | Should -Be 'Disabled'
            $policy[$family].permittedIPs.Count | Should -Be 0
            $policy[$family].serviceEndpointSubnetResourceIds.Count | Should -Be 0
        }
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).sharedResources | Should -Be '/placement/shared'
        $dns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture
        $dns.blob | Should -Be '/dns/blob'
        $dns.table | Should -Be '/dns/table'
        $dns.websites | Should -Be '/dns/websites'
    }

    It 'keeps restricted Storage and operator app/SCM sources independent with no private endpoints' {
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Restricted'
        Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPermittedIPs" @(@{ ipAddress = '198.51.100.0/24' })
        $policy = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture
        $policy.privateEndpoint | Should -BeFalse
        $policy.publicNetworkAccess | Should -Be 'EnabledWithRestrictions'
        foreach ($family in @('storage', 'functionApp')) {
            $policy[$family].privateEndpoint | Should -BeFalse
            $policy[$family].publicNetworkAccess | Should -Be 'EnabledWithRestrictions'
            $policy[$family].serviceEndpointSubnetResourceIds | Should -Be @("/source/$family")
        }
        $policy.storage.permittedIPs | Should -Be @('203.0.113.10')
        $policy.functionApp.permittedIPs | Should -Be @('198.51.100.0/24')
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).sharedResources | Should -Be ''
        foreach ($zone in (Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture).Values) { $zone | Should -Be '' }
    }

    It 'requires an explicit source for each restricted family without a private endpoint' {
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Restricted'
        foreach ($family in @('storage', 'functionApp')) {
            $subnets = $sections["${family}ServiceEndpointAccess"].elements | Where-Object name -eq "${family}ServiceEndpointSubnets"
            $warning = $sections["${family}ServiceEndpointAccess"].elements | Where-Object name -eq emptyAllowlistWarning
            (Invoke-CuiExpression $subnets.visible $fixture) | Should -BeTrue
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PermittedIPs" @()
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}ServiceEndpointSubnets" @('')
            (Invoke-CuiExpression $subnets.constraints.required $fixture) | Should -BeTrue
            (Invoke-CuiExpression $warning.visible $fixture) | Should -BeTrue
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PermittedIPs" @(@{ ipAddress = '203.0.113.10' })
            (Invoke-CuiExpression $subnets.constraints.required $fixture) | Should -BeFalse
            (Invoke-CuiExpression $warning.visible $fixture) | Should -BeFalse
        }
    }

    It 'uses one shared placement selector and retains independent outbound integration requirements' {
        foreach ($family in @('storage', 'functionApp')) {
            $sections["${family}ServiceEndpointAccess"].elements.name | Should -Not -Contain 'privateEndpointSubnet'
        }
        $placement = $sections.privateEndpointSubnets.elements | Where-Object name -eq privateEndpointSubnet
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.privateEndpointSubnet.id" ''
        $placement.constraints.required | Should -BeTrue
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).sharedResources | Should -Be ''
        $outbound = $sections.functionAppOutboundSubnet
        $outbound.constraints.required | Should -BeTrue
        foreach ($enabled in @($false, $true)) {
            Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $enabled
            (Invoke-CuiExpression $outbound.visible $fixture) | Should -BeTrue
            (Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId $fixture) | Should -Be '/outbound/delegated'
        }
        Set-CuiValue $fixture "steps('infrastructure').functionAppOutboundSubnet" ''
        (Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId $fixture) | Should -Be ''
    }

    It 'supports custom headless timers and private operator access independently of runtime Storage' {
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Custom'
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storagePublicNetworkAccess" 'EnabledWithRestrictions'
        Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPublicNetworkAccess" 'Disabled'
        foreach ($endpoint in @($false, $true)) {
            Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPrivateEndpoint" $endpoint
            $policy = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture
            $policy.storage.privateEndpoint | Should -BeFalse
            $policy.functionApp.privateEndpoint | Should -Be $endpoint
            $policy.functionApp.publicNetworkAccess | Should -Be 'Disabled'
            $policy.functionApp.permittedIPs.Count | Should -Be 0
            (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).sharedResources |
                Should -Be $(if ($endpoint) { '/placement/shared' } else { '' })
            (Invoke-CuiExpression $sections.enableVnetIntegration.visible $fixture) | Should -BeTrue
        }
    }

    It 'supports external DNS without leaking retained zone IDs' {
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.enablePrivateDNSIntegration" $false
        foreach ($zone in (Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture).Values) { $zone | Should -Be '' }
        (Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture).functionApp.privateEndpoint | Should -BeTrue
    }

    It 'preserves quoted source strings as native arrays rather than interpolated JSON' {
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Restricted'
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storagePermittedIPs" @(@{ ipAddress = "literal'quoted" })
        $policy = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture
        ,$policy.storage.permittedIPs | Should -BeOfType [array]
        $policy.storage.permittedIPs | Should -Be @("literal'quoted")
    }

    It 'preserves shared SCM restrictions and optional Blob/Table DNS with no Queue storage' {
        $app = $template.resources.functionApp.properties.template
        $app.resources.functionApp.properties.siteConfig.scmIpSecurityRestrictionsUseMain | Should -BeTrue
        $template.resources.functionApp.properties.parameters.enableQueueStorage.value | Should -BeFalse
        $template.resources.functionApp.properties.parameters.enableTableStorage.value | Should -BeTrue
        $template.resources.functionApp.properties.parameters.functionAppDelegatedSubnetResourceId.value |
            Should -Be "[variables('functionAppOutboundSubnetResourceId')]"
        $sections.functionAppServiceEndpointAccess.elements.name | Should -Contain 'operatorAccessInfo'
        ($sections.privateEndpointSubnets.elements | Where-Object name -eq websitesPrivateDnsZone).constraints.allowedValues |
            Should -Match 'privatelink.azurewebsites'
    }

    It 'resolves empty backend objects securely and preserves the outbound route' {
        $vector = Invoke-ReplacerNetworkVector
        foreach ($family in @('storage', 'functionApp')) {
            $vector.networking.$family.privateEndpoint | Should -BeTrue
            $vector.networking.$family.publicNetworkAccess | Should -Be 'Disabled'
        }
        $vector.outbound | Should -Match '/subnets/outbound$'
        $vector.placement | Should -Match '/subnets/pe$'
    }

    It 'rejects missing private placement and missing outbound integration through the actual entry guard' {
        $outboundExpression | Should -Match "fail\('functionAppDelegatedSubnetResourceId is required"
        { Invoke-ReplacerNetworkVector -Placement '' } | Should -Throw '*Local naming vectors failed*'
        { Invoke-ReplacerNetworkVector -Outbound ' ' } | Should -Throw '*Local naming vectors failed*'
    }

    It 'rejects source-free restricted backend configuration separately for Storage and app' {
        { Invoke-ReplacerNetworkVector -Policy "{ publicNetworkAccess: 'EnabledWithRestrictions', privateEndpoint: false, functionApp: { permittedIPs: ['198.51.100.0/24'] } }" } |
            Should -Throw '*Storage*'
        { Invoke-ReplacerNetworkVector -Policy "{ publicNetworkAccess: 'EnabledWithRestrictions', privateEndpoint: false, storage: { permittedIPs: ['203.0.113.10'] } }" } |
            Should -Throw '*Function App*'
        { Invoke-ReplacerNetworkVector -Policy "{ publicNetworkAccess: 'EnabledWithRestrictions', privateEndpoint: false, storage: { permittedIPs: [' '] }, functionApp: { permittedIPs: ['198.51.100.0/24'] } }" } |
            Should -Throw '*Storage*'
    }

    It 'preserves explicit false and allows restricted operator rules without private placement or outbound integration' {
        $vector = Invoke-ReplacerNetworkVector -Policy "{ publicNetworkAccess: 'EnabledWithRestrictions', privateEndpoint: false, storage: { permittedIPs: ['203.0.113.10'] }, functionApp: { permittedIPs: ['198.51.100.0/24'] } }" -Placement '' -Outbound ''
        $vector.networking.storage.privateEndpoint | Should -BeFalse
        $vector.networking.functionApp.privateEndpoint | Should -BeFalse
        $vector.networking.storage.permittedIPs | Should -Be @('203.0.113.10')
        $vector.networking.functionApp.permittedIPs | Should -Be @('198.51.100.0/24')
        $vector.placement | Should -Be ''
        $vector.outbound | Should -Be ''
    }
}
