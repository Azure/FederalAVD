<#
.SYNOPSIS
    Stages Microsoft Edge computer policies for session-host images.
.DESCRIPTION
    Copies the bundled AdminTemplates ADMX/English ADML and writes mandatory machine
    policy to Registry.pol. Defaults are applied even when no parameters are supplied.
    Skipped parameters preserve existing policies; ResetPolicy removes selected settings.
.PARAMETER DeveloperTools
    'Control where developer tools can be used' (DeveloperToolsAvailability).
    Allowed (default) writes DWORD 1; Blocked writes 2; Unchanged preserves policy;
    NotConfigured removes it. Replaces the old AllowDeveloperTools Boolean.
.PARAMETER ResetPolicy
    Array of owned policy names, default empty. Removes the selected local policy after
    applying other defaults. Choices: SmartScreenAllowListDomains, PopupsAllowedForUrls,
    SearchProvider, DownloadRestrictions, HideFirstRunExperience, NonRemovableProfileEnabled,
    HttpsUpgradesEnabled, SSLErrorOverrides, AutoSelectCertificateForUrls. SearchProvider removes all managed
    search-provider values; SSLErrorOverrides removes the global value and origin list.
    Cannot combine a reset with explicit data for that same setting. Does not remove
    domain/MDM policy or unrelated values. Empty list data still means preserve.
.PARAMETER SmartScreenAllowListDomains
    'Configure the list of domains for which Microsoft Defender SmartScreen won't
    trigger warnings'. String array; each domain becomes a numbered REG_SZ entry in
    SmartScreenAllowListDomains. Default: portal.azure.com, core.windows.net,
    portal.azure.us, usgovcloudapi.net. A nonempty array replaces the managed list;
    $null or @() skips it and preserves existing policy, not an empty allowlist.
    Bypasses SmartScreen checks for matching resources/downloads: review the security
    impact. Microsoft documents management eligibility restrictions and ignores this
    policy when Defender for Endpoint is enabled; use Defender indicators there.
.PARAMETER PopupsAllowedForUrls
    'Allow pop-up windows on specific sites' (PopupsAllowedForUrls).
    String array of Edge URL patterns, not one comma-delimited string. Defaults:
    [*.]mil, [*.]gov, [*.]portal.azure.us, [*.]usgovcloudapi.net, [*.]azure.com,
    [*.]azure.net. A nonempty array replaces numbered REG_SZ list entries. $null or
    @() leaves existing entries unchanged. Does not globally enable pop-up windows.
.PARAMETER AutoSelectCertificateForUrls
    'Automatically select client certificates for these sites'. One rule per item, each
    a hashtable (or JSON string) with a content-setting URL pattern and filter object, for
    example @{ pattern = 'https://app.example.com'; filter = @{ ISSUER = @{ CN = 'Example CA' } } }.
    A nonempty array replaces the numbered REG_SZ list; omitted, $null or @() preserves it.
    An empty filter adds no certificate restriction beyond the server's request. Review
    patterns and filters carefully. Use ResetPolicy AutoSelectCertificateForUrls to remove it.
.PARAMETER SSLErrorOverrideAllowed
    Controls whether users can proceed from HTTPS warning pages. Allowed writes 1;
    Blocked writes 0; Unchanged preserves; NotConfigured removes the policy. A scoped
    origin list requires Blocked because the browser ignores the list otherwise.
.PARAMETER SSLErrorOverrideAllowedForOrigins
    HTTPS origin patterns for sites where users may proceed from certificate errors.
    A nonempty list is valid only with SSLErrorOverrideAllowed Blocked. This permits
    manual click-through; it does not trust the certificate or bypass validation.
    Empty preserves the existing managed list.
.PARAMETER DefaultSearchProviderEnabled
    'Enable the default search provider'. Nullable Boolean, default $null.
    True writes REG_DWORD 1; false writes 0, disabling address-bar default-provider
    search. Null/omitted skips the write and preserves existing policy. Configure
    $true explicitly when selecting a managed search provider. This is not a switch.
.PARAMETER ManagedSearchEngines
    'Manage Search Engines' (ManagedSearchEngines), stored as a JSON REG_SZ. Supply one
    hashtable per engine, or one JSON array string.
    Default empty: preserve existing policy. Written only when
    DefaultSearchProviderSearchURL is empty; a string is written verbatim and the engine
    schema is not validated. Use Edge's documented schema, up to 100 engines, with a default.
    Selecting managed engines removes the legacy provider URL/name/keyword/suggestion
    values. Cannot be combined with a nonempty DefaultSearchProviderSearchURL.
    Requires a supporting Edge version (100+); browser restart required.
.PARAMETER DefaultSearchProviderName
    'Default search provider name'. Optional display-name REG_SZ; default empty.
    Written only when this value AND DefaultSearchProviderSearchURL are non-whitespace.
    Selecting a single provider removes an omitted name. Does not independently
    select a provider; no search-mode selection preserves existing settings.
.PARAMETER DefaultSearchProviderKeyword
    'Default search provider keyword'. Optional REG_SZ address-bar shortcut; default
    empty. Written only with a non-whitespace DefaultSearchProviderSearchURL and a
    non-whitespace keyword. Selecting a single provider removes an omitted keyword.
.PARAMETER DefaultSearchProviderSearchURL
    'Default search provider search URL'. REG_SZ URL template containing {searchTerms},
    for example 'https://search.example.com/?q={searchTerms}'. Default empty: preserve
    existing settings. A non-whitespace value selects the legacy-provider branch,
    clearing ManagedSearchEngines and replacing name/keyword/suggestion fields.
    Also configure DefaultSearchProviderEnabled=$true. No URL/placeholder validation
    is performed. Omitted companion fields are removed in this branch.
.PARAMETER DefaultSearchProviderSuggestURL
    'Default search provider URL for suggestions'. Optional REG_SZ suggestion-service
    URL template containing {searchTerms}; default empty. Requires a non-whitespace
    DefaultSearchProviderSearchURL in this invocation; omitted when selecting a single
    provider means removal. No search-mode selection preserves it. Edge also
    requires an enabled default provider. This is not a global suggestion toggle.
.PARAMETER ExtensionSettings
    'Configure extension management settings' written to ExtensionSettings as JSON. Supply
    a hashtable keyed by extension ID, or a JSON object string.
    Empty preserves existing policy. This replaces the complete browser policy JSON,
    so include every managed extension; it is not merged. Use the vendor schema and
    the Microsoft MMR extension ID when configuring multimedia redirection.
.PARAMETER MultimediaRedirectionAllowedVideoSites
    Allowed video-redirection sites for the MMR extension, as a string array. They are
    stored semicolon-delimited; one already-delimited string also works. Empty preserves
    the extension policy value; use ResetPolicy MultimediaRedirection to remove it.
.PARAMETER MultimediaRedirectionAllowedCallSites
    Allowed call-redirection sites for the MMR extension, as a string array. Empty
    preserves the extension policy value.
.PARAMETER MultimediaRedirectionHideAdvancedSettings
    Nullable Boolean for the MMR extension's HideAdvancedSettings value. Null preserves
    it; true hides advanced controls and false shows them.
.EXAMPLE
    .\Configure-EdgePolicy.ps1 -DefaultSearchProviderEnabled $true -DefaultSearchProviderName 'Enterprise Search' -DefaultSearchProviderSearchURL 'https://search.example.com/?q={searchTerms}'
    Select a managed search provider while applying this artifact's other defaults.
.NOTES
    Requires elevation/SYSTEM, supported Edge and the complete bundled AdminTemplates.
    Uses mandatory Computer policy. Skipped values preserve policy; reset is explicit.
    Fixed policies include disabling automatic HTTPS upgrades; review README.md first.
    No runtime downloads or gpupdate. Validate edge://policy and a restarted browser.
    Domain/MDM policy and browser/profile eligibility can affect effective settings.
    WhatIf is not a complete no-write boundary; do not use it as a sandbox.
    Evidence: bundled msedge.admx/matching ADML and Microsoft's Edge policy reference.
    See README.md for mappings, fixed settings, prerequisites and validation details.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies
.LINK
    https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/managedsearchengines
