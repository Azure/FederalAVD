#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory, ParameterSetName = 'Directory')][string]$TemplateDirectory,
    [Parameter(Mandatory, ParameterSetName = 'Archive')][string]$SourceArchivePath,
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$NoticeDirectory = $TemplateDirectory,
    [string[]]$RequiredTemplates = @(),
    [long]$MaximumBytes = 25MB
)

$ErrorActionPreference = 'Stop'
$destination = [IO.Path]::GetFullPath($OutputPath)
$workRoot = Join-Path ([IO.Path]::GetTempPath()) "FederalAVD-PolicySnapshot-$([guid]::NewGuid().ToString('N'))"
$archiveRoot = Join-Path ([IO.Path]::GetTempPath()) "FederalAVD-PolicySource-$([guid]::NewGuid().ToString('N'))"
try {
    if ($SourceArchivePath) {
        $archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $SourceArchivePath).ProviderPath)
        try {
            $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $selectedBytes = 0L
            foreach ($entry in $archive.Entries) {
                $name = $entry.FullName.Replace('\', '/')
                if ($name.StartsWith('/') -or $name.Contains(':') -or $name.Split('/') -contains '..') { throw "Unsafe upstream archive path: $name" }
                if (-not $entry.Name) { continue }
                $isTemplate = $name -match '(?i)^(?:windows/admx/)?[^/]+\.admx$|^(?:windows/admx/)?en-us/[^/]+\.adml$'
                $isNotice = $entry.Name -match '(?i)(licen[cs]e|eula|notice|copyright|copying)' -and
                    [IO.Path]::GetExtension($name) -in @('.txt', '.rtf', '.htm', '.html', '.pdf')
                if (-not ($isTemplate -or $isNotice)) { continue }
                if (-not $names.Add($name)) { throw "Duplicate upstream archive path: $name" }
                $selectedBytes += $entry.Length
                if ($selectedBytes -gt $MaximumBytes) { throw 'Selected policy templates exceed the 25 MiB package limit.' }
                $target = Join-Path $archiveRoot $name
                $null = New-Item -Path (Split-Path -Parent $target) -ItemType Directory -Force
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target)
            }
        }
        finally { $archive.Dispose() }
        $roots = @(Get-ChildItem -LiteralPath $archiveRoot -File -Recurse -Filter '*.admx' | ForEach-Object DirectoryName | Sort-Object -Unique)
        if ($roots.Count -ne 1) { throw 'Expected one Windows ADMX directory in the policy archive.' }
        $TemplateDirectory = $roots[0]
        $NoticeDirectory = $archiveRoot
    }
    $source = (Resolve-Path -LiteralPath $TemplateDirectory).ProviderPath
    if ($destination -ieq $source -or $source.StartsWith($destination.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'OutputPath must not overwrite the source template directory or its parents.'
    }
    $items = @(Get-ChildItem -LiteralPath $NoticeDirectory -Recurse -Force)
    if (@($items | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count) {
        throw 'Policy source contains unexpected reparse points.'
    }
    $templates = @(Get-ChildItem -LiteralPath $source -File -Filter '*.admx')
    if (-not $templates.Count) { throw 'No ADMX templates found.' }
    foreach ($required in $RequiredTemplates) {
        if ($required -notin $templates.Name) { throw "Required template dependency is missing: $required" }
    }
    $selected = [Collections.Generic.List[object]]::new()
    foreach ($template in $templates) {
        $english = Join-Path $source "en-us/$($template.BaseName).adml"
        if (-not (Test-Path -LiteralPath $english -PathType Leaf)) { throw "Missing matching English ADML: $($template.Name)" }
        foreach ($entry in @(
            @{ Source = $template.FullName; Path = $template.Name; Root = 'policyDefinitions' },
            @{ Source = $english; Path = "en-us/$($template.BaseName).adml"; Root = 'policyDefinitionResources' }
        )) {
            $settings = [Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
            $settings.XmlResolver = $null
            $reader = [Xml.XmlReader]::Create($entry.Source, $settings)
            try {
                $document = [Xml.XmlDocument]::new()
                $document.Load($reader)
                if ($document.DocumentElement.LocalName -ne $entry.Root) { throw "Invalid template XML root: $($entry.Path)" }
            }
            finally { $reader.Dispose() }
            $selected.Add([pscustomobject]$entry)
        }
    }
    $notices = @($items | Where-Object {
        -not $_.PSIsContainer -and $_.Name -match '(?i)(licen[cs]e|eula|notice|copyright|copying)' -and
        $_.Extension -in @('.txt', '.rtf', '.htm', '.html', '.pdf')
    })
    foreach ($notice in $notices) {
        $relative = [IO.Path]::GetRelativePath((Resolve-Path -LiteralPath $NoticeDirectory).ProviderPath, $notice.FullName).Replace('\', '/')
        $selected.Add([pscustomobject]@{ Source = $notice.FullName; Path = "Notices/$relative" })
    }
    $length = ($selected | ForEach-Object { (Get-Item -LiteralPath $_.Source).Length } | Measure-Object -Sum).Sum
    if ($length -gt $MaximumBytes) { throw 'Selected policy templates exceed the 25 MiB package limit.' }
    $manifest = @($selected | Sort-Object Path -CaseSensitive | ForEach-Object {
        $target = Join-Path $workRoot $_.Path
        $null = New-Item -Path (Split-Path -Parent $target) -ItemType Directory -Force
        Copy-Item -LiteralPath $_.Source -Destination $target
        [pscustomobject][ordered]@{
            path = $_.Path
            length = (Get-Item -LiteralPath $target).Length
            sha256 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
        }
    })
    $json = ConvertTo-Json -InputObject $manifest -Depth 4 -Compress
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($json)))
    $null = New-Item -Path (Split-Path -Parent $destination) -ItemType Directory -Force
    if (Test-Path -LiteralPath $destination) { Remove-Item -LiteralPath $destination -Recurse -Force }
    Move-Item -LiteralPath $workRoot -Destination $destination
    [pscustomobject]@{
        OutputPath = $destination
        Length = $length
        Sha256 = $hash
        Files = $manifest
        FileCount = $manifest.Count
        NoticePaths = @($manifest.path | Where-Object { $_ -like 'Notices/*' })
    }
}
finally { Remove-Item -LiteralPath $workRoot,$archiveRoot -Recurse -Force -ErrorAction SilentlyContinue }