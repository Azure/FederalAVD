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
    It 'supports independent service modes with unchanged private defaults' {
        $template.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
        foreach ($name in @('storagePublicNetworkAccess', 'keyVaultPublicNetworkAccess')) {
            $definition = $template.definitions[$template.parameters[$name]['$ref'].Replace('#/definitions/', '')]
            @($definition.allowedValues | Sort-Object) | Should -Be @('Disabled', 'Enabled', 'EnabledWithRestrictions')
            $template.parameters[$name].defaultValue | Should -Be 'Disabled'
        }

        $template.parameters.backupPublicNetworkAccess.allowedValues | Should -Be @('Disabled', 'Enabled')
        $template.parameters.backupPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
        $template.parameters.deployPrivateEndpoints.type | Should -Be 'bool'
        $template.parameters.deployPrivateEndpoints.defaultValue | Should -BeTrue
        foreach ($name in @('storagePrivateEndpoint', 'keyVaultPrivateEndpoint', 'backupPrivateEndpoint', 'diskPrivateEndpoint')) {
            $template.parameters[$name].defaultValue | Should -Be "[parameters('deployPrivateEndpoints')]"
        }
    }

    It 'retains flat subnet and DNS names and exposes IP and subnet allowlists' {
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
        foreach ($name in @('storageServiceEndpointSubnetResourceIds', 'keyVaultServiceEndpointSubnetResourceIds', 'storagePermittedIPs', 'keyVaultPermittedIPs')) {
            $template.parameters[$name].type | Should -Be 'array'
            $template.parameters[$name].items.type | Should -Be 'string'
            $template.parameters[$name].defaultValue.Count | Should -Be 0
        }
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
        foreach ($service in @('keyVault', 'backup', 'storage', 'disk')) {
            $source | Should -Match "requireSubnetResourceId\($($service)PrivateEndpointSubnetResourceId,"
        }
        $source | Should -Not -Match 'requireSubnetResourceId\((operations|hostPoolResources)PrivateEndpointSubnetResourceId,'
    }

    It 'forwards independent policies, allowlists and placement while retaining common placement defaults' {
        $template.resources.sharedKeyVault.properties.parameters.keyVaultPrivateEndpointSubnetResourceId.value | Should -Be "[variables('keyVaultPrivateEndpointSubnet')]"
        $template.resources.sharedFilesBackup.properties.parameters.privateEndpointSubnetResourceId.value | Should -Be "[variables('backupPrivateEndpointSubnet')]"
        $template.resources.sessionHosts.properties.parameters.vaultPrivateEndpointSubnetResourceId.value | Should -Be "[variables('backupPrivateEndpointSubnet')]"
        $template.resources.fslogix.properties.parameters.storagePrivateEndpointSubnetResourceId.value | Should -Be "[variables('storagePrivateEndpointSubnet')]"
        $template.resources.diskAccess.properties.parameters.privateEndpointSubnetResourceId.value | Should -Be "[variables('diskPrivateEndpointSubnet')]"
        foreach ($name in @('keyVault', 'backup')) {
            $template.parameters["$($name)PrivateEndpointSubnetResourceId"].defaultValue | Should -Be "[parameters('operationsPrivateEndpointSubnetResourceId')]"
        }
        foreach ($name in @('storage', 'disk')) {
            $template.parameters["$($name)PrivateEndpointSubnetResourceId"].defaultValue | Should -Be "[parameters('hostPoolResourcesPrivateEndpointSubnetResourceId')]"
        }
        $template.resources.fslogix.properties.parameters.storagePublicNetworkAccess.value | Should -Be "[parameters('storagePublicNetworkAccess')]"
        $template.resources.fslogix.properties.parameters.storagePermittedIPs.value | Should -Be "[parameters('storagePermittedIPs')]"
        $template.resources.sharedKeyVault.properties.parameters.keyVaultPublicNetworkAccess.value | Should -Be "[parameters('keyVaultPublicNetworkAccess')]"
        $template.resources.sharedKeyVault.properties.parameters.keyVaultPermittedIPs.value | Should -Be "[parameters('keyVaultPermittedIPs')]"
        $template.resources.sharedFilesBackup.properties.parameters.publicNetworkAccess.value | Should -Be "[parameters('backupPublicNetworkAccess')]"
        $template.resources.sessionHosts.properties.parameters.vaultPublicNetworkAccess.value | Should -Be "[parameters('backupPublicNetworkAccess')]"
        $template.variables.blobPrivateDnsZoneResourceId | Should -Be "[parameters('azureBlobPrivateDnsZoneResourceId')]"
        $template.resources.diskAccess.properties.parameters.blobPrivateDnsZoneResourceId.value | Should -Be "[variables('blobPrivateDnsZoneResourceId')]"
        $template.resources.fslogix.properties.parameters.storageServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('storageServiceEndpointSubnetResourceIds')]"
        $template.resources.sharedKeyVault.properties.parameters.keyVaultServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('keyVaultServiceEndpointSubnetResourceIds')]"
    }
}

Describe 'Host Pool advanced parameter-file networking' {
    It 'accepts IP-only, mixed-service and combined endpoint/firewall inputs in <Folder>' -TestCases @(
        @{ Folder = 'hostpools'; Entry = 'hostpool'; StorageEndpoint = 'storagePrivateEndpoint'; StorageSubnet = 'storagePrivateEndpointSubnetResourceId' }
        @{ Folder = 'automatedHostPools'; Entry = 'automatedHostPool'; StorageEndpoint = 'fslogixPrivateEndpoint'; StorageSubnet = 'fslogixPrivateEndpointSubnetResourceId' }
    ) {
        param($Folder, $Entry, $StorageEndpoint, $StorageSubnet)

        $entryPath = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot "deployments\$Folder\$Entry.bicep")).Replace('\', '/')
        $subnetBase = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks'
        foreach ($case in @(
            @{ Name = 'ip-only'; VaultMode = 'EnabledWithRestrictions'; BackupMode = 'Enabled'; StoragePe = $false; VaultPe = $false; BackupPe = $false; Subnets = '[]' }
            @{ Name = 'mixed'; VaultMode = 'Disabled'; BackupMode = 'Enabled'; StoragePe = $false; VaultPe = $true; BackupPe = $false; Subnets = "['$subnetBase/clients/subnets/storage']" }
            @{ Name = 'combined'; VaultMode = 'EnabledWithRestrictions'; BackupMode = 'Disabled'; StoragePe = $true; VaultPe = $false; BackupPe = $true; Subnets = "['$subnetBase/clients/subnets/storage']" }
        )) {
            $fixture = Join-Path $TestDrive "$Folder-$($case.Name).bicepparam"
            $location = if ($Folder -eq 'automatedHostPools') { "param location = 'eastus'" } else { '' }
            [IO.File]::WriteAllText($fixture, @"
using '$entryPath'
param identifier = 'advanced'
param identitySolution = 'EntraKerberos-CloudOnly'
param virtualMachineNamePrefix = 'avd'
param virtualMachineSubnetResourceId = '$subnetBase/hosts/subnets/hosts'
$location
param storagePublicNetworkAccess = 'EnabledWithRestrictions'
param keyVaultPublicNetworkAccess = '$($case.VaultMode)'
param backupPublicNetworkAccess = '$($case.BackupMode)'
param storagePermittedIPs = ['203.0.113.10']
param keyVaultPermittedIPs = ['198.51.100.10']
param storageServiceEndpointSubnetResourceIds = $($case.Subnets)
param keyVaultServiceEndpointSubnetResourceIds = []
param deployPrivateEndpoints = false
param $StorageEndpoint = $($case.StoragePe.ToString().ToLowerInvariant())
param keyVaultPrivateEndpoint = $($case.VaultPe.ToString().ToLowerInvariant())
param backupPrivateEndpoint = $($case.BackupPe.ToString().ToLowerInvariant())
param $StorageSubnet = '$subnetBase/storage/subnets/endpoints'
param keyVaultPrivateEndpointSubnetResourceId = '$subnetBase/vault/subnets/endpoints'
param backupPrivateEndpointSubnetResourceId = '$subnetBase/backup/subnets/endpoints'
param backupPrivateDnsZoneIntegration = false
"@)
            $result = @(& az bicep build-params --file $fixture --stdout 2>&1)
            if ($LASTEXITCODE) { throw "Advanced parameters failed: $Folder/$($case.Name)`n$($result -join "`n")" }
            foreach ($diagnostic in @($result | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] -and -not [string]::IsNullOrWhiteSpace("$_") })) {
                Write-Warning $diagnostic.ToString()
            }
            $json = @($result | Where-Object { $_ -is [string] }) -join "`n"
            $parameters = (($json | ConvertFrom-Json).parametersJson | ConvertFrom-Json -AsHashtable).parameters
            $parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
            $parameters.storagePublicNetworkAccess.value | Should -Be 'EnabledWithRestrictions'
            $parameters.keyVaultPublicNetworkAccess.value | Should -Be $case.VaultMode
            $parameters.backupPublicNetworkAccess.value | Should -Be $case.BackupMode
            $parameters.storagePermittedIPs.value | Should -Be @('203.0.113.10')
            $parameters.keyVaultPermittedIPs.value | Should -Be @('198.51.100.10')
            $parameters[$StorageEndpoint].value | Should -Be $case.StoragePe
            $parameters.keyVaultPrivateEndpoint.value | Should -Be $case.VaultPe
            $parameters.backupPrivateEndpoint.value | Should -Be $case.BackupPe
            $parameters[$StorageSubnet].value | Should -Be "$subnetBase/storage/subnets/endpoints"
            $parameters.keyVaultPrivateEndpointSubnetResourceId.value | Should -Be "$subnetBase/vault/subnets/endpoints"
            $parameters.backupPrivateEndpointSubnetResourceId.value | Should -Be "$subnetBase/backup/subnets/endpoints"
            $parameters.operationsPrivateEndpointSubnetResourceId | Should -BeNullOrEmpty
        }
    }
}
