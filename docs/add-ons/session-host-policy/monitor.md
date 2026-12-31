[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Session Host Policy

Monitor the add-on's assignments in the dedicated resource group and check remediation outcomes
alongside the actual session-host state.

Inspect the assignment's compliance details and any remediation task status in Azure Policy.
The OS disk expansion policy checks successful provisioning of a size-specific Run Command;
compliance does not continuously measure guest volume capacity. Verify the Windows system volume
separately before returning users to a host. See the [disk expansion reference](reference.md#os-disk-sizing-and-partition-expansion).
The separately deployed [AVD Alerts add-on](../avd-alerts/README.md) can alert on session-host
disk space and other guest health signals; it does not replace policy compliance checks.

For monitoring policies, also verify the agent and DCR association and actual ingestion; see
[host-pool monitoring](../../solutions/host-pools/monitor.md). Microsoft's guides cover
[compliance details](https://learn.microsoft.com/azure/governance/policy/how-to/get-compliance-data)
and [remediation tasks](https://learn.microsoft.com/azure/governance/policy/how-to/remediate-resources).

**Next:** [Troubleshoot](troubleshoot.md).
