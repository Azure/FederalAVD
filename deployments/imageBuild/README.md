# AVD Custom Image Build Template

> **📖 User Guide:** For deployment instructions and getting started, see the [Image Build Guide](../../docs/image-build.md)
>
> **Script Reference:** See [Image Build PowerShell Scripts](scripts/README.md) for the scripts
> embedded and executed by this solution.
>
> **First deployment:** Use the Custom Image Template Spec portal form. On **Review + create**,
> select **Create**, then download the generated template and parameters after submission. Remove
> the generated `timeStamp` parameter before reuse. Use the PowerShell and parameter examples below
> for subsequent builds, or as a fallback when the Template Spec UI is unavailable.

## Overview

This Azure template provides a comprehensive solution for building custom Windows images for Azure Virtual Desktop (AVD) using a zero-trust architecture approach. Unlike Azure VM Image Builder, this solution gives you complete control over the image build process while maintaining security best practices.

## Purpose

Create customized Windows images with:

- Automated software installation (FSLogix, Microsoft 365 Apps, OneDrive, Teams)
- Windows AppX package removal
- Windows Update installation from multiple sources
- Custom scripts and applications
- STIG compliance support
- Zero-trust networking with private endpoints

The resulting image is stored in an Azure Compute Gallery for distribution to AVD session hosts.

## Key Features

### Zero Trust Architecture

- Private endpoint support for storage accounts
- User-assigned managed identity authentication
- Network isolation with service endpoints
- Secure artifact storage in Azure Blob Storage

### Flexible Image Sources

- Azure Marketplace images (Windows 10, Windows 11, Windows Server)
- Existing Compute Gallery images
- Support for both Gen1 and Gen2 VMs

### Comprehensive Customization

- **Built-in Installers:** FSLogix, M365 Apps, OneDrive, Teams
- **AppX Removal:** Remove unwanted built-in Windows applications
- **Custom Software:** Deploy your own installers and scripts
- **VDI Customizations:** Install software that generates unique identifiers after restart
- **Windows Updates:** Install updates from Microsoft Update, Windows Update, WSUS, or other sources
- **Built-in VDI Optimization:** `Optimize-AVDImage.ps1` runs automatically to disable unnecessary services, scheduled tasks, registry policies, and software update channels — with profiles for pooled (`NonPersistent-Full`), update-only (`NonPersistent-UpdatesOnly`), and persistent (`Persistent`) host pools, plus an air-gapped mode for internet-restricted environments

### Advanced Image Features

- **Security Types:** Standard, Trusted Launch, Confidential VM
- **Storage:** NVMe disk controller support
- **Networking:** Accelerated Networking support
- **Compute:** Hibernation support (preview)

### Multi-Region Distribution

- Replicate images to multiple Azure regions
- Disaster recovery with remote compute gallery support
- Configurable replica counts per region
- Storage account type selection (Standard LRS/ZRS)

## Architecture

### Build Process Flow

1. **VM Deployment**
   - Deploy Orchestration VM (Windows Server 2019 Core)
   - Deploy Image VM (source OS from marketplace or gallery)

2. **Image Customization** (Orchestration VM manages Image VM)
   - Download artifacts from storage account
   - Execute pre-restart customizations
   - Install Microsoft content (FSLogix, Office, OneDrive, Teams)
   - Remove AppX packages
   - Run custom scripts and installers
   - Install Windows Updates
   - Execute VDI customizations (no restart)
   - Apply VDI optimization via `Optimize-AVDImage.ps1` (profile: `vdiOptimizationProfile`; air-gapped mode: `vdiOptimizationAirGapped`)
   - Clean up desktop shortcuts

3. **Image Capture**
   - Run sysprep (`/oobe /generalize /quit /mode:vm`) via `CreateProcessAsUser` under the local administrator account; capture Panther logs to output blob; deallocate and generalize VM
   - Capture image to Compute Gallery
   - Create image version with replication

4. **Cleanup**
   - Delete build VMs and associated resources
   - Retain customization logs (7 days)

## Prerequisites

### Required Deployer Permissions

The Azure identity running this deployment needs different rights depending on which resource group path you use:

| Path | Required role | Why |
| --- | --- | --- |
| **New RG** (`imageBuildResourceGroupId` empty) | Owner **or** Contributor + User Access Administrator at **subscription** scope | Creates a temporary resource group; assigns Contributor to the orchestration VM's system-assigned identity on that RG |
| **Existing RG** (`imageBuildResourceGroupId` set) | **Contributor** on the image build resource group | Deploys VMs into the pre-existing RG only — no role assignments |

### Required Azure Resources

1. **Azure Compute Gallery**
   - Existing gallery for image storage
   - Located in subscription where deployment occurs

2. **Virtual Network & Subnet**
   - Subnet for image build VM
   - Must allow outbound connectivity for updates/downloads
   - Service endpoint or private endpoint for storage (zero trust)

3. **Azure Blob Storage** (Zero Trust)
   - Storage account with blob container
   - Contains artifacts (scripts, installers, config files)
   - User-assigned managed identity with "Storage Blob Data Reader" role

4. **User-Assigned Managed Identity**
   - Required when using an existing resource group, zero-trust artifacts storage, or log collection
   - Must be pre-granted: **Contributor** on the image build resource group (existing RG only), **Storage Blob Data Reader** on the artifacts storage account (if zero-trust storage is enabled), **Storage Blob Data Contributor** on the log storage account (if log collection is enabled)
   - This deployment grants no roles on the existing RG path — use the imageManagement deployment to pre-stage the resource group and identity with the correct permissions
   - Not required when creating a new resource group with no storage features enabled — the orchestration VM uses its system-assigned identity

### Optional Resources

1. **Private DNS Zones** (Private Endpoints)

   - `privatelink.blob.core.windows.net` (Azure Commercial)
   - `privatelink.blob.core.usgovcloudapi.net` (Azure Government)

2. **Remote Compute Gallery** (Disaster Recovery)

   - Second gallery in different region
   - For multi-region image distribution

### Deploy Prerequisites

Deploy Image Management through its Template Spec portal form first. The included PowerShell script
is the repeatable alternative after a working parameter file has been exported, or a fallback when
the Template Spec UI is unavailable:

```powershell
.\Deploy-ImageManagement.ps1 `
  -Location 'eastus' `
  -Environment 'prod' `
  -BlobStorageAccountNetworkAccess 'PrivateEndpoint' `
  -PrivateEndpointSubnetResourceId '/subscriptions/.../subnets/endpoints'
```

See [Update-ImageArtifacts Script Guide](../../docs/update-image-artifacts.md) for details.

## Parameters

### Deployment Basics

#### `location`

- **Type:** String
- **Description:** Azure region for deployment (image version default region)
- **Example:** `eastus`, `usgovvirginia`

#### `deploymentPrefix`

- **Type:** String (2-6 characters)
- **Description:** Prefix for deployment names
- **Example:** `imgbld`, `avd`

### Resource Groups

#### `imageBuildResourceGroupId`

- **Type:** String
- **Description:** Resource ID of an existing resource group to use as the persistent build workspace. Leave empty to have this deployment create a **temporary** resource group that is automatically deleted when the build completes. Each deployment that creates a new resource group generates a unique name containing the build timestamp and a deployment-specific run ID to support parallel builds.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/rg-image-build`

#### `customBuildResourceGroupName`

- **Type:** String
- **Description:** Optional base name for the temporary build resource group (only used when `imageBuildResourceGroupId` is empty). A build-run suffix (`yyyyMMddHHmmss-xxxxxx`) is always appended to ensure uniqueness. Leave empty to use the default CAF-compliant name. **The resource group is temporary — it is deleted automatically when the build completes.**
- **Example:** `rg-avd-image-builds-prod` becomes `rg-avd-image-builds-prod-20260515143022-a1b2c3`

### Required Resources

#### `computeGalleryResourceId`

- **Type:** String (Required)
- **Description:** Resource ID of Azure Compute Gallery
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}`

