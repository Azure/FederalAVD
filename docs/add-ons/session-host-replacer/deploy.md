[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Deploy Session Host Replacer

## Deploy

### First deployment: Template Spec form

Publish the add-on Template Spec from the repository root, then deploy it from **Template Specs** in Azure Portal:

```powershell
.\tools\New-TemplateSpecs.ps1 `
    -ResourceGroupName '<template-spec-resource-group>' `
    -Location '<template-spec-location>' `
    -createCustomImage $false `
    -createImageManagement $false `
    -createHostPool $false `
    -CreateAddOns $true
```

Select **AVD Session Host Replacer**, choose **Deploy**, complete the form, and create the deployment. After submission, download and retain the exported parameter file. The form covers identity, host pool, session hosts, networking, infrastructure, and monitoring choices.

### Subsequent deployments: PowerShell

Use the exported parameter file for repeat deployments. Run from the repository root in PowerShell 7.4 or later **on your workstation**:

```powershell
New-AzResourceGroupDeployment `
    -ResourceGroupName '<operations-resource-group>' `
    -TemplateSpecId '<template-spec-version-resource-id>' `
    -TemplateParameterFile '<exported-parameters.json>'
```

Review [redeployment and upgrade guidance](deploy.md#upgrading-an-existing-deployment) before changing code, bindings, or parameter contracts.

### Deploy to Azure buttons

[![Deploy to Azure](../../images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2FuiFormDefinition.json) [![Deploy to Azure Government](../../images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2FuiFormDefinition.json)

Blue Button is unavailable in Secret and Top Secret. Use Template Specs or PowerShell in those clouds.

## After deploying

### Confirm first execution

Check the Function App is running, both timer functions are enabled, and the first scheduled invocation can reach ARM and runtime Blob/Table Storage. If monitoring is configured, use the workbook's timer and cycle views; see the [logging guide](monitor.md#workbook-and-dashboard). For a stopped or failed operation, use the [operator guide](troubleshoot.md#1-find-the-blocker-before-changing-anything).

### Graph permissions for a system-assigned identity

Prefer a user-assigned identity granted before deployment. For a system-assigned identity, keep initiation held until the required Graph permissions are effective; follow the [permission propagation procedure](deploy.md#wait-for-system-assigned-identity-permissions). Restarting the app does not guarantee new permissions apply.

### Tag hosts for automation

Hosts must opt in unless `includePreExistingSessionHosts` is enabled. For manual opt-in, merge the required tags:

```powershell
Update-AzTag -ResourceId '<session-host-vm-resource-id>' -Operation Merge -Tag @{
    IncludeInAutoReplace = 'true'
    AutoReplaceDeployTimestamp = (Get-Date).ToString('o')
}
```

Use the names and values from the [tag reference](reference.md#session-host-tags). Do not remove drain, recovery, or administrator-owned exclusions to force a rollout.

## Deploying Session Host Replacer Updates

For first-deployment prerequisites, permissions and parameters, see [README.md](README.md).
The [canonical replacement flow](how-it-works.md) owns lifecycle behavior.

For Private / Restricted public / Custom infrastructure choices, typed parameter migration,
and operator SCM/code access requirements, see
[network requirements](plan.md#function-app-and-operator-network-access).
Runtime Storage sources, operator app/SCM sources, shared private endpoint placement, and outbound
VNet integration are separate choices; Portal sign-in does not bypass network restrictions.

## Grant Graph API Permissions to Managed Identity

Managed identities need Microsoft Graph **application permissions** (app roles), not delegated
permissions. Use `Device.ReadWrite.All` for Entra device cleanup. Add
`DeviceManagementManagedDevices.ReadWrite.All` only when Intune cleanup is enabled and Intune is
available in the target environment.

Prefer a user-assigned identity so permissions can be granted before deployment. For a
system-assigned identity, grant permissions after deployment and follow the propagation procedure
below before allowing new replacement initiation.

### Grant permissions

Get the managed identity object ID. For a user-assigned identity:

```powershell
$uai = Get-AzUserAssignedIdentity -ResourceGroupName '<resource-group>' -Name '<identity-name>'
$objectId = $uai.PrincipalId
```

For a system-assigned identity, after deployment:

```powershell
$functionApp = Get-AzWebApp -ResourceGroupName '<resource-group>' -Name '<function-app-name>'
$objectId = $functionApp.Identity.PrincipalId
```

Connect to the correct Microsoft Graph environment. The permission helper intentionally does not
select an environment, connect, or disconnect; it uses the already-authorized context.

```powershell
$requiredScopes = @(
  'Application.Read.All'
  'AppRoleAssignment.ReadWrite.All'
)

# Commercial Azure
Connect-MgGraph -Environment Global -Scopes $requiredScopes

# Azure Government GCC High - use instead of Global
# Connect-MgGraph -Environment USGov -Scopes $requiredScopes

# Azure Government DoD - use instead of Global
# Connect-MgGraph -Environment USGovDoD -Scopes $requiredScopes
```

For Azure Government Secret and Top Secret, use the Graph environment instructions available
inside the authorized environment or from its support team. Do not infer or publish restricted
Graph environment names or endpoints. The connected operator must be authorized to grant Graph
application roles, for example through Privileged Role Administrator or Global Administrator.
Verify the active context and required scopes before changing permissions:

```powershell
Get-MgContext | Select-Object Account, TenantId, Environment, Scopes
```

Run the repository helper from the repository root. It discovers app-role IDs in the active
environment, grants only missing permissions, verifies the result, and preserves unrelated Graph
permissions:

```powershell
# Entra cleanup only
.\deployments\add-ons\sessionHostReplacer\tools\Set-GraphPermissions.ps1 `
  -ManagedIdentityObjectId $objectId `
  -DeviceCleanupTarget Entra

# Entra and Intune cleanup; use only where Intune is available and enabled
.\deployments\add-ons\sessionHostReplacer\tools\Set-GraphPermissions.ps1 `
  -ManagedIdentityObjectId $objectId `
  -DeviceCleanupTarget Entra, Intune
```

The operator context must include `Application.Read.All` and
`AppRoleAssignment.ReadWrite.All`. The helper fails without an active context or when required
scopes are missing. It does not disconnect the context.

### Wait for system-assigned identity permissions

Managed identity tokens are cached by Azure for about 24 hours and can't be force-refreshed
([Microsoft documentation](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/managed-identity-best-practice-recommendations#limitation-of-using-managed-identities-for-authorization)).
Prefer a user-assigned identity granted before deployment. With a system-assigned identity: grant
the permissions, keep `initiationEnabled=false`, allow up to 24 hours, confirm a Graph read succeeds
in the logs, then set `initiationEnabled=true`. Restarting the app doesn't guarantee new
permissions apply.

The function calls its managed identity endpoint when it needs a token; the code shows no separate
in-process Graph token cache (`deployments/add-ons/sessionHostReplacer/functions/Modules/SessionHostReplacer/SessionHostReplacer.Core.psm1:201-220`).
An app restart therefore is not a way to bypass Azure's managed-identity token cache.

### Manual permission assignment

Use this only if the helper cannot be used. Connect to the authorized Graph environment first and
verify the context as described above:

```powershell
$context = Get-MgContext
if (-not $context) {
  throw 'Connect to the correct Microsoft Graph environment before continuing.'
}

$mi = Get-MgServicePrincipal -ServicePrincipalId $objectId
$graph = Get-MgServicePrincipal `
  -Filter "appId eq '00000003-0000-0000-c000-000000000000'" `
  -Property 'id,appRoles'

$permissions = @('Device.ReadWrite.All')
# Add DeviceManagementManagedDevices.ReadWrite.All only when Intune cleanup is enabled
# and Intune is available in the active environment.
foreach ($permissionName in $permissions) {
  $appRole = $graph.AppRoles | Where-Object {
    $_.Value -eq $permissionName -and
    $_.IsEnabled -and
    $_.AllowedMemberTypes -contains 'Application'
  }
  if (-not $appRole) {
    throw "Application permission '$permissionName' is unavailable in the active environment."
  }
  $bodyParameter = @{
    principalId = $mi.Id
    resourceId  = $graph.Id
    appRoleId   = $appRole.Id
  }
  New-MgServicePrincipalAppRoleAssignment `
    -ServicePrincipalId $mi.Id `
    -BodyParameter $bodyParameter
}
```

`Device.ReadWrite.All` is sufficient for service-principal device deletion. Intune cleanup requires
its own application role and is unavailable in Secret/Top Secret unless confirmed by the target
environment's support team.

## Timer Schedule Guidance

`timerSchedule` controls **new batch authorization**, not deployment, health or cleanup checks.
Approved work continues outside the initiation hours. The schedule is not a hard maintenance-window
boundary and does not terminate running invocations or submitted ARM deployments.

```bicep
timerSchedule: '0 0,30 * * * *'   // Default: :00 and :30 each hour
// '0 0 * * * *'                // Hourly
// '0 0 8-17 * * 1-5'           // Weekday business hours
// '0 15,45 * * * *'            // Stagger initiation across pools
```

The existing time-zone setting applies. Deployment derives `ContinuationTimerSchedule`:

| Mode | Continuation | New batch authorization |
| --- | --- | --- |
| SideBySide | Every five minutes, staggered one minute after the initiation minute offset | 15 minutes, for initial and later batches |
| DeleteFirst | Every minute (`0 * * * * *`) | Five minutes |

For `timerSchedule: '0 3,33 * * * *'`, SideBySide uses
`0 4,9,14,19,24,29,34,39,44,49,54,59 * * * *`. For the default `:00/:30` initiation,
it uses `:01, :06, :11, ... :56`. Offset `:59` wraps to `:00, :05, ... :55`.
All continuation schedules run every hour and day, even when initiation is restricted.

Portal schedules have one Start Minute and its half-hour counterpart. Custom NCRONTAB
schedules use the start of the first minute term (list, range or step); `*` starts at zero.
This determines one fixed five-minute phase, not a separate timer for every initiation time.
Arbitrary custom schedules may therefore coincide with continuation; the conditional lease
still protects ownership. An offset is not a guarantee of invocation ordering or start time.

The 30-minute worker ownership lease and eight-minute execution budget are unchanged.
Authorization permits a new batch to start; the lease controls which invocation may mutate
the operation. Longer authorization does not bypass initiation holds, maintenance expiry,
readiness or capacity checks. Long invocations, a stopped host or a live lease can delay progress.

Upgrade with the complete template so bindings, derived app settings and code agree. Redeploy
after changing `timerSchedule` or replacement mode; manually editing `TimerSchedule` alone does
not recalculate continuation. Existing saved authorizations retain their original expiry;
upgrading does not extend an in-flight authorization or reset an operation.

## Quick Deployment Steps

Template Specs store an ARM template in Azure and use Azure RBAC to share it without SAS tokens
or write access to the source. The SHR Template Spec includes a guided Portal form. Publishing the
spec makes it available for deployment; publishing does not deploy SHR.

From the repository root, publish the add-on Template Spec with the core solution specs disabled:

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName '<template-spec-resource-group>' `
  -Location '<template-spec-location>' `
  -createCustomImage $false `
  -createImageManagement $false `
  -createHostPool $false `
  -CreateAddOns $true
```

Use the complete SHR Bicep or published Template Spec release. A single-file Portal editor upload
cannot safely upgrade the function bindings, shared code and settings together. For a first
deployment, publish with the `New-TemplateSpecs.ps1` command on the README and deploy the form.
For a repeat deployment, use the exported parameter file and the selected complete template.

Preserve deployment-specific parameters, including `initiationEnabled` and `continuationTimeoutHours`.
Follow [verification](deploy.md#verify-deployment) before enabling production initiation.

For first-observed deployment/domain-join failure notifications, separately deploy the
[first-failure alert](monitor.md#deploy-the-first-failure-notification) using an approved
existing Action Group. Upgrading SHR adds diagnostic/credential retry guards, not recipients.
Test the alert route and the new `-AcknowledgeCredentialFix` recovery path in the isolated pilot.

## Brownfield Deployments and Naming

SHR works with existing standard-management host pools regardless of whether they were created
through the Azure portal, Terraform, ARM, Bicep, or another tool. It does not support automated
host pools with Session Host Configuration.

Before deploying, identify the existing host pool, session-host resource group and subnet, and
credentials Key Vault. The deployer needs the required RBAC permissions on the host pool and
session-host resources; see [operator and deployment access](plan.md#operator-rbac-and-access-setup).

Pass the same `namingConvention` and `identifier` used by the host-pool deployment. The Portal
can read `hpNamingConvention` and `hpIdentifier` from host-pool tags and session-host naming
patterns from tags on the hosts resource group. For hosts without those tags, supply naming
patterns that match the existing VM, OS disk, NIC, and availability-set names.

SHR uses the [common Function App naming bundle](../../../deployments/shared/modules/orchestration/naming/README.md#adding-a-function-app-add-on)
with application identifier `${identifier}-shr`. An empty identifier uses the actual host-pool
resource name. With identifier `finance`, region `use`, and illustrative hash `abc123`:

| Resource | Generated name |
| --- | --- |
| Function App | `fa-avd-finance-shr-abc123-use` |
| Runtime storage | `saavdfinanceshrabc123use` |
| Application Insights (when monitoring is enabled) | `appi-avd-finance-shr-use` |
| Storage CMK identity (when CMK is enabled) | `uai-avd-finance-shr-storage-cmk-use` |
| Shared hosting plan | `asp-avd-shr-use` |

The Function App and storage account use a shared six-character hash seeded by the Function App
subscription, owning resource group, full region, and application identifier. The CMK identity
retains its own purpose and region. The VM resource group does not seed infrastructure names.
When generated Storage exceeds 24 characters, the naming bundle shortens its readable identifier
while retaining the hash. If that existing pair has already been created, supply its current names
before redeploying. Storage overrides bypass compaction; the app override is not changed to force a
matching suffix.

Explicit app, Storage, and CMK identity overrides take precedence. `locationAbbreviation` takes
precedence over `vmsLocationAbbreviation`, then the shared region map supplies a default. An
existing App Service plan is adopted only when `existingAppServicePlanResourceId` is supplied;
a matching plan name alone does not adopt it. Coordinate its owner, region, OS, and SKU. The
plan's resource group can be selected independently of the Function App resource group.

For session-host resource names, use the `SHNAME` token. For example, use `vm-SHNAME` for
`vm-avdvm-001`, `SHNAME-osdisk` for OS disks, and `SHNAME-nic` for NICs. Use `##` for the
availability-set index, such as `avset-##`. Resource-group naming tags take precedence over
defaults. Existing hosts must be tagged to opt in; see [After deploying](deploy.md#after-deploying).

**PowerShell example:** For automation or CI/CD, pass the exported parameter object plus the
existing resources and matching naming patterns:

```powershell
$params = @{
  hostPoolResourceId = '<host-pool-resource-id>'
  virtualMachinesResourceGroupId = '<session-host-resource-group-resource-id>'
  credentialsKeyVaultResourceId = '<credentials-key-vault-resource-id>'
  virtualMachineSubnetResourceId = '<session-host-subnet-resource-id>'
  functionAppNameOverride = '<function-app-name>'
  storageAccountNameOverride = '<storage-account-name>'
  sessionHostNamePrefix = 'avdvm'
  imageReference = @{ publisher = 'MicrosoftWindowsDesktop'; offer = 'windows-11'; sku = 'win11-25h2-avd' }
  virtualMachineSize = 'Standard_D4ads_v6'
  identitySolution = 'ActiveDirectoryDomainServices'
  domainName = '<ad-dns-domain>'
  virtualMachineNameConv = 'vm-SHNAME'
  virtualMachineDiskNameConv = 'disk-SHNAME'
  virtualMachineNicNameConv = 'nic-SHNAME'
  availabilitySetNameConv = 'avset-##'
  replacementMode = 'SideBySide'
  targetSessionHostCount = 0
  enableShutdownRetention = $true
  shutdownRetentionDays = 3
  removeEntraDevice = $true
  removeIntuneDevice = $true
}

New-AzResourceGroupDeployment -ResourceGroupName '<operations-resource-group>' `
  -TemplateFile '.\deployments\add-ons\sessionHostReplacer\main.json' `
  -TemplateParameterObject $params
```

## Dedicated Replacer Resource Group

On the Portal form's **Infrastructure** step, **Session Host Replacer Resource Group** defaults
to the session hosts resource group. Select another existing RG in the deployment subscription
to isolate this pool's replacer resources. Create that RG before opening the deployment form.
For PowerShell or Bicep deployments, set the existing `functionAppResourceGroupName` parameter.
The RG's metadata location does not change the selected session-host and Function App region.

The selected RG contains the Function App, runtime storage (including operation/recovery tables),
pool-specific Application Insights when enabled, private endpoints when enabled, the dedicated
storage-encryption identity when CMK is enabled, and a session-host Template Spec when SHR creates
one. Session-host VMs and the host pool stay in their selected RGs.

Shared resources keep their existing selections: the App Service Plan uses its independent
existing-plan or plan-RG selection; Log Analytics and the centralized workbook remain with the
selected workspace; existing networking, DNS zones, Key Vault, app identities and externally
supplied Template Specs are not relocated. For direct deployments, explicitly set
`appServicePlanResourceGroupName` or `existingAppServicePlanResourceId` to keep a shared plan outside
the replacer RG; an omitted plan RG otherwise defaults to `functionAppResourceGroupName`.

**This is a rebuild boundary, not a migration or routine upgrade requirement.** Changing the
parameter deploys resources at the new scope; it does not move or retire the previous app.
Never run two replacers for the same host pool. Prefer an in-place update when retaining state.

Before deleting a dedicated RG, hold initiation, allow authorized replacement, drain and cleanup
work to finish, resolve any stopped operation/pending hostname mappings and retained-host recovery
needs, then stop the app and confirm no live lease or in-flight deployment remains. Preserve any
required recovery evidence securely. Deleting the RG permanently removes its SHR state; do not
reconstruct an active operation by merely redeploying an empty storage account.
A recreated system-assigned identity has a new principal ID and requires its external Graph
permissions to be granted again. Review external role assignments and CMK key dependencies
through the approved cleanup process; deleting the RG is not complete cross-scope cleanup.

After changing this form, live-smoke-test **Infrastructure** and **Advanced** with the default
hosts RG and a different existing RG. Confirm parameter export, shared plan placement and custom
Function App name checks use the intended scopes. Offline schema/contract checks do not prove
Portal rendering or successful Azure deployment.

## Upgrading an Existing Deployment

This is a breaking contract change: remove `enableQueueContinuation` and the SHR-specific
`queuePrivateDnsZoneResourceId` from existing SHR parameter files. Do not remove similarly named
parameters from other solutions. There is no supported switch back to direct timer execution.

### Parameter and networking migrations

Replace `paasNetworking` or `functionAppNetworkingConfig` with
`infrastructureNetworkingConfig`. Move policy and source fields into the `storage` and
`functionApp` families. `privateEndpointSubnetResourceIds` now uses `storage` and `functionApp`
keys instead of `sharedResources`; for a former shared placement, put the same subnet ID in both
keys. `privateDnsZoneResourceIds` remains the DNS object. The former ten scalar network inputs and
three DNS inputs are removed (118 to 108 root parameters); old names are not accepted. Explicitly
retain former false private-endpoint defaults when needed because an omitted value now defaults to
true. Regenerate and review Portal exports or migrate a copy of parameter files; customer files
are not changed automatically. These input renames do not change runtime app settings or active
continuation/recovery state. See the [networking guide](plan.md#deployment-networking-inputs).

Other renamed inputs are `zoneRedundant` to `appServicePlanZoneRedundant`,
`privateLinkScopeResourceId` to `azureMonitorPrivateLinkScopeResourceId`, and
`tagScalingPlanExclusionTag` to `tagScalingPlanExclusion`. Types, defaults, and behavior are
unchanged; old names are not accepted. The runtime setting remains
`Tag_ScalingPlanExclusionTag`, and shared-module input names are unchanged.

### Naming changes

The SHR-specific naming adapter and hashed Application Insights recipe were removed; this is not
an automatic migration. Compare resolved names and explicitly retain app, Storage, identity, and
plan IDs where required. Application Insights now follows the application identifier; there is no
compatibility path for retaining its former hashed name. The deployment-operation prefix and
session-host VM naming patterns are unchanged. See [brownfield deployments and naming](deploy.md#brownfield-deployments-and-naming).

### FSLogix consumer input changes

Portal exports and replacement deployments use `fslogixLocalProfileStorageAccountResourceIds`
and `fslogixRemoteProfileStorageAccountResourceIds`; Office containers use the separate
`fslogixLocalOfficeStorageAccountResourceIds` and
`fslogixRemoteOfficeStorageAccountResourceIds`. Each Office array contains separate accounts
paired with its Profile array in identical shard-group order. Existing shared-account Office data
is not moved; complete the storage/data transition before upgrading SHR. Replacements receive both
role mappings. See [separate Profile and Office accounts](../../design.md#separate-profile-and-office-azure-files-accounts).

Before upgrading, hold new initiations, republish the additional-host Template Spec, and update
SHR together. Update any external `sessionHostTemplateSpecResourceId`, rename old generic account
keys to their explicit Profile counterparts, and regenerate/review the Portal parameter export.
Resource-group tag names and shard order are unchanged. This does not migrate data, resize
accounts, or convert legacy/v2 storage.

Generic local/remote account aliases and legacy container labels are not accepted. Use
`ProfileContainer`, `ProfileOfficeContainer`, `CloudCacheProfileContainer`, or
`CloudCacheProfileOfficeContainer`. `fslogixOSSGroups` contains ordered group names, not Entra
object IDs. With session-host FSLogix configuration enabled, nonempty OSS groups require
`ActiveDirectoryDomainServices` or `EntraDomainServices`; `EntraKerberos-Hybrid` creates Entra-only
joined hosts and rejects OSS. Set `fslogixShardOptions` to the existing Azure Files mode in
parameter files; its compatibility default is `None`. This does not migrate data, resize accounts,
or convert legacy/v2 storage. See [Cloud Cache and sharding](../../design.md#cloud-cache-and-sharding),
[the OSS identity boundary](../../features.md#object-specific-settings-and-session-host-identity),
and [consumer contract migration](../../design.md#consumer-contract-migration-and-consistency).

The FSLogix container-size default is 30,000 MB, but the Portal preserves an existing
container-size tag rather than replacing it. Integrity monitoring defaults on. `diskSizeGB`
accepts `0`, `32`, `64`, `128`, `256`, `512`, `1024`, or `2048`; zero inherits the image default,
and explicit sizes must accommodate the image.

Before restarting an upgraded app, verify the [scaling plan exclusion contract](reference.md#scaling-plan-exclusion-contract).
An enabled plan's Exclusion tag must match SHR's configured tag name (default
`ScalingPlanExclusion`). The worker repairs blank/mismatched names on verified unshared
plans; shared mismatches still block work. Deploy the new scaling-plan custom role and
assignment, and allow RBAC propagation before testing repair.

1. Hold new batches with `InitiationEnabled=false` and persist `initiationEnabled=false` in the
   upgrade parameters. Record the current operation ID, image, deadline, accepted deployments and
   outstanding cleanup. Protect this information; saved operation state can contain credentials.
2. Stop the Function App using the approved operator process. Verify it is stopped and no live
   operation lease remains before updating code. An interrupted invocation may retain its lease
   for up to 30 minutes. Do not clear the lease or delete state to accelerate an upgrade.
3. If the previous app used a prebuilt ZIP, remove any run-from-package mount and obsolete SHR
   queue-extension binaries/registration through the approved code-deployment process first.
   Use the previous package manifest to identify its files. Do not broadly delete app content,
   host-storage blobs or Table entities.
4. Deploy the complete template and shared code while the app is stopped. The existing
   `session-host-replacer-worker` function is updated **in place** from queue to timer; a second
   worker name is not created. Its disabled setting is explicitly reset to `false`.
   The scheduled function is now `session-host-replacer-initiator`. The template explicitly
   enables it and sets `AzureWebJobs.session-host-replacer.Disabled=true` so the previous
   scheduled function cannot remain a second active initiator. Incremental deployment does
   not delete the old child function: verify it is disabled, then remove only that legacy
   function through the approved operator process while the app is stopped. Do not remove
   shared engine/modules or operation state.
   These settings use Microsoft's [function enable/disable mechanism](https://learn.microsoft.com/azure/azure-functions/disable-function)
   and are enforced on redeployment. Use `InitiationEnabled=false` to hold new batches,
   not a function's `Disabled` setting; the reconciliation timer must remain enabled to finish
   authorized work.
5. Before starting the app, verify both bindings, the shared engine/modules and the new native-timer
   host configuration are installed. Check that the app remained stopped throughout the update.
   Start it only after the code deployment is complete.
6. With initiation still held, verify the reconciliation timer resumes any authorized operation with the
   same ID, pinned image, intent, target and deadline. Existing `shrContinuation` rows, companion
   authorizations and recovery tables remain valid; obsolete generation metadata is ignored.
   A `NeedsAttention` operation remains stopped until checked recovery.
   Existing operations without `RecoveryPolicyVersion=1` retain their original fixed deadline.
   New operations use the configured no-progress window (default 168 hours); preserve an explicitly
   selected value during deployment. Checked `-ExtendDeadlineHours 168` recovery opts an eligible
   legacy operation into the new policy. Do not edit its deadline or clear state manually.
   Deploy the updated worker before using image-change requests; an older worker will not consume them.
7. Complete the live checks below, then resume initiation and persist the matching parameter value.

A former direct-timer app has no durable operation row. The reconciler does not invent an
authorization; the next enabled initiation tick assesses inventory and persisted deployment recovery
state before authorizing work. Previously accepted deployments and name mappings are not discarded.

**Historical queue cleanup is separate and explicit.** Incremental ARM deployment does not delete
old queue private endpoints, DNS zone groups, queue-only role assignments, queues or queued messages
merely because their declarations were removed. The new worker does not consume those messages.
After a successful pilot, inventory dependencies and use the approved cleanup process for resources
owned exclusively by the retired SHR queue transport. Never remove shared DNS zones, generic storage
roles, Blob/Table endpoints or durable operation state indiscriminately.

The shared Function App module now gates its automatic **Storage Queue Data Contributor**
assignment on `enableQueueStorage`. SHR passes `false`, so new SHR deployments receive host Blob
and deployment-state Table permissions without the queue role. Queue-enabled module callers keep
their existing queue access. Upgrading an existing SHR deployment does **not** revoke an earlier
queue-role assignment; remove that assignment explicitly only after confirming the identity and
storage-account scope are exclusive to the retired queue transport. An explicitly supplied
additional role remains caller-owned and is not filtered out by the capability switch.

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
  the service supplies an ETag. Offline tests do not establish atomicity for APIs without ETags.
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
  Run the workbook KQL against the target Application Insights resources; offline contracts and
  parser checks are not proof of query execution, permissions or cloud availability.
- Verify native invocation drill-down includes host exceptions without inventing invocation IDs.
  Check no-cycle idle ticks, held initiation, lease waits/expiry, a waiting deployment, completion
  and a stopped cycle. Check last-reported inventory age and sampling/no-data cases. Confirm
  deployment links open the existing resource in the target cloud without a deployment action.
- At normal Information logging, confirm actual actions, timer health and final cycle snapshots
  remain visible without repeated setup/per-host narration. Verify a stopped cycle stays visible
  without replaying its saved exception as a fresh Error on every reconciliation tick. Temporarily enable
  PowerShell verbose emission and host Trace ingestion to check detailed diagnostics, then restore
  normal logging. Confirm all existing workbook configuration/inventory/action panels still populate.

## For Complete Documentation

- [Configuration and troubleshooting](README.md)
- [Lifecycle and coordination](how-it-works.md)
- [Air-gapped platform prerequisites](../../air-gapped-clouds.md#session-host-replacer-in-air-gapped-clouds)

**Next:** [Documentation library](../../README.md).
