#requires -Version 7.2
[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$ApprovalReference,

    [ValidateSet('AVD', 'Edge', 'Chrome', 'Office', 'VisualStudioRedistributables', 'RemoteDesktopWebRTCRedirectorService')]
    [string[]]$PackageNames = @('AVD', 'Edge', 'Chrome', 'Office', 'VisualStudioRedistributables', 'RemoteDesktopWebRTCRedirectorService')
)

$ErrorActionPreference = 'Stop'
if ($ApprovalReference -match '[\r\n]') { throw 'ApprovalReference must be a single line.' }
$inventoryPath = Join-Path $RepositoryRoot 'deployments/shared/data/prerequisite-packages.json'
$inventory = Get-Content -LiteralPath $inventoryPath -Raw | ConvertFrom-Json
$sources = Get-Content -LiteralPath (Join-Path $RepositoryRoot 'deployments/shared/data/public.downloads.parameters.json') -Raw | ConvertFrom-Json
$workRoot = Join-Path ([IO.Path]::GetTempPath()) "FederalAVD-SnapshotRefresh-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -Path $workRoot -ItemType Directory
$updates = [Collections.Generic.List[object]]::new()
$changedPackages = 0
$sourcesChanged = $false
try {
    foreach ($record in $inventory.packages | Where-Object name -In $PackageNames) {
        $expectedName = switch ($record.name) {
            'VisualStudioRedistributables' { 'vc_redist.x64.exe' }
            'RemoteDesktopWebRTCRedirectorService' { 'MsRdcWebRTCSvc.msi' }
            default { throw "Unexpected prerequisite inventory entry: $($record.name)" }
        }
        if ($record.path -cne "deployments/shared/artifacts/$expectedName") {
            throw "Unexpected prerequisite destination: $($record.path)"
        }
        $source = $sources.($record.name)
        if ($source.DownloadUrl -notmatch '^https://' -or $source.DestinationFileName -cne $expectedName) {
            throw "Invalid prerequisite source: $($record.name)"
        }
        $payload = Join-Path $workRoot $expectedName
        $response = Invoke-WebRequest -Uri $source.DownloadUrl -OutFile $payload -PassThru -TimeoutSec 300
        $file = Get-Item -LiteralPath $payload
        if ($file.Length -le 0 -or $file.Length -gt [math]::Min(25MB, $inventory.maximumPackageBytes)) {
            throw "Prerequisite size is outside the Git snapshot budget: $expectedName"
        }
        $signature = Get-AuthenticodeSignature -LiteralPath $payload
        if ($signature.Status -ne 'Valid' -or
            $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') {
            throw "Prerequisite is not validly signed by Microsoft: $expectedName"
        }
        $hash = (Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash
        if ($hash -eq $record.sha256) { continue }
        if ($expectedName.EndsWith('.msi')) {
            $installer = New-Object -ComObject WindowsInstaller.Installer
            $database = $installer.OpenDatabase($payload, 0)
            $view = $database.OpenView("SELECT ``Value`` FROM ``Property`` WHERE ``Property``='ProductVersion'")
            try { $view.Execute(); $version = $view.Fetch().StringData(1) }
            finally {
                $view.Close()
                foreach ($comObject in @($view, $database, $installer)) {
                    if ([Runtime.InteropServices.Marshal]::IsComObject($comObject)) {
                        $null = [Runtime.InteropServices.Marshal]::FinalReleaseComObject($comObject)
                    }
                }
            }
        }
        else { $version = $file.VersionInfo.FileVersion }
        $parsedVersion = $null
        if (-not [version]::TryParse(([string]$version).Trim(), [ref]$parsedVersion)) {
            throw "Missing or invalid installer version: $expectedName"
        }
        if ($parsedVersion -lt [version]$record.version) { throw "Refusing prerequisite version downgrade: $expectedName" }
        $record.version = $parsedVersion.ToString()
        $record.acquiredDate = [DateTime]::UtcNow.ToString('yyyy-MM-dd')
        $record.sourceUrl = $source.DownloadUrl
        $resolvedUri = $response.BaseResponse.RequestMessage.RequestUri
        $record.resolvedSourceUrl = if ($resolvedUri) { [string]$resolvedUri } else { $source.DownloadUrl }
        $record.lengthBytes = $file.Length
        $record.sha256 = $hash
        $record.signerSubject = $signature.SignerCertificate.Subject
        $record.signatureStatusAtAcquisition = [string]$signature.Status
        $record.redistributionReview = $ApprovalReference
        $updates.Add([pscustomobject]@{ Source = $payload; Destination = Join-Path $RepositoryRoot $record.path })
        $changedPackages++
    }
    $prerequisitesChanged = $changedPackages -gt 0
    $policyInventoryPath = Join-Path $RepositoryRoot 'customer-examples/artifacts/policy-packages.json'
    $policyInventory = $null
    $policyChanged = $false
    foreach ($packageName in @('AVD', 'Edge', 'Chrome', 'Office') | Where-Object { $_ -in $PackageNames }) {
        if (-not $policyInventory) { $policyInventory = Get-Content -LiteralPath $policyInventoryPath -Raw | ConvertFrom-Json }
        $legacyPath = switch ($packageName) {
            'AVD' { 'Configure-AVDSessionHostPolicy/AVDGPTemplate.cab' }
            'Edge' { 'Configure-EdgePolicy/MicrosoftEdgePolicyTemplates.cab' }
            'Chrome' { 'Configure-ChromePolicy/policy_templates.zip' }
            'Office' { 'Configure-Office365Policy/AdminTemplates_x64.exe' }
        }
        $expectedPath = "$(Split-Path $legacyPath -Parent)/AdminTemplates".Replace('\', '/')
        $acceptedPaths = @($expectedPath, $legacyPath)
        $records = @($policyInventory.packages | Where-Object path -CIn $acceptedPaths)
        if ($records.Count -ne 1) { throw "Expected exactly one policy inventory entry: $expectedPath" }
        $record = $records[0]
        $vendorHash = $null
        $upstreamVersion = $null
        switch ($packageName) {
            'AVD' {
                $commits = @(Invoke-RestMethod -Uri 'https://api.github.com/repos/Azure/RDS-Templates/commits?path=wvd-templates/wvd-grouppolicy-template/AVDGPTemplate.cab&per_page=1')
                $upstreamVersion = [string]$commits[0].sha
                if ($upstreamVersion -notmatch '^[0-9a-f]{40}$') { throw 'Cannot resolve a pinned AVD template commit.' }
                $sourceUrl = "https://raw.githubusercontent.com/Azure/RDS-Templates/$upstreamVersion/wvd-templates/wvd-grouppolicy-template/AVDGPTemplate.cab"
            }
            'Edge' {
                $products = Invoke-RestMethod -Uri 'https://edgeupdates.microsoft.com/api/products?view=enterprise'
                $stable = ($products | Where-Object Product -EQ Stable).Releases |
                    Where-Object { $_.Platform -eq 'Windows' -and $_.Architecture -eq 'x64' } |
                    Sort-Object { [version]$_.ProductVersion } -Descending | Select-Object -First 1
                $release = ($products | Where-Object Product -EQ Policy).Releases |
                    Where-Object ProductVersion -EQ $stable.ProductVersion | Select-Object -First 1
                if (-not $release) { throw 'No policy package matches the current stable Edge release.' }
                $artifact = @($release.Artifacts | Where-Object ArtifactName -EQ cab)
                if ($artifact.Count -ne 1 -or $artifact[0].HashAlgorithm -ne 'SHA256' -or
                    $artifact[0].Hash -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Missing unique Edge policy CAB artifact and valid SHA256 metadata.' }
                $sourceUrl = [string]$artifact[0].Location
                $vendorHash = [string]$artifact[0].Hash
                $upstreamVersion = [string]$release.ProductVersion
            }
            'Chrome' {
                $sourceUrl = 'https://dl.google.com/dl/edgedl/chrome/policy/policy_templates.zip'
            }
            'Office' {
                $page = Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/download/details.aspx?id=49030' -TimeoutSec 120
                $metadata = [regex]::Matches([string]$page.Content, '(?is)<script\b[^>]*>\s*window\.__DLCDetails__\s*=\s*(?<json>\{.*?\})\s*;?\s*</script>')
                if ($metadata.Count -ne 1) { throw 'Cannot resolve Office download metadata from the official details page.' }
                try { $details = $metadata[0].Groups['json'].Value | ConvertFrom-Json -ErrorAction Stop }
                catch { throw 'Cannot parse Office download metadata from the official details page.' }
                $downloads = @($details.dlcDetailsView.downloadFile | Where-Object {
                    $_.name -match '^admintemplates_x64_\d+[-_]\d+_en-us\.exe$' -and
                    $_.url -match ('^https://download\.microsoft\.com/.*/' + [regex]::Escape($_.name) + '$')
                })
                if ($downloads.Count -ne 1) { throw 'Cannot resolve one current Office x64 template installer from the official download metadata.' }
                $sourceUrl = [string]$downloads[0].url
                $null = $downloads[0].name -match '^admintemplates_x64_(\d+)[-_](\d+)_en-us\.exe$'
                $upstreamVersion = "$($Matches[1]).$($Matches[2])"
                if ($downloads[0].version -ne $upstreamVersion) { throw 'Office download metadata version does not match the installer filename.' }
            }
        }
        if ($sourceUrl -notmatch '^https://') { throw "Policy source must use HTTPS: $packageName" }
        if ($packageName -in @('Edge', 'Office') -and [version]$upstreamVersion -lt [version]$record.upstreamRevision) {
            throw "Refusing policy version downgrade: $packageName"
        }
        $payloadName = Split-Path $legacyPath -Leaf
        $payload = Join-Path $workRoot $payloadName
        Invoke-WebRequest -Uri $sourceUrl -OutFile $payload -TimeoutSec 300
        $file = Get-Item -LiteralPath $payload
        if ($file.Length -le 0 -or ($packageName -ne 'Chrome' -and $file.Length -gt [math]::Min(25MB, $policyInventory.maximumArchiveBytes))) {
            throw "Policy package is outside the Git snapshot budget: $packageName"
        }
        $hash = (Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash
        if ($vendorHash -and $hash -ne $vendorHash) { throw 'Edge policy SHA256 does not match the vendor metadata.' }
        if ($packageName -in @('Edge', 'Office')) {
            $signature = Get-AuthenticodeSignature -LiteralPath $payload
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') {
                throw "Policy package is not validly signed by Microsoft: $packageName"
            }
        }
        $snapshotPath = Join-Path $workRoot "$packageName-templates"
        if ($packageName -eq 'Chrome') {
            $archive = [IO.Compression.ZipFile]::OpenRead($payload)
            try {
                $versionEntry = $archive.GetEntry('VERSION')
                if (-not $versionEntry -or $versionEntry.Length -gt 4KB) { throw 'Missing or invalid upstream VERSION.' }
                $reader = [IO.StreamReader]::new($versionEntry.Open())
                try { $versionData = ConvertFrom-StringData -StringData $reader.ReadToEnd() }
                finally { $reader.Dispose() }
                $versionParts = foreach ($component in @('MAJOR', 'MINOR', 'BUILD', 'PATCH')) {
                    if ($versionData[$component] -notmatch '^\d+$') { throw "Invalid upstream VERSION component: $component" }
                    $versionData[$component]
                }
                $upstreamVersion = ([version]($versionParts -join '.')).ToString()
            }
            finally { $archive.Dispose() }
            if ([version]$upstreamVersion -lt [version]$record.upstreamRevision) { throw 'Refusing policy version downgrade: Chrome' }
            $snapshot = & (Join-Path $PSScriptRoot 'New-PolicyTemplateSnapshot.ps1') -SourceArchivePath $payload -OutputPath $snapshotPath -RequiredTemplates chrome.admx,google.admx -MaximumBytes $policyInventory.maximumArchiveBytes
        }
        $nativeChanged = $false
        if ($packageName -in @('Edge', 'Office')) {
            $sourceName = "${packageName}PolicyTemplates"
            $nativeFileName = if ($packageName -eq 'Office') { 'MicrosoftOfficeAdminTemplates_x64.exe' } else { $payloadName }
            $nativeDestination = Join-Path $RepositoryRoot "deployments/shared/artifacts/$nativeFileName"
            if (-not (Test-Path -LiteralPath $nativeDestination -PathType Leaf) -or
                (Get-FileHash -LiteralPath $nativeDestination -Algorithm SHA256).Hash -ne $hash) {
                $updates.Add([pscustomobject]@{ Source = $payload; Destination = $nativeDestination })
                $nativeChanged = $true
            }
            if ($sources.$sourceName.DestinationFileName -cne $nativeFileName) {
                throw "Unexpected native policy package filename: $sourceName"
            }
            if ($sources.$sourceName.DownloadUrl -cne $sourceUrl) {
                $sources.$sourceName.DownloadUrl = $sourceUrl
                $sourcesChanged = $true
                $nativeChanged = $true
            }
        }
        if ($hash -eq $record.sourceSha256 -and $record.layout -eq 'EnglishAdmxV1' -and
            ($packageName -notin @('Edge', 'Office') -or $sourceUrl -ceq $record.sourceUrl) -and
            ($packageName -ne 'Chrome' -or $snapshot.Sha256 -eq $record.sha256)) {
            if ($nativeChanged) { $changedPackages++ }
            continue
        }
        if ($packageName -eq 'Office') {
            $extractRoot = Join-Path $workRoot 'Office-source'
            $extraction = Start-Process -FilePath $payload -ArgumentList "/extract:`"$extractRoot`" /quiet" -Wait -PassThru
            if ($extraction.ExitCode -ne 0) { throw "Office template self-extraction failed with exit code $($extraction.ExitCode)." }
            $snapshot = & (Join-Path $PSScriptRoot 'New-PolicyTemplateSnapshot.ps1') -TemplateDirectory (Join-Path $extractRoot 'admx') -NoticeDirectory $extractRoot -OutputPath $snapshotPath -RequiredTemplates office16.admx,outlk16.admx -MaximumBytes $policyInventory.maximumArchiveBytes
        }
        elseif ($packageName -ne 'Chrome') {
            $zipPath = Join-Path $workRoot "$packageName.zip"
            $extraction = Start-Process -FilePath "$env:WINDIR/System32/expand.exe" -ArgumentList "`"$payload`" `"$zipPath`"" -Wait -PassThru -NoNewWindow
            if ($extraction.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $zipPath -PathType Leaf)) { throw "Cannot extract the $packageName policy CAB." }
            $required = if ($packageName -eq 'AVD') { 'terminalserver-avd.admx' } else { 'msedge.admx' }
            $snapshot = & (Join-Path $PSScriptRoot 'New-PolicyTemplateSnapshot.ps1') -SourceArchivePath $zipPath -OutputPath $snapshotPath -RequiredTemplates $required -MaximumBytes $policyInventory.maximumArchiveBytes
        }
        $record.path = $expectedPath
        $record.repackaged = $true
        foreach ($property in @{ sourceSha256 = $hash; sourceLength = $file.Length; files = $snapshot.Files; vendorNoticePaths = $snapshot.NoticePaths; layout = 'EnglishAdmxV1' }.GetEnumerator()) {
            $record | Add-Member -NotePropertyName $property.Key -NotePropertyValue $property.Value -Force
        }
        if ($packageName -eq 'AVD') {
            $licenseUrl = "https://raw.githubusercontent.com/Azure/RDS-Templates/$upstreamVersion/LICENSE"
            $notice = Join-Path $workRoot 'AVDGPTemplate.LICENSE.txt'
            Invoke-WebRequest -Uri $licenseUrl -OutFile $notice -TimeoutSec 120
            if ((Get-Content $notice -Raw) -notmatch 'MIT License') { throw 'AVD upstream license changed; manual review is required.' }
            $record.licenseUrl = $licenseUrl
        }
        elseif ($packageName -eq 'Chrome') {
            $notice = Join-Path $workRoot 'Chrome.NOTICE.txt'
            @(
                'Google Chrome Windows administrative policy templates'
                "Version: $upstreamVersion"
                "Source: $sourceUrl"
                "Source SHA-256: $hash"
                "File manifest SHA-256: $($snapshot.Sha256)"
                ("Retained vendor notices: $(@($snapshot.NoticePaths) -join ', ')").TrimEnd()
                'Windows ADMX and matching English (en-us) ADML are retained without changing file contents.'
                'Other languages, platforms, browser binaries, and general documentation are omitted.'
                'If no vendor notice is listed, the upstream ZIP supplied no separately named notice file.'
                "Publisher terms: $($record.licenseUrl)"
                "Redistribution/repackaging approval record: $ApprovalReference"
                'This provenance notice and the workflow approval do not grant any additional license.'
            ) | Set-Content -LiteralPath $notice -Encoding utf8
        }
        else {
            $notice = Join-Path $workRoot "$packageName.NOTICE.txt"
            @("Microsoft $packageName administrative templates", "Version: $upstreamVersion", "Source: $sourceUrl",
                "Source SHA-256: $hash", "File manifest SHA-256: $($snapshot.Sha256)",
                "Publisher terms: $($record.licenseUrl)", "Redistribution approval record: $ApprovalReference",
                'Only ADMX, matching English ADML, and supplied vendor notices are retained unchanged.',
                'This provenance notice does not grant additional license rights.') |
                Set-Content -LiteralPath $notice -Encoding ascii
        }
        $record.sourceUrl = $sourceUrl
        $record.upstreamRevision = $upstreamVersion
        $record.acquiredOn = [DateTime]::UtcNow.ToString('yyyy-MM-dd')
        $record.length = $snapshot.Length
        $record.sha256 = $snapshot.Sha256
        $record | Add-Member -NotePropertyName redistributionApproval -NotePropertyValue $ApprovalReference -Force
        $updates.Add([pscustomobject]@{ Source = $snapshotPath; Destination = Join-Path $RepositoryRoot "customer-examples/artifacts/$expectedPath" })
        $expectedNotice = switch ($packageName) {
            'AVD' { 'Configure-AVDSessionHostPolicy/AVDGPTemplate.LICENSE.txt' }
            'Edge' { 'Configure-EdgePolicy/MicrosoftEdgePolicyTemplates.NOTICE.txt' }
            'Chrome' { 'Configure-ChromePolicy/ChromePolicyTemplates.NOTICE.txt' }
            'Office' { 'Configure-Office365Policy/AdminTemplates.NOTICE.txt' }
        }
        if ($record.noticePath -cne $expectedNotice) { throw "Unexpected notice path: $($record.noticePath)" }
        $updates.Add([pscustomobject]@{ Source = $notice; Destination = Join-Path $RepositoryRoot "customer-examples/artifacts/$expectedNotice" })
        $changedPackages++
        $policyChanged = $true
    }
    foreach ($update in $updates) {
        if (Test-Path -LiteralPath $update.Source -PathType Container) {
            if (Test-Path -LiteralPath $update.Destination) { Remove-Item -LiteralPath $update.Destination -Recurse -Force }
            Copy-Item -LiteralPath $update.Source -Destination $update.Destination -Recurse -Force
        }
        else { Copy-Item -LiteralPath $update.Source -Destination $update.Destination -Force }
    }
    if ($prerequisitesChanged) { $inventory | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $inventoryPath -Encoding utf8 }
    if ($policyChanged) { $policyInventory | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $policyInventoryPath -Encoding utf8 }
    if ($sourcesChanged) { $sources | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $RepositoryRoot 'deployments/shared/data/public.downloads.parameters.json') -Encoding utf8 }
    [pscustomobject]@{ ChangedPackages = $changedPackages; CheckedUtc = [DateTimeOffset]::UtcNow.ToString('o') }
}
finally { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue }