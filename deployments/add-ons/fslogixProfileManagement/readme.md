# FSLogix Profile Management Add-On

## Purpose

This optional add-on runs a timer-triggered PowerShell Function App to remove expired FSLogix profiles from Azure Files. The deployed entry point is [scripts/run.ps1](scripts/run.ps1). It uses managed identity and HTTPS FileREST requests, not SMB mounts or a temporary VM.

The [template](main.bicep) accepts explicit `storageTargets`: one existing storage account resource ID and a nonempty list of exact share names per account. Multiple accounts and subscriptions in the same tenant/cloud are supported. The function validates **all targets before authentication, inventory, or deletion**. It reads each approved account directly; there is no subscription-wide account discovery, wildcard, or default share.

### Shared service or host-pool specific?

Use this as a **shared service per cloud, tenant, network trust boundary, and operations owner**, not necessarily per host pool. It has no host-pool dependency. One deployment has **one retention policy, schedule, and identity** for all approved targets. Separate deployments are appropriate for different policies, maintenance windows, connectivity, or ownership. Never run overlapping active cleanup deployments against the same share. This remains timestamp-based cleanup, not session-aware cleanup.

For example, the ARM parameter shape is:

```json
"storageTargets": {
  "value": [
    {
      "storageAccountResourceId": "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/profiles-a/providers/Microsoft.Storage/storageAccounts/profilesa",
      "fileShareNames": ["profile-containers", "archive-profiles"]
    },
    {
      "storageAccountResourceId": "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/profiles-b/providers/Microsoft.Storage/storageAccounts/profilesb",
      "fileShareNames": ["custom-profiles"]
    }
  ]
}
```

In the Portal **Cleanup Targets** grid, enter one account per row and comma-separated share names without spaces. The Portal permits up to 100 account rows; parameter-file deployments remain subject to Azure deployment/resource limits. Duplicate account rows are rejected; duplicate share names within one row are processed once. Share names must use 3-63 lowercase letters, numbers, or single hyphens, beginning and ending with a letter or number.

## Configuration and Permissions

The Portal Tags control and `tags` parameter use objects keyed by Azure resource
type. Each managed resource receives only its corresponding tag bag; resource
group tags use `Microsoft.Resources/resourceGroups`. These tags do not retag the
existing profile storage accounts selected for cleanup.

| Function App setting | Purpose |
| --- | --- |
| `StorageTargets` | Required JSON array serialized from `storageTargets`, with exactly `storageAccountResourceId` and `fileShareNames` per entry. No legacy fallback. |
| `DeleteOlderThanDays` | Integer from 1 through 2555; default `60`. Applies to every target in this deployment. |
| `Cloud` | Deployment supplies `environment().name`. The script maps `AzureCloud`, `AzureUSGovernment`, and `USSEC` to Resource Manager and Graph endpoints. Other clouds have no configured script endpoint. |
| `ResourceManagerUrl` | Supplied by the template, but the current script derives its endpoint from `Cloud` rather than reading this setting. |
| `WEBSITE_TIME_ZONE` | Supplied by the template's `timeZone` parameter; default `UTC`. Controls the timer's time zone on the Windows Function App. |
| `IDENTITY_ENDPOINT`, `IDENTITY_HEADER` | Host-provided managed identity settings; do not configure or log these values manually. |

