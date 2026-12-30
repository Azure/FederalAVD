[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Networking

Check the subscription deployment operations and the submitted parameters first. A DNS-only
deployment does not create a VNet or subnet outputs.

| Symptom | Check |
| --- | --- |
| Address-space overlap | Ensure VNet ranges do not overlap the hub or other spokes and subnet ranges fit inside the VNet. |
| Peering or remote gateway failure | Verify `hubVnetResourceId`, the hub gateway, gateway-transit settings and propagated routes. |
| DNS zone deployment failure | Check the DNS subscription, resource group name and whether the resource group must be created. |
| Missing NSG diagnostics | Verify `logAnalyticsWorkspaceResourceId`, workspace access and the deployed diagnostic setting. |
| NVA traffic fails | Check `nvaIPAddress`, appliance health, IP forwarding and the subnet route table. |

For broader deployment failures, see [FederalAVD troubleshooting](../../troubleshoot/README.md).

**Next:** [Networking reference](reference.md).
