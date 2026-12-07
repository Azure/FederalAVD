BeforeDiscovery {
    $scenarioForms = @(
        @{ Folder = 'hostpools'; Standard = $true; CopyLimit = 16000 }
        @{ Folder = 'automatedHostPools'; Standard = $false; CopyLimit = 12000 }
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
                identity = @{ source = 'manual'; deployKeyVault = $true }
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
                keyManagement = @{
                    keyManagementDisks = 'PlatformManaged'; keyManagementStorage = 'PlatformManaged'
                    keyManagementRecoveryServicesVault = 'PlatformManaged'; useExistingEncryptionKv = $false
                    existingEncryptionKeyVault = @{ id = '/vault/encryption-existing' }
                }
                paasConnectivity = @{
                    scenario = 'Private'
                    storagePrivateEndpoint = $true; keyVaultPrivateEndpoint = $true; diskPrivateEndpoint = $true
                    storagePublicNetworkAccess = 'Disabled'; keyVaultPublicNetworkAccess = 'Disabled'
                    storagePermittedIPs = @(); keyVaultPermittedIPs = @()
                    storageServiceEndpointSubnets = @('/subnets/storage-source', '')
                    keyVaultServiceEndpointSubnets = @('/subnets/vault-source', '')
                    virtualNetwork = @{ id = '/vnets/preset' }; subnetsApi = @{}; subnet = @{ id = '/subnets/preset' }
                    enablePrivateDNSIntegration = $true
                    privateDNSZonesSubscription = @{ id = '/subscriptions/preset-dns'; displayName = 'Preset DNS' }
                    privateDNSZonesApi = @{}
                    filePrivateDnsZone = '/dns/file'; vaultPrivateDnsZone = '/dns/vault'
                    backupPrivateDnsZone = '/dns/backup'; blobPrivateDnsZone = '/dns/blob'; queuePrivateDnsZone = '/dns/queue'
                }
                backupConnectivity = @{ scenario = 'Private'; backupPrivateEndpoint = $true; backupPublicNetworkAccess = 'Disabled' }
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

Describe 'Standard host-pool encryption vault choice' {
    It 'places shared vault and secret creation above all manual credential fields' {
        $form = Get-Content (Join-Path $repoRoot 'deployments/hostpools/uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $identity = (($form.view.properties.steps | Where-Object name -eq hosts).elements | Where-Object name -eq identity)
        $names = @($identity.elements.name)
        $control = $identity.elements | Where-Object name -eq deployKeyVault
        $control.label | Should -Be 'Create the Shared AVD Service Key Vault and Create the Following Secrets'
        $control.defaultValue | Should -BeTrue
        [array]::IndexOf($names, 'deployKeyVault') | Should -Be ([array]::IndexOf($names, 'source') + 1)
        foreach ($name in @('domainJoinUserPrincipalName', 'domainJoinUserPassword', 'localAdminUsername', 'localAdminPassword')) {
            [array]::IndexOf($names, 'deployKeyVault') | Should -BeLessThan ([array]::IndexOf($names, $name))
        }
        $state = New-ScenarioSteps
        Invoke-CuiExpression $control.visible $state | Should -BeTrue
        $state.hosts.identity.source = 'keyVault'
        Invoke-CuiExpression $control.visible $state | Should -BeFalse
    }

    It 'requires an explicit create-new or use-existing choice for CMK' {
        $form = Get-Content (Join-Path $repoRoot 'deployments/hostpools/uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $keyManagement = (($form.view.properties.steps | Where-Object name -eq zeroTrust).elements | Where-Object name -eq keyManagement)
        $choice = $keyManagement.elements | Where-Object name -eq useExistingEncryptionKv
        $selector = $keyManagement.elements | Where-Object name -eq existingEncryptionKeyVault
        $choice.type | Should -Be 'Microsoft.Common.DropDown'
        $choice.constraints.required | Should -BeTrue
        $choice.defaultValue | Should -Be 'Create a new shared AVD Key Vault'
        @($choice.constraints.allowedValues.label) | Should -Be @('Create a new shared AVD Key Vault', 'Use an existing Key Vault')
        @($choice.constraints.allowedValues.value) | Should -Be @($false, $true)
        $state = New-ScenarioSteps
        Invoke-CuiExpression $choice.visible $state | Should -BeFalse
        foreach ($category in @('keyManagementDisks', 'keyManagementStorage', 'keyManagementRecoveryServicesVault')) {
            foreach ($keyType in @('CustomerManaged', 'CustomerManagedHSM')) {
                $state = New-ScenarioSteps
                $state.zeroTrust.keyManagement[$category] = $keyType
                Invoke-CuiExpression $choice.visible $state | Should -BeTrue
                foreach ($useExisting in @($false, $true)) {
                    $state.zeroTrust.keyManagement.useExistingEncryptionKv = $useExisting
                    Invoke-CuiExpression $selector.visible $state | Should -Be $useExisting
                    Invoke-CuiExpression $selector.constraints.required $state | Should -Be $useExisting
                    Invoke-CuiExpression $form.view.outputs.parameters.existingEncryptionKeyVaultResourceId $state |
                        Should -Be $(if ($useExisting) { '/vault/encryption-existing' } else { '' })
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
        $placement = $sections.paasConnectivity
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

    It 'defaults to public BYOD clients with private session-host connections and public discovery' {
        $routeName = if ($Standard) { 'avdPrivateLinkConfig' } else { 'privateRoutes' }
        $accessName = if ($Standard) { 'hostpoolPublicNetworkAccess' } else { 'hostPoolPublicNetworkAccess' }
        $feedName = if ($Standard) { 'feedWorkspacePublicNetworkAccess' } else { 'workspacePublicNetworkAccess' }
        foreach ($workspaceMode in @('create', 'update')) {
            $steps.controlPlane.workspace = @{ createOption = $workspaceMode }
            $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $avd.enablePrivateLink.defaultValue
            $routeLabel = Invoke-CuiExpression $avd[$routeName].defaultValue $steps
            $steps.zeroTrust.avdPrivateLink[$routeName] = ($avd[$routeName].constraints.allowedValues | Where-Object label -CEQ $routeLabel).value
            $steps.zeroTrust.avdPrivateLink[$accessName] = ($avd[$accessName].constraints.allowedValues | Where-Object label -CEQ $avd[$accessName].defaultValue).value
            $steps.zeroTrust.avdPrivateLink[$feedName] = ($avd[$feedName].constraints.allowedValues | Where-Object label -CEQ $avd[$feedName].defaultValue).value
            Invoke-CuiExpression $outputs.avdPrivateLinkPrivateRoutes $steps | Should -Be $(if ($workspaceMode -eq 'create') { 'FeedAndHostPool' } else { 'HostPool' })
            Invoke-CuiExpression $outputs.hostPoolPublicNetworkAccess $steps | Should -Be 'EnabledForClientsOnly'
            Invoke-CuiExpression $outputs.workspaceFeedPublicNetworkAccess $steps | Should -Be 'Enabled'
            Invoke-CuiExpression $outputs[$hostOutput] $steps | Should -Be '/subnets/avd-host'
            Invoke-CuiExpression $outputs.workspaceFeedPrivateEndpointSubnetResourceId $steps | Should -Be $(if ($workspaceMode -eq 'create') { '/subnets/avd-feed' } else { '' })
            Invoke-CuiExpression $outputs.globalFeedPrivateEndpointSubnetResourceId $steps | Should -Be ''
            Invoke-CuiExpression $outputs.storagePublicNetworkAccess $steps | Should -Be 'Disabled'
            Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $steps | Should -Be 'Disabled'
            Invoke-CuiExpression $outputs.backupPublicNetworkAccess $steps | Should -Be 'Disabled'
        }
    }

    It 'honors explicit private-only clients and clears private endpoints when Private Link is disabled' {
        $routeName = if ($Standard) { 'avdPrivateLinkConfig' } else { 'privateRoutes' }
        $accessName = if ($Standard) { 'hostpoolPublicNetworkAccess' } else { 'hostPoolPublicNetworkAccess' }
        $feedName = if ($Standard) { 'feedWorkspacePublicNetworkAccess' } else { 'workspacePublicNetworkAccess' }
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $true
        $steps.zeroTrust.avdPrivateLink[$routeName] = 'FeedAndHostPool'
        $steps.zeroTrust.avdPrivateLink[$accessName] = 'Disabled'
        $steps.zeroTrust.avdPrivateLink[$feedName] = 'Disabled'
        Invoke-CuiExpression $outputs.hostPoolPublicNetworkAccess $steps | Should -Be 'Disabled'
        Invoke-CuiExpression $outputs.workspaceFeedPublicNetworkAccess $steps | Should -Be 'Disabled'
        Invoke-CuiExpression $outputs[$hostOutput] $steps | Should -Be '/subnets/avd-host'
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $false
        Invoke-CuiExpression $outputs.avdPrivateLinkPrivateRoutes $steps | Should -Be 'None'
        Invoke-CuiExpression $outputs.hostPoolPublicNetworkAccess $steps | Should -Be 'Enabled'
        Invoke-CuiExpression $outputs.workspaceFeedPublicNetworkAccess $steps | Should -Be 'Enabled'
        foreach ($outputName in @($hostOutput, 'workspaceFeedPrivateEndpointSubnetResourceId', 'globalFeedPrivateEndpointSubnetResourceId')) {
            Invoke-CuiExpression $outputs[$outputName] $steps | Should -Be ''
        }
    }

    It 'starts Advanced private and ignores stale Advanced state when returning to presets' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Custom'
        foreach ($family in @('storage', 'keyVault')) {
            $controls["${family}PrivateEndpoint"].defaultValue | Should -BeTrue
            $controls["${family}PublicNetworkAccess"].defaultValue | Should -Be 'Disabled'
            Invoke-CuiExpression $outputs["${family}PublicNetworkAccess"] $steps | Should -Be 'Disabled'
        }
        $steps.zeroTrust.paasConnectivity.storagePrivateEndpoint = $false
        $steps.zeroTrust.paasConnectivity.keyVaultPrivateEndpoint = $false
        $steps.zeroTrust.paasConnectivity.storagePublicNetworkAccess = 'Enabled'
        $steps.zeroTrust.paasConnectivity.keyVaultPublicNetworkAccess = 'Enabled'
        $steps.zeroTrust.paasConnectivity.scenario = 'Private'
        $storageFlag = if ($Standard) { 'storagePrivateEndpoint' } else { 'fslogixPrivateEndpoint' }
        foreach ($flag in @($storageFlag, 'keyVaultPrivateEndpoint')) {
            Invoke-CuiExpression $outputs[$flag] $steps | Should -BeTrue
        }
        foreach ($mode in @('storagePublicNetworkAccess', 'keyVaultPublicNetworkAccess')) {
            Invoke-CuiExpression $outputs[$mode] $steps | Should -Be 'Disabled'
        }
    }

    It 'supports IP-only restricted Storage alongside private Key Vault and public Backup' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Custom'
        $steps.zeroTrust.paasConnectivity.storagePrivateEndpoint = $false
        $steps.zeroTrust.paasConnectivity.storagePublicNetworkAccess = 'EnabledWithRestrictions'
        $steps.zeroTrust.paasConnectivity.storagePermittedIPs = @(@{ value = '203.0.113.10' }, @{ value = '' })
        $steps.zeroTrust.paasConnectivity.storageServiceEndpointSubnets = @()
        $steps.zeroTrust.backupConnectivity.scenario = 'Public'
        Invoke-CuiExpression $controls.storageServiceEndpointSubnets.constraints.required $steps | Should -BeFalse
        Invoke-CuiExpression $outputs.storagePermittedIPs $steps | Should -Be @('203.0.113.10')
        Invoke-CuiExpression $outputs[$storageSubnet] $steps | Should -Be ''
        Invoke-CuiExpression $outputs[$fileOutput] $steps | Should -Be ''
        Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps | Should -Be '/subnets/preset'
        Invoke-CuiExpression $outputs.azureKeyVaultPrivateDnsZoneResourceId $steps | Should -Be '/dns/vault'
        Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps | Should -Be ''
        $steps.zeroTrust.paasConnectivity.scenario = 'Restricted'
        Invoke-CuiExpression $controls.storageServiceEndpointSubnets.constraints.required $steps | Should -BeTrue
        Invoke-CuiExpression $controls.storageEmptyAllowlistWarning.visible $steps | Should -BeTrue
        (Invoke-CuiExpression $outputs.storagePermittedIPs $steps).Count | Should -Be 0
    }

    It 'keeps Personal Disk Access private independently of public Backup and adopted vaults' {
        if (-not $Standard) { return }
        $steps.controlPlane.hostPool.type = 'Personal'
        $steps.hosts.identity.source = 'existing'
        $steps.zeroTrust.paasConnectivity.scenario = 'Custom'
        $steps.zeroTrust.paasConnectivity.storagePrivateEndpoint = $false
        $steps.zeroTrust.paasConnectivity.keyVaultPrivateEndpoint = $false
        $steps.zeroTrust.backupConnectivity.scenario = 'Public'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        Invoke-CuiExpression $outputs.diskPrivateEndpoint $steps | Should -BeTrue
        Invoke-CuiExpression $controls.virtualNetwork.visible $steps | Should -BeTrue
        Invoke-CuiExpression $outputs[$storageSubnet] $steps | Should -Be '/subnets/preset'
        Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $steps | Should -Be '/dns/blob'
        $steps.zeroTrust.paasConnectivity.diskPrivateEndpoint = $false
        Invoke-CuiExpression $controls.virtualNetwork.visible $steps | Should -BeFalse
        Invoke-CuiExpression $outputs[$storageSubnet] $steps | Should -Be ''
        Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $steps | Should -Be ''
    }

    It 'keeps explanatory copy within its character budget across all conditional sections' {
        $text = @(Get-ExplanatoryText ($form.view.properties.steps | ForEach-Object { $_.elements }))
        $text.Count | Should -BeGreaterThan 0
        ($text -join '').Length | Should -BeLessOrEqual $CopyLimit
    }

    It 'offers private presets and Advanced with independent service controls' {
        $scenario = $sections.paasConnectivity.elements | Where-Object name -eq scenario
        $scenario.defaultValue | Should -Be 'Private connectivity'
        $scenario.constraints.allowedValues.value | Should -Be @('Private', 'Restricted', 'Public', 'Custom')
        ($scenario.constraints.allowedValues | Where-Object value -eq Public).description | Should -Match 'not recommended'
        $placementNames = @('virtualNetwork', 'subnetsApi', 'subnet', 'enablePrivateDNSIntegration', 'privateDNSZonesSubscription', 'privateDNSZonesApi', 'filePrivateDnsZone', 'vaultPrivateDnsZone', 'backupPrivateDnsZone', 'blobPrivateDnsZone', 'queuePrivateDnsZone')
        @($placement.elements | Where-Object name -in $placementNames).name | Should -Be $placementNames
        $placement.elements[0].name | Should -Be 'scenario'
        foreach ($removed in @('paasPlacement', 'storageNetworking', 'keyVaultNetworking', 'backupNetworking', 'diskNetworking')) {
            $zero.elements.name | Should -Not -Contain $removed
        }
        $placement.elements.type | Should -Not -Contain 'Microsoft.Common.Section'
        ($form | ConvertTo-Json -Depth 100) | Should -Not -Match 'paasPlacement'
        foreach ($name in @('storagePrivateEndpoint', 'keyVaultPrivateEndpoint', 'storagePublicNetworkAccess', 'keyVaultPublicNetworkAccess', 'storagePermittedIPs', 'keyVaultPermittedIPs')) {
            $controls.ContainsKey($name) | Should -BeTrue
        }
        $sections.backupConnectivity | Should -Not -BeNullOrEmpty
        foreach ($removed in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds', 'paasPublicNetworkAccess')) {
            $outputs.ContainsKey($removed) | Should -BeFalse
        }
    }

    It 'keeps the Public warning conditional without restoring the removed advanced guidance' {
        $info = $sections.paasConnectivity.elements | Where-Object name -eq advancedNetworkingInfo
        $warning = $sections.paasConnectivity.elements | Where-Object name -eq publicAccessWarning
        $info | Should -BeNullOrEmpty
        $warning.type | Should -Be 'Microsoft.Common.InfoBox'
        $warning.options.style | Should -Be 'Warning'
        foreach ($mode in @('Private', 'Restricted', 'Public', 'Restricted', 'Private')) {
            $steps.zeroTrust.paasConnectivity.scenario = $mode
            Invoke-CuiExpression $warning.visible $steps | Should -Be ($mode -eq 'Public')
        }
    }

    It 'keeps merged private placement controls conditional across connectivity changes' {
        foreach ($mode in @('Private', 'Restricted', 'Public', 'Private')) {
            $steps.zeroTrust.paasConnectivity.scenario = $mode
            foreach ($name in @('virtualNetwork', 'subnet', 'enablePrivateDNSIntegration')) {
                Invoke-CuiExpression $controls[$name].visible $steps |
                    Should -BeTrue
            }
        }
    }

    It 'aligns shared Zero Trust guidance and connectivity ordering between both forms' {
        $intro = $zero.elements | Where-Object name -eq zeroTrusttextBlock1
        $intro.options.text | Should -Be 'Configure encryption and private connectivity.'
        $placement.label | Should -Be 'PaaS connectivity'
        $names = @($placement.elements.name)
        [array]::IndexOf($names, 'loading') | Should -BeLessThan ([array]::IndexOf($names, 'storageServiceEndpointSubnets'))
        [array]::IndexOf($names, 'partial') | Should -BeLessThan ([array]::IndexOf($names, 'storageServiceEndpointSubnets'))
        $keys = $sections.keyManagement.elements
        $keys.name | Should -Contain 'keyManagementSessionHostsTextBlock1'
        $keys.name | Should -Contain 'keyManagementStorageTextBlock1'
    }

    It 'clears stale service-endpoint selections outside Restricted and separates the two service lists' {
        foreach ($mode in @('Private', 'Restricted', 'Public')) {
            $steps.zeroTrust.paasConnectivity.scenario = $mode
            Invoke-CuiExpression $outputs.storagePublicNetworkAccess $steps |
                Should -Be $(switch ($mode) { Private { 'Disabled' }; Restricted { 'EnabledWithRestrictions' }; Public { 'Enabled' } })
            Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $steps |
                Should -Be $(switch ($mode) { Private { 'Disabled' }; Restricted { 'EnabledWithRestrictions' }; Public { 'Enabled' } })
            Invoke-CuiExpression $outputs.backupPublicNetworkAccess $steps |
                Should -Be 'Disabled'
            foreach ($name in @('storagePermittedIPs', 'keyVaultPermittedIPs')) {
                (Invoke-CuiExpression $outputs[$name] $steps).Count | Should -Be 0
            }
            foreach ($pair in @(
                @{ Control = 'storageServiceEndpointSubnets'; Output = 'storageServiceEndpointSubnetResourceIds'; Id = '/subnets/storage-source' }
                @{ Control = 'keyVaultServiceEndpointSubnets'; Output = 'keyVaultServiceEndpointSubnetResourceIds'; Id = '/subnets/vault-source' }
            )) {
                $control = $sections.paasConnectivity.elements | Where-Object name -eq $pair.Control
                Invoke-CuiExpression $control.visible $steps | Should -Be ($mode -eq 'Restricted')
                Invoke-CuiExpression $control.constraints.required $steps | Should -Be ($mode -eq 'Restricted')
                (Invoke-CuiExpression $outputs[$pair.Output] $steps -PortalLambdaScope) -join ',' |
                    Should -Be $(if ($mode -eq 'Restricted') { $pair.Id } else { '' })
            }
        }
    }

    It 'requires an explicit restricted Key Vault client path instead of silently changing the mode' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Restricted'
        foreach ($selection in @($null, @(), @(''), @('', ''))) {
            $steps.zeroTrust.paasConnectivity.keyVaultServiceEndpointSubnets = $selection
            Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $steps | Should -Be 'EnabledWithRestrictions'
            Invoke-CuiExpression $controls.keyVaultServiceEndpointSubnets.constraints.required $steps | Should -BeTrue
            Invoke-CuiExpression $controls.keyVaultEmptyAllowlistWarning.visible $steps | Should -BeTrue
            Invoke-CuiExpression $outputs.storagePublicNetworkAccess $steps | Should -Be 'EnabledWithRestrictions'
            Invoke-CuiExpression $outputs.backupPublicNetworkAccess $steps | Should -Be 'Disabled'
        }
        $steps.zeroTrust.paasConnectivity.keyVaultServiceEndpointSubnets = @('/subnets/vault-source', '')
        Invoke-CuiExpression $outputs.keyVaultPublicNetworkAccess $steps | Should -Be 'EnabledWithRestrictions'
    }

    It 'keeps Backup private when Storage and Key Vault use Restricted, independently of AVD' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Restricted'
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $true
        Invoke-CuiExpression $outputs.deployPrivateEndpoints $steps | Should -BeFalse
        if (-not $Standard) { Invoke-CuiExpression $outputs.fslogixPrivateEndpoint $steps | Should -BeFalse }
        Invoke-CuiExpression $controls.virtualNetwork.visible $steps | Should -BeTrue
        Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps | Should -Be '/subnets/preset'
        Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps | Should -Be '/dns/backup'
        foreach ($name in @($storageSubnet, $fileOutput, 'azureKeyVaultPrivateDnsZoneResourceId')) {
            Invoke-CuiExpression $outputs[$name] $steps | Should -Be ''
        }
        Invoke-CuiExpression $outputs[$hostOutput] $steps | Should -Be '/subnets/avd-host'
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $false
        Invoke-CuiExpression $outputs[$hostOutput] $steps | Should -Be ''
    }

    It 'does not prompt for or forward stale allowlists when Storage and vaults are adopted' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Restricted'
        $steps.userProfiles.deployStorage = $false
        $steps.profiles.deployStorage = $false
        $steps.hosts.identity.source = 'existing'
        $steps.hosts.credentials.source = 'existing'
        foreach ($pair in @(
            @{ Control = 'storageServiceEndpointSubnets'; Output = 'storageServiceEndpointSubnetResourceIds' }
            @{ Control = 'keyVaultServiceEndpointSubnets'; Output = 'keyVaultServiceEndpointSubnetResourceIds' }
        )) {
            $control = $sections.paasConnectivity.elements | Where-Object name -eq $pair.Control
            Invoke-CuiExpression $control.visible $steps | Should -BeFalse
            Invoke-CuiExpression $control.constraints.required $steps | Should -BeFalse
            (Invoke-CuiExpression $outputs[$pair.Output] $steps -PortalLambdaScope).Count | Should -Be 0
        }
        Invoke-CuiExpression $sections.serviceEndpointVirtualNetworksApi.condition $steps | Should -BeFalse
        $steps.zeroTrust.keyManagement.keyManagementStorage = 'CustomerManaged'
        $vault = $sections.paasConnectivity.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        Invoke-CuiExpression $vault.visible $steps | Should -BeFalse
        $steps.zeroTrust.keyManagement.keyManagementDisks = 'CustomerManaged'
        Invoke-CuiExpression $vault.visible $steps | Should -BeTrue
        $steps.zeroTrust.keyManagement.useExistingEncryptionKv = $true
        Invoke-CuiExpression $vault.visible $steps | Should -BeFalse
    }

    It 'does not apply hidden Azure Files allowlists to NetApp or inactive profiles' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Restricted'
        $control = $sections.paasConnectivity.elements | Where-Object name -eq storageServiceEndpointSubnets
        $steps.userProfiles.storageService = 'AzureNetAppFiles'
        $steps.profiles.storage.service = 'AzureNetAppFiles'
        Invoke-CuiExpression $control.visible $steps | Should -BeFalse
        (Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $steps -PortalLambdaScope).Count | Should -Be 0
        $steps.userProfiles.storageService = 'AzureFiles'
        $steps.profiles.storage.service = 'AzureFiles'
        $steps.userProfiles.profileSolution = 'None'
        $steps.profiles.profileSolution = 'None'
        Invoke-CuiExpression $control.constraints.required $steps | Should -BeFalse
        (Invoke-CuiExpression $outputs.storageServiceEndpointSubnetResourceIds $steps -PortalLambdaScope).Count | Should -Be 0
    }

    It 'removes obsolete guidance that tied Backup networking to the Storage and Key Vault preset' {
        $info = $sections.paasConnectivity.elements | Where-Object name -eq restrictedBackupInfo
        $info | Should -BeNullOrEmpty
    }

    It 'keeps cold and paginated subnet inventory explicit without choosing a source automatically' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Restricted'
        $api = $sections.serviceEndpointVirtualNetworksApi
        $api.request.transforms.loaded | Should -Be '`true`'
        $api.request.transforms.nextLink | Should -Be 'nextLink'
        Invoke-CuiExpression $api.condition $steps | Should -BeTrue
        $loading = $sections.paasConnectivity.elements | Where-Object name -eq loading
        $partial = $sections.paasConnectivity.elements | Where-Object name -eq partial
        foreach ($cold in @($null, @{}, @{ transformed = @{} })) {
            $steps.zeroTrust.serviceEndpointVirtualNetworksApi = $cold
            Invoke-CuiExpression $loading.visible $steps | Should -BeTrue
        }
        $steps.zeroTrust.serviceEndpointVirtualNetworksApi = @{
            transformed = @{ loaded = $true; subnets = @(); vnets = @(); vnetRegions = ''; nextLink = 'next-page' }
        }
        Invoke-CuiExpression $loading.visible $steps | Should -BeFalse
        Invoke-CuiExpression $partial.visible $steps | Should -BeTrue
        foreach ($name in @('storageServiceEndpointSubnets', 'keyVaultServiceEndpointSubnets')) {
            $control = $sections.paasConnectivity.elements | Where-Object name -eq $name
            (Invoke-CuiExpression $control.constraints.allowedValues $steps -PortalLambdaScope).Count | Should -Be 0
            (Invoke-CuiExpression $control.defaultValue $steps).Count | Should -Be 0
        }
    }

    It 'filters restricted sources by service endpoint and Storage region without cross-lambda scope' {
        $east = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/east'
        $west = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/west'
        $subnets = @(
            @{ name = 'storage'; id = "$east/subnets/storage"; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.Storage' }) } }
            @{ name = 'vault'; id = "$east/subnets/vault"; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.KeyVault' }) } }
            @{ name = 'regional'; id = "$west/subnets/regional"; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.Storage' }) } }
            @{ name = 'global'; id = "$west/subnets/global"; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.Storage.Global' }) } }
            @{ name = 'vault'; id = "$west/subnets/vault"; properties = @{ serviceEndpoints = @(@{ service = 'Microsoft.KeyVault' }) } }
            @{ name = 'none'; id = "$east/subnets/none"; properties = @{} }
        )
        $steps.zeroTrust.serviceEndpointVirtualNetworksApi = @{
            transformed = @{
                loaded = $true; subnets = $subnets; vnetRegions = "$east=eastus|$west=westus"
                vnets = @(@{ id = $east; location = 'eastus' }, @{ id = $west; location = 'westus' })
            }
        }
        $storage = $sections.paasConnectivity.elements | Where-Object name -eq storageServiceEndpointSubnets
        $vault = $sections.paasConnectivity.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        @((Invoke-CuiExpression $storage.constraints.allowedValues $steps -PortalLambdaScope).value) |
            Should -Be @("$east/subnets/storage", "$west/subnets/global")
        @((Invoke-CuiExpression $vault.constraints.allowedValues $steps -PortalLambdaScope).value) |
            Should -Be @("$east/subnets/vault", "$west/subnets/vault")
    }

    It 'uses the common subnet only for new private PaaS consumers, never for AVD or VM placement' {
        (Invoke-CuiExpression $outputs.deployPrivateEndpoints $steps -PortalLambdaScope) | Should -BeTrue
        (Invoke-CuiExpression $outputs.storagePublicNetworkAccess $steps -PortalLambdaScope) | Should -Be 'Disabled'
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId')) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be '/subnets/preset'
        }
        if (-not $Standard) { (Invoke-CuiExpression $outputs.fslogixPrivateEndpoint $steps -PortalLambdaScope) | Should -BeTrue }
        $steps.zeroTrust.paasConnectivity.Remove('subnet')
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId')) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'clears hidden PaaS selections for Public without altering AVD networking' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Public'
        $steps.zeroTrust.backupConnectivity.scenario = 'Public'
        $steps.zeroTrust.avdPrivateLink.enablePrivateLink = $true
        (Invoke-CuiExpression $outputs.storagePublicNetworkAccess $steps -PortalLambdaScope) | Should -Be 'Enabled'
        (Invoke-CuiExpression $outputs.deployPrivateEndpoints $steps -PortalLambdaScope) | Should -BeFalse
        if (-not $Standard) { (Invoke-CuiExpression $outputs.fslogixPrivateEndpoint $steps -PortalLambdaScope) | Should -BeFalse }
        (Invoke-CuiExpression $controls.virtualNetwork.visible $steps -PortalLambdaScope) | Should -BeFalse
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
        (Invoke-CuiExpression $controls.virtualNetwork.visible $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId') + @($zones.Output)) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
        $steps.zeroTrust.keyManagement.keyManagementStorage = 'CustomerManaged'
        (Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be ''
    }

    It 'hides all PaaS DNS controls and opts Backup into external DNS when integration is unchecked' {
        $controls.enablePrivateDNSIntegration.type | Should -Be 'Microsoft.Common.CheckBox'
        $controls.enablePrivateDNSIntegration.defaultValue | Should -BeTrue
        $avd.enablePrivateDNSIntegration.type | Should -Be 'Microsoft.Common.CheckBox'
        $avd.enablePrivateDNSIntegration.defaultValue | Should -BeTrue
        $steps.zeroTrust.paasConnectivity.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $controls.backupPrivateDnsZone.visible $steps -PortalLambdaScope) | Should -BeFalse
        $controls.backupPrivateDnsZone.constraints.required | Should -BeTrue
        (Invoke-CuiExpression $outputs.backupPrivateDnsZoneIntegration $steps) | Should -BeFalse
        (Invoke-CuiExpression $outputs.deployPrivateEndpoints $steps) | Should -BeTrue
        (Invoke-CuiExpression $controls.privateDNSZonesSubscription.visible $steps -PortalLambdaScope) | Should -BeFalse
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($zone in $zones) {
            (Invoke-CuiExpression $controls[$zone.Name].visible $steps) | Should -BeFalse
            (Invoke-CuiExpression $outputs[$zone.Output] $steps -PortalLambdaScope) | Should -Be ''
        }
        $steps.zeroTrust.paasConnectivity.enablePrivateDNSIntegration = $true
        (Invoke-CuiExpression $outputs.backupPrivateDnsZoneIntegration $steps) | Should -BeTrue
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps) | Should -Be '/dns/backup'
        (Invoke-CuiExpression $controls.backupPrivateDnsZone.visible $steps) | Should -BeTrue
        (Invoke-CuiExpression $controls.privateDNSZonesSubscription.visible $steps) | Should -BeTrue
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps) | Should -BeTrue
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
        (Invoke-CuiExpression $controls.virtualNetwork.visible $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($output in @($storageSubnet, 'operationsPrivateEndpointSubnetResourceId') + @($zones.Output)) {
            (Invoke-CuiExpression $outputs[$output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'treats an absent PaaS DNS checkbox as external DNS without exporting stale zone IDs' {
        $steps.zeroTrust.paasConnectivity.Remove('enablePrivateDNSIntegration')
        (Invoke-CuiExpression $outputs.backupPrivateDnsZoneIntegration $steps) | Should -BeFalse
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($zone in $zones) {
            (Invoke-CuiExpression $outputs[$zone.Output] $steps -PortalLambdaScope) | Should -Be ''
        }
    }

    It 'keeps Personal Disk Access on common placement and shared Blob DNS even when Backup is adopted' {
        if (-not $Standard) { return }
        $steps.controlPlane.hostPool.type = 'Personal'
        $steps.hosts.identity.source = 'existing'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        (Invoke-CuiExpression $controls.virtualNetwork.visible $steps -PortalLambdaScope) | Should -BeTrue
        (Invoke-CuiExpression $outputs[$storageSubnet] $steps -PortalLambdaScope) | Should -Be '/subnets/preset'
        (Invoke-CuiExpression $outputs.operationsPrivateEndpointSubnetResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be '/dns/blob'
        (Invoke-CuiExpression $outputs.azureBackupPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        (Invoke-CuiExpression $outputs[$fileOutput] $steps -PortalLambdaScope) | Should -Be ''
        $steps.zeroTrust.paasConnectivity.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $outputs.azureBlobPrivateDnsZoneResourceId $steps -PortalLambdaScope) | Should -Be ''
        $steps.operationsAndMonitoring.backup.recoveryServices = $false
        (Invoke-CuiExpression $controls.virtualNetwork.visible $steps -PortalLambdaScope) | Should -BeFalse
    }

    It 'inherits AVD DNS only from an active private PaaS DNS selection and otherwise falls back to Basics' {
        $selector = $avd.privateDNSZonesSubscription
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Preset DNS'
        $steps.zeroTrust.paasConnectivity.enablePrivateDNSIntegration = $false
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
        $steps.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        $steps.profiles.storage.useExistingRecoveryServicesVault = $true
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
        $steps.zeroTrust.paasConnectivity.enablePrivateDNSIntegration = $true
        $steps.zeroTrust.paasConnectivity.scenario = 'Public'
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
        $steps.zeroTrust.paasConnectivity.Remove('privateDNSZonesSubscription')
        (Invoke-CuiExpression $selector.defaultValue $steps -PortalLambdaScope) | Should -Be 'Deployment subscription'
    }

    It 'keeps AVD routes and all three placements independent of PaaS and its DNS integration' {
        $steps.zeroTrust.paasConnectivity.scenario = 'Public'
        $steps.zeroTrust.paasConnectivity.enablePrivateDNSIntegration = $false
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

    It 'guards cold defaults and absent placement and DNS controls without emitting null IDs' {
        foreach ($inventory in @($null, @{}, @{ value = $null }, @{ value = @() })) {
            $steps.zeroTrust.paasConnectivity.subnetsApi = $inventory
            $steps.zeroTrust.paasConnectivity.privateDNSZonesApi = $inventory
            foreach ($control in @($controls.subnet) + @($zones | ForEach-Object { $controls[$_.Name] })) {
                { Invoke-CuiExpression $control.defaultValue $steps -PortalLambdaScope } | Should -Not -Throw
            }
        }
        $steps.zeroTrust.paasConnectivity.subnetsApi = @{ value = @() }
        $steps.zeroTrust.paasConnectivity.privateDNSZonesApi = @{ value = @() }
        foreach ($control in @($controls.subnet) + @($zones | ForEach-Object { $controls[$_.Name] })) {
            { Invoke-CuiExpression $control.constraints.allowedValues $steps -PortalLambdaScope } | Should -Not -Throw
        }
        $steps.zeroTrust.paasConnectivity.Remove('virtualNetwork')
        (Invoke-CuiExpression $controls.subnetsApi.condition $steps -PortalLambdaScope) | Should -BeFalse
        $steps.zeroTrust.paasConnectivity.Remove('privateDNSZonesSubscription')
        (Invoke-CuiExpression $controls.privateDNSZonesApi.condition $steps -PortalLambdaScope) | Should -BeFalse
        foreach ($zone in $zones) { $steps.zeroTrust.paasConnectivity.Remove($zone.Name) }
        foreach ($zone in $zones) { (Invoke-CuiExpression $outputs[$zone.Output] $steps -PortalLambdaScope) | Should -Be '' }
        $steps.zeroTrust.Remove('paasConnectivity')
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
        $steps.zeroTrust.paasConnectivity.subnetsApi = @{ value = @(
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
        $steps.zeroTrust.paasConnectivity.privateDNSZonesApi = @{ value = $inventory }
        foreach ($zone in $zones) {
            $control = $controls[$zone.Name]
            $values = Invoke-CuiExpression $control.constraints.allowedValues $steps -PortalLambdaScope
            @($values | Where-Object value -eq "/zones/$($zone.Name)").Count | Should -Be 1
            @($values | Where-Object value -eq '/zones/unrelated').Count | Should -Be 0
            $control.constraints.required | Should -Be ($zone.Name -ne 'queuePrivateDnsZone')
        }
    }
}
