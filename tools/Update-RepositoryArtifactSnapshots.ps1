#requires -Version 7.2
[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$ApprovalReference,

    [ValidateSet('AVD', 'Edge', 'Office', 'VisualStudioRedistributables', 'RemoteDesktopWebRTCRedirectorService')]
    [string[]]$PackageNames = @('AVD', 'Edge', 'Office', 'VisualStudioRedistributables', 'RemoteDesktopWebRTCRedirectorService')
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
    foreach ($packageName in @('AVD', 'Edge', 'Office') | Where-Object { $_ -in $PackageNames }) {
        if (-not $policyInventory) { $policyInventory = Get-Content -LiteralPath $policyInventoryPath -Raw | ConvertFrom-Json }
        $expectedPath = switch ($packageName) {
            'AVD' { 'Configure-AVDSessionHostPolicy/AVDGPTemplate.cab' }
            'Edge' { 'Configure-EdgePolicy/MicrosoftEdgePolicyTemplates.cab' }
            'Office' { 'Configure-Office365Policy/AdminTemplates_x64.exe' }
        }
        $records = @($policyInventory.packages | Where-Object path -CEQ $expectedPath)
        if ($records.Count -ne 1) { throw "Expected exactly one policy inventory entry: $expectedPath" }
        $record = $records[0]
        $vendorHash = $null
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
            'Office' {
                $page = Invoke-WebRequest -Uri 'https://www.microsoft.com/en-us/download/confirmation.aspx?id=49030' -TimeoutSec 120
                $links = @($page.Links.href | Where-Object { $_ -match '^https://download\.microsoft\.com/.*/admintemplates_x64_\d+-\d+_en-us\.exe$' } | Select-Object -Unique)
                if ($links.Count -ne 1) { throw 'Cannot resolve one current Office x64 template installer from the official download page.' }
                $sourceUrl = [string]$links[0]
                $null = $sourceUrl -match 'admintemplates_x64_(\d+)-(\d+)_en-us\.exe$'
                $upstreamVersion = "$($Matches[1]).$($Matches[2])"
            }
        }
        if ($sourceUrl -notmatch '^https://') { throw "Policy source must use HTTPS: $packageName" }
        if ($packageName -ne 'AVD' -and [version]$upstreamVersion -lt [version]$record.upstreamRevision) {
            throw "Refusing policy version downgrade: $packageName"
        }
        $payload = Join-Path $workRoot (Split-Path $expectedPath -Leaf)
        Invoke-WebRequest -Uri $sourceUrl -OutFile $payload -TimeoutSec 300
        $file = Get-Item -LiteralPath $payload
        if ($file.Length -le 0 -or $file.Length -gt [math]::Min(25MB, $policyInventory.maximumArchiveBytes)) {
            throw "Policy package is outside the Git snapshot budget: $packageName"
        }
        $hash = (Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash
        if ($vendorHash -and $hash -ne $vendorHash) { throw 'Edge policy SHA256 does not match the vendor metadata.' }
        if ($packageName -ne 'AVD') {
            $signature = Get-AuthenticodeSignature -LiteralPath $payload
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') {
                throw "Policy package is not validly signed by Microsoft: $packageName"
            }
        }
        if ($hash -eq $record.sha256) { continue }
        if ($packageName -eq 'AVD') {
            $licenseUrl = "https://raw.githubusercontent.com/Azure/RDS-Templates/$upstreamVersion/LICENSE"
            $notice = Join-Path $workRoot 'AVDGPTemplate.LICENSE.txt'
            Invoke-WebRequest -Uri $licenseUrl -OutFile $notice -TimeoutSec 120
            if ((Get-Content $notice -Raw) -notmatch 'MIT License') { throw 'AVD upstream license changed; manual review is required.' }
            $record.licenseUrl = $licenseUrl
        }
        elseif ($packageName -eq 'Office') {
            $sevenZip = Get-Command 7z.exe -ErrorAction Stop
            $extractRoot = Join-Path $workRoot 'office-license'
            & $sevenZip.Source x '-y' "-o$extractRoot" $payload | Out-Null
            if ($LASTEXITCODE -ne 0) { throw 'Cannot extract the Office template license without executing the installer.' }
            $licenses = @(Get-ChildItem -LiteralPath $extractRoot -Recurse -File |
                Where-Object Name -Match '^(license|eula)\.(txt|rtf)$')
            $english = @($licenses | Where-Object FullName -Match '[\\/](en-us|1033)[\\/]')
            if ($english.Count -eq 1) { $licenses = $english }
            if ($licenses.Count -ne 1 -or (Get-Content $licenses[0].FullName -Raw) -notmatch 'Microsoft') {
                throw 'Cannot identify one Office vendor license; manual license review is required.'
            }
            $notice = $licenses[0].FullName
        }
        else {
            $notice = Join-Path $workRoot "$packageName.NOTICE.txt"
            @("Microsoft $packageName administrative templates", "Version: $upstreamVersion", "Source: $sourceUrl",
                "SHA-256: $hash", "Publisher terms: $($record.licenseUrl)", "Redistribution approval record: $ApprovalReference",
                'Original package and embedded terms are retained unchanged. No additional license rights are granted.') |
                Set-Content -LiteralPath $notice -Encoding ascii
        }
        $record.sourceUrl = $sourceUrl
        $record.upstreamRevision = $upstreamVersion
        $record.acquiredOn = [DateTime]::UtcNow.ToString('yyyy-MM-dd')
        $record.length = $file.Length
        $record.sha256 = $hash
        $record | Add-Member -NotePropertyName redistributionApproval -NotePropertyValue $ApprovalReference -Force
        $updates.Add([pscustomobject]@{ Source = $payload; Destination = Join-Path $RepositoryRoot "customer-examples/artifacts/$expectedPath" })
        $expectedNotice = switch ($packageName) {
            'AVD' { 'Configure-AVDSessionHostPolicy/AVDGPTemplate.LICENSE.txt' }
            'Edge' { 'Configure-EdgePolicy/MicrosoftEdgePolicyTemplates.NOTICE.txt' }
            'Office' { 'Configure-Office365Policy/AdminTemplates.LICENSE.txt' }
        }
        if ($record.noticePath -cne $expectedNotice) { throw "Unexpected notice path: $($record.noticePath)" }
        $updates.Add([pscustomobject]@{ Source = $notice; Destination = Join-Path $RepositoryRoot "customer-examples/artifacts/$expectedNotice" })
        $changedPackages++
        $policyChanged = $true
    }
    foreach ($update in $updates) { Copy-Item -LiteralPath $update.Source -Destination $update.Destination -Force }
    if ($prerequisitesChanged) { $inventory | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $inventoryPath -Encoding utf8 }
    if ($policyChanged) { $policyInventory | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $policyInventoryPath -Encoding utf8 }
    [pscustomobject]@{ ChangedPackages = $changedPackages; CheckedUtc = [DateTimeOffset]::UtcNow.ToString('o') }
}
finally { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue }