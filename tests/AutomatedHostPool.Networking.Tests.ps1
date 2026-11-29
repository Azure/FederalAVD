BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $template = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $source = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep') -Raw
    $form = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
}

Describe 'Automated host-pool flat networking contract' {
    It 'defaults to private endpoints and rejects Restricted access and removed root objects' {
        $template.parameters.paasPublicNetworkAccess.allowedValues | Should -Be @('Disabled', 'Enabled')
        $template.parameters.paasPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
        $template.parameters.deployPrivateEndpoints.type | Should -Be 'bool'
        $template.parameters.deployPrivateEndpoints.defaultValue | Should -BeTrue
        $template.parameters.fslogixPrivateEndpoint.type | Should -Be 'bool'
        $template.parameters.fslogixPrivateEndpoint.defaultValue | Should -BeTrue
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
            $template.parameters.ContainsKey($name) | Should -BeFalse
            $form.view.outputs.parameters.ContainsKey($name) | Should -BeFalse
        }
        @($template.parameters.Keys | Where-Object { $_ -match 'PermittedIPs|ServiceEndpointSubnet' }).Count | Should -Be 0
        $source | Should -Not -Match 'resolvePaasNetworking|resolvePaasPrivateEndpointSubnets|resolveAvdPrivateEndpointSubnets'
    }

    It 'supports flat namespace and independent AVD placement parameters' {
        foreach ($name in @(
            'operationsPrivateEndpointSubnetResourceId', 'fslogixPrivateEndpointSubnetResourceId',
            'hostPoolPrivateEndpointSubnetResourceId', 'workspaceFeedPrivateEndpointSubnetResourceId',
            'globalFeedPrivateEndpointSubnetResourceId', 'azureBackupPrivateDnsZoneResourceId',
            'azureBlobPrivateDnsZoneResourceId', 'azureFilePrivateDnsZoneResourceId',
            'azureKeyVaultPrivateDnsZoneResourceId', 'azureQueuePrivateDnsZoneResourceId',
            'avdPrivateDnsZoneResourceId', 'globalFeedPrivateDnsZoneResourceId'
        )) {
            $template.parameters[$name].type | Should -Be 'string'
            $template.parameters[$name].defaultValue | Should -Be ''
            $form.view.outputs.parameters.ContainsKey($name) | Should -BeTrue
        }
        $template.parameters.disableManagedDiskPublicNetworkAccess.defaultValue | Should -BeTrue
    }

    It 'requires FSLogix placement explicitly without a session-host subnet fallback' {
        $source | Should -Match 'requireSubnetResourceId\(fslogixPrivateEndpointSubnetResourceId,'
        $source | Should -Not -Match 'empty\(fslogixPrivateEndpointSubnetResourceId\)\s*\?\s*subnetResourceId'
        $template.resources.fslogixStorage.properties.parameters.storagePrivateEndpointSubnetResourceId.value | Should -Be "[variables('fslogixPrivateEndpointSubnet')]"
        $template.resources.sharedKeyVaults.properties.parameters.keyVaultPrivateEndpointSubnetResourceId.value | Should -Be "[variables('operationsPrivateEndpointSubnet')]"
        $template.resources.sharedFilesBackup.properties.parameters.privateEndpointSubnetResourceId.value | Should -Be "[variables('operationsPrivateEndpointSubnet')]"
        $template.resources.sharedFilesBackup.properties.parameters.publicNetworkAccess.value | Should -Be "[parameters('paasPublicNetworkAccess')]"
        $template.resources.sharedFilesBackup.properties.parameters.privateEndpoint.value | Should -Be "[variables('backupPrivateEndpoint')]"
        $source | Should -Match 'var backupPrivateEndpoint = deploySharedFilesBackup && deployPrivateEndpoints'
    }

    It 'omits allowlists at module calls so native module defaults remain authoritative' {
        $source | Should -Not -Match 'permittedIPs:|storagePermittedIPs:|keyVaultPermittedIPs:|serviceEndpointSubnetResourceIds:|storageServiceEndpointSubnetResourceIds:|keyVaultServiceEndpointSubnetResourceIds:'
        foreach ($module in @('fslogixStorage', 'sharedKeyVaults')) {
            @($template.resources[$module].properties.parameters.Keys | Where-Object { $_ -match 'PermittedIPs|ServiceEndpointSubnet' }).Count | Should -Be 0
        }
    }
}
