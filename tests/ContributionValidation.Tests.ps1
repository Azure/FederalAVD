BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $validationScriptPath = Join-Path $repoRoot 'tools\Invoke-ContributionValidation.ps1'
    $workflowPath = Join-Path $repoRoot '.github\workflows\validate-contributions.yml'
    $readmePath = Join-Path $repoRoot 'README.md'
    $testsRoot = Join-Path $repoRoot 'tests'

    $pwshExecutable = (Get-Process -Id $PID).Path
    if ([string]::IsNullOrWhiteSpace($pwshExecutable)) {
        $pwshExecutable = 'pwsh'
    }

    function Get-AstHelperScriptBlock {
        param(
            [Parameter(Mandatory = $true)][string]$ScriptPath,
            [Parameter(Mandatory = $true)][string]$FunctionName
        )

        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count -gt 0) {
            throw "Parse error in ${ScriptPath}: $($parseErrors[0].Message)"
        }

        $matchesList = @(
            $ast.EndBlock.Statements |
                Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $FunctionName }
        )
        if ($matchesList.Count -ne 1) {
            throw "Expected exactly 1 top-level definition of '$FunctionName' in $ScriptPath, found $($matchesList.Count)."
        }
        return $matchesList[0].Body.GetScriptBlock()
    }

    function New-TempGitRepo {
        param(
            [string]$Name = ([guid]::NewGuid().ToString('N'))
        )

        $repoDir = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $repoDir -Force
        & git -C $repoDir init -q
        if ($LASTEXITCODE -ne 0) {
            throw "git init failed in $repoDir"
        }
        & git -C $repoDir config user.name 'Test Runner'
        & git -C $repoDir config user.email 'test-runner@contoso.invalid'
        & git -C $repoDir config core.autocrlf false
        return $repoDir
    }

    function Write-RepoBytes {
        param(
            [Parameter(Mandatory = $true)][string]$RepoDir,
            [Parameter(Mandatory = $true)][string]$RelativePath,
            [Parameter(Mandatory = $true)][AllowEmptyCollection()][byte[]]$Bytes
        )

        $target = Join-Path $RepoDir ($RelativePath.Replace('/', [IO.Path]::DirectorySeparatorChar))
        $parent = Split-Path -Parent $target
        if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $parent -Force
        }
        [System.IO.File]::WriteAllBytes($target, $Bytes)
        return $target
    }

    function Write-RepoUtf8NoBom {
        param(
            [Parameter(Mandatory = $true)][string]$RepoDir,
            [Parameter(Mandatory = $true)][string]$RelativePath,
            [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
        )

        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($Text)
        return (Write-RepoBytes -RepoDir $RepoDir -RelativePath $RelativePath -Bytes $bytes)
    }

    function Invoke-ValidationChild {
        param(
            [Parameter(Mandatory = $true)][string[]]$Arguments
        )

        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $pwshExecutable
        $psi.WorkingDirectory = $repoRoot
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $psi.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)
        $null = $psi.ArgumentList.Add('-NoProfile')
        $null = $psi.ArgumentList.Add('-File')
        $null = $psi.ArgumentList.Add($validationScriptPath)
        foreach ($arg in $Arguments) {
            $null = $psi.ArgumentList.Add($arg)
        }

        $proc = [System.Diagnostics.Process]::Start($psi)
        try {
            $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
            $stderrTask = $proc.StandardError.ReadToEndAsync()
            $proc.WaitForExit()
            $stdout = $stdoutTask.GetAwaiter().GetResult()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            return [pscustomobject]@{
                ExitCode = $proc.ExitCode
                Stdout = $stdout
                Stderr = $stderr
                Combined = ($stdout + "`n" + $stderr)
            }
        }
        finally {
            $proc.Dispose()
        }
    }

    function Get-WorkflowJobSection {
        param(
            [Parameter(Mandatory = $true)][string]$WorkflowText,
            [Parameter(Mandatory = $true)][string]$JobKey
        )

        $lines = $WorkflowText -split "`r?`n"
        $inJobs = $false
        $inTarget = $false
        $collected = [System.Collections.Generic.List[string]]::new()

        foreach ($line in $lines) {
            if (-not $inJobs) {
                if ($line -match '^jobs:\s*$') {
                    $inJobs = $true
                }
                continue
            }

            if ($line -match '^\S') {
                break
            }

            if ($line -match '^  ([A-Za-z0-9_-]+):\s*$') {
                $currentKey = $Matches[1]
                if ($inTarget) {
                    break
                }
                if ($currentKey -ceq $JobKey) {
                    $inTarget = $true
                    $collected.Add($line)
                }
                continue
            }

            if ($inTarget) {
                $collected.Add($line)
            }
        }

        return [string]::Join("`n", $collected)
    }

    $allowedCustomerPlaceholders = @(
        'customer/README.md',
        'customer/artifacts/.gitkeep',
        'customer/artifacts/README.md',
        'customer/parameters/README.md',
        'customer/parameters/hostpools/.gitkeep',
        'customer/parameters/imageBuild/.gitkeep',
        'customer/parameters/imageManagement/.gitkeep',
        'customer/parameters/networking/.gitkeep',
        'customer/parameters/sharedServices/.gitkeep'
    )
}