#### `artifactsContainerUri`

- **Type:** String
- **Description:** Full URI of artifacts blob container (with trailing slash)
- **Example:** `https://saimgassets.blob.core.windows.net/artifacts/`

#### `userAssignedIdentityResourceId`

- **Type:** String
- **Default:** `''` (empty)
- **Description:** Resource ID of a managed identity to attach to the build VMs. **Required when using an existing resource group** (`imageBuildResourceGroupId`), zero-trust artifacts storage (`artifactsContainerUri`), or log collection (`collectCustomizationLogs`). All required roles must be pre-granted — this deployment grants no roles on the existing RG path: **Contributor** on the image build resource group (existing RG only), **Storage Blob Data Reader** on the artifacts storage account (if zero-trust storage is enabled), **Storage Blob Data Contributor** on the log storage account (if log collection is enabled). Use the imageManagement deployment to pre-stage the identity with all required permissions. Optional when creating a new resource group with no storage features — the orchestration VM uses its system-assigned identity.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.ManagedIdentity/userAssignedIdentities/{identity}`

#### `subnetResourceId`

- **Type:** String (Required)
- **Description:** Subnet for image build VM
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Network/virtualNetworks/{vnet}/subnets/{subnet}`

### Virtual Machine Properties

#### `vmSize`

- **Type:** String
- **Default:** `Standard_D4as_v6`
- **Description:** VM size for both orchestration and image VMs. The default has no local temporary disk; NVMe support applies to the managed OS/data disks and does not require a temporary disk.
- **Portal selection:** All seven capability filters require the SKU to advertise exactly four vCPUs (`vCPUs: '4'`), including Confidential VM selections; they are not limited by a family-name prefix. They put `Standard_D4as_v6` first when it is compatible and available. The dropdown uses its first available option rather than a fixed default that might not exist in the filtered list. SCSI selections include dual-controller sizes; accelerated networking is required only when selected. An empty list requires changing the features or region, or using a parameter-file deployment with a larger compatible size, not falling back to an incompatible size. The Bicep `vmSize` parameter remains unrestricted by CPU count.
- **Alternatives:** Select another advertised compatible size, such as `Standard_D4s_v6`. For SCSI builds, explicitly set `imageDefinitionIsHigherStoragePerformanceSupported: false` and choose a SCSI-capable size.
- **Parameter-file deployments:** Explicit VM sizes are honored. Existing image definitions determine the build controller from their stored features.
- **SKU metadata:** Filters require x64 and Generation 2 support because the orchestration VM uses a Generation 2 image. Legacy sizes that omit `DiskControllerTypes` are treated as SCSI; NVMe requires an explicit capability. Subscription/location restrictions are excluded. This does not establish quota, capacity, OS-image support, or successful deployment.

#### `encryptionAtHost`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Enable encryption at host for VM disks

### Image Source

#### `customSourceImageResourceId`

