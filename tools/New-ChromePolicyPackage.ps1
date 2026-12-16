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
    $temporaryZip = Join-Path $workRoot 'policy_templates.zip'
    $sourceArchive = [IO.Compression.ZipFile]::OpenRead($sourcePath)
    try {
        $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $selected = [Collections.Generic.List[object]]::new()
        $notices = [Collections.Generic.List[string]]::new()
        foreach ($entry in $sourceArchive.Entries) {
            $name = $entry.FullName.Replace('\', '/')
            if ($name.StartsWith('/') -or $name.Contains(':') -or $name.Split('/') -contains '..') {
                throw "Unsafe upstream archive path: $name"
            }
            if (-not $entry.Name) { continue }
            $isTemplate = $name -match '^windows/admx/(?:[A-Za-z0-9_.-]+/)*[A-Za-z0-9_.-]+\.(admx|adml)$'
            $isNotice = $entry.Name -match '(?i)licen[cs]e|copying|copyright|notice|eula' -and
                [IO.Path]::GetExtension($name) -notin @('.exe', '.msi', '.dll', '.appx', '.msix')
            if (-not ($isTemplate -or $isNotice -or $name -ceq 'VERSION')) { continue }
            if (-not $names.Add($name)) { throw "Duplicate upstream archive path: $name" }
            $selected.Add([pscustomobject]@{ Name = $name; Entry = $entry; IsTemplate = $isTemplate })
            if ($isNotice) { $notices.Add($name) }
        }
        foreach ($required in @('VERSION', 'windows/admx/chrome.admx', 'windows/admx/google.admx',
                'windows/admx/en-US/chrome.adml', 'windows/admx/en-US/google.adml')) {
            if (-not $names.Contains($required)) { throw "Required Chrome template dependency is missing: $required" }
        }
        if (($selected.Entry | Measure-Object Length -Sum).Sum -gt 256MB) {
            throw 'Selected templates and notices exceed the 256 MiB uncompressed safety limit.'
        }
        $versionReader = [IO.StreamReader]::new($sourceArchive.GetEntry('VERSION').Open())
        try { $versionData = ConvertFrom-StringData -StringData $versionReader.ReadToEnd() }
        finally { $versionReader.Dispose() }
        $versionParts = foreach ($component in @('MAJOR', 'MINOR', 'BUILD', 'PATCH')) {
            if ($versionData[$component] -notmatch '^\d+$') { throw "Invalid upstream VERSION component: $component" }
            $versionData[$component]
        }
        $version = ([version]($versionParts -join '.')).ToString()
        foreach ($item in $selected | Where-Object IsTemplate) {
            $settings = [Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
            $settings.XmlResolver = $null
            $stream = $item.Entry.Open()
            $reader = [Xml.XmlReader]::Create($stream, $settings)
            try {
                $document = [Xml.XmlDocument]::new()
                $document.Load($reader)
                $expectedRoot = if ($item.Name.EndsWith('.admx', [StringComparison]::OrdinalIgnoreCase)) { 'policyDefinitions' } else { 'policyDefinitionResources' }
                if ($document.DocumentElement.LocalName -ne $expectedRoot) { throw "Unexpected template root: $($item.Name)" }
            }
            finally { $reader.Dispose(); $stream.Dispose() }
        }
        $outputArchive = [IO.Compression.ZipFile]::Open($temporaryZip, [IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($item in $selected | Sort-Object Name -CaseSensitive) {
                $outputEntry = $outputArchive.CreateEntry($item.Name, [IO.Compression.CompressionLevel]::Optimal)
                $outputEntry.LastWriteTime = [DateTimeOffset]::new(1980, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
                $inputStream = $item.Entry.Open()
                $outputStream = $outputEntry.Open()
                try { $inputStream.CopyTo($outputStream) }
                finally { $outputStream.Dispose(); $inputStream.Dispose() }
            }
        }
        finally { $outputArchive.Dispose() }
    }
    finally { $sourceArchive.Dispose() }
    $length = (Get-Item -LiteralPath $temporaryZip).Length
    if ($length -gt 25MB) { throw 'Windows-only Chrome package exceeds the 25 MiB policy package limit.' }
    $null = New-Item -Path (Split-Path -Parent $destination) -ItemType Directory -Force
    Move-Item -LiteralPath $temporaryZip -Destination $destination -Force
    [pscustomobject]@{
        Version = $version
        SourceUrl = $sourceUrl
        SourceLength = $sourceLength
        SourceSha256 = $sourceHash
        OutputPath = $destination
        Length = $length
        Sha256 = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
        FileCount = $selected.Count
        NoticePaths = @($notices.ToArray())
    }
}
finally { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue }