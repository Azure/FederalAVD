[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# Monitor AVD Alerts

## Alert rules

See the [host and profile response](respond-host-and-profile-alerts.md) and
[VM, storage and platform response](respond-vm-storage-and-platform-alerts.md) pages for
trigger and response guidance. A former session-host connection-failure rule is not deployed.
The [source modules](../../../deployments/add-ons/avdAlerts/modules/) define each signal,
evaluation frequency, severity, and condition.

With all categories enabled, the template deploys 19 pooled or 16 personal host-pool query
rules; eight VM rules per unique VM resource group (four metrics and four queries); six metrics
per storage account plus two shared storage-space query rules per deployment; two metrics per
ANF volume; and four subscription-scoped Service Health activity-log rules.

Latency alerts use dynamic thresholds, not fixed 50/100 ms limits. Critical host pool capacity
at 95% uses manual closure; `autoResolveAlert` does not override this rule. Service Health
activity-log resources do not declare a severity.

| Rule | Signal and default condition | Severity | Evaluation frequency |
| --- | --- | --- | --- |
| `alertCapacity50` | Log query: Host pool is at 50% or more capacity for 15 or more continuous minutes. Review scaling plan and available session hosts for the selected resource. | 3 | PT5M |
| `alertCapacity85` | Log query: Host pool is at 85% or more capacity for 15 or more continuous minutes. Review scaling plan and consider adding session hosts for the selected resource. | 2 | PT5M |
| `alertCapacity95` | Log query: Host pool is at or above 95% capacity. Immediate action required to add session hosts for the selected resource. | 1 | PT5M |
| `alertSessionHostUnhealthy` | Log query: A session host in the selected resource has been in a non-Available, non-Shutdown, non-Upgrading state for 15 or more continuous minutes and is not in drain mode (AllowNewSessions == true). Newly deployed hosts are excluded until they have been visible in the health status data for at least 15 minutes. Investigate WVDAgentHealthStatus and the VM directly. | 1 | PT5M |
| `alertNoResourcesAvailable` | Log query: Catastrophic: no healthy session hosts available for new connections in the selected resource. Diagnose host pool dependencies immediately. | 1 | PT15M |
| `alertVMHealthCheck` | Log query: A session host in the selected resource is available but a dependent resource (domain, FSLogix, SxS stack, URL check) is in a failed state. Only fires for hosts not in drain mode; requires 3 consecutive evaluations (15 minutes) before alerting. | 1 | PT5M |
| `alertConnAuthFailed` | Log query: A user in the selected resource failed to connect 3 or more times at the gateway or broker level in the last 15 minutes (no session host was assigned). Likely causes: MFA failure, Conditional Access policy block, expired token, or no available session hosts. Review the UserName and ErrorCodes dimensions. | 3 | PT5M |
| `alertDisconnectedUserPastThreshold` | Log query: A user in the selected resource has been disconnected but not logged off for more than 8 hours. Verify Remote Desktop session timeout and logoff policies are applied. This could affect scaling plans. | 3 | PT1H |
| `alertFSLogixProfile5PctFree` | Log query: FSLogix Event ID 34 in the selected resource: a user profile VHD has less than 5% free space. The alert includes the affected user, profile container, and storage account. Expand the VHD or clean up profile data. | 2 | PT5M |
| `alertFSLogixProfile2PctFree` | Log query: CRITICAL: FSLogix Event ID 33 in the selected resource: a user profile VHD has less than 2% free space. The alert includes the affected user, profile container, and storage account. Expand the VHD or clean up profile data immediately. | 1 | PT5M |
| `alertFSLogixNetworkIssue` | Log query: FSLogix Event ID 43: a session host in the selected resource cannot reach the FSLogix profile storage. Verify network connectivity between the session hosts and the storage account. | 1 | PT5M |
| `alertFSLogixDiskAttachFailed` | Log query: FSLogix Event ID 52 or 40: the profile VHD failed to attach at logon on a session host in the selected resource. The user received a temporary profile. Check FSLogix agent logs on the affected session host, verify the storage account is reachable from the VM, and confirm the VHD is not locked by another session or process. | 1 | PT5M |
| `alertFSLogixVhdReattachFailed` | Log query: FSLogix Event ID 56: a session host in the selected resource failed to reattach a profile VHD during user reconnect, exhausting all retry attempts (>= 3 events in 15 minutes). The profile path in RenderedDescription identifies the affected user. Check storage account reachability and the FSLogix log on the affected session host. | 2 | PT5M |
| `alertFSLogixServiceDisabled` | Log query: FSLogix Event ID 60: a service required by FSLogix is disabled on a session host in the selected resource. Re-enable the required service immediately. | 1 | PT5M |
| `alertFSLogixDiskCompaction` | Log query: FSLogix Event ID 62 or 63: profile disk compaction failed 3 or more times on a session host in the selected resource. VHD files will continue growing until compaction succeeds. Ensure the session host OS disk has sufficient free space and the profile VHD is not actively in use, then retry compaction. | 2 | PT5M |
| `alertFSLogixDiskInUse` | Log query: FSLogix Event ID 51: a session host in the selected resource has detected a profile VHD locked by another VM 3 or more times in the last 15 minutes. Check for a stale .lck file on the share, or a session that did not cleanly log off. | 2 | PT5M |
| `alertFSLogixCorruptedProfile` | Log query: FSLogix Event ID 28 in the selected resource: a user profile VHD is corrupted or could not be mounted and the user was loaded into a temporary profile. Data written during this session will be lost. Investigate and repair the profile VHD. | 1 | PT5M |
| `alertFSLogixCompactionPrecheck` | Log query: FSLogix Event ID 58 or 61 in the selected resource: VHD disk compaction was aborted before starting, either because the host disk lacks free space for the operation (58) or the VHD is in use (61). Profile VHDs will grow unbounded until compaction can complete. | 3 | PT5M |
| `alertSlowSessionLogon` | Log query: A user in the selected resource took more than 2 minute(s) to reach a productive desktop (new sessions only; client-side credential and SSO time excluded). Common causes: FSLogix profile bloat, GPO processing delay, slow storage, or startup scripts. Review FSLogix profile sizes and storage latency. | 3 | PT15M |
| `alertCPU85` | Percentage CPU: Session host CPU usage exceeded 85% average over 15 minutes. Host pool: the selected resource. VM resource group: the selected resource. Review high-CPU processes and consider adding more session hosts or adjusting the scaling plan. | 2 | PT5M |
| `alertCPU95` | Percentage CPU: CRITICAL: Session host CPU usage exceeded 95% average over 15 minutes. Host pool: the selected resource. VM resource group: the selected resource. Users on this host are likely experiencing severe performance degradation. | 1 | PT5M |
| `alertOSDiskBandwidth85` | OS Disk Bandwidth Consumed Percentage: OS Disk bandwidth consumption on a session host is at or above 85%. Host pool: the selected resource. VM resource group: the selected resource. The VM is nearing its disk IOPS limit. Consider moving to a larger or premium disk SKU. | 2 | PT5M |
| `alertOSDiskBandwidth95` | OS Disk Bandwidth Consumed Percentage: CRITICAL: OS Disk bandwidth on a session host is at or above 95%. Host pool: the selected resource. VM resource group: the selected resource. Users will experience severe I/O latency. Upgrade disk SKU immediately. | 1 | PT5M |
| `alertLocalDiskFree10` | Log query: A session host in the selected resource has 10% or less free space on the C: drive. Review disk usage and clean up temporary files or expand the OS disk. | 2 | PT15M |
| `alertLocalDiskFree5` | Log query: CRITICAL: A session host in the selected resource has 5% or less free space on the C: drive. Immediate action required to free disk space. | 1 | PT15M |
| `alertMemoryLow2GB` | Log query: Available memory on a session host in the selected resource dropped below 2 GB average over 15 minutes. Users may experience application slowdowns. Review memory usage and consider adding more session hosts or adjusting the scaling plan. VMs booting within the last the selected resource minutes are excluded. | 2 | PT5M |
| `alertMemoryLow1GB` | Log query: CRITICAL: Available memory on a session host in the selected resource dropped below 1 GB average over 15 minutes. Users will likely experience application crashes and severe performance issues. Add more session hosts immediately. VMs booting within the last the selected resource minutes are excluded. | 1 | PT5M |
| `alertServerLatency50` | SuccessServerLatency: Storage account server latency exceeded its dynamically learned baseline. This may indicate performance degradation for FSLogix user profiles. Storage account: the selected resource. Dynamic medium sensitivity, 3 of 4 periods. | 2 | PT5M |
| `alertServerLatency100` | SuccessServerLatency: Storage account server latency significantly exceeded its dynamically learned baseline. Users may be experiencing slow profile loading or degraded application performance. Storage account: the selected resource. Dynamic low sensitivity, 4 of 4 periods. | 1 | PT5M |
| `alertE2ELatency50` | SuccessE2ELatency: End-to-end latency from session host to storage exceeded its dynamically learned baseline. This includes network latency and may indicate network path or performance issues. Storage account: the selected resource. Dynamic medium sensitivity, 3 of 4 periods. | 2 | PT5M |
| `alertE2ELatency100` | SuccessE2ELatency: End-to-end latency from session host to storage significantly exceeded its dynamically learned baseline. Users are likely experiencing degraded profile performance. Storage account: the selected resource. Dynamic low sensitivity, 4 of 4 periods. | 1 | PT5M |
| `alertAvailability` | Availability: Storage account availability dropped below 99%. FSLogix user profiles and MSIX App Attach may be unavailable. Storage account: the selected resource. | 1 | PT5M |
| `alertFileShareThrottling` | Transactions: Azure Files share is being throttled due to high IOPS. Users may experience slow profile operations. Consider upgrading to a higher tier or increasing the provisioned capacity. Storage account: the selected resource. | 2 | PT5M |
| `alertStorageLowSpace15` | Log query: An Azure Files share used for FSLogix profiles has 15% or less free space. Review share quota and used space, and increase quota to avoid profile load failures. | 2 | PT10M |
| `alertStorageLowSpace5` | Log query: CRITICAL: An Azure Files share used for FSLogix profiles has 5% or less free space. New profile loads will fail when the share fills up. Increase quota immediately. | 1 | PT10M |
| `alertAnfVolume85` | VolumeConsumedSizePercentage: Azure NetApp Files volume the selected resource has consumed 85% or more of its provisioned capacity. Expand the volume before it fills completely to prevent profile load failures. | 2 | PT1H |
| `alertAnfVolume95` | VolumeConsumedSizePercentage: CRITICAL: Azure NetApp Files volume the selected resource has consumed 95% or more of its provisioned capacity. Expand the volume immediately - new FSLogix profile mounts will fail when the volume is full. | 1 | PT1H |
| `alertServiceIssue` | Service Health: An active Azure service incident has been detected that may be affecting AVD components in this subscription. | Not specified | Event |
| `alertPlannedMaintenance` | Service Health: Planned Azure maintenance has been scheduled that may affect AVD components in this subscription. | Not specified | Event |
| `alertHealthAdvisory` | Service Health: An Azure Health Advisory has been issued for services in this subscription. Review to determine if action is required for your AVD environment. | Not specified | Event |
| `alertSecurity` | Service Health: An Azure Security Advisory has been issued for services in this subscription. Review immediately for potential security impact on your AVD environment. | Not specified | Event |

## Query Design and Validation

All log-based alert queries in this add-on were validated against the official Microsoft
**AVD Insights** workbooks (the five workbooks published to the Azure Monitor Workbooks
gallery and accessible from the AVD host pool **Insights** blade): Alerts, Connection
Diagnostics, Host Diagnostics, Utilization Report, and User Report.

Where a workbook and an alert query cover the same condition, the workbook query was used
as the authoritative source. Deviations from workbook patterns are intentional and documented
below.

### Why alert queries differ from workbook queries

| Reason | Detail |
| --- | --- |
| **Point-in-time vs. exploration** | Workbook queries are written for interactive visualization — they use `render` clauses, `bin()` time bucketing, and wide time range parameters. Alert queries must return a single scalar count comparable to a threshold at a fixed point in time. These are structurally different objectives. |
| **`overrideQueryTimeRange` constraint** | Azure Monitor Scheduled Query Rules enforce: `overrideQueryTimeRange >= windowSize × numberOfEvaluationPeriods`. Workbook queries have no equivalent constraint. Alerts with `numberOfEvaluationPeriods: 3` (capacity 50%/85%, VM health check) require a wider `overrideQueryTimeRange` than the KQL `ago()` lookback alone would suggest. |
| **Noise suppression guards** | Some alert queries add guards that workbooks do not need. For example, `alertSessionHostUnhealthy` excludes hosts that have been visible in health status data for fewer than 15 minutes (`FirstSeen <= ago(15m)`). Workbooks show all history; alert rules should not fire for a host that is legitimately still initializing after deployment. |
| **Cloud compatibility** | Workbook queries occasionally reference workspace-specific functions or preview features not available in all Azure clouds. Alert queries use only cloud-agnostic KQL constructs that work in Commercial, Government, and air-gapped environments. |
| **Persistent-state event sources** | Some FSLogix conditions (container < 5% free — EventID 34; container < 2% free — EventID 33; required service disabled — EventID 60) emit a single event at a specific moment (logon, service transition) and then go silent — even while the underlying condition remains. Workbooks are browsed on demand and have no resolution concept. Alert rules with `autoMitigate: true` would auto-resolve as soon as the event ages out of the query window, giving a false "resolved" signal. These three alerts use `overrideQueryTimeRange: P2D` (48 hours — the maximum supported granularity) to hold the alert fired as long as possible after the last triggering event, giving operators time to remediate before auto-resolution occurs. |

### Specific workbook-aligned patterns adopted

| Alert | Workbook source | Notes |
| --- | --- | --- |
| `alertSlowSessionLogon` | Connection Performance workbook | Adopted the workbook's `RdpStackConnectionEstablished` leftsemi join to isolate new-session logons, and the `OnCredentialsAcquisitionCompleted` / `SSOTokenRetrieval` leftouter joins to subtract client-side latency (credential acquisition and SSO token retrieval) from the total logon duration. This ensures the alert measures host-side logon latency only. |
| Capacity (50% / 85% / 95%) | Host Diagnostics / Utilization Report workbooks | `arg_max(TimeGenerated, *) by SessionHostName` pattern to get the latest row per host; `iff(AllowNewSessions and Status == 'Available', MaxSessions, 0)` for denominator to exclude drained hosts. Numerator uses `ActiveSessions + InactiveSessions` (aligned with Utilization Report workbook) — disconnected sessions (`InactiveSessions`) keep their slot on the host and count against `MaxSessions`, so omitting them caused capacity alerts to not fire when users disconnected without logging off. `InactiveSessions` is cast via `tolong(column_ifexists('InactiveSessions', 0))` for cloud compatibility. **Denominator fallback:** `WVDAgentHealthStatus.MaxSessions` is not reliably populated in all environments (the Microsoft Utilization Report workbook retrieves `maxSessionLimit` from the ARM API via Azure Resource Graph, not from this column). The alert module reads `maxSessionLimit` directly from the host pool resource at deployment time (`existing` resource reference) and uses it as the fallback: `iff(tolong(column_ifexists('MaxSessions', 0)) > 0, tolong(column_ifexists('MaxSessions', 0)), long(<maxSessionLimit>))`. No user-supplied parameter is required. |
| `alertSessionHostUnhealthy` | Host Diagnostics workbook | Status, AllowNewSessions, and LastAvailable pattern aligned with workbook; `FirstSeen` guard added for alert-specific noise suppression. |
| `alertConnAuthFailed` | Connection Diagnostics workbook | Scoped to gateway/broker failures (`isempty(SessionHostName)`) rather than the workbook's combined view. Uses `WVDErrors` + `isempty(SessionHostName)` — appropriate because auth/gateway failures always produce error codes. A separate session-host-level connection failure alert was evaluated but removed: `WVDConnections State=='Completed'` without `RdpStackConnectionEstablished` is too ambiguous to alert on reliably — client crashes, network blips, and rapid reconnect storms are structurally indistinguishable from host-side failures at the query level. Host health is covered by `alertSessionHostUnhealthy` and `alertVMHealthCheck`. |

**Next:** [Troubleshoot](troubleshoot.md)
