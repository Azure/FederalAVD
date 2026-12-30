# Monitor FSLogix Storage

[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md)

## Monitoring

Select an existing Log Analytics workspace that accepts diagnostic settings from the storage
resources. Azure Files emits storage diagnostics supported by the selected account and configuration;
Azure NetApp Files monitoring depends on the NetApp resource configuration.

Validate deployed account IDs, server FQDNs, backup protected items, private endpoint state, and
role assignments after deployment. A successful ARM deployment does not prove SMB access or restore
functionality.

**Next:** [Troubleshoot FSLogix Storage](troubleshoot.md)
