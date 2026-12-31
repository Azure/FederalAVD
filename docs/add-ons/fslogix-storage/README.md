[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md) · [Key distribution](key-distribution.md)

# FSLogix Storage overview

## When to use it

The FSLogix Storage add-on deploys Profile and Office storage outside the lifecycle of a host pool.
Use it for Azure Files or Azure NetApp Files that will be shared by host pools or reused for storage
expansion. Both full host-pool forms also support restricted and advanced Azure Files networking
inline; select existing storage in a host-pool form to adopt this add-on's storage instead.
Adoption preserves the owner's networking and does not add or replace its ACLs.

## What it deploys

It supports Azure Files private or public network access, Azure NetApp Files delegated volumes,
identity and NTFS configuration, customer-managed keys, diagnostics, and optional Azure Files
snapshot backup. Office container shares are excluded from shared backup enrollment.

For identity-based storage, it creates a temporary resource group, VM, identity, and role assignments.
Cleanup removes external assignments and the temporary group. Entra ID storage-account-key
authentication skips these temporary resources and NTFS initialization.

Azure Files backup can adopt an existing vault and policy or create a shared regional or dedicated
vault and policy. The add-on reuses the Shared Services Recovery Services vault module.
See [backup](backup.md).

## What it does not deploy

The add-on does not create host pools, session hosts, host-pool policy assignments, Key Vaults,
or Log Analytics workspaces. Supply required shared resources by resource ID.

The standalone add-on, standard host pools, and automated host pools compose the same shared
FSLogix orchestration module. Existing storage can be adopted while preserving owner-managed
networking and access controls.

**Next:** [Plan FSLogix Storage](plan.md)
