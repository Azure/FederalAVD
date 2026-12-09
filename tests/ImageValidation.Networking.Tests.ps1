BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $source = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\imageValidation\main.bicep') -Raw
    $vmSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/validation'
    $integrationSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/integration'
    $endpointSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/endpoints'
    $clientSubnet = '/subscriptions/a/resourceGroups/clients/providers/Microsoft.Network/virtualNetworks/clients/subnets/client'
    $fixture = Join-Path $TestDrive 'deployments\add-ons\imageValidation\networking.bicep'
    New-Item -ItemType Directory -Path (Split-Path -Parent $fixture) -Force | Out-Null
    foreach ($file in @('scenarios.bicep', 'functions.bicep')) {
        $relative = "deployments\shared\modules\orchestration\networking\$file"
        $destination = Join-Path $TestDrive $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot $relative) -Destination $destination
    }

    function Invoke-ImageValidationNetworking([hashtable]$Overrides = @{}) {
        $local = ($source -split '(?m)^resource rg ')[0].Replace("targetScope = 'subscription'", "targetScope = 'local'")
        $local = [regex]::Replace($local, '(?m)^import .*artifactCustomizationType.*\r?\n', '')
        $local = [regex]::Replace($local, '(?m)^import .*functionAppNames.*\r?\n', '')
        $local = $local.Replace('param virtualMachineCustomizations artifactCustomizationType[]', 'param virtualMachineCustomizations array')
        $local = $local.Replace('param namingConvention namingConventionConfig', 'param namingConvention object')
        $local = [regex]::Replace($local, '(?s)var applicationIdentifier = .*?(?=var resolvedNetworking)', '')
        $local = [regex]::Replace($local, '(?m)^param (\w+) string\r?$', 'param $1 string = ''test''')
        $local = $local.Replace('deployment().location', "'eastus'")
        $values = @{
            virtualMachineSubnetResourceId = $vmSubnet; privateIPAddress = '10.0.0.4'
            functionAppDelegatedSubnetResourceId = $integrationSubnet
            privateEndpointSubnetResourceIds = @{ storage = $endpointSubnet; functionApp = $endpointSubnet }
        }
        foreach ($name in $Overrides.Keys) { $values[$name] = $Overrides[$name] }
        foreach ($name in $values.Keys) {
            $value = if ($values[$name] -is [string]) {
                "'$($values[$name].Replace("'", "''"))'"
            } else {
                "json('$(($values[$name] | ConvertTo-Json -Depth 20 -Compress).Replace("'", "''"))')"
            }
            $local = [regex]::Replace($local, "(?m)^(param $name \w+)[^\r\n]*", "`${1} = $value")
        }
        $local = [regex]::Replace($local, '(?m)^param ', "#disable-next-line no-unused-params`nparam ")
        [IO.File]::WriteAllText($fixture, $local + @"

output encodedResults string = base64(string({
  app: resolvedNetworking
  vault: resolvedKeyVaultNetworking
  vaultAccess: keyVaultNetworkAccess
  vaultAcls: keyVaultNetworkAcls
  vmSubnet: virtualMachineSubnetResourceId
  outboundSubnet: integrationSubnetId
  endpointSubnet: storagePrivateEndpointSubnetResourceId
  appEndpointSubnet: functionAppPrivateEndpointSubnetResourceId
  storageAccess: storagePublicNetworkAccess
  appSubnets: functionAppServiceEndpointSubnetResourceIds
  storageSubnets: storageServiceEndpointSubnetResourceIds
  dns: [blobDnsZoneId, appDnsZoneId, vaultDnsZoneId]
  integrityMonitoring: integrityMonitoringValidation
  reusedVault: reuseEncryptionKeyVault
}))
"@)
        Invoke-TestNamingVectors -TemplateFile $fixture
    }
}

