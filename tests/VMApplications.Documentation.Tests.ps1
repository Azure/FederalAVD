BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $document = Get-Content -LiteralPath (Join-Path $repoRoot 'docs\solutions\image-management\vm-applications.md') -Raw
}

Describe 'VM Application placement and lifecycle documentation' {
    It 'references both existing placement and lifecycle images' {
        foreach ($image in @('vm-apps-one-image-many-pools.png', 'vm-apps-when-hosts-get-apps.png')) {
            $document.Contains("](../../images/$image)") | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $repoRoot "docs\images\$image") -PathType Leaf | Should -BeTrue
        }
    }

    It 'explains the policy and replacement lifecycle' {
        $document | Should -Match '(?m)^## When Session Hosts Get Apps\r?$'
        $document | Should -Match 'does not detect app assignment changes'
        $document | Should -Match 'remediation alone does not force an upgrade'
    }
}
