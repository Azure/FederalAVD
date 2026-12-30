# FSLogix Storage identity

[FederalAVD](../../../../README.md) › [Docs](../../../README.md) › [Add-ons](../../README.md) › FSLogix Storage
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
