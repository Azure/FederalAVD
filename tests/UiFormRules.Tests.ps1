BeforeDiscovery {
    $root = Split-Path -Parent $PSScriptRoot
    $formPaths = @(Get-ChildItem (Join-Path $root 'deployments') -Filter 'uiFormDefinition.json' -Recurse -File |
        Sort-Object FullName | ForEach-Object { [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/') })
    $ruleCases = @(foreach ($path in $formPaths) {
        foreach ($rule in @('a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l')) {
            @{ RelativePath = $path; Rule = $rule }
        }
    })
}

Describe 'Targeted Form View rules' {
    BeforeAll {
        $root = Split-Path -Parent $PSScriptRoot
        $baseline = @{
            'deployments/add-ons/fslogixStorage/uiFormDefinition.json|i' = @(
                '/view/properties/steps/3/elements/5/elements/9/visible' # remove when PR 2 merges (#140)
            )
            'deployments/add-ons/fslogixStorage/uiFormDefinition.json|j' = @(
                '/view/properties/steps/2/elements/29/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
            )
            'deployments/add-ons/fslogixStorage/uiFormDefinition.json|k' = @(
                '/view/properties/steps/2/elements/33/constraints/allowedValues' # remove when PR 2 merges (#140)
            )
            'deployments/add-ons/runCommandsOnVms/uiFormDefinition.json|d' = @(
                '/view/properties/steps/1/elements/6/constraints/columns/0/element/validations' # remove when PR 2 merges (#140)
                '/view/properties/steps/1/elements/8/constraints/columns/0/element/validations' # remove when PR 2 merges (#140)
                '/view/properties/steps/1/elements/15/constraints/columns/0/element/validations' # remove when PR 2 merges (#140)
            )
            'deployments/add-ons/runCommandsOnVms/uiFormDefinition.json|l' = @(
                '/view/properties/steps/1/elements/16/defaultValue' # remove when PR 2 merges (#140)
            )
            'deployments/add-ons/sessionHostReplacer/uiFormDefinition.json|h' = @(
                '/view/properties/steps/6/elements/1/elements/6/options/style' # remove when PR 2 merges (#140)
            )
            'deployments/automatedHostPools/uiFormDefinition.json|j' = @(
                '/view/properties/steps/1/elements/7/elements/0/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/4/elements/13/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/4/elements/15/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/4/elements/17/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/4/elements/19/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
            )
            'deployments/hostpools/uiFormDefinition.json|h' = @(
                '/view/properties/steps/2/elements/7/elements/1/options/style' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/10/elements/3/options/style' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/10/elements/6/options/style' # remove when PR 2 merges (#140)
            )
            'deployments/hostpools/uiFormDefinition.json|j' = @(
                '/view/properties/steps/1/elements/6/elements/0/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
                '/view/properties/steps/3/elements/17/elements/2/bladeReference/inFullScreen' # remove when PR 2 merges (#140)
            )
            'deployments/imageBuild/uiFormDefinition.json|d' = @(
                '/view/properties/steps/3/elements/7/elements/3/constraints/columns/0/element/validations' # remove when PR 2 merges (#140)
                '/view/properties/steps/3/elements/7/elements/7/constraints/columns/0/element/validations' # remove when PR 2 merges (#140)
            )
            'deployments/networking/uiFormDefinition.json|d' = @(
                '/view/properties/steps/1/elements/1/elements/10/constraints/width' # remove when PR 2 merges (#140)
            )
            'deployments/networking/uiFormDefinition.json|h' = @(
                '/view/properties/steps/1/elements/1/elements/0/options/style' # remove when PR 2 merges (#140)
                '/view/properties/steps/2/elements/0/options/style' # remove when PR 2 merges (#140)
            )
            'deployments/networking/uiFormDefinition.json|k' = @(
                '/view/properties/steps/2/elements/1/elements/20/constraints/allowedValues' # remove when PR 2 merges (#140)
            )
            'deployments/sharedServices/uiFormDefinition.json|b' = @(
                '/view/properties/steps/0/elements/3/scope/subscriptionId' # remove when PR 2 merges (#140)
            )
        }
        $formPaths = @(Get-ChildItem (Join-Path $root 'deployments') -Filter 'uiFormDefinition.json' -Recurse -File |
            Sort-Object FullName | ForEach-Object { [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/') })

        function Get-FormRuleFindings {
            param([string] $RelativePath)

            $findings = [Collections.Generic.List[object]]::new()
            $file = Join-Path $root $RelativePath
            try {
                $form = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            } catch {
                $findings.Add([pscustomobject]@{ Rule = 'a'; Pointer = '/'; Detail = 'Invalid JSON' })
                return $findings.ToArray()
            }

            function Add-Finding([string] $Rule, [string] $Pointer, [string] $Detail) {
                $findings.Add([pscustomobject]@{ Rule = $Rule; Pointer = $Pointer; Detail = $Detail })
            }

            # Learn: form-view-overview; output keys map to entry-template parameters.
            $directory = Split-Path -Parent $file
            $entries = @(Get-ChildItem -LiteralPath $directory -Filter '*.bicep' -File | Where-Object {
                Test-Path -LiteralPath ([IO.Path]::ChangeExtension($_.FullName, '.json'))
            })
            if ($entries.Count -ne 1) {
                Add-Finding 'a' '/view/outputs/parameters' "Expected one entry-template pair, found $($entries.Count)"
            } else {
                $template = Get-Content -LiteralPath ([IO.Path]::ChangeExtension($entries[0].FullName, '.json')) -Raw | ConvertFrom-Json -AsHashtable
                foreach ($name in $form.view.outputs.parameters.Keys) {
                    if (-not $template.parameters.Contains($name)) {
                        Add-Finding 'a' "/view/outputs/parameters/$name" 'No matching entry-template parameter'
                    }
                }
            }

            $scopeCount = 0
            function Visit-Controls($Elements, [string] $Pointer, [int] $StepIndex, [bool] $TopLevel, [bool] $SingleElement = $false) {
                for ($index = 0; $index -lt $Elements.Count; $index++) {
                    $control = $Elements[$index]
                    $path = if ($SingleElement) { $Pointer } else { "$Pointer/$index" }
                    $type = $control.type

                    # Learn: form-view-microsoft-common-locationselector.
                    if ($type -eq 'Microsoft.Common.LocationSelector' -and (-not $control.scope -or -not $control.scope.subscriptionId)) {
                        Add-Finding 'b' "$path/scope/subscriptionId" 'LocationSelector needs a subscription'
                    }

                    # Maintainer-confirmed: ResourceScope may follow intro elements in the first step.
                    if ($type -eq 'Microsoft.Common.ResourceScope') {
                        $script:scopeCount++
                        if ($StepIndex -ne 0 -or -not $TopLevel -or $script:scopeCount -gt 1) {
                            Add-Finding 'c' $path 'ResourceScope must appear at most once in the first step'
                        }
                    }

                    # Learn: microsoft-common-editablegrid; grid DropDown multi-select is maintainer-confirmed.
                    if ($type -eq 'Microsoft.Common.EditableGrid') {
                        if ($control.constraints.Contains('width') -and $control.constraints.width -cnotin @('Full', 'Medium', 'Small')) {
                            Add-Finding 'd' "$path/constraints/width" 'Grid width must be Full, Medium, or Small'
                        }
                        $columns = @($control.constraints.columns)
                        for ($columnIndex = 0; $columnIndex -lt $columns.Count; $columnIndex++) {
                            $element = $columns[$columnIndex].element
                            $elementPath = "$path/constraints/columns/$columnIndex/element"
                            if ($element.type -notin @('Microsoft.Common.TextBox', 'Microsoft.Common.OptionsGroup', 'Microsoft.Common.DropDown')) {
                                Add-Finding 'd' "$elementPath/type" 'Unsupported grid column control'
                            }
                            if ($element.Contains('validations')) {
                                Add-Finding 'd' "$elementPath/validations" 'Grid column validations belong under constraints'
                            }
                            Visit-Controls @($element) $elementPath $StepIndex $false $true
                        }
                    }

                    # Maintainer-confirmed Boolean CheckBox defaults; Learn: form-view-overview expressions.
                    if ($type -eq 'Microsoft.Common.CheckBox' -and $control.Contains('defaultValue')) {
                        $value = $control.defaultValue
                        if ($value -isnot [bool] -and ($value -isnot [string] -or $value -notmatch '^\[.+\]$')) {
                            Add-Finding 'e' "$path/defaultValue" 'CheckBox default must be Boolean or an expression'
                        }
                    }

                    # Learn: microsoft-common-dropdown.
                    if ($type -eq 'Microsoft.Common.DropDown' -and $control.defaultValue -is [array] -and $control.multiselect -cne $true) {
                        Add-Finding 'f' "$path/defaultValue" 'Array defaults require multiselect true'
                    }

                    # Learn: microsoft-solutions-resourceselector.
                    if ($type -eq 'Microsoft.Solutions.ResourceSelector' -and $control.Contains('options')) {
                        if ($control.options -isnot [System.Collections.IDictionary]) {
                            Add-Finding 'g' "$path/options" 'ResourceSelector options must be an object'
                        } else {
                            foreach ($key in $control.options.Keys) {
                                if ($key -ne 'filter') { Add-Finding 'g' "$path/options/$key" 'Undocumented ResourceSelector option' }
                            }
                            if ($control.options.Contains('filter')) {
                                if ($control.options.filter -isnot [System.Collections.IDictionary]) {
                                    Add-Finding 'g' "$path/options/filter" 'ResourceSelector filter must be an object'
                                } else {
                                    foreach ($key in $control.options.filter.Keys) {
                                        if ($key -notin @('subscription', 'location') -or $control.options.filter[$key] -cnotin @('all', 'onBasics')) {
                                            Add-Finding 'g' "$path/options/filter/$key" 'Undocumented ResourceSelector filter'
                                        }
                                    }
                                }
                            }
                        }
                    }

                    # Form skill: InfoBox style; Success is maintainer-confirmed.
                    if ($type -eq 'Microsoft.Common.InfoBox' -and (-not $control.options -or $control.options.style -cnotin @('Info', 'Warning', 'Error', 'None', 'Success'))) {
                        Add-Finding 'h' "$path/options/style" 'InfoBox needs a supported style'
                    }

                    # Learn: microsoft-solutions-armapicontrol; maintainer-confirmed: visible is unsupported.
                    if ($type -eq 'Microsoft.Solutions.ArmApiControl' -and $control.Contains('visible')) {
                        Add-Finding 'i' "$path/visible" 'Use condition instead of visible for API controls'
                    }

                    # Maintainer-confirmed: BladeInvokeControl inFullScreen is ignored.
                    if ($type -eq 'Microsoft.Solutions.BladeInvokeControl' -and $control.bladeReference -is [System.Collections.IDictionary] -and $control.bladeReference.Contains('inFullScreen')) {
                        Add-Finding 'j' "$path/bladeReference/inFullScreen" 'Remove ignored blade option'
                    }

                    # Learn: microsoft-common-optionsgroup; maintainer decision: allowedValues is a literal array.
                    if ($type -eq 'Microsoft.Common.OptionsGroup' -and $control.constraints.allowedValues -isnot [array]) {
                        Add-Finding 'k' "$path/constraints/allowedValues" 'OptionsGroup allowedValues must be a literal array'
                    }

                    # Learn: microsoft-common-textbox.
                    if ($type -eq 'Microsoft.Common.TextBox' -and $control.Contains('defaultValue') -and $control.defaultValue -isnot [string]) {
                        Add-Finding 'l' "$path/defaultValue" 'TextBox default must be a string'
                    }

                    if ($control.elements -is [array]) {
                        Visit-Controls $control.elements "$path/elements" $StepIndex $false
                    }
                }
            }

            $script:scopeCount = 0
            $steps = @($form.view.properties.steps)
            for ($stepIndex = 0; $stepIndex -lt $steps.Count; $stepIndex++) {
                Visit-Controls @($steps[$stepIndex].elements) "/view/properties/steps/$stepIndex/elements" $stepIndex $true
            }
            return $findings.ToArray()
        }

        $inventory = @{}
        foreach ($path in $formPaths) {
            $inventory[$path] = @(Get-FormRuleFindings $path)
        }
    }

    It 'applies rule <Rule> to <RelativePath>' -TestCases $ruleCases {
        param($RelativePath, $Rule)

        $inventory.ContainsKey($RelativePath) | Should -BeTrue -Because 'every discovered form must be inventoried'
        $actual = @($inventory[$RelativePath] | Where-Object Rule -eq $Rule | ForEach-Object Pointer)
        $expected = @($baseline["$RelativePath|$Rule"])
        $unexpected = @($actual | Where-Object { $_ -notin $expected })
        $stale = @($expected | Where-Object { $null -ne $_ -and $_ -notin $actual })
        $unexpected.Count | Should -Be 0 -Because "unexpected rule $Rule findings: $($unexpected -join ', ')"
        $stale.Count | Should -Be 0 -Because "stale rule $Rule baseline: $($stale -join ', ')"
    }

    It 'detects rule <Rule> in a deliberately invalid form' -TestCases @(
        foreach ($rule in @('a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l')) { @{ Rule = $rule } }
    ) {
        param($Rule)

        $root = Join-Path $TestDrive 'rule-fixtures'
        $directory = Join-Path $root 'deployments/fixture'
        $null = New-Item -ItemType Directory -Path $directory -Force
        Set-Content -LiteralPath (Join-Path $directory 'main.bicep') -Value ''
        Set-Content -LiteralPath (Join-Path $directory 'main.json') -Value '{"parameters":{}}'
        $form = @{
            view = @{
                outputs = @{ parameters = @{ unexpected = 'value' } }
                properties = @{ steps = @(
                    @{ elements = @(
                        @{ type = 'Microsoft.Common.LocationSelector'; name = 'location' }
                        @{ type = 'Microsoft.Common.EditableGrid'; name = 'grid'; constraints = @{ width = 'small'; columns = @(@{ element = @{ type = 'Microsoft.Common.TextBox'; validations = @() } }) } }
                        @{ type = 'Microsoft.Common.CheckBox'; name = 'checkbox'; defaultValue = 1 }
                        @{ type = 'Microsoft.Common.DropDown'; name = 'dropdown'; defaultValue = @('value'); multiselect = $false }
                        @{ type = 'Microsoft.Solutions.ResourceSelector'; name = 'resource'; options = @{ invalid = $true } }
                        @{ type = 'Microsoft.Common.InfoBox'; name = 'info'; options = @{ text = 'info' } }
                        @{ type = 'Microsoft.Solutions.ArmApiControl'; name = 'api'; visible = $true }
                        @{ type = 'Microsoft.Solutions.BladeInvokeControl'; name = 'blade'; bladeReference = @{ inFullScreen = $true } }
                        @{ type = 'Microsoft.Common.OptionsGroup'; name = 'options'; constraints = @{ allowedValues = '[createArray()]' } }
                        @{ type = 'Microsoft.Common.TextBox'; name = 'text'; defaultValue = 42 }
                    ) }
                    @{ elements = @(@{ type = 'Microsoft.Common.ResourceScope'; name = 'scope' }) }
                ) }
            }
        }
        $form | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath (Join-Path $directory 'uiFormDefinition.json')
        $findings = @(Get-FormRuleFindings 'deployments/fixture/uiFormDefinition.json')
        @($findings | Where-Object Rule -eq $Rule).Count | Should -BeGreaterThan 0
    }
}