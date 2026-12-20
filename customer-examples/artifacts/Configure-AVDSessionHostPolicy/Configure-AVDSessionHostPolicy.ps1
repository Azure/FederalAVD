<#
.SYNOPSIS
    Configures Azure Virtual Desktop session-host settings through policy or registry edits.

.DESCRIPTION
    Copies the bundled Azure Virtual Desktop administrative templates and English resources. Settings
    supported by installed machine ADMX definitions are written to Registry.pol; other
    settings are written directly to HKLM. Machine inactivity uses Local Security Policy through secedit.
    Explicit NotConfigured settings are removed through the selected configuration path, except the
    non-ADMX inactivity security option, which accepts Disabled or an explicit duration.
    Omitted policy parameters leave existing settings untouched.
    Enabling the managed Shortpath listener also configures its local UDP firewall rule.

.EXAMPLE
    .\Configure-AVDSessionHostPolicy.ps1 `
        -ServerToClientClipboard Text -ClientToServerClipboard Text
    Restrict both clipboard directions to text, subject to more restrictive settings.
.EXAMPLE
    .\Configure-AVDSessionHostPolicy.ps1 -ManagedShortpathListener Enabled -ManagedShortpathPort 3390 -ManagedShortpathRemoteAddress @('10.20.0.0/16')
    Enable the managed listener and its local firewall rule for the specified network.

.PARAMETER MaxIdleTime
    'Set time limit for active but idle Remote Desktop Services sessions'. Choices:
    NotConfigured, Never, '1 Minute', '5 Minutes', '10 Minutes', '15 Minutes',
    '30 Minutes', '1 Hour', '2 Hours', '3 Hours', '6 Hours', '8 Hours', '12 Hours',
    '16 Hours', '18 Hours', '1 Day', '2 Days', '3 Days', '4 Days', '5 Days'.
    Writes MaxIdleTime as REG_DWORD milliseconds; Never=0, NotConfigured removes it.
    Omitted: unchanged. EndSessionOnLimit controls disconnect versus sign-out at the
    limit. Sign-out can lose unsaved work; this is not a screen-lock timeout.
.PARAMETER MaxConnectionTime
    'Set time limit for active Remote Desktop Services sessions'. Same accepted time
    labels as MaxIdleTime, including Never and NotConfigured. Writes MaxConnectionTime
    as REG_DWORD milliseconds; Never=0, NotConfigured removes it, omitted leaves it
    unchanged. A finite limit ends the active session behavior at the limit and uses
    EndSessionOnLimit to determine whether Windows disconnects or signs out the user.
.PARAMETER MaxDisconnectionTime
    'Set time limit for disconnected sessions'. Same accepted time labels as MaxIdleTime,
    including Never and NotConfigured. Writes MaxDisconnectionTime as REG_DWORD
    milliseconds; Never=0, NotConfigured removes it, omitted leaves it unchanged.
    A finite limit ends a disconnected session and its running applications, not just
    its network connection. Console sessions are outside these RDS session limits.
.PARAMETER RemoteAppLogoffTimeLimit
    Legacy non-ADMX RemoteApp session logoff timer from the Microsoft RDS-Templates
    customization. Same duration labels as MaxIdleTime, plus NotConfigured. Values
    are written as REG_DWORD milliseconds directly to HKLM; NotConfigured removes
    the value. Use only to select a RemoteApp-specific timer shorter than
    MaxDisconnectionTime. Never is not exposed because its legacy meaning is not
    documented in current Microsoft ADMX or Policy CSP references.
.PARAMETER EndSessionOnLimit
    'End session when time limits are reached'. Enabled writes fResetBroken=1, Disabled
    writes 0, NotConfigured removes it; omitted leaves it unchanged. Enabled signs out
    rather than disconnecting at configured active/idle limits, risking unsaved work.
    Does not define a limit or change timeouts caused by network connectivity loss.
.PARAMETER DisconnectOnLockMsIdentity
    'Disconnect remote session on lock for Microsoft identity platform authentication'.
    Enabled writes fDisconnectOnLockMicrosoftIdentity=1, Disabled=0, NotConfigured
    removes it; omitted unchanged. Applies only to Microsoft identity platform
    authentication, not legacy CredSSP/NTLM/TLS authentication. Enabled disconnects
    on lock so reconnection can authenticate again; Disabled shows the remote lock
    screen. NotConfigured uses the Microsoft identity default: disconnect on lock.
.PARAMETER DisconnectOnLockLegacy
    'Disconnect remote session on lock for legacy authentication'. Enabled writes
    fDisconnectOnLockLegacy=1, Disabled=0, NotConfigured removes it; omitted unchanged.
    Applies to legacy authentication such as NTLM, CredSSP, RDSTLS and TLS. Enabled
    disconnects; Disabled or NotConfigured uses the legacy default remote lock screen.
.PARAMETER TimeZoneRedirection
    'Allow time zone redirection'. Enabled writes fEnableTimeZoneRedirection=1,
    Disabled=0, NotConfigured removes it; omitted unchanged. Uses the capable client's
    time zone in the session, not a change to the host clock or a specified time zone.
.PARAMETER RemoteAppShell
    'Enable enhanced shell experience for RemoteApp'. Enabled writes
    UseShellAppRuntimeRemoteApp=1, Disabled=0, NotConfigured removes it; omitted unchanged.
    Supports Run/RunOnce and file associations in RemoteApp, not desktop sessions.
    The current ADML describes enhanced behavior when unconfigured on supported builds.
.PARAMETER MachineInactivityLimit
    Interactive logon machine inactivity limit. Accepts Disabled or the same duration labels
    as the session timeouts, through 5 Days. Configured through Local Security Policy with
    secedit; Disabled writes zero seconds. Omitted leaves security policy unchanged.
.PARAMETER AutomaticReconnection
    'Automatic reconnection'. Enabled writes fDisableAutoReconnect=0; Disabled writes 1;
    NotConfigured removes it. Omitted leaves it unchanged.
.PARAMETER KeepAliveConnection
    'Configure keep-alive connection interval'. Enabled writes KeepAliveEnable=1 and the
    companion interval; Disabled writes 0 and removes the interval; NotConfigured removes
    both. Omitted leaves both unchanged.
.PARAMETER KeepAliveIntervalMinutes
    Keep-alive interval in minutes, 1..999999; default 1. Explicit use requires
    KeepAliveConnection Enabled in the same invocation. This periodically checks
    whether a lost client connection should become a disconnected server session;
    it does not send an application/network keepalive or set AVD idle time.
.PARAMETER MonitorLimit
    'Limit number of monitors' ADMX policy. Enabled writes MaxMonitors using
    MaxMonitorCount; NotConfigured removes it. Disabled is equivalent to removal
    for this element-only policy and is accepted for the common tri-state contract.
.PARAMETER MaxMonitorCount
    Monitor count 1..16. Required when MonitorLimit is Enabled and invalid otherwise.
    Current supported Windows/macOS AVD clients can negotiate up to 16.
.PARAMETER DisplayResolutionLimit
    'Limit maximum display resolution' ADMX policy. Enabled writes MaxXResolution
    and MaxYResolution; NotConfigured/Disabled removes both.
.PARAMETER MaxDisplayWidth
    Maximum per-monitor width in pixels, 640..8192. Required with MaxDisplayHeight
    when DisplayResolutionLimit is Enabled and invalid otherwise.
.PARAMETER MaxDisplayHeight
    Maximum per-monitor height in pixels, 480..8192. Required with MaxDisplayWidth
    when DisplayResolutionLimit is Enabled and invalid otherwise.

.PARAMETER ServerToClientClipboard
    'Restrict clipboard transfer from server to client', Computer scope in this wrapper.
    Choices: Blocked=SCClipLevel DWORD 0; Text=1; TextImages=2;
    TextImagesRtf=3; TextImagesRtfHtml=4. Content levels are cumulative.
    NotConfigured removes SCClipLevel, permitting arbitrary content only
    if other clipboard settings allow it. Removal does not block transfers.
    Omission preserves this directional value. See README.md for the shared fDisableClip
    side effect and supported host-build prerequisites.

.PARAMETER ClientToServerClipboard
    'Restrict clipboard transfer from client to server'. Choices:
    Blocked=CSClipLevel DWORD 0; Text=1; TextImages=2;
    TextImagesRtf=3; TextImagesRtfHtml=4. Content levels are cumulative.
    NotConfigured removes CSClipLevel, not block clipboard redirection.
    Omission preserves this directional value. Other clipboard/drive restrictions
    still apply; permitting a direction here cannot override a more restrictive policy.
.PARAMETER DriveRedirection
    Allow or block client drive redirection. Allowed writes fDisableCdm=0, Blocked=1,
    NotConfigured removes it. Host-pool DS properties and client policy can remain stricter.
.PARAMETER PrinterRedirection
    Allow or block client printer redirection. Allowed writes fDisableCpm=0, Blocked=1.
.PARAMETER CameraRedirection
    Allow or block video capture redirection. Allowed writes fDisableCameraRedir=0,
    Blocked=1. Teams media optimization is controlled separately.
.PARAMETER AudioPlaybackRedirection
    Allow or block audio/video playback redirection. Allowed writes fDisableCam=0,
    Blocked=1. Host-pool audio mode must also permit the desired direction.
.PARAMETER AudioCaptureRedirection
    Allow or block microphone/audio capture redirection. Allowed writes
    fDisableAudioCapture=0, Blocked=1. Teams media optimization can work independently.
.PARAMETER PnpDeviceRedirection
    Allow or block supported Plug and Play and RemoteFX USB redirection. Allowed writes
    fDisablePNPRedir=0, Blocked=1. Does not enable an opaque USB device list.
.PARAMETER ComPortRedirection
    Allow or block COM port redirection. Allowed writes fDisableCcm=0, Blocked=1.
.PARAMETER LptPortRedirection
    Allow or block LPT port redirection. Allowed writes fDisableLPT=0, Blocked=1.
.PARAMETER SmartCardRedirection
    Allow or block smart-card redirection. Allowed writes fEnableSmartCard=1,
    Blocked=0. This inverse encoding is defined by the installed TerminalServer ADMX.
.PARAMETER AudioPlaybackQuality
    Maximum audio quality: Dynamic=1, Medium=3, High=7, or NotConfigured.
.PARAMETER NetworkLevelAuthentication
    Require Network Level Authentication. Enabled writes UserAuthentication=1,
    Disabled=0, NotConfigured removes it.
.PARAMETER RdpSecurityLayer
    Required RDP security layer: Rdp=0, Negotiate=1, Tls=2, or NotConfigured.
.PARAMETER RdpEncryptionLevel
    Minimum RDP encryption: Low=1, ClientCompatible=2, High=3, or NotConfigured.
.PARAMETER ScreenCaptureProtection
    'Enable screen capture protection'. ClientOnly writes fEnableScreenCaptureProtect=1
    ('Block screen capture on client'); ClientAndServer=2 (client and server).
    Disabled writes 0; NotConfigured removes it; omitted unchanged. Requires supported
    Windows 10/11 host builds and compatible clients; some unsupported connections
    can be denied. Restart the host after applying and establish a new session.
    This does not prevent photography or every possible capture mechanism.
.PARAMETER Watermarking
    'Enable watermarking'. Enabled writes fEnableWatermarking=1 and all five companion
    values, using their defaults unless supplied. Disabled writes 0 and removes the
    companion values; NotConfigured removes both switch and companions. Omitted:
    unchanged. Explicit companion parameters require -Watermarking Enabled in the
    same invocation. Unsupported clients can be denied; applies to remote desktops,
    not RemoteApp. Direct mstsc sessions do not provide AVD watermarking protection.
.PARAMETER WatermarkingQrScale
    'Scale of QR code bitmap' in Enable watermarking. Integer 1..10, default 4.
    REG_DWORD WatermarkingQrScale. Requires Watermarking Enabled when explicitly bound.
    Controls QR bitmap size, not the number of codes; written with other defaults
    whenever watermarking is enabled. Otherwise ignored unless explicitly supplied,
    which fails companion validation.
.PARAMETER WatermarkingOpacity
    'Opacity of QR code bitmap'. Integer 100..9999, default 2000, REG_DWORD of the same
    name. 100 is fully transparent and 9999 fully opaque per the Microsoft reference;
    this is not a percentage. Explicit use requires Watermarking Enabled.
.PARAMETER WatermarkingWidthFactor
    'Width of grid box in percent of QR code bitmap width'. Integer 100..1000,
    default 320, REG_DWORD of the same name. Larger values increase horizontal spacing;
    this is a percentage of bitmap width, not pixels. Explicit use requires
    Watermarking Enabled. Written with its default whenever that parent is enabled.
.PARAMETER WatermarkingHeightFactor
    'Height of grid box in percent of QR code bitmap height'. Integer 100..1000,
    default 180, REG_DWORD of the same name. Larger values increase vertical spacing,
    not QR code height. Explicit use requires Watermarking Enabled.
.PARAMETER WatermarkingContent
    'Watermarking content'. ConnectionId (default) writes DWORD 0, identifying the
    connection; DeviceId writes 1, identifying the device. DeviceId is supported only
    with personal host pools and Entra-joined/hybrid-joined hosts per Microsoft.
    Explicit use requires Watermarking Enabled. Changing the content doesn't create
    investigation logs; configure required AVD diagnostics separately.
.PARAMETER HevcHardwareEncoding
    'Configure H.265/HEVC hardware encoding for Remote Desktop Connections'. Enabled
    writes HEVCHardwareEncodePreferred=1, Disabled=0, NotConfigured removes it;
    omitted unchanged. Needs supported GPU VM/driver and Windows client with HEVC
    decode/codec support; desktop application groups only, not RemoteApp. Microsoft
    requires multimedia redirection disabled. HEVC takes precedence over H.264 when
    supported; fallback is possible. Does not install GPU drivers/codecs or configure
    other GPU policies. Restart hosts after policy processing; verify the active codec.
.PARAMETER H264HardwareEncoding
    Configure H.264/AVC hardware encoding. Enabled writes AVCHardwareEncodePreferred=1,
    Disabled=0, NotConfigured removes it. Requires supported GPU hardware and drivers.
.PARAMETER Avc444Mode
    Prioritize H.264/AVC 444 graphics mode. Enabled writes AVC444ModePreferred=1,
    Disabled=0, NotConfigured removes it. Use only when the client and workload require it.
.PARAMETER HardwareGraphicsAdapter
    Use hardware graphics adapters for all RDS sessions. Enabled writes
    bEnumerateHWBeforeSW=1, Disabled=0, NotConfigured removes it.
.PARAMETER GraphicsDataLogging
    'Enable Graphics related data logging for every connection interval'. Enabled
    writes fEnableConnectionIntervalGraphicsData=1, Disabled=0, NotConfigured removes
    it; omitted unchanged. The ADML distinguishes every interval from only intervals
    with graphics issues when disabled/unconfigured. Increases diagnostic volume;
    does not create an Azure diagnostic setting, workspace or data collection rule.
.PARAMETER ManagedShortpathListener
    'Enable RDP Shortpath for managed networks'. Enabled writes fUseUdpPortRedirector=1
    and UdpRedirectorPort, and immediately creates/updates the artifact-owned inbound
    UDP firewall rule. Disabled writes 0; NotConfigured removes the switch; both
    remove the port and artifact-owned rule. Omission leaves settings/rule unchanged.
    Explicit port/address companions require Enabled in the same invocation.
    Requires private network reachability; no Azure NSG, routing or VPN is configured.
.PARAMETER ManagedShortpathPort
    'UDP port number' in managed Shortpath listener policy. Integer 1024..65535,
    default 3390. Writes UdpRedirectorPort DWORD and configures the same local firewall
    port when ManagedShortpathListener Enabled. Explicit use requires that parent.
    This listener port is separate from the public-network client port range.
.PARAMETER ManagedShortpathRemoteAddress
    Firewall helper, NOT an ADMX policy. Nonempty string array accepted by NetSecurity,
    such as @('10.20.0.0/16','10.30.0.0/16'); default @('Any'). Explicit use requires
    ManagedShortpathListener Enabled. Restricts the owned firewall rule's remote
    addresses; Any permits every reachable source, so prefer approved private ranges.
    Does not change network routing or other firewall rules; no registry value.
.PARAMETER ShortpathClientPortRange
    'Use port range for RDP Shortpath for unmanaged networks' (public networks).
    Enabled writes ICEEnableClientPortRange=1 and base/count DWORDs using defaults
    unless supplied. Disabled writes 0 and removes companions; NotConfigured removes
    all three; omitted unchanged. Explicit companions require Enabled in the same run.
    This policy doesn't itself allow UDP through firewalls or enable a connection path.
.PARAMETER ShortpathClientPortBase
    'UDP port range start'. Integer 1024..49151, default 38300, DWORD ICEClientPortBase.
    Explicit use requires ShortpathClientPortRange Enabled. Base + count - 1 must be
    <=65535. Does not set the managed listener port or configure a client's firewall.
.PARAMETER ShortpathClientPortCount
    'UDP port range size'. Integer 100..64512, default 1000, DWORD ICEClientPortRange.
    This is a COUNT, not an ending port. The wrapper narrows the ADMX maximum 65535
    so a valid base/count combination can fit; base + count - 1 is also validated.
    Explicit use requires ShortpathClientPortRange Enabled. The ADML warns that port
    exhaustion can fall back to the client's full dynamic range: not a firewall boundary.
.PARAMETER ShortpathDirect
    'Enable RDP Shortpath for managed network using NAT traversal'. Enabled writes
    directUDP=1, Disabled=2 (NOT 0), NotConfigured removes it; omitted unchanged.
    Controls private direct UDP/NAT traversal independently of the managed listener.
    Enabled/NotConfigured allow consideration of this path, not guaranteed selection.
.PARAMETER ShortpathPublic
    'Enable RDP Shortpath for public network using NAT traversal'. Enabled writes
    publicUDP=1, Disabled=2, NotConfigured removes it; omitted unchanged. Controls
    public direct UDP using STUN. Does not disable the relay or private paths. Requires
    supported client/host/network/cloud; NotConfigured can still allow public UDP.
.PARAMETER ShortpathRelay
    'Enable RDP Shortpath for public network using Relay (TURN)'. Enabled writes
    relayUDP=1, Disabled=2, NotConfigured removes it; omitted unchanged. Controls
    relayed public UDP independently of STUN/direct paths. Does not deploy a TURN
    service. Verify endpoint reachability and availability in the target Azure cloud.
.PARAMETER GroupPolicyRoot
    Hidden test hook, not an ADMX policy. Defaults to %SystemRoot%\System32\GroupPolicy
    for Machine Registry.pol and gpt.ini. Leave unchanged in deployment. Overriding it
    does not sandbox direct HKLM or firewall changes and is not a dry-run mode.
.PARAMETER PolicyDefinitionsRoot
    Hidden test hook, not an ADMX policy. Defaults to %SystemRoot%\PolicyDefinitions,
    where bundled templates are copied and installed policy support is inspected.
    Leave unchanged in deployment; an alternate directory does not change Windows'
    actual template store or prove that the target OS supports a configured setting.
.PARAMETER SecurityPolicyRoot
    Hidden test hook for temporary secedit INF, database and log files. Defaults to
    %TEMP%. Leave unchanged in deployment.

.NOTES
    Requires elevation/SYSTEM, staged AVD templates and eligible Windows/client builds.
    Evidence: inbox TerminalServer and bundled terminalserver-avd ADMX/matching ADML.
    Uses Computer policy with direct HKLM fallback and immediate firewall changes.
    Machine inactivity is applied separately through Local Security Policy with secedit.
    Omitted parents preserve values; NotConfigured removes settings, not feature support.
    Clipboard directions share a global restriction; review both directions together.
    No downloads or gpupdate. Restart hosts where required and test a new sign-in.
    Domain/MDM policy can override local policy/firewall. Static checks do not prove UX.
    See README.md for mappings, build requirements, clipboard and Shortpath interactions.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/administrative-template
.LINK
    https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-terminalserver
.LINK
    https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-localpoliciessecurityoptions#interactivelogon_machineinactivitylimit
.LINK
    https://github.com/Azure/RDS-Templates/blob/master/Scripts/CustomImageTemplateScripts/ConfigureSessionTimeoutsV2.ps1
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/clipboard-transfer-direction-data-types
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/screen-capture-protection
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/watermarking
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/rdp-shortpath
.LINK
    https://learn.microsoft.com/en-us/azure/virtual-desktop/graphics-enable-gpu-acceleration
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
    [string]$MaxConnectionTime,

    [ValidateSet('NotConfigured', 'Never', '1 Minute', '5 Minutes', '10 Minutes', '15 Minutes',
        '30 Minutes', '1 Hour', '2 Hours', '3 Hours', '6 Hours', '8 Hours', '12 Hours',
        '16 Hours', '18 Hours', '1 Day', '2 Days', '3 Days', '4 Days', '5 Days')]
    [string]$MaxDisconnectionTime,

    [ValidateSet('NotConfigured', '1 Minute', '5 Minutes', '10 Minutes', '15 Minutes',
        '30 Minutes', '1 Hour', '2 Hours', '3 Hours', '6 Hours', '8 Hours', '12 Hours',
        '16 Hours', '18 Hours', '1 Day', '2 Days', '3 Days', '4 Days', '5 Days')]
    [string]$RemoteAppLogoffTimeLimit,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$EndSessionOnLimit,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$DisconnectOnLockMsIdentity,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$DisconnectOnLockLegacy,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$TimeZoneRedirection,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$RemoteAppShell,

    [ValidateSet('Disabled', '1 Minute', '5 Minutes', '10 Minutes', '15 Minutes',
        '30 Minutes', '1 Hour', '2 Hours', '3 Hours', '6 Hours', '8 Hours', '12 Hours',
        '16 Hours', '18 Hours', '1 Day', '2 Days', '3 Days', '4 Days', '5 Days')]
    [string]$MachineInactivityLimit,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$AutomaticReconnection,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$KeepAliveConnection,

    [ValidateRange(1, 999999)]
    [int]$KeepAliveIntervalMinutes = 1,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$MonitorLimit,

    [ValidateRange(1, 16)]
    [Nullable[int]]$MaxMonitorCount,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$DisplayResolutionLimit,

    [ValidateRange(640, 8192)]
    [Nullable[int]]$MaxDisplayWidth,

    [ValidateRange(480, 8192)]
    [Nullable[int]]$MaxDisplayHeight,

    [ValidateSet('NotConfigured', 'Blocked', 'Text', 'TextImages', 'TextImagesRtf', 'TextImagesRtfHtml')]
    [string]$ServerToClientClipboard,

    [ValidateSet('NotConfigured', 'Blocked', 'Text', 'TextImages', 'TextImagesRtf', 'TextImagesRtfHtml')]
    [string]$ClientToServerClipboard,

    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$DriveRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$PrinterRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$CameraRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$AudioPlaybackRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$AudioCaptureRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$PnpDeviceRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$ComPortRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$LptPortRedirection,
    [ValidateSet('NotConfigured', 'Allowed', 'Blocked')][string]$SmartCardRedirection,

    [ValidateSet('NotConfigured', 'Dynamic', 'Medium', 'High')]
    [string]$AudioPlaybackQuality,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$NetworkLevelAuthentication,

    [ValidateSet('NotConfigured', 'Rdp', 'Negotiate', 'Tls')]
    [string]$RdpSecurityLayer,

    [ValidateSet('NotConfigured', 'Low', 'ClientCompatible', 'High')]
    [string]$RdpEncryptionLevel,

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
    [string]$H264HardwareEncoding,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$Avc444Mode,

    [ValidateSet('NotConfigured', 'Enabled', 'Disabled')]
    [string]$HardwareGraphicsAdapter,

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
    [string]$PolicyDefinitionsRoot = "$env:SystemRoot\PolicyDefinitions",

    [Parameter(DontShow = $true)]
    [string]$SecurityPolicyRoot = $env:TEMP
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
        [Nullable[uint32]]$Value,

        [switch]$ForceDirectRegistry
    )

    $deleteName = "**Del.$Name"
    @($Entries | Where-Object { $_.Key -ieq $PolicyKey -and ($_.Name -ieq $Name -or $_.Name -ieq $deleteName) }) |
    ForEach-Object {
        $Entries.Remove($_) | Out-Null
        $script:PolicyEntriesChanged = $true
    }

    if ($ForceDirectRegistry -or -not $script:SupportedPolicyValues.ContainsKey($Name)) {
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

function Set-MachineInactivityLimitPolicy {
    param (
        [Parameter(Mandatory = $true)]
        [string]$State,

        [Parameter(Mandatory = $true)]
        [string]$TemporaryRoot
    )

    $seconds = if ($State -eq 'Disabled') { [uint32]0 } else { [uint32]((Get-SessionTimeoutValue -State $State) / 1000) }
    $name = 'avd-machine-inactivity-{0}' -f [guid]::NewGuid().ToString('N')
    $infPath = Join-Path $TemporaryRoot "$name.inf"
    $databasePath = Join-Path $TemporaryRoot "$name.sdb"
    $logPath = Join-Path $TemporaryRoot "$name.log"
    $lines = @(
        '[Unicode]'
        'Unicode=yes'
        '[Version]'
        'signature="$CHICAGO$"'
        'Revision=1'
        '[Registry Values]'
        "MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\InactivityTimeoutSecs=4,$seconds"
    )

    $process = $null
    $null = New-Item -Path $TemporaryRoot -ItemType Directory -Force -ErrorAction Stop
    try {
        [System.IO.File]::WriteAllLines($infPath, $lines, [System.Text.Encoding]::Unicode)
        $process = Start-Process -FilePath 'secedit.exe' `
            -ArgumentList "/configure /cfg `"$infPath`" /db `"$databasePath`" /log `"$logPath`" /areas SECURITYPOLICY /quiet" `
            -Wait -PassThru -NoNewWindow -ErrorAction Stop
        if ($process.ExitCode -ne 0) {
            throw "secedit.exe failed to configure the machine inactivity limit with exit code $($process.ExitCode). Review '$logPath'."
        }
        Write-Log -Message "Configured the machine inactivity limit: $State ($seconds seconds)."
    }
    finally {
        Remove-Item -LiteralPath $infPath, $databasePath -Force -ErrorAction SilentlyContinue
        if ($process -and $process.ExitCode -eq 0) {
            Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
        }
    }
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
        'Blocked' { return [Nullable[uint32]]0 }
        'Text' { return [Nullable[uint32]]1 }
        'TextImages' { return [Nullable[uint32]]2 }
        'TextImagesRtf' { return [Nullable[uint32]]3 }
        'TextImagesRtfHtml' { return [Nullable[uint32]]4 }
        default { return $null }
    }
}

if ($MonitorLimit -eq 'Enabled' -and -not $PSBoundParameters.ContainsKey('MaxMonitorCount')) {
    throw 'MaxMonitorCount is required when MonitorLimit is Enabled.'
}
if ($DisplayResolutionLimit -eq 'Enabled' -and
    (-not $PSBoundParameters.ContainsKey('MaxDisplayWidth') -or
     -not $PSBoundParameters.ContainsKey('MaxDisplayHeight'))) {
    throw 'MaxDisplayWidth and MaxDisplayHeight are both required when DisplayResolutionLimit is Enabled.'
}

foreach ($setting in @(
        @{ Name = 'KeepAliveConnection'; Options = @('KeepAliveIntervalMinutes') },
        @{ Name = 'MonitorLimit'; Options = @('MaxMonitorCount') },
        @{ Name = 'DisplayResolutionLimit'; Options = @('MaxDisplayWidth', 'MaxDisplayHeight') },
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
if ($PSBoundParameters.ContainsKey('RemoteAppLogoffTimeLimit') -and
    $RemoteAppLogoffTimeLimit -ne 'NotConfigured' -and
    $PSBoundParameters.ContainsKey('MaxDisconnectionTime') -and
    $MaxDisconnectionTime -ne 'NotConfigured' -and
    $MaxDisconnectionTime -ne 'Never' -and
    (Get-SessionTimeoutValue -State $RemoteAppLogoffTimeLimit) -ge (Get-SessionTimeoutValue -State $MaxDisconnectionTime)) {
    throw 'RemoteAppLogoffTimeLimit must be shorter than MaxDisconnectionTime when both are configured.'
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

foreach ($parameterName in @('MaxIdleTime', 'MaxConnectionTime', 'MaxDisconnectionTime')) {
    if ($PSBoundParameters.ContainsKey($parameterName)) {
        Set-PolicyDwordEntry -Entries $entries -Name $parameterName -Value (Get-SessionTimeoutValue -State $PSBoundParameters[$parameterName])
    }
}
if ($PSBoundParameters.ContainsKey('RemoteAppLogoffTimeLimit')) {
    Set-PolicyDwordEntry -Entries $entries -Name RemoteAppLogoffTimeLimit `
        -Value (Get-SessionTimeoutValue -State $RemoteAppLogoffTimeLimit) -ForceDirectRegistry
}