Describe 'Invoke-ContributionValidation script contract' {
    It 'parses cleanly with #Requires -Version 7.0, Set-StrictMode, and zero Invoke-Expression' {
        Test-Path -LiteralPath $validationScriptPath -PathType Leaf | Should -BeTrue
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($validationScriptPath, [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty

        $ast.ScriptRequirements | Should -Not -BeNullOrEmpty
        $ast.ScriptRequirements.RequiredPSVersion | Should -Be ([version]'7.0')

        $rawText = [System.IO.File]::ReadAllText($validationScriptPath, [System.Text.UTF8Encoding]::new($false))
        $rawText | Should -Match '(?m)^Set-StrictMode\s+-Version\s+Latest\b'

        $iexCalls = @(
            $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -in @('Invoke-Expression', 'iex')
            }, $true)
        )
        $iexCalls | Should -BeNullOrEmpty
    }

    It 'contains strictly ASCII bytes and no UTF-8, UTF-16, or UTF-32 BOM on validation scripts' {
        foreach ($scriptFile in @($validationScriptPath, $PSCommandPath)) {
            $bytes = [System.IO.File]::ReadAllBytes($scriptFile)
            $bytes.Length | Should -BeGreaterThan 0

            # No BOM of any kind
            if ($bytes.Length -ge 3) {
                $hasUtf8Bom = ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
                $hasUtf8Bom | Should -BeFalse -Because "$scriptFile must not have a UTF-8 BOM"
            }
            if ($bytes.Length -ge 2) {
                $hasUtf16Bom = (($bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) -or ($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE))
                $hasUtf16Bom | Should -BeFalse -Because "$scriptFile must not have a UTF-16 BOM"
            }

            for ($idx = 0; $idx -lt $bytes.Length; $idx++) {
                $b = $bytes[$idx]
                $isValidAscii = ($b -eq 0x09) -or ($b -eq 0x0A) -or ($b -eq 0x0D) -or ($b -ge 0x20 -and $b -le 0x7E)
                $isValidAscii | Should -BeTrue -Because ("$scriptFile contains disallowed byte 0x{0:X2} at offset {1}" -f $b, $idx)
            }
        }
    }

    It 'fails when all five gates are skipped' {
        {
            & $validationScriptPath `
                -SkipSyntaxAndAscii `
                -SkipBicepBuild `
                -SkipTemplateSpecs `
                -SkipMarkdownLinks `
                -SkipPester
        } | Should -Throw '*All validation gates were skipped*'
    }

    It 'fails when Gate 2 is enabled with a mismatched RepositoryRoot' {
        $tempRepo = New-TempGitRepo -Name 'mismatch-root'
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'README.md' -Text "# Temp`n"
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        {
            & $validationScriptPath `
                -RepositoryRoot $tempRepo `
                -SkipSyntaxAndAscii `
                -SkipTemplateSpecs `
                -SkipMarkdownLinks `
                -SkipPester
        } | Should -Throw '*Gate 2 requires RepositoryRoot*'
    }

    It 'rejects invalid ShardIndex/ShardCount parameter combinations' -TestCases @(
        @{ CaseName = 'ShardIndex without ShardCount'; Params = @{ ShardIndex = 1 } }
        @{ CaseName = 'ShardCount without ShardIndex'; Params = @{ ShardCount = 6 } }
        @{ CaseName = 'ShardCount less than 1'; Params = @{ ShardIndex = 1; ShardCount = 0 } }
        @{ CaseName = 'ShardIndex greater than ShardCount'; Params = @{ ShardIndex = 7; ShardCount = 6 } }
        @{ CaseName = 'ShardIndex less than 1'; Params = @{ ShardIndex = 0; ShardCount = 6 } }
    ) {
        param($CaseName, $Params)

        {
            & $validationScriptPath `
                -SkipSyntaxAndAscii `
                -SkipBicepBuild `
                -SkipTemplateSpecs `
                -SkipMarkdownLinks `
                @Params
        } | Should -Throw -Because $CaseName
    }
}

Describe 'Gate 1 - Syntax, raw-byte ASCII, BOM, and customer/ hygiene' {
    It 'passes all 9 allowed customer/ placeholders and UTF-8 BOM when DisallowUtf8Bom is false' {
        $tempRepo = New-TempGitRepo -Name 'gate1-positive'
        foreach ($placeholder in $allowedCustomerPlaceholders) {
            $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath $placeholder -Text "placeholder`n"
        }
        $utf8BomPs = [byte[]]@(0xEF, 0xBB, 0xBF) + [System.Text.Encoding]::ASCII.GetBytes("Write-Output 'ok'`n")
        $null = Write-RepoBytes -RepoDir $tempRepo -RelativePath 'scripts/WithUtf8Bom.ps1' -Bytes $utf8BomPs
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'scripts/CleanAscii.ps1' -Text "Write-Output 'ok'`n"
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'gate1-pos-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Be 0 -Because $runResult.Combined
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match 'Gate 1 - Syntax, ASCII & customer/ \| Passed'
    }

    It 'fails when UTF-8 BOM is present and -DisallowUtf8Bom is set' {
        $tempRepo = New-TempGitRepo -Name 'gate1-utf8bom-strict'
        $utf8BomPs = [byte[]]@(0xEF, 0xBB, 0xBF) + [System.Text.Encoding]::ASCII.GetBytes("Write-Output 'ok'`n")
        $null = Write-RepoBytes -RepoDir $tempRepo -RelativePath 'scripts/WithUtf8Bom.ps1' -Bytes $utf8BomPs
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'gate1-utf8bom-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-SkipPester',
            '-DisallowUtf8Bom',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match 'DisallowUtf8Bom'
    }

    It 'rejects non-ASCII bytes, UTF-16 LE BOM, C0/DEL control bytes, and syntax errors' -TestCases @(
        @{
            CaseName = 'non-ASCII UTF-8 byte'
            FileBytes = ([byte[]]@(0x23, 0x20, 0xC3, 0xA9, 0x0A))
            ExpectedPattern = '0xC3'
        }
        @{
            CaseName = 'UTF-16 LE BOM'
            FileBytes = ([byte[]]@(0xFF, 0xFE) + [System.Text.Encoding]::Unicode.GetBytes("# ok`n"))
            ExpectedPattern = 'UTF-16 LE BOM'
        }
        @{
            CaseName = 'C0 control byte 0x01'
            FileBytes = ([byte[]]@(0x23, 0x20, 0x01, 0x0A))
            ExpectedPattern = '0x01'
        }
        @{
            CaseName = 'DEL control byte 0x7F'
            FileBytes = ([byte[]]@(0x23, 0x20, 0x7F, 0x0A))
            ExpectedPattern = '0x7F'
        }
        @{
            CaseName = 'PowerShell syntax error'
            FileBytes = ([System.Text.Encoding]::ASCII.GetBytes("function Broken {`n"))
            ExpectedPattern = 'PowerShell parse error'
        }
    ) {
        param($CaseName, $FileBytes, $ExpectedPattern)

        $tempRepo = New-TempGitRepo
        $null = Write-RepoBytes -RepoDir $tempRepo -RelativePath 'scripts/Bad.ps1' -Bytes $FileBytes
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $tempRepo 'out/summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0 -Because $CaseName
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match $ExpectedPattern
    }

    It 'rejects unauthorized files under customer/' {
        $tempRepo = New-TempGitRepo -Name 'gate1-customer-bad'
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'customer/parameters/hostpools/secret.json' -Text "{}`n"
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'gate1-customer-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match 'Unauthorized file under customer/'
    }
}

Describe 'Gate 3 - Pester 5.7.1 execution and JUnit XML output' {
    It 'emits valid JUnit XML at -TestResultsPath and auto-creates missing parent directories' {
        $tempRepo = New-TempGitRepo -Name 'gate3-pass'
        $testBody = @'
Describe 'Temp suite' {
    It 'passes' {
        1 | Should -Be 1
    }
}
'@ + "`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'tests/Sample.Tests.ps1' -Text $testBody
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $junitPath = Join-Path $TestDrive 'nested/results/dir/junit.xml'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-TestResultsPath', $junitPath
        )
        $runResult.ExitCode | Should -Be 0 -Because $runResult.Combined
        Test-Path -LiteralPath $junitPath -PathType Leaf | Should -BeTrue
        $xmlDoc = [xml](Get-Content -LiteralPath $junitPath -Raw)
        $xmlDoc.'testsuites' | Should -Not -BeNullOrEmpty
        [int]$xmlDoc.'testsuites'.tests | Should -Be 1
        [int]$xmlDoc.'testsuites'.failures | Should -Be 0
    }

    It 'fails when a Pester test fails' {
        $tempRepo = New-TempGitRepo -Name 'gate3-fail'
        $testBody = @'
Describe 'Failing suite' {
    It 'fails' {
        1 | Should -Be 2
    }
}
'@ + "`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'tests/Fail.Tests.ps1' -Text $testBody
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $junitPath = Join-Path $TestDrive 'fail-junit.xml'
        $summaryFile = Join-Path $TestDrive 'gate3-fail-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-TestResultsPath', $junitPath,
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0
        $runResult.Combined | Should -Match 'Failed:\s*1'
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match 'Failed=1'
    }

    It 'fails when the tests directory contains 0 test files' {
        $tempRepo = New-TempGitRepo -Name 'gate3-empty'
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'tests/.gitkeep' -Text ''
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks'
        )
        $runResult.ExitCode | Should -Not -Be 0
        $runResult.Combined | Should -Match 'No \*\.Tests\.ps1 files discovered'
    }

    It 'runs multiple comma-separated -PesterPath files passed via pwsh -NoProfile -File' {
        $tempRepo = New-TempGitRepo -Name 'gate3-comma-pesterpath'
        $passBodyA = @'
Describe 'Suite A' {
    It 'passes A' {
        1 | Should -Be 1
    }
}
'@ + "`n"
        $passBodyB = @'
Describe 'Suite B' {
    It 'passes B' {
        2 | Should -Be 2
    }
}
'@ + "`n"
        $failBodyC = @'
Describe 'Suite C' {
    It 'fails if unexpectedly included' {
        1 | Should -Be 99
    }
}
'@ + "`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'tests/a.Tests.ps1' -Text $passBodyA
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'tests/b.Tests.ps1' -Text $passBodyB
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'tests/c.Tests.ps1' -Text $failBodyC
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $junitPath = Join-Path $TestDrive 'comma-pesterpath-junit.xml'
        $summaryFile = Join-Path $TestDrive 'comma-pesterpath-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipMarkdownLinks',
            '-PesterPath', 'tests/a.Tests.ps1,tests/b.Tests.ps1',
            '-TestResultsPath', $junitPath,
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Be 0 -Because $runResult.Combined
        Test-Path -LiteralPath $junitPath -PathType Leaf | Should -BeTrue
        $xmlDoc = [xml](Get-Content -LiteralPath $junitPath -Raw)
        [int]$xmlDoc.'testsuites'.tests | Should -Be 2
        [int]$xmlDoc.'testsuites'.failures | Should -Be 0
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match ([regex]::Escape('Explicit PesterPath \(2 path\(s\)\); Passed=2'))
    }

    It 'rejects empty or blank -PesterPath segments' -TestCases @(
        @{ CaseName = 'empty string'; RawPesterPath = '' }
        @{ CaseName = 'whitespace string'; RawPesterPath = '   ' }
        @{ CaseName = 'trailing comma segment'; RawPesterPath = 'tests/a.Tests.ps1,' }
        @{ CaseName = 'leading comma segment'; RawPesterPath = ',tests/b.Tests.ps1' }
    ) {
        param($CaseName, $RawPesterPath)

        {
            & $validationScriptPath `
                -SkipSyntaxAndAscii `
                -SkipBicepBuild `
                -SkipTemplateSpecs `
                -SkipMarkdownLinks `
                -PesterPath $RawPesterPath
        } | Should -Throw '*PesterPath cannot contain empty*' -Because $CaseName
    }
}

Describe 'Gate 3 - Path-scoped Pester selection (-PlanOnly / -TestScope Auto) and combined sharding' {
    BeforeAll {
        $script:planRepo = New-TempGitRepo -Name 'plan-repo'
        $suiteFiles = @(
            'Docs.Links.Tests.ps1'
            'Docs.Structure.Tests.ps1'
            'Docs.SessionHostReplacer.Tests.ps1'
            'VMApplications.Documentation.Tests.ps1'
            'ContributionValidation.Tests.ps1'
            'HostPool.Tests.ps1'
            'HostPool.Networking.Tests.ps1'
            'SessionHost.Tests.ps1'
            'TemplateSpecs.Tests.ps1'
            'BicepVersion.Tests.ps1'
            'UiFormRules.Tests.ps1'
            'Deployments.StorageSkuForms.Tests.ps1'
            'SessionHostReplacer.ImageSelection.Tests.ps1'
            'SharedModules.Metadata.Tests.ps1'
        )
        foreach ($sf in $suiteFiles) {
            $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath "tests/$sf" -Text "Describe '$sf' { It 'ok' { `$true | Should -BeTrue } }`n"
        }
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'docs/solutions/host-pools/reference.md' -Text "# Host Pool Ref`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'deployments/hostpools/hostpool.bicep' -Text "// base`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'deployments/hostpools/uiFormDefinition.json' -Text "{}`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'deployments/add-ons/sessionHostReplacer/main.bicep' -Text "// shr`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'deployments/shared/mod.bicep' -Text "// shared`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath '.github/workflows/ci.yml' -Text "name: ci`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'unknown-root-file.txt' -Text "x`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'tests/TestHelpers.ps1' -Text "# helper`n"
        $null = Write-RepoUtf8NoBom -RepoDir $script:planRepo -RelativePath 'tests/HostPool.Tests.ps1' -Text "# references docs\solutions\host-pools\reference.md`nDescribe 'HostPool' { It 'ok' { `$true | Should -BeTrue } }`n"
        & git -C $script:planRepo add -A
        & git -C $script:planRepo commit -m 'base' -q
        $script:planBase = (& git -C $script:planRepo rev-parse HEAD).Trim()

        function Invoke-PlanBranch {
            param([string]$Name, [scriptblock]$Mutate, [string]$Arg = '')
            & git -C $script:planRepo checkout -B $Name $script:planBase -q
            if ($Arg) { & $Mutate $script:planRepo $Arg } else { & $Mutate $script:planRepo }
            & git -C $script:planRepo add -A
            & git -C $script:planRepo commit -m $Name -q
            $headSha = (& git -C $script:planRepo rev-parse HEAD).Trim()
            $planOut = Join-Path $TestDrive "plan-$Name.json"
            $runRes = Invoke-ValidationChild -Arguments @(
                '-RepositoryRoot', $script:planRepo,
                '-PlanOnly',
                '-BaseRef', $script:planBase,
                '-HeadRef', $headSha,
                '-PlanJsonPath', $planOut
            )
            $runRes.ExitCode | Should -Be 0 -Because $runRes.Combined
            return (Get-Content -LiteralPath $planOut -Raw | ConvertFrom-Json)
        }
    }

    It 'requires -BaseRef when -PlanOnly or -TestScope Auto is supplied' {
        { & $validationScriptPath -PlanOnly } | Should -Throw '*BaseRef is required*'
        { & $validationScriptPath -TestScope Auto -SkipSyntaxAndAscii -SkipBicepBuild -SkipTemplateSpecs -SkipMarkdownLinks } | Should -Throw '*BaseRef is required*'
    }

    It 'selects Docs suites plus backslash-referenced tests for doc-only changes' {
        $plan = Invoke-PlanBranch -Name 'doc-only' -Mutate {
            param($r)
            $null = Write-RepoUtf8NoBom -RepoDir $r -RelativePath 'docs/solutions/host-pools/reference.md' -Text "# Host Pool Ref updated`n"
        }
        $plan.Mode | Should -Be 'targeted'
        @($plan.SelectedTests) | Should -Contain 'tests/Docs.Links.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/Docs.Structure.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/VMApplications.Documentation.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/HostPool.Tests.ps1'
        @($plan.SelectedTests) | Should -Not -Contain 'tests/SessionHostReplacer.ImageSelection.Tests.ps1'
        [int]$plan.ShardCount | Should -Be 1
    }

    It 'selects component and cross-cutting suites for hostpool Bicep and UI form edits' {
        $plan = Invoke-PlanBranch -Name 'hostpool-bicep' -Mutate {
            param($r)
            $null = Write-RepoUtf8NoBom -RepoDir $r -RelativePath 'deployments/hostpools/hostpool.bicep' -Text "// updated`n"
            $null = Write-RepoUtf8NoBom -RepoDir $r -RelativePath 'deployments/hostpools/uiFormDefinition.json' -Text "{`"v`":1}`n"
        }
        $plan.Mode | Should -Be 'targeted'
        @($plan.SelectedTests) | Should -Contain 'tests/HostPool.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/HostPool.Networking.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/SessionHost.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/TemplateSpecs.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/BicepVersion.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/UiFormRules.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/Deployments.StorageSkuForms.Tests.ps1'
        @($plan.SelectedTests) | Should -Not -Contain 'tests/SessionHostReplacer.ImageSelection.Tests.ps1'
    }

    It 'includes TemplateSpecs and BicepVersion suites for uiFormDefinition.json-only edits' {
        $plan = Invoke-PlanBranch -Name 'uiform-only' -Mutate {
            param($r)
            $null = Write-RepoUtf8NoBom -RepoDir $r -RelativePath 'deployments/hostpools/uiFormDefinition.json' -Text "{`"v`":2}`n"
        }
        $plan.Mode | Should -Be 'targeted'
        @($plan.SelectedTests) | Should -Contain 'tests/TemplateSpecs.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/BicepVersion.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/UiFormRules.Tests.ps1'
    }

    It 'rejects conflicting -TestScope Auto and -PesterPath parameters' {
        { & $validationScriptPath -TestScope Auto -BaseRef 'HEAD' -PesterPath @('tests/BicepVersion.Tests.ps1') -SkipSyntaxAndAscii -SkipBicepBuild -SkipTemplateSpecs -SkipMarkdownLinks } |
            Should -Throw '*TestScope Auto cannot be combined with explicit PesterPath*'
    }

    It 'selects Session Host Replacer suites for SHR edits' {
        $plan = Invoke-PlanBranch -Name 'shr-only' -Mutate {
            param($r)
            $null = Write-RepoUtf8NoBom -RepoDir $r -RelativePath 'deployments/add-ons/sessionHostReplacer/main.bicep' -Text "// shr updated`n"
        }
        $plan.Mode | Should -Be 'targeted'
        @($plan.SelectedTests) | Should -Contain 'tests/SessionHostReplacer.ImageSelection.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/Docs.SessionHostReplacer.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/TemplateSpecs.Tests.ps1'
        @($plan.SelectedTests) | Should -Contain 'tests/BicepVersion.Tests.ps1'
    }

    It 'fails closed to full 6-shard run for shared modules, CI workflows, test helpers, and unmapped paths' -TestCases @(
        @{ Name = 'shared-mod'; Path = 'deployments/shared/mod.bicep' }
        @{ Name = 'ci-workflow'; Path = '.github/workflows/ci.yml' }
        @{ Name = 'test-helper'; Path = 'tests/TestHelpers.ps1' }
        @{ Name = 'unknown-file'; Path = 'unknown-root-file.txt' }
    ) {
        param($Name, $Path)
        $plan = Invoke-PlanBranch -Name $Name -Arg $Path -Mutate {
            param($r, $p)
            $null = Write-RepoUtf8NoBom -RepoDir $r -RelativePath $p -Text "changed`n"
        }
        $plan.Mode | Should -Be 'full'
        [string]$plan.Reason | Should -Match ([regex]::Escape($Path))
        [int]$plan.ShardCount | Should -Be 6
        (@($plan.ShardMatrix) -join ',') | Should -Be '1,2,3,4,5,6'
    }

    It 'supports combining -PesterPath with -ShardIndex and -ShardCount across disjoint shards' {
        $shardedRepo = New-TempGitRepo -Name 'pester-targeted-sharded'
        foreach ($suite in @('A', 'B', 'C')) {
            $body = "Describe '$suite' { It 'passes $suite' { `$true | Should -BeTrue } }`n"
            $null = Write-RepoUtf8NoBom -RepoDir $shardedRepo -RelativePath "tests/Suite$suite.Tests.ps1" -Text $body
        }
        & git -C $shardedRepo add -A
        & git -C $shardedRepo commit -m 'init' -q

        $seenNames = [System.Collections.Generic.List[string]]::new()
        foreach ($idx in @(1, 2)) {
            $xmlOut = Join-Path $TestDrive "targeted-shard-$idx.xml"
            $res = Invoke-ValidationChild -Arguments @(
                '-RepositoryRoot', $shardedRepo,
                '-SkipSyntaxAndAscii',
                '-SkipBicepBuild',
                '-SkipTemplateSpecs',
                '-SkipMarkdownLinks',
                '-PesterPath', 'tests/SuiteA.Tests.ps1,tests/SuiteB.Tests.ps1',
                '-ShardIndex', "$idx",
                '-ShardCount', '2',
                '-TestResultsPath', $xmlOut
            )
            $res.ExitCode | Should -Be 0 -Because $res.Combined
            [xml]$xml = Get-Content -LiteralPath $xmlOut -Raw
            $xml.'testsuites' | Should -Not -BeNullOrEmpty
            foreach ($tc in @($xml.SelectNodes('//testcase'))) {
                $seenNames.Add([string]$tc.GetAttribute('name'))
            }
        }
        $seenNames.Count | Should -Be 2
        ($seenNames | Select-Object -Unique).Count | Should -Be 2
        ($seenNames -join ' ') | Should -Match 'passes A'
        ($seenNames -join ' ') | Should -Match 'passes B'
        ($seenNames -join ' ') | Should -Not -Match 'passes C'
    }
}

