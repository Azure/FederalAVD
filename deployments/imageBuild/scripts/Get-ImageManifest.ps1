param(
    [string]$ReportBlobUri = '',
    [string]$UserAssignedIdentityClientId = '',
    [string]$APIVersion = '2018-02-01',
    [string]$BlobStorageSuffix = ''
)

$ErrorActionPreference = 'Stop'
$Name = 'Image-Manifest'
$LogFile = "$env:SystemRoot\Logs\$Name.log"

function Write-Log {
    param([string]$Message)
    $Entry = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')] $Message"
    Add-Content -Path $LogFile -Value $Entry -ErrorAction SilentlyContinue
    Write-Output $Entry
}

function Read-LocalRegistryPolicy {
    param([Parameter(Mandatory = $true)][string]$Path)

    $entries = [Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return ,$entries.ToArray() }

    $raw = [IO.File]::ReadAllBytes($Path)
    if ($raw.Length -lt 8 -or [Text.Encoding]::ASCII.GetString($raw, 0, 4) -ne 'PReg' -or
        [BitConverter]::ToUInt32($raw, 4) -ne 1) {
        throw "Invalid Registry.pol header: $Path"
    }
    $position = 8
    while ($position -lt $raw.Length) {
        if ($position + 1 -ge $raw.Length -or $raw[$position] -ne 0x5B -or $raw[$position + 1] -ne 0) {
            throw "Invalid Registry.pol record: $Path"
        }
        $position += 2
        $strings = @()
        for ($field = 0; $field -lt 2; $field++) {
            $start = $position
            while ($position + 1 -lt $raw.Length -and ($raw[$position] -ne 0 -or $raw[$position + 1] -ne 0)) {
                $position += 2
            }
            if ($position + 3 -ge $raw.Length -or $raw[$position + 2] -ne 0x3B -or $raw[$position + 3] -ne 0) {
                throw "Invalid Registry.pol string delimiter: $Path"
            }
            $strings += [Text.Encoding]::Unicode.GetString($raw, $start, $position - $start)
            $position += 4
        }
        if ($position + 11 -ge $raw.Length -or $raw[$position + 4] -ne 0x3B -or $raw[$position + 5] -ne 0 -or
            $raw[$position + 10] -ne 0x3B -or $raw[$position + 11] -ne 0) {
            throw "Invalid Registry.pol type or size: $Path"
        }
        $type = [BitConverter]::ToUInt32($raw, $position)
        $size = [BitConverter]::ToUInt32($raw, $position + 6)
        $position += 12
        if ([long]$position + $size + 2 -gt $raw.Length -or $raw[$position + $size] -ne 0x5D -or
            $raw[$position + $size + 1] -ne 0) {
            throw "Invalid Registry.pol data: $Path"
        }
        $data = [byte[]]::new($size)
        if ($size -gt 0) { [Array]::Copy($raw, $position, $data, 0, $size) }
        $position += [int]$size + 2
        $entries.Add([pscustomobject]@{ Key = $strings[0]; Name = $strings[1]; Type = $type; Data = $data })
    }
    return ,$entries.ToArray()
}

function ConvertTo-LocalPolicyCsv {
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Entries, [string]$Scope)

    $types = @{ 0 = 'REG_NONE'; 1 = 'REG_SZ'; 2 = 'REG_EXPAND_SZ'; 3 = 'REG_BINARY'; 4 = 'REG_DWORD'; 5 = 'REG_DWORD_BIG_ENDIAN'; 7 = 'REG_MULTI_SZ'; 11 = 'REG_QWORD' }
    $rows = [Collections.Generic.List[object]]::new()
    foreach ($entry in $Entries) {
        if ($entry.Name -in @('**DeleteValues', '**DeleteKeys', '**DelVals.') -or
            $entry.Name.StartsWith('**Del.', [StringComparison]::OrdinalIgnoreCase)) { continue }
        $typeName = if ($types.ContainsKey([int]$entry.Type)) { $types[[int]$entry.Type] } else { "TYPE_$($entry.Type)" }
        $value = if ($entry.Type -eq 4 -and $entry.Data.Length -eq 4) {
            [string][BitConverter]::ToUInt32($entry.Data, 0)
        } elseif ($entry.Type -eq 11 -and $entry.Data.Length -eq 8) {
            [string][BitConverter]::ToUInt64($entry.Data, 0)
        } elseif ($entry.Type -in @(1, 2) -and $entry.Data.Length % 2 -eq 0) {
            [Text.Encoding]::Unicode.GetString([byte[]]$entry.Data).TrimEnd([char]0)
        } elseif ($entry.Type -eq 7 -and $entry.Data.Length % 2 -eq 0) {
            $strings = [Text.Encoding]::Unicode.GetString([byte[]]$entry.Data).TrimEnd([char]0).Split([char]0)
            ConvertTo-Json -InputObject @($strings) -Compress
        }
        else { '0x' + [BitConverter]::ToString([byte[]]$entry.Data).Replace('-', '') }
        $name = if ($entry.Name) { [string]$entry.Name } else { '(Default)' }
        $rows.Add([pscustomobject]@{ Path = [string]$entry.Key; ValueName = $name; Value = $value; Type = $typeName })
    }
    if ($rows.Count -eq 0) { return '"Path","ValueName","Value","Type"' + "`r`n" }
    return (($rows | ConvertTo-Csv) -join "`r`n") + "`r`n"
}

