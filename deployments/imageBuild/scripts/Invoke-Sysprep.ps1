param (
    [string]$AdminPassword,
    [string]$AdminUserName
)

$ErrorActionPreference = 'Stop'
$LogFile = "$env:SystemRoot\Logs\Invoke-Sysprep.log"

function Write-Log {
    param([string]$Message)
    $Entry = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')] $Message"
    Add-Content -Path $LogFile -Value $Entry -ErrorAction SilentlyContinue
    Write-Output $Entry
}

function Get-SystemDriveBitLockerVolume {
    $GetBitLockerVolume = Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue
    if ($null -eq $GetBitLockerVolume) {
        throw 'Get-BitLockerVolume is unavailable. The image build cannot verify that the operating system volume is decrypted before Sysprep.'
    }

    $Volume = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
    if ($null -eq $Volume) {
        throw "Get-BitLockerVolume returned no result for the operating system volume '$env:SystemDrive'."
    }

    return $Volume
}

function Write-BitLockerVolumeState {
    param(
        [Parameter(Mandatory = $true)]
        $Volume,

        [Parameter(Mandatory = $true)]
        [string]$Context
    )

    $KeyProtectorTypes = @(
        $Volume.KeyProtector |
            ForEach-Object { [string]$_.KeyProtectorType } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    $KeyProtectorSummary = if ($KeyProtectorTypes.Count -gt 0) {
        $KeyProtectorTypes -join ', '
    }
    else {
        'None'
    }

    Write-Log ("BitLocker state ({0}): mount point {1}, volume status {2}, protection status {3}, encrypted {4}%, method {5}, protector types {6}." -f `
        $Context, $Volume.MountPoint, $Volume.VolumeStatus, $Volume.ProtectionStatus, `
        $Volume.EncryptionPercentage, $Volume.EncryptionMethod, $KeyProtectorSummary)
}

function Disable-SystemDriveBitLocker {
    param(
        [int]$TimeoutMinutes = 60
    )

    $SystemDrive = $env:SystemDrive
    $Volume = Get-SystemDriveBitLockerVolume
    Write-BitLockerVolumeState -Volume $Volume -Context 'initial'

    if ([string]$Volume.VolumeStatus -eq 'FullyDecrypted' -and [int]$Volume.EncryptionPercentage -eq 0) {
        Write-Log "The operating system volume '$SystemDrive' is fully decrypted."
        return
    }

    Write-Log "The operating system volume '$SystemDrive' is encrypted. Starting full decryption before Sysprep."
    Disable-BitLocker -MountPoint $SystemDrive -ErrorAction Stop | Out-Null

    $Deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    do {
        Start-Sleep -Seconds 30
        $Volume = Get-SystemDriveBitLockerVolume
        Write-BitLockerVolumeState -Volume $Volume -Context 'decryption progress'

        if ([string]$Volume.VolumeStatus -eq 'FullyDecrypted' -and [int]$Volume.EncryptionPercentage -eq 0) {
            Write-Log "The operating system volume '$SystemDrive' is fully decrypted."
            return
        }
    } while ((Get-Date) -lt $Deadline)

    throw "Timed out after $TimeoutMinutes minutes waiting for the operating system volume '$SystemDrive' to become fully decrypted."
}

function Assert-SystemDriveDecrypted {
    $Volume = Get-SystemDriveBitLockerVolume
    Write-BitLockerVolumeState -Volume $Volume -Context 'pre-Sysprep verification'

    if ([string]$Volume.VolumeStatus -ne 'FullyDecrypted' -or [int]$Volume.EncryptionPercentage -ne 0) {
        throw "The operating system volume '$env:SystemDrive' is not fully decrypted immediately before Sysprep."
    }
}

function Get-RegistryValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    try {
        Get-ItemPropertyValue -LiteralPath $Path -Name $Name -ErrorAction Stop
    }
    catch {
        $null
    }
}

