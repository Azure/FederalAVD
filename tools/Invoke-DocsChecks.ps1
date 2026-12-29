[CmdletBinding()]
param([string] $BaseRef = 'origin/main')

$ErrorActionPreference = 'Stop'

function Get-BicepCompiler {
    $command = Get-Command bicep -CommandType Application -ErrorAction SilentlyContinue
    if (-not $command) { throw 'Bicep comment check could not run: Bicep CLI not found.' }
    return $command
}

function Remove-BicepComments {
    param([string] $Text)
    $result = [Text.StringBuilder]::new()
    $states = [Collections.Generic.Stack[object]]::new()
    $states.Push(@{ Mode = 'code'; Depth = 0 })
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $state = $states.Peek()
        $pair = if ($i + 1 -lt $Text.Length) { $Text.Substring($i, 2) } else { '' }
        $triple = if ($i + 2 -lt $Text.Length) { $Text.Substring($i, 3) } else { '' }
        if ($state.Mode -eq 'multi') {
            if ($triple -eq "'''") {
                [void]$result.Append($triple); $i += 2; [void]$states.Pop()
            }
            else { [void]$result.Append($Text[$i]) }
        }
        elseif ($state.Mode -eq 'string') {
            if ($pair -eq '${') {
                [void]$result.Append($pair); $i++; $states.Push(@{ Mode = 'expression'; Depth = 0 })
            }
            elseif ($Text[$i] -eq '\') {
                [void]$result.Append($Text[$i])
                if ($i + 1 -lt $Text.Length) { $i++; [void]$result.Append($Text[$i]) }
            }
            elseif ($Text[$i] -eq "'") {
                [void]$result.Append($Text[$i]); [void]$states.Pop()
            }
            else { [void]$result.Append($Text[$i]) }
        }
        elseif ($pair -eq '//') {
            while ($i -lt $Text.Length -and $Text[$i] -ne "`r" -and $Text[$i] -ne "`n") { $i++ }
            $i--
        }
        elseif ($pair -eq '/*') {
            $end = $Text.IndexOf('*/', $i + 2, [StringComparison]::Ordinal)
            if ($end -lt 0) { throw 'Bicep comment check could not run: unterminated block comment.' }
            $i = $end + 1
        }
        elseif ($triple -eq "'''") {
            [void]$result.Append($triple); $i += 2; $states.Push(@{ Mode = 'multi'; Depth = 0 })
        }
        elseif ($Text[$i] -eq "'") {
            [void]$result.Append($Text[$i]); $states.Push(@{ Mode = 'string'; Depth = 0 })
        }
        elseif ($state.Mode -eq 'expression' -and $Text[$i] -eq '}') {
            [void]$result.Append($Text[$i])
            if ($state.Depth -eq 0) { [void]$states.Pop() } else { $state.Depth-- }
        }
        elseif ($state.Mode -eq 'expression' -and $Text[$i] -eq '{') {
            [void]$result.Append($Text[$i]); $state.Depth++
        }
        else { [void]$result.Append($Text[$i]) }
    }
    if ($states.Count -ne 1) { throw 'Bicep comment check could not run: incomplete string or interpolation.' }
    return $result.ToString()
}

function Test-BicepCommentChange {
    param([string] $Path, [string] $BaseDirectory, [string] $HeadDirectory, [string] $OutputDirectory,
        [scriptblock] $Compile)
    $before = Join-Path $BaseDirectory $Path
    $after = Join-Path $HeadDirectory $Path
    if (-not (Test-Path -LiteralPath $before -PathType Leaf) -or -not (Test-Path -LiteralPath $after -PathType Leaf)) {
        throw "Bicep comment check could not run: missing $Path."
    }
    $oldOutput = Join-Path $OutputDirectory 'before.json'
    $newOutput = Join-Path $OutputDirectory 'after.json'
    & $Compile $before $oldOutput
    & $Compile $after $newOutput
    $oldBytes = [IO.File]::ReadAllBytes($oldOutput)
    $newBytes = [IO.File]::ReadAllBytes($newOutput)
    if (-not [Linq.Enumerable]::SequenceEqual[byte]($oldBytes, $newBytes)) {
        $oldJson = Get-Content -LiteralPath $oldOutput -Raw | ConvertFrom-Json -AsHashtable
        $newJson = Get-Content -LiteralPath $newOutput -Raw | ConvertFrom-Json -AsHashtable
        foreach ($json in @($oldJson, $newJson)) {
            if ($json.metadata -and $json.metadata._generator) { $json.metadata.Remove('_generator') }
        }
        if (($oldJson | ConvertTo-Json -Depth 100 -Compress) -ceq ($newJson | ConvertTo-Json -Depth 100 -Compress)) {
            throw "STOP: Bicep compiled output differs only in generator metadata for $Path."
        }
        return $false
    }
    $oldSource = [IO.File]::ReadAllText($before)
    $newSource = [IO.File]::ReadAllText($after)
    return (Remove-BicepComments $oldSource) -ceq (Remove-BicepComments $newSource)
}

