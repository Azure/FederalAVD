BeforeDiscovery {
    $policyScripts = @(Get-ChildItem (Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples/artifacts/Configure-*Policy/*.ps1') -File |
        ForEach-Object { @{ Name = $_.Directory.Name; Path = $_.FullName } })
}

Describe 'Policy artifact help: <Name>' -ForEach $policyScripts {
    BeforeAll {
        $parseErrors = $null
        $syntax = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$parseErrors)
        $commentHelp = $syntax.GetHelpContent()
        $publicParameters = @($syntax.ParamBlock.Parameters | Where-Object {
            $_.Attributes.Extent.Text -notmatch 'DontShow\s*=\s*\$true'
        })
    }
    It 'parses and uses ASCII-only PowerShell content' {
        $parseErrors | Should -BeNullOrEmpty
        @(Get-Content -LiteralPath $Path | Where-Object { $_ -match '[^\x00-\x7E]' }).Count | Should -Be 0
    }
    It 'provides an overview, operational notes, examples and official references' {
        $commentHelp.Synopsis | Should -Not -BeNullOrEmpty
        $commentHelp.Description | Should -Not -BeNullOrEmpty
        $commentHelp.Notes | Should -Not -BeNullOrEmpty
        @($commentHelp.Examples).Count | Should -BeGreaterThan 0
        ($commentHelp.Links -join ' ') | Should -Match 'https://(learn\.microsoft\.com|support\.microsoft\.com|chromeenterprise\.google|github\.com/(Azure|microsoft)/)'
    }
    It 'documents every public parameter in comment-based metadata' {
        foreach ($parameter in $publicParameters) {
            $parameterName = $parameter.Name.VariablePath.UserPath
            $commentHelp.Parameters[$parameterName.ToUpperInvariant()] | Should -Not -BeNullOrEmpty -Because "$Name exposes $parameterName"
        }
    }
    It 'keeps notes concise and links the packaged reference documentation' {
        @($commentHelp.Notes -split '\r?\n' | Where-Object { $_.Trim() }).Count | Should -BeLessOrEqual 12
        $commentHelp.Notes | Should -Match 'README\.md'
        $commentHelp.Links | Should -Contain 'README.md'
        Join-Path (Split-Path -Parent $Path) 'README.md' | Should -Exist
    }
    It 'exposes the parameter descriptions through Get-Help without executing the artifact' {
        $rendered = Get-Help -Name $Path -Full
        foreach ($parameter in $publicParameters) {
            $parameterName = $parameter.Name.VariablePath.UserPath
            $description = @($rendered.parameters.parameter | Where-Object name -eq $parameterName).description.Text -join ' '
            $description | Should -Not -BeNullOrEmpty -Because "$Name help must explain $parameterName"
        }
    }
}