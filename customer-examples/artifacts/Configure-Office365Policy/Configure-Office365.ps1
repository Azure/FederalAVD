<#
.SYNOPSIS
    Configures Microsoft 365 / Office 365 group policy settings on AVD session host images.

.DESCRIPTION
    Applies Office 365 / Microsoft 365 machine and user policy settings during image build
    using a built-in Registry.pol (PReg format) direct writer -- no LGPO.exe required.

    The following Computer-scope policies are always applied:

      HideUpdateNotifications    - Hides the in-app "Updates available" notification bar
                                   so users are not prompted to update Office manually.
      HideEnableDisableUpdates   - Removes the Enable/Disable Updates menu option from
                                   Office apps, preventing users from changing update state.

    By default, also sets:

      EnableAutomaticUpdates = 0 - Disables background Office update downloads and
                                   installs. Recommended when Office is baked into the
                                   image and updated via image refresh rather than
                                   click-to-run self-update.

    The following User-scope policies are applied via Registry.pol (applied to all users
    who log on to the session host):

      InsiderSlabBehavior = 2    - Suppresses insider program prompts in Office apps.
      Cached Exchange Mode       - Enables Outlook Cached Exchange Mode and sets the
                                   email sync window (SyncWindowSetting / SyncWindowSettingDays)
                                   based on the -EmailCacheTime parameter.

    Calendar sync settings are written directly to the Default User hive because
    CalendarSyncWindowSetting and CalendarSyncWindowSettingMonths are NOT ADMX-backed
    (Outlook reads them from Software\Microsoft\Office\16.0\Outlook\Cached Mode, not the
    Policies path). Writing to the Default User hive ensures every new user profile on the
    session host picks up the values at first logon.

    Copies the bundled AdminTemplates folder to PolicyDefinitions, requiring office16.admx
    and outlk16.admx. Missing staged files or copy failures stop configuration; no runtime
    download or installer extraction is performed. All policies use Registry.pol;
    there is no direct-registry policy fallback.

.PARAMETER AutomaticUpdates
    'Enable Automatic Updates' (L_EnableAutomaticUpdates), Computer policy.
    Choices: Disabled (default, REG_DWORD EnableAutomaticUpdates=0), Enabled (=1),
    Unchanged (no write), NotConfigured (remove the managed policy value).
    Applies to Click-to-Run, not MSI Office. Removal restores policy fallback, not an
    explicit enable; installation configuration and other management still apply.
    HideUpdateNotifications=1 and HideEnableDisableUpdates=1 are applied either way.
    Disabled follows Microsoft's AVD image guidance and requires a regularly patched
    image replacement lifecycle or approved maintenance outside active user sessions.

.PARAMETER EmailCacheTime
    'Cached Exchange Mode Sync Settings' (L_CachedExchangeModeSyncSlider), User policy.
    Choices: Unchanged, NotConfigured, '3 days', '1 week', '2 weeks', '1 month' (default),
    '3 months', '6 months', '12 months', '24 months', '36 months', '60 months', 'All'.
    Writes REG_DWORD SyncWindowSetting/SyncWindowSettingDays pairs: days map to 0/3,
    0/7, 0/14; month choices map to their month count/0; All maps to 0/0.
    Unchanged preserves both values. NotConfigured removes both managed window values
    and removes Cached Mode Enable unless active calendar windowing requires Enable=1.
    Removal does not explicitly configure Online mode or erase the OST.
    The ADML describes 12 months when the policy is genuinely disabled/unconfigured.
    Smaller windows limit offline availability and OST growth, not server retention;
    they do not guarantee smaller existing FSLogix containers or faster sign-in.

.PARAMETER CalendarWindowScope
    Non-ADMX Outlook preference CalendarSyncWindowSetting, REG_DWORD in Default User:
    Disabled=0, PrimaryCalendar=1 (default), AllCalendars=2.
    Unchanged skips both calendar preferences. NotConfigured removes both preferences
    from Default User. Disabled disables calendar windowing, NOT calendar sync, and
    leaves an existing months value dormant. Active scope writes CalendarWindowMonths.
    These are the documented registry choices, not a Group Policy dropdown.
    Only seeds new profiles; existing users/FSLogix profiles are not updated by this
    preference write. Microsoft's documented native default when absent is 0.

