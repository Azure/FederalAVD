BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $form = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
    $template = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\sharedServices.json') -Raw | ConvertFrom-Json -Depth 100
    $operations = $form.view.properties.steps | Where-Object name -eq operations
    $network = $operations.elements | Where-Object name -eq networkSection
    $dns = $network
    $access = $operations.elements | Where-Object name -eq permittedIPsSection
    $connectivity = $operations.elements | Where-Object name -eq permittedIPsSection
    $backup = $operations.elements | Where-Object name -eq backupNetworking
    $outputs = $form.view.outputs.parameters
}

Describe 'Shared Services resource-oriented networking' {
    It 'offers vault creation without existing-vault selectors or pass-through outputs' {
        $resources = $operations.elements | Where-Object name -eq resources
        @($resources.elements.name) | Should -Be @('deployKeyVault', 'deployFSLogixBackupVault')
        $outputs.Keys | Should -Not -Contain 'existingSecretsKeyVaultResourceId'
        $outputs.Keys | Should -Not -Contain 'existingEncryptionKeyVaultResourceId'
        ($form | ConvertTo-Json -Depth 100) | Should -Not -Match 'useExistingCredentialsKv|useExistingEncryptionKv|credentialsKeyVaultSubscription|encryptionKeyVaultSubscription'
    }

    It 'restricts protection choices according to current or planned CMK use' {
        $settings = $operations.elements | Where-Object name -eq kvSettings
        $usage = $settings.elements | Where-Object name -eq supportsCustomerManagedKeys
        $softDelete = $settings.elements | Where-Object name -eq enableSoftDelete
        $purgeProtection = $settings.elements | Where-Object name -eq enablePurgeProtection
        $usage.defaultValue | Should -Be 'Yes'
        @($usage.constraints.allowedValues.value) | Should -Be @($true, $false)
        foreach ($control in @($usage, $softDelete, $purgeProtection)) {
            $control.type | Should -Be 'Microsoft.Common.DropDown'
            $control.constraints.required | Should -BeTrue
        }
        $softDelete.defaultValue | Should -Be 'Enabled'
        $purgeProtection.defaultValue | Should -Be 'Enabled'
        @($softDelete.constraints.allowedValues.value) | Should -Be @($true)
        $fixture.operations.kvSettings = @{ supportsCustomerManagedKeys = $false; enableSoftDelete = $false; enablePurgeProtection = $false }
        foreach ($supportsCmk in @($false, $true, $false, $true)) {
            $fixture.operations.kvSettings.supportsCustomerManagedKeys = $supportsCmk
            $allowed = Invoke-CuiExpression $purgeProtection.constraints.allowedValues $fixture
            @($allowed.value) | Should -Be $(if ($supportsCmk) { @($true) } else { @($true, $false) })
            foreach ($selectedProtection in @($false, $true)) {
                $fixture.operations.kvSettings.enablePurgeProtection = $selectedProtection
                $outputs.keyVaultEnableSoftDelete | Should -BeTrue
                Invoke-CuiExpression $outputs.keyVaultEnablePurgeProtection $fixture | Should -Be ($supportsCmk -or $selectedProtection)
                Invoke-CuiExpression $outputs.keyVaultSupportsCustomerManagedKeys $fixture | Should -Be $supportsCmk
            }
        }
        $fixture.operations.resources.deployKeyVault = $false
        $fixture.operations.kvSettings = @{ supportsCustomerManagedKeys = $false; enablePurgeProtection = $false }
        Invoke-CuiExpression $outputs.keyVaultEnablePurgeProtection $fixture | Should -BeTrue
        Invoke-CuiExpression $outputs.keyVaultSupportsCustomerManagedKeys $fixture | Should -BeTrue
        $template.parameters.keyVaultSupportsCustomerManagedKeys.type | Should -Be 'bool'
        $template.parameters.keyVaultSupportsCustomerManagedKeys.defaultValue | Should -BeTrue
        $template.resources.keyVault.properties.parameters.requireCmkProtection.value |
            Should -Be "[parameters('keyVaultSupportsCustomerManagedKeys')]"
    }

    It 'exports soft delete as a JSON Boolean matching the deployment parameter type' {
        $template.parameters.keyVaultEnableSoftDelete.type | Should -Be 'bool'
        $outputs.keyVaultEnableSoftDelete | Should -BeOfType [bool]
        $outputs.keyVaultEnableSoftDelete | Should -BeTrue
    }

    It 'exposes only the Key Vault-specific public-access input and aligns shipped parameter examples' {
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'paasPublicNetworkAccess'
        $outputs.Keys | Should -Not -Contain 'paasPublicNetworkAccess'
        $mode = $template.definitions.($template.parameters.keyVaultPublicNetworkAccess.'$ref'.Replace('#/definitions/', ''))
        $mode.type | Should -Be 'string'
        @($mode.allowedValues | Sort-Object) | Should -Be @('Auto', 'Disabled', 'Enabled', 'EnabledWithRestrictions')
        $template.resources.keyVault.properties.parameters.keyVaultPublicNetworkAccess.value |
            Should -Be "[variables('effectiveKeyVaultPublicNetworkAccess')]"
        $template.variables.keyVaultNetworkAccess | Should -Match "parameters\('keyVaultPublicNetworkAccess'\)"
        foreach ($file in Get-ChildItem (Join-Path $repoRoot 'customer-examples\parameters\sharedServices') -Filter '*.parameters.json') {
            $example = Get-Content $file.FullName -Raw | ConvertFrom-Json -AsHashtable
            foreach ($name in $example.parameters.Keys) {
                $template.parameters.PSObject.Properties.Name | Should -Contain $name -Because $file.Name
            }
        }
    }

    BeforeEach {
        $fixture = @{
            basics = @{ subscription = @{ id = '/subscriptions/test' } }
            operations = @{
                resources = @{ deployKeyVault = $true; deployFSLogixBackupVault = $true }
                permittedIPsSection = @{
                    scenario = 'Restricted'
                    keyVaultPrivateEndpoint = $false
                    paasPublicNetworkAccess = 'EnabledWithRestrictions'
                    permittedIPs = @(@{ ipAddress = '203.0.113.10' }, @{ ipAddress = '' })
                    keyVaultServiceEndpointSubnets = @('/allowlist/clients', '')
                }
                backupNetworking = @{ scenario = 'Public'; backupPrivateEndpoint = $false; backupPublicNetworkAccess = 'Enabled'; enablePrivateDNSIntegration = $true }
                networkSection = @{
                    enablePrivateDNSIntegration = $true
                    privateEndpointSubnet = '/placement/operations'
                    virtualNetwork = @{ id = '/network/vnet' }
                    privateDNSZonesSubscription = @{ id = '/subscriptions/dns' }
                    keyVaultPrivateDnsZone = '/dns/vault'
                    azureBackupPrivateDnsZone = '/dns/backup'
                    azureBlobPrivateDnsZone = '/dns/blob'
                    azureQueuePrivateDnsZone = '/dns/queue'
                }
            }
            avdControlPlane = @{
                sharedWorkspace = @{ manageWorkspace = $true }
                workspaceFeedEndpoint = @{ manageFeedEndpoint = $true; feedSubnet = @{ id = '/placement/feed' } }
                globalFeed = @{ manageGlobalWorkspace = $true; globalSubnet = @{ id = '/placement/global' } }
            }
        }
    }

    It 'groups all Key Vault access before Recovery Services and shared placement with DNS' {
        $networkingSections = @($operations.elements | Where-Object {
            $_.type -eq 'Microsoft.Common.Section' -and $_.name -in @('permittedIPsSection', 'backupNetworking', 'networkSection')
        })
        @($networkingSections.label) | Should -Be @('Key Vault Network Access', 'Recovery Services vault Network Access', 'Shared Private Endpoint Placement and DNS')
        $operations.elements.name | Should -Not -Contain 'keyVaultConnectivity'
        $operations.elements.label | Should -Not -Contain 'Key Vault Public Network Access'
        $operations.elements.name | Should -Not -Contain 'paasConnectivity'
        $operations.elements.name | Should -Not -Contain 'privateDnsSection'
        foreach ($section in @($connectivity, $backup)) {
            $section.elements[0].name | Should -Be 'scenario'
        }
        foreach ($section in $networkingSections) {
            @($section.elements | Where-Object type -eq Microsoft.Common.Section).Count | Should -Be 0
        }
        @($connectivity.elements.name | Select-Object -First 3) | Should -Be @('scenario', 'keyVaultPrivateEndpoint', 'paasPublicNetworkAccess')
        $connectivity.elements.name | Should -Not -Contain 'enablePrivateDNSIntegration'
        foreach ($name in @('keyVaultServiceEndpointSubnets', 'permittedIPs', 'permittedIPsDisabledInfo', 'permittedIPsEnabledInfo')) {
            $connectivity.elements.name | Should -Contain $name
        }
        $network.elements.name | Should -Contain 'enablePrivateDNSIntegration'
        $network.elements.name | Should -Contain 'privateDNSZonesSubscription'
        $network.elements.name | Should -Contain 'keyVaultPrivateDnsZone'
        @($backup.elements | Where-Object type -eq Microsoft.Common.EditableGrid).Count | Should -Be 0
        @($backup.elements | Where-Object name -Match 'ServiceEndpointSubnet').Count | Should -Be 0
    }

    It 'retains public-access control ordering inside Key Vault Network Access' {
        $imageForm = Get-Content (Join-Path $repoRoot 'deployments\imageManagement\uiFormDefinition.json') -Raw | ConvertFrom-Json
        $imageStep = $imageForm.view.properties.steps | Where-Object name -eq storageAccounts
        $imageAccess = $imageStep.elements | Where-Object name -eq paasConnectivity
        $sharedNames = @($access.elements.name | Where-Object { $_ -notin @('scenario', 'keyVaultPrivateEndpoint') })
        $normalized = @($sharedNames | ForEach-Object {
            switch ($_) {
                keyVaultServiceEndpointSubnets { 'serviceEndpointSubnets' }
                permittedIPs { 'storagePermittedIPs' }
                serviceEndpointInventoryStatus { 'inventoryStatus' }
                serviceEndpointInventoryPageWarning { 'inventoryPageWarning' }
                default { $_ }
            }
        })
        $normalized | Should -Be @($imageAccess.elements.name | Where-Object { $_ -in $normalized })
        $sharedNames[0] | Should -Be 'paasPublicNetworkAccess'
        @($network.elements.name) | Should -Be @(
            'virtualNetworksApi', 'virtualNetwork', 'subnetsApi', 'privateEndpointSubnet',
            'enablePrivateDNSIntegration', 'privateDNSZonesSubscription', 'privateDNSZonesApi', 'keyVaultPrivateDnsZone',
            'azureBackupPrivateDnsZone', 'azureBlobPrivateDnsZone', 'azureQueuePrivateDnsZone'
        )
    }

    It 'requires Key Vault subnets for Restricted when no IP allowance supplies a client path' {
        $selector = $access.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        $warning = $access.elements | Where-Object name -eq emptyAllowlistWarning
        $fixture.operations.permittedIPsSection.permittedIPs = @()
        foreach ($createVault in @($false, $true)) {
            $fixture.operations.resources.deployKeyVault = $createVault
            foreach ($scenario in @('Private', 'Restricted', 'Public', 'Private', 'Restricted')) {
                $fixture.operations.permittedIPsSection.scenario = $scenario
                Invoke-CuiExpression $selector.constraints.required $fixture |
                    Should -Be ($createVault -and $scenario -eq 'Restricted')
            }
        }
        foreach ($selection in @($null, @(), @(''))) {
            $fixture.operations.permittedIPsSection.keyVaultServiceEndpointSubnets = $selection
            Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
            (Invoke-CuiExpression $outputs.keyVaultServiceEndpointSubnetResourceIds $fixture).Count | Should -Be 0
        }
        $warning.options.style | Should -Be 'Error'
        $fixture.operations.permittedIPsSection.keyVaultServiceEndpointSubnets = @('/allowlist/clients')
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Invoke-CuiExpression $outputs.keyVaultServiceEndpointSubnetResourceIds $fixture | Should -Be @('/allowlist/clients')
    }

    It 'offers Custom backup access while presets ignore stale advanced values' {
        $scenario = $backup.elements | Where-Object name -eq scenario
        $scenario.defaultValue | Should -Be 'Private connectivity'
        @($scenario.constraints.allowedValues.value) | Should -Be @('Private', 'Public', 'Custom')
        $backup.elements.name | Should -Contain 'backupPublicNetworkAccess'
        foreach ($selected in @('Private', 'Public')) {
            foreach ($private in @($false, $true)) {
                foreach ($public in @('Disabled', 'Enabled')) {
                    $fixture.operations.backupNetworking = @{ scenario = $selected; backupPrivateEndpoint = $private; backupPublicNetworkAccess = $public; enablePrivateDNSIntegration = $true }
                    $expectedPrivate = $selected -eq 'Private'
                    (Invoke-CuiExpression $outputs.backupPrivateEndpoint $fixture) | Should -Be $expectedPrivate
                    (Invoke-CuiExpression $outputs.backupPublicNetworkAccess $fixture) |
                        Should -Be $(if ($expectedPrivate) { 'Disabled' } else { 'Enabled' })
                    foreach ($name in @('backupPrivateEndpoint', 'backupPublicNetworkAccess')) {
                        $backup.elements.name | Should -Contain $name
                        Invoke-CuiExpression ($backup.elements | Where-Object name -eq $name).visible $fixture | Should -BeFalse
                    }
                    (Invoke-CuiExpression $outputs.privateEndpoint $fixture) | Should -BeFalse
                    (Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $fixture) | Should -Be 'EnabledWithRestrictions'
                    $fixture.operations.resources.deployKeyVault = $false
                    (Invoke-CuiExpression $access.visible $fixture) | Should -BeFalse
                    (Invoke-CuiExpression $network.visible $fixture) | Should -Be $expectedPrivate
                    foreach ($zone in @('Backup', 'Blob', 'Queue')) {
                        $selector = $network.elements | Where-Object name -eq "azure${zone}PrivateDnsZone"
                        (Invoke-CuiExpression $selector.visible $fixture) | Should -Be $expectedPrivate
                        (Invoke-CuiExpression $outputs."azure${zone}PrivateDnsZoneResourceId" $fixture) |
                            Should -Be $(if ($expectedPrivate) { "/dns/$($zone.ToLower())" } else { '' })
                    }
                    (Invoke-CuiExpression ($network.elements | Where-Object name -eq keyVaultPrivateDnsZone).visible $fixture) | Should -BeFalse
                    $fixture.operations.resources.deployKeyVault = $true
                }
            }
        }
    }

    It 'keeps Custom Recovery Services vault networking independent of Custom Key Vault access' {
        $fixture.operations.permittedIPsSection.scenario = 'Custom'
        $fixture.operations.permittedIPsSection.keyVaultPrivateEndpoint = $false
        $fixture.operations.backupNetworking.scenario = 'Custom'
        foreach ($private in @($false, $true)) {
            foreach ($mode in @('Disabled', 'Enabled')) {
                $fixture.operations.backupNetworking.backupPrivateEndpoint = $private
                $fixture.operations.backupNetworking.backupPublicNetworkAccess = $mode
                Invoke-CuiExpression $outputs.backupPrivateEndpoint $fixture | Should -Be $private
                Invoke-CuiExpression $outputs.backupPublicNetworkAccess $fixture | Should -Be $mode
                Invoke-CuiExpression $outputs.privateEndpoint $fixture | Should -BeFalse
                Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $fixture | Should -Be 'EnabledWithRestrictions'
                Invoke-CuiExpression $network.visible $fixture | Should -Be $private
                foreach ($zone in @('Backup', 'Blob', 'Queue')) {
                    Invoke-CuiExpression $outputs."azure${zone}PrivateDnsZoneResourceId" $fixture |
                        Should -Be $(if ($private) { "/dns/$($zone.ToLower())" } else { '' })
                }
            }
        }
    }

    It 'restores main tabs and keeps resource choices beside their settings' {
        @($form.view.properties.steps.name) | Should -Be @('basics', 'operations', 'monitoring', 'avdControlPlane', 'tagsAndNaming')
        $resources = $operations.elements | Where-Object name -eq resources
        @($resources.elements.name) | Should -Be @('deployKeyVault', 'deployFSLogixBackupVault')
        @($resources.elements | Where-Object type -eq Microsoft.Common.CheckBox).defaultValue | Should -Be @($true, $false)
        $selector = $connectivity.elements | Where-Object name -eq scenario
        $selector.defaultValue | Should -Be 'Private connectivity'
        $backupSelector = $backup.elements | Where-Object name -eq scenario
        $backupSelector.type | Should -Be 'Microsoft.Common.DropDown'
        $backupSelector.defaultValue | Should -Be 'Private connectivity'
        @($backupSelector.constraints.allowedValues.value) | Should -Be @('Private', 'Public', 'Custom')
    }

    It 'retains flat main parameters and independent Operations, feed and global placements' {
        @($template.parameters.PSObject.Properties).Count | Should -Be 58
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds', 'deployWorkspaceFeedPrivateEndpoint')) {
            $template.parameters.PSObject.Properties.Name | Should -Not -Contain $name
            $outputs.Keys | Should -Not -Contain $name
        }
        foreach ($name in $outputs.Keys) { $template.parameters.PSObject.Properties.Name | Should -Contain $name }
        $template.parameters.privateEndpoint.defaultValue | Should -BeTrue
        $template.parameters.keyVaultPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
        $template.parameters.backupPrivateEndpoint.defaultValue | Should -BeTrue
        $template.parameters.backupPublicNetworkAccess.defaultValue | Should -Be "[if(parameters('backupPrivateEndpoint'), 'Disabled', 'Enabled')]"
        $template.resources.keyVault.properties.parameters.keyVaultServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('keyVaultServiceEndpointSubnetResourceIds')]"
        $template.resources.keyVault.properties.parameters.keyVaultPermittedIPs.value | Should -Be "[parameters('permittedIPs')]"
        $template.resources.fslogixBackupVault.properties.parameters.publicNetworkAccess.value | Should -Be "[parameters('backupPublicNetworkAccess')]"
        $template.resources.fslogixBackupVault.properties.parameters.privateEndpoint.value | Should -Be "[parameters('backupPrivateEndpoint')]"
        foreach ($name in @('workspaceFeedPrivateEndpointSubnetResourceId', 'globalFeedPrivateEndpointSubnetResourceId')) {
            $template.resources.avdWorkspace.properties.parameters.$name.value | Should -Be "[parameters('$name')]"
        }
    }

    It 'emits private endpoints and disabled public access from the actual Portal defaults' {
        foreach ($pair in @(@{ Section = $connectivity; State = $fixture.operations.permittedIPsSection }, @{ Section = $backup; State = $fixture.operations.backupNetworking })) {
            $selector = $pair.Section.elements | Where-Object name -eq scenario
            $pair.State.scenario = ($selector.constraints.allowedValues | Where-Object label -eq $selector.defaultValue).value
        }
        foreach ($name in @('privateEndpoint', 'backupPrivateEndpoint')) {
            Invoke-CuiExpression $outputs[$name] $fixture | Should -BeTrue
        }
        foreach ($name in @('keyVaultPublicNetworkAccess', 'backupPublicNetworkAccess')) {
            Invoke-CuiExpression $outputs[$name] $fixture | Should -Be 'Disabled'
        }
        Invoke-CuiExpression $network.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $dns.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture | Should -Be '/placement/operations'
        $template.parameters.avdWorkspacePublicNetworkAccess.defaultValue |
            Should -Be "[if(empty(parameters('workspaceFeedPrivateEndpointSubnetResourceId')), 'Enabled', 'Disabled')]"
        $template.parameters.manageAvdWorkspace.defaultValue | Should -BeFalse
        $template.parameters.deployFSLogixBackupVault.defaultValue | Should -BeFalse
    }

    It 'handles completed empty and populated private-network inventories' {
        $vnetSelector = $network.elements | Where-Object name -eq virtualNetwork
        $subnetSelector = $network.elements | Where-Object name -eq privateEndpointSubnet
        foreach ($inventory in @(@(), @(@{ name = 'other'; id = '/network/other'; location = 'westus'; properties = @{ delegations = @('delegated') } }))) {
            Set-CuiValue $fixture "steps('basics').location.name" 'eastus'
            Set-CuiValue $fixture "steps('operations').networkSection.virtualNetworksApi.value" $inventory
            Set-CuiValue $fixture "steps('operations').networkSection.subnetsApi.value" $inventory
            $vnets = Invoke-CuiExpression $vnetSelector.constraints.allowedValues $fixture -PortalLambdaScope
            $subnets = Invoke-CuiExpression $subnetSelector.constraints.allowedValues $fixture -PortalLambdaScope
            $vnets.Count | Should -Be 1
            $vnets[0].value.id | Should -Be ''
            $subnets.Count | Should -Be 1
            $subnets[0].value | Should -Be ''
        }
        $vnetId = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/available'
        Set-CuiValue $fixture "steps('operations').networkSection.virtualNetworksApi.value" @(@{ name = 'available'; id = $vnetId; location = 'eastus' })
        Set-CuiValue $fixture "steps('operations').networkSection.subnetsApi.value" @(@{ name = 'private'; id = "$vnetId/subnets/private"; properties = @{ delegations = @() } })
        $vnets = Invoke-CuiExpression $vnetSelector.constraints.allowedValues $fixture -PortalLambdaScope
        $subnets = Invoke-CuiExpression $subnetSelector.constraints.allowedValues $fixture -PortalLambdaScope
        $vnets[0].value.id | Should -Be $vnetId
        $subnets[0].value | Should -Be "$vnetId/subnets/private"
    }

    It 'keeps Key Vault-only private placement and DNS visible without initialized Backup controls' {
        $fixture.operations.resources.deployFSLogixBackupVault = $false
        $fixture.operations.Remove('backupNetworking')
        $fixture.operations.permittedIPsSection.scenario = 'Private'
        $fixture.operations.permittedIPsSection.Remove('keyVaultPrivateEndpoint')
        foreach ($scenario in @('Private', 'Public', 'Private', 'Custom')) {
            $fixture.operations.permittedIPsSection.scenario = $scenario
            if ($scenario -eq 'Custom') { $fixture.operations.permittedIPsSection.keyVaultPrivateEndpoint = $true }
            $expected = $scenario -ne 'Public'
            Invoke-CuiExpression $network.visible $fixture | Should -Be $expected
            Invoke-CuiExpression ($network.elements | Where-Object name -eq virtualNetworksApi).condition $fixture |
                Should -Be $expected
            Invoke-CuiExpression ($network.elements | Where-Object name -eq enablePrivateDNSIntegration).visible $fixture |
                Should -Be $expected
            Invoke-CuiExpression ($network.elements | Where-Object name -eq privateDNSZonesSubscription).visible $fixture |
                Should -Be $expected
            Invoke-CuiExpression ($network.elements | Where-Object name -eq privateDNSZonesApi).condition $fixture |
                Should -Be $expected
            Invoke-CuiExpression ($network.elements | Where-Object name -eq keyVaultPrivateDnsZone).visible $fixture |
                Should -Be $expected
        }
    }

    It 'uses label-based DNS defaults without evaluating empty inventories' {
        foreach ($pair in @(
            @{ Name = 'keyVaultPrivateDnsZone'; Zone = 'privatelink.vaultcore.azure.net' }
            @{ Name = 'azureBackupPrivateDnsZone'; Zone = 'privatelink.eastus.backup.windowsazure.com' }
            @{ Name = 'azureBlobPrivateDnsZone'; Zone = 'privatelink.blob.core.windows.net' }
            @{ Name = 'azureQueuePrivateDnsZone'; Zone = 'privatelink.queue.core.windows.net' }
        )) {
            $selector = $dns.elements | Where-Object name -eq $pair.Name
            $selector.filter | Should -BeTrue
            Set-CuiValue $fixture "steps('operations').networkSection.privateDNSZonesApi.value" $null
            Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be 'Select an available zone'
            foreach ($inventory in @(@(), @(@{ name = 'unrelated.example'; id = '/dns/other' }))) {
                Set-CuiValue $fixture "steps('operations').networkSection.privateDNSZonesApi.value" $inventory
                $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
                $choices.Count | Should -Be 1
                $choices[0].value | Should -Be ''
                Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be $choices[0].label
            }
            $zoneId = "/subscriptions/test/resourceGroups/dns/providers/Microsoft.Network/privateDnsZones/$($pair.Zone)"
            Set-CuiValue $fixture "steps('operations').networkSection.privateDNSZonesApi.value" @(@{ name = $pair.Zone; id = $zoneId })
            $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
            $choices[0].value | Should -Be $zoneId
            Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be $pair.Zone
        }
    }

    It 'keeps Key Vault and Backup presets independent while sharing private placement' {
        foreach ($vaultScenario in @('Private', 'Restricted', 'Public')) {
            foreach ($backupScenario in @('Private', 'Public')) {
                $fixture.operations.permittedIPsSection.scenario = $vaultScenario
                $fixture.operations.backupNetworking.scenario = $backupScenario
                $vaultPrivate = $vaultScenario -eq 'Private'
                $backupPrivate = $backupScenario -eq 'Private'
                Invoke-CuiExpression $outputs.privateEndpoint $fixture | Should -Be $vaultPrivate
                Invoke-CuiExpression $outputs.backupPrivateEndpoint $fixture | Should -Be $backupPrivate
                Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $fixture |
                    Should -Be $(switch ($vaultScenario) { Private { 'Disabled' }; Restricted { 'EnabledWithRestrictions' }; Public { 'Enabled' } })
                Invoke-CuiExpression $outputs.backupPublicNetworkAccess $fixture |
                    Should -Be $(if ($backupPrivate) { 'Disabled' } else { 'Enabled' })
                Invoke-CuiExpression $network.visible $fixture | Should -Be ($vaultPrivate -or $backupPrivate)
                Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture |
                    Should -Be $(if ($vaultPrivate -or $backupPrivate) { '/placement/operations' } else { '' })
                Invoke-CuiExpression $outputs.workspaceFeedPrivateEndpointSubnetResourceId $fixture | Should -Be '/placement/feed'
                Invoke-CuiExpression $outputs.globalFeedPrivateEndpointSubnetResourceId $fixture | Should -Be '/placement/global'
            }
        }
    }

    It 'exports explicit IP and subnet rules only for restricted public access' {
        foreach ($scenario in @('Private', 'Restricted', 'Public')) {
            $fixture.operations.permittedIPsSection.scenario = $scenario
            $ips = Invoke-CuiExpression $outputs.permittedIPs $fixture
            $subnets = Invoke-CuiExpression $outputs.keyVaultServiceEndpointSubnetResourceIds $fixture
            $ips.Count | Should -Be ([int]($scenario -eq 'Restricted'))
            ($subnets -join ',') | Should -Be $(if ($scenario -eq 'Restricted') { '/allowlist/clients' } else { '' })
        }
        $selector = $access.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        $selector.type | Should -Be 'Microsoft.Common.DropDown'
        $selector.multiselect | Should -BeTrue
        $selector.constraints.ContainsKey('columns') | Should -BeFalse
        $template.parameters.PSObject.Properties.Name | Should -Contain 'permittedIPs'
        $template.parameters.PSObject.Properties.Name | Should -Contain 'keyVaultPublicNetworkAccess'
        $template.parameters.PSObject.Properties.Name | Should -Contain 'privateEndpoint'
    }

    It 'requires Backup DNS even when optional Key Vault DNS integration is off' {
        $fixture.operations.backupNetworking.scenario = 'Private'
        $fixture.operations.backupNetworking.backupPrivateEndpoint = $true
        $fixture.operations.networkSection.enablePrivateDNSIntegration = $false
        Invoke-CuiExpression $outputs.azureKeyVaultPrivateDnsZoneResourceId $fixture | Should -Be ''
        foreach ($zone in @('Backup', 'Blob', 'Queue')) {
            Invoke-CuiExpression $outputs."azure${zone}PrivateDnsZoneResourceId" $fixture | Should -Be "/dns/$($zone.ToLower())"
            $selector = $dns.elements | Where-Object name -eq "azure${zone}PrivateDnsZone"
            Invoke-CuiExpression $selector.visible $fixture | Should -BeTrue
            $selector.constraints.required | Should -BeTrue
        }
        Invoke-CuiExpression ($dns.elements | Where-Object name -eq privateDNSZonesApi).condition $fixture | Should -BeTrue
        $template.variables.backupDnsConfigurationIsValid | Should -Match 'fail\('
        foreach ($zone in @('Backup', 'Blob', 'Queue')) {
            $template.variables.backupDnsConfigurationIsValid | Should -Match "azure${zone}PrivateDnsZoneResourceId"
        }
    }

    It 'supports external Backup DNS independently of Key Vault integration' {
        $fixture.operations.backupNetworking.scenario = 'Private'
        $fixture.operations.backupNetworking.enablePrivateDNSIntegration = $false
        Invoke-CuiExpression $outputs.backupPrivateDnsZoneIntegration $fixture | Should -BeFalse
        Invoke-CuiExpression $outputs.backupPrivateEndpoint $fixture | Should -BeTrue
        foreach ($zone in @('Backup', 'Blob', 'Queue')) {
            Invoke-CuiExpression $outputs."azure${zone}PrivateDnsZoneResourceId" $fixture | Should -Be ''
            Invoke-CuiExpression ($dns.elements | Where-Object name -eq "azure${zone}PrivateDnsZone").visible $fixture | Should -BeFalse
        }
    }

    It 'suppresses stale endpoint, DNS and allowlist values for unselected resources' {
        $fixture.operations.resources = @{ deployKeyVault = $false; deployFSLogixBackupVault = $false }
        $fixture.operations.permittedIPsSection.keyVaultPrivateEndpoint = $true
        $fixture.operations.backupNetworking.backupPrivateEndpoint = $true
        Invoke-CuiExpression $network.visible $fixture | Should -BeFalse
        Invoke-CuiExpression $dns.visible $fixture | Should -BeFalse
        foreach ($name in @('privateEndpoint', 'backupPrivateEndpoint')) { Invoke-CuiExpression $outputs[$name] $fixture | Should -BeFalse }
        foreach ($name in @('privateEndpointSubnetResourceId', 'azureKeyVaultPrivateDnsZoneResourceId', 'azureBackupPrivateDnsZoneResourceId', 'azureBlobPrivateDnsZoneResourceId', 'azureQueuePrivateDnsZoneResourceId')) {
            Invoke-CuiExpression $outputs[$name] $fixture | Should -Be ''
        }
        foreach ($name in @('permittedIPs', 'keyVaultServiceEndpointSubnetResourceIds')) {
            $value = Invoke-CuiExpression $outputs[$name] $fixture
            $value.Count | Should -Be 0
        }
        Invoke-CuiExpression $network.visible @{} | Should -BeFalse
        Invoke-CuiExpression ($network.elements | Where-Object name -eq virtualNetworksApi).condition @{} | Should -BeFalse
        Invoke-CuiExpression ($network.elements | Where-Object name -eq subnetsApi).condition @{} | Should -BeFalse
        Invoke-CuiExpression ($dns.elements | Where-Object name -eq privateDNSZonesApi).condition @{} | Should -BeFalse
        $fixture.avdControlPlane.sharedWorkspace.manageWorkspace = $false
        $fixture.avdControlPlane.globalFeed.manageGlobalWorkspace = $false
        foreach ($name in @('workspaceFeedPrivateEndpointSubnetResourceId', 'globalFeedPrivateEndpointSubnetResourceId', 'avdPrivateDnsZoneResourceId', 'globalFeedPrivateDnsZoneResourceId')) {
            Invoke-CuiExpression $outputs[$name] $fixture | Should -Be ''
        }
        Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $fixture | Should -Be 'Disabled'
    }

    It 'emits typed empty IP arrays for unset or empty grids in subnet-only restricted mode' {
        foreach ($gridValue in @($null, @(), @(@{ ipAddress = '' }))) {
            $fixture.operations.permittedIPsSection.permittedIPs = $gridValue
            $ips = Invoke-CuiExpression $outputs.permittedIPs $fixture -PortalLambdaScope
            ,$ips | Should -BeOfType [array]
            $ips.Count | Should -Be 0
            Invoke-CuiExpression $outputs.keyVaultServiceEndpointSubnetResourceIds $fixture -PortalLambdaScope |
                Should -Be @('/allowlist/clients')
        }
    }

    It 'emits empty strings rather than null for uninitialized credentials and active resource selectors' {
        $fixture.operations.credentials = @{}
        foreach ($name in @('virtualMachineAdminUserName', 'virtualMachineAdminPassword', 'domainJoinUserPrincipalName', 'domainJoinUserPassword')) {
            $value = Invoke-CuiExpression $outputs[$name] $fixture -PortalLambdaScope
            $value | Should -BeOfType [string]
            $value | Should -BeExactly ''
        }
        $fixture.operations.permittedIPsSection.scenario = 'Private'
        $fixture.operations.backupNetworking.scenario = 'Private'
        $fixture.operations.networkSection.Remove('privateEndpointSubnet')
        foreach ($name in @('keyVaultPrivateDnsZone', 'azureBackupPrivateDnsZone', 'azureBlobPrivateDnsZone', 'azureQueuePrivateDnsZone')) {
            $fixture.operations.networkSection.Remove($name)
        }
        $fixture.monitoring = @{ deployMonitoring = $false; enableMonitoring = $true }
        $fixture.avdControlPlane.sharedWorkspace.workspaceMode = 'Update'
        $fixture.avdControlPlane.globalFeed.globalWorkspaceMode = 'Update'
        $fixture.avdControlPlane.workspaceFeedEndpoint.Remove('feedSubnet')
        $fixture.avdControlPlane.globalFeed.Remove('globalSubnet')
        $fixture.avdControlPlane.privateDns = @{ enablePrivateDNSIntegration = $true }
        foreach ($name in @(
            'privateEndpointSubnetResourceId', 'azureKeyVaultPrivateDnsZoneResourceId',
            'azureBackupPrivateDnsZoneResourceId', 'azureBlobPrivateDnsZoneResourceId',
            'azureQueuePrivateDnsZoneResourceId', 'existingLogAnalyticsWorkspaceResourceId',
            'existingAvdWorkspaceResourceId', 'existingGlobalAvdWorkspaceResourceId',
            'workspaceFeedPrivateEndpointSubnetResourceId', 'globalFeedPrivateEndpointSubnetResourceId',
            'avdPrivateDnsZoneResourceId', 'globalFeedPrivateDnsZoneResourceId'
        )) {
            $value = Invoke-CuiExpression $outputs[$name] $fixture -PortalLambdaScope
            $value | Should -BeOfType [string]
            $value | Should -BeExactly ''
        }
        $fixture.avdControlPlane.sharedWorkspace.workspaceMode = 'Create'
        Invoke-CuiExpression $outputs.avdWorkspaceFriendlyName $fixture -PortalLambdaScope | Should -BeExactly ''
        $fixture.avdControlPlane.privateDns.reuseFeedPrivateDnsZoneForGlobalFeed = $true
        Invoke-CuiExpression $outputs.globalFeedPrivateDnsZoneResourceId $fixture -PortalLambdaScope | Should -BeExactly ''
    }

    It 'preserves explicitly selected Auto access semantics including subnet-only rules' {
        $modulePath = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot 'deployments\shared\modules\orchestration\networking\functions.bicep')).Replace('\', '/')
        $fixturePath = Join-Path $TestDrive 'legacy-access.bicep'
        [IO.File]::WriteAllText($fixturePath, @"
targetScope = 'local'
import { resolveNetworkAccess } from '$modulePath'
output encodedResults string = base64(string({ results: [resolveNetworkAccess('Auto', false, false), resolveNetworkAccess('Auto', true, false), resolveNetworkAccess('Auto', true, true), resolveNetworkAccess('Auto', false, true)], privateDefaults: [resolveNetworkAccess('Disabled', true, false), resolveNetworkAccess('Disabled', true, true)] }))
"@)
        $evaluated = Invoke-TestNamingVectors -TemplateFile $fixturePath
        $values = $evaluated.results.value
        @($values.publicNetworkAccess) | Should -Be @('Enabled', 'Disabled', 'Enabled', 'Enabled')
        @($values.defaultAction) | Should -Be @('Allow', 'Deny', 'Deny', 'Deny')
        @($evaluated.privateDefaults.value.publicNetworkAccess) | Should -Be @('Disabled', 'Disabled')
        @($evaluated.privateDefaults.value.defaultAction) | Should -Be @('Deny', 'Deny')
    }

    It 'requires a flat subnet only for newly created private endpoint families' {
        $guard = $template.variables.operationsPrivateEndpointSubnetResourceId
        $guard | Should -Match 'requireSubnetResourceId'
        $guard | Should -Match "parameters\('privateEndpointSubnetResourceId'\)"
        foreach ($name in @('createKeyVault', 'createFSLogixBackupVault')) {
            $guard | Should -Match "variables\('$name'\)"
        }
        $subnetFunction = @($template.functions | Where-Object { $_.members.requireSubnetResourceId })[0].members.requireSubnetResourceId
        $subnetFunction.output.value | Should -Match "fail\(format\('\{0\} is required for the selected private endpoints\.', parameters\('parameterName'\)\)\)"
        $modulePath = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot 'deployments\shared\modules\orchestration\networking\scenarios.bicep')).Replace('\', '/')
        $fixturePath = Join-Path $TestDrive 'private-subnet.bicep'
        $subnetId = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/private'
        [IO.File]::WriteAllText($fixturePath, @"
targetScope = 'local'
import { requireSubnetResourceId } from '$modulePath'
output encodedResults string = base64(string({ results: [requireSubnetResourceId('$subnetId', true, 'privateEndpointSubnetResourceId'), requireSubnetResourceId('', false, 'privateEndpointSubnetResourceId')] }))
"@)
        $values = (Invoke-TestNamingVectors -TemplateFile $fixturePath).results.value
        @($values) | Should -Be @($subnetId, '')
        [IO.File]::WriteAllText($fixturePath, @"
targetScope = 'local'
import { requireSubnetResourceId } from '$modulePath'
output encodedResults string = base64(string({ results: [requireSubnetResourceId('', true, 'privateEndpointSubnetResourceId')] }))
"@)
        { Invoke-TestNamingVectors -TemplateFile $fixturePath } | Should -Throw 'Local naming vectors failed:*'
    }
}
