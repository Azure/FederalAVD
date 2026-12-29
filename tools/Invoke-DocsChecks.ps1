[CmdletBinding()]
param([string] $BaseRef = 'origin/main')

$ErrorActionPreference = 'Stop'

function Get-DocsChangePlan {
    param(
        [string[]] $Changes,
        [string[]] $BaseTests,
        [scriptblock] $Grep
    )
    $forbidden = [Collections.Generic.List[string]]::new()
    $searchPaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $forms = [Collections.Generic.List[string]]::new()
    foreach ($line in $Changes) {
        if (-not $line) { continue }
        $parts = $line -split "`t"
        $status = $parts[0]
        if ($parts.Count -lt 2 -or ($status -match '^[RC]' -and $parts.Count -lt 3)) {
            throw "Unexpected git diff line: $line"
        }
        $paths = @($parts[1..($parts.Count - 1)])
        foreach ($path in $paths) {
            if ($path -match '\.bicep$' -or
                ($path -match '^deployments/.*\.json$' -and $path -notmatch '(^|/)uiFormDefinition\.json$') -or
                ($path -match '\.ps1$' -and $path -notmatch '^tools/' -and $path -notmatch '^tests/Docs\..*\.ps1$')) {
                if ($path -notin $forbidden) { $forbidden.Add($path) }
            }
        }
        if ($status -match '^[RD]') { [void]$searchPaths.Add($parts[1]) }
        $current = $parts[-1]
        if ($current -notmatch '\.md$') { [void]$searchPaths.Add($current) }
        if ($status -notmatch '^D' -and $current -match '(^|/)uiFormDefinition\.json$') {
            $forms.Add($current)
        }
    }
    $tests = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($forbidden.Count -gt 0) {
        return [pscustomobject]@{ Forbidden = @($forbidden); Tests = $tests; Forms = @($forms) }
    }
    foreach ($test in $BaseTests) {
        $tests[$test] = [Collections.Generic.List[string]]::new()
        $tests[$test].Add('always')
    }
    foreach ($path in ($searchPaths | Sort-Object)) {
        foreach ($test in @(& $Grep $path)) {
            if ($test -notmatch '^tests/.*\.Tests\.ps1$') { continue }
            if (-not $tests.ContainsKey($test)) {
                $tests[$test] = [Collections.Generic.List[string]]::new()
            }
            $tests[$test].Add("references $path")
        }
    }
    if ($forms.Count -gt 0) {
        $test = 'tests/UiFormRules.Tests.ps1'
        if (-not $tests.ContainsKey($test)) {
            $tests[$test] = [Collections.Generic.List[string]]::new()
        }
        $tests[$test].Add('UI form changed')
    }
    return [pscustomobject]@{ Forbidden = @($forbidden); Tests = $tests; Forms = @($forms) }
}

$root = & git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) { throw 'Run this command inside a Git repository.' }
Push-Location $root
try {
    $changes = @(& git diff -M --name-status "$BaseRef...HEAD")
    if ($LASTEXITCODE -ne 0) { throw "Unable to compare $BaseRef with HEAD." }
    $baseTests = @(& git ls-files 'tests/Docs.*.Tests.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Unable to list docs test files.' }
    $baseTests += 'tests/VMApplications.Documentation.Tests.ps1'
    $grep = {
        param($path)
        $matches = @(& git grep -l -F -- $path -- tests/)
        if ($LASTEXITCODE -notin @(0, 1)) { throw "git grep failed for $path." }
        return $matches
    }
    $plan = Get-DocsChangePlan -Changes $changes -BaseTests $baseTests -Grep $grep
    if ($plan.Forbidden.Count -gt 0) {
        throw "NOT A DOCS-ONLY CHANGE: $($plan.Forbidden -join ', ')"
    }
    foreach ($form in $plan.Forms) {
        Get-Content -LiteralPath $form -Raw | ConvertFrom-Json -ErrorAction Stop | Out-Null
        Write-Output "Validated JSON: $form"
    }
    & (Join-Path $root 'tools\Test-Markdown.ps1')
    & (Join-Path $root 'tools\Test-DocsStructure.ps1')
    & node (Join-Path $root 'tools\Test-DocsLinks.cjs')
    if ($LASTEXITCODE -ne 0) { throw 'Documentation link and anchor checks failed.' }
    & git diff --check
    if ($LASTEXITCODE -ne 0) { throw 'git diff --check failed.' }
    & git diff --cached --check
    if ($LASTEXITCODE -ne 0) { throw 'git diff --cached --check failed.' }
    & git diff --check "$BaseRef...HEAD"
    if ($LASTEXITCODE -ne 0) { throw 'Committed diff check failed.' }
    Import-Module Pester -RequiredVersion 5.7.1 -ErrorAction Stop
    $results = [Collections.Generic.List[object]]::new()
    foreach ($test in ($plan.Tests.Keys | Sort-Object)) {
        if (-not (Test-Path -LiteralPath $test -PathType Leaf)) { throw "Selected test is missing: $test" }
        $reason = $plan.Tests[$test] -join '; '
        Write-Output "Running $test ($reason)"
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $result = Invoke-Pester -Path $test -PassThru -Output Normal
        $timer.Stop()
        $results.Add([pscustomobject]@{
            File = $test; Reason = $reason; Passed = $result.PassedCount
            Failed = $result.FailedCount; Skipped = $result.SkippedCount
            Seconds = [Math]::Round($timer.Elapsed.TotalSeconds, 2); Result = $result.Result
        })
    }
    Write-Output 'Docs test summary:'
    foreach ($result in $results) {
        Write-Output "$($result.File) | $($result.Reason) | pass=$($result.Passed) fail=$($result.Failed) skip=$($result.Skipped) | $($result.Seconds)s"
    }
    if (@($results | Where-Object { $_.Failed -gt 0 -or $_.Result -ne 'Passed' }).Count -gt 0) {
        throw 'One or more documentation test files failed.'
    }
}
finally {
    Pop-Location
}