Describe 'Gate 5 - Offline Markdown links and anchors via tools/Test-DocsLinks.cjs' {
    It 'passes valid relative links, anchors, and reference links via Test-DocsLinks.cjs' {
        $tempRepo = New-TempGitRepo -Name 'gate5-positive'
        $rootReadme = "# Root`n`n[Guide](docs/guide.md)`n"
        $targetDoc = "# Target`n`n## A heading`n"
        $guideDoc = "[Target](target.md#a-heading)`n`n[Ref][t]`n`n[t]: target.md#target`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'README.md' -Text $rootReadme
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'docs/target.md' -Text $targetDoc
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'docs/guide.md' -Text $guideDoc
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'gate5-pos-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Be 0 -Because $runResult.Combined
        (Get-Content -LiteralPath $summaryFile -Raw) | Should -Match 'Gate 5 - Markdown Links & Anchors \| Passed'
    }

    It 'fails on missing Markdown links, anchors, and HTML image targets reported by Test-DocsLinks.cjs' {
        $tempRepo = New-TempGitRepo -Name 'gate5-broken-links'
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'docs/target.md' -Text "# Target`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'docs/broken.md' -Text "[Missing](missing.md)`n`n[Anchor](target.md#missing)`n`n<img src=`"missing.png`">`n"
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'gate5-broken-summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0
        $summaryRaw = Get-Content -LiteralPath $summaryFile -Raw
        $summaryRaw | Should -Match 'Gate 5 - Markdown Links & Anchors \| Failed'
        $summaryRaw | Should -Match 'missing\.md'
        $summaryRaw | Should -Match 'target\.md#missing'
        $summaryRaw | Should -Match 'missing\.png'
    }
}

Describe 'Summary escaping, 960 KiB cap, and finally write on failure' {
    It 'escapes untrusted characters and strips C0/ESC control bytes via Format-SafeSummaryText' {
        $formatSb = Get-AstHelperScriptBlock -ScriptPath $validationScriptPath -FunctionName 'Format-SafeSummaryText'
        $escChar = [char]0x1B
        $delChar = [char]0x7F
        $tickChar = [char]0x60
        $dirty = "a`r`n`tb${escChar}[31m|c<d>${tickChar}e[f](g)\h${delChar}"
        $cleaned = & $formatSb -Value $dirty
        $cleaned | Should -Not -Match "[\r\n\t\x1B\x7F]"
        $cleaned | Should -Be ('a   b\[31m\|c\<d\>\' + $tickChar + 'e\[f\]\(g\)\\h')
    }

    It 'truncates summaries exceeding 960 KiB (983,040 UTF-8 bytes) cleanly without splitting multi-byte runes' {
        $truncSb = Get-AstHelperScriptBlock -ScriptPath $validationScriptPath -FunctionName 'ConvertTo-TruncatedUtf8Summary'
        $oversized = ([char]::ConvertFromUtf32(0x1F600)) * 245761
        $truncated = & $truncSb -Text $oversized -MaxBytes 983040
        $utf8Len = [System.Text.UTF8Encoding]::new($false).GetByteCount($truncated)
        $utf8Len | Should -BeLessOrEqual 983040
        $truncated | Should -Match 'summary truncated at 960 KiB UTF-8 limit'
    }

    It 'writes UTF-8 no-BOM summary in finally even when a gate throws or fails, escaping untrusted failure text' {
        $tempRepo = New-TempGitRepo -Name 'summary-finally'
        $tickChar = [char]0x60
        $badMd = "[Ref]: missing|pipe<tag>${tickChar}[x]`n`n[Use][Ref]`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'docs/bad.md' -Text $badMd
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'nested-summary/out/summary.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipSyntaxAndAscii',
            '-SkipBicepBuild',
            '-SkipTemplateSpecs',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0
        Test-Path -LiteralPath $summaryFile -PathType Leaf | Should -BeTrue

        $rawBytes = [System.IO.File]::ReadAllBytes($summaryFile)
        if ($rawBytes.Length -ge 3) {
            ($rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) | Should -BeFalse
        }

        $summaryContent = [System.IO.File]::ReadAllText($summaryFile, [System.Text.UTF8Encoding]::new($false))
        $summaryContent | Should -Match 'Contribution Validation Summary \(Failed\)'
        $summaryContent | Should -Match ([regex]::Escape('\[Gate 5\]'))
        $summaryContent | Should -Match ([regex]::Escape('missing%7Cpipe%3Ctag%3E%60%5Bx%5D'))
    }

    It 'preserves [Unhandled] exceptions in the summary even when an earlier gate already recorded failures' {
        $tempRepo = New-TempGitRepo -Name 'summary-unhandled-after-gate1'
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'scripts/Bad.ps1' -Text "function Broken {`n"
        & git -C $tempRepo add -A
        & git -C $tempRepo commit -m 'init' -q

        $summaryFile = Join-Path $TestDrive 'summary-unhandled-after-gate1.md'
        $runResult = Invoke-ValidationChild -Arguments @(
            '-RepositoryRoot', $tempRepo,
            '-SkipBicepBuild',
            '-SkipMarkdownLinks',
            '-SkipPester',
            '-SummaryPath', $summaryFile
        )
        $runResult.ExitCode | Should -Not -Be 0
        $summaryContent = [System.IO.File]::ReadAllText($summaryFile, [System.Text.UTF8Encoding]::new($false))
        $summaryContent | Should -Match ([regex]::Escape('\[Gate 1\]'))
        $summaryContent | Should -Match ([regex]::Escape('\[Unhandled\] Missing required script:'))
    }
}

Describe 'Gate 4 - Offline Template Spec helper cleanup' {
    It 'removes all 9 allowlisted helper functions from Function:\ and Function:\script: when dot-sourced' {
        $tempRepo = New-TempGitRepo -Name 'gate4-cleanup'
        $publisherBytes = [System.IO.File]::ReadAllBytes((Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'))
        $null = Write-RepoBytes -RepoDir $tempRepo -RelativePath 'tools/New-TemplateSpecs.ps1' -Bytes $publisherBytes
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'deployments/sample/sample.bicep' -Text "targetScope = 'resourceGroup'`n"
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'deployments/sample/sample.json' -Text '{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[]}'
        $null = Write-RepoUtf8NoBom -RepoDir $tempRepo -RelativePath 'deployments/sample/uiFormDefinition.json' -Text '{"$schema":"https://schema.management.azure.com/schemas/0.1.2-preview/CreateUIDefinition.MultiVm.json#","handler":"Microsoft.Azure.CreateUIDef","version":"0.1.2-preview","parameters":{"basics":[],"steps":[],"outputs":{}}}'

        $escapedValidation = $validationScriptPath.Replace("'", "''")
        $escapedTempRepo = $tempRepo.Replace("'", "''")
        $childScript = @"
`$ErrorActionPreference = 'Stop'
. '$escapedValidation' -RepositoryRoot '$escapedTempRepo' -SkipSyntaxAndAscii -SkipBicepBuild -SkipMarkdownLinks -SkipPester
`$allowlist = @(
    'Remove-TemplateSpecSchemaAnnotations',
    'Remove-TemplateSpecInternalAnnotations',
    'Get-DeduplicatedTemplateResources',
    'Get-DeduplicatedTemplateHash',
    'Find-DeduplicatedTemplateCandidates',
    'ConvertTo-DeduplicatedTemplateLinks',
    'Get-DeduplicatedTemplateSpecPayload',
    'New-DeduplicatedTemplateSpecPackage',
    'Get-TemplateSpecPublicationPlan'
)
`$leaked = @()
foreach (`$fnName in `$allowlist) {
    if (Test-Path -LiteralPath "Function:\`$fnName") {
        `$leaked += "Function:\`$fnName"
    }
    if (Test-Path -LiteralPath "Function:\script:`$fnName") {
        `$leaked += "Function:\script:`$fnName"
    }
}
if (`$leaked.Count -gt 0) {
    throw "Leaked helper functions: `$(`$leaked -join ', ')"
}
Write-Output 'CLEANUP_OK'
"@
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($childScript))

        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $pwshExecutable
        $psi.WorkingDirectory = $repoRoot
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $null = $psi.ArgumentList.Add('-NoProfile')
        $null = $psi.ArgumentList.Add('-EncodedCommand')
        $null = $psi.ArgumentList.Add($encoded)

        $proc = [System.Diagnostics.Process]::Start($psi)
        try {
            $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
            $stderrTask = $proc.StandardError.ReadToEndAsync()
            $proc.WaitForExit()
            $stdout = $stdoutTask.GetAwaiter().GetResult()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            $proc.ExitCode | Should -Be 0 -Because ($stdout + "`n" + $stderr)
            $stdout | Should -Match 'CLEANUP_OK'
        }
        finally {
            $proc.Dispose()
        }
    }
}

Describe 'Real-repo deterministic shard completeness and disjointness (SHARD_COUNT = 6)' {
    BeforeAll {
        $getWeightMapSb = Get-AstHelperScriptBlock -ScriptPath $validationScriptPath -FunctionName 'Get-PesterTestWeightMap'
        $selectShardSb = Get-AstHelperScriptBlock -ScriptPath $validationScriptPath -FunctionName 'Select-PesterShardTests'
        $weightMap = & $getWeightMapSb

        $testsPrefix = $testsRoot.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $discoveredTests = [System.Collections.Generic.List[string]]::new()
        foreach ($fileInfo in (Get-ChildItem -LiteralPath $testsRoot -Filter '*.Tests.ps1' -File -Recurse)) {
            $discoveredTests.Add($fileInfo.FullName.Substring($testsPrefix.Length).Replace('\', '/'))
        }
        $discoveredTests.Sort([StringComparer]::OrdinalIgnoreCase)
    }

    It 'explicitly weights every local-deploy and Invoke-TestNamingVectors suite' {
        $namingSuites = @(
            Get-ChildItem -LiteralPath $testsRoot -Filter '*.Tests.ps1' -File -Recurse |
                Where-Object {
                    $_.FullName -ne $PSCommandPath -and
                    ([System.IO.File]::ReadAllText($_.FullName) -match 'local-deploy|Invoke-TestNamingVectors')
                } |
                ForEach-Object { $_.FullName.Substring($testsPrefix.Length).Replace('\', '/') } |
                Sort-Object
        )

        $namingSuites.Count | Should -BeGreaterOrEqual 1
        foreach ($suite in $namingSuites) {
            $weightMap.ContainsKey($suite) | Should -BeTrue -Because "Suite '$suite' uses local-deploy/Invoke-TestNamingVectors and must be explicitly weighted"
            [int]$weightMap[$suite] | Should -BeGreaterThan 1
        }
    }

    It 'partitions all real tests/**/*.Tests.ps1 into 6 non-empty, pairwise-disjoint shards covering 100% of discovered suites' {
        $shardCount = 6
        $unionSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $seenMap = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
        $totalAssigned = 0

        for ($idx = 1; $idx -le $shardCount; $idx++) {
            $selected = @(& $selectShardSb -TestFiles $discoveredTests.ToArray() -ShardIndex $idx -ShardCount $shardCount -WeightMap $weightMap)
            $selected.Count | Should -BeGreaterThan 0 -Because "Shard $idx must be non-empty"
            foreach ($item in $selected) {
                $seenMap.ContainsKey($item) | Should -BeFalse -Because "Test '$item' appeared in both shard $($seenMap[$item]) and shard $idx"
                $seenMap[$item] = $idx
                $null = $unionSet.Add($item)
                $totalAssigned++
            }
        }

        $totalAssigned | Should -Be $discoveredTests.Count
        $unionSet.Count | Should -Be $discoveredTests.Count
        foreach ($expectedTest in $discoveredTests) {
            $unionSet.Contains($expectedTest) | Should -BeTrue -Because "Discovered suite '$expectedTest' must belong to a shard"
        }
    }
}

Describe 'Workflow and README contracts' {
    BeforeAll {
        $workflowText = [System.IO.File]::ReadAllText($workflowPath, [System.Text.UTF8Encoding]::new($false))
        $readmeText = [System.IO.File]::ReadAllText($readmePath, [System.Text.UTF8Encoding]::new($false))
    }

    It 'enforces safe triggers, top-level permissions, concurrency, SHARD_COUNT, and job timeouts' {
        $workflowText | Should -Match '(?m)^name:\s*Validate Contributions\s*$'
        $workflowText | Should -Not -Match '(?m)^\s*(pull_request_target|workflow_run|issue_comment)\s*:'

        $onSectionMatch = [regex]::Match($workflowText, '(?ms)^on:\r?\n(?<body>.+?)(?=^\S)')
        $onSectionMatch.Success | Should -BeTrue
        $onSection = $onSectionMatch.Groups['body'].Value
        $onSection | Should -Match '(?m)^  pull_request:\s*$'
        $onSection | Should -Match '(?m)^  push:\s*$'
        $onSection | Should -Match '(?m)^  workflow_dispatch:\s*\{\}\s*$'
        $onSection | Should -Not -Match '(?m)^\s+paths\s*:'

        $workflowText | Should -Match '(?ms)^permissions:\r?\n  contents:\s*read\b'
        $workflowText | Should -Match '(?ms)^concurrency:\r?\n  group:\s*validate-contributions-'
        $workflowText | Should -Match "(?m)^\s+SHARD_COUNT:\s*'6'\s*$"

        foreach ($jobKey in @('changes', 'fast-checks', 'pester', 'validate-contributions')) {
            $jobSection = Get-WorkflowJobSection -WorkflowText $workflowText -JobKey $jobKey
            $jobSection | Should -Not -BeNullOrEmpty -Because "Job '$jobKey' must exist"
            $jobSection | Should -Match '(?m)^    timeout-minutes:\s*[1-9][0-9]*\s*$' -Because "Job '$jobKey' must define timeout-minutes"
        }
    }

    It 'pins every uses: action to a 40-char lowercase hex SHA and sets persist-credentials: false on every checkout' {
        $usesMatches = [regex]::Matches($workflowText, '(?m)^\s*(?:-\s*)?uses:\s*(?<ref>\S+)')
        $usesMatches.Count | Should -BeGreaterThan 0
        foreach ($m in $usesMatches) {
            $ref = $m.Groups['ref'].Value
            $ref | Should -Match '@[0-9a-f]{40}$' -Because "Action reference '$ref' must be pinned to a 40-char lowercase hex SHA"
        }

        $checkoutMatches = [regex]::Matches($workflowText, '(?m)uses:[ \t]*actions/checkout@[0-9a-f]{40}[^\r\n]*\r?\n[ \t]+with:[ \t]*\r?\n(?<withBlock>(?:[ \t]{10,}[^\r\n]*(?:\r?\n|$))*)')
        $allCheckouts = [regex]::Matches($workflowText, 'uses:\s*actions/checkout@')
        $checkoutMatches.Count | Should -Be $allCheckouts.Count
        foreach ($cm in $checkoutMatches) {
            $cm.Groups['withBlock'].Value | Should -Match '(?m)^\s+persist-credentials:\s*false\s*$'
        }
    }

    It 'uses single cache writer in fast-checks, cache/restore in pester, no literal %LOCALAPPDATA%, strict version regex, and unconditional Authenticode verification' {
        $fastChecks = Get-WorkflowJobSection -WorkflowText $workflowText -JobKey 'fast-checks'
        $pesterJob = Get-WorkflowJobSection -WorkflowText $workflowText -JobKey 'pester'

        $fastChecks | Should -Match 'uses:\s*actions/cache@[0-9a-f]{40}'
        $fastChecks | Should -Not -Match 'uses:\s*actions/cache/restore@'
        $pesterJob | Should -Match 'uses:\s*actions/cache/restore@[0-9a-f]{40}'
        $pesterJob | Should -Not -Match 'uses:\s*actions/cache@[0-9a-f]{40}'

        $workflowText | Should -Not -Match '%LOCALAPPDATA%'

        foreach ($jobText in @($fastChecks, $pesterJob)) {
            $jobText | Should -Match '\\A\[0-9\]\+\\\.\[0-9\]\+\\\.\[0-9\]\+\\z'

            $verifyMatch = [regex]::Match($jobText, '(?ms)^      - name: Verify Bicep CLI and configure PATH\r?\n(?<body>.+?)(?=^      - name: |\z)')
            $verifyMatch.Success | Should -BeTrue
            $verifyBody = $verifyMatch.Groups['body'].Value
            $verifyBody | Should -Not -Match '(?m)^\s+if:'
            $verifyBody | Should -Not -Match 'CACHE_HIT'
            $verifyBody | Should -Match 'Get-AuthenticodeSignature'
            $verifyBody | Should -Match '1\.3\.6\.1\.5\.5\.7\.3\.3'
            $verifyBody | Should -Match 'CN=Microsoft Corporation'
            $verifyBody | Should -Match 'O=Microsoft Corporation'
            $verifyBody | Should -Match 'bicep --version'
            $verifyBody | Should -Match 'az bicep version'
        }

        $fastChecks | Should -Match 'uses:\s*actions/setup-node@49933ea5288caeca8642d1e84afbd3f7d6820020'
        $fastChecks | Should -Match 'npm ci --prefix tools/markdownlint --ignore-scripts'
        $fastChecks | Should -Match "contain only 'bicep\.exe'"
        $pesterJob | Should -Match "contain only 'bicep\.exe'"
        $pesterJob | Should -Match '(?m)^    timeout-minutes:\s*25\s*$'
        $pesterJob | Should -Match '(?m)^\s+shard:\s*\$\{\{\s*fromJson\(needs\.changes\.outputs\.shard_matrix\)\s*\}\}\s*$'
        $pesterJob | Should -Match '(?m)^\s+name:\s*validation-shard-\$\{\{\s*matrix\.shard\s*\}\}\s*$'
        $pesterJob | Should -Match 'icacls \$shortTemp /inheritance:r /grant:r'
        $pesterJob | Should -Match 'SELECTED_TESTS:\s*\$\{\{\s*needs\.changes\.outputs\.selected_tests\s*\}\}'
        $pesterJob | Should -Match '\^tests/\[A-Za-z0-9\._-\]\+\\\.Tests\\\.ps1\$'
        foreach ($runMatch in [regex]::Matches($pesterJob, '(?ms)^        run:\s*\|\r?\n(?<body>(?:          [^\r\n]*\r?\n|\r?\n)*)')) {
            $runMatch.Groups['body'].Value | Should -Not -Match '\$\{\{\s*needs\.changes\.outputs\.'
        }
    }

    It 'enforces fail-closed changes planner and Validate Contributions aggregator contract' {
        $changesJob = Get-WorkflowJobSection -WorkflowText $workflowText -JobKey 'changes'
        $changesJob | Should -Match '(?m)^\s+fetch-depth:\s*0\s*$'
        $changesJob | Should -Match 'shell:\s*pwsh'
        $changesJob | Should -Match '-PlanOnly'
        $changesJob | Should -Match 'AppendAllText'
        $changesJob | Should -Not -Match 'plan_reason='
        $changesJob | Should -Match '\^tests/\[A-Za-z0-9\._-\]\+\\\.Tests\\\.ps1\$'
        $changesJob | Should -Match 'failing closed to full suite'

        $aggJob = Get-WorkflowJobSection -WorkflowText $workflowText -JobKey 'validate-contributions'
        $aggJob | Should -Match '(?m)^    name:\s*Validate Contributions\s*$'
        $aggJob | Should -Match '(?m)^    if:\s*always\(\)\s*$'
        $aggJob | Should -Match '(?m)^    permissions:\s*\{\}\s*$'
        $aggJob | Should -Match 'needs:\s*\[changes,\s*fast-checks,\s*pester\]'
        $aggJob | Should -Match 'PESTER_MODE'
        $aggJob | Should -Match 'SHARD_COUNT'
        $aggJob | Should -Match '\[\[ "\$PESTER_RESULT" != "success" \]\]'
    }

    It 'includes the Validate Contributions status badge with non-empty descriptive alt text in README.md' {
        $badgePattern = '\[!\[(?<alt>[^\]]+)\]\(https://github\.com/Azure/FederalAVD/actions/workflows/validate-contributions\.yml/badge\.svg\?branch=main\)\]\(https://github\.com/Azure/FederalAVD/actions/workflows/validate-contributions\.yml\)'
        $badgeMatch = [regex]::Match($readmeText, $badgePattern)
        $badgeMatch.Success | Should -BeTrue
        $badgeMatch.Groups['alt'].Value.Trim() | Should -Not -BeNullOrEmpty
    }
}