function Export-LocalPolicyEvidence {
    param(
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [string]$GroupPolicyRoot = "$env:SystemRoot\System32\GroupPolicy"
    )

    $exports = @(
        @{ Name = 'Machine'; File = 'Machine-RegistryPolicy.csv' },
        @{ Name = 'User'; File = 'User-RegistryPolicy.csv' },
        @{ Name = 'Security'; File = 'SecurityPolicy.inf' },
        @{ Name = 'Audit'; File = 'AuditPolicy.csv' }
    )
    $status = [Collections.Generic.List[string]]::new()
    $status.Add('Machine and user files contain configured local Registry.pol instructions, not effective policy.')
    $status.Add('SecurityPolicy.inf is a secedit merged security database export; AuditPolicy.csv is an auditpol backup.')
    foreach ($export in $exports) {
        $exportPath = Join-Path $DestinationDirectory $export.File
        $logPath = Join-Path $DestinationDirectory 'secedit.log'
        try {
            $result = 'collected.'
            if ($export.Name -in @('Machine', 'User')) {
                $policyPath = Join-Path $GroupPolicyRoot "$($export.Name)\Registry.pol"
                if (Test-Path -LiteralPath $policyPath -PathType Leaf) {
                    $entries = Read-LocalRegistryPolicy -Path $policyPath
                    $content = ConvertTo-LocalPolicyCsv -Entries $entries -Scope $export.Name
                    $result = 'collected.'
                }
                else {
                    $content = "Path,ValueName,Value,Type`r`n"
                    $result = 'Registry.pol not present.'
                }
                [IO.File]::WriteAllText($exportPath, $content, [Text.UTF8Encoding]::new($true))
            }
            elseif ($export.Name -eq 'Security') {
                & secedit.exe /export /mergedpolicy /cfg $exportPath /log $logPath /quiet 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "secedit exited with code $LASTEXITCODE." }
            }
            else {
                & auditpol.exe /backup "/file:$exportPath" 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "auditpol exited with code $LASTEXITCODE." }
            }
            if (-not (Test-Path -LiteralPath $exportPath -PathType Leaf) -or
                (Get-Item -LiteralPath $exportPath).Length -eq 0) {
                throw 'The export was not created or was empty.'
            }
            $status.Add("$($export.Name): $result")
        }
        catch {
            $reason = $_.Exception.Message
            Remove-Item -LiteralPath $exportPath -Force -ErrorAction SilentlyContinue
            $status.Add("$($export.Name): FAILED - $reason")
            Write-Log "WARNING: Group Policy $($export.Name) evidence failed: $reason"
        }
        finally {
            Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
        }
    }
    [IO.File]::WriteAllLines((Join-Path $DestinationDirectory 'CollectionStatus.txt'), $status, [Text.UTF8Encoding]::new($true))
}

