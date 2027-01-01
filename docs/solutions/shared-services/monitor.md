[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Shared Services

When `deployMonitoring` is enabled, Shared Services creates a Log Analytics workspace, AVD
Insights DCR, and DCE. It can attach the workspace and DCE to an existing platform-managed AMPLS.

Key Vault and Backup diagnostics use the newly deployed workspace, or the supplied
`existingLogAnalyticsWorkspaceResourceId` when new monitoring is not deployed. The workspace,
DCR, and DCE outputs can return supplied existing IDs instead of newly created resources.
Supplying AMPLS disables workspace ingestion/query and DCE public access and associates both
resources with that scope.

The AVD Insights DCR collects the supported FederalAVD performance and event data. It does not
collect the Windows Security event log; add a supplemental DCR or
SIEM agent when those events are required. Newly deployed monitoring provisions the built-in
`Perf` and `Event` tables before creating the DCR. No custom table schemas, table plan or retention
overrides, deployment scripts, or fixed sleeps are introduced. A restricted custom deployment
role needs `Microsoft.OperationalInsights/workspaces/tables/write` at the workspace scope or higher.
Existing monitoring IDs are consumed without table provisioning. See
[monitoring prerequisites](monitor.md#monitoring-table-prerequisites).

The general `privateEndpoint` setting does not create Azure Monitor private endpoints. AMPLS
access modes, its private endpoint, DNS zones, and name resolution are owned by the networking
platform. Shared Services does not create alert rules or notification receivers.
For AVD host-pool and session-host alerts, deploy the separate
[AVD Alerts add-on](../../add-ons/avd-alerts/README.md) with an existing global action group
and a workspace receiving the required telemetry.

## Monitoring table prerequisites

The shared monitoring orchestration provisions the Log Analytics workspace and its built-in
`Perf` and `Event` tables before creating the AVD Insights DCR. The DCR's workspace-module output
reference waits for the entire nested deployment, including the table resources, rather than only
the workspace resource. This addresses first-deployment failures where DCR validation cannot yet
find the destination tables.

The generic workspace module accepts optional `builtInTableNames` (empty by default). Monitoring
supplies `Perf` and `Event`; table declarations provide only `schema.name`, leaving Microsoft's
standard columns to the service and omitting table plan and retention overrides. This is native
ARM resource sequencing, not a deployment script, polling loop, legacy monitoring solution or
fixed sleep. Shared Services, standard and automated host pools, and the PoC share this path.
Adopting existing monitoring IDs does not deploy or modify that workspace's tables.

See the [workspace table resource contract](https://learn.microsoft.com/en-us/azure/templates/microsoft.operationalinsights/2022-10-01/workspaces/tables)
and [Microsoft-defined versus custom tables](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/create-custom-table).
Offline compilation proves the resource graph, not service-side propagation or cloud support.
Validate a first deployment into a genuinely fresh workspace in each target cloud, then redeploy
and check that existing table schemas, custom columns and retention remain as intended. Capture
any remaining DCR validation error rather than masking it with a fixed delay.

**Next:** [Troubleshoot Shared Services](troubleshoot.md).
