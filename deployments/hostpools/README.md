# AVD Host Pool Deployment Template

FSLogix `ShardOSS` requires supported AD-domain-joined session hosts. Current
`EntraKerberos-Hybrid` describes synchronized users on Entra-only joined hosts; use `ShardPerms`,
not OSS. Entra Domain Services OSS is eligible in the forms and backend but is untested in a live deployment.
Cloud Cache with `ShardPerms` is rejected; use `None` or supported OSS configuration instead.
Portal and parameter-file eligibility match.

The standard host-pool implementation automatically uses per-share Azure RBAC for Entra Kerberos
group restrictions. For `EntraKerberos-Hybrid`, the temporary deployment VM does not resolve AD
group SIDs and does not require domain-controller line-of-sight or lookup credentials. Domain-backed
identities continue to resolve group names and apply NTFS group ACLs.

See [the OSS identity boundary](../../docs/reference/features.md#object-specific-settings-and-session-host-identity).

> **📖 User Guide:** For deployment instructions and step-by-step guidance, see the [Host Pool Deployment Guide](../../docs/solutions/host-pools/README.md)
>
> **Script Reference:** See [Standard Host Pool PowerShell Scripts](scripts/README.md) for
> solution-owned scripts and links to the shared script reference.
>
> **First deployment:** Use the Host Pool Template Spec portal form. On **Review + create**, select
> **Create**, then download the generated template and parameters after submission. Use the
> PowerShell and parameter examples below for subsequent deployments, or as a fallback when the
> Template Spec UI is unavailable.

This template uses Azure Virtual Desktop **standard management**. You own session-host creation,
registration, update, and replacement. Compare it with the Commercial-only
[automated host pool](../automatedHostPools/README.md) before deployment; the management approach
can't be changed later. See the [management decision guide](../../docs/plan/host-pool-types.md).

## Overview

`hostpool.bicep` is the standard host-pool entry orchestrator. It calls AVD Shared Services and
then directly composes the pool-specific control plane, FSLogix, session-host, security, backup,
and monitoring modules. The published entry template is `deployments/hostpools/hostpool.json`.

The orchestrator deploys a complete Azure Virtual Desktop (AVD) environment including host pools,
session hosts, storage, monitoring, security, and operational automation. It supports multiple
identity scenarios, Zero Trust architecture, and air-gapped cloud environments.

New workspaces use shared, region-level naming by default. The dedicated
[AVD Standard PoC](../hostpoolPoc/README.md) entry template separately composes the same lower-level
workspace, control-plane, storage, and session-host modules with host-pool-specific naming and a
fixed evaluation posture. The production orchestrator creates a shared workspace or selects one
with `existingFeedWorkspaceResourceId`. It appends only its application-group reference and
preserves the workspace's other references and properties. Shared Services manages an existing
workspace's public access and feed/global Private Link only when those options are explicitly
selected; otherwise those settings are preserved.

The dedicated PoC orchestrator creates its VNet, private subnet, NSG, NAT Gateway, Standard public
IP, and persistent AVD resources in one consolidated resource group. The production host-pool
template retains its normal separate resource-group model. When the deployment-helper VM is
required, its temporary resource group remains separate because the deployment removes that entire
resource group during cleanup. Entra ID cloud-only Azure Files deployments that use
storage-account-key authentication skip the helper and NTFS ACL step.

The Standard PoC is a disposable demonstration environment and intentionally omits production
capacity, availability, scaling, backup, private connectivity, encryption, and operational design
choices. Tear it down after the demonstration or first-step validation. Do not expand, harden,
reuse, or promote it into a pilot or production environment. Start a new pilot or production
deployment with the complete form and production parameters.

> **Shared workspace deployment concurrency:** Deploy host pools that register application groups
> to the same workspace serially. Registration is a read-modify-write update of the workspace
> application-group reference list, so concurrent deployments can overwrite one another.

## FSLogix SKU availability in the Portal

Both the standard and automated host-pool Portal forms use the same Azure Files SKU availability
checks for newly deployed FSLogix storage. The checks use the session-host subscription and region,
not the AVD control-plane region. Available SKUs must match the account kind, tier, billing model,
and redundancy. Location restrictions covering the host region, or restrictions without location
values, block the SKU. Office checks resolve inherited Profile tier, billing, and redundancy first.

Redundancy selectors show only available choices. Zonal hosts default to ZRS when available;
otherwise an available SKU is selected. Invalid Office inheritance requires an explicit choice.
Loading, empty, or failed inventory cannot silently switch billing to Legacy; required selectors
and existing quota-field validation block submission.

Existing storage and Azure NetApp Files bypass these Azure Files SKU checks. Personal host pools,
available only in the standard solution, also bypass these checks.

This is a Portal preflight check, not a capacity reservation or deployment guarantee. Scripted
deployments must verify availability separately.

See also: [Automated host-pool SKU availability](../automatedHostPools/README.md#fslogix-sku-availability-in-the-portal).

## Desktop and application-group friendly names

When `desktopFriendlyName` is supplied, the standard deployment uses it for both
the desktop application group's friendly name and the published `SessionDesktop`
friendly name, matching the automated host-pool behavior. This does not change
the application group's Azure resource name or ID. An empty value leaves the
application-group friendly name unset and skips the desktop-name update.

## Deployment VM domain join

When a temporary helper is required, **Operations and Monitoring > Deployment Virtual Machine**
offers **Domain join deployment VM** immediately after the size selector. It is unchecked by
default and appears only for AD DS and Microsoft Entra Domain Services when domain join is optional.
When deploying Azure NetApp Files storage, the form hides the checkbox and submits `true` because
the helper must domain join. The equivalent parameter,
`domainJoinDeploymentVirtualMachine`, defaults to `false`; it does not create an otherwise
unnecessary helper. An explicit opt-in requires a helper, domain name, and the existing manual
domain credentials or credentials Key Vault. No new credential fields or secret names are used.
The helper uses the same local administrator username and password as the
session hosts, from the selected manual inputs or credentials Key Vault.

The helper reuses `vmOUPath`. Azure NetApp Files retains its existing automatic helper domain join
for parameter-file deployments as well. Ensure domain-controller connectivity and DNS resolution,
and verify the OU's policies are compatible with the temporary Windows Server helper and its
Run Commands. Azure cleanup does not delete the AD computer account; include it in the approved
directory cleanup process.

## Purpose

Deploy production-ready AVD environments with:

- **Shared Services** - Workspace, feed/global Private Link, monitoring, Key Vaults, and shared
  FSLogix backup resources
- **Host-Pool Core** - Host pool, application group, pool connection endpoint, scaling, storage,
  encryption consumers, and session hosts
- **Session Hosts** - Virtual machines with AVD agents and customizations
- **Storage** - FSLogix profile storage with RBAC or Kerberos authentication
- **Monitoring** - Log Analytics, Azure Monitor, AVD Insights, diagnostic settings
- **Security** - Private endpoints, managed identities, encryption, Key Vault integration
- **Automation** - Auto-increase premium file share quota, session host lifecycle management
- **Networking** - Virtual network integration, private endpoints, NSG configurations

## Architecture

### Resource Deployments

The entry orchestrator deploys resources across multiple resource groups. Shared Services owns the
shared-resource groups and the host-pool-specific modules own the pool-specific groups:

```text
Subscription
├── Control Plane Resource Group
│   ├── Host Pool
│   ├── Desktop Application Group
│   ├── Scaling Plan (optional)
│   └── Private Endpoint (Host Pool connection, optional)
├── Shared AVD Control Plane Resource Group
│   ├── Workspace
│   └── Private Endpoint (Workspace feed, optional)
├── Global Feed Resource Group (optional)
│   ├── Global-feed Workspace
│   └── Private Endpoint (Global feed)
├── Session Hosts Resource Group
│   ├── Virtual Machines
│   ├── Network Interface Cards
│   ├── OS Disks
│   ├── Availability Set (optional)
│   ├── Disk Encryption Set (optional, Customer Managed Keys)
│   ├── Disk Access (optional, Personal host pool with private endpoints)
│   ├── Private Endpoint (Disk Access, optional)
│   ├── Recovery Services Vault (optional, Personal host pool VM backup)
│   ├── VM Backup Policy (optional, Personal host pool VM backup)
│   └── Private Endpoint (Recovery Services Vault, optional)
├── Operations Resource Group
│   ├── Key Vaults (secrets, encryption)
│   ├── Private Endpoints (Key Vaults, optional)
│   ├── Recovery Services Vault (optional, Shared Services-owned pooled FSLogix backup)
│   ├── File Share Backup Policy (optional, Shared Services-owned pooled FSLogix backup)
│   ├── Backup Protection Items (Storage Accounts / File Shares, optional)
│   └── Private Endpoint (Recovery Services Vault, optional)
├── Storage Resource Group
│   ├── Azure NetApp Files Account (optional)
│   ├── Capacity Pool (optional)
│   ├── Volumes (optional)
│   ├── Storage Account(s) for FSLogix profiles
│   ├── Azure Files Shares
│   ├── Private Endpoint(s) (Storage, optional)
│   └── RBAC Assignments or Kerberos Configuration
└── Monitoring Resource Group (optional)
    ├── Log Analytics Workspace
    ├── Data Collection Rules (AVD Insights — session host logs and performance counters)
    └── Data Collection Endpoint
```

## Key Features

### Identity Solutions

| Solution | Description | Domain Join | User Accounts |
| --- | --- | --- | --- |
| **ActiveDirectoryDomainServices** | Traditional AD DS | AD DS | AD DS |
| **EntraDomainServices** | Azure AD DS | Azure AD DS | Azure AD or AD DS |
| **EntraKerberos-Hybrid** | Hybrid Entra ID with Kerberos | Entra ID | AD DS (synced) |
| **EntraKerberos-CloudOnly** | Cloud-only Entra with Kerberos | Entra ID | Entra ID |
| **EntraId** | Pure cloud Entra join | Entra ID | Entra ID |

### Storage Solutions

- **Azure Files** - SMB shares for FSLogix profiles
- **Azure NetApp Files** - High-performance NFS/SMB for large deployments (1000+ users)
- **Authentication:** RBAC, Kerberos, or AD DS integration
- **Encryption:** At-rest encryption with customer-managed keys (optional)
- **Private Endpoints:** Zero Trust network isolation

### Session Host Customizations

- **Custom Script Extension** - Run PowerShell scripts during deployment
- **Custom Image** - Deploy from Azure Compute Gallery
- **Marketplace Image** - Deploy from Azure Marketplace
- **Trusted Launch** - Enhanced security with vTPM and Secure Boot
- **Confidential VMs** - Hardware-based isolation and encryption
- **Hibernation** - Fast startup for persistent VDI

### Monitoring & Operations

- **Azure Monitor** - AVD Insights data collection rules, performance counters, Windows Event logs
- **Data Collection Rules** - Centralized log collection configuration
- **Storage Quota Automation** - Auto-increase Azure Files quota when threshold reached
- **Session Host Replacer** - Automated session host lifecycle management (add-on)

### Security Features

- **Private Endpoints** - Storage, Key Vault, Workspace, Automation Account
- **Customer-Managed Keys** - Disk encryption, storage encryption
- **Recovery Services CMK** - When CMK is enabled for Recovery Services vault creation the vault uses its own **System-Assigned Identity (SAI)**. The encryption key is host-pool-scoped (name: `{hpBaseName}-encryption-key-rsv`) — each personal host pool's vault has its own dedicated key, consistent with VM disk and storage key treatment. No user-assigned identity is created for RSV.
- **Managed Identities** - No stored credentials for Azure service access
- **Key Vault Integration** - Secrets management for credentials
- **Disk Encryption Sets** - Centralized key management for VM disks

## Prerequisites

### Required Information

1. **Identity Configuration**
   - Identity solution choice (Entra ID, AD DS, hybrid)
   - Domain name and OU path (if using domain services)
   - Domain join credentials (if using domain services)

2. **Networking**
   - Virtual network resource ID
   - Subnet resource ID for session hosts
   - Private endpoint subnet (for Zero Trust)

3. **Compute**
   - VM size (e.g., `Standard_D4ads_v6`)
   - VM count
   - Availability zone preferences

4. **Storage**
   - Storage solution (Azure Files or Azure NetApp Files)
   - Storage account SKU (if Azure Files)
   - ANF service level (if Azure NetApp Files)

### Optional Prerequisites

- **Custom Image Resource ID** (for custom images)
- **Log Analytics Workspace** (for existing monitoring)
- **Key Vault** (for customer-managed keys)
- **Private DNS Zones** (for private endpoints)

## Parameters

### Core Deployment Settings

#### `identifier`

- **Type:** String (max 16 chars)
- **Required:** Yes
- **Description:** Persona identifier for host pool naming
- **Example:** `finance`, `callctr`, `dev`

#### `index`

- **Type:** Integer
- **Default:** `-1` (no index)
- **Description:** Deprecated; include the index in identifier.

#### `namingConvention`

- **Type:** Object
- **Default:** CAF-aligned (`resourceType-workload-purpose-location`)
- **Description:** Controls how every resource in the deployment is named. Leave at its default for CAF-compliant names. Pass the same object to all solutions (sharedServices, imageManagement, hostpool) for a consistent enterprise naming convention. See the **[Naming Convention guide](../../docs/reference/naming-convention.md)** for the full parameter schema, segment descriptions, and cross-solution examples.

### Identity & Authentication

#### `identitySolution`

- **Type:** String
- **Required:** Yes
- **Allowed Values:**
  - `ActiveDirectoryDomainServices`
  - `EntraDomainServices`
  - `EntraKerberos-Hybrid`
  - `EntraKerberos-CloudOnly`
  - `EntraId`

The `EntraKerberos-*` identity values also cover FSLogix/Azure Files authentication. The checkbox
below is independent and is intended for Entra Kerberos ticket retrieval when the FSLogix identity
selection does not itself express that requirement.

#### `enableCloudKerberosTicketRetrieval`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Enables the Windows `CloudKerberosTicketRetrievalEnabled` computer policy for
  Entra-joined session hosts. Use it for on-premises partial-TGT access or other Entra Kerberos
  workloads, including personal pools or pools without FSLogix. Existing `EntraKerberos-*` identity
  modes enable it automatically. For traditional on-premises AD resources, the Entra Kerberos server
  object and other hybrid prerequisites are still required. Azure Files Entra Kerberos uses the
  storage account's registered application/service principal instead; the on-prem server object is
  not the Azure Files server principal and is not required solely for storage authentication.

`LoadCredKeyFromProfile` is separate. It is set only when FSLogix is configured for an Entra identity
because it loads Entra credential and software private-key material from the roaming user profile.
Do not set it merely to enable Kerberos on a personal or non-roaming desktop.

#### `virtualMachineAdminUserName`

- **Type:** String (secure)
- **Required:** Yes
- **Description:** Local administrator username

#### `virtualMachineAdminPassword`

- **Type:** String (secure)
- **Required:** Yes
- **Description:** Local administrator password

#### `domainJoinUserPrincipalName`

- **Type:** String (secure)
- **Required when:** Using domain services
- **Description:** UPN for domain join account

#### `domainJoinUserPassword`

- **Type:** String (secure)
- **Required when:** Using domain services
- **Description:** Password for domain join account

#### `domainName`

- **Type:** String
- **Required when:** Using domain services
- **Description:** FQDN of domain
- **Example:** `contoso.com`

#### `vmOUPath`

- **Type:** String
- **Optional**
- **Description:** OU path for session hosts
- **Example:** `OU=AVD,OU=Computers,DC=contoso,DC=com`

### Control Plane

#### `controlPlaneLocation`

- **Type:** String
- **Default:** Subscription deployment location
- **Description:** Location for control plane resources
- **Example:** `eastus2`, `usgovvirginia`

#### `virtualMachinesLocation`

- **Type:** String
- **Default:** `controlPlaneLocation`
- **Description:** Location for session hosts, storage, deployment helpers and
  their centralized names. Must match the session-host subnet's VNet location.
  The Portal passes its selected VM location explicitly.
- **Validation:** Set both locations explicitly for split-location deployments;
  empty strings are invalid.
  See [location validation](../../docs/solutions/host-pools/plan.md#explicit-deployment-locations).

#### `hostPoolType`

- **Type:** String
- **Allowed:** `Pooled DepthFirst`, `Pooled BreadthFirst`, `Personal Automatic`, `Personal Direct`
- **Default:** `Pooled DepthFirst`
- **Description:** Host pool type

#### `loadBalancerType`

- **Type:** String
- **Allowed:** `BreadthFirst`, `DepthFirst`, `Persistent`
- **Default:** `BreadthFirst`
- **Description:** Load balancing algorithm (Pooled only)

#### `hostPoolMaxSessionLimit`

- **Type:** Integer
- **Default:** `4`
- **Description:** Maximum sessions per session host (Pooled only)

#### `hostPoolValidationEnvironment`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Enable validation environment (early features)

#### `startVMOnConnect`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Enables the Start VM on Connect feature so deallocated session hosts are powered on when a user connects

### Session Hosts

#### `virtualMachineSize`

- **Type:** String
- **Required:** Yes
- **Description:** Azure VM size
- **Example:** `Standard_D4ads_v5`, `Standard_E4as_v5`

#### `sessionHostCount`

- **Type:** Integer
- **Default:** `1`
- **Allowed:** `0` through `5000`
- **Description:** Number of session hosts to deploy
- **Example:** `5`, `10`, `50`

#### `virtualMachineNamePrefix`

- **Type:** String (max 14 chars)
- **Required:** Yes
- **Description:** Prefix for VM names
- **Example:** `avd-vm-`

#### `availabilityZones`

- **Type:** Array
- **Optional**
- **Description:** Availability zones for VMs
- **Example:** `["1", "2", "3"]`

#### `virtualMachineSubnetResourceId`

- **Type:** String
- **Required:** Yes
- **Description:** Existing subnet resource ID for session hosts

#### `customImageLicenseType`

- **Type:** String
- **Allowed:** `Windows_Client`, `Windows_Server`
- **Default:** `Windows_Client`
- **Description:** License type applied to session hosts when deploying from a custom/gallery image (`customImageResourceId`). Ignored for marketplace images, where license type is determined automatically from `imagePublisher`. In the portal UI, this defaults dynamically from the selected image definition's `sourceImagePublisher` tag (set by the Image Build deployment) when available.

### Storage

#### `fslogixStorageService`

- **Type:** String
- **Allowed:** `AzureFiles`, `AzureNetAppFiles`
- **Default:** `AzureFiles`
- **Description:** Storage backend only. Select Azure Files media with `fslogixProfileStorageTier`
  (`Standard`/`Premium`) or NetApp service level with `fslogixNetAppServiceLevel` (`Standard`/`Premium`).

#### `fslogixProfileStorageRedundancy`

- **Type:** String (Azure Files only)
- **Allowed:** `LocallyRedundant`, `ZoneRedundant`
- **Default:** `LocallyRedundant`
- **Description:** Redundancy for newly created Azure Files storage accounts used by FSLogix. The
  Portal form defaults this to `ZoneRedundant` when session hosts use Availability Zones and warns
  if the operator overrides it to `LocallyRedundant`. Direct Bicep and parameter-file deployments
  retain the `LocallyRedundant` parameter default.

#### Profile and Office account separation

<details>
<summary><b>Separate Profile and Office storage details</b></summary>

`ProfileOfficeContainer` and `CloudCacheProfileOfficeContainer` create separate Azure Files
accounts for Profile and Office shares. Each role has the same shard count, group ordering, and
`fslogixStorageIndex`; generated Profile names use `fslpc` prefixes and Office names use `fsloc`.

The Portal naming step exposes separate **Custom Profile Storage Prefix** and **Custom Office
Storage Prefix** fields. Their parameters are `fslogixProfileStorageAccountNamePrefix` and
`fslogixOfficeStorageAccountNamePrefix`. Blank preserves the corresponding naming-convention
prefix. Explicit prefixes must differ; Office prefixes use 3-13 lowercase alphanumeric characters.
For example, `myprofiles` and `myoffice` with two shards starting at 1 create `myprofiles01/02`
and `myoffice01/02`. Preserve existing prefixes on updates; names and data are not migrated.
Existing explicit Profile naming overrides are retained. CMK creates distinct indexed keys for
both roles. Office shares are never enrolled in Azure Backup.

| Office parameter | Default | Allowed values |
| --- | --- | --- |
| `fslogixOfficeStorageTier` | `Inherit` (Profile tier) | `Inherit`, `Standard`, `Premium` |
| `fslogixOfficeStorageRedundancy` | `Inherit` (Profile redundancy) | `Inherit`, `LocallyRedundant`, `ZoneRedundant` |
| `fslogixOfficeShareSizeInGB` | `0` (Profile quota) | `0` or a quota valid for the Office billing model |

These settings apply only to Azure Files. Azure NetApp Files keeps separate Profile and Office
volumes with the existing volume quota/service-level behavior.

#### Azure Files billing and canonical Profile inputs

The Portal defaults new Azure Files deployments to **Premium (SSD) + Provisioned v2**.
Bicep omission retains Standard media, `LocallyRedundant`, 100 GiB and `Legacy` billing defaults.
Backend, media and NetApp service level are independent settings. The canonical inputs are
nonnullable and match the automated host-pool and storage add-on interfaces.

| Profile input | Meaning |
| --- | --- |
| `fslogixProfileShareSizeInGB` | Sole Profile quota input; NetApp uses this for both volumes |
| `fslogixProfileStorageRedundancy` | Sole Profile Azure Files redundancy input |
| `fslogixProfileStorageTier` | Azure Files media only; ignored with NetApp |
| `fslogixProfileStorageAccountNamePrefix` | Blank uses generated naming, including `namingConvention.fslogixProfileStoragePrefix` |

NetApp defaults to Premium service level and rejects nondefault Azure Files billing, redundancy,
performance and Office tuning. NetApp service level is ignored with Azure Files. Old generic tuning
names and composite backend/tier values must be migrated; see the contract migration link below.

Existing Profile account inputs use only `fslogixExistingLocalProfileStorageAccountResourceIds`
and `fslogixExistingRemoteProfileStorageAccountResourceIds`, defaulting to empty arrays; generic
account-ID aliases are removed. Resource-group discovery uses explicit Profile tags. Rename saved
parameter/naming keys and redeploy to refresh tags before updating consumers; see
[contract migration](../../docs/plan/architecture.md#consumer-contract-migration-and-consistency).
Authentication, shard count/order, groups and indices remain shared between Profile and Office.

| Setting | Bicep default | Meaning |
| --- | --- | --- |
| `fslogixProfileStorageBillingModel` | `Legacy` | `Legacy` or `ProvisionedV2` |
| `fslogixOfficeStorageBillingModel` | `Inherit` | Profile billing, or explicit `Legacy` / `ProvisionedV2` |
| `fslogixProfileProvisionedIops`, `fslogixProfileProvisionedThroughputMiBps` | `0` | Recommended sizing from the Profile quota |
| `fslogixOfficeProvisionedIops`, `fslogixOfficeProvisionedThroughputMiBps` | `0` | Recommended sizing from the Office quota, not copied Profile performance |

With `Legacy`, Standard is HDD pay-as-you-go (`StorageV2`, `Standard_LRS/ZRS`) and Premium is SSD
provisioned v1 (`FileStorage`, `Premium_LRS/ZRS`). With `ProvisionedV2`, both use `FileStorage`:
Standard uses `StandardV2_LRS/ZRS`, Premium uses `PremiumV2_LRS/ZRS`. `StorageV2` is an account kind,
not the v2 billing model. Only LRS/ZRS are offered. V2 quotas are 32–262144 GiB; legacy quotas remain
limited to 102400 GiB (Premium minimum 100 GiB). Explicit v2 SSD performance is 3000–102400 IOPS
and 100–10340 MiB/s; HDD is 500–50000 IOPS and 60–5120 MiB/s. Zero selects the shared module's
per-role recommendation. Nonzero performance requires v2. Azure NetApp Files keeps its service
level and volume behavior; nondefault Azure Files-only tuning is rejected during storage creation.
Verify SKU availability in the target cloud, subscription and region; no Commercial-only storage
gate is imposed. No SKU conversion or data migration is performed. See the
[account/billing model reference](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-scale-targets#storage-account-data-plane-limits).

Cloud Cache remains available with the existing tier choices. Microsoft
[recommends SSD Azure file shares for FSLogix Cloud Cache](https://learn.microsoft.com/en-us/azure/storage/files/virtual-desktop-workloads#fslogix-profile-containers)
for lower latency and higher IOPS. This recommendation does not block Standard/HDD, change
customer defaults, or automatically upgrade storage. Validate performance for both role accounts
under representative concurrency and sign-in load before production use.

When configuring existing Azure Files storage, use
`fslogixExistingLocalProfileStorageAccountResourceIds` and `fslogixExistingRemoteProfileStorageAccountResourceIds`.
Supply the corresponding `fslogixExistingLocalOfficeStorageAccountResourceIds` and
`fslogixExistingRemoteOfficeStorageAccountResourceIds` whenever Office containers are enabled.
Each Office array must have the same length and shard order as its Profile array, and no Office
ID may overlap a Profile ID. Omit both remote arrays when remote storage is not required.
Storage-account-key authentication still selects the first pair per location.

For expansion, retain the `fslogixLocalProfileStorageAccountResourceIds`,
`fslogixLocalOfficeStorageAccountResourceIds`, `fslogixRemoteProfileStorageAccountResourceIds`, and
`fslogixRemoteOfficeStorageAccountResourceIds` outputs and pass them to the corresponding consumer
inputs. Do not substitute Profile IDs for Office IDs.

<details>
<summary><b>Migration and existing-data notes</b></summary>

Changing generated names or enabling separation does not move data,
rename accounts, delete old resources, or stop existing backup protection. Before updating an
existing deployment, preserve its Profile prefix explicitly and plan any data migration and removal
of previously enrolled Office backup items through an approved operator process. A previously
co-located Office share cannot be reused by passing its Profile account ID.

</details>

</details>

#### `keyManagementStorage`

- **Type:** String
- **Allowed:** `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM`
- **Default:** `PlatformManaged`
- **Description:** Key management mode for Azure Files (FSLogix) storage account encryption.

#### `keyManagementRecoveryServicesVault`

- **Type:** String
- **Allowed:** `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM`
- **Default:** `PlatformManaged`
- **Description:** Key management mode for Recovery Services Vault encryption.

#### `fslogixProfileShareSizeInGB`

- **Type:** Integer
- **Default:** `100`
- **Description:** Azure Files share quota in GB

#### `fslogixStorageIndex`

- **Type:** Integer
- **Default:** `1`
- **Description:** Starting index for created FSLogix storage accounts.

#### `fslogixOUPath`

- **Type:** String
- **Optional**
- **Description:** OU path used when joining FSLogix storage resources to AD DS.

#### `netAppVolumesSubnetResourceId`

- **Type:** String (Azure NetApp Files only)
- **Optional**
- **Description:** Subnet resource ID delegated to `Microsoft.NetApp/volumes`.

### Monitoring

#### `monitoringResourceGroupName`

- **Type:** String
- **Description:** Resource group for Log Analytics workspace

#### `enableMonitoring`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Deploy AVD Insights monitoring resources (Log Analytics workspace, AVD Insights DCR, Data Collection Endpoint) and associate session hosts with the DCR.

#### `existingLogAnalyticsWorkspaceResourceId`

- **Type:** String
- **Description:** Existing Log Analytics workspace resource ID. When provided together with the existing DCR and DCE resource IDs, the deployment reuses these resources instead of creating new ones. `logAnalyticsWorkspaceResourceId` is the output.

#### `existingAVDInsightsDataCollectionRuleResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of an existing AVD Insights Data Collection Rule. When provided along with `existingLogAnalyticsWorkspaceResourceId` and `existingDataCollectionEndpointResourceId`, the deployment skips creating monitoring resources.

#### `existingDataCollectionEndpointResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of an existing Data Collection Endpoint associated with the existing monitoring workspace.

### Backup

On **Operations and Monitoring**, the Portal defaults backup on for newly deployed pooled FSLogix
Azure Files Profile shares. Clear the checkbox to opt out. Office shares are excluded; existing
storage and Azure NetApp Files need separate backup. Backup enables storage account key access and
can incur costs. The form can create a vault and policy or select an existing vault and policy.
Existing vaults and policies are not changed. The direct template default remains off.

#### `recoveryServices`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Enable Azure Backup. For pooled host pools this backs up the Azure Files share; for personal host pools this backs up the session host VM disks.

#### `recoveryServicesVaultStorageRedundancy`

- **Type:** String
- **Allowed:** `LocallyRedundant`, `ZoneRedundant`, `GeoRedundant`
- **Default:** `LocallyRedundant`
- **Description:** Storage redundancy for backup recovery points in the Recovery Services vault. Independent of storage account SKU. When set to `GeoRedundant`, Cross-Region Restore (CRR) is automatically enabled — no separate parameter is needed. GRS storage costs the same whether CRR is on or off; without CRR the geo-redundant copy provides passive data durability only with no recovery capability in the secondary region. See [bcdr.md](../../docs/plan/bcdr.md#personal-host-pool-vm-backup) for CP-6/CP-7 mapping and the Azure Policy gap note.

#### `existingVmBackupVaultResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of an existing Recovery Services vault for personal host-pool VM backup.

#### `existingFilesBackupVaultResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of the shared Recovery Services vault for pooled FSLogix Azure Files backup. Use the `fslogixBackupVaultResourceId` output from AVD Shared Services. When empty and backup is selected, the entry orchestrator asks its Shared Services phase to create the shared vault and policy.

#### `existingFilesBackupPolicyName`

- **Type:** String
- **Default:** `filesharepolicy`
- **Description:** Name of the Azure Files snapshot backup policy to create or use in `existingFilesBackupVaultResourceId`. Use the `fslogixBackupPolicyName` output from AVD Shared Services for an existing vault. Host-pool deployments register their shares but do not modify an existing shared policy.

#### `backupRetentionDays`

- **Type:** Integer
- **Default:** `30`
- **Allowed:** `1` through `365`
- **Description:** Retention used when this host-pool deployment creates a VM backup policy or asks its Shared Services phase to create the FSLogix vault and policy. Ignored for an existing shared FSLogix vault because AVD Shared Services owns that policy.

### Networking

The standard and automated forms use separate PaaS and AVD Private DNS integration controls.
PaaS controls appear only for new private endpoints: File for new pooled Azure Files, Vault for
new credentials/encryption vaults, Backup/Queue for new Recovery Services vaults, and Blob for Backup or
Personal Disk Access. Disk Access remains applicable with an adopted Recovery Services vault.

#### Simplified PaaS networking

The Portal offers **Private connectivity** (default), **Public endpoint - restricted access**,
**Unrestricted public connectivity** (not recommended), and **Advanced configuration**. Private uses one PaaS subnet and DNS
subscription. Restricted requires explicit eligible service-endpoint subnets for new Azure Files.
Key Vault Restricted also requires a client path. Advanced permits IP/CIDR rules instead of or
alongside subnets, and independent service endpoint/public-access choices, initially private.
Restricted creates no Storage/Key Vault private endpoints. Public uses enabled access without
private endpoints or allowlists; authentication is still required. Hidden PaaS subnet/DNS values
export empty strings. Existing resource networking is never overwritten.
Backup has its own Private/Public/Advanced choice, defaulting to private independently of
Storage and Key Vault. Personal Disk Access retains its own Advanced endpoint flag.

The form-only preset exports independent `storagePublicNetworkAccess`,
`keyVaultPublicNetworkAccess` and `backupPublicNetworkAccess` policies. The entry retains `deployPrivateEndpoints`,
`operationsPrivateEndpointSubnetResourceId`, `hostPoolResourcesPrivateEndpointSubnetResourceId`,
and namespace-specific `azure*PrivateDnsZoneResourceId` inputs. Public access defaults to Disabled,
endpoints default on, and required placement never falls back to the session-host subnet.
The DNS integration checkbox controls every PaaS zone, including Backup. Unchecked hides and
clears zone/subscription selectors and exports `backupPrivateDnsZoneIntegration: false`; endpoints
remain enabled and require externally managed DNS. The new parameter defaults true, preserving
the Backup zone requirement for CLI deployments unless explicitly opted out.
Backup and Disk Access share the Blob zone selection.

`storageServiceEndpointSubnetResourceIds` and `keyVaultServiceEndpointSubnetResourceIds` are
optional empty-default string arrays forwarded to the existing shared modules. Subnets must
already have the applicable service endpoints; host/helper subnets are never implicitly allowed.
The entry also exposes `storagePermittedIPs` and `keyVaultPermittedIPs`, independent service endpoint
flags (`storagePrivateEndpoint`, `keyVaultPrivateEndpoint`, `backupPrivateEndpoint`, `diskPrivateEndpoint`)
and matching `*PrivateEndpointSubnetResourceId` overrides. Common endpoint/subnet inputs remain
defaults; explicit service inputs win. Export the simple form's parameters, edit these inputs, and
deploy/redeploy this same template. No predeployment is required just for IP-only/mixed rules,
combined public/private access or independent service placement. See the
[advanced inputs and migration example](../../docs/reference/parameters.md#standard-host-pool-networking).
AVD defaults to private host/feed routes for a new feed workspace, or host-only private routes
for an adopted feed. Parameter-file public deployments must explicitly select
`avdPrivateLinkPrivateRoutes: None`. New monitoring defaults to existing AMPLS attachment in the
form, disabling workspace ingestion/query and DCE public access; clear it for public monitoring.

Use [Shared Services](../sharedServices/README.md) or the [FSLogix Storage add-on](../add-ons/fslogixStorage/README.md)
when a separate/shared owner lifecycle is wanted. For adopted storage, pass its Profile and
applicable Office account outputs to the matching `fslogixExistingLocal*StorageAccountResourceIds`
inputs; preserve shard order and supply remote arrays separately when using Cloud Cache.
Adopting storage does not modify its networking or add host subnets to its allowlists.
Inline advanced networking and CMK paths remain available.

For any PaaS connectivity choice other than Private, the form sets Recovery Services vault public
network access to `Enabled`: "Recovery Services vault public access remains unrestricted." The networking InfoBox
appears only for Personal host pools with VM backup enabled and Restricted connectivity; pooled
Azure Files snapshot backup does not need this VM recovery guidance. The InfoBox
links [Microsoft's workload-specific guidance](https://learn.microsoft.com/en-us/azure/backup/backup-azure-private-endpoints-concept#recommended-and-supported-scenarios):
Azure Files snapshot backup/restore and VM backup/disk restore do not require vault private
endpoints; VM file-level recovery needs private connectivity when public access is disabled.
Validate backup and restore for your configuration. Existing vault networking is not changed.

AVD Private Link retains independent route/public-access settings and three explicit subnet
selections. Its DNS subscription defaults to active PaaS DNS, otherwise Basics, and is overridable.
Global-feed DNS/subnet selection is required only when creating the selected global endpoint.
See [networking and migration](../../docs/reference/parameters.md#standard-host-pool-networking) and
[host-pool placement](../../docs/reference/parameters.md#host-pool-subnet-placement).

### Security & Encryption

#### `deployKeyVault`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Request one Premium AVD vault for credentials and any new CMKs. Existing credentials and encryption IDs take precedence independently. Requested CMK also creates the vault when no existing encryption vault is supplied, even when this flag is false.

#### `keyVaultEnableSoftDelete`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Enable recoverable deletion on the new combined vault. Always enabled when the vault is required for CMK.

#### `keyVaultEnablePurgeProtection`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Prevent permanent deletion during retention on the new combined vault. Always enabled when the vault is required for CMK.

#### `keyVaultRetentionInDays`

- **Type:** Integer (7–90)
- **Default:** `90`
- **Description:** One retention interval for the new combined vault, configured in **Zero Trust > Encryption Key Management**. Existing vault settings remain unchanged.

#### `encryptionAtHost`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Enable encryption at host for session host VMs.

#### `keyManagementDisks`

- **Type:** String
- **Default:** `PlatformManaged`
- **Description:** Session host disk key-management mode.

#### `securityType`

- **Type:** String
- **Allowed:** `Standard`, `TrustedLaunch`, `ConfidentialVM`
- **Default:** `TrustedLaunch`
- **Description:** VM security configuration

#### `existingEncryptionKeyVaultResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of an existing combined Key Vault containing customer-managed keys. Typically provided by AVD Shared Services and may be the same vault used for credentials. Leave empty to have one shared Key Vault created automatically when CMK is enabled. In the portal form, toggle **Use Existing Encryption Key Vault** in the **Zero Trust → Encryption Key Management** step.
- **Example:** `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.KeyVault/vaults/{vault}`

### 📖 Complete Parameter Reference

For a complete list of all 150+ parameters with detailed descriptions, see:

- [Host Pool Deployment Guide](../../docs/solutions/host-pools/README.md)
- [Parameters Reference Index](../../docs/reference/parameters.md)

## Extended parameter guidance

The entry template retains concise parameter help to reduce the published payload.
Detailed conditions and examples moved from emitted descriptions are retained below.
Types, defaults and validation remain defined in the Bicep entry template; networking
details and migration examples are in the [parameter guide](../../docs/reference/parameters.md#standard-host-pool-networking).

| Parameter | Detailed guidance |
| --- | --- |
| `agentBootLoaderDownloadUrl` | Optional. The URL to download the AVD Agent Boot Loader. If not provided, the URL is determined based on the cloud environment. |
| `agentDownloadUrl` | Optional. The URL to download the AVD Agent. If not provided, the URL is determined based on the cloud environment. |
| `appGroupSecurityGroups` | Optional. Desktop application group security groups as objects with id and name. Also supplies FSLogix shard groups when fslogixShardGroups is omitted. |
| `artifactsContainerUri` | Optional.<br>The Uri of the container hosting the scripts or installers that are used to customize the session host Virtual Machines.<br>Do not include the trailing slash. |
| `artifactsUserAssignedIdentityResourceId` | Optional.<br>The Resource Id of the managed identity with Storage Blob Data Reader Access to the artifacts container if using Azure Blob Storage.<br>Required when accessing artifacts from the storage account when they do not enable anonymous access. |
| `availability` | Optional. Set the desired availability / SLA with a pooled host pool.  The best practice is to deploy to availability Zones for resilency. Not used when either "dedicatedHostResourceId" or "dedicatedHostGroupResourceId" is specified. |
| `availabilityZones` | Conditional. The availability zones allowed for the AVD session hosts deployment location. Used when "availability" is set to "availabilityZones". |
| `avdObjectId` | Optional. AVD enterprise application's object ID, used for subscription role assignments when start VM on connect or scaling is selected. |
| `avdPrivateLinkPrivateRoutes` | Optional. Determines if Azure Private Link with Azure Virtual Desktop is enabled. Selecting "None" disables AVD Private Link deployment. Selecting one of the other options enables deployment of the required endpoints. |
| `azureMonitorPrivateLinkScopeResourceId` | Optional. The resource Id of the Azure Monitor Private Link Scope to which monitoring resources should be linked. There should only be one Azure Monitor Private Link Scope per network that shares the same DNS. |
| `backupPrivateDnsZoneIntegration` | Optional. Integrate Backup private DNS zones. False requires externally managed DNS; private endpoints remain enabled. |
| `backupRetentionDays` | Optional. Number of daily recovery points or snapshots to retain. Supports 1-365 days for Personal VM backup and 1-200 days for pooled Azure Files snapshot backup. |
| `confidentialVMOrchestratorObjectId` | Conditional. Existing Confidential VM Orchestrator service principal object ID. Required when confidentialVMOSDiskEncryption is true; provision it before deployment. |
| `confidentialVMOSDiskEncryption` | Optional. Confidential disk encryption is an additional layer of encryption which binds the disk encryption keys to the virtual machine TPM and makes the disk content accessible only to the VM. |
| `controlPlaneLocation` | Optional. Azure location for AVD control-plane resources. Defaults to the subscription deployment location. |
| `controlPlaneSubscriptionId` | Optional. The subscription Id where the AVD Control Plane resources are deployed. If not provided, the deployment subscription will be used. |
| `customImageLicenseType` | Conditional. License type applied to session hosts when using a custom/gallery image (customImageResourceId). Ignored for marketplace images, where license type is determined automatically from the image publisher. |
| `customImageResourceId` | Conditional. Compute Gallery image definition ID (uses its latest version) or image version ID (pins that version). Do not set this value if using a marketplace image. |
| `dedicatedHostGroupResourceId` | Optional. The resource Id of the Dedicated Host Group on to which the Virtual Machines are to be deployed. The Dedicated Host Group must support Automatic Host Assignment for this value to be used. |
| `deployPrivateEndpoints` | Optional. Deploy private endpoints for newly created PaaS resources. Independent of AVD Private Link. The Portal Private scenario enables this and disables public access. |
| `deployKeyVault` | Optional. Request one Premium vault for credentials and new CMKs. Existing role IDs remain independent and take precedence. |
| `diskSizeGB` | Optional. The size of the OS disk in GB for the AVD session hosts. When set to 0 it defaults to the image size - typically 128 GB. |
| `diskSku` | Optional. The storage SKU for the AVD session host disks.  Production deployments should use Premium_LRS. |
| `domainJoinDeploymentVirtualMachine` | Optional. Domain join an otherwise-required deployment VM using the session-host domain, OU, and credentials. Requires AD DS or Entra Domain Services. Azure NetApp Files retains its automatic domain join. |
| `domainJoinUserPassword` | Optional. The password of the privileged account to domain join the AVD session hosts to your domain. Required when "identitySolution" contains "DomainServices". |
| `domainJoinUserPrincipalName` | Conditional. The UPN of the privileged account to domain join the AVD session hosts to your domain.<br>This should be an account the resides within the domain you are joining. Required when "identitySolution" contains "DomainServices". |
| `domainName` | Optional. The name of the domain that provides ADDS to the AVD session hosts and is synchronized with Azure AD |
| `enableIPv6` | Optional. Enable IPv6 NIC configuration and configure Windows to prefer IPv4 while retaining IPv6. The Windows preference requires a restart; initialization does not restart the VM. Requires explicit IPv6 routing for outbound IPv6 traffic. When false, Windows protocol preferences are unchanged. See [initialization behavior](../shared/scripts/README.md#initialize-sessionhostps1). |
| `enableMonitoring` | Optional. Deploys the required monitoring resources to enable AVD Insights and monitor features in the automation account. |
| `encryptionAtHost` | Optional. Enable host-level encryption for temporary/ephemeral disks and disk caches, using the applicable platform or configured disk encryption keys. |
| `existingAVDInsightsDataCollectionRuleResourceId` | Optional. The resource Id of an existing AVD Insights Data Collection Rule. When provided and enableMonitoring is true, uses this DCR instead of creating one inline. |
| `existingDataCollectionEndpointResourceId` | Optional. The resource Id of an existing Data Collection Endpoint. When provided and enableMonitoring is true, uses this endpoint instead of creating one inline. |
| `existingEncryptionKeyVaultResourceId` | Optional. Resource ID of an existing combined Key Vault containing customer-managed keys. This can be the same vault used for credentials; when supplied, the deployment uses it for CMK instead of creating one inline. |
| `existingFeedWorkspaceResourceId` | Optional. The resource Id of an existing AVD workspace to which the desktop application group will be registered. |
| `existingFilesBackupVaultResourceId` | Optional. Resource ID of an existing Azure Files backup Recovery Services Vault (pooled host pools). When provided with recoveryServices = true and Azure Files storage, uses this vault instead of creating a new one. |
| `existingGlobalFeedResourceId` | Optional. The resource Id of the existing global feed workspace. If provided, then the global feed will not be deployed regardless of other AVD Private Link settings. |
| `existingLogAnalyticsWorkspaceResourceId` | Optional. The resource Id of an existing Log Analytics Workspace. When provided and enableMonitoring is true, monitoring resources are not created inline — this workspace is used instead. |
| `existingSharedActiveDirectoryConnection` | Optional. Indicates whether or not there is an existing Active Directory Connection with Azure NetApp Volume. |
| `existingSessionHostLoginRoleId` | Conditional. Existing custom role definition GUID or resource ID; required when `sessionHostLoginRole` is `ExistingCustomRole` for Entra-joined hosts. |
| `existingVmBackupVaultResourceId` | Optional. Resource ID of an existing VM backup Recovery Services Vault. When provided with recoveryServices = true, uses this vault instead of creating a new one. |
| `fslogixAdminGroups` | Optional. FSLogix share administrator groups as objects with id and name; these groups receive full control. |
| `fslogixAppUpdateUserAssignedIdentityResourceId` | Optional.<br>The identity updates Entra Kerberos storage application manifests and grants delegated consent. It is not the identity that grants file-share RBAC; cloud-only group SID support is relevant only to the storage application manifest. |
| `fslogixExistingLocalNetAppVolumeResourceIds` | Optional. Existing local (in the same region as the session host VMs) NetApp Files Volume Resource Ids.<br>If Office Containers are used, then list the FSLogix Profile Container Volume first and the Office Container Volume second. |
| `fslogixExistingLocalOfficeStorageAccountResourceIds` | Conditional. Existing local Office Azure Files account IDs, paired with local Profile IDs in the same shard order. Required for existing Azure Files with Office containers; must not overlap Profile accounts. |
| `fslogixExistingLocalProfileStorageAccountResourceIds` | Optional. Existing local (in the same region as the session host VMs) FSLogix Storage Account Resource Ids.<br>Only used when fslogixConfigureSessionHosts = true and deployFSLogixStorage = false.<br>If "identitySolution" is set to "EntraId" then only the first storage account listed will be used. |
| `fslogixExistingRemoteNetAppVolumeResourceIds` | Optional. Existing remote (not in the same region as the session host VMs) NetApp Files Volume Resource Ids.<br>If Office Containers are used, then list the FSLogix Profile Container Volume first and the Office Container Volume second. |
| `fslogixExistingRemoteOfficeStorageAccountResourceIds` | Conditional. Existing remote Office Azure Files account IDs, paired with remote Profile IDs in the same shard order. Required whenever remote Profile accounts and Office containers are used. |
| `fslogixExistingRemoteProfileStorageAccountResourceIds` | Optional. Existing remote (not in the same region as the session host VMs) FSLogix Storage Account Resource Ids.<br>Only used when fslogixConfigureSessionHosts = true.<br>This list will be added to any storage accounts created when setting "fslogixStorageService" to any of the AzureFiles options. <br>If "identitySolution" is set to "EntraId" then only the first storage account listed will be used. |
| `fslogixOfficeProvisionedThroughputMiBps` | Optional. Office provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeShareSizeInGB` | Optional. Office Azure Files share quota in GB; 0 inherits the Profile quota. Ignored for Azure NetApp Files. |
| `fslogixOfficeStorageAccountNamePrefix` | Optional. Office Azure Files account prefix. Blank uses the naming convention; must differ from the Profile prefix. |
| `fslogixOUPath` | Optional. The OU Path where the FSLogix Storage Accounts or NetApp Accounts will be joined in the ADDS. |
| `fslogixProfileProvisionedThroughputMiBps` | Optional. Profile provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Profile quota. |
| `fslogixProfileShareSizeInGB` | Optional. Profile share or NetApp volume quota in GiB. Office inherits this quota unless overridden for Azure Files. |
| `fslogixShardOptions` | Optional. `None` creates one account; `ShardOSS` requires an eligible domain-backed host and live-validated Entra Domain Services behavior; `ShardPerms` uses configured group/principal share permissions and is rejected with Cloud Cache. |
| `fslogixSizeInMBs` | Optional. The size of the FSLogix containers in MB. This value is used to set the SizeInMBs registry key on the session hosts. |
| `fslogixSoftDeleteRetentionDays` | Optional. Number of days to retain deleted FSLogix file shares (1–365). Applies to share-level soft delete — protects against accidental share deletion. |
| `fslogixStorageIndex` | Optional. The starting number for the storage accounts to support the required use case for the AVD stamp. <https://docs.microsoft.com/en-us/azure/architecture/patterns/sharding> |
| `fslogixStorageService` | Optional. FSLogix storage backend. Azure Files media and NetApp service level are selected separately. |
| `fslogixUserGroups` | Optional.<br>An array of objects, defining the user groups that are assigned permissions to each share.<br>Each object must contain the following properties from the Entra Id group:<br>  id: Id<br>  name: DisplayName |
| `hostPoolPublicNetworkAccess` | Optional. Host-pool public access mode, applied when AVD Private Link routes are selected. Values distinguish full public, private-only, and client-only public access. |
| `hostPoolRDPProperties` | Optional. Input RDP properties to add or remove RDP functionality on the AVD host pool.<br>Settings reference: <https://learn.microsoft.com/windows-server/remote/remote-desktop-services/clients/rdp-files> |
| `hostPoolResourcesPrivateEndpointSubnetResourceId` | Conditional. Subnet for newly created Storage and Disk Access private endpoints. The Portal uses the common PaaS subnet. |
| `hostPoolType` | Optional. These options specify the host pool type and depending on the type provides the load balancing options and assignment types. |
| `identifier` | Required. Short name identifying the host pool persona (e.g. "finance", "developers"). Max 16 characters. Used as the primary component of all resource names in this deployment. |
| `identitySolution` | Required. The service providing domain services for Azure Virtual Desktop. This is needed to properly configure the session hosts and, if applicable, the Azure Storage Account. |
| `enableCloudKerberosTicketRetrieval` | Optional. Enable Entra Kerberos ticket retrieval for Entra-joined hosts independently of FSLogix, storage, or host-pool type. On-premises AD resource access additionally requires the Entra Kerberos server object and hybrid prerequisites; Azure Files uses its storage-account service principal. |
| `index` | Deprecated. Include the index directly in the identifier parameter instead (e.g. finance01, finance02). |
| `integrityMonitoring` | Optional. Integrity monitoring enables cryptographic attestation and verification of VM boot integrity along with monitoring alerts if the VM did not boot because attestation failed with the defined baseline. |
| `keyManagementDisks` | Optional. Disk key-management mode: platform-managed, customer-managed, or supported double-encryption variants. Double encryption is not applicable to confidential VMs. |
| `keyVaultPublicNetworkAccess` | Optional. Public access for new credential/encryption vaults, independent of endpoints and allowlists. |
| `keyVaultServiceEndpointSubnetResourceIds` | Optional. Allowed subnet IDs with existing Microsoft.KeyVault service endpoints for new vaults. Does not modify subnets or adopted vaults. |
| `monitoringSubscriptionId` | Optional. The subscription Id where monitoring resources will be deployed. If not provided, the deployment subscription will be used. |
| `namingConvention` | Optional. Shared naming-convention overrides; omitted properties retain defaults. Include purpose to distinguish same-type resources. Abbreviations may be supplied separately. |
| `namingResourceTypeCodes` | Optional. Partial resource-type abbreviation overrides. Unspecified keys retain shared defaults; the Portal supplies these from Tags and Naming. |
| `netAppVolumesSubnetResourceId` | Optional. Subnet resource ID delegated to Microsoft.NetApp/volumes, required when fslogixStorageService is AzureNetAppFiles. |
| `operationsPrivateEndpointSubnetResourceId` | Conditional. Subnet for newly created Key Vault and Backup private endpoints. The Portal uses the common PaaS subnet. |
| `recoveryServices` | Optional. Enable Azure Backup. Personal host pools protect session host VMs. Pooled host pools protect newly deployed FSLogix Azure Files shares through a shared Recovery Services vault and snapshot policy. |
| `recoveryServicesVaultStorageRedundancy` | Optional. Storage redundancy for the Recovery Services vault. Controls how backup recovery points are stored — independently of the storage account redundancy. |
| `scalingPlanPersonalSchedules` | Required for a Personal host pool when deployScalingPlan is true. Complete Personal scaling plan schedules. |
| `scalingPlanPooledSchedules` | Required for a Pooled host pool when deployScalingPlan is true. Complete Pooled scaling plan schedules. |
| `keyVaultNameOverride` | Optional. Complete name override for the combined Premium AVD vault. When empty, the name is generated from namingConvention. |
| `keyVaultRetentionInDays` | Optional. Soft-delete retention for the single new combined vault, from 7 to 90 days; defaults to 90. |
| `securityType` | Optional. The Security Type of the AVD Session Hosts.  ConfidentialVM and TrustedLaunch are only available in certain regions. |
| `sessionHostCount` | Optional. The number of session hosts to deploy in the host pool. Ensure you have the approved quota to deploy the desired count. |
| `sessionHostCustomizations` | Optional. Session-host customization objects with name, blobNameOrUri, and installer/script arguments. See source examples. |
| `sessionHostIndex` | Optional. The starting number for the session hosts. This is important when adding virtual machines to ensure an update deployment is not performed on an exiting, active session host. |
| `sessionHostLoginRole` | Optional. Entra-joined hosts only. Select the built-in Virtual Machine User Login role, create a subscription-scoped custom role named `Session Host User Login (<subscription ID>)`, or use an existing custom role. Defaults to `VirtualMachineUserLogin`. |
| `storageServiceEndpointSubnetResourceIds` | Optional. Allowed subnet IDs with existing Storage service endpoints for new Azure Files accounts. Does not modify subnets or adopted storage. |
| `virtualMachinesLocation` | Optional. Azure location for session hosts, storage, monitoring, Key Vaults and backup. Defaults to controlPlaneLocation and must match the session-host subnet virtual network location. |
| `vmOUPath` | Optional. The distinguished name for the target Organization Unit in Active Directory Domain Services. |
| `workspaceFeedPublicNetworkAccess` | Optional. Workspace feed public access mode. Applies when avdPrivateLinkPrivateRoutes is FeedAndHostPool or All; Disabled requires private endpoints. |

## Usage Examples

### Example 1: Basic Pooled Desktop with Azure AD DS

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\hostpools\hostpool.json" `
  -TemplateParameterFile ".\customer\parameters\hostpools\<prefix>.parameters.json" `
  -identifier "<host-pool-identifier>" `
  -identitySolution "EntraDomainServices" `
  -domainName "<domain-name>" `
  -virtualMachineSize "Standard_D4ads_v5" `
  -virtualMachineCount 5 `
  -subnetResourceId "<subnet-resource-id>" `
  -Name "<deployment-name>"
```

### Example 2: Session Hosts Only (Add Capacity)

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\add-ons\sessionHosts\main.json" `
  -existingHostPoolResourceId "<host-pool-resource-id>" `
  -virtualMachineCount 5 `
  -virtualMachineNamePrefix "<session-host-prefix>" `
  -virtualMachineSize  "Standard_D4ads_v5" `
  -subnetResourceId "<subnet-resource-id>" `
  -Name "<deployment-name>"
```

### Example 3: Zero Trust with Private Endpoints

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\hostpools\hostpool.json" `
  -TemplateParameterFile ".\customer\parameters\hostpools\<prefix>.parameters.json" `
  -storagePublicNetworkAccess 'Disabled' `
  -keyVaultPublicNetworkAccess 'Disabled' `
  -backupPublicNetworkAccess 'Disabled' `
  -deployPrivateEndpoints $true `
  -operationsPrivateEndpointSubnetResourceId "<private-endpoint-subnet-resource-id>" `
  -hostPoolResourcesPrivateEndpointSubnetResourceId "<private-endpoint-subnet-resource-id>" `
  -Name "<deployment-name>"
```

## Examples — Parameter Files

Export the working first-deployment parameter file from the Template Spec UI into
`customer\parameters\hostpools\`. The sample files in `parameters\` and the annotated examples below
are references and a fallback when the Template Spec UI is unavailable.

### Minimal Pooled Desktop (Entra ID, Marketplace Image)

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "identitySolution": { "value": "EntraId" },
        "identifier": { "value": "<host-pool-identifier>" },
        "virtualMachineAdminUserName": { "value": "avdAdmin" },
        "virtualMachineAdminPassword": { "value": "<REDACTED>" },
        "virtualMachineNamePrefix": { "value": "<session-host-name-prefix>" },
        "virtualMachineSize": { "value": "Standard_D4ads_v5" },
        "virtualMachineCount": { "value": 2 },
        "virtualMachineSubnetResourceId": {
            "value": "<hosts-subnet-resource-id>"
        }
    }
}
```

### Zero Trust with Private Endpoints

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "identitySolution": { "value": "ActiveDirectoryDomainServices" },
        "identifier": { "value": "<host-pool-identifier>" },
        "domainName": { "value": "<domain-name>" },
        "domainJoinUserPrincipalName": { "value": "<domain-join-user-principal-name>" },
        "domainJoinUserPassword": { "value": "<REDACTED>" },
        "virtualMachineAdminUserName": { "value": "avdAdmin" },
        "virtualMachineAdminPassword": { "value": "<REDACTED>" },
        "virtualMachineNamePrefix": { "value": "<session-host-name-prefix>" },
        "virtualMachineSize": { "value": "Standard_D4ads_v5" },
        "virtualMachineCount": { "value": 5 },
        "virtualMachineSubnetResourceId": {
            "value": "<hosts-subnet-resource-id>"
        },
        "storagePublicNetworkAccess": { "value": "Disabled" },
        "keyVaultPublicNetworkAccess": { "value": "Disabled" },
        "backupPublicNetworkAccess": { "value": "Disabled" },
        "deployPrivateEndpoints": { "value": true },
        "operationsPrivateEndpointSubnetResourceId": {
            "value": "<private-endpoint-subnet-resource-id>"
        },
        "hostPoolResourcesPrivateEndpointSubnetResourceId": {
            "value": "<private-endpoint-subnet-resource-id>"
        },
        "azureBlobPrivateDnsZoneResourceId": {
            "value": "<blob-private-dns-zone-resource-id>"
        },
        "azureFilesPrivateDnsZoneResourceId": {
            "value": "<file-private-dns-zone-resource-id>"
        },
        "azureKeyVaultPrivateDnsZoneResourceId": {
            "value": "<key-vault-private-dns-zone-resource-id>"
        },
        "azureBackupPrivateDnsZoneResourceId": {
            "value": "<backup-private-dns-zone-resource-id>"
        },

        "deployFSLogixStorage": { "value": true },
        "enableMonitoring": { "value": true }
    }
}
```

### Custom Image with Customer Managed Keys

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "identitySolution": { "value": "EntraId" },
        "identifier": { "value": "<host-pool-identifier>" },
        "virtualMachineAdminUserName": { "value": "avdAdmin" },
        "virtualMachineAdminPassword": { "value": "<REDACTED>" },
        "virtualMachineNamePrefix": { "value": "<session-host-name-prefix>" },
        "virtualMachineSize": { "value": "Standard_D4ads_v5" },
        "virtualMachineCount": { "value": 10 },
        "virtualMachineSubnetResourceId": {
            "value": "<hosts-subnet-resource-id>"
        },
        "customImageResourceId": {
            "value": "<gallery-image-definition-resource-id>"
        },
        "keyManagementDisks": { "value": "CustomerManaged" },
        "keyManagementStorage": { "value": "CustomerManaged" },
        "encryptionKeyVaultResourceId": {
            "value": "<encryption-key-vault-resource-id>"
        },
        "deployFSLogixStorage": { "value": true },
        "enableMonitoring": { "value": true },
        "encryptionAtHost": { "value": true }
    }
}
```

A definition ID deploys the latest version at deployment time; an image version ID pins a specific version.

### Example 4: Custom Image with GPU

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\hostpools\hostpool.json" `
  -TemplateParameterFile ".\customer\parameters\hostpools\<prefix>.parameters.json" `
  -customImageResourceId "<gallery-image-version-resource-id>" `
  -virtualMachineSize "Standard_NV12ads_A10_v5" `
  -installNvidiaGpuDriver $true `
  -Name "<deployment-name>"
```

### Example 5: Azure NetApp Files for Large Deployment

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\hostpools\hostpool.json" `
  -TemplateParameterFile ".\customer\parameters\hostpools\<prefix>.parameters.json" `
  -storageService "AzureNetAppFiles" `
  -netAppFilesAccountName "<netapp-account-name>" `
  -netAppFilesCapacityPoolName "<netapp-capacity-pool-name>" `
  -netAppFilesVolumeQuotaGB 4096 `
  -virtualMachineCount 100 `
  -Name "<deployment-name>"
```

## Outputs

### Control Plane

- `hostPoolResourceId` - Host pool resource ID
- `desktopApplicationGroupResourceId` - Desktop app group resource ID
- `workspaceResourceId` - Workspace resource ID

### Session Hosts

- `virtualMachineResourceIds` - Array of VM resource IDs
- `virtualMachineNames` - Array of VM names

### Storage

- `profileStorageAccountResourceIds` - Array of storage account resource IDs
- `fileShareNames` - Array of file share names
- `netAppFilesVolumeResourceId` - ANF volume resource ID (if applicable)

### Monitoring

- `logAnalyticsWorkspaceResourceId` - Log Analytics workspace resource ID
- `dataCollectionRuleResourceIds` - Array of DCR resource IDs

## Troubleshooting

### Common Issues

#### Session hosts fail to join domain

- Verify domain join credentials are correct
- Check OU path format: `OU=AVD,OU=Computers,DC=contoso,DC=com`
- Ensure subnet has connectivity to domain controllers
- Review DSC extension logs on session hosts

#### FSLogix profiles not loading

- Verify storage account RBAC assignments (Entra ID scenarios)
- Check Kerberos configuration (Kerberos scenarios)
- Review FSLogix logs: `C:\ProgramData\FSLogix\Logs`
- Confirm storage private endpoint DNS resolution

#### Session hosts not registering to host pool

- Verify host pool registration token is valid
- Check session host can reach AVD service endpoints
- Review AVD agent logs: `C:\Program Files\Microsoft RDInfra\AgentInstall.txt`

#### Zero Trust private endpoints not working

- Confirm private DNS zones are linked to VNet
- Verify NSGs allow traffic from session hosts to private endpoints
- Test DNS resolution from session host

#### VM deployment fails with quota error

- Check subscription VM quota for the region
- Request quota increase through Azure Portal
- Consider using different VM size or region

## Cost Optimization

### Compute

- Use **D-series VMs** for general workloads (balanced cost/performance)
- Use **B-series VMs** for light workloads (burstable, lower cost)
- Enable **Autoscale** to scale down during off-hours
- Use **Azure Hybrid Benefit** for Windows licensing

### Storage

- Use **Standard storage** for most scenarios (ZRS for HA)
- Use **Premium** only for high-IOPS workloads (>5000 IOPS)
- Right-size file share quotas
- Enable **Storage Quota Automation** to avoid over-provisioning

### Networking

- Consolidate private endpoints where possible
- Use **VNet peering** instead of VPN for hub-spoke

## Additional Resources

- 📖 [Host Pool Deployment Guide](../../docs/solutions/host-pools/README.md) - Complete user guide
- 📖 [Parameters Reference](../../docs/reference/parameters.md) - All parameters explained
- 📖 [Features Guide](../../docs/reference/features.md) - Feature documentation
- 📖 [Troubleshooting Guide](../../docs/troubleshoot/README.md) - Common issues and solutions
- 🔧 [Azure Virtual Desktop Documentation](https://learn.microsoft.com/azure/virtual-desktop/)
- 🔧 [FSLogix Documentation](https://learn.microsoft.com/fslogix/)

## Support

For issues, questions, or contributions:

- **GitHub Issues:** [Azure/FederalAVD/issues](https://github.com/Azure/FederalAVD/issues)
- **Documentation:** [docs/](../../docs/)

## License

This project is licensed under the MIT License - see the [LICENSE](../../LICENSE) file for details.
