[CmdletBinding()]
param([switch] $Enforce)

$ErrorActionPreference = 'Stop'
$root = (& git rev-parse --show-toplevel)
if ($LASTEXITCODE -ne 0) { throw 'Run this command inside a Git repository.' }
$docs = Join-Path $root 'docs'
$findings = [ordered]@{
    'Missing navigation' = [Collections.Generic.List[string]]::new()
    'Files directly in docs' = [Collections.Generic.List[string]]::new()
    'Cover pages over 80 lines' = [Collections.Generic.List[string]]::new()
    'Docs pages over 400 lines' = [Collections.Generic.List[string]]::new()
    'Component pages or sections missing' = [Collections.Generic.List[string]]::new()
}
$pages = @(Get-ChildItem -LiteralPath $docs -Filter '*.md' -File -Recurse |
    Where-Object { $_.FullName -notmatch '[\\/]templates[\\/]' })
foreach ($page in $pages) {
    $relative = [IO.Path]::GetRelativePath($root, $page.FullName).Replace('\', '/')
    $lines = @(Get-Content -LiteralPath $page.FullName)
    if ($lines.Count -lt 2 -or -not $lines[0].Contains([char]0x203A) -or $lines[1] -notmatch '\*\*[^*]+\*\*') {
        $findings['Missing navigation'].Add($relative)
    }
    if ($lines.Count -gt 400) {
        $findings['Docs pages over 400 lines'].Add("${relative}: $($lines.Count)")
    }
}
foreach ($file in @(Get-ChildItem -LiteralPath $docs -Force -File | Where-Object { $_.Name -ine 'README.md' })) {
    $findings['Files directly in docs'].Add([IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/'))
}
$deploymentRoot = Join-Path $root 'deployments'
foreach ($page in @(Get-ChildItem -LiteralPath $deploymentRoot -Filter 'README.md' -File -Recurse)) {
    $relative = [IO.Path]::GetRelativePath($root, $page.FullName).Replace('\', '/')
    if ($relative -match '^deployments/shared/' -or $relative -match '/(?:scripts|policy|docs)/') { continue }
    $count = @(Get-Content -LiteralPath $page.FullName).Count
    if ($count -gt 80) {
        $findings['Cover pages over 80 lines'].Add("${relative}: $count")
    }
}
$required = @('plan', 'deploy', 'operate', 'monitor', 'troubleshoot', 'reference')
foreach ($group in @('solutions', 'add-ons')) {
    $groupPath = Join-Path $docs $group
    if (-not (Test-Path -LiteralPath $groupPath)) { continue }
    foreach ($component in @(Get-ChildItem -LiteralPath $groupPath -Directory)) {
        $files = @(Get-ChildItem -LiteralPath $component.FullName -Filter '*.md' -File)
        if ($files.Count -eq 0) { continue }
        $relative = [IO.Path]::GetRelativePath($root, $component.FullName).Replace('\', '/')
        $readme = Join-Path $component.FullName 'README.md'
        if (-not (Test-Path -LiteralPath $readme -PathType Leaf)) {
            $findings['Component pages or sections missing'].Add("$relative/README.md")
        }
        elseif ($files.Count -eq 1) {
            $text = Get-Content -LiteralPath $readme -Raw
            $previous = -1
            foreach ($name in @('overview') + $required) {
                if ($text -notmatch "(?im)^##\s+$name\s*$") {
                    $findings['Component pages or sections missing'].Add("$relative/README.md - $name heading")
                }
                else {
                    $position = [regex]::Match($text, "(?im)^##\s+$name\s*$").Index
                    if ($position -lt $previous) {
                        $findings['Component pages or sections missing'].Add("$relative/README.md - $name heading out of order")
                    }
                    $previous = $position
                }
            }
        }
        else {
            foreach ($name in $required) {
                if (-not (Test-Path -LiteralPath (Join-Path $component.FullName "$name.md") -PathType Leaf)) {
                    $findings['Component pages or sections missing'].Add("$relative/$name.md")
                }
            }
        }
    }
}
$total = 0
foreach ($category in $findings.Keys) {
    $items = $findings[$category]
    Write-Output "${category}: $($items.Count)"
    foreach ($item in $items) { Write-Output "  $item" }
    $total += $items.Count
}
Write-Output "Total findings: $total"
if ($Enforce -and $total -gt 0) {
    throw "Documentation structure has $total finding(s)."
}
