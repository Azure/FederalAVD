<#
.SYNOPSIS
    Configures Azure Virtual Desktop session-host settings through policy or registry edits.

.DESCRIPTION
    Copies the bundled Azure Virtual Desktop administrative templates and English resources. Settings
    supported by installed machine ADMX definitions are written to Registry.pol; other
    settings are written directly to HKLM.
    Explicit NotConfigured settings are removed through the selected configuration path.
    Omitted policy parameters leave existing settings untouched.
    Enabling the managed Shortpath listener also configures its local UDP firewall rule.

.EXAMPLE
    .\Configure-AVDSessionHostPolicy.ps1 `
        -ServerToClientClipboard 'Allow plain text' -ClientToServerClipboard 'Allow plain text'

.PARAMETER ServerToClientClipboard
    Uses the dropdown labels from 'Restrict clipboard transfer from server to client'.
    Disabled turns off the restriction, allowing arbitrary clipboard content. NotConfigured
    removes the managed restriction. Omission leaves it unchanged.

.PARAMETER ClientToServerClipboard
    Uses the dropdown labels from 'Restrict clipboard transfer from client to server'.
    Disabled turns off the restriction, allowing arbitrary clipboard content. NotConfigured
    removes the managed restriction. Omission leaves it unchanged.

.NOTES
    Domain Group Policy and Intune can override Local Group Policy. Host-pool RDP and
    networking settings must also permit clipboard redirection and RDP Shortpath.
#>
[CmdletBinding()]
param (
    [ValidateSet('NotConfigured', 'Never', '1 Minute', '5 Minutes', '10 Minutes', '15 Minutes',
        '30 Minutes', '1 Hour', '2 Hours', '3 Hours', '6 Hours', '8 Hours', '12 Hours',
        '16 Hours', '18 Hours', '1 Day', '2 Days', '3 Days', '4 Days', '5 Days')]
    [string]$MaxIdleTime,

    [ValidateSet('NotConfigured', 'Never', '1 Minute', '5 Minutes', '10 Minutes', '15 Minutes',
        '30 Minutes', '1 Hour', '2 Hours', '3 Hours', '6 Hours', '8 Hours', '12 Hours',
        '16 Hours', '18 Hours', '1 Day', '2 Days', '3 Days', '4 Days', '5 Days')]
    [string]$MaxDisconnectionTime,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$EndSessionOnLimit,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$DisconnectOnLockMsIdentity,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$TimeZoneRedirection,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$RemoteAppShell,

    [ValidateSet('NotConfigured', 'Disabled', 'Disable clipboard transfers from server to client',
        'Allow plain text', 'Allow plain text and images',
        'Allow plain text, images and Rich Text Format',
        'Allow plain text, images, Rich Text Format and HTML')]
    [string]$ServerToClientClipboard,

    [ValidateSet('NotConfigured', 'Disabled', 'Disable clipboard transfers from client to server',
        'Allow plain text', 'Allow plain text and images',
        'Allow plain text, images and Rich Text Format',
        'Allow plain text, images, Rich Text Format and HTML')]
    [string]$ClientToServerClipboard,

    [ValidateSet('NotConfigured', 'Disabled', 'ClientOnly', 'ClientAndServer')]
    [string]$ScreenCaptureProtection,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$Watermarking,

    [ValidateRange(1, 10)]
    [int]$WatermarkingQrScale = 4,

    [ValidateRange(100, 9999)]
    [int]$WatermarkingOpacity = 2000,

    [ValidateRange(100, 1000)]
    [int]$WatermarkingWidthFactor = 320,

    [ValidateRange(100, 1000)]
    [int]$WatermarkingHeightFactor = 180,

    [ValidateSet('ConnectionId', 'DeviceId')]
    [string]$WatermarkingContent = 'ConnectionId',

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$HevcHardwareEncoding,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$GraphicsDataLogging,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$ManagedShortpathListener,

    [ValidateRange(1024, 65535)]
    [int]$ManagedShortpathPort = 3390,

    [ValidateNotNullOrEmpty()]
    [string[]]$ManagedShortpathRemoteAddress = @('Any'),

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$ShortpathClientPortRange,

    [ValidateRange(1024, 49151)]
    [int]$ShortpathClientPortBase = 38300,

    [ValidateRange(100, 64512)]
    [int]$ShortpathClientPortCount = 1000,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$ShortpathDirect,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$ShortpathPublic,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$ShortpathRelay,

    [Parameter(DontShow = $true)]
    [string]$GroupPolicyRoot = "$env:SystemRoot\System32\GroupPolicy",

    [Parameter(DontShow = $true)]
    [string]$PolicyDefinitionsRoot = "$env:SystemRoot\PolicyDefinitions"
)

$ErrorActionPreference = 'Stop'
$Script:Name = 'Configure-AVDSessionHostPolicy'
$PolicyKey = 'Software\Policies\Microsoft\Windows NT\Terminal Services'
$Utf16 = [System.Text.Encoding]::Unicode

function Write-Log {
    param (
        [ValidateSet('Info', 'Warning', 'Error')]
        [string]$Category = 'Info',

        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    $content = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')]`t$Category`t`t$Message"
    if (-not $env:SUPPRESS_FILELOG) {
        Add-Content -LiteralPath $Script:Log -Value $content -ErrorAction SilentlyContinue
    }

    switch ($Category) {
        'Info' { Write-Host $content }
        'Warning' { Write-Warning $content }
        'Error' { Write-Error $content -ErrorAction Continue }
    }
}

