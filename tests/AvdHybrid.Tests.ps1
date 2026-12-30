BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $addonDir = Join-Path $repoRoot 'deployments\add-ons\avdHybrid'
    $mainBicepPath = Join-Path $addonDir 'main.bicep'
    $mainJsonPath = Join-Path $addonDir 'main.json'
    $formPath = Join-Path $addonDir 'uiFormDefinition.json'
    $paramsPath = Join-Path $repoRoot 'customer-examples\parameters\add-ons\avdHybrid.parameters.json'
    $publisherPath = Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'

    $mainBicep = Get-Content -LiteralPath $mainBicepPath -Raw
    $controlPlaneBicep = Get-Content -LiteralPath (Join-Path $addonDir 'modules\controlPlane.bicep') -Raw
    $arcExtensionsBicep = Get-Content -LiteralPath (Join-Path $addonDir 'modules\arcSessionHostExtensions.bicep') -Raw
    $arcMachineExtBicep = Get-Content -LiteralPath (Join-Path $addonDir 'modules\arcMachineExtension.bicep') -Raw
    $mainJsonRaw = Get-Content -LiteralPath $mainJsonPath -Raw
    $mainJson = $mainJsonRaw | ConvertFrom-Json -AsHashtable -Depth 1024
    $formRaw = Get-Content -LiteralPath $formPath -Raw
    $form = $formRaw | ConvertFrom-Json -AsHashtable -Depth 100
    $exampleParams = Get-Content -LiteralPath $paramsPath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $publisherAst = [Management.Automation.Language.Parser]::ParseFile($publisherPath, [ref]$null, [ref]$null)

    function Get-AllArmObjects {
        param($Template)
        $results = [Collections.Generic.List[object]]::new()
        function Visit-Template($Node) {
            if ($Node -isnot [System.Collections.IDictionary]) { return }
            $results.Add($Node)
            if ($Node.Contains('resources')) {
                $resCollection = if ($Node.resources -is [System.Collections.IDictionary]) {
                    $Node.resources.Values
                } else {
                    @($Node.resources)
                }
                foreach ($res in $resCollection) {
                    if ($res -is [System.Collections.IDictionary] -and $res.Contains('properties') -and $res.properties -is [System.Collections.IDictionary] -and $res.properties.Contains('template')) {
                        Visit-Template $res.properties.template
                    }
                }
            }
        }
        Visit-Template $Template
        return $results.ToArray()
    }

    function Get-AllFormElements {
        param($Elements)
        foreach ($el in @($Elements)) {
            if ($null -eq $el) { continue }
            $el
            if ($el.Contains('elements')) {
                Get-AllFormElements $el.elements
            }
        }
    }

    $allTemplates = @(Get-AllArmObjects $mainJson)
    $allFormElements = @(foreach ($step in $form.view.properties.steps) {
        Get-AllFormElements $step.elements
    })
}

