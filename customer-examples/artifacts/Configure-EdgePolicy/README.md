# Configure-EdgePolicy.ps1

## Policy Reference and Operational Limits

Evidence: bundled `AdminTemplates/msedge.admx` and matching `en-us/msedge.adml`,
corroborated by the [Microsoft Edge policy reference](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies).
The wrapper chooses mandatory Computer policy at `HKLM\Software\Policies\Microsoft\Edge`,
not Recommended policy, even where ADMX supports both scopes. Scalars use the root;
lists use same-named subkeys containing numbered strings. Skipping a value preserves it.

By default stages `DownloadRestrictions=4` (block malicious downloads), `HideFirstRunExperience=1`,
`NonRemovableProfileEnabled=1` and `HttpsUpgradesEnabled=0`. These hide first-run UI,
require a non-removable work/school profile where supported, and disable automatic HTTPS
upgrades. Review these fixed choices before deployment; they are not exposed as parameters.

Policy availability depends on browser version, Windows management status and profile type;
several policies exclude personal Microsoft accounts. Historical ADMX minima are not a
current support guarantee. Use supported Edge/Windows and the complete bundled templates.
Missing templates fail; no runtime policy-template downloads or `gpupdate` are performed.

After startup/Computer policy refresh, inspect `edge://policy` and test a restarted browser.
ManagedSearchEngines and first-run changes require restart. Domain/MDM settings can override
local policy. Declared `WhatIf` support does not fully guard direct file writes. Offline
tests establish emitted configuration, not effective policy or live browser behavior.

## Overview

This PowerShell script configures Microsoft Edge browser policies for Azure Virtual Desktop (AVD) environments using a built-in Registry.pol (PReg format) direct writer — no LGPO.exe required. It applies enterprise-grade security and usability settings tailored for government and highly regulated environments.

## Purpose

- Configure Microsoft Edge policies via Local Group Policy
- Enable developer tools for authorized users
- Configure SmartScreen allowlist for trusted domains
- Allow popups for specific trusted URLs
- Optionally select client certificates for specified sites
- Optionally limit certificate-warning click-through to approved HTTPS origins
- Optimize Edge for AVD environments

## Parameters

### `DeveloperTools`

- **Type:** String: `Allowed`, `Blocked`, `Unchanged`, `NotConfigured`
- **Default:** `Allowed`
- **Mapping:** DWORD 1 allows tools, 2 blocks tools; Unchanged preserves policy and
  NotConfigured removes it. Removal does not mean blocked. Browser defaults and other
  policy can still apply. The ADMX value 0 (restrict enterprise-extension inspection)
  is not exposed here.

### `ResetPolicy`

Array of owned policy names: `SmartScreenAllowListDomains`, `PopupsAllowedForUrls`,
`SearchProvider`, `DownloadRestrictions`, `HideFirstRunExperience`,
`NonRemovableProfileEnabled`, `HttpsUpgradesEnabled`, `ExtensionSettings`,
`MultimediaRedirection`, `SSLErrorOverrides`, `AutoSelectCertificateForUrls`. Default: empty. Resets remove selected local policy after applying
other image defaults; they do not
erase unrelated/domain/MDM settings. `SearchProvider` removes all provider values.
Do not pass explicit data and a reset for the same setting. Empty list data preserves
policy; use a reset to remove the managed list.

### `SmartScreenAllowListDomains`

