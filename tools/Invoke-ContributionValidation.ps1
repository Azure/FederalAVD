<#
.SYNOPSIS
Runs offline contribution validation gates for FederalAVD.

.DESCRIPTION
Executes up to five offline validation gates against the repository:
1. PowerShell syntax, raw-byte ASCII, BOM, and customer/ hygiene checks.
2. Bicep and generated ARM template synchronization via tools/Test-BicepBuild.ps1.
3. Pester 5.7.1 test execution with optional path-scoped selection and deterministic LPT sharding.
4. Offline Template Spec packaging size and headroom checks via tools/New-TemplateSpecs.ps1.
5. Offline Markdown relative link and anchor checks via tools/Test-DocsLinks.cjs (plus informational tools/Test-DocsStructure.ps1 summary).

.PARAMETER RepositoryRoot
Path to the repository root. Defaults to the parent directory of tools/.

.PARAMETER SkipSyntaxAndAscii
Skip Gate 1 (PowerShell syntax, raw-byte ASCII, BOM, and customer/ hygiene).

.PARAMETER SkipBicepBuild
Skip Gate 2 (Bicep and ARM template synchronization).

.PARAMETER SkipTemplateSpecs
Skip Gate 4 (Offline Template Spec headroom checks).

.PARAMETER SkipMarkdownLinks
Skip Gate 5 (Offline Markdown links and GFM anchors).

.PARAMETER SkipPester
Skip Gate 3 (Pester 5.7.1 test suite).

.PARAMETER DisallowUtf8Bom
Fail Gate 1 if any PowerShell file starts with a UTF-8 BOM (EF BB BF).

.PARAMETER PesterPath
Optional explicit test file or directory paths to run in Gate 3. May be combined with ShardIndex and ShardCount.

.PARAMETER TestScope
Gate 3 test selection scope: Full (default, all suites) or Auto (fail-closed path-scoped selection using BaseRef...HeadRef).

.PARAMETER BaseRef
Git base commit or ref used when TestScope is Auto or PlanOnly is set.

.PARAMETER HeadRef
Git head commit or ref used when TestScope is Auto or PlanOnly is set. Defaults to HEAD.

.PARAMETER PlanOnly
Compute the Gate 3 Pester selection plan as JSON without running validation gates.

.PARAMETER PlanJsonPath
Optional file path for PlanOnly JSON output (UTF-8 without BOM). Writes to stdout when omitted.

.PARAMETER ShardIndex
Optional 1-based shard index for Gate 3 LPT sharding. Must be paired with ShardCount.

.PARAMETER ShardCount
Optional total shard count (>= 1) for Gate 3 LPT sharding. Must be paired with ShardIndex.

.PARAMETER TestResultsPath
Path for the JUnit XML file produced by Gate 3. Defaults to an OS temp file path.

.PARAMETER SummaryPath
Optional path to write a UTF-8 (no BOM) Markdown summary, even when a gate fails.
#>
#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$SkipSyntaxAndAscii,
    [switch]$SkipBicepBuild,
    [switch]$SkipTemplateSpecs,
    [switch]$SkipMarkdownLinks,
    [switch]$SkipPester,
    [switch]$DisallowUtf8Bom,
    [string[]]$PesterPath = @(),
    [int]$ShardIndex,
    [int]$ShardCount,
    [string]$TestResultsPath = (Join-Path ([IO.Path]::GetTempPath()) ("federalavd-pester-results-{0}.xml" -f [guid]::NewGuid().ToString('N'))),
    [string]$SummaryPath = '',
    [ValidateSet('Full', 'Auto')]
    [string]$TestScope = 'Full',
    [string]$BaseRef = '',
    [string]$HeadRef = 'HEAD',
    [switch]$PlanOnly,
    [string]$PlanJsonPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-PesterTestWeightMap {
    $map = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)

    # Empirical runtime weights (seconds) from full offline Pester 5.7.1 run
    # All 29 local-deploy / Invoke-TestNamingVectors suites plus heavyweight suites are weighted > 1
    $map['SharedModules.Metadata.Tests.ps1'] = 425
    $map['TemplateSpecs.Deduplication.Tests.ps1'] = 343
    $map['Naming.Identifier.Tests.ps1'] = 175
    $map['ContributionValidation.Tests.ps1'] = 130
    $map['FSLogix.OfficeStorage.Tests.ps1'] = 122
    $map['FSLogix.V2Producers.Tests.ps1'] = 95
    $map['HostPool.Networking.Tests.ps1'] = 75
    $map['Naming.Tests.ps1'] = 66
    $map['FSLogix.ObjectSpecificSettings.Tests.ps1'] = 55
    $map['TemplateSpecs.Tests.ps1'] = 48
    $map['Naming.Bundles.Tests.ps1'] = 42
    $map['FSLogix.ProfileAliases.Tests.ps1'] = 42
    $map['SessionHostReplacer.Networking.Tests.ps1'] = 35
    $map['SessionHostReplacer.Tests.ps1'] = 29
    $map['FSLogix.ProfileManagement.Compatibility.Tests.ps1'] = 27
    $map['FSLogix.Backup.Tests.ps1'] = 24
    $map['SharedModules.FunctionAppOwnership.Tests.ps1'] = 23
    $map['SessionHostReplacer.Orchestration.Tests.ps1'] = 23
    $map['Artifacts.ConfigurePolicy.Tests.ps1'] = 21
    $map['HostPool.Tests.ps1'] = 20
    $map['KeyVault.Reuse.Tests.ps1'] = 20
    $map['SessionHostReplacer.TransientRequests.Tests.ps1'] = 19
    $map['FSLogix.NetAppVolumeLookup.Tests.ps1'] = 18
    $map['SharedServices.Networking.Tests.ps1'] = 18
    $map['FSLogix.Networking.Tests.ps1'] = 17
    $map['FSLogix.V2ResourceContracts.Tests.ps1'] = 17
    $map['FSLogix.RunCommandSequencing.Tests.ps1'] = 16
    $map['SessionHostReplacer.Predeployment.Tests.ps1'] = 16
    $map['Docs.InvokeDocsChecks.Tests.ps1'] = 15
    $map['DeploymentHelper.Tests.ps1'] = 14
    $map['HostPool.OrchestratorSize.Tests.ps1'] = 14
    $map['ImageBuild.Tests.ps1'] = 14
    $map['StorageQuotaManager.Tests.ps1'] = 14
    $map['Backup.Orchestration.Tests.ps1'] = 12
    $map['Deployments.PublicNetworkAccess.Tests.ps1'] = 12
    $map['ImageValidation.UI.Tests.ps1'] = 12
    $map['Deployments.KeyVaultAccess.Tests.ps1'] = 10
    $map['Deployments.ServiceEndpointContracts.Tests.ps1'] = 10
    $map['Deployments.Tags.Tests.ps1'] = 10
    $map['FSLogix.ContainerConfiguration.Tests.ps1'] = 10
    $map['FSLogix.ProfileManagement.Tests.ps1'] = 10
    $map['ImageBuild.PolicyTemplates.Tests.ps1'] = 10
    $map['ImageManagement.Tests.ps1'] = 10
    $map['ImageValidation.Compatibility.Tests.ps1'] = 10
    $map['SessionHost.VMApplications.Tests.ps1'] = 10
    $map['Artifacts.Refresh.Tests.ps1'] = 6
    $map['Deployments.CredentialBoundaries.Tests.ps1'] = 6
    $map['FSLogix.CanonicalContracts.Tests.ps1'] = 6
    $map['ImageValidation.Tests.ps1'] = 6
    $map['SessionHostReplacer.Timers.Tests.ps1'] = 6
    $map['SharedModules.TypeOwnership.Tests.ps1'] = 6

    return $map
}

function Select-PesterShardTests {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]]$TestFiles,
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$ShardIndex,
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$ShardCount,
        [hashtable]$WeightMap
    )

    if ($ShardIndex -gt $ShardCount) {
        throw "ShardIndex ($ShardIndex) must be <= ShardCount ($ShardCount)."
    }

    if ($null -eq $WeightMap) {
        $WeightMap = Get-PesterTestWeightMap
    }

    $uniqueSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($file in $TestFiles) {
        if ([string]::IsNullOrWhiteSpace($file)) {
            continue
        }
        $rel = $file.Replace('\', '/')
        if ($uniqueSet.Add($rel)) {
            $weight = if ($WeightMap.ContainsKey($rel)) { [int]$WeightMap[$rel] } else { 1 }
            $entries.Add([pscustomobject]@{
                RelativePath = $rel
                Weight = $weight
            })
        }
    }

    $entries.Sort([System.Comparison[object]]{
        param($left, $right)
        $weightCompare = $right.Weight.CompareTo($left.Weight)
        if ($weightCompare -ne 0) {
            return $weightCompare
        }
        return [StringComparer]::OrdinalIgnoreCase.Compare($left.RelativePath, $right.RelativePath)
    })

    $bins = for ($i = 0; $i -lt $ShardCount; $i++) {
        [pscustomobject]@{
            Index = $i + 1
            Load = 0
            Files = [System.Collections.Generic.List[string]]::new()
        }
    }

    foreach ($entry in $entries) {
        $bestBin = $bins[0]
        for ($i = 1; $i -lt $bins.Count; $i++) {
            if ($bins[$i].Load -lt $bestBin.Load) {
                $bestBin = $bins[$i]
            }
        }
        $bestBin.Files.Add($entry.RelativePath)
        $bestBin.Load += $entry.Weight
    }

    return @($bins[$ShardIndex - 1].Files)
}

