BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $addonPath = Join-Path $repoRoot 'deployments\add-ons\fslogixProfileManagement'
    $source = Get-Content -LiteralPath (Join-Path $addonPath 'main.bicep') -Raw
    $template = Get-Content -LiteralPath (Join-Path $addonPath 'main.json') -Raw | ConvertFrom-Json
    $form = Get-Content -LiteralPath (Join-Path $addonPath 'uiFormDefinition.json') -Raw | ConvertFrom-Json
    $appStep = $form.view.properties.steps | Where-Object name -eq functionApp
    $network = $appStep.elements | Where-Object name -eq networkSettings
    $dns = $appStep.elements | Where-Object name -eq privateDnsZones
    $clientSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/clients'
    $integrationSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/integration'
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')

    function New-ProfileFormFixture([string]$Mode) {
        @{
            functionApp = @{
                general = @{ existingAppServicePlan = $false; appServicePlanSku = 'P0v3'; schedule = '0 0 21 * * *'; timeZone = 'UTC' }
                networkSettings = @{
                    networkAccess = $Mode
                    subnet = $clientSubnet
                    delegatedSubnet = $integrationSubnet
                    virtualNetwork = @{ id = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet' }
                    subnetsApi = @{ value = @() }
                }
                privateDnsZones = @{
                    azureBlobs = '/dns/blob'
                    azureFunctions = '/dns/websites'
                    keyVault = '/dns/vault'
                    subscription = @{ subscriptionId = 'a' }
                    privateDnsZonesApi = @{ value = @() }
                }
                monitoring = @{ enableMonitoring = 'enabled'; workspace = @{ id = '/workspace' }; privateLinkScope = @{ id = '/scope' } }
            }
            script = @{ settings = @{ days = 60; fileShareName = 'my-profiles'; subscriptions = @('11111111-1111-1111-1111-111111111111') } }
            namingAndTags = @{
                naming = @{
                    applicationInsights = 'appi-fpm'; appServicePlan = 'asp-fpm'; functionApp = 'fa-fpm'
                    keyVault = 'kv-fpm'; resourceGroup = 'rg-fpm'; storage = 'stfpm'; userAssignedIdentity = 'id-fpm'
                }
                tagsSection = @{ tags = @{} }
            }
        }
    }

    function Invoke-ProfileNetworking([string]$Mode, [hashtable]$Overrides = @{}) {
        $local = ($source -split '(?m)^resource rg ')[0].Replace("targetScope = 'subscription'", "targetScope = 'local'")
        $local = [regex]::Replace($local, '(?m)^param (\w+) (string|array)\r?$', {
            param($match)
            $value = if ($match.Groups[2].Value -eq 'array') { "['11111111-1111-1111-1111-111111111111']" } else { "'test'" }
            "param $($match.Groups[1].Value) $($match.Groups[2].Value) = $value"
        })
        $values = @{
            endpointType = $Mode; location = 'usgovvirginia'; subnetResourceId = $clientSubnet; functionAppDelegatedSubnetResourceId = $integrationSubnet
            azureBlobPrivateDnsZoneResourceId = '/dns/blob'; azureFunctionAppPrivateDnsZoneResourceId = '/dns/websites'
            azureKeyVaultPrivateDnsZoneResourceId = '/dns/vault'
        }
        foreach ($name in $Overrides.Keys) { $values[$name] = $Overrides[$name] }
        foreach ($name in $values.Keys) {
            $local = [regex]::Replace($local, "(?m)^param $name string[^\r\n]*", "param $name string = '$($values[$name])'")
        }
        $local = [regex]::Replace($local, '(?m)^param ', "#disable-next-line no-unused-params`nparam ")
        $fixture = Join-Path $TestDrive 'profile-networking.bicep'
        [IO.File]::WriteAllText($fixture, $local + @"

output encodedResults string = base64(string({
  publicAccess: publicNetworkAccess
  subnetIds: permittedSubnetIds
  endpointSubnet: subnetResourceId
  integrationSubnet: integrationSubnetId
  dns: [blobDnsZoneId, appDnsZoneId, vaultDnsZoneId]
  fileShareName: fileShareName
}))
"@)
        Invoke-TestNamingVectors -TemplateFile $fixture
    }
}

Describe 'FSLogix Profile Management legacy Portal compatibility' {
    It 'retains the original steps, sections, and topology selector' {
        @($form.view.properties.steps.name) | Should -Be @('basics', 'functionApp', 'script', 'namingAndTags')
        @($appStep.elements.name) | Should -Be @('general', 'networkSettings', 'privateDnsZones', 'monitoring')
        $network.label | Should -Be 'Network Settings'
        $control = $network.elements | Where-Object name -eq networkAccess
        $control.type | Should -Be 'Microsoft.Common.OptionsGroup'
        @($control.constraints.allowedValues.value) | Should -Be @('private', 'service', 'public')
        $control.defaultValue | Should -Be 'Disable public access and use private access'
    }

    It 'retains exactly the original 24 parent parameter names' {
        $expected = @(
            'applicationInsightsName', 'appServicePlanName', 'appServicePlanResourceId', 'appServicePlanSku'
            'azureBlobPrivateDnsZoneResourceId', 'azureFunctionAppPrivateDnsZoneResourceId', 'azureKeyVaultPrivateDnsZoneResourceId'
            'deleteOlderThanDays', 'endpointType', 'fileShareName', 'functionAppDelegatedSubnetResourceId', 'functionAppName'
            'keyVaultName', 'location', 'logAnalyticsWorkspaceResourceId', 'privateLinkScopeResourceId', 'resourceGroupName'
            'schedule', 'storageAccountName', 'subnetResourceId', 'subscriptionIds', 'tags', 'timeZone', 'userAssignedIdentityName'
        )
        @($template.parameters.PSObject.Properties.Name | Sort-Object) | Should -Be @($expected | Sort-Object)
        $template.parameters.endpointType.defaultValue | Should -Be 'private'
        @($template.parameters.endpointType.allowedValues | Sort-Object) | Should -Be @('private', 'public', 'service')
    }

    It 'emits compatible names, types, and selected subnet/DNS values for <Mode>' -ForEach @(
        @{ Mode = 'private' }; @{ Mode = 'service' }; @{ Mode = 'public' }
    ) {
        $fixture = New-ProfileFormFixture $Mode
        $outputs = @{}
        foreach ($output in $form.view.outputs.parameters.PSObject.Properties) {
            $value = Invoke-CuiExpression $output.Value $fixture
            $outputs[$output.Name] = $value
            $parameter = $template.parameters.($output.Name)
            $parameter | Should -Not -BeNullOrEmpty
            switch ($parameter.type) {
                string { $value | Should -BeOfType ([string]) }
                int { $value | Should -BeOfType ([int]) }
                array { ($value -is [array]) | Should -BeTrue }
                object { ($value -is [System.Collections.IDictionary]) | Should -BeTrue }
                default { throw "Unexpected parameter type: $($parameter.type)" }
            }
        }
        foreach ($parameter in $template.parameters.PSObject.Properties) {
            if ($null -eq $parameter.Value.PSObject.Properties['defaultValue']) {
                $outputs.ContainsKey($parameter.Name) | Should -BeTrue
            }
        }
        $outputs.endpointType | Should -Be $Mode
        $outputs.subnetResourceId | Should -Be $(if ($Mode -eq 'public') { '' } else { $clientSubnet })
        $outputs.functionAppDelegatedSubnetResourceId | Should -Be $(if ($Mode -eq 'public') { '' } else { $integrationSubnet })
        foreach ($entry in @{ azureBlobPrivateDnsZoneResourceId = '/dns/blob'; azureFunctionAppPrivateDnsZoneResourceId = '/dns/websites'; azureKeyVaultPrivateDnsZoneResourceId = '/dns/vault' }.GetEnumerator()) {
            $outputs[$entry.Key] | Should -Be $(if ($Mode -eq 'private') { $entry.Value } else { '' })
        }
        $outputs.fileShareName | Should -Be 'my-profiles'
    }

    It 'preserves delegated-subnet filtering and DNS label defaults when inventory loads' {
        $fixture = New-ProfileFormFixture private
        $fixture.functionApp.networkSettings.subnetsApi.value = @(
            @{ name = 'clients'; id = $clientSubnet; properties = @{ delegations = @() } }
            @{ name = 'integration'; id = $integrationSubnet; properties = @{ delegations = @(
                @{ properties = @{ serviceName = 'unrelated' } }
                @{ properties = @{ serviceName = 'MICROSOFT.WEB/SERVERFARMS' } }
            ) } }
        )
        $delegated = $network.elements | Where-Object name -eq delegatedSubnet
        @(Invoke-CuiExpression $delegated.constraints.allowedValues $fixture -PortalLambdaScope).value | Should -Be $integrationSubnet
        foreach ($entry in @{ azureBlobs = 'privatelink.blob.core.windows.net'; azureFunctions = 'privatelink.azurewebsites.net'; keyVault = 'privatelink.vaultcore.azure.net' }.GetEnumerator()) {
            $control = $dns.elements | Where-Object name -eq $entry.Key
            $fixture.functionApp.privateDnsZones.privateDnsZonesApi.value = @(@{ name = $entry.Value; id = "/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/$($entry.Value)" })
            (Invoke-CuiExpression $control.defaultValue $fixture -PortalLambdaScope) | Should -Be $entry.Value
            @(Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope).label | Should -Contain $entry.Value
        }
    }
}

Describe 'FSLogix Profile Management current backend adapters' {
    It 'maps <Mode> to the original public-access policy and service subnet rules' -ForEach @(
        @{ Mode = 'private'; Policy = 'Disabled'; Subnets = 0 }
        @{ Mode = 'service'; Policy = 'EnabledWithRestrictions'; Subnets = 2 }
        @{ Mode = 'public'; Policy = 'Enabled'; Subnets = 0 }
    ) {
        $result = Invoke-ProfileNetworking $Mode
        $result.publicAccess.value | Should -Be $Policy
        @($result.subnetIds.value).Count | Should -Be $Subnets
        if ($Mode -eq 'service') {
            @($result.subnetIds.value) | Should -Be @($clientSubnet, $integrationSubnet)
        }
        $result.fileShareName.value | Should -Be 'profilecontainers'
    }

    It 'rejects incomplete <Mode> topology: <Name>' -ForEach @(
        @{ Mode = 'private'; Name = 'functionAppDelegatedSubnetResourceId' }
        @{ Mode = 'service'; Name = 'functionAppDelegatedSubnetResourceId' }
        @{ Mode = 'private'; Name = 'azureBlobPrivateDnsZoneResourceId' }
        @{ Mode = 'private'; Name = 'azureFunctionAppPrivateDnsZoneResourceId' }
        @{ Mode = 'private'; Name = 'azureKeyVaultPrivateDnsZoneResourceId' }
    ) {
        { Invoke-ProfileNetworking $Mode @{ $Name = '' } } | Should -Throw "*$Name*"
    }

    It 'allows public deployments without subnets or private DNS' {
        $result = Invoke-ProfileNetworking public @{
            subnetResourceId = ''; functionAppDelegatedSubnetResourceId = ''; azureBlobPrivateDnsZoneResourceId = ''
            azureFunctionAppPrivateDnsZoneResourceId = ''; azureKeyVaultPrivateDnsZoneResourceId = ''
        }
        $result.publicAccess.value | Should -Be 'Enabled'
        $result.endpointSubnet.value | Should -Be ''
        $result.integrationSubnet.value | Should -Be ''
        @($result.subnetIds.value).Count | Should -Be 0
    }

    It 'passes legacy topology into the unchanged current module inputs and keeps CMK sequencing' {
        $call = $template.resources.functionApp.properties
        foreach ($family in @('storage', 'functionApp')) {
            $call.parameters.("${family}PublicNetworkAccess").value | Should -Be "[variables('publicNetworkAccess')]"
            $call.parameters.("${family}PrivateEndpoint").value | Should -Be "[equals(parameters('endpointType'), 'private')]"
            $call.parameters.("${family}PrivateEndpointSubnetResourceId").value | Should -Be "[parameters('subnetResourceId')]"
            $call.parameters.("${family}ServiceEndpointSubnetResourceIds").value | Should -Be "[variables('permittedSubnetIds')]"
        }
        $call.parameters.blobPrivateDnsZoneResourceId.value | Should -Be "[variables('blobDnsZoneId')]"
        $call.parameters.websitesPrivateDnsZoneResourceId.value | Should -Be "[variables('appDnsZoneId')]"
        $call.parameters.functionAppDelegatedSubnetResourceId.value | Should -Be "[variables('integrationSubnetId')]"
        $template.resources.keyVaultPrivateEndpoint.condition | Should -Be "[equals(parameters('endpointType'), 'private')]"
        $template.resources.keyVaultPrivateEndpoint.properties.parameters.subnetResourceId.value | Should -Be "[parameters('subnetResourceId')]"
        $template.resources.keyVault.properties.parameters.networkAcls | Should -Match "parameters\('subnetResourceId'\)"
        $template.resources.functionApp.dependsOn | Should -Contain 'keys'
        $source | Should -Match 'orchestration/functionApp/functionApp.bicep'
        $source | Should -Match 'resourceModules/web/serverfarms/deploy.bicep'
        $source | Should -Match 'resourceModules/web/sites/functions/deploy.bicep'
        foreach ($name in $call.parameters.PSObject.Properties.Name) {
            $call.template.parameters.PSObject.Properties.Name | Should -Contain $name
        }
    }
}
