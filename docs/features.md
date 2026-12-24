[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

# Features

This page describes individual FederalAVD capabilities. See
[Secure Endpoint Architecture](secure-endpoint-architecture.md) for how those capabilities combine
with customer-owned controls into an endpoint lifecycle and controlled AI service access layer.

## Zero Trust Architecture

This solution is designed to align with Microsoft's Zero Trust security principles for Azure Virtual Desktop. Zero Trust is a security framework that assumes breach and verifies each request as though it originates from an uncontrolled network. The implementation includes multiple layers of security controls that work together to protect your AVD environment.

**Reference:** [Apply Zero Trust principles to Azure Virtual Desktop](https://learn.microsoft.com/en-us/security/zero-trust/azure-infrastructure-avd)

### Key Zero Trust Capabilities

**Network Security:**

- Private endpoints provide private paths for configured Storage, Key Vault, Recovery Services, and other PaaS resources; disable public access separately where the boundary requires it
- Optional integration with Azure Firewall or Network Virtual Appliances for inspection

**Identity and Access:**

- Supports multiple identity solutions including Microsoft Entra ID (cloud-only and hybrid)
- Managed identities for many Azure resource operations; credential handling depends on the selected identity and FSLogix authentication path

**Data Protection:**

- Customer-managed encryption keys stored in Azure Key Vault Premium with HSM protection
- Encryption at rest for all managed disks and storage accounts
- TLS 1.2 encryption for data in transit
- Private connectivity for FSLogix profile containers

**Least Privilege Access:**

- Role-based access control (RBAC) with minimal permissions assigned
- Separation of duties between control plane and data plane resources
- Azure Policy enforcement for compliance and governance
- User assignment restrictions on application groups

**Monitoring and Threat Detection:**

- Azure Monitor integration for comprehensive logging
- Log Analytics workspace for centralized log collection
- Data Collection Rules for performance and diagnostic data
- Microsoft Defender for Cloud integration capabilities

**Configuration Management:**

- Immutable infrastructure through automated image builds
- Artifact-based software deployment with integrity verification

### Zero Trust Deployment Considerations

When deploying with Zero Trust principles:

1. **Disable Public Access**: Set `storagePublicNetworkAccess` and `keyVaultPublicNetworkAccess` to `Disabled`; independently enable `storagePrivateEndpoint` and `keyVaultPrivateEndpoint` with reachable subnets and DNS. Session hosts have no public IP addresses.
2. **Use Managed Identities**: Configure `artifactsUserAssignedIdentityResourceId` for artifact downloads instead of storage account keys
3. **Implement Network Segmentation**: Deploy session hosts to dedicated subnets with restrictive NSG rules
4. **Enable Monitoring**: Configure Log Analytics workspace for all diagnostic logs and performance data
5. **Apply Encryption**: Enable customer-managed keys for disks and storage accounts using Key Vault
6. **Secure Bastion Access**: Use Azure Bastion for administrative access instead of RDP over public internet

For detailed guidance on implementing Zero Trust for AVD, refer to Microsoft's comprehensive documentation linked above.

> **Federal Zero Trust mandates:** For federal deployments, Zero Trust is not optional — it is required by [OMB M-22-09](https://www.whitehouse.gov/wp-content/uploads/2022/01/M-22-09.pdf) (Federal Zero Trust Strategy) and the [CISA Zero Trust Maturity Model v2.0](https://www.cisa.gov/resources-tools/resources/zero-trust-maturity-model) for civilian agencies, and by the [DoD Zero Trust Strategy](https://dodcio.defense.gov/Portals/0/Documents/Library/ZTStrategy.pdf) for DoD components. This solution provides capabilities across all five CISA ZTMM pillars (Identity, Devices, Networks, Applications & Workloads, Data). See the **[Compliance Control Mapping](compliance.md)** page for the full federal ZT standard mapping, control-by-control NIST SP 800-53 / FedRAMP High and DoD SRG IL4/IL5 coverage, and the exact parameters required for each framework.

## Host Pool Management Approaches

FederalAVD supports two Azure Virtual Desktop host-pool management approaches. Choose the approach
before deployment because Azure Virtual Desktop does not support converting an existing host pool
between them.

| Capability | Standard host pool | Automated host pool |
| --- | --- | --- |
| Session-host lifecycle owner | FederalAVD, Session Host Replacer, or customer automation | Azure Virtual Desktop |
| Supported pool types | Pooled and personal | Pooled only |
| Supported clouds | Commercial, Government, Secret, and Top Secret | Commercial only |
| API status | Generally available APIs | Preview `2025-11-01-preview` API |
| VM configuration | Supplied whenever VMs are deployed or replaced | Persisted in Session Host Configuration |
| Image updates | Customer-owned replacement process or Session Host Replacer | Native Session Host Update |
| Capacity scaling | Fixed capacity or power-management scaling | Fixed capacity, power management, or dynamic create/delete scaling |
| Availability | Zones, Availability Sets, or no infrastructure redundancy | Zones or no infrastructure redundancy; Availability Sets are not exposed by the preview API |

### Standard Host Pools

Standard host pools preserve direct control of VM creation, naming, extensions, replacement timing,
and rollback. They support persistent hosts maintained in place or image-managed fleets whose VMs
are replaced manually, through customer automation, or with Session Host Replacer.

### Automated Host Pools

Automated host pools use Azure Virtual Desktop Session Host Configuration and Session Host
Management to create, update, scale, and delete session-host VMs from persistent desired state.
FederalAVD supplements the preview service with resource-group-scoped Azure Policy for settings such
as disk controls, monitoring, FSLogix configuration, private customizations, and ordered VM
Application assignments.

Dynamic autoscaling can use `CreateDeletePowerManage` schedules to create and delete hosts as demand
changes instead of only starting and stopping an existing fleet. Policy assignment is eventually
consistent, so an AVD host reporting `Available` does not by itself prove that every policy-deployed
configuration has completed. Validate policy compliance before admitting users.

Do not attach Session Host Replacer or external VM lifecycle automation to an automated host pool;
Azure Virtual Desktop must remain the sole owner of its managed VMs.

See [Choose a Host Pool Management Approach](host-pool-management.md) and the
[Automated Host Pool deployment guide](../deployments/automatedHostPools/README.md) for the complete
decision matrix, prerequisites, parity boundaries, and operating model.

## Multi-Subscription Support

This solution supports deploying Azure Virtual Desktop resources across multiple Azure subscriptions, enabling flexible resource organization, cost management, and adherence to organizational governance policies. You can separate the control plane, monitoring infrastructure, and compute resources into different subscriptions based on your requirements.

### Supported Deployment Patterns

**Control Plane and Monitoring in Separate Subscriptions:**

- AVD workspace, host pools, and application groups deployed to a control plane subscription
- Log Analytics workspace and monitoring resources deployed to a monitoring subscription
- Session hosts, storage accounts, and associated compute resources deployed to the current deployment subscription
- Ideal for centralized AVD control plane management with separate monitoring infrastructure

**Control Plane in Separate Subscription:**

- AVD control plane resources in one subscription
- Monitoring, session hosts, storage, and compute resources in the deployment subscription
- Useful for organizations with dedicated subscriptions for AVD management resources

### Configuration Parameters

Use the following subscription ID parameters in your parameter files or through the deployment UI:

| Parameter | Purpose | Default Behavior |
| --- | --- | --- |
| `controlPlaneSubscriptionId` | Subscription for AVD control plane resources (workspace, host pools, application groups) | Current deployment subscription if not specified |
| `monitoringSubscriptionId` | Subscription for Log Analytics workspace and monitoring resources | Current deployment subscription if not specified |

**Note:** Session hosts, storage accounts, and all other resources are deployed to the current deployment subscription context. To deploy these resources to a different subscription, you must run the deployment from that target subscription.

### Prerequisites for Multi-Subscription Deployments

1. **Service Principal or User Permissions**: The identity deploying the solution must have appropriate permissions (Contributor or equivalent) in all target subscriptions
2. **Network Connectivity**: If resources are in different subscriptions, ensure proper virtual network connectivity (peering, hub-spoke, or vWAN)
3. **Resource Provider Registration**: Required Azure resource providers must be registered in each subscription
4. **Azure Policy Compliance**: Ensure any subscription-level policies allow the required resource deployments

### Example Configuration

**Bicep Parameter File:**

```bicep
controlPlaneSubscriptionId = '11111111-1111-1111-1111-111111111111'   // Control plane subscription
monitoringSubscriptionId = '22222222-2222-2222-2222-222222222222'     // Monitoring subscription
// Session hosts and storage deploy to the current deployment subscription (where you run the deployment)
```

**Benefits:**

- **Cost Management**: Separate billing and cost tracking per workload or department
- **Governance**: Apply different Azure Policies and compliance requirements per subscription
- **Quota Management**: Distribute resources across subscriptions to avoid quota limitations
- **Security Boundaries**: Implement subscription-level isolation for sensitive workloads
- **Scale**: Overcome subscription-level resource limits by distributing components

**Considerations:**

- Cross-subscription resource references require proper RBAC assignments
- Networking between subscriptions requires virtual network peering or connectivity through a hub
- Private endpoints work across subscriptions but require proper network line-of-sight
- Managed identity assignments may need to span subscription boundaries
- To deploy session hosts and storage to a different subscription than monitoring/control plane, run the deployment from that target subscription context

## Identity Solutions

This solution supports five different identity configurations to meet various organizational requirements. The `identitySolution` parameter determines how user authentication, session host domain membership, and azure files authentication are handled.

![Identity and profile storage picker: AD DS and Entra Domain Services use domain-joined hosts; Entra Kerberos hybrid, Entra Kerberos cloud-only (Azure Commercial only) and Entra ID storage keys use Entra joined hosts. Azure Files supports the displayed sharding choices, Azure NetApp Files uses no sharding, and Entra Domain Services OSS is live-untested. FSLogix Profile Container is the recommended default, and OneDrive is available in every cloud with cloud-specific endpoints.](images/identity-profile-storage.png)

In the Portal form, choose **Session Host Join Type** under **Session Hosts > Virtual Machine Identity**. For **Microsoft Entra joined** hosts that use FSLogix, also choose **FSLogix Authentication Method** on **User Profiles**. The form sets `identitySolution` from those choices.

### Active Directory Domain Services (ADDS)

This is the traditional hybrid identity model where both user accounts and session hosts exist in the same Active Directory domain.

**Requirements:**

- Active Directory Domain Services domain controllers deployed in Azure or on-premises
- Entra Id Connect for identity synchronization
- Network connectivity between Azure and on-premises (VPN/ExpressRoute) if domain controllers are not deployed to Azure.
- Custom DNS configuration pointing to domain controllers

**Session Host Behavior:**

- Session hosts are domain-joined to the Active Directory domain
- Users authenticate using their traditional domain credentials
- Group Policy can be applied from domain controllers

**FSLogix Storage:**

- Supports both Azure Files and Azure NetApp Files
- Azure Files storage accounts are registered in Active Directory by creating storage computer
  objects; the temporary deployment VM remains in a workgroup
- Azure NetApp Files domain integration still requires the temporary deployment VM to join the domain
- Kerberos authentication with AES256 for Azure Files; created Azure NetApp Files AD connections separately enable AES encryption
- See [FSLogix Profile Storage](#fslogix-profile-storage) section below for complete configuration details

**Parameter Configuration:**

Use a Key Vault reference for the domain-join password; keep the secret out of the documentation and parameter file. The host-pool template reads the `DomainJoinUserPassword` secret from `existingCredentialsKeyVaultResourceId` when the password parameter is empty.

```bicep
identitySolution = 'ActiveDirectoryDomainServices'
domainName = 'contoso.com'                                   // Required: Domain FQDN
domainJoinUserPrincipalName = 'svc-avd@contoso.com'          // Required (unless existingCredentialsKeyVaultResourceId is provided)
domainJoinUserPassword = ''                                  // Keep empty when using the Key Vault reference
existingCredentialsKeyVaultResourceId = '<resourceId>'       // Key Vault containing DomainJoinUserPassword
vmOUPath = 'OU=AVD,OU=Computers,DC=contoso,DC=com'           // Optional: Session hosts; storage objects inherit this when fslogixOUPath is empty
```

### Entra Domain Services

This cloud-managed domain service option provides domain services without requiring on-premises domain controllers.

**Requirements:**

- Entra Domain Services (managed domain)
- User accounts can be native to Entra Id or be synchronized from Active Directory Domain Services
- Virtual network integration with Entra Id Domain Services

**Session Host Behavior:**

- Session hosts are domain-joined to the Entra Domain Services managed domain
- Users authenticate using synchronized identities
- Managed Group Policy through Entra Id Domain Services

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Azure Files storage accounts are registered with Entra Domain Services; the temporary deployment
  VM remains in a workgroup and uses explicit credentials for directory operations
- See [FSLogix Profile Storage](#fslogix-profile-storage) section below for complete configuration details

**Parameter Configuration:**

```bicep
identitySolution = 'EntraDomainServices'
domainName = 'contoso.com'                                   // Required: Domain FQDN
domainJoinUserPrincipalName = 'svc-avd@contoso.com'          // Required (unless existingCredentialsKeyVaultResourceId is provided)
domainJoinUserPassword = ''                                  // Keep empty when using the Key Vault reference
existingCredentialsKeyVaultResourceId = '<resourceId>'       // Key Vault containing DomainJoinUserPassword
vmOUPath = 'OU=AADDC Computers,DC=contoso,DC=com'            // Optional: Session hosts; storage objects inherit this when fslogixOUPath is empty
```

### Entra Kerberos (Hybrid)

This hybrid approach allows session hosts to be Entra joined while still supporting traditional Active Directory user accounts for Azure Files access.

**Requirements:**

- On-premises Active Directory Domain Services
- Entra Id Connect with Password Hash Synchronization or Pass-through Authentication
- Entra Id Kerberos functionality enabled
- No AD lookup account or helper-VM domain-controller connectivity for Azure Files group restrictions.
  Selected Entra groups are authorized to matching file shares through Azure RBAC.

**Session Host Behavior:**

- Session hosts are Entra Id joined (not domain-joined)
- Users authenticate with Entra Id credentials that are synced from Active Directory
- Device management through Intune (if `intuneEnrollment = true`)

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Storage accounts use Entra Id Kerberos authentication
- User accounts must exist in Active Directory (synchronized to Entra Id)
- See [FSLogix Profile Storage](#fslogix-profile-storage) section below for complete configuration details

> [!IMPORTANT]
> Hybrid group restriction uses per-share Azure RBAC and does not require an AD lookup account,
> domain credentials, or helper-VM domain-controller connectivity. A Graph identity is optional for
> storage application and consent automation.
>
> See [Entra Kerberos for Azure Files with Hybrid Identities](entra-kerberos-hybrid.md).

**Parameter Configuration:**

```bicep
identitySolution = 'EntraKerberos-Hybrid'
fslogixAppUpdateUserAssignedIdentityResourceId = '<resourceId>' // Optional: manifest and consent automation
```

### Entra Kerberos (Cloud-Only)

This is a pure cloud identity solution using only Entra Id identities with no on-premises dependencies.

**Requirements:**

- Entra Id tenant with user accounts
- No on-premises Active Directory required

**Session Host Behavior:**

- Session hosts are Entra Id joined
- Users authenticate with Entra Id credentials
- Device management through Intune (if `intuneEnrollment = true`)

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Storage accounts use Entra Kerberos authentication
- See [FSLogix Profile Storage](#fslogix-profile-storage) section below for complete configuration details

> [!IMPORTANT]
> For Entra Kerberos with Cloud Only Identities, this solution can automate the required App Registration updates (Private Link URIs, group support tag, and admin consent), if you provide a User Assigned Managed Identity with the correct permissions.
>
>
> See [Entra Kerberos Cloud Only Support for Azure Files](entra-kerberos-cloud-only.md) for details on the required permissions and manual steps if you choose not to use the automation.

**Limitations:**

- **Azure Commercial only.** Microsoft supports Entra Kerberos for cloud-only identities only in Azure Public regions, so this option is not available in Azure Government, Secret, or Top Secret. See [regional availability](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable#regional-availability-for-microsoft-entra-kerberos).

**Parameter Configuration:**

```bicep
identitySolution = 'EntraKerberos-CloudOnly'
fslogixAppUpdateUserAssignedIdentityResourceId = '<resourceId>' // Optional: Required for automated configuration
```

### Entra Id (using Storage Account Keys)

**Configuration:** `identitySolution = 'EntraId'`

This is a pure cloud identity solution using only Entra Id identities with no on-premises dependencies.

**Requirements:**

- Entra Id tenant with user accounts
- No on-premises Active Directory required
- Optional: Intune enrollment for device management

**Session Host Behavior:**

- Session hosts are Entra Id joined
- Users authenticate with Entra Id credentials
- Device management through Intune (if `intuneEnrollment = true`)

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Session hosts use storage account keys for authentication (no Kerberos)
- Single storage account only - no sharding or NTFS permissions
- See [FSLogix Profile Storage](#fslogix-profile-storage) section below for complete configuration details

**Parameter Configuration:**

```bicep
identitySolution = 'EntraId'
```

## FSLogix Profile Storage

This solution deploys and fully configures FSLogix profile storage, making it ready for immediate use post-deployment. Azure Files and Azure NetApp Files are the supported SMB storage services. The storage configuration varies based on your selected identity solution.

**Reference:** [FSLogix Overview - Microsoft Docs](https://docs.microsoft.com/en-us/fslogix/overview)

### Authorization and Identity Matrix

The identity rows describe Azure Files. The final row describes Azure NetApp Files, which the
Portal offers with AD DS and does not shard.

| Identity | Standard access | Selected-group boundary | Profile NTFS | Sharding |
| --- | --- | --- | --- | --- |
| AD DS | Default share permission | `fileshares` Azure RBAC; one role per group/share | Authenticated Users + Creator Owner | `None`, `ShardPerms`, `ShardOSS` |
| Entra Kerberos - Hybrid | Default share permission | `fileshares` Azure RBAC; synchronized Entra groups | Authenticated Users + Creator Owner | `None`, `ShardPerms` |
| Entra Kerberos - Cloud Only | Default share permission | `fileshares` Azure RBAC; cloud security groups | Authenticated Users + Creator Owner | `None`, `ShardPerms` |
| Entra Domain Services | Default share permission | Group NTFS ACLs on the share root | Selected groups + Creator Owner | `None`, `ShardPerms`, `ShardOSS` |
| Entra ID storage keys | Storage account key | Not supported | Not configured | `None` |
| Azure NetApp Files | SMB/Kerberos | Group NTFS ACLs | Selected groups + Creator Owner | `None` |

**`defaultSharePermission` means `StorageFileDataSmbShareContributor`.** When selected groups use
`fileshares` RBAC, FederalAVD changes it to `None`; otherwise the standard permission remains.

**Azure Files selection behavior:**

| Selection | Storage layout | Authorization | FSLogix configuration |
| --- | --- | --- | --- |
| `None`, no groups | One Profile/Office account pair | Standard share permission | `VHDLocations` or Cloud Cache `CCDLocations` |
| `None`, groups | One Profile/Office account pair | Every selected group receives access to that pair | `VHDLocations` or Cloud Cache `CCDLocations` |
| `ShardPerms` | One account pair per ordered group | Group N receives access only to shard N | Ordered `VHDLocations`; denied shares are skipped. Cloud Cache is rejected with `ShardPerms`. |
| `ShardOSS` | One account pair per ordered group | Identity-specific share/NTFS boundary above | Host-side group SID mappings to `VHDLocations` or Cloud Cache `CCDLocations` |

Cloud Cache support by identity:

| Identity | Standard `VHDLocations` | Cloud Cache `CCDLocations` |
| --- | --- | --- |
| AD DS | `None`, `ShardPerms`, `ShardOSS` | `None`, `ShardOSS` |
| Entra Domain Services | `None`, `ShardPerms`, `ShardOSS` eligible; OSS is live-untested | `None`, `ShardOSS` eligible; OSS is live-untested |
| Entra Kerberos Hybrid | `None`, `ShardPerms` | `None`; `ShardPerms` is rejected |
| Entra Kerberos Cloud Only | `None`, `ShardPerms` | `None`; `ShardPerms` is rejected |
| Entra ID storage keys | `None` | `None` |
| Azure NetApp Files | `None` only | `None` only |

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

User identity, session-host join, and Azure Files authentication are separate choices.
Synchronized groups can have traditional AD SIDs without the session host being AD-domain joined.
Microsoft [explicitly excludes OSS on Entra-only joined VMs with hybrid identities](https://learn.microsoft.com/en-us/fslogix/overview-faq#can-i-use-object-specific-settings-with-microsoft-entra-id-cloud-only-identities-or-microsoft-entra-joined-virtual-machines-and-hybrid-identities).
Hybrid synchronized identities support OSS when the VM is **hybrid-Entra joined**, not merely when
the users or storage authentication are described as hybrid.

FederalAVD's current `EntraKerberos-Hybrid` mode means **hybrid users on Entra-only joined hosts**.
It does not create hybrid-Entra joined hosts. Therefore:

| Current FederalAVD host identity with Azure Files | OSS (`ShardOSS`) | Alternative |
| --- | --- | --- |
| `ActiveDirectoryDomainServices` / `EntraDomainServices` | Eligible with traditional domain user/group SIDs | OSS, or permission-based sharding without Cloud Cache. Entra Domain Services OSS requires live validation. |
| `EntraKerberos-Hybrid` / `EntraKerberos-CloudOnly` | Rejected | `ShardPerms` without Cloud Cache, or no sharding |
| `EntraId` (storage keys) | Rejected | No sharding |

Entra Domain Services group synchronization, SID resolution, and OSS behavior require validation in
the target environment; form eligibility alone does not establish a successful deployment.
See [Cloud Cache and sharding](design.md#cloud-cache-and-sharding) for replica and provider limits.

Successful AD SID lookup, a Kerberos server object, partial/full Kerberos tickets, or working
Azure Files access does not establish supported OSS identity context. Entra-only clients can
[access on-premises resources](https://learn.microsoft.com/en-us/entra/identity/devices/device-sso-to-on-premises-resources);
this restriction is not a claim that Windows cannot query AD or resolve SIDs.

Microsoft's standard Azure Files Entra Kerberos flow supports Entra joined **or hybrid-Entra joined**
clients, not AD-only joined clients. Hybrid join with Entra Kerberos can avoid registering each storage
account in AD and can serve migration goals. AD DS storage authentication remains a straightforward
choice for an AD-centric deployment. The current combined FederalAVD host-pool identity parameter
does not expose a separate hybrid-device-join plus Entra-Kerberos configuration.

Host-pool, additional-session-host, replacement, and policy configuration enforce this
boundary even when parameter files bypass the Portal. Requested OSS fails explicitly; it is not
silently converted to permission-based sharding. Disabled session-host FSLogix configuration ignores
OSS groups. Standalone storage provisioning is separate: it does not configure session hosts and
does not itself establish OSS eligibility. It can provision Entra Kerberos hybrid storage with
`ShardOSS` for independently managed, supported hybrid-Entra joined Citrix/VDI hosts; see the
[external-host storage workflow](../deployments/add-ons/fslogixStorage/README.md#external-citrix-or-vdi-hosts-with-entra-kerberos-and-oss).

### Container Types

FSLogix containers can be configured in multiple ways:

| Container Type | Parameter Value | Use Case |
| --- | --- | --- |
| Profile Container | `ProfileContainer` | Standard user profile storage (recommended) |
| Profile & Office Container | `ProfileOfficeContainer` | Separate containers for profile and Office cache data |
| Cloud Cache Profile Container | `CloudCacheProfileContainer` | Active/active redundancy with local caching |
| Cloud Cache Profile & Office Container | `CloudCacheProfileOfficeContainer` | Cloud Cache for both profile and Office data |

**Parameter:** `fslogixContainerType`

### Sharding Options

Azure Files sharding distributes user profiles across multiple storage accounts to address performance or capacity limits. Azure NetApp Files uses `None`; restricting its access to selected groups is not sharding.

| Sharding Option | Parameter Value | Description | Identity Solution Support |
| --- | --- | --- | --- |
| None | `None` | Single storage account for all users | All identity solutions |
| Sharding with Permissions | `ShardPerms` | Multiple storage accounts with group-based authorization: Azure RBAC for AD DS and Entra Kerberos, NTFS group ACLs for Entra Domain Services | All except EntraId |
| Sharding with Object Specific Settings | `ShardOSS` | Multiple storage accounts using FSLogix's Object Specific Settings registry configuration | AD DS and Entra Domain Services in current FederalAVD host deployments; Entra Domain Services OSS is live-untested |

**Parameter:** `fslogixShardOptions`

**Sharding prerequisites:**

| Mode | Required inputs | Identity prerequisite | Host prerequisite |
| --- | --- | --- | --- |
| `None` with groups | One or more ordered security groups | Group source must match the identity row above | None |
| `ShardPerms` | One group per shard, in stable order | AD DS/Entra groups, or Entra DS groups as applicable | Entra-only hosts are supported for Entra Kerberos |
| `ShardOSS` | One group per shard plus matching host-side SID/path mapping | Traditional AD group SIDs | Supported domain-backed VDI; Entra Domain Services is untested live. FederalAVD rejects OSS for Entra-only hosts. |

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
| Premium | `Premium` | Up to 100,000 IOPS per share, sub-millisecond latency | SMB Multichannel automatically enabled, Zone-Redundant Storage (ZRS) support |
| Standard | `Standard` | Standard performance tier | Large file share option enabled |

Select backend `fslogixStorageService = 'AzureFiles'` and media with `fslogixProfileStorageTier`.

**Azure NetApp Files:**

| Service Tier | Parameter Value | Performance | Compatibility |
| --- | --- | --- | --- |
| Premium | `Premium` | Up to 450,000 IOPS | ADDS only |
| Standard | `Standard` | Up to 320,000 IOPS | ADDS only |

Select backend `fslogixStorageService = 'AzureNetAppFiles'` and service level with
`fslogixNetAppServiceLevel`. Backend values no longer contain media/service level.

**Azure NetApp Files Requirements:**

- `netAppVolumesSubnetResourceId` - Subnet delegated to Microsoft.Netapp/volumes
- Active Directory connection (new or existing via `existingSharedActiveDirectoryConnection`)
- Appropriate capacity pool sizing
- Only supported with Active Directory Domain Services identity solution

### Storage Account Naming and Organization

The solution automatically generates storage account names based on:

- a name prefix - 'fslogix'
- a unique string deterministically generated from the storage resource group id guaranteeing uniqueness across the Azure environment.
- Index numbers for sharded configurations

**FSLogix Storage Index:**

The `fslogixStorageIndex` parameter (0-99) allows you to:

- Deploy additional storage accounts for capacity expansion
- Create storage accounts with non-overlapping name ranges

### Cloud Cache Configuration

For business continuity, you can configure Cloud Cache with remote storage accounts:

- `fslogixExistingRemoteProfileStorageAccountResourceIds` - Storage accounts in different regions
- `fslogixExistingRemoteNetAppVolumeResourceIds` - NetApp volumes in different regions

This supports active/active disaster recovery configurations as documented in the FSLogix Cloud Cache guidance.

### Azure NetApp Files Integration

When using Azure NetApp Files (`fslogixStorageService = 'AzureNetAppFiles'`):

**Requirements:**

- `netAppVolumesSubnetResourceId` - Subnet delegated to Microsoft.Netapp/volumes
- Active Directory connection configuration
- Appropriate capacity pool sizing

**Performance Tiers:**

- **Standard:** Up to 320,000 IOPS
- **Premium:** Up to 450,000 IOPS

**Domain Integration:**

- `existingSharedActiveDirectoryConnection` - Use existing AD connection or create new one
- Supports the same identity solutions as Azure Files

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

**Management Resources (Azure Files Premium only):**

- Function App for automatic quota increase management (see [Storage Quota Manager Add-On](../deployments/add-ons/storageQuotaManager/README.md))
- App Service Plan, Application Insights, and metadata storage account

**Backup Resources (optional):**

- Recovery Services Vault with Backup Policy
- Protected Item configuration for each file share

## GPU Drivers & Settings

When an appropriate VM size is selected, this solution will automatically deploy the appropriate virtual machine extension to install the graphics driver and configure the recommended registry settings.

Supported GPU VM families:

| Series | GPU | Driver Extension |
| --- | --- | --- |
| NVads-A10 v5 (`*_A10_v5`) | NVIDIA A10 | NvidiaGpuDriverWindows |
| NVv4 (`*as_v4`) | AMD Radeon Instinct MI25 | AmdGpuDriverWindows |
| NVads V710 v5 (`*_V710_v5`) | AMD Radeon Pro V710 | AmdGpuDriverWindows |

> **Note:** NVv4-series is scheduled for retirement on September 30, 2026. Migrate to NVads-A10 v5 or NVads V710 v5.

**Reference:** [Configure GPU Acceleration - Microsoft Docs](https://docs.microsoft.com/en-us/azure/virtual-desktop/configure-vm-gpu)

**Deployed Resources:**

- Virtual Machines Extensions
  - AmdGpuDriverWindows
  - NvidiaGpuDriverWindows
  - CustomScriptExtension

## Azure Compute Gallery VM Applications

FederalAVD can publish selected artifact ZIP packages as immutable Azure Compute Gallery VM
Application versions. VM Applications keep independently versioned software outside the session-host
image and provide explicit install, optional update, and remove behavior.

The workflow deliberately separates four controls:

1. **Prepare:** `Update-ImageArtifacts.ps1` packages and uploads artifacts to Image Management
  storage.
2. **Publish:** `Publish-VMApplications.ps1` publishes only applications declared in
  `vmApplications.json` and returns immutable application-version resource IDs.
3. **Assign:** Host-pool parameters, Azure Policy, direct assignment, or customer automation select
  the versions and installation order.
4. **Converge:** Creation-time `applicationProfile` assignments execute during VM provisioning;
  assignments and remediation on existing VMs converge asynchronously.

Uploading an artifact does not publish or install it, and publishing a version does not assign it.
This separation prevents ordinary artifact refreshes from silently changing session hosts.

**Key capabilities:**

- Manifest-driven publication with semantic `Major.Minor.Patch` versions
- Managed-identity-backed package access without persisted SAS tokens
- Regional replication and an optional `latest` version selector
- Idempotency checks that reject attempts to mutate an existing version
- Install, update, and remove lifecycle commands
- Ordered assignment of up to 25 applications to current and future automated session hosts

For automated host pools, FederalAVD's Modify policy owns the complete ordered VM Application
declaration and adds it to new VM create requests. Applications install during VM provisioning
before dependent extensions and AVD-owned session-host configuration. Set
`treatFailureAsDeploymentFailure` to `true` when an installation failure must fail VM provisioning.
Assignment changes and newly published versions selected through `latest` require an intentional
policy remediation or VM update for existing hosts; those operations are asynchronous. For standard
host pools, use direct creation-time assignment, customer-owned fleet automation, or the
[Session Host Policy add-on](../deployments/add-ons/sessionHostPolicy/README.md), which applies an
ordered list to every VM in a dedicated session-host resource group.

Creation-time VM Application assignment can provide software before first logon. Use an image when
software changes with the OS baseline or is required as part of the base image. Keep policy,
configuration, security onboarding, and shared host dependencies in their existing image,
customization, or endpoint-management workflows.

See [Publish Artifact Packages as VM Applications](vm-applications.md) for package eligibility,
manifest fields, publication, versioning, assignment, and air-gapped considerations.

## Add-Ons

This solution includes optional add-ons that extend the base AVD deployment with advanced lifecycle management and automation capabilities. Add-ons are deployed separately after the main hostpool deployment and can be enabled or disabled independently.

### Storage Quota Manager

Automatically monitors and increases Azure Files Premium file share quotas for FSLogix profile storage to prevent capacity exhaustion.

**Key Features:**

- Monitors all file shares in a specified storage resource group
- Smart tiered scaling: 100GB increments for shares <500GB, 500GB increments for larger shares
- Automatic discovery of storage configuration
- Configurable timer schedule (default: every 15 minutes)
- Application Insights integration for monitoring
- Support for private endpoints and customer-managed encryption

**Use Cases:**

- Production AVD environments with FSLogix profiles on Azure Files Premium
- Growing user populations requiring proactive storage capacity management
- Compliance scenarios requiring automated capacity management

**Documentation:** [Storage Quota Manager Add-On](../deployments/add-ons/storageQuotaManager/README.md)

### Session Host Replacer

Automatically detects new Compute Gallery image versions and performs controlled replacement of
session hosts in standard host pools.

**Key Features:**

- Image version tracking and automatic updates
- `SideBySide` mode adds and validates replacement hosts before removing old hosts; capacity can
  temporarily double. Readiness gates protect capacity, not uninterrupted sessions or application correctness.
- `DeleteFirst` mode removes eligible hosts before adding replacements to reduce temporary cost,
  quota, and subnet requirements at the expense of a temporary capacity reduction
- A guarded one-time maintenance request temporarily expedites configured DeleteFirst behavior,
  can notify and explicitly sign out users, and supports an authorized full-pool outage including
  a one-host pool without redeploying the replacer
- Graceful session draining with configurable grace period (default: 24 hours)
- Progressive scale-up, configurable batch ceilings, and per-cycle deletion limits
- Availability safety floors that preserve the active scaling target in `SideBySide`, plus a
  60-minute pre-RampUp and active-hours destructive-work freeze for `DeleteFirst`
- Optional shutdown retention for rapid rollback in `SideBySide` mode
- Auto-detected target capacity or an explicit target session-host count
- Dedicated-host assignment and hostname preservation in `DeleteFirst` mode
- Exact-name and dedicated-host preservation during a maintenance override, with autoscale disabled and
  durable request replay protection
- Tag-based opt-in model for controlled automation
- Entra device cleanup required for exact-name `DeleteFirst` and maintenance-override replacement of
  Microsoft Entra joined hosts and optional for domain-joined or hybrid-joined hosts
- Optional Intune cleanup, highly recommended before exact-name reuse for
  Intune-enrolled Entra-joined or hybrid-joined hosts
- Template Spec integration for consistent deployments

Session Host Replacer does not support automated host pools because Azure Virtual Desktop owns the
VM lifecycle for those pools. Use native Session Host Update instead.

**Use Cases:**

- Continuous image updates without manual intervention
- Maintaining fleet health and security compliance
- Large-scale AVD deployments requiring automated lifecycle management
- Organizations with frequent OS and application patching requirements

**Documentation:** [Session Host Replacer Add-On](../deployments/add-ons/sessionHostReplacer/README.md)

### Run Commands on VMs

Execute one or multiple scripts on selected virtual machines from a resource group using Azure Run Command.

**Key Features:**

- Execute scripts from public URLs or Base64-encoded content
- Target multiple VMs in a single deployment
- Support for both PowerShell and shell scripts
- Built on Azure Run Command for secure execution
- Minimal permissions required (Virtual Machine Contributor)

**Use Cases:**

- Batch configuration changes across session hosts
- Emergency troubleshooting and remediation
- Software deployment or updates outside of normal imaging process
- One-time maintenance tasks across multiple VMs

**Documentation:** [Run Commands on VMs Add-On](../deployments/add-ons/runCommandsOnVms/README.md)

### Update Storage Account Key on Session Hosts

Update FSLogix storage account keys on session hosts to support Entra ID-only identities with FSLogix and enable regular key rotation for enhanced security.

**Key Features:**

- Updates FSLogix registry configuration with new storage account keys
- Supports key rotation workflows
- Targets multiple session hosts in a single deployment
- Uses Azure Run Command for secure key distribution
- Compatible with Entra ID-only (cloud-only) identity scenarios

**Use Cases:**

- Regular storage account key rotation for security compliance
- FSLogix configuration updates in Entra ID-only environments
- Automated key distribution after manual or automated key rotation
- Security incident response requiring immediate key rotation

**Documentation:** [Update Storage Account Key on Session Hosts Add-On](../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md)

## Resiliency

This solution provides multiple layers of resiliency to ensure high availability and disaster recovery capabilities for your Azure Virtual Desktop environment. These features work together to protect against infrastructure failures, regional outages, and data loss.

### Availability Zones and Availability Sets

Deploy session hosts across Availability Zones or Availability Sets to provide infrastructure-level redundancy and higher SLAs. This feature is available for both **pooled** and **personal** host pools. For pooled pools, the benefit is that a failure event does not affect all users simultaneously. For personal pools, the benefit is the same at the organizational level — not all users' VMs are taken offline at once — though individual users are still tied to their assigned VM.

**Availability Options:**

- **Availability Zones**: Physically separate datacenters within an Azure region (SLA: 99.99%)
- **Availability Sets**: Logical grouping to protect against rack-level failures (SLA: 99.95%)
- **No Redundancy**: Single virtual machine deployment (SLA: 99.9% with Premium SSD)

**Reference:** [Availability options for Azure Virtual Machines](https://docs.microsoft.com/en-us/azure/virtual-machines/availability)

**Parameter Configuration:**

```bicep
availability = 'AvailabilityZones'         // Deploy across availability zones
availabilityZones = ['1', '2', '3']        // Use zones 1, 2, and 3
// OR
availability = 'AvailabilitySets'          // Deploy to availability sets
// OR  
availability = 'None'                      // No infrastructure redundancy
```

**Deployed Resources:**

- Availability Set(s) (when using availability sets)
- Virtual machines distributed across zones or availability sets

### Zone Redundant Storage

Azure Files storage accounts for FSLogix can be configured with Zone-Redundant Storage (ZRS) using the `fslogixProfileStorageRedundancy` parameter. ZRS replicates data synchronously across three availability zones within a region, protecting user profile data against a datacenter-level failure without any operator action or failover.

**`fslogixProfileStorageRedundancy` remains an independently configurable parameter.** In the standard and
automated host-pool Portal forms, it defaults to `ZoneRedundant` when session hosts use Availability
Zones and warns if `LocallyRedundant` is selected instead. Direct Bicep and parameter-file
deployments retain the `LocallyRedundant` parameter default; set it to `ZoneRedundant` to align
storage resilience with zonal compute resilience.

> **Azure Files Premium and GRS:** Azure Files Premium does not support Geo-Redundant Storage (GRS). ZRS is the highest redundancy tier available for production-grade (Premium) FSLogix storage. This is a platform constraint — cross-region profile redundancy requires FSLogix Cloud Cache or an accepted per-region profile strategy. See [BCDR — Profile Strategy](bcdr.md#profile-strategy-for-cross-region-deployments).

<!-- Separate related callouts to satisfy Markdown blockquote parsing. -->

> **Compliance guidance:** Environments aligning to [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) CP-9 (Information System Backup) should use ZRS for FSLogix storage in zone-enabled regions. ZRS satisfies the expectation that primary profile storage can survive a datacenter-level failure without data loss. It does not substitute for CP-6 (Alternate Storage Site), which requires geographic separation — addressable through Cloud Cache or per-region profiles with OneDrive Known Folder Move. Microsoft's [Secure Future Initiative (SFI)](https://www.microsoft.com/en-us/security/blog/2024/05/03/security-above-all-else-expanding-microsofts-secure-future-initiative/) similarly emphasizes resilience of data at every layer as a core security principle.

**Storage Service Options:**

- **Azure Files / Premium media**: Recommended for production. ZRS or LRS. Does not support GRS.
- **Azure Files / Standard media**: This solution offers LRS and ZRS.
- **Azure NetApp Files / Premium service level**: Highest IOPS tier (450,000 IOPS). Redundancy managed through ANF capacity pool SKU and Cross-Region Replication.
- **Azure NetApp Files / Standard service level**: Standard IOPS tier (320,000 IOPS).

**Reference:** [Azure Storage redundancy](https://learn.microsoft.com/en-us/azure/storage/common/storage-redundancy)

**Parameter Configuration:**

```bicep
fslogixProfileStorageRedundancy = 'ZoneRedundant'      // Recommended for zone-deployed hosts
fslogixStorageService = 'AzureFiles'
fslogixProfileStorageTier = 'Premium'          // Production-grade storage
```

**Benefits:**

- Automatic failover between availability zones
- No data loss during zone failures
- No user impact during zone maintenance
- Complements availability zones for session hosts

### FSLogix Cloud Cache

Configure FSLogix Cloud Cache to enable local caching of user profiles with synchronization to cloud storage. This provides improved performance and resilience by maintaining a local copy of profile data while asynchronously syncing to Azure Storage or Azure NetApp Files.

**Cloud Cache Benefits:**

- Reduced latency for profile operations (local disk performance)
- Continued operation during temporary storage connectivity issues
- Automatic synchronization when connectivity is restored
- Support for multiple storage locations as redundancy targets

**Reference:** [FSLogix Cloud Cache](https://learn.microsoft.com/en-us/fslogix/concepts-container-types#cloud-cache)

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

**Deployment Considerations:**

- Requires additional local disk space for cache (minimum 20GB per user)
- Configure cache location on high-performance local disk (preferably SSD)
- Monitor cache sync status and disk space usage

### Multi-Region Redundancy

Configure FSLogix to use storage accounts in multiple Azure regions, providing geographic redundancy and disaster recovery capabilities. This is achieved through the FSLogix Cloud Cache feature combined with multi-region storage account deployments.

**Multi-Region Patterns:**

**Active-Passive Configuration:**

- Deploy session hosts in primary region pointing to primary storage
- Deploy storage account in secondary region for disaster recovery
- Use Cloud Cache container types to support multiple storage locations
- FSLogix automatically failover to secondary if primary is unavailable

**Active-Active Configuration:**

- Deploy session hosts in multiple regions
- Each region has its own storage accounts
- Cloud Cache can synchronize across regions
- Users can connect to either region seamlessly
- Use Azure Front Door or Traffic Manager for global load balancing

**Reference:** [Multi-region FSLogix configuration](https://learn.microsoft.com/en-us/fslogix/concepts-container-storage-options)

**Implementation Approach:**

1. **Deploy Host Pools in Multiple Regions**: Use separate host pool deployments for each region with the same `identifier` parameter
2. **Enable Cloud Cache**: Set `fslogixContainerType = 'CloudCacheProfileContainer'` or `'CloudCacheProfileOfficeContainer'`
3. **Configure Multiple Storage Locations**: Session hosts are configured to point to storage accounts in both regions through FSLogix registry settings
4. **Network Connectivity**: Ensure virtual network connectivity between regions (peering or virtual WAN)

**Example Multi-Region Deployment:**

**Region 1 (Primary) - USGov Virginia:**

```bicep
identifier = '<host-pool-identifier>'
availability = 'availabilityZones'
availabilityZones = ['1', '2', '3']
fslogixContainerType = 'CloudCacheProfileContainer'
fslogixStorageService = 'AzureFiles'
fslogixProfileStorageTier = 'Premium'
fslogixExistingRemoteProfileStorageAccountResourceIds = [           // Reference primary region storage
  '<remote-profile-storage-account-resource-id>'
]
deployFSLogixStorage = true                                   // Deploy storage in primary region
controlPlaneLocation = 'usgovvirginia'
```

**Region 2 (Secondary) - USGov Arizona:**

```bicep
identifier = '<host-pool-identifier>'
availability = 'availabilityZones'
availabilityZones = ['1', '2', '3']
fslogixContainerType = 'CloudCacheProfileContainer'
fslogixStorageService = 'AzureFiles'
fslogixProfileStorageTier = 'Premium'
deployFSLogixStorage = true                                   // Deploy storage in secondary region
fslogixExistingRemoteProfileStorageAccountResourceIds = [           // Reference primary region storage
  '<remote-profile-storage-account-resource-id>'
]
controlPlaneLocation = 'usgovvirginia'
```

**Session Host Configuration:**
FSLogix session hosts in each region are configured via registry to use both local and remote storage locations. The Cloud Cache type automatically handles synchronization and failover between the locations. The `fslogixExistingRemoteProfileStorageAccountResourceIds` parameter adds the remote region's storage account to the FSLogix configuration.

**Deployment Considerations:**

- Plan for network latency between regions when accessing remote storage
- Use Azure Front Door or Traffic Manager for global load balancing to route users to nearest region
- Consider costs of cross-region data transfer and storage replication
- Implement monitoring for failover detection and alerting
- Test disaster recovery procedures regularly
- Ensure adequate bandwidth between regions for Cloud Cache synchronization

### Resiliency Best Practices

**Compute Layer:**

1. Use availability zones for production workloads when available in your region
2. Deploy sufficient session hosts per zone to handle zone failure (N+1 or N+2)
3. Use Azure Site Recovery for disaster recovery of personal host pools

**Storage Layer:**

1. Enable Zone-Redundant Storage (ZRS) for FSLogix storage accounts
2. Configure Cloud Cache for improved performance and temporary resilience
3. Implement multi-region storage for critical workloads
4. Enable backup for Azure Files shares using Azure Backup

**Network Layer:**

1. Use redundant connectivity paths between on-premises and Azure
2. Deploy Azure Firewall or Network Virtual Appliances in HA configuration
3. Configure DNS for failover between regions

**Monitoring:**

1. Set up Azure Monitor alerts for zone failures
2. Monitor FSLogix Cloud Cache sync status
3. Track storage account availability metrics
4. Implement health probes for session hosts

## Monitoring

This feature deploys the required resources to enable the AVD Insights workbook in the Azure Virtual Desktop blade in the Azure Portal.

**Reference:** [Azure Monitor for AVD - Microsoft Docs](https://docs.microsoft.com/en-us/azure/virtual-desktop/azure-monitor)

**Deployed Resources:**

- Log Analytics Workspace
- Data Collection Endpoint
- Data Collection Rules
  - AVD Insights
- Azure Monitor Agent extension
- System Assigned Identity on all deployed Virtual Machines
- Diagnostic Settings
  - Host Pool
  - Workspace

## AutoScale Scaling Plan

Autoscale lets you scale your session host virtual machines (VMs) in a host pool up or down according to schedule to optimize deployment costs.

**Reference:** [AutoScale Scaling Plan - Microsoft Docs](https://learn.microsoft.com/en-us/azure/virtual-desktop/autoscale-create-assign-scaling-plan)

**Deployed Resources:**

- Scaling Plan with schedule configuration
- Role assignment for scaling plan to manage host pool

## Customer Managed Keys for Encryption

Customer-managed keys (CMK) allow your organization to hold and control the encryption keys protecting data at rest, rather than delegating that responsibility to Microsoft-managed keys. **The default for all key management parameters in this solution is `PlatformManaged` — CMK is opt-in.** Compliance environments should explicitly select a CMK option appropriate to their requirements.

### Services and Parameters

CMK is applied across the solution through four parameters, each independently controlled:

| Parameter | Template | Protects |
| --- | --- | --- |
| `keyManagementDisks` | `hostpool.bicep` | Session host VM managed disks (OS + data) via Disk Encryption Set |
| `keyManagementStorage` | `hostpool.bicep` | FSLogix Azure Files storage accounts |
| `keyManagementRecoveryServicesVault` | `hostpool.bicep` | Recovery Services Vault (personal host pool VM backup) |
| `keyManagementStorageAccounts` | `imageManagement.bicep` | Artifacts and build logs storage accounts |
| `keyManagementGalleryImageVersions` | `imageManagement.bicep` | Compute Gallery image versions via Disk Encryption Set |

Each parameter accepts: `PlatformManaged` (default), `CustomerManaged`, or `CustomerManagedHSM`. The disk parameters additionally accept `PlatformManagedAndCustomerManaged` and `PlatformManagedAndCustomerManagedHSM` for double encryption (two independent key layers on managed disks).

> **Storage accounts always use infrastructure encryption** (`requireInfrastructureEncryption: true`) regardless of the CMK setting — the platform encryption layer is always present. Enabling CMK on a storage account therefore always produces double encryption without requiring a separate parameter value.

### Compliance Guidance

[NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) **SC-28 (Protection of Information at Rest)** requires cryptographic mechanisms to protect the confidentiality and integrity of information at rest. **SC-28(1)** extends this to cryptographic protection for specific categories of data. CMK satisfies these controls by ensuring your organization retains key custody — Microsoft cannot decrypt your data without access to your Key Vault.

Microsoft's [Secure Future Initiative (SFI)](https://www.microsoft.com/en-us/security/blog/2024/05/03/security-above-all-else-expanding-microsofts-secure-future-initiative/) identifies key management and identity-bound encryption as foundational to a Zero Trust security posture. Storing keys in Azure Key Vault Premium with HSM protection (FIPS 140 Level 3 validated) and configuring automatic key rotation aligns with SFI's principle of protecting identities and secrets at every layer.

For IL5 environments, CMK with HSM protection is required. See [IL5 Isolation](#il5-isolation).

**Reference:** [Azure Server-Side Encryption - Microsoft Docs](https://learn.microsoft.com/azure/virtual-machines/disk-encryption)

**Deployed Resources:**

- Azure Key Vault Premium (when CMK is selected inline)
  - Key Encryption Keys (one per protected scope — VM disks, FSLogix storage accounts, Recovery Services Vault, or gallery image versions)
  - Automatic key rotation policy (configurable via `keyExpirationInDays`, default 180 days)
- User-Assigned Managed Identity (for PaaS CMK — FSLogix storage accounts)
- System-Assigned Managed Identity (for Recovery Services Vault CMK — SAI is always used; Azure also requires it when the vault has a private endpoint)
- Disk Encryption Set (for disk and gallery image version CMK)

> **Recovery Services Vault CMK with private endpoints:** A personal host pool can use CMK and a private endpoint for its VM backup vault. `backupPrivateEndpoint`, `backupPublicNetworkAccess`, `keyVaultPrivateEndpoint`, and `keyVaultPublicNetworkAccess` are separate settings; `backupPrivateEndpoint` and `keyVaultPrivateEndpoint` default from `deployPrivateEndpoints`. Azure Backup is a [trusted Microsoft service](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints#trusted-services) and may use the Key Vault firewall bypass when public access is disabled. Validate the selected network path and key access; these settings provide implementation evidence but do not by themselves establish control outcomes. See [Personal Host Pool VM Backup](bcdr.md#personal-host-pool-vm-backup) in the BCDR guide for full details.

## SMB Multichannel

This feature is automatically enabled when Azure Files Premium is selected for FSLogix storage. SMB Multichannel allows multiple network connections from each session host to the SMB share, significantly improving throughput for large files.

**Automatic Enablement:**

- Only supported with Azure Files Premium (`fslogixStorageService = 'AzureFiles'`, `fslogixProfileStorageTier = 'Premium'`)
- No additional configuration required
- Multiple connections established automatically between session hosts and storage

**Reference:** [SMB Multichannel Performance - Microsoft Docs](https://docs.microsoft.com/en-us/azure/storage/files/storage-files-smb-multichannel-performance)

## Start VM On Connect

This optional feature allows end users to automatically start a deallocated session host when attempting to connect. When all session hosts are stopped/deallocated, the first user attempting to access a resource triggers an automatic start of an available session host.

**Benefits:**

- Reduces compute costs by allowing session hosts to remain deallocated during off-hours
- Complements AutoScale by ensuring availability on-demand
- Transparent to end users - slight delay while VM starts, then normal connection

**Reference:** [Start VM On Connect - Microsoft Docs](https://docs.microsoft.com/en-us/azure/virtual-desktop/start-virtual-machine-connect?tabs=azure-portal)

**Deployed Resources:**

- Role assignment (Desktop Virtualization Power On Contributor) on host pool
- Host pool configuration enabling Start VM On Connect

## Trusted Launch

Trusted Launch provides foundational security for virtual machines with secure boot and virtual Trusted Platform Module (vTPM) capabilities. This feature is automatically enabled when supported by the selected VM image and size.

**Automatic Enablement Conditions:**

- Generation 2 ("g2") image SKU is selected
- VM size supports Trusted Launch
- Secure Boot and vTPM automatically configured

**Security Protection:**

Trusted Launch protects virtual machines from:

- Boot kits
- Rootkits
- Kernel-level malware

**Reference:** [Trusted Launch - Microsoft Docs](https://docs.microsoft.com/en-us/azure/virtual-machines/trusted-launch)

**Deployed Resources:**

- Virtual machines with Trusted Launch configuration
- Guest Attestation extension for attestation reporting

## Confidential VMs

Azure confidential VMs provide hardware-based trusted execution environments (TEE) that protect data in use. They create a hardware-enforced boundary between your application and the virtualization stack, ensuring the VM's state remains protected even from the hypervisor.

**Key Features:**

- Hardware-enforced isolation using AMD SEV-SNP or Intel TDX
- Memory encryption with VM-specific keys
- Support for cloud migration without code modifications
- Compatible with existing applications and workloads

**Limitations:**

- Confidential VMs do **NOT** support Accelerated Networking
- Confidential VMs do **NOT** support NVMe storage
- Confidential VMs do **NOT** support hibernation
- Only specific DC-series, EC-series, and NCC-series VM sizes support confidential computing

**References:**

- [Confidential Virtual Machines - Microsoft Docs](https://learn.microsoft.com/en-us/azure/confidential-computing/confidential-vm-overview)
- [Azure Confidential Computing FAQ](https://learn.microsoft.com/en-us/azure/confidential-computing/confidential-vm-faq)

**Deployed Resources:**

- Azure Key Vault Premium with HSM-protected keys
- Disk Encryption Set for confidential disk encryption
- Virtual machines with confidential computing capabilities

## IL5 Isolation

Azure Government supports applications that use Impact Level 5 (IL5) data in all available regions. IL5 requirements are defined in the US Department of Defense (DoD) Cloud Computing Security Requirements Guide (SRG). IL5 workloads require a higher degree of security controls than IL4.

**IL5 Requirements:**

When deploying to Azure Government IL4 regions (Arizona, Texas, Virginia), you can meet IL5 isolation requirements through:

1. **Dedicated Hosts**: Deploy virtual machines to dedicated physical servers
2. **HSM-Protected Keys**: Use customer-managed keys stored in Azure Key Vault Premium with FIPS 140 Level 3 validated Hardware Security Modules

> **Exemptions:** If Dedicated Hosts are operationally or financially infeasible, you may request a technical exception through your Authorizing Official (AO). Any exception must be documented in your SSP with compensating controls and a formal written risk acceptance.

**Prerequisites:**

- At least one dedicated host deployed in a dedicated host group in an Azure Government region
- See: [Azure Dedicated Hosts documentation](https://learn.microsoft.com/en-us/azure/virtual-machines/dedicated-hosts)

**Reference:** [Azure Government isolation guidelines for Impact Level 5](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5)

**Deployed Resources:**

- Azure Key Vault Premium (1 per host pool for VM disks)
  - Customer-managed keys protected by HSM with auto-rotation
- Disk Encryption Set for VM disk encryption
- Azure Key Vault Premium (1 per FSLogix storage account)
  - Customer-managed keys protected by HSM with auto-rotation
- Virtual machines deployed to dedicated hosts

**Parameter Reference:** For example parameter values, see [IL5 Isolation Requirements on IL4](parameters.md#il5-isolation-requirements-on-il4-dedicated-hosts--hsm)

## Backups

This optional feature enables backups to protect user profile data. When selected, if the host pool is "pooled" and the storage solution is Azure Files, the solution will protect the file share. If the host pool is "personal", the solution will protect the virtual machines.

**Reference:** [Azure Backup - Microsoft Docs](https://docs.microsoft.com/en-us/azure/backup/backup-overview)

**Deployed Resources:**

- Recovery Services Vault
- Backup Policy
- Protection Container (File Share Only)
- Protected Item
