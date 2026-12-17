# Configure-AVDSessionHostPolicy

## Policy Reference and Operational Limits

Evidence: inbox `TerminalServer.admx`/English ADML and bundled
`AdminTemplates/terminalserver-avd.admx`/`en-us/terminalserver-avd.adml`, including
explanations, presentation labels, DWORD encodings and numeric bounds, corroborated by the
Microsoft feature references below. All values use Computer scope at
`HKLM\Software\Policies\Microsoft\Windows NT\Terminal Services`, even for Both-scope policies.
Omitted parents preserve configuration; companion defaults apply only for explicitly enabled
parents. `NotConfigured` removes values, not necessarily the underlying feature's default behavior.

The artifact uses Machine Registry.pol when installed ADMX exposes a setting, otherwise direct
HKLM writes. Registry/firewall writes are immediate; policy-file writes await policy processing.
Missing definitions do not make unsupported builds support a feature. Elevation/SYSTEM and
staged AVD templates are required. No runtime template download or `gpupdate` is performed.

Clipboard directions also affect shared `fDisableClip`: 1 only when both directions are
explicitly blocked in this invocation; otherwise 0 if either direction is configured; both
explicitly NotConfigured remove it. An omitted opposite direction remains unchanged.
The most restrictive User/Computer, host-pool and client settings win. Drive-redirection policy
can additionally block file clipboard transfer. Directional support requires eligible patched
Windows 11 Enterprise/multi-session or Server 2022 hosts; Windows 10 is not in the published
directional feature host list. Template UI availability does not establish runtime support.

Screen capture requires eligible Windows 10/11 22H2+ hosts and clients; watermarking and HEVC
have separate requirements. Graphics interval logging has no precise template minimum build;
verify collected events on the target build. After policy processing, restart hosts for
clipboard, capture, watermarking and graphics changes; test a new sign-in and reconnect for limits.

The owned firewall rule is `AVD-DS-Shortpath-Managed-Networks-In-UDP` in PersistentStore,
inbound UDP for `svchost.exe`/`TermService`. Disabled/NotConfigured remove only that rule.
Shortpath requires host-pool, network and client eligibility; UDP failure can fall back to TCP.
Do not assume public path availability in sovereign clouds. Domain/Intune policy can override
local policy/firewall. Offline checks do not prove effective policy, capture protection or UDP use.

Configures Azure Virtual Desktop session-host settings through Local Group Policy or direct
HKLM registry edits without requiring LGPO.exe. The artifact covers the settings exposed by
Microsoft's current
`terminalserver-avd.admx` template and related Windows inbox Remote Desktop Services policies,
including session limits, lock behavior, time-zone redirection, RemoteApp shell, and separate
session-host-to-client and client-to-session-host clipboard restrictions.

Policy choices have no defaults. Omitted policy parameters leave existing settings untouched;
explicit `NotConfigured` removes the selected managed setting through the policy or registry
path. A run with no policy parameters only installs the bundled templates. Numeric and content
options have defaults that apply only when their parent feature is explicitly enabled.
Domain Group Policy and Intune can still apply settings with higher precedence.

## Policy areas

- Session time limits and end-session behavior
- Entra ID session-lock behavior
- Time-zone redirection and enhanced RemoteApp shell
- Clipboard redirection and directional content restrictions
- Screen capture protection
- Watermarking
- HEVC/H.265 hardware encoding
- Connection graphics data logging
- RDP Shortpath listener, client port range, and network paths

## Parameters

### Session behavior

| Parameter | Default | Values |
| --- | --- | --- |
| `MaxIdleTime` | Omitted | `NotConfigured`, `Never`, or a duration below |
| `MaxDisconnectionTime` | Omitted | `NotConfigured`, `Never`, or a duration below |
| `EndSessionOnLimit` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `DisconnectOnLockMsIdentity` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `TimeZoneRedirection` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `RemoteAppShell` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |

Timeout durations match the Windows ADMX choices: `1 Minute`, `5 Minutes`, `10 Minutes`,
`15 Minutes`, `30 Minutes`, `1 Hour`, `2 Hours`, `3 Hours`, `6 Hours`, `8 Hours`, `12 Hours`,
`16 Hours`, `18 Hours`, `1 Day`, `2 Days`, `3 Days`, `4 Days`, and `5 Days`. The script converts
these to DWORD milliseconds. `Never` explicitly writes zero; `NotConfigured` removes the value.
No three-hour timeout or time-zone-redirection baseline is applied implicitly.

