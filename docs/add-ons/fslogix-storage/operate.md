[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md)

# Operate FSLogix Storage

## Day-two operations

Use the deployment output `fslogixConfiguration` for automated host-pool policy expansion and the
storage-account or NetApp outputs for inventory and RBAC. Preserve the existing Profile prefix
before an update; the deployment does not migrate data or rename accounts.

For Cloud Cache with Office containers, keep Profile and Office remote arrays paired in shard order.
Do not remove one role array independently. The add-on does not change existing storage public-access
rules or ACLs when reusing storage.

For backup expansion, reuse the returned vault resource ID and policy name and set
`deployFSLogixBackupVault` to `false`. Pass them to `recoveryServicesVaultResourceId` and
`fileSharePolicyName` on the later add-on run.

**Next:** [Monitor FSLogix Storage](monitor.md)
