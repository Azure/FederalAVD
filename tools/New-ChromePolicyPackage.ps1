[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [string]$OutputPath,

    [string]$SourceArchivePath
)

$ErrorActionPreference = 'Stop'
$sourceUrl = 'https://dl.google.com/dl/edgedl/chrome/policy/policy_templates.zip'
$workRoot = Join-Path ([IO.Path]::GetTempPath()) "FederalAVD-ChromePolicy-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -Path $workRoot -ItemType Directory
try {
    if (-not $SourceArchivePath) {
        $SourceArchivePath = Join-Path $workRoot 'upstream.zip'
        Invoke-WebRequest -Uri $sourceUrl -OutFile $SourceArchivePath -TimeoutSec 120 -ErrorAction Stop
    }
    $sourcePath = (Resolve-Path -LiteralPath $SourceArchivePath).ProviderPath
    $destination = [IO.Path]::GetFullPath($OutputPath)
    if ($sourcePath -ieq $destination) { throw 'OutputPath must not overwrite the upstream archive.' }
    $sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash
    $sourceLength = (Get-Item -LiteralPath $sourcePath).Length
    $sourceArchive = [IO.Compression.ZipFile]::OpenRead($sourcePath)
    try {
        $versionEntry = $sourceArchive.GetEntry('VERSION')
        if (-not $versionEntry -or $versionEntry.Length -gt 4KB) { throw 'Missing or invalid upstream VERSION.' }
        $versionReader = [IO.StreamReader]::new($versionEntry.Open())
        try { $versionData = ConvertFrom-StringData -StringData $versionReader.ReadToEnd() }
        finally { $versionReader.Dispose() }
        $versionParts = foreach ($component in @('MAJOR', 'MINOR', 'BUILD', 'PATCH')) {
            if ($versionData[$component] -notmatch '^\d+$') { throw "Invalid upstream VERSION component: $component" }
            $versionData[$component]
        }
        $version = ([version]($versionParts -join '.')).ToString()
    }
    finally { $sourceArchive.Dispose() }
    $result = & (Join-Path $PSScriptRoot 'New-PolicyTemplateSnapshot.ps1') -SourceArchivePath $sourcePath -OutputPath $destination -RequiredTemplates chrome.admx,google.admx
    [pscustomobject]@{
        Version = $version
        SourceUrl = $sourceUrl
        SourceLength = $sourceLength
        SourceSha256 = $sourceHash
        OutputPath = $destination
        Length = $result.Length
        Sha256 = $result.Sha256
        Files = $result.Files
        FileCount = $result.FileCount
        NoticePaths = $result.NoticePaths
    }
}
finally { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue }