[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](image-build.md) | [**Artifacts**](solutions/image-management/artifacts.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

> **📚 Conceptual Guide:** For how the artifact system works, how artifacts are executed during image builds and session host deployments, and how to create custom artifact packages, see the [Artifacts and Image Management Guide](solutions/image-management/artifacts.md).

# Update-ImageArtifacts.ps1 Script Guide

## Overview

`Update-ImageArtifacts.ps1` stages repository artifacts and customer artifacts, processes the selected download sources, packages folders as ZIP files, and uploads or writes the results locally. Some sources resolve current versions; pinned URLs retain their specified versions until updated. Run the script when changing the artifacts available to image builds or session hosts.

> **Infrastructure vs. Artifacts:** This script does **not** deploy any Azure resources. To upload artifacts, deploy the imageManagement template first (see [Image Management deployment](solutions/image-management/deploy.md) or [Quick Start — Build and customize](get-started/README.md#path-c--build-and-customize)), then run this script to populate the storage account. Use `-SkipDownloadingNewSources`, `-DeleteExistingBlobs`, `-CustomerArtifactsMode`, `-CustomerDownloadsMode`, `-CopyDownloadsToCustomerArtifacts`, or `-TempDir` as needed. To create packages locally without an Azure subscription or storage account, use `-PackageOnly -OutputPath <folder>`.

To publish selected uploaded ZIP files as Azure Compute Gallery VM Applications, continue with the
[VM Application publishing guide](vm-applications.md). Uploading artifacts alone does not publish
applications.

## Notes

- For recurring operation, see [scheduled artifact refresh](solutions/image-management/reference-artifact-authoring.md#scheduled-artifact-refresh).
    Repository snapshot PRs and offline releases have schedules; customer application staging runs in
    customer-controlled private scheduling and does not become automatic merely by merging workflows.

- A code-only GitLab mirror carries committed files, not GitHub release assets. The
    [bundled VC++ and WebRTC snapshots](solutions/image-management/reference-artifact-authoring.md#bundled-teams-prerequisites) are staged
    automatically from repository artifacts. The native Edge CAB and Office EXE used by full
    optimization profiles are also staged from repository artifacts.
    The optional [prerequisite release publisher](reference/air-gapped-release.md#air-gapped-prerequisite-release-publisher)
    supplies complete offline WebView2, VC++, WebRTC, and WinGet packages for a separate approved
    low-to-high transfer. Extract its outer ZIP before staging; this uploader does not unpack it.
    See [Release Mirror Staging](plan/air-gapped-clouds.md#release-mirror-staging).

- In air-gapped clouds (Secret/Top Secret), the script selects the target-cloud base manifest and downloads from its endpoints when reachable. The standard high-side workflow needs **no customer `downloads.json`**; use `-CustomerDownloadsMode None` to ignore customer download overlays without disabling base downloads or customer artifacts. Pre-stage manual prerequisites and complete selected customer packages under `customer/artifacts/` (or `<CustomerRootPath>\artifacts\`). See [Prepare the Low-to-High Transfer Bundle](plan/air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle).
- `-PackageOnly` output is a **low-side working directory**, not a transfer bundle. Add `-AirGapped` to skip base downloads available in both target clouds. Customer content is unchanged: inspect customer ZIPs for public installers. Do not transfer the entire directory or use `*.zip`; explicitly select approved packages and prerequisites.
- Use `-DeleteExistingBlobs` for a clean upload when removing old packages.
- Use `-CustomerRootPath <path>` to point to a folder outside the repo zip (e.g., a persistent share or pipeline workspace). Pre-staged artifact files go in `<CustomerRootPath>\artifacts\`; the downloads parameter file goes in `<CustomerRootPath>\parameters\imageManagement\`.
- Use `-CustomerArtifactsMode None` to exclude customer artifacts, or `-CustomerDownloadsMode None` to ignore only customer download entries. The latter still packages customer artifacts and processes the cloud-selected base downloads.
- To merge customer-owned optional downloads, place `downloads.json` in `<CustomerRootPath>\parameters\imageManagement\`; the script discovers it automatically.

## What This Script Does

Three sequential phases:

1. **Stage** — Copies repository artifacts, then overlays customer files with matching paths.
2. **Download** — Processes configured sources, which can overwrite staged files (skipped with `-SkipDownloadingNewSources`).
3. **Package and upload** — Compresses staged subdirectories and uploads or writes the resulting files locally.

## Prerequisites

### Required Permissions

- **Storage Blob Data Contributor** on the image management artifacts storage account — required because the storage account disables shared key access (Zero Trust). `Contributor` or `Owner` on the subscription or resource group does **not** grant blob data access. See [full explanation](solutions/host-pools/reference.md#data-plane-roles-and-cmk).

### Required Tools

- PowerShell 5.1 or PowerShell 7+
- Azure PowerShell Az module for upload modes
- Active Azure login (`Connect-AzAccount`) for upload modes; not required for `-PackageOnly`

### Required Files

Base downloads parameter files are in `deployments/shared/data/` and are selected automatically based on the connected Azure environment — no action needed:

- `deployments/shared/data/public.downloads.parameters.json` (commercial / government)
- `deployments/shared/data/secret.downloads.parameters.json` (Azure Secret)
- `deployments/shared/data/topsecret.downloads.parameters.json` (Azure Top Secret)

On a **connected preparation system**, to download optional software (e.g., PowerShell 7, VS Code,
LGPO, Git), place a customer-owned downloads file at
`customer/parameters/imageManagement/downloads.json`. A ready-to-use example that covers a broad
set of common packages is provided at:

- `customer-examples/parameters/imageManagement/downloads.json`

Copy it to the auto-discovered location:

```powershell
Copy-Item -Path "customer-examples\parameters\imageManagement\downloads.json" `
          -Destination "customer\parameters\imageManagement\" -Force
```

Select only the entries needed for your workload. For low-to-high handoff, this customer manifest
stays on low; transfer only selected approved complete packages, not this file or the whole
low-side customer directory. The repository's base manifests stay in the repository on high.
A separately maintained high-side overlay is optional only for deliberate approved internal source
overrides; it is not required for pre-staged customer packages.

A minimal reference file with only the repo-required entries is also available at:

- `deployments/imageManagement/parameters/sample-optional.downloads.parameters.json`

## Parameters

Choose one of three parameter sets. The two upload modes identify a storage account by either its full resource ID or its name and resource group. The local package mode requires no Azure resources or login.

### Parameter Set 1: By Resource ID (default)

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| **StorageAccountResourceId** | String | **Yes** | Full resource ID of the artifacts storage account. Obtain from the `artifactsStorageAccountResourceId` imageManagement deployment output. |

### Parameter Set 2: By Name

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| **StorageAccountName** | String | **Yes** | Name of the artifacts storage account. |
| **ResourceGroupName** | String | **Yes** | Resource group containing the storage account. |

### Parameter Set 3: Local Package

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| **PackageOnly** | Switch | **Yes** | Package artifacts locally and skip all Azure context, storage account, and upload operations. |
| **AirGapped** | Switch | No | With `PackageOnly` only, skip base entries with download URLs in both Secret and Top Secret manifests. Customer downloads and artifacts are unchanged. |
| **OutputPath** | String | **Yes** | Folder that receives the generated artifact files. Existing files with the same names are overwritten. |

Local package mode uses the public downloads manifest because it runs on an internet-connected
system without an Azure cloud context. The download, preserve-layout, dependency deduplication,
and compression behavior is otherwise identical to the upload modes.
With `-AirGapped`, entries available from both target-cloud manifests are skipped before customer
downloads are merged. Other base entries still use public sources. Use a fresh output directory;
existing files are not removed. Obtain target-cloud versions within high instead.

### Common Parameters (all sets)

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| **DeleteExistingBlobs** | Switch | `$false` | Delete all existing blobs in the container before uploading. Use for a clean refresh rather than incremental update. |
| **SkipDownloadingNewSources** | Switch | `$false` | Skip all source downloads. On high, use only after every required target-cloud file is staged through approved internal sources. |
| **CustomerDownloadsMode** | String | `Merge` | `None` ignores the customer download overlay but retains base downloads and customer artifacts. Recommended on high. |
| **TempDir** | String | `[System.IO.Path]::GetTempPath()` | Platform temporary directory for packaging; does not require `$Env:TEMP`. Use a path on a high-performance drive for large artifact sets. |

### Azure Cloud Shell / Linux

Run the saved script from a complete repository checkout in **PowerShell** Cloud Shell.
PowerShell sets `$PSScriptRoot` to the script's directory when invoking the file; Cloud Shell
does not inherently remove it. Do not paste the script body or execute downloaded text with
`Invoke-Expression`, because the repository-relative paths require the saved script location.

The script uses .NET's platform temporary directory by default, so an unset `$Env:TEMP` is
supported. `-TempDir` overrides artifact staging; Windows-only WinGet cache maintenance uses
Windows `TEMP` separately, falling back to the platform temporary directory if unset.
Empty temporary paths are rejected explicitly.
Earlier versions also read `$Env:TEMP` again during download initialization, so supplying
`-TempDir` alone did not prevent that second null-path failure.

WinGet registration, Windows PATH refresh, and WinGet cache cleanup run only on Windows.
Entries that require an unavailable WinGet executable are skipped with a warning unless they
qualify for the existing Store fallback. MSI metadata extraction is also Windows-only.
For packages requiring Windows tooling, prepare them on Windows, stage the completed packages,
then use `-SkipDownloadingNewSources` in Cloud Shell to package and upload them. Cloud Shell
does not execute the artifact installers; those run later on Windows image or session-host VMs.

## Usage Examples

### Create Packages Locally Without Azure

Download configured sources and write generated artifact files to a low-side working folder.
No Azure PowerShell login, subscription, or storage account is required:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -PackageOnly `
    -OutputPath "C:\FederalAVD-PackageOutput"
```

For preserve-layout UWP/MSIX entries, this runs the same package selection, architecture pruning,
and shared dependency deduplication used by storage upload mode. For example, the
`BuiltIn-UWP-Apps` artifact is written as `C:\FederalAVD-PackageOutput\BuiltIn-UWP-Apps.zip`.

For air-gapped use, add `-AirGapped` and copy only the explicit approved file allowlist into a
separate transfer bundle. Do not copy the whole output or select every ZIP. Inspect customer
packages and leave public OneDrive, Teams, and ODT payloads on low. Follow
[Prepare the Low-to-High Transfer Bundle](plan/air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle).

### High-Side Upload Without a Customer Download Manifest

On high, place selected complete artifact ZIPs and manual built-in prerequisites at the
`customer/artifacts/` root. A complete unpackaged artifact goes under
`customer/artifacts/<ArtifactName>/` instead. Do not stage both forms of the same artifact.
After connecting to the target cloud, run from the repository root:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId '<artifactsStorageAccountResourceId>' `
    -CustomerDownloadsMode None
```

The script packages customer folders, passes root files through unchanged, and obtains base
Microsoft files from the cloud-selected sources. No customer `downloads.json` is required.
If those endpoints are unreachable, first obtain and stage every required target-cloud file from
approved internal distribution, then add `-SkipDownloadingNewSources`. That flag skips all source
downloads and does not validate workload completeness.

### Standard Update (by Resource ID)

Download latest sources and upload — resource ID from deployment output:

```powershell
Connect-AzAccount -Environment AzureUSGovernment
Set-AzContext -Subscription "<subscription-id>"

.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId "<artifacts-storage-account-resource-id>"
```

### Standard Update (by Name + Resource Group)

Useful when you know the storage account name but don't have the full resource ID handy:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountName "<artifacts-storage-account-name>" `
    -ResourceGroupName "<image-management-resource-group>"
```

### Re-Package and Re-Upload Without Downloading

Skip the download phase and re-package the existing staged artifacts directory contents (useful when artifacts are already current or download endpoints are unreachable):

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountName "<artifacts-storage-account-name>" `
    -ResourceGroupName "<image-management-resource-group>" `
    -SkipDownloadingNewSources
```

### Clean Upload

Delete all existing blobs first, then upload fresh:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId "<artifacts-storage-account-resource-id>" `
    -DeleteExistingBlobs
```

### Include Optional Software

Merge additional downloads (e.g., PowerShell 7, VS Code, LGPO) on top of the auto-detected base file by placing `downloads.json` under `customer/parameters/imageManagement/`:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountName "<artifacts-storage-account-name>" `
    -ResourceGroupName "<image-management-resource-group>"
```

If `customer/parameters/imageManagement/downloads.json` exists, the script merges it automatically.

## Environment Detection

The script automatically selects the base downloads file from `deployments/shared/data/` based on the connected Azure environment:

| Azure Environment | Base File |
| --- | --- |
| AzureCloud | `deployments/shared/data/public.downloads.parameters.json` |
| AzureUSGovernment | `deployments/shared/data/public.downloads.parameters.json` |
| Azure Secret (IL6) | `deployments/shared/data/secret.downloads.parameters.json` |
| Azure Top Secret (ICD 503) | `deployments/shared/data/topsecret.downloads.parameters.json` |

The base files contain the software entries that are required by the image build template (FSLogix, M365, OneDrive, Teams, WebView2, etc.). To include optional or customer-specific software on top, create `customer/parameters/imageManagement/downloads.json`.

The base entries also stage `MicrosoftEdgePolicyTemplates.cab` and `MicrosoftOfficeAdminTemplates_x64.exe` for
full VDI optimization profiles. The repository snapshots and corresponding policy inventory
are refreshed together. In disconnected clouds, transfer the approved native files with the
repository and upload them to artifact storage; blank download URLs do not fetch them from the
internet. The optimizer uses configured storage even in air-gapped mode; without storage it
skips the packages in air-gapped mode rather than reaching public URLs. See
[VDI optimization](vdi-optimization.md#how-image-build-runs-it).

## Software Download Configuration

Customer-specific download definitions live at `customer/parameters/imageManagement/downloads.json` and are automatically merged on top of the environment-selected base file at runtime.

Each top-level key is a unique entry name. The following fields are shared across all methods:

| Field | Required | Description |
| --- | --- | --- |
| `Description` | No | Human-readable description of what is being downloaded |
| `DestinationFileName` | Yes | File name to save the downloaded file as |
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

The legacy `APIUrl` field handles Microsoft Edge Updates metadata specifically. Use `JsonApi`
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
| `APIArtifact` | Optional artifact name, such as `msi`; omission retains legacy policy-CAB selection |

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

Source precedence is `WingetId`, `JsonApi`, website scraping, direct URL, legacy Edge API, then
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

The [PowerShell 7 artifact](../customer-examples/artifacts/Microsoft-PowerShell-7/README.md)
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
[Adobe artifact instructions](../customer-examples/artifacts/Adobe-Acrobat-Reader-DC/README.md)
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

1. Try `winget download` as before.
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
[`Update-ImageArtifacts.ps1`](../deployments/Update-ImageArtifacts.ps1). The fallback calls it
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
[Air-Gapped Cloud Guide](plan/air-gapped-clouds.md).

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

> **Air-gapped environments:** `WingetId` entries require outbound internet access to winget's CDN or the Microsoft Store. They are not usable in air-gapped clouds. See [Air-Gapped Cloud Guide](plan/air-gapped-clouds.md) for alternatives.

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

See [BuiltIn-UWP-Apps](../customer-examples/artifacts/BuiltIn-UWP-Apps/README.md) for the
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

## Artifacts Directory Structure

> **Getting started quickly:** `customer-examples/artifacts/` contains ready-to-use packages for common software (Chrome, FSLogix, VS Code, STIGs, and more). Copy any folder directly into `customer/artifacts/` and run the script. See [`customer/README.md`](../customer/README.md) for the full list and copy commands.

The script stages `deployments/shared/artifacts/` first, then overlays `customer/artifacts/`.
The repository includes VC++, WebRTC, Edge policy CAB, and Office policy EXE snapshots.

> **Where to place pre-staged files:**
>
> - **Teams runtime installers:** VC++ and WebRTC snapshots are staged from repository artifacts. Put missing WebView2 or approved replacement installers directly in `customer/artifacts/` using the exact base-manifest filenames. Required installed runtimes can be reused without their blobs; see the [Teams runtime contract](../deployments/imageBuild/README.md#requireteamswebrtc).
> - **Optimizer policy packages:** The Edge CAB and Office EXE are staged from repository artifacts. Full optimization profiles use these loose files when artifact storage is configured.
> - **Custom application packages**: place the installer and any scripts in a named subdirectory, e.g., `customer/artifacts/Google-Chrome-Enterprise/`. The subdirectory name becomes the zip/package name.
> - **Prebuilt artifact ZIPs transferred from low**: place only selected approved ZIPs at the root of `customer/artifacts/`; they are uploaded unchanged. Do not copy the full local-package output, and do not also stage the same artifact's source folder.
> - If you use `-CustomerRootPath`, substitute `<CustomerRootPath>\artifacts\` for `customer/artifacts/` in both cases above.

```text
stagedArtifacts/
├── uploadedFileVersionInfo.txt        (auto-generated version log)
├── Google-Chrome-Enterprise/          → compressed to Google-Chrome-Enterprise.zip
│   ├── Install-Chrome.ps1
│   └── GoogleChromeEnterprise.msi
├── DoD-STIGs/                         → compressed to DoD-STIGs.zip
│   ├── Apply-STIGsAVD.ps1
│   ├── lgpo.zip
│   └── STIGs.zip
└── teamsbootstrapper.exe              → uploaded as-is (root file)
```

Customer files win the initial overlay, but a subsequent successful download to the same path can
replace the staged file. Use `-SkipDownloadingNewSources` to preserve pre-staged files after
verifying that all required sources are present.

Each subdirectory is compressed into a zip file and uploaded to the `artifacts` blob container.

**For full details on creating custom artifact packages:** [Artifacts and Image Management Guide](solutions/image-management/artifacts.md)

## Output

On successful completion, the script prints the artifacts container URL:

```text
Artifacts container URL: 'https://saimgassetsabc123usgv.blob.core.usgovcloudapi.net/artifacts/'
```

Pass this URL as `artifactsContainerUri` in image build deployments.

## Troubleshooting

### Storage access denied (403)

- Verify **Storage Blob Data Contributor** is assigned to your Entra identity on the storage account (not just at subscription/RG level)
- Confirm the storage account has not disabled public network access without a private endpoint or service endpoint configured for your client

### Download failures

- Check internet connectivity from the machine running the script
- Verify URLs in the downloads parameter file are still valid
- On high, use `-CustomerDownloadsMode None` to keep public customer entries out of the download phase. If base endpoints are unreachable, obtain the required target-cloud files through approved internal distribution before using `-SkipDownloadingNewSources`. Do not replace them with public low-side outputs. See the [Air-Gapped Cloud Guide](plan/air-gapped-clouds.md).

### Parameter file not found

- The base downloads files are in `deployments/shared/data/` and are included with the repository — they should always be present
- If you expect optional downloads to be merged, verify `customer/parameters/imageManagement/downloads.json` exists and contains valid JSON

## Related Resources

- [Quick Start Guide](get-started/README.md) — End-to-end deployment walkthrough
- [Image Management reference](solutions/image-management/reference.md) — Infrastructure deployment reference
- [Artifacts Guide](solutions/image-management/artifacts.md) — Creating and managing custom artifact packages
- [Air-Gapped Cloud Guide](plan/air-gapped-clouds.md) — Secret/Top Secret cloud considerations
- [Troubleshooting](troubleshoot/README.md) — Common issues and solutions