.LINK
    https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/autoselectcertificateforurls
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/multimedia-redirection
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $false)]
    [ValidateSet('Allowed', 'Blocked', 'Unchanged', 'NotConfigured')]
    [string]$DeveloperTools = 'Allowed',

    [ValidateSet('SmartScreenAllowListDomains', 'PopupsAllowedForUrls', 'AutoSelectCertificateForUrls', 'SearchProvider', 'DownloadRestrictions', 'HideFirstRunExperience', 'NonRemovableProfileEnabled', 'HttpsUpgradesEnabled', 'ExtensionSettings', 'MultimediaRedirection', 'SSLErrorOverrides')]
    [string[]]$ResetPolicy = @(),

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#smartscreenallowlistdomains
    [Parameter(Mandatory = $false)]
    [string[]]$SmartScreenAllowListDomains = @('portal.azure.com','core.windows.net','portal.azure.us','usgovcloudapi.net'),

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#popupsallowedforurls
    [Parameter(Mandatory = $false)]
    [string[]]$PopupsAllowedForUrls = @('[*.]mil','[*.]gov','[*.]portal.azure.us','[*.]usgovcloudapi.net','[*.]azure.com','[*.]azure.net'),

    # Hashtables or JSON strings, one per rule.
    [object[]]$AutoSelectCertificateForUrls = @(),

    [ValidateSet('Allowed', 'Blocked', 'Unchanged', 'NotConfigured')]
    [string]$SSLErrorOverrideAllowed = 'Unchanged',

    [string[]]$SSLErrorOverrideAllowedForOrigins = @(),

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchproviderenabled
    # $null (default) leaves this policy unconfigured - address-bar search stays on and the
    # user can still pick their own provider unless ManagedSearchEngines/legacy fields force one.
    [Parameter(Mandatory = $false)]
    [Nullable[bool]]$DefaultSearchProviderEnabled = $null,

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/managedsearchengines
    # Search engine hashtables (or one JSON array string), one marked is_default. Leave empty to skip.
    # NOTE: do not also set DefaultSearchProviderSearchURL - Edge ignores ManagedSearchEngines if that policy is set.
    [Parameter(Mandatory = $false)]
    [object]$ManagedSearchEngines = '',

    # Simpler alternative to ManagedSearchEngines - enforces a single default provider.
    # Only written when DefaultSearchProviderSearchURL is non-empty. Do not set both this and
    # ManagedSearchEngines - see the NOTE above.
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidername
    [Parameter(Mandatory = $false)]
    [string]$DefaultSearchProviderName = '',

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchproviderkeyword
    [Parameter(Mandatory = $false)]
    [string]$DefaultSearchProviderKeyword = '',

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidersearchurl
    [Parameter(Mandatory = $false)]
    [string]$DefaultSearchProviderSearchURL = '',

    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidersuggesturl
    [Parameter(Mandatory = $false)]
    [string]$DefaultSearchProviderSuggestURL = '',

    # Hashtable keyed by extension ID, or a JSON object string.
    [Parameter(Mandatory = $false)]
    [object]$ExtensionSettings = '',

    [Parameter(Mandatory = $false)]
    [string[]]$MultimediaRedirectionAllowedVideoSites = @(),

    [Parameter(Mandatory = $false)]
    [string[]]$MultimediaRedirectionAllowedCallSites = @(),

    [Parameter(Mandatory = $false)]
    [Nullable[bool]]$MultimediaRedirectionHideAdvancedSettings = $null
)

# Policy registry values are text, so convert native PowerShell values here.
if ($ManagedSearchEngines -isnot [string]) {
    $engines = @($ManagedSearchEngines | Where-Object { $null -ne $_ })
    $ManagedSearchEngines = if ($engines.Count) { ConvertTo-Json -InputObject $engines -Compress -Depth 20 } else { '' }
}
if ($null -ne $ExtensionSettings -and $ExtensionSettings -isnot [string]) {
    if ($ExtensionSettings -isnot [System.Collections.IDictionary]) { throw 'ExtensionSettings must be a hashtable or a JSON string.' }
    $ExtensionSettings = ConvertTo-Json -InputObject $ExtensionSettings -Compress -Depth 20
}
if ($null -ne $AutoSelectCertificateForUrls) {
    $AutoSelectCertificateForUrls = @($AutoSelectCertificateForUrls | ForEach-Object {
            if ($_ -is [string]) { $_ } else { ConvertTo-Json -InputObject $_ -Compress -Depth 20 }
        })
}
[string]$MultimediaRedirectionAllowedVideoSites = $MultimediaRedirectionAllowedVideoSites -join ';'
[string]$MultimediaRedirectionAllowedCallSites = $MultimediaRedirectionAllowedCallSites -join ';'

