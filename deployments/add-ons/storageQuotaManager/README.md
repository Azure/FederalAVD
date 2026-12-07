# FSLogix Storage Quota Manager Add-On

## Overview

The FSLogix Storage Quota Manager is a timer-triggered PowerShell Function App that monitors supported Azure Files SMB shares in an explicit array of storage resource groups and automatically increases or decreases capacity quotas. It supports provisioned v1 SSD, provisioned v2 HDD/SSD, and legacy StorageV2 pay-as-you-go accounts. It uses the same shared Function App infrastructure framework as Session Host Replacer (SHR); quota thresholds and cooldowns are unchanged.

## Features

Account discovery is resource-group-wide, not restricted to a legacy FSLogix prefix.
Separate Profile (`fslpc`) and Office (`fsloc`) accounts in all selected resource groups are both
discovered, and each share is evaluated against its own usage and current quota. The function
uses one configured scaling policy for every target group, not independent per-role
thresholds. Initial Office tier and quota overrides do not create a separate scaling policy.
Quota management does not enroll shares in backup; Office backup exclusion remains unchanged.

- **Automated Quota Management**: Discovers supported accounts across every target storage resource group and adjusts SMB share capacity; unsupported kinds, SKUs, and protocols are explicitly logged and skipped
- **Smart Tiered Scaling**:
  - **Small shares (< 500 GiB)**: Increases by 100 GiB when fewer than 50 GiB remain
  - **Large shares (>= 500 GiB)**: Increases by 500 GiB when fewer than 500 GiB remain
  - **Decrease**: Reclaims 100 GiB on small shares with more than 200 GiB free, or 500 GiB on large shares with more than 1,000 GiB free, subject to cooldowns and limits
  - **Zero usage**: No action taken on unused shares
- **Capacity Only**: Preserves independently provisioned v2 IOPS and bandwidth; no performance auto-scaling
- **SHR Infrastructure Parity**: New or existing App Service Plan, independently scoped plan
  resource group, zone redundancy, region-supported PowerShell worker selection, shared naming,
  resource-name overrides, private endpoints, VNet integration, public firewall controls,
  runtime storage CMK, Application Insights, and optional Azure Monitor Private Link Scope
- **RBAC-Based Security**: System-assigned or existing same-region user-assigned managed identity
  with a new least-privilege custom role, Storage Account Contributor, or an existing custom role
  assigned separately to each target resource group; no stored credentials
- **Workbook-Ready Logging**: Versioned JSON share quota/usage snapshots, confirmed quota-change
  events and run/group status in workspace-based Application Insights
- **Quota and Usage Workbook**: Optional deployed dashboard with account capacity bars, hourly
  quota/usage trends, resource-group and account selectors, share details and scan health
- **Cloud-Aware Endpoint**: Uses the configured ARM endpoint; API, SKU, and regional availability must be verified in each cloud, including Government and air-gapped clouds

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

## Deployment Methods

### Template Spec Portal Form (First Deployment)

From the repository root, publish the add-on Template Specs:

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName 'rg-avd-operations-p-eus2' `
  -Location 'eastus2' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $true
```

In the Azure portal, open **Template Specs**, select **Azure Files Premium Quota Manager**, and
choose **Deploy**. On **Review + create**, select **Create**. After the deployment is submitted,
select **Download template and parameters** and retain the working parameter file for subsequent
deployments.

### Blue Button (Azure Commercial / Government Alternative)

Click the button for your target cloud to open the deployment UI in Azure Portal:

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json)

