[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md) · [Key distribution](key-distribution.md)

# Operate FSLogix Storage

## Adopt this storage in a host pool

Select existing storage in the standard or automated host-pool form rather than creating storage
inline. Adoption preserves the storage owner's networking and does not add or replace its ACLs.
See [standard host pools](../../solutions/host-pools/deploy.md) and
[automated host pools](../../solutions/automated-host-pools/deploy.md).

## Cloud Cache and expansion

Use the deployment output `fslogixConfiguration` for automated host-pool policy expansion and the
storage-account or NetApp outputs for inventory and RBAC. Preserve the existing Profile prefix
before an update; the deployment does not migrate data or rename accounts.

For Cloud Cache with Office containers, pair `remoteProfileStorageAccountResourceIds` with
`remoteOfficeStorageAccountResourceIds` one-for-one in shard order; the arrays must not overlap.
Omit both when remote storage is not selected. For NetApp, the selected remote volume IDs are
resolved to server FQDNs; maintain Profile-then-Office ordering.

Pass both role arrays to host-pool consumers and expansion using
`fslogixExistingLocalProfileStorageAccountResourceIds`,
`fslogixExistingLocalOfficeStorageAccountResourceIds`,
`fslogixExistingRemoteProfileStorageAccountResourceIds`, and
`fslogixExistingRemoteOfficeStorageAccountResourceIds`. There is no fallback to Profile IDs for
Office. Changing defaults or separation does not migrate data, rename or delete accounts, or remove
existing Office backup protection. Arrange migration and backup cleanup separately.

For backup expansion, reuse the returned vault resource ID and policy name and set
`deployFSLogixBackupVault` to `false`. Pass them to `recoveryServicesVaultResourceId` and
`fileSharePolicyName` on the later add-on run.

**Next:** [Monitor FSLogix Storage](monitor.md)
