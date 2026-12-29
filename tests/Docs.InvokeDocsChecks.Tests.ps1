BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\Invoke-DocsChecks.ps1'
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw 'Unable to parse the docs check runner.' }
    foreach ($name in @('Get-BicepCompiler', 'Remove-BicepComments', 'Test-BicepCommentChange', 'Get-DocsChangePlan')) {
        $function = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        }, $true)
        Invoke-Expression $function.Extent.Text
    }
}

Describe 'Bicep comment comparison' {
        BeforeEach {
            $baseDir = Join-Path $TestDrive 'base'
            $headDir = Join-Path $TestDrive 'head'
            $null = New-Item -ItemType Directory -Force -Path $baseDir, $headDir
            $compile = {
                param($source, $output)
                $err = Join-Path $TestDrive 'compiler-error.txt'
                $process = Start-Process -FilePath (Get-Command bicep -CommandType Application).Source `
                    -ArgumentList @('build', "`"$source`"", '--stdout') -RedirectStandardOutput $output `
                    -RedirectStandardError $err -NoNewWindow -Wait -PassThru
                if ($process.ExitCode -ne 0) { throw "Bicep comment check could not run: $(Get-Content $err -Raw)" }
            }
        }

        It '<Name>' -Skip:(-not [bool](Get-Command bicep -CommandType Application -ErrorAction SilentlyContinue)) -TestCases @(
            @{ Name = 'allows a line comment change'; Old = "// old`nparam p string = 'value'"; New = "// new`nparam p string = 'value'"; Allowed = $true }
            @{ Name = 'allows a block comment change'; Old = "/* old */`nparam p string = 'value'"; New = "/* new */`nparam p string = 'value'"; Allowed = $true }
            @{ Name = 'rejects a description change'; Old = "@description('old')`nparam p string"; New = "@description('new')`nparam p string"; Allowed = $false }
            @{ Name = 'rejects a URL inside a string change'; Old = "param p string = 'https://old.example'"; New = "param p string = 'https://new.example'"; Allowed = $false }
            @{ Name = 'rejects a Bicep code change'; Old = "param p string = 'old'"; New = "param p string = 'new'"; Allowed = $false }
            @{ Name = 'rejects a source change even when unused code emits identical output'; Old = "var unused = 'old'"; New = "var unused = 'new'"; Allowed = $false }
        ) {
            param($Old, $New, $Allowed)
            Set-Content -LiteralPath (Join-Path $baseDir 'main.bicep') -Value $Old -NoNewline
            Set-Content -LiteralPath (Join-Path $headDir 'main.bicep') -Value $New -NoNewline
            Test-BicepCommentChange -Path 'main.bicep' -BaseDirectory $baseDir -HeadDirectory $headDir `
                -OutputDirectory $TestDrive -Compile $compile | Should -Be $Allowed
        }

        It 'fails closed when the Bicep compiler is unavailable' {
            Mock Get-Command { return $null } -ParameterFilter { $Name -eq 'bicep' }
            { Get-BicepCompiler } | Should -Throw '*Bicep comment check could not run*'
        }

        It 'stops when only generator metadata differs' {
            Set-Content -LiteralPath (Join-Path $baseDir 'main.bicep') -Value '// old'
            Set-Content -LiteralPath (Join-Path $headDir 'main.bicep') -Value '// new'
            $compile = {
                param($source, $output)
                $hash = if ($source -like '*base*') { 'old' } else { 'new' }
                Set-Content -LiteralPath $output -Value "{`"metadata`":{`"_generator`":{`"templateHash`":`"$hash`"}}}" -NoNewline
            }
            { Test-BicepCommentChange -Path 'main.bicep' -BaseDirectory $baseDir -HeadDirectory $headDir `
                -OutputDirectory $TestDrive -Compile $compile } | Should -Throw '*STOP:*generator metadata*'
        }
}

Describe 'Docs check selection' {
    It 'blocks deployment code before searching for tests' {
        $changes = @("M`tdeployments/example.bicep", "M`tdeployments/example.json")
        $plan = Get-DocsChangePlan -Changes $changes -BaseTests @() -Grep { throw 'grep must not run' }
        $plan.Forbidden.Count | Should -Be 2
        $plan.Forbidden | Should -Contain 'deployments/example.bicep'
        $plan.Forbidden | Should -Contain 'deployments/example.json'
    }

    It 'rejects renamed or deleted Bicep and parameter files' {
        $changes = @("R100`told.bicep`tnew.md", "D`tdeleted.bicep", "M`tother/example.parameters.json")
        $plan = Get-DocsChangePlan -Changes $changes -BaseTests @() -Grep { throw 'grep must not run' }
        $plan.Forbidden | Should -Contain 'old.bicep'
        $plan.Forbidden | Should -Contain 'deleted.bicep'
        $plan.Forbidden | Should -Contain 'other/example.parameters.json'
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

    It 'allows a backslash Markdown path to gain folders' {
        $change = @('@@ -1 +1 @@', "-`$path = 'docs\quick-start.md'", "+`$path = 'docs\get-started\README.md'")
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep {} -Diff { $change }
        $plan.Forbidden.Count | Should -Be 0
    }

    It 'rejects other changes alongside a backslash path rewrite' {
        $change = @('@@ -1 +1 @@', "-Write-Host 'docs\old.md'", "+Write-Warning 'docs\new\README.md'")
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep {} -Diff { $change }
        $plan.Forbidden | Should -Contain 'deployments/example.ps1'
    }

    It 'rejects separator changes outside the Markdown path' {
        $change = @('@@ -1 +1 @@', "-Write-Host 'C:\other' 'docs\old.md'", "+Write-Host 'C:/other' 'docs\new\README.md'")
        $plan = Get-DocsChangePlan -Changes @("M`tdeployments/example.ps1") -BaseTests @() -Grep {} -Diff { $change }
        $plan.Forbidden | Should -Contain 'deployments/example.ps1'
    }

    It 'accepts the real HostPool quick start path relocation' {
        $change = @('@@ -973 +973 @@', "-        `$quickStartPath = Join-Path `$repoRoot 'docs\quick-start.md'", "+        `$quickStartPath = Join-Path `$repoRoot 'docs\get-started\README.md'")
        $plan = Get-DocsChangePlan -Changes @("M`ttests/HostPool.Tests.ps1") -BaseTests @() -Grep {} -Diff { $change }
        $plan.Forbidden.Count | Should -Be 0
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
