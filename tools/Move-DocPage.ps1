[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string] $From,

    [Parameter(Mandatory)]
    [string] $To
)

$ErrorActionPreference = 'Stop'
$root = (& git rev-parse --show-toplevel)
if ($LASTEXITCODE -ne 0) {
    throw 'Run this command inside a Git repository.'
}
$root = [IO.Path]::GetFullPath($root)
$source = [IO.Path]::GetFullPath((Join-Path $root $From))
$destination = [IO.Path]::GetFullPath((Join-Path $root $To))
$rootPrefix = $root.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
foreach ($path in @($source, $destination)) {
    if (-not $path.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Path is outside the repository: $path"
    }
}
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Source page does not exist: $From"
}
if (Test-Path -LiteralPath $destination) {
    throw "Destination already exists: $To"
}

$oldPath = [IO.Path]::GetRelativePath($root, $source).Replace('\', '/')
$newPath = [IO.Path]::GetRelativePath($root, $destination).Replace('\', '/')
$tracked = @(& git -C $root -c core.quotepath=false ls-files)
if ($LASTEXITCODE -ne 0 -or $oldPath -cnotin $tracked) {
    throw "Source must be a tracked file: $oldPath"
}
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$bom = [byte[]](0xEF, 0xBB, 0xBF)
$changes = [Collections.Generic.List[object]]::new()
$markdownPattern = '(?<prefix>\]\(\s*<?|(?m:^\s{0,3}\[[^\]]+\]:\s*)<?)(?<url>[^\s)>]+)(?<suffix>>?)'

foreach ($relative in $tracked) {
    $file = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Tracked file is missing: $relative"
    }
    $bytes = [IO.File]::ReadAllBytes($file)
    if ([Array]::IndexOf($bytes, [byte]0) -ge 0) {
        continue
    }
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq $bom[0] -and $bytes[1] -eq $bom[1] -and $bytes[2] -eq $bom[2]
    try {
        $text = $utf8.GetString($bytes, $(if ($hasBom) { 3 } else { 0 }), $bytes.Length - $(if ($hasBom) { 3 } else { 0 }))
    }
    catch [Text.DecoderFallbackException] {
        continue
    }
    $outputPath = if ($relative -ceq $oldPath) { $newPath } else { $relative }
    $updated = $text
    if ([IO.Path]::GetExtension($relative) -ieq '.md') {
        $oldDirectory = [IO.Path]::GetDirectoryName($file)
        $newDirectory = [IO.Path]::GetDirectoryName((Join-Path $root $outputPath))
        $updated = [regex]::Replace($updated, $markdownPattern, {
            param($match)
            $url = $match.Groups['url'].Value
            if ($url -match '^(?:[a-z][a-z0-9+.-]*:|//|/|#)' ) {
                return $match.Value
            }
            $parts = [regex]::Match($url, '^(?<path>[^?#]*)(?<tail>[?#].*)?$')
            $urlPath = [Uri]::UnescapeDataString($parts.Groups['path'].Value)
            if (-not $urlPath) {
                return $match.Value
            }
            $resolved = [IO.Path]::GetFullPath((Join-Path $oldDirectory $urlPath))
            $isMovedTarget = $resolved.Equals($source, [StringComparison]::OrdinalIgnoreCase)
            if ($isMovedTarget) {
                $resolved = $destination
            }
            if (-not $isMovedTarget -and $relative -cne $oldPath) {
                return $match.Value
            }
            $rebased = [IO.Path]::GetRelativePath($newDirectory, $resolved).Replace('\', '/')
            if ($urlPath.StartsWith('./') -and -not $rebased.StartsWith('.')) {
                $rebased = './' + $rebased
            }
            if ($url -match '%[0-9a-fA-F]{2}') {
                $rebased = ($rebased.Split('/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
            }
            return $match.Groups['prefix'].Value + $rebased + $parts.Groups['tail'].Value + $match.Groups['suffix'].Value
        })
    }
    $updated = $updated.Replace("https://github.com/Azure/FederalAVD/blob/main/$oldPath", "https://github.com/Azure/FederalAVD/blob/main/$newPath")
    $updated = $updated.Replace("https://github.com/Azure/FederalAVD/tree/main/$oldPath", "https://github.com/Azure/FederalAVD/tree/main/$newPath")
    $updated = $updated.Replace("https://raw.githubusercontent.com/Azure/FederalAVD/main/$oldPath", "https://raw.githubusercontent.com/Azure/FederalAVD/main/$newPath")
    $updated = $updated.Replace($oldPath, $newPath)
    if ($updated -cne $text) {
        $changes.Add([pscustomobject]@{ Path = $outputPath; Text = $updated; Bom = $hasBom })
    }
}

if ($PSCmdlet.ShouldProcess("$oldPath -> $newPath", 'Move page and rewrite tracked text references')) {
    $parent = [IO.Path]::GetDirectoryName($destination)
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent | Out-Null
    }
    & git -C $root mv -- $oldPath $newPath
    if ($LASTEXITCODE -ne 0) {
        throw "git mv failed for $oldPath."
    }
    Write-Output "Moved: $oldPath -> $newPath"
    foreach ($change in $changes) {
        $output = $utf8.GetBytes($change.Text)
        if ($change.Bom) {
            $output = $bom + $output
        }
        [IO.File]::WriteAllBytes((Join-Path $root $change.Path), $output)
        Write-Output "Updated: $($change.Path)"
    }
    $remaining = & git -C $root grep -n -F -- $oldPath
    if ($LASTEXITCODE -eq 0) {
        throw "References to $oldPath remain:`n$($remaining -join "`n")"
    }
    if ($LASTEXITCODE -ne 1) {
        throw 'Unable to verify remaining references.'
    }
}
else {
    foreach ($change in $changes) {
        Write-Output "Would update: $($change.Path)"
    }
}
