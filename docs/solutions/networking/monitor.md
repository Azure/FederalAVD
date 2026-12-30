[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Networking

When a VNet is deployed and `logAnalyticsWorkspaceResourceId` is nonempty, Networking configures
an NSG diagnostic setting with the `allLogs` category group for that workspace.

The template does not create an NSG flow log resource. Configure flow logging separately if
required by your network monitoring design; see [virtual network flow logs](https://learn.microsoft.com/azure/network-watcher/vnet-flow-logs-overview).
If selected, DDoS Network Protection deploys a plan and associates it with the new VNet.

**Next:** [Troubleshoot Networking](troubleshoot.md).
