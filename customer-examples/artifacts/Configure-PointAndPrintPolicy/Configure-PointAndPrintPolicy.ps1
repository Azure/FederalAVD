<#
.SYNOPSIS
    Configures computer Point and Print policies in Local Group Policy.
.DESCRIPTION
    Omitted settings are unchanged. NotConfigured removes the selected policy.
    No drivers or printers are installed. Run elevated during image build.
.PARAMETER PointAndPrintRestrictions
    'Point and Print Restrictions' (Printing.admx: PointAndPrint_Restrictions_Win7).
    Enabled: restrict non-package Point and Print to ApprovedServers; set TrustedServers
    to 1, InForest to 0, and apply NewConnectionPrompt and DriverUpdatePrompt.
    Disabled: write Restricted=0 and remove this policy's list and option values.
    NotConfigured: remove Restricted and those option values.
    Omitted: leave the policy unchanged. No state is selected by default.
    Microsoft limits this policy's documented behavior to non-Print Administrator
    clients on domain-member computers. It is not a universal printer allowlist.
.PARAMETER ApprovedServers
    Required when PointAndPrintRestrictions is Enabled; otherwise must be omitted.
    Maps to 'Users can only point and print to these servers' and its server list.
    Supply FQDNs as a string array or semicolon-delimited string, for example
    'print01.example.com;print02.example.com'. No default servers. UNC prefixes,
    share names, ports, IP addresses, wildcards and empty entries are rejected.
    Maximum serialized length: 8192 characters. Written to ServerList as REG_SZ.
    This list does not configure the independent package-aware server restriction.
.PARAMETER NewConnectionPrompt
    Requires PointAndPrintRestrictions=Enabled when explicitly supplied.
    ADMX option: 'When installing drivers for a new connection'.
    WarnAndElevate (default): 'Show warning and elevation prompt';
    NoWarningNoElevationOnInstall=0 (REG_DWORD).
    DoNotWarnOrElevate: 'Do not show warning or elevation prompt'; value 1.
    Suppressing prompts weakens security and does not bypass an enabled
    RestrictDriverInstallationToAdministrators policy.
.PARAMETER DriverUpdatePrompt
    Requires PointAndPrintRestrictions=Enabled when explicitly supplied.
    ADMX option: 'When updating drivers for an existing connection'.
    WarnAndElevate (default): 'Show warning and elevation prompt';
    UpdatePromptSettings=0 (REG_DWORD).
    WarnOnly: 'Show warning only'; value 1.
    DoNotWarnOrElevate: 'Do not show warning or elevation prompt'; value 2.
    Options without elevation weaken security and do not bypass the administrator
    installation restriction. Prompt defaults apply only when the parent is Enabled.
.PARAMETER PackageApprovedServers
    'Package Point and print - Approved servers'
    (Printing.admx: PackagePointAndPrintServerList_Win7).
    Enabled: require PackageServers and restrict package Point and Print to that list.
    Disabled: write PackagePointAndPrintServerList=0 and clear its server-list values.
    NotConfigured: remove the enable value and clear its server-list values.
    Omitted: leave the policy unchanged. No state is selected by default.
    A blocked package connection can fall back to non-package Point and Print.
    Configure both server policies, or assess PackagePointAndPrintOnly, as appropriate.
.PARAMETER PackageServers
    Required when PackageApprovedServers is Enabled; otherwise must be omitted.
    FQDN string array or semicolon-delimited string with the same format validation
    as ApprovedServers. No default. Replaces, rather than appends to, the list.
    The ADMX list is additive and uses each server name as both the REG_SZ value
    name and data under PackagePointAndPrint\ListofServers. There is no numeric prefix.
.PARAMETER PackagePointAndPrintOnly
    'Only use Package Point and print' (PackagePointAndPrintOnly_Win7).
    Enabled: PackagePointAndPrintOnly=1; require package-aware drivers and signature
    checks for drivers downloaded from print servers. Legacy non-package connections
    may no longer work. This setting alone does not select approved servers.
    Disabled: write 0; do not require package-aware Point and Print.
    NotConfigured: remove the managed value; Windows does not impose this restriction
    through this policy. Omitted: leave unchanged. No state is selected by default.
