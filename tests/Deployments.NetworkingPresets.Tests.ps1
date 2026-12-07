BeforeDiscovery {
    $presetForms = @(
        @{ Folder = 'sharedServices'; Entry = 'sharedServices'; Step = 'operations'; Section = 'permittedIPsSection'; Subnets = 'keyVaultServiceEndpointSubnets'; SubnetOutput = 'keyVaultServiceEndpointSubnetResourceIds'; IPOutput = 'permittedIPs'; ModeOutput = 'keyVaultPublicNetworkAccess'; PrivateOutput = 'privateEndpoint'; PublicControl = 'paasPublicNetworkAccess'; PrivateControl = 'keyVaultPrivateEndpoint' }
        @{ Folder = 'imageManagement'; Entry = 'imageManagement'; Step = 'storageAccounts'; Section = 'paasConnectivity'; Subnets = 'serviceEndpointSubnets'; SubnetOutput = 'storageServiceEndpointSubnetResourceIds'; IPOutput = 'storagePermittedIPs'; ModeOutput = 'storagePublicNetworkAccess'; PrivateOutput = ''; PublicControl = 'paasPublicNetworkAccess'; PrivateControl = 'storagePrivateEndpoint' }
        @{ Folder = 'add-ons\fslogixStorage'; Entry = 'main'; Step = 'zeroTrust'; Section = 'storageServiceEndpointAccess'; Subnets = 'storageServiceEndpointSubnets'; SubnetOutput = 'storageServiceEndpointSubnetResourceIds'; IPOutput = 'storagePermittedIPs'; ModeOutput = 'storagePublicNetworkAccess'; PrivateOutput = 'storagePrivateEndpoint'; PublicControl = 'storagePublicNetworkAccess'; PrivateControl = 'storagePrivateEndpoint' }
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

    It 'keeps the secure default and exposes independent endpoint controls only in Custom' {
        $choice = $sectionControl.elements | Where-Object name -eq scenario
        $choice.defaultValue | Should -Be 'Private connectivity'
        $choice.constraints.allowedValues.value | Should -Be @('Private', 'Restricted', 'Public', 'Custom')
        ($choice.constraints.allowedValues | Where-Object value -eq Public).description | Should -Match 'Public access from all networks'
        foreach ($name in @($PublicControl, $PrivateControl)) {
            $control = $controls | Where-Object name -eq $name
            $control | Should -Not -BeNullOrEmpty
            foreach ($scenario in @('Private', 'Restricted', 'Public', 'Custom')) {
                Set-CuiValue $state "steps('$Step').$Section.scenario" $scenario
                Invoke-CuiExpression $control.visible $state | Should -Be ($scenario -eq 'Custom')
            }
        }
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

    It 'emits preset-specific networking and ignores stale Custom endpoint overrides' {
        foreach ($scenario in @('Private', 'Restricted', 'Public')) {
            Set-CuiValue $state "steps('$Step').$Section.scenario" $scenario
            $mode = switch ($scenario) { Private { 'Disabled' }; Restricted { 'EnabledWithRestrictions' }; Public { 'Enabled' } }
            Set-CuiValue $state "steps('$Step').$Section.$IPOutput" @(@{ ipAddress = '203.0.113.1'; value = '203.0.113.1' }, @{ ipAddress = ''; value = '' })
            Set-CuiValue $state "steps('$Step').$Section.$PublicControl" 'Enabled'
            Set-CuiValue $state "steps('$Step').$Section.$PrivateControl" $true
            Set-CuiValue $state "steps('$Step').$Section.$Subnets" @('/subnets/explicit', '')
            Invoke-CuiExpression $outputs[$ModeOutput] $state | Should -Be $mode
            (Invoke-CuiExpression $outputs[$IPOutput] $state) -join ',' |
                Should -Be $(if ($scenario -eq 'Restricted') { '203.0.113.1' } else { '' })
            if ($PrivateOutput) {
                Invoke-CuiExpression $outputs[$PrivateOutput] $state | Should -Be ($scenario -eq 'Private')
            } else {
                Invoke-CuiExpression $outputs.storageNetworkAccess $state |
                    Should -Be $(if ($scenario -eq 'Private') { 'PrivateEndpoint' } else { 'PublicEndpoint' })
            }
            (Invoke-CuiExpression $outputs[$SubnetOutput] $state) -join ',' |
                Should -Be $(if ($scenario -eq 'Restricted') { '/subnets/explicit' } else { '' })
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

    It 'references only existing controls in networking expressions and outputs' {
        $networkText = ConvertTo-Json -InputObject $stepControl -Depth 100
        $outputText = ConvertTo-Json -InputObject $outputs -Depth 100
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
    It 'keeps Shared Services Backup separate with Private and Public presets plus Custom' {
        $form = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $step = $form.view.properties.steps | Where-Object name -eq operations
        $section = $step.elements | Where-Object name -eq backupNetworking
        ($section.elements | Where-Object name -eq scenario).constraints.allowedValues.value | Should -Be @('Private', 'Public', 'Custom')
        foreach ($scenario in @('Private', 'Public', 'Custom')) {
            foreach ($privateEndpoint in @($false, $true)) {
                foreach ($publicAccess in @('Disabled', 'Enabled')) {
                    $state = @{ operations = @{ resources = @{ deployFSLogixBackupVault = $true }; backupNetworking = @{ scenario = $scenario; backupPrivateEndpoint = $privateEndpoint; backupPublicNetworkAccess = $publicAccess } } }
                    Invoke-CuiExpression $form.view.outputs.parameters.backupPrivateEndpoint $state |
                        Should -Be $(if ($scenario -eq 'Custom') { $privateEndpoint } else { $scenario -eq 'Private' })
                    Invoke-CuiExpression $form.view.outputs.parameters.backupPublicNetworkAccess $state |
                        Should -Be $(if ($scenario -eq 'Custom') { $publicAccess } elseif ($scenario -eq 'Private') { 'Disabled' } else { 'Enabled' })
                }
            }
        }
    }

    It 'limits Replacer Storage choices to Public when outbound integration is Off' {
        $form = Get-Content (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $step = $form.view.properties.steps | Where-Object name -eq networking
        $integration = $step.elements | Where-Object name -eq enableVnetIntegration
        $scenario = ($step.elements | Where-Object name -eq storageServiceEndpointAccess).elements | Where-Object name -eq scenario
        $integration.type | Should -Be 'Microsoft.Common.CheckBox'
        $integration.defaultValue | Should -BeTrue
        foreach ($enabled in @($true, $false)) {
            $state = @{}
            Set-ShrFormNetworking $state -StorageMode Disabled -Integration $enabled
            Set-CuiValue $state "steps('networking').outboundAccess.functionAppOutboundSubnet" '/subnets/outbound'
            $options = @(Invoke-CuiExpression $scenario.constraints.allowedValues $state)
            ($options.value -join ',') | Should -Be $(if ($enabled) { 'Public,Restricted,Private' } else { 'Public' })
            Invoke-CuiExpression $form.view.outputs.parameters.functionAppDelegatedSubnetResourceId $state |
                Should -Be $(if ($enabled) { '/subnets/outbound' } else { '' })
        }
    }
}
