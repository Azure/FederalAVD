# Configure-ChromePolicy.ps1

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
- Optionally enforce address-bar search availability and a single default search provider

## Where to get the Chrome Administrative Templates

This example includes ready-to-copy ADMX and matching English ADML in [AdminTemplates](AdminTemplates/),
including the required `chrome.admx` and parent `google.admx` dependency. Copy this complete folder, including
[ChromePolicyTemplates.NOTICE.txt](ChromePolicyTemplates.NOTICE.txt), into
`customer/artifacts/Configure-ChromePolicy/` before customization; no template download is
required for this snapshot.

The [package inventory](../policy-packages.json) records the source ZIP version, length and hash,
plus a hash and length for every retained file.
Use the [Chrome package refresh workflow](../../../docs/artifacts-guide.md#refresh-chrome-policy-templates)
to prepare updates for review. It checks every Monday at 06:23 UTC using the recorded approval,
also supports manual runs, preserves upstream notices, and opens a draft PR after tests pass.
It never auto-merges. After merging an update, replace the customer artifact's `AdminTemplates`
folder and notice before packaging/uploading it. Do not stage the source ZIP on the image VM.

Google publishes ADMX/ADML templates as a single ZIP (not a CAB like Edge):

- Download page: [Set Chrome browser policies on managed PCs](https://support.google.com/chrome/a/answer/187202)
- Direct download: `https://dl.google.com/dl/edgedl/chrome/policy/policy_templates.zip`
- Full policy reference: [Chrome Enterprise policy list](https://chromeenterprise.google/policies/)

Maintainers can generate a reviewed folder from the repository root on a connected system:

```powershell
& ./tools/New-ChromePolicyPackage.ps1 `
  -OutputPath ./customer/artifacts/Configure-ChromePolicy/AdminTemplates
```

The tool downloads Google's ZIP into temporary storage, validates template XML and dependencies,
and retains only Windows ADMX, matching English ADML, and supplied vendor notices within 25 MiB.
`VERSION` is recorded in provenance rather than deployed as an artifact file. Other languages,
platforms, browser binaries, and general documentation are omitted. Publisher terms apply;
maintainers must establish redistribution/repackaging rights before publication.

The artifact script only copies `AdminTemplates/*.admx` and `AdminTemplates/en-us/*.adml` into
`PolicyDefinitions` and its `en-us` subdirectory. Missing required templates or English resources
fail the artifact; there is no download, ZIP extraction, or missing-package fallback.

For all clouds, transfer the complete artifact into `customer/artifacts/Configure-ChromePolicy/`
and run `Update-ImageArtifacts.ps1 -SkipDownloadingNewSources`. Remove old ZIPs and
`ChromeEnterpriseAdministrativeTemplates` entries from customer manifests. The separate Chrome
browser installer remains available. See the [Air-Gapped Cloud Guide](../../../docs/air-gapped-clouds.md).

## Parameters

### `AllowDeveloperTools`

- **Type:** Bool
- **Default:** `$true`
- **Description:** Enables or disables the Developer Tools (F12) in Chrome
- **Policy Reference:** [DeveloperToolsAvailability](https://chromeenterprise.google/policies/?policy=DeveloperToolsAvailability)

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

## Usage Examples

### Basic Usage (Default Settings)

```powershell
.\Configure-ChromePolicy.ps1
```

### Disable Developer Tools

```powershell
.\Configure-ChromePolicy.ps1 -AllowDeveloperTools $false
```

### Custom Safe Browsing Allowlist

```powershell
.\Configure-ChromePolicy.ps1 -SafeBrowsingAllowlistDomains @('portal.azure.com', 'portal.azure.us', 'contoso.com')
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
See [Where to get the Chrome Administrative Templates](#where-to-get-the-chrome-administrative-templates).