- **Type:** String
- **Description:** Compute Gallery image resource ID (if using existing image)
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/{image-def}/versions/latest`

#### `mpPublisher`

- **Type:** String (Required if marketplace)
- **Default:** `MicrosoftWindowsDesktop`
- **Values:** `MicrosoftWindowsDesktop`, `MicrosoftWindowsServer`

#### `mpOffer`

- **Type:** String (Required if marketplace)
- **Default:** `windows-11`
- **Values:** `Windows-10`, `windows-11`, `office-365`, `WindowsServer`

#### `mpSku`

- **Type:** String (Required if marketplace)
- **Bicep default:** None; required when a marketplace image is selected.
- **Portal form default:** `win11-25h2-avd` (`windows-11`).
- **Examples:** `win11-25h2-avd`, `2022-datacenter-g2`

> **Note:** `mpPublisher`/`mpOffer`/`mpSku` are also written as `sourceImagePublisher`/`sourceImageOffer`/`sourceImageSku` tags on the new (or remote-replicated) Compute Gallery image definition, independent of any `imageDefinitionPublisher`/`imageDefinitionOffer`/`imageDefinitionSku` override. This keeps a reliable record of the true base OS on the definition even when its `identifier` fields are customized, and is used by the host pool and session host add-on portal forms to default session host licensing.

### Image Customizations - Microsoft Content

#### `downloadLatestMicrosoftContent`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Download latest FSLogix, M365, OneDrive, Teams from web instead of storage

#### `installFsLogix`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Install FSLogix Apps agent

#### `office365AppsToInstall`

- **Type:** Array
- **Default:** `[]`
- **Allowed Values:** `Access`, `Excel`, `OneNote`, `Outlook`, `OutlookForWindows`, `PowerPoint`, `Publisher`, `Word`, `Project`, `Visio`, `SkypeForBusiness`
- **Example:** `["Excel", "Outlook", "PowerPoint", "Word"]`

`Outlook` installs Outlook (Classic). `OutlookForWindows` installs new Outlook for Windows. The
portal selects Outlook (Classic) and leaves new Outlook unchecked by default. When
`OutlookForWindows` is absent, the generated Office Deployment Tool configuration includes
`<ExcludeApp ID="OutlookForWindows" />`. The built-in Appx removal list also selects
`Microsoft.OutlookForWindows` by default so it is removed before Microsoft 365 Apps installation.

#### `installOneDrive`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Install OneDrive in per-machine mode (VDI)

#### `installTeams`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Install New Teams for VDI with media optimizations

#### `requireTeamsWebRtc`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Require the WebRTC Redirector Service for supported Linux thin clients or
  other approved WebRTC endpoints. Enable **Require Teams WebRTC optimization** in the Template
  Spec form, then export its parameter file for subsequent PowerShell or CI/CD deployments.
  This requirement depends on client endpoints, not the Azure cloud or whether it is air-gapped.

Teams requires machine-wide WebView2 and an installed x64 VC++ 14.x runtime. Existing registrations
are reused without downloading their installers. WebView2 must report a valid version greater than
`0.0.0.0`; VC++ must report `Installed = 1` with a valid 14.x version. WebRTC must report version
`1.54.2408.19001` or later. These are presence/family checks, not proof that the image meets the
latest Microsoft servicing or organizational security baseline. Validate and service the actual
Marketplace or custom source image; do not infer runtime state from its SKU.

Missing prerequisite blobs are tolerated when the required runtimes are already installed.
Otherwise available payloads are installed and registration is checked again. Required runtime
absence, required installer failure, or Teams bootstrapper/MSIX download or installation failure
stops the build. Missing or failed optional WebRTC logs a warning and continues; this does not
validate SlimCore support for the selected endpoint or cloud. Successful installer code `3010`
is accepted, and the existing post-Microsoft-software restart handles the pending restart.

See [bundled Teams prerequisites](../../docs/artifacts-guide.md#bundled-teams-prerequisites)
for the mirrorable VC++ and WebRTC snapshots and replacement/staging rules. Microsoft's
[AVD prerequisites](https://learn.microsoft.com/en-us/azure/virtual-desktop/teams-on-avd#prerequisites),
[VDI endpoint requirements](https://learn.microsoft.com/en-us/microsoftteams/teams-client-vdi-requirements-deploy),
[WebView2 detection](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/distribution#detect-if-a-webview2-runtime-is-already-installed),
and [VC++ detection guidance](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files#install-the-redistributable-packages)
define the upstream requirements and detection sources.

#### `teamsCloudType`

- **Type:** String
- **Default:** `Commercial`
- **Allowed Values:** `Commercial`, `GCC`, `GCCH`, `DoD`, `GovSecret`, `GovTopSecret`, `Gallatin`

#### `vdiOptimizationProfile`

- **Type:** String
- **Default:** `NonPersistent-Full`
- **Allowed Values:** `None`, `NonPersistent-UpdatesOnly`, `NonPersistent-Full`, `Persistent`
- **Description:** VDI optimization profile applied to the image by `Optimize-AVDImage.ps1`. Controls which optimization sections run and whether software update channels are locked down.

| Value | Behavior |
| --- | --- |
| `None` | No optimization. Only `vdiOptimizationAirGapped` takes effect. |
| `NonPersistent-UpdatesOnly` | Locks down software update channels only (OS, M365, Teams, OneDrive, Edge, WebView2, Store). Use when you manage other VDI hardening separately. |
| `NonPersistent-Full` | Full VDI optimization for pooled host pools (VMs replaced on a regular cadence). All optimization sections applied, including update-channel lockdown. |
| `Persistent` | Full optimization minus update-channel lockdown. Use for personal host pools managed by SCCM, Intune, or similar tooling. |

#### What Gets Optimized

The script applies up to 11 sections depending on the selected profile. No LGPO.exe required — group policy values are written directly to `Registry.pol` (MS-GPREG format).

| Section | Applies to | What it does |
| --- | --- | --- |
| **1 — System Services (All VDI)** | Full profiles | Disables ~15 services with no VDI value: Xbox services, cellular/hotspot, geolocation, maps, messaging, payments/NFC, Connected Devices Platform (CDP), Device Setup Manager, etc. |
| **2 — System Services (NonPersistent)** | NonPersistent profiles | Disables Superfetch/SysMain, Windows Update, Windows Update Medic, VSS, WER, diagnostic services (DPS/DiagSvc/WdiSystemHost), DiagTrack telemetry, and Edge auto-update services. Sets Optimize Drives (`defragsvc`) to Manual so FSLogix VHD disk compaction can run while scheduled OS-disk defragmentation remains disabled. |
| **3 — Scheduled Tasks (All VDI)** | Full profiles | Disables ~20 tasks: CEIP, Application Experience, power efficiency diagnostics, MUI, Retail Demo, disk activity logging, Windows Error Reporting queue processing, disk footprint optimizer, and more. |
| **4 — Scheduled Tasks (NonPersistent)** | NonPersistent profiles | Disables defrag, WinSAT, memory diagnostics, StartComponentCleanup, Windows Update scan tasks, and update-channel tasks for M365, OneDrive, Edge/WebView2, and Microsoft Store. |
| **5 — Registry / Policy Settings (All VDI)** | Full profiles | Applies ~80 policy values covering: telemetry (Basic minimum), feedback notifications, AutoPlay, Windows Ink, advertising ID, location, Cortana, cloud content/Spotlight, search, privacy, Start/taskbar, Windows Error Reporting (queued only), System Restore, hibernation, power plan (High Performance), and more. |
| **6 — Registry / Policy Settings (NonPersistent)** | NonPersistent profiles | Applies ~60 additional values: telemetry set to 0, Windows Update disabled via policy, M365/Teams/OneDrive/Edge/WebView2/Store update channels locked down, Windows Insider disabled, Delivery Optimization peer-to-peer disabled, and duplicate/stale ADMX template markers added for GP display in RSOP. |
| **7 — Air-Gapped / Restricted Network** | `vdiOptimizationAirGapped = true` | See `vdiOptimizationAirGapped` below. |
| **8 — Default User Profile** | Full profiles | Loads `C:\Users\Default\NTUSER.DAT` and applies performance-oriented visual effects, disables animations (DWM Aero Peek, thumbnail caching, taskbar/window animations, icon shadows), suppresses Content Delivery Manager (suggested/pre-installed apps, Spotlight tips, subscribed content), and applies User Configuration policy equivalents (cloud content, Start/taskbar, notifications, search, Explorer thumbnails). Every new user session inherits these settings. |
| **9 — SMB / Network Tuning** | Full profiles | Tunes `LanmanWorkstation` parameters for VDI network share performance: disables bandwidth throttling, increases file/directory/not-found cache entry limits, sets dormant file limit. |
| **10 — Autologgers** | Full profiles | Disables Windows startup Event Trace Sessions (ETW autologgers) that generate continuous I/O with no VDI diagnostic value: WiFiSession, WifiDriverIHVSession, AppModel, ReadyBoot, and several others. |
| **11 — Optional Windows Features** | Full profiles | Removes Windows features unused in VDI: Work Folders, Internet Explorer (legacy), SMB 1.0/CIFS client, Windows Fax and Scan, and XPS Viewer/Services. |

All changes are logged to `C:\Windows\Logs\Optimize-AVDImage.log` with per-item `[OK]`, `[SKIP]`, or `[WARN]` entries. The log is captured in the image build output blob when `deployBuildLogsStorageAccount` is enabled.

For pooled and personal host guidance covering per-machine OneDrive, Known Folder Move (KFM),
Files On-Demand, Storage Sense, and FSLogix profile containers, see
 [OneDrive, FSLogix, and Storage Sense](../../docs/onedrive-fslogix.md).
The selected optimization profile describes the session-host lifecycle; it does not by itself
install or configure OneDrive or FSLogix.

Ref: [Optimizing Windows configuration for VDI desktops](https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/remote-desktop-services-vdi-optimize-configuration)

#### `vdiOptimizationAirGapped`

- **Type:** Boolean
- **Default:** `false`
- **Description:** When `true`, applies settings for air-gapped or internet-restricted environments: disables SmartScreen (Explorer + Edge), Defender cloud protection (MAPS/BAFS), online font providers, Teredo IPv6, WER uploads, DiagTrack telemetry, OneSettings downloads, cross-device clipboard, News and Interests widgets, settings sync, activity history uploads, and the Connected Devices Platform (CDP). Applies independently of `vdiOptimizationProfile`, including when profile is `None`. Recommended for air-gapped or proxy-only government deployments. See [Optimize-AVDImage.ps1 - Air-Gapped Mode](scripts/README.md#air-gapped-mode) for full details.

### Image Customizations - AppX Removal

#### `appsToRemove`

- **Type:** Array
- **Default:** `[]`
- **Description:** List of AppX packages to remove
- **Example:** `["Microsoft.BingWeather", "Microsoft.XboxApp", "Microsoft.ZuneMusic"]`

### Image Customizations - Custom Software

#### `customizations`

- **Type:** Array of Objects
- **Description:** Custom scripts/software to install before sysprep (can survive restarts)
- **Object Properties:**
  - `name` (required): Customization name (alphanumeric, no spaces)
  - `blobNameOrUri` (required): Blob name or full URI
  - `arguments` (optional): Installation arguments
  - `successExitCodes` (optional): Comma-separated successful exit codes; when omitted or blank,
    the script default of `0,3010` applies
  - `restart` (optional): Introduce restart after execution

**Example:**

```json
[
  {
    "name": "VSCode",
    "blobNameOrUri": "VSCode.zip",
    "arguments": "/verysilent /mergetasks=!runcode",
    "successExitCodes": "0,3010",
    "restart": false
  },
  {
    "name": "CustomApp",
    "blobNameOrUri": "https://storage.blob.core.windows.net/artifacts/app.exe",
    "arguments": "/quiet /norestart"
  }
]
```

#### `vdiCustomizations`

- **Type:** Array of Objects
- **Description:** VDI-specific installations just before sysprep (no restart, generates IDs after reboot)
- **Object Properties:** Same as `customizations` except no `restart` property

**Example:**

```json
[
  {
    "name": "MonitoringAgent",
    "blobNameOrUri": "agent.msi",
    "arguments": "/quiet MODE=VDI"
  }
]
```

### Image Customizations - Other

#### `cleanupDesktop`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Remove all shortcuts from common desktop

### Windows Updates

#### `installUpdates`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Install Windows updates during image build

#### `updateService`

- **Type:** String
- **Default:** `MU`
- **Allowed Values:** `MU` (Microsoft Update), `WU` (Windows Update), `WSUS`, `DCAT`, `STORE`, `OTHER`

#### `wsusServer`

- **Type:** String
- **Description:** WSUS server URL (required if updateService=WSUS)
- **Example:** `https://wsus.corp.contoso.com:8531`

