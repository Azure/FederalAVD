BeforeDiscovery {
    $cases = @(
        @{ Folder = 'imageManagement'; Entry = 'imageManagement'; Step = 'storageAccounts'; Section = 'paasConnectivity'; Source = 'paasConnectivity'; IP = 'storagePermittedIPs'; Subnet = 'serviceEndpointSubnets'; Private = 'storagePrivateEndpoint'; Public = 'storagePublicNetworkAccess'; Family = 'storage' }
        @{ Folder = 'sharedServices'; Entry = 'sharedServices'; Step = 'operations'; Section = 'permittedIPsSection'; Source = 'permittedIPsSection'; IP = 'permittedIPs'; Subnet = 'keyVaultServiceEndpointSubnets'; Private = 'keyVaultPrivateEndpoint'; Public = 'keyVaultPublicNetworkAccess'; Family = 'keyVault' }
        @{ Folder = 'add-ons\fslogixStorage'; Entry = 'main'; Step = 'zeroTrust'; Section = 'storageServiceEndpointAccess'; Source = 'storageServiceEndpointAccess'; IP = 'storagePermittedIPs'; Subnet = 'storageServiceEndpointSubnets'; Private = 'storagePrivateEndpoint'; Public = 'storagePublicNetworkAccess'; Family = 'storage' }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'SessionHostReplacer.TestHelpers.ps1')
}

