[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Shared Services

Inspect subscription deployment operations and submitted parameters first. A missing output can
mean its associated resource was not selected or created.

| Symptom | Check |
| --- | --- |
| Private endpoint deployment fails | Supply the Operations subnet for a new selected vault endpoint; Backup DNS integration also needs Backup, Blob, and Queue zone IDs. |
| Key Vault inaccessible | Verify the public-access mode, approved rules, DNS, endpoint, and authorized client path. Trusted-service bypass does not authorize arbitrary clients. |
| Workspace update fails | `Update` requires the existing workspace ID; global workspace management also requires its endpoint subnet. |
| Monitoring deployment fails | Check the target subscription, AMPLS permissions, and workspace tables write permission. |
| No protected FSLogix shares | The vault and policy do not register shares; the consumer registers eligible shares. |

See [FederalAVD troubleshooting](../../troubleshoot/README.md) for broader deployment failures.

## AVD Insights DCR reports missing Perf or Event tables

### Symptom

An initial monitoring deployment fails because the destination Log Analytics workspace lacks
`Perf`, `Event`, or both tables, but the same deployment succeeds when rerun.

### Cause and deployment behavior

Workspace creation alone is not the same prerequisite as destination-table provisioning.
FederalAVD's shared monitoring path explicitly provisions both built-in tables inside the workspace
module. The DCR depends on that entire module completing. This applies to newly deployed monitoring
from Shared Services, standard and automated host pools, and the PoC.

Use rebuilt templates containing the [monitoring table prerequisites](../../plan/architecture.md#monitoring-table-prerequisites).
The table resources use Microsoft's standard schemas, without supplying custom columns or table
plan/retention overrides. Do not substitute `Perf_CL`/`Event_CL` or enable a legacy monitoring
solution merely to initialize tables. No deployment script or arbitrary wait is required by this
resource graph.

### Verification

1. In deployment operations, confirm the workspace and both `Microsoft.OperationalInsights/workspaces/tables`
   resources completed before the DCR deployment. An `AuthorizationFailed` on a table requires
   `Microsoft.OperationalInsights/workspaces/tables/write` at the workspace scope or higher.
2. Verify the tables through the workspace's management-plane **Tables** view/API, not merely a
   query returning no records. No ingested rows is not evidence that a table is missing.
3. If consuming an existing workspace/DCR instead, their owner must verify table readiness; the
   consuming host-pool deployment does not bootstrap adopted monitoring resources.
4. Validate the fix using a genuinely new workspace in the affected cloud. Also redeploy against
   an existing workspace and check its schemas, custom columns, plan and retention settings.
5. If the DCR still reports missing tables after both table resources succeeded, retain the exact
   error, deployment timestamps, correlation ID and target cloud/region for investigation of
   service propagation or API availability. Resource ordering is not proof of cross-service
   readiness; do not hide a recurring failure with an unbounded retry or fixed sleep.

**Next:** [Shared Services reference](reference.md).