function New-Log {
    $logRoot = Join-Path $env:SystemRoot 'Logs'
    if ($env:SUPPRESS_FILELOG -eq '1') {
        return
    }

    if (-not (Test-Path -LiteralPath $logRoot)) {
        $null = New-Item -Path $logRoot -ItemType Directory -Force
    }

    $date = Get-Date -UFormat '%Y-%m-%d %H-%M-%S'
    $Script:Log = Join-Path $logRoot "$Script:Name-$date.log"
    Add-Content -LiteralPath $Script:Log -Value "Date`t`t`tCategory`t`tDetails"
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

function Get-SupportedPolicyValues {
    param (
        [string[]]$TemplateNames = @('TerminalServer.admx', 'terminalserver-avd.admx')
    )

    $supportedValues = @{}
    foreach ($templateName in $TemplateNames) {
        $templatePath = Join-Path $PolicyDefinitionsRoot $templateName
        if (-not (Test-Path -LiteralPath $templatePath -PathType Leaf)) {
            continue
        }
        try {
            [xml]$template = Get-Content -LiteralPath $templatePath -Raw
            foreach ($policy in $template.policyDefinitions.policies.policy) {
                if ($policy.class -notin @('Machine', 'Both') -or $policy.key -ine $PolicyKey) {
                    continue
                }
                if ($policy.valueName -and $policy.SelectSingleNode('./*[local-name()="enabledValue" or local-name()="disabledValue"]/*[local-name()="decimal"]')) {
                    $supportedValues[[string]$policy.valueName] = $true
                }
                foreach ($element in $policy.SelectNodes('./*[local-name()="elements"]/*')) {
                    if ($element.LocalName -in @('decimal', 'enum', 'boolean') -and $element.valueName -and
                        (-not $element.key -or $element.key -ieq $PolicyKey)) {
                        $supportedValues[[string]$element.valueName] = $true
                    }
                }
            }
        }
        catch {
            Write-Log -Category Warning -Message "Cannot read administrative template '$templatePath': $($_.Exception.Message). Unsupported settings will use direct registry edits."
        }
    }
    return $supportedValues
}

function Read-PolicyEntries {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $entries = [System.Collections.Generic.List[hashtable]]::new()
    if (-not (Test-Path -LiteralPath $Path)) {
        return , $entries
    }

    $raw = [System.IO.File]::ReadAllBytes($Path)
    if ($raw.Length -lt 8 -or [System.Text.Encoding]::ASCII.GetString($raw, 0, 4) -ne 'PReg') {
        throw "Invalid Registry.pol header: $Path"
    }

    $position = 8
    while ($position -lt $raw.Length) {
        if ($position + 1 -ge $raw.Length) { break }
        if ($raw[$position] -ne 0x5B -or $raw[$position + 1] -ne 0x00) {
            $position++
            continue
        }

        $position += 2
        $start = $position
        while ($position + 1 -lt $raw.Length -and -not ($raw[$position] -eq 0 -and $raw[$position + 1] -eq 0)) { $position += 2 }
        $key = $Utf16.GetString($raw, $start, $position - $start)
        $position += 4
        $start = $position
        while ($position + 1 -lt $raw.Length -and -not ($raw[$position] -eq 0 -and $raw[$position + 1] -eq 0)) { $position += 2 }
        $name = $Utf16.GetString($raw, $start, $position - $start)
        $position += 4
        $type = [BitConverter]::ToUInt32($raw, $position)
        $position += 6
        $size = [BitConverter]::ToUInt32($raw, $position)
        $position += 6
        $data = if ($size -gt 0) { [byte[]]$raw[$position..($position + $size - 1)] } else { [byte[]]@() }
        $position += $size + 2
        $entries.Add(@{ Key = $key; Name = $name; Type = $type; Data = $data })
    }

    return , $entries
}

function Set-PolicyDwordEntry {
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[hashtable]]$Entries,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter()]
        [AllowNull()]
        [Nullable[uint32]]$Value
    )

    $deleteName = "**Del.$Name"
    @($Entries | Where-Object { $_.Key -ieq $PolicyKey -and ($_.Name -ieq $Name -or $_.Name -ieq $deleteName) }) |
    ForEach-Object {
        $Entries.Remove($_) | Out-Null
        $script:PolicyEntriesChanged = $true
    }

    if (-not $script:SupportedPolicyValues.ContainsKey($Name)) {
        $registryPath = "HKLM:\$PolicyKey"
        if ($null -eq $Value) {
            if (Test-Path -LiteralPath $registryPath) {
                $currentValues = Get-ItemProperty -LiteralPath $registryPath
                if ($null -ne $currentValues.PSObject.Properties[$Name]) {
                    Remove-ItemProperty -LiteralPath $registryPath -Name $Name
                }
            }
            Write-Log -Message "Direct registry: $Name = Not Configured"
        }
        else {
            $null = New-Item -Path $registryPath -Force
            $null = New-ItemProperty -LiteralPath $registryPath -Name $Name -Value ([uint32]$Value) -PropertyType DWord -Force
            Write-Log -Message "Direct registry: $Name = $Value"
        }
        return
    }

    $script:PolicyEntriesChanged = $true
    if ($null -eq $Value) {
        $deleteData = $Utf16.GetBytes(' ' + [char]0)
        $Entries.Add(@{ Key = $PolicyKey; Name = $deleteName; Type = [uint32]1; Data = $deleteData })
        Write-Log -Message "Local Group Policy: $Name = Not Configured"
        return
    }

    $Entries.Add(@{ Key = $PolicyKey; Name = $Name; Type = [uint32]4; Data = [BitConverter]::GetBytes([uint32]$Value) })
    Write-Log -Message "Local Group Policy: $Name = $Value"
}