All six settings target Computer policy under
`Software\Policies\Microsoft\Windows NT\Terminal Services` in the inbox `TerminalServer.admx`
and matching English `TerminalServer.adml`:

| Parameter | Windows policy | DWORD value | Encoding |
| --- | --- | --- | --- |
| `MaxIdleTime` | Set time limit for active but idle Remote Desktop Services sessions | `MaxIdleTime` | Duration in milliseconds; `Never` = `0` |
| `MaxDisconnectionTime` | Set time limit for disconnected sessions | `MaxDisconnectionTime` | Duration in milliseconds; `Never` = `0` |
| `EndSessionOnLimit` | End session when time limits are reached | `fResetBroken` | Enabled = `1`; Disabled = `0` |
| `DisconnectOnLockMsIdentity` | Disconnect remote session on lock for Microsoft identity platform authentication | `fDisconnectOnLockMicrosoftIdentity` | Enabled = `1`; Disabled = `0` |
| `TimeZoneRedirection` | Allow time zone redirection | `fEnableTimeZoneRedirection` | Enabled = `1`; Disabled = `0` |
| `RemoteAppShell` | Enable enhanced shell experience for RemoteApp | `UseShellAppRuntimeRemoteApp` | Enabled = `1`; Disabled = `0` |

`EndSessionOnLimit Enabled` ends sessions at the configured active/idle limit instead of
disconnecting them. Disconnected-session limits end the disconnected session independently.
Session termination can discard unsaved work. Computer timeout policy takes precedence over
the corresponding User policy.

`DisconnectOnLockMsIdentity` applies to Microsoft identity platform authentication, not legacy
authentication protocols. `Enabled` disconnects on lock; `Disabled` shows the remote lock screen,
which does not provide the same passwordless and Conditional Access reevaluation experience.
Windows 11 requires the May 2024 cumulative update or later; Windows 10 21H2+ requires the June
2024 update or later; Windows Server 2022 requires the May 2024 update or later. Restart session
hosts after applying this policy. A machine inactivity policy can lock the session before the
RDS idle limit is reached, so validate the combined lock/disconnect behavior.

`TimeZoneRedirection Enabled` permits capable RDP clients to redirect their time zone.
`RemoteAppShell` controls the enhanced shell only for RemoteApp sessions. Microsoft's OneDrive
RemoteApp scenario requires Windows 11 Enterprise 24H2, or 22H2/23H2 with KB5040442 or later,
a compatible Windows client and side-by-side stack, and a session-host restart. Enabling this
policy alone does not configure OneDrive startup; use the OneDrive artifact for that setting.
Verify target Windows and client prerequisites using the references below; copying an ADMX or
writing a DWORD does not establish feature support.

### Clipboard

| Parameter | Default | Group Policy setting |
| --- | --- | --- |
| `ServerToClientClipboard` | Omitted | Restrict clipboard transfer from server to client |
| `ClientToServerClipboard` | Omitted | Restrict clipboard transfer from client to server |

The five restriction choices use short tokens mapped to Windows `TerminalServer.admx`
and its matching `en-US\TerminalServer.adml`. Selecting one corresponds to enabling the
named restriction policy and choosing the matching dropdown option in Group Policy Editor.
The script applies Computer policy under **Windows Components > Remote Desktop Services >
Remote Desktop Session Host > Device and Resource Redirection**.

| Choice | DWORD | Windows dropdown label |
| --- | ---: | --- |
| `Blocked` | `0` | Disable clipboard transfers from server to client (or client to server) |
| `Text` | `1` | Allow plain text |
| `TextImages` | `2` | Allow plain text and images |
| `TextImagesRtf` | `3` | Allow plain text, images and Rich Text Format |
| `TextImagesRtfHtml` | `4` | Allow plain text, images, Rich Text Format and HTML |