### Logging

#### `collectCustomizationLogs`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Upload all Run Command output and error logs to an existing blob storage container. Requires `logStorageAccountResourceId` and a UAI with **Storage Blob Data Contributor** on that account.

#### `logStorageAccountResourceId`

- **Type:** String
- **Default:** `''`
- **Description:** Resource ID of an existing storage account to receive build logs. Deploy imageManagement with `deployBuildLogsStorageAccount = true` to provision one. The UAI specified by `userAssignedIdentityResourceId` must have **Storage Blob Data Contributor** on this account.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Storage/storageAccounts/{name}`

#### `logContainerName`

- **Type:** String
- **Default:** `image-customization-logs`
- **Description:** Blob container within the log storage account to write logs to.

### Customer-Managed Key Encryption

Gallery image version encryption can use platform-managed keys, customer-managed keys, or platform-managed and customer-managed keys (double encryption). The Template Spec form requires one encryption type for the deployment and only lists Disk Encryption Sets (DES) whose immutable `properties.encryptionType` exactly matches that selection. Pass the source/build region's **imageManagement** `diskEncryptionSetResourceId` output through the top-level `diskEncryptionSetResourceId` parameter. Put each additional primary-gallery region's DES in its matching `imageVersionTargetRegions` object. A DES from one region or encryption type is never reused for another.

#### `diskEncryptionSetResourceId`

- **Type:** String
- **Default:** `''`
- **Description:** Resource ID of the standard DES for the image-version source/build region. Leave empty for platform-managed encryption.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Compute/diskEncryptionSets/{des}`

#### `remoteDiskEncryptionSetResourceId`

- **Type:** String
- **Default:** `''`
- **Description:** Resource ID of an existing standard Disk Encryption Set in the remote Compute Gallery region. Required when a remote gallery is configured and its image version uses customer-managed keys. The DES must be in the same subscription as the remote image and in the remote target region.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{remote-rg}/providers/Microsoft.Compute/diskEncryptionSets/{remote-des}`

#### `galleryImageVersionConfidentialVMEncryptionType`

- **Type:** String
- **Default:** `''`
- **Allowed Values:** `''`, `EncryptedWithPmk`, `EncryptedVMGuestStateOnlyWithPmk`, `EncryptedWithCmk`
- **Description:** Specifies VM guest state encryption for Confidential VM image definitions. Only relevant when the image definition security type is Confidential.

#### `confidentialVMDiskEncryptionSetResourceId`

- **Type:** String
- **Default:** `''`
- **Description:** Resource ID of the Confidential VM DES for the image-version source/build region when guest-state encryption uses CMK.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Compute/diskEncryptionSets/{cvm-des}`

#### `remoteConfidentialVMDiskEncryptionSetResourceId`

- **Type:** String
- **Default:** `''`
- **Description:** Required for a remote gallery when `galleryImageVersionConfidentialVMEncryptionType` is `EncryptedWithCmk`. Must be a Confidential VM DES of type `ConfidentialVmEncryptedWithCustomerKey` in the remote target region and the same subscription as the remote image.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{remote-rg}/providers/Microsoft.Compute/diskEncryptionSets/{remote-cvm-des}`

### Image Definition

#### `imageDefinitionResourceId`

- **Type:** String
- **Description:** Existing image definition resource ID (leave empty to create new)
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/{image-def}`

#### `customImageDefinitionName`

- **Type:** String (2-80 characters)
- **Description:** Custom image definition name (only if creating new, leave blank for auto-naming)
- **Example:** `vmid-avd-win11-24h2-prod`

#### `imageDefinitionPublisher`

- **Type:** String (2-128 characters)
- **Description:** Image definition publisher (required if creating new)
- **Example:** `MicrosoftWindowsDesktop`

#### `imageDefinitionOffer`

- **Type:** String (2-64 characters)
- **Description:** Image definition offer (required if creating new)
- **Example:** `windows-11`

#### `imageDefinitionSku`

- **Type:** String (2-64 characters)
- **Description:** Image definition SKU (required if creating new)
- **Example:** `win11-25h2-avd`

#### `imageDefinitionIsAcceleratedNetworkSupported`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Enable Accelerated Networking on VMs deployed from this image. When enabled, the build VM must also support Accelerated Networking — the VM size list is automatically filtered to compatible sizes. The form disables this for the exact `ConfidentialVM` build security type, not for `Supported` definitions.

#### `imageDefinitionIsHibernateSupported`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Enable hibernation support on VMs deployed from this image. The form does not combine this with NVMe or the exact `ConfidentialVM` build security type. In regions where no VM sizes support both hibernation and accelerated networking simultaneously, the VM size picker will be hidden and the build cannot proceed with both enabled.

#### `imageDefinitionIsHigherStoragePerformanceSupported`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Enable NVMe disk controller support, matching the default `Standard_D4as_v6` size. The image definition's `DiskControllerTypes` feature and build VM controller are set in lockstep. Select sizes by their advertised controller capabilities rather than a v5/v6 naming rule. The Portal defaults to No for hibernation; Confidential VM builds hide this control and submit `false`. Parameter-file callers must explicitly select compatible feature values and a compatible VM size.

The form uses the following compatibility matrix. Each allowed combination still
requires a matching SKU, source OS image, subscription access, and region:

| Confidential build (`ConfidentialVM`) | Hibernation | Build controller | Accelerated networking |
| --- | --- | --- | --- |
| No | No | SCSI or NVMe, according to the selected feature | Optional; require the capability when enabled |
| No | Yes | SCSI | Optional; the same SKU must advertise both features when enabled |
| Yes | No | SCSI | Disabled |
| Yes | Yes | Not offered | Not offered |

