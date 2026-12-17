<#
.SYNOPSIS
    Stages Windows Update computer policy for session-host images.
.DESCRIPTION
    Writes local Machine Registry.pol with the embedded policy framework. Without
    DisableUpdates, enables automatic download/scheduled installation, configures
    deadlines and notifications, and applies the supplied schedule and deferral.
    Omitted parameters apply defaults; this is not an unchanged-policy operation.
.PARAMETER DisableUpdates
    Switch, default absent/$false. When present, stages 'Configure Automatic Updates'
    as Disabled: NoAutoUpdate=1. Skips all other settings in this invocation, preserving
    any older deadlines or schedules. Does not stop services, block update endpoints,
    disable manual installation or configure Office updates. Omitted/$false selects
    this script's enabled-update configuration, including NoAutoUpdate=0 and AUOptions=4
    ('Auto download and schedule the install'). Plan a separate image-patching process
    if disabling automatic updates. No NotConfigured/reset switch is exposed.
.PARAMETER DeferQualityUpdatesPeriodInDays
    String containing an integer 0 through 30; default '0'. 'Select when Quality
    Updates are received' uses DeferQualityUpdates=1 and this REG_DWORD number of days
    for 1..30. '0' removes both deferral policy values rather than preserving them.
    Applies only in the enabled-update branch. This is a deferral, not an update pause,
    feature-version target, or installation deadline. Support varies by Windows edition
    and update-management configuration; see the Windows Update policy reference.
.PARAMETER ScheduledInstallDay
    'Configure Automatic Updates' / 'Scheduled install day'. Choices: EveryDay
    (default, DWORD 0), Sunday (1), Monday (2), Tuesday (3), Wednesday (4), Thursday (5),
    Friday (6), Saturday (7). Local device schedule, not UTC. Applies only without
    DisableUpdates. Every-week scheduling is set and first/second/third/fourth-week
    flags are removed. A day is not a guarantee of no installation/restart outside it:
    automatic maintenance, deadlines and Windows version affect effective behavior.
.PARAMETER ScheduledInstallTime
    'Configure Automatic Updates' / 'Scheduled install time'. Choices: Automatic
    (default) or hour strings '0' through '23' in local device time, with no minutes.
    Automatic writes ScheduledInstallTime=24 and AutomaticMaintenanceEnabled=1;
    the ADML documents Automatic for Windows 10 1809 and later. An explicit hour writes
    its DWORD 0..23 and removes an existing AutomaticMaintenanceEnabled policy.
    Applies only in the enabled-update branch. This does not set active hours, a time
    zone, or a guaranteed maintenance window. Test effective scheduling on target hosts.
.EXAMPLE
    .\Configure-WindowsUpdatePolicy.ps1 -DeferQualityUpdatesPeriodInDays '7' -ScheduledInstallDay Sunday -ScheduledInstallTime '3'
    Stages a seven-day quality deferral and Sunday 03:00 schedule, plus fixed deadlines.
.EXAMPLE
    .\Configure-WindowsUpdatePolicy.ps1 -DisableUpdates
    Disables automatic updating policy without disabling the update service.
.NOTES
    Requires elevation/SYSTEM and supported Windows; uses Computer Registry.pol.
    Evidence: inbox WindowsUpdate.admx and matching English ADML; no downloads.
    Enabled updates impose fixed deadlines/grace periods that can override scheduling.
    Updates can restart hosts and interrupt sessions; this is not a no-reboot policy.
    Unmanaged existing values are preserved; domain/MDM policy can override local policy.
    No gpupdate. Validate installation/restart behavior after deployed policy processing.
    WhatIf does not guard all direct file writes; offline checks do not prove behavior.
    See README.md for mappings, deadlines, build limitations and validation details.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/windows/deployment/update/waas-wu-settings
