[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · **Identity** · [Backup](backup.md) · [Key distribution](key-distribution.md)

# FSLogix Storage identity

See also: [cloud-only Entra Kerberos](../../plan/entra-kerberos-cloud-only.md) and [hybrid Entra Kerberos](../../plan/entra-kerberos-hybrid.md).

## Identity and storage authentication

The `identitySolution` parameter selects storage authentication. It does not join the add-on
deployment VM or consuming session hosts.

| Identity solution | Storage service | Intended use |
| --- | --- | --- |
| ActiveDirectoryDomainServices | Azure Files or Azure NetApp Files | Domain-joined users and storage computer objects |
| EntraDomainServices | Azure Files or Azure NetApp Files | Microsoft Entra Domain Services authentication |
| EntraKerberos-Hybrid | Azure Files | Hybrid identities with Microsoft Entra Kerberos |
| EntraKerberos-CloudOnly | Azure Files | Cloud-only identities with Microsoft Entra Kerberos |
| EntraId | Azure Files | Storage-account-key authentication without a temporary deployment VM |

## External Citrix or VDI hosts with Entra Kerberos and OSS

The add-on supports external Citrix or other VDI hosts that are hybrid Microsoft Entra joined and
use Microsoft Entra Kerberos with synchronized AD users and groups.

Use `identitySolution: 'EntraKerberos-Hybrid'`, `fslogixShardOptions: 'ShardOSS'`, and an ordered
`fslogixUserGroups` list with each group's Entra object ID (`id`) and display name (`name`). The
group order is the same order used for Profile and Office storage accounts and NTFS permissions.

For the Portal path:

1. Select **Microsoft Entra Kerberos or storage account keys** as the authentication family.
2. Select **Microsoft Entra Kerberos for hybrid identities**.
3. Select **Sharding via Object Specific Settings** and the synchronized security groups.
4. Review the Profile and Office group order.
5. Complete Entra Kerberos consent and application/client configuration, including Conditional Access requirements.

Each group is assigned to its Profile and Office shares through Azure RBAC at file-share scope.
The paired Profile and Office group order must remain identical. AD domain and lookup credentials
are not inputs on this path.

The `fslogixConfiguration.objectSpecificSettingsGroups` output carries the ordered group names for
the external VDI team to map to AD SIDs. The optional Graph identity does not configure consuming hosts.

Microsoft documents [OSS identity support](https://learn.microsoft.com/fslogix/overview-faq#can-i-use-object-specific-settings-with-microsoft-entra-id-cloud-only-identities-or-microsoft-entra-joined-virtual-machines-and-hybrid-identities)
and the [host-side FSLogix OSS configuration](https://learn.microsoft.com/fslogix/how-to-configure-object-specific-settings).
Offline template and form checks do not prove those outcomes.

The add-on does not look up AD SIDs for this path. The external VDI team must translate the
selected Entra group names to the traditional AD SIDs required by FSLogix Object Specific Settings
and configure the host-side paths.

This is not support for OSS on Microsoft Entra-only joined hosts or with cloud-only identities.
The Portal offers permission-based sharding, not OSS, for cloud-only Kerberos, which is Azure Public
only; storage-account-key authentication does not offer sharding.
Validate the Citrix or VDI and FSLogix versions, Windows build, Entra Kerberos SMB access, effective
AD group SIDs, shard selection, cross-group isolation, repeat logons, and the target cloud before
production.

## Temporary deployment identity

For domain-backed and Entra Kerberos paths, the add-on can create a temporary resource group,
deployment VM, and user-assigned identity. Run Command registers domain-backed storage, updates
Entra Kerberos applications and consent, and initializes permissions as applicable. Azure Files
uses `Set-NtfsPermissionsAzureFiles.ps1` to set the root descriptor through its REST API; NetApp
uses mounted SMB volumes and Windows file system APIs. The identity receives the necessary roles
at the deployment and storage resource groups.

Before the temporary resource group is deleted, the cleanup workflow removes external storage role
assignments. Entra ID storage-account-key authentication skips the temporary VM and NTFS workflow.
VM administrator and domain credentials are secure parameters and are not emitted as outputs.

| Selection | Share boundary | Profile directory boundary |
| --- | --- | --- |
| Standard access | `StorageFileDataSmbShareContributor` | Authenticated Users + Creator Owner |
| AD DS / Entra Kerberos + selected groups | Default `None`; `Storage File Data SMB Share Contributor` at `fileshares` scope per group/share | Authenticated Users + Creator Owner |
| Entra Domain Services + selected groups | Default share permission | Selected group NTFS ACL + Creator Owner |
| Azure NetApp Files + selected groups | SMB share access | Selected group NTFS ACL + Creator Owner |

`ShardPerms` restricts each shard using the selected identity's share or NTFS boundary. `ShardOSS`
requires ordered group-to-SID and storage-path mappings on hosts; group order equals shard order.

On new NetApp volumes the Portal defaults to selected-group NTFS restrictions. Select synchronized
AD DS security groups for users and optional administrators and verify the names identify the
intended domain groups: the helper uses names without verifying Entra IDs against AD SIDs.
Select standard access to use Authenticated Users and Creator Owner instead. Existing volumes retain
their ACLs.

Choose group restriction, sharding, and user and administrator groups under **Storage
Configuration**. The form does not expose a direct SID input. `ShardPerms` uses denied-share fallback in ordered `VHDLocations`; `ShardOSS`
requires host-side group SID and path mappings. AD DS and Entra Domain Services AVD hosts resolve
ordered names to traditional AD SIDs; for standalone Entra Kerberos OSS, the external VDI owner
does so. The add-on does not automate cross-forest lookup, SPN routing, or external-host SID
resolution. The application-update identity does not authorize groups.

Entra Kerberos automation requires `Application.ReadWrite.All` and
`DelegatedPermissionGrant.ReadWrite.All` with tenant admin consent. The add-on does not grant these
permissions. Use `tools/Set-EntraKerberosManagedIdentityPermissions.ps1` and
`tools/Test-EntraKerberosManagedIdentityPermissions.ps1` for helper identity setup and validation.
Neither helper selects or disconnects the Graph environment. MFA exclusions remain manual.
The application-update identity obtains Graph tokens to update storage application manifests and
private endpoint identifier URIs, enable cloud group SIDs for cloud-only Kerberos, and grant the
storage enterprise applications delegated Graph consent. Complete these tasks manually when
automation is not selected.

`domainJoinDeploymentVirtualMachine` defaults to false. Enable it for AD DS or Entra Domain Services
domain join; this requires an add-on-managed helper, a domain name, and domain credentials. Entra
joined identity modes and externally managed helpers cannot use this option; join an external helper
through its owning deployment. Azure NetApp Files always joins the helper VM. When
`deploymentVirtualMachineOrganizationalUnitPath` is empty, the deployment uses `organizationalUnitPath`.
Review the selected OU's policies for compatibility with the temporary Windows Server helper.
After Azure cleanup, remove the helper's AD computer account through the approved directory cleanup process.
Azure Files helpers remain in a workgroup unless optional domain join is selected. AD scripts install
RSAT and use DNS-based DC Locator to find an ADWS-capable controller; TCP 9389 must be reachable.
The storage OU controls AD DS computer object placement; an empty OU uses the domain's default
Computers container.

## Security requirements

1. Automated session hosts use identity-based SMB authentication for AD DS, Entra Domain Services,
   and Entra Kerberos. Entra ID key mode retrieves keys at deployment time; the add-on never outputs
   storage keys, SAS tokens, or credentials.
2. Private connectivity disables public network access. Advanced configuration can enable private
   endpoints alongside restricted public access; explicitly authorize and validate each access path.
3. For customer-managed encryption, the selected Key Vault must exist and the deployment principal
   must be authorized to create keys and key-scoped role assignments. The add-on creates keys,
   encryption identity, and role assignments before storage accounts consume them.
4. Storage admin and user permissions are assigned to Microsoft Entra groups, not individual users.
5. VM administrator and domain credentials are secure parameters and are not retained in deployment outputs.
6. The temporary deployment identity removes external role assignments before deleting its resource
   group. Failed cleanup is visible through the deployment Run Command resources.
