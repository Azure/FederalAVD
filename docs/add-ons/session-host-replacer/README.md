[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Session Host Replacer


## Session Host Replacer Add-On

**The Session Host Replacer (SHR) automates moving an Azure Virtual Desktop host pool onto a newer
desktop image.** After you build and test an image - for example, with monthly Windows and
application updates - it replaces session-host VMs running the previous image with new VMs built
from that image. It does not build the image, patch the existing machines or rebuild the host pool.

The challenge is replacing machines people are using without removing too much desktop capacity
at once. SHR works through the fleet in limited batches, manages session draining and user
notifications, checks replacement readiness, and tracks deployment and cleanup through completion.

**Use it only with standard-management host pools.** Automated host pools use native Session
Host Update instead. Deploy one replacer per host pool; never run two against the same pool.
See [Choose a Host Pool Management Approach](../../hostpool-management.md).

## The Design in One Minute

Replacing a desktop VM affects both the people using it and the capacity available to everyone
else. SHR manages that transition in small, checked batches rather than replacing the fleet at once:

1. **Find hosts that need the new image.** SHR checks image eligibility and identifies participating
   hosts that need replacement. Each rollout stays on one exact image version.
2. **Replace a limited number at a time.** With SideBySide, SHR creates and checks new hosts before
   retiring old ones. With DeleteFirst, it removes a capacity-safe group first and reuses their names
   for replacements, avoiding the need to run both generations together.
3. **Manage users and available capacity.** Old hosts stop accepting new sessions, users receive
   notifications, and existing sessions get the configured time to finish. Readiness and capacity
   checks control when hosts can be removed and when replacement can advance.
4. **Verify and finish the transition.** SHR checks replacement registration and readiness, returns
   validated hosts to autoscale, and completes old-host and required device-record cleanup. It saves
   progress so a restart or failed deployment does not lose track of hosts still needing recovery.

![Life of one replacement: the old host drains, waits out the grace period and is removed; the new host is deployed from the session host Template Spec, verified and handed back to autoscale.](../../images/shr-replacement-lifecycle.png)

*With shutdown retention enabled, SideBySide shuts old hosts down and keeps them until retention expires instead of removing them right away.*

**SideBySide creates replacements before retiring old hosts**, requiring temporary extra capacity.
**DeleteFirst removes a capacity-safe batch before recreating it**, conserving resources but
temporarily reducing capacity. Neither guarantees uninterrupted sessions or proves that the new
image's applications work. Image approval, batch sizes and session-grace settings remain deliberate
operator decisions.

## VM Applications

SHR does not manage VM Application assignments or detect changes to them. Put SHR-managed hosts in
a resource group covered by the [Session Host Policy add-on](../../../deployments/add-ons/sessionHostPolicy/README.md);
new hosts receive its apps when created, once the policy is effective. SHR starts replacement for
an eligible image update or an operator-authorized manual operation, not an app change.

**Troubleshooting a rollout?** Use the
[troubleshooting guide](troubleshoot.md)
for common blockers, safe recovery commands and verification steps.

## Choose the Capacity Trade-Off

![SideBySide deploys new hosts before draining and removing old ones; DeleteFirst drains a capacity-safe batch, deletes it, and redeploys with the same names.](../../images/shr-replacement-modes.png)

DeleteFirst keeps a minimum number of healthy hosts online:

- **Starting point:** `minimumCapacityPercentage`, set at deployment (default 80%).
- **With a scaling plan:** when an enabled scaling plan schedule can be evaluated, its minimum-hosts percentage is used instead. During ramp-up and peak, and in the hour before ramp-up when ramp-up needs more capacity, the higher of the configured and plan percentages applies.
- **Whole hosts:** for targets of at least two hosts, the percentage is rounded up to whole hosts, with a minimum of one host and a cap of one host below the target count. A one-host target keeps one host.

| | SideBySide | DeleteFirst |
| --- | --- | --- |
| Order | Deploy and validate replacements, then retire old hosts | Retire a capacity-safe batch, then replace it |
| Temporary resources | Up to twice the target host count; plan subnet space, quota and cost | Avoids pool doubling, but temporarily reduces capacity |
| Hostnames | Uses available names; does not preserve old-to-new names | Reuses exact names and dedicated-host placement |
| Availability protection | Readiness and online-capacity gates before retirement | Online-capacity floor and recovery gates before further deletion |
| Rollback | Optional retention of deallocated old hosts | No shutdown-retention rollback |
| Best fit | Availability-first deployments with spare capacity | Constrained resources or exact-name replacement |

Neither mode guarantees uninterrupted sessions or application correctness. Normal replacement
drains hosts, notifies users, and observes minimum-drain and session-grace settings. **A grace
period is not indefinite protection:** an old host can be removed after it expires even if sessions
remain. Choose those settings as an explicit user-impact decision.

In SideBySide, a later scheduled batch can deploy after earlier replacements are ready and handed
back to autoscale, while their old hosts continue draining. Long drains therefore need not stall
all new deployment. Batch limits and the twice-target ceiling still apply.

DeleteFirst will not start another destructive batch while earlier replacements remain unresolved.
It preserves at least one online healthy host, so normal exact-name replacement is blocked for a
one-host target. New destructive batches also pause during the 60 minutes before RampUp, RampUp,
and Peak. Recovery already in flight continues.

### One-Time Maintenance Override

An existing DeleteFirst replacer can accept a separately authorized request for an exact image
and UTC window. This is not a third deployment mode. It requires autoscale to be disabled and
explicit forced-sign-out permission; a one-host or zero-capacity batch also requires full-outage
permission.

SHR notifies sessions, waits the configured delay, calls AVD logoff, verifies zero sessions, then
replaces the batch with the same names. No new destructive batch starts after the window closes;
recovery of already draining or deleted hosts continues. Normal replacement resumes after the
request completes or expires.

Use the [guarded PowerShell command](../../../deployments/add-ons/sessionHostReplacer/tools/Start-SessionHostMaintenanceReplacement.ps1);
the separate maintenance add-on and its scheduling form have been removed. No additional Template Spec
is needed to schedule a request.
Do not redeploy SHR while a request is active.

For manual drain/restore without SHR-driven replacement, use
[`Set-SessionHostMaintenanceMode.ps1`](../../../deployments/Set-SessionHostMaintenanceMode.ps1).
That script changes session acceptance and scaling-plan exclusion tags; it does not schedule
replacement or sign out users. See the [manual workflow](../../automation-guide.md#manual-approach-set-sessionhostmaintenancemodeps1).

## Why the Rollout Is Guarded

| Design concern | Safeguard |
| --- | --- |
| A published image is not necessarily ready | Image eligibility includes replication, exclusion, rollout-age and rollback rules. Deployment requests stay pinned; an explicit [rollout-target request](how-it-works.md#change-the-rollout-image) can change future batches. |
| A successful ARM deployment is not a usable desktop | Registration and exact-image readiness checks gate progress; availability, health, power state and session acceptance are evaluated as applicable to scaling state. |
| Replacing too much at once increases risk | Mode-specific batch ceilings, optional progressive scale-up, capacity floors and a live regional gallery-replica ceiling constrain planning. The replica ceiling is per pool, not a shared reservation. |
| Autoscale and replacement can compete | SHR protects work with its own scaling exclusions, preserves administrator-owned exclusions and hands validated hosts back to autoscale. |
| Reusing a name can collide with old resources | VM, AVD registration and required directory cleanup must be verified before deployment. Failed or ambiguous reads block reuse. |
| A restart must not lose deleted-host recovery | Deployment intent and pending-name mappings are checkpointed. Later invocations reconcile accepted deployments instead of blindly submitting duplicates. |
| An unsafe operation should stop visibly | Deadline, protected-configuration or unrecoverable failures can stop the operation as `NeedsAttention`; checked recovery is required. |

Native Entra joined hosts require Entra cleanup, and Intune cleanup when enrolled. Directory
cleanup remains optional for AD DS and hybrid-joined machines. Required Graph permissions must
be granted before rollout; cleanup is not merely best effort when hostname safety depends on it.

These are infrastructure safeguards, **not an image acceptance test**. Validate applications,
sign-in, profiles and user experience in a representative pilot pool before production promotion.
The [Monthly Image Operations guide](../../monthly-image-operations.md) owns that release workflow.

## What Operators See

When a Log Analytics workspace is supplied, the deployment creates workspace-based Application
Insights for the Function App. Function telemetry goes through Application Insights; SHR does
not create the separate Function App diagnostic setting that collects `FunctionAppLogs`.
The optional shared workbook queries the primary workload workspace directly, filtering its
Application Insights telemetry by component IDs automatically discovered for the selected host
pool. Operators choose **Host Pool** and **Time Range**; no Application Insights selection is
required. Discovery uses the components' `cm-resource-parent` tags, so native idle invocations
can be mapped without recent SHR application messages. Central policy exports are unchanged.
Its default **Operations** page puts inventory KPIs, freshness and image consistency before
compact cycle status and timer health. **Investigation** separates cycle timelines/logs, native
invocations (including idle runs), and errors/recovery. Cycle filters do not constrain Operations.

Read monitoring as three separate signals:

1. **Timer health:** are initiation and reconciliation running and reporting outcomes?
2. **Cycle progress:** which image and batch are authorized, and what is progressing or waiting?
3. **Inventory freshness:** when was the host fleet actually observed?

A successful timer invocation does not mean a rollout completed or refresh host inventory.
Successful idle reconciliation omits routine SHR application logs; native Functions invocation
telemetry supplies timer health, including idle ticks. The workbook shows last-reported telemetry, not live Table state;
ingestion delay, sampling, filtering and the selected time range can hide evidence.

Scheduled idle assessments report the existing inventory without requiring SHR validation tags
from original scaled-down hosts. Active passes report inventory/image snapshots after inventory
is available, even when deployment or replacement readiness blocks progress. `NoReplacementWork`
is a planning observation, not a health certificate. Replacement gates evaluate checkpointed
replacement names; independent full-fleet capacity safeguards still protect old-host retirement.

Use the **Cycle ID** to follow an operation across both timers and the native **Invocation ID**
to investigate a particular failure. Information-level logs contain initiation/non-idle timer outcomes, key actions
and final active-pass cycle snapshots. Internal checkpoints and repeated diagnostics use Trace,
which needs temporary PowerShell and host-log configuration to be collected.

See the [logging guide](monitor.md) for collection,
query scope and diagnostics, and [Trace one replacement cycle](monitor.md#trace-one-replacement-cycle)
for the workbook procedure. The [suggested alerts](monitor.md)
describe stopped replacements, timer failures and missing reconciliation outcomes, with example
queries and response guidance. They are not deployed by SHR; the legacy standalone alert pack
does not implement these recommendations.

## How Execution Is Coordinated

The configurable initiation timer controls when SHR can start another replacement batch. A second
timer checks approved replacements every five minutes for SideBySide or every minute for DeleteFirst,
so deployment monitoring, readiness checks and
old-host retirement do not have to wait for the next initiation time. Both run in one Function App.

The initiation schedule is **not a hard maintenance window**: replacement and recovery already
started can continue outside it. SideBySide reconciliation is staggered one minute after the
initiation minute offset. These are polling cadences, not guarantees of completion time.
New batch authorization lasts 15 minutes for SideBySide or five minutes for DeleteFirst;
the separate worker ownership lease remains 30 minutes.

Each operation records its exact image, target host count and deadline. Table-backed checkpoints
record deployment intent and recovery names; a conditional per-pool lease prevents overlapping
invocations from owning the same operation. This supports resuming replacement safely across
invocations and restarts. It is not an Azure Durable Functions orchestration or a queue workflow.

## Operate and Recover Safely

- **Hold new work:** set `initiationEnabled=false`. Existing authorized work continues.
- **Stop everything:** stopping the Function App stops both timers; it does not cancel submitted
  ARM deployments. Use this deliberately, not as the normal rollout hold.
- **Change settings:** use the [configuration command](../../../deployments/add-ons/sessionHostReplacer/tools/Set-SessionHostReplacerConfiguration.ps1)
  for supported operational settings. Keep authoritative deployment parameters aligned; a later
  redeployment can overwrite direct changes.
- **Recover a stopped operation:** inspect correlated logs and deployment state, fix the cause,
  then use [checked recovery](troubleshoot.md#recover-after-fixing-the-original-cause).
  Do not delete state or clear leases to force a fresh start.
- **Roll back retained hosts:** rollback is operator initiated, not automatic. The
  [rollback command](../../../deployments/add-ons/sessionHostReplacer/tools/Invoke-SessionHostRollback.ps1)
  restores retained capacity and pins the pool to the restored image; unsafe unfinished work can
  require restore-only operation with SHR left stopped.
- **Upgrade:** deploy the complete supported template/code release using the
  [upgrade procedure](deploy.md#upgrading-an-existing-deployment).
  Do not upload one module or ZIP the source folder as a substitute for the deployed app layout.

## Deployment and Detailed References

Template Specs are the recommended guided deployment path. Review prerequisites, identity/RBAC,
networking, image source and monitoring before enabling initiation. Azure Commercial, Government,
Secret and Top Secret deployments still require target-cloud service/connectivity validation;
offline source checks do not prove a successful rollout.

| Need | Reference |
| --- | --- |
| Prerequisites, deployment and parameter reference | [Add-on README](plan.md#before-you-deploy) |
| Detailed sequencing, readiness and safety invariants | [Canonical replacement flow](how-it-works.md) |
| Upgrades and historical resource cleanup | [Deployment update guide](deploy.md) |
| Telemetry collection and diagnostic queries | [Logging guide](monitor.md) |
| Pilot approval and production image promotion | [Monthly Image Operations](../../monthly-image-operations.md) |

The canonical flow owns detailed lifecycle behavior; this page is the design overview.
## AVD Session Host Replacer

> **Part of the [Federal AVD Solution](../../../README.md)** | See also: [Features Overview](../../features.md) | [Quick Start Guide](../../quick-start.md)

Use Session Host Replacer (SHR) to replace standard-management AVD session-host VMs after a newer desktop image has been built and tested. SHR does not build images, patch existing VMs, or rebuild the host pool. Use one SHR deployment per host pool; do not use it with automated host pools that have Session Host Configuration.

## What it is / when to use it

SHR replaces eligible hosts in limited batches, checks replacement registration and health, drains old hosts, and tracks cleanup and recovery. Choose it when you need a controlled image rollout to an existing standard host pool; it is not an image-acceptance test or a guarantee of uninterrupted sessions. Start with the [design overview](README.md) for the lifecycle and safeguards.

Optional deployment features include private network access, customer-managed keys for Function App storage, workspace-based monitoring and a workbook, and dedicated-host reuse in DeleteFirst. Workbook deployment requires a Log Analytics workspace.

## Choose a mode

**SideBySide** deploys and validates replacements before retiring old hosts; the pool can temporarily reach twice its target, so plan for extra capacity. **DeleteFirst** removes a capacity-safe batch first and reuses its names, temporarily reducing capacity; normal replacement drains and notifies users and honors the configured grace period, which can expire and interrupt active sessions. Neither mode guarantees uninterrupted sessions or application correctness.

![SideBySide deploys new hosts before draining and removing old ones; DeleteFirst drains a capacity-safe batch, deletes it, and redeploys with the same names.](../../images/shr-replacement-modes.png)

See [the capacity trade-off](README.md#choose-the-capacity-trade-off) for the full comparison and safety details.

## Where to go next

- [Operator guide](operate.md) for waits, blockers, recovery, image changes, rollback, and maintenance requests.
- [Canonical replacement flow](how-it-works.md) for lifecycle, capacity, cleanup, and recovery rules.
- [Deployment guide](deploy.md) for permissions, Template Specs, brownfield naming, schedule behavior, and upgrades.
- [Networking guide](plan.md) for app, Storage, and operator network paths.
- [Configuration reference](reference.md) for parameters, tags, and defaults.
- [Logging guide](monitor.md) for telemetry, workbook use, and diagnostic queries.
- [Monthly Image Operations](../../monthly-image-operations.md) for pilot validation and image promotion.
- For a maintenance window, use [`Start-SessionHostMaintenanceReplacement.ps1`](operate.md#schedule-a-one-time-maintenance-override); for manual drain/restore, use [`Set-SessionHostMaintenanceMode.ps1`](../../../deployments/Set-SessionHostMaintenanceMode.ps1).

## License

See the repository root [LICENSE](../../../LICENSE).

**Next:** [Documentation library](../../README.md).
