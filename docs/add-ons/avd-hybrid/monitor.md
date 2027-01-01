[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor AVD Hybrid (Azure Arc)

This add-on ships with diagnostics disabled by default (`existingLogAnalyticsWorkspaceResourceId`
is empty) to avoid introducing metered Azure resources. Connect an existing Log Analytics
workspace when centralized audit and session diagnostics are required.

## Opt-in Log Analytics diagnostics

Supply `existingLogAnalyticsWorkspaceResourceId` in `Create` mode (or check **Send WVDInsights
diagnostics to an existing Log Analytics workspace** in the Portal form). When set, the add-on
attaches a `WVDInsights` diagnostic setting to the newly created host pool, application group,
and newly created feed workspace (not to an adopted existing feed workspace in `workspaceMode: 'Update'`).

- The shared resource modules emit `categoryGroup: 'allLogs'` on Analytics-only log tables,
  including the non-applicable `AutoscaleEvaluationPooled` category (`WVDAutoscaleEvaluationPooled`
  table), plus `ConnectionGraphicsData`, `NetworkData`, `MultiLinkAdd`, and `SessionHostManagement`
  (none of those four non-network categories support ingestion-time transformation).
- Do **not** set daily ingestion caps on shared compliance or Sentinel workspaces because caps drop
  unrelated security and audit logs; prefer a dedicated workspace or retention tuning if cost
  capping is required.
- `WVDInsights` Log Analytics delivery is **untested in a live deployment** in both Azure
  Commercial and Azure Government (unavailable in air-gapped clouds).

## Verify onboarding status

Check both the Azure Arc extension provisioning state and the AVD session host state after
deployment:

1. **Extension provisioning state:** confirm `Microsoft.AzureVirtualDesktop.CloudDeviceExtension`
   reports `Succeeded` on each target machine in the dedicated Arc resource group.
2. **Session host availability:** allow up to 15 minutes after extension completion for the host
   to appear as `Available` in the host pool.

```powershell
# Check CloudDeviceExtension provisioning state on one Arc machine
Get-AzConnectedMachineExtension `
  -ResourceGroupName '<arc-resource-group>' `
  -MachineName '<arc-host-01>' `
  -Name 'Microsoft.AzureVirtualDesktop.CloudDeviceExtension' |
  Select-Object Name, ProvisioningState

# Check registered session hosts in the target host pool
Get-AzWvdSessionHost `
  -ResourceGroupName '<control-plane-rg>' `
  -HostPoolName '<host-pool-name>' |
  Select-Object Name, Status, AllowNewSession
```

**Next:** [Troubleshoot](troubleshoot.md)