function Write-PolicyEntries {
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[hashtable]]$Entries,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $stream = [System.IO.MemoryStream]::new()
    $writer = [System.IO.BinaryWriter]::new($stream)
    try {
        $writer.Write([System.Text.Encoding]::ASCII.GetBytes('PReg'))
        $writer.Write([uint32]1)
        foreach ($entry in $Entries) {
            $writer.Write([byte[]](0x5B, 0x00))
            $writer.Write($Utf16.GetBytes($entry.Key))
            $writer.Write([byte[]](0x00, 0x00, 0x3B, 0x00))
            $writer.Write($Utf16.GetBytes($entry.Name))
            $writer.Write([byte[]](0x00, 0x00, 0x3B, 0x00))
            $writer.Write([uint32]$entry.Type)
            $writer.Write([byte[]](0x3B, 0x00))
            $writer.Write([uint32]$entry.Data.Length)
            $writer.Write([byte[]](0x3B, 0x00))
            if ($entry.Data.Length -gt 0) { $writer.Write([byte[]]$entry.Data) }
            $writer.Write([byte[]](0x5D, 0x00))
        }
        $writer.Flush()
        $bytes = $stream.ToArray()
    }
    finally {
        $writer.Dispose()
        $stream.Dispose()
    }

    $directory = Split-Path -Path $Path -Parent
    $null = New-Item -Path $directory -ItemType Directory -Force
    $temporaryPath = "$Path.tmp"
    [System.IO.File]::WriteAllBytes($temporaryPath, $bytes)
    if ((Get-Item -LiteralPath $temporaryPath).Length -ne $bytes.Length) {
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        throw "Registry.pol verification failed: $temporaryPath"
    }
    Move-Item -LiteralPath $temporaryPath -Destination $Path -Force
}

