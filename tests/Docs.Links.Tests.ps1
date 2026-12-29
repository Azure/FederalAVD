BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\Test-DocsLinks.cjs'
}

Describe 'Documentation links and anchors' {
    BeforeEach {
        $repo = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path "$repo\docs", "$repo\docs\folder" -Force | Out-Null
        & git -C $repo init --quiet
        if ($LASTEXITCODE -ne 0) { throw 'Unable to initialize fixture repository.' }
        [IO.File]::WriteAllText("$repo\docs\target.md", "# Target`n`n## A heading`n")
        [IO.File]::WriteAllText("$repo\docs\folder\file.txt", 'fixture')
    }

    It 'accepts existing links, anchors, directories and reference links' {
        [IO.File]::WriteAllText("$repo\docs\index.md", "[Link](target.md#a-heading)`n`n[Ref][target]`n`n[target]: target.md#target`n`n[Folder](folder/)`n")
        & git -C $repo add --all
        Push-Location $repo
        try {
            & node $scriptPath
            $LASTEXITCODE | Should -Be 0
        }
        finally {
            Pop-Location
        }
    }

    It 'fails on missing Markdown, anchor and HTML image targets' {
        [IO.File]::WriteAllText("$repo\docs\index.md", "[Missing](missing.md)`n`n[Anchor](target.md#missing)`n`n<img src=`"missing.png`">`n")
        & git -C $repo add --all
        Push-Location $repo
        try {
            $output = & node $scriptPath 2>&1
            $LASTEXITCODE | Should -Be 1
            ($output -join "`n") | Should -Match 'missing\.md'
            ($output -join "`n") | Should -Match 'target\.md#missing'
            ($output -join "`n") | Should -Match 'missing\.png'
        }
        finally {
            Pop-Location
        }
    }
}
