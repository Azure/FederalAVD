[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Storage Quota Manager

## Monitoring

- **Portal**: Function App > Functions > storage-quota-manager > Monitor, or Log stream
- **Application Insights**: When a workspace is supplied, execution information/warnings and
  failures are available as invocation telemetry. This matches SHR's monitoring path; a separate
  FunctionAppLogs diagnostic setting is not created.

Use Application Insights invocation-failure alerts. SQM does not deploy SHR's replacement workbook.

### Structured Telemetry

Messages prefixed `SQM:` contain one compact JSON object, with `SchemaVersion: 1`, `EventType`,
UTC timestamp, `RunId` and Function App name. PowerShell Information records use Functions'
existing ingestion path to the workspace's `AppTraces.Message`. Workbook queries must target
the selected Log Analytics workspace, not the Application Insights component. No separate
data-collection rule, custom table, SDK or direct
telemetry HTTP endpoint is introduced. Function/Worker Information logs are explicitly enabled;
Trace, Request and Exception telemetry are excluded from host sampling. Workspace ingestion
limits, caps, retention and network failures can still drop or delay records.

| Event | Content |
| --- | --- |
| `ShareSnapshot` | One successful observation per supported share per check when detailed logging is enabled; quota GiB, used bytes/GiB, free GiB, utilization, limits, SKU and independent v2 performance |
| `QuotaChange` | Only after the PATCH response confirms quota and preserves v2 performance; before/after quota, delta, action and last observed usage |
| `ShareDecision` | Share ID and quota when a decrease is blocked by a cooldown |
| `ResourceGroupComplete` / `ResourceGroupError` | Target ID plus account count or failure details |
| `RunStarted` / `RunCompleted` | Target allowlist and run outcome/counts; shared run ID for correlation |

Snapshots include full subscription, RG, account and share IDs. No share contents, account keys,
tokens or arbitrary share metadata are logged. With detailed logging disabled, unchanged/empty
shares have no inventory snapshots; complete usage workbooks require it enabled. Expect roughly
one snapshot per supported share per timer execution, plus change/status and existing diagnostic
logs. Set workspace retention and ingestion budget accordingly. The usage API is approximate;
these are periodic observations, not live capacity or billing data.

### Deployed Workbook

With monitoring enabled and a workspace selected, `deployWorkbook` defaults to `true`. The
workbook is created in the **Function App resource group**, in the deployment region, with a
deterministic GUID per Function App. Redeployments update that workbook rather than creating
copies. Its display name is **Storage Quota Manager - Quota and Usage (Function App name)**.

Open the deployment's `workbookUrl` output, find `workbookId` in the Function App resource group,
or use **Azure Monitor > Workbooks** and search for the display name. The workbook is associated
with the selected Log Analytics workspace. Operators need **Reader** access to the workbook and
**Log Analytics Reader** access to that workspace (or equivalent permissions). The deployer needs
workbook write permission in the hosting resource group; the runtime quota role is unchanged.

The resource-group selector lists every configured target, including groups without telemetry,
using full IDs and subscription-qualified labels. Select a group, then an observed storage account
to narrow the capacity chart, hourly trend, account totals, latest shares and confirmed changes.
The scan-health view keeps app-wide run events visible alongside the selected group's scan status.
Account choices depend on observations in the selected time window; absence is not zero usage.

Every telemetry query targets only the selected workspace's `AppTraces`, filters to this SQM
Application Insights component and target allowlist, and deduplicates events before aggregation.
The component ID is a row filter, never an Application Insights query scope or `app()` call.
Detailed logging is required for complete unchanged-share observations. Freshness uses a one-hour
threshold; scheduled pauses can legitimately mark observations stale. Hourly totals include only
shares observed in that hour, with no fabricated zeroes or implied complete historical inventory.
Query deduplication does not prevent duplicate ingestion charges.

Disable **Deploy Quota and Usage Workbook** in the Monitoring step, or set `deployWorkbook: false`,
to omit the resource. Without a workspace, neither Application Insights nor the workbook is created.

### Workbook Query: Latest Account Quota and Usage

Run both queries below in the selected Log Analytics workspace. In a workbook, set the query
resource to that workspace only; do not add an Application Insights resource, `app()` lookup,
or union with Application Insights `traces`. See Microsoft's [query scope guidance](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/scope).
Replace the time windows with workbook time parameters as appropriate. Taking the latest record
per full share ID avoids double-counting the pre-change snapshot, the confirmed change event,
and duplicate deliveries of either event.

```kusto
AppTraces
| where TimeGenerated > ago(1d)
| where Message contains_cs "SQM:"
| extend Sqm = parse_json(substring(Message, indexof(Message, "SQM:") + 4))
| where toint(Sqm.SchemaVersion) == 1
| where tostring(Sqm.EventType) in ("ShareSnapshot", "QuotaChange")
| extend ObservedAt = todatetime(Sqm.TimestampUtc), ShareId = tostring(Sqm.ShareResourceId)
| summarize arg_max(ObservedAt, *) by ShareId
| summarize QuotaGiB = sum(todouble(Sqm.QuotaGiB)), UsedGiB = sum(todouble(Sqm.UsedGiB)),
  ShareCount = count(), OldestObservation = min(ObservedAt)
  by SubscriptionId = tostring(Sqm.SubscriptionId), ResourceGroup = tostring(Sqm.ResourceGroupName),
     Account = tostring(Sqm.StorageAccountName), AccountId = tostring(Sqm.StorageAccountResourceId)
| extend FreeGiB = QuotaGiB - UsedGiB, UtilizationPercent = 100.0 * UsedGiB / QuotaGiB,
     IsStale = OldestObservation < ago(1h)
| order by UtilizationPercent desc
```

Show `OldestObservation` and `IsStale` with the totals. The one-hour freshness threshold must be
adjusted for the configured schedule/hours/days. Totals include only recently observed supported
SMB shares, not NFS, other storage services or the full account's storage/billing consumption.
Deleted shares can remain until the window expires; a partial scan, missing telemetry, or disabled
snapshots is not evidence of zero usage. Pair this view with run/group failures and inventory
coverage before treating totals as complete.

### Workbook Query: Confirmed Quota Changes

Deduplicate deliveries using the emitted run ID, full share ID and event timestamp, not ingestion
time. This prevents a repeated event from appearing as multiple quota changes when diagnostic
settings deliver another copy to the same workspace. Distinct changes remain separate. Query
deduplication does not prevent duplicate ingestion or its cost; review Application Insights
diagnostic settings separately if duplicate delivery is enabled.

```kusto
AppTraces
| where TimeGenerated > ago(7d)
| where Message contains_cs "SQM:"
| extend Sqm = parse_json(substring(Message, indexof(Message, "SQM:") + 4))
| where toint(Sqm.SchemaVersion) == 1 and tostring(Sqm.EventType) == "QuotaChange"
| extend ObservedAt = todatetime(Sqm.TimestampUtc), RunId = tostring(Sqm.RunId),
  ShareId = tostring(Sqm.ShareResourceId)
| summarize arg_max(TimeGenerated, *) by RunId, ShareId, ObservedAt
| project ObservedAt, RunId,
  SubscriptionId = tostring(Sqm.SubscriptionId), AccountId = tostring(Sqm.StorageAccountResourceId),
  ShareId, Action = tostring(Sqm.Action),
  BeforeGiB = todouble(Sqm.BeforeQuotaGiB), AfterGiB = todouble(Sqm.QuotaGiB),
  ChangeGiB = todouble(Sqm.ChangeGiB), UsedGiB = todouble(Sqm.UsedGiB)
| order by ObservedAt desc
```

These standalone queries are starting points; the deployed workbook additionally filters to this
controller and its allowlist. Static tests validate the emitted data contract, rendered workbook
and query scopes; validate ingestion, table availability, chart rendering and query results with
live target-cloud telemetry before publishing a workbook. Use `ResourceGroupError` and
`RunCompleted.FailedTargetCount` alongside normal Functions failure telemetry to expose partial
coverage. Restrict workbook access to operators authorized to see storage inventory/usage.

**Next:** [Troubleshoot](troubleshoot.md)
