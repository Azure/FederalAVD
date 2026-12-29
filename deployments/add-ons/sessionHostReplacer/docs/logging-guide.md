# Session Host Replacer - Logging Guide

Use the [design overview](../../../../docs/add-ons/session-host-replacer/README.md#what-operators-see) for the monitoring
model and [Trace one replacement cycle](#trace-one-replacement-cycle) for workbook navigation.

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
alone is not a substitute. See the [workbook test procedure](#test-the-workspace-scoped-workbook).

```text
Both timers + shared lifecycle engine
  -> PowerShell streams -> Azure Functions host -> Application Insights
                                                -> linked Log Analytics workspace
```

SHR disables its separate Function App diagnostic setting for `FunctionAppLogs`. That table is
not the source for the current workbook. Existing diagnostic settings are not deleted by an
incremental redeployment; see [Function App log collection](#function-app-log-collection).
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
See [credential handling](operator-guide.md#domain-join-credential-failure) and the
[deployable first-failure alert](alerts-guide.md#deploy-the-first-failure-notification).
Supplemental extension status text remains bounded/private in
`State.DeploymentFailure.InstanceViewDiagnostics`; it is not raw guest log ingestion.
The [explicit guest collector](operator-guide.md#collect-guest-logs-when-deployment-errors-are-generic)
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

![Example Session Host Replacer workbook showing configuration, replacement counts, and execution schedule](../../../../docs/images/SessionHostReplacerWorkbook.png)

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
[suggested alerts](alerts-guide.md) for structured cycle/timer queries and response guidance.
They are documentation examples, not deployed rules; the
[legacy pack](alerts-guide.md#current-coverage-limitations) does not implement them.

Graph failure diagnostics support both PowerShell 7 HTTP response bodies and legacy response
streams. If those details cannot be read or emitted, a Trace diagnostic records that limitation;
the original HTTP failure still controls retry, endpoint fallback, and failure handling.

## Troubleshooting searches

Run these queries in the affected SHR Application Insights resource and time range. Current
function code does not emit a `Token audience` trace, so an old query for that literal string will
not find evidence. Inspect native exceptions and Graph acquisition/cleanup traces instead.

### Graph and deployment failures

```kusto
union traces, exceptions
| where timestamp > ago(2h)
| where cloud_RoleName == '<function-app-name>'
| extend Detail = coalesce(message, outerMessage, innermostMessage)
| where Detail contains 'Graph' or Detail contains 'deployment' or Detail contains 'CRITICAL ERROR'
| project timestamp, operation_Id, severityLevel, Detail
| order by timestamp desc
```

### Image, batch, and target selection

```kusto
traces
| where timestamp > ago(1d)
| where cloud_RoleName == '<function-app-name>'
| where message contains 'IMAGE_INFO'
   or message contains 'SETTINGS'
   or message contains 'New cycle detection'
   or message contains 'Previous deployment is still running'
   or message contains 'Previous deployment failed'
| project timestamp, severityLevel, operation_Id, message
| order by timestamp desc
```

### Drain, capacity, retention, and cleanup

```kusto
traces
| where timestamp > ago(1d)
| where cloud_RoleName == '<function-app-name>'
| where message contains 'MinimumDrainMinutes'
   or message contains 'Destructive replacement is frozen'
   or message contains 'Shutdown retention is enabled'
   or message contains 'expired shutdown VM'
   or message contains 'failed deployments for cleanup'
   or message contains 'orphaned VMs'
   or message contains 'VM deletion confirmed'
| project timestamp, severityLevel, operation_Id, message
| order by timestamp desc
```

The message strings above are present in the current function code. A matching trace is
diagnostic evidence, not proof that a replacement completed or that an external resource is safe
to delete. Use the operator guide and canonical flow for next steps.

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
