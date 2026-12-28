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

function Invoke-PolicyDiagnostics {
    param(
        [string]$ReportBlobUri,
        [string]$IdentityClientId,
        [string]$IdentityApiVersion,
        [string]$BlobSuffix
    )

    $refreshSucceeded = $false
    try {
        Write-Log 'Refreshing Group Policy before image capture.'
        & gpupdate.exe /force /wait:-1 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "gpupdate exited with code $LASTEXITCODE." }
        $refreshSucceeded = $true
        Write-Log 'Group Policy refresh completed.'
    }
    catch {
        Write-Log "WARNING: Group Policy refresh failed: $($_.Exception.Message)"
    }

    $reportPath = Join-Path ([IO.Path]::GetTempPath()) ("FederalAVD-GPResult-" + [guid]::NewGuid().ToString('N') + '.html')
    $token = $null
    try {
        $source = [uri]$ReportBlobUri
        if ($source.Scheme -ne 'https' -or -not $source.IsDefaultPort -or $source.UserInfo -or $source.Query -or $source.Fragment -or
            -not $source.Host.EndsWith(".$BlobSuffix", [StringComparison]::OrdinalIgnoreCase) -or $source.Segments.Count -lt 3) {
            throw 'Group Policy report destination must be an HTTPS blob storage URI in the configured cloud.'
        }
        if (-not $refreshSucceeded) { Write-Log 'WARNING: The Group Policy report may be stale because refresh failed.' }
        & gpresult.exe /scope computer /h $reportPath /f 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $reportPath -PathType Leaf)) {
            throw "gpresult failed with exit code $LASTEXITCODE."
        }
        if ((Get-Item -LiteralPath $reportPath).Length -eq 0) { throw 'gpresult produced an empty report.' }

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
            -ContentType 'text/html' -UseBasicParsing -TimeoutSec 120 -MaximumRedirection 0 | Out-Null
        Write-Log "Group Policy report uploaded: $($source.GetLeftPart([System.UriPartial]::Path))."
    }
    catch {
        $reason = $_.Exception.Message
        if ($token -and $token.access_token) { $reason = $reason.Replace($token.access_token, '[redacted]') }
        Write-Log "WARNING: Group Policy report collection or upload failed: $reason"
    }
    finally {
        Remove-Item -LiteralPath $reportPath -Force -ErrorAction SilentlyContinue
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
