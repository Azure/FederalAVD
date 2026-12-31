[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# AVD Alerts reference

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | None (required) | None specified | Azure region for the Automation Account and alert rule resources. |
| `tags` | object | Empty | None specified | Flat tags for the Automation Account, runbook and new resource group, or the Portal Automation Account tag bag. |
| `alertNamePrefix` | string | AVD | None specified | Prefix for all alert rule names (e.g. "AVD"). |
| `autoResolveAlert` | bool | true | None specified | Whether alert rules should auto-resolve when the condition clears. |
| `resourceGroupName` | string | None (required) | None specified | Name of the resource group where the Automation Account and alert resources will be deployed. |
| `createResourceGroup` | bool | false | None specified | Set to true to create the resource group. Set to false if it already exists. |
| `logAnalyticsWorkspaceResourceId` | string | None (required) | None specified | Resource ID of the Log Analytics Workspace where AVD diagnostic data is collected. |
| `actionGroupResourceId` | string | None (required) | None specified | Resource ID of the existing Action Group to receive alert notifications. |
| `hostPoolInfo` | array | None (required) | None specified | Host pools to monitor: objects with hostPoolResourceId, vmResourceGroupId, and hostPoolType (Pooled or Personal). |
| `storageAccountResourceIds` | array | Empty | None specified | Resource IDs of Azure Files storage accounts used for FSLogix profile storage. When provided, metric and log-based storage alerts are deployed. |
| `anfVolumeResourceIds` | array | Empty | None specified | Resource IDs of Azure NetApp Files volumes used for FSLogix profile storage. When provided, ANF volume capacity alerts are deployed. |
| `automationAccountNameOverride` | string | Empty | None specified | Explicit name override for the Automation Account. When empty, the auto-generated name is used: aa-avd-alerts-{regionAbbr}. |
| `runbookContentUriStorage` | string | Public GitHub runbook URI | None specified | Storage-log runbook PS1 URI. Empty skips automatic publishing; manually publish before the first scheduled run in restricted environments. |
| `deploymentTime` | string | Generated at deployment | None specified | UTC timestamp used to compute the first schedule start time. Defaults to deployment time. |
| `createJobSchedules` | bool | true | None specified | Create runbook/schedule links on first deployment. Set false on redeployment to preserve existing links and avoid association conflicts. |
| `enableCapacityAlerts` | bool | true | None specified | When false, host pool capacity alert rules (50%, 85%, 95%) are not deployed. |
| `enableAvailabilityAlerts` | bool | true | None specified | When false, host availability and VM health alert rules are not deployed. |
| `enableConnectionAlerts` | bool | true | None specified | When false, user connection failure and disconnected session alert rules are not deployed. |
| `enableLocalDiskAlerts` | bool | true | None specified | When false, session host local disk free-space alert rules are not deployed. |
| `enableFslogixAlerts` | bool | true | None specified | When false, FSLogix profile alert rules are not deployed. |
| `enableCpuAlerts` | bool | true | None specified | When false, session host VM CPU alert rules are not deployed. |
| `enableMemoryAlerts` | bool | true | None specified | When false, session host VM available memory alert rules are not deployed. |
| `memoryAlertStartupExclusionMinutes` | int | 20 | Minimum 0; Maximum 60 | Minutes of Perf data stream age required before memory alerts fire. A VM whose oldest Perf record in the 1-hour lookback window is newer than this value is treated as still starting up and excluded. Set to 0 to disable. |
| `slowLogonThresholdMinutes` | int | 2 | Minimum 1; Maximum 30 | Logon duration threshold in minutes. The slow logon alert fires when a user takes longer than this value to reach a productive desktop. Minimum 1, maximum 30. |
| `disconnectedSessionAlertThresholdHours` | int | 8 | Minimum 1; Maximum 47 | Hours after which a disconnected-but-not-logged-off session triggers an alert. Minimum 1, maximum 47. |
| `enableOsDiskAlerts` | bool | true | None specified | When false, session host VM OS disk bandwidth alert rules are not deployed. |
| `enableStorageLatencyAlerts` | bool | true | None specified | When false, Azure Files storage latency alert rules are not deployed. |
| `enableStorageAvailabilityAlerts` | bool | true | None specified | When false, Azure Files storage availability alert rules are not deployed. |
| `enableStorageThrottlingAlerts` | bool | true | None specified | When false, Azure Files file share throttling alert rules are not deployed. |
| `enableAnfCapacityAlerts` | bool | true | None specified | When false, ANF volume capacity alert rules are not deployed. |
| `enableServiceHealthAlerts` | bool | true | None specified | When false, Azure Service Health activity log alert rules are not deployed. |

## Outputs

No outputs.

**Next:** [Host and profile response](respond-host-and-profile-alerts.md)
