BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $form = Get-Content (Join-Path $repoRoot 'deployments\networking\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
    $template = Get-Content (Join-Path $repoRoot 'deployments\networking\networking.json') -Raw | ConvertFrom-Json -AsHashtable
    $outputs = $form.view.outputs
    $vnetStep = $form.view.properties.steps | Where-Object name -eq virtualNetwork
    $deployControl = $vnetStep.elements | Where-Object name -eq deployVnet
    $deploymentSection = $vnetStep.elements | Where-Object name -eq deploy
    $dnsStep = $form.view.properties.steps | Where-Object name -eq privateDNSZones
    $dnsControls = ($dnsStep.elements | Where-Object name -eq zones).elements
    $linkControl = $dnsControls | Where-Object name -eq linkOptions
    $existingVnetControl = $dnsControls | Where-Object name -eq privateDnsZoneLinkVnet
}

Describe 'Networking form existing VNet outputs' {
    It 'uses a creation checkbox that is checked by default and hides creation settings when unchecked' {
        $deployControl.type | Should -Be 'Microsoft.Common.CheckBox'
        $deployControl.label | Should -Be 'Deploy a new virtual network'
        $deployControl.defaultValue | Should -BeTrue
        $deployControl.constraints.required | Should -Not -BeTrue
        foreach ($create in @($false, $true)) {
            $state.virtualNetwork.deployVnet = $create
            Invoke-CuiExpression $deploymentSection.visible $state | Should -Be $create
            Invoke-CuiExpression $outputs.parameters.deployVnet $state | Should -Be $create
        }
    }

    It 'offers valid DNS link defaults for creation <Create>, hub <Hub>, missing zones <Missing>' -TestCases @(
        @{ Create = $false; Hub = $false; Missing = $true; Expected = 'other'; Choices = @('other', 'NoLinks') }
        @{ Create = $false; Hub = $false; Missing = $false; Expected = 'NoLinks'; Choices = @('other', 'NoLinks') }
        @{ Create = $true; Hub = $false; Missing = $true; Expected = 'newVnet'; Choices = @('newVnet', 'other', 'NoLinks') }
        @{ Create = $true; Hub = $false; Missing = $false; Expected = 'newVnet'; Choices = @('newVnet', 'other', 'NoLinks') }
        @{ Create = $true; Hub = $true; Missing = $true; Expected = 'hub'; Choices = @('hub', 'newVnet', 'other', 'NoLinks') }
        @{ Create = $true; Hub = $true; Missing = $false; Expected = 'hub'; Choices = @('hub', 'newVnet', 'other', 'NoLinks') }
    ) {
        param($Create, $Hub, $Missing, $Expected, $Choices)
        $linkControl.type | Should -Be 'Microsoft.Common.DropDown'
        $state.virtualNetwork.deployVnet = $Create
        if ($Create) { $state.virtualNetwork.deploy = @{ peerVnetToHub = $Hub } }
        $state.privateDNSZones.zones.deployMissingZones = $Missing
        $allowed = Invoke-CuiExpression $linkControl.constraints.allowedValues $state
        $allowed.value | Should -Be $Choices
        $defaultLabel = Invoke-CuiExpression $linkControl.defaultValue $state
        @($allowed | Where-Object label -CEQ $defaultLabel).Count | Should -Be 1
        ($allowed | Where-Object label -CEQ $defaultLabel).value | Should -Be $Expected
    }

    It 'shows the existing VNet selector only for existing-VNet DNS links' {
        $vnetStep.elements.name | Should -Not -Contain 'privateDnsZoneLinkVnet'
        $deploymentSection.elements.name | Should -Not -Contain 'privateDnsZoneLinkVnet'
        $existingVnetControl.constraints.required | Should -BeTrue
        $state.virtualNetwork.deployVnet = $true
        $hubId = '/subscriptions/test/resourceGroups/network-rg/providers/Microsoft.Network/virtualNetworks/hub'
        $state.virtualNetwork.deploy = @{ peerVnetToHub = $true; hubVnet = @{ id = $hubId } }
        foreach ($choice in @('other', 'newVnet', 'hub', 'NoLinks')) {
            $state.privateDNSZones.zones.linkOptions = $choice
            Invoke-CuiExpression $existingVnetControl.visible $state | Should -Be ($choice -eq 'other')
            Invoke-CuiExpression $outputs.parameters.linkPrivateDnsZonesToNewVnet $state | Should -Be ($choice -eq 'newVnet')
            $expectedId = switch ($choice) {
                other { $state.privateDNSZones.zones.privateDnsZoneLinkVnet.id }
                hub { $hubId }
                default { '' }
            }
            Invoke-CuiExpression $outputs.parameters.privateDnsZonesVnetId $state | Should -Be $expectedId
        }
    }

    BeforeEach {
        $state = @{
            basics = @{
                scope = @{
                    location = @{ name = 'eastus2' }
                    subscription = @{ id = '/subscriptions/test'; subscriptionId = 'test' }
                }
                features = @{
                    privateEndpoints = $true
                    customImage = $false
                    azureFiles = $true
                    avdPrivateLink = $false
                    recoveryServices = $false
                    storageQuotaAutomation = $false
                    sessionHostReplacer = $false
                    rdpShortpathManagedNetworks = $false
                    rdpShortpathPublicNetworks = $false
                }
            }
            virtualNetwork = @{ deployVnet = $false }
            privateDNSZones = @{
                zones = @{
                    deployMissingZones = $true
                    subscription = @{ subscriptionId = 'test' }
                    resourceGroup = @{ mode = 'Existing'; value = @{ name = 'dns-rg' } }
                    azureFiles = ''
                    azureKeyVault = ''
                    linkOptions = 'other'
                    privateDnsZoneLinkVnet = @{ id = '/subscriptions/test/resourceGroups/network-rg/providers/Microsoft.Network/virtualNetworks/existing' }
                }
            }
            tags = @{ tags = @{} }
        }
    }

    It 'selects the naming JSON before parsing so an inactive branch cannot parse missing components' {
        $node = ConvertTo-CuiAst $outputs.parameters.namingConvention
        $node.Name | Should -Be 'parse'
        $node.Arguments[0].Name | Should -Be 'if'
        $json = Invoke-CuiAst $node.Arguments[0] @{} $state
        $json | Should -Be '{}'
        { ConvertFrom-Json -InputObject $json -AsHashtable } | Should -Not -Throw
    }

    It 'exports every parameter with the VNet section uninitialized' {
        $values = @{}
        foreach ($name in $outputs.parameters.Keys) {
            $template.parameters.ContainsKey($name) | Should -BeTrue
            $values[$name] = Invoke-CuiExpression $outputs.parameters[$name] $state
        }
        $values.deployVnet | Should -BeFalse
        $values.namingConvention.Count | Should -Be 0
        $values.createAzureFilesZone | Should -BeTrue
        $values.privateDnsZonesVnetId | Should -Be $state.privateDNSZones.zones.privateDnsZoneLinkVnet.id
        $values.linkPrivateDnsZonesToNewVnet | Should -BeFalse
        $outputs.kind | Should -Be 'Subscription'
        Invoke-CuiExpression $outputs.location $state | Should -Be 'eastus2'
        Invoke-CuiExpression $outputs.subscriptionId $state | Should -Be '/subscriptions/test'
    }

    It 'ignores stale naming selections when switching to an existing VNet' {
        $state.virtualNetwork.deploy = @{ namingComponents = '["workload","purpose","location","resourceType"]' }
        (Invoke-CuiExpression $outputs.parameters.namingConvention $state).Count | Should -Be 0
    }

    It 'preserves the new VNet naming layout <Layout>' -TestCases @(
        @{ Layout = '["resourceType","workload","purpose","location"]' }
        @{ Layout = '["workload","purpose","location","resourceType"]' }
    ) {
        param($Layout)
        $state.virtualNetwork.deployVnet = $true
        $state.virtualNetwork.deploy = @{ namingComponents = $Layout }
        $naming = Invoke-CuiExpression $outputs.parameters.namingConvention $state
        $naming.components | Should -Be (ConvertFrom-Json -InputObject $Layout -NoEnumerate)
    }
}
