BeforeDiscovery {
    $ownerCases = @(
        @{ Folder = 'imageManagement'; Entry = 'imageManagement'; Step = 'storageAccounts'; Section = 'paasConnectivity'; PublicControl = 'paasPublicNetworkAccess'; PublicOutput = 'storagePublicNetworkAccess'; PrivateControl = 'storagePrivateEndpoint'; PrivateOutput = 'storageNetworkAccess'; Grid = 'storagePermittedIPs'; Column = 'ipAddress'; Subnets = 'serviceEndpointSubnets'; SubnetOutput = 'storageServiceEndpointSubnetResourceIds'; IpOutput = 'storagePermittedIPs'; DnsOutput = 'azureBlobPrivateDnsZoneResourceId' }
        @{ Folder = 'sharedServices'; Entry = 'sharedServices'; Step = 'operations'; Section = 'permittedIPsSection'; PublicControl = 'paasPublicNetworkAccess'; PublicOutput = 'keyVaultPublicNetworkAccess'; PrivateControl = 'keyVaultPrivateEndpoint'; PrivateOutput = 'privateEndpoint'; Grid = 'permittedIPs'; Column = 'ipAddress'; Subnets = 'keyVaultServiceEndpointSubnets'; SubnetOutput = 'keyVaultServiceEndpointSubnetResourceIds'; IpOutput = 'permittedIPs'; DnsOutput = 'azureKeyVaultPrivateDnsZoneResourceId' }
        @{ Folder = 'add-ons\fslogixStorage'; Entry = 'main'; Step = 'zeroTrust'; Section = 'storageServiceEndpointAccess'; PublicControl = 'storagePublicNetworkAccess'; PublicOutput = 'storagePublicNetworkAccess'; PrivateControl = 'storagePrivateEndpoint'; PrivateOutput = 'storagePrivateEndpoint'; Grid = 'storagePermittedIPs'; Column = 'value'; Subnets = 'storageServiceEndpointSubnets'; SubnetOutput = 'storageServiceEndpointSubnetResourceIds'; IpOutput = 'storagePermittedIPs'; DnsOutput = 'filePrivateDnsZoneResourceId' }
    )
}

