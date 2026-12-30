# Troubleshoot FSLogix Storage

[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md)

## Common failures

Verify resource-provider registration, the selected subscription and region, DNS from the temporary
VM and session hosts, and private or public network access in that order.

For credential failures, verify the Key Vault deployment flag and required secrets. For domain join
failures, verify AD Web Services on TCP 9389, OU access, DNS, and the domain account. For backup
failures, verify shared-key access, policy exception, vault region and subscription, private DNS,
and protected-item registration order.

Live storage access, backup, restore, and external VDI behavior require validation in the target
cloud. Offline template and form checks do not prove those outcomes.

**Next:** [FSLogix Storage reference](reference.md)
