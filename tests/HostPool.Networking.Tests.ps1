BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $template = Get-Content (Join-Path $repoRoot 'deployments\hostpools\hostpool.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $source = Get-Content (Join-Path $repoRoot 'deployments\hostpools\hostpool.bicep') -Raw
    $fixtureDirectory = Join-Path $PSScriptRoot '.hostpool-networking-test-fixtures'
    New-Item $fixtureDirectory -ItemType Directory -Force | Out-Null
    $modulePath = [IO.Path]::GetRelativePath($fixtureDirectory, (Join-Path $repoRoot 'deployments\shared\modules\orchestration\networking\scenarios.bicep')).Replace('\', '/')
    function Invoke-RequiredSubnetVector([string]$Expression) {
        $fixture = Join-Path $fixtureDirectory 'required-subnet.bicep'
        [IO.File]::WriteAllText($fixture, @"
targetScope = 'local'
import { requireSubnetResourceId } from '$modulePath'
output encodedResults string = base64(string({ results: $Expression }))
"@)
        (Invoke-TestNamingVectors -TemplateFile $fixture).results.value
    }
}

AfterAll {
    if (Test-Path $fixtureDirectory) { Remove-Item $fixtureDirectory -Recurse -Force }
}

Describe 'Standard host-pool flat networking contract' {
    It 'supports only explicit Private and Public PaaS modes with secure defaults' {
        $template.parameters.paasPublicNetworkAccess.type | Should -Be 'string'
        $template.parameters.paasPublicNetworkAccess.allowedValues | Should -Be @('Disabled', 'Enabled')
        $template.parameters.paasPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
        $template.parameters.deployPrivateEndpoints.type | Should -Be 'bool'
        $template.parameters.deployPrivateEndpoints.defaultValue | Should -BeTrue
    }

    It 'restores supported flat subnet and DNS parameter names without old root shapes or allowlists' {
        foreach ($name in @(
            'operationsPrivateEndpointSubnetResourceId', 'hostPoolResourcesPrivateEndpointSubnetResourceId',
            'hostpoolPrivateEndpointSubnetResourceId', 'workspaceFeedPrivateEndpointSubnetResourceId',
            'globalFeedPrivateEndpointSubnetResourceId', 'azureBackupPrivateDnsZoneResourceId',
            'azureBlobPrivateDnsZoneResourceId', 'azureFilesPrivateDnsZoneResourceId',
            'azureKeyVaultPrivateDnsZoneResourceId', 'azureQueuePrivateDnsZoneResourceId',
            'avdPrivateDnsZoneResourceId', 'globalFeedPrivateDnsZoneResourceId'
        )) {
            $template.parameters[$name].type | Should -Be 'string'
            $template.parameters[$name].defaultValue | Should -Be ''
        }
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
            $template.parameters.ContainsKey($name) | Should -BeFalse
        }
        @($template.parameters.Keys | Where-Object { $_ -match 'PermittedIPs|ServiceEndpointSubnet|storagePublicNetworkAccess|keyVaultPublicNetworkAccess' }).Count | Should -Be 0
        $source | Should -Not -Match 'resolvePaasNetworking|resolvePaasPrivateEndpointSubnets|resolveAvdPrivateEndpointSubnets'
    }

    It 'requires explicit placement only for active consumers and never falls back to the VM subnet' {
        $id = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/paas/subnets/endpoints'
        $vectors = Invoke-RequiredSubnetVector "{ active: requireSubnetResourceId('$id', true, 'test'), adopted: requireSubnetResourceId('', false, 'test'), inactiveStale: requireSubnetResourceId('/subnets/stale', false, 'test') }"
        $vectors.active | Should -Be $id
        $vectors.adopted | Should -Be ''
        $vectors.inactiveStale | Should -Be ''
        { Invoke-RequiredSubnetVector "requireSubnetResourceId('', true, 'test')" } | Should -Throw
        { Invoke-RequiredSubnetVector "requireSubnetResourceId('/subnets/incomplete', true, 'test')" } | Should -Throw
        (Invoke-RequiredSubnetVector "requireSubnetResourceId(' $id ', true, 'test')") | Should -Be $id
        $source | Should -Match 'requireSubnetResourceId\(operationsPrivateEndpointSubnetResourceId,'
        $source | Should -Match 'requireSubnetResourceId\(hostPoolResourcesPrivateEndpointSubnetResourceId,'
    }

    It 'uses common operations placement for new vaults while Disk and Storage share resources placement' {
        $template.resources.sharedKeyVaults.properties.parameters.keyVaultPrivateEndpointSubnetResourceId.value | Should -Be "[variables('operationsPrivateEndpointSubnet')]"
        $template.resources.sharedFilesBackup.properties.parameters.privateEndpointSubnetResourceId.value | Should -Be "[variables('operationsPrivateEndpointSubnet')]"
        $template.resources.fslogix.properties.parameters.storagePrivateEndpointSubnetResourceId.value | Should -Be "[variables('hostPoolResourcesPrivateEndpointSubnet')]"
        $template.variables.blobPrivateDnsZoneResourceId | Should -Be "[parameters('azureBlobPrivateDnsZoneResourceId')]"
        $template.resources.diskAccess.properties.parameters.blobPrivateDnsZoneResourceId.value | Should -Be "[variables('blobPrivateDnsZoneResourceId')]"
        $source | Should -Not -Match 'permittedIPs:|storagePermittedIPs:|keyVaultPermittedIPs:|serviceEndpointSubnetResourceIds:|storageServiceEndpointSubnetResourceIds:|keyVaultServiceEndpointSubnetResourceIds:'
    }
}
