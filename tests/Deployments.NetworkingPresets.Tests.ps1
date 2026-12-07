BeforeDiscovery {
    $presetForms = @(
        @{ Folder = 'sharedServices'; Entry = 'sharedServices'; Step = 'operations'; Section = 'permittedIPsSection'; Subnets = 'keyVaultServiceEndpointSubnets'; SubnetOutput = 'keyVaultServiceEndpointSubnetResourceIds'; IPOutput = 'permittedIPs'; ModeOutput = 'keyVaultPublicNetworkAccess'; PrivateOutput = 'privateEndpoint' }
        @{ Folder = 'imageManagement'; Entry = 'imageManagement'; Step = 'storageAccounts'; Section = 'paasConnectivity'; Subnets = 'serviceEndpointSubnets'; SubnetOutput = 'storageServiceEndpointSubnetResourceIds'; IPOutput = 'storagePermittedIPs'; ModeOutput = 'storagePublicNetworkAccess'; PrivateOutput = '' }
        @{ Folder = 'add-ons\fslogixStorage'; Entry = 'main'; Step = 'zeroTrust'; Section = 'storageServiceEndpointAccess'; Subnets = 'storageServiceEndpointSubnets'; SubnetOutput = 'storageServiceEndpointSubnetResourceIds'; IPOutput = 'storagePermittedIPs'; ModeOutput = 'storagePublicNetworkAccess'; PrivateOutput = 'storagePrivateEndpoint' }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'SessionHostReplacer.TestHelpers.ps1')
    function Get-PresetControls($Elements) {
        foreach ($element in $Elements) {
            $element
            if ($element.elements) { Get-PresetControls $element.elements }
        }
    }
}

Describe 'Simple networking presets: <Folder>' -ForEach $presetForms {
    BeforeAll {
        $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw | ConvertFrom-Json -AsHashtable
        $arm = Get-Content (Join-Path $repoRoot "deployments\$Folder\$Entry.json") -Raw | ConvertFrom-Json -AsHashtable
        $stepControl = $form.view.properties.steps | Where-Object name -eq $Step
        $sectionControl = $stepControl.elements | Where-Object name -eq $Section
        $controls = @(Get-PresetControls $stepControl.elements)
        $outputs = $form.view.outputs.parameters
    }

    BeforeEach {
        $state = @{
            basics = @{ subscription = @{ id = '/subscriptions/test' }; scope = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } } }
            scope = @{ resourceScope = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } } }
            storage = @{ storageService = 'AzureFilesPremium' }
            operations = @{ resources = @{ deployKeyVault = $true; useExistingCredentialsKv = $false; useExistingEncryptionKv = $false; deployFSLogixBackupVault = $false } }
            storageAccounts = @{ deployArtifactsStorageAccount = $true; deployBuildLogsStorageAccount = $true }
        }
        Set-CuiValue $state "steps('$Step').$Section.scenario" 'Restricted'
    }

    It 'has exactly three presets and no independent firewall, endpoint or IP-grid controls' {
        $choice = $sectionControl.elements | Where-Object name -eq scenario
        $choice.defaultValue | Should -Be 'Private connectivity'
        $choice.constraints.allowedValues.value | Should -Be @('Private', 'Restricted', 'Public')
        ($choice.constraints.allowedValues | Where-Object value -eq Public).description | Should -Match 'not recommended'
        foreach ($name in @('permittedIPs', 'storagePermittedIPs', 'functionAppPermittedIPs',
            'functionAppPrivateEndpointPermittedIPs', 'paasPublicNetworkAccess', 'storagePublicNetworkAccess',
            'functionAppPublicNetworkAccess', 'keyVaultPrivateEndpoint', 'storagePrivateEndpoint', 'functionAppPrivateEndpoint',
            'enableVnetIntegration', 'backupPublicNetworkAccess', 'backupPrivateEndpoint')) {
            $controls.name | Should -Not -Contain $name
        }
        ($sectionControl.elements | Where-Object name -eq advancedNetworkingInfo).options.text |
            Should -Match 'parameter file.*before the first deployment'
    }

    It 'maps every output to an existing public template parameter' {
        foreach ($name in $outputs.Keys) { $arm.parameters.ContainsKey($name) | Should -BeTrue }
    }

    It 'retains advanced public parameter contracts for parameter-file deployments' {
        if ($Folder -eq 'add-ons\sessionHostReplacer') {
            $arm.parameters.ContainsKey('infrastructureNetworkingConfig') | Should -BeTrue
            $arm.definitions.functionAppPaasNetworkingType.properties.Keys | Should -Contain 'storage'
        } else {
            $arm.parameters.ContainsKey($IPOutput) | Should -BeTrue
            $arm.parameters[$IPOutput].type | Should -Be 'array'
            $arm.parameters[$IPOutput].defaultValue.Count | Should -Be 0
        }
    }

    It 'emits only preset-specific networking and ignores stale removed controls' {
        foreach ($scenario in @('Private', 'Restricted', 'Public')) {
            Set-CuiValue $state "steps('$Step').$Section.scenario" $scenario
            $mode = switch ($scenario) { Private { 'Disabled' }; Restricted { 'EnabledWithRestrictions' }; Public { 'Enabled' } }
            foreach ($name in @('permittedIPs', 'storagePermittedIPs', 'functionAppPermittedIPs')) {
                Set-CuiValue $state "steps('$Step').$Section.$name" @(@{ ipAddress = '203.0.113.1'; value = '203.0.113.1' })
            }
            foreach ($name in @('paasPublicNetworkAccess', 'storagePublicNetworkAccess', 'functionAppPublicNetworkAccess')) {
                Set-CuiValue $state "steps('$Step').$Section.$name" 'Enabled'
            }
            if ($Folder -eq 'add-ons\sessionHostReplacer') {
                $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $state -PortalLambdaScope
                foreach ($family in @('storage', 'functionApp')) {
                    $network[$family].publicNetworkAccess |
                        Should -Be $(if ($family -eq 'functionApp' -and $scenario -eq 'Restricted') { 'Disabled' } else { $mode })
                    $network[$family].privateEndpoint | Should -Be ($scenario -eq 'Private')
                    $network[$family].permittedIPs.Count | Should -Be 0
                }
            } else {
                Set-CuiValue $state "steps('$Step').$Section.$Subnets" @('/subnets/explicit', '')
                Invoke-CuiExpression $outputs[$ModeOutput] $state | Should -Be $mode
                (Invoke-CuiExpression $outputs[$IPOutput] $state).Count | Should -Be 0
                if ($PrivateOutput) {
                    Invoke-CuiExpression $outputs[$PrivateOutput] $state | Should -Be ($scenario -eq 'Private')
                } else {
                    Invoke-CuiExpression $outputs.storageNetworkAccess $state |
                        Should -Be $(switch ($scenario) { Private { 'PrivateEndpoint' }; Restricted { 'ServiceEndpoint' }; Public { 'PublicEndpoint' } })
                }
                (Invoke-CuiExpression $outputs[$SubnetOutput] $state) -join ',' |
                    Should -Be $(if ($scenario -eq 'Restricted') { '/subnets/explicit' } else { '' })
            }
        }
    }

    It 'requires explicit service-endpoint subnets in Restricted owner forms' {
        if (-not $Subnets) { return }
        $control = $sectionControl.elements | Where-Object name -eq $Subnets
        foreach ($scenario in @('Private', 'Restricted', 'Public')) {
            Set-CuiValue $state "steps('$Step').$Section.scenario" $scenario
            Invoke-CuiExpression $control.visible $state | Should -Be ($scenario -eq 'Restricted')
            Invoke-CuiExpression $control.constraints.required $state | Should -Be ($scenario -eq 'Restricted')
        }
    }

    It 'does not reference removed controls or Custom networking branches' {
        $networkText = ConvertTo-Json -InputObject $stepControl -Depth 100
        $outputText = ConvertTo-Json -InputObject $outputs -Depth 100
        ($networkText + $outputText) | Should -Not -Match "\.scenario, 'Custom'|\.(?:storagePermittedIPs|functionAppPermittedIPs|functionAppPrivateEndpointPermittedIPs|permittedIPs)[),.]"
        $knownReferences = @{}
        function Add-ControlReferences($Elements, $Prefix) {
            foreach ($element in $Elements) {
                $reference = "$Prefix.$($element.name)"
                $knownReferences[$reference] = $true
                if ($element.elements) { Add-ControlReferences $element.elements $reference }
            }
        }
        foreach ($stepItem in $form.view.properties.steps) {
            Add-ControlReferences $stepItem.elements "steps('$($stepItem.name)')"
        }
        foreach ($match in [regex]::Matches(($networkText + $outputText), "steps\('[^']+'\)(?:\.[A-Za-z_][A-Za-z0-9_]*)+")) {
            $reference = $match.Value
            $resolved = $false
            while ($reference.Contains('.')) {
                if ($knownReferences.ContainsKey($reference)) { $resolved = $true; break }
                $reference = $reference.Substring(0, $reference.LastIndexOf('.'))
            }
            $resolved | Should -BeTrue -Because "$($match.Value) must reference an existing control"
        }
    }
}

