# Session Host Replacer

Session Host Replacer (SHR) replaces VMs in a standard-management AVD host pool
after a newer image is built and tested. Use one SHR deployment per host pool;
do not use it with automated host pools. SHR does not build images or guarantee
uninterrupted sessions.

For the first deployment, publish the add-on Template Spec, then select
**AVD Session Host Replacer** in Azure Portal. Save the exported parameter
file for repeat deployments. See the [deployment guide](../../../docs/add-ons/session-host-replacer/deploy.md).

Use the [networking guide](../../../docs/add-ons/session-host-replacer/plan.md)
to plan app, Storage, and operator access. The
[configuration reference](../../../docs/add-ons/session-host-replacer/reference.md)
lists settings and tags. A workbook requires `logAnalyticsWorkspaceResourceId`;
`deployWorkbook` defaults to `true` but does not deploy one without a workspace.

- [Overview](../../../docs/add-ons/session-host-replacer/README.md)
- [Plan](../../../docs/add-ons/session-host-replacer/plan.md)
- [Deploy](../../../docs/add-ons/session-host-replacer/deploy.md)
- [Operate](../../../docs/add-ons/session-host-replacer/operate.md)
- [Monitor](../../../docs/add-ons/session-host-replacer/monitor.md)
- [Troubleshoot](../../../docs/add-ons/session-host-replacer/troubleshoot.md)
- [Reference](../../../docs/add-ons/session-host-replacer/reference.md)
- [How it works](../../../docs/add-ons/session-host-replacer/how-it-works.md)

Use `Start-SessionHostMaintenanceReplacement.ps1` for the supported maintenance
request and `Set-SessionHostMaintenanceMode.ps1` for manual drain and restore.
See the [operator guide](../../../docs/add-ons/session-host-replacer/operate.md).

**For maintainers:** See [how SHR works](../../../docs/add-ons/session-host-replacer/how-it-works.md).

**Next:** [Plan your deployment](../../../docs/add-ons/session-host-replacer/plan.md).
