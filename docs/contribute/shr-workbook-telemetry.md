[FederalAVD](../../README.md) › [Docs](../README.md) › [For maintainers](README.md) › Session Host Replacer workbook telemetry
[For maintainers](README.md) · **Session Host Replacer workbook telemetry**
**For maintainers.** This page explains FederalAVD internals for people changing the code.

# Session Host Replacer workbook telemetry

## Telemetry contracts

### SHR workbook telemetry boundary

SHR retains Application Insights instrumentation but queries its primary workload workspace
directly through `AppTraces`, `AppRequests` and `AppExceptions`. The workspace ID is injected
at workbook deployment; component selection filters records within that workspace, not the
resource-scoped Application Insights query path. This prevents a policy-exported copy in a
central workspace from being aggregated into the workload dashboard. Central retention/export
policy and the Portal invocation blade are unchanged. Operators need query access to the
workload workspace, not the central workspace. Native-schema adapters preserve existing
dashboard parsers, including millisecond request duration and component resource identity.
The standalone invocation page correlates by component and native invocation identity with
guarded operation-ID fallback; it does not depend on newer cycle events.
Ordinary SHR messages use a short `[pool] message` format. Cycle/batch/trigger metadata
remains in the existing structured stream records, not repeated text prefixes or a second
telemetry pipeline. Normal workbook log views hide routine snapshots and show readable messages;
explicit technical views retain the raw records. Cycle views resolve native invocation identity
from structured records with a small fallback for historical prefixes, always scoped by component.
See the [logging contract](../add-ons/session-host-replacer/monitor.md#cycle-correlation)
for collection limits and correlation behavior.
See the [workbook-only test procedure](../add-ons/session-host-replacer/validate.md#test-the-workspace-scoped-workbook)
for deployment and live Azure Government checks.

Session Host Replacer uses one mandatory two-timer design in the same Function App: the configurable
initiation schedule authorizes batches, and a mode-specific timer reconciles authorized work.
SideBySide uses a derived five-minute schedule staggered one minute after the initiation minute
offset, with 15-minute batch authorization. DeleteFirst retains one-minute reconciliation and
five-minute authorization to minimize gaps after deletion. Both run outside initiation hours;
neither changes the 30-minute worker ownership lease. See
[timer schedule guidance](../add-ons/session-host-replacer/deploy.md#timer-schedule-guidance)
for offset derivation, custom-schedule limits and upgrade behavior.
The [canonical coordination design](../add-ons/session-host-replacer/how-it-works.md#two-timer-execution)
defines initiation authorization, immutable deployment requests, timer-authorized batch scope, conditional state ownership,
idempotent deployment intent, deadlines and operator recovery. This is separate from application
or image acceptance testing. SideBySide separates deployment readiness from old-host retirement:
later scheduled batches can extend the same operation without waiting for prior drains, while
retirement scope remains explicitly checkpointed and capacity-bounded. DeleteFirst keeps its
retirement-before-redeployment gates. The canonical design owns the detailed coordination contract.
Transient transport failures defer reconciliation without latching an otherwise valid operation.
New operations use a seven-day no-progress window, excluding schedule-only waits; expiry blocks
expansion while permitting guarded checkpointed recovery. A preview-first operator script can
request an exact same-definition gallery image for future batches. The leased worker revalidates
current deployment health/handoff before switching, retains per-image retirement readiness, and
requires fresh scheduled authority without waiting for older SideBySide hosts to finish draining.
See [image transitions](../add-ons/session-host-replacer/how-it-works.md#change-the-rollout-image).
Autoscale coordination is a fail-closed configuration contract: enabled scaling plans must honor
SHR's configured exclusion tag before replacement begins. Only the leased worker repairs an
unshared plan's exclusion name, preserving existing VM exclusions first; shared mismatches fail.
The initiator remains read-only. Plan writes are property-only, rechecked and verified, with
conditional ETag protection when available; without ETags, operators must avoid concurrent edits.
The scheduled function is `session-host-replacer-initiator`; upgrades explicitly disable its legacy name.
SHR does not edit shared plans;
it protects selected retirement hosts before drain, repairs missing protection during retirement,
and preserves administrator exclusion ownership and the original drain deadline. See the
[scaling plan exclusion contract](../add-ons/session-host-replacer/reference.md#scaling-plan-exclusion-contract).
Observability uses the durable operation ID as the cycle correlation key, distinct from native
Application Insights invocation/operation IDs. Both timers emit compact start/outcome events;
cycle events expose only allowlisted status, pinned image, batch, deployment resource identity,
deadline, ownership and safe wait/stop reasons, never saved deployment bodies or raw saved errors.
Existing engine messages retain their host-pool-first prefix and action suffix, with cycle/batch/
trigger context inserted between them. The workbook joins native invocation telemetry for
drill-down and separates timer health, cycle state and inventory freshness. Telemetry is
last-reported evidence, not an authoritative live Table read; idle reconciliation must not
reassociate completed cycles or make stale inventory look fresh. See the
[correlation contract](../add-ons/session-host-replacer/monitor.md#cycle-correlation)
and [operator tracing flow](../add-ons/session-host-replacer/monitor.md#trace-one-replacement-cycle).
Normal logging keeps timer health, meaningful actions and one final active-pass cycle snapshot;
internal checkpoints/progress, repeated setup and unchanged per-host observations are Trace.
Existing dashboard snapshot records stay at Information. This avoids persistent deduplication
state or blanket sampling, while stopped-state polling does not replay a saved failure as a new
error. The logging guide owns the [severity and volume contract](../add-ons/session-host-replacer/monitor.md#normal-output-versus-diagnostics).
For a pool without an active operation, a read-only timer preflight reuses the planner and readiness
checks to avoid new operation writes when idle. The reconciler returns after an operation lookup
when no work is active. Recovery, housekeeping
and validation work still reach the worker, whose persisted lease, intent and fresh safety checks
remain authoritative; the preflight never replaces an active operation's continuation path.
For a rejected first SideBySide submission, the timer can
[automatically supersede the failed attempt](../add-ons/session-host-replacer/troubleshoot.md#recover-rejected-template-submission)
after a template-only correction and authoritative no-started-work checks. It archives the full
failed state before an ETag-conditional terminal transition, preserves matching name reservations,
and lets normal initiation create a fresh operation. Partial/ambiguous work remains stopped;
the reconciliation timer cannot grant this recovery authority.
The [operator recovery command](../add-ons/session-host-replacer/troubleshoot.md#recover-after-fixing-the-original-cause)
previews by default and requires confirmation for a backed-up, ETag-conditional recovery of the same
operation. Correcting a rejected first SideBySide deployment's template reference is a narrowly
checked migration of its saved link and fingerprint, not permission to rebase image, capacity,
cleanup or identity configuration during an operation.
Timer triggers are native to Functions; SHR needs no queue binding, extension bundle or prebuilt
extension package. Blob host storage, Table state, managed identity and private connectivity remain
required. The [upgrade procedure](../add-ons/session-host-replacer/upgrade.md#upgrading-an-existing-deployment)
reuses the existing worker function name and durable state without resetting active operations.
Incremental deployments can leave historical queue resources; cleanup is explicit and separate.
Enclave runtime support must still be verified.

Shared Bicep files under `deployments/shared/modules/` describe their purpose with
`metadata name` and `metadata description`. Parameter and output descriptions
document their input requirements, resource ownership, collection shapes, and
returned values. These descriptions are also emitted into compiled ARM templates.
A parameter without a default remains a required Bicep input even when its
associated feature is optional; pass an empty value only when its description
allows it. Descriptions do not replace type constraints or deployment validation.

- **Resource modules** deploy or update a resource and its closely related children.
  Their descriptions identify existing parent resources and other caller-owned
  dependencies. A resource-group-scoped module does not create its deployment
  resource group unless explicitly documented.
- **Orchestration modules** compose resources, cross-scope deployments, role
  assignments, and sequencing for a capability. Read their input contracts before
  invoking lower-level resource modules directly.
- **Type and function libraries** provide shared contracts or helpers rather than
  independently deploying a capability.

Types follow the module or capability that owns their meaning, rather than sharing one
repository-wide catalog. Resource-specific types are exported from their resource module:
VM extensions from [Windows VM deployment](../../deployments/shared/modules/resourceModules/compute/virtualMachines/deploy.bicep),
gallery replication from [gallery image versions](../../deployments/shared/modules/resourceModules/compute/galleries/images/versions/deploy.bicep),
script parameters from [Run Command deployment](../../deployments/shared/modules/resourceModules/compute/virtualMachines/runCommands/deploy.bicep),
account provisioning and network ACLs from [storage accounts](../../deployments/shared/modules/resourceModules/storage/storageAccounts/deploy.bicep),
and SMB settings from [File service deployment](../../deployments/shared/modules/resourceModules/storage/storageAccounts/fileServices/deploy.bicep).
Importing an exported type or function does not deploy that module's resources.

Resource-family contracts stay beside the family: [scaling types](../../deployments/shared/modules/resourceModules/desktopVirtualization/scalingPlans/types.bicep)
are shared by scaling plans and schedules, while [RBAC types](../../deployments/shared/modules/resourceModules/authorization/roleAssignments/types.bicep)
serve resource-scoped assignment modules across namespaces. FederalAVD artifact inputs and
resolved execution settings belong to [customization orchestration](../../deployments/shared/modules/orchestration/customizations/types.bicep),
not the generic Run Command resource. Only genuinely cross-resource contracts remain in
the shared resource type folder: [diagnostic destinations](../../deployments/shared/modules/resourceModules/types/diagnosticSettings.bicep)
and [existing Entra group references](../../deployments/shared/modules/resourceModules/types/identityTypes.bicep).
This organization preserves existing type names, validation, secure-value envelopes and resource defaults.

For capability-level composition, start with the orchestration entry points:

| Capability | Shared entry point |
| --- | --- |
| Workspace and application-group composition | [AVD workspace](../../deployments/shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep) |
| Customer-managed encryption dependencies | [Customer-managed keys](../../deployments/shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep) |
| Profile storage | [FSLogix](../../deployments/shared/modules/orchestration/fslogix/fslogix.bicep) |
| Shared Azure Files Recovery Services vault and policy | [FSLogix Backup](../../deployments/shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep) |
| Credentials and encryption vaults | [Key Vaults](../../deployments/shared/modules/orchestration/keyVaults/keyVaults.bicep) |
| Host monitoring resources | [Monitoring](../../deployments/shared/modules/orchestration/monitoring/monitoring.bicep) |
| Session host deployment | [Session hosts](../../deployments/shared/modules/orchestration/sessionHosts/sessionHosts.bicep) |
| Session host policy internals | [Policy authoring contract](../../deployments/shared/modules/orchestration/sessionHostPolicy/docs/AUTHORING.md) |

Use the [shared naming contract](../../deployments/shared/modules/orchestration/naming/README.md)
for generated names and the
[Function App composition contract](../../deployments/shared/modules/orchestration/functionApp/README.md)
for plan ownership, app infrastructure, and function-code deployment.

Backup composition follows the same layering: the shared FSLogix Backup composer coordinates
vault, policy, and private-endpoint resource modules, while the personal VM Backup composer remains
solution-local for its VM policy and CMK sequencing. Both accept independent public-access and
private-endpoint inputs; the underlying vault resource module retains its Azure-shaped interface.
Recovery Services public access supports `Enabled` and `Disabled`, not Storage/Key Vault-style
IP or service-endpoint ACLs. Existing entry-point behavior is explicitly preserved at the callers.
See the [Backup orchestration contract](../../deployments/shared/modules/README.md#backup-orchestration)
for the module path and direct-consumer inputs.

Function App infrastructure lives in orchestration because it coordinates runtime storage,
the app, RBAC, monitoring, and private connectivity. Its
[hosting plan](../../deployments/shared/modules/resourceModules/web/serverfarms/deploy.bicep) and
[timer function](../../deployments/shared/modules/resourceModules/web/sites/functions/deploy.bicep)
remain independent resource modules: callers can share or separately scope a plan and serialize
multiple code deployments that write app-level files. VM extension variants live beside the
[generic extension module](../../deployments/shared/modules/resourceModules/compute/virtualMachines/extensions/deploy.bicep)
under the VM resource family, not in a namespace-independent extensions folder.

When adding a shared module, include its purpose, deployment scope, important
prerequisites, and descriptions for every parameter and output. Preserve these
contracts when changing a module. Prefer detailed explanations, examples, and
sequencing guidance in Bicep source comments, which are not transpiled into ARM.
Keep emitted module metadata and parameter/output descriptions concise while
retaining the information needed to use the interface correctly.
Keep summaries for modules embedded by automated host pools within 80 characters where
practical, preserving prerequisites, ownership, examples, and limitations in source comments.
This reduces repeated emitted content without removing module names, altering resource
properties, or changing the publisher's annotation-filtering contract.

Run
`Invoke-Pester -Script tests\SharedModules.Metadata.Tests.ps1` to compile all shared modules
and check their emitted metadata; Azure CLI and Bicep must already be installed.
No Azure sign-in or deployment is required. Rebuild affected tracked ARM templates
after changing descriptions, including nested templates embedded by policy modules.

**Next:** [For maintainers](README.md).