These are this form's supported combinations, not a promise about all future Azure
VM families. See Microsoft's [hibernation supported configurations](https://learn.microsoft.com/azure/virtual-machines/hibernate-resume#supported-configurations),
[Confidential VM feature support](https://learn.microsoft.com/azure/confidential-computing/confidential-vm-overview#feature-support),
and [NVMe requirements](https://learn.microsoft.com/azure/virtual-machines/enable-nvme-remote-faqs).
Live SKU queries establish advertised capabilities and restrictions, not runtime
hibernation, Portal rendering, quota, capacity, or successful image capture.

#### `imageDefinitionSecurityType`

- **Type:** String
- **Default:** `TrustedLaunch`
- **Allowed Values:** `Standard`, `TrustedLaunch`, `TrustedLaunchSupported`, `ConfidentialVM`, `ConfidentialVMSupported`, `TrustedLaunchAndConfidentialVmSupported`
- **Description:** Security type for the image definition. Only the exact `ConfidentialVM` value requires a Confidential build VM, disables NVMe, Accelerated Networking, and Hibernation in the form, and selects the Confidential-capable SKU list. `TrustedLaunch` uses a Trusted Launch build VM. All `Supported` variants use a Standard-security Gen2 build VM and the managed-image capture path without VM Guest State; their VM-size choices follow the selected controller, networking, and hibernation features for both new and existing definitions. These choices do not change the definition's security type or the build/capture implementation.
- **Portal dependency direction:** Security type is selected first and is never filtered by the feature controls below it. Selecting `ConfidentialVM` for a new definition hides the editable feature controls and displays an informational explanation listing all three effective values as No. The form submits `false` for all three regardless of any retained previous selections; those stale selections also cannot trigger hibernation warnings or hide the Confidential VM-size picker. Switching back restores the editable controls without changing their allowed values based on security type. Existing definitions still use their stored features and compatibility checks rather than rewriting their metadata. The VM-size selector chooses the new or existing definition path before evaluating that path's feature combinations. Portal behavior must be smoke-tested; changing defaults alone does not reset a retained control value.
- **Source compatibility:** A `Supported` label does not make an arbitrary OS image compatible with Confidential VM or Trusted Launch deployments. Use an appropriate source image and validate the resulting image in each intended security mode. See Microsoft's [Confidential VM Supported image requirements](https://learn.microsoft.com/azure/confidential-computing/create-confidential-vm-from-compute-gallery#confidential-vm-supported-images) and [Trusted Launch Supported image requirements](https://learn.microsoft.com/azure/virtual-machines/trusted-launch-portal#trusted-launch-vm-supported-images). Offline form tests do not prove successful capture or deployment.

### Image Version

#### `imageMajorVersion`

- **Type:** Integer (-1 to 9999)
- **Default:** `-1` (auto-generate)
- **Description:** Major version number (requires all three version components)

#### `imageMinorVersion`

- **Type:** Integer (-1 to 9999)
- **Default:** `-1` (auto-generate)
- **Description:** Minor version number

#### `imagePatch`

- **Type:** Integer (-1 to 9999)
- **Default:** `-1` (auto-generate)
- **Description:** Patch version number

**Note:** If all version components are `-1`, version is auto-generated as `yyyy.MMdd.HHmm` from deployment timestamp.

#### `imageVersionEOLinDays`

- **Type:** Integer (0-730+)
- **Default:** `0`
- **Description:** Days from now until image version reaches end of life

#### `imageVersionExcludeFromLatest`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Version-level exclusion for the primary gallery image version. Image Build does not configure `excludeFromLatest` on individual target regions.

#### `imageVersionDefaultReplicaCount`

- **Type:** Integer (1-100)
- **Default:** `1`
- **Description:** Default replica count per region. A target-region object can override it with `regionalReplicaCount`.

#### `imageVersionDefaultStorageAccountType`

- **Type:** String
- **Default:** `Standard_LRS`
- **Allowed Values:** `Standard_LRS`, `Standard_ZRS`, `Premium_LRS`
- **Description:** Default storage account type for image-version replicas. A target-region object can override it with `storageAccountType`.

#### `imageVersionTargetRegions`

- **Type:** Array of Objects
- **Description:** Regional overrides and additional persistent replica regions for the image version in the primary gallery. The source/build region is added automatically from the top-level defaults when omitted. The Template Spec form emits only the additional regions selected in its grid. Configuring a remote gallery does not persistently add the remote gallery region to this list.
- **Object Properties:**
  - `name` (required): Region name
  - `storageAccountType`: Storage type for this region
  - `regionalReplicaCount`: Replica count for this region
  - `diskEncryptionSetResourceId`: Standard DES in this region. Required for every non-primary region when customer-managed or double encryption is enabled, and its encryption type must match the primary DES.
  - `confidentialVMDiskEncryptionSetResourceId`: Confidential VM DES in this region. Required for every non-primary region when guest-state encryption uses CMK.

**Example:**

```json
[
  {
    "name": "westus2",
    "storageAccountType": "Standard_ZRS",
    "regionalReplicaCount": 2,
    "diskEncryptionSetResourceId": "/subscriptions/{sub-id}/resourceGroups/{west-rg}/providers/Microsoft.Compute/diskEncryptionSets/{west-des}"
  },
  {
    "name": "centralus",
    "storageAccountType": "Standard_LRS",
    "regionalReplicaCount": 1
  }
]
```

Existing parameter files remain valid when `imageVersionTargetRegions` includes the source/build
region or omits supported optional regional properties. Regional storage and replica-count properties
override their top-level defaults.

Image Build deliberately omits `excludeFromLatest` from every local and remote target-region object.
Use `imageVersionExcludeFromLatest` and `remoteImageVersionExcludeFromLatest` to manage the
version-level release gates instead. This avoids creating separate regional exclusions that cannot
be managed through the version-level Portal checkbox, particularly in air-gapped clouds. Remove any
legacy `imageVersionTargetRegions[].excludeFromLatest` property from parameter files; regional
exclusion inputs are no longer supported and are rejected by the input schema.

This change applies to newly published versions. It does not repair regional flags already stored on
existing versions. Inspect those versions through the target cloud's approved CLI, PowerShell, or
ARM API workflow and clear any unintended regional exclusions separately. Do not assume that omitting
the property during an update clears an existing `true` value.

However, remote-gallery topology has intentionally changed: selecting a remote gallery no longer
keeps a persistent primary-gallery replica in that gallery's region. Add the remote region explicitly
to `imageVersionTargetRegions` when both a separate remote-gallery copy and a persistent replica in
the primary gallery are required.

### Disaster Recovery

#### `remoteComputeGalleryResourceId`

- **Type:** String
- **Description:** Remote compute gallery for DR (different region). The deployment performs a second capture from the same generalized build source because Azure does not support using a CMK-encrypted Compute Gallery image version as another image version's source. The primary gallery is not replicated to the remote region unless that region is explicitly included in `imageVersionTargetRegions`. The remote gallery version includes its required source/build-region replica and its remote-region replica.
- **Example:** `/subscriptions/{sub-id}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}`

#### `remoteImageVersionExcludeFromLatest`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Version-level exclusion for the remote gallery image version. Image Build does not configure exclusions on its source/build-region or remote-region replicas.

#### `remoteImageVersionDefaultReplicaCount`

- **Type:** Integer (1-100)
- **Default:** `1`
- **Description:** Replica count for remote region

#### `remoteImageVersionStorageAccountType`

- **Type:** String
- **Default:** `Standard_LRS`
- **Allowed Values:** `Standard_LRS`, `Standard_ZRS`

### Tagging

#### `tags`

- **Type:** Object
- **Description:** Tags to apply to resources
- **Format:** Key-value pairs grouped by resource type

**Example:**

```json
{
  "Microsoft.Resources/resourceGroups": {
    "Environment": "Production",
    "CostCenter": "IT"
  },
  "Microsoft.Compute/virtualMachines": {
    "Purpose": "ImageBuild",
    "AutoShutdown": "No"
  }
}
```

## Usage Examples

### Example 1: Basic Marketplace Image

Create a Windows 11 25H2 AVD image with FSLogix and Office 365:

```bicep
targetScope = 'subscription'

module imageBuild './imageBuild.bicep' = {
  name: 'imageBuild-${utcNow('yyyyMMddHHmmss')}'
  params: {
    location: 'eastus'
    computeGalleryResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery/providers/Microsoft.Compute/galleries/gal-avd'
    subnetResourceId: '/subscriptions/{sub}/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-avd/subnets/snet-image'
    
    // Marketplace image
    mpPublisher: 'MicrosoftWindowsDesktop'
    mpOffer: 'windows-11'
    mpSku: 'win11-25h2-avd'
    
    // Customizations
    downloadLatestMicrosoftContent: true
    installFsLogix: true
    office365AppsToInstall: ['Excel', 'Outlook', 'PowerPoint', 'Word']
    installOneDrive: true
    installTeams: true
    
    // New image definition
    imageDefinitionPublisher: 'Contoso'
    imageDefinitionOffer: 'Windows11'
    imageDefinitionSku: 'AVD-24H2'
    imageDefinitionSecurityType: 'TrustedLaunch'
  }
}
```

### Example 2: Zero Trust with Custom Software

Build image with zero trust networking and custom software:

```bicep
targetScope = 'subscription'

module imageBuild './imageBuild.bicep' = {
  name: 'imageBuild-${utcNow('yyyyMMddHHmmss')}'
  params: {
    location: 'usgovvirginia'
    deploymentPrefix: 'prod'
    
    // Prerequisites
    computeGalleryResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery/providers/Microsoft.Compute/galleries/gal-avd-prod'
    artifactsContainerUri: 'https://saimgassets.blob.core.usgovcloudapi.net/artifacts/'
    userAssignedIdentityResourceId: '/subscriptions/{sub}/resourceGroups/rg-identity/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-image-builder'
    subnetResourceId: '/subscriptions/{sub}/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-avd/subnets/snet-image'
    
    // Source image
    mpPublisher: 'MicrosoftWindowsDesktop'
    mpOffer: 'windows-11'
    mpSku: 'win11-25h2-avd'
    
    // Microsoft content from storage
    downloadLatestMicrosoftContent: false
    installFsLogix: true
    applyWindowsDesktopOptimizations: true
    
    // Custom software
    customizations: [
      {
        name: 'AdobeReader'
        blobNameOrUri: 'AdobeAcrobatReaderDC.exe'
        arguments: '/sPB /rs /msi EULA_ACCEPT=YES'
      }
      {
        name: 'CompanyApp'
        blobNameOrUri: 'CompanyApp.zip'
      }
    ]
    
    // Remove bloatware
    appsToRemove: [
      'Microsoft.BingNews'
      'Microsoft.BingWeather'
      'Microsoft.XboxApp'
      'Microsoft.ZuneMusic'
      'Microsoft.ZuneVideo'
    ]
    
    // Updates
    installUpdates: true
    updateService: 'WSUS'
    wsusServer: 'https://wsus.corp.contoso.com:8531'
    
    // Logging to existing imageManagement storage account
    collectCustomizationLogs: true
    logStorageAccountResourceId: '/subscriptions/{sub}/resourceGroups/rg-image-management/providers/Microsoft.Storage/storageAccounts/stbuildlogs'
    logContainerName: 'image-customization-logs'
    
    // Use existing image definition
    imageDefinitionResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery/providers/Microsoft.Compute/galleries/gal-avd-prod/images/vmid-win11-25h2-avd'
    
    // Custom version
    imageMajorVersion: 2024
    imageMinorVersion: 12
    imagePatch: 1
    imageVersionEOLinDays: 90
  }
}
```

### Example 3: Multi-Region with DR

Replicate image to multiple regions with disaster recovery:

```bicep
targetScope = 'subscription'

module imageBuild './imageBuild.bicep' = {
  name: 'imageBuild-${utcNow('yyyyMMddHHmmss')}'
  params: {
    location: 'eastus'
    computeGalleryResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery-east/providers/Microsoft.Compute/galleries/gal-avd-east'
    subnetResourceId: '/subscriptions/{sub}/resourceGroups/rg-network-east/providers/Microsoft.Network/virtualNetworks/vnet-avd/subnets/snet-image'
    
    // Source
    mpPublisher: 'MicrosoftWindowsDesktop'
    mpOffer: 'windows-11'
    mpSku: 'win11-25h2-avd'
    
    // Customizations
    downloadLatestMicrosoftContent: true
    installFsLogix: true
    installOneDrive: true
    installTeams: true
    
    // Existing definition
    imageDefinitionResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery-east/providers/Microsoft.Compute/galleries/gal-avd-east/images/vmid-win11-avd'
    
    // Image-version defaults for the source/build region
    imageVersionDefaultReplicaCount: 3
    imageVersionDefaultStorageAccountType: 'Standard_ZRS'
    imageVersionExcludeFromLatest: false

    // Additional primary-gallery replica regions
    imageVersionTargetRegions: [
      {
        name: 'centralus'
        storageAccountType: 'Standard_LRS'
        regionalReplicaCount: 2
        diskEncryptionSetResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery-central/providers/Microsoft.Compute/diskEncryptionSets/des-avd-central'
      }
      {
        name: 'westus2'
        storageAccountType: 'Standard_LRS'
        regionalReplicaCount: 1
      }
    ]
    
    // Disaster recovery to west region
    remoteComputeGalleryResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery-west/providers/Microsoft.Compute/galleries/gal-avd-west'
    remoteDiskEncryptionSetResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery-west/providers/Microsoft.Compute/diskEncryptionSets/des-avd-west'
    remoteImageVersionStorageAccountType: 'Standard_ZRS'
    remoteImageVersionDefaultReplicaCount: 2
    remoteImageVersionExcludeFromLatest: false
  }
}
```

### Example 4: VDI Software with Unique Identifiers

Install monitoring agents that generate unique IDs:

```bicep
targetScope = 'subscription'

module imageBuild './imageBuild.bicep' = {
  name: 'imageBuild-${utcNow('yyyyMMddHHmmss')}'
  params: {
    location: 'eastus'
    computeGalleryResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery/providers/Microsoft.Compute/galleries/gal-avd'
    artifactsContainerUri: 'https://saimgassets.blob.core.windows.net/artifacts/'
    userAssignedIdentityResourceId: '/subscriptions/{sub}/resourceGroups/rg-identity/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-builder'
    subnetResourceId: '/subscriptions/{sub}/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-avd/subnets/snet-image'
    
    // Source
    mpPublisher: 'MicrosoftWindowsDesktop'
    mpOffer: 'windows-11'
    mpSku: 'win11-25h2-avd'
    
    // Standard customizations
    downloadLatestMicrosoftContent: false
    installFsLogix: true
    customizations: [
      {
        name: 'CompanyApp'
        blobNameOrUri: 'CompanyApp.msi'
        arguments: '/quiet /norestart'
      }
    ]
    
    // VDI customizations (installed last, before sysprep)
    vdiCustomizations: [
      {
        name: 'MonitoringAgent'
        blobNameOrUri: 'MonitoringAgent.msi'
        arguments: '/quiet MODE=VDI REBOOT=ReallySuppress'
      }
      {
        name: 'SecurityAgent'
        blobNameOrUri: 'SecurityAgent.zip'
        arguments: '--mode vdi --no-reboot'
      }
    ]
    
    // Use existing definition
    imageDefinitionResourceId: '/subscriptions/{sub}/resourceGroups/rg-gallery/providers/Microsoft.Compute/galleries/gal-avd/images/vmid-win11-managed'
  }
}
```

### Parameter File Examples (PowerShell / CLI)

Use the parameter file exported from the Template Spec UI with `Invoke-ImageBuilds.ps1` or
`New-AzDeployment`. The JSON files below illustrate the supported shapes and serve as fallbacks
when the Template Spec UI is unavailable.

#### Required Parameters Only

Builds a Windows 11 AVD image from marketplace with Windows Updates; creates a new image definition based on the source image publisher/offer/sku.

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "computeGalleryResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/galleries/gal_avd_image_management_use2"
        },
        "subnetResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/hosts"
        },
        "userAssignedIdentityResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai-avd-image-management-use2"
        },
        "artifactsContainerUri": {
            "value": "https://saimgassetsabc123use2.blob.core.windows.net/artifacts/"
        }
    }
}
```

#### Custom Software Installations

Builds an image with VS Code installed from the artifacts storage account.

> **Note:** The `blobNameOrUri` value is case-sensitive.

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "computeGalleryResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/galleries/gal_avd_image_management_use2"
        },
        "subnetResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/hosts"
        },
        "userAssignedIdentityResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai-avd-image-management-use2"
        },
        "artifactsContainerUri": {
            "value": "https://saimgassetsabc123use2.blob.core.windows.net/artifacts/"
        },
        "customizations": {
            "value": [
                { "name": "VSCode", "blobNameOrUri": "VSCode.zip", "arguments": "/verysilent" }
            ]
        }
    }
}
```

#### Windows Updates via WSUS

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "computeGalleryResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/galleries/gal_avd_image_management_use2"
        },
        "subnetResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/hosts"
        },
        "userAssignedIdentityResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai-avd-image-management-use2"
        },
        "artifactsContainerUri": {
            "value": "https://saimgassetsabc123use2.blob.core.windows.net/artifacts/"
        },
        "installUpdates": { "value": true },
        "updateService": { "value": "WSUS" },
        "wsusServer": { "value": "https://wsus.contoso.com:8531" }
    }
}
```

#### Multi-Region Distribution with Custom Image Definition

Creates a new named image definition and replicates the image version to multiple regions.

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "computeGalleryResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/galleries/gal_avd_image_management_use2"
        },
        "subnetResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/hosts"
        },
        "userAssignedIdentityResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai-avd-image-management-use2"
        },
        "artifactsContainerUri": {
            "value": "https://saimgassetsabc123use2.blob.core.windows.net/artifacts/"
        },
        "imageDefinitionPublisher": { "value": "Contoso" },
        "imageDefinitionOffer": { "value": "Windows11" },
        "imageDefinitionSku": { "value": "AVD-24H2-M365" },
        "installUpdates": { "value": true },
        "updateService": { "value": "MU" },
        "imageVersionTargetRegions": {
            "value": [
                { "name": "eastus2", "regionalReplicaCount": 2, "storageAccountType": "Standard_LRS" },
                { "name": "westus2", "regionalReplicaCount": 1, "storageAccountType": "Standard_LRS" }
            ]
        }
    }
}
```

