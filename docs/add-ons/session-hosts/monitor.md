[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Session Hosts

Check monitoring on hosts created by this add-on and confirm telemetry reaches the intended
workspace before relying on alerts.

`enableMonitoring` defaults to `false`. When enabled, the deployment installs Azure Monitor Agent;
it associates the supplied AVD Insights DCR and DCE only when their resource IDs are nonempty.
Inspect the host's extension and associations, then verify data ingestion using the
[host-pool monitoring guide](../../solutions/host-pools/monitor.md). A successful deployment
alone does not establish that telemetry is arriving.

For host-pool health, session-host performance, and profile alerts, consider the separately
deployed [AVD Alerts add-on](../avd-alerts/README.md). Configure its workspace and monitored
host pools, then verify ingestion and notification routing.

See Microsoft's [Azure Monitor Agent guidance](https://learn.microsoft.com/azure/azure-monitor/agents/azure-monitor-agent-overview)
for agent operation and troubleshooting.

**Next:** [Troubleshoot](troubleshoot.md).
