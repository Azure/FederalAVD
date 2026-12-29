BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\Invoke-DocsChecks.ps1'
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw 'Unable to parse the docs check runner.' }
    $function = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-DocsChangePlan'
    }, $true)
    Invoke-Expression $function.Extent.Text
}

Describe 'Docs check selection' {
    It 'blocks deployment code before searching for tests' {
        $changes = @("M`tdeployments/example.bicep", "M`tdeployments/example.json", "M`tdeployments/example.ps1")
        $plan = Get-DocsChangePlan -Changes $changes -BaseTests @() -Grep { throw 'grep must not run' }
        $plan.Forbidden.Count | Should -Be 3
        $plan.Forbidden | Should -Contain 'deployments/example.bicep'
        $plan.Forbidden | Should -Contain 'deployments/example.json'
        $plan.Forbidden | Should -Contain 'deployments/example.ps1'
    }

    It 'selects tests for old renamed paths and changed non-Markdown paths' {
        $changes = @("R100`tdocs/old.md`tdocs/new.md", "M`ttools/check.ps1", "M`tdocs/unchanged-topic.md")
        $grep = {
            param($path)
            switch ($path) {
                'docs/old.md' { 'tests/OldPath.Tests.ps1' }
                'tools/check.ps1' { 'tests/Tool.Tests.ps1' }
                default { throw "Unexpected lookup: $path" }
            }
        }
        $plan = Get-DocsChangePlan -Changes $changes -BaseTests @('tests/Docs.Example.Tests.ps1') -Grep $grep
        $plan.Forbidden.Count | Should -Be 0
        $plan.Tests['tests/OldPath.Tests.ps1'] | Should -Contain 'references docs/old.md'
        $plan.Tests['tests/Tool.Tests.ps1'] | Should -Contain 'references tools/check.ps1'
        $plan.Tests['tests/Docs.Example.Tests.ps1'] | Should -Contain 'always'
    }

    It 'selects UI form tests while allowing UI form JSON' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example/uiFormDefinition.json") -BaseTests @() -Grep { param($path) }
        $plan.Forbidden.Count | Should -Be 0
        $plan.Forms | Should -Contain 'deployments/example/uiFormDefinition.json'
        $plan.Tests['tests/UiFormRules.Tests.ps1'] | Should -Contain 'UI form changed'
    }
}