Both parameters use the same tokens. Content levels are cumulative, not independent format
selections. `NotConfigured` removes the managed restriction (Group Policy's **Not Configured**);
it does not block transfers. Omission leaves it unchanged. The highest restricted level still
excludes some clipboard formats; it is not an unrestricted-content setting.
The directional DWORDs are `SCClipLevel` and `CSClipLevel`, respectively, under
`HKLM\Software\Policies\Microsoft\Windows NT\Terminal Services`.

The overall clipboard policy is derived automatically. Selecting `Blocked`
for both directions writes `fDisableClip = 1`; any other explicit choice except `NotConfigured`
writes `fDisableClip = 0`. An omitted direction retains its existing content restriction.
Changing either direction can therefore
change the overall clipboard policy.

Setting one direction to `NotConfigured` removes only that direction's restriction and leaves
the overall policy unchanged. Setting both directions to `NotConfigured` removes both restrictions
and the overall clipboard policy. Domain/User policies and host-pool restrictions still apply.

The host pool must also permit clipboard redirection:

```text
redirectclipboard:i:1
```

The most restrictive host-pool, Local Group Policy, domain Group Policy, or Intune setting wins.
Directional clipboard control requires one of the following session-host operating systems:

- Windows 11 Enterprise or Enterprise multi-session 22H2 or 23H2 with KB5039212 or later.
- Windows 11 Enterprise or Enterprise multi-session 21H2 with KB5039213 or later.
- Windows Server 2022 with KB5040437 or later.

After applying the settings, refresh Group Policy and restart the session hosts, then test both
allowed and blocked clipboard formats in a new remote session. The installed ADMX determines
whether the policy is visible in Group Policy Editor; writing its DWORD does not establish support.

### Security and graphics

| Parameter | Default | Values or range |
| --- | --- | --- |
| `ScreenCaptureProtection` | Omitted | `NotConfigured`, `Disabled`, `ClientOnly`, `ClientAndServer` |
| `Watermarking` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `WatermarkingQrScale` | `4` | `1-10` |
| `WatermarkingOpacity` | `2000` | `100-9999` |
| `WatermarkingWidthFactor` | `320` | `100-1000` |
| `WatermarkingHeightFactor` | `180` | `100-1000` |
| `WatermarkingContent` | `ConnectionId` | `ConnectionId`, `DeviceId` |
| `HevcHardwareEncoding` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `GraphicsDataLogging` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |

Screen capture protection can block connections from unsupported clients. Watermarking requires a
supported client and Azure Virtual Desktop Insights to resolve a Connection ID. `DeviceId` content
is intended for personal host pools with Entra joined or hybrid joined session hosts.

HEVC hardware encoding is only appropriate for supported GPU session hosts and compatible Windows
clients. It requires a desktop application group, is not supported for RemoteApp, and can't be
used with multimedia redirection. Do not enable `HevcHardwareEncoding` on an image containing the
`Microsoft-AVD-Multimedia-Redirection` artifact.

### RDP Shortpath

| Parameter | Default | Values or range |
| --- | --- | --- |
| `ManagedShortpathListener` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `ManagedShortpathPort` | `3390` | `1024-65535` |
| `ManagedShortpathRemoteAddress` | `Any` | Optional client IP addresses, CIDR subnets, or Windows Firewall address ranges/keywords |
| `ShortpathClientPortRange` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `ShortpathClientPortBase` | `38300` | `1024-49151` |
| `ShortpathClientPortCount` | `1000` | `100-64512`; the effective maximum also depends on the base port, and the resulting range can't exceed port `65535` |
| `ShortpathDirect` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `ShortpathPublic` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |
| `ShortpathRelay` | Omitted | `NotConfigured`, `Enabled`, `Disabled` |

Setting `ManagedShortpathListener` to `Enabled` configures both the session-host listener policy
and its local Windows Firewall exception on `ManagedShortpathPort`. The AVD administrative
template does not create the exception itself; the script uses PowerShell NetSecurity cmdlets.
Run elevated or as SYSTEM on the image VM or session host. There is no separate firewall switch.

The rule `AVD-DS-Shortpath-Managed-Networks-In-UDP` is an inbound UDP allow rule in `PersistentStore`,
restricted to `svchost.exe`, service `TermService`, the selected `ManagedShortpathPort`, and the
supplied remote addresses. It applies on all profiles to support domain and Entra joined hosts.
When `ManagedShortpathRemoteAddress` is omitted, the rule allows **Any source address**; supply
approved client/VPN subnets to restrict access. Reruns update the same rule, including changed
ports and sources. Omitting the address parameter on a later run resets its source scope to `Any`.
Omitting `ManagedShortpathListener` leaves firewall rules untouched. Explicit `NotConfigured`
removes the listener policy values and this named local rule. `Disabled` writes the disabled
policy and also removes the rule. Neither blocks traffic allowed by other rules.

This is a local persistent firewall rule, not a Local Group Policy firewall rule or an ADMX
setting. If domain GPO or Intune disables local firewall rule merging, deliver the exception
centrally; the script's local rule cannot override that restriction. The script does not change firewall
profiles, enable rule merging, override explicit block rules, or modify centrally managed rules.

NSG, routing, and host-pool settings must also allow the selected port. FederalAVD's Networking
deployment exposes `rdpShortpathManagedNetworks` for an NSG rule on UDP **3390**; a custom listener
port requires a matching network rule. This firewall rule is for the static managed listener,
not the dynamic ICE/STUN/TURN ports, and does not change those network-path policies.

Public STUN and TURN paths also require outbound UDP connectivity and compatible host-pool
networking settings. TURN is available in Azure Commercial but not Azure Government. Keep TURN
enabled in supported environments unless you have a specific troubleshooting or policy reason to
disable it.

The three Shortpath network-path policies use Microsoft's ADMX encoding: `Enabled` writes DWORD
`1`, `Disabled` writes DWORD `2`, and `NotConfigured` removes the local policy value. This differs
from the other enabled/disabled policies in this artifact, which use DWORD `1` and `0`.

## Examples

### Configure session behavior

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -MaxIdleTime '1 Hour' `
    -MaxDisconnectionTime '3 Hours' `
    -EndSessionOnLimit Enabled `
    -TimeZoneRedirection Enabled
```

For a RemoteApp pool, specify `-RemoteAppShell Enabled` explicitly. To remove selected managed
policies without changing the others:

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -MaxIdleTime NotConfigured `
    -RemoteAppShell NotConfigured
```

### Restrict clipboard to plain text

This permits plain text in both directions while blocking images, RTF, HTML, and clipboard file
transfer:

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ServerToClientClipboard Text `
    -ClientToServerClipboard Text
```

The corresponding customization argument string is:

```text
-ServerToClientClipboard Text -ClientToServerClipboard Text
```

### Protect a sensitive desktop

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ServerToClientClipboard Blocked `
    -ClientToServerClipboard Blocked `
    -ScreenCaptureProtection ClientAndServer `
    -Watermarking Enabled
```

### Enable managed-network Shortpath

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ManagedShortpathListener Enabled
```

This opens local UDP port `3390` to any source address. The same firewall behavior applies in
policy and direct-registry modes. To select a different port and restrict
source addresses:

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ManagedShortpathListener Enabled `
    -ManagedShortpathPort 3391 `
    -ManagedShortpathRemoteAddress '192.0.2.0/24'
```

Replace the documentation subnet with your approved client/VPN subnet. Deploy matching network
controls, apply policy and restart the session hosts, then confirm **UDP (Private Network)** in
Windows App Connection Information. Verify the effective firewall policy after domain/Intune
policies apply; creating a local rule does not prove that the effective policy permits it.

For multiple source subnets, pass a PowerShell string array to `ManagedShortpathRemoteAddress`.

### Constrain STUN and TURN client ports

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ShortpathClientPortRange Enabled `
    -ShortpathClientPortBase 38300 `
    -ShortpathClientPortCount 1000
```

## Policy processing

For settings covered by the installed ADMX, the script writes machine settings to
`C:\Windows\System32\GroupPolicy\Machine\Registry.pol`, preserves unrelated policy entries, and
updates `gpt.ini`. `NotConfigured` writes the standard Group Policy deletion marker so a setting
previously managed by this artifact is removed from the live registry on the next policy refresh.

For settings not covered by the installed ADMX, it writes DWORD values directly under
`HKLM:\Software\Policies\Microsoft\Windows NT\Terminal Services`. `NotConfigured` removes the
individual live registry value if present. It removes matching stale values/deletion markers
from local `Registry.pol` when switching to this fallback, preserving unrelated entries. A purely
registry-mode run does not create `Registry.pol` or update `gpt.ini` unless stale entries need
cleanup. Logs distinguish `Local Group Policy` and `Direct registry` writes.

The script doesn't run `gpupdate` during image build. Windows processes the local policy at startup.
Direct registry writes occur immediately, but features can still require a restart or new session.
Domain Group Policy and Intune can override either configuration path. Validate effective settings
and actual behavior on the target Windows/AVD build after policy refresh and the required restart.

Logs are written to `C:\Windows\Logs\Configure-AVDSessionHostPolicy-<timestamp>.log`.

## References

- [Azure Virtual Desktop administrative template](https://learn.microsoft.com/azure/virtual-desktop/administrative-template)
- [Windows Remote Desktop Services policy mappings](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-admx-terminalserver)
- [Session-lock behavior and prerequisites](https://learn.microsoft.com/azure/virtual-desktop/configure-session-lock-behavior)
- [Enhanced RemoteApp shell and OneDrive prerequisites](https://learn.microsoft.com/azure/virtual-desktop/onedrive-remoteapp)
- [Clipboard redirection](https://learn.microsoft.com/azure/virtual-desktop/redirection-configure-clipboard)
- [Clipboard transfer direction](https://learn.microsoft.com/azure/virtual-desktop/clipboard-transfer-direction-data-types)
- [Screen capture protection](https://learn.microsoft.com/azure/virtual-desktop/screen-capture-protection)
- [Watermarking](https://learn.microsoft.com/azure/virtual-desktop/watermarking)
- [RDP Shortpath configuration](https://learn.microsoft.com/azure/virtual-desktop/configure-rdp-shortpath)
- [New-NetFirewallRule and persistent local rules](https://learn.microsoft.com/powershell/module/netsecurity/new-netfirewallrule)
- [Windows Firewall rule precedence and local policy merging](https://learn.microsoft.com/windows/security/operating-system-security/network-security/windows-firewall/rules)
- [GPU acceleration](https://learn.microsoft.com/azure/virtual-desktop/graphics-enable-gpu-acceleration)

## Updating Administrative Templates

The ADMX and English ADML files are already included in [AdminTemplates](AdminTemplates/).
To refresh them, run the [Prepare bundled artifact refresh PR workflow](../../../.github/workflows/refresh-bundled-artifacts.yml),
or run this command from the repository root on a connected Windows system after establishing
redistribution/repackaging rights:

```powershell
& ./tools/Update-RepositoryArtifactSnapshots.ps1 -PackageNames AVD `
    -ApprovalReference 'Your actual redistribution/repackaging approval record'
```

Review the changes, then copy the updated `AdminTemplates` folder and
[AVDGPTemplate.LICENSE.txt](AVDGPTemplate.LICENSE.txt) into
`customer/artifacts/Configure-AVDSessionHostPolicy/` and rerun `Update-ImageArtifacts.ps1`.
For disconnected environments, transfer the complete updated artifact through the approved process.
See [scheduled artifact refresh](../../../docs/artifacts-guide.md#scheduled-artifact-refresh) for workflow setup.

### Template Installation

The script always copies all bundled ADMX files from `AdminTemplates` into
`C:\Windows\PolicyDefinitions` and English ADML files from `AdminTemplates/en-us` into its
`en-us` subdirectory, overwriting existing copies. Missing or empty template folders and copy
errors fail the artifact before policy configuration. No package is downloaded or extracted
on the image VM. Policy-specific handling for
settings absent from older or inbox templates remains separate from package availability.

The expected local files are `terminalserver-avd.admx` for AVD-specific settings and
`TerminalServer.admx` for inbox clipboard settings. The script checks actual Computer/Machine
(or Both) DWORD definitions, the registry key, and individual value names, including option
elements; filename existence alone is not sufficient. Older templates can therefore result in
mixed policy/registry mode. An installed ADMX does not prove that the Windows/AVD version supports
the feature; the operating-system and client requirements still apply.

ADMX/ADML files provide Group Policy Editor visibility. Although Windows does not require these
files to process `Registry.pol`, this artifact deliberately uses direct registry edits for values
not covered by the installed definitions.
