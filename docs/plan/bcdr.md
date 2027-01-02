[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Business Continuity & Disaster Recovery
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](../reference/features.md) | [**Parameters**](../reference/parameters.md) | [**Compliance**](compliance/README.md) | [**BCDR**](bcdr.md)

# Business Continuity & Disaster Recovery

## Overview

FederalAVD includes purpose-built support for multi-region disaster recovery and high availability at every layer of the AVD stack — compute, profiles, images, and control plane. These capabilities are built into the existing templates and do not require additional tooling. This guide explains each available pattern, the RTO/RPO characteristics of each, and the specific parameters and deployment sequence required to implement them.
For parameter examples, see [resiliency configuration](resiliency-configuration.md).

> **Well-Architected Reference:** See the [Azure Well-Architected Framework — Reliability](https://learn.microsoft.com/en-us/azure/well-architected/reliability/) and [Azure Virtual Desktop business continuity and disaster recovery](https://learn.microsoft.com/en-us/azure/virtual-desktop/disaster-recovery).

## At a glance

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/bcdr-two-regions-dark.png">
  <img alt="Two regions, active and standby. Users connect to the primary region; you move them to the standby region because failover is not automatic. Each region has a host pool, profile storage, and a Compute Gallery. Primary: host pool across zones, Premium zone-redundant profile storage, image built here. Standby: warm host pool with VMs off or cold host pool with no VMs yet, its own profile storage, and a copy of every image. Each build copies the image to the standby gallery. Optional Cloud Cache copies profiles both ways. OneDrive Known Folder Move keeps Desktop, Documents, and Pictures in every region." src="../images/bcdr-two-regions.png">
</picture>

This picture covers pooled host pools. For personal host pools, see [Personal Host Pool VM Backup](#personal-host-pool-vm-backup).

The picture assumes OneDrive Known Folder Move is configured and synced, and every image build targets the standby gallery with replication completed before an outage.

If the primary region fails:

1. **Hosts.** Warm standby: hosts start when users connect, or you power them on. Cold standby: deploy session hosts from the image already in the standby gallery. See [Executing Pooled Host Pool Failover](#executing-pooled-host-pool-failover).
2. **Users.** Route users to the standby region's app group. FederalAVD does not do this for you. See [Workspace Strategy](#workspace-strategy).
3. **Profiles.** With Cloud Cache, users keep their profile, except changes that had not finished copying. Without it, users get the standby region's own profile, and OneDrive Known Folder Move restores Desktop, Documents, and Pictures.
4. **Images.** Already in the standby gallery. No build or replication is needed during the outage.

---

## Intra-Region High Availability — Availability Zones

**What it protects against:** Single datacenter (zone) failure within a region.

**RTO:** Minutes for pooled host pools. Users on hosts in the failed zone are disconnected and reconnect to hosts in the other zones. Personal desktops in the failed zone stay unavailable until the zone recovers or the VM is restored.

**RPO:** Unsaved work in the disconnected sessions is lost. Profiles on zone-redundant storage are not affected.

Size the pool so the remaining zones can carry the full load if one zone is lost.

The host pool template defaults to `availability = 'AvailabilityZones'`, spreading session host VMs across all availability zones in the selected region. This is the primary resiliency mechanism for single-region deployments and provides a 99.99% SLA for compute.

```bicep
// hostpool.bicep defaults
param availability string = 'AvailabilityZones'
param availabilityZones array = []  // empty = spread across all zones
```

`'AvailabilitySets'` is available as a fallback for regions that do not support Availability Zones.

> **Note:** Availability Zones protect against zone-level faults within a region. They do not protect against full regional outages.

---

## Profile Strategy for Cross-Region Deployments

> **FSLogix is always recommended for pooled host pools.** Without FSLogix, users on pooled hosts accumulate roaming profile baggage in the local temp profile, leading to bloat, inconsistent state, and policy enforcement gaps. The question for DR is not whether to use FSLogix, but whether to replicate profiles across regions. Personal host pool VMs carry their profile state on the OS disk and typically do not require FSLogix.

### Start With OneDrive Known Folder Move

Before designing a cross-region FSLogix strategy, evaluate whether **OneDrive Known Folder Move (KFM)** is deployed or can be deployed as part of the AVD configuration. KFM silently redirects Desktop, Documents, and Pictures to OneDrive, making those folders cloud-native and continuously synchronized independent of the FSLogix profile container.

With KFM in place:

- **The files users care most about survive any regional failover automatically** — documents, desktop items, and saved work are already in OneDrive and available from any host pool in any region.
- **The FSLogix profile container's cross-region importance shrinks significantly** — it holds application state, browser cache, Outlook OST files, and registry hive. Users starting with a fresh profile on failover face a much smaller practical gap.
- **For most organizations, KFM + per-region FSLogix profiles meets recovery objectives** without the cost and performance trade-offs of Cloud Cache or additional geo-redundant profile storage.

> **Recommendation:** Deploy OneDrive KFM via Intune or Group Policy before evaluating Cloud Cache or any cross-region profile replication approach. It is the lowest-complexity, highest-impact profile resilience investment available for cloud-joined or hybrid AVD deployments.

**Reference:** [Redirect and move Windows known folders to OneDrive](https://learn.microsoft.com/en-us/onedrive/redirect-known-folders)

---

### Recommended: Per-Region Profiles (No Cross-Region Replication)

The default recommendation for cross-region DR is **independent per-region FSLogix storage with no cross-region synchronization**. Each region's host pool writes profiles to its own local storage. On a regional failover, users connecting to the secondary region get a fresh profile or the last state that was written to the secondary region's own storage.

This is preferred for most deployments because:

- **No cross-region sync cost** — Cloud Cache copies every change to the other region in the background and holds each user's sign-out until that copy catches up. Over a slow or busy cross-region link, sign-outs get longer and the remote copy can lag.
- **No IOPS downgrade** — The natural alternative to Cloud Cache for cross-region redundancy is geo-redundant storage (GRS). However, Azure Files GRS is only available on Standard (HDD-backed) accounts, which cannot meet the IOPS requirements for production-scale AVD deployments. Premium Azure Files (required for adequate IOPS) is only available with ZRS or LRS — neither of which replicates cross-region. Cloud Cache with two Premium accounts is therefore the only performant cross-region replication option, and it carries the sign-out and sync trade-offs described above.
- **Lower cost** — No secondary storage account is needed for profile data; only the compute and networking infrastructure in the secondary region.

Deploy the secondary host pool with its own FSLogix storage. Accept that users who fail over will start from an empty or per-region profile. Use OneDrive Known Folder Move (KFM) to roam Desktop/Documents/Pictures natively, reducing the practical impact of per-region profiles.

> **FSLogix storage redundancy:** Independent of cross-region DR strategy, match FSLogix storage account redundancy to compute resilience. The Portal forms select `ZoneRedundant` automatically for zonal session hosts and include the choice in exported parameters. Direct Bicep and parameter-file deployments use the minimal `LocallyRedundant` default so fewer parameters are required; set `fslogixProfileStorageRedundancy = 'ZoneRedundant'` when zonal hosts need zone-resilient profile storage. **Azure Files Premium does not support Geo-Redundant Storage (GRS) — ZRS is the highest redundancy tier available for production-grade FSLogix storage.** LRS is appropriate only for single-zone or availability set deployments. Environments aligning to [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) CP-9 (Information System Backup) should use ZRS in zone-enabled regions as the expected baseline for primary profile storage.

### When Cloud Cache Is the Right Answer

Use FSLogix Cloud Cache for cross-region scenarios only when **near-zero profile RPO is a firm requirement** — i.e., users must keep their full profile after a regional failover. Cloud Cache is the correct and supported mechanism for this; plan for the sign-out and sync trade-offs.

See [Profile High Availability — FSLogix Cloud Cache](#profile-high-availability--fslogix-cloud-cache) for configuration details.

---

## Profile High Availability — FSLogix Cloud Cache

**What it protects against:** Storage account or full region outage for user profile data, with near-zero RPO.

**RTO:** Near-zero — sessions continue without interruption during storage failure.  
**RPO:** Changes not yet copied to the other location when the failure hit. Usually small, but it grows with latency and throughput. Sign-out normally waits until every location is current.

> **Trade-off:** Sessions run from the session host's local disk, and Cloud Cache copies changes to every location in the background, so writes aren't held for the remote region. Sign-out waits until every location has the user's latest changes, so a slow cross-region link makes sign-outs longer. Measure latency and throughput to the remote storage before enabling cross-region Cloud Cache. GRS-based storage is not a viable alternative: Azure Files GRS requires Standard accounts, which do not provide sufficient IOPS for production AVD. Cloud Cache with two Premium LRS/ZRS accounts in separate regions is the only performant cross-region replication path. For a single region, zone-redundant storage is usually enough; Microsoft's FSLogix FAQ says Cloud Cache isn't required for high availability.

FSLogix Cloud Cache keeps the user's profile on the session host's local disk and copies changes to every configured location in the background, each on its own thread. If a location becomes unavailable, Cloud Cache queues changes and copies them when it returns. A location that falls behind is brought back in sync at the next sign-in. See Microsoft's [Cloud Cache overview](https://learn.microsoft.com/en-us/fslogix/concepts-fslogix-cloud-cache).

### How It Works in This Solution

The host pool template supports Cloud Cache across both Azure Files and Azure NetApp Files. The session hosts are configured automatically when the following parameters are set:

| Parameter | Purpose |
| --- | --- |
| `fslogixContainerType` | Must be `CloudCacheProfileContainer` or `CloudCacheProfileOfficeContainer` |
| `deployFSLogixStorage` and `fslogixConfigureSessionHosts` | Set to `false` and `true`, respectively, to configure hosts with pre-provisioned storage |
| `fslogixExistingLocalProfileStorageAccountResourceIds` | **Pre-provisioned** local-region Azure Files accounts |
| `fslogixExistingRemoteProfileStorageAccountResourceIds` | **Pre-provisioned** secondary-region Azure Files accounts |
| `fslogixExistingRemoteNetAppVolumeResourceIds` | **Pre-provisioned** secondary-region Azure NetApp Files volumes |

The template configures FSLogix `CCDLocations` registry keys on every session host to include local-region storage first (preferred read path), followed by remote locations. Supply existing local and remote storage when using the storage-first approach below.

Session hosts set `HealthyProvidersRequiredForRegister = 1` for Profile and Office containers, so a user can sign in only when at least one storage location is reachable.

### Prerequisites for Cross-Region Cloud Cache

1. **Create storage in both regions first** — Deploy the [FSLogix Storage add-on](../../deployments/add-ons/fslogixStorage/README.md) in each region with the same identity solution and container type as the host pools. For sharding, use the same `fslogixShardOptions` and ordered `fslogixUserGroups` throughout. For each host pool, set `deployFSLogixStorage = false`, `fslogixConfigureSessionHosts = true`, and a Cloud Cache `fslogixContainerType`; pass its region's `profileStorageAccountResourceIds` output to `fslogixExistingLocalProfileStorageAccountResourceIds` and the other region's output to `fslogixExistingRemoteProfileStorageAccountResourceIds`. For Office containers, also pass the corresponding `officeStorageAccountResourceIds` outputs through `fslogixExistingLocalOfficeStorageAccountResourceIds` and `fslogixExistingRemoteOfficeStorageAccountResourceIds`, paired in shard order. Deploy each host pool once.

2. **Network reachability** — session hosts must be able to reach the remote storage account's SMB endpoint (port 445) over your WAN fabric (ExpressRoute, VPN, or VNet peering). Azure Private Endpoints on the secondary storage account must be resolvable from the primary region.

3. **Identity solution** — More than one local Profile account (sharding) requires a directory-backed identity solution: `EntraDomainServices`, `ActiveDirectoryDomainServices`, `EntraKerberos-Hybrid`, or `EntraKerberos-CloudOnly`. Storage-key `EntraId` supports one local plus at most one remote Azure Files account, with no Object Specific Settings groups.

4. **FSLogix sizing** — ensure `fslogixSizeInMBs` is sized appropriately; Cloud Cache synchronizes the full container to all locations.

### Example Parameter Configuration

```json
{
  "fslogixContainerType": { "value": "CloudCacheProfileContainer" },
  "fslogixStorageService": { "value": "AzureFiles" },
  "deployFSLogixStorage": { "value": false },
  "fslogixConfigureSessionHosts": { "value": true },
  "fslogixExistingLocalProfileStorageAccountResourceIds": {
    "value": [
      "<local-profile-storage-account-resource-id>"
    ]
  },
  "fslogixExistingRemoteProfileStorageAccountResourceIds": {
    "value": [
      "<remote-profile-storage-account-resource-id>"
    ]
  }
}
```

> **Azure NetApp Files cross-region note:** `fslogixExistingRemoteNetAppVolumeResourceIds` allows specifying ANF volumes in a secondary region. However, cross-region ANF volume access requires Azure NetApp Files Cross-Region Replication (CRR) to be configured independently of this template. CRR creates a read-replica in the secondary region, which must then be promoted before it is writable. Consult the [ANF CRR documentation](https://learn.microsoft.com/en-us/azure/azure-netapp-files/cross-region-replication-introduction) before using this option for DR.

---

## Image Gallery Cross-Region Replication

**What it protects against:** Loss of custom image availability in a region, preventing new session host deployment from custom images.

**RTO:** Zero — images are pre-replicated. A secondary-region host pool consuming the local gallery's `latest` version has no dependency on the primary region.  
**RPO:** Zero — images are immutable point-in-time artifacts.

### Architecture

Image gallery distribution requires **two imageManagement deployments** — one per region. Each creates an independent Azure Compute Gallery. The imageBuild template creates a version in each gallery without retaining cross-region replicas in either gallery unless those regions were explicitly selected for the primary gallery.

```text
imageManagement → Primary Region Gallery (always created)
imageManagement → Secondary Region Gallery (separate deployment, prerequisite for DR)

imageBuild → builds and publishes in primary gallery
           → copies a remote-region version to the secondary gallery (via remoteComputeGalleryResourceId)
```

### Deployment Sequence

#### Step 1: Deploy imageManagement in both regions

Run the imageManagement template twice — once per region. Storage accounts and build logs storage are only needed in the build region (primary); the secondary deployment can deploy only the gallery:

Deploy each region with the [Image Management template](../solutions/image-management/deploy.md),
then upload primary-region artifacts using [Update-ImageArtifacts.ps1](../solutions/image-management/reference-artifact-script.md).
For disconnected transfers, stage required files and add `-SkipDownloadingNewSources`.

```powershell
# Primary build region
New-AzSubscriptionDeployment `
  -Name "ImageManagement-primary-$(Get-Date -Format 'yyyyMMddHHmmss')" `
  -Location '<primary-region>' `
  -TemplateFile '.\deployments\imageManagement\imageManagement.json' `
  -TemplateParameterFile '.\customer\parameters\imageManagement\<primary-prefix>.imageManagement.parameters.json'

.\deployments\Update-ImageArtifacts.ps1 -StorageAccountResourceId '<storage-account-resource-id>'

# Secondary/DR region — gallery only (disable storage to save cost)
New-AzSubscriptionDeployment `
  -Name "ImageManagement-secondary-$(Get-Date -Format 'yyyyMMddHHmmss')" `
  -Location '<secondary-region>' `
  -TemplateFile '.\deployments\imageManagement\imageManagement.json' `
  -TemplateParameterFile '.\customer\parameters\imageManagement\<secondary-prefix>.imageManagement.parameters.json'
```

Secondary region parameter file:

```json
{
  "deployArtifactsStorageAccount": { "value": false },
  "deployBuildLogsStorageAccount": { "value": false }
}
```

#### Step 2: Pass both gallery resource IDs to imageBuild

```json
{
  "computeGalleryResourceId": {
    "value": "<output: primary imageManagement computeGalleryResourceId>"
  },
  "remoteComputeGalleryResourceId": {
    "value": "<output: secondary imageManagement computeGalleryResourceId>"
  }
}
```

The template automatically derives the secondary region name from the gallery resource's `.location` property. The deployment performs a second capture from the same generalized build source because Azure does not support using a CMK-encrypted Compute Gallery image version as another image version's source. The secondary gallery version includes the required source/build-region target and the secondary-region target. The primary gallery is not replicated to the secondary region unless that region is independently selected in `imageVersionTargetRegions`.

#### Step 3: Secondary host pool references its local gallery

```json
{
  "customImageResourceId": {
    "value": "<secondaryGalleryId>/images/<imageDefinitionName>"
  }
}
```

Azure resolves `latest` from within the secondary gallery, which already has the image replicated asynchronously. The secondary host pool has no runtime dependency on the primary region.

### Customer-Managed Key Considerations

If `keyManagementGalleryImageVersions` is not `PlatformManaged`, the `diskEncryptionSetResourceId` output from each imageManagement deployment is region-specific. Use the same image-version encryption type in every regional imageManagement deployment; Azure does not allow DES types to be mixed across the image version's regions. Pass the primary output to imageBuild `diskEncryptionSetResourceId` and the **secondary region** output to `remoteDiskEncryptionSetResourceId`. For any other region explicitly listed in `imageVersionTargetRegions`, set that row's `diskEncryptionSetResourceId` to a DES in the same region with the same encryption type. Confidential VM guest-state CMK follows the same pattern with the primary, remote, and per-row Confidential VM DES parameters. Encrypted image versions can only be replicated to regions where the matching regional DES exists.

---

## Cross-Region Host Pool Deployment

**What it protects against:** Full regional outage of the primary AVD host pool.

**RTO:**

- **Warm standby** (VMs pre-deployed, powered off): Minutes — power on VMs and ensure users can reach the secondary workspace.
- **Cold standby** (no VMs pre-deployed): Hours — must deploy session hosts before users can connect.

**RPO:** Near zero for profiles with cross-region Cloud Cache: only changes that had not finished copying. Without Cloud Cache, users get the standby region's own profiles. Zero for images (pre-replicated).

Actual profile RPO depends on provider health and replication lag; validate it in your environment.

### Naming Consistency — The Key to Cross-Region Deployments

The `identifier` drives host-pool resource naming; include the index in it because the separate `index` parameter is deprecated. With default naming, the same identifier and different regional locations produce names that align logically but do not conflict. The example assumes each control plane and its session hosts use the region shown:

```text
Primary:   identifier=finance-01, location=usgovvirginia
  → rg-avd-finance-01-hosts-va
  → rg-avd-finance-01-storage-va
  → rg-avd-control-plane-va / vdpool-avd-finance-01-va

Secondary: identifier=finance-01, location=usgovtexas
  → rg-avd-finance-01-hosts-tx
  → rg-avd-finance-01-storage-tx
  → rg-avd-control-plane-tx / vdpool-avd-finance-01-tx
```

New shared Key Vault and FSLogix Azure Files Recovery Services vault resources use each region's operations resource group, `rg-avd-operations-{loc}` by default. Reused resources can be elsewhere. A newly created personal VM Recovery Services vault instead belongs to that host pool's hosts resource group.

### Workspace Strategy

You have two options for the AVD workspace (feed):

**Option A — Shared workspace (primary region workspace aggregates both):**  
When deploying the secondary host pool, pass the primary workspace resource ID as `existingFeedWorkspaceResourceId`. The secondary app group is added to the existing workspace's `applicationGroupReferences` without overwriting existing entries.

```json
{
  "existingFeedWorkspaceResourceId": {
    "value": "<primary region workspace resource ID>"
  }
}
```

> **Important:** When adding a host pool to an existing workspace, always set `existingFeedWorkspaceResourceId`. Without it, the deployment creates the workspace by name. If a workspace with that name already exists in the same subscription and resource group, its existing app groups can be removed from the feed.

**Option B — Independent workspaces per region:**  
Deploy the secondary region with its own workspace: leave `existingFeedWorkspaceResourceId` empty and make sure the workspace name differs from the primary's (see the note above). Users are routed to the correct workspace via conditional access, identity provider, or manual workspace assignment. This provides full workspace-level isolation between regions.

### Standby Mode Options

**Warm standby — Start VM on Connect:**  
Set `startVMOnConnect = true` in the secondary host pool. Deallocated VMs start on demand when a user connects after a failover event. Ongoing cost is storage only (no compute for deallocated VMs).

**Cold standby — deploy session hosts on demand:**

Do not pre-deploy session hosts. In a failover event, deploy session hosts in the secondary region from the pre-replicated image. Plan for an RTO of hours.

### Deployment Checklist for Secondary Region

- [ ] imageManagement deployed in secondary region (gallery pre-created)
- [ ] imageBuild referencing `remoteComputeGalleryResourceId` = secondary gallery
- [ ] Secondary-region networking deployed (VNet, subnets, DNS, ExpressRoute/VPN to primary)
- [ ] Domain connectivity available in secondary region (if ActiveDirectoryDomainServices/EntraDomainServices)
- [ ] FSLogix secondary storage pre-provisioned (if Cloud Cache)
- [ ] Host pool deployed with the intended `identifier`, secondary subnet, and `existingFeedWorkspaceResourceId` set when sharing a workspace
- [ ] `customImageResourceId` pointing to secondary gallery

### Executing Pooled Host Pool Failover

When a regional outage occurs, the steps depend on which standby mode was chosen. In all cases, the prerequisite checklist above must have been completed beforehand — you cannot improvise the image replication or networking during an active outage.

#### Step 1 — Confirm image availability in the secondary gallery

Before deploying session hosts, verify that the intended image version is present and fully replicated in the secondary region's Azure Compute Gallery. You need the resource ID of the image version in the **secondary** gallery, not the primary.

If the last replication run completed successfully before the outage, the image is available. If the most recent version was not yet replicated, use the most recent available version in the secondary gallery. Do not attempt to trigger a new imageBuild run while the primary region is unavailable.

To list available image versions in the secondary gallery:

```powershell
# List replicated image versions in the secondary gallery
Get-AzGalleryImageVersion `
  -ResourceGroupName <secondary imageManagement resource group> `
  -GalleryName <secondary gallery name> `
  -GalleryImageDefinitionName <image definition name>
```

Note the `id` of the version you will use. If `keyManagementGalleryImageVersions` is `CustomerManaged`, use the secondary region's Disk Encryption Set resource ID, not the primary's.

#### Step 2 — Warm standby: scale up existing session hosts

If session hosts were pre-deployed in the secondary region (warm standby with `startVMOnConnect = true`), they start automatically on user connection. No deployment action is required. Verify that:

- The secondary host pool is registered in the workspace users are being directed to (see [Workspace Strategy](#workspace-strategy))
- The secondary host pool has enough session hosts for the expected failover load, and any scaling-plan capacity thresholds are appropriate

#### Step 3 — Cold standby: deploy session hosts from pre-replicated image

If no session hosts are pre-deployed, use **`deployments/add-ons/sessionHosts/`** to add session hosts to the secondary host pool. This avoids re-running the full hostpool template (which would touch control plane resources and workspace registration). The session hosts add-on takes the existing host pool resource ID and deploys only the VMs:

```powershell
# From the repo root — deploy session hosts into the secondary host pool

# Edit or create a parameter file targeting the secondary region:
#   - hostPoolResourceId: resource ID of the secondary host pool
#   - imageReference: object with id set to the secondary gallery image version (Step 1)
#   - sessionHostNamePrefix, sessionHostIndex, and sessionHostCount: host naming and count
#   - subnetResourceId: secondary region subnet resource ID

New-AzResourceGroupDeployment `
  -ResourceGroupName '<secondary-hosts-resource-group>' `
  -TemplateFile '.\deployments\add-ons\sessionHosts\main.json' `
  -TemplateParameterFile '.\customer\parameters\<session-host-parameters>.json'
```

Alternatively, if Session Host Replacer was set up in the secondary region with the secondary gallery image and a `targetSessionHostCount` above `0`, trigger a run. The default `0` keeps the current host count, which is zero in an empty pool.

#### Step 4 — Verify user routing

Ensure users are being directed to the secondary workspace or host pool. This solution does not automate DNS failover or workspace switching — user routing must be handled through:

- **Conditional access policies** that assign users to the secondary workspace's application group
- **Manual workspace assignment** (update users' feed URL or re-subscribe to the secondary workspace)
- **Shared workspace** if the secondary app group was registered to the shared primary workspace (Option A above)

#### Post-failover: image replication catchup

When the primary region recovers, resume normal imageBuild runs with `remoteComputeGalleryResourceId` pointing to the secondary gallery. The next successful build will replicate the latest image to the secondary region, keeping the secondary gallery current for the next DR event or for failing back.

---

## Personal Host Pool VM Backup

**What it protects against:** Accidental deletion, data corruption, or OS-level failure on personal (dedicated) session host VMs. With geo-redundant vaults, also enables cross-region restore for personal VMs.

**RTO:** Hours — manual restore process.  
**RPO:** Up to one day (daily backup). `backupRetentionDays` (default 30) sets how far back you can restore, not the RPO. With cross-region restore, secondary-region recovery points can be up to 12 hours behind the primary, so plan for up to about 36 hours of lost changes in a regional outage.

These planning estimates assume backups and replication are operating successfully.

Personal host pool VMs are backed up to an Azure Recovery Services Vault when `recoveryServices = true`. A newly created vault is deployed to the **host pool's own hosts resource group** (`rg-avd-{identifier}-hosts-{loc}` by default). Alternatively, supply `existingVmBackupVaultResourceId` to reuse an existing vault.

```bicep
param recoveryServices bool = false
@allowed(['LocallyRedundant', 'ZoneRedundant', 'GeoRedundant'])
param recoveryServicesVaultStorageRedundancy string = 'LocallyRedundant'
@minValue(1)
@maxValue(365)
param backupRetentionDays int = 30                        // daily retention window
param existingVmBackupVaultResourceId string = '' // omit to create a new vault
```

For personal host pools:

- For a newly created vault, `recoveryServicesVaultStorageRedundancy = 'GeoRedundant'` enables Cross-Region Restore (CRR) automatically; no separate CRR parameter is needed. This allows VM recovery in the paired region if the primary region is unavailable. If reusing an existing vault, verify its redundancy and CRR configuration with its owner; this deployment does not configure them. In environments aligned to [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) CP-6 (Alternate Storage Site) and CP-7 (Alternate Processing Site), GRS is the recommended configuration — backup data physically resides at an alternate facility and can be restored there within an acceptable RTO.
- `ZoneRedundant` protects backup data against a zone-level failure within the region. Use it when cross-region restore is not required.
- `LocallyRedundant` is the default and is appropriate when cross-region recovery of backup data is not a requirement and the host pool is already zone-redundant.

### Performing a Cross-Region Restore

When a regional outage requires recovering personal VMs into the paired region, the process is entirely manual through the Azure Portal or Azure CLI. There is no automated failover. At a high level:

1. **Navigate to the vault** in the Azure Portal — a newly created vault is in the primary region's hosts resource group (`rg-avd-{identifier}-hosts-{loc}` by default); a reused vault is at the supplied resource ID. Even if the primary region is unavailable, the vault's geo-redundant data is accessible from the portal.
2. **Switch to Secondary Region view** — in the vault's **Backup Items** blade, use the **Secondary Region** toggle. This shows backup items replicated to the paired region. The toggle is not visible by default; you must explicitly select it.
3. **Select the VM and trigger restore** — choose the VM, select **Restore VM**, then choose **Cross Region Restore**. Select a recovery point (it can be up to 12 hours behind the primary).
4. **Specify target resources in the secondary region** — provide a target resource group, target virtual network, and subnet. These must already exist in the secondary region (pre-provisioned as part of your DR runbook; this solution's networking template can be pre-deployed there).
5. **Wait for restore to complete** — the restored VM is created in the secondary region as a standalone VM, not automatically enrolled in a host pool. After the restore completes, re-add it to the secondary region's AVD host pool.

For the full procedure including CLI and PowerShell options, see [Restore Azure VM data in Azure portal — Cross Region Restore](https://learn.microsoft.com/en-us/azure/backup/backup-azure-arm-restore-vms#cross-region-restore).

Customer-managed key (CMK) encryption is supported for the vault via `keyManagementRecoveryServicesVault`. The vault always uses its system-assigned identity for CMK access — this avoids an extra user-assigned identity resource and is also required by Azure when the vault has a private endpoint. CMK and private endpoints can be enabled simultaneously — Azure Backup accesses the encryption Key Vault via the `AzureServices` trusted service bypass even when public network access on the Key Vault is disabled.

---

## FSLogix Share Backup (Pooled Host Pools)

This applies to Azure Files storage deployed by the host pool (`deployFSLogixStorage = true`). To turn on backup:

- **Standard pools:** `recoveryServices = true`.
- **Automated pools:** `enableFSLogixBackup = true`, or supply `existingFilesBackupVaultResourceId`.
- **To use a shared vault:** deploy AVD Shared Services with `deployFSLogixBackupVault = true`, then pass its `fslogixBackupVaultResourceId` output to `existingFilesBackupVaultResourceId` and its `fslogixBackupPolicyName` output to `existingFilesBackupPolicyName` on each pooled host pool. Standard pools still need `recoveryServices = true`.

The host pool registers its new shares with the vault and does not change the shared policy. If no vault is supplied, the host pool creates one in that region's operations resource group. The vault must be in the same region as the storage and session hosts, even when the AVD control plane is elsewhere.

**Why CMK is not applied to this vault (SC-28 rationale):** Azure Files snapshots are stored in the storage account itself — no user data, CUI, or profile content is transmitted to or stored in the vault. This vault holds only backup scheduling metadata (policy assignments, protection container registrations, job history). For actual FSLogix profile data, use the storage account's own encryption, controlled by `keyManagementStorage`, as evidence for SC-28 (Protection of Information at Rest). Applying CMK to this metadata-only vault would provide no incremental SC-28 protection for user data and is therefore not implemented. **SSP language:** *"The shared Azure Recovery Services vault used for FSLogix Azure Files snapshot scheduling contains no user data or CUI. Snapshot data at rest is protected by the storage account encryption key (`keyManagementStorage`), addressing SC-28 at the data-bearing resource. CMK on the scheduling vault is not required and provides no additional protection."*

Vault storage redundancy is hardcoded to `LocallyRedundant` (snapshot data stays in the storage account regardless). The `backupRetentionDays` parameter controls snapshot retention, with a maximum of 200 days for the current snapshot-tier Azure Files policy. Soft-delete retention for FSLogix file shares is controlled separately by `fslogixSoftDeleteRetentionDays` (default: 14 days). Snapshot retention does not extend the soft-delete window for recovering an accidentally deleted share. For cross-region profile resilience on pooled host pools, see [Profile Strategy for Cross-Region Deployments](#profile-strategy-for-cross-region-deployments).

---

## Session Host Replacer — Image Rollback

**What it protects against:** Bad image deployment to the fleet. Not a regional outage mitigation.

**RTO:** Minutes — power on retained old session hosts.  
**RPO:** Not applicable — user profile data is unaffected by session host replacement.

When Session Host Replacer uses `replacementMode = 'SideBySide'` with `enableShutdownRetention = true`, replaced
(old-image) session hosts are powered off but retained for a configurable period (1-7 days) rather
than deleted. If a new image is discovered to have issues, initiate rollback with the guarded
[`Invoke-SessionHostRollback.ps1`](../../deployments/add-ons/sessionHostReplacer/tools/Invoke-SessionHostRollback.ps1)
operator script. With one confirmation it stops SHR, starts the selected retained generation
concurrently, waits for AVD health, restores service, drains/excludes bad-image hosts, pins this
pool to the restored image, and restarts SHR. It does not delete VMs or sign out existing sessions.
Validate user access and remove drained bad-image hosts later through the approved process.

After publishing a corrected higher version or excluding the bad version, run the same command
with `-ResumeLatest` to remove the pool-local pin and resume normal image selection. For unsafe
unfinished work, `-RestoreOnly` provides emergency restoration while leaving SHR stopped.
See the [rollback quick start](../add-ons/session-host-replacer/operate.md#roll-back-to-shutdown-retention-hosts).

The **Ringed Rollout** setting (0-30 day delay based on image publication time) stages image
adoption, but does not enforce approval. Validate the exact excluded candidate in a dedicated pilot
pool with `includeExcludedImageVersions=true`; upgraded production SHR must keep this option false.
Clear the candidate's exclusion only after approval, using production holds for per-pool sequencing.
See the
[Monthly Image Operations operator's guide](../operate/monthly-image-release.md) for the release gate.

See [Session Host Replacer documentation](../add-ons/session-host-replacer/README.md) for configuration details.

---

## RTO/RPO Reference

| Pattern | RTO | RPO | Action on Failure | Prerequisites |
| --- | --- | --- | --- | --- |
| **Availability Zones** | Minutes (pooled) | Unsaved session work | Users reconnect to hosts in other zones | Default (`availability = 'AvailabilityZones'`) |
| **FSLogix Cloud Cache** | ~0 for a storage failure | Unsynced changes only | None | Remote storage pre-provisioned; network path to secondary storage |
| **Image Gallery replication** | 0 | 0 | None (pre-replicated) | Secondary imageManagement deployed; `remoteComputeGalleryResourceId` set in imageBuild |
| **Warm standby host pool** | Minutes | Depends on profile strategy | Power on VMs or wait for Start VM on Connect | Secondary host pool pre-deployed with deallocated VMs |
| **Cold standby host pool** | Hours | Depends on profile strategy | Deploy session hosts from pre-replicated image | Secondary host pool infra deployed; no VMs |
| **Azure Backup — personal VMs (LRS/ZRS)** | Hours | Last backup point | Manual restore in Azure portal | `recoveryServices = true` |
| **Azure Backup — personal VMs (GRS + CRR)** | Hours | Last backup point | Manual cross-region restore in Azure portal | `recoveryServices = true`; a new vault uses `recoveryServicesVaultStorageRedundancy = 'GeoRedundant'` and enables CRR automatically; verify CRR on a reused vault |
| **FSLogix share backup (pooled)** | Hours | Last backup point | Manual restore | Azure Files deployed by the host pool, plus a Recovery Services vault. See [FSLogix Share Backup](#fslogix-share-backup-pooled-host-pools). |
| **Session Host Replacer rollback** | Minutes | N/A | Power on retained hosts | `replacementMode = 'SideBySide'`, `enableShutdownRetention = true`; within `shutdownRetentionDays` |

---

## Known Gaps and Limitations

### Secondary Gallery Deployment Is Not Automated

The imageManagement template does not deploy a remote gallery — it must be deployed explicitly in each DR region. The automation pipeline in [automation-guide.md](../operate/automation-pipelines.md) shows a single-region flow. For multi-region deployments, run the imageManagement deployment step once per target region before running imageBuild with `remoteComputeGalleryResourceId`.

### Azure NetApp Files Cross-Region Replication

`fslogixExistingRemoteNetAppVolumeResourceIds` accepts secondary-region ANF volumes, but Azure NetApp Files Cross-Region Replication must be configured separately outside of this template. CRR volumes in the secondary region are read-only until promoted. You must promote the secondary ANF volume before it can serve as a writable Cloud Cache target. Consult the [ANF Cross-Region Replication documentation](https://learn.microsoft.com/en-us/azure/azure-netapp-files/cross-region-replication-introduction) before implementing this option.

### EntraId Identity Solution Supports One Local and One Remote Account

Storage-key `EntraId` supports Cloud Cache with one local Azure Files Profile account and at most one remote Azure Files Profile account. The host-pool template truncates additional local and remote arrays for this identity, and both initializer copies require one local account, at most one remote account, and no Object Specific Settings groups. Use `EntraKerberos-CloudOnly`, `EntraKerberos-Hybrid`, `EntraDomainServices`, or `ActiveDirectoryDomainServices` for directory-backed, higher-account-count layouts.

### Backup Schedule Is Not Parameterized

Personal host-pool deployments create their VM backup policy when `recoveryServices = true`.
For shared FSLogix backup, AVD Shared Services or the FSLogix Storage add-on can create the Azure
Files policy, including `fslogixBackupRetentionDays` and `fslogixBackupTimeZone`. The add-on also
supports a dedicated vault in its storage resource group. The daily schedule runs at 23:00 in the
selected time zone. If you require custom backup windows or intraday snapshots, configure an
additional policy after deployment.

All FederalAVD FSLogix backup enrollment excludes `office-containers`; profile shares are protected
on every shard. Office shares remain available for normal use and Cloud Cache replication.
If Office shares were protected before this exclusion, stop protection through the approved operator
process. Incremental ARM deployments do not stop existing protection or delete recovery points.

### FSLogix Office Container Cross-Region

`CloudCacheProfileOfficeContainer` replicates both profile and Office containers across all Cloud Cache locations. Office containers (Teams cache, Outlook OST) are significantly larger than profile containers. Ensure sufficient storage quota and network bandwidth in the secondary region for the full container set before enabling this option.

### No Automated Failover Routing

FederalAVD does not include automated DNS failover or user re-routing logic. When a failover event occurs, users must be directed to the secondary workspace (if using separate workspaces) or they must select the secondary region's application group manually (if using a shared workspace with both regions' app groups registered). Automate user routing decisions through your identity provider's conditional access policies or workspace assignment tooling.

### Azure Site Recovery (ASR) Is Not Implemented

This solution does not deploy Azure Site Recovery replication for personal host pool VMs. ASR provides continuous VM replication to a secondary region with RPO in minutes and RTO in minutes-to-hours, and is the mechanism that satisfies the built-in Azure Policy **"Audit virtual machines without disaster recovery configured"** (policy ID `0015ea4d-51ff-4ce3-8d8c-f3f8f0179a56`). That policy checks for `Microsoft.Resources/links: ASR-Protect-*`, which is only created by ASR — Azure Backup with GRS+CRR does not create this link and will not satisfy the policy check.

For most AVD personal desktop deployments, Azure Backup with GRS + CRR provides adequate DR capability when the Contingency Plan (CP-2) documents an RPO of hours rather than minutes. The two approaches differ:

| | **Azure Backup + GRS + CRR** | **Azure Site Recovery** |
| --- | --- | --- |
| RPO | Hours (last backup point) | Minutes (continuous replication) |
| RTO | Hours (restore + reconfigure) | Minutes to hours (failover) |
| VM state on recovery | Point-in-time snapshot | Near-current replica |
| CP-7 planning | Use when the contingency plan accepts an RPO of hours | Consider for tighter RPO/RTO requirements |
| Azure Policy DR audit | Flagged (exemption required) | Passes |
| Incremental ongoing cost | None beyond GRS storage (restore charges on DR event only) | Higher (replication compute + storage) |

If your organization's Contingency Plan requires sub-hour RPO/RTO for personal desktop VMs, or if your ISSO/AO will not accept a policy exemption, ASR support would need to be added to this solution. For the majority of government AVD deployments where user data is cloud-synced (OneDrive KFM, SharePoint), Azure Backup + GRS + CRR with a documented policy exemption is the appropriate and cost-effective choice.

Document the selected approach and formally accept the resulting policy finding in your SSP. See [docs/plan/compliance/README.md](compliance/README.md) for the CP-7 control mapping and exemption guidance.
