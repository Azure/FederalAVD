<#
.SYNOPSIS
Checks tracked ARM templates against their Bicep sources.
.DESCRIPTION
Requires the version in tools/bicep-version.txt. Image Validation and FSLogix Profile
Management are excluded by default because another maintainer owns those templates.
Builds in memory and compares the working-tree copies of tracked JSON files.
.PARAMETER Path
Limit the check to a directory, relative to the repository root or absolute.
.PARAMETER Exclude
Directories to exclude, relative to the repository root or absolute.
.PARAMETER IgnoreGeneratorMetadata
Ignore generator version and templateHash fields, including in nested templates.
.EXAMPLE
./tools/Test-BicepBuild.ps1 -Path deployments/networking
#>
[CmdletBinding()]
param(
    [string]$Path = '.',
    [string[]]$Exclude = @('deployments/add-ons/imageValidation', 'deployments/add-ons/fslogixProfileManagement'),
    [switch]$IgnoreGeneratorMetadata = $true
)

$repoRoot = Split-Path -Parent $PSScriptRoot
$versionPath = Join-Path $PSScriptRoot 'bicep-version.txt'
$requiredVersion = (Get-Content -LiteralPath $versionPath -Raw -ErrorAction Stop).Trim()
$compiler = Get-Command bicep -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($compiler) {
    $versionArguments = @('--version')
    $buildPrefix = @('build')
} else {
    $compiler = Get-Command az -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $versionArguments = @('bicep', 'version')
    $buildPrefix = @('bicep', 'build', '--file')
}
if (-not $compiler) {
    [Console]::Error.WriteLine("Bicep $requiredVersion is required; install the Bicep CLI or Azure CLI.")
    exit 1
}

$versionOutput = (& $compiler.Source @versionArguments 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $versionOutput -notmatch "(?<![\d.])$([regex]::Escape($requiredVersion))(?![\d.])") {
    [Console]::Error.WriteLine("Bicep $requiredVersion is required; detected: $versionOutput")
    exit 1
}

function Resolve-RepositoryPath([string]$Value) {
    if ([IO.Path]::IsPathRooted($Value)) { return [IO.Path]::GetFullPath($Value) }
    return [IO.Path]::GetFullPath((Join-Path $repoRoot $Value))
}

function Test-PathWithinDirectory([string]$File, [string]$Directory) {
    $prefix = $Directory.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    return $File.StartsWith($prefix, $comparison)
}

function Test-JsonEqual($Left, $Right, [string]$Pointer) {
    if ($Left -is [System.Collections.IDictionary] -and $Right -is [System.Collections.IDictionary]) {
        $leftKeys = @($Left.Keys | Where-Object { -not ($IgnoreGeneratorMetadata -and $Pointer.EndsWith('/metadata/_generator') -and $_ -in @('version', 'templateHash')) })
        $rightKeys = @($Right.Keys | Where-Object { -not ($IgnoreGeneratorMetadata -and $Pointer.EndsWith('/metadata/_generator') -and $_ -in @('version', 'templateHash')) })
        if ($leftKeys.Count -ne $rightKeys.Count) { return $false }
        foreach ($key in $leftKeys) {
            if ($key -cnotin $rightKeys -or -not (Test-JsonEqual $Left[$key] $Right[$key] "$Pointer/$key")) { return $false }
        }
        return $true
    }
    if ($Left -is [array] -and $Right -is [array]) {
        if ($Left.Count -ne $Right.Count) { return $false }
        for ($index = 0; $index -lt $Left.Count; $index++) {
            if (-not (Test-JsonEqual $Left[$index] $Right[$index] "$Pointer/$index")) { return $false }
        }
        return $true
    }
    if ($null -eq $Left -or $null -eq $Right) { return $null -eq $Left -and $null -eq $Right }
    return $Left.GetType() -eq $Right.GetType() -and $Left -ceq $Right
}

$targetPath = Resolve-RepositoryPath $Path
if (-not (Test-Path -LiteralPath $targetPath -PathType Container)) {
    [Console]::Error.WriteLine("Path is not a directory: $targetPath")
    exit 1
}
$excludedPaths = @($Exclude | ForEach-Object { Resolve-RepositoryPath $_ })
$trackedJson = @(git -C $repoRoot ls-files -- '*.json')
if ($LASTEXITCODE -ne 0) {
    [Console]::Error.WriteLine('Could not list tracked JSON files with git.')
    exit 1
}

$failed = $false
$originalEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $OutputEncoding = [Text.UTF8Encoding]::new($false)
    $PSNativeCommandUseErrorActionPreference = $false
    foreach ($relativeJson in $trackedJson) {
        $jsonPath = Resolve-RepositoryPath $relativeJson
        $sourcePath = [IO.Path]::ChangeExtension($jsonPath, '.bicep')
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf) -or -not (Test-PathWithinDirectory $jsonPath $targetPath)) { continue }
        if (@($excludedPaths | Where-Object { Test-PathWithinDirectory $jsonPath $_ }).Count -gt 0) { continue }

        try {
            $buildArguments = $buildPrefix + @($sourcePath, '--stdout')
            $output = @(& $compiler.Source @buildArguments 2>&1)
            $buildExitCode = $LASTEXITCODE
            if ($buildExitCode -ne 0) { throw "compiler exited with code $buildExitCode" }
            $generated = (($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n") | ConvertFrom-Json -AsHashtable -Depth 1024 -ErrorAction Stop
            $committed = Get-Content -LiteralPath $jsonPath -Raw -Encoding utf8 -ErrorAction Stop | ConvertFrom-Json -AsHashtable -Depth 1024 -ErrorAction Stop
            if (Test-JsonEqual $committed $generated '') {
                Write-Output "Match $relativeJson"
            } else {
                Write-Output "Drift $relativeJson"
                $failed = $true
            }
        } catch {
            Write-Output "BuildError $relativeJson : $($_.Exception.Message)"
            $failed = $true
        }
    }
} finally {
    [Console]::OutputEncoding = $originalEncoding
}

if ($failed) { exit 1 }
exit 0