function Format-SafeSummaryText {
    param(
        [AllowEmptyString()]
        [string]$Value = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $sb = [System.Text.StringBuilder]::new($Value.Length)
    foreach ($ch in $Value.ToCharArray()) {
        $code = [int][char]$ch
        if ($code -eq 0x09 -or $code -eq 0x0A -or $code -eq 0x0D) {
            $null = $sb.Append(' ')
        }
        elseif ($code -lt 0x20 -or $code -eq 0x7F) {
            continue
        }
        elseif ($ch -in @('\', '`', '|', '<', '>', '[', ']', '(', ')')) {
            $null = $sb.Append('\').Append($ch)
        }
        else {
            $null = $sb.Append($ch)
        }
    }
    return $sb.ToString()
}

function ConvertTo-TruncatedUtf8Summary {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Text,
        [int]$MaxBytes = 983040
    )

    $utf8 = [System.Text.UTF8Encoding]::new($false)
    if ($utf8.GetByteCount($Text) -le $MaxBytes) {
        return $Text
    }

    $notice = "`n`n... [summary truncated at 960 KiB UTF-8 limit]`n"
    $noticeBytes = $utf8.GetByteCount($notice)
    $budget = $MaxBytes - $noticeBytes
    if ($budget -le 0) {
        return $notice
    }

    $sb = [System.Text.StringBuilder]::new()
    $usedBytes = 0
    foreach ($rune in $Text.EnumerateRunes()) {
        $runeBytes = $rune.Utf8SequenceLength
        if (($usedBytes + $runeBytes) -gt $budget) {
            break
        }
        $null = $sb.Append($rune.ToString())
        $usedBytes += $runeBytes
    }
    $null = $sb.Append($notice)
    return $sb.ToString()
}

function Invoke-GitZeroOutput {
    param(
        [Parameter(Mandatory = $true)][string]$WorkingDirectory,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = 'git'
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $psi.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)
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
        if ($proc.ExitCode -ne 0) {
            $detail = if ([string]::IsNullOrWhiteSpace($stderr)) { "exit code $($proc.ExitCode)" } else { $stderr.Trim() }
            throw "git $($Arguments -join ' ') failed: $detail"
        }
        return $stdout
    }
    finally {
        $proc.Dispose()
    }
}

function Resolve-StandaloneBicepBinDirectory {
    $existing = Get-Command -Name 'bicep' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $existing) {
        return $null
    }

    $binaryName = if ($IsWindows) { 'bicep.exe' } else { 'bicep' }
    $probeDirs = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($env:AZURE_CONFIG_DIR)) {
        $probeDirs.Add((Join-Path $env:AZURE_CONFIG_DIR 'bin'))
    }
    $userProfileDir = [Environment]::GetFolderPath('UserProfile')
    if (-not [string]::IsNullOrWhiteSpace($userProfileDir)) {
        $probeDirs.Add((Join-Path (Join-Path $userProfileDir '.azure') 'bin'))
    }

    foreach ($dir in $probeDirs) {
        if ([string]::IsNullOrWhiteSpace($dir)) {
            continue
        }
        $candidate = Join-Path $dir $binaryName
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $item = Get-Item -LiteralPath $candidate -Force
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
                return $dir
            }
        }
    }
    return $null
}

