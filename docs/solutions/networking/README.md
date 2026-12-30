[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Networking

The optional Networking deployment prepares a VNet, subnets, routing and private DNS for FederalAVD.
It can also manage private DNS zones without creating a VNet.

## What it deploys

Choose a standalone or hub-connected VNet with host, private endpoint and Function App subnets.
The deployment can add NAT, NVA routing, peering, NSG diagnostics and DDoS Network Protection.
Service private endpoints themselves are deployed by their consuming solutions.

## In this guide

- [Plan](plan.md): prerequisites, routing, DNS and costs.
- [Deploy](deploy.md): Portal and parameter-file deployments.
- [Operate](operate.md): reuse outputs and manage changes.
- [Monitor](monitor.md): NSG diagnostic settings.
- [Troubleshoot](troubleshoot.md): common deployment and connectivity issues.
- [Reference](reference.md): parameters and outputs.

**Next:** [Plan Networking](plan.md).