## Artifact Requirements

### Supported File Types

The solution automatically detects and handles these file types:

| Extension | Execution Method | Notes |
| --- | --- | --- |
| **.exe** | Direct execution | Use silent install arguments |
| **.msi** | `msiexec /i` | Automatic MSI install |
| **.ps1** | PowerShell | Executed with parameters |
| **.bat** | Command prompt | Direct execution |
| **.zip** | Extract & execute | Finds first .ps1 in root and executes |

### Artifact Storage Structure

When using Zero Trust mode, organize artifacts in blob storage:

```text
artifacts/                          (container)
├── FSLogix/
│   └── FSLogix.zip
├── Office365/
│   └── Configure-Office365.zip
├── OneDrive/
│   └── Configure-OneDrive.zip
├── DoD-STIGs/
│   └── DoD-STIGs.zip
└── Custom/
    ├── CompanyApp.msi
    ├── CompanyApp.zip
    └── AdobeReader.exe
```

### ZIP Archive Format

ZIP files must contain PowerShell script in root:

**Correct:**

```text
CompanyApp.zip
├── Install-CompanyApp.ps1    ← Script in root
├── CompanyApp.exe
└── config.xml
```

**Incorrect:**

```text
CompanyApp.zip
└── CompanyApp/
    ├── Install-CompanyApp.ps1    ← Script in subfolder (won't be found)
    ├── CompanyApp.exe
    └── config.xml
```

## Security Considerations

### Zero Trust Implementation

**Storage Account:**

- Private endpoint or service endpoint required
- Public access disabled
- User-assigned managed identity authentication
- RBAC: "Storage Blob Data Reader" role

**Networking:**

- VM deployed to secure subnet
- Private DNS resolution for storage endpoints
- Service endpoint pinning (if used)
- No direct internet access required (except downloads)

**Identity:**

- User-assigned managed identity for storage access
- Automatic role assignments to build resource group
- No access keys stored or transmitted

### Best Practices

1. **Network Isolation**
   - Deploy VM to subnet with NSG
   - Use private endpoints for storage
   - Implement forced tunneling if required

2. **Secret Management**
   - Never store secrets in artifacts
   - Use Azure Key Vault for sensitive data
   - Pass secrets via parameters (use `protectedSettings` in ARM)

3. **Image Scanning**
   - Scan images for vulnerabilities post-build
   - Implement Microsoft Defender for Endpoint
   - Use Azure Policy for compliance

4. **Access Control**
   - RBAC on compute gallery (limit image publishing)
   - RBAC on storage account (limit artifact access)
   - Conditional access for management operations

## Logging and Troubleshooting

### Customization Logs

When `collectCustomizationLogs` is enabled:

**Log Storage:**

- Storage account created: `sa<prefix>log<uniquestring>`
- Container: `image-customization-logs`
- Retention: 7 days (lifecycle management)

**Log Files:**

```text
image-customization-logs/
├── orchestration-vm-<timestamp>.log
├── image-vm-<timestamp>.log
├── customization-<name>-stdout.log
├── customization-<name>-stderr.log
└── windows-update-<timestamp>.log
```

### Common Issues

#### Issue: VM Size Not Supported

**Symptoms:** Deployment fails with VM size not available
**Solution:**

