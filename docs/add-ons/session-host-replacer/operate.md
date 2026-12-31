[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Alerts](alerts.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Operate Session Host Replacer

## If a new image causes problems

Start at the top row and go only as far as needed.

| Situation | Do this | What happens |
| --- | --- | --- |
| Stop starting new batches | [Hold new batches, not existing recovery](#hold-new-batches-not-existing-recovery). | New batches stop; work in flight finishes and recovery continues. |
| Finish the active rollout on a different version | [Request a different image for future batches](#request-a-different-image-for-future-batches). | Once the request is applied and the next batch is authorized, remaining batches use that exact version. |
| Put the previous hosts back | For SideBySide with shutdown retention, [roll back to shutdown-retention hosts](#roll-back-to-shutdown-retention-hosts). | Retained hosts restart and bad-image hosts drain; the pool stays pinned until `-ResumeLatest`. |
| Keep pools off the bad version | In [Azure Compute Gallery](https://learn.microsoft.com/azure/virtual-machines/shared-image-galleries), set **Exclude from latest** on the version or publish a fixed higher version. | Pools following the definition skip the excluded version when `includeExcludedImageVersions=false`; a fixed higher version must pass selection safeguards. Exact-version pins and pilot pools can still select the bad version. |
| Last resort: stop everything | Stop the Function App; use the [recovery guide](troubleshoot.md#recover-after-fixing-the-original-cause) before restarting. | Both timers stop, but accepted ARM work is not cancelled, drains and deletions are not undone, and autoscale keeps running. |

## Review or Update Existing Operational Settings

Use [Set-SessionHostReplacerConfiguration.ps1](../../../deployments/add-ons/sessionHostReplacer/tools/Set-SessionHostReplacerConfiguration.ps1)
from the repository root to review or change supported operational settings:

```powershell
# Review supported settings without changing them.
.\deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1 `
  -FunctionAppName '<function-app-name>' `
  -ResourceGroupName '<function-app-resource-group>'

# Preview a safer DeleteFirst batch.
.\deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1 `
  -FunctionAppName '<function-app-name>' `
  -ResourceGroupName '<function-app-resource-group>' `
  -MinimumCapacityPercentage 90 `
  -MaxDeletionsPerCycle 2 `
  -WhatIf
```

The helper reads the complete app-settings collection, displays only supported non-secret
settings, validates mode-specific combinations, shows a before/after diff, and writes the complete
collection so unrelated Function App settings are preserved. App-setting changes restart the app.
Update the authoritative deployment parameters too; later redeployment can overwrite direct
app-setting changes.

Supported settings can still be protected during an active operation:

| Setting category | Active-operation behavior |
| --- | --- |
| Initiation hold, drain timings, capacity percentage, batch ceilings, progressive scale-up controls, retention days | Read by later invocations; existing authorization and live safety checks still govern actions. |
| Target host count | Positive changes apply at safe batch boundaries. `0` keeps the active target and enables auto-detection for the next operation. See [target count](reference.md#target-session-host-count). |
| Retention enablement, rollback permission, excluded-image inclusion | Protected by the operation fingerprint; a change stops reconciliation in `NeedsAttention`. |
| Continuation timeout | Sets the deadline for a new operation; does not extend active work. |
| Image publication-age delay | Does not replace the image already pinned to an active operation. |

The helper does not change replacement mode, timer schedule, identities, networking,
device-cleanup permissions, template references, or other deployment resources. Change those with
the Template Spec or Bicep deployment. Review [timer schedule guidance](deploy.md#timer-schedule-guidance)
and the [coordination/recovery boundaries](how-it-works.md#coordination-and-recovery-boundaries)
before changing settings during active work.

Required permissions are `Microsoft.Web/sites/read` and
`Microsoft.Web/sites/config/list/action` for review, plus
`Microsoft.Web/sites/config/write` for updates. Stopping the app stops both timers; it does not
cancel external ARM work or stop autoscale. For recovery actions, use the
[operator guide](troubleshoot.md#recover-after-fixing-the-original-cause).

### Image references

A gallery image reference can be an image definition ID (recommended), an exact version, or
`.../versions/latest`, which SHR treats as the image definition.

Exact gallery version IDs and Marketplace `version` values are accepted in parameter files; the
rollback tool also pins a pool to an exact gallery version. For problems with a new image, use the
[ladder above](#if-a-new-image-causes-problems) instead of hand-pinning. A hand pin remains until
you redeploy with the image definition ID, or without a Marketplace version for a Marketplace
image. Do not redeploy during a rollback pin: deployment parameters replace the pin; use
`-ResumeLatest` for guided rollback recovery.

> [!WARNING]
> **Before you update the add-on:** Pools using `.../versions/latest` with
> `includeExcludedImageVersions=true` start considering excluded (pilot) versions on the next run,
> which can start a replacement cycle. Set `includeExcludedImageVersions` to `false` first if that
> is not intended.

## SHR Operator Quick Guide

Use this runbook when replacements appear stuck, an invocation fails, or you need to change the
active rollout image. Applies to standard-management host pools running the current SHR code.
An upgrade does not automatically recover an existing stopped operation.

**Private endpoints are recommended, not required.** Use the deployment's approved network
access model. For public endpoints, verify public network access and any firewall/IP restrictions.
For private endpoints, verify private DNS resolution and routing from the Function App and,
separately, from the operator's machine. Permissions are required in either model.

## Operator access at a glance

These are named built-in role options for the **signed-in operator**, not the Function App's
managed identity. Combine the rows needed for the task; an equivalent approved custom role
can provide narrower access.

| Task | Operator role and scope |
| --- | --- |
| Open the workbook/native logs | **Log Analytics Reader** on the workload workspace, plus **Reader** on the workbook, Application Insights component and host pool for discovery/navigation. |
| Inspect resources and deployment failures | **Reader** on the SHR, session-host VM and host-pool resource groups, plus any separately scoped gallery and session-host Template Spec. |
| Collect guest diagnostic excerpts | **Reader** on the selected VM for preview. Apply additionally requires `Microsoft.Compute/virtualMachines/runCommand/action`; **Virtual Machine Contributor** on that VM is a sufficient but privileged built-in option. |
| Inspect saved state | **Storage Table Data Reader** on the SHR storage account (or the required tables), plus **Reader** on the storage account for discovery. |
| Preview/request an image change | **Website Contributor** on the Function App for app-settings reads; **Reader** on the gallery; **Storage Table Data Reader** for preview or **Storage Table Data Contributor** for Apply on `shrContinuation`. |
| Hold/resume initiation or update supported app settings | **Website Contributor** on the Function App. |
| Preview/apply checked recovery | **Website Contributor** on the Function App and the resource **Reader** access above. Table preview needs **Storage Table Data Reader** on `shrContinuation`; Apply needs **Storage Table Data Contributor** on both `shrContinuation` and `sessionHostDeploymentState`. |

**Website Contributor can change/delete the app and read sensitive configuration**; it is a
convenient built-in option, not a read-only role. Prefer an approved narrower role for preview-only
operators. **Reader/Contributor on Azure resources do not grant Entra-authenticated Table data
access.** See [operator RBAC setup](plan.md#operator-rbac-and-access-setup) for
profiles, scopes and access checks. Network access is separate from all these role assignments.

## Use the supported action

Run these commands from the **repository root**, using PowerShell **7.4 or later on your workstation**, `Az.Accounts`, the
correct signed-in cloud/subscription, and access to the configured Table endpoint (public or
private, as deployed). Replace placeholders:

```powershell
Connect-AzAccount -Environment '<registered-cloud-name>' -Subscription '<subscription-id>'
$shr = @{
    FunctionAppName = '<shr-name>'
    ResourceGroupName = '<shr-resource-group>'
}
$tools = '.\deployments\add-ons\sessionHostReplacer\tools'
```

For example, the registered cloud is `AzureCloud` for Commercial or `AzureUSGovernment` for
Government. Use your registered environment for an air-gapped cloud.

### Hold new batches, not existing recovery

```powershell
& "$tools\Set-SessionHostReplacerConfiguration.ps1" @shr -InitiationEnabled $false
```

Use `$true` to resume. This app-setting change restarts the app and can leave a lease wait.
Persist the matching deployment parameter. **This is not an emergency stop:** checkpointed
work and retirement may continue. Stopping the Function App stops both timers, but does not
cancel accepted ARM operations, undo deletion/drain, or stop autoscale.

### Schedule a one-time maintenance override

An administrator can schedule one approved maintenance window on an existing DeleteFirst
replacer. This is not a third replacement mode. SideBySide replacers are not eligible. Disable
the scaling plan, and confirm there is no replacement deployment, pending recovery, SHR-owned
drain, or shutdown-retention VM. Do not redeploy SHR while a request is active.

Use the guarded command from the repository root in PowerShell 7.4 or later **on your workstation**.
Run `-WhatIf` first and use an exact approved image version and UTC maintenance window:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Start-SessionHostMaintenanceReplacement.ps1 `
   -FunctionAppName '<function-app-name>' `
   -ResourceGroupName '<function-app-resource-group>' `
   -ApprovedImageVersion '<major.minor.patch>' `
   -ScheduledDateTime '<future-date-time>' `
   -TimeZoneId '<time-zone-id>' `
   -WindowDurationMinutes 240 `
   -MaxVmsRemoved 5 `
   -LogOffDelayMinutes 15 `
   -ForceSignOut `
   -WhatIf
```

Remove `-WhatIf` only after reviewing the preview. A one-host pool or any request that can reduce
available capacity to zero also requires `-AllowFullPoolOutage`. The script preserves unrelated
Function App settings and writes a non-secret JSON request. Updating the app setting restarts the
Function App; this does not guarantee an exact execution/sign-out time. While the request waits,
normal replacement initiation is suspended, but deployment monitoring, failed-deployment cleanup,
and exact-name recovery of work already in flight continue.

During the window, SHR drains and notifies sessions, waits the configured delay, explicitly logs
off AVD sessions, verifies zero sessions, then replaces the batch with the same names and placement.
The request ID prevents replay. When the window closes, no new destructive batch begins, but work
already draining or deleted continues through recovery. On completion or expiry, continuous
DeleteFirst behavior resumes. Scheduling and runtime fail closed if retained-host VMs exist.

Before replacing a prior request, confirm in the workbook that it completed or expired and that no
recovery or pending-host mapping remains. Then use `-ReplaceExistingRequest`; it prevents
overwriting an active request. For manual drain/restore without SHR-driven replacement, use
[`Set-SessionHostMaintenanceMode.ps1`](../../../deployments/Set-SessionHostMaintenanceMode.ps1); it changes
session acceptance and scaling-plan exclusion tags but does not schedule replacement or sign out users.

### Request a different image for future batches

Requires a **Running**, gallery-backed operation, an exact `major.minor.patch` version in the
same image definition, no active maintenance override, app/config and image read access,
and Table Data Reader for preview / Data Contributor for Apply:

```powershell
& "$tools\Request-SessionHostReplacerImageChange.ps1" @shr -ImageVersion '1.0.11'
& "$tools\Request-SessionHostReplacerImageChange.ps1" @shr -ImageVersion '1.0.11' -Apply
```

Submission is **not** application or deployment. SideBySide waits for the current deployment's
health and scaling handoff, but not all old-host drains; DeleteFirst finishes its destructive
batch first. A **fresh scheduled authorization** is still required for the new-image batch.
The request does not restart the app or change image selection for future operations.
An outstanding request cannot be overwritten.

Verify `ImageTargetChanged` / `LastImageChangeRequestId`, then the new batch's deployment image.
`WaitingForImageBatchAuthorization` means the target changed but the batch has not started.
`LastImageChangeRejectedId` / `ImageChangeError` explain rejection; fix eligibility before
submitting a replacement request. Transient validation failures defer rather than reject.
See the [full image-change contract](how-it-works.md#change-the-rollout-image).

### Roll back to shutdown-retention hosts

Use rollback only for a SideBySide replacer with retained old hosts. From the repository root in
a signed-in PowerShell 7.4 or later session **on your workstation**, preview first with `-WhatIf`:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Invoke-SessionHostRollback.ps1 `
      -FunctionAppName '<function-app-name>' `
      -FunctionAppResourceGroupName '<function-app-resource-group>' `
      -WhatIf
```

The command discovers retained hosts in this pool, displays the image and affected hosts, and
validates the plan before stopping SHR. It starts hosts in batches of up to ten concurrent
requests, waits for AVD health, restores session acceptance, removes retention/drain controls,
and re-enables management. It drains and excludes bad-image hosts from SHR and, when configured,
autoscale. Existing sessions are not signed out and VMs are not deleted; validate user access and
remove the drained bad-image hosts later through the approved process.

The restart is pinned to the restored image for this pool only. Gallery exclusions and other pools
are unchanged. The command preserves recovery evidence and supersedes an interrupted operation
only when its deployments are fully provisioned and registered with no pending cleanup/recovery.

- If several retained generations exist, specify `-ImageVersion '<major.minor.patch>'`; use
   `-SessionHostName '<host-name>'` to limit the restored hosts.
- Guided resume requires enough healthy known-good hosts to meet the target, Table access, and
   network connectivity to SHR storage. It supports retained versions of the configured gallery
   image definition, not marketplace images or cross-definition migrations.
- Unfinished ARM deployments, cleanup, maintenance, or recovery mappings block guided resume
   before SHR is stopped. Add `-RestoreOnly` for emergency restoration instead: restored hosts
   stay excluded, other hosts are untouched, and SHR remains stopped.
- If a failure occurs after SHR is stopped, the command keeps it stopped and prints the phase,
   started/restored hosts, and retry command. Resolve the cause and rerun that command; its pool
   checkpoint supports interrupted restoration. Do not redeploy while this rollback pin is active;
   deployment parameters can overwrite `SessionHostParameters`.

After publishing a corrected higher version or excluding the bad version, remove the pin and
resume normal image selection:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Invoke-SessionHostRollback.ps1 `
      -FunctionAppName '<function-app-name>' `
      -FunctionAppResourceGroupName '<function-app-resource-group>' `
      -ResumeLatest
```

The command restores gallery-definition selection and refuses to unpin if the selected version
is known bad. Bad-image hosts remain drained/excluded; no `AllowImageVersionRollback` change is
needed. The `ShutdownRetentionRollback` app setting retains recovery history; `FollowingLatest`
means the image reference is no longer pinned. `-StopFunctionApp` remains accepted for
compatibility, but stopping/restarting is automatic in the guided workflow. `-PassThru` returns
one operation summary with `RestoredHosts`, `DrainedHosts`, `Image`, and `FunctionAppState`.

**Next:** [Monitor](monitor.md).
