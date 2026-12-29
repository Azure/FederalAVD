BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\Move-DocPage.ps1'
}

Describe 'Move-DocPage' {
    BeforeEach {
        $repo = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path "$repo\docs", "$repo\guides" -Force | Out-Null
        & git -C $repo init --quiet
        if ($LASTEXITCODE -ne 0) { throw 'Unable to initialize fixture repository.' }
        [IO.File]::WriteAllText("$repo\docs\original.md", "# Page`n`n[Neighbor](neighbor.md#part)`n")
        [IO.File]::WriteAllText("$repo\docs\neighbor.md", "# Neighbor`n")
        [IO.File]::WriteAllText("$repo\guides\index.md", "[Page](../docs/original.md#part)`n[Ref][page]`n`n[page]: ../docs/original.md#other`n")
        [IO.File]::WriteAllText("$repo\urls.json", '{"blob":"https://github.com/Azure/FederalAVD/blob/main/docs/original.md#x","tree":"https://github.com/Azure/FederalAVD/tree/main/docs/original.md","raw":"https://raw.githubusercontent.com/Azure/FederalAVD/main/docs/original.md"}')
        [IO.File]::WriteAllBytes("$repo\binary.bin", [byte[]](0, 1, 2, 255))
        & git -C $repo add --all
        if ($LASTEXITCODE -ne 0) { throw 'Unable to stage fixture files.' }
    }

    It 'moves a page and rebases links, reference definitions and absolute URLs' {
        Push-Location $repo
        try {
            $result = & $scriptPath -From 'docs/original.md' -To 'docs/component/README.md'
            Test-Path 'docs/original.md' | Should -BeFalse
            Test-Path 'docs/component/README.md' | Should -BeTrue
            Get-Content 'docs/component/README.md' -Raw | Should -Match '\.\./neighbor\.md#part'
            $index = Get-Content 'guides/index.md' -Raw
            $index | Should -Match '\.\./docs/component/README\.md#part'
            $index | Should -Match '\[page\]: \.\./docs/component/README\.md#other'
            $urls = Get-Content 'urls.json' -Raw
            $urls | Should -Match 'blob/main/docs/component/README\.md#x'
            $urls | Should -Match 'tree/main/docs/component/README\.md'
            $urls | Should -Match 'raw\.githubusercontent\.com/Azure/FederalAVD/main/docs/component/README\.md'
            [IO.File]::ReadAllBytes("$repo\binary.bin")[3] | Should -Be 255
            ($result -join "`n") | Should -Match 'Updated: guides/index\.md'
        }
        finally {
            Pop-Location
        }
    }

    It 'does not modify the repository with WhatIf' {
        Push-Location $repo
        try {
            & $scriptPath -From 'docs/original.md' -To 'docs/component/README.md' -WhatIf
            Test-Path 'docs/original.md' | Should -BeTrue
            Test-Path 'docs/component' | Should -BeFalse
            Get-Content 'guides/index.md' -Raw | Should -Match '\.\./docs/original\.md#part'
        }
        finally {
            Pop-Location
        }
    }

    It 'refuses a destination that already exists' {
        Push-Location $repo
        try {
            { & $scriptPath -From 'docs/original.md' -To 'docs/neighbor.md' } | Should -Throw
            Test-Path 'docs/original.md' | Should -BeTrue
        }
        finally {
            Pop-Location
        }
    }
}
