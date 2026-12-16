param(
    [string]$APIVersion,
    [string]$BlobStorageSuffix,
    [string]$BuildDir = '',
    [string]$UserAssignedIdentityClientId = '',
    [string]$TeamsCloudType,
    [string]$Uris,
    [string]$DestFileNames,
    [ValidateSet('true', 'false')]
    [string]$RequireWebRtc = 'false'
)

$ErrorActionPreference = 'Stop'

$SoftwareName = 'Teams'
$LogFile = "$env:SystemRoot\Logs\Install-$SoftwareName.log"

function Write-Log {
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [AllowEmptyString()]
        [string]$Message
    )
    $Entry = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')] $Message"
    Add-Content -Path $LogFile -Value $Entry -ErrorAction SilentlyContinue
    Write-Output $Entry
}

function Get-TeamsPrerequisiteVersion {
    param([ValidateSet('WebView2', 'VC++', 'WebRTC')][string]$Name)

    $versions = @()
    switch ($Name) {
        'WebView2' {
            foreach ($path in @(
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
                'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
            )) {
                $registration = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
                $version = $null
                if ([version]::TryParse([string]$registration.pv, [ref]$version) -and $version -gt [version]'0.0.0.0') {
                    $versions += $version
                }
            }
        }
        'VC++' {
            foreach ($path in @(
                'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\x64'
            )) {
                $registration = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
                $version = $null
                if ($registration.Installed -eq 1 -and
                    [version]::TryParse(([string]$registration.Version).TrimStart('v', 'V'), [ref]$version) -and
                    $version.Major -eq 14) {
                    $versions += $version
                }
            }
        }
        'WebRTC' {
            foreach ($path in @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
            )) {
                foreach ($registration in Get-ItemProperty -Path $path -ErrorAction SilentlyContinue) {
                    $version = $null
                    if ($registration.DisplayName -eq 'Remote Desktop WebRTC Redirector Service' -and
                        [version]::TryParse([string]$registration.DisplayVersion, [ref]$version) -and
                        $version -ge [version]'1.54.2408.19001') {
                        $versions += $version
                    }
                }
            }
        }
    }
    $versions | Sort-Object -Descending | Select-Object -First 1
}

