# Configure-AVDSessionHostPolicy

> **Before you start:** Copy this folder to
> `customer/artifacts/Configure-AVDSessionHostPolicy/`, including the bundled CAB and its license
> notice, then run `Update-ImageArtifacts.ps1`. No optional template download entry is needed
> to use this checked-in snapshot. For a connected refresh, add the
> `AVDAdministrativeTemplates` entry from
> [`customer-examples/parameters/imageManagement/downloads.json`](../../../customer-examples/parameters/imageManagement/downloads.json)
> to `customer/parameters/imageManagement/downloads.json`, then run
> `Update-ImageArtifacts.ps1` to replace the staged CAB with the current upstream package.

Configures Azure Virtual Desktop session-host settings through Local Group Policy or direct
HKLM registry edits without requiring LGPO.exe. The artifact covers the settings exposed by
Microsoft's current
`terminalserver-avd.admx` template and the related inbox clipboard policies, including separate
session-host-to-client and client-to-session-host content restrictions.

All policy parameters default to `NotConfigured`. Running the artifact with defaults removes
these settings through the selected policy or registry path. Domain Group Policy and Intune can
still apply settings with higher precedence.

## Policy areas

- Clipboard redirection and directional content restrictions
- Screen capture protection
- Watermarking
- HEVC/H.265 hardware encoding
- Connection graphics data logging
- RDP Shortpath listener, client port range, and network paths

## Administrative template

