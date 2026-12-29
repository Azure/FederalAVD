[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Monitor Session Host Replacer

## Session Host Replacer - Logging Guide

Use the [design overview](README.md#what-operators-see) for the monitoring
model and [Trace one replacement cycle](monitor.md#trace-one-replacement-cycle) for workbook navigation.

## Where Logs Go

When `logAnalyticsWorkspaceResourceId` is nonempty, SHR creates workspace-based Application
Insights and configures the Function App's `APPLICATIONINSIGHTS_CONNECTION_STRING`. The
`deployWorkbook` parameter defaults to `true`, but the workbook is deployed only when a workspace
ID is also supplied.
The optional workbook queries only the selected workload workspace's `AppTraces`,
`AppRequests` and `AppExceptions`, filtering by selected Application Insights component IDs.
It does not query the components' resource-scoped views, which can include additional
copies exported to other workspaces by policy. Application Insights integration and central
diagnostic exports remain unchanged. Workspace read access is required; access to a component
alone is not a substitute. See the [workbook test procedure](monitor.md#test-the-workspace-scoped-workbook).

```text
Both timers + shared lifecycle engine
  -> PowerShell streams -> Azure Functions host -> Application Insights
                                                -> linked Log Analytics workspace
```

SHR disables its separate Function App diagnostic setting for `FunctionAppLogs`. That table is
not the source for the current workbook. Existing diagnostic settings are not deleted by an
incremental redeployment; see [Function App log collection](monitor.md#function-app-log-collection).
Without a supplied workspace, the template does not enable this Application Insights/workbook
path. Local or streamed output is not a substitute for retained telemetry.

The examples below run in **Application Insights > Logs**, using `traces`, `exceptions` and
`requests`. In a workspace-native query, the corresponding tables are `AppTraces`,
`AppExceptions` and `AppRequests`, with different column names (for example `TimeGenerated`,
`Message` and `Properties`). Do not paste an Application Insights query unchanged into that schema.

New progress-policy operations can remain `Running` while expansion is blocked and guarded recovery
continues. Their structured phase is `ExpansionBlockedRecovery`; this is not a healthy-progress
signal. `WaitingForImageBatchAuthorization` means the target changed but no fresh scheduled batch
has started. Allowlisted progress/window/request fields accompany these reasons; full state and
deployment bodies are never emitted. A transient request failure can fail an invocation while the
operation remains resumable. `ImageTargetChanged` records an applied target, not a VM deployment.

## Normal Output Versus Diagnostics

`Write-LogEntry` maps Information to `Write-Host`, Warning to `Write-Warning`, Error to
`Write-Error`, Trace to `Write-Verbose`, and Debug to `Write-Debug`. **Host is a PowerShell
output command, not a separate SHR severity or an always-visible collection tier.**

| Level | Current purpose |
| --- | --- |
| Information | Initiation and non-idle reconciliation timer starts/outcomes, authorization, deployment submission, lease waits, host actions and the final active-pass cycle observation |
| Information dashboard records | `SETTINGS`, `IMAGE_INFO`, `METRICS` and `ACTION`; snapshots are not additional host operations |
| Information replica records | `IMAGE_REPLICA_CAP`, `IMAGE_REPLICA_BATCH`, `IMAGE_REPLICA_SUBMISSION`; live replica capacity and planned/submitted counts |
| Warning | Blockers or unexpected conditions needing investigation; a warning can defer work, not just describe a harmless issue |
| Error / native exceptions | Invocation failures and critical API, state or deployment failures; timer failures are rethrown |
| Trace / Debug | Internal checkpoints, repeated deployment observations, planning, cache and per-host diagnostics |

`Reconciling`, `Checkpoint`, `Progress` and repeated `DeploymentObserved` structured events use
Trace. Their absence from an Information-level timeline is expected. Later read-only polls of
a stopped operation report `NeedsAttention` without replaying its saved exception as a new Error
on each reconciliation tick. Inspect the original failed invocation; counting only recent Error rows misses
persistently stopped work.

Successful idle reconciliation ticks (no operation, or an already completed/superseded operation)
emit no routine SHR application messages, including no `SHR_TIMER` start/success pair. They still
perform the state lookup. A failed lookup emits `SHR_TIMER Failed` and rethrows even though no
start was logged. Active work, lease waits and stopped operations retain their diagnostics;
the invocation that completes a cycle still reports completion.

Azure Functions can still emit native execution traces and `requests` telemetry for idle
invocations. Explicitly enabled Trace diagnostics can also include authentication details.
This change does not filter those records, change sampling, or fix duplicate Application
Insights ingestion. Use native invocation IDs and raw records to investigate duplicates.
The workbook's timer health and frequency views use native completed invocation records,
deduplicated by native invocation identity; they do not depend on SHR idle heartbeats.

The deployed `host.json` contains only `"version": "2.0"`; SHR does not deploy an explicit
log-level or sampling policy. Verify effective host settings and app-setting overrides. Preserve
Information collection for Function logs and `Host.Results`; raising thresholds can remove
dashboard records and successful invocation telemetry.

Scheduled no-work assessments emit `SETTINGS`, `IMAGE_INFO` and `METRICS` for the observed existing fleet
without requiring replacement-validation tags or waking scaled-down original hosts.
`NoReplacementWork` is not a health certificate. An active engine pass emits one inventory/image
snapshot during finalization after inventory becomes available, including deployment waits,
readiness waits and early returns. When replacement readiness blocks progress, its counts
populate the structured `WaitingForHealth` phase rather than only a generic progress wait.
Snapshots do not suppress exceptions, certify a rollout, or change idle reconciliation logging.

## Cycle Correlation

`DeploymentFailed` is an Information-level structured event emitted before failed-deployment
cleanup, with `FailureId`, `FailureCategory`, `FailureCode`, `FailureResourceId`,
`FailureDeploymentName`, `FailureDetectedUtc`, `FailureAcknowledgedUtc` and
`FailureRequiresAttention` and `FailureInstanceViewOutcome` when supplemental diagnostics exist.
These fields also accompany subsequent cycle snapshots.
Raw provider evidence is not emitted. The ordinary `DEPLOYMENT_FAILURE` warning remains visible
in normal workbook logs; raw structured records are in technical/native invocation views.
See [credential handling](troubleshoot.md#domain-join-credential-failure) and the
[deployable first-failure alert](monitor.md#deploy-the-first-failure-notification).
Supplemental extension status text remains bounded/private in
`State.DeploymentFailure.InstanceViewDiagnostics`; it is not raw guest log ingestion.
The [explicit guest collector](troubleshoot.md#collect-guest-logs-when-deployment-errors-are-generic)
saves bounded, partially redacted excerpts to restricted local files, not Application Insights.

- **Cycle ID:** the persisted SHR operation ID, spanning timers, invocations and authorized batches.
- **Batch:** the operation's deployment-batch number, not an invocation count.
- **Trigger:** `Initiation` or `Reconciliation`.
- **Invocation ID / native operation ID:** Azure Functions/Application Insights identifiers, not
  the SHR cycle. The workbook uses native invocation identity for drill-down; its log joins can
  fall back to native operation identity without relabeling it an invocation ID.

```text
[pool] [Cycle:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa] [Batch:2] [Trigger:Reconciliation] ACTION | Deployed:2
```

Ordinary messages now use only the pool label, for example:

```text
[pool] Deploying 2 session host(s) to resource group rg-avd-hosts
[pool] Enabling drain mode for session host avd-001
```

The longer prefix above is the historical format; the workbook still reads it. Current cycle,
batch and trigger values live in the structured records below rather than being repeated on
every line. The pool remains the first bracket, preserving dashboard suffix parsers.
Correlation is invocation-local and cleared in `finally`. Idle reconciliation does not attach
a completed cycle to a new invocation.

The normal **Invocation Logs** and **Cycle Invocation Logs** views hide Information/Trace
telemetry snapshots (`SHR_TIMER`, `SHR_EVENT`, `SETTINGS`, `IMAGE_INFO`, `METRICS`, `ACTION`
and `IMAGE_REPLICA_*`) and strip historical correlation prefixes for display. They preserve
warnings, errors and native exceptions. The explicit technical log views retain raw messages,
structured records, correlation IDs and exception details. The latest 500 records are selected
after presentation filtering, so snapshots do not crowd ordinary messages out of the list.

Each SHR app keeps its existing Application Insights component. Workbook queries restrict the
selected components within the workload workspace and correlate on component identity plus native
invocation identity (or a nonempty native operation ID fallback), not the pool label alone.
Identically named pools in different apps remain separate sources. Full resource IDs need not
be repeated in ordinary messages; component-to-pool discovery still uses the existing resource
tags. Missing or sampled structured records can leave a cycle's invocation mapping incomplete;
use the native invocation view to investigate rather than inferring that no work occurred.

### Structured events

Structured records are **JSON in trace message text**, not native `customEvents` or automatically
populated custom dimensions. Parse the suffix `SHR_TIMER | {json}` or `SHR_EVENT | {json}`.
The current contract is `SchemaVersion: 1`.

The PowerShell worker forwards stream messages as text; PowerShell object properties or
Information tags do not automatically become Application Insights custom dimensions.
This design deliberately retains the native collection path and existing structured contract,
without introducing a second telemetry client, ingestion endpoint or sampling policy.

The PowerShell helper accepts `Write-ShrEvent -EventName ...`; `-Event` remains a compatibility
alias. The parameter avoids PowerShell's automatic `$Event` variable. The JSON field remains
`Event`, so workbook and alert queries do not change.

- Common fields: `Event`, `Trigger`, `CycleId`, `Batch`, `FunctionApp`, `Phase`,
  `InitiationEnabled`, `Reason`.
- Cycle snapshots can also carry `Status`, `StartedUtc`, `DeadlineUtc`, `LeaseExpiresUtc`,
  `LeaseHeld`, `ImageVersion`, `ImageDefinition`, `Target`, `DeploymentName`,
  `DeploymentResourceId`, `SupersedesCycleId`, `InDrain`, `RunningDeployments`.
- Timer events: `Started`, then `Succeeded` or `Failed` for initiation and non-idle reconciliation.
  Idle reconciliation omits both events; a failed state lookup can emit `Failed` without `Started`.
  Timer success is not cycle completion.
- Cycle events describe authorization, deployment, waiting, supersession and terminal outcomes.
  Wait reasons distinguish cleanup, deployment, readiness, scheduled authorization and drain.

Structured payloads allowlist metadata and exclude saved deployment bodies, credentials, tokens,
host-name arrays, configuration hashes and raw `LastError`. Deployment links contain validated ARM
resource paths, not query strings or a fixed cloud Portal hostname. This is not a claim that every
native error or ordinary diagnostic message is sanitized; restrict telemetry access and protect
exported logs. Ordinary cycle snapshots add no separate ARM/Table requests or writes.
Failed-deployment diagnosis additionally reads bounded ARM operation history and checkpoints its
captured failure before cleanup; unavailable diagnostics fail visibly without deleting evidence.

Native timer views accept `requests.name` with or without the `Functions.` prefix. Completion
time is `timestamp + (duration * 1ms)` because `requests.duration` is in milliseconds; these records
describe completed invocations, not a live-running
invocation. Host-pool filtering maps the app/resource identity to SHR trace messages in the
selected time range. If that mapping is absent, use **All Host Pools** to see native timer rows
by Function App. Keep `Host.Results` at Information and validate these fields, mappings and
queries in the live pilot; offline contract checks do not prove ingestion or KQL execution.

## Workbook and dashboard

The optional Azure Monitor Workbook shows last-reported automation status, cycle progress, and
host inventory. It is deployed only when `logAnalyticsWorkspaceResourceId` is supplied and
`deployWorkbook` is true. It reads telemetry, not live operation state. The default **Operations**
page emphasizes inventory freshness, image consistency, latest-cycle status, and timer health.
**Investigation** contains cycle timelines/logs, native invocations (including idle ticks), and
errors/recovery.

### Access and filter the workbook

Open Azure Portal > **Monitor > Workbooks**, then select **AVD Session Host Replacer Dashboard**.
The workbook can also be opened from the resource group containing the selected workspace as
**AVD Session Host Replacer - Enterprise Dashboard**. Select **Host Pool** and **Time Range**;
Application Insights sources are resolved automatically. Cycle and cycle-invocation controls are
under **Investigation > Cycles**. Workspace and telemetry-source parameters are hidden while
viewing and available in edit mode.

The Operations page starts with **Last Reported Inventory** KPIs and freshness, then **Host Pool
Consistency**, compact latest-cycle status, and timer health. KPI counts sum the latest reported
snapshot for each selected pool. An empty selection is not a zero-valued health result. Image
consistency is not host health/readiness, and pools without eligible hosts have no meaningful
image percentage. These are observations, not live inventory. **Show trends and activity** opens
secondary charts. The action mix counts action observations, not successful deployments. Cycle
timelines, logs, and detailed errors are on Investigation, not Operations.

The workbook includes host/pool totals; hosts pending replacement/deletion; drain and shutdown
retention status; latest-reported image alignment and observation time; deployment activity and
progressive scale-up; grace-period and session status; device-cleanup and scaling-exclusion
activity; current mode, target, batch limits and drain settings; errors and warnings; and trends
for execution frequency, pool size, cycle duration, deployment success, and image adoption.
Image alignment is distinct from host health/readiness.

![Example Session Host Replacer workbook showing configuration, replacement counts, and execution schedule](../../images/SessionHostReplacerWorkbook.png)

Example screenshot; layout and values vary by version.

The workbook is customizable. Its host-pool picker can select one pool or aggregate pools whose
Application Insights components send telemetry to the same workspace. Component discovery uses
`cm-resource-parent` host-pool resource IDs, so same-named pools do not share a telemetry scope.
Use the selected workspace and component/resource visibility; component access alone is not a
substitute for workspace query access. Operators can change the time range (one hour to 30 days),
add queries, modify visualizations, export data, and filter by replacement mode. Each Function
App keeps its own Application Insights component; multiple components can send to one workspace
and be selected together.

### Trace one replacement cycle

1. Select a host pool and a time range covering cycle initiation and latest progress.
2. Open **Page > Investigation > Investigate > Cycles** and select the **Cycle** ID. This is the
   durable SHR operation ID across timers and invocations, not the native Application Insights ID.
3. Review status, activity/reason, batch, pinned image, target, deadline, initiation hold, last
   observation, and lease expiry. **Waiting** is not automatically failure; an individual action
   does not prove cycle completion.
4. Follow the chronological cycle timeline for authorization, deployment submission, snapshots,
   lease waits, and terminal outcomes. Internal checkpoints use Trace. **Open deployment** opens an
   existing ARM deployment; it does not deploy anything.
5. Select an **Invocation** to filter detailed traces/exceptions, or leave it at **All** to follow
   the cycle across invocations. Click a message to read it in full. Use **Show technical
   cycle-log details** for structured records, correlation IDs, and exception payloads.

Routine telemetry snapshots are hidden from the normal invocation/timeline log views. Warnings,
errors, and native exceptions remain visible. The technical views preserve raw messages and full
details for approved operators.

### Inspect a current SHR invocation

Open **Page > Investigation > Investigate > Invocations**. The latest 200 completed native
requests show timestamp, host pool, role (Initiator or Worker), outcome, and duration, including
idle ticks. The retired single-timer function is excluded. Select an invocation to view its latest
500 traces/exceptions in chronological order. The normal list shows timestamp, level, and message;
click a message to read it in full. **Show technical details** loads the Function App, correlation
IDs, role instance, raw snapshots, and complete exceptions on demand.

Use **Investigate > Errors and Recovery** for error and failed-deployment activity. Narrow the time
range for older executions. Cycle filters do not constrain the invocation page; host-pool and time
filters do. If invocation identity is absent, the selector uses a separately labeled request-ID key
and correlation can fall back to a nonempty native operation ID. Missing or sampled telemetry is
not proof of success. Pool mapping uses the component's `cm-resource-parent` tag, not a recent
pool-prefixed trace; missing tags or Resource Graph visibility can prevent discovery.

### Test the workspace-scoped workbook

Test the workbook against the current SHR code. Publish to a new test workbook ID so the existing
workbook remains unchanged. A workbook-only deployment does not update function code or
configuration; update the test SHR deployment separately when needed. Use an approved Azure
context and workload resource IDs:

```powershell
$workspaceId = '/subscriptions/<subscription-id>/resourceGroups/<workload-resource-group>/providers/Microsoft.OperationalInsights/workspaces/<workspace-name>'
$testWorkbookId = [guid]::NewGuid().ToString()
New-AzResourceGroupDeployment `
    -ResourceGroupName '<workbook-resource-group>' `
    -TemplateFile '.\deployments\add-ons\sessionHostReplacer\modules\workBook\workbook.bicep' `
    -workbookName $testWorkbookId `
    -location '<approved-workbook-region>' `
    -logAnalyticsWorkspaceResourceId $workspaceId
```

Select the workspace subscription first and record the test workbook ID. The deployment identity
needs workbook write access on that resource group. Readers need workload workspace query access
and component/resource visibility; no central workspace access is required or granted.

In Azure Government, verify Operations, Configuration, and all three Investigation views render.
Confirm image consistency appears near the KPIs, Operations has no cycle/log selectors, and
changing the selected cycle does not filter Operations status. Compare a known request ID with
one row in the workload workspace and a policy-exported central copy; the history should show one
execution. Select successful, failed, and idle executions for both timers; confirm outcome,
duration, native exceptions, traces, host-pool/time filters, and missing/empty results. Include an
idle-only range with no SHR messages and verify native executions remain visible by host pool.
Cycle pages require emitted cycle events; idle ticks need not have an active cycle. Test with an
operator lacking central workspace access and inspect full exception details only with approved
telemetry permissions.

For readable-log changes, include two SHR apps sending to the same workspace, ideally with
identically named pools in different resource groups. Select each pool and a cycle/invocation;
verify messages, counts, errors, and deployment links remain isolated. Ordinary messages should
show `[pool] message`; routine snapshots should remain available only in technical details.

Offline workbook tests require every telemetry query to use exactly one workload workspace and
reject `FunctionAppLogs`, `AzureDiagnostics`, and cross-resource `app()`/`workspace()` queries.
This limits diagnostic-log copies in workbook results. It does not remove stored copies, change
central diagnostic policy, fix duplication inside one workspace, or change the Portal's
Application Insights invocation view. Existing saved workbooks require their own update. Offline
tests do not prove live KQL execution, permissions, or Portal rendering.

The timer-health table separates Initiation from Reconciliation and shows their last observed
starts, outcomes, and failures. It does not use a fixed delay threshold for sparse initiation
schedules. A started invocation without an observed completion is not treated as success. The
frequency chart counts both timers, including idle ticks.

Last Reported Inventory freshness is separate from timer heartbeats. Idle ticks are not fresh host
inventories. Scheduled idle assessments publish observations, and active engine passes publish an
inventory/image snapshot after inventory is available, including deployment/readiness waits and
early returns. `NoReplacementWork` describes planning, not host health; `WaitingForHealth` is
incomplete. Missing data, old inventory, or an `UpToDate` action is not proof that the pool is
healthy or a cycle is complete. Expand the time range and inspect correlated logs before recovery.
New cycle views require updated function code and workbook; historical untyped logs are not
backfilled.

## Function App log collection

When monitoring is enabled, SHR keeps workspace-based Application Insights and the
`APPLICATIONINSIGHTS_CONNECTION_STRING` app setting for invocation telemetry, traces, and the
workbook. It no longer creates the separate Function App diagnostic setting that forwards
`FunctionAppLogs` to Log Analytics. Storage diagnostics and Application Insights private-link
configuration are unchanged.

Removing this collection path can reduce duplicate collection, but does not prove all duplicate
entries are resolved in Government or air-gapped clouds. Verify new invocation telemetry, traces,
and the workbook in the target cloud. Existing ingested entries remain in the workspace, and
Function Monitor views still depend on working Application Insights ingestion.

Incremental deployment does not delete an existing `diag-<FunctionAppName>` diagnostic setting.
After selecting the correct cloud and subscription, inspect the SHR Function App settings and
remove only the deployment-owned setting through the approved operator process:

```powershell
$shrFunctionAppResourceId = '/subscriptions/<subscription-id>/resourceGroups/<function-app-resource-group>/providers/Microsoft.Web/sites/<function-app-name>'
$diagnosticSettingName = "diag-$(($shrFunctionAppResourceId -split '/')[-1])"
az monitor diagnostic-settings list --resource $shrFunctionAppResourceId
# After confirming this is the SHR-owned FunctionAppLogs setting:
az monitor diagnostic-settings delete --resource $shrFunctionAppResourceId --name $diagnosticSettingName
```

Do not remove unrelated diagnostic settings or use complete-mode deployment as migration. A
centrally assigned diagnostic-settings policy may recreate the setting; coordinate changes with
its owner.

## Enterprise workbook architecture

The deployment uses a centralized workbook pattern:

- One workbook per Log Analytics workspace, deployed in the selected workspace subscription and
  resource group.
- One Application Insights component per Function App in the Function App resource group.
- Workspace-scoped queries against `AppTraces`, `AppRequests`, and `AppExceptions`, filtered by
  component IDs within that workspace.
- Host-pool selection based on associated Application Insights components and their
  `cm-resource-parent` tags.

The first deployment creates a deterministic workbook in the selected workspace resource group
and `workbookLocation`. Later deployments using the same workspace update that workbook even when
the Function Apps and session hosts use other resource groups. Different workspaces receive
separate workbooks. Resource Graph discovers components linked to the workspace; policy-exported
telemetry from another workspace is not combined into this dashboard. It is available under the
workspace's Workbooks blade and by display name in Azure Monitor. Keep the original workbook
location when updating it. The deployment identity needs workbook write permission in the
workspace resource group, including when that group is in a central subscription.
This one-workbook-per-workspace pattern supports cross-region filtering and avoids per-region
workbook copies; it does not change telemetry retention or permissions.

## Query Both Timers

Run this in the SHR Application Insights resource. It includes both timer names and their `.User`
categories, plus native exceptions. The exact-category filter
`Category == "Function.session-host-replacer-initiator"` misses the worker and user-category records.
The prefix below also includes historical records from the legacy `session-host-replacer` name.

```kusto
union traces, exceptions
| where timestamp > ago(1d)
| where tostring(customDimensions.Category) startswith "Function.session-host-replacer"
| project timestamp, cloud_RoleName, operation_Id,
          InvocationId = tostring(customDimensions.InvocationId),
          severityLevel, Detail = coalesce(message, outerMessage, innermostMessage)
| order by timestamp desc
```

For last-reported cycle state:

```kusto
traces
| where timestamp > ago(7d)
| where message contains "SHR_EVENT |"
| extend Data = parse_json(extract(@"SHR_EVENT \| (\{.*\})$", 1, message))
| where toint(Data.SchemaVersion) == 1 and isnotempty(tostring(Data.CycleId))
| extend CycleId = tostring(Data.CycleId)
| summarize arg_max(timestamp, *) by cloud_RoleName, CycleId
| project timestamp, cloud_RoleName, CycleId, Status = tostring(Data.Status),
          Phase = tostring(Data.Phase), Reason = tostring(Data.Reason)
| order by timestamp desc
```

These queries report ingested evidence, not live state. Bound and select the time range to include
the operation's start and latest observation. No rows do not prove health. See
[suggested alerts](monitor.md) for structured cycle/timer queries and response guidance.
They are documentation examples, not deployed rules; the
[legacy pack](monitor.md#current-coverage-limitations) does not implement them.

Graph failure diagnostics support both PowerShell 7 HTTP response bodies and legacy response
streams. If those details cannot be read or emitted, a Trace diagnostic records that limitation;
the original HTTP failure still controls retry, endpoint fallback, and failure handling.

## Temporarily Collect Trace Diagnostics

Querying logs does not enable logging or recover records that were never emitted or ingested.
Both gates must be open:

1. Before module import, set `$global:VerbosePreference = 'Continue'` in the startup profile for
   verbose emission from nested modules. Debug output separately needs
   `$global:DebugPreference = 'Continue'`.
2. Permit Trace in the Functions host for **both** functions. Temporary app-setting overrides
   can use `AzureFunctionsJobHost__logging__logLevel__Function.session-host-replacer-initiator=Trace`
   and `AzureFunctionsJobHost__logging__logLevel__Function.session-host-replacer-worker=Trace`.
   Check for more-specific category overrides that could still filter `.User` messages.
3. Apply changes through the controlled deployment/configuration process, account for app
   restarts, then confirm a known diagnostic record reaches Application Insights. Runtime-version
   settings do not enable verbose logging.
4. Restore the normal profile and log levels after the investigation. Trace can be high-volume
   and contain sensitive diagnostics; do not leave it enabled as the production baseline.

Sampling, ingestion delay and network/private-link failures can still leave gaps. Check both timer
outcomes, cycle observation age and inventory age after a runtime/workbook upgrade in the target
cloud. Old logs are not backfilled into the structured schema.

References: [PowerShell logging in Azure Functions](https://learn.microsoft.com/en-us/azure/azure-functions/functions-reference-powershell#logging),
[Functions monitoring configuration](https://learn.microsoft.com/en-us/azure/azure-functions/configure-monitoring#configure-log-levels).
## Session Host Replacer - Suggested Alerts

The workbook helps an operator investigate replacement activity. Alerts should tell that
operator when attention is needed: replacement has stopped, a timer is failing, or expected
reconciliation telemetry has disappeared.

**The main SHR deployment does not create alerts or configure recipients.** A separate
[first-failure notification template](../../../deployments/add-ons/sessionHostReplacer/alerts/deploymentFailures.bicep) now supports deployment,
domain-join and initialization failure events using an existing Action Group. Deploy it explicitly
as described below. The remaining rules in this guide are recommendations/example queries.
The legacy standalone alert pack does not implement this design; see
[Current coverage limitations](monitor.md#current-coverage-limitations).

## Deploy the First-Failure Notification

Deploy [deploymentFailures.bicep](../../../deployments/add-ons/sessionHostReplacer/alerts/deploymentFailures.bicep) separately after updating
SHR code. It reads `SHR_EVENT` records with `Event=DeploymentFailed` from the exact selected
Application Insights component/app. It does **not** depend on a failed worker invocation:
guarded cleanup/retry can otherwise succeed and conceal the failure from timer-only alerts.

From the repository root, signed into the target cloud/subscription:

```powershell
New-AzResourceGroupDeployment -Name 'shr-deployment-failure-alert' `
    -ResourceGroupName '<monitoring-resource-group>' `
    -TemplateFile '.\deployments\add-ons\sessionHostReplacer\alerts\deploymentFailures.bicep' `
    -functionAppName '<shr-name>' `
    -applicationInsightsResourceId '<shr-application-insights-resource-id>' `
    -actionGroupResourceId '<approved-action-group-resource-id>'
```

Requires approved alert-deployment permissions (for example **Monitoring Contributor** on the
alert RG), access to the monitored component/workspace and the existing Action Group.
It does not create recipients or grant permissions. Verify the target cloud/region supports
the template's stable `2023-12-01` scheduled-query-rule API and log search alerts before deployment.
No AVD Insights workbook has an equivalent query: this intentionally queries SHR application
telemetry, not AVD connection/session tables.

- Severity **1**, evaluation every **five minutes**, **one** failing evaluation, row count **>0**.
  Detection starts when ARM reports a failed deployment and a worker observes it. Add worker
  cadence, service processing, telemetry ingestion, alert evaluation and Action Group delivery;
  this is not an immediate-delivery or five-minute end-to-end guarantee.
- Two-hour query/lookback, with stateful automatic mitigation and dimensions **FunctionApp**
  and **FailureCategory**. Repeated failures in an already active category do not generate a
  fresh notification for every VM/retry. IDs and failing resource/code remain investigation context.
  Automatic resolution as events age out is **not proof that recovery succeeded**.
- Categories: `DomainJoinCredentials`, `DomainJoin`, `HostRegistration`, `HostInitialization`,
  or general `Deployment`. Only recognized credential evidence stops automatic cleanup/retry.
  The alert does not detect every unhealthy guest, or a successful ARM deployment with hosts
  that never register; continue monitoring readiness and the recommended missing/stalled-work rules.
- Structured telemetry contains safe classification/code/resource metadata, never raw provider
  error messages. Bounded raw evidence is retained only in restricted operation state.

**Response:** For credentials, follow the
[credential correction and acknowledgement](troubleshoot.md#domain-join-credential-failure).
For other categories, inspect the failing operation and current capacity before intervening.
Do not delete state or disable readiness safeguards to silence the alert.

**Acceptance:** In an isolated pool, induce a known domain-join credential failure, verify the
event appears before any cleanup, confirm `NeedsAttention` with retained resources, and verify
the intended operator receives an Action Group notification. Correct the secret, preview/apply
acknowledged recovery, verify actual healthy registration, then induce a new failed attempt to
confirm the old acknowledgement cannot suppress it. Offline tests do not establish ingestion,
live KQL execution, API availability or delivery.

## Recommended Starting Set

| Alert | What it means | Suggested severity | Initial condition |
| --- | --- | --- | --- |
| Replacement needs intervention | SHR has stopped an operation that needs checked recovery | Sev 1 (Error) | Latest observed cycle state is `NeedsAttention` |
| Expansion stalled | No-progress window expired; guarded recovery may still be running | Sev 2 (Warning) | Latest cycle snapshot has `ExpansionBlocked=true`; resolve only after checked recovery or terminal completion |
| Timer failures | Replacement coordination is encountering execution failures | Sev 2 (Warning) | Three reconciliation invocations fail within 15 minutes and the latest outcome is failed; for initiation, alert on the latest failed outcome |
| Reconciliation outcome missing | SHR is no longer reporting completion of its expected reconciliation invocations | Sev 2 (Warning) | No reconciliation success or failure observed for 15 minutes; consider 30 minutes for SideBySide |

These are starting points, not service-level guarantees. A stopped replacement does not
necessarily mean desktops are unavailable. Confirm actual user impact before treating it as
a critical outage.

An initiation failure is worth reporting on its own because its next scheduled attempt may be
hours away. Reconciliation runs every five minutes for SideBySide or every minute for DeleteFirst.
The failure example tolerates isolated failures. The 15-minute missing-outcome example covers only
three nominal SideBySide ticks; consider widening it to 30 minutes to allow for long invocations
and ingestion delay. Adjust both the query threshold and message together. These examples do not
automatically discover the deployed cadence.

For progress-policy operations, `Running` does not by itself prove progress. Include the latest
snapshot's `ExpansionBlocked` field when configuring intervention alerts; the stopped-state query
below alone does not cover this condition. These recommendations still require operator-created
alert rules and notification configuration.

## Query and Rule Configuration

- Run the examples in the SHR **Application Insights resource's Logs view**. They use the
  Application Insights `traces` and `requests` schemas, not workspace-native `AppTraces`,
  `AppRequests` or `FunctionAppLogs`.
- Replace `<shr-function-app-name>` with the exact app identity observed in `cloud_RoleName`.
  Each example targets one app. Repeat deliberately for other apps rather than querying every
  Function App in a shared monitoring environment.
- Cycle state uses SHR's `SHR_EVENT` trace messages with `SchemaVersion: 1`; timer health
  uses native Functions invocation records in `requests`, including successful idle ticks.
  These are not Microsoft AVD Insights host/session tables. See the
  [telemetry contract](monitor.md#cycle-correlation).
- Keep Information-level Function logs and `Host.Results` telemetry enabled. Idle reconciliation
  deliberately emits no `SHR_TIMER` messages; do not use their absence as an outage signal.
  Cycle `NeedsAttention` events are Information records, not native custom events.
- Each query returns **only rows requiring attention**. For a manually configured log search
  alert, use **Table rows**, **Greater than 0**, evaluation every **5 minutes**, and a **2-hour
  query lookback**, with one failing evaluation initially. Ensure the rule's effective query
  time range actually covers the full two hours; an `ago(2h)` expression cannot restore rows
  excluded by a shorter rule lookback.
- Use stateful alerting with automatic resolution. Split by `FunctionApp`, adding `Trigger`
  for timer failures. Keep cycle IDs, invocation IDs and timestamps as investigation context,
  not changing split dimensions. Resolution follows Azure Monitor's evaluation policy; it is
  not an immediate acknowledgement that the service is healthy.
- If configuring notifications later, use an approved Action Group. A query returning rows
  does not deliver a notification by itself.

The two-hour examples suit the default half-hour initiation schedule. For a sparse or
business-hours schedule, tune the initiation failure observation window and response procedure
to that schedule and the target cloud's supported alert lookback limits. Do not infer missing
initiation from a fixed elapsed-time threshold.

## 1. Replacement Needs Intervention

**Why:** An operation can remain stopped while minute-timer invocations succeed: they report
the stopped state without repeating the original exception. An Error-count rule misses this.

Select the latest observation **before** filtering its status, so an observed recovery,
completion or supersession replaces an earlier failure.

```kusto
let functionAppName = "<shr-function-app-name>";
traces
| where timestamp > ago(2h)
| where cloud_RoleName == functionAppName
| where message contains "SHR_EVENT |"
| extend Data = parse_json(extract(@"SHR_EVENT \| (\{.*\})$", 1, message))
| where toint(Data.SchemaVersion) == 1
| extend CycleId = tostring(Data.CycleId)
| where CycleId matches regex @"^[a-f0-9]{32}$"
| summarize arg_max(timestamp, Data) by FunctionApp = cloud_RoleName, CycleId
| where tostring(Data.Status) == "NeedsAttention"
| project FunctionApp, CycleId, LastObservedUtc = timestamp,
          Reason = tostring(Data.Reason), ImageVersion = tostring(Data.ImageVersion)
```

**Response:** Open the workbook's cycle and failed invocation, inspect the linked ARM deployment
and current host capacity, then correct the cause. Use the
[checked recovery procedure](troubleshoot.md#recover-after-fixing-the-original-cause); do not clear state,
leases or pending-name mappings to silence an alert.

**Expected resolution:** A later observation for that same cycle reports `Running`, `Completed`
or `Superseded`. Repeated `NeedsAttention` observations should keep the condition active.
If telemetry simply stops or ages out of the lookback, the query can also stop returning the
cycle. That is loss of evidence, not proof of recovery; check the missing-outcome alert too.

## 2. Timer Failures

**Why:** Failures can occur before an operation exists or before its state can be updated.
Monitor both `Initiation` and `Reconciliation`, independently of cycle status.

Deduplicate by native invocation identity, falling back to the native request ID if the
invocation dimension is absent. Use completed invocation records so a successful idle tick can clear
an earlier failure without adding SHR heartbeat messages. A later successful
outcome clears this condition even while older failures remain in the lookback.

```kusto
let functionAppName = "<shr-function-app-name>";
requests
| where timestamp > ago(2h)
| where cloud_RoleName == functionAppName
| extend FunctionName = replace_regex(name, @"^Functions\.", ""),
         InvocationKey = coalesce(tostring(customDimensions.InvocationId),
             tostring(customDimensions["prop__InvocationId"]), id)
| where FunctionName in ("session-host-replacer", "session-host-replacer-initiator", "session-host-replacer-worker")
| where isnotempty(InvocationKey) and isnotnull(success)
| extend Trigger = iff(FunctionName == "session-host-replacer-worker", "Reconciliation", "Initiation"),
         Outcome = iff(success, "Succeeded", "Failed"), CompletedUtc = timestamp + (duration * 1ms)
| summarize arg_max(CompletedUtc, Outcome) by FunctionApp = cloud_RoleName, Trigger, InvocationKey
| summarize FailedInvocationsIn15m = countif(Outcome == "Failed" and CompletedUtc > ago(15m)),
            arg_max(CompletedUtc, Outcome) by FunctionApp, Trigger
| where Outcome == "Failed"
| where Trigger == "Initiation" or (Trigger == "Reconciliation" and FailedInvocationsIn15m >= 3 and CompletedUtc > ago(15m))
| project FunctionApp, Trigger, LastOutcomeUtc = CompletedUtc, FailedInvocationsIn15m
```

Confirm `requests.name`, `duration`, `success` and native correlation keys in the target cloud.
These examples accept the function name with or without a `Functions.` prefix.
Rows without either key are excluded because they cannot be reliably deduplicated; do not rely
on this example until that prerequisite is verified. Duplicate ingestion must not count as
additional failed invocations.

**Response:** Investigate the latest failed invocation's native exception and correlated traces.
Check identity, storage access, network connectivity and configuration. If a cycle is also
`NeedsAttention`, fixing the underlying dependency alone does not resume it; follow checked recovery.

**Expected resolution:** The same timer has a later successful native invocation, including an
idle reconciliation with no SHR messages. Reconciliation also
falls below its condition as failures leave the 15-minute window. An old initiation failure can
age out after two hours without a new attempt; for sparse schedules, confirm the next expected
run rather than interpreting that disappearance as recovery.

## 3. Reconciliation Outcome Missing

**Why:** An app that is stopped, cannot run its timer, or cannot send telemetry may produce no
failure event. A query based only on observed failures cannot detect an entirely silent app.

Seed the expected app explicitly so the query returns a row even if it has **never** emitted
telemetry. Check outcomes, not just starts: a start with no observed completion is not success.

```kusto
let ExpectedApps = datatable(FunctionApp:string)
[
    "<shr-function-app-name>"
];
let LastObservations =
    requests
    | where timestamp > ago(2h)
    | where cloud_RoleName in (ExpectedApps)
    | extend FunctionName = replace_regex(name, @"^Functions\.", "")
    | where FunctionName == "session-host-replacer-worker" and isnotnull(success)
    | summarize LastStartedUtc = max(timestamp), LastOutcomeUtc = max(timestamp + (duration * 1ms))
        by FunctionApp = cloud_RoleName;
ExpectedApps
| join kind=leftouter LastObservations on FunctionApp
| where isnull(LastOutcomeUtc) or LastOutcomeUtc < ago(15m)
| project FunctionApp, LastStartedUtc, LastOutcomeUtc,
          Reason = iff(isnull(LastOutcomeUtc),
              "No reconciliation outcome observed in the two-hour lookback.",
              "No reconciliation outcome observed in the last 15 minutes.")
```

The 15-minute starting threshold allows for the configured ten-minute invocation timeout and
some ingestion delay. Measure actual ingestion latency and tune it; cold starts, restarts or
platform issues can take longer. A live operation lease may defer host changes, but a healthy
timer still produces native invocation telemetry. `LastStartedUtc` is the start of an observed
completed invocation, not evidence that a different invocation is currently running.

**Response:** Check whether the app was intentionally stopped, then verify its state, worker
binding, host storage access, effective log levels and Application Insights ingestion/private
connectivity. This alert cannot distinguish an automation outage from a telemetry outage.
Use current Azure resource evidence to make that distinction.

**Expected resolution:** A recent successful **or** failed native reconciliation invocation is observed.
A failed outcome restores visibility, not health; the timer-failure or stopped-cycle alert may
still need attention. `InitiationEnabled=false` does not suppress this check: reconciliation
should continue even while new replacement batches are held.

## Avoid Alerting

Do not treat these conditions alone as failures:

- No new batch while initiation is intentionally paused or outside its configured schedule.
- Waiting for scheduled authorization, a live lease, capacity or scaling-plan safety gates.
- Old hosts draining within their configured grace period.
- A new replacement that has not yet finished deployment or readiness checks.
- An idle pool without SHR application messages; native invocation telemetry is the timer signal.

Do not use a generic "cycle older than 30 minutes" or "no host actions" rule. Normal drain
periods and rollout schedules can be much longer. Route repeated warnings and detailed wait
diagnostics to the workbook before deciding whether a separate, mode-aware alert is warranted.

Suppress notifications for a deliberately stopped app during an approved upgrade using a
time-bounded maintenance process. Do not suppress missing reconciliation merely because new
batch initiation is held.

## Additional Alerts to Consider Later

**Deleted hosts with blocked recovery** deserve higher urgency when they represent real
capacity loss. The current structured events do not expose enough pending-host/available-capacity
evidence to assert that condition reliably. It needs a reviewed telemetry contract before a
recommended query; do not join unrelated warning messages to infer an outage.

Capacity and user-experience alerts should come from authoritative AVD/VM monitoring and be
correlated with SHR, not inferred from timer success or an old inventory snapshot. Routine
completion and progressive-batch milestones belong in the workbook unless operators explicitly
want informational notifications.

## Validate Before Relying on These Suggestions

The queries are documentation examples, not evidence of successful Azure query execution or
alert delivery. Validate in an isolated pilot in each target cloud:

1. Confirm current schema-version-1 cycle records and native `requests` for both functions,
   including idle reconciliation. Verify names, success, duration, invocation keys, Application
   Insights scope and actual ingestion delay/sampling. `Host.Results` must remain collected.
2. Observe `NeedsAttention`, then checked recovery/completion/supersession. The stopped-cycle
   query should return one row per stopped app/cycle and stop returning it after a later
   non-stopped observation for that cycle.
3. Check one versus three distinct reconciliation failures, duplicate records, one initiation
   failure, and a later successful idle invocation. Only the documented conditions should return rows.
4. Test no telemetry, starts without outcomes, stale outcomes and restored outcomes, including
   a `Failed` outcome. Confirm the seeded query still detects a completely silent expected app.
5. Confirm an initiation hold, a healthy idle pool, long drains and normal lease waits do not
   trigger these conditions when timer outcomes remain healthy.
6. If manually creating alert rules, verify effective lookback, row-count threshold, stable
   dimensions, firing and automatic resolution. Test Action Group delivery separately.

Do not manufacture production failures or delete recovery state to test alerts. A `Write-Host`
message from an operator shell is not a Functions invocation and does not prove end-to-end
collection, alert evaluation or notification delivery.

## Current Coverage Limitations

The legacy [Bicep alert pack](../../../deployments/add-ons/sessionHostReplacer/alerts/alertRules.bicep) and
[standalone deployment script](../../../deployments/add-ons/sessionHostReplacer/alerts/Deploy-SessionHostReplacerAlerts.ps1) remain unchanged. They
contain duplicated, historical message-based queries rather than the suggested rules above.
Known issues include:

- No equivalent structured stopped-cycle or missing-outcome coverage.
- A low-capacity rule in the Bicep pack joins separate records on identical timestamps.
- A blocked-deletions rule requires more than 60 minutes inside a one-hour query window.
- Progressive-scale-up regex escaping in Bicep does not match representative messages.

Do not assume running those deployment tools creates the recommendations in this guide.
Repairing or integrating those legacy tools is separate from the new
[first-failure template](../../../deployments/add-ons/sessionHostReplacer/alerts/deploymentFailures.bicep). Only that separate template consumes
the new runtime deployment-failure events; the main deployment/UI still does not configure alerts.

## References

- [SHR design and monitoring overview](README.md#what-operators-see)
- [Logging and correlation](monitor.md)
- [Trace one replacement cycle](monitor.md#trace-one-replacement-cycle)
- [Create Azure Monitor log search alert rules](https://learn.microsoft.com/en-us/azure/azure-monitor/alerts/alerts-create-log-alert-rule)

**Next:** [Documentation library](../../README.md).