Describe 'Secure-first connectivity: <Folder>' -ForEach $cases {
    BeforeAll {
        $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw | ConvertFrom-Json -AsHashtable
        $template = Get-Content (Join-Path $repoRoot "deployments\$Folder\$Entry.json") -Raw | ConvertFrom-Json -AsHashtable
        $stepControl = $form.view.properties.steps | Where-Object name -eq $Step
        $scenarioSection = if ($Folder -in @('sharedServices', 'add-ons\fslogixStorage')) { $Section } else { 'paasConnectivity' }
        $scenarioPrefix = "steps('$Step').$scenarioSection.scenario"
        $scenario = ($stepControl.elements | Where-Object name -eq $scenarioSection).elements | Where-Object name -eq scenario
        $sectionControl = $stepControl.elements | Where-Object name -eq $Section
        $sourceControl = $stepControl.elements | Where-Object name -eq $Source
        $api = $stepControl.elements | Where-Object name -eq serviceEndpointVirtualNetworksApi
        $subnetControl = $sourceControl.elements | Where-Object name -eq $Subnet
        $gridSection = if ($Folder -eq 'imageManagement') { $sectionControl } else { $sourceControl }
        $grid = $gridSection.elements | Where-Object name -eq $IP
        $privateSection = if ($Folder -in @('add-ons\sessionHostReplacer', 'add-ons\fslogixStorage')) { $Source } else { $Section }
        $privateControl = ($stepControl.elements | Where-Object name -eq $privateSection).elements | Where-Object name -eq $Private
        $modeControl = $sectionControl.elements | Where-Object name -eq $Public
        $ipPrefix = "steps('$Step').$($gridSection.name).$IP"
        $subnetPrefix = "steps('$Step').$Source.$Subnet"
        $privatePrefix = "steps('$Step').$privateSection.$Private"
        $modeName = if ($Folder -in @('imageManagement', 'sharedServices')) { 'paasPublicNetworkAccess' } else { $Public }
        $modeControl = $sectionControl.elements | Where-Object name -eq $modeName
        $modePrefix = "steps('$Step').$Section.$modeName"
        function Get-NetworkResult($State) {
            $parameters = $form.view.outputs.parameters
            if ($Folder -eq 'add-ons\sessionHostReplacer') {
                return (Invoke-CuiExpression $parameters.infrastructureNetworkingConfig $State -PortalLambdaScope).storage
            }
            $privateName = if ($Folder -eq 'sharedServices') { 'privateEndpoint' } else { 'storagePrivateEndpoint' }
            $modeName = $Public
            $ipsName = if ($Folder -eq 'sharedServices') { 'permittedIPs' } else { 'storagePermittedIPs' }
            $subnetsName = if ($Folder -eq 'sharedServices') { 'keyVaultServiceEndpointSubnetResourceIds' } else { 'storageServiceEndpointSubnetResourceIds' }
            $privateValue = if ($Folder -eq 'imageManagement') {
                (Invoke-CuiExpression $parameters.storageNetworkAccess $State) -eq 'PrivateEndpoint'
            } else { Invoke-CuiExpression $parameters[$privateName] $State }
            return @{
                privateEndpoint = $privateValue
                publicNetworkAccess = Invoke-CuiExpression $parameters[$modeName] $State
                permittedIPs = Invoke-CuiExpression $parameters[$ipsName] $State
                serviceEndpointSubnetResourceIds = Invoke-CuiExpression $parameters[$subnetsName] $State
            }
        }
    }

    BeforeEach {
        $fixture = @{
            basics = @{
                subscription = @{ id = '/subscriptions/test' }
                location = @{ name = 'eastus' }
                scope = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } }
            }
            scope = @{ resourceScope = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } } }
            storage = @{ storageService = 'AzureFilesPremium' }
        }
        Set-CuiValue $fixture $scenarioPrefix 'Restricted'
        Set-CuiValue $fixture $privatePrefix $true
        Set-CuiValue $fixture $modePrefix 'EnabledWithRestrictions'
        $ipColumn = if ($Folder -eq 'add-ons\fslogixStorage') { 'value' } else { 'ipAddress' }
        Set-CuiValue $fixture $ipPrefix @(@{ $ipColumn = '203.0.113.10' }, @{ $ipColumn = '' })
        Set-CuiValue $fixture $subnetPrefix @('/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/alpha/subnets/source', '')
        Set-CuiValue $fixture "steps('storageAccounts').deployArtifactsStorageAccount" $true
        Set-CuiValue $fixture "steps('storageAccounts').deployBuildLogsStorageAccount" $true
        Set-CuiValue $fixture "steps('operations').resources.deployKeyVault" $true
        Set-CuiValue $fixture "steps('operations').resources.useExistingEncryptionKv" $false
    }

    It 'offers the three owner presets plus Custom advanced controls' {
        $scenario.defaultValue | Should -Be 'Private connectivity'
        ($scenario.constraints.allowedValues.value -join ',') | Should -Be 'Private,Restricted,Public,Custom'
        ($scenario.constraints.allowedValues.label -join ',') | Should -Be 'Private connectivity,Public endpoint - restricted access,Public endpoint - unrestricted access,Advanced configuration'
        $modeControl | Should -Not -BeNullOrEmpty
        $privateControl | Should -Not -BeNullOrEmpty
        $grid | Should -Not -BeNullOrEmpty
        Set-CuiValue $fixture $scenarioPrefix 'Custom'
        Set-CuiValue $fixture $modePrefix 'EnabledWithRestrictions'
        Set-CuiValue $fixture $privatePrefix $true
        Invoke-CuiExpression $modeControl.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $privateControl.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $grid.visible $fixture | Should -BeTrue
        foreach ($name in $form.view.outputs.parameters.Keys) { $template.parameters.ContainsKey($name) | Should -BeTrue }
    }

    It 'ignores stale advanced controls for <Scenario>' -TestCases @(
        @{ Scenario = 'Private'; Mode = 'Disabled'; PE = $true }
        @{ Scenario = 'Restricted'; Mode = 'EnabledWithRestrictions'; PE = $false }
        @{ Scenario = 'Public'; Mode = 'Enabled'; PE = $false }
    ) {
        param($Scenario, $Mode, $PE)
        Set-CuiValue $fixture $scenarioPrefix $Scenario
        Set-CuiValue $fixture $modePrefix 'Disabled'
        Set-CuiValue $fixture $privatePrefix (-not $PE)
        $result = Get-NetworkResult $fixture
        $result.publicNetworkAccess | Should -Be $Mode
        $result.privateEndpoint | Should -Be $PE
        $result.permittedIPs.Count | Should -Be $(if ($Scenario -eq 'Restricted') { 1 } else { 0 })
        $result.serviceEndpointSubnetResourceIds.Count | Should -Be $(if ($Scenario -eq 'Restricted') { 1 } else { 0 })
        Invoke-CuiExpression $subnetControl.visible $fixture | Should -Be ($Scenario -eq 'Restricted')
    }

    It 'ignores stale advanced public/private values for the Restricted preset' {
        foreach ($pe in @($true, $false)) {
            foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                Set-CuiValue $fixture $privatePrefix $pe
                Set-CuiValue $fixture $modePrefix $mode
                $result = Get-NetworkResult $fixture
                $result.privateEndpoint | Should -BeFalse
                $result.publicNetworkAccess | Should -Be 'EnabledWithRestrictions'
                $result.permittedIPs.Count | Should -Be 1
                Invoke-CuiExpression $subnetControl.visible $fixture | Should -BeTrue
            }
        }
    }

    It 'requires explicit restricted sources regardless of stale IP rules' {
        Set-CuiValue $fixture $scenarioPrefix 'Restricted'
        Set-CuiValue $fixture $ipPrefix @(@{ $ipColumn = '' })
        Set-CuiValue $fixture $subnetPrefix @('')
        Invoke-CuiExpression $subnetControl.constraints.required $fixture | Should -BeTrue
        $warning = $sourceControl.elements | Where-Object name -eq emptyAllowlistWarning
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
        (Get-NetworkResult $fixture).permittedIPs.Count | Should -Be 0
        (Get-NetworkResult $fixture).serviceEndpointSubnetResourceIds.Count | Should -Be 0
        Set-CuiValue $fixture $ipPrefix @(@{ $ipColumn = '203.0.113.10' })
        Invoke-CuiExpression $subnetControl.constraints.required $fixture | Should -BeFalse
        $warning.options.style | Should -Be 'Error'
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        $ipOnlyResult = Get-NetworkResult $fixture
        $ipOnlyResult.permittedIPs | Should -Be @('203.0.113.10')
        $ipOnlyResult.serviceEndpointSubnetResourceIds.Count | Should -Be 0
        Set-CuiValue $fixture $ipPrefix @()
        Set-CuiValue $fixture $subnetPrefix @('/selected/subnet')
        Invoke-CuiExpression $subnetControl.constraints.required $fixture | Should -BeTrue
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        $subnetOnlyResult = Get-NetworkResult $fixture
        $subnetOnlyResult.permittedIPs.Count | Should -Be 0
        $subnetOnlyResult.serviceEndpointSubnetResourceIds | Should -Be @('/selected/subnet')
    }

    It 'uses a searchable subscription-wide inventory with sorted VNets and explicit parent-region metadata' {
        $api.request.method | Should -Be 'GET'
        $api.request.path | Should -Not -Match 'ResourceGraph|https?://'
        $api.request.transforms.vnets | Should -Be 'sort_by(value, &name)'
        $api.request.transforms.subnets | Should -Be 'sort_by(value, &name)[].properties.subnets[]'
        $api.request.transforms.vnetRegions | Should -Be "join('|', value[].join('=', [id, location]))"
        $subnetControl.filter | Should -BeTrue
        $subnetControl.multiselect | Should -BeTrue
        $subnetControl.selectAll | Should -BeFalse
        Set-CuiValue $fixture "steps('$Step').serviceEndpointVirtualNetworksApi.transformed" @{
            loaded = $true; vnets = @(); subnets = @(); vnetRegions = ''; nextLink = $null
        }
        Invoke-CuiExpression $subnetControl.constraints.allowedValues $fixture -PortalLambdaScope | Should -BeNullOrEmpty
    }

    It 'does not request inventory before a subscription is selected' {
        Invoke-CuiExpression $api.condition $fixture | Should -BeTrue
        foreach ($path in @(
            "steps('basics').subscription.id",
            "steps('basics').scope.subscription.id",
            "steps('scope').resourceScope.subscription.id"
        )) {
            Set-CuiValue $fixture $path ''
        }
        Invoke-CuiExpression $api.condition $fixture | Should -BeFalse
    }

    It 'does not request inventory when the owning resource is not selected' {
        Invoke-CuiExpression $api.condition $fixture | Should -BeTrue
        Set-CuiValue $fixture "steps('storageAccounts').deployArtifactsStorageAccount" $false
        Set-CuiValue $fixture "steps('storageAccounts').deployBuildLogsStorageAccount" $false
        Set-CuiValue $fixture "steps('operations').resources.deployKeyVault" $false
        Set-CuiValue $fixture "steps('operations').resources.useExistingEncryptionKv" $true
        Set-CuiValue $fixture "steps('storage').storageService" 'AzureNetAppFiles'
        Invoke-CuiExpression $api.condition $fixture | Should -BeFalse
    }

    It 'renders region descriptions without cross-lambda capture, including cross-region and prefix-similar VNets' {
        $base = '/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks'
        $vnets = @(
            @{ id = "$base/alpha"; location = 'eastus' }
            @{ id = "$base/alpha-long"; location = 'westus' }
        )
        $endpoint = if ($Family -eq 'storage') { 'Microsoft.Storage.Global' } else { 'Microsoft.KeyVault' }
        $subnets = @(
            @{ name = 'one'; id = "$base/alpha/subnets/one"; properties = @{ serviceEndpoints = @(@{ service = $endpoint }) } }
            @{ name = 'two'; id = "$base/alpha-long/subnets/two"; properties = @{ serviceEndpoints = @(@{ service = $endpoint }) } }
        )
        Set-CuiValue $fixture "steps('$Step').serviceEndpointVirtualNetworksApi.transformed" @{
            loaded = $true; vnets = $vnets; subnets = $subnets; vnetRegions = "$base/alpha=eastus|$base/alpha-long=westus"
        }
        $options = Invoke-CuiExpression $subnetControl.constraints.allowedValues $fixture -PortalLambdaScope
        $options.Count | Should -Be 2
        $options[0].label | Should -Be 'alpha | one'
        $options[0].description | Should -Be 'Resource Group: network | Region: eastus'
        $options[1].description | Should -Be 'Resource Group: network | Region: westus'
        $options[0].value | Should -Be $subnets[0].id
        $options[1].value | Should -Be $subnets[1].id
        if ($Family -eq 'storage') {
            $subnets[1].properties.serviceEndpoints[0].service = 'Microsoft.Storage'
            (Invoke-CuiExpression $subnetControl.constraints.allowedValues $fixture -PortalLambdaScope).Count | Should -Be 1
        }
    }
}