The solution enables the Function App's **system-assigned managed identity** and assigns **Reader on each approved storage account** for account/share metadata and **Storage File Data Privileged Contributor on each approved existing share** for FileREST data operations. It does not create target accounts/shares or change their networking. The deployment operator needs resource deployment and role-assignment permissions in every target scope; the runtime identity does not need subscription-wide roles. These privileged file-data permissions bypass file/directory ACLs and permit deletion; review every target carefully. See [Microsoft's OAuth over REST guidance](https://learn.microsoft.com/en-us/azure/storage/files/authorize-oauth-rest).

User-assigned identity selection and VM/IMDS authentication are not supported by the script. The separate user-assigned identity used for runtime Storage CMK is not used by cleanup. Role-assignment deployment completion does not prove RBAC propagation; verify effective permissions and connectivity before enabling the timer.

The Storage token audience is `https://storage.azure.com/`. Resource Manager and Microsoft Graph tokens are requested separately and cached by audience. There is no deployed `GraphResourceUrl` parameter or script override; verify the `Cloud` mapping before use in another cloud or a US DoD tenant.

The host needs HTTPS connectivity to Resource Manager, Azure Files, and, for display-name enrichment, Microsoft Graph. Private storage endpoints require appropriate DNS, routing, and firewall configuration.

For private Function App networking, the portal's outbound subnet dropdown includes only subnets delegated to `Microsoft.Web/serverFarms`. It checks every delegation, ignores service-name casing, and excludes subnets with no delegations.

### Naming, networking, and encryption

The entry uses SQM/SHR's `namingConvention`, `identifier`, and `namingResourceTypeCodes` with the `fpm` purpose. Empty name overrides generate valid shared-convention names. `generatedNames` reports resolved names. Complete overrides are available for the Function App, runtime Storage, storage encryption identity, App Service plan, Application Insights, and new encryption vault; existing plan/vault IDs take precedence over their name overrides.

| Input | Ownership and behavior |
| --- | --- |
| `infrastructureNetworkingConfig` | Independent `storage` and `functionApp` policies, matching SQM. Each supports `publicNetworkAccess` (`Disabled`, `EnabledWithRestrictions`, `Enabled`), `privateEndpoint`, `permittedIPs`, and `serviceEndpointSubnetResourceIds`. Omitted fields default to private endpoints/public access disabled. |
| `keyVaultNetworkingConfig` | Same service policy for a **new** encryption vault only. Ignored for an adopted vault. |
| `privateEndpointSubnetResourceIds` | Explicit `storage`, `functionApp`, and `keyVault` placement. Each selected endpoint requires its own supplied slot; slots may intentionally reference one nondelegated subnet. No outbound-subnet fallback. |
| `functionAppDelegatedSubnetResourceId` | Independent existing outbound integration subnet delegated to `Microsoft.Web/serverFarms`. Required for private/subnet-restricted runtime Storage; must differ from selected endpoint subnets. |
| `privateDnsZoneResourceIds` | Optional existing `blob`, `websites`, and `vault` zones. An omitted selected zone requires working approved external DNS. Link appropriate zones to client/integration VNets. |
| `encryptionKeyVaultResourceId` | Empty creates a dedicated Premium encryption vault. Nonempty adopts an existing Premium, RBAC-enabled vault and creates solution keys/identity permissions without changing vault settings, firewall, endpoints, or DNS. |

Runtime Storage retains HSM-backed customer-managed encryption; this change does not add a platform-managed downgrade. A reused vault must have soft delete and purge protection, support RSA-HSM keys, permit deployment key creation and managed-identity key access, and have working connectivity/approved trusted-service access for Storage CMK. The supplied ID can be in another resource group/subscription in the same tenant/cloud; the operator needs the appropriate key-management/RBAC permissions there. These are prerequisites, not properties that adoption repairs.

In restricted mode, supply explicit IP/subnet allowlists. Runtime Storage without a private endpoint must explicitly allow the outbound integration subnet. Existing subnets need the appropriate preconfigured service endpoints (`Microsoft.Storage`, `Microsoft.Web`, or `Microsoft.KeyVault`); deployment does not modify them. Function inbound Microsoft.Web subnet restrictions cannot be combined with a Function private endpoint. Outbound integration alone grants no inbound or storage authorization.

**Target storage networking is separate.** Its owner must authorize the Function's outbound path and provide appropriate Azure Files private DNS/routing or service-endpoint firewall rules on every target account. Allowing only session hosts or the trusted Azure services exception is not a substitute. Managed identity does not bypass firewalls. This add-on configures networking only for its owned runtime infrastructure.

Monitoring is optional through `logAnalyticsWorkspaceResourceId`; supply `privateLinkScopeResourceId` for private Azure Monitor connectivity. Without a scope, enabled Application Insights uses public ingestion/query endpoints. The [workbook](workbook/fslogix-profile-management.workbook) remains a separate import, not a deployed resource. Its per-share inventory and event deduplication use `ShareUri`, distinguishing identically named shares in different accounts.

### Breaking parameter migration

Deploy the updated template, form, and script together. **Pause the existing timer first**, review the deployment what-if, and validate disposable targets before restoring scheduled deletion.

| Removed/renamed input | Replacement |
| --- | --- |
| `subscriptionIds`, `fileShareName` | Explicit `storageTargets`; enumerate every approved account/share. No automatic migration or default `profilecontainers` target. |
| `resourceGroupName` | `functionAppResourceGroupName` |
| `functionAppName`, `storageAccountName`, `userAssignedIdentityName` | `functionAppNameOverride`, `storageAccountNameOverride`, `storageEncryptionIdentityNameOverride` |
| `applicationInsightsName`, `appServicePlanName`, `keyVaultName` | Corresponding `*NameOverride` parameters |
| `appServicePlanResourceId` | `existingAppServicePlanResourceId` |
| `endpointType` | Independent `infrastructureNetworkingConfig` and `keyVaultNetworkingConfig` policies; no implicit two-subnet allowlists |
| `subnetResourceId` | Explicit `privateEndpointSubnetResourceIds` slots and/or approved service-endpoint allowlists |
| `azureBlobPrivateDnsZoneResourceId`, `azureFunctionAppPrivateDnsZoneResourceId`, `azureKeyVaultPrivateDnsZoneResourceId` | `privateDnsZoneResourceIds.blob`, `.websites`, `.vault` |

Preserve existing infrastructure names through overrides when doing an in-place migration. Otherwise generated names create new resources rather than rename/adopt old ones. Private endpoint/NIC naming now follows the shared framework; inspect replacement and duplicate endpoint/DNS implications before deployment. An encryption-vault name override configures a managed vault; use its full `encryptionKeyVaultResourceId` to adopt one without modifying it.

**Incremental deployment does not remove legacy resources or permissions.** Explicitly audit and remove the old cleanup identity's subscription-wide Reader and Storage File Data Privileged Contributor assignments after validating scoped replacements. Also retire obsolete Function Apps/timers, endpoints, identities, or vault permissions through the approved operator process. Do not leave an old timer running beside the replacement.

### Entra Display-Name Enrichment

Grant the Function App's system-assigned identity the Microsoft Graph **`User.Read.All` application permission** with administrator consent. This is an Entra application permission, not an Azure RBAC role, and the template does **not** grant it automatically.

- The script extracts a SID from the top-level profile folder name, supporting SID-first and username-first folder names.
- Entra `S-1-12-1-...` SIDs are converted to an object GUID and queried through Microsoft Graph.
- Other SIDs are matched against users' `onPremisesSecurityIdentifier`. This requires the user's AD SID to be synchronized into Entra; local-only, deleted, or otherwise unsynchronized users might not resolve.
- Results are cached by SID for the execution. The original SID is always retained when present.
- Lookup statuses are `Resolved`, `NoSid`, `NotFound`, or `Failed`. Permission, network, malformed-response, or ambiguous-match failures emit a `UserLookupFailed` record and do **not** prevent cleanup.
- Display names are descriptive metadata, not unique identifiers or deletion criteria. User lookup happens only for approved deletions; `-WhatIf` does not query Graph.

## Discovery, Schedule, and Deletion

- Set the six-field Functions NCRONTAB expression through the Portal's **Cron schedule** field or the template's `schedule` parameter. The schedule is deployed into the timer binding, not a `CronTimerSchedule` app setting. Azure Functions validates the timer expression.
- Reads each explicitly approved account and paginates its share metadata. Only exact names in that account's `fileShareNames` are eligible, using the account's advertised file endpoint.
- Accounts without an Azure Files endpoint or any selected shares are logged as `AccountSkipped`. A missing selected share in an account with other matches emits `ShareSkipped`; matching shares still run.
- No share is selected implicitly: `profile-containers`, legacy `profilecontainers`, Office `office-containers`, and custom shares require explicit approval. Naming an Office share intentionally authorizes cleanup there; this is not the Azure Files backup enrollment policy.
- By default, runs **daily at 21:00 UTC** (`0 0 21 * * *`). Select `timeZone` through the Portal or template to use UTC, Eastern, Central, Mountain, or Pacific Windows time zones. There is no first-week or first-Tuesday guard in the script; a manual invocation runs cleanup regardless of the date.
- Uses the newer of each disk's `LastAccessTime` and `LastWriteTime`. Expiration must be strictly earlier than execution time minus `DeleteOlderThanDays`. Missing or invalid timestamps stop execution.
- Treats each top-level directory as one profile. It deletes that directory and **all contents** only when at least one qualifying `.vhd`/`.vhdx` exists recursively and every qualifying disk is expired. Directories without qualifying disks are retained.
- `Merge.vhdx` and `RW.vhdx` do not determine expiration, but are deleted along with other contents of an expired profile folder. Expired qualifying disks at the share root are deleted individually; the share root is never removed.
- Deletes profile disks first, then other files, then nested directories deepest first, and finally the profile folder. Open handles and leases are not forcibly broken.
- A FileREST **HTTP 403 Forbidden** during listing or deletion emits an `AccountSkipped` event with `Level = Error`, the original error message, and the current subscription/account/share/profile context. The script skips the rest of that storage account and continues with the next account, including subsequent subscriptions. This also applies to `-WhatIf` inventory. The skipped account does not emit `ShareCleanupCompleted`; a later `RunCompleted` means processing finished, not that every account was cleaned.
- FileREST **HTTP 409** with `x-ms-error-code` equal to **`SharingViolation`** or **`DirectoryNotEmpty`** emits `ProfileSkipped` with `Level = Warning` and continues to the next profile in the same share. Root-level disks are skipped individually. The event includes the failed path/item type and profile context; its message records the error code, operation, request ID when supplied, and original error. Cleanup does not force-close SMB handles, break leases, retry conflicts, or delete newly discovered contents. The skipped profile does not emit `ProfileDeleted`, and its remaining contents are left untouched. This also applies to profile inventory in `-WhatIf`.
- No storage firewall changes or additional permissions are required for this handling. Resource Manager discovery failures, managed-identity token failures, unrecognized HTTP conflicts, other HTTP statuses, and non-HTTP cleanup failures still emit `RunFailed` and stop execution. A share-root listing failure has no individual profile to skip and still stops execution unless it is a 403. Deletion is not transactional; successful deletions before any failure are not rolled back. `ShareCleanupCompleted` and `RunCompleted` indicate processing finished; inspect both `AccountSkipped` and `ProfileSkipped` for incomplete cleanup.

From the add-on directory, preview with `.\scripts\run.ps1 -WhatIf` at any time. Preview still authenticates and inventories shares, but does not delete data, query Graph, or emit successful deletion events. It requires the Function App managed-identity environment; a local terminal without that environment cannot authenticate. `-WhatIf` applies only to that invocation; it does not change or disable the deployed timer.

**Run while users are signed out.** Inventory and deletion are not atomic. Maintain backups, validate timestamp behavior against actual FSLogix usage, and test against disposable shares before enabling scheduled deletion.

## Structured Logs and Reporting

Each script event is a single compressed JSON record sent through PowerShell's Information stream for Azure Functions/Application Insights. Helper return values do not contain log messages.

Records have the same base fields: `SchemaVersion`, `TimestampUtc`, `RunId`, `EventType`, `Level`, `SubscriptionId`, `StorageAccount`, `ShareName`, `ShareUri`, `ProfileFolder`, `Path`, `ItemType`, `UserSid`, `UserDisplayName`, `UserId`, `UserLookupStatus`, and `Message`. Fields not applicable to an event are null. `Level` is a JSON field; it does not change the Information stream's telemetry severity.

Deletion events are emitted **after** successful API requests: `DiskDeleted`, `FileDeleted`, `DirectoryDeleted`, and `ProfileDeleted`. Count `ProfileDeleted` for completed profile-folder removals; root-level disks instead generate `DiskDeleted`. All events for an execution share a `RunId`.

Example Application Insights query:

```kusto
traces
| where timestamp > ago(90d)
| extend Record = parse_json(message)
| where Record.SchemaVersion == 1 and Record.EventType == "ProfileDeleted"
| project timestamp,
    SubscriptionId = tostring(Record.SubscriptionId),
    StorageAccount = tostring(Record.StorageAccount),
    Folder = tostring(Record.ProfileFolder),
    UserSid = tostring(Record.UserSid),
    DisplayName = tostring(Record.UserDisplayName),
    LookupStatus = tostring(Record.UserLookupStatus),
    RunId = tostring(Record.RunId)
| order by timestamp desc
```

For workspace queries, use `AppTraces`, `TimeGenerated`, and `Message` instead of `traces`, `timestamp`, and `message`. Query results can be exported through PowerShell with `Invoke-AzOperationalInsightsQuery` and `Export-Csv`.

Preserve Information-level logs, configure appropriate retention, and exclude audit traces from sampling for meaningful counts. Folder names, SIDs, and display names can identify people; restrict log access and retention accordingly. Application Insights is operational telemetry, not a guaranteed deletion ledger or a backup of deleted profile data.

### Storage Usage and Recovery Workbook

Import [the workbook](workbook/fslogix-profile-management.workbook) through **Azure Monitor > Workbooks > New > Edit > Advanced Editor**, paste its JSON, apply, and save. Select the cleanup Function App's **Application Insights** resource (not the Log Analytics workspace) and a reporting period covering a scheduled run. The default is 90 days. Readers need query access to that resource and its backing workspace. The workbook is imported separately; the deployment does not create it.

The Application Insights picker uses Azure Resource Graph to discover components across accessible subscriptions in the current tenant, rather than relying on resources already attached to the workbook. If the picker is empty, verify the portal tenant and read permissions on the component's subscription or resource group. After updating this workbook file, replace the saved workbook's JSON in **Edit > Advanced Editor**, apply, and save; saved workbooks do not automatically reload changes from this repository.

The workbook includes cleaned profile folders, deleted root disks, logical GiB recovered, remaining profiles and storage, eligible cleanup opportunity, daily trends, latest per-share scan freshness/coverage, run health, largest observed profiles, deletion history, structured errors/warnings, and separate Function host exceptions. A completed run with skipped accounts/profiles is not considered an issue-free run. Largest-profile observations are pre-cleanup history and may include subsequently deleted profiles.

New telemetry adds:

| Event | Metrics |
| --- | --- |
| `ProfileInventoried` | `SizeBytes`, `Eligible`, `Preview`; one record per qualifying profile folder or root disk, including retained profiles and previews. |
| `DiskDeleted`, `FileDeleted` | `SizeBytes` from the listing, emitted only after successful deletion. Sum these events for recovered logical bytes, including partial cleanups. |
| `ProfileDeleted` | `SizeBytes` for all inventoried files in the removed folder; descriptive only, not added again to recovered bytes. |
| `ShareInventoryCompleted` | `InventoryComplete`, `ProfileCountBefore`, `ProfileCountAfter`, `TotalBytesBefore`, `TotalBytesAfter`, `EligibleProfiles`, `EligibleBytes`, `DeletedProfiles`, `DeletedBytes`, `Preview`. |

Profile totals count top-level folders with at least one qualifying disk plus individual qualifying root disks; empty/excluded-only folders are not counted as profiles. Total storage includes **all** enumerated files, including ancillary files and files outside qualifying profiles. File listings must contain a nonnegative `Content-Length`; missing/invalid lengths emit `RunFailed` and stop rather than inventing a size.

Snapshot "after" values subtract observed successful deletions from the scan inventory; they are not a second live scan. A profile listing conflict marks the snapshot incomplete; a 403 or fatal error produces no completed snapshot. The workbook selects the latest attempted run per share, excludes missing/incomplete snapshots from totals, and exposes coverage. All inventories remain subject to concurrent writes and the selected log retention/time range.

Sizes are **logical file lengths**, not physical allocated storage, provisioned share quota, snapshots, or billing savings. Use Azure Files capacity metrics for actual service-reported usage; deleted VHDX lengths can differ substantially from physically recovered space. Deploy the updated function code before expecting inventory/size data. Historical deletion events without `SizeBytes` leave recovery unknown, and historical runs without inventory produce no inventory totals. Preserve unsampled Information logs; the workbook deduplicates identical emitted event identities but cannot reconstruct lost telemetry.

## Validation

Run the [mocked regression tests](../../../tests/FSLogix.ProfileManagement.Tests.ps1) from the repository root using Pester 5.7.1:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path .\tests\FSLogix.ProfileManagement*.Tests.ps1 -Output Detailed
Invoke-Pester -Path .\tests\TemplateSpecs.Tests.ps1 -Output Detailed
```

Tests exercise the real script functions and entry-point orchestration with mocked HTTP requests, plus executable local Bicep naming/networking vectors and Portal output evaluation. Coverage includes explicit multi-account/share targeting, configuration validation before requests, scoped RBAC, expiration boundaries and invalid timestamps, recursive eligibility and deletion ordering, pagination, malformed listings, previews, inventory totals, FileREST 403 continuation, recognized 409 profile conflicts and partial deletion, fatal failures, and best-effort Graph enrichment. They do not access Azure, Microsoft Graph, or real profiles.

Before enabling scheduled deletion, maintain verified profile backups and validate against disposable shares:

- Confirm only explicitly approved shares are inventoried/cleaned across the selected accounts/subscriptions; unselected accounts and neighboring shares must remain untouched.
- Preview recent and expired profiles, mixed-age disks, excluded-only folders, and root-level disks; confirm that no data is deleted.
- Render all affected Portal steps, including target-grid add/remove, naming overrides, independent network modes, cold-load API controls, and new/reused vault transitions. Verify output types and exact `StorageTargets` serialization.
- Deploy to disposable resources and verify share-scoped FileREST permissions, cross-subscription metadata access, CMK key creation/access in new/adopted vaults, RBAC propagation, DNS/routing, and target firewalls. Confirm adoption does not modify existing resources.
- Verify timestamp behavior after representative FSLogix sign-in/sign-out activity, then compare a controlled cleanup with its deletion and inventory records.
- Exercise locked profiles and access-denied accounts; confirm continuation and distinguish partial cleanup from completed profile removal.
- Confirm the configured schedule and time zone in the Function host, and verify workbook queries against actual telemetry.

Offline tests do not establish deployment acceptance, timestamp behavior, or recovery of deleted profiles. See the [contribution and validation guide](../../../CONTRIBUTING.md), [add-on deployment guide](../../../docs/add-ons.md), and [quick start](../../../docs/quick-start.md).
