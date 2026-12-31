[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md) · [Key distribution](key-distribution.md)

# Monitor FSLogix Storage

## Monitoring

Select an existing Log Analytics workspace that accepts diagnostic settings from Azure Files.
The shared module does not configure NetApp diagnostics; manage those on the NetApp resources.
See [Azure Files monitoring](https://learn.microsoft.com/azure/storage/files/storage-files-monitoring).

The separately deployed [AVD Alerts add-on](../avd-alerts/README.md) can alert on FSLogix
profile events and selected Azure Files or Azure NetApp Files storage conditions. Supply the
relevant resources and workspace; verify telemetry and alert routing before relying on it.

Validate deployed account IDs, server FQDNs, backup protected items, private endpoint state, and
role assignments after deployment. A successful ARM deployment does not prove SMB access or restore
functionality. Monitor backup jobs and verify one Profile protected item per account, no Office
protected items, and a successful scheduled snapshot and restore. See
[Azure Backup monitoring](https://learn.microsoft.com/azure/backup/backup-azure-monitoring-built-in-monitor).
Failed cleanup is visible in the deployment Run Command resources.

**Next:** [Troubleshoot FSLogix Storage](troubleshoot.md)