Describe 'Actual service-endpoint JMESPath transforms' {
    It 'sorts subnet groups by VNet and retains parent-region metadata using standard JMESPath' {
        $form = Get-Content (Join-Path $repoRoot 'deployments\imageManagement\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $api = ($form.view.properties.steps | Where-Object name -eq storageAccounts).elements | Where-Object name -eq serviceEndpointVirtualNetworksApi
        $response = "{value:[{name:'zeta',id:'/vnets/zeta',location:'westus',properties:{subnets:[{name:'one',id:'/vnets/zeta/subnets/one'}]}},{name:'alpha',id:'/vnets/alpha',location:'eastus',properties:{subnets:[{name:'two',id:'/vnets/alpha/subnets/two'}]}}]}"
        $transforms = $api.request.transforms
        $query = "$response | {vnets:$($transforms.vnets),subnets:$($transforms.subnets),vnetRegions:$($transforms.vnetRegions)}"
        $output = & az version --query $query --output json 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($output -join "`n") }
        $result = $output -join "`n" | ConvertFrom-Json -AsHashtable
        ($result.vnets.name -join ',') | Should -Be 'alpha,zeta'
        ($result.subnets.id -join ',') | Should -Be '/vnets/alpha/subnets/two,/vnets/zeta/subnets/one'
        $result.vnetRegions | Should -Be '/vnets/zeta=westus|/vnets/alpha=eastus'
    }
}

