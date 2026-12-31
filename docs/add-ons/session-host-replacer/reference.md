[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Alerts](alerts.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [How it works](how-it-works.md)

# Session Host Replacer configuration reference

## Session Host Replacer configuration reference

This reference describes Session Host Replacer settings, defaults, tags, and supported operating choices. Use it with the [deployment guide](deploy.md) and [canonical replacement flow](how-it-works.md); settings do not bypass the flow's safety checks.

## Function App runtime

| Setting | Bicep default | Description |
| --- | --- | --- |
| `powerShellVersion` | `7.6` | PowerShell worker version for the Function App. It must be supported by Functions v4 in the deployment region. If regional runtime metadata is unavailable, the Portal form offers 7.6 preview and 7.4 fallback choices. Redeploy with a different value to change an existing app. |
| `logAnalyticsWorkspaceResourceId` | `''` | Optional workspace resource ID. When supplied, the deployment can enable Application Insights and deploy the workbook. |
| `deployWorkbook` | `true` | Whether to deploy the workbook. A workbook is created only when this is true and `logAnalyticsWorkspaceResourceId` is nonempty. |

PowerShell 7.4 or later is required **on your workstation** for the operator tools. The Function App runtime is selected separately by `powerShellVersion`. PowerShell 7.6 on Azure Functions requires .NET 10. See [Microsoft's PowerShell reference](https://learn.microsoft.com/azure/azure-functions/functions-reference-powershell#running-local-on-a-specific-version).

## Replacement mode and capacity

| Setting | Default | Applies to | Description |
| --- | --- | --- | --- |
| `replacementMode` | `SideBySide` | All | `SideBySide` adds and validates new hosts before retiring old ones. `DeleteFirst` removes a capacity-safe batch before deploying replacements. A one-time maintenance request can expedite a configured DeleteFirst replacer. |
| `targetSessionHostCount` | `0` | All | Desired pool count. `0` enables auto-detection for the next operation; a positive value is the target. SHR works toward this count, subject to its safety and capacity checks. |
| `drainGracePeriodHours` | `24` | All | Grace period for hosts with active sessions before forced removal (1-168 hours). Expiry can interrupt sessions. |
| `minimumDrainMinutes` | `15` | All | Minimum time in drain mode for hosts with zero sessions before removal is eligible (0-120 minutes). This is a buffer for API lag and race conditions. |

### Target session host count

`targetSessionHostCount=0` captures the current managed host count when a new operation begins.
A positive value requests that pool size. The active operation keeps its effective target until a
safe boundary adopts a supported change; setting the value back to `0` preserves the active target
and resumes auto-detection on the next operation. A target is not an unconditional capacity
guarantee. Readiness, cleanup, image, capacity, and authorization rules still apply. See
[target-count changes in the canonical flow](how-it-works.md#coordination-and-recovery-boundaries).

### SideBySide settings

| Setting | Default | Description |
| --- | --- | --- |
| `maxDeploymentBatchSize` | `100` | Maximum deployments per function run (1-1000). This caps concurrent ARM deployments regardless of progressive scale-up. |
| `minimumHostIndex` | `1` | Lowest hostname index for gap filling (1-999). Applies to both modes. |
| `enableShutdownRetention` | `false` | Deallocate and retain old hosts instead of deleting them, enabling operator-initiated rollback. |
| `shutdownRetentionDays` | `3` | Retention period before old hosts are deleted (1-7 days). |

### DeleteFirst settings

| Setting | Default | Description |
| --- | --- | --- |
| `maxDeletionsPerCycle` | `50` | Absolute ceiling for hosts deleted and replaced per cycle (1-100). Progressive scale-up or the capacity floor can reduce it. |
| `minimumCapacityPercentage` | `80` | Static online healthy capacity floor when no enabled scaling-plan schedule can be evaluated. With a plan, phase-aware limits apply and at least one online healthy host remains. New destructive batches freeze 60 minutes before RampUp and throughout RampUp and Peak. |

### Scaling plan exclusion contract

When a scaling plan is assigned, its **Exclusion tag** must match `tagScalingPlanExclusion`. The default tag name is `ScalingPlanExclusion`; `SessionHostReplacer` is the VM tag ownership value, not the tag name to enter in the plan.

For an enabled plan assigned only to this host pool, the worker can repair a blank or mismatched exclusion name after verifying full plan membership. A disabled reference to another pool still makes the plan shared. Initiation discovery is read-only and hands repairable work to the worker. Maintenance overrides do not repair plans; they require autoscale to be disabled.

Search invocation logs for `SCALING_PLAN_REPAIR`:

- **Pending** means read-only discovery found a repairable mismatch; it does not prove the worker ran or saved an operation.
- **Completed** means the worker verified the repaired tag and exclusive membership.
- **Blocked** means the plan is shared, the configured SHR tag is empty, repair is not authorized, or membership could not be verified.
- **Failed** means a required read, migration, write, or verification failed. Replacement is blocked.

A shared plan with a matching exclusion name is supported. A shared mismatch, blank name, failed read/write, or unverifiable repair blocks replacement. Disabled or absent plans need no match. When changing a nonblank name, SHR copies and verifies existing VM exclusions for this pool first; old tags remain and administrator ownership is preserved. SHR patches only `properties.exclusionTag`, rechecks membership, uses `If-Match` when an ETag is available, and reads back the result. The API does not always provide an ETag, so do not edit assignments or exclusion tags concurrently. See [the canonical scaling-plan behavior](how-it-works.md#shared-evaluation).

### Dynamic capacity from scaling plans

This behavior applies to DeleteFirst. The plan continues to manage ordinary host power. SHR protects draining and new hosts with its exclusion tag and releases validated replacements back to autoscale.

- The function reads the plan on each run and checks the active phase: RampUp, Peak, RampDown, or OffPeak.
- No new destructive batch starts 60 minutes before RampUp, during RampUp, or during Peak. Recovery, deployment monitoring, registration, validation, and release of healthy replacements continue.
- During RampDown and OffPeak, the scaling-plan percentage sizes safe batches while preserving at least one online healthy host.
- If no enabled plan can be evaluated, SHR uses `minimumCapacityPercentage`. The static floor is capped at target minus one while replacing a pool of at least two hosts, so the mode can progress one host at a time.
- A zero-percent OffPeak target never authorizes deletion of the last online healthy host. Exact-name DeleteFirst replacement is blocked for a one-host target.

The scaling plan must be assigned to the host pool and have `rampUpMinimumHostsPct` and `rampDownMinimumHostsPct` configured. No separate enablement parameter is needed. See [DeleteFirst flow](how-it-works.md#deletefirst) for the lifecycle gates.

For example, with plan targets of 90% (Peak), 80% (RampDown), 50% (OffPeak), and 60% (RampUp),
and `minimumCapacityPercentage=70`, SHR starts no new destructive batch before/during RampUp or
during Peak. It uses the plan target during RampDown and OffPeak, but never removes the last online
healthy host. A 0% OffPeak target therefore still retains one online healthy host.

Representative logs include:

```text
Destructive replacement is frozen during scaling phase 'OffPeak->RampUp (look-ahead)'.
FINAL_DELETE_SAFETY | OnlineHealthy: 10 | RequiredRemaining: 5 | Candidates: 5/8 | Frozen: False
Replacement capacity policy: minimum online healthy hosts=1, effective percentage=0%, destructive freeze=False
```

## Maintenance override request

The fields below are written by `Start-SessionHostMaintenanceReplacement.ps1`. They are not deployment parameters and do not require a separate maintenance Template Spec.

| Field | Constraint | Meaning |
| --- | --- | --- |
| `requestId` | Non-empty GUID | Prevents replay. |
| `approvedImageVersion` | Exact version | Image version pinned for the request. |
| `scheduledDateTimeUtc` | Future ISO 8601 UTC | Request start time. |
| `windowDurationMinutes` | 30-1440 | Window length. |
| `maxVmsRemoved` | 1-1000 | Maximum hosts in a destructive batch. |
| `logOffDelayMinutes` | 0-60 | Notification interval evaluated by the timer. |
| `logOffMessage` | 1-260 characters | Message sent to active sessions. |
| `forceSignOut` | Must be `true` | Explicit forced-sign-out authorization. |
| `allowFullPoolOutage` | Boolean | Allows capacity to reach zero when explicitly approved. |

The request is available only on DeleteFirst and requires autoscale to be disabled. It does not create a third continuous replacement mode. See the [operator procedure](operate.md#schedule-a-one-time-maintenance-override) and [canonical maintenance flow](how-it-works.md#one-time-maintenance-override).

## Progressive scale-up

| Setting | Default | Description |
| --- | --- | --- |
| `enableProgressiveScaleUp` | `false` | Enable percentage-based gradual deployment scale-up. |
| `initialDeploymentPercentage` | `20` | Starting batch size as a percentage of hosts still needed (1-100%). |
| `scaleUpIncrementPercentage` | `40` | Percentage-point increase after successful deployment runs (5-50%), up to 100%. |
| `successfulRunsBeforeScaleUp` | `1` | Consecutive successful deployment and registration runs required before increasing the percentage (1-5). |

Both modes use progressive scale-up when enabled. New image versions reset the progression; a failed deployment or a deployment without registration does not count as a successful run. The maximum batch, readiness, capacity, and scaling-phase rules can reduce or defer a planned batch. See [cross-cutting batch progression](how-it-works.md#cross-cutting-batch-progression).

## Image version and rollout

| Setting | Default | Description |
| --- | --- | --- |
| `replaceSessionHostOnNewImageVersionDelayDays` | `0` | Delay based on image publication time (0-30 days). It stages adoption but does not enforce pilot approval. |
| `allowImageVersionRollback` | `false` | Allow replacement when the current image is newer than the latest available image. The default prevents accidental downgrade. |
| `includeExcludedImageVersions` | `false` | Pilot pools only: include globally or regionally excluded gallery versions in numeric selection. Replication and other safeguards still apply. |

Gallery image references ending in `/versions/latest` (case-insensitive) are normalized to the parent image definition and follow the same numeric `major.minor.patch` ordering, exclusion filtering (including `includeExcludedImageVersions`), rollout delay, and completed regional replication checks. Specific `/versions/<major.minor.patch>` references remain pinned; other version names aren't supported; use the image definition ID or an exact version.

Exact gallery version IDs and Marketplace `version` values are accepted in parameter files; the rollback tool also pins a pool to an exact gallery version. For problems with a new image, use the [recovery ladder](operate.md#if-a-new-image-causes-problems) instead of hand-pinning. A hand pin remains until you redeploy with the image definition ID, or without a Marketplace version for a Marketplace image. Do not redeploy during a rollback pin: deployment parameters replace the pin; use `-ResumeLatest` for guided rollback recovery.

Use the [monthly image release gate](../../operate/monthly-image-release.md#establish-the-pilot-release-gate-before-publication) to validate a candidate before production adoption. A delay is not an approval gate.

## Session host tags

| Setting | Default | Description |
| --- | --- | --- |
| `fixSessionHostTags` | `true` | Add missing participation and deployment timestamp tags during execution. |
| `includePreExistingSessionHosts` | `true` | Include hosts that existed before SHR deployment. If false, only new hosts are managed. |
| `tagIncludeInAutomation` | `IncludeInAutoReplace` | Participation tag name. The value must be `true` for a host to participate. |
| `tagDeployTimestamp` | `AutoReplaceDeployTimestamp` | Deployment timestamp tag name (ISO 8601). |
| `tagPendingDrainTimestamp` | `AutoReplacePendingDrainTimestamp` | Drain-start timestamp tag name. |
| `tagShutdownTimestamp` | `AutoReplaceShutdownTimestamp` | Shutdown timestamp tag name for SideBySide retention. |
| `tagScalingPlanExclusion` | `ScalingPlanExclusion` | Protects new, draining, and retained hosts from autoscale. SHR-owned values are released only after exact-image health validation on eligible hosts. |
| `tagValidatedImage` | `AutoReplaceValidatedImage` | Exact-image AVD health validation evidence used for a confirmed scalable standby host. |

Cycle completion alone does not authorize releasing an exclusion. Administrator-owned values are preserved. See [scaling plan exclusion contract](reference.md#scaling-plan-exclusion-contract) and the [replacement flow](how-it-works.md#shared-evaluation).

## Device cleanup

| Setting | Default | Description |
| --- | --- | --- |
| `removeEntraDevice` | `true` | Required for native Entra-joined hosts in every mode, including vacant-name recovery. Optional for AD DS and hybrid-joined machines. Requires `Device.ReadWrite.All` when required or enabled. |
| `removeIntuneDevice` | `true` | Required for Intune-enrolled native Entra-joined hosts; optional and recommended for enrolled hybrid-joined machines. Requires `DeviceManagementManagedDevices.ReadWrite.All` when required or enabled. |

Intune is unavailable in Azure Government Secret and Top Secret unless the environment support team confirms otherwise. Disable Intune enrollment and cleanup when unavailable. Grant only the Entra role when that is the enabled cleanup target. See [managed identity prerequisites](plan.md#managed-identity-prerequisites) and [Graph permissions](deploy.md#grant-graph-api-permissions-to-managed-identity).

## Scheduling parameters

| Setting | Default | Description |
| --- | --- | --- |
| `timerSchedule` | `0 0,30 * * * *` | Six-field NCRONTAB schedule for new batch authorization, stored in `TimerSchedule`. Deployment derives `ContinuationTimerSchedule`: five-minute SideBySide reconciliation staggered one minute after the initiation minute, or every-minute DeleteFirst reconciliation. Redeploy to update both schedules. |
| `initiationEnabled` | `true` | Allows new timer-authorized batches. False holds new initiation while existing operation recovery and completion can continue. |
| `continuationTimeoutHours` | `168` | No-progress window for new operations (1-720 hours), excluding scheduled authorization waits. Expiry blocks expansion while guarded recovery can continue; legacy operations retain their fixed deadline until checked recovery. |

Examples use six fields, including seconds:

| Schedule | Meaning |
| --- | --- |
| `0 0,30 * * * *` | Every 30 minutes at :00 and :30. |
| `0 15,45 * * * *` | Every 30 minutes at :15 and :45. |
| `0 0 * * * *` | Hourly on the hour. |
| `0 0 */2 * * *` | Every two hours. |
| `0 0 8-17 * * 1-5` | Hourly on weekdays from 8 AM through 5 PM. |
| `0 0,30 8-17 * * 1-5` | Every 30 minutes on weekdays from 8 AM through 5 PM. |

For phase derivation and authorization windows, see [timer schedule guidance](deploy.md#timer-schedule-guidance).

## Networking inputs

| Input | Default | Use |
| --- | --- | --- |
| `infrastructureNetworkingConfig` | `{}` | Common public-access/private-endpoint settings with independent `storage` and `functionApp` overrides. Each family has its own permitted IP and service-endpoint lists. |
| `privateEndpointSubnetResourceIds` | `{}` | Independent existing nondelegated subnet IDs for Storage and Function App private endpoints. Use both `storage` and `functionApp` keys; the same subnet ID may be supplied to both. |
| `privateDnsZoneResourceIds` | `{}` | Supported namespaces are `blob`, `table`, and `websites`. Queue Storage is disabled. Empty IDs require approved external DNS, not public fallback. |

See the [networking guide](plan.md#deployment-networking-inputs) and [upgrade guide](upgrade.md#upgrading-an-existing-deployment).

## Environment settings

The deployment selects ARM, Graph, and Storage endpoints for the target Azure environment. Commercial Azure uses the global endpoints:

```json
{
  "ResourceManagerUri": "https://management.azure.com/",
  "GraphEndpoint": "https://graph.microsoft.com",
  "StorageSuffix": "core.windows.net"
}
```

GCC High and DoD use the Azure Government environment configuration:

```json
{
  "ResourceManagerUri": "https://management.usgovcloudapi.net/",
  "GraphEndpoint": "https://graph.microsoft.us",
  "StorageSuffix": "core.usgovcloudapi.net"
}
```

DoD requests can retry Graph against its DoD endpoint after an HTTP 401/403 from the Government Graph endpoint.

For Secret and Top Secret, endpoint construction is based on the target cloud's deployment metadata. Follow authorized in-environment guidance; this public reference does not publish restricted endpoint values, environment names, or DNS zones.

## Configuration examples

### Availability-first (SideBySide)

```bicep
replacementMode: 'SideBySide'
targetSessionHostCount: 0
DrainGracePeriodHours: 24
minimumDrainMinutes: 30
maxDeploymentBatchSize: 100
enableProgressiveScaleUp: true
initialDeploymentPercentage: 10
scaleUpIncrementPercentage: 20
enableShutdownRetention: true
shutdownRetentionDays: 3
```

### DeleteFirst for cost-sensitive pools

```bicep
replacementMode: 'DeleteFirst'
targetSessionHostCount: 20
drainGracePeriodHours: 4
minimumDrainMinutes: 5
maxDeletionsPerCycle: 5
minimumCapacityPercentage: 70
removeEntraDevice: true
removeIntuneDevice: true
```

### Gradual image adoption

```bicep
replacementMode: 'SideBySide'
targetSessionHostCount: 500
replaceSessionHostOnNewImageVersionDelayDays: 7
enableProgressiveScaleUp: true
successfulRunsBeforeScaleUp: 2
maxDeploymentBatchSize: 50
```

### Fast SideBySide batch for a small pool

```bicep
replacementMode: 'SideBySide'
targetSessionHostCount: 10
drainGracePeriodHours: 6
minimumDrainMinutes: 0
enableProgressiveScaleUp: false
maxDeploymentBatchSize: 10
replaceSessionHostOnNewImageVersionDelayDays: 0
```

**Next:** [How it works](how-it-works.md).