This example includes the original 122,850-byte `AVDGPTemplate.cab` from Microsoft
Azure/RDS-Templates revision `7b32abff4132451f040b2c55d70c9c150f2989fb`, acquired on
2026-12-15. It is not repackaged. Its SHA-256 is
`B435A6E996F65D9F87373B2CA9AB7AC44F835569F93CB308AF012A11442350B2`.
The upstream MIT notice is preserved in [AVDGPTemplate.LICENSE.txt](AVDGPTemplate.LICENSE.txt).
See the [package inventory](../policy-packages.json) for the immutable source and license URLs,
and the [bundling rules](../../../docs/artifacts-guide.md#bundled-policy-templates) for refresh
and validation requirements. Keep the notice with the CAB when copying or distributing this
artifact. The unchanged CAB also contains Windows App templates; this script installs only the
AVD template and its languages.

`InstallAdministrativeTemplate` defaults to `$true`. Template acquisition follows this order:

1. If `AVDGPTemplate.cab` is present beside the script, install its `terminalserver-avd.admx` and
    included ADML languages under `C:\Windows\PolicyDefinitions`.
2. Otherwise, reuse the installed `terminalserver-avd.admx` without downloading if its machine
    definitions cover all AVD registry values managed by this artifact.
3. If definitions are missing or incomplete, attempt to download the current CAB from
    `https://aka.ms/avdgpo`, with a 30-second web-request timeout, then extract and install it.
4. If acquisition or installation fails, log a warning and continue with installed definitions
    and direct registry fallback for unsupported settings. Temporary download/extraction files
    are cleaned up.

Set `-InstallAdministrativeTemplate $false` to skip installation and downloads, while still using
any supported local definitions. This avoids an unnecessary network attempt in air-gapped builds.
The bundled CAB already makes template installation independent of internet access when the
complete artifact folder is copied. If it is omitted, the download and fallback paths still apply.

The expected local files are `terminalserver-avd.admx` for AVD-specific settings and
`TerminalServer.admx` for inbox clipboard settings. The script checks actual Computer/Machine
(or Both) DWORD definitions, the registry key, and individual value names, including option
elements; filename existence alone is not sufficient. Older templates can therefore result in
mixed policy/registry mode. An installed ADMX does not prove that the Windows/AVD version supports
the feature; the operating-system and client requirements still apply.

ADMX/ADML files provide Group Policy Editor visibility. Although Windows does not require these
files to process `Registry.pol`, this artifact deliberately uses direct registry edits for values
not covered by the installed definitions.

## Parameters

### Clipboard

| Parameter | Default | Values |
| --- | --- | --- |
| `ClipboardRedirection` | `NotConfigured` | `NotConfigured`, `Allow`, `Block` |
| `ServerToClientClipboard` | `NotConfigured` | `NotConfigured`, `Disabled`, `PlainText`, `PlainTextAndImages`, `PlainTextImagesAndRtf`, `PlainTextImagesRtfAndHtml` |
| `ClientToServerClipboard` | `NotConfigured` | Same values as `ServerToClientClipboard` |

Directional clipboard values map to the following DWORD data:

| Value | DWORD | Allowed content |
| --- | ---: | --- |
| `Disabled` | `0` | Nothing |
| `PlainText` | `1` | Plain text |
| `PlainTextAndImages` | `2` | Plain text and images |
| `PlainTextImagesAndRtf` | `3` | Plain text, images, and Rich Text Format |
| `PlainTextImagesRtfAndHtml` | `4` | Plain text, images, Rich Text Format, and HTML |

When either directional parameter is configured, the script sets `fDisableClip = 0` so the
session-host policy permits clipboard redirection. `ClipboardRedirection Block` can't be combined
with directional settings.

The host pool must also permit clipboard redirection:

```text
redirectclipboard:i:1
```

The most restrictive host-pool, Local Group Policy, domain Group Policy, or Intune setting wins.
Directional clipboard control requires one of the following session-host operating systems:

- Windows 11 Enterprise or Enterprise multi-session 22H2 or 23H2 with KB5039212 or later.
- Windows 11 Enterprise or Enterprise multi-session 21H2 with KB5039213 or later.
- Windows Server 2022 with KB5040437 or later.

### Security and graphics

| Parameter | Default | Values or range |
| --- | --- | --- |
| `ScreenCaptureProtection` | `NotConfigured` | `NotConfigured`, `Disabled`, `ClientOnly`, `ClientAndServer` |
| `Watermarking` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |
| `WatermarkingQrScale` | `4` | `1-10` |
| `WatermarkingOpacity` | `2000` | `100-9999` |
| `WatermarkingWidthFactor` | `320` | `100-1000` |
| `WatermarkingHeightFactor` | `180` | `100-1000` |
| `WatermarkingContent` | `ConnectionId` | `ConnectionId`, `DeviceId` |
| `HevcHardwareEncoding` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |
| `GraphicsDataLogging` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |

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
| `ManagedShortpathListener` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |
| `ManagedShortpathPort` | `3390` | `1024-65535` |
| `ManagedShortpathRemoteAddress` | `Any` | Optional client IP addresses, CIDR subnets, or Windows Firewall address ranges/keywords |
| `ShortpathClientPortRange` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |
| `ShortpathClientPortBase` | `38300` | `1024-49151` |
| `ShortpathClientPortCount` | `1000` | `100-64512`; the effective maximum also depends on the base port, and the resulting range can't exceed port `65535` |
| `ShortpathDirect` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |
| `ShortpathPublic` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |
| `ShortpathRelay` | `NotConfigured` | `NotConfigured`, `Enabled`, `Disabled` |

Setting `ManagedShortpathListener` to `Enabled` configures both the session-host listener policy
and its local Windows Firewall exception on `ManagedShortpathPort`. The AVD administrative
template does not create the exception itself; the script uses PowerShell NetSecurity cmdlets.
Run elevated or as SYSTEM on the image VM or session host. There is no separate firewall switch.

The rule `FederalAVD-ManagedShortpath-In-UDP` is an inbound UDP allow rule in `PersistentStore`,
restricted to `svchost.exe`, service `TermService`, the selected `ManagedShortpathPort`, and the
supplied remote addresses. It applies on all profiles to support domain and Entra joined hosts.
When `ManagedShortpathRemoteAddress` is omitted, the rule allows **Any source address**; supply
approved client/VPN subnets to restrict access. Reruns update the same rule, including changed
ports and sources. Omitting the address parameter on a later run resets its source scope to `Any`.
Setting `ManagedShortpathListener` to `NotConfigured` leaves firewall rules untouched, unlike
the policy settings that are removed from local policy. Setting it to `Disabled` removes only
this named local rule; it does not block traffic allowed by other rules.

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

### Restrict clipboard to plain text

This permits plain text in both directions while blocking images, RTF, HTML, and clipboard file
transfer:

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ClipboardRedirection Allow `
    -ServerToClientClipboard PlainText `
    -ClientToServerClipboard PlainText
```

The corresponding customization argument string is:

```text
-ClipboardRedirection Allow -ServerToClientClipboard PlainText -ClientToServerClipboard PlainText
```

### Protect a sensitive desktop

```powershell
./Configure-AVDSessionHostPolicy.ps1 `
    -ClipboardRedirection Block `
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

## Stage the administrative template

Add this entry to `customer/parameters/imageManagement/downloads.json`:

```json
"AVDAdministrativeTemplates": {
    "Description": "Azure Virtual Desktop Group Policy administrative templates.",
    "DownloadUrl": "https://aka.ms/avdgpo",
    "DestinationFileName": "AVDGPTemplate.cab",
    "DestinationFolders": [
        "Configure-AVDSessionHostPolicy"
    ]
}
```

Run the artifact update from the repository root:

```powershell
./deployments/Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId '<artifactsStorageAccountResourceId>'
```

For a disconnected management environment, download the CAB on an internet-connected machine and
transfer the artifact folder through your approved process:

```powershell
Invoke-WebRequest 'https://aka.ms/avdgpo' -OutFile 'AVDGPTemplate.cab'
```

Place `AVDGPTemplate.cab` beside `Configure-AVDSessionHostPolicy.ps1` before packaging. No internet
access is then required during image build or session-host customization. Without a staged CAB or
a complete installed AVD template, the default execution attempts a download before falling back.
Use `-InstallAdministrativeTemplate $false` to skip that attempt in a disconnected environment.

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
- [Clipboard redirection](https://learn.microsoft.com/azure/virtual-desktop/redirection-configure-clipboard)
- [Clipboard transfer direction](https://learn.microsoft.com/azure/virtual-desktop/clipboard-transfer-direction-data-types)
- [Screen capture protection](https://learn.microsoft.com/azure/virtual-desktop/screen-capture-protection)
- [Watermarking](https://learn.microsoft.com/azure/virtual-desktop/watermarking)
- [RDP Shortpath configuration](https://learn.microsoft.com/azure/virtual-desktop/configure-rdp-shortpath)
- [New-NetFirewallRule and persistent local rules](https://learn.microsoft.com/powershell/module/netsecurity/new-netfirewallrule)
- [Windows Firewall rule precedence and local policy merging](https://learn.microsoft.com/windows/security/operating-system-security/network-security/windows-firewall/rules)
- [GPU acceleration](https://learn.microsoft.com/azure/virtual-desktop/graphics-enable-gpu-acceleration)