Describe 'AVD Hybrid add-on contract and defaults' {
    It 'places file-level metadata before targetScope and imports in all Bicep files' {
        foreach ($content in @($mainBicep, $controlPlaneBicep, $arcExtensionsBicep, $arcMachineExtBicep)) {
            $metaIdx = $content.IndexOf('metadata name =')
            $scopeIdx = $content.IndexOf("targetScope =")
            $metaIdx | Should -BeGreaterOrEqual 0
            $scopeIdx | Should -BeGreaterThan $metaIdx
            $importIdx = $content.IndexOf('import {')
            if ($importIdx -ge 0) {
                $importIdx | Should -BeGreaterThan $metaIdx
            }
        }
    }

    It 'uses zero-meter safe defaults and bounded registration token parameters' {
        $p = $mainJson.parameters
        $p.hostPoolMode.defaultValue | Should -Be 'Create'
        $p.deployHostPoolPrivateEndpoint.defaultValue | Should -BeFalse
        $p.existingLogAnalyticsWorkspaceResourceId.defaultValue | Should -Be ''
        $p.hostPoolPublicNetworkAccess.defaultValue | Should -Be 'Enabled'
        $p.registrationTokenOperation.defaultValue | Should -Be 'None'
        $p.registrationTokenOperation.allowedValues | Should -Be @('Update', 'None', 'Delete')
        $p.registrationTokenExpirationHours.defaultValue | Should -Be 24
        $p.registrationTokenExpirationHours.minValue | Should -Be 1
        $p.registrationTokenExpirationHours.maxValue | Should -Be 648
        $p.allowCrossSubscriptionArcResourceGroup.defaultValue | Should -BeFalse
        $p.assignArcResourceGroupReaderRole.defaultValue | Should -BeTrue
        $p.arcMachineNames.maxLength | Should -Be 100
    }

    It 'reuses deployManagedIdentity on GA 2025-10-10 with startVMOnConnect false and explicit Group RBAC' {
        $controlPlaneBicep | Should -Match 'hostPools/deployManagedIdentity\.bicep'
        $controlPlaneBicep | Should -Match 'enableSystemAssignedIdentity:\s*true'
        $controlPlaneBicep | Should -Match 'startVMOnConnect:\s*false'
        $controlPlaneBicep | Should -Match "principalType:\s*'Group'"
        $controlPlaneBicep | Should -Match '1d18fff3-a72a-46b5-b4a9-0b38a3cd7e63'
        $mainBicep | Should -Match 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
        $hostPoolResources = @(foreach ($tmpl in $allTemplates) {
            if ($tmpl.Contains('resources')) {
                $resValues = if ($tmpl.resources -is [System.Collections.IDictionary]) { $tmpl.resources.Values } else { @($tmpl.resources) }
                foreach ($res in $resValues) {
                    if ($res -is [System.Collections.IDictionary] -and $res.type -eq 'Microsoft.DesktopVirtualization/hostPools') {
                        $res
                    }
                }
            }
        })
        $hostPoolResources.Count | Should -BeGreaterOrEqual 1
        foreach ($hp in $hostPoolResources) {
            $hp.apiVersion | Should -Be '2025-10-10'
        }
    }

    It 'wires workspaces/deploy.bicep directly without avdWorkspace.bicep or global workspaces' {
        $controlPlaneBicep | Should -Match 'desktopVirtualization/workspaces/deploy\.bicep'
        $controlPlaneBicep | Should -Not -Match 'avdWorkspace\.bicep'
        $controlPlaneBicep | Should -Match 'applicationGroupResourceIds:\s*\[applicationGroup\.outputs\.resourceId\]'
        $controlPlaneBicep | Should -Not -Match 'globalFeed'
        $workspaceResources = @(foreach ($tmpl in $allTemplates) {
            if ($tmpl.Contains('resources')) {
                if ($tmpl.resources -is [System.Collections.IDictionary]) {
                    foreach ($resName in $tmpl.resources.Keys) {
                        $resName | Should -Not -Match 'avdWorkspace|globalFeed'
                    }
                }
                $resValues = if ($tmpl.resources -is [System.Collections.IDictionary]) { $tmpl.resources.Values } else { @($tmpl.resources) }
                foreach ($res in $resValues) {
                    if ($res -is [System.Collections.IDictionary] -and $res.type -eq 'Microsoft.DesktopVirtualization/workspaces') {
                        $res
                    }
                }
            }
        })
        $workspaceResources.Count | Should -BeGreaterOrEqual 1
        $wsJson = $workspaceResources | ConvertTo-Json -Depth 50 -Compress
        $wsJson | Should -Match 'applicationGroupReferences'
        $mainJsonRaw | Should -Match 'union\('
    }

    It 'enforces all required fail(...) invariants in the compiled ARM template' {
        $mainJsonRaw | Should -Match 'controlPlaneResourceGroupName is required'
        $mainJsonRaw | Should -Match 'arcResourceGroupName is required'
        $mainJsonRaw | Should -Match 'arcSubscriptionId must be a valid GUID'
        $mainJsonRaw | Should -Match 'allowCrossSubscriptionArcResourceGroup to true'
        $mainJsonRaw | Should -Match 'existingHostPoolResourceId must be a valid'
        $mainJsonRaw | Should -Match 'existingFeedWorkspaceResourceId must be a valid'
        $mainJsonRaw | Should -Match 'hostPoolPrivateEndpointSubnetResourceId must be a valid'
        $mainJsonRaw | Should -Match 'hostPoolPublicNetworkAccess cannot be Disabled'
        $mainJsonRaw | Should -Match 'When deployHostPoolPrivateEndpoint is true'
        $mainJsonRaw | Should -Match 'registrationTokenOperation cannot be Delete when onboarding arcMachineNames in Create mode'
        $mainJsonRaw | Should -Match 'avdPrivateDnsZoneResourceId must be a valid'
        $mainJsonRaw | Should -Match 'existingLogAnalyticsWorkspaceResourceId must be a valid'
        $mainJsonRaw | Should -Match 'arcMachineNames must not contain blank or whitespace-only entries'
        $mainJsonRaw | Should -Match 'arcMachineNames must not contain duplicate machine names'
        $mainJsonRaw | Should -Match 'does not have a system-assigned managed identity'
        $mainJsonRaw | Should -Match 'hostPoolResourceId must be a valid'
        $mainJsonRaw | Should -Match 'does not have a valid registration token'
        ([regex]::Matches($mainBicep, '\ballInputsValid\b')).Count | Should -BeGreaterOrEqual 5
        ([regex]::Matches($arcExtensionsBicep, '\binputsValid\b')).Count | Should -BeGreaterOrEqual 3
    }

    It 'keeps registration tokens secret-free across all parameters and outputs' {
        foreach ($tmpl in $allTemplates) {
            if ($tmpl.Contains('parameters')) {
                foreach ($paramName in $tmpl.parameters.Keys) {
                    $paramName | Should -Not -Match 'registrationToken($|Value|Secret)|tokenSecret'
                }
            }
            if ($tmpl.Contains('outputs')) {
                foreach ($outName in $tmpl.outputs.Keys) {
                    $outName | Should -Not -Match 'registrationToken|tokenSecret'
                }
            }
        }
        $arcMachineExtBicep | Should -Match 'listRegistrationTokens\(\)'
        $arcMachineExtBicep | Should -Match "publisher:\s*'Microsoft\.AzureVirtualDesktop'"
        $arcMachineExtBicep | Should -Match "type:\s*'CloudDeviceExtension'"
        $arcMachineExtBicep | Should -Match 'autoUpgradeMinorVersion:\s*true'
        $extResources = @(foreach ($tmpl in $allTemplates) {
            if ($tmpl.Contains('resources')) {
                $resValues = if ($tmpl.resources -is [System.Collections.IDictionary]) { $tmpl.resources.Values } else { @($tmpl.resources) }
                foreach ($res in $resValues) {
                    if ($res -is [System.Collections.IDictionary] -and $res.type -eq 'Microsoft.HybridCompute/machines/extensions') {
                        $res
                    }
                }
            }
        })
        $extResources.Count | Should -Be 1
        $extResources[0].properties.Contains('enableAutomaticUpgrade') | Should -BeFalse
        $extResources[0].properties.protectedSettings.registrationToken | Should -Match 'listRegistrationTokens\('
        if ($extResources[0].properties.Contains('settings')) {
            ($extResources[0].properties.settings | ConvertTo-Json -Depth 20 -Compress) | Should -Not -Match 'registrationToken'
        }
        $arcExtensionsBicep | Should -Match 'arcMachines\[i\]\.location'
        $mainBicep | Should -Match 'dependsOn:\s*\[\s*arcResourceGroupReaderRole\s*\]'
    }
}

