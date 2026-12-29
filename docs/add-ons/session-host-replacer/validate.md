[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Alerts](alerts.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Validate Session Host Replacer

## Verify Deployment

### Offline validation

From the repository root, use a compatible Pester version (validated with 4.10.1) and the pinned [Bicep version](../../../CONTRIBUTING.md#bicep-version):

```powershell
az bicep build --file deployments\add-ons\sessionHosts\main.bicep `
    --outfile deployments\add-ons\sessionHosts\main.json
az bicep build --file deployments\add-ons\sessionHostReplacer\main.bicep `
    --outfile deployments\add-ons\sessionHostReplacer\main.json
& .github\skills\federalavd-bicep-maintenance\scripts\Test-BicepArmSync.ps1 `
    -BicepPath deployments\add-ons\sessionHostReplacer\main.bicep

$files = @(Get-ChildItem -Path 'tests\SessionHostReplacer*.Tests.ps1' |
    ForEach-Object FullName)
$files += 'tests\TemplateSpecs.Tests.ps1'
Invoke-Pester -Script $files -PassThru -Show Failed,Summary
git diff --check
```

### Live pilot

Offline tests prove contracts, not Functions indexing or Azure deployment success. In an isolated
pilot, including each intended target cloud:

- With an enabled unshared scaling plan, verify blank and nonblank mismatches are repaired
  before replacement. Confirm legacy VM exclusions are preserved, only the plan's exclusion
  name changes, and schedules/assignments remain unchanged. Test denied writes and failed
  verification: replacement must stop rather than continue unprotected.
- Add another pool reference, including a disabled reference, and confirm a shared mismatch
  fails without plan or VM-tag writes. A matching shared plan must continue normally.
- Avoid concurrent plan/assignment edits during repair; exercise conditional failure when
  the service supplies an ETag. Updates without ETags are not guaranteed atomic.
- Replace eight old hosts, leaving sessions on one. Confirm the occupied old host is excluded
  before drain, accepts no new sessions, retains its original grace-period deadline and remains
  excluded through multiple autoscale evaluations. Remove only its SHR-owned VM exclusion tag
  in the isolated pilot and confirm retirement reconciliation restores it. Confirm existing
  administrator-owned exclusion values survive retirement and shutdown retention.
- Confirm the initiator and worker are the only enabled timer functions, with the intended initiation
  schedule and mode-specific derived reconciliation schedule. Test SideBySide `:03/:33` initiation
  with `:04, :09, ... :59` reconciliation, and DeleteFirst with every-minute reconciliation.
  A retained legacy function must remain disabled.
  Confirm there is no queue listener or bundle
  download requirement after a cold restart.
- Verify managed identity, the configured public-access/firewall rules or private DNS/routing
  as applicable, Blob host locks and Table reads/conditional writes.
- Use a sparse initiation schedule. Verify an accepted deployment progresses through health,
  autoscale handoff and safe cleanup between initiation ticks, without an extra deployment batch.
- For a SideBySide pilot, keep users on the first old-host batch. Verify the next scheduled
  initiation can deploy another batch after replacement health and scaling handoff without waiting
  for the old hosts' grace period. Confirm an unhealthy replacement blocks advancement, worker-only
  ticks never authorize a batch, an initiation hold blocks further authorization, and configured
  batch/twice-target ceilings hold.
- Verify an idle pool creates no operation and the reconciliation timer performs only the operation lookup.
- Verify a held initiation schedule still permits authorized progress and rejects new batch authority.
- Interrupt an active invocation, retain its state and confirm safe lease-expiry recovery without a
  duplicate accepted deployment. Test concurrent initiation/reconciliation and expired authorization.
  For SideBySide, miss the first continuation opportunity and confirm a later pass can consume the
  authorization within 15 minutes; verify later batch authorizations use the same window and
  expired/unstarted authorizations do not start work. Existing saved five-minute authorizations
  must not be extended by upgrade. Restart with an unconsumed authorization and confirm it cannot
  be reused for a different operation or batch. Verify the lease remains 30 minutes in both modes.
- Verify recognized transient failures leave owned work resumable, exhausted GET retries fail
  visibly, and a lost response after ARM acceptance does not create duplicate deployment authority.
  Include two slow read failures before success, 10-15-second `Retry-After` responses, temporary
  managed-identity endpoint failures and permanent 401/403 responses. Confirm logs identify the
  failing endpoint/status/request ID without exposing tokens or query strings. A green idle
  worker alone does not establish that initiation or Graph cleanup is ready.
  Exercise recovery with Table access unavailable and a stale lease. Include short outages and
  a simulated day-long gap in progress-window tests; these do not replace a target-cloud outage pilot.
- On a disposable unshared scaling plan with a mismatched exclusion tag, verify read-only
  `SCALING_PLAN_REPAIR | Status: Pending` discovery, followed by a leased worker's verified
  `Completed` repair before replacement. Confirm shared plans, denied writes and unverifiable
  updates block replacement with `Blocked` or `Failed`; pending discovery alone is not success.
- With the configured cleanup settings and Graph permissions, delete only a disposable VM,
  retaining its AVD registration. Verify guarded ghost recovery and directory cleanup without
  publishing another image. Do not expect a general orphan sweep after manual deregistration.
- Confirm progress-policy expiry blocks expansion but permits guarded checkpointed recovery,
  legacy fixed deadlines and protected configuration failures remain guarded, and checked renewal
  does not bypass cleanup/lease/deployment checks. Verify rejected-template recovery and Portal
  configuration/networking steps separately.
- Update both the runtime and workbook. Render the Operations page, select a host pool and cycle,
  and verify the summary/timeline retain that cycle across both timer roles and multiple batches.
  Run the workbook KQL against the target Application Insights resources to verify query execution,
  permissions and cloud availability.
- Verify native invocation drill-down includes host exceptions without inventing invocation IDs.
  Check no-cycle idle ticks, held initiation, lease waits/expiry, a waiting deployment, completion
  and a stopped cycle. Check last-reported inventory age and sampling/no-data cases. Confirm
  deployment links open the existing resource in the target cloud without a deployment action.
- At normal Information logging, confirm actual actions, timer health and final cycle snapshots
  remain visible without repeated setup/per-host narration. Verify a stopped cycle stays visible
  without replaying its saved exception as a fresh Error on every reconciliation tick. Temporarily enable
  PowerShell verbose emission and host Trace ingestion to check detailed diagnostics, then restore
  normal logging. Confirm all existing workbook configuration/inventory/action panels still populate.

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
Application Insights invocation view. Existing saved workbooks require their own update; validate
live KQL execution, permissions, and Portal rendering in the target cloud.

**Next:** [Operate](operate.md).
