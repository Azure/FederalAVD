#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')]
    [string]$Repository,

    [Parameter(Mandatory)]
    [string]$DefaultBranch,

    [ValidateRange(1, 365)]
    [int]$MaximumCheckAgeDays = 10,

    [ValidateRange(1, 365)]
    [int]$MaximumReviewAgeDays = 14,

    [ValidateRange(1, 365)]
    [int]$MaximumReleaseAgeDays = 40,

    [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow
)

$ErrorActionPreference = 'Stop'
function Get-ArtifactGitHubData {
    param([string]$ApiPath)
    $json = gh api $ApiPath
    if ($LASTEXITCODE -ne 0) { throw "GitHub freshness query failed: $ApiPath" }
    ($json -join "`n") | ConvertFrom-Json
}

$problems = [Collections.Generic.List[string]]::new()
$branch = [uri]::EscapeDataString($DefaultBranch)
foreach ($fileName in @('refresh-chrome-policy-package.yml', 'refresh-offline-artifacts.yml')) {
    $workflow = Get-ArtifactGitHubData "repos/$Repository/actions/workflows/$fileName"
    if ($workflow.state -ne 'active') { $problems.Add("Workflow is not active: $fileName ($($workflow.state)).") }
    $runs = (Get-ArtifactGitHubData "repos/$Repository/actions/workflows/$fileName/runs?branch=$branch&per_page=100").workflow_runs |
        Sort-Object created_at -Descending
    $success = $runs | Where-Object { $_.conclusion -eq 'success' } | Select-Object -First 1
    $checkedAt = if ($success.run_started_at) { $success.run_started_at } else { $success.created_at }
    if (-not $success -or ($Now - [DateTimeOffset]$checkedAt).TotalDays -gt $MaximumCheckAgeDays) {
        $problems.Add("No successful default-branch check within $MaximumCheckAgeDays days: $fileName.")
    }
    $latest = $runs | Select-Object -First 1
    if ($latest.status -eq 'completed' -and $latest.conclusion -ne 'success') {
        $problems.Add("Latest check did not succeed: $fileName ($($latest.conclusion)); $($latest.html_url).")
    }
}
$pullRequests = @(Get-ArtifactGitHubData "repos/$Repository/pulls?state=open&per_page=100&sort=created&direction=asc")
foreach ($pullRequest in $pullRequests | Where-Object { $_.head.ref -like 'automation/artifact-snapshots-*' -or $_.head.ref -like 'automation/chrome-policy-*' }) {
    if (($Now - [DateTimeOffset]$pullRequest.created_at).TotalDays -gt $MaximumReviewAgeDays) {
        $problems.Add("Artifact refresh PR awaits review longer than $MaximumReviewAgeDays days: $($pullRequest.html_url).")
    }
}
$releases = @(Get-ArtifactGitHubData "repos/$Repository/releases?per_page=100")
$published = $releases | Where-Object { -not $_.draft -and $_.tag_name -like 'offline-*' } |
    Sort-Object published_at -Descending | Select-Object -First 1
if (-not $published -or ($Now - [DateTimeOffset]$published.published_at).TotalDays -gt $MaximumReleaseAgeDays) {
    $problems.Add("No published offline snapshot within $MaximumReleaseAgeDays days.")
}
foreach ($draft in $releases | Where-Object { $_.draft -and $_.tag_name -like 'offline-*' }) {
    if (($Now - [DateTimeOffset]$draft.created_at).TotalDays -gt $MaximumReviewAgeDays) {
        $problems.Add("Offline candidate awaits publication longer than $MaximumReviewAgeDays days: $($draft.html_url).")
    }
}
[pscustomobject]@{
    CheckedUtc = $Now.ToString('o')
    Healthy = $problems.Count -eq 0
    Problems = @($problems.ToArray())
}