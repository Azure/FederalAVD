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

    It 'allows a UI form tooltip edit and selects UI form tests and JSON validation' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example/uiFormDefinition.json") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -1 +1 @@', '-    "toolTip": "Old text",', '+    "toolTip": "New text",' }
        $plan.Forbidden.Count | Should -Be 0
        $plan.Forms | Should -Contain 'deployments/example/uiFormDefinition.json'
        $plan.Tests['tests/UiFormRules.Tests.ps1'] | Should -Contain 'UI form changed'
    }

    It 'permits a Markdown path and anchor swap and records both line numbers' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -7 +7 @@', "-Write-Host 'docs/old.md#old-heading'", "+Write-Host 'docs/new.md#new-heading'" }
        $plan.Forbidden.Count | Should -Be 0
        $plan.ReferenceOnly[0].Lines | Should -Contain '-7'
        $plan.ReferenceOnly[0].Lines | Should -Contain '+7'
    }

    It 'rejects other code changes on a line that also changes a Markdown path' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -1 +1 @@', "-Write-Host 'old.md'", "+Write-Warning 'new.md'" }
        $plan.Forbidden | Should -Contain 'deployments/example.ps1'
    }

    It 'rejects an added or removed Markdown reference without a pair' {
        foreach ($change in @(@('@@ -0,0 +1 @@', "+Write-Host 'new.md'"), @('@@ -1 +0,0 @@', "-Write-Host 'old.md'"))) {
            $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) $change }
            $plan.Forbidden | Should -Contain 'deployments/example.ps1'
        }
    }

    It 'does not pair lines across hunks or allow case changes outside the path' {
        $differentHunks = @('@@ -1 +0,0 @@', "-Write-Host 'old.md'", '@@ -3,0 +3 @@', "+Write-Host 'new.md'")
        $caseChange = @('@@ -1 +1 @@', "-Write-Host 'old.md'", "+write-host 'new.md'")
        foreach ($change in @($differentHunks, $caseChange)) {
            $plan = Get-DocsChangePlan -Changes @("M`t.github/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) $change }
            $plan.Forbidden | Should -Contain '.github/example.ps1'
        }
    }

    It 'allows paired Markdown reference changes in PowerShell modules and GitHub files' {
        foreach ($path in @('deployments/example.psm1', '.github/workflow.yml')) {
            $plan = Get-DocsChangePlan -Changes @("M`t$path") -BaseTests @() -Grep { param($path) } -Diff { param($path) '@@ -2,2 +2,2 @@', '-first old.md', '-second old.md', '+second new.md', '+first new.md' }
            $plan.Forbidden.Count | Should -Be 0
        }
    }

    It 'does not mistake changed lines resembling diff headers for file headers' {
        $change = @('--- a/deployments/example.ps1', '+++ b/deployments/example.ps1', '@@ -1 +1,2 @@', '--- old.md', '+++ new.md', "+Write-Host 'extra.md'")
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep { param($path) } -Diff { param($path) $change }
        $plan.Forbidden | Should -Contain 'deployments/example.ps1'
    }

    It 'rejects reference-only Bicep and owner-folder PowerShell edits' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.bicep", "M`tdeployments/add-ons/imageValidation/run.ps1", "M`tdeployments/add-ons/fslogixProfileManagement/run.ps1") -BaseTests @() -Grep { throw 'must not run' } -Diff { param($path) '@@ -1 +1 @@', '-old.md', '+new.md' }
        $plan.Forbidden.Count | Should -Be 3
    }

    It 'rejects owner-folder UI form changes before selecting form tests' {
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/add-ons/imageValidation/uiFormDefinition.json") -BaseTests @() -Grep { throw 'must not run' }
        $plan.Forbidden | Should -Contain 'deployments/add-ons/imageValidation/uiFormDefinition.json'
        $plan.Tests.Count | Should -Be 0
    }
}