Describe 'Session Host Replacer subnet allowlists' {
    BeforeAll {
        $form = Get-Content (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $step = $form.view.properties.steps | Where-Object name -eq 'networking'
        $sections = @{}
        foreach ($section in $step.elements) { $sections[$section.name] = $section }
        $fixture = @{}
        Set-ShrFormNetworking $fixture -StorageMode 'EnabledWithRestrictions' -AppPublic $true -AppPrivateEndpoint $false
        foreach ($family in @('storage', 'functionApp')) {
            $sectionName = if ($family -eq 'functionApp') { 'inboundAccess' } else { 'storageServiceEndpointAccess' }
            Set-CuiValue $fixture "steps('networking').$sectionName.${family}ServiceEndpointSubnets" @('/source/allowed', '')
        }
    }

    It 'requires an explicit allowlist for each selected public restriction policy' {
        $result = Invoke-CuiExpression $form.view.outputs.parameters.infrastructureNetworkingConfig $fixture
        foreach ($family in @('storage', 'functionApp')) {
            $result.$family.publicNetworkAccess | Should -Be 'EnabledWithRestrictions'
            $result.$family.privateEndpoint | Should -BeFalse
            $result.$family.permittedIPs.Count | Should -Be 0
            ($result.$family.serviceEndpointSubnetResourceIds -join ',') | Should -Be '/source/allowed'
            $sectionName = if ($family -eq 'functionApp') { 'inboundAccess' } else { 'storageServiceEndpointAccess' }
            $control = $sections[$sectionName].elements |
                Where-Object name -eq "${family}ServiceEndpointSubnets"
            Invoke-CuiExpression $control.constraints.required $fixture | Should -BeTrue
        }
    }

    It 'clears operator sources without changing restricted runtime Storage when app public access is Off' {
        Set-CuiValue $fixture "steps('networking').enablePublicAccess" $false
        $result = Invoke-CuiExpression $form.view.outputs.parameters.infrastructureNetworkingConfig $fixture
        $result.storage.publicNetworkAccess | Should -Be 'EnabledWithRestrictions'
        $result.storage.serviceEndpointSubnetResourceIds.Count | Should -Be 1
        $result.functionApp.publicNetworkAccess | Should -Be 'Disabled'
        $result.functionApp.serviceEndpointSubnetResourceIds.Count | Should -Be 0
    }
}