if (-not [string]::IsNullOrWhiteSpace($ManagedSearchEngines) -and -not [string]::IsNullOrWhiteSpace($DefaultSearchProviderSearchURL)) {
    throw 'ManagedSearchEngines and DefaultSearchProviderSearchURL are mutually exclusive.'
}
foreach ($policyName in $ResetPolicy) {
    $hasMmrData = $PSBoundParameters.Keys | Where-Object { $_ -like 'MultimediaRedirection*' }
    $hasSslData = $PSBoundParameters.Keys | Where-Object { $_ -like 'SSLErrorOverride*' }
    if ($PSBoundParameters.ContainsKey($policyName) -or
        ($policyName -eq 'SearchProvider' -and @($PSBoundParameters.Keys | Where-Object { $_ -match '^(DefaultSearchProvider|ManagedSearchEngines)' }).Count) -or
        ($policyName -eq 'MultimediaRedirection' -and @($hasMmrData).Count) -or
        ($policyName -eq 'SSLErrorOverrides' -and @($hasSslData).Count)) {
        throw "ResetPolicy $policyName cannot be combined with explicit data for the same setting."
    }
}

if ($SSLErrorOverrideAllowedForOrigins.Count -gt 0 -and $SSLErrorOverrideAllowed -ne 'Blocked') {
    throw 'SSLErrorOverrideAllowed must be explicitly set to Blocked when SSLErrorOverrideAllowedForOrigins is supplied.'
}

foreach ($rule in $AutoSelectCertificateForUrls) {
    if ([string]::IsNullOrWhiteSpace($rule) -or -not $rule.TrimStart().StartsWith('{')) {
        throw 'Each AutoSelectCertificateForUrls entry must be a JSON object with a nonempty pattern string and a filter object.'
    }
    $parsedRule = ConvertFrom-Json -InputObject $rule -ErrorAction Stop
    if ($parsedRule -isnot [pscustomobject] -or
        $parsedRule.PSObject.Properties.Name -cnotcontains 'pattern' -or
        $parsedRule.pattern -isnot [string] -or [string]::IsNullOrWhiteSpace($parsedRule.pattern) -or
        $parsedRule.PSObject.Properties.Name -cnotcontains 'filter' -or
        $parsedRule.filter -isnot [pscustomobject]) {
        throw 'Each AutoSelectCertificateForUrls entry must be a JSON object with a nonempty pattern string and a filter object.'
    }
}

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
            $OutputFile = Join-Path $OutputDirectory -ChildPath $OutputFileName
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

#region Initialization
[string]$Script:Name = "Configure-EdgePolicy"
[string]$Script:TempDir = Join-Path -Path $env:Temp -ChildPath $Script:Name

New-Log -Path (Join-Path -Path "$env:SystemRoot\Logs" -ChildPath 'Configuration')
$ErrorActionPreference = 'Stop'
Write-Log -Category Info -Message "Starting '$PSCommandPath'."
#endregion

Write-Log -Category Info -Message "Running Script to Configure Microsoft Edge Policies."
$Script:EdgeAdmx = "$env:WINDIR\PolicyDefinitions\msedge.admx"
Copy-AdministrativeTemplates -TemplateRoot (Join-Path $PSScriptRoot 'AdminTemplates') -PolicyDefinitionsRoot "$env:WINDIR\PolicyDefinitions"
$Script:AdmxImported = Test-Path $Script:EdgeAdmx