Describe 'Preset-specific service requirements' {
    It 'keeps Shared Services Backup separate with only Private and Public choices' {
        $form = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $step = $form.view.properties.steps | Where-Object name -eq operations
        $section = $step.elements | Where-Object name -eq backupNetworking
        ($section.elements | Where-Object name -eq scenario).constraints.allowedValues.value | Should -Be @('Private', 'Public')
        foreach ($scenario in @('Private', 'Public')) {
            $state = @{ operations = @{ resources = @{ deployFSLogixBackupVault = $true }; backupNetworking = @{ scenario = $scenario } } }
            Invoke-CuiExpression $form.view.outputs.parameters.backupPrivateEndpoint $state | Should -Be ($scenario -eq 'Private')
            Invoke-CuiExpression $form.view.outputs.parameters.backupPublicNetworkAccess $state |
                Should -Be $(if ($scenario -eq 'Private') { 'Disabled' } else { 'Enabled' })
        }
    }

    It 'limits Replacer Storage choices to Public when outbound integration is Off' {
        $form = Get-Content (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $step = $form.view.properties.steps | Where-Object name -eq infrastructure
        $integration = ($step.elements | Where-Object name -eq outboundAccess).elements | Where-Object name -eq enableVnetIntegration
        $scenario = ($step.elements | Where-Object name -eq storageServiceEndpointAccess).elements | Where-Object name -eq scenario
        foreach ($enabled in @($true, $false)) {
            $state = @{}
            Set-ShrFormNetworking $state -StorageMode Disabled -Integration $enabled
            Set-CuiValue $state "steps('infrastructure').outboundAccess.functionAppOutboundSubnet" '/subnets/outbound'
            $integration.constraints.allowedValues.value | Should -Be @($true, $false)
            $options = @(Invoke-CuiExpression $scenario.constraints.allowedValues $state)
            ($options.value -join ',') | Should -Be $(if ($enabled) { 'Public,Restricted,Private' } else { 'Public' })
            Invoke-CuiExpression $form.view.outputs.parameters.functionAppDelegatedSubnetResourceId $state |
                Should -Be $(if ($enabled) { '/subnets/outbound' } else { '' })
        }
    }
}
