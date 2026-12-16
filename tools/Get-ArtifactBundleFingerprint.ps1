#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$BundlePath
)

$ErrorActionPreference = 'Stop'
$archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $BundlePath).ProviderPath)
try {
    $entry = $archive.GetEntry('transfer-manifest.json')
    if (-not $entry -or $entry.Length -gt 2MB) { throw 'Missing or oversized transfer manifest.' }
    $reader = [IO.StreamReader]::new($entry.Open())
    try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json }
    finally { $reader.Dispose() }
}
finally { $archive.Dispose() }
if ($manifest.schemaVersion -ne 1 -or [string]::IsNullOrWhiteSpace($manifest.sourceRevision)) {
    throw 'Unsupported transfer manifest or missing source revision.'
}
$identities = foreach ($artifact in $manifest.artifacts | Sort-Object fileName) {
    if ($artifact.fileName -eq 'Microsoft-WinGet.zip') {
        $assets = @($artifact.inventory.assets | Sort-Object name | ForEach-Object {
            if ($_.sha256 -notmatch '^[a-fA-F0-9]{64}$') { throw 'Invalid WinGet asset hash.' }
            [ordered]@{ name = $_.name; sha256 = $_.sha256.ToUpperInvariant() }
        })
        if ($assets.Count -ne 4 -or -not $artifact.inventory.releaseTag) { throw 'Incomplete WinGet payload identity.' }
        [ordered]@{ fileName = $artifact.fileName; releaseTag = $artifact.inventory.releaseTag; assets = $assets }
    }
    else {
        if ($artifact.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or -not $artifact.version) { throw 'Missing prerequisite payload identity.' }
        [ordered]@{ fileName = $artifact.fileName; version = $artifact.version; sha256 = $artifact.sha256.ToUpperInvariant() }
    }
}
$names = @($manifest.artifacts.fileName)
if (@($names | Select-Object -Unique).Count -ne $names.Count -or
    @('Microsoft-WinGet.zip', 'WebView2.exe', 'vc_redist.x64.exe' | Where-Object { $_ -notin $names }).Count -gt 0 -or
    @($names | Where-Object { $_ -notin @('Microsoft-WinGet.zip', 'WebView2.exe', 'vc_redist.x64.exe', 'MsRdcWebRTCSvc.msi') }).Count -gt 0) {
    throw 'Unexpected or incomplete prerequisite payload set.'
}
$identity = [ordered]@{ sourceRevision = $manifest.sourceRevision; artifacts = @($identities) }
$bytes = [Text.Encoding]::UTF8.GetBytes(($identity | ConvertTo-Json -Depth 20 -Compress))
[pscustomobject]@{
    SchemaVersion = 1
    SourceRevision = $manifest.sourceRevision
    Fingerprint = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    CheckedUtc = [DateTimeOffset]::UtcNow.ToString('o')
    Artifacts = @($identities)
}