.LINK
    https://learn.microsoft.com/en-us/windows/deployment/update/wufb-compliancedeadlines
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [switch]$DisableUpdates,

    [ValidateSet("0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30")]
    [string]$DeferQualityUpdatesPeriodInDays = "0",

    [ValidateSet("EveryDay", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday")]
    [string]$ScheduledInstallDay = "EveryDay",

    [ValidateSet("Automatic", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23")]
    [string]$ScheduledInstallTime = "Automatic"
)

#region Functions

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
        'Info'    { Write-Host $Content }
        'Error'   { Write-Error $Content -ErrorAction Continue }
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
    if (-not (Test-Path -LiteralPath $Path)) { return ,$list }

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
    return ,$list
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
    $w  = [IO.BinaryWriter]::new($ms)

    $w.Write([System.Text.Encoding]::ASCII.GetBytes('PReg'))  # Signature
    $w.Write([uint32]1)                                         # Version

    $bo = [byte[]](0x5B, 0x00)   # '['
    $bc = [byte[]](0x5D, 0x00)   # ']'
    $sc = [byte[]](0x3B, 0x00)   # ';'
    $nt = [byte[]](0x00, 0x00)   # null terminator

    foreach ($e in $Entries) {
        $w.Write($bo)
        $w.Write($script:_PRegEnc.GetBytes($e.Key));   $w.Write($nt); $w.Write($sc)
        $w.Write($script:_PRegEnc.GetBytes($e.Name));  $w.Write($nt); $w.Write($sc)
        $w.Write([uint32]$e.Type);  $w.Write($sc)
        $w.Write([uint32]$e.Size);  $w.Write($sc)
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
        'DWORD'        { 4 }
        'STRING'       { 1 }
        'SZ'           { 1 }
        'EXPANDSTRING' { 2 }
        'EXPANDSZ'     { 2 }
        'MULTISTRING'  { 7 }
        'MULTISZ'      { 7 }
        default        { 1 }
    }

    $dataBytes = switch ($typeCode) {
        4       { ConvertTo-PRegDWord ([uint32]$RegistryData) }
        7       { ConvertTo-PRegMultiSZ ($RegistryData -split '\|') }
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

    $relPath  = Get-RelativePolicyKeyPath $RegistryKeyPath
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

    $relPath  = Get-RelativePolicyKeyPath $RegistryKeyPath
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

    $gpBase   = "$env:SystemRoot\System32\GroupPolicy"
    $machineQ = @($script:_PolQueue | Where-Object { $_.Scope -eq 'Computer' })
    $userQ    = @($script:_PolQueue | Where-Object { $_.Scope -eq 'User' })
    $machineUpdated = $false
    $userUpdated    = $false

    foreach ($scope in @(
        @{ Queue = $machineQ; PolPath = "$gpBase\Machine\Registry.pol"; IsUser = $false },
        @{ Queue = $userQ;    PolPath = "$gpBase\User\Registry.pol";    IsUser = $true }
    )) {
        if ($scope.Queue.Count -eq 0) { continue }

        $polPath = $scope.PolPath
        Write-Verbose "RegistryPol: Loading '$polPath'."
        $existing = Read-PRegFile -Path $polPath

        foreach ($q in $scope.Queue) {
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
        $gptPath   = "$gpBase\gpt.ini"
        $regCse    = '{35378EAC-683F-11D2-A89A-00C04FBBCFA2}'
        $machineAT = '{D02B1F72-3407-48AE-BA88-E8213C6761F1}'
        $userAT    = '{D02B1F73-3407-48AE-BA88-E8213C6761F1}'

        $existing_ini = if (Test-Path -LiteralPath $gptPath) { Get-Content $gptPath -Raw } else { '' }

        $machineVer = [uint16]1
        $userVer    = [uint16]1
        if ($existing_ini -match 'Version\s*=\s*(\d+)') {
            $cur = [uint32]$matches[1]
            $machineVer = [uint16]($cur -band 0xFFFF)
            $userVer    = [uint16](($cur -shr 16) -band 0xFFFF)
        }
        if ($machineUpdated) { $machineVer++ }
        if ($userUpdated)    { $userVer++ }
        $version = ([uint32]$userVer -shl 16) -bor [uint32]$machineVer

$machineExt = "[$regCse$machineAT]"
          $userExt   = "[$regCse$userAT]"

          $finalMachineExt = if ($machineUpdated) {
              if ($existing_ini -match 'gPCMachineExtensionNames\s*=\s*(.+)') {
                  $ev = $matches[1].Trim()
                  if ($ev -notlike "*$regCse*") { $ev + $machineExt } else { $ev }
              } else { $machineExt }
          } elseif ($existing_ini -match 'gPCMachineExtensionNames\s*=\s*(.+)') {
              $matches[1].Trim()
          } else { '' }
  
          $finalUserExt = if ($userUpdated) {
              if ($existing_ini -match 'gPCUserExtensionNames\s*=\s*(.+)') {
                  $ev = $matches[1].Trim()
                  if ($ev -notlike "*$regCse*") { $ev + $userExt } else { $ev }
              } else { $userExt }
        } elseif ($existing_ini -match 'gPCUserExtensionNames\s*=\s*(.+)') {
            $matches[1].Trim()
        } else { '' }

        $gptContent = "[General]`r`n"
        if ($finalMachineExt) { $gptContent += "gPCMachineExtensionNames=$finalMachineExt`r`n" }
        if ($finalUserExt)    { $gptContent += "gPCUserExtensionNames=$finalUserExt`r`n" }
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
        'HKEY_LOCAL_MACHINE:',  'HKEY_CURRENT_USER:',
        'HKLM:\', 'HKCU:\',
        'HKLM:',  'HKCU:'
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
[int]$DeferQualityUpdatesPeriodInDays = $DeferQualityUpdatesPeriodInDays
Switch ($ScheduledInstallDay) {
    "Sunday" { [int]$ScheduledInstallDay = 1 }
    "Monday" { [int]$ScheduledInstallDay = 2 }
    "Tuesday" { [int]$ScheduledInstallDay = 3 }
    "Wednesday" { [int]$ScheduledInstallDay = 4 }
    "Thursday" { [int]$ScheduledInstallDay = 5 }
    "Friday" { [int]$ScheduledInstallDay = 6 }
    "Saturday" { [int]$ScheduledInstallDay = 7 }
    default { [int]$ScheduledInstallDay = 0 }
}
Switch ($ScheduledInstallTime) {
    "Automatic" { [int]$ScheduledInstallTime = 24 }
    default { [int]$ScheduledInstallTime = $ScheduledInstallTime }
}
[string]$Script:Name = "Configure-WindowsUpdatePolicy"
New-Log -Path (Join-Path -Path "$env:SystemRoot\Logs" -ChildPath 'Configuration')
$ErrorActionPreference = 'Stop'
Write-Log -category Info -message "Starting '$PSCommandPath'."
#endregion

Write-Log -category info -message "Now Configuring Windows Update Settings."
$wuKey = 'Software\Policies\Microsoft\Windows\WindowsUpdate'
$auKey = 'Software\Policies\Microsoft\Windows\WindowsUpdate\AU'

if ($DisableUpdates -eq $true) {
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'NoAutoUpdate' -RegistryType 'DWORD' -RegistryData 1
}
Else {
    If ($DeferQualityUpdatesPeriodInDays -ge 1 -and $DeferQualityUpdatesPeriodInDays -le 30) {
        Write-Log -Category Info -Message "Setting DeferQualityUpdatesPeriodInDays to '$DeferQualityUpdatesPeriodInDays'."
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'DeferQualityUpdates' -RegistryType 'DWORD' -RegistryData 1
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'DeferQualityUpdatesPeriodInDays' -RegistryType 'DWORD' -RegistryData $DeferQualityUpdatesPeriodInDays
    }
    Else {
        Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'DeferQualityUpdates'
        Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'DeferQualityUpdatesPeriodInDays'
    }
    # WindowsUpdate.admx: Windows 11 22H2+ uses separate feature/quality deadline policies.
    # https://learn.microsoft.com/en-us/windows/deployment/update/wufb-compliancedeadlines
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'SetComplianceDeadlineForFU' -RegistryType 'DWORD' -RegistryData 1
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'ConfigureDeadlineForFeatureUpdates' -RegistryType 'DWORD' -RegistryData 7
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'ConfigureDeadlineGracePeriodForFeatureUpdates' -RegistryType 'DWORD' -RegistryData 2
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'ConfigureDeadlineNoAutoReboot'
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'SetComplianceDeadlineForQU' -RegistryType 'DWORD' -RegistryData 1
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'ConfigureDeadlineForQualityUpdates' -RegistryType 'DWORD' -RegistryData 3
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'ConfigureDeadlineGracePeriod' -RegistryType 'DWORD' -RegistryData 2
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'ConfigureDeadlineNoAutoRebootForQualityUpdates'
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'SetUpdateNotificationLevel' -RegistryType 'DWORD' -RegistryData 1
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'UpdateNotificationLevel' -RegistryType 'DWORD' -RegistryData 1
    # WindowsUpdate.admx UpdateNotificationLevel: apply notification suppression only
    # during active hours; restart deadlines can still require notifications.
    # https://learn.microsoft.com/en-us/windows/deployment/update/wufb-compliancedeadlines
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $wuKey -RegistryValue 'NoUpdateNotificationsDuringActiveHours' -RegistryType 'DWORD' -RegistryData 1

    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'AllowMUUpdateService' -RegistryType 'DWORD' -RegistryData 1
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'AUOptions' -RegistryType 'DWORD' -RegistryData 4
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'NoAutoUpdate' -RegistryType 'DWORD' -RegistryData 0
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'IncludeRecommendedUpdates'
    Write-Log -Category Info -Message "Setting ScheduledInstallDay to '$ScheduledInstallDay'."
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallDay' -RegistryType 'DWORD' -RegistryData $ScheduledInstallDay
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallTime' -RegistryType 'DWORD' -RegistryData $ScheduledInstallTime
    If ($ScheduledInstallTime -eq 24) {
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'AutomaticMaintenanceEnabled' -RegistryType 'DWORD' -RegistryData 1
    } else {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath $auKey -RegistryValue AutomaticMaintenanceEnabled
    }
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallEveryWeek' -RegistryType 'DWORD' -RegistryData 1
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallFirstWeek'
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallSecondWeek'
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallThirdWeek'
    Remove-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath $auKey -RegistryValue 'ScheduledInstallFourthWeek'
}
Invoke-PolicyUpdate
Write-Log -category Info -message "Windows Update Settings Configured."
