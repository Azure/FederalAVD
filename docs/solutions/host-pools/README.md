[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Host Pool Deployment Guide

Use this guide to deploy a **standard-management** Azure Virtual Desktop (AVD) host pool. You own
the session-host VM lifecycle; the separate [automated option](../automated-host-pools/README.md) uses a different management model.
For detailed template inputs and examples, see the [Host Pool Template Reference](../../../deployments/hostpools/README.md).

## Deployment inputs and resources

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/deploy-before-host-pool-dark.png">
  <img alt="What to deploy before your host pool: 1. Disposable demo? Use the Standard PoC instead. 2. Need a new VNet and subnets? Deploy Networking. 3. Using CMK for images or FSLogix, or need separate owners? Deploy AVD Shared Services or select an approved existing Key Vault. 4. FSLogix storage owned separately? Deploy FSLogix Storage. 5. Need image infrastructure or a custom image? Deploy Image Management; for a custom image, upload artifacts, then build. Then deploy your host pool." src="../../images/deploy-before-host-pool.png">
</picture>

The host-pool orchestrator composes shared workspace, Key Vault, monitoring, and backup capabilities
with the pool-specific resources; standalone components are not mandatory unless their resources
must preexist or have separate ownership. See [deployment dependencies](../../get-started/README.md#path-c--build-and-customize).

For a new personal host-pool Recovery Services vault using customer-managed keys, the deployment
uses the vault's system-assigned identity to access its host-pool-scoped encryption key.

### Why some deployments come first

- **Customer-managed keys (CMK) before the host pool:** With CMK, Image Management and the FSLogix Storage add-on need a Key Vault but never create one. The host pool can create its own vault, but it deploys last. Deploy AVD Shared Services first or select an approved existing vault.
- **Separate ownership:** A central team owns the workspace, vaults, or monitoring that many host pools share.
- **Policy-required monitoring:** Some subscriptions require the Log Analytics workspace before other resources are deployed.

## Deployment and Detailed References

- [Overview](README.md) - Deployment overview and dependencies.
- [Plan](plan.md) - Prerequisites, locations, DNS, and image discovery.
- [Deploy](deploy.md) - Deploy, redeploy, and validate host pools.
- [Operate](operate.md) - Scale, add hosts, and update images.
- [Monitor](monitor.md) - Monitoring choices and backup verification.
- [Reference](reference.md) - Identity, storage, security, and advanced settings.

**Next:** [Plan](plan.md).
