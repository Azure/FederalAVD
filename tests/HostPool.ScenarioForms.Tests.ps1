BeforeDiscovery {
    $scenarioForms = @(
        @{ Folder = 'hostpools'; Standard = $true; CopyLimit = 16000 }
        @{ Folder = 'automatedHostPools'; Standard = $false; CopyLimit = 11000 }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    function Get-ExplanatoryText {
        param($Elements)
        foreach ($element in $Elements) {
            if ($element.type -in @('Microsoft.Common.TextBlock', 'Microsoft.Common.InfoBox')) {
                $element.options.text
            }
            if ($element.elements) {
                Get-ExplanatoryText $element.elements
            }
        }
    }
    function New-ScenarioSteps {
        @{
            basics = @{
                subscription = @{ id = '/subscriptions/deployment'; displayName = 'Deployment subscription' }
                subscriptionsApi = @{ value = @() }
            }
            controlPlane = @{ hostPool = @{ type = 'Pooled' }; workspacesApi = @{ value = @() }; virtualNetworksApi = @{} }
            hosts = @{
                scope = @{ subscription = @{ id = '/subscriptions/hosts'; displayName = 'Hosts subscription' }; location = @{ name = 'eastus' } }
                location = @{ name = 'eastus' }; network = @{ virtualNetworksApi = @{}; subnet = @{ id = '/subnets/session-hosts' } }
                identity = @{ source = 'manual'; deploySecretsKeyVault = $true }
                credentials = @{ source = 'new'; keyVault = @{ id = '/vault/existing' } }
                diskEncryption = @{ confidentialVMOSDiskEncryption = $false }
            }
            userProfiles = @{ profileSolution = 'FSLogix'; deployStorage = $true; storageService = 'AzureFiles' }
            profiles = @{
                profileSolution = 'FSLogix'; deployStorage = $true
                storage = @{ service = 'AzureFiles'; registerBackup = $true; useExistingRecoveryServicesVault = $false }
            }
            operationsAndMonitoring = @{ backup = @{ recoveryServices = $true; useExistingRecoveryServicesVault = $false } }
            zeroTrust = @{
                paasConnectivity = @{ scenario = 'Private' }
                keyManagement = @{
                    keyManagementDisks = 'PlatformManaged'; keyManagementStorage = 'PlatformManaged'
                    keyManagementRecoveryServicesVault = 'PlatformManaged'; useExistingEncryptionKv = $false
                    existingEncryptionKeyVault = @{ id = '/vault/encryption-existing' }
                }
                paasPlacement = @{
                    virtualNetwork = @{ id = '/vnets/preset' }; subnetsApi = @{}; subnet = @{ id = '/subnets/preset' }
                    enablePrivateDNSIntegration = $true
                    privateDNSZonesSubscription = @{ id = '/subscriptions/preset-dns'; displayName = 'Preset DNS' }
                    privateDNSZonesApi = @{}
                    filePrivateDnsZone = '/dns/file'; vaultPrivateDnsZone = '/dns/vault'
                    backupPrivateDnsZone = '/dns/backup'; blobPrivateDnsZone = '/dns/blob'; queuePrivateDnsZone = '/dns/queue'
                }
                avdPrivateLink = @{
                    enablePrivateLink = $false; enablePrivateDNSIntegration = $true
                    privateRoutes = 'All'; avdPrivateLinkConfig = 'All'
                    privateDNSZonesSubscription = @{ id = '/subscriptions/avd-dns'; displayName = 'AVD DNS' }; privateDNSZonesApi = @{}
                    hostpoolSubnet = @{ id = '/subnets/avd-host' }; feedWorkspaceSubnet = @{ id = '/subnets/avd-feed' }; globalFeedSubnet = @{ id = '/subnets/avd-global' }
                    avdPrivateDnsZone = '/dns/avd'; wvdPrivateLinkDnsZone = '/dns/avd'; globalFeedPrivateDnsZone = '/dns/global'
                }
            }
        }
    }
}

Describe 'Host-pool simplified placement and DNS: <Folder>' -ForEach $scenarioForms {
    BeforeAll {
        $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $zero = $form.view.properties.steps | Where-Object name -eq zeroTrust
        $sections = @{}
        foreach ($section in $zero.elements) { $sections[$section.name] = $section }
        $placement = $sections.paasPlacement
        $controls = @{}
        foreach ($control in $placement.elements) { $controls[$control.name] = $control }
        $avd = @{}
        foreach ($control in $sections.avdPrivateLink.elements) { $avd[$control.name] = $control }
        $outputs = $form.view.outputs.parameters
        $storageSubnet = if ($Standard) { 'hostPoolResourcesPrivateEndpointSubnetResourceId' } else { 'fslogixPrivateEndpointSubnetResourceId' }
        $fileOutput = if ($Standard) { 'azureFilesPrivateDnsZoneResourceId' } else { 'azureFilePrivateDnsZoneResourceId' }
        $hostOutput = if ($Standard) { 'hostpoolPrivateEndpointSubnetResourceId' } else { 'hostPoolPrivateEndpointSubnetResourceId' }
        $zones = @(
            @{ Name = 'filePrivateDnsZone'; Output = $fileOutput; Namespace = 'privatelink.file.core.windows.net' }
            @{ Name = 'vaultPrivateDnsZone'; Output = 'azureKeyVaultPrivateDnsZoneResourceId'; Namespace = 'privatelink.vaultcore.azure.net' }
            @{ Name = 'backupPrivateDnsZone'; Output = 'azureBackupPrivateDnsZoneResourceId'; Namespace = 'privatelink.eus.backup.windowsazure.com' }
            @{ Name = 'blobPrivateDnsZone'; Output = 'azureBlobPrivateDnsZoneResourceId'; Namespace = 'privatelink.blob.core.windows.net' }
            @{ Name = 'queuePrivateDnsZone'; Output = 'azureQueuePrivateDnsZoneResourceId'; Namespace = 'privatelink.queue.core.windows.net' }
        )
    }

    BeforeEach { $steps = New-ScenarioSteps }

    It 'keeps explanatory copy within its character budget across all conditional sections' {
        $text = @(Get-ExplanatoryText ($form.view.properties.steps | ForEach-Object { $_.elements }))
        $text.Count | Should -BeGreaterThan 0
        ($text -join '').Length | Should -BeLessOrEqual $CopyLimit
    }

    It 'offers only Private by default and Public, with one flat placement and no advanced allowlists' {
        $scenario = $sections.paasConnectivity.elements | Where-Object name -eq scenario
        $scenario.defaultValue | Should -Be 'Private connectivity'
        $scenario.constraints.allowedValues.value | Should -Be @('Private', 'Public')
        $placement.elements.name | Should -Be @('virtualNetwork', 'subnetsApi', 'subnet', 'enablePrivateDNSIntegration', 'privateDNSZonesSubscription', 'privateDNSZonesApi', 'filePrivateDnsZone', 'vaultPrivateDnsZone', 'backupPrivateDnsZone', 'blobPrivateDnsZone', 'queuePrivateDnsZone')
        foreach ($removed in @('storageNetworking', 'keyVaultNetworking', 'backupNetworking', 'diskNetworking', 'serviceEndpointVirtualNetworksApi')) {
            $zero.elements.name | Should -Not -Contain $removed
        }
        ($zero | ConvertTo-Json -Depth 100) | Should -Not -Match 'PermittedIPs|ServiceEndpointSubnets|EnabledWithRestrictions|scenario, ''Custom''|scenario, ''Restricted'''
        foreach ($removed in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
            $outputs.ContainsKey($removed) | Should -BeFalse
        }
    }

    It 'uses the common subnet only for new private PaaS consumers, never for AVD or VM placement' {
        (Invoke-CuiExpression $outputs.deployPrivateEndpoints $steps -PortalLambdaScope) | Should -BeTrue
        (Invoke-CuiExpression $outputs.paasPublicNetworkAccess $steps -PortalLambdaScope) | Should -Be 'Disabled'
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId')) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be '/subnets/preset'
        }
        if (-not $Standard) { (Invoke-CuiExpression $outputs.fslogixPrivateEndpoint $steps -PortalLambdaScope) | Should -BeTrue }
        $steps.zeroTrust.paasPlacement.Remove('subnet')
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId')) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'clears hidden PaaS selections for Public without altering AVD networking' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Public'
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $true
        (Invoke-CuiExpression $outputs.paasPublicNetworkAccess $steps -PortalLambdaScope) | Should -Be 'Enabled'
        (Invoke-CuiExpression $outputs.deployPrivateEndpoints $steps -PortalLambdaScope) | Should -BeFalse
        if (-not $Standard) { (Invoke-CuiExpression $outputs.fslogixPrivateEndpoint $steps -PortalLambdaScope) | Should -BeFalse }
        (Invoke-CuiExpression $placement.visible $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId') + @($zones.Output)) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
        (Invoke-CuiExpression $outputs[$hostOutput] $steps -PortalLambdaScope) | Should -Be '/subnets/avd-host'
        (Invoke-CuiExpression $outputs.workspaceFeedPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be '/subnets/avd-feed'
        (Invoke-CuiExpression $outputs.globalFeedPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be '/subnets/avd-global'
    }

    It 'does not manage adopted Storage, Key Vaults or Backup through stale hidden selections' {
        $steps.userProfiles.deployStorage = $false
        $steps.profiles.deployStorage = $false
        $steps.hosts.identity.source = 'existing'
        $steps.hosts.credentials.source = 'existing'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        $steps.profiles.storage.useExistingRecoveryServicesVault = $true
        (Invoke-CuiExpression $placement.visible $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId') + @($zones.Output)) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
        $steps.zeroTrust.keyManagement.keyManagementStorage = 'CustomerManaged'
        (Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be ''
    }

    It 'requires Backup DNS even with global PaaS integration off and clears optional DNS outputs' {
        $steps.zeroTrust.paasPlacement.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $controls.backupPrivateDnsZone.visible $steps -PortalLambdaScope) | Should -BeTrue
        $controls.backupPrivateDnsZone.constraints.required | Should -BeTrue
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be '/dns/backup'
        (Invoke-CuiExpression $controls.privateDNSZonesSubscription.visible $steps -PortalLambdaScope) | Should -BeTrue
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeTrue
        foreach ($zone in $zones | Where-Object Name -ne backupPrivateDnsZone) {
            (Invoke-CuiExpression $outputs[$zone.Output] $steps -PortalLambdaScope) | Should -Be ''
        }
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        $steps.profiles.storage.useExistingRecoveryServicesVault = $true
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $controls.privateDNSZonesSubscription.visible $steps -PortalLambdaScope) | Should -BeFalse
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeFalse
    }

    It 'adopts encryption and credentials vaults without losing placement for newly created Storage' {
        $steps.hosts.identity.source = 'existing'
        $steps.hosts.credentials.source = 'existing'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        $steps.profiles.storage.useExistingRecoveryServicesVault = $true
        $steps.zeroTrust.keyManagement.keyManagementStorage = 'CustomerManaged'
        (Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be '/subnets/preset'
        (Invoke-CuiExpression $outputs.azureKeyVaultPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be '/dns/vault'
        $steps.zeroTrust.keyManagement.useExistingEncryptionKv = $true
        (Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs.azureKeyVaultPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs[$storageSubnet] $steps -PortalLambdaScope) | Should -Be '/subnets/preset'
        (Invoke-CuiExpression $outputs[$fileOutput] $steps -PortalLambdaScope) | Should -Be '/dns/file'
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
    }

    It 'ignores hidden profile Storage CMK and Backup choices when another profile solution is active' {
        $steps.hosts.identity.source = 'existing'
        $steps.hosts.credentials.source = 'existing'
        $steps.userProfiles.profileSolution = 'None'
        $steps.profiles.profileSolution = 'None'
        $steps.zeroTrust.keyManagement.keyManagementStorage = 'CustomerManaged'
        (Invoke-CuiExpression $placement.visible $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId') + @($zones.Output)) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'treats an absent optional PaaS DNS checkbox as opt-out without suppressing mandatory Backup DNS' {
        $steps.zeroTrust.paasPlacement.Remove('enablePrivateDNSIntegration')
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be '/dns/backup'
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeTrue
        foreach ($zone in $zones | Where-Object Name -ne backupPrivateDnsZone) {
            (Invoke-CuiExpression $outputs[$zone.Output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'keeps Personal Disk Access on common placement and shared Blob DNS even when Backup is adopted' {
        if (-not $Standard) { return }
        $steps.controlPlane.hostPool.type = 'Personal'
        $steps.hosts.identity.source = 'existing'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        (Invoke-CuiExpression $placement.visible $steps -PortalLambdaScope) | Should -BeTrue
        (Invoke-CuiExpression $outputs[$storageSubnet] $steps -PortalLambdaScope) | Should -Be '/subnets/preset'
        (Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be '/dns/blob'
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs[$fileOutput] $steps -PortalLambdaScope) | Should -Be ''
        $steps.zeroTrust.paasPlacement.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        $steps.operationsAndMonitoring.backup.recoveryServices = $false
        (Invoke-CuiExpression $placement.visible $steps -PortalLambdaScope) | Should -BeFalse
    }

    It 'inherits AVD DNS only from an active private PaaS DNS selection and otherwise falls back to Basics' {
        $selector = $avd.privateDNSZonesSubscription
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Preset DNS'
        $steps.zeroTrust.paasPlacement.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Preset DNS'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        $steps.profiles.storage.useExistingRecoveryServicesVault = $true
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
        $steps.zeroTrust.paasPlacement.enablePrivateDNSIntegration = $true
        $steps.zeroTrust.paasConnectivity.scenario = 'Public'
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
        $steps.zeroTrust.paasPlacement.Remove('privateDNSZonesSubscription')
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
    }

    It 'keeps AVD routes and all three placements independent of PaaS and its DNS integration' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Public'
        $steps.zeroTrust.paasPlacement.enablePrivateDNSIntegration = $false
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $true
        foreach ($route in @('HostPool', 'FeedAndHostPool', 'All')) {
            $steps.zeroTrust.avdPrivateLink.privateRoutes = $route
            $steps.zeroTrust.avdPrivateLink.avdPrivateLinkConfig = $route
            (Invoke-CuiExpression $outputs.avdPrivateLinkPrivateRoutes $steps -PortalLambdaScope) | Should -Be $route
            (Invoke-CuiExpression $outputs[$hostOutput] $steps -PortalLambdaScope) | Should -Be '/subnets/avd-host'
            (Invoke-CuiExpression $outputs.workspaceFeedPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be $(if ($route -eq 'HostPool') { '' } else { '/subnets/avd-feed' })
            (Invoke-CuiExpression $outputs.globalFeedPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be $(if ($route -eq 'All') { '/subnets/avd-global' } else { '' })
        }
        $steps.zeroTrust.avdPrivateLink.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $outputs.avdPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs.globalFeedPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs[$hostOutput] $steps -PortalLambdaScope) | Should -Be '/subnets/avd-host'
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $false
        (Invoke-CuiExpression $outputs.avdPrivateLinkPrivateRoutes $steps -PortalLambdaScope) | Should -Be 'None'
        foreach ($output in @($hostOutput, 'workspaceFeedPrivateEndpointSubnetResourceId', 'globalFeedPrivateEndpointSubnetResourceId')) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'does not export global endpoint placement or DNS for an existing global-feed workspace' {
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $true
        $steps.controlPlane.workspacesApi = @{ value = @(@{ id = '/workspaces/global'; name = 'existing-global-feed' }) }
        (Invoke-CuiExpression $outputs.existingGlobalFeedResourceId $steps -PortalLambdaScope) | Should -Be '/workspaces/global'
        (Invoke-CuiExpression $outputs.globalFeedPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs.globalFeedPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs[$hostOutput] $steps -PortalLambdaScope) | Should -Be '/subnets/avd-host'
    }

    It 'guards cold and absent placement and DNS controls without emitting null IDs' {
        foreach ($inventory in @($null, @{}, @{ value = $null }, @{ value = @() })) {
            $steps.zeroTrust.paasPlacement.subnetsApi = $inventory
            $steps.zeroTrust.paasPlacement.privateDNSZonesApi = $inventory
            foreach ($control in @($controls.subnet) + @($zones | ForEach-Object { $controls[$_.Name] })) {
                { Invoke-CuiExpression $control.constraints.allowedValues $steps -PortalLambdaScope } | Should -Not -Throw
                { Invoke-CuiExpression $control.defaultValue $steps -PortalLambdaScope } | Should -Not -Throw
            }
        }
        $steps.zeroTrust.paasPlacement.Remove('virtualNetwork')
        (Invoke-CuiExpression $controls.subnetsApi.condition $steps -PortalLambdaScope) | Should -BeFalse
        $steps.zeroTrust.paasPlacement.Remove('privateDNSZonesSubscription')
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($zone in $zones) { $steps.zeroTrust.paasPlacement.Remove($zone.Name) }
        foreach ($zone in $zones) { (Invoke-CuiExpression $outputs[$zone.Output] $steps -PortalLambdaScope) | Should -Be '' }
        $steps.zeroTrust.Remove('paasPlacement')
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId')) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'filters VNets by host region and subnets by delegation while preserving resource IDs' {
        $inventory = @{ value = @(
            @{ name = 'eligible'; id = '/vnets/eligible'; location = 'eastus'; properties = @{ subnets = @(@{ properties = @{ delegations = @() } }) } }
            @{ name = 'other-region'; id = '/vnets/other-region'; location = 'westus'; properties = @{ subnets = @(@{ properties = @{ delegations = @() } }) } }
        ) }
        $steps.controlPlane.virtualNetworksApi = $inventory
        $steps.hosts.network.virtualNetworksApi = $inventory
        $values = Invoke-CuiExpression $controls.virtualNetwork.constraints.allowedValues $steps -PortalLambdaScope
        @($values | Where-Object { $_.value.id -eq '/vnets/eligible' }).Count | Should -Be 1
        @($values | Where-Object { $_.value.id -eq '/vnets/other-region' }).Count | Should -Be 0
        $steps.zeroTrust.paasPlacement.subnetsApi = @{ value = @(
            @{ name = 'endpoints'; id = '/subnets/eligible'; properties = @{ delegations = @() } }
            @{ name = 'delegated'; id = '/subnets/delegated'; properties = @{ delegations = @(@{ name = 'delegation' }) } }
        ) }
        $values = Invoke-CuiExpression $controls.subnet.constraints.allowedValues $steps -PortalLambdaScope
        @($values | Where-Object { $_.value.id -eq '/subnets/eligible' }).Count | Should -Be 1
        @($values | Where-Object { $_.value.id -eq '/subnets/delegated' }).Count | Should -Be 0
        $controls.subnet.constraints.required | Should -BeTrue
    }

    It 'filters the shared DNS inventory by namespace with safe defaults and optional Queue' {
        $inventory = @($zones | ForEach-Object { @{ name = $_.Namespace; id = "/zones/$($_.Name)" } }) + @(@{ name = 'unrelated.example'; id = '/zones/unrelated' })
        $steps.zeroTrust.paasPlacement.privateDNSZonesApi = @{ value = $inventory }
        foreach ($zone in $zones) {
            $control = $controls[$zone.Name]
            $values = Invoke-CuiExpression $control.constraints.allowedValues $steps -PortalLambdaScope
            @($values | Where-Object value -eq "/zones/$($zone.Name)").Count | Should -Be 1
            @($values | Where-Object value -eq '/zones/unrelated').Count | Should -Be 0
            $control.constraints.required | Should -Be ($zone.Name -ne 'queuePrivateDnsZone')
        }
    }
}
