BeforeDiscovery {
    $solutionCases = @(
        @{ Name = 'Image Management'; Folder = 'imageManagement'; Entry = 'imageManagement'; Step = 'storageAccounts'; Family = 'storage'; Count = 20 }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
}

Describe 'Flat networking scenarios in <Name>' -ForEach $solutionCases {
    BeforeAll {
        $directory = Join-Path $repoRoot "deployments\$Folder"
        $template = Get-Content (Join-Path $directory "$Entry.json") -Raw | ConvertFrom-Json -Depth 100
        $form = Get-Content (Join-Path $directory 'uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $outputs = $form.view.outputs.parameters
        $networkStep = $form.view.properties.steps | Where-Object name -eq $Step
        $sections = @{}
        foreach ($section in $networkStep.elements) { $sections[$section.name] = $section }
        function Get-SolutionSchema($Schema) {
            if ($Schema.'$ref') { return $template.definitions.($Schema.'$ref'.Replace('#/definitions/', '')) }
            return $Schema
        }
    }

    BeforeEach {
        $fixture = @{}
        Set-CuiValue $fixture "steps('$Step').paasConnectivity.scenario" 'Private'
        foreach ($pair in @(
            @{ Reference = "steps('storageAccounts').deployArtifactsStorageAccount"; Value = $true }
            @{ Reference = "steps('basics').deploymentPattern"; Value = 'Custom' }
            @{ Reference = "steps('storageAccounts').deployBuildLogsStorageAccount"; Value = $true }
            @{ Reference = "steps('basics').resources.deploySecretsKeyVault"; Value = $true }
            @{ Reference = "steps('basics').resources.deployEncryptionKeyVault"; Value = $true }
            @{ Reference = "steps('basics').resources.deployFSLogixBackupVault"; Value = $false }
            @{ Reference = "steps('operations').backupNetworking.backupConnectivity"; Value = '' }
            @{ Reference = "steps('operations').backupNetworking.backupPrivateEndpoint"; Value = $false }
            @{ Reference = "steps('operations').backupNetworking.backupPublicNetworkAccess"; Value = 'Enabled' }
            @{ Reference = "steps('operations').privateDnsSection.enablePrivateDNSIntegration"; Value = $true }
            @{ Reference = "steps('operations').privateDnsSection.backupPrivateDnsZone"; Value = '/dns/backup' }
            @{ Reference = "steps('operations').privateDnsSection.blobPrivateDnsZone"; Value = '/dns/blob' }
            @{ Reference = "steps('operations').privateDnsSection.queuePrivateDnsZone"; Value = '/dns/queue' }
            @{ Reference = "steps('basics').resources.manageWorkspace"; Value = $false }
            @{ Reference = "steps('avdControlPlane').workspaceFeedEndpoint.manageFeedEndpoint"; Value = $false }
            @{ Reference = "steps('basics').resources.manageGlobalWorkspace"; Value = $false }
            @{ Reference = "steps('avdControlPlane').privateDns.enablePrivateDNSIntegration"; Value = $true }
            @{ Reference = "steps('avdControlPlane').privateDns.reuseFeedPrivateDnsZoneForGlobalFeed"; Value = $false }
            @{ Reference = "steps('avdControlPlane').privateDns.feedPrivateDnsZone.id"; Value = '/dns/feed' }
            @{ Reference = "steps('avdControlPlane').privateDns.globalPrivateDnsZone.id"; Value = '/dns/global' }
            @{ Reference = "steps('privateNetworking').privateEndpointSubnets.subnet.id"; Value = '/placement/shared' }
            @{ Reference = "steps('storageAccounts').storagePrivateNetworking.privateEndpointSubnet.id"; Value = '/placement/shared' }
        )) { Set-CuiValue $fixture $pair.Reference $pair.Value }
        Set-CuiValue $fixture "steps('$Step').${Family}PublicNetworking.${Family}PublicNetworkAccess" 'Enabled'
        Set-CuiValue $fixture "steps('$Step').${Family}PrivateNetworking.${Family}PrivateEndpoint" $false
        Set-CuiValue $fixture "steps('$Step').${Family}PrivateNetworking.enablePrivateDNSIntegration" $true
        $zoneName = if ($Family -eq 'storage') { 'blob' } else { 'vault' }
        Set-CuiValue $fixture "steps('$Step').${Family}PrivateNetworking.${zoneName}PrivateDnsZone" "/dns/$zoneName"
        Set-CuiValue $fixture "steps('$Step').${Family}ServiceEndpointAccess.${Family}PermittedIPs" @(@{ ipAddress = '203.0.113.10' })
        Set-CuiValue $fixture "steps('$Step').${Family}ServiceEndpointAccess.${Family}ServiceEndpointSubnets" @('/allowlist/source', '')
    }

    It 'preserves the main flat contract and CLI defaults while the Portal defaults to Private' {
        @($template.parameters.PSObject.Properties).Count | Should -Be $Count
        $topology = Get-SolutionSchema $template.parameters.storageNetworkAccess
        $topology.type | Should -Be 'string'
        @($topology.allowedValues | Sort-Object) | Should -Be @('PrivateEndpoint', 'PublicEndpoint', 'ServiceEndpoint')
        $template.parameters.storageNetworkAccess.defaultValue | Should -Be 'PublicEndpoint'
        $mode = Get-SolutionSchema $template.parameters.paasPublicNetworkAccess
        $mode.type | Should -Be 'string'
        @($mode.allowedValues | Sort-Object) | Should -Be @('Auto', 'Disabled', 'Enabled', 'EnabledWithRestrictions')
        $template.parameters.paasPublicNetworkAccess.defaultValue | Should -Be 'Auto'
        foreach ($name in @('storagePermittedIPs', 'storageServiceEndpointSubnetResourceIds')) {
            $schema = Get-SolutionSchema $template.parameters.$name
            $schema.type | Should -Be 'array'
            $schema.items.type | Should -Be 'string'
            @($template.parameters.$name.defaultValue).Count | Should -Be 0
            $outputs.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in @('privateEndpointSubnetResourceId', 'azureBlobPrivateDnsZoneResourceId')) {
            $template.parameters.$name.type | Should -Be 'string'
            $template.parameters.$name.defaultValue | Should -Be ''
            $outputs.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
            $template.parameters.PSObject.Properties.Name | Should -Not -Contain $name
            $outputs.ContainsKey($name) | Should -BeFalse
        }
        $outputs.ContainsKey('paasPublicNetworkAccess') | Should -BeTrue
        $outputs.ContainsKey('storageNetworkAccess') | Should -BeTrue
        $outputs.ContainsKey('storagePrivateEndpoint') | Should -BeFalse
        foreach ($name in $outputs.Keys) { $template.parameters.PSObject.Properties.Name | Should -Contain $name }
        $scenario = $sections.paasConnectivity.elements | Where-Object name -eq scenario
        $scenario.defaultValue | Should -Be 'Private connectivity'
        $scenario.constraints.allowedValues.value | Should -Be @('Private', 'Restricted', 'Custom')
    }

    It 'uses flat private outputs and does not leak retained public rules' {
        (Invoke-CuiExpression $outputs.storageNetworkAccess $fixture) | Should -Be 'PrivateEndpoint'
        (Invoke-CuiExpression $outputs.paasPublicNetworkAccess $fixture) | Should -Be 'Disabled'
        ,(Invoke-CuiExpression $outputs.storagePermittedIPs $fixture) | Should -BeOfType [array]
        (Invoke-CuiExpression $outputs.storagePermittedIPs $fixture).Count | Should -Be 0
        (Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $fixture).Count | Should -Be 0
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture) | Should -Be '/placement/shared'
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $fixture) | Should -Be '/dns/blob'
    }

    It 'uses independent IP and subnet rules without authorizing private endpoint placement' {
        Set-CuiValue $fixture "steps('$Step').paasConnectivity.scenario" 'Restricted'
        (Invoke-CuiExpression $outputs.storageNetworkAccess $fixture) | Should -Be 'ServiceEndpoint'
        (Invoke-CuiExpression $outputs.paasPublicNetworkAccess $fixture) | Should -Be 'EnabledWithRestrictions'
        (Invoke-CuiExpression $outputs.storagePermittedIPs $fixture) | Should -Be @('203.0.113.10')
        (Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $fixture) | Should -Be @('/allowlist/source')
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture) | Should -Be ''
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $fixture) | Should -Be ''
        $guard = $sections["${Family}ServiceEndpointAccess"].elements | Where-Object name -eq allowlistPrerequisite
        (Invoke-CuiExpression $guard.constraints.validations[0].isValid $fixture) | Should -BeTrue
        Set-CuiValue $fixture "steps('$Step').${Family}ServiceEndpointAccess.${Family}PermittedIPs" @()
        Set-CuiValue $fixture "steps('$Step').${Family}ServiceEndpointAccess.${Family}ServiceEndpointSubnets" @('')
        (Invoke-CuiExpression $guard.constraints.validations[0].isValid $fixture) | Should -BeFalse
    }

    It 'preserves all six Custom public/private combinations and literal warnings' {
        Set-CuiValue $fixture "steps('$Step').paasConnectivity.scenario" 'Custom'
        foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
            foreach ($pe in @($false, $true)) {
                Set-CuiValue $fixture "steps('$Step').${Family}PublicNetworking.${Family}PublicNetworkAccess" $mode
                Set-CuiValue $fixture "steps('$Step').${Family}PrivateNetworking.${Family}PrivateEndpoint" $pe
                (Invoke-CuiExpression $outputs.paasPublicNetworkAccess $fixture) | Should -Be $mode
                (Invoke-CuiExpression $outputs.storageNetworkAccess $fixture) | Should -Be $(if ($pe) { 'PrivateEndpoint' } elseif ($mode -eq 'EnabledWithRestrictions') { 'ServiceEndpoint' } else { 'PublicEndpoint' })
                (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture) | Should -Be $(if ($pe) { '/placement/shared' } else { '' })
                (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $fixture) | Should -Be $(if ($pe) { '/dns/blob' } else { '' })
                (Invoke-CuiExpression $outputs.storagePermittedIPs $fixture).Count | Should -Be $(if ($mode -eq 'EnabledWithRestrictions') { 1 } else { 0 })
                (Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $fixture).Count | Should -Be $(if ($mode -eq 'EnabledWithRestrictions') { 1 } else { 0 })
                foreach ($choice in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                    $info = $sections["${Family}PublicNetworking"].elements | Where-Object name -eq "publicAccess${choice}Info"
                    (Invoke-CuiExpression $info.visible $fixture) | Should -Be ($choice -eq $mode)
                    $info.options.text | Should -Not -Match '^\['
                }
                $warning = $sections["${Family}PublicNetworking"].elements | Where-Object name -eq publicAccessEnabledInfo
                $warning.type | Should -Be 'Microsoft.Common.InfoBox'
                $warning.options.style | Should -Be 'Warning'
            }
        }
    }

    It 'retains quotes and backslashes as strings in flat array outputs' {
        Set-CuiValue $fixture "steps('$Step').paasConnectivity.scenario" 'Restricted'
        $opaque = '/source/quoted"id\path'
        Set-CuiValue $fixture "steps('$Step').${Family}ServiceEndpointAccess.${Family}ServiceEndpointSubnets" @($opaque)
        $ids = Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $fixture
        ,$ids | Should -BeOfType [array]
        $ids[0] | Should -BeExactly $opaque
    }

    It 'suppresses all inactive-family IDs and permits an unloaded inactive inventory' {
        Set-CuiValue $fixture "steps('storageAccounts').deployArtifactsStorageAccount" $false
        Set-CuiValue $fixture "steps('storageAccounts').deployBuildLogsStorageAccount" $false
        Set-CuiValue $fixture "steps('basics').resources.deploySecretsKeyVault" $false
        Set-CuiValue $fixture "steps('basics').resources.deployEncryptionKeyVault" $false
        foreach ($scenario in @('Private', 'Restricted', 'Custom')) {
            Set-CuiValue $fixture "steps('$Step').paasConnectivity.scenario" $scenario
            (Invoke-CuiExpression $outputs.paasPublicNetworkAccess $fixture) | Should -Be 'Disabled'
            (Invoke-CuiExpression $outputs.storageNetworkAccess $fixture) | Should -Be 'PublicEndpoint'
            (Invoke-CuiExpression $outputs.storagePermittedIPs $fixture).Count | Should -Be 0
            (Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $fixture).Count | Should -Be 0
            (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture) | Should -Be ''
            (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $fixture) | Should -Be ''
        }
    }

    It 'omits optional private DNS integration without disabling private endpoints' {
        Set-CuiValue $fixture "steps('$Step').${Family}PrivateNetworking.enablePrivateDNSIntegration" $false
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $fixture) | Should -Be ''
        (Invoke-CuiExpression $outputs.storageNetworkAccess $fixture) | Should -Be 'PrivateEndpoint'
        (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture) | Should -Be '/placement/shared'
    }

    It 'blocks missing required private endpoint placement explicitly' {
        $section = if ($Folder -eq 'imageManagement') { $sections.storagePrivateNetworking } else {
            ($form.view.properties.steps | Where-Object name -eq privateNetworking).elements | Where-Object name -eq privateEndpointSubnets
        }
        $guard = $section.elements | Where-Object name -eq sharedSubnetPrerequisite
        (Invoke-CuiExpression $guard.visible $fixture) | Should -BeTrue
        Set-CuiValue $fixture "steps('privateNetworking').privateEndpointSubnets.subnet.id" ''
        Set-CuiValue $fixture "steps('storageAccounts').storagePrivateNetworking.privateEndpointSubnet.id" ''
        (Invoke-CuiExpression $guard.constraints.validations[0].isValid $fixture) | Should -BeFalse
    }

}