.PARAMETER RestrictDriverInstallationToAdministrators
    'Limits print driver installation to Administrators'
    (RestrictDriverInstallationToAdministrators).
    Enabled: write 1; only administrators may install print drivers.
    Disabled: write 0; explicitly relax the administrator installation restriction.
    NotConfigured: remove the managed value; current patched Windows restricts
    driver installation to administrators by default. Omitted: leave unchanged.
    No state is selected by default. Approved servers do not grant driver-install
    rights. Preinstall approved drivers administratively for standard-user workflows.
.PARAMETER PrintDriverIsolation
    'Execute print drivers in isolated processes' (PrintDriverIsolationExecutionPolicy).
    Enabled: write 1; the spooler executes drivers in isolated processes by default,
    reducing the chance a driver failure crashes the spooler.
    Disabled: write 0; execute drivers in the spooler process.
    NotConfigured: remove the value; the documented default is isolation.
    Omitted: leave unchanged. No state is selected by default. Other driver/system
    settings can alter isolation. Does not affect drivers loaded by applications.
    Microsoft documents that no spooler restart is required for this setting.
.PARAMETER ApplicationDriverIsolation
    'Isolate print drivers from applications' (ApplicationDriverIsolation).
    Enabled: write 1; isolate driver components only in applications that support it.
    Disabled: write 0; load drivers within associated application processes.
    NotConfigured: remove the value; supporting applications use isolation by default.
    Omitted: leave unchanged. No state is selected by default. Does not affect drivers
    loaded by the spooler. Relaunch running applications after a policy change.
.EXAMPLE
    .\Configure-PointAndPrintPolicy.ps1 -PointAndPrintRestrictions Enabled -ApprovedServers 'print01.example.com;print02.example.com' -PackageApprovedServers Enabled -PackageServers 'print01.example.com;print02.example.com' -RestrictDriverInstallationToAdministrators Enabled
    Configure both approved-server lists while retaining warnings and elevation.
.EXAMPLE
    .\Configure-PointAndPrintPolicy.ps1 -PackagePointAndPrintOnly Enabled -PrintDriverIsolation Enabled -ApplicationDriverIsolation Enabled
    Require package-aware Point and Print and enable both types of driver isolation.
.EXAMPLE
    .\Configure-PointAndPrintPolicy.ps1 -PointAndPrintRestrictions NotConfigured -PackageApprovedServers NotConfigured
    Remove both managed server restrictions without changing the other policies.
.NOTES
    Requires elevation/SYSTEM and supported Windows; all settings use Computer policy.
    Evidence: target image's Printing.admx/matching English ADML and Microsoft references.
    Approved servers are not a universal printer allowlist; review driver security too.
    Writes Registry.pol/gpt.ini only; no downloads, gpupdate, printers or driver installs.
    Does not configure RDP redirection, spooler state, RPC, firewall or protected print mode.
    Validate policy and standard-user connection/driver-update behavior on the target image.
    Domain/MDM policy can override local settings; live Windows behavior is unverified.
    See README.md for mappings, build limitations and validation guidance.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-printing
.LINK
    https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-printers#pointandprintrestrictions
.LINK
    https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-printers#restrictdriverinstallationtoadministrators
