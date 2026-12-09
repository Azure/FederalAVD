BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $addon = Join-Path $repoRoot 'deployments\add-ons\fslogixProfileManagement'
    $source = Get-Content (Join-Path $addon 'main.bicep') -Raw
    $template = Get-Content (Join-Path $addon 'main.json') -Raw | ConvertFrom-Json
    $form = Get-Content (Join-Path $addon 'uiFormDefinition.json') -Raw | ConvertFrom-Json
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $account = '/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/profiles/providers/Microsoft.Storage/storageAccounts/profiles'
    $subnetRoot = '/subscriptions/a/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets'
    $targets = @(@{ storageAccountResourceId = $account; fileShareNames = @('profile-containers', 'custom-profiles') })
    $fixture = Join-Path $TestDrive 'deployments\add-ons\fslogixProfileManagement\vectors.bicep'
    New-Item -ItemType Directory -Path (Split-Path $fixture -Parent) -Force | Out-Null
    foreach ($relative in @(
        'deployments\shared\data\resourceAbbreviations.json', 'deployments\shared\data\locations.json',
        'deployments\shared\modules\orchestration\naming\naming.bicep', 'deployments\shared\modules\orchestration\naming\internal.bicep',
        'deployments\shared\modules\orchestration\networking\scenarios.bicep', 'deployments\shared\modules\orchestration\networking\functions.bicep'
    )) {
        $destination = Join-Path $TestDrive $relative
        New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
        Copy-Item (Join-Path $repoRoot $relative) $destination
    }
    function Invoke-ProfileVectors([hashtable]$Overrides = @{}, [string]$Cloud = 'AzureCloud') {
        $local = ($source -split '(?m)^resource rg ')[0].Replace("targetScope = 'subscription'", "targetScope = 'local'")
        $local = $local.Replace('deployment().location', "'eastus'").Replace('subscription().subscriptionId', "'11111111-1111-1111-1111-111111111111'").Replace('environment().name', "'$Cloud'")
        $values = @{
            functionAppResourceGroupName = 'rg-fpm'; storageTargets = $targets
            functionAppDelegatedSubnetResourceId = "$subnetRoot/outbound"
            privateEndpointSubnetResourceIds = @{ storage = "$subnetRoot/storage"; functionApp = "$subnetRoot/inbound"; keyVault = "$subnetRoot/vault" }
        }
        foreach ($name in $Overrides.Keys) { $values[$name] = $Overrides[$name] }
        foreach ($name in $values.Keys) {
            $value = if ($values[$name] -is [string]) { "'$($values[$name].Replace("'", "''"))'" }
                else { "json('$((ConvertTo-Json -InputObject $values[$name] -Depth 20 -Compress).Replace("'", "''"))')" }
            $local = [regex]::Replace($local, "(?m)^(param $name \w+(?:\[\])?)[^\r\n]*", "`${1} = $value")
        }
        $local = [regex]::Replace($local, '(?m)^param ', "#disable-next-line no-unused-params`nparam ")
        [IO.File]::WriteAllText($fixture, $local + @"

output encodedResults string = base64(string({
  names: resolvedNames
  targets: normalizedTargets
  shares: targetShares
  network: resolvedNetworking
  storageAccess: storagePublicNetworkAccess
  storageSubnets: storageServiceEndpointSubnetResourceIds
  appSubnets: functionAppServiceEndpointSubnetResourceIds
  vault: resolvedKeyVaultNetworking
  vaultAccess: vaultAccess
  endpoints: [storageEndpointSubnetId, appEndpointSubnetId, vaultEndpointSubnetId]
  outbound: integrationSubnetId
  dns: [blobDnsZoneId, appDnsZoneId, vaultDnsZoneId]
  endpointPattern: naming.privateEndpointNameConv
}))
"@)
        Invoke-TestNamingVectors -TemplateFile $fixture
    }
    function New-ProfileFormFixture {
        @{
            basics = @{ scope = @{ resourceGroup = 'rg-fpm'; subscription = @{ subscriptionId = 'a' }; location = @{ name = 'eastus' } } }
            functionApp = @{
                general = @{ existingAppServicePlan = $false; appServicePlanSku = 'P0v3'; schedule = '0 0 21 * * *'; timeZone = 'UTC' }
                encryption = @{ vaultMode = 'New'; existingVault = @{ id = '/subscriptions/a/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/existing' } }
                monitoring = @{ enableMonitoring = 'disabled' }
            }
            cleanup = @{ targets = @(@{ storageAccountResourceId = $account; fileShareNames = 'profile-containers,custom-profiles' }); days = 60 }
            networking = @{
                enablePublicAccess = $false; enableVnetIntegration = $true
                inboundAccess = @{ enablePrivateEndpoint = $true; enablePrivateDNSIntegration = $false; privateEndpointSubnet = @{ id = "$subnetRoot/inbound" } }
                outboundAccess = @{ functionAppOutboundSubnet = "$subnetRoot/outbound" }
                storageServiceEndpointAccess = @{ scenario = 'Private'; enablePrivateDNSIntegration = $false; privateEndpointSubnet = @{ id = "$subnetRoot/storage" } }
                keyVaultServiceEndpointAccess = @{ scenario = 'Private'; privateEndpointSubnet = @{ id = "$subnetRoot/vault" }; privateDnsZone = '/dns/vault' }
            }
            advanced = @{ infrastructureNaming = @{ enableCustomNames = $false; enableCustomAbbreviations = $false }; tagsSection = @{ tags = @{} } }
        }
    }
}

Describe 'FSLogix Profile Management shared deployment contract' {
    It 'generates valid infrastructure names in <Cloud>' -ForEach @(
        @{ Cloud = 'AzureCloud'; Region = 'eastus' }; @{ Cloud = 'AzureUSGovernment'; Region = 'usgovvirginia' }
        @{ Cloud = 'USSec'; Region = 'usseceast' }; @{ Cloud = 'USNat'; Region = 'usnatnorth' }
    ) {
        $r = Invoke-ProfileVectors @{ location = $Region } $Cloud
        $r.names.value.functionAppName | Should -Match '^fa-avd-rg-fpm-fpm-'
        $r.names.value.storageAccountName | Should -Match '^[a-z0-9]{3,24}$'
        $r.names.value.keyVaultName.Length | Should -BeLessOrEqual 24
        $r.endpointPattern.value | Should -Match 'VNETID'
        @($r.shares.value).Count | Should -Be 2
    }

    It 'honors complete overrides and adopts existing plan/vault names' {
        $r = Invoke-ProfileVectors @{
            functionAppNameOverride = 'fa-retained'; storageAccountNameOverride = 'stretained'
            storageEncryptionIdentityNameOverride = 'id-retained'; applicationInsightsNameOverride = 'appi-retained'
            existingAppServicePlanResourceId = '/subscriptions/a/resourceGroups/plans/providers/Microsoft.Web/serverfarms/asp-adopted'
            encryptionKeyVaultResourceId = '/subscriptions/a/resourceGroups/keys/providers/Microsoft.KeyVault/vaults/kv-adopted'
            keyVaultNameOverride = 'ignored'; appServicePlanNameOverride = 'ignored'
        }
        $r.names.value.functionAppName | Should -Be 'fa-retained'
        $r.names.value.storageAccountName | Should -Be 'stretained'
        $r.names.value.storageEncryptionIdentityName | Should -Be 'id-retained'
        $r.names.value.applicationInsightsName | Should -Be 'appi-retained'
        $r.names.value.appServicePlanName | Should -Be 'asp-adopted'
        $r.names.value.keyVaultName | Should -Be 'kv-adopted'
        $r.vault.value.privateEndpoint | Should -BeFalse
    }

    It 'defaults independently to private endpoints without guessing placement or firewall rules' {
        $r = Invoke-ProfileVectors
        foreach ($service in @($r.network.value.storage,$r.network.value.functionApp,$r.vault.value)) {
            $service.publicNetworkAccess | Should -Be Disabled
            $service.privateEndpoint | Should -BeTrue
            @($service.serviceEndpointSubnetResourceIds).Count | Should -Be 0
        }
        @($r.endpoints.value) | Should -Be @("$subnetRoot/storage","$subnetRoot/inbound","$subnetRoot/vault")
        $r.outbound.value | Should -Be "$subnetRoot/outbound"
    }

    It 'requires explicit placement for each selected endpoint' -ForEach @(
        @{ Family = 'storage' }; @{ Family = 'functionApp' }; @{ Family = 'keyVault' }
    ) {
        $subnets = @{ storage = "$subnetRoot/storage"; functionApp = "$subnetRoot/inbound"; keyVault = "$subnetRoot/vault" }
        $subnets.Remove($Family)
        { Invoke-ProfileVectors @{ privateEndpointSubnetResourceIds = $subnets } } | Should -Throw "*privateEndpointSubnetResourceIds.$Family*"
    }

    It 'requires outbound integration and rejects endpoint/integration subnet reuse' {
        { Invoke-ProfileVectors @{ functionAppDelegatedSubnetResourceId = '' } } | Should -Throw '*functionAppDelegatedSubnetResourceId*'
        { Invoke-ProfileVectors @{ functionAppDelegatedSubnetResourceId = "$subnetRoot/storage" } } | Should -Throw '*separate delegated subnet*'
    }

    It 'supports public deployment with an adopted vault and ignores stale vault settings' {
        $r = Invoke-ProfileVectors @{
            infrastructureNetworkingConfig = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
            encryptionKeyVaultResourceId = '/subscriptions/a/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/existing'
            keyVaultNetworkingConfig = @{ serviceEndpointSubnetResourceIds = @('invalid-stale-subnet') }
            functionAppDelegatedSubnetResourceId = ''; privateEndpointSubnetResourceIds = @{}
            privateDnsZoneResourceIds = @{ vault = '/ignored/vault' }
        }
        @($r.endpoints.value) | Should -Be @('','','')
        @($r.dns.value) | Should -Be @('','','')
    }

    It 'requires the outbound subnet in restricted runtime Storage rules' {
        { Invoke-ProfileVectors @{
            infrastructureNetworkingConfig = @{ storage = @{ publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $false; permittedIPs = @('203.0.113.1') } }
        } } | Should -Throw '*must*include functionAppDelegatedSubnetResourceId*'
    }

    It 'rejects Function private endpoints combined with service-endpoint inbound rules' {
        { Invoke-ProfileVectors @{
            infrastructureNetworkingConfig = @{ functionApp = @{ publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $true; serviceEndpointSubnetResourceIds = @("$subnetRoot/client") } }
        } } | Should -Throw '*cannot be*combined*'
    }

    It 'rejects duplicate account targets before emitting assignments' {
        { Invoke-ProfileVectors @{ storageTargets = @($targets[0],$targets[0]) } } | Should -Throw '*Duplicate storage*account*'
    }

    It 'maps typed Portal outputs, explicit targets and hidden naming values' {
        $fixture = New-ProfileFormFixture
        foreach ($output in $form.view.outputs.parameters.PSObject.Properties) {
            $parameter = $template.parameters.($output.Name)
            $parameter | Should -Not -BeNullOrEmpty
            $value = Invoke-CuiExpression $output.Value $fixture
            while ($parameter.'$ref') { $parameter = $template.definitions.(($parameter.'$ref' -split '/')[-1]) }
            switch ($parameter.type) {
                string { $value | Should -BeOfType ([string]) }
                int { $value | Should -BeOfType ([int]) }
                array { ($value -is [array]) | Should -BeTrue }
                object { ($value -is [Collections.IDictionary]) | Should -BeTrue }
                default { throw "Unexpected type for $($output.Name): $($parameter.type)" }
            }
        }
        $outputTargets = Invoke-CuiExpression $form.view.outputs.parameters.storageTargets $fixture -PortalLambdaScope
        $outputTargets[0].fileShareNames | Should -Be @('profile-containers','custom-profiles')
        foreach ($name in @('functionAppNameOverride','storageAccountNameOverride','keyVaultNameOverride')) {
            Invoke-CuiExpression $form.view.outputs.parameters.$name $fixture | Should -Be ''
        }
        $fixture.functionApp.encryption.vaultMode = 'Existing'
        $config = Invoke-CuiExpression $form.view.outputs.parameters.keyVaultNetworkingConfig $fixture
        $config.Count | Should -Be 0
        $endpoints = Invoke-CuiExpression $form.view.outputs.parameters.privateEndpointSubnetResourceIds $fixture
        $endpoints.keyVault | Should -Be ''
        $endpoints.storage | Should -Be "$subnetRoot/storage"
        $endpoints.functionApp | Should -Be "$subnetRoot/inbound"
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'subscriptionIds'
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'fileShareName'
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'endpointType'
    }

    It 'scopes Reader to accounts and file-data permissions to selected shares, never subscriptions' {
        $reader = $template.resources.roleAssignmentReader.properties.template.resources.roleAssignment
        $reader.scope | Should -Match "resourceId\('Microsoft.Storage/storageAccounts'"
        $data = $template.resources.roleAssignmentStorageFileDataPrivilegedContributor.properties.template.resources.roleAssignment
        $data.scope | Should -Match 'Microsoft.Storage/storageAccounts/fileServices/shares'
        $template.resources.function.dependsOn | Should -Contain 'roleAssignmentReader'
        $template.resources.function.dependsOn | Should -Contain 'roleAssignmentStorageFileDataPrivilegedContributor'
        ($template.resources.functionApp.properties.parameters.functionAppAppSettings.value | Where-Object name -eq StorageTargets).value |
            Should -Be "[string(variables('normalizedTargets'))]"
    }

    It 'keeps vault-only private and restricted selections usable without outbound integration' {
        $fixture = New-ProfileFormFixture
        $fixture.networking.enableVnetIntegration = $false
        $network = $form.view.properties.steps | Where-Object name -eq networking
        $selection = $network.elements | Where-Object name -eq virtualNetworkSelection
        Invoke-CuiExpression $selection.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $selection.elements[0].visible $fixture | Should -BeTrue
        Invoke-CuiExpression ($network.elements | Where-Object name -eq virtualNetworksApi).condition $fixture | Should -BeTrue
        $fixture.networking.keyVaultServiceEndpointAccess.scenario = 'Restricted'
        Invoke-CuiExpression ($network.elements | Where-Object name -eq serviceEndpointVirtualNetworksApi).condition $fixture | Should -BeTrue
        $fixture.functionApp.encryption.vaultMode = 'Existing'
        Invoke-CuiExpression $selection.visible $fixture | Should -BeFalse
        Invoke-CuiExpression ($network.elements | Where-Object name -eq serviceEndpointVirtualNetworksApi).condition $fixture | Should -BeFalse
    }

    It 'gates network APIs on cold load and inventories only delegated outbound candidates' {
        $network = $form.view.properties.steps | Where-Object name -eq networking
        foreach ($name in @('virtualNetworksApi','serviceEndpointVirtualNetworksApi','subnetsApi')) {
            Invoke-CuiExpression ($network.elements | Where-Object name -eq $name).condition @{} | Should -BeFalse
        }
        $fixture = New-ProfileFormFixture
        $fixture.networking.subnetsApi = @{ value = @(
            @{ name='none'; id='none'; properties=@{} }
            @{ name='other'; id='other'; properties=@{delegations=@(@{properties=@{serviceName='Microsoft.Sql/managedInstances'}})} }
            @{ name='web'; id='web'; properties=@{delegations=@(@{properties=@{serviceName='Microsoft.Sql/managedInstances'}},@{properties=@{serviceName='microsoft.web/SERVERFARMS'}})} }
        ) }
        $control = ($network.elements | Where-Object name -eq outboundAccess).elements | Where-Object name -eq functionAppOutboundSubnet
        $options = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
        @($options).Count | Should -Be 1
        $options[0].value | Should -Be web
    }
}
