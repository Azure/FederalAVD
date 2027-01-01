[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Alerts](alerts.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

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
The host pool selector searches the selected subscription using Azure Resource Graph. Recently
created pools may take time to appear. Select a standard host pool only. The form shows an error
for pools tagged `hostPoolManagementType: Automated`, but cannot identify automated pools with a
missing or incorrect tag. The message does not block deployment. Automated pools manage their
own session hosts and are not supported.

### Subsequent deployments: PowerShell

Use the exported parameter file for repeat deployments. Run from the repository root in PowerShell 7.4 or later **on your workstation**:

```powershell
New-AzResourceGroupDeployment `
    -ResourceGroupName '<operations-resource-group>' `
    -TemplateSpecId '<template-spec-version-resource-id>' `
    -TemplateParameterFile '<exported-parameters.json>'
```

Review [redeployment and upgrade guidance](upgrade.md#upgrading-an-existing-deployment) before changing code, bindings, or parameter contracts.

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

For prerequisites and networking choices, including separate Storage, operator app/SCM,
private-endpoint placement and outbound integration paths, see
[network requirements](plan.md#function-app-and-operator-network-access). The
[canonical replacement flow](how-it-works.md) owns lifecycle behavior.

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

The SHR Template Spec includes a guided Portal form. Publishing makes it available but does not
deploy SHR; use the [first-deployment command](#first-deployment-template-spec-form) above.
Template Specs use Azure RBAC to share templates without source write access or SAS tokens.
See the [Microsoft Template Spec reference](https://learn.microsoft.com/azure/azure-resource-manager/templates/template-specs).

Use the complete SHR Bicep or published Template Spec release. A single-file Portal editor upload
cannot safely upgrade the function bindings, shared code and settings together.

Preserve deployment-specific parameters, including `initiationEnabled` and `continuationTimeoutHours`.
Follow [verification](validate.md#verify-deployment) before enabling production initiation.

For first-observed deployment/domain-join failure notifications, separately deploy the
[first-failure alert](alerts.md#deploy-the-first-failure-notification) using an approved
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
Function App name checks use the intended scopes.

To upgrade an existing deployment, see [Upgrade](upgrade.md).

To validate a deployment, see [Validate](validate.md).

## For Complete Documentation

- [Overview](README.md)
- [Lifecycle and coordination](how-it-works.md)
- [Air-gapped platform prerequisites](../../plan/air-gapped-clouds.md#session-host-replacer-in-air-gapped-clouds)

**Next:** [Operate](operate.md).