Describe 'AVD Hybrid publisher air-gapped gating' {
    It 'registers avd-hybrid with NotSupportedInAirGapped true and valid file paths' {
        $catalogBlock = $publisherAst.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and $node.Extent.Text.StartsWith('if ($CreateAddOns)')
        }, $true)
        $CreateAddOns = $true
        $addOnsSupplied = $false
        $isAirGappedCloud = $false
        $templateSpecs = @()
        $publisherRoot = Split-Path -Parent $publisherPath
        Invoke-Expression ($catalogBlock.Extent.Text.Replace('$PSScriptRoot', '$publisherRoot'))
        $entry = @($templateSpecs | Where-Object Purpose -eq 'avd-hybrid')
        $entry.Count | Should -Be 1
        (Test-Path -LiteralPath $entry[0].TemplateFile -PathType Leaf) | Should -BeTrue
        (Test-Path -LiteralPath $entry[0].UiFormDefinition -PathType Leaf) | Should -BeTrue
        $catalogEntry = @($addOnCatalog | Where-Object { $_.Purpose -eq 'avd-hybrid' })
        $catalogEntry.Count | Should -Be 1
        $catalogEntry[0].NotSupportedInAirGapped | Should -BeTrue
    }

    It 'skips avd-hybrid and m365-route-table-updater by default in air-gapped clouds' {
        $catalogBlock = $publisherAst.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and $node.Extent.Text.StartsWith('if ($CreateAddOns)')
        }, $true)
        $CreateAddOns = $true
        $addOnsSupplied = $false
        $isAirGappedCloud = $true
        $templateSpecs = @()
        $publisherRoot = Split-Path -Parent $publisherPath
        Invoke-Expression ($catalogBlock.Extent.Text.Replace('$PSScriptRoot', '$publisherRoot'))
        @($templateSpecs.Purpose) | Should -Not -Contain 'avd-hybrid'
        @($templateSpecs.Purpose) | Should -Not -Contain 'm365-route-table-updater'
    }

    It 'rejects explicit avd-hybrid selection in air-gapped clouds' {
        $catalogBlock = $publisherAst.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and $node.Extent.Text.StartsWith('if ($CreateAddOns)')
        }, $true)
        $CreateAddOns = $true
        $addOnsSupplied = $true
        $isAirGappedCloud = $true
        $AddOns = @('avd-hybrid')
        $templateSpecs = @()
        $publisherRoot = Split-Path -Parent $publisherPath
        { Invoke-Expression ($catalogBlock.Extent.Text.Replace('$PSScriptRoot', '$publisherRoot')) } |
            Should -Throw 'avd-hybrid is not supported in this cloud. Nothing has been published.'
        $templateSpecs.Count | Should -Be 0
    }

    It 'preserves the exact m365-route-table-updater air-gapped rejection message' {
        $catalogBlock = $publisherAst.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and $node.Extent.Text.StartsWith('if ($CreateAddOns)')
        }, $true)
        $CreateAddOns = $true
        $addOnsSupplied = $true
        $isAirGappedCloud = $true
        $AddOns = @('m365-route-table-updater')
        $templateSpecs = @()
        $publisherRoot = Split-Path -Parent $publisherPath
        { Invoke-Expression ($catalogBlock.Extent.Text.Replace('$PSScriptRoot', '$publisherRoot')) } |
            Should -Throw 'm365-route-table-updater is not supported in this cloud. Nothing has been published.'
    }

    It 'uses plural wording when multiple blocked add-ons are requested in air-gapped clouds' {
        $catalogBlock = $publisherAst.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and $node.Extent.Text.StartsWith('if ($CreateAddOns)')
        }, $true)
        $CreateAddOns = $true
        $addOnsSupplied = $true
        $isAirGappedCloud = $true
        $AddOns = @('m365-route-table-updater', 'avd-hybrid')
        $templateSpecs = @()
        $publisherRoot = Split-Path -Parent $publisherPath
        { Invoke-Expression ($catalogBlock.Extent.Text.Replace('$PSScriptRoot', '$publisherRoot')) } |
            Should -Throw 'm365-route-table-updater, avd-hybrid are not supported in this cloud. Nothing has been published.'
    }
}

