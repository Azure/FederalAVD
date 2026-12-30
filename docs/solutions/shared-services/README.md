[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Shared Services

The optional subscription-scoped Shared Services deployment owns regional resources for reuse
by FederalAVD deployments. Deploy it independently when a consumer needs resources first or
those resources have a separate enterprise lifecycle.

Select a combined Premium credentials and encryption Key Vault, monitoring, AVD shared and
global-feed workspaces, or an FSLogix Azure Files backup vault and policy. Private endpoints can
be selected for new vaults and managed workspace feeds.

Standard and automated host-pool orchestrators compose the same capability modules and can create
or adopt shared resources themselves. The disposable Standard PoC uses host-pool-specific naming
overrides; full production forms use shared naming by default.

**Next:** [Plan Shared Services](plan.md).
