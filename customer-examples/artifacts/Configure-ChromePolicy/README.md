# Configure-ChromePolicy.ps1

## Policy Reference and Operational Limits

Evidence: bundled `AdminTemplates/chrome.admx`, `google.admx` and matching English ADML,
corroborated by [Chrome Enterprise policy documentation](https://chromeenterprise.google/policies/).
The wrapper chooses mandatory Computer policy at `HKLM\Software\Policies\Google\Chrome`,
not Recommended policy, although ADMX supports both scopes. Scalars use the root;
list policies use same-named subkeys with numbered strings. `DownloadRestrictions=4`
is staged by default: block malicious downloads, not all downloads.

Empty arrays and empty search strings preserve earlier values; use `ResetPolicy` to remove
them explicitly. Eligibility can depend on enterprise
management/join status. Historical policy minima do not establish current OS/browser support.

Requires elevation/SYSTEM, supported Windows/Chrome and complete bundled templates.
Missing templates fail; no runtime template downloads or `gpupdate` are performed.
After Computer policy refresh/startup, inspect `chrome://policy` and test a new browser session.
Dynamic policy refresh does not guarantee ongoing tasks immediately change behavior.
Domain/MDM policy can override local settings. `WhatIf` is not a complete no-write boundary
for direct file writes. Offline checks do not establish effective policy or browser behavior.

## Overview

This PowerShell script configures Google Chrome browser policies for Azure Virtual Desktop
(AVD) environments using a built-in Registry.pol (PReg format) direct writer - no LGPO.exe
required. It mirrors the pattern used by `Configure-EdgePolicy.ps1` in this repo, adapted for
Chrome's registry root and policy names.

## Purpose

- Configure Google Chrome policies via Local Group Policy
- Enable or disable Developer Tools (F12) for authorized users
- Configure a Safe Browsing allowlist for trusted domains
- Allow popups for specific trusted URLs
- Optionally select client certificates for specified sites
- Optionally limit certificate-warning click-through to approved HTTPS origins
- Optionally enforce address-bar search availability and a single default search provider

## Parameters

### `DeveloperTools`

- **Type:** String: `Allowed`, `Blocked`, `Unchanged`, `NotConfigured`
- **Default:** `Allowed`
- **Mapping:** DWORD 1 allows tools, 2 blocks tools; Unchanged preserves policy and
  NotConfigured removes it. Removal does not mean blocked. The ADMX value 0
  (restrict enterprise-extension inspection) is not exposed here.
- **Policy Reference:** [DeveloperToolsAvailability](https://chromeenterprise.google/policies/?policy=DeveloperToolsAvailability)

### `ResetPolicy`

Array of owned policy names: `SafeBrowsingAllowlistDomains`, `PopupsAllowedForUrls`,
`SearchProvider`, `DownloadRestrictions`, `ExtensionSettings`, `MultimediaRedirection`,
`SSLErrorOverrides`, `AutoSelectCertificateForUrls`. Default: empty. Removes selected local policy
after applying other image defaults. `SearchProvider` removes the five managed provider
values. Explicit data and a reset for the same setting cannot be combined. Unrelated,
domain and MDM policies are not removed. Empty arrays preserve existing managed lists.

### `SafeBrowsingAllowlistDomains`

- **Type:** String array
- **Default:** `@('portal.azure.com','core.windows.net','portal.azure.us','usgovcloudapi.net')`
- **Description:** Domains exempted from Google Safe Browsing warnings. This is Chrome's
  equivalent to Edge's `SmartScreenAllowListDomains` - Chrome has no SmartScreen integration.
- **Policy Reference:** [SafeBrowsingAllowlistDomains](https://chromeenterprise.google/policies/?policy=SafeBrowsingAllowlistDomains)

### `PopupsAllowedForUrls`

- **Type:** String array
- **Default:** `@('[*.]mil','[*.]gov','[*.]portal.azure.us','[*.]usgovcloudapi.net','[*.]azure.com','[*.]azure.net')`
- **Description:** URL patterns allowed to display popup windows
- **Policy Reference:** [PopupsAllowedForUrls](https://chromeenterprise.google/policies/?policy=PopupsAllowedForUrls)

### `AutoSelectCertificateForUrls`

One rule per URL pattern. Each rule has a `pattern` string and a `filter` object, supplied as
a hashtable (or a JSON string); for example:

```powershell
$rules = @(
    @{ pattern = 'https://app.example.gov'; filter = @{ ISSUER = @{ CN = 'Example Issuing CA' } } }
    @{ pattern = 'https://portal.example.gov'; filter = @{ SUBJECT = @{ O = 'Example Organization' } } }
)
.\Configure-ChromePolicy.ps1 -AutoSelectCertificateForUrls $rules
```

Nonempty input replaces the local list; omission, `$null`, or `@()` preserves it.
`-ResetPolicy AutoSelectCertificateForUrls` removes it; do not combine reset and input.
The script checks for a nonempty `pattern` and an object-valued `filter`; it does not
validate browser URL-pattern syntax or the filter schema. Use the vendor format and inspect
`chrome://policy`. An empty filter (`@{}`) imposes no extra restriction beyond the server's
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
    "name": "Configure-ChromePolicy",
    "blobNameOrUri": "Configure-ChromePolicy.zip",
    "arguments": "-AutoSelectCertificateForUrls @{ pattern = 'https://app.example.gov'; filter = @{ ISSUER = @{ CN = 'Example Issuing CA' } } }, @{ pattern = 'https://portal.example.gov'; filter = @{} }"
  }]
}
```

The empty filter in the second example is intentionally broad and should be replaced with a
suitable filter for production.

The bundled `chrome.admx`/English ADML defines this policy for Computer and User under
Content settings; this artifact writes mandatory Computer policy as numbered `REG_SZ`
values under `Software\Policies\Google\Chrome\AutoSelectCertificateForUrls`. Use a currently
supported browser and Windows build. Verify the effective policy and certificate selection
in a new browser session; domain/MDM policy can override local settings. Unconfigured policy
does not automatically select a certificate. See the
[Chrome Enterprise policy reference](https://chromeenterprise.google/policies/?policy=AutoSelectCertificateForUrls).

### `SSLErrorOverrideAllowed`, `SSLErrorOverrideAllowedForOrigins`

- **Type:** `SSLErrorOverrideAllowed` is `Allowed`, `Blocked`, `Unchanged` or `NotConfigured`;
  `SSLErrorOverrideAllowedForOrigins` is a string array.
- **Default:** `Unchanged` and an empty list, so existing SSL-warning policy is preserved.
- **Mapping:** `Blocked` writes `SSLErrorOverrideAllowed=0`; `Allowed` writes `1`;
  `NotConfigured` removes the global value. Origin patterns are numbered `REG_SZ` values under
  `SSLErrorOverrideAllowedForOrigins`.
- **Required pairing:** A nonempty origin list is rejected unless the global policy is explicitly
  `Blocked`. In that state, users can click through SSL warnings only for listed origins. If the
  global policy is Allowed or unconfigured, the origin list has no effect.
- **Pattern semantics:** Use an origin such as `https://management.example.gov` or
  `[*.]internal.example.gov`. A plain `*` is not accepted. Matching is origin-based, so paths and
  queries are ignored.
- **Security limit:** This permits manual warning click-through. It does not trust an invalid or
  incomplete certificate and does not repair a missing CA chain. For internal PKI, install the
  issuing CA and intermediates first. A narrowly scoped exception can be operationally necessary in
  an air-gapped environment, but it must be reviewed as a security exception. Use
  `-ResetPolicy SSLErrorOverrides` to remove both values.
- **Policy Reference:** [SSLErrorOverrideAllowed](https://chromeenterprise.google/policies/?policy=SSLErrorOverrideAllowed),
  [SSLErrorOverrideAllowedForOrigins](https://chromeenterprise.google/policies/?policy=SSLErrorOverrideAllowedForOrigins)

### `DefaultSearchProviderEnabled`

- **Type:** Nullable bool
- **Default:** `$null` (policy left unconfigured - not written to the registry at all)
- **Description:** Explicitly enables or disables address-bar search. Pass `$true` to force it on (locking out any future override) or `$false` to disable address-bar search entirely. Leave unset to skip this policy - Chrome's normal unmanaged behavior already allows address-bar search.
- **Policy Reference:** [DefaultSearchProviderEnabled](https://chromeenterprise.google/policies/?policy=DefaultSearchProviderEnabled)

### `DefaultSearchProviderName`, `DefaultSearchProviderKeyword`, `DefaultSearchProviderSearchURL`, `DefaultSearchProviderSuggestURL`

- **Type:** String, optional
- **Default:** `''` (not applied)
- **Description:** Enforces a single default search provider. Chrome has no multi-engine
  equivalent to Edge's `ManagedSearchEngines` - only one enforced provider is supported.
  These are only written when `DefaultSearchProviderSearchURL` is non-empty.
- **Policy Reference:** [DefaultSearchProviderSearchURL](https://chromeenterprise.google/policies/?policy=DefaultSearchProviderSearchURL)

### `ExtensionSettings`

Complete Chrome extension-management policy, as a hashtable keyed by extension ID (or a JSON
object string). Empty preserves policy; a nonempty value replaces
the complete value and is not merged with other browser-management sources. Include all required
extensions. Reset it with `-ResetPolicy ExtensionSettings`.

For AVD multimedia redirection, Chrome's extension ID is
`lfmemoeeciijgkjkgbgikoonlkabmlno`. Configure `installation_mode: force_installed` and the
Chrome update URL. MMR is unsupported in Azure Government, so use this only for supported
commercial-cloud deployments and clients.

### `MultimediaRedirectionAllowedVideoSites`, `MultimediaRedirectionAllowedCallSites`, `MultimediaRedirectionHideAdvancedSettings`

These optional values are written under the MMR extension's `3rdparty\extensions` policy key.
Site lists are string arrays of FQDNs; the script stores them semicolon-delimited. `HideAdvancedSettings` accepts a nullable Boolean.
Omitted/empty values preserve existing policy. `-ResetPolicy MultimediaRedirection` removes the
three extension-specific values while leaving `ExtensionSettings` intact.

## Usage Examples

### Install MMR Extension for an Azure Commercial Image

Run on the target VM from the artifact folder; image builds and session-host customizations run it automatically.

```powershell
$extensionSettings = @{
    lfmemoeeciijgkjkgbgikoonlkabmlno = @{
        installation_mode = 'force_installed'
        update_url        = 'https://clients2.google.com/service/update2/crx'
    }
}
.\Configure-ChromePolicy.ps1 `
    -ExtensionSettings $extensionSettings `
    -MultimediaRedirectionAllowedCallSites 'calls.example.com' `
    -MultimediaRedirectionHideAdvancedSettings $true
```

The same settings in the **Arguments** field or a parameter file `arguments` value:

```text
-ExtensionSettings @{ lfmemoeeciijgkjkgbgikoonlkabmlno = @{ installation_mode = 'force_installed'; update_url = 'https://clients2.google.com/service/update2/crx' } } -MultimediaRedirectionAllowedCallSites 'calls.example.com' -MultimediaRedirectionHideAdvancedSettings $true
```

### Basic Usage (Default Settings)

```powershell
.\Configure-ChromePolicy.ps1
```

### Disable Developer Tools

```powershell
.\Configure-ChromePolicy.ps1 -DeveloperTools Blocked
```

### Custom Safe Browsing Allowlist

```powershell
.\Configure-ChromePolicy.ps1 -SafeBrowsingAllowlistDomains @('portal.azure.com', 'portal.azure.us', 'contoso.com')
```

### Limit SSL-Warning Click-Through to Approved Origins

```powershell
.\Configure-ChromePolicy.ps1 `
    -SSLErrorOverrideAllowed Blocked `
    -SSLErrorOverrideAllowedForOrigins @(
        'https://management.example.gov',
        '[*.]legacy.internal.example.gov'
    )
```

### Enforce a Single Default Search Provider

```powershell
.\Configure-ChromePolicy.ps1 `
    -DefaultSearchProviderName 'Bing' `
    -DefaultSearchProviderKeyword 'bing.com' `
    -DefaultSearchProviderSearchURL 'https://www.bing.com/search?q={searchTerms}' `
    -DefaultSearchProviderSuggestURL 'https://www.bing.com/osjson.aspx?query={searchTerms}'
```

### Disable Address Bar Search

```powershell
.\Configure-ChromePolicy.ps1 -DefaultSearchProviderEnabled $false
```

## What the Script Does

### 1. Copies Staged Chrome ADMX/ADML Templates

Copies the local `AdminTemplates` ADMX files and matching English ADML files into
`PolicyDefinitions` and its `en-us` subdirectory, including the `google.admx` dependency.

### 2. Applies Policy Settings

Writes settings directly to `Registry.pol` in MS-GPREG (PReg) binary format - no LGPO.exe or
internet access required at apply time if templates are already present.

### 3. Updates gpt.ini

Updates `gpt.ini` so the Group Policy client on deployed session hosts knows to process the
Registry CSE. `gpupdate` is intentionally not called during image build; the GP client
processes `Registry.pol` automatically at startup/logon on deployed machines.

### 4. Rejects Incomplete Template Packages

Missing required templates or English resources fail the artifact before policy configuration.
An incomplete package never silently switches to direct registry writes.

## Registry Locations

All Chrome policies live under:

```text
HKLM:\SOFTWARE\Policies\Google\Chrome
```

### Developer Tools

```text
HKLM:\SOFTWARE\Policies\Google\Chrome
  DeveloperToolsAvailability: 1 (Allowed)
```

### Safe Browsing Allowlist

```text
HKLM:\SOFTWARE\Policies\Google\Chrome\SafeBrowsingAllowlistDomains
  1: portal.azure.com
  2: core.windows.net
  ...
```

### Popup Allowlist

```text
HKLM:\SOFTWARE\Policies\Google\Chrome\PopupsAllowedForUrls
  1: [*.]mil
  2: [*.]gov
  ...
```

### Search Provider

```text
HKLM:\SOFTWARE\Policies\Google\Chrome
  DefaultSearchProviderEnabled: only written when the parameter is explicitly set to $true or $false; 1 (Enabled) or 0 (Disabled)
  DefaultSearchProviderSearchURL, DefaultSearchProviderName, DefaultSearchProviderKeyword,
  DefaultSearchProviderSuggestURL: only written when DefaultSearchProviderSearchURL is set
```

## Chrome vs. Edge Policy Differences

Chrome and Edge are both Chromium-based, but they diverge in a few relevant places:

| Concept | Edge | Chrome |
| --- | --- | --- |
| Managed search engine list | `ManagedSearchEngines` (up to 100 engines) | Not available - only a single `DefaultSearchProvider*` provider |
| Trusted-domain warning bypass | `SmartScreenAllowListDomains` | `SafeBrowsingAllowlistDomains` |
| Staged templates | Local `AdminTemplates` ADMX and English ADML | Local `AdminTemplates` ADMX and English ADML, including `google.admx` |
| Registry root | `HKLM:\SOFTWARE\Policies\Microsoft\Edge` | `HKLM:\SOFTWARE\Policies\Google\Chrome` |

## Requirements

- **OS:** Windows 10 or Windows 11
- **Permissions:** Administrator / SYSTEM
- **PowerShell:** 5.1 or higher
- **Google Chrome:** Must be installed for policies to take effect (see the
  `Google-Chrome-Enterprise` example artifact for an install script)
- **Network Access:** Not required; the complete staged artifact is required

## Offline Usage

Transfer the complete artifact folder, including `AdminTemplates` and its provenance notice.
The script copies local templates and makes no network requests. Missing files fail clearly.
See [Updating Administrative Templates](#updating-administrative-templates).

## Updating Administrative Templates

The ADMX and English ADML files are already included in [AdminTemplates](AdminTemplates/).
To refresh them, run the [Prepare bundled artifact refresh PR workflow](../../../.github/workflows/refresh-bundled-artifacts.yml),
or run this command from the repository root on a connected Windows system after establishing
redistribution/repackaging rights:

```powershell
& ./tools/Update-RepositoryArtifactSnapshots.ps1 -PackageNames Chrome `
  -ApprovalReference 'Your actual redistribution/repackaging approval record'
```

Review the changes, then copy the updated `AdminTemplates` folder and
[ChromePolicyTemplates.NOTICE.txt](ChromePolicyTemplates.NOTICE.txt) into
`customer/artifacts/Configure-ChromePolicy/` and rerun `Update-ImageArtifacts.ps1`.
For disconnected environments, transfer the complete updated artifact through the approved process.
See [scheduled artifact refresh](../../../docs/solutions/image-management/reference-artifact-authoring.md#scheduled-artifact-refresh) for workflow setup.
