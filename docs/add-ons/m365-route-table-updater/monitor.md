[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › M365 Route Table Updater
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor M365 Route Table Updater

## Check execution

Review the Automation Account job history and runbook output. The runbook compares the selected
endpoint-list version with a per-instance route-table tag and exits without route changes when
the version is unchanged. Check effective routes on a session host and verify Microsoft 365
prefixes use Internet as their next hop. The template can send Automation job logs and streams
to an existing Log Analytics workspace when its resource ID is supplied.

The template outputs the Automation Account name and managed identity principal ID. These are
deployment outputs, not proof that the schedule ran or that routes are effective.

**Next:** [Troubleshoot](troubleshoot.md)
