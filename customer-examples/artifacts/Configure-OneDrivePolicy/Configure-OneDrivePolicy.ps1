<#
.SYNOPSIS
    Configures OneDrive Known Folder Move (KFM) and related per-machine group policy
    settings, personal-account restrictions, and guarded personal-folder cleanup.

.DESCRIPTION
    Applies the OneDrive policies recommended for AVD deployments using local machine
    group policy (Registry.pol / ADMX) so that settings take effect for all users on
    the image without requiring Intune or AD Group Policy:

      SilentAccountConfig           - Silently sign in users with their Windows credentials.
      FilesOnDemandEnabled          - Enable Files On Demand so only metadata is synced to disk
                                      at sign-in; file content is fetched on first open.
                                      Critical on VDI to avoid filling the OS disk.
    KFMSilentOptIn                - Silently redirect Desktop, Documents, and Pictures to
                          OneDrive without user interaction.
    KFMBlockOptOut                - Prevent users from redirecting known folders back to
                          local paths after KFM has been applied.
    KFMSilentOptInWithNotification - Suppress the notification after successful KFM.
    KFMOptInWithWizard            - Prompt users when silent KFM cannot complete.
    AllowTenantList               - Allow business-account sync only for TenantId and any
                          AdditionalAllowedTenantIds.
    DisablePersonalSync           - Block personal OneDrive sync through User policy.
    Personal Explorer namespace   - Stage a Computer-scoped, non-ADMX shell customization
                          to unpin the personal OneDrive CLSID from the navigation pane.
    WarningMinDiskSpaceLimitInMB  - Warn users before a download reduces available space
                          below the configured threshold.
    MinDiskSpaceLimitInMB         - Block downloads when available space is below the
                          configured threshold.

    When -RemoteAppShell Enabled is specified, also sets:
      UseShellAppRuntimeRemoteApp - Enables the enhanced shell for RemoteApp sessions.
                                    OneDrive must also have a machine Run startup entry.

    The script first copies the OneDrive ADMX/ADML templates from the installed OneDrive
    build into %WINDIR%\PolicyDefinitions so that policy keys are written under the correct
    ADMX-backed paths. Both Program Files locations are checked for a matching ADMX
    and English ADML pair. Missing templates or copy failures stop configuration.
    All registry settings are written through Registry.pol; there are no direct-registry writes.
    Personal-sync blocking also stages System.IsPinnedToNameSpaceTree=0 for the personal
    OneDrive CLSID under HKLM\Software\Classes. This is an experimental Explorer
    customization, not a OneDrive policy or a security control. It does not remove files,
    account registrations or organizational OneDrive entries. Show all folders, existing
    per-user class registrations and OneDrive updates may affect the visible result.
    Test after policy processing and a fresh sign-in on the target Windows image.
    The optional limited-user logon task cleans %USERPROFILE%\OneDrive after 90 seconds only
    when empty or containing just a regular desktop.ini file. It uses a hidden
    PowerShell window without using account registry remnants to infer sync state. The main script
    registers the task only when requested but never performs profile-folder cleanup as SYSTEM.

.PARAMETER TenantId
    Required nonzero Microsoft Entra tenant GUID; no default. Used as REG_SZ tenant ID
    by 'Silently move Windows known folders to OneDrive' (KFMOptInNoWizard,
    KFMSilentOptIn) and 'Prompt users to move Windows known folders to OneDrive'
    (KFMOptInWithWizard). Also included in AllowTenantList. This is not a domain name,
    subscription ID or user credential. SilentAccountConfig separately uses the
    signed-in user's eligible Windows/Entra credentials; a tenant ID does not supply
    a token or guarantee silent sign-in. Known Folder Move requires an eligible
    work/school account and supported folder-redirection configuration.

.PARAMETER AdditionalAllowedTenantIds
    Optional string array of nonzero tenant GUIDs; default @(). 'Allow syncing OneDrive
    accounts for only specific organizations' (AllowTenantList). TenantId is always
    included; IDs are normalized and deduplicated. Each run REPLACES the local list;
    omitting extras leaves only TenantId rather than preserving previous extra tenants.
    Each GUID is both the REG_SZ value name and data under the AllowTenantList subkey.
    Accounts outside this list cannot be added and existing outside accounts stop
    syncing. Do not combine with the conflicting BlockTenantList policy.

.PARAMETER RemoteAppShell
    'Enable enhanced shell experience for RemoteApp'. Enabled writes DWORD 1;
    Disabled writes 0; Unchanged (default) preserves policy; NotConfigured removes it.
    Uses Computer UseShellAppRuntimeRemoteApp under Software\Policies\
    Microsoft\Windows NT\Terminal Services. Requires a machine Run startup entry for
    OneDrive as well; this parameter does not create that entry. Replaces EnableRemoteApp.
    NotConfigured can retain enhanced behavior on supported builds; it is not Disabled.
.PARAMETER EnablePersonalOneDriveFolderCleanup
    Optionally register a limited-user logon task to remove an empty or desktop.ini-only
    personal OneDrive folder. Omission does not register or remove an existing task.
    ResetPolicy DisablePersonalSync removes the task even when this switch is supplied.
.PARAMETER ResetPolicy
    Array of owned settings to remove after applying the image defaults. Choices:
    WarningMinDiskSpaceLimitInMB, MinDiskSpaceLimitInMB, AllowTenantList, KnownFolderMove,
    SilentAccountConfig, FilesOnDemandEnabled, DisablePersonalSync. Default empty.
    KnownFolderMove removes its four managed values, not redirected files or folders.
    DisablePersonalSync also removes the cleanup task and personal-namespace pinning customization;
    it does not force the icon visible or restore a previously customized pinning value.
    Resets do not undo existing account/profile state or override domain/MDM policy.
    TenantId is still required; other image defaults are applied. Explicit threshold
    data cannot be combined with a reset for the same threshold.

.PARAMETER WarningMinDiskSpaceLimitInMB
    'Warn users who are low on disk space'. Nullable integer, REG_DWORD MB from 0 through
    10240000 inclusive; default $null. Warns before a download would reduce free space
    below the threshold. Omission/$null skips the write and preserves existing policy;
    0 is an explicit value, not NotConfigured. The artifact does not validate available
    capacity or set a file/container quota. When both thresholds are supplied, warning
    must be greater than or equal to MinDiskSpaceLimitInMB.

.PARAMETER MinDiskSpaceLimitInMB
    'Block file downloads when users are low on disk space'. Nullable integer,
    REG_DWORD MB from 0 through 10240000 inclusive; default $null. Blocks downloads
    when free space is below the threshold. Omission/$null skips the write, preserving
    existing policy; 0 is explicit, not a reset. If both thresholds are supplied, must
    not exceed WarningMinDiskSpaceLimitInMB. Does not size or enforce an FSLogix quota.

.EXAMPLE
    .\Configure-OneDrivePolicy.ps1 -TenantId '11111111-2222-3333-4444-555555555555' -WarningMinDiskSpaceLimitInMB 2048 -MinDiskSpaceLimitInMB 1024
    Configure business sync and KFM and block personal sync.
.EXAMPLE
    .\Configure-OneDrivePolicy.ps1 -TenantId '11111111-2222-3333-4444-555555555555' -AdditionalAllowedTenantIds @('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee') -RemoteAppShell Enabled
    Replace the allowlist with two tenants and enable the RemoteApp shell policy.

.NOTES
    Personal Explorer hiding is experimental; validate on the target Windows image.
    Run elevated/SYSTEM after per-machine OneDrive installation; no runtime downloads.
    Requires matching installed OneDrive ADMX/English ADML. Uses Computer/User Registry.pol.
    HKLM class pinning does not override existing HKCU class settings in FSLogix profiles.
    Show all folders may expose the namespace. Quick Access pins are separate items.
    Task-only cleanup deletes only the user's empty or desktop.ini-only OneDrive folder; no other contents are deleted.
    Does not unlink accounts, stop Explorer or change business namespaces.
    On request, PersonalOneDriveFolderCleanup runs at logon after 90 seconds, with limited permissions, parallel AVD instances, and hidden PowerShell.
    No gpupdate. Test after policy processing, sign-out/in and OneDrive startup/update.
    ResetPolicy DisablePersonalSync removes the sync block and pinning customization; other defaults still apply. WhatIf is not a complete no-write guard.
    Domain/MDM policy can override local settings. Use supported Windows/OneDrive/FSLogix.
    See README.md for policy evidence, persistent-profile requirements and validation.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/windows/win32/shell/integrate-cloud-storage
.LINK
    https://learn.microsoft.com/en-us/sharepoint/use-group-policy
.LINK
    https://learn.microsoft.com/en-us/sharepoint/sync-vdi-support
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/onedrive-remoteapp
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [ValidateScript({
        $parsed = [guid]::Empty
        [guid]::TryParse($_, [ref]$parsed) -and $parsed -ne [guid]::Empty
    })]
    [string]$TenantId,
    [ValidateSet('Enabled', 'Disabled', 'Unchanged', 'NotConfigured')]
    [string]$RemoteAppShell = 'Unchanged',
    [switch]$EnablePersonalOneDriveFolderCleanup,
    [ValidateSet('WarningMinDiskSpaceLimitInMB', 'MinDiskSpaceLimitInMB', 'AllowTenantList', 'KnownFolderMove', 'SilentAccountConfig', 'FilesOnDemandEnabled', 'DisablePersonalSync')]
    [string[]]$ResetPolicy = @(),
    [ValidateRange(0, 10240000)]
    [Nullable[int]]$WarningMinDiskSpaceLimitInMB,
    [ValidateRange(0, 10240000)]
    [Nullable[int]]$MinDiskSpaceLimitInMB,
    [ValidateScript({
        $parsed = [guid]::Empty
        [guid]::TryParse($_, [ref]$parsed) -and $parsed -ne [guid]::Empty
    })]
    [string[]]$AdditionalAllowedTenantIds = @()
)

foreach ($policyName in $ResetPolicy) {
    if ($PSBoundParameters.ContainsKey($policyName) -or
        ($policyName -eq 'AllowTenantList' -and $PSBoundParameters.ContainsKey('AdditionalAllowedTenantIds'))) {
        throw "ResetPolicy $policyName cannot be combined with explicit data for the same setting."
    }
}

#region Functions
function Register-PersonalOneDriveCleanupTask {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param ([switch]$Remove)

    $taskName = 'PersonalOneDriveFolderCleanup'
    if ($Remove) {
        $existingTask = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
        if ($existingTask -and $PSCmdlet.ShouldProcess($taskName, 'Remove personal OneDrive cleanup task')) {
            Unregister-ScheduledTask -TaskName $taskName -TaskPath '\' -Confirm:$false -ErrorAction Stop
        }
        return
    }

    $userScript = @'
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($env:USERPROFILE)) { return }
function Remove-EmptyPersonalOneDriveFolder {
    param ([string]$LiteralPath)

    if (-not (Test-Path -LiteralPath $LiteralPath)) { return }
    $folder = Get-Item -LiteralPath $LiteralPath -Force -ErrorAction Stop
    if (-not $folder.PSIsContainer -or $folder.Name -ne 'OneDrive' -or
        ($folder.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
        return
    }
    $contents = @(Get-ChildItem -LiteralPath $folder.FullName -Force -ErrorAction Stop)
    $otherContents = @($contents | Where-Object {
        $_.Name -ine 'desktop.ini' -or $_.PSIsContainer -or
        ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
    })
    if ($otherContents.Count -gt 0) { return }
    foreach ($item in $contents) {
        Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop
    }
    [System.IO.Directory]::Delete($folder.FullName, $false)
}
Remove-EmptyPersonalOneDriveFolder -LiteralPath (Join-Path $env:USERPROFILE 'OneDrive')
'@
    $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($userScript))
    $arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand ' + $encodedCommand
    if ($arguments.Length -gt 30000) { throw 'Personal OneDrive cleanup command exceeds the safe command-line budget.' }
    if ($PSCmdlet.ShouldProcess($taskName, 'Register hidden personal OneDrive cleanup 90 seconds after user logon')) {
        $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $action = New-ScheduledTaskAction -Execute $powerShellPath -Argument $arguments -ErrorAction Stop
        $trigger = New-ScheduledTaskTrigger -AtLogOn -ErrorAction Stop
        $trigger.Delay = 'PT90S'
        $principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited -ErrorAction Stop
        $settings = New-ScheduledTaskSettingsSet -MultipleInstances Parallel -StartWhenAvailable `
            -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -ErrorAction Stop
        Register-ScheduledTask -TaskName $taskName -TaskPath '\' -Action $action -Trigger $trigger `
            -Principal $principal -Settings $settings -Force -ErrorAction Stop `
            -Description 'Remove unused empty or desktop.ini-only personal OneDrive folders 90 seconds after user logon.' | Out-Null
        Write-Log -Message 'Registered personal OneDrive folder cleanup 90 seconds after user logon.'
    }
}

Function Write-Log {
    Param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateSet("Info", "Warning", "Error")]
        $Category = 'Info',
        [Parameter(Mandatory = $true, Position = 1)]
        $Message
    )
    
    $Content = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')]`t$Category`t`t$Message"
    if (-not $env:SUPPRESS_FILELOG) {
        Add-Content $Script:Log $Content -ErrorAction SilentlyContinue
    }
    Switch ($Category) {
        'Info' { Write-Host $Content }
        'Error' { Write-Error $Content -ErrorAction Continue }
        'Warning' { Write-Warning $Content }
    }
}

function New-Log {
    Param (
        [Parameter(Mandatory = $true, Position = 0)]
        [string] $Path
    )

    if ($env:SUPPRESS_FILELOG -eq '1') { return }
    $date = Get-Date -UFormat "%Y-%m-%d %H-%M-%S"
    Set-Variable logFile -Scope Script
    $script:logFile = "$Script:Name-$date.log"

    if ((Test-Path $path ) -eq $false) {
        $null = New-Item -Path $path -type directory
    }

    $script:Log = Join-Path $path $logfile

    Add-Content $script:Log "Date`t`t`tCategory`t`tDetails"
}

function Copy-OneDrivePolicyTemplates {
    # Microsoft ships per-machine templates in <install>\<version>\adm.
    # https://learn.microsoft.com/en-us/sharepoint/use-group-policy#manage-onedrive-using-group-policy
    $programFilesRoots = @(
        $env:ProgramW6432
        $env:ProgramFiles
        ${env:ProgramFiles(x86)}
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique

    $versionFolders = @(
        foreach ($root in $programFilesRoots) {
            $installDir = Join-Path $root 'Microsoft OneDrive'
            if (-not (Test-Path -LiteralPath $installDir -PathType Container)) { continue }
            Get-ChildItem -LiteralPath $installDir -Directory -ErrorAction Stop |
                Where-Object {
                    [version]$parsedVersion = $null
                    $_.Name -match '^\d+\.\d+\.\d+\.\d+$' -and
                        [version]::TryParse($_.Name, [ref]$parsedVersion)
                }
        }
    ) | Sort-Object { [version]$_.Name } -Descending

    foreach ($versionFolder in $versionFolders) {
        $admDir = Join-Path $versionFolder.FullName 'adm'
        $admx = Join-Path $admDir 'OneDrive.admx'
        if (-not (Test-Path -LiteralPath $admx -PathType Leaf)) {
            Write-Log -Category Warning -Message "Missing '$admx'. Checking the next version folder."
            continue
        }
        # The unlocalized adm root contains the English ADML in current OneDrive builds.
        $adml = @(
            foreach ($relativePath in @('OneDrive.adml', 'en-us\OneDrive.adml', 'en\OneDrive.adml')) {
                $candidate = Join-Path $admDir $relativePath
                if (Test-Path -LiteralPath $candidate -PathType Leaf) { $candidate }
            }
        ) | Select-Object -First 1
        if (-not $adml) {
            Write-Log -Category Warning -Message "Missing English OneDrive.adml in '$admDir'. Checking the next version folder."
            continue
        }

        $policyDefinitions = Join-Path $env:WINDIR 'PolicyDefinitions'
        $languageDir = Join-Path $policyDefinitions 'en-us'
        $null = New-Item -Path $languageDir -ItemType Directory -Force -ErrorAction Stop
        Copy-Item -LiteralPath $admx -Destination (Join-Path $policyDefinitions 'OneDrive.admx') -Force -ErrorAction Stop
        Copy-Item -LiteralPath $adml -Destination (Join-Path $languageDir 'OneDrive.adml') -Force -ErrorAction Stop
        Write-Log -Message "Copied '$admx' and '$adml' to '$policyDefinitions'."
        return
    }

    throw "OneDrive.admx and matching English OneDrive.adml were not found for an installed per-machine OneDrive build under Program Files or Program Files (x86). Install or repair OneDrive before configuring policy."
}

#endregion Functions

#region RegistryPol -- PReg direct writer (no LGPO.exe required)
<#
.SYNOPSIS
    Registry.pol (PReg) direct writer  -  no LGPO.exe, no COM objects required.

.DESCRIPTION
    Provides a queue-based interface for writing registry-based group policy values
    directly into the local machine Registry.pol files (Machine and/or User scope).
    Conforms to MS-GPREG (Group Policy: Registry Extension Encoding) v30.0.

    Dot-source this file in your artifact script, queue entries with
    Set-PolicyRegistryValue / Remove-PolicyRegistryValue / Clear-PolicyRegistryKeyValues,
    then call Invoke-PolicyUpdate to flush the queue to Registry.pol and run gpupdate.

    Usage:
        . "$PSScriptRoot\..\RegistryPol\RegistryPol.ps1"

        Set-PolicyRegistryValue -Scope Computer `
            -RegistryKeyPath 'Software\Policies\MyApp' `
            -RegistryValue 'EnableFeature' -RegistryType DWORD -RegistryData 1

        Remove-PolicyRegistryValue -Scope Computer `
            -RegistryKeyPath 'Software\Policies\MyApp' `
            -RegistryValue 'ObsoleteValue'

        Clear-PolicyRegistryKeyValues -Scope Computer `
            -RegistryKeyPath 'Software\Policies\MyApp\List'

        Invoke-PolicyUpdate

.NOTES
    MS-GPREG binary format:
        Header  : "PReg" (4 ASCII bytes) + version 1 (uint32 LE) = 8 bytes
        Entry   : [<KeyPath>\0;<ValueName>\0;<Type4B>;<Size4B>;<Data>]
                  '[', ']', ';' are UTF-16LE single characters.
                  KeyPath and ValueName are UTF-16LE null-terminated strings.
        Types   : 1=REG_SZ  2=REG_EXPAND_SZ  4=REG_DWORD  7=REG_MULTI_SZ
        HKLM / HKCU MUST NOT appear in KeyPath per spec.

    Special value names understood by the Windows GP client:
        **Del.<valuename>   -  removes one named value from the live registry key
        **DelVals.          -  removes all values from the live registry key

    Registry.pol locations:
        Machine : %SystemRoot%\System32\GroupPolicy\Machine\Registry.pol
        User    : %SystemRoot%\System32\GroupPolicy\User\Registry.pol
#>

#region PReg engine (internal)

$script:_PRegEnc = [System.Text.Encoding]::Unicode  # UTF-16LE throughout

function Read-PRegFile {
    <#  Internal. Reads a Registry.pol file; returns List[hashtable] of entries.  #>
    param ([string]$Path)

    $list = [System.Collections.Generic.List[hashtable]]::new()
    if (-not (Test-Path -LiteralPath $Path)) { return , $list }

    $raw = [IO.File]::ReadAllBytes($Path)
    if ($raw.Length -lt 8) { throw "RegistryPol: '$Path' has a truncated header." }

    $sig = [System.Text.Encoding]::ASCII.GetString($raw, 0, 4)
    $ver = [BitConverter]::ToUInt32($raw, 4)
    if ($sig -ne 'PReg' -or $ver -ne 1) {
        throw "RegistryPol: '$Path' has unexpected header (sig='$sig' ver=$ver). Existing policy was not changed."
    }

    $pos = 8
    while ($pos -lt $raw.Length) {
        if ($pos + 1 -ge $raw.Length) { throw "RegistryPol: truncated record in '$Path'." }
        # Opening '[' in UTF-16LE = 0x5B 0x00
        if ($raw[$pos] -ne 0x5B -or $raw[$pos + 1] -ne 0x00) { throw "RegistryPol: invalid record in '$Path'." }
        $pos += 2

        # Key path (null-terminated UTF-16LE)
        $start = $pos
        while ($pos + 1 -lt $raw.Length -and -not ($raw[$pos] -eq 0 -and $raw[$pos + 1] -eq 0)) { $pos += 2 }
        if ($pos + 3 -ge $raw.Length -or $raw[$pos + 2] -ne 0x3B -or $raw[$pos + 3] -ne 0) { throw "RegistryPol: invalid key delimiter in '$Path'." }
        $key = $script:_PRegEnc.GetString($raw, $start, $pos - $start)
        $pos += 2   # skip null terminator
        $pos += 2   # skip ';'

        # Value name (null-terminated UTF-16LE)
        $start = $pos
        while ($pos + 1 -lt $raw.Length -and -not ($raw[$pos] -eq 0 -and $raw[$pos + 1] -eq 0)) { $pos += 2 }
        if ($pos + 3 -ge $raw.Length -or $raw[$pos + 2] -ne 0x3B -or $raw[$pos + 3] -ne 0) { throw "RegistryPol: invalid value delimiter in '$Path'." }
        $name = $script:_PRegEnc.GetString($raw, $start, $pos - $start)
        $pos += 2   # skip null terminator
        $pos += 2   # skip ';'

        # Type (uint32 LE) + ';'
        if ($pos + 11 -ge $raw.Length -or $raw[$pos + 4] -ne 0x3B -or $raw[$pos + 5] -ne 0 -or $raw[$pos + 10] -ne 0x3B -or $raw[$pos + 11] -ne 0) { throw "RegistryPol: invalid type/size fields in '$Path'." }
        $type = [BitConverter]::ToUInt32($raw, $pos); $pos += 4; $pos += 2

        # Size (uint32 LE) + ';'
        $size = [BitConverter]::ToUInt32($raw, $pos); $pos += 4; $pos += 2

        # Data bytes  -  guard: PS a..b with a>b gives a DESCENDING slice, not empty
        if ([long]$pos + $size + 2 -gt $raw.Length -or $raw[$pos + $size] -ne 0x5D -or $raw[$pos + $size + 1] -ne 0) { throw "RegistryPol: invalid record data in '$Path'." }
        $data = if ($size -gt 0) { $raw[$pos..($pos + $size - 1)] } else { [byte[]]@() }
        $pos += [int]$size
        $pos += 2   # skip ']'

        $list.Add(@{ Key = $key; Name = $name; Type = $type; Size = $size; Data = $data })
    }
    return , $list
}

function Write-PRegFile {
    <#  Internal. Writes a Registry.pol using safe tmp -> verify -> bak -> promote.  #>
    param (
        [string]$Path,
        [System.Collections.Generic.List[hashtable]]$Entries
    )

    $dir = Split-Path -Path $Path -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }

    $ms = [IO.MemoryStream]::new()
    $w = [IO.BinaryWriter]::new($ms)

    $w.Write([System.Text.Encoding]::ASCII.GetBytes('PReg'))  # Signature
    $w.Write([uint32]1)                                         # Version

    $bo = [byte[]](0x5B, 0x00)   # '['
    $bc = [byte[]](0x5D, 0x00)   # ']'
    $sc = [byte[]](0x3B, 0x00)   # ';'
    $nt = [byte[]](0x00, 0x00)   # null terminator

    foreach ($e in $Entries) {
        $w.Write($bo)
        $w.Write($script:_PRegEnc.GetBytes($e.Key)); $w.Write($nt); $w.Write($sc)
        $w.Write($script:_PRegEnc.GetBytes($e.Name)); $w.Write($nt); $w.Write($sc)
        $w.Write([uint32]$e.Type); $w.Write($sc)
        $w.Write([uint32]$e.Size); $w.Write($sc)
        # Guard: BinaryWriter.Write([byte[]]@()) resolves to the wrong overload and throws
        if ($null -ne $e.Data -and $e.Data.Length -gt 0) { $w.Write([byte[]]$e.Data) }
        $w.Write($bc)
    }
    $w.Flush()
    $bytes = $ms.ToArray()
    $w.Dispose(); $ms.Dispose()

    $tmp = "$Path.tmp"
    [IO.File]::WriteAllBytes($tmp, $bytes)
    $written = (Get-Item -LiteralPath $tmp).Length
    if ($written -ne $bytes.Length) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        throw "RegistryPol: write verification failed for '$Path' (expected $($bytes.Length) bytes, got $written)."
    }
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Set-PRegEntry {
    <#  Internal. Upserts one entry in a List[hashtable] by key+name (case-insensitive).  #>
    param (
        [System.Collections.Generic.List[hashtable]]$Entries,
        [string]$Key,
        [string]$Name,
        [uint32]$Type,
        [byte[]]$Data
    )
    $valueName = if ($Name.StartsWith('**Del.', [StringComparison]::OrdinalIgnoreCase)) { $Name.Substring(6) } else { $Name }
    $old = @($Entries | Where-Object {
        $_.Key -ieq $Key -and ($Name -ieq '**DelVals.' -or $_.Name -ieq $valueName -or $_.Name -ieq "**Del.$valueName")
    })
    foreach ($e in $old) { $Entries.Remove($e) | Out-Null }
    $Entries.Add(@{ Key = $Key; Name = $Name; Type = $Type; Size = [uint32]$Data.Length; Data = $Data })
}

#endregion

#region Data conversion helpers (internal)

function ConvertTo-PRegDWord {
    param ([uint32]$Value)
    [BitConverter]::GetBytes($Value)
}

function ConvertTo-PRegSZ {
    param ([string]$Value)
    # REG_SZ: UTF-16LE with null terminator
    $script:_PRegEnc.GetBytes($Value + [char]0)
}

function ConvertTo-PRegMultiSZ {
    param ([string[]]$Values)
    # REG_MULTI_SZ: null-separated strings + double-null terminator
    if ($null -eq $Values -or $Values.Length -eq 0) { return [byte[]](0x00, 0x00) }
    $script:_PRegEnc.GetBytes(($Values -join [char]0) + [char]0 + [char]0)
}

#endregion

#region Public API

# Queue is initialized on dot-source; idempotent if dot-sourced more than once
if (-not (Get-Variable -Name '_PolQueue' -Scope Script -ErrorAction SilentlyContinue)) {
    $script:_PolQueue = [System.Collections.Generic.List[hashtable]]::new()
}

function Set-PolicyRegistryValue {
    <#
    .SYNOPSIS
        Queues a registry value to be written to the local machine's Registry.pol file.

    .DESCRIPTION
        Accumulates entries in an internal queue. Call Invoke-PolicyUpdate to flush the
        queue to Registry.pol and apply the settings via gpupdate.

    .PARAMETER Scope
        Computer  -  writes to Machine\Registry.pol (applied at system startup/refresh).
        User     -  writes to User\Registry.pol (applied at user logon/refresh).

    .PARAMETER RegistryKeyPath
        Registry key path relative to the hive root. HKLM:\, HKCU:\,
        HKEY_LOCAL_MACHINE:\, and HKEY_CURRENT_USER:\ prefixes are stripped automatically.

    .PARAMETER RegistryValue
        Registry value name.

    .PARAMETER RegistryType
        DWORD, String (alias SZ), ExpandString (alias ExpandSZ), MultiString (alias MultiSZ).

    .PARAMETER RegistryData
        Value data as a string. DWORD values are parsed as [uint32].
        MultiString values use pipe '|' as the separator between strings.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Computer', 'User')]
        [string]$Scope,

        [Parameter(Mandatory)]
        [string]$RegistryKeyPath,

        [Parameter(Mandatory)]
        [string]$RegistryValue,

        [Parameter(Mandatory)]
        [ValidateSet('DWORD', 'String', 'SZ', 'ExpandString', 'ExpandSZ', 'MultiString', 'MultiSZ')]
        [string]$RegistryType,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$RegistryData
    )

    $relPath = Get-RelativePolicyKeyPath $RegistryKeyPath

    $typeCode = switch ($RegistryType.ToUpper()) {
        'DWORD' { 4 }
        'STRING' { 1 }
        'SZ' { 1 }
        'EXPANDSTRING' { 2 }
        'EXPANDSZ' { 2 }
        'MULTISTRING' { 7 }
        'MULTISZ' { 7 }
        default { 1 }
    }

    $dataBytes = switch ($typeCode) {
        4 { ConvertTo-PRegDWord ([uint32]$RegistryData) }
        7 { ConvertTo-PRegMultiSZ ($RegistryData -split '\|') }
        default { ConvertTo-PRegSZ $RegistryData }
    }

    $script:_PolQueue.Add(@{
            Scope = $Scope
            Key   = $relPath
            Name  = $RegistryValue
            Type  = [uint32]$typeCode
            Size  = [uint32]$dataBytes.Length
            Data  = $dataBytes
        })
    Write-Verbose "RegistryPol: Queued SET [$Scope] $relPath\$RegistryValue ($RegistryType = $RegistryData)"
}

function Remove-PolicyRegistryValue {
    <#
    .SYNOPSIS
        Queues deletion of a specific registry value from policy.

    .DESCRIPTION
        Writes a **Del.<valuename> marker entry to Registry.pol. When the Windows Group
        Policy client processes the pol file, it removes that value from the live registry.

    .PARAMETER Scope
        Computer or User.

    .PARAMETER RegistryKeyPath
        Registry key path (HIVE: prefix stripped automatically).

    .PARAMETER RegistryValue
        Name of the registry value to delete.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Computer', 'User')]
        [string]$Scope,

        [Parameter(Mandatory)]
        [string]$RegistryKeyPath,

        [Parameter(Mandatory)]
        [string]$RegistryValue
    )

    $relPath = Get-RelativePolicyKeyPath $RegistryKeyPath
    $delBytes = ConvertTo-PRegSZ ' '   # MS-GPREG: **Del. value data is a single space
    $script:_PolQueue.Add(@{
            Scope = $Scope
            Key   = $relPath
            Name  = "**Del.$RegistryValue"
            Type  = [uint32]1
            Size  = [uint32]$delBytes.Length
            Data  = $delBytes
        })
    Write-Verbose "RegistryPol: Queued REMOVE [$Scope] $relPath\$RegistryValue"
}

function Clear-PolicyRegistryKeyValues {
    <#
    .SYNOPSIS
        Queues deletion of all registry values in a key (equivalent to LGPO's DELETEALLVALUES).

    .DESCRIPTION
        Writes a **DelVals. marker entry to Registry.pol. When the Windows Group Policy client
        processes the pol file, it removes every value from the live registry key.

    .PARAMETER Scope
        Computer or User.

    .PARAMETER RegistryKeyPath
        Registry key path (HIVE: prefix stripped automatically).
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Computer', 'User')]
        [string]$Scope,

        [Parameter(Mandatory)]
        [string]$RegistryKeyPath
    )

    $relPath = Get-RelativePolicyKeyPath $RegistryKeyPath
    $delBytes = ConvertTo-PRegSZ ' '
    $script:_PolQueue.Add(@{
            Scope = $Scope
            Key   = $relPath
            Name  = '**DelVals.'
            Type  = [uint32]1
            Size  = [uint32]$delBytes.Length
            Data  = $delBytes
        })
    Write-Verbose "RegistryPol: Queued CLEAR ALL VALUES [$Scope] $relPath"
}

function Invoke-PolicyUpdate {
    <#
    .SYNOPSIS
        Flushes the policy queue to Registry.pol and updates gpt.ini.

    .DESCRIPTION
        For each scope that has queued entries: reads the existing Registry.pol,
        merges all queued changes (later entries overwrite earlier ones for the same
        key\valueName), and writes the result using a safe tmp->verify->promote pattern.
        Updates gpt.ini so the Group Policy client on deployed machines knows to
        invoke the Registry CSE. Both scope extension-name lines are preserved on
        every call  -  a call that only updates one scope will not drop the other
        scope's line from a prior call.
        gpupdate is intentionally not called: these scripts run during image build
        where policy does not need to be live in the build OS. On deployed machines
        the GP client processes Registry.pol automatically at startup/logon.
    #>
    [CmdletBinding()]
    param ()

    if ($script:_PolQueue.Count -eq 0) {
        Write-Verbose 'RegistryPol: Queue is empty  -  nothing to apply.'
        return
    }

    $gpBase = "$env:SystemRoot\System32\GroupPolicy"
    $machineQ = @($script:_PolQueue | Where-Object { $_.Scope -eq 'Computer' })
    $userQ = @($script:_PolQueue | Where-Object { $_.Scope -eq 'User' })
    $machineUpdated = $false
    $userUpdated = $false

    foreach ($scope in @(
            @{ Queue = $machineQ; PolPath = "$gpBase\Machine\Registry.pol"; IsUser = $false },
            @{ Queue = $userQ; PolPath = "$gpBase\User\Registry.pol"; IsUser = $true }
        )) {
        if ($scope.Queue.Count -eq 0) { continue }

        $polPath = $scope.PolPath
        Write-Verbose "RegistryPol: Loading '$polPath'."
        $existing = Read-PRegFile -Path $polPath

        foreach ($q in $scope.Queue) {
            if ($q.Name -eq '**DelVals.') {
                foreach ($entry in @($existing | Where-Object { $_.Key -ieq $q.Key })) {
                    $existing.Remove($entry) | Out-Null
                }
            }
            Set-PRegEntry -Entries $existing -Key $q.Key -Name $q.Name -Type $q.Type -Data $q.Data
        }

        Write-Verbose "RegistryPol: Writing $($existing.Count) entries to '$polPath'."
        Write-PRegFile -Path $polPath -Entries $existing
        if ($scope.IsUser) { $userUpdated = $true } else { $machineUpdated = $true }
    }

    $script:_PolQueue.Clear()

    # Update gpt.ini so the GP client on deployed machines knows the local GPO has content.
    # Both scope lines are preserved on every call: if only one scope was updated here,
    # the other scope's existing line is read back and re-written unchanged.
    try {
        $gptPath = "$gpBase\gpt.ini"
        $regCse = '{35378EAC-683F-11D2-A89A-00C04FBBCFA2}'
        $machineAT = '{D02B1F72-3407-48AE-BA88-E8213C6761F1}'
        $userAT = '{D02B1F73-3407-48AE-BA88-E8213C6761F1}'

        $existing_ini = if (Test-Path -LiteralPath $gptPath) { Get-Content $gptPath -Raw } else { '' }

        $machineVer = [uint16]1
        $userVer = [uint16]1
        if ($existing_ini -match 'Version\s*=\s*(\d+)') {
            $cur = [uint32]$matches[1]
            $machineVer = [uint16]($cur -band 0xFFFF)
            $userVer = [uint16](($cur -shr 16) -band 0xFFFF)
        }
        if ($machineUpdated) { $machineVer++ }
        if ($userUpdated) { $userVer++ }
        $version = ([uint32]$userVer -shl 16) -bor [uint32]$machineVer

        $machineExt = "[$regCse$machineAT]"
        $userExt = "[$regCse$userAT]"

        $finalMachineExt = if ($machineUpdated) {
            if ($existing_ini -match 'gPCMachineExtensionNames\s*=\s*(.+)') {
                $ev = $matches[1].Trim()
                if ($ev -notlike "*$regCse*") { $ev + $machineExt } else { $ev }
            }
            else { $machineExt }
        }
        elseif ($existing_ini -match 'gPCMachineExtensionNames\s*=\s*(.+)') {
            $matches[1].Trim()
        }
        else { '' }
  
        $finalUserExt = if ($userUpdated) {
            if ($existing_ini -match 'gPCUserExtensionNames\s*=\s*(.+)') {
                $ev = $matches[1].Trim()
                if ($ev -notlike "*$regCse*") { $ev + $userExt } else { $ev }
            }
            else { $userExt }
        }
        elseif ($existing_ini -match 'gPCUserExtensionNames\s*=\s*(.+)') {
            $matches[1].Trim()
        }
        else { '' }

        $gptContent = "[General]`r`n"
        if ($finalMachineExt) { $gptContent += "gPCMachineExtensionNames=$finalMachineExt`r`n" }
        if ($finalUserExt) { $gptContent += "gPCUserExtensionNames=$finalUserExt`r`n" }
        $gptContent += "Version=$version`r`n"
        [IO.File]::WriteAllText($gptPath, $gptContent, [System.Text.Encoding]::ASCII)
        Write-Verbose "RegistryPol: gpt.ini written (Version=$version machine=$machineVer user=$userVer)"
    }
    catch {
        Write-Warning "RegistryPol: gpt.ini write failed: $_"
    }
}

#endregion

#region Internal helpers

function Get-RelativePolicyKeyPath {
    <#  Internal. Strips any HIVE: prefix so KeyPath is relative as required by MS-GPREG.  #>
    param ([string]$Path)
    foreach ($prefix in @(
            'HKEY_LOCAL_MACHINE:\', 'HKEY_CURRENT_USER:\',
            'HKEY_LOCAL_MACHINE:', 'HKEY_CURRENT_USER:',
            'HKLM:\', 'HKCU:\',
            'HKLM:', 'HKCU:'
        )) {
        if ($Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            return $Path.Substring($prefix.Length).TrimStart('\')
        }
    }
    return $Path
}

#endregion

#endregion RegistryPol

#region Initialization
[string]$Script:Name = "Configure-OneDrivePolicy"
New-Log -Path (Join-Path -Path "$Env:SystemRoot\Logs" -ChildPath 'Configuration')
$ErrorActionPreference = 'Stop'
Write-Log -category Info -Message "Starting '$PSCommandPath'."
#endregion
if ($null -ne $MinDiskSpaceLimitInMB -and
    $null -ne $WarningMinDiskSpaceLimitInMB -and
    $MinDiskSpaceLimitInMB -gt $WarningMinDiskSpaceLimitInMB) {
    throw 'MinDiskSpaceLimitInMB must not exceed WarningMinDiskSpaceLimitInMB.'
}
$TenantId = ([guid]$TenantId).ToString('D')
[string[]]$AllowedTenantIds = @(
    @($TenantId) + $AdditionalAllowedTenantIds |
        ForEach-Object { ([guid]$_).ToString('D') } |
        Select-Object -Unique
)
$ref = "https://learn.microsoft.com/en-us/sharepoint/redirect-known-folders"
Write-Log -Message "Starting OneDrive configuration in accordance with '$ref'."

Copy-OneDrivePolicyTemplates

Write-Log -Message "Now Configuring OneDrive Group Policy."
If ($TenantID -and $TenantID -ne '') {
    Write-Log -Message "Configuring OneDrive via Group Policy (ADMX and ADML copied)."
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'SilentAccountConfig' -RegistryType DWORD -RegistryData 1
    Write-Log -Message "Enabling Files on Demand."
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'FilesOnDemandEnabled' -RegistryType DWORD -RegistryData 1
    Write-Log -Message "Applying OneDrive Known Folder Move Silent Configuration Settings."
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'KFMSilentOptIn' -RegistryType String -RegistryData $TenantID
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'KFMBlockOptOut' -RegistryType DWORD -RegistryData 1
    if ($null -ne $WarningMinDiskSpaceLimitInMB) {
        Write-Log -Message "Warning users before a OneDrive download reduces available space below $WarningMinDiskSpaceLimitInMB MB."
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'WarningMinDiskSpaceLimitInMB' -RegistryType DWORD -RegistryData $WarningMinDiskSpaceLimitInMB
    }
    if ($null -ne $MinDiskSpaceLimitInMB) {
        Write-Log -Message "Blocking OneDrive downloads when available space is below $MinDiskSpaceLimitInMB MB."
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'MinDiskSpaceLimitInMB' -RegistryType DWORD -RegistryData $MinDiskSpaceLimitInMB
    }

    # OneDrive.admx KFMOptInNoWizard: "No" is DWORD 0 for the successful-move notification.
    # KFMOptInWithWizard remains a tenant-ID string so silent failures can prompt for remediation.
    # https://learn.microsoft.com/en-us/sharepoint/use-group-policy#silently-move-windows-known-folders-to-onedrive
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'KFMSilentOptInWithNotification' -RegistryType DWORD -RegistryData 0
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'KFMOptInWithWizard' -RegistryType String -RegistryData $TenantId

    # AllowTenantList is a Machine policy; replacing its local list revokes previously allowed tenants.
    # https://learn.microsoft.com/en-us/sharepoint/use-group-policy#allow-syncing-onedrive-accounts-for-only-specific-organizations
    Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList'
    foreach ($allowedTenantId in $AllowedTenantIds) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList' -RegistryValue $allowedTenantId -RegistryType String -RegistryData $allowedTenantId
    }
    Write-Log -Message "Configured $($AllowedTenantIds.Count) allowed OneDrive business tenants."

    # "Prevent users from syncing personal OneDrive accounts" is User policy (enabled DWORD 1).
    # Existing personal accounts stop syncing; previously downloaded files are not removed.
    # https://learn.microsoft.com/en-us/sharepoint/use-group-policy#prevent-users-from-syncing-personal-onedrive-accounts
    Set-PolicyRegistryValue -Scope User -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue 'DisablePersonalSync' -RegistryType DWORD -RegistryData 1
    Write-Log -Message 'Staging personal OneDrive namespace unpinning; validate Explorer after policy processing and a fresh sign-in.'
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}' -RegistryValue 'System.IsPinnedToNameSpaceTree' -RegistryType DWORD -RegistryData 0
    Invoke-PolicyUpdate
}
If ($RemoteAppShell -ne 'Unchanged') {
    Write-Log -Message "Setting enhanced shell experience for RemoteApp to '$RemoteAppShell'."
    # TerminalServer.admx TS_SERVER_REMOTEAPP_USE_SHELLAPPRUNTIME: Machine DWORD 1 enables
    # the enhanced RemoteApp shell; full desktop sessions are unaffected.
    # https://learn.microsoft.com/en-us/azure/virtual-desktop/onedrive-remoteapp
    if ($RemoteAppShell -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' -RegistryValue UseShellAppRuntimeRemoteApp
    } else {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' -RegistryValue 'UseShellAppRuntimeRemoteApp' -RegistryType DWORD -RegistryData (@{ Enabled = 1; Disabled = 0 }[$RemoteAppShell])
    }
    Invoke-PolicyUpdate
}
foreach ($policyName in $ResetPolicy) {
    if ($policyName -eq 'AllowTenantList') {
        Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList'
    } else {
        $scope = if ($policyName -eq 'DisablePersonalSync') { 'User' } else { 'Computer' }
        $valueNames = if ($policyName -eq 'KnownFolderMove') { @('KFMSilentOptIn', 'KFMBlockOptOut', 'KFMSilentOptInWithNotification', 'KFMOptInWithWizard') } else { @($policyName) }
        foreach ($valueName in $valueNames) {
            Remove-PolicyRegistryValue -Scope $scope -RegistryKeyPath 'SOFTWARE\Policies\Microsoft\OneDrive' -RegistryValue $valueName
        }
        if ($policyName -eq 'DisablePersonalSync') {
            Write-Log -Message 'Removing the personal OneDrive namespace pinning customization with the personal-sync block.'
            Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}' -RegistryValue 'System.IsPinnedToNameSpaceTree'
        }
    }
}
if ($ResetPolicy.Count) { Invoke-PolicyUpdate }
if ($ResetPolicy -contains 'DisablePersonalSync') {
    Register-PersonalOneDriveCleanupTask -Remove
} elseif ($EnablePersonalOneDriveFolderCleanup) {
    Register-PersonalOneDriveCleanupTask
}
Write-Log -Message "OneDrive Group Policy Configuration Complete."