#>
[CmdletBinding()]
param (
    [ValidateSet('Enabled', 'Disabled', 'NotConfigured')][string]$PointAndPrintRestrictions,
    [string[]]$ApprovedServers,
    [ValidateSet('WarnAndElevate', 'DoNotWarnOrElevate')][string]$NewConnectionPrompt = 'WarnAndElevate',
    [ValidateSet('WarnAndElevate', 'WarnOnly', 'DoNotWarnOrElevate')][string]$DriverUpdatePrompt = 'WarnAndElevate',
    [ValidateSet('Enabled', 'Disabled', 'NotConfigured')][string]$PackageApprovedServers,
    [string[]]$PackageServers,
    [ValidateSet('Enabled', 'Disabled', 'NotConfigured')][string]$PackagePointAndPrintOnly,
    [ValidateSet('Enabled', 'Disabled', 'NotConfigured')][string]$RestrictDriverInstallationToAdministrators,
    [ValidateSet('Enabled', 'Disabled', 'NotConfigured')][string]$PrintDriverIsolation,
    [ValidateSet('Enabled', 'Disabled', 'NotConfigured')][string]$ApplicationDriverIsolation
)

$ErrorActionPreference = 'Stop'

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
    then call Invoke-PolicyUpdate to flush the queue to Registry.pol and update gpt.ini.
    Policy refresh is deferred to deployed host startup/logon; gpupdate is not run.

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

function ConvertTo-ApprovedPrintServers {
    param([string[]]$Servers)
    $names = @($Servers | ForEach-Object { $_ -split ';' } | ForEach-Object { $_.Trim() })
    if (-not $names.Count) { throw 'An enabled server restriction requires at least one approved server FQDN.' }
    foreach ($server in $names) {
        if ($server.Length -gt 253 -or $server -notmatch '^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$' -or
            $server -match '^\d+\.\d+\.\d+\.\d+$') {
            throw "Invalid print server '$server'. Use an FQDN without UNC prefix, share, wildcard or port."
        }
    }
    if (($names -join ';').Length -gt 8192) { throw 'The approved server list exceeds 8192 characters.' }
    return $names | Select-Object -Unique
}

function Set-PrintPolicyValue {
    param([string]$Key, [string]$Name, [string]$State)
    if ($State -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath $Key -RegistryValue $Name
    }
    else {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $Key -RegistryValue $Name `
            -RegistryType DWORD -RegistryData ([int]($State -eq 'Enabled'))
    }
}

function Set-PointAndPrintServerPolicy {
    param (
        [string]$State, [string[]]$Servers,
        [string]$NewPrompt = 'WarnAndElevate', [string]$UpdatePrompt = 'WarnAndElevate'
    )
    $key = 'Software\Policies\Microsoft\Windows NT\Printers\PointAndPrint'
    if ($State -eq 'Enabled') { $names = @(ConvertTo-ApprovedPrintServers $Servers) }
    foreach ($name in @('TrustedServers', 'ServerList', 'InForest', 'NoWarningNoElevationOnInstall', 'UpdatePromptSettings')) {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath $key -RegistryValue $name
    }
    Set-PrintPolicyValue -Key $key -Name Restricted -State $State
    if ($State -ne 'Enabled') { return }
    $values = @{
        TrustedServers = 1
        InForest = 0
        NoWarningNoElevationOnInstall = [int]($NewPrompt -eq 'DoNotWarnOrElevate')
        UpdatePromptSettings = @{ WarnAndElevate = 0; WarnOnly = 1; DoNotWarnOrElevate = 2 }[$UpdatePrompt]
    }
    foreach ($name in $values.Keys) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $key -RegistryValue $name -RegistryType DWORD -RegistryData $values[$name]
    }
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $key -RegistryValue ServerList -RegistryType String -RegistryData ($names -join ';')
}

function Set-PackagePrintServerPolicy {
    param([string]$State, [string[]]$Servers)
    $key = 'Software\Policies\Microsoft\Windows NT\Printers\PackagePointAndPrint'
    if ($State -eq 'Enabled') { $names = @(ConvertTo-ApprovedPrintServers $Servers) }
    Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath "$key\ListofServers"
    Set-PrintPolicyValue -Key $key -Name PackagePointAndPrintServerList -State $State
    if ($State -eq 'Enabled') {
        foreach ($server in $names) {
            Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath "$key\ListofServers" `
                -RegistryValue $server -RegistryType String -RegistryData $server
        }
    }
}