> Blue Button is unavailable in air-gapped clouds. Use the Template Spec form above and see
> [Air-Gapped Deployment](#air-gapped-deployment) for artifact staging requirements.

### Azure CLI (Subsequent Deployments)

```bash
az deployment sub create \
  --location usgovvirginia \
  --template-file deployments/add-ons/storageQuotaManager/main.json \
  --parameters @customer/parameters/storageQuotaManager.parameters.json
```

### Azure PowerShell (Subsequent Deployments)

```powershell
New-AzSubscriptionDeployment `
  -Location 'usgovvirginia' `
  -TemplateFile '.\deployments\add-ons\storageQuotaManager\main.json' `
  -TemplateParameterFile '.\customer\parameters\storageQuotaManager.parameters.json'
```

Both commands use the working parameter file exported from the Template Spec form. Create the
selected Function App and new-plan resource groups before deployment. The Function App resource
group is in the deployment subscription; target storage resource groups may be in other
subscriptions in the same tenant and cloud.

## Parameters

### Required

| Parameter | Description |
| --- | --- |
| `storageResourceGroupIds` | Array of 1-20 full resource-group IDs. No primary target; all groups are equal, deduplicated case-insensitively, and scanned for supported SMB shares. |
| `functionAppResourceGroupName` | Existing resource group in the deployment subscription for the Function App and runtime storage; independent of target storage groups. |

SQM has no host-pool association or inherited naming. Infrastructure tags come from the
explicit resource-type `tags` bags; SQM does not add automatic host-pool parent tags.

### Optional

| Parameter | Default | Description |
| --- | --- | --- |
| `location` | Deployment location | Region for the Function App and supporting resources. |
| `namingConvention` | Shared CAF-aligned convention | Same typed convention as SHR; the form uses the shared default without reading host-pool tags. |
| `identifier` | `''` | Explicit infrastructure identifier; empty uses the Function App resource group name. Adds the shared `sqm` purpose. |
| `namingResourceTypeCodes` | `{}` | Partial resource-type abbreviation overrides. |
| `functionAppNameOverride` | `''` | Complete globally unique Function App name. |
| `storageAccountNameOverride` | `''` | Complete globally unique runtime storage account name. |
| `storageEncryptionIdentityNameOverride` | `''` | Complete dedicated storage CMK identity name. |
| `appServicePlanNameOverride` | `''` | Complete new-plan name; not an existing-plan selector. |
| `existingAppServicePlanResourceId` | `''` | Adopt a compatible Windows plan in the Function App region. |
| `appServicePlanResourceGroupName` | `''` | Existing resource group for a new plan; empty uses the Function App group. |
| `appServicePlanSku` | `PremiumV3_P0v3` | New-plan SKU: P0v3, P1v3, P2v3, or P3v3. |
| `zoneRedundant` | `false` | Zone redundancy for a new plan; verify regional support. |
| `powerShellVersion` | `7.6` | Functions v4 PowerShell worker; the form lists region-supported versions. |
| `storageQuotaManagerUserAssignedIdentityResourceId` | `''` | Existing same-region app identity; empty uses system-assigned identity. No Graph permissions are required. |
| `existingStorageQuotaManagerRoleDefinitionId` | `''` | Empty creates the custom quota role. Supply Storage Account Contributor's GUID or a fully qualified existing custom role ID to reuse a role. |
| `storageQuotaManagerRoleNameOverride` | `''` | Tenant-unique display name for a new role; empty uses the Function App name. Ignored for existing roles. |
| `timerSchedule` | `0 */15 * * * *` | Six-field NCRONTAB schedule in UTC. The form generates frequency, hours, days and minute offset. |
| `infrastructureNetworkingConfig` | `{}` | SHR's independent runtime-storage and app inbound access settings; default private endpoints with public access disabled. |
| `functionAppDelegatedSubnetResourceId` | `''` | Outbound integration subnet, required to reach private or subnet-restricted runtime storage. |
| `privateEndpointSubnetResourceIds` | `{}` | Independent `storage` and `functionApp` subnet IDs; these may share a nondelegated subnet but must be separate from outbound integration. |
| `privateDnsZoneResourceIds` | `{}` | Blob and websites zone IDs; empty values require externally managed DNS. Table is not used. |
| `keyManagementStorageAccounts` | `PlatformManaged` | `PlatformManaged`, `CustomerManaged`, or `CustomerManagedHSM` for runtime storage. |
| `encryptionKeyVaultResourceId` | `''` | Existing Key Vault for runtime storage CMK. |
| `logAnalyticsWorkspaceResourceId` | `''` | Workspace for Application Insights; empty disables monitoring. The form enables monitoring by default. |
| `deployWorkbook` | `true` | Deploy the quota/usage dashboard in the Function App resource group when a workspace is selected. |
| `enableDetailedLogging` | `true` | Emit per-share quota/usage snapshots. Changes, cooldowns, run summaries and errors remain logged when disabled. A workspace is needed to persist logs for workbooks. |
| `privateLinkScopeResourceId` | `''` | Optional existing AMPLS for Application Insights. |
| `tags` | `{}` | SHR-style resource-type tag bags; existing monitored storage accounts are not retagged. |

Outputs are `functionAppName`, `functionAppPrincipalId`, `identityType`,
`storageQuotaManagerRoleDefinitionId`, `managedStorageResourceGroupIds`, `workbookId`, and
`workbookUrl`. Workbook outputs are empty when it is not deployed.

### Deployment Form

**Deployment Basics** selects the deployment subscription, then the **Storage Quota Manager
Resource Group** for the Function App and its supporting resources, followed by its region.
**Storage Quotas** starts with the monitored **Storage Resource Groups**, then configures
quota-management permissions, schedule, and identity. The deployment group and monitored
groups remain independent.

### Connectivity Form

SQM uses the same connectivity flow and output contract as SHR, except SQM omits Table DNS.
The dedicated **Networking** page follows **Infrastructure**, separating network access from
Storage encryption. It starts with **Enable public access** (unchecked) and **Enable virtual
network integration** (checked), followed by **Virtual Network**, **Inbound Access**,
**Outbound Access**, and **Connected Storage Network Access** sections. Binary settings use
checkboxes; scope and Storage access choices use descriptive dropdowns.
Function App public inbound access defaults to Off. When On, select operator subnets under
**Inbound Access** with existing Microsoft.Web
service endpoints or all networks; app private endpoints are disabled without changing outbound
integration or runtime Storage. Storage and app private endpoints have independent subnet and
DNS selections within one shared placement VNet.

One top-level virtual network integration checkbox controls outbound integration. There is no
second outbound toggle. The Virtual Network and Outbound Access sections appear when it is On.
Select one same-region VNet for the delegated outbound subnet
and all app and runtime Storage private endpoints. Service-endpoint allowlists remain
subscription-wide and can include approved sources from other VNets; response transforms do
not eliminate API paging, so incomplete-inventory warnings remain.
When On, runtime Storage offers Public,
Public restricted (service endpoints), or Private (private endpoints). Restricted Storage must
include the outbound subnet with a compatible Storage service endpoint. When Off, Storage is
Public and stale Storage endpoint, DNS, and subnet selections are suppressed. App private
endpoint placement and DNS are also suppressed while integration is Off. Routine app access
guidance is in tooltips and required dropdown validation replaces duplicate empty-selection
messages. IP/CIDR and mixed
advanced policies are configured through parameter files, as in SHR.

Parameter files must use `infrastructureNetworkingConfig` and the `storage`/`functionApp`
private endpoint subnet keys. The previous networking parameter and `sharedResources` key are
not supported; export a new parameter file from the updated Template Spec form.

The form preserves SHR's multi-select label defaults and user-confirmed checkbox defaults.
The published Form View schema rejects these documented/runtime-supported shapes. Schema checks
of an in-memory copy normalized only for those limitations pass; the deployment form retains
its defaults. Static checks do not prove live Portal rendering or deployment acceptance.

## Architecture

### Deployed Resources

| Resource | Purpose |
| --- | --- |
| **Function App** | Windows PowerShell Functions v4 runtime and system-assigned or existing user-assigned identity |
| **App Service Plan** | Caller-owned new or existing plan, scoped independently like SHR |
| **Runtime Storage** | Identity-based Blob host storage; shared key disabled; no Queue or Table endpoint configuration |
| **Timer Function** | `storage-quota-manager`, with embedded script, host configuration, and `%TimerSchedule%` trigger |
| **Optional CMK / Private Endpoints / Monitoring** | Same shared modules and sequencing as SHR |
| **Custom Role (Default)** | Four explicit storage management actions, available only on the target RGs |
| **Role Assignments** | Selected role assigned to the app identity separately on each target storage RG |

The entry template composes SHR's shared naming, networking, CMK, hosting-plan, Function App,
RBAC, and native function-code modules. It does not duplicate infrastructure orchestration.
Quota operations use only the cloud's ARM endpoint; private runtime storage still requires
outbound VNet integration and DNS. App inbound access is independently configurable.
The Blob Data Owner runtime role follows SHR; there is no quota-specific Table Data Contributor
role because SQM has no table-based operation state. Unlike SHR, SQM disables Table host settings
and private endpoints and does not request Table DNS. The timer uses Blob Storage for host
coordination. SHR's replacement workbook and session-host
configuration are not part of quota management. Sharing an existing plan avoids creating another
plan, but operators must verify available capacity, Windows compatibility, region and SKU.

### Multiple Resource Groups

Use one SQM deployment per operational boundary and an explicit `storageResourceGroupIds`
allowlist, not subscription-wide discovery or subscription-wide Contributor. Targets can span
subscriptions in the same tenant/cloud; the controller's hosting resource group is independent.
For example, the array value in an exported parameter file is:

```json
{
  "storageResourceGroupIds": {
    "value": [
      "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-finance-storage",
      "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-hr-storage"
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

### Quota-Management Role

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

## Air-Gapped Deployment

Transfer the generated ARM template and Portal form, or the Bicep source, shared modules and
`functions/run.ps1` if compiling inside the enclave. Function code is embedded during compilation;
deployment does not fetch a GitHub runbook URI or download Az modules at runtime. Use Template
Specs or PowerShell, not Blue Button. Verify Functions v4, PowerShell worker, App Service SKU,
identity, ARM Storage API and DNS availability with the target environment support team.
Offline tests do not prove enclave readiness.

## Function Logic

The function runs on its configured schedule and applies the following
quota scaling logic to supported SMB shares in every target storage resource group. All capacity
values below are GiB (the older descriptions used "GB" for the same binary units).
Thresholds and increments are unchanged:

| Current Quota | Remaining Capacity | Action | New Quota |
| --- | --- | --- | --- |
| Any | 0 GiB used | None | Unchanged |
| < 500 GiB | < 50 GiB remaining | Increase | Quota + 100 GiB |
| < 500 GiB | > 200 GiB remaining | Decrease, if allowed | Quota - 100 GiB |
| >= 500 GiB | < 500 GiB remaining | Increase | Quota + 500 GiB |
| >= 500 GiB | > 1,000 GiB remaining | Decrease, if allowed | Quota - 500 GiB |
| Any | Between thresholds, including equality | None | Unchanged |

### Supported accounts and limits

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

### Decreases, performance preservation, and failure handling

- The service's `nextAllowedQuotaDowngradeTime`, when returned, is authoritative for
  decreases, including cooldowns triggered by **increases**. Provisioned v2 documentation
  requires 24 hours after the last increase. The existing local policy of at most one
  decrease per 24 hours is retained using `sqmLastDecreased`, even after a service cooldown
  expires. Either active deadline blocks shrinkage, not growth.
- Decreases cannot go below the account/billing minimum or `ceil(used GiB) + 1`.
  Existing share metadata is merged when recording the decrease, rather than replaced.
  Malformed cooldown timestamps now fail closed instead of allowing an unsafe decrease.
- PATCH sends only `shareQuota` and, on decrease, merged metadata. It omits independently
  provisioned IOPS/bandwidth, access tier, bursting settings, and all other properties.
  It does not apply the portal's recommended-performance formulas. The returned quota
  and v2 IOPS/bandwidth are checked before logging a confirmed update.
- Missing/invalid quota, usage, v2 performance, service limits, or update responses fail
  the invocation, not silently convert to zero or report a successful update. REST failures stop
  processing that group and preserve the original service error; remaining target groups are
  still checked. Earlier confirmed updates aren't rolled back if a later share fails.
- Usage statistics are approximate. Concurrent changes, account capacity, performance
  constraints, and cloud-specific restrictions may still cause Azure to reject a PATCH.
  Such errors fail the invocation explicitly; the function does not lower performance to make
  a capacity change fit. Provisioned v1 performance remains coupled to capacity by Azure.

Authoritative references (reviewed for this implementation):
[stable 2024-01-01 file schema](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/storage/resource-manager/Microsoft.Storage/Storage/stable/2024-01-01/file.json),
[SKU schema](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/storage/resource-manager/Microsoft.Storage/Storage/stable/2024-01-01/common.json),
[scale targets](https://learn.microsoft.com/azure/storage/files/storage-files-scale-targets),
[billing](https://learn.microsoft.com/azure/storage/files/understanding-billing), and
[modifying shares](https://learn.microsoft.com/azure/storage/files/modify-file-share).

Offline regression coverage: `Invoke-Pester -Path tests\StorageQuotaManager.Tests.ps1`.
Before production use, validate target-cloud API/SKU/region support and live grow/shrink,
post-increase cooldown, account-limit errors, metadata retention, and unchanged v2 performance
in an isolated account. Mocked tests do not establish service acceptance or air-gap support.

### Authentication

The function requests an ARM bearer token from App Service's local `IDENTITY_ENDPOINT` with
`IDENTITY_HEADER`, selecting `UserAssignedIdentityClientId` when configured by the shared
infrastructure module. It reads `StorageResourceGroupIds` (a JSON array), `EnableDetailedLogging`,
and `ResourceManagerUri` from app settings. The array is validated before token/storage requests.
No Az modules, credentials or stored secrets are required.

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

## Security

| Control | Implementation |
| --- | --- |
| **Authentication** | System-assigned or same-region user-assigned managed identity; no stored credentials |
| **Authorization** | Default four-action custom role, or selected existing role, assigned separately to each allowed storage RG |
| **Scope** | Quota operations use ARM only; Functions host coordination uses runtime Blob storage |
| **Network** | Private runtime storage and app endpoints by default; independent public/firewall options match SHR |
| **Secrets** | Identity-based runtime storage, shared key disabled; resource identifiers are app settings |

## Troubleshooting

### Function not executing

- Verify the Function App is running and `storage-quota-manager` exists with a timer trigger.
- Confirm `TimerSchedule` is a valid six-field NCRONTAB expression; schedules use UTC.
- Check runtime Blob DNS and outbound connectivity from the integration subnet.
- Verify Blob Data Owner on runtime storage and allow time for RBAC propagation.

### Quota not increasing

1. **Permissions** — verify the managed identity has Storage Account Contributor on the storage resource group
  using `Get-AzRoleAssignment -ObjectId '<functionAppPrincipalId deployment output>'`.
2. **Threshold** — confirm shares have enough usage to trigger the logic (< 50 GB or < 500 GB remaining).
3. **App Settings** - check `ResourceGroupName`, `SubscriptionId`, and `ResourceManagerUri` in the Function App configuration.
4. **Limits / compatibility** — inspect explicit share/account-limit messages or failed API calls.
   Verify cloud API/SKU availability and v2 service usage responses. Do not retry with an older
   API that omits v2 fields or silently change performance provisioning.

### Authentication errors in invocation logs

- Confirm the configured managed identity is attached to the Function App and matches `functionAppPrincipalId`.
- Re-run the role assignment module or manually assign Storage Account Contributor.

### Storage accounts not found

- Verify `storageResourceGroupId` is the correct full resource ID (including subscription).
- Confirm the storage accounts exist in that resource group.

## Limitations

- Monitors supported SMB shares in the specified resource group — no per-share exclusions
- Single resource group per deployment (deploy multiple instances for multiple groups)
- Capacity only; v2 IOPS/throughput auto-scaling and top-level `Microsoft.FileShares` resources are not supported
- Portal frequency choices are 15, 30, and 60 minutes; Bicep accepts custom NCRONTAB schedules
- Invocation timeout is 10 minutes, matching SHR; validate execution duration for large groups
- Quota logic cannot read file content; runtime host coordination uses separate storage

## Related Documentation

- [Azure Functions PowerShell](https://learn.microsoft.com/azure/azure-functions/functions-reference-powershell)
- [Azure Files Premium Tier](https://learn.microsoft.com/azure/storage/files/storage-files-planning#premium-tier)
- [FSLogix Profile Containers](https://learn.microsoft.com/fslogix/profile-container-configuration-reference)
- [Azure Managed Identities](https://learn.microsoft.com/azure/active-directory/managed-identities-azure-resources/overview)
