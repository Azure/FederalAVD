[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# Troubleshoot AVD Alerts

## Troubleshooting

### Alert rules deployed but no alerts firing

1. Verify AVD diagnostic settings are enabled and sending data to the workspace:
   `WVDConnections`, `WVDAgentHealthStatus`, `WVDErrors`, `Perf`, `Event`.
2. Confirm the workspace is the same one selected during deployment.
3. For log-based alerts, the query window must contain matching data. Use Log Analytics
   to run the alert query manually against the workspace.
4. For storage log-based alerts, verify the `AvdStorageLogData` runbook has run at
   least once successfully (Automation Account → Jobs).

### Storage space alerts not firing

The `AvdStorageLogData` runbook writes share usage data to the Automation Account job stream,
which Log Analytics ingests via diagnostic settings. If no data appears:

1. Check Automation Account → Jobs for `AvdStorageLogData` run status and output.
2. Verify the managed identity has **Storage Account Contributor** on the storage RGs.
3. Verify diagnostic settings on the Automation Account are pointing to the workspace.

### Deployment fails with `Conflict / jobSchedule already exists`

See [Redeployment](operate.md#redeployment) above.

### Service Health alerts not firing

The Action Group must be at the **global** location. The deployment form enforces this, but if
deploying via PowerShell/CLI, verify the action group location:

```powershell
(Get-AzActionGroup -ResourceGroupName '<resource-group>' -Name '<action-group-name>').Location
```

Expected: `global`

### KQL semantic errors on alert rules

All queries in this add-on explicitly cast `WVDAgentHealthStatus` string columns to their
correct numeric types (`tolong()`, `tobool()`) before aggregation. If you see KQL type errors
in the Azure Portal alert rule editor, ensure you are viewing the version deployed from this
add-on and not an older manually edited copy.

---

**Next:** [Reference](reference.md)