foreach ($option in @('ApprovedServers', 'NewConnectionPrompt', 'DriverUpdatePrompt')) {
    if ($PSBoundParameters.ContainsKey($option) -and $PointAndPrintRestrictions -ne 'Enabled') {
        throw "$option requires PointAndPrintRestrictions = Enabled."
    }
}
if ($PSBoundParameters.ContainsKey('PackageServers') -and $PackageApprovedServers -ne 'Enabled') {
    throw 'PackageServers requires PackageApprovedServers = Enabled.'
}
if ($PointAndPrintRestrictions -eq 'Enabled') { $null = ConvertTo-ApprovedPrintServers $ApprovedServers }
if ($PackageApprovedServers -eq 'Enabled') { $null = ConvertTo-ApprovedPrintServers $PackageServers }

$printersKey = 'Software\Policies\Microsoft\Windows NT\Printers'
$settings = @(
    @{ Parameter = 'PointAndPrintRestrictions'; Policy = 'PointAndPrint_Restrictions_Win7'; Key = "$printersKey\PointAndPrint"; Name = 'Restricted' },
    @{ Parameter = 'PackageApprovedServers'; Policy = 'PackagePointAndPrintServerList_Win7'; Key = "$printersKey\PackagePointAndPrint"; Name = 'PackagePointAndPrintServerList' },
    @{ Parameter = 'PackagePointAndPrintOnly'; Policy = 'PackagePointAndPrintOnly_Win7'; Key = "$printersKey\PackagePointAndPrint"; Name = 'PackagePointAndPrintOnly' },
    @{ Parameter = 'RestrictDriverInstallationToAdministrators'; Policy = 'RestrictDriverInstallationToAdministrators'; Key = "$printersKey\PointAndPrint"; Name = 'RestrictDriverInstallationToAdministrators' },
    @{ Parameter = 'PrintDriverIsolation'; Policy = 'PrintDriverIsolationExecutionPolicy'; Key = $printersKey; Name = 'PrintDriverIsolationExecutionPolicy' },
    @{ Parameter = 'ApplicationDriverIsolation'; Policy = 'ApplicationDriverIsolation'; Key = $printersKey; Name = 'ApplicationDriverIsolation' }
)
$selected = @($settings | Where-Object { $PSBoundParameters.ContainsKey($_.Parameter) })
if ($selected.Count) {
    [xml]$template = Get-Content -LiteralPath "$env:SystemRoot\PolicyDefinitions\Printing.admx" -Raw
    foreach ($setting in $selected) {
        $policy = $template.policyDefinitions.policies.policy | Where-Object name -eq $setting.Policy
        if ($policy.class -ne 'Machine' -or $policy.key -ne $setting.Key -or $policy.valueName -ne $setting.Name -or
            $policy.enabledValue.decimal.value -ne '1' -or $policy.disabledValue.decimal.value -ne '0') {
            throw "Installed Printing.admx does not match reviewed policy '$($setting.Policy)'."
        }
    }
    if ($NewConnectionPrompt -ne 'WarnAndElevate' -or $DriverUpdatePrompt -ne 'WarnAndElevate' -or
        $RestrictDriverInstallationToAdministrators -eq 'Disabled') {
        Write-Warning 'Selected settings weaken print-driver installation security. Approved servers do not make untrusted drivers safe.'
    }
    foreach ($setting in $selected) {
        $state = $PSBoundParameters[$setting.Parameter]
        switch ($setting.Parameter) {
            'PointAndPrintRestrictions' {
                Set-PointAndPrintServerPolicy -State $state -Servers $ApprovedServers -NewPrompt $NewConnectionPrompt -UpdatePrompt $DriverUpdatePrompt
            }
            'PackageApprovedServers' { Set-PackagePrintServerPolicy -State $state -Servers $PackageServers }
            default { Set-PrintPolicyValue -Key $setting.Key -Name $setting.Name -State $state }
        }
    }
    Invoke-PolicyUpdate
    Write-Output 'Printing policies staged. Validate effective policy and printing after deployed host startup.'
}