Describe 'Advanced owner-form networking: <Folder>' -ForEach $ownerCases {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $directory = Join-Path $repoRoot "deployments\$Folder"
        $form = Get-Content (Join-Path $directory 'uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $template = Get-Content (Join-Path $directory "$Entry.json") -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $stepControl = $form.view.properties.steps | Where-Object name -eq $Step
        $network = $stepControl.elements | Where-Object name -eq $Section
        $outputs = $form.view.outputs.parameters
    }

    BeforeEach {
        $selection = @{
            scenario = 'Custom'
            enablePrivateDNSIntegration = $true
            privateEndpointSubnet = '/private/subnet'
            privateEndpointVirtualNetwork = @{ id = '/private/vnet' }
            virtualNetwork = @{ id = '/private/vnet' }
            privateDNSZonesSubscription = @{ id = '/subscriptions/dns' }
            privateDnsSubscription = @{ id = '/subscriptions/dns' }
            blobPrivateDnsZone = '/dns/blob'
            filePrivateDnsZone = '/dns/file'
        }
        $selection[$PublicControl] = 'EnabledWithRestrictions'
        $selection[$PrivateControl] = $true
        $selection[$Grid] = @(@{ $Column = '203.0.113.10' }, @{ $Column = '' })
        $selection[$Subnets] = @('/allowed/subnet', '')
        if ($Folder -eq 'add-ons\fslogixStorage') { $selection.privateEndpointSubnet = @{ id = '/private/subnet' } }
        $fixture = @{
            basics = @{
                subscription = @{ id = '/subscriptions/test' }
                scope = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } }
            }
            storage = @{ storageService = 'AzureFilesStandard'; storageSubscription = @{ id = '/subscriptions/test' } }
            scope = @{ resourceScope = @{ subscription = @{ id = '/subscriptions/test' } } }
        }
        $fixture[$Step] = @{
            $Section = $selection
            deployArtifactsStorageAccount = $true
            deployBuildLogsStorageAccount = $true
        }
        if ($Folder -eq 'sharedServices') {
            $fixture.operations.resources = @{ deployKeyVault = $true; useExistingCredentialsKv = $false; useExistingEncryptionKv = $false; deployFSLogixBackupVault = $false }
            $fixture.operations.backupNetworking = @{ scenario = 'Public'; backupPrivateEndpoint = $false; backupPublicNetworkAccess = 'Enabled' }
            $fixture.operations.networkSection = @{
                enablePrivateDNSIntegration = $true
                privateEndpointSubnet = '/private/subnet'
                virtualNetwork = @{ id = '/private/vnet' }
                privateDNSZonesSubscription = @{ id = '/subscriptions/dns' }
                keyVaultPrivateDnsZone = '/dns/vault'
                azureBackupPrivateDnsZone = '/dns/backup'
                azureBlobPrivateDnsZone = '/dns/blob'
                azureQueuePrivateDnsZone = '/dns/queue'
            }
        }
    }

    It 'adds Custom without changing the secure default or public parameter names' {
        $scenario = $network.elements | Where-Object name -eq scenario
        $scenario.defaultValue | Should -Be 'Private connectivity'
        @($scenario.constraints.allowedValues.value) | Should -Be @('Private', 'Restricted', 'Public', 'Custom')
        ($network.elements | Where-Object name -eq $PrivateControl).defaultValue | Should -BeTrue
        ($network.elements | Where-Object name -eq $PublicControl).defaultValue | Should -Be 'Disabled'
        $outputs.Keys | Should -Not -Contain 'paasPublicNetworkAccess'
        foreach ($name in $outputs.Keys) { $template.parameters.ContainsKey($name) | Should -BeTrue }
        $gridControl = $network.elements | Where-Object name -eq $Grid
        $gridControl.type | Should -Be 'Microsoft.Common.EditableGrid'
        @($gridControl.constraints.columns.id) | Should -Be @($Column)
        $gridControl.constraints.columns.element.type | Should -Be 'Microsoft.Common.TextBox'
    }

    It 'keeps private endpoint and public-access choices independent in Custom' {
        foreach ($private in @($false, $true)) {
            $selection[$PrivateControl] = $private
            foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                $selection[$PublicControl] = $mode
                Invoke-CuiExpression $outputs[$PublicOutput] $fixture -PortalLambdaScope | Should -Be $mode
                $expected = if ($Folder -eq 'imageManagement') { if ($private) { 'PrivateEndpoint' } else { 'PublicEndpoint' } } else { $private }
                Invoke-CuiExpression $outputs[$PrivateOutput] $fixture -PortalLambdaScope | Should -Be $expected
                foreach ($name in @($PublicControl, $PrivateControl)) {
                    Invoke-CuiExpression ($network.elements | Where-Object name -eq $name).visible $fixture | Should -BeTrue
                }
                $ipRules = Invoke-CuiExpression $outputs[$IpOutput] $fixture -PortalLambdaScope
                $subnetRules = Invoke-CuiExpression $outputs[$SubnetOutput] $fixture -PortalLambdaScope
                if ($mode -eq 'EnabledWithRestrictions') {
                    $ipRules | Should -Be @('203.0.113.10')
                    $subnetRules | Should -Be @('/allowed/subnet')
                }
                else {
                    $ipRules.Count | Should -Be 0
                    $subnetRules.Count | Should -Be 0
                }
            }
        }
    }

    It 'accepts IP-only, subnet-only and mixed rules but flags an empty restricted allowance' {
        foreach ($private in @($false, $true)) {
            $selection[$PrivateControl] = $private
            foreach ($scenario in @('Restricted', 'Custom')) {
                $selection.scenario = $scenario
                foreach ($ips in @($false, $true)) {
                    foreach ($hasSubnets in @($false, $true)) {
                        $selection[$Grid] = if ($ips) { @(@{ $Column = '203.0.113.10' }) } else { @(@{ $Column = '' }) }
                        $selection[$Subnets] = if ($hasSubnets) { @('/allowed/subnet') } else { @('') }
                        Invoke-CuiExpression ($network.elements | Where-Object name -eq $Subnets).constraints.required $fixture -PortalLambdaScope |
                            Should -Be (-not $ips)
                        Invoke-CuiExpression ($network.elements | Where-Object name -eq emptyAllowlistWarning).visible $fixture -PortalLambdaScope |
                            Should -Be (-not ($ips -or $hasSubnets))
                        (Invoke-CuiExpression $outputs[$IpOutput] $fixture -PortalLambdaScope).Count | Should -Be ([int]$ips)
                        (Invoke-CuiExpression $outputs[$SubnetOutput] $fixture -PortalLambdaScope).Count | Should -Be ([int]$hasSubnets)
                    }
                }
            }
        }
    }

    It 'exports typed empty arrays for uninitialized or blank IP grids' {
        foreach ($gridValue in @($null, @(), @(@{ $Column = '' }))) {
            $selection[$Grid] = $gridValue
            $rules = Invoke-CuiExpression $outputs[$IpOutput] $fixture -PortalLambdaScope
            ,$rules | Should -BeOfType [array]
            $rules.Count | Should -Be 0
        }

    }

    It 'loads Custom inventory only for the endpoint and public-access paths that need it' {
        $api = $stepControl.elements | Where-Object name -eq serviceEndpointVirtualNetworksApi
        foreach ($private in @($false, $true)) {
            $selection[$PrivateControl] = $private
            foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                $selection[$PublicControl] = $mode
                $expected = $mode -eq 'EnabledWithRestrictions' -or ($Folder -eq 'add-ons\fslogixStorage' -and $private)
                Invoke-CuiExpression $api.condition $fixture -PortalLambdaScope | Should -Be $expected
            }
        }
    }

    It 'normalizes uninitialized active private endpoint and DNS IDs to empty strings' {
        $selection.Remove('privateEndpointSubnet')
        $selection.Remove('blobPrivateDnsZone')
        $selection.Remove('filePrivateDnsZone')
        if ($Folder -eq 'sharedServices') {
            $fixture.operations.networkSection.Remove('privateEndpointSubnet')
            $fixture.operations.networkSection.Remove('keyVaultPrivateDnsZone')
        }
        $placementOutput = if ($Folder -eq 'add-ons\fslogixStorage') { 'storagePrivateEndpointSubnetResourceId' } else { 'privateEndpointSubnetResourceId' }
        foreach ($name in @($placementOutput, $DnsOutput)) {
            $value = Invoke-CuiExpression $outputs[$name] $fixture -PortalLambdaScope
            $value | Should -BeOfType [string]
            $value | Should -Be ''
        }
    }

    It 'honors DNS opt-out independently of a Custom private endpoint' {
        $dnsSelection = if ($Folder -eq 'sharedServices') { $fixture.operations.networkSection } else { $selection }
        Invoke-CuiExpression $outputs[$DnsOutput] $fixture | Should -Not -BeNullOrEmpty
        $dnsSelection.enablePrivateDNSIntegration = $false
        Invoke-CuiExpression $outputs[$DnsOutput] $fixture | Should -Be ''
        $placementOutput = if ($Folder -eq 'add-ons\fslogixStorage') { 'storagePrivateEndpointSubnetResourceId' } else { 'privateEndpointSubnetResourceId' }
        Invoke-CuiExpression $outputs[$placementOutput] $fixture | Should -Be '/private/subnet'
        $dnsSelection.enablePrivateDNSIntegration = $true
        $selection[$PrivateControl] = $false
        Invoke-CuiExpression $outputs[$DnsOutput] $fixture | Should -Be ''
    }

    It 'suppresses stale Custom networking for resources not deployed here' {
        if ($Folder -eq 'imageManagement') {
            $fixture.storageAccounts.deployArtifactsStorageAccount = $false
            $fixture.storageAccounts.deployBuildLogsStorageAccount = $false
        }
        elseif ($Folder -eq 'sharedServices') {
            $fixture.operations.resources.deployKeyVault = $false
            $fixture.operations.resources.useExistingEncryptionKv = $true
        }
        else { $fixture.storage.storageService = 'AzureNetAppFiles' }
        Invoke-CuiExpression $network.visible $fixture | Should -BeFalse
        foreach ($name in @($IpOutput, $SubnetOutput)) {
            (Invoke-CuiExpression $outputs[$name] $fixture -PortalLambdaScope).Count | Should -Be 0
        }
        Invoke-CuiExpression $outputs[$DnsOutput] $fixture | Should -Be ''
        $placementOutput = if ($Folder -eq 'add-ons\fslogixStorage') { 'storagePrivateEndpointSubnetResourceId' } else { 'privateEndpointSubnetResourceId' }
        Invoke-CuiExpression $outputs[$placementOutput] $fixture | Should -Be ''
    }

    It 'keeps inactive network API gates safe during cold load' {
        foreach ($api in @($stepControl.elements) + @($network.elements) | Where-Object type -eq 'Microsoft.Solutions.ArmApiControl') {
            if ($api.name -match 'virtualNetwork|subnet|privateDns|privateDNS|serviceEndpoint') {
                Invoke-CuiExpression $api.condition @{} -PortalLambdaScope | Should -BeFalse
                (Invoke-CuiExpression $api.request.path @{} -PortalLambdaScope).Length | Should -BeGreaterThan 0
            }
        }
    }
}
