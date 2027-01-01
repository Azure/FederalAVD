[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Storage Quota Manager

## Prerequisites

- Existing resource group in the deployment subscription for the Function App and runtime storage
- A compatible Windows App Service Plan in the Function App region, or permission to create one
- For default private connectivity: separate delegated outbound integration and private endpoint
  subnets, plus Blob and websites private DNS resolution
- One or more resource groups containing supported FSLogix Azure Files storage accounts (see [Supported accounts and limits](#supported-accounts-and-limits))
- Target cloud support for Microsoft.Storage API `2024-01-01`; provisioned v2 also requires the service usage endpoint and the selected SKU in the target region
- Permissions for subscription-scoped deployments and resource-group-scoped resources/RBAC
- `Microsoft.Authorization/roleAssignments/write` on every target group; creating the default
  custom role also requires `Microsoft.Authorization/roleDefinitions/write` covering all its
  assignable scopes. The Function App identity never creates its own roles or assignments.

## Multiple resource groups

Use one SQM deployment per operational boundary and an explicit `storageResourceGroupIds`
allowlist, not subscription-wide discovery or subscription-wide Contributor. Targets can span
subscriptions in the same tenant/cloud; the controller's hosting resource group is independent.
For example, the array value in an exported parameter file is:

```json
{
  "storageResourceGroupIds": {
    "value": [
      "<first-storage-resource-group-resource-id>",
      "<second-storage-resource-group-resource-id>"
    ]
  }
}
```

The same normalized array drives the runtime app setting, custom-role assignable scopes and
RG-scoped assignments. The form accepts full RG IDs in a grid; no row is a primary target.
All supported accounts/shares inside each allowed RG are evaluated, including shared storage.
Choose dedicated storage RGs when that is too broad; this is not a per-account allowlist.
Resource IDs, not account names, distinguish targets and workbook records.

A failed group stops further processing within that group, but the remaining groups are checked.
The invocation then fails if any group failed, with group-specific error telemetry. Earlier
confirmed changes are not rolled back. A host timeout or process termination can still stop
later groups; monitor duration against the ten-minute timeout and partition large inventories
into disjoint deployments. Separate clouds/tenants or different scaling policies also require
separate deployments. Never allow two active SQM instances to manage overlapping groups.

## Quota-management role

The default custom role contains exactly these management-plane actions:

| Action | Runtime operation |
| --- | --- |
| `Microsoft.Storage/storageAccounts/read` | List storage accounts and inspect kind/SKU |
| `Microsoft.Storage/storageAccounts/fileServices/shares/read` | List shares and read quota/usage statistics |
| `Microsoft.Storage/storageAccounts/fileServices/shares/write` | PATCH quota and preserve/update cooldown metadata |
| `Microsoft.Storage/storageAccounts/fileServices/usages/read` | Read provisioned v2 capacity limits and live account usage |

There are no wildcards, data actions, account-key permissions, account write/delete, or share
delete permissions. Azure's `shares/write` also permits share creation and other share property
updates: RBAC cannot restrict this action to `shareQuota` alone. Capacity-only behavior remains
enforced by the runtime. The separate runtime Blob Data Owner role is still required by Functions.

The role-definition GUID is stable for a given deployment subscription, hosting RG and Function
App name, independent of target ordering. Its default display name uses the app name; an override
must be tenant-unique. Existing custom roles must include the four actions and be assignable to
every target. The form lists custom roles visible in the deployment subscription and permits a
full ID for roles outside that list, including another subscription or management group. Reusing
a role does not alter its definition. Storage Account Contributor is an explicit, broader option
and includes account-key access. Deployment identity permissions are separate from runtime rights.

These actions are verified against Microsoft's
[Storage permission reference](https://learn.microsoft.com/azure/role-based-access-control/permissions/storage#microsoftstorage);
see [custom role scopes and creation permissions](https://learn.microsoft.com/azure/role-based-access-control/custom-roles).
Test live authorization for all supported SKUs before production use.

## Supported accounts and limits

| Account kind | SKUs | Billing/media | Share capacity bounds |
| --- | --- | --- | --- |
| `FileStorage` | `StandardV2_LRS`, `StandardV2_ZRS` | Provisioned v2 HDD | 32–262,144 GiB |
| `FileStorage` | `PremiumV2_LRS`, `PremiumV2_ZRS` | Provisioned v2 SSD | 32–262,144 GiB |
| `FileStorage` | `Premium_LRS`, `Premium_ZRS` | Provisioned v1 SSD | 100–102,400 GiB |
| `StorageV2` | `Standard_LRS`, `Standard_ZRS`, `Standard_GRS`, `Standard_RAGRS`, `Standard_GZRS`, `Standard_RAGZRS` | Pay-as-you-go HDD | 1–102,400 GiB with `largeFileSharesState: Enabled`; conservatively 1–5,120 GiB otherwise |

For v2, the function requires `fileServices/default/usages/default`, intersects published
share bounds with the returned `fileShareLimits`, and checks the account's live provisioned
capacity and `storageAccountLimits` before growth. Published account ceilings are 262,144 GiB
for SSD v2 and 4,194,304 GiB for HDD v2; a smaller service-reported limit takes precedence.
Provisioned v1 accounts share a 102,400 GiB ceiling, checked against listed share quotas
(including NFS shares, although only SMB shares are resized). Growth is clamped to available
share/account capacity, with explicit limit warnings; at a limit, no PATCH is issued.
For pay-as-you-go, account-wide used storage spans other services and isn't inferred from
share quotas. Service account-capacity errors remain authoritative.

The API is pinned to **`2024-01-01`**, the earliest stable official schema containing the
v2 SKUs, `provisionedIops`, `provisionedBandwidthMibps`, service usage constraints, and
`nextAllowedQuotaDowngradeTime` (absent from `2023-05-01`). This is not a claim that every
cloud implements that API or these SKUs. Unsupported API/service calls fail the job with
the service error; there is **no automatic API downgrade or success fallback**.
Other SKUs, including future v2 redundancy variants, and NFS shares are explicitly skipped.
Omitted `enabledProtocols` uses the documented SMB default.

## Security and Zero Trust

| Control | Implementation |
| --- | --- |
| **Authentication** | System-assigned or same-region user-assigned managed identity; no stored credentials |
| **Authorization** | Default four-action custom role, or selected existing role, assigned separately to each allowed storage RG |
| **Scope** | Quota operations use ARM only; Functions host coordination uses runtime Blob storage |
| **Network** | Private runtime storage and app endpoints by default; independent public/firewall options match SHR |
| **Secrets** | Identity-based runtime storage, shared key disabled; resource identifiers are app settings |

### Connectivity and operational boundaries

The form matches [SHR connectivity](deploy.md#connectivity-form):
independent app public inbound access, app private endpoints, outbound integration, and runtime
Storage connectivity. Turning outbound integration Off limits Storage to Public and suppresses
stale Storage endpoint and DNS selections. Export a new parameter file for the updated contract;
the previous networking parameter and `sharedResources` endpoint key are not supported.

| Control | Implementation |
| --- | --- |
| Private connectivity by default | Independent runtime-storage and app private endpoints; public access disabled |
| No stored credentials | System-assigned or user-assigned managed identity; identity-based runtime storage |
| Least-privilege RBAC | Four explicit management actions, assigned separately on each target RG; runtime Blob rights are separate |
| Execution telemetry | Optional workspace-based Application Insights and AMPLS |

Quota operations use ARM only, but the Function App host uses separate runtime storage. Private
runtime storage requires outbound integration and DNS even though quota updates do not access
share contents. The shared module grants runtime Blob Data Owner separately from target-storage
permissions. See the [architecture rationale](plan.md#storage-quota-manager-function-app).

Use explicit targets rather than subscription-wide discovery/access. Create separate, nonoverlapping
deployments for different tenants/clouds, operational boundaries or scaling policies. RG failures
are isolated, but the invocation reports failure after checking remaining groups. Large inventories
should be partitioned to stay within the ten-minute timeout. See
[multi-RG guidance](#multiple-resource-groups).

The custom role does not allow account keys or file-data access. Azure `shares/write` can still
create shares or change other share properties; the script enforces capacity-only PATCH behavior.
See [role permissions and caveats](#quota-management-role).

For workbook queries and the versioned event contract, see
[structured telemetry](monitor.md#structured-telemetry).
Use full resource IDs and show observation age: reported usage is approximate and not live account
capacity, and missing/partial inventory is not zero usage. The workbook is deployed when enabled and a workspace is selected.

## Air-Gapped Deployment

Transfer the generated ARM template and Portal form, or the Bicep source, shared modules and
`functions/run.ps1` if compiling inside the enclave. Function code is embedded during compilation;
deployment does not fetch a GitHub runbook URI or download Az modules at runtime. Use Template
Specs or PowerShell, not Blue Button. Verify Functions v4, PowerShell worker, App Service SKU,
identity, ARM Storage API and DNS availability with the target environment support team.
Offline tests do not prove enclave readiness.

## Limitations

- Monitors supported SMB shares across 1–20 selected resource groups — no per-share exclusions
- Use separate nonoverlapping deployments for separate tenants, clouds, scaling policies, or timeout partitioning
- Capacity only; v2 IOPS/throughput auto-scaling and top-level `Microsoft.FileShares` resources are not supported
- Portal frequency choices are 15, 30, and 60 minutes; Bicep accepts custom NCRONTAB schedules
- Invocation timeout is 10 minutes, matching SHR; validate execution duration for large groups
- Quota logic cannot read file content; runtime host coordination uses separate storage

## Storage Quota Manager Function App

SQM uses the same subscription-scoped shared Function App composition as Session Host Replacer:
shared naming and networking resolution, independently scoped new/existing App Service Plan,
caller-owned storage CMK provisioning, runtime storage and app identity, optional Application
Insights/AMPLS, and embedded native timer-function code. This keeps infrastructure options and
security defaults aligned without duplicating orchestration under the add-on.

Only quota operations use ARM; the Functions host still needs runtime Blob storage connectivity
and Blob Data Owner. Networking applies to runtime storage, not the monitored Azure Files shares.
The app identity may be system-assigned or an existing same-region UAI. A default custom role
grants only storage account read, share read/write and file-service usage read. Operators can
instead select Storage Account Contributor or an existing custom role. The selected role is
assigned separately to each target storage RG; runtime Blob rights are unchanged. Azure share
write permits share creation/other property updates, so capacity-only behavior is enforced by
the runtime, not by field-level RBAC. It needs no Graph permissions or SHR operation-state
Table role. The entry enables Blob/Table endpoints without Queue, matching SHR.
SHR's session-host lifecycle configuration and replacement workbook are intentionally not reused.

`storageResourceGroupIds` is a required explicit allowlist of equal targets (1-20 RG IDs), not a
primary-plus-additional model. One deduplicated array drives runtime discovery, RG assignments
and the new custom role's assignable scopes. The hosting RG is independent. Targets may span
subscriptions in one tenant/cloud; separate tenants/clouds or scaling policies require separate,
nonoverlapping controllers. Group failures are isolated, then the invocation reports failure
after checking remaining groups. Large inventories should be partitioned to respect the
ten-minute host timeout; process termination/timeouts can prevent later groups from running.

Versioned `SQM:` JSON records use the existing Functions Information/worker trace path to
Application Insights. Optional per-share observations plus always-on confirmed changes and
group/run status support workbook aggregation by full resource ID. Trace telemetry is excluded
from host sampling, but ingestion limits/caps/network failures still apply. Show observation age
and partial coverage; approximate share statistics are not live account/billing usage. No SDK,
custom table or extra runtime telemetry endpoint is introduced.

The optional quota/usage workbook defaults on when a workspace is selected. It is owned by the
Function App resource group, uses a deterministic GUID per app, and exposes resource ID and
cloud-specific Portal URL outputs. Its display name includes the app name for discovery in
Azure Monitor. The configured target allowlist populates the RG selector even before ingestion;
an observation-based account selector provides further drill-down. All queries use only the
selected workspace's AppTraces, restricted to this controller's component ID and target allowlist.
Repeated event deliveries are collapsed before quota-change counts or share aggregation; no
Application Insights resource queries or telemetry unions are used. Usage totals select the latest
observation per share, and hourly trends select the latest per share per hour. Missing observations
are not zero-filled. This avoids inflated totals without claiming complete inventory or preventing
duplicate ingestion costs. Workbook readers require workspace query access separately from the
runtime's storage-management role.

Code is embedded during compilation; deployment does not fetch external function code or download
Az modules at runtime. Functions, PowerShell worker, plan SKU, ARM API and DNS support still require
target-cloud validation. Existing share cooldown metadata remains authoritative.
See the [SQM deployment guide](deploy.md).

**Next:** [Deploy](deploy.md)