function Invoke-PolicyDiagnostics {
    param(
        [string]$ReportBlobUri,
        [string]$IdentityClientId,
        [string]$IdentityApiVersion,
        [string]$BlobSuffix
    )

    $collectionPath = Join-Path ([IO.Path]::GetTempPath()) ("FederalAVD-PolicyEvidence-" + [guid]::NewGuid().ToString('N'))
    $reportPath = "$collectionPath.zip"
    $token = $null
    try {
        $source = [uri]$ReportBlobUri
        if ($source.Scheme -ne 'https' -or -not $source.IsDefaultPort -or $source.UserInfo -or $source.Query -or $source.Fragment -or
            -not $source.Host.EndsWith(".$BlobSuffix", [StringComparison]::OrdinalIgnoreCase) -or $source.Segments.Count -lt 3 -or
            -not $source.AbsolutePath.EndsWith('.zip', [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Group Policy report destination must be an HTTPS blob storage ZIP URI in the configured cloud.'
        }

        [void][IO.Directory]::CreateDirectory($collectionPath)
        Export-LocalPolicyEvidence -DestinationDirectory $collectionPath
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($collectionPath, $reportPath)

        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $resource = [uri]::EscapeDataString($source.GetLeftPart([System.UriPartial]::Authority) + '/')
        $identity = [uri]::EscapeDataString($IdentityClientId)
        $tokenUri = "http://169.254.169.254/metadata/identity/oauth2/token?api-version=$IdentityApiVersion&resource=$resource&client_id=$identity"
        $token = Invoke-RestMethod -Uri $tokenUri -Headers @{ Metadata = 'true' } -TimeoutSec 30
        if ([string]::IsNullOrWhiteSpace($token.access_token)) { throw 'Managed identity returned an empty access token.' }
        $headers = @{
            Authorization = "Bearer $($token.access_token)"
            'x-ms-version' = '2017-11-09'
            'x-ms-date' = [DateTime]::UtcNow.ToString('R')
            'x-ms-blob-type' = 'BlockBlob'
        }
        Invoke-WebRequest -Uri $ReportBlobUri -Method Put -Headers $headers -InFile $reportPath `
            -ContentType 'application/zip' -UseBasicParsing -TimeoutSec 120 -MaximumRedirection 0 | Out-Null
        Write-Log "Group Policy evidence uploaded: $($source.GetLeftPart([System.UriPartial]::Path))."
    }
    catch {
        $reason = $_.Exception.Message
        if ($token -and $token.access_token) { $reason = $reason.Replace($token.access_token, '[redacted]') }
        Write-Log "WARNING: Group Policy report collection or upload failed: $reason"
    }
    finally {
        Remove-Item -LiteralPath $reportPath -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $collectionPath) {
            Remove-Item -LiteralPath $collectionPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

try {
    Write-Log "Starting '$Name' script."

    $Sep = '=' * 80

    # OS version
    Write-Log $Sep
    Write-Log 'OPERATING SYSTEM'
    Write-Log $Sep
    $os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    Write-Log "ProductName:    $($os.ProductName)"
    Write-Log "Edition:        $($os.EditionID)"
    Write-Log "DisplayVersion: $($os.DisplayVersion)"
    Write-Log "Build:          $($os.CurrentBuildNumber).$($os.UBR)"
    if ($os.InstallDate) {
        $installDate = [DateTimeOffset]::FromUnixTimeSeconds([long]$os.InstallDate).UtcDateTime.ToString('yyyy-MM-dd HH:mm:ss UTC')
        Write-Log "InstallDate:    $installDate"
    }

    # Installed applications (registry-based; avoids Win32_Product which triggers MSI repair)
    Write-Log $Sep
    $regPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $apps = Get-ItemProperty -Path $regPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and $_.DisplayName.Trim() -ne '' } |
        Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
    Write-Log "INSTALLED APPLICATIONS ($($apps.Count) found)"
    Write-Log $Sep
    Write-Log ('{0,-60} {1,-25} {2}' -f 'Name', 'Version', 'Publisher')
    Write-Log ('-' * 110)
    foreach ($app in $apps) {
        Write-Log ('{0,-60} {1,-25} {2}' -f $app.DisplayName, $app.DisplayVersion, $app.Publisher)
    }

    # Windows hotfixes / patches
    Write-Log $Sep
    $hotfixes = Get-HotFix -ErrorAction SilentlyContinue |
        Select-Object HotFixID, Description, InstalledOn |
        Sort-Object InstalledOn
    Write-Log "WINDOWS HOTFIXES ($($hotfixes.Count) found)"
    Write-Log $Sep
    Write-Log ('{0,-15} {1,-40} {2}' -f 'HotFixID', 'Description', 'InstalledOn')
    Write-Log ('-' * 80)
    foreach ($hf in $hotfixes) {
        Write-Log ('{0,-15} {1,-40} {2}' -f $hf.HotFixID, $hf.Description, $hf.InstalledOn)
    }

    if (-not [string]::IsNullOrWhiteSpace($ReportBlobUri) -and
        -not [string]::IsNullOrWhiteSpace($UserAssignedIdentityClientId) -and
        -not [string]::IsNullOrWhiteSpace($BlobStorageSuffix)) {
        Invoke-PolicyDiagnostics -ReportBlobUri $ReportBlobUri -IdentityClientId $UserAssignedIdentityClientId `
            -IdentityApiVersion $APIVersion -BlobSuffix $BlobStorageSuffix
    }

    Write-Log $Sep
    Write-Log "Completed '$Name' script."
}
catch {
    Write-Log "FATAL: $($_.Exception.GetType().FullName): $($_.Exception.Message)"
    If ($_.Exception.InnerException) { Write-Log "Inner exception: $($_.Exception.InnerException.Message)" }
    Write-Log $_.ScriptStackTrace
    Exit 1
}