function Write-MdeImageState {
    $MdePath = 'HKLM:\SOFTWARE\Microsoft\Windows Advanced Threat Protection'
    $MdeStatusPath = "$MdePath\Status"
    $MdeOnboardingState = Get-RegistryValue -Path $MdeStatusPath -Name OnboardingState
    $MdeSenseService = Get-Service -Name Sense -ErrorAction SilentlyContinue
    $MdeIdentityPresent = $false
    foreach ($MdeValueName in @(
        'senseGuid',
        'senseId',
        '2567E824-34AB-4A74-90E9-BC0F8BDFAA4A',
        '7DC0B629-D7F6-4DB3-9BF7-64D5AAF50F1A',
        'C9D38BBB-E9DD-4B27-8E6F-7DE97E68DAB9'
    )) {
        $MdeValue = Get-RegistryValue -Path $MdePath -Name $MdeValueName
        if ($null -ne $MdeValue) {
            $MdeIdentityPresent = $true
            break
        }
    }

    $MdeIdentitySubkey = "$MdePath\48A68F11-7A16-4180-B32C-7F974C7BD783"
    $MdeCyberPath = Join-Path $env:ProgramData 'Microsoft\Windows Defender Advanced Threat Protection\Cyber'
    $MdeCyberFiles = @(Get-ChildItem -LiteralPath $MdeCyberPath -Force -ErrorAction SilentlyContinue)
    $MdePolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Advanced Threat Protection'
    $MdeOnboardingPolicy = Get-RegistryValue -Path $MdePolicyPath -Name OnboardingInfo
    $MdeOffboardingPolicy = Get-RegistryValue `
        -Path $MdePolicyPath `
        -Name '696C1FA1-4030-4FA4-8713-FAF9B2EA7C0A'

    if (
        $MdeOnboardingState -eq 1 -or
        ($null -ne $MdeSenseService -and $MdeSenseService.Status -eq 'Running') -or
        $MdeIdentityPresent -or
        (Test-Path -LiteralPath $MdeIdentitySubkey) -or
        $MdeCyberFiles.Count -gt 0 -or
        $null -ne $MdeOnboardingPolicy -or
        $null -ne $MdeOffboardingPolicy
    ) {
        Write-Log 'WARNING: Microsoft Defender for Endpoint appears onboarded or retains device identity. Sysprep will continue; review image-build MDE exclusion guidance.'
        return
    }

    Write-Log 'Verified that the image VM has no active Microsoft Defender for Endpoint registration or device identity.'
}

function Write-SysprepHeartbeat {
    param(
        [Parameter(Mandatory = $true)]
        [int]$ProcessId,

        [Parameter(Mandatory = $true)]
        [datetime]$StartedAt
    )

    $Elapsed = [math]::Round(((Get-Date) - $StartedAt).TotalMinutes, 1)
    $SysprepProcess = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
    if ($null -eq $SysprepProcess) {
        Write-Log "Sysprep heartbeat at $Elapsed minute(s): PID $ProcessId is no longer queryable."
    }
    else {
        try {
            Write-Log ("Sysprep heartbeat at {0} minute(s): PID {1}, CPU {2:N2}s, threads {3}, handles {4}, working set {5:N1} MB." -f `
                $Elapsed, $ProcessId, $SysprepProcess.CPU, $SysprepProcess.Threads.Count, `
                $SysprepProcess.HandleCount, ($SysprepProcess.WorkingSet64 / 1MB))
        }
        catch {
            Write-Log "Sysprep heartbeat at $Elapsed minute(s): PID $ProcessId exited while process details were being collected."
        }
    }

    foreach ($Path in @(
        "$env:SystemRoot\System32\Sysprep\Panther\setupact.log",
        "$env:SystemRoot\System32\Sysprep\Panther\setuperr.log"
    )) {
        if (Test-Path -LiteralPath $Path) {
            $LogInfo = Get-Item -LiteralPath $Path
            Write-Log ("Sysprep heartbeat log '{0}': {1} bytes, last updated {2:MM/dd/yyyy HH:mm:ss}." -f `
                $LogInfo.Name, $LogInfo.Length, $LogInfo.LastWriteTime)
        }
        else {
            Write-Log "Sysprep heartbeat log not found yet: $Path"
        }
    }
}

function Write-DiagnosticLogFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [int]$Tail = 0
    )

    if (Test-Path -LiteralPath $Path) {
        $LogInfo = Get-Item -LiteralPath $Path
        Write-Output ""
        $CaptureDescription = 'complete file'
        if ($Tail -gt 0) {
            $CaptureDescription = "last $Tail lines"
        }
        Write-Log ("=== BEGIN {0} ({1}, {2} bytes, last updated {3:MM/dd/yyyy HH:mm:ss}) ===" -f `
            $Path, $CaptureDescription, $LogInfo.Length, $LogInfo.LastWriteTime)
        if ($Tail -gt 0) {
            Get-Content -LiteralPath $Path -Tail $Tail -ErrorAction Continue | ForEach-Object { Write-Output $_ }
        }
        else {
            Get-Content -LiteralPath $Path -ErrorAction Continue | ForEach-Object { Write-Output $_ }
        }
        Write-Log "=== END $Path ==="
    }
    else {
        Write-Log "Diagnostic log file not found: $Path"
    }
}

function Write-SysprepDiagnostics {
    param(
        [Parameter(Mandatory = $true)]
        [int]$ProcessId,

        [Parameter(Mandatory = $true)]
        [datetime]$StartedAt
    )

    Write-Log "Collecting Sysprep diagnostics before script exit."
    Write-SysprepHeartbeat -ProcessId $ProcessId -StartedAt $StartedAt

    $SysprepStatusPath = 'HKLM:\SYSTEM\Setup\Status\SysprepStatus'
    $SetupStatePath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State'
    Write-Log ("Sysprep registry state: CleanupState={0}, GeneralizationState={1}, ImageState={2}." -f `
        (Get-RegistryValue -Path $SysprepStatusPath -Name CleanupState), `
        (Get-RegistryValue -Path $SysprepStatusPath -Name GeneralizationState), `
        (Get-RegistryValue -Path $SetupStatePath -Name ImageState))

    $ChildProcesses = @()
    try {
        $ChildProcesses = @(
            Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId = $ProcessId" -ErrorAction Stop
        )
    }
    catch {
        Write-Log "Unable to query child processes for Sysprep PID $ProcessId`: $($_.Exception.Message)"
    }
    if ($ChildProcesses.Count -eq 0) {
        Write-Log "No direct child processes were found for Sysprep PID $ProcessId."
    }
    else {
        foreach ($ChildProcess in $ChildProcesses) {
            Write-Log "Sysprep child process: PID $($ChildProcess.ProcessId), name '$($ChildProcess.Name)', command line '$($ChildProcess.CommandLine)'."
        }
    }

    foreach ($Log in @(
        @{ Path = "$env:SystemRoot\System32\Sysprep\Panther\setupact.log"; Tail = 0 },
        @{ Path = "$env:SystemRoot\System32\Sysprep\Panther\setuperr.log"; Tail = 0 },
        @{ Path = "$env:SystemRoot\Panther\setupact.log"; Tail = 500 },
        @{ Path = "$env:SystemRoot\Panther\setuperr.log"; Tail = 500 }
    )) {
        Write-DiagnosticLogFile -Path $Log.Path -Tail $Log.Tail
    }
}

try {
    Write-Log "Starting sysprep script"

    # Windows 11 automatic device encryption can encrypt a Trusted Launch VM even
    # when its protectors remain off. Azure image capture requires a decrypted OS volume.
    Disable-SystemDriveBitLocker -TimeoutMinutes 60

    $Services = 'RdAgent', 'WindowsTelemetryService', 'WindowsAzureGuestAgent'
    ForEach ($Service in $Services) {
        Write-Log "Checking for service '$Service' and waiting for it to start if it exists."
        If (Get-Service | Where-Object { $_.Name -eq $Service }) {
            Write-Log "Found Service '$Service'. Checking to see if it is running."
            If ((Get-Service -Name $Service).Status -eq 'Running') {
                Write-Log "'$Service' is already running."
            }
            Else {
                $ServiceTimeout = (Get-Date).AddMinutes(5)
                While ((Get-Service -Name $Service).Status -ne 'Running') {
                    Write-Log "Waiting for $Service to start."
                    If ((Get-Date) -ge $ServiceTimeout) {
                        Write-Log "Timed out waiting for service '$Service' to start. Continuing."
                        Break
                    }
                    Start-Sleep -Seconds 5
                }
            }
        }
        Else {
            Write-Log "Service $Service not found."
        }
    }

    $Files = "$env:SystemRoot\System32\sysprep\unattend.xml", "$env:SystemRoot\Panther\Unattend.xml"
    Write-Log "Checking for cached unattend files."
    ForEach ($File in $Files) {
        if (Test-Path -Path $File) {
            Write-Log "Removing $File"
            Remove-Item $File -Force
        }
    }

    $AdminAccount = Get-LocalUser -Name $AdminUserName -ErrorAction Stop
    If (-Not $AdminAccount.Enabled) {
        Write-Log 'Enabling the build VM administrator account.'
        Enable-LocalUser -Name $AdminAccount.Name
    }

    # Wait for CBS (Component Based Servicing) to settle. CBS still churning after a post-update reboot will cause sysprep to fail.
    Write-Log "Checking CBS (Component Based Servicing) status before running sysprep."
    $CbsTimeout = (Get-Date).AddMinutes(30)
    do {
        $CbsBusy = $false

        # A reboot is still pending - sysprep will fail in this state. Cannot auto-recover from a run command on the image VM.
        $RebootPendingPaths = @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootInProgress'
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
        )
        foreach ($Path in $RebootPendingPaths) {
            if (Test-Path $Path) {
                Write-Log "A reboot is required before sysprep can run ($Path exists). Add an additional restart step in the orchestration after Windows Updates and re-deploy."
                Exit 1
            }
        }

        # TrustedInstaller running means CBS is actively applying packages
        if ((Get-Service -Name TrustedInstaller -ErrorAction SilentlyContinue).Status -eq 'Running') {
            Write-Log "TrustedInstaller service is running. CBS is still processing. Waiting..."
            $CbsBusy = $true
        }

        # Pending exclusive CBS sessions indicate packages are queued
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\SessionsPending') {
            $Exclusive = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\SessionsPending' -ErrorAction SilentlyContinue).Exclusive
            if ($Exclusive -gt 0) {
                Write-Log "CBS has $Exclusive pending exclusive session(s). Waiting..."
                $CbsBusy = $true
            }
        }

        if ($CbsBusy) {
            if ((Get-Date) -ge $CbsTimeout) {
                Write-Log "Timed out waiting for CBS to settle after 30 minutes. Proceeding with sysprep."
                break
            }
            Start-Sleep -Seconds 30
        }
    } while ($CbsBusy)
    Write-Log "CBS check complete. Proceeding with sysprep."

    # Clear any existing Sysprep Panther logs so the captured output only reflects
    # this run. Sysprep appends to setupact.log rather than replacing it, so without
    # this the captured log would contain output from prior sysprep invocations
    # (e.g. from FSLogix, Office, or WDOT customizations) mixed with the current run.
    $PantherDir = "$env:SystemRoot\System32\Sysprep\Panther"
    if (Test-Path $PantherDir) {
        Write-Log "Clearing previous Sysprep Panther logs from '$PantherDir'."
        Remove-Item -Path "$PantherDir\*.log" -Force -ErrorAction SilentlyContinue
    }

    Write-Log "Launching sysprep as the local administrator account."

    # Launch sysprep as the named admin account via CreateProcessAsUser.
    # Register-ScheduledTask (CIM) and Schedule.Service (COM) both fail to validate
    # credentials in this environment with 'The user name or password is incorrect'
    # even when LogonUser(BATCH) succeeds directly. CreateProcessAsUser bypasses Task
    # Scheduler entirely: we obtain a user token via LogonUser and launch sysprep directly
    # under that token. Sysprep runs as the named admin user - not SYSTEM - which is the
    # Microsoft-supported path (running as SYSTEM skips AppX/XAML package registration,
    # causing black screen / explorer.exe failures after deployment).
    if (-not ([System.Management.Automation.PSTypeName]'SysprepLauncher').Type) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SysprepLauncher {
    [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool LogonUser(string username, string domain, string password,
        int logonType, int logonProvider, out IntPtr token);

    [DllImport("userenv.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool LoadUserProfile(IntPtr hToken, ref PROFILEINFO lpProfileInfo);

    [DllImport("userenv.dll", SetLastError=true)]
    public static extern bool UnloadUserProfile(IntPtr hToken, IntPtr hProfile);

    [DllImport("userenv.dll", SetLastError=true)]
    public static extern bool CreateEnvironmentBlock(out IntPtr lpEnvironment, IntPtr hToken, bool bInherit);

    [DllImport("userenv.dll", SetLastError=true)]
    public static extern bool DestroyEnvironmentBlock(IntPtr lpEnvironment);

    // lpCommandLine must be a mutable LPWSTR buffer - CreateProcessAsUserW writes into it.
    // Using StringBuilder instead of string ensures the marshaler allocates a writable buffer.
    // lpCurrentDirectory is IntPtr so we can pass an explicit NULL (IntPtr.Zero) without
    // PowerShell's $null->empty-string coercion.
    [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool CreateProcessAsUser(IntPtr hToken,
        string lpApplicationName, System.Text.StringBuilder lpCommandLine,
        IntPtr lpProcessAttributes, IntPtr lpThreadAttributes,
        bool bInheritHandles, uint dwCreationFlags,
        IntPtr lpEnvironment, IntPtr lpCurrentDirectory,
        ref STARTUPINFO lpStartupInfo,
        out PROCESS_INFORMATION lpProcessInformation);

    [DllImport("kernel32.dll", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern uint WaitForSingleObject(IntPtr hHandle, uint dwMilliseconds);

    [DllImport("kernel32.dll", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool GetExitCodeProcess(IntPtr hProcess, out uint lpExitCode);

    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct PROFILEINFO {
        public int dwSize;
        public int dwFlags;
        public string lpUserName;
        public string lpProfilePath, lpDefaultPath, lpServerName, lpPolicyPath;
        public IntPtr hProfile;
    }

    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb;
        public string lpReserved, lpDesktop, lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars,
                   dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2;
        public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION {
        public IntPtr hProcess, hThread;
        public int dwProcessId, dwThreadId;
    }
}
'@
    }

    # If FilterAdministratorToken=1 is set (e.g. by DoD STIG V-253357), LogonUser returns
    # a filtered (standard user) token even for the built-in Administrator (SID-500).
    # CreateProcessAsUser with a filtered token would launch sysprep without admin rights.
    # Clear the value before LogonUser so we get the full elevated token. The VM is about
    # to be sysprepped so this setting does not need to be restored.
    $uacPolicyPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    $filterVal = (Get-ItemProperty -Path $uacPolicyPath -Name 'FilterAdministratorToken' -ErrorAction SilentlyContinue).FilterAdministratorToken
    if ($filterVal -eq 1) {
        Write-Log "FilterAdministratorToken=1 detected (STIG V-253357). Clearing temporarily so LogonUser returns the full elevated token."
        Set-ItemProperty -Path $uacPolicyPath -Name 'FilterAdministratorToken' -Value 0 -Type DWord -Force
    }

    Write-Log 'Obtaining the build VM administrator token via LogonUser.'
    $UserToken = [IntPtr]::Zero
    # LOGON32_LOGON_BATCH=4, LOGON32_PROVIDER_DEFAULT=0
    $LogonOk = [SysprepLauncher]::LogonUser($AdminAccount.Name, '.', $AdminPassword, 4, 0, [ref]$UserToken)
    if (-not $LogonOk) {
        $le = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "LogonUser failed with Win32 error $le. Cannot obtain user token to launch sysprep."
    }

    # Load the user profile so sysprep can perform AppX/XAML package registration.
    # Without a loaded profile hive, sysprep skips AppX registration for XAML packages
    # (MicrosoftWindows.Client.CBS, Microsoft.UI.Xaml.CBS, MicrosoftWindows.Client.Core)
    # resulting in black screen / explorer.exe crashes on first sign-in after deployment.
    # See: https://learn.microsoft.com/troubleshoot/windows-client/setup-upgrade-and-drivers/sysprep-as-system-windows-11
    Write-Log 'Loading the build VM administrator profile via LoadUserProfile.'
    $ProfInfo = New-Object SysprepLauncher+PROFILEINFO
    $ProfInfo.dwSize = [Runtime.InteropServices.Marshal]::SizeOf($ProfInfo)
    $ProfInfo.dwFlags = 1  # PI_NOUI: suppress error dialogs in non-interactive session 0
    $ProfInfo.lpUserName = $AdminAccount.Name
    $ProfileLoaded = [SysprepLauncher]::LoadUserProfile($UserToken, [ref]$ProfInfo)
    if (-not $ProfileLoaded) {
        [SysprepLauncher]::CloseHandle($UserToken) | Out-Null
        $le = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "LoadUserProfile failed with Win32 error $le."
    }

    Write-Log 'Launching sysprep as the build VM administrator via CreateProcessAsUser.'
    $SysprepExe = "$env:SystemRoot\System32\Sysprep\sysprep.exe"
    $Si = New-Object SysprepLauncher+STARTUPINFO
    $Si.cb = [Runtime.InteropServices.Marshal]::SizeOf($Si)
    $Pi = New-Object SysprepLauncher+PROCESS_INFORMATION

    # Build a user environment block from the token. Passing IntPtr.Zero for the environment
    # inherits the SYSTEM environment which lacks user-specific variables, causing Win32
    # error 203 (ERROR_ENVVAR_NOT_FOUND). CREATE_UNICODE_ENVIRONMENT=0x400 is required
    # when using an environment block from CreateEnvironmentBlock.
    $EnvBlock = [IntPtr]::Zero
    $EnvOk = [SysprepLauncher]::CreateEnvironmentBlock([ref]$EnvBlock, $UserToken, $false)
    if (-not $EnvOk) {
        [SysprepLauncher]::UnloadUserProfile($UserToken, $ProfInfo.hProfile) | Out-Null
        [SysprepLauncher]::CloseHandle($UserToken) | Out-Null
        $le = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "CreateEnvironmentBlock failed with Win32 error $le."
    }

    Write-Log "Environment block pointer: 0x$($EnvBlock.ToString('X'))"
    Write-Log "Sysprep path: $SysprepExe"
    # StringBuilder ensures a writable native buffer as required by CreateProcessAsUserW.
    $CmdLine = New-Object System.Text.StringBuilder("$SysprepExe /oobe /generalize /quit /mode:vm")

    # Log MDE state immediately before process creation. Image-builder onboarding should be
    # prevented by the environment's Defender for Cloud or other onboarding configuration.
    Write-MdeImageState
    Assert-SystemDriveDecrypted

    $CreateOk = [SysprepLauncher]::CreateProcessAsUser(
        $UserToken, $SysprepExe, $CmdLine,
        [IntPtr]::Zero, [IntPtr]::Zero, $false, 0x400,
        $EnvBlock, [IntPtr]::Zero, [ref]$Si, [ref]$Pi)

    # Capture error IMMEDIATELY before any other P/Invoke call overwrites GetLastError.
    # DestroyEnvironmentBlock is a P/Invoke call with SetLastError=true and will replace
    # the saved error if called before we read it.
    $CreateErr = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
    [SysprepLauncher]::DestroyEnvironmentBlock($EnvBlock) | Out-Null

    if (-not $CreateOk) {
        [SysprepLauncher]::UnloadUserProfile($UserToken, $ProfInfo.hProfile) | Out-Null
        [SysprepLauncher]::CloseHandle($UserToken) | Out-Null
        throw "CreateProcessAsUser failed with Win32 error $CreateErr."
    }

    $SysprepStartedAt = Get-Date
    $SysprepDeadline = $SysprepStartedAt.AddMinutes(30)
    $WaitObject0 = [uint32]0
    $WaitTimeout = [uint32]258
    $WaitFailed = [uint32]::MaxValue
    Write-Log "Sysprep process started (PID $($Pi.dwProcessId)). Waiting up to 30 minutes with 60-second diagnostics."
    $WaitResult = $WaitTimeout
    $WaitFailureMessage = ''
    do {
        $RemainingMilliseconds = [math]::Max(0, [math]::Floor(($SysprepDeadline - (Get-Date)).TotalMilliseconds))
        if ($RemainingMilliseconds -eq 0) {
            break
        }

        $WaitMilliseconds = [uint32][math]::Min(60000, $RemainingMilliseconds)
        $WaitResult = [SysprepLauncher]::WaitForSingleObject($Pi.hProcess, $WaitMilliseconds)
        if ($WaitResult -eq $WaitObject0) {
            break
        }
        if ($WaitResult -eq $WaitFailed) {
            $WaitError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
            $WaitFailureMessage = "WaitForSingleObject failed with Win32 error $WaitError."
            break
        }

        Write-SysprepHeartbeat -ProcessId $Pi.dwProcessId -StartedAt $SysprepStartedAt
    } while ((Get-Date) -lt $SysprepDeadline)

    $SysprepExitCode = [uint32]0
    [SysprepLauncher]::GetExitCodeProcess($Pi.hProcess, [ref]$SysprepExitCode) | Out-Null
    if ($WaitResult -eq $WaitTimeout -and [string]::IsNullOrEmpty($WaitFailureMessage)) {
        $WaitFailureMessage = "Timed out after 30 minutes waiting for sysprep to complete. The last reported exit code was 0x$('{0:X8}' -f $SysprepExitCode)."
    }

    Write-SysprepDiagnostics -ProcessId $Pi.dwProcessId -StartedAt $SysprepStartedAt

    [SysprepLauncher]::CloseHandle($Pi.hProcess) | Out-Null
    [SysprepLauncher]::CloseHandle($Pi.hThread) | Out-Null
    Write-Log "Sysprep process handle closed. Exit code captured: 0x$('{0:X8}' -f $SysprepExitCode) ($SysprepExitCode)"

    # Unload the profile hive via the same API that loaded it. This is the clean path -
    # no reg unload, no ProfSvc reference count issues.
    [SysprepLauncher]::UnloadUserProfile($UserToken, $ProfInfo.hProfile) | Out-Null
    [SysprepLauncher]::CloseHandle($UserToken) | Out-Null
    Write-Log "User profile unloaded."

    if (-not [string]::IsNullOrEmpty($WaitFailureMessage)) {
        throw $WaitFailureMessage
    }

    # Fail the deployment with full log context if sysprep returned non-zero
    if ($SysprepExitCode -ne 0) {
        throw "Sysprep failed with exit code 0x$('{0:X8}' -f $SysprepExitCode). " +
              "Review the Panther log output above for details."
    }

    Write-Log "Sysprep completed successfully. Script exiting  - Generalize-Vm.ps1 will deallocate and generalize the VM."
}
catch {
    Write-Log "FATAL: $($_.Exception.GetType().FullName): $($_.Exception.Message)"
    If ($_.Exception.InnerException) { Write-Log "Inner exception: $($_.Exception.InnerException.Message)" }
    Write-Log $_.ScriptStackTrace
    Exit 1
}