.PARAMETER CalendarWindowMonths
    Non-ADMX CalendarSyncWindowSettingMonths preference, REG_DWORD months.
    Integer choices: 1 (default), 3, 6, 12. Written only for PrimaryCalendar/AllCalendars.
    Explicitly supplying months with Disabled, Unchanged or NotConfigured fails before
    any writes. The unused default does not enable Cached Mode. Microsoft's documented
    native default is 6 months,
    which differs from this artifact's 1-month default. Existing downloaded calendar
    content is not cleaned up by these preferences; see Microsoft's resync guidance.

.PARAMETER OutlookAlwaysEnabledAddins
    Compatibility shortcut for OutlookManagedAddins with every ProgID set to REG_SZ '1'.
    A nonempty array replaces the local managed list. Cannot combine with
    OutlookManagedAddins or a state other than Enabled. Empty/omitted preserves it.

.PARAMETER OutlookManagedAddins
    Classic Outlook 'List of managed add-ins' (L_ListOfManagedAddins), User policy.
    Array of single-entry hashtables mapping exact COM add-in ProgIDs to 0 (blocked),
    1 (always enabled), or 2 (user configurable, exempt from the unmanaged block).
    Enabled replaces the local list with delete-all followed by REG_SZ entries.
    No policyon is emitted: owner-approved exception follows the tested editor.
    Does not install add-ins or guarantee loading; crashes/failures need correction.

.PARAMETER OutlookManagedAddinsState
    Enabled (default) replaces a nonempty supplied list; empty/omitted preserves it.
    Unchanged preserves the list. Disabled writes only a delete-all directive.
    NotConfigured removes this key's entries from User Registry.pol, including
    any prior directive or policyon; policy refresh releases local management.
    Supplied entries with Disabled, NotConfigured or Unchanged are rejected.
    These states do not change the independent Block all unmanaged add-ins policy.

.PARAMETER OutlookBlockUnmanagedAddins
    'Block all unmanaged add-ins' (L_BlockAllUnmanagedAddins), User policy.
    Unchanged (default) performs no write/removal. Enabled writes restricttolist
    DWORD 1, Disabled writes 0, NotConfigured removes the local managed value.
    Enabled blocks every COM add-in except managed entries set to 1 or 2.
    With no permitted managed entries, all COM add-ins are blocked.

.PARAMETER SkypePasswordStorage
    Skype for Business 'Allow storage of user passwords' (L_PolicySavePassword),
    Computer policy. Unchanged (default) does not modify it; Enabled writes
    savepassword=1, Disabled writes 0, and NotConfigured removes the local value.
    Server in-band provisioning can override Computer policy. This is not a Teams
    setting and does not control Windows credential storage generally.

.EXAMPLE
    .\Configure-Office365.ps1 -EmailCacheTime '3 months' -CalendarWindowMonths 3
    Disable Click-to-Run automatic updates and stage three-month mail/calendar windows.
.EXAMPLE
    .\Configure-Office365.ps1 -OutlookAlwaysEnabledAddins @('Vendor.ProductAddin')
    Set the named classic Outlook COM add-in to always enabled in User policy.
.EXAMPLE
    .\Configure-Office365.ps1 -OutlookManagedAddins @(@{'Vendor.Required'=1}, @{'Vendor.Blocked'=0}, @{'Vendor.Optional'=2}) -OutlookBlockUnmanagedAddins Enabled
    Replace the managed list and block all other classic Outlook COM add-ins.
.EXAMPLE
    .\Configure-Office365.ps1 -OutlookManagedAddinsState NotConfigured -OutlookBlockUnmanagedAddins NotConfigured
    Remove both local Outlook add-in policies; other Office settings still apply.
.EXAMPLE
    .\Configure-Office365.ps1 -SkypePasswordStorage Disabled
    Prevent Skype for Business from storing passwords, subject to server provisioning.
.EXAMPLE
    .\Configure-Office365.ps1 -AutomaticUpdates Unchanged -EmailCacheTime Unchanged -CalendarWindowScope Unchanged
    Preserve configurable values while still applying the artifact's fixed Office policies.
.EXAMPLE
    .\Configure-Office365.ps1 -AutomaticUpdates NotConfigured -EmailCacheTime NotConfigured -CalendarWindowScope NotConfigured
    Remove managed update/mail policy and Default User calendar preferences.
.EXAMPLE
    .\Configure-Office365.ps1 -WhatIf
    Preview the operation without logging, copying templates, writing policy or mounting hives.

.NOTES
    Requires elevation/SYSTEM, installed Microsoft 365 Apps and bundled AdminTemplates.
    Uses Computer/User Registry.pol; calendar preferences seed Default User only.
    Targets classic Outlook, not new Outlook. Existing FSLogix profiles are not reseeded.
    Defaults follow Microsoft's AVD image guidance; disabled updates require a patched
    image replacement or approved maintenance lifecycle. This artifact does not patch Office.
    Does not run gpupdate. Validate effective policy and Outlook after startup/sign-in.
    Domain/MDM policy can override local settings. WhatIf returns before all writes.
    Evidence: bundled Office/Outlook ADMX and matching ADML; Microsoft references below.
    Managed-list exception: editor observed on Windows build 26300.10191 and
    Microsoft 365 Apps x64 16.0.20827.20002; see README for evidence and limits.
    Script-generated policy and unmanaged blocking require representative live testing.
    See README.md for ADMX/ADML evidence, registry mappings and validation guidance.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/install-office-on-wvd-master-image
.LINK
    https://learn.microsoft.com/en-us/microsoft-365-apps/updates/configure-update-settings-microsoft-365-apps
.LINK
    https://support.microsoft.com/help/3115009
.LINK
    https://learn.microsoft.com/en-us/troubleshoot/outlook/performance/performance-issues-if-too-many-items-or-folders
.LINK
    https://learn.microsoft.com/en-us/office/vba/outlook/concepts/getting-started/support-for-keeping-add-ins-enabled
.LINK
    https://learn.microsoft.com/en-us/skypeforbusiness/deploy/deploy-clients/configure-client-bootstrapping-policies
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (

    [ValidateSet('Enabled', 'Disabled', 'Unchanged', 'NotConfigured')]
    [string]$AutomaticUpdates = 'Disabled',

    [ValidateSet("Unchanged", "NotConfigured", "3 days", "1 week", "2 weeks", "1 month", "3 months", "6 months", "12 months", "24 months", "36 months", "60 months", "All")]
    [string]$EmailCacheTime = "1 month",

    [ValidateSet('Disabled', 'PrimaryCalendar', 'AllCalendars', 'Unchanged', 'NotConfigured')]
    [string]$CalendarWindowScope = 'PrimaryCalendar',

    [ValidateSet(1, 3, 6, 12)]
    [int]$CalendarWindowMonths = 1,

    [string[]]$OutlookAlwaysEnabledAddins = @(),

    [hashtable[]]$OutlookManagedAddins = @(),

    [ValidateSet('Enabled', 'Disabled', 'Unchanged', 'NotConfigured')]
    [string]$OutlookManagedAddinsState = 'Enabled',

    [ValidateSet('Enabled', 'Disabled', 'Unchanged', 'NotConfigured')]
    [string]$OutlookBlockUnmanagedAddins = 'Unchanged',

    [ValidateSet('Enabled', 'Disabled', 'Unchanged', 'NotConfigured')]
    [string]$SkypePasswordStorage = 'Unchanged'
)


#region Functions