Describe 'AVD Hybrid UI form and example parameters' {
    It 'uses the 2021-09-09 Form View schema and maps every output to main.json parameters' {
        $form.'$schema' | Should -Be 'https://schema.management.azure.com/schemas/2021-09-09/uiFormDefinition.schema.json'
        $form.view.outputs.kind | Should -Be 'Subscription'
        $outputKeys = @($form.view.outputs.parameters.Keys)
        foreach ($key in $outputKeys) {
            $mainJson.parameters.Contains($key) | Should -BeTrue -Because "form output '$key' must map to a main.json parameter"
        }
        $mainJson.parameters.Keys | ForEach-Object {
            if (-not $mainJson.parameters[$_].Contains('defaultValue')) {
                $outputKeys | Should -Contain $_ -Because "required parameter '$_' must be mapped by the form"
            }
        }
    }

    It 'uses literal TextBlock text, label-matched dropdown defaults, and valid InfoBox styles' {
        foreach ($el in $allFormElements) {
            if ($el.type -eq 'Microsoft.Common.TextBlock') {
                $el.options.text | Should -Not -Match '^\['
            }
            if ($el.type -eq 'Microsoft.Common.InfoBox') {
                $el.options.style | Should -BeIn @('Info', 'Warning', 'Error', 'None', 'Success')
            }
            if ($el.type -eq 'Microsoft.Common.DropDown' -and $el.Contains('defaultValue') -and $el.defaultValue -notmatch '^\[') {
                if ($el.constraints.allowedValues -is [array]) {
                    @($el.constraints.allowedValues.label) | Should -Contain $el.defaultValue -Because "dropdown '$($el.name)' defaultValue must match a display label"
                }
            }
            if ($el.type -eq 'Microsoft.Solutions.ArmApiControl') {
                $el.Contains('visible') | Should -BeFalse
                [string]::IsNullOrWhiteSpace($el.request.path) | Should -BeFalse
            }
        }
    }

    It 'requires registrationTokenConfirmed in Existing mode and Create mode with None when Arc machines are selected' {
        $confirm = @($allFormElements | Where-Object { $_.name -eq 'registrationTokenConfirmed' })
        $confirm.Count | Should -Be 1
        $confirm[0].type | Should -Be 'Microsoft.Common.CheckBox'
        $confirm[0].constraints.required | Should -BeOfType [string]
        $confirm[0].constraints.required | Should -Match '^\[.+\]$'
        $confirm[0].constraints.required | Should -Match 'Existing'
        $confirm[0].constraints.required | Should -Match 'Create'
        $confirm[0].constraints.required | Should -Match 'None'
        $confirm[0].constraints.required | Should -Match 'arcMachineNames'
        $confirm[0].visible | Should -Match 'Existing'
        $confirm[0].visible | Should -Match 'Create'
        $confirm[0].visible | Should -Match 'None'
        $confirm[0].visible | Should -Match 'arcMachineNames'
    }

    It 'escapes subscription displayNames and checks null API values across all dynamic dropdowns' {
        foreach ($name in @('hostPoolSubscription', 'workspaceSubscription', 'lawSubscription', 'arcSubscription')) {
            $ctrl = @($allFormElements | Where-Object { $_.name -eq $name })
            $ctrl.Count | Should -Be 1
            $av = $ctrl[0].constraints.allowedValues
            $av | Should -Match "equals\(string\(steps\('basics'\)\.subscriptionsApi\.value\),\s*'null'\)"
            $av | Should -Match "decodeUriComponent\('%5C'\)"
            $av | Should -Match "decodeUriComponent\('%22'\)"
        }
        foreach ($name in @('existingHostPool', 'existingControlPlaneResourceGroup', 'existingFeedWorkspace', 'existingLogAnalyticsWorkspace', 'arcResourceGroup', 'arcMachineNames')) {
            $ctrl = @($allFormElements | Where-Object { $_.name -eq $name })
            $ctrl.Count | Should -Be 1
            $ctrl[0].constraints.allowedValues | Should -Match "equals\(string\(steps\([^)]+\)\.[A-Za-z0-9_.]+\.value\),\s*'null'\)"
        }
        $dnsCtrl = @($allFormElements | Where-Object { $_.name -eq 'avdPrivateDnsZoneResourceId' })
        $dnsCtrl.Count | Should -Be 1
        $dnsCtrl[0].constraints.regex | Should -Match 'privateDnsZones'
    }

    It 'gates required constraints with expressions on conditionally visible controls' {
        $conditionalRequiredNames = @(
            'identifier',
            'hostPoolSubscription',
            'existingHostPool',
            'existingControlPlaneResourceGroup',
            'workspaceSubscription',
            'existingFeedWorkspace',
            'registrationTokenExpirationHours',
            'lawSubscription',
            'existingLogAnalyticsWorkspace',
            'hostPoolPublicNetworkAccess',
            'peSubnetResourceId',
            'allowCrossSubscriptionArcResourceGroup',
            'arcResourceGroup',
            'registrationTokenConfirmed'
        )
        foreach ($name in $conditionalRequiredNames) {
            $ctrl = @($allFormElements | Where-Object { $_.name -eq $name })
            $ctrl.Count | Should -Be 1 -Because "control '$name' must exist once"
            $req = $ctrl[0].constraints.required
            ($req -is [string] -and $req -match '^\[.+\]$') | Should -BeTrue -Because "control '$name' must gate constraints.required with an expression"
        }
        $form.view.outputs.parameters.arcResourceGroupName | Should -Be "[coalesce(steps('arcHosts').arcResourceGroup, '')]"
    }

    It 'filters empty appGroupSecurityGroups rows in both UI form and controlPlane.bicep' {
        $sgOutput = $form.view.outputs.parameters.appGroupSecurityGroups
        $sgOutput | Should -Match 'filter\('
        $sgOutput | Should -Match 'not\(empty\(row\.objectId\)\)'
        $controlPlaneBicep | Should -Match 'var effectiveAppGroupSecurityGroups = filter\(appGroupSecurityGroups, id => !empty\(trim\(id\)\)\)'
        $controlPlaneBicep | Should -Match 'if \(!empty\(effectiveAppGroupSecurityGroups\)\)'
        $controlPlaneBicep | Should -Match 'for principalId in effectiveAppGroupSecurityGroups:'
    }

    It 'binds a single TagsByResource directly to outputs.parameters.tags' {
        $tagControls = @($allFormElements | Where-Object { $_.type -eq 'Microsoft.Common.TagsByResource' })
        $tagControls.Count | Should -Be 1
        $form.view.outputs.parameters.tags | Should -Be "[steps('tagsAndNaming').tagsSection.tags]"
    }

    It 'keeps example parameter keys aligned with main.json' {
        $exampleParams.parameters.Keys.Count | Should -BeGreaterThan 0
        foreach ($key in $exampleParams.parameters.Keys) {
            $mainJson.parameters.Contains($key) | Should -BeTrue -Because "example parameter '$key' must exist in main.json"
        }
        $exampleParams.parameters.deployHostPoolPrivateEndpoint.value | Should -BeFalse
        $exampleParams.parameters.existingLogAnalyticsWorkspaceResourceId.value | Should -Be ''
        $exampleParams.parameters.registrationTokenOperation.value | Should -Be 'None'
    }
}