if ($directionalClipboardConfigured) {
    $blockBothDirections = $ServerToClientClipboard -eq 'Blocked' -and
    $ClientToServerClipboard -eq 'Blocked'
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

$redirectionPolicies = [ordered]@{
    DriveRedirection         = @{ Name = 'fDisableCdm'; Allowed = 0; Blocked = 1 }
    PrinterRedirection       = @{ Name = 'fDisableCpm'; Allowed = 0; Blocked = 1 }
    CameraRedirection        = @{ Name = 'fDisableCameraRedir'; Allowed = 0; Blocked = 1 }
    AudioPlaybackRedirection = @{ Name = 'fDisableCam'; Allowed = 0; Blocked = 1 }
    AudioCaptureRedirection  = @{ Name = 'fDisableAudioCapture'; Allowed = 0; Blocked = 1 }
    PnpDeviceRedirection     = @{ Name = 'fDisablePNPRedir'; Allowed = 0; Blocked = 1 }
    ComPortRedirection       = @{ Name = 'fDisableCcm'; Allowed = 0; Blocked = 1 }
    LptPortRedirection       = @{ Name = 'fDisableLPT'; Allowed = 0; Blocked = 1 }
    SmartCardRedirection     = @{ Name = 'fEnableSmartCard'; Allowed = 1; Blocked = 0 }
}
foreach ($parameterName in $redirectionPolicies.Keys) {
    if (-not $PSBoundParameters.ContainsKey($parameterName)) { continue }
    $mapping = $redirectionPolicies[$parameterName]
    $value = switch ($PSBoundParameters[$parameterName]) {
        'Allowed' { [Nullable[uint32]]$mapping.Allowed }
        'Blocked' { [Nullable[uint32]]$mapping.Blocked }
        default { $null }
    }
    Set-PolicyDwordEntry -Entries $entries -Name $mapping.Name -Value $value
}

if ($PSBoundParameters.ContainsKey('AudioPlaybackQuality')) {
    $audioQuality = switch ($AudioPlaybackQuality) {
        'Dynamic' { [Nullable[uint32]]1 }
        'Medium' { [Nullable[uint32]]3 }
        'High' { [Nullable[uint32]]7 }
        default { $null }
    }
    Set-PolicyDwordEntry -Entries $entries -Name 'AllowedAudioQualityMode' -Value $audioQuality
}

if ($PSBoundParameters.ContainsKey('RdpSecurityLayer')) {
    $securityLayer = switch ($RdpSecurityLayer) {
        'Rdp' { [Nullable[uint32]]0 }
        'Negotiate' { [Nullable[uint32]]1 }
        'Tls' { [Nullable[uint32]]2 }
        default { $null }
    }
    Set-PolicyDwordEntry -Entries $entries -Name 'SecurityLayer' -Value $securityLayer
}

if ($PSBoundParameters.ContainsKey('RdpEncryptionLevel')) {
    $encryptionLevel = switch ($RdpEncryptionLevel) {
        'Low' { [Nullable[uint32]]1 }
        'ClientCompatible' { [Nullable[uint32]]2 }
        'High' { [Nullable[uint32]]3 }
        default { $null }
    }
    Set-PolicyDwordEntry -Entries $entries -Name 'MinEncryptionLevel' -Value $encryptionLevel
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

if ($PSBoundParameters.ContainsKey('KeepAliveConnection')) {
    Set-PolicyDwordEntry -Entries $entries -Name 'KeepAliveEnable' -Value (Get-TriStateValue -State $KeepAliveConnection)
    $keepAliveInterval = if ($KeepAliveConnection -eq 'Enabled') { [Nullable[uint32]]$KeepAliveIntervalMinutes } else { $null }
    Set-PolicyDwordEntry -Entries $entries -Name 'KeepAliveInterval' -Value $keepAliveInterval
}

if ($PSBoundParameters.ContainsKey('MonitorLimit')) {
    $monitorCount = if ($MonitorLimit -eq 'Enabled') { [Nullable[uint32]]$MaxMonitorCount } else { $null }
    Set-PolicyDwordEntry -Entries $entries -Name 'MaxMonitors' -Value $monitorCount
}

if ($PSBoundParameters.ContainsKey('DisplayResolutionLimit')) {
    $displayWidth = if ($DisplayResolutionLimit -eq 'Enabled') { [Nullable[uint32]]$MaxDisplayWidth } else { $null }
    $displayHeight = if ($DisplayResolutionLimit -eq 'Enabled') { [Nullable[uint32]]$MaxDisplayHeight } else { $null }
    Set-PolicyDwordEntry -Entries $entries -Name 'MaxXResolution' -Value $displayWidth
    Set-PolicyDwordEntry -Entries $entries -Name 'MaxYResolution' -Value $displayHeight
}

$triStatePolicies = [ordered]@{
    EndSessionOnLimit          = 'fResetBroken'
    DisconnectOnLockMsIdentity = 'fDisconnectOnLockMicrosoftIdentity'
    DisconnectOnLockLegacy     = 'fDisconnectOnLockLegacy'
    TimeZoneRedirection        = 'fEnableTimeZoneRedirection'
    RemoteAppShell             = 'UseShellAppRuntimeRemoteApp'
    NetworkLevelAuthentication = 'UserAuthentication'
    HevcHardwareEncoding       = 'HEVCHardwareEncodePreferred'
    H264HardwareEncoding       = 'AVCHardwareEncodePreferred'
    Avc444Mode                 = 'AVC444ModePreferred'
    HardwareGraphicsAdapter    = 'bEnumerateHWBeforeSW'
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

if ($PSBoundParameters.ContainsKey('AutomaticReconnection')) {
    $automaticReconnectValue = if ($AutomaticReconnection -eq 'Enabled') { [Nullable[uint32]]0 }
    elseif ($AutomaticReconnection -eq 'Disabled') { [Nullable[uint32]]1 }
    else { $null }
    Set-PolicyDwordEntry -Entries $entries -Name 'fDisableAutoReconnect' -Value $automaticReconnectValue
}

if ($script:PolicyEntriesChanged) {
    Write-PolicyEntries -Entries $entries -Path $policyPath
    Update-GptIni
}
Set-ManagedShortpathFirewallRule
if ($PSBoundParameters.ContainsKey('MachineInactivityLimit')) {
    Set-MachineInactivityLimitPolicy -State $MachineInactivityLimit -TemporaryRoot $SecurityPolicyRoot
}
Write-Log -Message 'Completed Azure Virtual Desktop session host policy configuration.'