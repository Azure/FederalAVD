BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\imageBuild\imageBuild.json') -Raw |
        ConvertFrom-Json -Depth 100
    $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\imageBuild\uiFormDefinition.json') -Raw |
        ConvertFrom-Json -Depth 100
    $step = $form.view.properties.steps | Where-Object name -eq 'imageCustomizations'
    $updates = ($step.elements | Where-Object name -eq 'updates').elements
}

Describe 'Image Build update source validation' {
    It 'fails the compiled resource-group name for MU in Secret or Top Secret only when updates are enabled' {
        $expression = $template.variables.imageBuildResourceGroupName
        $pattern = "if\((and\(and\(parameters\('installUpdates'\).*?), fail\('updateService MU installs no updates in Azure Government Secret or Top Secret\. Set updateService to WSUS with wsusServer, or set installUpdates to false\.'\), if\(empty\(parameters\('imageBuildResourceGroupId'\)\)"
        $match = [regex]::Match($expression, $pattern)
        $match.Success | Should -BeTrue
        $predicate = '[' + $match.Groups[1].Value.Replace("parameters('installUpdates')", "steps('inputs').installUpdates").
            Replace("parameters('updateService')", "steps('inputs').updateService").
            Replace("variables('cloud')", "steps('inputs').cloud") + ']'
        $template.variables.cloud | Should -Be "[toLower(environment().name)]"
        foreach ($cloud in @('uss-example', 'usn-example', 'azurecloud', 'azureusgovernment')) {
            foreach ($enabled in @($true, $false)) {
                foreach ($service in @('MU', 'WSUS')) {
                    $steps = @{ inputs = @{ cloud = $cloud; installUpdates = $enabled; updateService = $service } }
                    $expected = $enabled -and $service -eq 'MU' -and ($cloud.StartsWith('uss') -or $cloud.StartsWith('usn'))
                    Invoke-CuiExpression $predicate $steps | Should -Be $expected
                }
            }
        }
    }

    It 'shows the warning only when updates and MU are selected' {
        $warning = $updates | Where-Object name -eq 'microsoftUpdateWarning'
        $warning.type | Should -Be 'Microsoft.Common.InfoBox'
        $warning.options.style | Should -Be 'Warning'
        $warning.options.text | Should -Be 'Microsoft Update requires internet access. In Azure Government Secret and Azure Government Top Secret, deployment is rejected when Install Updates uses Microsoft Update. Select WSUS and provide an approved WSUS server URL, or turn off Install Updates.'
        foreach ($enabled in @($true, $false)) {
            foreach ($service in @('MU', 'WSUS')) {
                $steps = @{ imageCustomizations = @{ updates = @{ installUpdates = $enabled; updateService = $service } } }
                Invoke-CuiExpression $warning.visible $steps | Should -Be ($enabled -and $service -eq 'MU')
            }
        }
        Invoke-CuiExpression $warning.visible @{} | Should -BeFalse
    }
}
