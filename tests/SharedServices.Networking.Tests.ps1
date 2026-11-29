BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $form = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
    $template = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\sharedServices.json') -Raw | ConvertFrom-Json -Depth 100
    $operations = $form.view.properties.steps | Where-Object name -eq operations
    $network = $operations.elements | Where-Object name -eq networkSection
    $dns = $operations.elements | Where-Object name -eq privateDnsSection
    $access = $operations.elements | Where-Object name -eq permittedIPsSection
    $backup = $operations.elements | Where-Object name -eq backupNetworking
    $outputs = $form.view.outputs.parameters
}

Describe 'Shared Services resource-oriented networking' {
    BeforeEach {
        $fixture = @{
            basics = @{ subscription = @{ id = '/subscriptions/test' } }
            operations = @{
                resources = @{ deploySecretsKeyVault = $true; deployEncryptionKeyVault = $true; deployFSLogixBackupVault = $true }
                permittedIPsSection = @{
                    networkAccess = 'PublicEndpoint'
                    paasPublicNetworkAccess = 'EnabledWithRestrictions'
                    permittedIPs = @(@{ ipAddress = '203.0.113.10' }, @{ ipAddress = '' })
                    keyVaultServiceEndpointSubnets = @('/allowlist/clients', '')
                }
                backupNetworking = @{ backupPrivateEndpoint = $false; backupPublicNetworkAccess = 'Enabled' }
                networkSection = @{ privateEndpointSubnet = '/placement/operations'; virtualNetwork = @{ id = '/network/vnet' } }
                privateDnsSection = @{
                    enablePrivateDNSIntegration = $true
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

    It 'restores main tabs and keeps resource choices beside their settings' {
        @($form.view.properties.steps.name) | Should -Be @('basics', 'operations', 'monitoring', 'avdControlPlane', 'tagsAndNaming')
        $resources = $operations.elements | Where-Object name -eq resources
        @($resources.elements.name) | Should -Be @('deploySecretsKeyVault', 'deployEncryptionKeyVault', 'deployFSLogixBackupVault')
        @($resources.elements.defaultValue) | Should -Be @($true, $true, $false)
        $selector = $access.elements | Where-Object name -eq networkAccess
        $selector.defaultValue | Should -Be 'Private Endpoint'
        $backupSelector = $backup.elements | Where-Object name -eq backupPrivateEndpoint
        $backupSelector.type | Should -Be 'Microsoft.Common.DropDown'
        $backupSelector.defaultValue | Should -Be 'Private Endpoint'
        @($backupSelector.constraints.allowedValues.value) | Should -Be @($true, $false)
    }

    It 'retains flat main parameters and independent Operations, feed and global placements' {
        @($template.parameters.PSObject.Properties).Count | Should -Be 59
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds', 'deployWorkspaceFeedPrivateEndpoint')) {
            $template.parameters.PSObject.Properties.Name | Should -Not -Contain $name
            $outputs.Keys | Should -Not -Contain $name
        }
        foreach ($name in $outputs.Keys) { $template.parameters.PSObject.Properties.Name | Should -Contain $name }
        $template.parameters.privateEndpoint.defaultValue | Should -BeTrue
        $template.parameters.paasPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
        $template.parameters.backupPrivateEndpoint.defaultValue | Should -Be "[parameters('privateEndpoint')]"
        $template.parameters.backupPublicNetworkAccess.defaultValue | Should -Be "[if(parameters('backupPrivateEndpoint'), 'Disabled', 'Enabled')]"
        $template.resources.keyVaults.properties.parameters.keyVaultServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('keyVaultServiceEndpointSubnetResourceIds')]"
        $template.resources.keyVaults.properties.parameters.keyVaultPermittedIPs.value | Should -Be "[parameters('permittedIPs')]"
        $template.resources.fslogixBackupVault.properties.parameters.publicNetworkAccess.value | Should -Be "[parameters('backupPublicNetworkAccess')]"
        $template.resources.fslogixBackupVault.properties.parameters.privateEndpoint.value | Should -Be "[parameters('backupPrivateEndpoint')]"
        foreach ($name in @('workspaceFeedPrivateEndpointSubnetResourceId', 'globalFeedPrivateEndpointSubnetResourceId')) {
            $template.resources.avdWorkspace.properties.parameters.$name.value | Should -Be "[parameters('$name')]"
        }
    }

    It 'emits private endpoints and disabled public access from the actual Portal defaults' {
        $vaultSelector = $access.elements | Where-Object name -eq networkAccess
        $fixture.operations.permittedIPsSection.networkAccess = ($vaultSelector.constraints.allowedValues | Where-Object label -eq $vaultSelector.defaultValue).value
        $vaultPublic = $access.elements | Where-Object name -eq paasPublicNetworkAccess
        $fixture.operations.permittedIPsSection.paasPublicNetworkAccess = Invoke-CuiExpression $vaultPublic.defaultValue $fixture
        $backupSelector = $backup.elements | Where-Object name -eq backupPrivateEndpoint
        $fixture.operations.backupNetworking.backupPrivateEndpoint = ($backupSelector.constraints.allowedValues | Where-Object label -eq $backupSelector.defaultValue).value
        $backupPublic = $backup.elements | Where-Object name -eq backupPublicNetworkAccess
        $fixture.operations.backupNetworking.backupPublicNetworkAccess = Invoke-CuiExpression $backupPublic.defaultValue $fixture
        foreach ($name in @('privateEndpoint', 'backupPrivateEndpoint')) {
            Invoke-CuiExpression $outputs[$name] $fixture | Should -BeTrue
        }
        foreach ($name in @('paasPublicNetworkAccess', 'backupPublicNetworkAccess')) {
            Invoke-CuiExpression $outputs[$name] $fixture | Should -Be 'Disabled'
        }
        Invoke-CuiExpression $network.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $dns.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture | Should -Be '/placement/operations'
        $template.parameters.avdWorkspacePublicNetworkAccess.defaultValue | Should -Be 'Enabled'
        $template.parameters.manageAvdWorkspace.defaultValue | Should -BeFalse
        $template.parameters.deployFSLogixBackupVault.defaultValue | Should -BeFalse
    }

    It 'safely handles cold, empty and populated private-network inventories' {
        $vnetSelector = $network.elements | Where-Object name -eq virtualNetwork
        $subnetSelector = $network.elements | Where-Object name -eq privateEndpointSubnet
        foreach ($inventory in @($null, @(), @(@{ name = 'other'; id = '/network/other'; location = 'westus'; properties = @{ delegations = @('delegated') } }))) {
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

    It 'uses label-based DNS defaults without evaluating empty inventories' {
        foreach ($pair in @(
            @{ Name = 'keyVaultPrivateDnsZone'; Zone = 'privatelink.vaultcore.azure.net' }
            @{ Name = 'azureBackupPrivateDnsZone'; Zone = 'privatelink.eastus.backup.windowsazure.com' }
            @{ Name = 'azureBlobPrivateDnsZone'; Zone = 'privatelink.blob.core.windows.net' }
            @{ Name = 'azureQueuePrivateDnsZone'; Zone = 'privatelink.queue.core.windows.net' }
        )) {
            $selector = $dns.elements | Where-Object name -eq $pair.Name
            $selector.filter | Should -BeTrue
            foreach ($inventory in @($null, @(), @(@{ name = 'unrelated.example'; id = '/dns/other' }))) {
                Set-CuiValue $fixture "steps('operations').privateDnsSection.privateDNSZonesApi.value" $inventory
                $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
                $choices.Count | Should -Be 1
                $choices[0].value | Should -Be ''
                Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be $choices[0].label
            }
            $zoneId = "/subscriptions/test/resourceGroups/dns/providers/Microsoft.Network/privateDnsZones/$($pair.Zone)"
            Set-CuiValue $fixture "steps('operations').privateDnsSection.privateDNSZonesApi.value" @(@{ name = $pair.Zone; id = $zoneId })
            $choices = Invoke-CuiExpression $selector.constraints.allowedValues $fixture -PortalLambdaScope
            $choices[0].value | Should -Be $zoneId
            Invoke-CuiExpression $selector.defaultValue $fixture -PortalLambdaScope | Should -Be $pair.Zone
        }
    }

    It 'keeps Key Vault and Backup private endpoints independent for every public-access combination' {
        foreach ($vaultPrivate in @($false, $true)) {
            foreach ($backupPrivate in @($false, $true)) {
                foreach ($vaultPublic in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                    foreach ($backupPublic in @('Disabled', 'Enabled')) {
                        $fixture.operations.permittedIPsSection.networkAccess = if ($vaultPrivate) { 'PrivateEndpoint' } else { 'PublicEndpoint' }
                        $fixture.operations.permittedIPsSection.paasPublicNetworkAccess = $vaultPublic
                        $fixture.operations.backupNetworking.backupPrivateEndpoint = $backupPrivate
                        $fixture.operations.backupNetworking.backupPublicNetworkAccess = $backupPublic
                        Invoke-CuiExpression $outputs.privateEndpoint $fixture | Should -Be $vaultPrivate
                        Invoke-CuiExpression $outputs.backupPrivateEndpoint $fixture | Should -Be $backupPrivate
                        Invoke-CuiExpression $outputs.paasPublicNetworkAccess $fixture | Should -Be $vaultPublic
                        Invoke-CuiExpression $outputs.backupPublicNetworkAccess $fixture | Should -Be $backupPublic
                        Invoke-CuiExpression $network.visible $fixture | Should -Be ($vaultPrivate -or $backupPrivate)
                        Invoke-CuiExpression $outputs.privateEndpointSubnetResourceId $fixture |
                            Should -Be $(if ($vaultPrivate -or $backupPrivate) { '/placement/operations' } else { '' })
                        Invoke-CuiExpression $outputs.workspaceFeedPrivateEndpointSubnetResourceId $fixture | Should -Be '/placement/feed'
                        Invoke-CuiExpression $outputs.globalFeedPrivateEndpointSubnetResourceId $fixture | Should -Be '/placement/global'
                    }
                }
            }
        }
    }

    It 'uses IP-only, subnet-only or combined restrictions without authorizing the endpoint subnet' {
        foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
            $fixture.operations.permittedIPsSection.paasPublicNetworkAccess = $mode
            $ips = Invoke-CuiExpression $outputs.permittedIPs $fixture
            $subnets = Invoke-CuiExpression $outputs.keyVaultServiceEndpointSubnetResourceIds $fixture
            if ($mode -eq 'EnabledWithRestrictions') {
                $ips | Should -Be @('203.0.113.10')
                $subnets | Should -Be @('/allowlist/clients')
            } else {
                $ips.Count | Should -Be 0
                $subnets.Count | Should -Be 0
            }
        }
        foreach ($sources in @(
            @{ IPs = @(); Subnets = @('/allowlist/clients') }
            @{ IPs = @(@{ ipAddress = '203.0.113.10' }); Subnets = @() }
            @{ IPs = @(); Subnets = @() }
        )) {
            $fixture.operations.permittedIPsSection.paasPublicNetworkAccess = 'EnabledWithRestrictions'
            $fixture.operations.permittedIPsSection.permittedIPs = $sources.IPs
            $fixture.operations.permittedIPsSection.keyVaultServiceEndpointSubnets = $sources.Subnets
            $ips = Invoke-CuiExpression $outputs.permittedIPs $fixture
            $subnets = Invoke-CuiExpression $outputs.keyVaultServiceEndpointSubnetResourceIds $fixture
            $ips.Count | Should -Be $sources.IPs.Count
            $subnets.Count | Should -Be $sources.Subnets.Count
        }
        $selector = $access.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        $selector.type | Should -Be 'Microsoft.Common.DropDown'
        $selector.multiselect | Should -BeTrue
        $selector.constraints.ContainsKey('columns') | Should -BeFalse
    }

    It 'requires Backup DNS even when optional Key Vault DNS integration is off' {
        $fixture.operations.backupNetworking.backupPrivateEndpoint = $true
        $fixture.operations.privateDnsSection.enablePrivateDNSIntegration = $false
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

    It 'suppresses stale endpoint, DNS and allowlist values for unselected resources' {
        $fixture.operations.resources = @{ deploySecretsKeyVault = $false; deployEncryptionKeyVault = $false; deployFSLogixBackupVault = $false }
        $fixture.operations.permittedIPsSection.networkAccess = 'PrivateEndpoint'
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
        Invoke-CuiExpression $outputs.paasPublicNetworkAccess $fixture | Should -Be 'Disabled'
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
        $fixture.operations.permittedIPsSection.networkAccess = 'PrivateEndpoint'
        $fixture.operations.backupNetworking.backupPrivateEndpoint = $true
        $fixture.operations.networkSection.Remove('privateEndpointSubnet')
        foreach ($name in @('keyVaultPrivateDnsZone', 'azureBackupPrivateDnsZone', 'azureBlobPrivateDnsZone', 'azureQueuePrivateDnsZone')) {
            $fixture.operations.privateDnsSection.Remove($name)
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
        foreach ($name in @('createSecretsKeyVault', 'createEncryptionKeyVault', 'createFSLogixBackupVault')) {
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
