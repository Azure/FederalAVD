[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: [Parameters](reference.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md) · [Artifact script](reference-artifact-script.md) · **Artifact downloads** · [Artifact staging](reference-artifact-staging.md)

# Artifact download configuration

Configure the sources and destinations used by the artifact updater.

## Software Download Configuration

Customer-specific download definitions live at `customer/parameters/imageManagement/downloads.json` and are automatically merged on top of the environment-selected base file at runtime.

Each top-level key is a unique entry name. The following fields are shared across all methods:

| Field | Required | Description |
| --- | --- | --- |
| `Description` | No | Human-readable description of what is being downloaded |
| `DestinationFileName` | Usually | File name to save the downloaded file as. Omit for preserve-layout WinGet and multi-asset GitHub entries. |
| `DestinationFolders` | No | Array of artifact folder names to copy the downloaded file into. Defaults to the blob container root when omitted. Use `""` explicitly to place the file in the root alongside zipped packages. |

### Supported Download Methods

#### 1. Direct URL

Downloads a file from a static URL.

```json
"GoogleChromeEnterprise": {
    "Description": "Google Chrome Enterprise Installer",
    "DownloadUrl": "https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi",
    "DestinationFileName": "GoogleChromeEnterprise.msi",
    "DestinationFolders": [ "Google-Chrome-Enterprise" ]
}
```

| Field | Description |
| --- | --- |
| `DownloadUrl` | Direct download URL |

#### 2. Web Scraping

Searches a web page for a download link that matches a string pattern.

```json
"Microsoft365Apps": {
    "Description": "Microsoft 365 Apps Deployment Tool",
    "WebSiteUrl": "https://www.microsoft.com/en-us/download/confirmation.aspx?id=49117",
    "SearchString": "officedeploymenttool_",
    "DestinationFileName": "officedeploymenttool.exe",
    "DestinationFolders": [ "Microsoft365Apps" ]
}
```

| Field | Description |
| --- | --- |
| `WebSiteUrl` | Page URL to scrape for a download link |
| `SearchString` | Substring used to identify the correct link on that page |

#### 3. API

The `APIUrl` field handles Microsoft Edge Updates metadata specifically. Use `JsonApi`
for other JSON endpoints, including APIs that require a POST body.

```json
"MicrosoftEdgeEnterprise": {
    "Description": "Microsoft Edge Enterprise Stable x64 MSI",
    "APIUrl": "https://edgeupdates.microsoft.com/api/products?view=enterprise",
    "APIArtifact": "msi",
    "DestinationFileName": "MicrosoftEdgeEnterpriseX64.msi",
    "DestinationFolders": [ "Microsoft-Edge-Enterprise" ]
}
```

| Field | Description |
| --- | --- |
| `APIUrl` | Edge Updates API endpoint |
| `APIArtifact` | Optional artifact name, such as `msi`; omission selects the policy CAB |

##### General JSON Endpoints

`JsonApi` resolves a download URL from a JSON response, then uses the normal file download,
rename, copy, and packaging flow. It does not evaluate PowerShell expressions from the manifest.
For example, the [Cyber Exchange GPO page](https://www.cyber.mil/stigs/gpo/) loads its download
table dynamically, so HTML scraping cannot see the ZIP link. Its public catalog can be queried
without browser cookies:

```json
"DoDSTIGGPOPackage": {
    "JsonApi": {
        "Uri": "https://www.cyber.mil/webruntime/api/apex/execute?language=en-US&asGuest=true&htmlEncode=false",
        "Method": "POST",
        "Body": {
            "namespace": "",
            "classname": "@udd/01pRw0000002mOj",
            "method": "getCyberDocumentCatalogByDownloadType",
            "isContinuation": false,
            "params": { "downloadType": "Group Policy Objects (GPO)" },
            "cacheable": false
        },
        "ItemsPath": "returnValue",
        "UrlProperty": "DownloadLink",
        "UrlPattern": "https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip/U_STIG_GPO_Package_*.zip",
        "DateProperty": "UploadDate"
    },
    "DestinationFileName": "STIGs.zip",
    "DestinationFolders": [ "DoD-STIGs" ]
}
```

| `JsonApi` field | Required | Behavior |
| --- | --- | --- |
| `Uri` | Yes | Absolute HTTPS catalog endpoint; requests time out after 60 seconds |
| `Method` | No | `GET` (default) or `POST` |
| `Body` | No | Structured JSON value serialized for a POST request; not allowed with GET |
| `ItemsPath` | No | Dot-separated property path to the catalog items; omit for a root object or array. No array indexes, wildcards, or full JSONPath expressions |
| `UrlProperty` | Yes | Property on each item containing its download URL |
| `UrlPattern` | Yes | PowerShell wildcard filter on that URL; include the expected HTTPS host, path, and filename prefix |
| `DateProperty` | No | Publication-date field; selects the newest matching date. Use ISO 8601 dates/timestamps with explicit offsets for times; dates without an offset are interpreted as UTC |

Duplicate URLs are collapsed. Without `DateProperty`, exactly one distinct URL must match.
With it, invalid/missing dates or distinct URLs tied for newest cause an error rather than
arbitrary selection. Zero matches, unexpected response shape, request failures, and non-HTTPS
download links also fail. Spaces in returned URLs are escaped without losing revision suffixes
such as `(2)`. This GPO pattern excludes the separately listed Intune package.

Source precedence is `WingetId`, `JsonApi`, website scraping, direct URL, Edge API, then
GitHub. Configure one method per entry. A failed `JsonApi` request never falls back to
`DownloadUrl`. Cyber Exchange's API and class ID are internal website details, not a documented
stable contract; re-inspect the page's network request if they change. Do not put credentials
or secrets in manifest bodies. These public requests belong on a connected preparation system;
pre-stage approved complete packages for disconnected environments.

#### 4. GitHub Releases

Fetches one or more assets from the latest release of a GitHub repository. If required assets
are absent, warns and selects the most recently published stable, non-draft release containing
all required assets from the 100 most recent releases. PowerShell 7 uses the official x64 ZIP
for machine-wide image/VM Application deployment rather than falling back to an older MSI release.

```json
"PowerShell7": {
    "Description": "PowerShell 7",
    "GitHubRepo": "PowerShell/PowerShell",
    "GitHubFileNamePattern": "PowerShell-7.*-win-x64.zip",
    "DestinationFileName": "PowerShell7.zip",
    "DestinationFolders": [ "Microsoft-PowerShell-7" ]
}
```

| Field | Description |
| --- | --- |
| `GitHubRepo` | `owner/repo` path on GitHub |
| `GitHubFileNamePattern` | Wildcard pattern that must match exactly one release asset |
| `GitHubFileNamePatterns` | Array of wildcard patterns for a grouped download; every pattern must match exactly one asset from the same release |
| `DestinationCleanupPatterns` | Optional wildcard patterns for stale payload files to remove from grouped-download destinations before copying the selected release assets |

Use either `GitHubFileNamePattern` with `DestinationFileName` for one asset, or
`GitHubFileNamePatterns` for a group whose original release filenames must be preserved. A grouped
download writes directly to its first artifact destination and verifies any SHA256 digest published
by GitHub before copying to additional destinations. Single-file downloads use the existing
download, rename, and copy flow without automatic stale-payload cleanup.

The [PowerShell 7 artifact](../../../customer-examples/artifacts/Microsoft-PowerShell-7/README.md)
owns ZIP installation, native MSI/AppX migration, PATH/shortcut registration, and removal.
The uploader only downloads and packages its payload; it does not install PowerShell on the
preparation machine.

Release metadata is cached by repository for the duration of the update. Each pattern must match
exactly one asset in the selected release. Multiple matches stop the download rather than selecting
an arbitrary file; missing assets trigger the stable-release search described above. Grouped assets
are never mixed across releases. If no complete matching release is found within the search limit,
or the GitHub API request fails, the script stops with an error.

#### 5. Winget

Downloads the installer for a Winget package by its package identifier or product code.

```json
"AdobeAcrobatReaderDC": {
    "Description": "Adobe Acrobat Reader DC",
    "WingetId": "Adobe.Acrobat.Reader.64-bit",
    "WingetSource": "winget",
    "DestinationFileName": "AcrobatRdrDCx64.exe",
    "DestinationFolders": [ "Adobe-Acrobat-Reader-DC" ]
}
```

| Field | Description |
| --- | --- |
| `WingetId` | Winget package identifier or Microsoft Store product code |
| `WingetSource` | Optional explicit source: `winget` or `msstore` |

The Adobe example deliberately selects the full installer from the `winget` source rather than
the Store download bootstrapper. Installer variants can require different silent switches;
renaming a downloaded file does not make the variants interchangeable. See the
[Adobe artifact instructions](../../../customer-examples/artifacts/Adobe-Acrobat-Reader-DC/README.md)
before replacing an existing payload.

#### Automatic Store fallback after WinGet failure

Store-packaged apps continue to use the **same product ID in `WingetId`**. No second ID, URL,
or opt-in flag is required. For example, add this entry to your customer-owned downloads file
only if your organization is licensed to deploy this HEVC extension:

```json
"HEVCVideoExtension": {
    "Description": "HEVC Video Extension - deployment requires appropriate licensing",
    "WingetId": "9N4WGH0Z6VHQ",
    "WingetPreserveLayout": true,
    "DestinationFolders": [ "BuiltIn-UWP-Apps\\HEVCVideoExtension" ]
}
```

The sequence is:

1. Try `winget download`.
2. If WinGet fails, is unavailable after App Installer registration, or returns success without a
   main APPX/MSIX file, log the failure and try Microsoft's Store catalog/delivery services.
3. Select the newest x64/neutral main package and the newest dependencies per package family,
   resource ID, and x86/x64/neutral architecture. Preserve x86 dependencies for bundle provisioning.
   An encrypted-only newest version causes an error, not an implicit downgrade.
4. Verify each file's byte count and Microsoft-published SHA256 digest (SHA1 is accepted only for
   HTTPS package URLs when no SHA256 digest is available). Microsoft's metadata is fetched over
   HTTPS, but its CDN sometimes supplies HTTP package URLs. Those URLs are used with an explicit
   warning and **mandatory SHA256 verification**; without SHA256 the download fails. HTTPS
   certificate checks are never disabled, and HTTPS URLs are never downgraded. Name files using
   their package identities and place dependencies under `Dependencies\<architecture>`.
5. Reuse the existing staging, main-variant pruning, shared-dependency deduplication, packaging,
   and optional `-CopyDownloadsToCustomerArtifacts` flow. `uploadedFileVersionInfo.txt` records
   whether WinGet or the direct Store fallback supplied each download.

Fallback eligibility requires all of the following:

- A 12-character Store product ID in `WingetId`.
- `WingetPreserveLayout: true`.
- `WingetSource: "msstore"`, or no source override (preserve-layout entries default to `msstore`).
- `Architecture: "x64"` (the default) or `"neutral"`; neutral still targets x64 AVD host staging.
- A public/connected downloads manifest, including local `-PackageOnly` staging.

Community-source entries (`WingetSource: "winget"`), dotted package IDs, single-file downloads,
other architecture overrides, and Secret/Top Secret manifests never invoke this fallback.
If both methods fail, the update stops instead of
packaging a partial fallback download.

The fallback uses an **undocumented, experimental Microsoft interface** and cannot obtain licenses,
decrypt packages, or grant access to restricted Store content. Metadata selection is not a Windows
applicability/installation test: validate the selected version and dependencies on the target image
before production deployment. No offline license file is generated. Continue to use
`-SkipDownloadingNewSources` with approved, pre-staged files inside air-gapped environments.

#### Integrated Microsoft Store resolver

The `Get-MicrosoftStorePackageUrl` helper function is included directly in
[`Update-ImageArtifacts.ps1`](../../../deployments/Update-ImageArtifacts.ps1). The fallback calls it
automatically; no separate resolver script, relative tools-folder dependency, third-party
library, rg-adguard service, or account token is required.

Continue to supply the product ID through `WingetId` in your downloads manifest. The internal
resolver returns package identities, main-package classification, sizes, digests, encryption
indicators, and temporary Microsoft-hosted URLs for the staging helper to select and verify.

This is an **experimental, undocumented interface**, not a supported Microsoft download API or a
separate manifest download method. `Update-ImageArtifacts.ps1` uses it only as the WinGet fallback
described above. It enumerates package metadata using a synthetic
Windows 11 desktop profile, not the local machine's applicability rules. Results can include older
versions and dependencies; do not install every result or interpret an architecture filter as
proof that a neutral bundle supports that architecture. Microsoft controls flight availability.
Products without a delivery category, entitlement-restricted packages, and non-packaged desktop
installers may not be resolvable. Service errors stop the script rather than silently omitting files.

Links expire and must not be treated as permanent `DownloadUrl` manifest entries. Download selected
unencrypted packages promptly on a connected staging machine, verify their digests and signatures,
and retain all required dependencies. `IsEncrypted: True` denotes encrypted package files; this tool
does not decrypt them or obtain offline licenses. A download URL does not grant installation or
redistribution rights. Prefer the existing WinGet workflow for supported package downloads.

For air-gapped builds, transfer approved, verified files through the authorized process and place
them in the appropriate `customer/artifacts/` package before packaging with
`-SkipDownloadingNewSources`. Do not run this public Store lookup inside the enclave. See the
[Air-Gapped Cloud Guide](../../plan/air-gapped-clouds.md).

Protocol reference: [StoreLib's public interface description](https://github.com/StoreDev/StoreLib).
For the supported download command, see [Microsoft's WinGet documentation](https://learn.microsoft.com/en-us/windows/package-manager/winget/download).

#### Finding a WingetId

Two ID formats are used depending on the software source:

**Standard package IDs** — dotted `Publisher.Package` format for most packages. Find them with:

```powershell
winget search "<name>"
```

Example output:

```text
PS> winget search "git for windows"
Name  Id       Version  Source
-------------------------------
Git   Git.Git  2.47.1   winget
```

Use the value in the `Id` column as `WingetId`.

**Microsoft Store product codes** — alphanumeric codes (e.g., `XPDP273C0XHQH2`) for Store-sourced apps. Find them with:

```powershell
winget search "<name>" --source msstore
```

Use `winget show <id>` to confirm the package details before adding to your config.

> **Air-gapped environments:** `WingetId` entries require outbound internet access to winget's CDN or the Microsoft Store. They are not usable in air-gapped clouds. See [Air-Gapped Cloud Guide](../../plan/air-gapped-clouds.md) for alternatives.

#### 6. Winget - Preserve Layout (UWP / MSIX packages)

Use `WingetPreserveLayout: true` when downloading Store-distributed MSIX or MSIXBUNDLE packages
that must keep their original filenames and folder structure. This mode is used for built-in UWP
apps (Calculator, Paint, Snipping Tool, etc.) and codec extensions.

```json
"WindowsCalculator": {
    "Description": "Windows Calculator - built-in UWP app provisioned for all users",
    "WingetId": "9WZDNCRFHVN5",
    "WingetPreserveLayout": true,
    "DestinationFolders": [ "BuiltIn-UWP-Apps\\Calculator" ]
},
"MicrosoftClipchamp": {
    "Description": "Clipchamp - built-in UWP video editor provisioned for all users",
    "WingetId": "9P1J8S7CCWWT",
    "WingetPreserveLayout": true,
    "Architecture": "neutral",
    "DestinationFolders": [ "BuiltIn-UWP-Apps\\Clipchamp" ]
}
```

| Field | Description |
| --- | --- |
| `WingetId` | Microsoft Store product code (alphanumeric) |
| `WingetPreserveLayout` | `true` -- preserves the `winget download` folder layout; no `DestinationFileName` used |
| `WingetSource` | Optional source override: `msstore` or `winget`. Preserve-layout entries default to `msstore`. |
| `Architecture` | Optional. Omit for most apps (`x64` is the default). Set to `"neutral"` for multi-arch bundles that do not publish a separate x64 installer (e.g., Clipchamp). |
| `DestinationFolders` | Single entry naming the app subfolder inside the parent artifact folder (e.g., `BuiltIn-UWP-Apps\\Calculator`) |

**How it works:**

1. `winget download --id <WingetId> --download-directory <temp>` is called (with `--architecture x64` unless `Architecture` is `"neutral"`).
2. The destination folder is cleaned before copying to prevent stale package accumulation.
3. Dependency zip archives from community winget manifests are expanded before package processing.
4. Only `x64` and `neutral` architecture files are copied from any `Dependencies\` subfolder; other arch variants are pruned.
5. After all preserve-layout downloads complete, shared framework packages (VCLibs, WinAppSDK, UI.Xaml, etc.) are deduplicated across all app subfolders into a single `SharedDependencies\` folder at the parent artifact root, reducing the zip size.

> **Note:** `WingetPreserveLayout` entries do not use `DestinationFileName`. The original filenames produced by `winget download` are kept so that `Add-AppxProvisionedPackage` can read the package metadata correctly.

See [BuiltIn-UWP-Apps](../../../customer-examples/artifacts/BuiltIn-UWP-Apps/README.md) for the
full list of supported apps and setup instructions.

### Placing a File Into Multiple Artifact Folders

Set `DestinationFolders` to an array with multiple names to copy the same downloaded file into several artifact folders. For example, customer-owned application packages can share a prerequisite installer:

```json
"SharedPrerequisite": {
    "Description": "Shared prerequisite for customer application packages",
    "DownloadUrl": "https://packages.contoso.com/SharedPrerequisite.msi",
    "DestinationFileName": "SharedPrerequisite.msi",
    "DestinationFolders": [
        "CompanyAppA",
        "CompanyAppB"
    ]
}
```

Use `""` (empty string) as one of the folder names to also place the file directly in the blob container root alongside the zipped packages.

LGPO is needed only by the DoD-STIGs artifact among these examples. Keep its
download entry targeted to `DoD-STIGs`; that artifact installs the tool itself.
The policy artifacts write Registry.pol directly and do not require a separate
LGPO installation artifact. For disconnected builds, pre-stage `lgpo.zip` in
the complete DoD-STIGs package before transfer.

**Next:** [Artifact staging](reference-artifact-staging.md).
