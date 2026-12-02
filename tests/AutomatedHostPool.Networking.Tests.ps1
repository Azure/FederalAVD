BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $template = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $source = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep') -Raw
    $form = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
}

Describe 'Automated host-pool flat networking contract' {
    It 'defaults to private endpoints, accepts Restricted and rejects removed root objects' {
        $template.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
        $form.view.outputs.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
        foreach ($name in @('storagePublicNetworkAccess', 'keyVaultPublicNetworkAccess')) {
            $definition = $template.definitions[$template.parameters[$name]['$ref'].Replace('#/definitions/', '')]
            @($definition.allowedValues | Sort-Object) | Should -Be @('Disabled', 'Enabled', 'EnabledWithRestrictions')
            $template.parameters[$name].defaultValue | Should -Be 'Disabled'
        }
        $template.parameters.backupPublicNetworkAccess.allowedValues | Should -Be @('Disabled', 'Enabled')
        $template.parameters.backupPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
        $template.parameters.deployPrivateEndpoints.type | Should -Be 'bool'
        $template.parameters.deployPrivateEndpoints.defaultValue | Should -BeTrue
        $template.parameters.fslogixPrivateEndpoint.type | Should -Be 'bool'
        $template.parameters.fslogixPrivateEndpoint.defaultValue | Should -BeTrue
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
            $template.parameters.ContainsKey($name) | Should -BeFalse
            $form.view.outputs.parameters.ContainsKey($name) | Should -BeFalse
        }
        foreach ($name in @('keyVaultPrivateEndpoint', 'backupPrivateEndpoint')) {
            $template.parameters[$name].defaultValue | Should -Be "[parameters('deployPrivateEndpoints')]"
            $template.parameters["$($name)SubnetResourceId"].defaultValue | Should -Be "[parameters('operationsPrivateEndpointSubnetResourceId')]"
        }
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
        $template.resources.sharedKeyVaults.properties.parameters.keyVaultPrivateEndpointSubnetResourceId.value | Should -Be "[variables('keyVaultPrivateEndpointSubnet')]"
        $template.resources.sharedFilesBackup.properties.parameters.privateEndpointSubnetResourceId.value | Should -Be "[variables('backupPrivateEndpointSubnet')]"
        $template.resources.sharedFilesBackup.properties.parameters.publicNetworkAccess.value | Should -Be "[parameters('backupPublicNetworkAccess')]"
        $template.resources.sharedFilesBackup.properties.parameters.privateEndpoint.value | Should -Be "[variables('effectiveBackupPrivateEndpoint')]"
        $source | Should -Match 'var effectiveBackupPrivateEndpoint = deploySharedFilesBackup && backupPrivateEndpoint'
        $source | Should -Match 'var effectiveKeyVaultPrivateEndpoint = deploySharedKeyVaults && keyVaultPrivateEndpoint'
        $source | Should -Not -Match 'requireSubnetResourceId\(operationsPrivateEndpointSubnetResourceId,'
    }

    It 'forwards independent service policies and IP/subnet allowlists without inferred subnets' {
        foreach ($name in @('storageServiceEndpointSubnetResourceIds', 'keyVaultServiceEndpointSubnetResourceIds', 'storagePermittedIPs', 'keyVaultPermittedIPs')) {
            $template.parameters[$name].type | Should -Be 'array'
            $template.parameters[$name].items.type | Should -Be 'string'
            $template.parameters[$name].defaultValue.Count | Should -Be 0
        }
        $template.resources.fslogixStorage.properties.parameters.storageServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('storageServiceEndpointSubnetResourceIds')]"
        $template.resources.sharedKeyVaults.properties.parameters.keyVaultServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('keyVaultServiceEndpointSubnetResourceIds')]"
        $template.resources.fslogixStorage.properties.parameters.storagePublicNetworkAccess.value | Should -Be "[parameters('storagePublicNetworkAccess')]"
        $template.resources.fslogixStorage.properties.parameters.storagePermittedIPs.value | Should -Be "[parameters('storagePermittedIPs')]"
        $template.resources.sharedKeyVaults.properties.parameters.keyVaultPublicNetworkAccess.value | Should -Be "[parameters('keyVaultPublicNetworkAccess')]"
        $template.resources.sharedKeyVaults.properties.parameters.keyVaultPermittedIPs.value | Should -Be "[parameters('keyVaultPermittedIPs')]"
    }
}