function Install-TeamsPrerequisites {
    param([hashtable[]]$Prerequisites)

    foreach ($prerequisite in $Prerequisites) {
        $installedVersion = Get-TeamsPrerequisiteVersion -Name $prerequisite.Name
        if ($installedVersion) {
            Write-Log "Reusing machine-wide $($prerequisite.Name) version $installedVersion."
            continue
        }
        $payloadPath = $prerequisite.Path
        if ([string]::IsNullOrWhiteSpace($payloadPath) -or -not (Test-Path -LiteralPath $payloadPath -PathType Leaf)) {
            $message = "$($prerequisite.Name) is not installed at the required baseline and no installer payload is available."
            if ($prerequisite.Required) { throw $message }
            Write-Log "WARNING: $message WebRTC optimization will not be available; use a supported SlimCore endpoint."
            continue
        }
        try {
            Write-Log "Installing $($prerequisite.Name) from '$payloadPath'."
            if ($prerequisite.Name -eq 'WebRTC') {
                $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$payloadPath`" /quiet /norestart" -Wait -PassThru
            }
            else {
                $process = Start-Process -FilePath $payloadPath -ArgumentList $prerequisite.Arguments -Wait -PassThru
            }
            if ($process.ExitCode -notin @(0, 3010)) {
                throw "$($prerequisite.Name) installer failed with exit code $($process.ExitCode)."
            }
            $installedVersion = Get-TeamsPrerequisiteVersion -Name $prerequisite.Name
            if (-not $installedVersion) {
                throw "$($prerequisite.Name) was not detected at the required baseline after installation."
            }
            Write-Log "Installed $($prerequisite.Name) version $installedVersion. Exit code: $($process.ExitCode)."
        }
        catch {
            if ($prerequisite.Required) { throw }
            Write-Log "WARNING: Optional WebRTC installation failed: $($_.Exception.Message)"
        }
    }
}

try {
    Write-Log ($PSBoundParameters | Format-Table -AutoSize | Out-String)
    If ($null -ne $BuildDir -and $BuildDir -ne '') {
        $TempDir = Join-Path $BuildDir -ChildPath $SoftwareName
    }
    Else {
        $TempDir = Join-Path $Env:TEMP -ChildPath $SoftwareName
    }
    New-Item -Path $TempDir -ItemType Directory -Force | Out-Null  

    [array]$Uris = $Uris.Replace('\"', '"') | ConvertFrom-Json
    Write-Log "Uris:"
    ForEach ($Uri in $Uris) {
        Write-Log " $Uri"
    }
    [array]$DestFileNames = $DestFileNames.Replace('\"', '"') | ConvertFrom-Json
    if ($Uris.Count -lt 2 -or $Uris.Count -ne $DestFileNames.Count) {
        throw 'Teams requires matching URI and filename arrays with bootstrapper and MSIX entries first.'
    }
    Write-Log "DestFileNames:"
    ForEach ($DestFileName in $DestFileNames) {
        Write-Log " $DestFileName"
    }
    $prerequisites = @(
        @{ Name = 'WebView2'; Index = 2; Required = $true; Arguments = '/silent /install'; Path = '' },
        @{ Name = 'VC++'; Index = 3; Required = $true; Arguments = '/install /quiet /norestart'; Path = '' },
        @{ Name = 'WebRTC'; Index = 4; Required = [bool]::Parse($RequireWebRtc); Arguments = ''; Path = '' }
    )
    foreach ($prerequisite in $prerequisites) {
        if ($prerequisite.Index -lt $DestFileNames.Count) {
            $prerequisite.Path = Join-Path $TempDir $DestFileNames[$prerequisite.Index]
        }
    }
    # Force TLS 1.2  -  fresh marketplace images default to TLS 1.0/1.1 which Azure Storage rejects.
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    For ($i = 0; $i -lt $Uris.Length; $i++) {
        $prerequisite = $prerequisites | Where-Object Index -EQ $i
        if ($prerequisite -and (Get-TeamsPrerequisiteVersion -Name $prerequisite.Name)) {
            Write-Log "Skipping '$($DestFileNames[$i])' download; machine-wide $($prerequisite.Name) is already installed."
            continue
        }
        $WebClient = New-Object System.Net.WebClient
        $Uri = $Uris[$i]
        $DestFileName = $DestFileNames[$i]
        $DestFile = Join-Path -Path $TempDir -ChildPath $DestFileName
        try {
            if ([string]::IsNullOrWhiteSpace($Uri)) {
                throw "No source was provided for '$DestFileName'."
            }
            if ($BlobStorageSuffix -and ([uri]$Uri).Host.EndsWith(".$BlobStorageSuffix")) {
                $StorageEndpoint = ([uri]$Uri).GetLeftPart([System.UriPartial]::Authority) + '/'
                $TokenUri = "http://169.254.169.254/metadata/identity/oauth2/token?api-version=$APIVersion&resource=$StorageEndpoint&client_id=$UserAssignedIdentityClientId"
                $AccessToken = ((Invoke-WebRequest -Headers @{Metadata = $true } -Uri $TokenUri -UseBasicParsing).Content | ConvertFrom-Json).access_token
                $WebClient.Headers.Add('x-ms-version', '2017-11-09')
                $WebClient.Headers.Add('Authorization', "Bearer $AccessToken")
            }
            Write-Log "Downloading '$Uri' to '$DestFile'."
            $WebClient.DownloadFile($Uri, $DestFile)
            if ((Get-Item -LiteralPath $DestFile).Length -eq 0) {
                throw "Downloaded file '$DestFileName' is empty."
            }
            Unblock-File -LiteralPath $DestFile
        }
        catch {
            Remove-Item -LiteralPath $DestFile -Force -ErrorAction SilentlyContinue
            if ($i -lt 2) { throw }
            Write-Log "WARNING: Prerequisite payload '$DestFileName' is unavailable: $($_.Exception.Message). Installed components will be checked."
        }
        finally {
            $WebClient.Dispose()
        }
    }
    $BootStrapperFile = Join-Path -Path $TempDir -ChildPath $DestFileNames[0]
    $MSIXFile = Join-Path -Path $TempDir -ChildPath $DestFileNames[1]
    Install-TeamsPrerequisites -Prerequisites $prerequisites

    # Enable media optimizations for Team
    New-Item -Path "HKLM:\SOFTWARE\Microsoft\Teams" -Force | Out-Null
    New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Teams" -Name IsWVDEnvironment -PropertyType DWORD -Value 1 -Force | Out-Null

    Write-Log "Starting Teams installation."
    $TeamsInstall = Start-Process -FilePath "$BootStrapperFile" -ArgumentList "-p -o `"$MSIXFile`"" -Wait -PassThru
    If ($($TeamsInstall.ExitCode) -eq 0) {
        # Get Version of currently installed new Teams Package
        $TeamsVersion = (Get-AppxPackage -Name MSTeams).Version
        Write-Log "Installed Teams Version $TeamsVersion successfully."
    }
    Else {
        throw "Teams installation failed with exit code $($TeamsInstall.ExitCode)"
    }

    Switch ($TeamsCloudType) {
        "GCC" {
            $CloudType = 2
        }
        "GCCH" {
            $CloudType = 3
        }
        "DoD" {
            $CloudType = 4
        }
        "GovSecret" {
            $CloudType = 5
        }
        "GovTopSecret" {
            $CloudType = 6
        }
        "Gallatin" {
            $CloudType = 7
        }
    }
    If ($CloudType) {
        $null = Start-Process -FilePath reg.exe -ArgumentList "LOAD HKLM\Default $env:SystemDrive\Users\Default\ntuser.dat" -Wait
        $null = Start-Process -FilePath reg.exe -ArgumentList "ADD HKLM\Default\SOFTWARE\Microsoft\Office\16.0\Teams /n CloudType /t REG_DWORD /v $CloudType /f" -Wait -PassThru
        Start-Sleep -Seconds 5
        [System.GC]::Collect()
        $null = Start-Process -FilePath reg.exe -ArgumentList "UNLOAD HKLM\Default" -Wait -PassThru
    }
    # Teams Meeting Add-in
    # Get Teams Meeting Addin Version
    If (-not ($CloudType -eq 5 -or $CloudType -eq 6 -or $CloudType -eq 7)) {
        #https://learn.microsoft.com/en-us/microsoftteams/teams-client-vdi-requirements-deploy#deployment-method-for-non-persistent-environments-where-teams-autoupdate-is-disabled
        $TeamsMeetingAddinInstall = Start-Process -FilePath "$BootStrapperFile" -ArgumentList "--installTMA" -Wait -PassThru
        If ($($TeamsMeetingAddinInstall.ExitCode) -eq 0) {
            Write-Log "Installed Teams Meeting Add-in successfully."
            $TMAInstalled
        }
        Else {
            Write-Log "Teams Meeting Add-in installation failed with exit code $($TeamsMeetingAddinInstall.ExitCode)"
        }
    }
    If (-not $TMAInstalled) {
        Write-Log "Attempting to install the Teams Meeting Add-in via msi installer."
        $TMAPath = "{0}\WindowsApps\MSTeams_{1}_x64__8wekyb3d8bbwe\MicrosoftTeamsMeetingAddInInstaller.msi" -f $env:programfiles, $TeamsVersion    
        If ($TMAPath -and (Test-Path -Path $TMAPath)) {

            Write-Log "Found Teams Meeting Add-in installer at path: $TMAPath"
            $TMAVersion = (Get-AppLockerFileInformation -Path $TMAPath | Select-Object -ExpandProperty Publisher).BinaryVersion
            Write-Log "Found Teams Meeting Addin Version: $TMAVersion"
            # Install parameters
            $TargetDir = "{0}\Microsoft\TeamsMeetingAdd-in\{1}\" -f ${env:ProgramFiles(x86)}, $TMAVersion
            $params = '/i "{0}" TARGETDIR="{1}" /qn ALLUSERS=1' -f $TMAPath, $TargetDir
            # Start the install process
            Write-Log "executing msiexec.exe $params"
            $install = Start-Process -FilePath 'msiexec.exe' -ArgumentList $params -PassThru
            $timeout = 30

            for ($elapsed = 0; $elapsed -lt $timeout; $elapsed++) {
                if ($install.HasExited) {
                    Write-Log "msiexec closed with exit code: $($install.ExitCode)"
                    break
                }
                Start-Sleep -Seconds 1
            }

            if (-not $install.HasExited) {
                Write-Log "msiexec did not exit within $timeout seconds. Terminating process."
                Stop-Process -Id $install.Id -Force
            }
        }
        Else {
            Write-Log "Error: Teams Meeting Add-in installer not found at path: $TMAPath"
        }
    
    }

    If ((Split-Path $TempDir -Parent) -eq $Env:Temp) { Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Log "Completed Installation of all components."
}
catch {
    Write-Log "FATAL: $($_.Exception.GetType().FullName): $($_.Exception.Message)"
    If ($_.Exception.InnerException) { Write-Log "Inner exception: $($_.Exception.InnerException.Message)" }
    Write-Log $_.ScriptStackTrace
    Exit 1
}