# FSLogix Storage identity

[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · **Identity** · [Backup](backup.md)

## Identity and storage authentication

The `identitySolution` parameter selects storage authentication. It does not join the add-on
deployment VM or consuming session hosts.

| Identity solution | Storage service | Intended use |
| --- | --- | --- |
| ActiveDirectoryDomainServices | Azure Files or Azure NetApp Files | Domain-joined users and storage computer objects |
| EntraDomainServices | Azure Files | Microsoft Entra Domain Services authentication |
| EntraKerberos-Hybrid | Azure Files | Hybrid identities with Microsoft Entra Kerberos |
| EntraKerberos-CloudOnly | Azure Files | Cloud-only identities with Microsoft Entra Kerberos |
| EntraId | Azure Files | Storage-account-key authentication without a temporary deployment VM |

## External Citrix or VDI hosts with Entra Kerberos and OSS

The add-on supports external Citrix or other VDI hosts that are hybrid Microsoft Entra joined and
use Microsoft Entra Kerberos with synchronized AD users and groups.

Use `identitySolution: 'EntraKerberos-Hybrid'`, `fslogixShardOptions: 'ShardOSS'`, and an ordered
`fslogixUserGroups` list. The group order is the same order used for Profile and Office storage
accounts and NTFS permissions.

For the Portal path:

1. Select the `EntraKerberos-Hybrid` authentication family.
2. Select Azure Files as the storage method.
3. Select Sharding via Object Specific Settings.
4. Review the Profile and Office group order.
5. Complete Entra Kerberos consent and application/client configuration, including Conditional Access requirements.

Each group is assigned to its Profile and Office shares through Azure RBAC at file-share scope.
The paired Profile and Office group order must remain identical. AD domain and lookup credentials
are not inputs on this path.

The `fslogixConfiguration.objectSpecificSettingsGroups` output carries the ordered group names for
the external VDI team to map to AD SIDs. The optional Graph identity does not configure consuming hosts.

Microsoft documents [OSS identity support](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-ad-ds-assign-permissions)
and the [host-side FSLogix OSS configuration](https://learn.microsoft.com/en-us/azure/virtual-desktop/fslogix-object-specific-settings).
Offline template and form checks do not prove those outcomes.

The add-on does not look up AD SIDs for this path. The external VDI team must translate the
selected Entra group names to the traditional AD SIDs required by FSLogix Object Specific Settings
and configure the host-side paths.

This is not support for OSS on Microsoft Entra-only joined hosts or with cloud-only identities.
Validate the Citrix or VDI and FSLogix versions, Windows build, Entra Kerberos SMB access, effective
AD group SIDs, shard selection, cross-group isolation, repeat logons, and the target cloud before
production.

## Temporary deployment identity

For domain-backed and Entra Kerberos paths, the add-on creates a temporary resource group,
deployment VM, and user-assigned identity. The deployment identity receives only the roles needed for
storage registration and configuration.

Before the temporary resource group is deleted, the cleanup workflow removes external storage role
assignments. Entra ID storage-account-key authentication skips the temporary VM and NTFS workflow.
VM administrator and domain credentials are secure parameters and are not emitted as outputs.

| Selection | Share boundary | Profile directory boundary |
| --- | --- | --- |
| Standard access | `StorageFileDataSmbShareContributor` | Authenticated Users + Creator Owner |
| AD DS / Entra Kerberos + selected groups | Default `None`; `Storage File Data SMB Share Contributor` at `fileshares` scope per group/share | Authenticated Users + Creator Owner |
| Entra Domain Services + selected groups | Default share permission | Selected group NTFS ACL + Creator Owner |
| Azure NetApp Files + selected groups | SMB share access | Selected group NTFS ACL + Creator Owner |

`ShardPerms` assigns the configured groups at each shard's share and NTFS boundaries. `ShardOSS`
maps ordered Entra groups to external AD SIDs in Object Specific Settings; group order equals shard
order.

Entra Kerberos automation requires `Application.ReadWrite.All` and
`DelegatedPermissionGrant.ReadWrite.All` with tenant admin consent. The add-on does not grant these
permissions. Use `tools/Set-EntraKerberosManagedIdentityPermissions.ps1` and
`tools/Test-EntraKerberosManagedIdentityPermissions.ps1` for helper identity setup and validation.
Neither helper selects or disconnects the Graph environment. MFA exclusions remain manual.

`domainJoinDeploymentVirtualMachine` defaults to false. Enable it for AD DS or Entra Domain Services
domain join; Azure NetApp Files always joins the helper VM. When
`deploymentVirtualMachineOrganizationalUnitPath` is empty, the deployment uses `organizationalUnitPath`.
After Azure cleanup, remove the helper's AD computer account through the approved directory cleanup process.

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
