[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › FSLogix architecture
[Plan overview](README.md) · **FSLogix architecture**

# FSLogix architecture

Choose the identity, storage, container, and sharding combination for your session hosts. Review [naming conventions](../reference/naming-convention.md) and the [FSLogix Storage plan](../add-ons/fslogix-storage/plan.md) for storage naming and Azure NetApp Files.

For detailed implementation and credential boundaries, see [FSLogix storage design](fslogix-storage-design.md).

## FSLogix Profile Storage

This solution deploys and fully configures FSLogix profile storage, making it ready for immediate use post-deployment. Azure Files and Azure NetApp Files are the supported SMB storage services. The storage configuration varies based on your selected identity solution.

**Reference:** [FSLogix Overview - Microsoft Docs](https://docs.microsoft.com/en-us/fslogix/overview)

### Authorization and Identity Matrix

The identity rows describe Azure Files. The final row describes Azure NetApp Files, which the
Portal offers with AD DS and does not shard.

| Identity | Standard access | Selected-group boundary | Profile NTFS |
| --- | --- | --- | --- |
| AD DS | Default share permission | `fileshares` Azure RBAC; one role per group/share | Authenticated Users + Creator Owner |
| Entra Kerberos - Hybrid | Default share permission | `fileshares` Azure RBAC; synchronized Entra groups | Authenticated Users + Creator Owner |
| Entra Kerberos - Cloud Only | Default share permission | `fileshares` Azure RBAC; cloud security groups | Authenticated Users + Creator Owner |
| Entra Domain Services | Default share permission | Group NTFS ACLs on the share root | Selected groups + Creator Owner |
| Entra ID storage keys | Storage account key | Not supported | Not configured |
| Azure NetApp Files | SMB/Kerberos | Group NTFS ACLs | Selected groups + Creator Owner |

**`defaultSharePermission` means `StorageFileDataSmbShareContributor`.** When selected groups use
`fileshares` RBAC, FederalAVD changes it to `None`; otherwise the standard permission remains.

With `None`, selecting groups restricts the single account pair to those groups; it does not shard.

**Domain Integration Requirements:**

- **Azure Files with Active Directory Domain Services or Entra Domain Services**: The workgroup
  deployment VM uses explicit credentials and ADWS to create or manage storage account computer
  objects and, for Entra Domain Services, resolve group NTFS ACLs. AD DS selected groups use
  per-share Azure RBAC. The deployment VM itself is not domain-joined.
- **Azure Files with Entra Kerberos**: The storage account uses Entra Kerberos and the deployment VM
  remains in a workgroup. Selected groups use per-share Azure RBAC, so no hybrid group SID lookup or
  AD lookup credentials are required for `ShardPerms`.
- **Azure NetApp Files**: The temporary deployment VM is domain-joined because the NTFS workflow
  mounts SMB volumes and applies permissions through Windows file-system APIs.
- **Entra Id**: Storage account keys securely stored on session hosts using credential manager; no domain integration

### Object Specific Settings and Session-Host Identity

Object Specific Settings need traditional AD group SIDs on a domain-joined or hybrid-Entra joined host ([FSLogix FAQ](https://learn.microsoft.com/en-us/fslogix/overview-faq#can-i-use-object-specific-settings-with-microsoft-entra-id-cloud-only-identities-or-microsoft-entra-joined-virtual-machines-and-hybrid-identities)). FederalAVD's Entra Kerberos options use Entra-only joined hosts, even for hybrid users, so they can't use `ShardOSS`. Host-pool, additional-host, replacement and policy deployments reject OSS for those options instead of switching to permission sharding. The standalone storage add-on can provision OSS shards for separately managed hybrid-Entra joined hosts; see the [external-host storage workflow](../add-ons/fslogix-storage/identity.md#external-citrix-or-vdi-hosts-with-entra-kerberos-and-oss). Design detail: [Object Specific Settings and session-host identity](fslogix-storage-design.md#object-specific-settings-and-session-host-identity).

### Container Types

FSLogix containers can be configured in multiple ways:

| Container Type | Parameter Value | Use Case |
| --- | --- | --- |
| Profile Container | `ProfileContainer` | Standard user profile storage (recommended) |
| Profile & Office Container | `ProfileOfficeContainer` | Separate containers for profile and Office cache data |
| Cloud Cache Profile Container | `CloudCacheProfileContainer` | Copies the profile to every listed location; use when profiles must survive a regional outage |
| Cloud Cache Profile & Office Container | `CloudCacheProfileOfficeContainer` | Same, with a separate Office container |

**Parameter:** `fslogixContainerType`

### Sharding Options

**Do you need sharding?** Most host pools don't. One storage account holds every profile. Shard only when one account can't carry your users' load; FederalAVD then uses one Profile account (plus one Office account, if enabled) per user group.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/how-users-find-profiles-dark.png">
  <img alt="How a user finds their profile: with permission sharding the host tries every share and the user lands on the first one they can open; with Object Specific Settings the host maps each group to its share; with Cloud Cache the profile runs from the host&#x27;s local cache and every listed share gets a full copy. Put each user in exactly one shard group." src="../images/how-users-find-profiles.png">
</picture>

#### Two ways to shard

- **By permissions (`ShardPerms`).** Every session host lists every storage account. At sign-in, FSLogix tries them in order and uses the first one the user can open. Each group can open only its own account. Works on domain-joined and Entra-joined hosts (not with storage keys). Doesn't work with Cloud Cache.
- **By Object Specific Settings (`ShardOSS`).** Each session host gets a map: group A goes to account 1, group B to account 2. FSLogix sends each user straight to their group's account. Needs domain-joined hosts. Works with Cloud Cache.

Put each user in exactly one group. List the groups in `fslogixUserGroups` in shard order; group N uses account N.

**Parameter:** `fslogixShardOptions` (`None`, `ShardPerms`, `ShardOSS`)

#### What each setup supports

| Storage and session-host identity | No sharding | `ShardPerms`, no Cloud Cache | `ShardOSS`, no Cloud Cache | Cloud Cache + `ShardPerms` | Cloud Cache + `ShardOSS` |
| --- | --- | --- | --- | --- | --- |
| Azure Files + AD DS | Yes | Yes | Yes | No | Yes |
| Azure Files + Entra Domain Services | Yes | Yes | Untested\* | No | Untested\* |
| Azure Files + Entra Kerberos, hybrid users | Yes | Yes | No† | No | No† |
| Azure Files + Entra Kerberos, cloud-only users (Azure Commercial only) | Yes | Yes | No† | No | No† |
| Azure Files + storage account keys | Yes | No | No | No | No |
| Azure NetApp Files + AD DS | Yes | No | No | No | No |

"No sharding" works with a standard container or Cloud Cache.

\* The Portal allows this, but neither Microsoft nor FederalAVD has confirmed it. Validate group sync, SID lookup, and Object Specific Settings in your environment.

† FederalAVD joins Entra Kerberos session hosts to Microsoft Entra ID only. Microsoft states that Object Specific Settings need traditional AD SIDs and work with hybrid identities only on hybrid Entra joined VMs ([FSLogix FAQ](https://learn.microsoft.com/en-us/fslogix/overview-faq#can-i-use-object-specific-settings-with-microsoft-entra-id-cloud-only-identities-or-microsoft-entra-joined-virtual-machines-and-hybrid-identities)).

Cloud Cache writes to every location it lists, so permission shards would become copies of one profile. See [Cloud Cache and sharding](fslogix-storage-design.md#cloud-cache-and-sharding).
Cloud Cache setup and trade-offs: [FSLogix Cloud Cache](#fslogix-cloud-cache).

The optional Graph identity automates storage application updates and consent; it does not provide
FSLogix authorization, OSS eligibility, or group membership.

### Security Group Configuration

Define security groups that control access to FSLogix storage:

**User Groups (`fslogixUserGroups`):**

- Security groups required for restriction or any sharding mode
- AD DS and Entra Kerberos submit the group's Entra object ID for RBAC
- Entra Domain Services submits the group name for NTFS SID resolution
- Entra Kerberos hybrid groups must be AD-created and synchronized to Microsoft Entra ID
- Group order defines the matching shard order

**Admin Groups (`fslogixAdminGroups`):**

- Administrative groups that receive full control access to storage
- Optional but recommended for troubleshooting and management
- Can be AD groups, Entra DS groups, or Entra groups depending on identity solution

**Parameter Format:**

```bicep
fslogixUserGroups = [
  {
    name: '<first-user-group-name>' // Group name (AD or Entra)
    id: '<guid>'                 // Entra Object Id
  }
  {
    name: '<second-user-group-name>'
    id: '<guid>'
  }
]

fslogixAdminGroups = [
  {
    name: '<admin-group-name>'
    id: '<guid>'
  }
]
```

### Storage Service Options

**Azure Files:**

| Service Tier | Parameter Value | Performance | Features |
| --- | --- | --- | --- |
| Premium | `Premium` | See [Azure Files scale targets](https://learn.microsoft.com/azure/storage/files/storage-files-scale-targets) | SMB Multichannel automatically enabled, Zone-Redundant Storage (ZRS) support |
| Standard | `Standard` | Standard performance tier | Large file share option enabled |

Select backend `fslogixStorageService = 'AzureFiles'` and media with `fslogixProfileStorageTier`.

**Azure NetApp Files:**

| Service Tier | Parameter Value |
| --- | --- |
| Premium | `Premium` |
| Standard | `Standard` |

Select backend `fslogixStorageService = 'AzureNetAppFiles'` and service level with
`fslogixNetAppServiceLevel`. Backend values no longer contain media/service level.

**Azure NetApp Files Requirements:**

- `netAppVolumesSubnetResourceId` - Subnet delegated to Microsoft.Netapp/volumes
- Active Directory connection (new or existing via `existingSharedActiveDirectoryConnection`)
- Appropriate capacity pool sizing

The host pool form offers Azure NetApp Files only with AD DS. The FSLogix Storage add-on also accepts Entra Domain Services, which hasn't been validated end to end (see [#122](https://github.com/Azure/FederalAVD/issues/122)).

### Deployed Resources

**Storage Resources:**

- Azure Storage Account(s) with Azure Files shares (quantity depends on sharding configuration)
  - OR -
- Azure NetApp Account with Capacity Pool and Volume(s)
- Private Endpoints for secure access (optional)
- Encryption with customer-managed keys (optional)

**Configuration Resources:**

- Deployment Virtual Machine (for storage identity registration and NTFS configuration)
  - Network Interface and OS Disk
  - Remains in a workgroup for Azure Files; domain-joins only for Azure NetApp Files
  - Automatically removed after configuration is complete
- User Assigned Managed Identity
  - For Entra Kerberos: Can automate App Registration configuration via Microsoft Graph
  - For customer-managed keys: Access to Key Vault

The separately deployed [Storage Quota Manager add-on](../add-ons/storage-quota-manager/plan.md) can increase and decrease Azure Files share quotas for supported FileStorage provisioned v1 Premium and provisioned v2 Standard or Premium accounts, and StorageV2 pay-as-you-go Standard accounts.

**Backup Resources (optional):**

- Recovery Services Vault with Backup Policy
- Protected Item configuration for each file share

### FSLogix Cloud Cache

**Cloud Cache, in plain terms.** The profile runs from the session host's local disk, and FSLogix copies every change to each storage location you list, usually one in this region and one in another. If one location goes down, users keep working from the other.

**You don't need it for one region.** Zone-redundant Azure Files already survives a datacenter failure, and Microsoft says standard containers on highly available storage can be enough ([FSLogix FAQ](https://learn.microsoft.com/en-us/fslogix/overview-faq)). Use Cloud Cache when profiles must survive a regional outage.

#### What it costs

- Local disk: each signed-in user's cache can grow to the full profile size (`fslogixSizeInMBs`, 30,000 MB by default).
- Slower sign-out: FSLogix waits until every location has the user's latest changes.
- Sign-in needs storage: if no storage location is reachable when a user signs in, FederalAVD blocks the sign-in with the FSLogix error instead of running the profile only from the local disk (`HealthyProvidersRequiredForRegister = 1`, as Microsoft's Cloud Cache examples recommend).
- One region at a time per user. It's a copy, not load balancing.
- No permission sharding; shard with Object Specific Settings.

See Microsoft's [Cloud Cache overview](https://learn.microsoft.com/en-us/fslogix/concepts-fslogix-cloud-cache).

**Parameter Configuration:**

```bicep
fslogixContainerType = 'CloudCacheProfileContainer'             // Profile containers with Cloud Cache
// OR
fslogixContainerType = 'CloudCacheProfileOfficeContainer'       // Profile + Office containers with Cloud Cache
```

**Available Container Types:**

- `ProfileContainer` - FSLogix Profile Container (standard)
- `ProfileOfficeContainer` - FSLogix Profile & Office Container (standard)
- `CloudCacheProfileContainer` - FSLogix Cloud Cache Profile Container
- `CloudCacheProfileOfficeContainer` - FSLogix Cloud Cache Profile & Office Container

**Remote storage (Cloud Cache only):**

- `fslogixExistingRemoteProfileStorageAccountResourceIds` - Existing remote Azure Files Profile storage account resource IDs in Cloud Cache provider order.
- `fslogixExistingRemoteNetAppVolumeResourceIds` - Existing remote Azure NetApp Files volume resource IDs in Cloud Cache provider order.

## SMB Multichannel

This feature is automatically enabled when Azure Files Premium is selected for FSLogix storage. SMB Multichannel allows multiple network connections from each session host to the SMB share, significantly improving throughput for large files.

**Automatic Enablement:**

- Only supported with Azure Files Premium (`fslogixStorageService = 'AzureFiles'`, `fslogixProfileStorageTier = 'Premium'`)
- No additional configuration required
- Multiple connections established automatically between session hosts and storage

**Reference:** [SMB Multichannel Performance - Microsoft Docs](https://docs.microsoft.com/en-us/azure/storage/files/storage-files-smb-multichannel-performance)

**Next:** [FSLogix Storage plan](../add-ons/fslogix-storage/plan.md).
