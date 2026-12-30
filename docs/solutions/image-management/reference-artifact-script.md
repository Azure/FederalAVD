[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: [Parameters](reference.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md) · **Artifact script** · [Artifact downloads](reference-artifact-downloads.md) · [Artifact staging](reference-artifact-staging.md)

# Update-ImageArtifacts.ps1 Script Guide

## Overview

`Update-ImageArtifacts.ps1` stages repository artifacts and customer artifacts, processes the selected download sources, packages folders as ZIP files, and uploads or writes the results locally. Some sources resolve current versions; pinned URLs retain their specified versions until updated. Run the script when changing the artifacts available to image builds or session hosts.

> **Infrastructure vs. Artifacts:** This script does **not** deploy any Azure resources. To upload artifacts, deploy the imageManagement template first (see [Image Management deployment](deploy.md) or [Quick Start — Build and customize](../../get-started/README.md#path-c--build-and-customize)), then run this script to populate the storage account. Use `-SkipDownloadingNewSources`, `-DeleteExistingBlobs`, `-CustomerArtifactsMode`, `-CustomerDownloadsMode`, `-CopyDownloadsToCustomerArtifacts`, or `-TempDir` as needed. To create packages locally without an Azure subscription or storage account, use `-PackageOnly -OutputPath <folder>`.

To publish selected uploaded ZIP files as Azure Compute Gallery VM Applications, continue with the
[VM Application publishing guide](vm-applications.md). Uploading artifacts alone does not publish
applications.

## Notes

- For recurring operation, see [scheduled artifact refresh](reference-artifact-authoring.md#scheduled-artifact-refresh).
    Repository snapshot PRs and offline releases have schedules; customer application staging runs in
    customer-controlled private scheduling and does not become automatic merely by merging workflows.

- A code-only GitLab mirror carries committed files, not GitHub release assets. The
    [bundled VC++ and WebRTC snapshots](reference-artifact-authoring.md#bundled-teams-prerequisites) are staged
    automatically from repository artifacts. The native Edge CAB and Office EXE used by full
    optimization profiles are also staged from repository artifacts.
    The optional [prerequisite release publisher](../../reference/air-gapped-release.md#air-gapped-prerequisite-release-publisher)
    supplies complete offline WebView2, VC++, WebRTC, and WinGet packages for a separate approved
    low-to-high transfer. Extract its outer ZIP before staging; this uploader does not unpack it.
    See [Release Mirror Staging](../../plan/air-gapped-clouds.md#release-mirror-staging).

- In air-gapped clouds (Secret/Top Secret), the script selects the target-cloud base manifest and downloads from its endpoints when reachable. The standard high-side workflow needs **no customer `downloads.json`**; use `-CustomerDownloadsMode None` to ignore customer download overlays without disabling base downloads or customer artifacts. Pre-stage manual prerequisites and complete selected customer packages under `customer/artifacts/` (or `<CustomerRootPath>\artifacts\`). See [Prepare the Low-to-High Transfer Bundle](../../plan/air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle).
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

- **Storage Blob Data Contributor** on the image management artifacts storage account — required because the storage account disables shared key access (Zero Trust). `Contributor` or `Owner` on the subscription or resource group does **not** grant blob data access. See [full explanation](../host-pools/reference.md#data-plane-roles-and-cmk).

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
[Prepare the Low-to-High Transfer Bundle](../../plan/air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle).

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
[VDI optimization](../image-build/reference-vdi-optimization.md#how-image-build-runs-it).

## Download configuration and staging

See [download configuration](reference-artifact-downloads.md) for manifest fields and [staging](reference-artifact-staging.md) for artifact directory rules.

## Output

On successful completion, the script prints the artifacts container URL in upload mode:

```text
Artifacts URL   : https://<storage-account>.<blob-suffix>/artifacts/
```

Pass this URL as `artifactsContainerUri` in image build deployments. Local package mode instead
prints `Artifacts path` with the output directory.

## Troubleshooting

See [Artifact updater troubleshooting](troubleshoot.md#artifact-updater).

**Next:** [Artifact downloads](reference-artifact-downloads.md).