function Resolve-PesterTestPlan {
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryRoot,
        [AllowEmptyString()][string]$BaseRef = '',
        [AllowEmptyString()][string]$HeadRef = 'HEAD',
        [int]$MaxTargetedSuites = 39
    )

    $fullResult = {
        param([string]$Reason, [int]$ChangedCount = 0)
        return [pscustomobject]@{
            Mode = 'full'
            Reason = $Reason
            ChangedFilesCount = $ChangedCount
            SelectedTests = @()
            ShardCount = 6
            ShardMatrix = @(1, 2, 3, 4, 5, 6)
        }
    }

    if ([string]::IsNullOrWhiteSpace($BaseRef) -or [string]::IsNullOrWhiteSpace($HeadRef)) {
        return (& $fullResult 'Missing BaseRef or HeadRef; failing closed to full suite.')
    }
    if ($BaseRef.StartsWith('-') -or $HeadRef.StartsWith('-') -or
        $BaseRef -match '\.\.|\s|[\x00-\x1F]' -or $HeadRef -match '\.\.|\s|[\x00-\x1F]') {
        return (& $fullResult 'Invalid ref syntax; failing closed to full suite.')
    }

    try {
        $null = Invoke-GitZeroOutput -WorkingDirectory $RepositoryRoot -Arguments @('cat-file', '-e', "${BaseRef}^{commit}")
        $null = Invoke-GitZeroOutput -WorkingDirectory $RepositoryRoot -Arguments @('cat-file', '-e', "${HeadRef}^{commit}")
        $diffRaw = Invoke-GitZeroOutput -WorkingDirectory $RepositoryRoot -Arguments @('-c', 'core.quotepath=false', 'diff', '--name-only', '-z', '--no-renames', "${BaseRef}...${HeadRef}", '--')
    }
    catch {
        return (& $fullResult "Git diff resolution failed ($($_.Exception.Message)); failing closed to full suite.")
    }

    $changedPaths = [System.Collections.Generic.List[string]]::new()
    foreach ($record in $diffRaw.Split([char]0)) {
        if (-not [string]::IsNullOrEmpty($record)) {
            $changedPaths.Add(($record.Replace('\', '/') -replace '^\./', ''))
        }
    }
    if ($changedPaths.Count -eq 0) {
        return (& $fullResult 'Empty diff; failing closed to full suite.' 0)
    }

    $testsDir = Join-Path $RepositoryRoot 'tests'
    if (-not (Test-Path -LiteralPath $testsDir -PathType Container)) {
        return (& $fullResult 'Tests directory not found; failing closed to full suite.' $changedPaths.Count)
    }
    $testsPrefix = $testsDir.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $discoveredNames = @(
        Get-ChildItem -LiteralPath $testsDir -Filter '*.Tests.ps1' -File -Recurse |
            ForEach-Object { $_.FullName.Substring($testsPrefix.Length).Replace('\', '/') } |
            Sort-Object -Unique
    )
    if ($discoveredNames.Count -eq 0) {
        return (& $fullResult 'No test files discovered; failing closed to full suite.' $changedPaths.Count)
    }

    $selectedSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $addMatching = {
        param([string[]]$Patterns)
        foreach ($pat in $Patterns) {
            foreach ($name in $discoveredNames) {
                $leaf = [IO.Path]::GetFileName($name)
                if ($name -like $pat -or $leaf -like $pat) {
                    $null = $selectedSet.Add("tests/$name")
                }
            }
        }
    }

    $addGrepRefs = {
        param([string[]]$Needles)
        $headPrefix = "${HeadRef}:"
        foreach ($rawNeedle in $Needles) {
            if ([string]::IsNullOrWhiteSpace($rawNeedle)) { continue }
            foreach ($needle in @($rawNeedle, $rawNeedle.Replace('/', '\'))) {
                try {
                    $savedNative = $PSNativeCommandUseErrorActionPreference
                    $PSNativeCommandUseErrorActionPreference = $false
                    try {
                        $grepOut = @(& git -C $RepositoryRoot grep -l -F -- $needle $HeadRef -- tests/ 2>$null)
                        $grepExit = $LASTEXITCODE
                    }
                    finally {
                        $PSNativeCommandUseErrorActionPreference = $savedNative
                    }
                    if ($grepExit -eq 0) {
                        foreach ($hit in $grepOut) {
                            $hitStr = ([string]$hit).Replace('\', '/').Trim()
                            if ($hitStr.StartsWith($headPrefix, [StringComparison]::Ordinal)) {
                                $hitStr = $hitStr.Substring($headPrefix.Length)
                            }
                            $hitStr = $hitStr -replace '^\./', ''
                            if ($hitStr -match '^tests/.+\.Tests\.ps1$') {
                                $null = $selectedSet.Add($hitStr)
                            }
                        }
                    }
                    elseif ($grepExit -ne 1) {
                        throw "git grep exited with code $grepExit for '$needle'"
                    }
                }
                catch {
                    return $false
                }
            }
        }
        return $true
    }

    $deploymentCodeChanged = $false
    $uiFormChanged = $false

    $componentRules = @(
        @{ Prefix = 'deployments/hostpools/'; Patterns = @('HostPool.Tests.ps1', 'HostPool.*.Tests.ps1', 'SessionHost.Tests.ps1', 'SessionHost.*.Tests.ps1') }
        @{ Prefix = 'deployments/hostpoolPoc/'; Patterns = @('HostPool.Tests.ps1', 'HostPool.*.Tests.ps1', 'SessionHost.Tests.ps1', 'SessionHost.*.Tests.ps1', 'Deployments.*.Tests.ps1') }
        @{ Prefix = 'deployments/automatedHostPools/'; Patterns = @('AutomatedHostPool.Tests.ps1', 'AutomatedHostPool.*.Tests.ps1', 'HostPool.OrchestratorSize.Tests.ps1') }
        @{ Prefix = 'deployments/networking/'; Patterns = @('Networking.*.Tests.ps1', 'Deployments.Networking*.Tests.ps1', 'Deployments.Connectivity.Tests.ps1', 'Deployments.PublicNetworkAccess.Tests.ps1', 'Deployments.ServiceEndpoint*.Tests.ps1') }
        @{ Prefix = 'deployments/sharedServices/'; Patterns = @('SharedServices.Tests.ps1', 'SharedServices.*.Tests.ps1', 'KeyVault.Reuse.Tests.ps1', 'Monitoring.Tests.ps1', 'Backup.Orchestration.Tests.ps1', 'Deployments.KeyVaultAccess.Tests.ps1', 'Deployments.VaultTerminology.Tests.ps1') }
        @{ Prefix = 'deployments/imageManagement/'; Patterns = @('ImageManagement.Tests.ps1', 'UpdateImageArtifacts.Tests.ps1', 'UpdateImageArtifacts.*.Tests.ps1', 'Artifacts.*.Tests.ps1') }
        @{ Prefix = 'deployments/imageBuild/'; Patterns = @('ImageBuild.Tests.ps1', 'ImageBuild.*.Tests.ps1', 'ImageManifest.Tests.ps1', 'VMApplications.Tests.ps1', 'VMApplications.*.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/sessionHostReplacer/'; Patterns = @('SessionHostReplacer.Tests.ps1', 'SessionHostReplacer.*.Tests.ps1', 'Docs.SessionHostReplacer.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/fslogixStorage/'; Patterns = @('FSLogix.*.Tests.ps1', 'Backup.Orchestration.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/fslogixProfileManagement/'; Patterns = @('FSLogix.*.Tests.ps1', 'Backup.Orchestration.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/updateStorageAccountKeyOnSessionHosts/'; Patterns = @('FSLogix.*.Tests.ps1', 'Backup.Orchestration.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/imageValidation/'; Patterns = @('ImageValidation.Tests.ps1', 'ImageValidation.*.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/storageQuotaManager/'; Patterns = @('StorageQuotaManager.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/runCommandsOnVms/'; Patterns = @('RunCommandsOnVMs.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/sessionHosts/'; Patterns = @('SessionHost.Tests.ps1', 'SessionHost.*.Tests.ps1', 'VMApplications.Tests.ps1', 'VMApplications.*.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/sessionHostPolicy/'; Patterns = @('SessionHost.ComputePolicies.Tests.ps1', 'Artifacts.ConfigurePolicy.Tests.ps1', 'Artifacts.PolicyHelp.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/avdAlerts/'; Patterns = @('Monitoring.Tests.ps1') }
        @{ Prefix = 'deployments/add-ons/updateRouteTableWithM365Routes/'; Patterns = @('Deployments.Networking*.Tests.ps1', 'Deployments.Connectivity.Tests.ps1') }
        @{ Prefix = 'customer-examples/artifacts/'; Patterns = @('Artifacts.*.Tests.ps1', 'VMApplications.Tests.ps1', 'VMApplications.*.Tests.ps1', 'ImageManifest.Tests.ps1') }
        @{ Prefix = 'customer-examples/parameters/'; Patterns = @('Deployments.*.Tests.ps1', 'Naming.Bundles.Tests.ps1') }
    )

    $exactFileRules = @{
        'deployments/Update-ImageArtifacts.ps1' = @('UpdateImageArtifacts.Tests.ps1', 'UpdateImageArtifacts.*.Tests.ps1')
        'deployments/Invoke-ImageBuilds.ps1' = @('ImageBuild.Tests.ps1', 'ImageBuild.*.Tests.ps1')
        'deployments/Set-SessionHostMaintenanceMode.ps1' = @('SessionHost.Tests.ps1', 'SessionHost.*.Tests.ps1', 'SessionHostReplacer.Tests.ps1', 'SessionHostReplacer.*.Tests.ps1')
        'tools/Invoke-ContributionValidation.ps1' = @('ContributionValidation.Tests.ps1')
    }

    $docsToolRegex = '^tools/(Test-DocsLinks\.cjs|Test-DocsStructure\.ps1|Invoke-DocsChecks\.ps1|Move-DocPage\.ps1|Test-Markdown\.ps1)$|^tools/markdownlint/'

    foreach ($rel in $changedPaths) {
        if ($rel -match '(?i)^deployments/shared/' -or
            $rel -match '(?i)^\.github/' -or
            $rel -match '(?i)^bicepconfig\.json$' -or
            $rel -match '(?i)^deployments/DeploymentHelper\.psm1$') {
            return (& $fullResult "Shared or CI infrastructure changed ($rel); running full suite." $changedPaths.Count)
        }

        $matched = $false

        if ($rel -match '(?i)^tests/') {
            if ($rel -notmatch '(?i)\.Tests\.ps1$') {
                return (& $fullResult "Shared test helper or fixture changed ($rel); running full suite." $changedPaths.Count)
            }
            $testFull = Join-Path $RepositoryRoot ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))
            if (-not (Test-Path -LiteralPath $testFull -PathType Leaf)) {
                return (& $fullResult "Test file deleted ($rel); failing closed to full suite." $changedPaths.Count)
            }
            $null = $selectedSet.Add($rel)
            $matched = $true
            continue
        }

        if ($rel -match '(?i)\.md$') {
            $matched = $true
            & $addMatching @('Docs.*.Tests.ps1', 'VMApplications.Documentation.Tests.ps1')
            if ($rel -match '(?i)^(README|CONTRIBUTING)\.md$') {
                & $addMatching @('ContributionValidation.Tests.ps1')
            }
            if (-not (& $addGrepRefs @($rel))) {
                return (& $fullResult "git grep failed while mapping doc reference ($rel); failing closed to full suite." $changedPaths.Count)
            }
            continue
        }

        if ($rel -match "(?i)$docsToolRegex") {
            & $addMatching @('Docs.*.Tests.ps1', 'ContributionValidation.Tests.ps1')
            $matched = $true
            continue
        }

        if ($rel -match '(?i)^tools/') {
            if ($exactFileRules.ContainsKey($rel)) {
                & $addMatching $exactFileRules[$rel]
                $matched = $true
                continue
            }
            return (& $fullResult "Shared tool script changed ($rel); running full suite." $changedPaths.Count)
        }

        $grepNeedles = [System.Collections.Generic.List[string]]::new()
        $grepNeedles.Add($rel)
        if ($exactFileRules.ContainsKey($rel)) {
            & $addMatching $exactFileRules[$rel]
            $matched = $true
        }
        else {
            foreach ($rule in $componentRules) {
                if ($rel.StartsWith($rule.Prefix, [StringComparison]::OrdinalIgnoreCase)) {
                    & $addMatching $rule.Patterns
                    $grepNeedles.Add($rule.Prefix.TrimEnd('/'))
                    $matched = $true
                    break
                }
            }
        }

        if (-not $matched) {
            return (& $fullResult "Unmapped path changed ($rel); failing closed to full suite." $changedPaths.Count)
        }
        if (-not (& $addGrepRefs $grepNeedles.ToArray())) {
            return (& $fullResult "git grep failed while mapping reverse dependencies ($rel); failing closed to full suite." $changedPaths.Count)
        }

        if ($rel -match '(?i)(^|/)uiFormDefinition\.json$') {
            $uiFormChanged = $true
        }
        if ($rel -match '(?i)^deployments/.*\.(bicep|json)$') {
            $deploymentCodeChanged = $true
        }
    }

    if ($deploymentCodeChanged) {
        & $addMatching @('TemplateSpecs*.Tests.ps1', 'BicepVersion.Tests.ps1')
    }
    if ($uiFormChanged) {
        & $addMatching @('UiFormRules.Tests.ps1', 'Deployments.*Forms.Tests.ps1')
    }

    $selectedSorted = [System.Collections.Generic.List[string]]::new($selectedSet.Count)
    foreach ($item in $selectedSet) {
        $fullCandidate = Join-Path $RepositoryRoot ($item.Replace('/', [IO.Path]::DirectorySeparatorChar))
        if (Test-Path -LiteralPath $fullCandidate -PathType Leaf) {
            $selectedSorted.Add($item)
        }
    }
    $selectedSorted.Sort([StringComparer]::OrdinalIgnoreCase)

    if ($selectedSorted.Count -eq 0) {
        return (& $fullResult 'Zero test suites matched changed files; failing closed to full suite.' $changedPaths.Count)
    }
    if ($selectedSorted.Count -gt $MaxTargetedSuites) {
        return (& $fullResult "$($selectedSorted.Count) suites matched (> $MaxTargetedSuites threshold); running full 6-shard suite." $changedPaths.Count)
    }

    $count = $selectedSorted.Count
    $weightMap = Get-PesterTestWeightMap
    $totalWeight = 0
    $maxWeight = 0
    foreach ($item in $selectedSorted) {
        $leafKey = [IO.Path]::GetFileName($item)
        $w = if ($weightMap.ContainsKey($leafKey)) { [int]$weightMap[$leafKey] } else { 4 }
        $totalWeight += $w
        if ($w -gt $maxWeight) { $maxWeight = $w }
    }
    $shardCount = if ($totalWeight -le 180) {
        1
    }
    else {
        $anchor = [Math]::Max($maxWeight, 180)
        [Math]::Max(1, [Math]::Min(4, [int][Math]::Ceiling($totalWeight / [double]$anchor)))
    }
    $shardCount = [Math]::Min($shardCount, $count)
    $matrix = @(1..$shardCount)

    return [pscustomobject]@{
        Mode = 'targeted'
        Reason = "Selected $count suite(s) (est ${totalWeight}s, max ${maxWeight}s) from $($changedPaths.Count) changed file(s)."
        ChangedFilesCount = $changedPaths.Count
        SelectedTests = @($selectedSorted.ToArray())
        ShardCount = $shardCount
        ShardMatrix = $matrix
    }
}

function Get-GitCandidatePaths {
    param(
        [Parameter(Mandatory = $true)][string]$RootPath,
        [Parameter(Mandatory = $true)][string]$RootPrefix,
        [Parameter(Mandatory = $true)][StringComparison]$PathComparison
    )

    $regexTimeout = [TimeSpan]::FromSeconds(2)
    $lsStageRegex = [regex]::new('^(?<mode>[0-7]{6})\s+[0-9a-fA-F]+\s+[0-9]+\t(?<path>.+)$', [System.Text.RegularExpressions.RegexOptions]::None, $regexTimeout)

    $pathComparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
    $candidateSet = [System.Collections.Generic.HashSet[string]]::new($pathComparer)

    $stagedRaw = Invoke-GitZeroOutput -WorkingDirectory $RootPath -Arguments @('-c', 'core.quotepath=false', 'ls-files', '-s', '-z')
    foreach ($record in $stagedRaw.Split([char]0)) {
        if ([string]::IsNullOrEmpty($record)) {
            continue
        }
        $m = $lsStageRegex.Match($record)
        if (-not $m.Success) {
            throw "Unexpected git ls-files -s output record: $record"
        }
        $mode = $m.Groups['mode'].Value
        $rel = $m.Groups['path'].Value.Replace('\', '/')
        if ($mode -eq '120000') {
            throw "Tracked symbolic link is not permitted: $rel"
        }
        if ($mode -eq '160000') {
            continue
        }
        $null = $candidateSet.Add($rel)
    }

    $untrackedRaw = Invoke-GitZeroOutput -WorkingDirectory $RootPath -Arguments @('-c', 'core.quotepath=false', 'ls-files', '-z', '--others', '--exclude-standard')
    foreach ($record in $untrackedRaw.Split([char]0)) {
        if ([string]::IsNullOrEmpty($record)) {
            continue
        }
        $null = $candidateSet.Add($record.Replace('\', '/'))
    }

    $deletedRaw = Invoke-GitZeroOutput -WorkingDirectory $RootPath -Arguments @('-c', 'core.quotepath=false', 'ls-files', '-z', '--deleted')
    $deletedSet = [System.Collections.Generic.HashSet[string]]::new($pathComparer)
    foreach ($record in $deletedRaw.Split([char]0)) {
        if ([string]::IsNullOrEmpty($record)) {
            continue
        }
        $null = $deletedSet.Add($record.Replace('\', '/'))
    }

    $result = [System.Collections.Generic.List[string]]::new()
    foreach ($rel in $candidateSet) {
        if (-not $deletedSet.Contains($rel)) {
            $result.Add($rel)
        }
    }
    $result.Sort([StringComparer]::OrdinalIgnoreCase)

    $validated = [System.Collections.Generic.List[object]]::new($result.Count)
    foreach ($rel in $result) {
        $fullPath = [IO.Path]::GetFullPath((Join-Path $RootPath $rel))
        if (-not $fullPath.StartsWith($RootPrefix, $PathComparison)) {
            throw "Candidate path escaped repository root: $rel"
        }
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            throw "Candidate path is not a regular file: $rel"
        }
        $item = Get-Item -LiteralPath $fullPath -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Reparse point (symlink/junction) is not permitted: $rel"
        }
        $validated.Add([pscustomobject]@{
            RelativePath = $rel
            FullPath = $fullPath
        })
    }
    return ,$validated
}

# Validate gate & sharding parameters before running
if (-not $PlanOnly) {
    $allSkipped = $SkipSyntaxAndAscii -and $SkipBicepBuild -and $SkipTemplateSpecs -and $SkipMarkdownLinks -and $SkipPester
    if ($allSkipped) {
        throw 'All validation gates were skipped; at least one gate must run.'
    }
}

$hasPesterPath = $PSBoundParameters.ContainsKey('PesterPath')
$normalizedPesterPaths = [System.Collections.Generic.List[string]]::new()
if ($hasPesterPath) {
    foreach ($rawEntry in $PesterPath) {
        if ($null -eq $rawEntry) {
            throw 'PesterPath cannot contain empty entries.'
        }
        foreach ($segment in $rawEntry.Split([char]',', [StringSplitOptions]::None)) {
            $trimmed = $segment.Trim()
            if ([string]::IsNullOrWhiteSpace($trimmed)) {
                throw 'PesterPath cannot contain empty or blank entries.'
            }
            $normalizedPesterPaths.Add($trimmed)
        }
    }
    if ($normalizedPesterPaths.Count -eq 0) {
        throw 'PesterPath cannot be empty when supplied.'
    }
}

$hasShardIndex = $PSBoundParameters.ContainsKey('ShardIndex')
$hasShardCount = $PSBoundParameters.ContainsKey('ShardCount')
if ($hasShardIndex -xor $hasShardCount) {
    throw 'ShardIndex and ShardCount must be supplied together.'
}
if ($hasShardIndex) {
    if ($ShardCount -lt 1) {
        throw 'ShardCount must be >= 1.'
    }
    if ($ShardIndex -lt 1 -or $ShardIndex -gt $ShardCount) {
        throw 'ShardIndex must be between 1 and ShardCount.'
    }
}
if (($PlanOnly -or $TestScope -eq 'Auto') -and [string]::IsNullOrWhiteSpace($BaseRef)) {
    throw 'BaseRef is required when -PlanOnly or -TestScope Auto is specified.'
}
if ($TestScope -eq 'Auto' -and ($hasPesterPath -or $normalizedPesterPaths.Count -gt 0)) {
    throw 'TestScope Auto cannot be combined with explicit PesterPath.'
}

$resolvedRoot = [IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
if (-not (Test-Path -LiteralPath $resolvedRoot -PathType Container)) {
    throw "RepositoryRoot directory does not exist: $resolvedRoot"
}

$pathComparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
$rootPrefix = $resolvedRoot + [IO.Path]::DirectorySeparatorChar

$PSNativeCommandUseErrorActionPreference = $false
$gitTopRaw = & git -C $resolvedRoot rev-parse --show-toplevel 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "RepositoryRoot is not inside a git work tree: $resolvedRoot"
}
$gitTopNormalized = [IO.Path]::GetFullPath((($gitTopRaw | Out-String).Trim())).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
if (-not [string]::Equals($gitTopNormalized, $resolvedRoot, $pathComparison)) {
    throw "RepositoryRoot '$resolvedRoot' does not match git top-level '$gitTopNormalized'."
}

$scriptParentRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)

if ($PlanOnly) {
    $plan = Resolve-PesterTestPlan -RepositoryRoot $resolvedRoot -BaseRef $BaseRef -HeadRef $HeadRef
    $planJson = $plan | ConvertTo-Json -Depth 5
    if (-not [string]::IsNullOrWhiteSpace($PlanJsonPath)) {
        $resolvedPlanPath = [IO.Path]::GetFullPath($PlanJsonPath)
        $planParent = Split-Path -Parent $resolvedPlanPath
        if (-not [string]::IsNullOrWhiteSpace($planParent) -and -not (Test-Path -LiteralPath $planParent -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $planParent -Force
        }
        [System.IO.File]::WriteAllText($resolvedPlanPath, $planJson + "`n", [System.Text.UTF8Encoding]::new($false))
    }
    else {
        Write-Output $planJson
    }
    $global:LASTEXITCODE = 0
    return
}

$gateResults = [ordered]@{
    Gate1 = [pscustomobject]@{ Name = 'Gate 1 - Syntax, ASCII & customer/'; Status = if ($SkipSyntaxAndAscii) { 'Skipped' } else { 'Pending' }; Detail = '' }
    Gate2 = [pscustomobject]@{ Name = 'Gate 2 - Bicep & ARM Sync'; Status = if ($SkipBicepBuild) { 'Skipped' } else { 'Pending' }; Detail = '' }
    Gate3 = [pscustomobject]@{ Name = 'Gate 3 - Pester 5.7.1'; Status = if ($SkipPester) { 'Skipped' } else { 'Pending' }; Detail = '' }
    Gate4 = [pscustomobject]@{ Name = 'Gate 4 - Template Spec Headroom'; Status = if ($SkipTemplateSpecs) { 'Skipped' } else { 'Pending' }; Detail = '' }
    Gate5 = [pscustomobject]@{ Name = 'Gate 5 - Markdown Links & Anchors'; Status = if ($SkipMarkdownLinks) { 'Skipped' } else { 'Pending' }; Detail = '' }
}

$failures = [System.Collections.Generic.List[string]]::new()
$bicepDefaultExclusions = @('deployments/add-ons/imageValidation', 'deployments/add-ons/fslogixProfileManagement')
$bicepMatchCount = 0
$pesterShardSummary = ''
$pesterSlowestContainers = [System.Collections.Generic.List[object]]::new()
$templateSpecRows = [System.Collections.Generic.List[object]]::new()
$docsStructureLines = [System.Collections.Generic.List[string]]::new()
$overallSuccess = $false
$thrownByFailureSummary = $false

try {
    $candidates = $null
    if (-not $SkipSyntaxAndAscii) {
        $candidates = Get-GitCandidatePaths -RootPath $resolvedRoot -RootPrefix $rootPrefix -PathComparison $pathComparison
    }

    # Gate 1: PowerShell syntax, raw-byte ASCII & customer/ hygiene
    if (-not $SkipSyntaxAndAscii) {
        Write-Host '==> Gate 1: Checking PowerShell syntax, raw-byte ASCII, BOMs, and customer/ hygiene...'
        $customerAllowlist = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($allowedCustomerPath in @(
            'customer/README.md',
            'customer/artifacts/.gitkeep',
            'customer/artifacts/README.md',
            'customer/parameters/README.md',
            'customer/parameters/hostpools/.gitkeep',
            'customer/parameters/imageBuild/.gitkeep',
            'customer/parameters/imageManagement/.gitkeep',
            'customer/parameters/networking/.gitkeep',
            'customer/parameters/sharedServices/.gitkeep'
        )) {
            $null = $customerAllowlist.Add($allowedCustomerPath)
        }

        $gate1Failures = [System.Collections.Generic.List[string]]::new()
        $psFileCount = 0
        $utf8BomCount = 0

        foreach ($cand in $candidates) {
            $rel = $cand.RelativePath
            if ($rel -match '(?i)^customer/' -and -not $customerAllowlist.Contains($rel)) {
                $gate1Failures.Add("Unauthorized file under customer/: $rel")
            }
            if ($rel -notmatch '(?i)\.(ps1|psm1|psd1)$') {
                continue
            }

            $psFileCount++
            $bytes = [System.IO.File]::ReadAllBytes($cand.FullPath)
            $startOffset = 0

            # Check 4-byte UTF-32 BOMs before 2-byte UTF-16 BOMs
            if ($bytes.Length -ge 4 -and $bytes[0] -eq 0x00 -and $bytes[1] -eq 0x00 -and $bytes[2] -eq 0xFE -and $bytes[3] -eq 0xFF) {
                $gate1Failures.Add("${rel}: UTF-32 BE BOM is not permitted")
                continue
            }
            if ($bytes.Length -ge 4 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE -and $bytes[2] -eq 0x00 -and $bytes[3] -eq 0x00) {
                $gate1Failures.Add("${rel}: UTF-32 LE BOM is not permitted")
                continue
            }
            if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
                $gate1Failures.Add("${rel}: UTF-16 BE BOM is not permitted")
                continue
            }
            if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
                $gate1Failures.Add("${rel}: UTF-16 LE BOM is not permitted")
                continue
            }
            if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
                if ($DisallowUtf8Bom) {
                    $gate1Failures.Add("${rel}: UTF-8 BOM is disallowed by -DisallowUtf8Bom")
                    continue
                }
                $utf8BomCount++
                $startOffset = 3
            }

            for ($idx = $startOffset; $idx -lt $bytes.Length; $idx++) {
                $b = $bytes[$idx]
                $isAllowed = ($b -eq 0x09) -or ($b -eq 0x0A) -or ($b -eq 0x0D) -or ($b -ge 0x20 -and $b -le 0x7E)
                if (-not $isAllowed) {
                    $gate1Failures.Add(("{0}: non-ASCII or disallowed control byte 0x{1:X2} at offset {2}" -f $rel, $b, $idx))
                    break
                }
            }

            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($cand.FullPath, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors.Count -gt 0) {
                foreach ($err in $parseErrors) {
                    $gate1Failures.Add(("{0}:{1}:{2}: PowerShell parse error: {3}" -f $rel, $err.Extent.StartLineNumber, $err.Extent.StartColumnNumber, $err.Message))
                }
            }
        }

        if ($gate1Failures.Count -gt 0) {
            $gateResults.Gate1.Status = 'Failed'
            $gateResults.Gate1.Detail = "$($gate1Failures.Count) issue(s) across $psFileCount PowerShell files"
            foreach ($msg in $gate1Failures) {
                $failures.Add("[Gate 1] $msg")
            }
        }
        else {
            $gateResults.Gate1.Status = 'Passed'
            $gateResults.Gate1.Detail = "$psFileCount PowerShell files checked ($utf8BomCount with UTF-8 BOM); customer/ clean"
        }
    }

    # Gate 2: Bicep & ARM sync
    if (-not $SkipBicepBuild) {
        Write-Host '==> Gate 2: Checking Bicep & ARM template synchronization...'
        $scriptParentRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
        if (-not [string]::Equals($resolvedRoot, $scriptParentRoot, $pathComparison)) {
            throw "Gate 2 requires RepositoryRoot ('$resolvedRoot') to match the script repository root ('$scriptParentRoot') because tools/Test-BicepBuild.ps1 resolves paths from its own PSScriptRoot."
        }
        $testBicepBuildPath = Join-Path $PSScriptRoot 'Test-BicepBuild.ps1'
        if (-not (Test-Path -LiteralPath $testBicepBuildPath -PathType Leaf)) {
            throw "Missing required script: $testBicepBuildPath"
        }

        $pwshExe = (Get-Process -Id $PID).Path
        if ([string]::IsNullOrWhiteSpace($pwshExe)) {
            $pwshExe = 'pwsh'
        }

        $bicepBinDir = Resolve-StandaloneBicepBinDirectory
        $savedPath = $env:PATH
        try {
            if ($null -ne $bicepBinDir) {
                $env:PATH = "$bicepBinDir$([IO.Path]::PathSeparator)$savedPath"
            }
            $global:LASTEXITCODE = 0
            $PSNativeCommandUseErrorActionPreference = $false
            $bicepOutput = @(& $pwshExe -NoProfile -File $testBicepBuildPath 2>&1)
            $bicepExit = $LASTEXITCODE
            foreach ($line in $bicepOutput) {
                Write-Host ([string]$line)
                if ([string]$line -match '^Match\s+') {
                    $bicepMatchCount++
                }
            }
            if ($bicepExit -ne 0) {
                $gateResults.Gate2.Status = 'Failed'
                $gateResults.Gate2.Detail = "Test-BicepBuild.ps1 exited with code $bicepExit"
                $failures.Add("[Gate 2] tools/Test-BicepBuild.ps1 failed with exit code $bicepExit")
                foreach ($line in $bicepOutput) {
                    $lineStr = [string]$line
                    if ($lineStr -match '^(Drift|BuildError)\b' -or $line -is [System.Management.Automation.ErrorRecord]) {
                        $failures.Add("[Gate 2] $lineStr")
                    }
                }
            }
            else {
                $gateResults.Gate2.Status = 'Passed'
                $gateResults.Gate2.Detail = "$bicepMatchCount template(s) matched; default exclusions: $($bicepDefaultExclusions -join ', ')"
            }
        }
        finally {
            $env:PATH = $savedPath
        }
    }

    # Gate 3: Pester 5.7.1 with optional path-scoped selection and deterministic LPT sharding
    if (-not $SkipPester) {
        Write-Host '==> Gate 3: Running Pester 5.7.1 test suite...'
        $selectedTestFullPaths = [System.Collections.Generic.List[string]]::new()
        $testsDir = Join-Path $resolvedRoot 'tests'
        $testsPrefix = $testsDir.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $autoPlanNote = ''

        $candidateRelPaths = $null
        if ($normalizedPesterPaths.Count -gt 0) {
            $expandedFullPaths = [System.Collections.Generic.List[string]]::new()
            $seenComparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
            $seenFull = [System.Collections.Generic.HashSet[string]]::new($seenComparer)
            foreach ($rawPesterPath in $normalizedPesterPaths) {
                if ([string]::IsNullOrWhiteSpace($rawPesterPath)) {
                    throw 'PesterPath cannot contain empty entries.'
                }
                $candidatePester = if ([IO.Path]::IsPathRooted($rawPesterPath)) {
                    [IO.Path]::GetFullPath($rawPesterPath)
                }
                else {
                    [IO.Path]::GetFullPath((Join-Path $resolvedRoot $rawPesterPath))
                }
                if (-not $candidatePester.StartsWith($rootPrefix, $pathComparison) -and -not [string]::Equals($candidatePester, $resolvedRoot, $pathComparison)) {
                    throw "PesterPath escapes RepositoryRoot: $rawPesterPath"
                }
                if (-not (Test-Path -LiteralPath $candidatePester)) {
                    throw "PesterPath does not exist: $rawPesterPath"
                }
                $item = Get-Item -LiteralPath $candidatePester -Force
                if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                    throw "PesterPath cannot be a reparse point: $rawPesterPath"
                }
                if ($item.PSIsContainer) {
                    foreach ($child in (Get-ChildItem -LiteralPath $candidatePester -Filter '*.Tests.ps1' -File -Recurse)) {
                        $childFull = [IO.Path]::GetFullPath($child.FullName)
                        if (-not $childFull.StartsWith($rootPrefix, $pathComparison)) {
                            throw "Discovered test path escapes RepositoryRoot: $childFull"
                        }
                        if ($seenFull.Add($childFull)) {
                            $expandedFullPaths.Add($childFull)
                        }
                    }
                }
                elseif ($seenFull.Add($candidatePester)) {
                    $expandedFullPaths.Add($candidatePester)
                }
            }
            if ($expandedFullPaths.Count -eq 0) {
                throw 'Explicit PesterPath resolved to 0 test files.'
            }
            if ($hasShardIndex) {
                $relList = [System.Collections.Generic.List[string]]::new($expandedFullPaths.Count)
                foreach ($fullItem in $expandedFullPaths) {
                    $relList.Add($fullItem.Substring($rootPrefix.Length).Replace('\', '/'))
                }
                $relList.Sort([StringComparer]::OrdinalIgnoreCase)
                $weightMap = Get-PesterTestWeightMap
                $weightByRel = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
                foreach ($k in $weightMap.Keys) {
                    $weightByRel["tests/$k"] = $weightMap[$k]
                    $weightByRel[$k] = $weightMap[$k]
                }
                $chosenRel = @(Select-PesterShardTests -TestFiles $relList.ToArray() -ShardIndex $ShardIndex -ShardCount $ShardCount -WeightMap $weightByRel)
                if ($chosenRel.Count -eq 0) {
                    throw "Shard $ShardIndex of $ShardCount received 0 test files."
                }
                foreach ($rel in $chosenRel) {
                    $selectedTestFullPaths.Add((Join-Path $resolvedRoot ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))))
                }
                $pesterShardSummary = "Targeted shard $ShardIndex/$ShardCount ($($selectedTestFullPaths.Count)/$($relList.Count) test file(s))"
            }
            else {
                foreach ($fullItem in $expandedFullPaths) {
                    $selectedTestFullPaths.Add($fullItem)
                }
                $pesterShardSummary = "Explicit PesterPath ($($selectedTestFullPaths.Count) path(s))"
            }
        }
        else {
            if ($TestScope -eq 'Auto') {
                $autoPlan = Resolve-PesterTestPlan -RepositoryRoot $resolvedRoot -BaseRef $BaseRef -HeadRef $HeadRef
                Write-Host "  Auto test plan: mode=$($autoPlan.Mode) ($($autoPlan.Reason))"
                $autoPlanNote = "Auto/$($autoPlan.Mode): $($autoPlan.Reason); "
                $autoPlanSelected = @($autoPlan.SelectedTests)
                if ($autoPlan.Mode -eq 'targeted' -and $autoPlanSelected.Count -gt 0) {
                    $candidateRelPaths = [System.Collections.Generic.List[string]]::new($autoPlanSelected.Count)
                    foreach ($st in $autoPlanSelected) {
                        $candidateRelPaths.Add(([string]$st).Replace('\', '/'))
                    }
                    $candidateRelPaths.Sort([StringComparer]::OrdinalIgnoreCase)
                }
            }

            if ($null -eq $candidateRelPaths) {
                if (-not (Test-Path -LiteralPath $testsDir -PathType Container)) {
                    throw "Tests directory not found: $testsDir"
                }
                $discoveredRel = @(
                    Get-ChildItem -LiteralPath $testsDir -Filter '*.Tests.ps1' -File -Recurse |
                        ForEach-Object { $_.FullName.Substring($testsPrefix.Length).Replace('\', '/') } |
                        Sort-Object -Culture ([System.Globalization.CultureInfo]::InvariantCulture)
                )
                $discoveredSorted = [System.Collections.Generic.List[string]]::new($discoveredRel.Count)
                foreach ($r in $discoveredRel) {
                    $discoveredSorted.Add($r)
                }
                $discoveredSorted.Sort([StringComparer]::OrdinalIgnoreCase)

                if ($hasShardIndex) {
                    $weightMap = Get-PesterTestWeightMap
                    $chosenRel = @(Select-PesterShardTests -TestFiles $discoveredSorted.ToArray() -ShardIndex $ShardIndex -ShardCount $ShardCount -WeightMap $weightMap)
                    if ($chosenRel.Count -eq 0) {
                        throw "Shard $ShardIndex of $ShardCount received 0 test files."
                    }
                    foreach ($rel in $chosenRel) {
                        $selectedTestFullPaths.Add((Join-Path $testsDir ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))))
                    }
                    $pesterShardSummary = "${autoPlanNote}Shard $ShardIndex/$ShardCount ($($selectedTestFullPaths.Count)/$($discoveredSorted.Count) test file(s))"
                }
                else {
                    if ($discoveredSorted.Count -eq 0) {
                        throw "No *.Tests.ps1 files discovered under $testsDir"
                    }
                    foreach ($rel in $discoveredSorted) {
                        $selectedTestFullPaths.Add((Join-Path $testsDir ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))))
                    }
                    $pesterShardSummary = "${autoPlanNote}Unsharded ($($selectedTestFullPaths.Count) test file(s))"
                }
            }
            elseif ($hasShardIndex) {
                $weightMap = Get-PesterTestWeightMap
                $weightByRel = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
                foreach ($k in $weightMap.Keys) {
                    $weightByRel["tests/$k"] = $weightMap[$k]
                    $weightByRel[$k] = $weightMap[$k]
                }
                $chosenRel = @(Select-PesterShardTests -TestFiles $candidateRelPaths.ToArray() -ShardIndex $ShardIndex -ShardCount $ShardCount -WeightMap $weightByRel)
                if ($chosenRel.Count -eq 0) {
                    throw "Shard $ShardIndex of $ShardCount received 0 test files."
                }
                foreach ($rel in $chosenRel) {
                    $joined = [IO.Path]::GetFullPath((Join-Path $resolvedRoot ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))))
                    if (-not $joined.StartsWith($rootPrefix, $pathComparison)) {
                        throw "Targeted test path escapes RepositoryRoot: $rel"
                    }
                    $selectedTestFullPaths.Add($joined)
                }
                $pesterShardSummary = "${autoPlanNote}Targeted shard $ShardIndex/$ShardCount ($($selectedTestFullPaths.Count)/$($candidateRelPaths.Count) test file(s))"
            }
            else {
                foreach ($rel in $candidateRelPaths) {
                    $joined = [IO.Path]::GetFullPath((Join-Path $resolvedRoot ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))))
                    if (-not $joined.StartsWith($rootPrefix, $pathComparison)) {
                        throw "Targeted test path escapes RepositoryRoot: $rel"
                    }
                    $selectedTestFullPaths.Add($joined)
                }
                $pesterShardSummary = "${autoPlanNote}Unsharded ($($selectedTestFullPaths.Count) test file(s))"
            }
        }

        $resolvedTestResultsPath = [IO.Path]::GetFullPath($TestResultsPath)
        $testResultsParent = Split-Path -Parent $resolvedTestResultsPath
        if (-not [string]::IsNullOrWhiteSpace($testResultsParent) -and -not (Test-Path -LiteralPath $testResultsParent -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $testResultsParent -Force
        }

        $bicepBinDir = Resolve-StandaloneBicepBinDirectory
        $savedPath = $env:PATH
        try {
            if ($null -ne $bicepBinDir) {
                $env:PATH = "$bicepBinDir$([IO.Path]::PathSeparator)$savedPath"
            }

            Import-Module Pester -RequiredVersion 5.7.1 -Force -ErrorAction Stop
            $pesterConfig = New-PesterConfiguration
            $pesterConfig.Run.Path = $selectedTestFullPaths.ToArray()
            $pesterConfig.Run.PassThru = $true
            $pesterConfig.TestResult.Enabled = $true
            $pesterConfig.TestResult.OutputFormat = 'JUnitXml'
            $pesterConfig.TestResult.OutputPath = $resolvedTestResultsPath
            $pesterConfig.Output.Verbosity = 'Normal'

            $pesterResult = Invoke-Pester -Configuration $pesterConfig

            if ($null -ne $pesterResult -and $null -ne $pesterResult.Containers) {
                $sortedContainers = @(
                    $pesterResult.Containers |
                        Sort-Object -Property @{ Expression = { if ($null -ne $_.Duration) { $_.Duration.TotalSeconds } else { 0.0 } }; Descending = $true } |
                        Select-Object -First 10
                )
                foreach ($container in $sortedContainers) {
                    $containerName = if ($container.Item -is [System.IO.FileSystemInfo]) {
                        $container.Item.FullName
                    }
                    else {
                        [string]$container.Item
                    }
                    if ($containerName.StartsWith($rootPrefix, $pathComparison)) {
                        $containerName = $containerName.Substring($rootPrefix.Length).Replace('\', '/')
                    }
                    $seconds = if ($null -ne $container.Duration) { [Math]::Round($container.Duration.TotalSeconds, 2) } else { 0.0 }
                    $pesterSlowestContainers.Add([pscustomobject]@{
                        Container = $containerName
                        Seconds = $seconds
                        Passed = $container.PassedCount
                        Failed = $container.FailedCount
                    })
                }
            }

            $pesterFailed = (
                $null -eq $pesterResult -or
                $pesterResult.Result -ne 'Passed' -or
                $pesterResult.FailedCount -gt 0 -or
                $pesterResult.FailedBlocksCount -gt 0 -or
                $pesterResult.FailedContainersCount -gt 0 -or
                $pesterResult.InconclusiveCount -gt 0 -or
                $pesterResult.NotRunCount -gt 0 -or
                $pesterResult.PassedCount -eq 0
            )

            if ($pesterFailed) {
                $gateResults.Gate3.Status = 'Failed'
                if ($null -eq $pesterResult) {
                    $gateResults.Gate3.Detail = "$pesterShardSummary; Invoke-Pester returned null"
                    $failures.Add('[Gate 3] Invoke-Pester returned null result')
                }
                else {
                    $gateResults.Gate3.Detail = "$pesterShardSummary; Result=$($pesterResult.Result), Passed=$($pesterResult.PassedCount), Failed=$($pesterResult.FailedCount), FailedBlocks=$($pesterResult.FailedBlocksCount), FailedContainers=$($pesterResult.FailedContainersCount), Inconclusive=$($pesterResult.InconclusiveCount), NotRun=$($pesterResult.NotRunCount)"
                    $failures.Add("[Gate 3] $($gateResults.Gate3.Detail)")
                }
            }
            else {
                $gateResults.Gate3.Status = 'Passed'
                $gateResults.Gate3.Detail = "$pesterShardSummary; Passed=$($pesterResult.PassedCount), Duration=$([Math]::Round($pesterResult.Duration.TotalSeconds, 2))s"
            }
        }
        finally {
            $env:PATH = $savedPath
        }
    }

    # Gate 4: Offline Template Spec headroom
    if (-not $SkipTemplateSpecs) {
        Write-Host '==> Gate 4: Checking offline Template Spec packaging headroom...'
        Import-Module Az.Resources -ErrorAction Stop

        $publisherPath = Join-Path $resolvedRoot 'tools\New-TemplateSpecs.ps1'
        if (-not (Test-Path -LiteralPath $publisherPath -PathType Leaf)) {
            throw "Missing required script: $publisherPath"
        }

        $pubTokens = $null
        $pubErrors = $null
        $pubAst = [System.Management.Automation.Language.Parser]::ParseFile($publisherPath, [ref]$pubTokens, [ref]$pubErrors)
        if ($pubErrors.Count -gt 0) {
            throw "tools/New-TemplateSpecs.ps1 has $($pubErrors.Count) PowerShell parse error(s)."
        }

        $allowlist = @(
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
        $allowlistSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($fnName in $allowlist) {
            $null = $allowlistSet.Add($fnName)
        }

        $topLevelFunctions = @{}
        if ($null -ne $pubAst.EndBlock) {
            foreach ($stmt in $pubAst.EndBlock.Statements) {
                if ($stmt -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
                    if ($allowlistSet.Contains($stmt.Name)) {
                        if (-not $topLevelFunctions.ContainsKey($stmt.Name)) {
                            $topLevelFunctions[$stmt.Name] = [System.Collections.Generic.List[System.Management.Automation.Language.FunctionDefinitionAst]]::new()
                        }
                        $topLevelFunctions[$stmt.Name].Add($stmt)
                    }
                }
            }
        }

        foreach ($fnName in $allowlist) {
            $count = if ($topLevelFunctions.ContainsKey($fnName)) { $topLevelFunctions[$fnName].Count } else { 0 }
            if ($count -ne 1) {
                throw "Expected exactly 1 top-level definition of '$fnName' in tools/New-TemplateSpecs.ps1, found $count."
            }
        }

        $deploymentsDir = Join-Path $resolvedRoot 'deployments'
        $pairs = @(
            Get-ChildItem -LiteralPath $deploymentsDir -Filter 'uiFormDefinition.json' -File -Recurse |
                ForEach-Object {
                    $formFile = $_.FullName
                    Get-ChildItem -LiteralPath $_.DirectoryName -Filter '*.json' -File |
                        Where-Object { Test-Path -LiteralPath ([IO.Path]::ChangeExtension($_.FullName, '.bicep')) -PathType Leaf } |
                        ForEach-Object {
                            [pscustomobject]@{
                                RelativeTemplate = $_.FullName.Substring($rootPrefix.Length).Replace('\', '/')
                                TemplateFile = $_.FullName
                                FormFile = $formFile
                            }
                        }
                } |
                Sort-Object -Property RelativeTemplate
        )
        if ($pairs.Count -eq 0) {
            throw "No deployments/**/uiFormDefinition.json + sibling ARM template pairs discovered under $deploymentsDir."
        }

        $loadedHelperNames = [System.Collections.Generic.List[string]]::new()
        $gate4Failures = [System.Collections.Generic.List[string]]::new()
        try {
            foreach ($fnName in $allowlist) {
                $fnAst = $topLevelFunctions[$fnName][0]
                Set-Item -LiteralPath "Function:\script:$fnName" -Value $fnAst.Body.GetScriptBlock()
                $loadedHelperNames.Add($fnName)
            }

            foreach ($pair in $pairs) {
                $package = New-DeduplicatedTemplateSpecPackage -TemplateFile $pair.TemplateFile -FormFile $pair.FormFile -Location 'usgovvirginia'
                $plan = Get-TemplateSpecPublicationPlan -Package $package -Location 'usgovvirginia'
                $checkedBytes = [int64]$plan.PayloadBytes + 16384
                $remainingBytes = 2000000 - $checkedBytes

                $templateSpecRows.Add([pscustomobject]@{
                    Template = $pair.RelativeTemplate
                    Packaging = [string]$plan.Packaging
                    ArtifactCount = [int]$plan.ArtifactCount
                    CheckedBytes = $checkedBytes
                    RemainingBytes = $remainingBytes
                })

                Write-Host ("  {0}: mode={1}, artifacts={2}, checked={3} bytes, remaining={4} bytes" -f $pair.RelativeTemplate, $plan.Packaging, $plan.ArtifactCount, $checkedBytes, $remainingBytes)

                if ($checkedBytes -gt 2000000) {
                    $gate4Failures.Add("$($pair.RelativeTemplate) checked size ($checkedBytes bytes) exceeds 2000000-byte limit")
                }
            }
        }
        finally {
            foreach ($fnName in $loadedHelperNames) {
                if (Test-Path -LiteralPath "Function:\$fnName") {
                    Remove-Item -LiteralPath "Function:\$fnName" -ErrorAction SilentlyContinue
                }
                if (Test-Path -LiteralPath "Function:\script:$fnName") {
                    Remove-Item -LiteralPath "Function:\script:$fnName" -ErrorAction SilentlyContinue
                }
            }
        }

        if ($gate4Failures.Count -gt 0) {
            $gateResults.Gate4.Status = 'Failed'
            $gateResults.Gate4.Detail = "$($gate4Failures.Count) of $($pairs.Count) package(s) exceeded 2,000,000-byte budget"
            foreach ($msg in $gate4Failures) {
                $failures.Add("[Gate 4] $msg")
            }
        }
        else {
            $minRemaining = ($templateSpecRows | Sort-Object -Property RemainingBytes | Select-Object -First 1).RemainingBytes
            $gateResults.Gate4.Status = 'Passed'
            $gateResults.Gate4.Detail = "$($pairs.Count) package(s) within 2,000,000-byte budget (smallest remaining headroom: $minRemaining bytes)"
        }
    }

    # Gate 5: Offline Markdown links & anchors via tools/Test-DocsLinks.cjs
    if (-not $SkipMarkdownLinks) {
        Write-Host '==> Gate 5: Checking offline Markdown links and anchors via tools/Test-DocsLinks.cjs...'
        $nodeCmd = Get-Command -Name 'node' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -eq $nodeCmd) {
            throw 'Node.js is required for Gate 5 (tools/Test-DocsLinks.cjs).'
        }
        $testDocsLinksPath = Join-Path $scriptParentRoot 'tools' 'Test-DocsLinks.cjs'
        if (-not (Test-Path -LiteralPath $testDocsLinksPath -PathType Leaf)) {
            throw "Missing required script: $testDocsLinksPath"
        }
        $markdownItDir = Join-Path $scriptParentRoot 'tools' 'markdownlint' 'node_modules' 'markdown-it'
        if (-not (Test-Path -LiteralPath $markdownItDir -PathType Container)) {
            throw 'Missing tools/markdownlint/node_modules/markdown-it. Run: npm ci --prefix tools/markdownlint --ignore-scripts'
        }

        $gate5Failures = [System.Collections.Generic.List[string]]::new()
        $gate5SummaryLine = ''
        $savedNativePref = $PSNativeCommandUseErrorActionPreference
        Push-Location $resolvedRoot
        try {
            $global:LASTEXITCODE = 0
            $PSNativeCommandUseErrorActionPreference = $false
            $linkOutput = @(& $nodeCmd.Source $testDocsLinksPath 2>&1)
            $linkExit = $LASTEXITCODE
            foreach ($line in $linkOutput) {
                $lineStr = [string]$line
                Write-Host $lineStr
                if ($lineStr -match '^Checked \d+ tracked Markdown files;') {
                    $gate5SummaryLine = $lineStr
                }
                elseif ($linkExit -ne 0 -and -not [string]::IsNullOrWhiteSpace($lineStr)) {
                    $gate5Failures.Add($lineStr)
                }
            }
            if ($linkExit -ne 0 -and $gate5Failures.Count -eq 0) {
                $gate5Failures.Add("tools/Test-DocsLinks.cjs exited with code $linkExit")
            }

            # Run tools/Test-DocsStructure.ps1 as informational-only inside Push-Location $resolvedRoot
            $testDocsStructurePath = Join-Path $scriptParentRoot 'tools' 'Test-DocsStructure.ps1'
            if ([string]::Equals($resolvedRoot, $scriptParentRoot, $pathComparison) -and (Test-Path -LiteralPath $testDocsStructurePath -PathType Leaf)) {
                Write-Host '==> Gate 5 (informational): Running tools/Test-DocsStructure.ps1...'
                try {
                    $structureOutput = @(& $testDocsStructurePath 2>&1)
                    foreach ($sLine in $structureOutput) {
                        $sStr = ([string]$sLine).Trim()
                        if ($sStr -match '^(Missing navigation|Files directly in docs|Cover pages over 80 lines|Docs pages over 400 lines|Component pages or sections missing|Total findings):') {
                            $docsStructureLines.Add($sStr)
                            Write-Host "  $sStr"
                        }
                    }
                }
                catch {
                    $docsStructureLines.Add("Informational Test-DocsStructure.ps1 error: $($_.Exception.Message)")
                    Write-Warning "Informational Test-DocsStructure.ps1 failed: $($_.Exception.Message)"
                }
            }
        }
        finally {
            $PSNativeCommandUseErrorActionPreference = $savedNativePref
            Pop-Location
        }

        if ($gate5Failures.Count -gt 0) {
            $gateResults.Gate5.Status = 'Failed'
            $gateResults.Gate5.Detail = if ($gate5SummaryLine) { $gate5SummaryLine } else { "$($gate5Failures.Count) issue(s) reported by tools/Test-DocsLinks.cjs" }
            foreach ($msg in $gate5Failures) {
                $failures.Add("[Gate 5] $msg")
            }
        }
        else {
            $gateResults.Gate5.Status = 'Passed'
            $gateResults.Gate5.Detail = if ($gate5SummaryLine) { $gate5SummaryLine } else { 'tools/Test-DocsLinks.cjs passed' }
        }
    }

    if ($failures.Count -gt 0) {
        $thrownByFailureSummary = $true
        throw "Contribution validation failed with $($failures.Count) issue(s)."
    }

    $overallSuccess = $true
    Write-Host 'All selected contribution validation gates passed.'
}
catch {
    if (-not $thrownByFailureSummary) {
        $failures.Add("[Unhandled] $($_.Exception.Message)")
    }
    throw
}
finally {
    if (-not [string]::IsNullOrWhiteSpace($SummaryPath)) {
        $summaryLines = [System.Collections.Generic.List[string]]::new()
        $overallLabel = if ($overallSuccess) { 'Passed' } else { 'Failed' }
        $null = $summaryLines.Add("# Contribution Validation Summary ($overallLabel)")
        $null = $summaryLines.Add('')
        $null = $summaryLines.Add('| Gate | Status | Details |')
        $null = $summaryLines.Add('| --- | --- | --- |')
        foreach ($key in $gateResults.Keys) {
            $g = $gateResults[$key]
            $safeDetail = Format-SafeSummaryText -Value $g.Detail
            $null = $summaryLines.Add("| $(Format-SafeSummaryText -Value $g.Name) | $(Format-SafeSummaryText -Value $g.Status) | $safeDetail |")
        }

        if (-not $SkipBicepBuild) {
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('## Gate 2 Default Exclusions')
            $null = $summaryLines.Add('')
            foreach ($excl in $bicepDefaultExclusions) {
                $null = $summaryLines.Add("- ``$(Format-SafeSummaryText -Value $excl)``")
            }
        }

        if ($pesterSlowestContainers.Count -gt 0) {
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('## Gate 3 Top 10 Slowest Test Containers')
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('| Container | Duration (s) | Passed | Failed |')
            $null = $summaryLines.Add('| --- | ---: | ---: | ---: |')
            foreach ($row in $pesterSlowestContainers) {
                $null = $summaryLines.Add("| $(Format-SafeSummaryText -Value $row.Container) | $($row.Seconds) | $($row.Passed) | $($row.Failed) |")
            }
        }

        if ($templateSpecRows.Count -gt 0) {
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('## Gate 4 Template Spec Headroom (2,000,000-byte limit incl. 16,384-byte reserve)')
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('| Package | Mode | Artifacts | Checked Bytes | Remaining Bytes |')
            $null = $summaryLines.Add('| --- | --- | ---: | ---: | ---: |')
            foreach ($row in $templateSpecRows) {
                $null = $summaryLines.Add("| $(Format-SafeSummaryText -Value $row.Template) | $(Format-SafeSummaryText -Value $row.Packaging) | $($row.ArtifactCount) | $($row.CheckedBytes) | $($row.RemainingBytes) |")
            }
        }

        if ($docsStructureLines.Count -gt 0) {
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('## Gate 5 Documentation Structure (Informational)')
            $null = $summaryLines.Add('')
            foreach ($dsLine in $docsStructureLines) {
                $null = $summaryLines.Add("- $(Format-SafeSummaryText -Value $dsLine)")
            }
        }

        if ($failures.Count -gt 0) {
            $null = $summaryLines.Add('')
            $null = $summaryLines.Add('## Failures')
            $null = $summaryLines.Add('')
            foreach ($f in $failures) {
                $null = $summaryLines.Add("- $(Format-SafeSummaryText -Value $f)")
            }
        }

        $rawSummary = [string]::Join("`n", $summaryLines) + "`n"
        $finalSummary = ConvertTo-TruncatedUtf8Summary -Text $rawSummary -MaxBytes 983040

        $resolvedSummaryPath = [IO.Path]::GetFullPath($SummaryPath)
        $summaryParent = Split-Path -Parent $resolvedSummaryPath
        if (-not [string]::IsNullOrWhiteSpace($summaryParent) -and -not (Test-Path -LiteralPath $summaryParent -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $summaryParent -Force
        }
        [System.IO.File]::WriteAllText($resolvedSummaryPath, $finalSummary, [System.Text.UTF8Encoding]::new($false))
    }
}