Write-Log -Category Info -Message "Now Configuring Edge Group Policy."
If ($Script:AdmxImported) {
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#hidefirstrunexperience
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'HideFirstRunExperience' -RegistryType 'DWORD' -RegistryData 1
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#nonremovableprofileenabled
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'NonRemovableProfileEnabled' -RegistryType 'DWORD' -RegistryData 1
    # MSEdge.admx HttpsUpgradesEnabled (Edge 136+): DWORD 0 disables automatic upgrades.
    # This preserves HTTP compatibility; it does not prevent explicit HTTPS navigation.
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/httpsupgradesenabled
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'HttpsUpgradesEnabled' -RegistryData 0 -RegistryType DWORD
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#downloadrestrictions
    Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DownloadRestrictions' -RegistryType 'DWORD' -RegistryData 4
    if ($null -ne $SmartScreenAllowListDomains -and $SmartScreenAllowListDomains.Count -gt 0) {
        Clear-PolicyRegistryKeyValues -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge\SmartScreenAllowListDomains'
        $i = 1
        ForEach ($domain in $SmartScreenAllowListDomains) {
            Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge\SmartScreenAllowListDomains' -RegistryValue $i -RegistryType 'STRING' -RegistryData $domain
            $i++
        }
    }
    if ($null -ne $PopupsAllowedForUrls -and $PopupsAllowedForUrls.Count -gt 0) {
        Clear-PolicyRegistryKeyValues -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge\PopupsAllowedForUrls'
        $i = 1
        ForEach ($url in $PopupsAllowedForUrls) {
            Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge\PopupsAllowedForUrls' -RegistryValue $i -RegistryType 'STRING' -RegistryData $url
            $i++
        }
    }
    if ($null -ne $AutoSelectCertificateForUrls -and $AutoSelectCertificateForUrls.Count -gt 0) {
        # AutoSelectCertificateForUrls: an empty filter accepts any server-matching certificate.
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/autoselectcertificateforurls
        Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge\AutoSelectCertificateForUrls'
        $i = 1
        foreach ($rule in $AutoSelectCertificateForUrls) {
            Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge\AutoSelectCertificateForUrls' -RegistryValue $i -RegistryType STRING -RegistryData $rule
            $i++
        }
    }
    if ($DeveloperTools -in @('Allowed', 'Blocked')) {
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-browser-policies/developertoolsavailability
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DeveloperToolsAvailability' -RegistryType 'DWORD' -RegistryData (@{ Allowed = 1; Blocked = 2 }[$DeveloperTools])
    } elseif ($DeveloperTools -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue DeveloperToolsAvailability
    }
    if ($SSLErrorOverrideAllowed -in @('Allowed', 'Blocked')) {
        # The scoped origin list only takes effect when global click-through is disabled.
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-browser-policies/sslerroroverrideallowed
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue SSLErrorOverrideAllowed -RegistryType DWORD -RegistryData ([int]($SSLErrorOverrideAllowed -eq 'Allowed'))
    } elseif ($SSLErrorOverrideAllowed -eq 'NotConfigured') {
        Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue SSLErrorOverrideAllowed
    }
    if ($SSLErrorOverrideAllowedForOrigins.Count -gt 0) {
        Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge\SSLErrorOverrideAllowedForOrigins'
        $i = 1
        foreach ($origin in $SSLErrorOverrideAllowedForOrigins) {
            Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge\SSLErrorOverrideAllowedForOrigins' -RegistryValue $i -RegistryType STRING -RegistryData $origin
            $i++
        }
    }
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchproviderenabled
    if ($null -ne $DefaultSearchProviderEnabled) {
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DefaultSearchProviderEnabled' -RegistryType 'DWORD' -RegistryData ([int]$DefaultSearchProviderEnabled)
    }
    if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderSearchURL)) {
        foreach ($valueName in @('ManagedSearchEngines', 'DefaultSearchProviderName', 'DefaultSearchProviderKeyword', 'DefaultSearchProviderSuggestURL')) {
            Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue $valueName
        }
        # Legacy single-provider fields - only written when DefaultSearchProviderSearchURL is set.
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidersearchurl
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DefaultSearchProviderSearchURL' -RegistryType 'STRING' -RegistryData $DefaultSearchProviderSearchURL
        if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderName)) {
            Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DefaultSearchProviderName' -RegistryType 'STRING' -RegistryData $DefaultSearchProviderName
        }
        if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderKeyword)) {
            Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DefaultSearchProviderKeyword' -RegistryType 'STRING' -RegistryData $DefaultSearchProviderKeyword
        }
        if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderSuggestURL)) {
            Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'DefaultSearchProviderSuggestURL' -RegistryType 'STRING' -RegistryData $DefaultSearchProviderSuggestURL
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($ManagedSearchEngines)) {
        foreach ($valueName in @('DefaultSearchProviderSearchURL', 'DefaultSearchProviderName', 'DefaultSearchProviderKeyword', 'DefaultSearchProviderSuggestURL')) {
            Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue $valueName
        }
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/managedsearchengines
        Set-PolicyRegistryValue -Scope 'Computer' -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue 'ManagedSearchEngines' -RegistryType 'STRING' -RegistryData $ManagedSearchEngines
    }
    if (-not [string]::IsNullOrWhiteSpace($ExtensionSettings)) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue ExtensionSettings -RegistryType STRING -RegistryData $ExtensionSettings
    }
    $mmrPolicyKey = 'Software\Policies\Microsoft\Edge\3rdparty\extensions\joeclbldhdmoijbaagobkhlpfjglcihd\policy'
    if (-not [string]::IsNullOrWhiteSpace($MultimediaRedirectionAllowedVideoSites)) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $mmrPolicyKey -RegistryValue AllowedVideoRedirectionSites -RegistryType STRING -RegistryData $MultimediaRedirectionAllowedVideoSites
    }
    if (-not [string]::IsNullOrWhiteSpace($MultimediaRedirectionAllowedCallSites)) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $mmrPolicyKey -RegistryValue AllowedCallRedirectionSites -RegistryType STRING -RegistryData $MultimediaRedirectionAllowedCallSites
    }
    if ($null -ne $MultimediaRedirectionHideAdvancedSettings) {
        Set-PolicyRegistryValue -Scope Computer -RegistryKeyPath $mmrPolicyKey -RegistryValue HideAdvancedSettings -RegistryType DWORD -RegistryData ([int]$MultimediaRedirectionHideAdvancedSettings)
    }
    foreach ($policyName in $ResetPolicy) {
        if ($policyName -in @('SmartScreenAllowListDomains', 'PopupsAllowedForUrls', 'AutoSelectCertificateForUrls')) {
            Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath "Software\Policies\Microsoft\Edge\$policyName"
        } elseif ($policyName -eq 'MultimediaRedirection') {
            foreach ($valueName in @('AllowedVideoRedirectionSites', 'AllowedCallRedirectionSites', 'HideAdvancedSettings')) {
                Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath $mmrPolicyKey -RegistryValue $valueName
            }
        } elseif ($policyName -eq 'SSLErrorOverrides') {
            Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue SSLErrorOverrideAllowed
            Clear-PolicyRegistryKeyValues -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge\SSLErrorOverrideAllowedForOrigins'
        } else {
            $valueNames = if ($policyName -eq 'SearchProvider') { @('ManagedSearchEngines', 'DefaultSearchProviderEnabled', 'DefaultSearchProviderSearchURL', 'DefaultSearchProviderName', 'DefaultSearchProviderKeyword', 'DefaultSearchProviderSuggestURL') } else { @($policyName) }
            foreach ($valueName in $valueNames) {
                Remove-PolicyRegistryValue -Scope Computer -RegistryKeyPath 'Software\Policies\Microsoft\Edge' -RegistryValue $valueName
            }
        }
    }
    Invoke-PolicyUpdate
} Else {
    Write-Log -Category Warning -Message "Edge ADMX templates were not imported. Writing settings directly to registry."
    $edgeKey = 'HKLM:\Software\Policies\Microsoft\Edge'
    If (-not (Test-Path $edgeKey)) { New-Item -Path $edgeKey -Force | Out-Null }
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#hidefirstrunexperience
    Set-ItemProperty -Path $edgeKey -Name 'HideFirstRunExperience' -Value 1 -Type DWord -Force
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#nonremovableprofileenabled
    Set-ItemProperty -Path $edgeKey -Name 'NonRemovableProfileEnabled' -Value 1 -Type DWord -Force
    # Same HttpsUpgradesEnabled policy and encoding as the Registry.pol path above.
    Set-ItemProperty -Path $edgeKey -Name 'HttpsUpgradesEnabled' -Value 0 -Type DWord -Force
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#downloadrestrictions
    Set-ItemProperty -Path $edgeKey -Name 'DownloadRestrictions' -Value 4 -Type DWord -Force
    if ($null -ne $SmartScreenAllowListDomains -and $SmartScreenAllowListDomains.Count -gt 0) {
        Remove-Item -Path "$edgeKey\SmartScreenAllowListDomains" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "$edgeKey\SmartScreenAllowListDomains" -Force | Out-Null
        $i = 1
        ForEach ($domain in $SmartScreenAllowListDomains) {
            Set-ItemProperty -Path "$edgeKey\SmartScreenAllowListDomains" -Name $i -Value $domain -Type String -Force
            $i++
        }
    }
    if ($null -ne $PopupsAllowedForUrls -and $PopupsAllowedForUrls.Count -gt 0) {
        Remove-Item -Path "$edgeKey\PopupsAllowedForUrls" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "$edgeKey\PopupsAllowedForUrls" -Force | Out-Null
        $i = 1
        ForEach ($url in $PopupsAllowedForUrls) {
            Set-ItemProperty -Path "$edgeKey\PopupsAllowedForUrls" -Name $i -Value $url -Type String -Force
            $i++
        }
    }
    if ($null -ne $AutoSelectCertificateForUrls -and $AutoSelectCertificateForUrls.Count -gt 0) {
        $certificateKey = "$edgeKey\AutoSelectCertificateForUrls"
        if (Test-Path -LiteralPath $certificateKey) {
            Remove-Item -LiteralPath $certificateKey -Recurse -Force -ErrorAction Stop
        }
        New-Item -Path $certificateKey -Force -ErrorAction Stop | Out-Null
        $i = 1
        foreach ($rule in $AutoSelectCertificateForUrls) {
            Set-ItemProperty -Path $certificateKey -Name $i -Value $rule -Type String -Force -ErrorAction Stop
            $i++
        }
    }
    if ($DeveloperTools -in @('Allowed', 'Blocked')) {
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-browser-policies/developertoolsavailability
        Set-ItemProperty -Path $edgeKey -Name 'DeveloperToolsAvailability' -Value (@{ Allowed = 1; Blocked = 2 }[$DeveloperTools]) -Type DWord -Force
    } elseif ($DeveloperTools -eq 'NotConfigured') {
        Remove-ItemProperty -LiteralPath $edgeKey -Name DeveloperToolsAvailability -ErrorAction SilentlyContinue
    }
    if ($SSLErrorOverrideAllowed -in @('Allowed', 'Blocked')) {
        Set-ItemProperty -Path $edgeKey -Name SSLErrorOverrideAllowed -Value ([int]($SSLErrorOverrideAllowed -eq 'Allowed')) -Type DWord -Force
    } elseif ($SSLErrorOverrideAllowed -eq 'NotConfigured') {
        Remove-ItemProperty -LiteralPath $edgeKey -Name SSLErrorOverrideAllowed -ErrorAction SilentlyContinue
    }
    if ($SSLErrorOverrideAllowedForOrigins.Count -gt 0) {
        Remove-Item -Path "$edgeKey\SSLErrorOverrideAllowedForOrigins" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "$edgeKey\SSLErrorOverrideAllowedForOrigins" -Force | Out-Null
        $i = 1
        foreach ($origin in $SSLErrorOverrideAllowedForOrigins) {
            Set-ItemProperty -Path "$edgeKey\SSLErrorOverrideAllowedForOrigins" -Name $i -Value $origin -Type String -Force
            $i++
        }
    }
    # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchproviderenabled
    if ($null -ne $DefaultSearchProviderEnabled) {
        Set-ItemProperty -Path $edgeKey -Name 'DefaultSearchProviderEnabled' -Value ([int]$DefaultSearchProviderEnabled) -Type DWord -Force
    }
    if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderSearchURL)) {
        foreach ($valueName in @('ManagedSearchEngines', 'DefaultSearchProviderName', 'DefaultSearchProviderKeyword', 'DefaultSearchProviderSuggestURL')) {
            Remove-ItemProperty -LiteralPath $edgeKey -Name $valueName -ErrorAction SilentlyContinue
        }
        # Legacy single-provider fields - only written when DefaultSearchProviderSearchURL is set.
        Set-ItemProperty -Path $edgeKey -Name 'DefaultSearchProviderSearchURL' -Value $DefaultSearchProviderSearchURL -Type String -Force
        if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderName)) {
            Set-ItemProperty -Path $edgeKey -Name 'DefaultSearchProviderName' -Value $DefaultSearchProviderName -Type String -Force
        }
        if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderKeyword)) {
            Set-ItemProperty -Path $edgeKey -Name 'DefaultSearchProviderKeyword' -Value $DefaultSearchProviderKeyword -Type String -Force
        }
        if (-not [string]::IsNullOrWhiteSpace($DefaultSearchProviderSuggestURL)) {
            Set-ItemProperty -Path $edgeKey -Name 'DefaultSearchProviderSuggestURL' -Value $DefaultSearchProviderSuggestURL -Type String -Force
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($ManagedSearchEngines)) {
        foreach ($valueName in @('DefaultSearchProviderSearchURL', 'DefaultSearchProviderName', 'DefaultSearchProviderKeyword', 'DefaultSearchProviderSuggestURL')) {
            Remove-ItemProperty -LiteralPath $edgeKey -Name $valueName -ErrorAction SilentlyContinue
        }
        # https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/managedsearchengines
        Set-ItemProperty -Path $edgeKey -Name 'ManagedSearchEngines' -Value $ManagedSearchEngines -Type String -Force
    }
    if (-not [string]::IsNullOrWhiteSpace($ExtensionSettings)) {
        Set-ItemProperty -Path $edgeKey -Name ExtensionSettings -Value $ExtensionSettings -Type String -Force
    }
    $mmrPolicyKey = 'HKLM:\Software\Policies\Microsoft\Edge\3rdparty\extensions\joeclbldhdmoijbaagobkhlpfjglcihd\policy'
    if (-not [string]::IsNullOrWhiteSpace($MultimediaRedirectionAllowedVideoSites) -or
        -not [string]::IsNullOrWhiteSpace($MultimediaRedirectionAllowedCallSites) -or
        $null -ne $MultimediaRedirectionHideAdvancedSettings) {
        $null = New-Item -Path $mmrPolicyKey -Force -ErrorAction Stop
        if (-not [string]::IsNullOrWhiteSpace($MultimediaRedirectionAllowedVideoSites)) {
            Set-ItemProperty -Path $mmrPolicyKey -Name AllowedVideoRedirectionSites -Value $MultimediaRedirectionAllowedVideoSites -Type String -Force
        }
        if (-not [string]::IsNullOrWhiteSpace($MultimediaRedirectionAllowedCallSites)) {
            Set-ItemProperty -Path $mmrPolicyKey -Name AllowedCallRedirectionSites -Value $MultimediaRedirectionAllowedCallSites -Type String -Force
        }
        if ($null -ne $MultimediaRedirectionHideAdvancedSettings) {
            Set-ItemProperty -Path $mmrPolicyKey -Name HideAdvancedSettings -Value ([int]$MultimediaRedirectionHideAdvancedSettings) -Type DWord -Force
        }
    }
    foreach ($policyName in $ResetPolicy) {
        if ($policyName -eq 'AutoSelectCertificateForUrls') {
            $certificateKey = "$edgeKey\AutoSelectCertificateForUrls"
            if (Test-Path -LiteralPath $certificateKey) {
                Remove-Item -LiteralPath $certificateKey -Recurse -Force -ErrorAction Stop
            }
        } elseif ($policyName -in @('SmartScreenAllowListDomains', 'PopupsAllowedForUrls')) {
            Remove-Item -LiteralPath "$edgeKey\$policyName" -Recurse -Force -ErrorAction SilentlyContinue
        } elseif ($policyName -eq 'MultimediaRedirection') {
            foreach ($valueName in @('AllowedVideoRedirectionSites', 'AllowedCallRedirectionSites', 'HideAdvancedSettings')) {
                Remove-ItemProperty -LiteralPath $mmrPolicyKey -Name $valueName -ErrorAction SilentlyContinue
            }
        } elseif ($policyName -eq 'SSLErrorOverrides') {
            Remove-ItemProperty -LiteralPath $edgeKey -Name SSLErrorOverrideAllowed -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath "$edgeKey\SSLErrorOverrideAllowedForOrigins" -Recurse -Force -ErrorAction SilentlyContinue
        } else {
            $valueNames = if ($policyName -eq 'SearchProvider') { @('ManagedSearchEngines', 'DefaultSearchProviderEnabled', 'DefaultSearchProviderSearchURL', 'DefaultSearchProviderName', 'DefaultSearchProviderKeyword', 'DefaultSearchProviderSuggestURL') } else { @($policyName) }
            foreach ($valueName in $valueNames) {
                Remove-ItemProperty -LiteralPath $edgeKey -Name $valueName -ErrorAction SilentlyContinue
            }
        }
    }
}
Write-Log -Category Info -Message "Edge Group Policy Configuration Complete."
Remove-Item -Path $Script:TempDir -Recurse -Force -ErrorAction SilentlyContinue