Function Get-InternetFile {
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true, Position = 0)]
        [uri]$Url,
        [Parameter(Mandatory = $true, Position = 1)]
        [string]$OutputDirectory,
        [Parameter(Mandatory = $false, Position = 2)]
        [string]$OutputFileName
    )

    Begin {
        $ProgressPreference = 'SilentlyContinue'
        ## Get the name of this function and write header
        [string]${CmdletName} = $PSCmdlet.MyInvocation.MyCommand.Name
        Write-Log -Message "Starting ${CmdletName} with the following parameters: $PSBoundParameters"
    }
    Process {

        $start_time = Get-Date

        If (!$OutputFileName) {
            Write-Log -Message "${CmdletName}: No OutputFileName specified. Trying to get file name from URL."
            If ((split-path -path $Url -leaf).Contains('.')) {
                $OutputFileName = split-path -path $url -leaf
                Write-Log -Message "${CmdletName}: Url contains file name - '$OutputFileName'."
            }
            Else {
                Write-Log -Message "${CmdletName}: Url does not contain file name. Trying 'Location' Response Header."
                $request = [System.Net.WebRequest]::Create($url)
                $request.AllowAutoRedirect = $false
                $response = $request.GetResponse()
                $Location = $response.GetResponseHeader("Location")
                If ($Location) {
                    $OutputFileName = [System.IO.Path]::GetFileName($Location)
                    Write-Log -Message "${CmdletName}: File Name from 'Location' Response Header is '$OutputFileName'."
                }
                Else {
                    Write-Log -Message "${CmdletName}: No 'Location' Response Header returned. Trying 'Content-Disposition' Response Header."
                    $result = Invoke-WebRequest -Method GET -Uri $Url -UseBasicParsing
                    $contentDisposition = $result.Headers.'Content-Disposition'
                    If ($contentDisposition) {
                        $OutputFileName = $contentDisposition.Split("=")[1].Replace("`"", "")
                        Write-Log -Message "${CmdletName}: File Name from 'Content-Disposition' Response Header is '$OutputFileName'."
                    }
                }
            }
        }

        If ($OutputFileName) { 
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $wc = New-Object System.Net.WebClient
            $OutputFile = Join-Path $OutputDirectory $OutputFileName
            Write-Log -Message "${CmdletName}: Downloading file at '$url' to '$OutputFile'."
            Try {
                $wc.DownloadFile($url, $OutputFile)
                $time = (Get-Date).Subtract($start_time).Seconds
                
                Write-Log -Message "${CmdletName}: Time taken: '$time' seconds."
                if (Test-Path -Path $outputfile) {
                    $totalSize = (Get-Item $outputfile).Length / 1MB
                    Write-Log -Message "${CmdletName}: Download was successful. Final file size: '$totalsize' mb"
                    Return $OutputFile
                }
            }
            Catch {
                Write-Log -Category Error -Message "${CmdletName}: Error downloading file. Please check url."
                Return $Null
            }
        }
        Else {
            Write-Log -Category Error -Message "${CmdletName}: No OutputFileName specified. Unable to download file."
            Return $Null
        }
    }
    End {
        Write-Log -Message "Ending ${CmdletName}"
    }
}

Function Get-InternetUrl {
    [CmdletBinding()]
    Param (
        [Parameter(
            Mandatory,
            HelpMessage = "Specifies the website that contains a link to the desired download."
        )]
        [uri]$WebSiteUrl,

        [Parameter(
            Mandatory,
            HelpMessage = "Specifies the search string. Wildcard '*' can be used."    
        )]
        [string]$SearchString
    )

    $HTML = Invoke-WebRequest -Uri $WebSiteUrl -UseBasicParsing
    #First try to find search string in actual link href
    $Links = $HTML.Links
    $LinkHref = $HTML
    $LinkHref = $HTML.Links.Href | Get-Unique | Where-Object { $_ -like $SearchString }
    If ($LinkHref) {
        if ($LinkHref.Contains('http://') -or $LinkHref.Contains('https://')) {
            Return $LinkHref
        }
        Else {
            $LinkHref = $WebSiteUrl.AbsoluteUri + $LinkHref
            Return $LinkHref
        }
        Return $LinkHref
    }
    #If not found, try to find search string in the outer html
    $LinkHref = $Links | Where-Object { $_.OuterHTML -like $SearchString }
    If ($LinkHref) {
        Return $LinkHref.href
    }
    # Escape user input for regex and convert * to regex wildcard
    $escapedPattern = [Regex]::Escape($SearchString) -replace '\\\*', '[^""''\s>]*'
    # Match http or https URLs ending in the desired filename pattern
    $regex = "https?://[^""'\s>]*$escapedPattern"
    Return ([regex]::Matches($html.Content, $regex)).Value
}

Function Set-RegistryValue {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]
        $Name,
        [Parameter()]
        [string]
        $Path,
        [Parameter()]
        [string]$PropertyType,
        [Parameter()]
        $Value
    )
    Begin {
        Write-Log -message "[Set-RegistryValue]: Setting Registry Value: $Name"
    }
    Process {
        # Create the registry Key(s) if necessary.
        If (!(Test-Path -Path $Path)) {
            Write-Log -message "[Set-RegistryValue]: Creating Registry Key: $Path"
            New-Item -Path $Path -Force | Out-Null
        }
        # Check for existing registry setting
        $RemoteValue = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
        If ($RemoteValue) {
            # Get current Value
            $CurrentValue = Get-ItemPropertyValue -Path $Path -Name $Name
            Write-Log -message "[Set-RegistryValue]: Current Value of $($Path)\$($Name) : $CurrentValue"
            If ($Value -ne $CurrentValue) {
                Write-Log -message "[Set-RegistryValue]: Setting Value of $($Path)\$($Name) : $Value"
                Set-ItemProperty -Path $Path -Name $Name -Value $Value -Force | Out-Null
            }
            Else {
                Write-Log -message "[Set-RegistryValue]: Value of $($Path)\$($Name) is already set to $Value"
            }           
        }
        Else {
            Write-Log -message "[Set-RegistryValue]: Setting Value of $($Path)\$($Name) : $Value"
            New-ItemProperty -Path $Path -Name $Name -PropertyType $PropertyType -Value $Value -Force | Out-Null
        }
        Start-Sleep -Milliseconds 500
    }
    End {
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
            if ($q.RemoveKeyConfiguration) {
                # Not Configured removes policy records, rather than retaining a delete-all.
                foreach ($entry in @($existing | Where-Object { $_.Key -ieq $q.Key })) {
                    $null = $existing.Remove($entry)
                }
            }
            else {
                Set-PRegEntry -Entries $existing -Key $q.Key -Name $q.Name -Type $q.Type -Data $q.Data
            }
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

Function Invoke-WithDefaultUserHive {
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)]
        [string] $HivePath,

        [Parameter(Mandatory = $true)]
        [scriptblock] $ScriptBlock
    )

    Write-Log -Message "Loading default user hive from '$HivePath'."
    $null = reg load 'HKLM\DefaultUser' $HivePath 2>&1
    If ($LASTEXITCODE -ne 0) {
        throw "Failed to load default user hive from '$HivePath' (exit code [$LASTEXITCODE])."
    }

    Try {
        & $ScriptBlock
    }
    Finally {
        Write-Log -Message 'Unloading default user hive.'
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        $null = reg unload 'HKLM\DefaultUser' 2>&1
        If ($LASTEXITCODE -ne 0) {
            throw "Default user hive unload failed with exit code [$LASTEXITCODE]."
        }
    }
}

function Copy-AdministrativeTemplates {
    param([string]$TemplateRoot, [string]$PolicyDefinitionsRoot)

    $admxFiles = @(Get-ChildItem -LiteralPath $TemplateRoot -File -Filter '*.admx' -ErrorAction Stop)
    $admlFiles = @(Get-ChildItem -LiteralPath (Join-Path $TemplateRoot 'en-us') -File -Filter '*.adml' -ErrorAction Stop)
    if (-not $admxFiles.Count -or -not $admlFiles.Count) {
        throw 'Staged administrative templates must contain ADMX and English ADML files.'
    }
    $englishRoot = Join-Path $PolicyDefinitionsRoot 'en-us'
    $null = New-Item -Path $PolicyDefinitionsRoot, $englishRoot -ItemType Directory -Force -ErrorAction Stop
    Copy-Item -LiteralPath $admxFiles.FullName -Destination $PolicyDefinitionsRoot -Force -ErrorAction Stop
    Copy-Item -LiteralPath $admlFiles.FullName -Destination $englishRoot -Force -ErrorAction Stop
}

if ($PSBoundParameters.ContainsKey('CalendarWindowMonths') -and $CalendarWindowScope -notin @('PrimaryCalendar', 'AllCalendars')) {
    throw 'CalendarWindowMonths requires CalendarWindowScope PrimaryCalendar or AllCalendars.'
}
$addinNames = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$managedAddinEntries = [Collections.Generic.List[hashtable]]::new()
if ($OutlookAlwaysEnabledAddins.Count -gt 0 -and $OutlookManagedAddins.Count -gt 0) {
    throw 'Use OutlookManagedAddins or OutlookAlwaysEnabledAddins, not both.'
}
if (($OutlookAlwaysEnabledAddins.Count -gt 0 -or $OutlookManagedAddins.Count -gt 0) -and $OutlookManagedAddinsState -ne 'Enabled') {
    throw 'OutlookManagedAddins and OutlookAlwaysEnabledAddins require OutlookManagedAddinsState Enabled.'
}
foreach ($addin in $OutlookAlwaysEnabledAddins) {
    if ([string]::IsNullOrWhiteSpace($addin) -or $addin -ne $addin.Trim() -or
        $addin -match '[\\\x00-\x1f]' -or $addin.StartsWith('**') -or $addin -ieq 'policyon') {
        throw 'OutlookAlwaysEnabledAddins requires nonempty ProgIDs without surrounding whitespace or registry separators; policyon and ** names are reserved.'
    }
    if (-not $addinNames.Add($addin)) {
        throw "OutlookAlwaysEnabledAddins contains a duplicate ProgID: '$addin'."
    }
    $managedAddinEntries.Add(@{ ProgID = $addin; Value = '1' })
}
foreach ($item in $OutlookManagedAddins) {
    if ($null -eq $item -or $item.Count -ne 1) {
        throw 'OutlookManagedAddins requires an array of single-ProgID hashtables.'
    }
    $addin = @($item.Keys)[0]
    if ($addin -isnot [string] -or [string]::IsNullOrWhiteSpace($addin) -or $addin -ne $addin.Trim() -or
        $addin -match '[\\\x00-\x1f]' -or $addin.StartsWith('**') -or $addin -ieq 'policyon') {
        throw 'OutlookManagedAddins requires nonempty ProgIDs without surrounding whitespace or registry separators; policyon and ** names are reserved.'
    }
    $value = $item[$addin]
    if (($value -isnot [string] -and $value -isnot [int] -and $value -isnot [long]) -or [string]$value -notmatch '^[012]$') {
        throw "OutlookManagedAddins requires 0, 1 or 2 for '$addin'."
    }
    if (-not $addinNames.Add($addin)) {
        throw "OutlookManagedAddins contains a duplicate ProgID: '$addin'."
    }
    $managedAddinEntries.Add(@{ ProgID = $addin; Value = [string]$value })
}
if (-not $PSCmdlet.ShouldProcess('Local Office policy, administrative templates, and Default User preferences', 'Apply Office image configuration')) {
    return
}

#region Initialization
[string]$Script:Name = "Configure-Office365Policy"
[string]$Script:TempDir = Join-Path -Path $env:Temp -ChildPath $Script:Name
New-Log (Join-Path -Path $env:SystemRoot -ChildPath 'Logs')
$ErrorActionPreference = 'Stop'
Write-Log -category Info -message "Starting '$PSCommandPath'."
#endregion

Write-Log -category Info -message "Running Script to Configure Microsoft Office 365 Policies and registry settings."

$requiredTemplates = @('office16.admx', 'outlk16.admx', 'en-us/office16.adml', 'en-us/outlk16.adml')
if ($SkypePasswordStorage -ne 'Unchanged') {
    $requiredTemplates += @('lync16.admx', 'en-us/lync16.adml')
}
foreach ($template in $requiredTemplates) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "AdminTemplates/$template"))) {
        throw "Missing required staged template: $template"
    }
}
Copy-AdministrativeTemplates -TemplateRoot (Join-Path $PSScriptRoot 'AdminTemplates') -PolicyDefinitionsRoot "$env:WINDIR\PolicyDefinitions"

Write-Log -category Info -message "Now Configuring Office 365 Group Policy."