function Update-GptIni {
    $gptPath = Join-Path $GroupPolicyRoot 'gpt.ini'
    $existing = if (Test-Path -LiteralPath $gptPath) { Get-Content -LiteralPath $gptPath -Raw } else { '' }
    $machineVersion = [uint16]1
    $userVersion = [uint16]0
    if ($existing -match 'Version\s*=\s*(\d+)') {
        $currentVersion = [uint32]$Matches[1]
        $machineVersion = [uint16]($currentVersion -band 0xFFFF)
        $userVersion = [uint16](($currentVersion -shr 16) -band 0xFFFF)
    }
    $machineVersion++
    $version = ([uint32]$userVersion -shl 16) -bor [uint32]$machineVersion
    $registryCse = '{35378EAC-683F-11D2-A89A-00C04FBBCFA2}'
    $machineAdministrativeTemplates = '{D02B1F72-3407-48AE-BA88-E8213C6761F1}'
    $machineExtensions = if ($existing -match 'gPCMachineExtensionNames\s*=\s*(.+)') { $Matches[1].Trim() } else { '' }
    if ($machineExtensions -notlike "*$registryCse*") { $machineExtensions += "[$registryCse$machineAdministrativeTemplates]" }
    $userExtensions = if ($existing -match 'gPCUserExtensionNames\s*=\s*(.+)') { $Matches[1].Trim() } else { '' }
    $content = "[General]`r`n"
    if ($machineExtensions) { $content += "gPCMachineExtensionNames=$machineExtensions`r`n" }
    if ($userExtensions) { $content += "gPCUserExtensionNames=$userExtensions`r`n" }
    $content += "Version=$version`r`n"
    [System.IO.File]::WriteAllText($gptPath, $content, [System.Text.Encoding]::ASCII)
}