Describe 'Image Validation independent SQM-style networking' {
    It 'places Storage/vault and Function endpoints independently as SQM does' {
        $result = Invoke-ImageValidationNetworking @{
            privateEndpointSubnetResourceIds = @{storage=$endpointSubnet;functionApp=$clientSubnet}
        }
        $result.endpointSubnet.value | Should -Be $endpointSubnet.ToLowerInvariant()
        $result.appEndpointSubnet.value | Should -Be $clientSubnet.ToLowerInvariant()
    }

    It 'rejects sharing outbound integration with the <Slot> endpoint subnet' -ForEach @(
        @{Slot='storage'}; @{Slot='functionApp'}
    ) {
        $endpoints = @{storage=$endpointSubnet;functionApp=$endpointSubnet}
        $endpoints[$Slot] = $integrationSubnet
        { Invoke-ImageValidationNetworking @{
            privateEndpointSubnetResourceIds = $endpoints
        } } | Should -Throw '*separate delegated subnet*'
    }

    It 'rejects Function service-endpoint access restrictions combined with a Function private endpoint' {
        { Invoke-ImageValidationNetworking @{
            functionAppNetworkingConfig = @{functionApp=@{
                publicNetworkAccess='EnabledWithRestrictions';privateEndpoint=$true
                serviceEndpointSubnetResourceIds=@($clientSubnet)
            }}
        } } | Should -Throw '*service-endpoint access restrictions cannot be*combined*'
    }

    It 'rejects disabled public runtime Storage without a private endpoint' {
        { Invoke-ImageValidationNetworking @{
            functionAppNetworkingConfig = @{storage=@{publicNetworkAccess='Disabled';privateEndpoint=$false}}
        } } | Should -Throw '*requires storage private endpoints*'
    }

    It 'ignores adopted-vault policies, DNS and endpoint requirements while preserving other service settings' {
        $result = Invoke-ImageValidationNetworking @{
            encryptionKeyVaultResourceId = '/subscriptions/security/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/existing-enc'
            functionAppNetworkingConfig = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
            keyVaultNetworkingConfig = @{
                publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $true
                serviceEndpointSubnetResourceIds = @('stale-invalid-subnet')
            }
            privateDnsZoneResourceIds = @{ vault = '/stale/vault-zone' }
            privateEndpointSubnetResourceIds = @{}
            functionAppDelegatedSubnetResourceId = ''
        }
        $result.reusedVault.value | Should -BeTrue
        $result.vault.value.privateEndpoint | Should -BeFalse
        @($result.vaultAcls.value.virtualNetworkRules).Count | Should -Be 0
        $result.endpointSubnet.value | Should -Be ''
        @($result.dns.value) | Should -Be @('', '', '')
        $result.app.value.storage.publicNetworkAccess | Should -Be 'Enabled'
        $result.app.value.functionApp.publicNetworkAccess | Should -Be 'Enabled'
    }

    It 'defaults every created service to private endpoints with disabled public access and separate subnet ownership' {
        $result = Invoke-ImageValidationNetworking
        foreach ($service in @($result.app.value.storage, $result.app.value.functionApp, $result.vault.value)) {
            $service.publicNetworkAccess | Should -Be 'Disabled'
            $service.privateEndpoint | Should -BeTrue
            @($service.permittedIPs).Count | Should -Be 0
            @($service.serviceEndpointSubnetResourceIds).Count | Should -Be 0
        }
        $result.vmSubnet.value | Should -Be $vmSubnet
        $result.outboundSubnet.value | Should -Be $integrationSubnet
        $result.endpointSubnet.value | Should -Be $endpointSubnet.ToLowerInvariant()
        $result.vaultAccess.value.publicNetworkAccess | Should -Be 'Disabled'
        $result.vaultAcls.value.defaultAction | Should -Be 'Deny'
        $result.vaultAcls.value.bypass | Should -Be 'AzureServices'
        @($result.dns.value) | Should -Be @('', '', '')
    }

    It 'does not infer endpoint placement from the VM or outbound subnet when only <Family> needs an endpoint' -ForEach @(
        @{ Family = 'storage' }; @{ Family = 'functionApp' }; @{ Family = 'keyVault' }
    ) {
        $config = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
        $vault = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
        if ($Family -eq 'keyVault') { $vault.privateEndpoint = $true }
        else { $config[$Family] = @{ privateEndpoint = $true } }
        $slot = if ($Family -eq 'functionApp') { 'functionApp' } else { 'storage' }
        {
            Invoke-ImageValidationNetworking @{
                functionAppNetworkingConfig = $config; keyVaultNetworkingConfig = $vault
                privateEndpointSubnetResourceIds = @{}
            }
        } | Should -Throw "*privateEndpointSubnetResourceIds.$slot*"
    }

    It 'requires outbound integration for private runtime Storage independently of Function App inbound access' {
        {
            Invoke-ImageValidationNetworking @{
                functionAppNetworkingConfig = @{ functionApp = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false } }
                functionAppDelegatedSubnetResourceId = ''
            }
        } | Should -Throw '*functionAppDelegatedSubnetResourceId is required*'
    }

    It 'allows public services without any endpoint, outbound integration, or DNS selection' {
        $result = Invoke-ImageValidationNetworking @{
            functionAppNetworkingConfig = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
            keyVaultNetworkingConfig = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
            functionAppDelegatedSubnetResourceId = ''; privateEndpointSubnetResourceIds = @{}
            privateDnsZoneResourceIds = @{ blob = '/ignored/blob'; websites = '/ignored/websites'; vault = '/ignored/vault' }
        }
        $result.outboundSubnet.value | Should -Be ''
        $result.endpointSubnet.value | Should -Be ''
        $result.vaultAccess.value.publicNetworkAccess | Should -Be 'Enabled'
        $result.vaultAcls.value.defaultAction | Should -Be 'Allow'
        @($result.dns.value) | Should -Be @('', '', '')
        $result.vmSubnet.value | Should -Be $vmSubnet
    }

    It 'keeps per-service allowlists independent and requires the outbound subnet in restricted runtime Storage' {
        $result = Invoke-ImageValidationNetworking @{
            functionAppNetworkingConfig = @{
                publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $false
                storage = @{ permittedIPs = @('203.0.113.1'); serviceEndpointSubnetResourceIds = @($integrationSubnet) }
                functionApp = @{ permittedIPs = @('203.0.113.2'); serviceEndpointSubnetResourceIds = @($clientSubnet) }
            }
            keyVaultNetworkingConfig = @{
                publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $false
                permittedIPs = @('203.0.113.3'); serviceEndpointSubnetResourceIds = @($vmSubnet, $vmSubnet.ToUpperInvariant())
            }
            privateEndpointSubnetResourceIds = @{}
        }
        @($result.app.value.storage.permittedIPs) | Should -Be @('203.0.113.1')
        @($result.app.value.functionApp.permittedIPs) | Should -Be @('203.0.113.2')
        @($result.vaultAcls.value.ipRules.value) | Should -Be @('203.0.113.3')
        $result.vaultAcls.value.ipRules[0].PSObject.Properties.Name | Should -Be @('value')
        @($result.storageSubnets.value) | Should -Be @($integrationSubnet)
        @($result.app.value.functionApp.serviceEndpointSubnetResourceIds) | Should -Be @($clientSubnet)
        @($result.vaultAcls.value.virtualNetworkRules.id) | Should -Be @($vmSubnet.ToLowerInvariant())
        $result.vaultAcls.value.defaultAction | Should -Be 'Deny'
    }

    It 'rejects restricted <Family> access without any explicit rule or private endpoint' -ForEach @(
        @{ Family = 'storage' }; @{ Family = 'functionApp' }; @{ Family = 'keyVault' }
    ) {
        $overrides = @{}
        if ($Family -eq 'keyVault') {
            $overrides.keyVaultNetworkingConfig = @{ publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $false }
        } else {
            $overrides.functionAppNetworkingConfig = @{ $Family = @{ publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $false } }
        }
        { Invoke-ImageValidationNetworking $overrides } | Should -Throw '*restricted*requires*'
    }

    It 'rejects a restricted runtime Storage allowlist that omits its configured outbound subnet' {
        {
            Invoke-ImageValidationNetworking @{
                functionAppNetworkingConfig = @{
                    storage = @{
                        publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $false
                        permittedIPs = @('203.0.113.1'); serviceEndpointSubnetResourceIds = @($clientSubnet)
                    }
                }
            }
        } | Should -Throw '*must*include functionAppDelegatedSubnetResourceId*'
    }

    It 'supports mixed public/endpoint settings and includes DNS only for the selected service endpoints' {
        $result = Invoke-ImageValidationNetworking @{
            functionAppNetworkingConfig = @{
                storage = @{ publicNetworkAccess = 'Enabled'; privateEndpoint = $false }
                functionApp = @{ publicNetworkAccess = 'Disabled'; privateEndpoint = $true }
            }
            keyVaultNetworkingConfig = @{ publicNetworkAccess = 'EnabledWithRestrictions'; privateEndpoint = $true }
            functionAppDelegatedSubnetResourceId = ''
            privateDnsZoneResourceIds = @{ blob = '/ignored/blob'; websites = '/dns/websites'; vault = '/dns/vault' }
        }
        $result.outboundSubnet.value | Should -Be ''
        @($result.dns.value) | Should -Be @('', '/dns/websites', '/dns/vault')
        $result.vaultAccess.value.publicNetworkAccess | Should -Be 'Enabled'
        $result.vaultAcls.value.defaultAction | Should -Be 'Deny'
    }

    It 'rejects incomplete endpoint and vault service-endpoint subnet IDs' {
        { Invoke-ImageValidationNetworking @{ privateEndpointSubnetResourceIds = @{ storage = '/bad/subnet' } } } |
            Should -Throw '*complete*subnet*'
        { Invoke-ImageValidationNetworking @{ keyVaultNetworkingConfig = @{ serviceEndpointSubnetResourceIds = @('/bad/subnet') } } } |
            Should -Throw '*complete*subnet*'
    }
}
