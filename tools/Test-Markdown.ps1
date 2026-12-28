[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repositoryRoot = & git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) {
    throw 'Unable to find the Git repository root.'
}

Push-Location $repositoryRoot
try {
    $trackedFiles = & git -c core.quotepath=false ls-files -z -- '*.md'
    if ($LASTEXITCODE -ne 0) {
        throw 'Unable to list tracked Markdown files.'
    }

    $files = @($trackedFiles -split "`0" | Where-Object { $_ -and $_ -notmatch '^customer/' })
    if ($files.Count -eq 0) {
        throw 'No tracked Markdown files were found.'
    }

    $cli = Join-Path $repositoryRoot 'tools/markdownlint/node_modules/markdownlint-cli2/markdownlint-cli2-bin.mjs'
    if (-not (Test-Path -LiteralPath $cli -PathType Leaf)) {
        throw 'Markdownlint is not installed. Run npm ci --prefix tools/markdownlint --ignore-scripts.'
    }

    & node $cli --config 'docs/.markdownlint.json' --no-globs @files
    if ($LASTEXITCODE -ne 0) {
        throw "Markdownlint failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}
