BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $versionPath = Join-Path $repoRoot 'tools\bicep-version.txt'
    $scriptPath = Join-Path $repoRoot 'tools\Test-BicepBuild.ps1'
}

Describe 'Bicep version and local build check' {
    It 'pins a three-part Bicep version' {
        Test-Path -LiteralPath $versionPath | Should -BeTrue
        (Get-Content -LiteralPath $versionPath -Raw).Trim() | Should -Match '^\d+\.\d+\.\d+$'
    }

    It 'parses the build check and exposes the requested parameters' {
        Test-Path -LiteralPath $scriptPath | Should -BeTrue
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        $parameterNames = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($name in @('Path', 'Exclude', 'IgnoreGeneratorMetadata')) {
            $parameterNames | Should -Contain $name
        }
    }
}