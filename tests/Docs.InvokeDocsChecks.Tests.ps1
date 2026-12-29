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
    $relocationFunction = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-RelocatedShrDocTest'
    }, $true)
    Invoke-Expression $relocationFunction.Extent.Text
}

Describe 'Docs check selection' {
    It 'blocks deployment code before searching for tests' {
        $changes = @("M`tdeployments/example.bicep", "M`tdeployments/example.json")
        $plan = Get-DocsChangePlan -Changes $changes -BaseTests @() -Grep { throw 'grep must not run' }
        $plan.Forbidden.Count | Should -Be 2
        $plan.Forbidden | Should -Contain 'deployments/example.bicep'
        $plan.Forbidden | Should -Contain 'deployments/example.json'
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
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example/uiFormDefinition.json") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -1 +1 @@', '-old.md', '+new.md' }
        $plan.Forbidden.Count | Should -Be 0
        $plan.Forms | Should -Contain 'deployments/example/uiFormDefinition.json'
        $plan.Tests['tests/UiFormRules.Tests.ps1'] | Should -Contain 'UI form changed'
    }

    It 'permits reference-only PowerShell edits and records both line numbers' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -7 +7 @@', '-old.md', '+new.md' }
        $plan.Forbidden.Count | Should -Be 0
        $plan.ReferenceOnly[0].Lines | Should -Contain '-7'
        $plan.ReferenceOnly[0].Lines | Should -Contain '+7'
    }

    It 'rejects a PowerShell edit with a non-reference line' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -1 +1 @@', '-old.md', '+Write-Host changed' }
        $plan.Forbidden | Should -Contain 'deployments/example.ps1'
    }

    It 'rejects reference-only Bicep and owner-folder PowerShell edits' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.bicep", "M`tdeployments/add-ons/imageValidation/run.ps1", "M`tdeployments/add-ons/fslogixProfileManagement/run.ps1") -BaseTests @() -Grep { throw 'must not run' } -Diff { param($path) '@@ -1 +1 @@', '-old.md', '+new.md' }
        $plan.Forbidden.Count | Should -Be 3
    }

    It 'allows only the moved test and its adjacent blank line' {
        $path = 'tests/SessionHostReplacer.Observability.Tests.ps1'
        $original = "It 'uses native invocation outcomes for idle-aware timer alert examples' {`n    'value' | Should -Be 'value'`n}`n`nIt 'unrelated' { 'other' | Should -Be 'other' }"
        $moved = "It 'uses native invocation outcomes for idle-aware timer alert examples' {`n    'value' | Should -Be 'value'`n}"
        $removed = @('@@ -1,4 +0,0 @@', "-It 'uses native invocation outcomes for idle-aware timer alert examples' {", "-    'value' | Should -Be 'value'", '-}', '-')
        Test-RelocatedShrDocTest -Path $path -DiffLines $removed -Original $original -Moved $moved | Should -BeTrue
        Test-RelocatedShrDocTest -Path $path -DiffLines ($removed + "-It 'unrelated' { 'other' | Should -Be 'other' }") -Original $original -Moved $moved | Should -BeFalse
        Test-RelocatedShrDocTest -Path $path -DiffLines ($removed + "+'new unrelated code'") -Original $original -Moved $moved | Should -BeFalse
    }
}