# Pre-compute values used by both the policy and direct-registry paths
$EnableCachedMode = ($EmailCacheTime -notin @('Unchanged', 'NotConfigured')) -or ($CalendarWindowScope -in @('PrimaryCalendar', 'AllCalendars'))
# outlk16.admx L_CachedExchangeModeSyncSlider requires both DWORD values, including zeros.
# Reset the day override for month/All selections; leave both untouched for Not Configured.
# https://support.microsoft.com/help/3115009
[Nullable[int]]$SyncWindowSetting = $null
[Nullable[int]]$SyncWindowSettingDays = if ($EmailCacheTime -notin @('Unchanged', 'NotConfigured')) { 0 } else { $null }
If ($EmailCacheTime -eq '3 days') { $SyncWindowSetting = 0; $SyncWindowSettingDays = 3 }
If ($EmailCacheTime -eq '1 week') { $SyncWindowSetting = 0; $SyncWindowSettingDays = 7 }
If ($EmailCacheTime -eq '2 weeks') { $SyncWindowSetting = 0; $SyncWindowSettingDays = 14 }
If ($EmailCacheTime -eq '1 month') { $SyncWindowSetting = 1 }
If ($EmailCacheTime -eq '3 months') { $SyncWindowSetting = 3 }
If ($EmailCacheTime -eq '6 months') { $SyncWindowSetting = 6 }
If ($EmailCacheTime -eq '12 months') { $SyncWindowSetting = 12 }
If ($EmailCacheTime -eq '24 months') { $SyncWindowSetting = 24 }
If ($EmailCacheTime -eq '36 months') { $SyncWindowSetting = 36 }
If ($EmailCacheTime -eq '60 months') { $SyncWindowSetting = 60 }
If ($EmailCacheTime -eq 'All') { $SyncWindowSetting = 0; $SyncWindowSettingDays = 0 }
# Calendar Sync Settings: https://support.microsoft.com/en-us/help/2768656/outlook-performance-issues-when-there-are-too-many-items-or-folders-in
[Nullable[int]]$CalendarSyncWindowSetting = switch ($CalendarWindowScope) {
    'Disabled' { 0 }
    'PrimaryCalendar' { 1 }
    'AllCalendars' { 2 }
    default { $null }
}

& {
    # --- User scope policies via Group Policy ---
    Write-Log -Message "Configuring Office 365 User scope policies via Group Policy."
    Set-PolicyRegistryValue -Scope User -RegistryKeyPath 'Software\Policies\Microsoft\Office\16.0\Common' -RegistryValue 'InsiderSlabBehavior' -RegistryType DWord -RegistryData 2
    If ($EnableCachedMode) {
        Write-Log -Message "Configuring Outlook Cached Mode."
        Set-PolicyRegistryValue -Scope User -RegistryKeyPath 'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode' -RegistryValue 'Enable' -RegistryType DWord -RegistryData 1
    }
    elseif ($EmailCacheTime -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope User -RegistryKeyPath 'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode' -RegistryValue 'Enable'
    }
    if ($EmailCacheTime -eq 'NotConfigured') {
        foreach ($valueName in @('SyncWindowSetting', 'SyncWindowSettingDays')) {
            Remove-PolicyRegistryValue -Scope User -RegistryKeyPath 'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode' -RegistryValue $valueName
        }
    }
    If ($null -ne $SyncWindowSetting) {
        Set-PolicyRegistryValue -Scope User -RegistryKeyPath 'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode' -RegistryValue 'SyncWindowSetting' -RegistryType DWORD -RegistryData $SyncWindowSetting
    }
    If ($null -ne $SyncWindowSettingDays) {
        Set-PolicyRegistryValue -Scope User -RegistryKeyPath 'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode' -RegistryValue 'SyncWindowSettingDays' -RegistryType DWORD -RegistryData $SyncWindowSettingDays
    }
    $addinKey = 'Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency\AddinList'
    if ($OutlookManagedAddinsState -eq 'NotConfigured') {
        Write-Log -Message 'Removing the local Outlook managed add-in list configuration.'
        $script:_PolQueue.Add(@{ Scope = 'User'; Key = $addinKey; RemoveKeyConfiguration = $true })
    }
    elseif ($OutlookManagedAddinsState -eq 'Disabled' -or $managedAddinEntries.Count -gt 0) {
        # L_ListOfManagedAddins: owner-approved editor encoding, no ADMX policyon=1.
        # REG_SZ 0/1/2 means blocked/always enabled/user configurable. See README evidence.
        # https://learn.microsoft.com/en-us/office/troubleshoot/office-suite-issues/office-add-in-not-loaded
        Write-Log -Message "Replacing the local Outlook managed add-in list ($($managedAddinEntries.Count) entries)."
        Clear-PolicyRegistryKeyValues -Scope User -RegistryKeyPath $addinKey
        foreach ($addin in $managedAddinEntries) {
            Set-PolicyRegistryValue -Scope User -RegistryKeyPath $addinKey -RegistryValue $addin.ProgID -RegistryType String -RegistryData $addin.Value
        }
    }
    # L_BlockAllUnmanagedAddins: User DWORD 1 blocks unlisted COM add-ins; 0 permits them.
    # https://learn.microsoft.com/office/troubleshoot/office-suite-issues/office-add-in-not-loaded
    $resiliencyKey = 'Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency'
    if ($OutlookBlockUnmanagedAddins -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope User -RegistryKeyPath $resiliencyKey -RegistryValue 'restricttolist'
    }
    elseif ($OutlookBlockUnmanagedAddins -ne 'Unchanged') {
        $restrictToList = if ($OutlookBlockUnmanagedAddins -eq 'Enabled') { 1 } else { 0 }
        Set-PolicyRegistryValue -Scope User -RegistryKeyPath $resiliencyKey -RegistryValue 'restricttolist' -RegistryType DWORD -RegistryData $restrictToList
    }
    # --- Computer scope policies via Group Policy ---
    Write-Log -Message "Configuring Office 365 Computer scope policies via Group Policy."
    $RegistryKeyPath = 'SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate'
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $RegistryKeyPath -RegistryValue 'HideUpdateNotifications' -RegistryType DWord -RegistryData 1
    Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $RegistryKeyPath -RegistryValue 'HideEnableDisableUpdates' -RegistryType DWord -RegistryData 1
    if ($AutomaticUpdates -in @('Enabled', 'Disabled')) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $RegistryKeyPath -RegistryValue 'EnableAutomaticUpdates' -RegistryType DWord -RegistryData ([int]($AutomaticUpdates -eq 'Enabled'))
    }
    elseif ($AutomaticUpdates -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath $RegistryKeyPath -RegistryValue 'EnableAutomaticUpdates'
    }
    # lync16.admx: Allow storage of user passwords; server provisioning has priority.
    # https://learn.microsoft.com/en-us/skypeforbusiness/deploy/deploy-clients/configure-client-bootstrapping-policies
    $skypeKey = 'SOFTWARE\Policies\Microsoft\Office\16.0\Lync'
    if ($SkypePasswordStorage -in @('Enabled', 'Disabled')) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $skypeKey -RegistryValue 'savepassword' -RegistryType DWord -RegistryData ([int]($SkypePasswordStorage -eq 'Enabled'))
    }
    elseif ($SkypePasswordStorage -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath $skypeKey -RegistryValue 'savepassword'
    }
    Invoke-PolicyUpdate
}

