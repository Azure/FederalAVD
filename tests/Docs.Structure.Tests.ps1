BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\Test-DocsStructure.ps1'
}

Describe 'Test-DocsStructure' {
    It 'writes all report categories without enforcing existing findings' {
        $output = & $scriptPath
        $report = $output -join "`n"
        $report | Should -Match 'Missing navigation: \d+'
        $report | Should -Match 'Files directly in docs: \d+'
        $report | Should -Match 'Cover pages over 80 lines: \d+'
        $report | Should -Match 'Docs pages over 400 lines: \d+'
        $report | Should -Match 'Component pages or sections missing: \d+'
        $report | Should -Match 'Total findings: \d+'
    }
}