- Check regional availability: [Azure VM Products by Region](https://azure.microsoft.com/global-infrastructure/services/?products=virtual-machines)
- Verify quota limits: Azure Portal > Subscriptions > Usage + quotas
- Use the default `Standard_D4as_v6` only when it is available and NVMe-compatible; otherwise select another size with the required capabilities.

#### Issue: NVMe Compatibility

**Symptoms:** VM fails to deploy with NVMe support
**Solution:**

- Match the VM size's advertised `DiskControllerTypes` capability and the source image's NVMe support to the selected build controller.
- See [NVMe support requirements](https://learn.microsoft.com/azure/virtual-machines/enable-nvme-remote-faqs) and the [Dasv6 specifications](https://learn.microsoft.com/azure/virtual-machines/sizes/general-purpose/dasv6-series).
- For SCSI-only sizes, explicitly set `imageDefinitionIsHigherStoragePerformanceSupported: false`; the default is now `true`.

#### Issue: Artifact Download Fails

**Symptoms:** Customization fails, logs show HTTP 403/404
**Solution:**

- Verify `artifactsContainerUri` ends with `/`
- Check blob name is correct (case-sensitive)
- Confirm managed identity has "Storage Blob Data Reader" role
- Test connectivity: `Test-NetConnection storage-account.blob.core.windows.net -Port 443`
- Check private endpoint DNS resolution

#### Issue: Windows Update Timeout

**Symptoms:** Build exceeds expected time, update installation hanging
**Solution:**

- Check WSUS server accessibility (if used)
- Verify VM has internet access (if using WU/MU)
- Review `updateService` parameter
- Consider disabling updates for troubleshooting: `installUpdates: false`

#### Issue: Sysprep Fails

**Symptoms:** Image capture fails, sysprep errors in logs  
**Solution:**

- Check the Sysprep output for the recorded BitLocker state. Windows automatic device encryption
  can encrypt a Trusted Launch build VM even when protection is suspended. Finalization
  automatically decrypts the operating system volume and requires `FullyDecrypted` before Sysprep.
- Review VDI customizations (must support sysprep)
- Check for running services (stop before sysprep)
- Avoid `/norestart` in final customizations
- Sysprep Panther logs (`setupact.log` / `setuperr.log`) are automatically captured in the **Sysprep Run Command output blob** — check the log storage account for `<imageVmName>-Sysprep-<suffix>.log`
- If the Run Command itself failed before sysprep ran (e.g. CBS reboot pending), the error is in the same output blob

### Monitoring Deployment

**Azure Portal:**

1. Navigate to Subscriptions > Deployments
2. Find deployment: `<prefix>-imageBuild-<timestamp>`
3. Review deployment status and output
4. Check nested deployments for details

**PowerShell:**

```powershell
# Get deployment status
Get-AzSubscriptionDeployment -Name "imageBuild-20241211120000"

# Get deployment operations
Get-AzSubscriptionDeploymentOperation -Name "imageBuild-20241211120000"

# Watch deployment
Get-AzSubscriptionDeployment -Name "imageBuild-20241211120000" | Select-Object -ExpandProperty ProvisioningState
```

**Azure CLI:**

```bash
# Get deployment status
az deployment sub show --name imageBuild-20241211120000

# Watch deployment
az deployment sub show --name imageBuild-20241211120000 --query properties.provisioningState
```

## Performance Optimization

### Build Time Expectations

Typical build times (D4ads_v6 VM):

| Configuration | Approximate Time |
| --- | --- |
| Base image only | 30-45 minutes |
| + FSLogix | 40-50 minutes |
| + Office 365 (5 apps) | 60-90 minutes |
| + Windows Updates | +30-60 minutes |
| + Custom software (3 apps) | +15-30 minutes |
| **Total (fully customized)** | **2-3 hours** |

### Optimization Tips

1. **VM Size**
   - Use v6 series for better performance
   - Consider D8ads_v6 for faster Office/Update installs
   - NVMe support reduces disk I/O time

2. **Storage**
   - Use Standard SSD or Premium SSD for VM disks
   - Place artifacts storage in same region
   - Consider Standard_ZRS for multi-zone resilience

3. **Updates**
   - Use WSUS in same region to reduce download time
   - Pre-download updates to artifacts storage
   - Disable updates for development builds

4. **Artifacts**
   - Package multiple files in ZIP to reduce HTTP requests
   - Pre-download Microsoft content to storage (zero trust)
   - Optimize PowerShell scripts (avoid unnecessary reboots)

5. **Parallelization**
   - Run multiple builds in parallel (separate resource groups)
   - Use separate subnets to avoid IP exhaustion

## Integration

### CI/CD Pipeline (Azure DevOps)

```yaml
trigger:
  branches:
    include:
      - main
  paths:
    include:
      - artifacts/*

variables:
  - group: avd-image-variables

stages:
  - stage: UploadArtifacts
    jobs:
      - job: Upload
        steps:
          - task: AzureCLI@2
            displayName: 'Upload artifacts to storage'
            inputs:
              azureSubscription: 'AVD-ServiceConnection'
              scriptType: 'pscore'
              scriptLocation: 'inlineScript'
              inlineScript: |
                az storage blob upload-batch `
                  --account-name $(storageAccountName) `
                  --destination artifacts `
                  --source $(Build.SourcesDirectory)/artifacts `
                  --auth-mode login

  - stage: BuildImage
    dependsOn: UploadArtifacts
    jobs:
      - job: Deploy
        steps:
          - task: AzureCLI@2
            displayName: 'Deploy image build'
            inputs:
              azureSubscription: 'AVD-ServiceConnection'
              scriptType: 'pscore'
              scriptLocation: 'inlineScript'
              inlineScript: |
                $timestamp = Get-Date -Format 'yyyyMMddHHmmss'
                az deployment sub create `
                  --location $(location) `
                  --template-file deployments/imageBuild/imageBuild.json `
                  --parameters customer/parameters/imageBuild/prod.imageBuild.parameters.json `
                  --name "imageBuild-$timestamp" `
                  --verbose
```

### GitHub Actions

```yaml
name: Build AVD Image

on:
  push:
    branches:
      - main
    paths:
      - 'artifacts/**'
  workflow_dispatch:

env:
  AZURE_SUBSCRIPTION_ID: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
  LOCATION: eastus

jobs:
  upload-artifacts:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Azure Login
        uses: azure/login@v1
        with:
          creds: ${{ secrets.AZURE_CREDENTIALS }}
      
      - name: Upload artifacts
        run: |
          az storage blob upload-batch \
            --account-name ${{ secrets.STORAGE_ACCOUNT_NAME }} \
            --destination artifacts \
            --source ./artifacts \
            --auth-mode login

  build-image:
    needs: upload-artifacts
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Azure Login
        uses: azure/login@v1
        with:
          creds: ${{ secrets.AZURE_CREDENTIALS }}
      
      - name: Deploy image build
        run: |
          TIMESTAMP=$(date +%Y%m%d%H%M%S)
          az deployment sub create \
            --location ${{ env.LOCATION }} \
            --template-file deployments/imageBuild/imageBuild.json \
            --parameters customer/parameters/imageBuild/prod.imageBuild.parameters.json \
            --name "imageBuild-$TIMESTAMP"
```

## Versioning Strategy

### Semantic Versioning

Recommended approach for production:

```text
Major.Minor.Patch
  │     │     │
  │     │     └─ Hotfixes, security patches
  │     └─────── Feature updates, new software
  └───────────── Windows version changes
```

**Examples:**

- `2024.1.0` - Windows 11 24H2, initial release
- `2024.1.1` - Same base, security patches applied
- `2024.2.0` - Same base, added new application
- `2025.1.0` - Windows 11 25H2, new major version

### Auto-Generated Versioning

Default timestamp-based versioning:

```text
yyyy.MMdd.HHmm
```

**Examples:**

- `2024.1211.1430` - Built on Dec 11, 2024 at 2:30 PM
- `2024.1215.0900` - Built on Dec 15, 2024 at 9:00 AM

### End of Life Management

Set `imageVersionEOLinDays` to mark image versions for replacement:

```bicep
params: {
  imageVersionEOLinDays: 90  // Replace in 90 days
}
```

This sets the `endOfLifeDate` property, visible in Azure Portal and queryable via API.

## Cost Optimization

### Build Resources

**During Build (2-3 hours):**

- 2x VMs: ~$0.50-1.50/hour (D4ads_v6)
- Storage transactions: ~$0.01
- Network egress: ~$0.05
- **Total per build:** ~$1.00-5.00

**Post Build (no cost):**

- Build resources automatically deleted
- Only image version storage remains

### Image Storage Costs

**Compute Gallery:**

- Image definitions: Free
- Image versions: ~$0.10/GB/month (Standard LRS)
- Replication: Additional cost per region/replica

**Example:**

- 40 GB image
- 3 regions
- 2 replicas per region
- Standard LRS

**Cost:** 40 GB × 3 regions × 2 replicas × $0.10 = **$24/month**

### Cost Reduction Tips

1. **Limit Replicas**
   - Use 1 replica for dev/test
   - Scale up replicas for production only

2. **Optimize Replication**
   - Only replicate to regions where deployed
   - Use Standard_LRS instead of Standard_ZRS

3. **Lifecycle Management**
   - Set EOL dates to deprecate old versions
   - Delete unused image versions regularly

4. **Build Optimization**
   - Use smaller VM sizes for simple builds
   - Build during off-peak hours
   - Batch multiple customizations in one build

## Additional Resources

### Documentation

- [Azure Compute Gallery Overview](https://learn.microsoft.com/azure/virtual-machines/azure-compute-gallery)
- [Azure Virtual Desktop Image Management](https://learn.microsoft.com/azure/virtual-desktop/set-up-customize-master-image)
- [FSLogix Documentation](https://learn.microsoft.com/fslogix/)
- [Windows Desktop Optimization Tool](https://github.com/The-Virtual-Desktop-Team/Windows-Desktop-Optimization-Tool) — not used by this solution; see [Why Not the Virtual Desktop Optimization Tool (VDOT)?](scripts/README.md#why-not-the-virtual-desktop-optimization-tool-vdot) for why `Optimize-AVDImage.ps1` is an in-box implementation instead.

### Related Templates

- [Update-ImageArtifacts Script Guide](../../docs/update-image-artifacts.md) - Upload artifacts to storage
- [Invoke-ImageBuilds.ps1](../Invoke-ImageBuilds.ps1) - Batch build multiple images
- [New-TemplateSpecs.ps1](../../tools/New-TemplateSpecs.ps1) - Create template specs

### Community

- [FederalAVD GitHub](https://github.com/Azure/FederalAVD)
- [Report Issues](https://github.com/Azure/FederalAVD/issues)
- [Contribute](https://github.com/Azure/FederalAVD/blob/main/CONTRIBUTING.md)

## Support

For issues, questions, or feature requests:

1. Check [Troubleshooting](#logging-and-troubleshooting) section above
2. Review [GitHub Issues](https://github.com/Azure/FederalAVD/issues)
3. Create new issue with:
   - Deployment details (region, parameters)
   - Error messages and logs
   - Expected vs actual behavior

## License

This project is licensed under the MIT License. See [LICENSE](../../LICENSE) for details.

## Authors

- FederalAVD Contributors

## Version History

- **1.0.0** - Initial release with zero trust support
- **1.1.0** - Added NVMe and hibernation support
- **1.2.0** - Multi-region replication and DR features
- **1.3.0** - VDI customizations and improved logging