# CalendarSyncWindowSetting and CalendarSyncWindowSettingMonths are NOT ADMX-backed.
# Outlook reads them from the non-policy path: HKCU\Software\Microsoft\Office\16.0\Outlook\Cached Mode.
# See: https://support.microsoft.com/en-us/help/2768656
# Must be written directly to the default user hive so new user profiles pick them up.
If ($null -ne $CalendarSyncWindowSetting -or $CalendarWindowScope -eq 'NotConfigured') {
    $DefaultUserHive = "$env:SystemDrive\Users\Default\NTUSER.dat"
    $DefaultUserKeyPath = 'HKLM:\DefaultUser\Software\Microsoft\Office\16.0\Outlook\Cached Mode'
    Invoke-WithDefaultUserHive -HivePath $DefaultUserHive -ScriptBlock {
        if ($CalendarWindowScope -eq 'NotConfigured') {
            foreach ($valueName in @('CalendarSyncWindowSetting', 'CalendarSyncWindowSettingMonths')) {
                if ($null -ne (Get-ItemProperty -Path $DefaultUserKeyPath -Name $valueName -ErrorAction SilentlyContinue)) {
                    Remove-ItemProperty -Path $DefaultUserKeyPath -Name $valueName -Force -ErrorAction Stop
                }
            }
            return
        }
        If (-not (Test-Path $DefaultUserKeyPath)) { $null = New-Item -Path $DefaultUserKeyPath -Force }
        Set-ItemProperty -Path $DefaultUserKeyPath -Name 'CalendarSyncWindowSetting' -Value $CalendarSyncWindowSetting -Type DWord -Force
        If ($CalendarWindowScope -in @('PrimaryCalendar', 'AllCalendars')) {
            Set-ItemProperty -Path $DefaultUserKeyPath -Name 'CalendarSyncWindowSettingMonths' -Value $CalendarWindowMonths -Type DWord -Force
        }
    }
}
Write-Log -category Info -message "Completed Configuring Office 365 Group Policy."
Remove-Item -Path $Script:TempDir -Recurse -Force -ErrorAction SilentlyContinue