- **Type:** String array
- **Default:** `@('portal.azure.com', 'core.windows.net', 'portal.azure.us', 'usgovcloudapi.net')`
- **Description:** Domains exempted from Microsoft Defender SmartScreen warnings
- **Policy Reference:** [SmartScreenAllowListDomains](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#smartscreenallowlistdomains)

### `PopupsAllowedForUrls`

- **Type:** String array
- **Default:** `@('[*.]mil', '[*.]gov', '[*.]portal.azure.us', '[*.]usgovcloudapi.net', '[*.]azure.com', '[*.]azure.net')`
- **Description:** URL patterns allowed to display popup windows
- **Policy Reference:** [PopupsAllowedForUrls](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#popupsallowedforurls)

### `AutoSelectCertificateForUrls`

One rule per URL pattern. Each rule has a `pattern` string and a `filter` object, supplied as
a hashtable (or a JSON string); for example:

```powershell
$rules = @(
    @{ pattern = 'https://app.example.gov'; filter = @{ ISSUER = @{ CN = 'Example Issuing CA' } } }
    @{ pattern = 'https://portal.example.gov'; filter = @{ SUBJECT = @{ O = 'Example Organization' } } }
)
.\Configure-EdgePolicy.ps1 -AutoSelectCertificateForUrls $rules
```

Nonempty input replaces the local list; omission, `$null`, or `@()` preserves it.
`-ResetPolicy AutoSelectCertificateForUrls` removes it; do not combine reset and input.
The script checks for a nonempty `pattern` and an object-valued `filter`; it does not
validate browser URL-pattern syntax or the filter schema. Use the vendor format and inspect
`edge://policy`. An empty filter (`@{}`) imposes no extra restriction beyond the server's
certificate request. Use narrowly scoped patterns and issuer/subject filters; automatic
selection can disclose a client certificate to a matching site.

For an Image Build customization, separate the rules with commas. In the Portal's
**Arguments** field enter:

```text
-AutoSelectCertificateForUrls @{ pattern = 'https://app.example.gov'; filter = @{ ISSUER = @{ CN = 'Example Issuing CA' } } }, @{ pattern = 'https://portal.example.gov'; filter = @{} }
```

In an Image Build ARM parameter file, use the same text; single quotes need no JSON escaping:

```json
"vdiCustomizations": {
  "value": [{
    "name": "Configure-EdgePolicy",
    "blobNameOrUri": "Configure-EdgePolicy.zip",
    "arguments": "-AutoSelectCertificateForUrls @{ pattern = 'https://app.example.gov'; filter = @{ ISSUER = @{ CN = 'Example Issuing CA' } } }, @{ pattern = 'https://portal.example.gov'; filter = @{} }"
  }]
}
```

The empty filter in the second example is intentionally broad and should be replaced with a
suitable filter for production.

The bundled `msedge.admx`/English ADML defines this policy for Computer and User under
Content settings; this artifact writes mandatory Computer policy as numbered `REG_SZ`
values under `Software\Policies\Microsoft\Edge\AutoSelectCertificateForUrls`. Edge's
documented minimum is version 77; use a currently supported browser and Windows build.
Dynamic refresh is supported, but verify the effective policy and certificate selection in
a new browser session. Domain/MDM policy can override local settings. Unconfigured policy
does not automatically select a certificate. See the
[Microsoft policy reference](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/autoselectcertificateforurls).

### `SSLErrorOverrideAllowed`, `SSLErrorOverrideAllowedForOrigins`

- **Type:** `SSLErrorOverrideAllowed` is `Allowed`, `Blocked`, `Unchanged` or `NotConfigured`;
  `SSLErrorOverrideAllowedForOrigins` is a string array.
- **Default:** `Unchanged` and an empty list, so existing certificate-warning policy is preserved.
- **Mapping:** `Blocked` writes `SSLErrorOverrideAllowed=0`; `Allowed` writes `1`;
  `NotConfigured` removes the global value. Origin patterns are numbered `REG_SZ` values under
  `SSLErrorOverrideAllowedForOrigins`.
- **Required pairing:** A nonempty origin list is rejected unless the global policy is explicitly
  `Blocked`. In that state, users can click through HTTPS warnings only for listed origins. If the
  global policy is Allowed or unconfigured, the origin list has no effect.
- **Pattern semantics:** Use an origin such as `https://management.example.gov` or
  `[*.]internal.example.gov`. A plain `*` is not accepted. Matching is origin-based, so paths and
  queries are ignored.
- **Security limit:** This permits manual warning click-through. It does not make an invalid or
  incomplete certificate valid and it does not repair a missing CA chain. For internal PKI, install
  the issuing CA and intermediates and use certificate policies instead. A warning exception may be
  appropriate for a narrowly scoped legacy service in an isolated environment, but the origin list
  must be reviewed as a security exception. Use `-ResetPolicy SSLErrorOverrides` to remove both.
- **Policy Reference:** [SSLErrorOverrideAllowed](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-browser-policies/sslerroroverrideallowed),
  [SSLErrorOverrideAllowedForOrigins](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-browser-policies/sslerroroverrideallowedfororigins)

### `DefaultSearchProviderEnabled`

- **Type:** Nullable bool
- **Default:** `$null` (policy left unconfigured - not written to the registry at all)
- **Description:** Explicitly enables or disables address-bar search. Pass `$true` to force it on (locking out any future override) or `$false` to disable address-bar search entirely. Leave unset to skip this policy - Edge's normal unmanaged behavior already allows address-bar search.
- **Policy Reference:** [DefaultSearchProviderEnabled](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchproviderenabled)

### `ManagedSearchEngines`

- **Type:** One hashtable per engine, or one JSON array string; optional
- **Default:** `''` (not applied)
- **Description:** Up to 100 search engines, one marked `is_default = $true`. When set as a mandatory policy, users cannot add, remove, or edit entries but can pick which listed engine is the default. Each engine can also carry its own `keyword` - typing that keyword followed by a space in the address bar searches with that engine directly, without changing the default.
- **Policy Reference:** [ManagedSearchEngines](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/managedsearchengines)
- **Transitions:** Do not combine this with `DefaultSearchProviderSearchURL`; the script
  rejects that ambiguity before writes. Managed engines remove the legacy URL, name,
  keyword and suggestion values. Selecting a single provider removes managed engines
  and replaces optional companion values, removing omitted companions. Browser restart
  is required for managed engines. Domain policy can still supply a competing URL.

### `DefaultSearchProviderName`, `DefaultSearchProviderKeyword`, `DefaultSearchProviderSearchURL`, `DefaultSearchProviderSuggestURL`

- **Type:** String, optional
- **Default:** `''` (not applied)
- **Description:** Simpler alternative to `ManagedSearchEngines` - enforces a single default search provider. Only written when `DefaultSearchProviderSearchURL` is non-empty. Do not set both this group and `ManagedSearchEngines` - see the note above.
- **Policy Reference:** [DefaultSearchProviderSearchURL](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidersearchurl), [DefaultSearchProviderName](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidername), [DefaultSearchProviderKeyword](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchproviderkeyword), [DefaultSearchProviderSuggestURL](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/defaultsearchprovidersuggesturl)

### `ExtensionSettings`

Complete Edge `ExtensionSettings` policy, as a hashtable keyed by extension ID (or a JSON object
string). Empty preserves the existing policy; a nonempty value
replaces the complete browser extension-management value. It is not merged with prior local,
domain or MDM JSON. Include every managed extension that must remain enforced. Reset with
`-ResetPolicy ExtensionSettings`.

The Microsoft Multimedia Redirection (MMR) extension ID is
`joeclbldhdmoijbaagobkhlpfjglcihd`. To force-install it, include an object with
`installation_mode: force_installed` and Edge's update URL. MMR is currently unsupported in
Azure Government, so do not enable it there; keep the policy for commercial-cloud images only.

### `MultimediaRedirectionAllowedVideoSites`, `MultimediaRedirectionAllowedCallSites`, `MultimediaRedirectionHideAdvancedSettings`

These values are written beneath
`HKLM\Software\Policies\Microsoft\Edge\3rdparty\extensions\joeclbldhdmoijbaagobkhlpfjglcihd\policy`.
Site lists are string arrays of FQDNs, optionally followed by one path segment, as documented
by Microsoft; the script stores them semicolon-delimited. Empty lists preserve prior values. `HideAdvancedSettings` is a nullable Boolean;
`$true` writes DWORD `1`, `$false` writes `0`, and omission preserves policy. Use
`-ResetPolicy MultimediaRedirection` to remove these three extension-specific values without
removing the complete `ExtensionSettings` policy.

### Usage Examples

### Install MMR Extension for an Azure Commercial Image

Run on the target VM from the artifact folder; image builds and session-host customizations run it automatically.

```powershell
$extensionSettings = @{
    joeclbldhdmoijbaagobkhlpfjglcihd = @{
        installation_mode = 'force_installed'
        update_url        = 'https://edge.microsoft.com/extensionwebstorebase/v1/crx'
    }
}
.\Configure-EdgePolicy.ps1 `
    -ExtensionSettings $extensionSettings `
    -MultimediaRedirectionAllowedVideoSites 'learn.microsoft.com', 'video.example.com' `
    -MultimediaRedirectionHideAdvancedSettings $true
```

The same settings in the **Arguments** field or a parameter file `arguments` value:

```text
-ExtensionSettings @{ joeclbldhdmoijbaagobkhlpfjglcihd = @{ installation_mode = 'force_installed'; update_url = 'https://edge.microsoft.com/extensionwebstorebase/v1/crx' } } -MultimediaRedirectionAllowedVideoSites 'learn.microsoft.com','video.example.com' -MultimediaRedirectionHideAdvancedSettings $true
```

### Basic Usage (Default Settings)

```powershell
.\Configure-EdgePolicy.ps1
```

### Disable Developer Tools

```powershell
.\Configure-EdgePolicy.ps1 -DeveloperTools Blocked
```

### Limit Certificate-Warning Click-Through to Approved Origins

```powershell
.\Configure-EdgePolicy.ps1 `
    -SSLErrorOverrideAllowed Blocked `
    -SSLErrorOverrideAllowedForOrigins @(
        'https://management.example.gov',
        '[*.]legacy.internal.example.gov'
    )
```

### Custom SmartScreen Allowlist

```powershell
$domains = @('portal.azure.com', 'portal.azure.us', 'contoso.com')
.\Configure-EdgePolicy.ps1 -SmartScreenAllowListDomains $domains
```

### Custom Popup Allowlist

```powershell
$popups = @('[*.]mil', '[*.]gov', '[*.]contoso.com')
.\Configure-EdgePolicy.ps1 -PopupsAllowedForUrls $popups
```

### Complete Custom Configuration

```powershell
.\Configure-EdgePolicy.ps1 `
    -DeveloperTools Blocked `
  -SmartScreenAllowListDomains @('portal.azure.us', 'contoso.gov') `
  -PopupsAllowedForUrls @('[*.]mil', '[*.]gov')
```

### Enforce a Single Managed Search Engine

```powershell
$searchEngines = @{
    is_default  = $true
    keyword     = 'bing.com'
    name        = 'Bing'
    search_url  = 'https://www.bing.com/search?q={searchTerms}'
    suggest_url = 'https://www.bing.com/osjson.aspx?query={searchTerms}'
}

.\Configure-EdgePolicy.ps1 -ManagedSearchEngines $searchEngines
```

### Enforce a Single Default Search Provider (Legacy, Simpler Alternative)

Use this instead of `ManagedSearchEngines` when you only need to enforce one provider:

```powershell
.\Configure-EdgePolicy.ps1 `
    -DefaultSearchProviderName 'Bing' `
    -DefaultSearchProviderKeyword 'bing.com' `
    -DefaultSearchProviderSearchURL 'https://www.bing.com/search?q={searchTerms}' `
    -DefaultSearchProviderSuggestURL 'https://www.bing.com/osjson.aspx?query={searchTerms}'
```

### Air-Gapped Environment: Default Engine Plus a Keyword-Triggered Secondary Engine

A customer in an air-gapped network needs an internal search portal as the default, plus a
quick "go" keyword shortcut to jump straight to an internal knowledge base without changing
the default. Typing `go <query>` (keyword, then space, then search terms) in the address bar
searches with that specific engine, bypassing the default:

```powershell
$searchEngines = @(
    @{
        is_default  = $true
        keyword     = 'search.contoso.mil'
        name        = 'Contoso Enterprise Search'
        search_url  = 'https://search.contoso.mil/search?q={searchTerms}'
        suggest_url = 'https://search.contoso.mil/suggest?q={searchTerms}'
    }
    @{
        keyword    = 'go'
        name       = 'Contoso Quick Search'
        search_url = 'https://go.contoso.mil/search?q={searchTerms}'
    }
)

.\Configure-EdgePolicy.ps1 -ManagedSearchEngines $searchEngines
```

As an **Arguments** value:

```text
-ManagedSearchEngines @{ is_default = $true; keyword = 'search.contoso.mil'; name = 'Contoso Enterprise Search'; search_url = 'https://search.contoso.mil/search?q={searchTerms}' }, @{ keyword = 'go'; name = 'Contoso Quick Search'; search_url = 'https://go.contoso.mil/search?q={searchTerms}' }
```

### Disable Address Bar Search

```powershell
.\Configure-EdgePolicy.ps1 -DefaultSearchProviderEnabled $false
```

## What the Script Does

### 1. Policy Configuration

#### Developer Tools

- Enables/disables F12 Developer Tools access
- Useful for restricting advanced browser features in production

#### SmartScreen Allowlist

- Adds trusted domains to bypass SmartScreen warnings
- Essential for internal applications and Azure portals
- Prevents false positives on known-safe domains

#### Popup Management

- Allows popups from specified URL patterns
- Critical for Azure portals and government websites
- Uses wildcard patterns for domain matching

### 2. Policy Application

Automatic HTTP-to-HTTPS upgrades are disabled with `HttpsUpgradesEnabled=0`
(Computer DWORD under `SOFTWARE\Policies\Microsoft\Edge`) in both the Registry.pol and
direct-registry fallback paths. This preserves the artifact's intended HTTP compatibility;
explicit HTTPS navigation is still available, but automatic upgrades no longer provide their
usual transport-security benefit.

The mapping was checked against `MSEdge.admx` and its matching English ADML, together with
[Microsoft's HttpsUpgradesEnabled reference](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/httpsupgradesenabled).
This policy requires Edge 136 or later and supports dynamic refresh. It replaces
`AutomaticHttpsDefault`, which Microsoft marks obsolete and ineffective after Edge 139.
Use a supported current Edge version and verify the effective value in `edge://policy`;
older staged administrative templates will not display the new policy in Group Policy Editor.

- Writes settings directly to `Registry.pol` in MS-GPREG (PReg) binary format — no LGPO.exe or internet access required
- Updates `gpt.ini` so the Group Policy client on deployed session hosts knows to process the Registry CSE
- `gpupdate` is intentionally not called during image build; the GP client processes `Registry.pol` automatically at startup/logon on deployed machines

### 3. Rejects Incomplete Template Packages

The artifact requires the staged Edge templates and matching English resources. Missing files
terminate execution before policy configuration; an incomplete package never silently switches
to direct registry writes.

## Policy Settings Applied

```text
Computer Configuration
└── Administrative Templates
    └── Microsoft Edge
        ├── Allow Developer Tools: [Configured]
        ├── Configure the list of domains for which SmartScreen won't trigger warnings: [Enabled]
        │   └── Domains: [portal.azure.com, core.windows.net, ...]
        └── Allow pop-ups on specific sites: [Enabled]
            └── URL patterns: [[*.]mil, [*.]gov, ...]
```

## Registry Locations

### Developer Tools

```text
HKLM:\SOFTWARE\Policies\Microsoft\Edge
  DeveloperToolsAvailability: 1 (Allowed) or 2 (Disallowed)
```

### SmartScreen Allowlist

```text
HKLM:\SOFTWARE\Policies\Microsoft\Edge\SmartScreenAllowListDomains
  1: portal.azure.com
  2: core.windows.net
  ...
```

### Popup Allowlist

```text
HKLM:\SOFTWARE\Policies\Microsoft\Edge\PopupsAllowedForUrls
  1: [*.]mil
  2: [*.]gov
  ...
```

### Search Provider

```text
HKLM:\SOFTWARE\Policies\Microsoft\Edge
  DefaultSearchProviderEnabled: only written when the parameter is explicitly set to $true or $false; 1 (Enabled) or 0 (Disabled)

  # Legacy single-provider fields - written only when DefaultSearchProviderSearchURL is set;
  # takes priority over ManagedSearchEngines when both parameters are supplied.
  DefaultSearchProviderSearchURL, DefaultSearchProviderName, DefaultSearchProviderKeyword,
  DefaultSearchProviderSuggestURL

  # Multi-engine JSON list - written only when ManagedSearchEngines is non-empty AND
  # DefaultSearchProviderSearchURL is not set.
  ManagedSearchEngines: <JSON array string>
```

## Domain Pattern Matching

### Wildcard Patterns

The `PopupsAllowedForUrls` policy supports wildcard patterns:

| Pattern | Matches |
| --- | --- |
| `[*.]mil` | All `.mil` domains and subdomains |
| `[*.]gov` | All `.gov` domains and subdomains |
| `portal.azure.us` | Exact domain match only |
| `[*.]contoso.com` | All Contoso subdomains |

### Examples

- `[*.]mil` matches: `defense.mil`, `portal.defense.mil`, `subdomain.example.mil`
- `portal.azure.us` matches: `portal.azure.us` (exact match only)

## Logging

Logs are created in:

```text
C:\Windows\Logs\Configuration\Configure-EdgePolicy-<timestamp>.log
```

Log entries include:

- Policy application details
- Registry value creation
- gpupdate execution results

## Functions

| Function | Description |
| --- | --- |
| `Get-InternetFile` | Downloads files from URLs with progress tracking |
| `New-Log` | Initializes logging infrastructure |
| `Remove-RegistryKey` | Removes a registry key |
| `Remove-RegistryValue` | Removes a registry value |
| `Set-PolicyRegistryValue` | Queues a registry value for writing to Registry.pol |
| `Remove-PolicyRegistryValue` | Queues a registry value deletion in Registry.pol |
| `Clear-PolicyRegistryKeyValues` | Queues removal of all values under a registry key in Registry.pol |
| `Invoke-PolicyUpdate` | Flushes the queue to Registry.pol and updates gpt.ini |
| `Set-RegistryValue` | Creates or updates registry values outside Group Policy |
| `Write-Log` | Writes formatted log entries |

## Requirements

- **OS:** Windows 10 or Windows 11
- **Permissions:** Administrator / SYSTEM
- **PowerShell:** 5.1 or higher
- **Microsoft Edge:** Chromium-based Edge (pre-installed on Windows 10/11)
- **Network Access:** Not required — policies are written directly to Registry.pol

## Offline Usage

Transfer the complete artifact folder, including `AdminTemplates` and the provenance notice.
The script copies those local templates and requires no network access. Already-installed
templates alone do not replace the required artifact folder. See
[Updating Administrative Templates](#updating-administrative-templates).

```powershell
.\Configure-EdgePolicy.ps1
```

## Default Configuration (Government Cloud)

The default settings are optimized for Azure Government Cloud environments:

### SmartScreen Allowlist

- `portal.azure.com` - Azure Commercial Portal
- `core.windows.net` - Azure Storage (Commercial)
- `portal.azure.us` - Azure Government Portal
- `usgovcloudapi.net` - Azure Government APIs

### Popup Allowlist

- `[*.]mil` - All U.S. military domains
- `[*.]gov` - All U.S. government domains
- `[*.]portal.azure.us` - Azure Government portal subdomains
- `[*.]usgovcloudapi.net` - Azure Government API subdomains
- `[*.]azure.com` - Azure commercial domains
- `[*.]azure.net` - Azure infrastructure domains

## Troubleshooting

### Common Issues

**Issue:** Edge policies not applied

- **Solution:** Run `gpupdate /force`; verify registry values were created

**Issue:** Popups still blocked on allowlisted sites

- **Solution:** Verify URL pattern syntax; restart Edge browser

**Issue:** SmartScreen still warns on allowlisted domains

- **Solution:** Check domain spelling; ensure SmartScreen is enabled in Edge

### Verification

Check if policies were applied:

```powershell
# Check Developer Tools setting
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -Name DeveloperToolsAvailability

# Check SmartScreen allowlist
Get-ChildItem "HKLM:\SOFTWARE\Policies\Microsoft\Edge\SmartScreenAllowListDomains"

# Check popup allowlist
Get-ChildItem "HKLM:\SOFTWARE\Policies\Microsoft\Edge\PopupsAllowedForUrls"

# Generate Group Policy report
gpresult /h C:\Temp\gpresult.html
```

## Best Practices

1. **Customize for Environment:** Adjust domain lists for your specific requirements
2. **Security First:** Only allowlist domains you trust
3. **Test Thoroughly:** Verify popup and SmartScreen behavior after deployment
4. **Document Changes:** Keep track of custom domain additions
5. **Regular Updates:** Review and update allowlists periodically

## References

- [Microsoft Edge Enterprise Policies](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies)
- [SmartScreenAllowListDomains Policy](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#smartscreenallowlistdomains)
- [PopupsAllowedForUrls Policy](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies#popupsallowedforurls)

## Support

For issues or questions related to this script, refer to the main repository documentation or contact your IT support team.

## Updating Administrative Templates

The ADMX and English ADML files are already included in [AdminTemplates](AdminTemplates/).
To refresh them, run the [Prepare bundled artifact refresh PR workflow](../../../.github/workflows/refresh-bundled-artifacts.yml),
or run this command from the repository root on a connected Windows system after establishing
redistribution/repackaging rights:

```powershell
& ./tools/Update-RepositoryArtifactSnapshots.ps1 -PackageNames Edge `
  -ApprovalReference 'Your actual redistribution/repackaging approval record'
```

Review the changes, then copy the updated `AdminTemplates` folder and
[MicrosoftEdgePolicyTemplates.NOTICE.txt](MicrosoftEdgePolicyTemplates.NOTICE.txt) into
`customer/artifacts/Configure-EdgePolicy/` and rerun `Update-ImageArtifacts.ps1`.
For disconnected environments, transfer the complete updated artifact through the approved process.
See [scheduled artifact refresh](../../../docs/solutions/image-management/reference-artifact-authoring.md#scheduled-artifact-refresh) for workflow setup.