function Set-ManagedShortpathFirewallRule {
    if ([string]::IsNullOrEmpty($ManagedShortpathListener)) {
        return
    }

    if ($ManagedShortpathListener -eq 'Enabled') {
        if ($ManagedShortpathRemoteAddress.Count -eq 0 -or
            @($ManagedShortpathRemoteAddress | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
            throw 'ManagedShortpathRemoteAddress cannot be empty or blank. Specify approved source addresses explicitly.'
        }
    }

    $ruleName = 'AVD-DS-Shortpath-Managed-Networks-In-UDP'
    $existingRule = Get-NetFirewallRule -PolicyStore PersistentStore -ErrorAction Stop |
    Where-Object { $_.Name -eq $ruleName }
    if ($ManagedShortpathListener -in @('Disabled', 'NotConfigured')) {
        if ($existingRule) {
            Remove-NetFirewallRule -Name $ruleName -PolicyStore PersistentStore -ErrorAction Stop
        }
        Write-Log -Message 'Removed the artifact-owned managed Shortpath firewall rule, if present.'
        return
    }

    $ruleParameters = @{
        Name                = $ruleName
        PolicyStore         = 'PersistentStore'
        Direction           = 'Inbound'
        Action              = 'Allow'
        Enabled             = 'True'
        Profile             = 'Any'
        Protocol            = 'UDP'
        LocalPort           = $ManagedShortpathPort
        RemoteAddress       = $ManagedShortpathRemoteAddress
        Program             = "$env:SystemRoot\System32\svchost.exe"
        Service             = 'TermService'
        EdgeTraversalPolicy = 'Block'
        ErrorAction         = 'Stop'
    }
    if ($existingRule) {
        Set-NetFirewallRule @ruleParameters | Out-Null
    }
    else {
        New-NetFirewallRule @ruleParameters -DisplayName 'AVD managed Shortpath (UDP-In)' | Out-Null
    }
    Write-Log -Message "Configured the local managed Shortpath firewall rule on UDP port $ManagedShortpathPort. Central firewall policy can prevent this rule from taking effect."
}

function Get-TriStateValue {
    param (
        [Parameter(Mandatory = $true)]
        [string]$State,

        [uint32]$EnabledValue = 1,

        [uint32]$DisabledValue = 0
    )

    switch ($State) {
        'Enabled' { return [Nullable[uint32]]$EnabledValue }
        'Disabled' { return [Nullable[uint32]]$DisabledValue }
        default { return $null }
    }
}

function Get-SessionTimeoutValue {
    param([string]$State)

    if ($State -eq 'NotConfigured') { return $null }
    $timeoutMilliseconds = @{
        'Never' = 0; '1 Minute' = 60000; '5 Minutes' = 300000; '10 Minutes' = 600000
        '15 Minutes' = 900000; '30 Minutes' = 1800000; '1 Hour' = 3600000; '2 Hours' = 7200000
        '3 Hours' = 10800000; '6 Hours' = 21600000; '8 Hours' = 28800000; '12 Hours' = 43200000
        '16 Hours' = 57600000; '18 Hours' = 64800000; '1 Day' = 86400000; '2 Days' = 172800000
        '3 Days' = 259200000; '4 Days' = 345600000; '5 Days' = 432000000
    }
    return [uint32]$timeoutMilliseconds[$State]
}

function Get-ClipboardLevel {
    param (
        [Parameter(Mandatory = $true)]
        [string]$State
    )

    switch ($State) {
        'Disable clipboard transfers from server to client' { return [Nullable[uint32]]0 }
        'Disable clipboard transfers from client to server' { return [Nullable[uint32]]0 }
        'Allow plain text' { return [Nullable[uint32]]1 }
        'Allow plain text and images' { return [Nullable[uint32]]2 }
        'Allow plain text, images and Rich Text Format' { return [Nullable[uint32]]3 }
        'Allow plain text, images, Rich Text Format and HTML' { return [Nullable[uint32]]4 }
        default { return $null }
    }
}

foreach ($setting in @(
        @{ Name = 'Watermarking'; Options = @('WatermarkingQrScale', 'WatermarkingOpacity', 'WatermarkingWidthFactor', 'WatermarkingHeightFactor', 'WatermarkingContent') },
        @{ Name = 'ManagedShortpathListener'; Options = @('ManagedShortpathPort', 'ManagedShortpathRemoteAddress') },
        @{ Name = 'ShortpathClientPortRange'; Options = @('ShortpathClientPortBase', 'ShortpathClientPortCount') }
    )) {
    foreach ($option in $setting.Options) {
        if ($PSBoundParameters.ContainsKey($option) -and $PSBoundParameters[$setting.Name] -ne 'Enabled') {
            throw "$option requires $($setting.Name) = Enabled."
        }
    }
}
if ($ManagedShortpathListener -eq 'Enabled' -and
    (-not $ManagedShortpathRemoteAddress -or @($ManagedShortpathRemoteAddress | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count)) {
    throw 'ManagedShortpathRemoteAddress cannot be empty or blank when ManagedShortpathListener is Enabled.'
}
if ($ShortpathClientPortRange -eq 'Enabled' -and $ShortpathClientPortBase + $ShortpathClientPortCount - 1 -gt 65535) {
    throw 'ShortpathClientPortBase plus ShortpathClientPortCount exceeds port 65535.'
}

New-Log
Write-Log -Message "Starting '$PSCommandPath'."

Copy-AdministrativeTemplates -TemplateRoot (Join-Path $PSScriptRoot 'AdminTemplates') -PolicyDefinitionsRoot $PolicyDefinitionsRoot
Write-Log -Message 'Copied the staged Azure Virtual Desktop administrative templates and English resources.'
$script:SupportedPolicyValues = Get-SupportedPolicyValues
$script:PolicyEntriesChanged = $false

$directionalClipboardConfigured = ($PSBoundParameters.ContainsKey('ServerToClientClipboard') -and $ServerToClientClipboard -ne 'NotConfigured') -or
($PSBoundParameters.ContainsKey('ClientToServerClipboard') -and $ClientToServerClipboard -ne 'NotConfigured')
$policyPath = Join-Path $GroupPolicyRoot 'Machine\Registry.pol'
$entries = Read-PolicyEntries -Path $policyPath

foreach ($parameterName in @('MaxIdleTime', 'MaxDisconnectionTime')) {
    if ($PSBoundParameters.ContainsKey($parameterName)) {
        Set-PolicyDwordEntry -Entries $entries -Name $parameterName -Value (Get-SessionTimeoutValue -State $PSBoundParameters[$parameterName])
    }
}

if ($directionalClipboardConfigured) {
    $blockBothDirections = $ServerToClientClipboard -eq 'Disable clipboard transfers from server to client' -and
    $ClientToServerClipboard -eq 'Disable clipboard transfers from client to server'
    Set-PolicyDwordEntry -Entries $entries -Name 'fDisableClip' -Value ([uint32]$blockBothDirections)
}
elseif ($ServerToClientClipboard -eq 'NotConfigured' -and $ClientToServerClipboard -eq 'NotConfigured') {
    Set-PolicyDwordEntry -Entries $entries -Name 'fDisableClip' -Value $null
}
if ($PSBoundParameters.ContainsKey('ServerToClientClipboard')) {
    Set-PolicyDwordEntry -Entries $entries -Name 'SCClipLevel' -Value (Get-ClipboardLevel -State $ServerToClientClipboard)
}
if ($PSBoundParameters.ContainsKey('ClientToServerClipboard')) {
    Set-PolicyDwordEntry -Entries $entries -Name 'CSClipLevel' -Value (Get-ClipboardLevel -State $ClientToServerClipboard)
}

if ($PSBoundParameters.ContainsKey('ScreenCaptureProtection')) {
    $screenCaptureValue = switch ($ScreenCaptureProtection) {
        'Disabled' { [Nullable[uint32]]0 }
        'ClientOnly' { [Nullable[uint32]]1 }
        'ClientAndServer' { [Nullable[uint32]]2 }
        default { $null }
    }
    Set-PolicyDwordEntry -Entries $entries -Name 'fEnableScreenCaptureProtect' -Value $screenCaptureValue
}

if ($PSBoundParameters.ContainsKey('Watermarking')) {
    Set-PolicyDwordEntry -Entries $entries -Name 'fEnableWatermarking' -Value (Get-TriStateValue -State $Watermarking)
    if ($Watermarking -eq 'Enabled') {
        Set-PolicyDwordEntry -Entries $entries -Name 'WatermarkingQrScale' -Value ([uint32]$WatermarkingQrScale)
        Set-PolicyDwordEntry -Entries $entries -Name 'WatermarkingOpacity' -Value ([uint32]$WatermarkingOpacity)
        Set-PolicyDwordEntry -Entries $entries -Name 'WatermarkingWidthFactor' -Value ([uint32]$WatermarkingWidthFactor)
        Set-PolicyDwordEntry -Entries $entries -Name 'WatermarkingHeightFactor' -Value ([uint32]$WatermarkingHeightFactor)
        Set-PolicyDwordEntry -Entries $entries -Name 'WatermarkingContent' -Value ([uint32]($WatermarkingContent -eq 'DeviceId'))
    }
    else {
        foreach ($name in 'WatermarkingQrScale', 'WatermarkingOpacity', 'WatermarkingWidthFactor', 'WatermarkingHeightFactor', 'WatermarkingContent') {
            Set-PolicyDwordEntry -Entries $entries -Name $name -Value $null
        }
    }
}

if ($PSBoundParameters.ContainsKey('ManagedShortpathListener')) {
    Set-PolicyDwordEntry -Entries $entries -Name 'fUseUdpPortRedirector' -Value (Get-TriStateValue -State $ManagedShortpathListener)
    $listenerPort = if ($ManagedShortpathListener -eq 'Enabled') { [Nullable[uint32]]$ManagedShortpathPort } else { $null }
    Set-PolicyDwordEntry -Entries $entries -Name 'UdpRedirectorPort' -Value $listenerPort
}

if ($PSBoundParameters.ContainsKey('ShortpathClientPortRange')) {
    Set-PolicyDwordEntry -Entries $entries -Name 'ICEEnableClientPortRange' -Value (Get-TriStateValue -State $ShortpathClientPortRange)
    $clientPortBase = if ($ShortpathClientPortRange -eq 'Enabled') { [Nullable[uint32]]$ShortpathClientPortBase } else { $null }
    $clientPortCount = if ($ShortpathClientPortRange -eq 'Enabled') { [Nullable[uint32]]$ShortpathClientPortCount } else { $null }
    Set-PolicyDwordEntry -Entries $entries -Name 'ICEClientPortBase' -Value $clientPortBase
    Set-PolicyDwordEntry -Entries $entries -Name 'ICEClientPortRange' -Value $clientPortCount
}

$triStatePolicies = [ordered]@{
    EndSessionOnLimit          = 'fResetBroken'
    DisconnectOnLockMsIdentity = 'fDisconnectOnLockMicrosoftIdentity'
    TimeZoneRedirection        = 'fEnableTimeZoneRedirection'
    RemoteAppShell             = 'UseShellAppRuntimeRemoteApp'
    HevcHardwareEncoding       = 'HEVCHardwareEncodePreferred'
    GraphicsDataLogging        = 'fEnableConnectionIntervalGraphicsData'
    ShortpathDirect            = 'directUDP'
    ShortpathPublic            = 'publicUDP'
    ShortpathRelay             = 'relayUDP'
}
foreach ($parameterName in $triStatePolicies.Keys) {
    if ($PSBoundParameters.ContainsKey($parameterName)) {
        $disabledValue = if ($parameterName -in @('ShortpathDirect', 'ShortpathPublic', 'ShortpathRelay')) { 2 } else { 0 }
        Set-PolicyDwordEntry -Entries $entries -Name $triStatePolicies[$parameterName] -Value (Get-TriStateValue -State $PSBoundParameters[$parameterName] -DisabledValue $disabledValue)
    }
}

if ($script:PolicyEntriesChanged) {
    Write-PolicyEntries -Entries $entries -Path $policyPath
    Update-GptIni
}
Set-ManagedShortpathFirewallRule
Write-Log -Message 'Completed Azure Virtual Desktop session host policy configuration.'