function Get-DocsChangePlan {
    param(
        [string[]] $Changes,
        [string[]] $BaseTests,
        [scriptblock] $Grep,
        [scriptblock] $Diff,
        [scriptblock] $BicepCheck
    )
    $forbidden = [Collections.Generic.List[string]]::new()
    $searchPaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $forms = [Collections.Generic.List[string]]::new()
    $referenceOnly = [Collections.Generic.List[object]]::new()
    foreach ($line in $Changes) {
        if (-not $line) { continue }
        $parts = $line -split "`t"
        $status = $parts[0]
        if ($parts.Count -lt 2 -or ($status -match '^[RC]' -and $parts.Count -lt 3)) {
            throw "Unexpected git diff line: $line"
        }
        $paths = @($parts[1..($parts.Count - 1)])
        foreach ($path in $paths) {
            if (($path -match '\.bicep$' -and $status -ne 'M') -or
                ($path -match '^deployments/.*\.json$' -and $path -notmatch '(^|/)uiFormDefinition\.json$') -or
                $path -match '\.parameters\.json$' -or
                ($path -match '^deployments/add-ons/(imageValidation|fslogixProfileManagement)/' -and $path -notmatch '\.md$')) {
                if ($path -notin $forbidden) { $forbidden.Add($path) }
            }
            if ($parts[-1] -match '\.bicep$' -and $parts[-1] -notin $forbidden) {
                if ($status -ne 'M' -or -not $BicepCheck -or -not (& $BicepCheck $parts[-1])) {
                    $forbidden.Add($parts[-1])
                }
            }
        }
        if ($status -match '^[RD]') { [void]$searchPaths.Add($parts[1]) }
        $current = $parts[-1]
        if ($current -notmatch '\.md$' -and
            ($current -match '\.ps1$|\.psm1$|^\.github/') -and
            $current -notmatch '(^|/)uiFormDefinition\.json$' -and
            $current -notmatch '^tools/' -and $current -notmatch '^tests/Docs\..*\.ps1$' -and
            $current -notin $forbidden) {
            $diffLines = @(& $Diff $current)
            $oldLine = 0
            $newLine = 0
            $lineNumbers = [Collections.Generic.List[string]]::new()
            $valid = $true
            $hunkStarted = $false
            $pairs = [Collections.Generic.Dictionary[string, int]]::new([StringComparer]::Ordinal)
            $pathPattern = '[\w./-]+\.md(#[\w-]+)?'
            foreach ($diffLine in $diffLines) {
                if ($diffLine -match '^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@') {
                    if (@($pairs.Values | Where-Object { $_ -ne 0 }).Count -gt 0) { $valid = $false }
                    $pairs.Clear()
                    $hunkStarted = $true
                    $oldLine = [int]$Matches[1]
                    $newLine = [int]$Matches[2]
                }
                elseif (-not $hunkStarted -and $diffLine -match '^--- |^\+\+\+ ') { continue }
                elseif ($diffLine -match '^[-+]') {
                    $isAdded = $diffLine[0] -eq '+'
                    if ($isAdded) { $number = $newLine; $newLine++ }
                    else { $number = $oldLine; $oldLine++ }
                    $lineNumbers.Add("$(if ($isAdded) { '+' } else { '-' })$number")
                    $content = $diffLine.Substring(1)
                    $slashNormalized = $content.Replace('\', '/')
                    if (-not $hunkStarted -or -not [regex]::IsMatch($slashNormalized, $pathPattern)) { $valid = $false }
                    $normalized = [regex]::Replace($slashNormalized, $pathPattern, '<markdown-path>')
                    $outsidePath = [regex]::Replace($content, '[\w.\\/-]+\.md(#[\w-]+)?', '<markdown-path>')
                    $normalized += "`0" + $outsidePath
                    if (-not $pairs.ContainsKey($normalized)) { $pairs[$normalized] = 0 }
                    $pairs[$normalized] += if ($isAdded) { 1 } else { -1 }
                }
            }
            if (@($pairs.Values | Where-Object { $_ -ne 0 }).Count -gt 0) { $valid = $false }
            if (-not $valid -or $lineNumbers.Count -eq 0) {
                $forbidden.Add($current)
            }
            else {
                $referenceOnly.Add([pscustomobject]@{ Path = $current; Lines = @($lineNumbers) })
            }
        }
        if ($current -notmatch '\.md$') { [void]$searchPaths.Add($current) }
        if ($status -notmatch '^D' -and $current -match '(^|/)uiFormDefinition\.json$') {
            $forms.Add($current)
        }
    }
    $tests = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($forbidden.Count -gt 0) {
        return [pscustomobject]@{ Forbidden = @($forbidden); Tests = $tests; Forms = @($forms); ReferenceOnly = @($referenceOnly) }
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
    return [pscustomobject]@{ Forbidden = @($forbidden); Tests = $tests; Forms = @($forms); ReferenceOnly = @($referenceOnly) }
}

$root = & git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) { throw 'Run this command inside a Git repository.' }
Push-Location $root
$script:bicepTemp = $null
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
    $diff = {
        param($path)
        $result = @(& git diff -U0 "$BaseRef...HEAD" -- $path)
        if ($LASTEXITCODE -ne 0) { throw "git diff failed for $path." }
        return $result
    }
    $bicepCheck = {
        param($path)
        if (-not $script:bicepTemp) {
            $script:bicepCommand = Get-BicepCompiler
            $script:bicepTemp = Join-Path ([IO.Path]::GetTempPath()) ("docs-bicep-" + [Guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $bicepTemp
            foreach ($snapshot in @(@('base', $BaseRef), @('head', 'HEAD'))) {
                $directory = Join-Path $bicepTemp $snapshot[0]
                $archive = Join-Path $bicepTemp ($snapshot[0] + '.tar')
                $null = New-Item -ItemType Directory -Path $directory
                & git archive --format=tar --output=$archive $snapshot[1]
                if ($LASTEXITCODE -ne 0) { throw 'Bicep comment check could not run: Git archive failed.' }
                & tar -xf $archive -C $directory
                if ($LASTEXITCODE -ne 0) { throw 'Bicep comment check could not run: snapshot extraction failed.' }
            }
        }
        $compile = {
            param($source, $output)
            $errorFile = Join-Path $bicepTemp 'bicep-errors.txt'
            try {
                $process = Start-Process -FilePath $script:bicepCommand.Source -ArgumentList @('build', "`"$source`"", '--stdout') `
                    -RedirectStandardOutput $output -RedirectStandardError $errorFile -NoNewWindow -Wait -PassThru
            }
            catch {
                throw "Bicep comment check could not run: $($_.Exception.Message)"
            }
            if ($process.ExitCode -ne 0) {
                $detail = Get-Content -LiteralPath $errorFile -Raw
                throw "Bicep comment check could not run: $source`n$detail"
            }
        }
        Test-BicepCommentChange -Path $path -BaseDirectory (Join-Path $bicepTemp 'base') `
            -HeadDirectory (Join-Path $bicepTemp 'head') -OutputDirectory $bicepTemp -Compile $compile
    }
    $plan = Get-DocsChangePlan -Changes $changes -BaseTests $baseTests -Grep $grep -Diff $diff -BicepCheck $bicepCheck
    if ($plan.Forbidden.Count -gt 0) {
        throw "NOT A DOCS-ONLY CHANGE: $($plan.Forbidden -join ', ')"
    }
    foreach ($reference in $plan.ReferenceOnly) {
        Write-Output "reference-only: $($reference.Path) lines $($reference.Lines -join ', ')"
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
    if ($bicepTemp -and (Test-Path -LiteralPath $bicepTemp)) {
        Remove-Item -LiteralPath $bicepTemp -Recurse -Force
    }
    Pop-Location
}
