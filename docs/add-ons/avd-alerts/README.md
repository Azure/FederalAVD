[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# AVD Alerts

Deploy subscription-scoped Azure Monitor rules for AVD host pools, session hosts, FSLogix,
Azure Files, Azure NetApp Files, and Service Health. Use the add-on to route operational alerts
through an existing action group.

With all categories enabled, it creates up to 19 scheduled query rules per pooled host pool
or 16 per personal pool. VM rules are deployed once per unique VM resource group. Four Service
Health rules are subscription-scoped; storage and ANF rules require the corresponding inputs.

**Next:** [Plan](plan.md)
