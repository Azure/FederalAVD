# AVD Session Host Replacer

> **Part of the [Federal AVD Solution](../../../README.md)** | See also: [Features Overview](../../../docs/features.md) | [Quick Start Guide](../../../docs/quick-start.md)

Replace Azure Virtual Desktop session-host VMs with new VMs built from a newer desktop image,
using limited batches, readiness checks and controlled retirement of old hosts.

**Operating or troubleshooting an existing deployment? Start with the
[Operator Quick Guide](docs/operator-guide.md)** for common blockers, evidence collection,
checked recovery and image-change commands.

> **Supported host pools:** Use this add-on only with Azure Virtual Desktop **standard management**
> host pools. It creates, registers, drains, and deletes VMs directly. Don't use it with an
> automated host pool that has Session Host Configuration; Azure Virtual Desktop exclusively owns
> that pool's VM lifecycle and provides native Session Host Update. See
> [Choose a Host Pool Management Approach](../../../docs/hostpool-management.md).

## Table of Contents

- [Overview](#overview)
- [Operator Quick Guide](docs/operator-guide.md)
- [Features](#features)
- [Replacement Modes](#replacement-modes)
- [Prerequisites](#prerequisites)
- [Deployment](#deployment)
- [Configuration](#configuration)
- [How It Works](#how-it-works)
- [Canonical Replacement Flow](#canonical-replacement-flow)
- [Troubleshooting](#troubleshooting)
- [Maintenance](#maintenance)

## Overview

The Session Host Replacer (SHR) automates moving a host pool onto a newer desktop image. After
you build and test an image containing Windows and application updates, SHR replaces the hosts
running the previous image. It does not build the image, patch existing VMs or rebuild the host pool.

SHR manages the transition in limited batches: it drains old hosts, notifies users, checks that
replacements are ready, and tracks deployment and required cleanup through completion. SideBySide
creates replacements before retiring old hosts; DeleteFirst removes a capacity-safe batch first
and reuses its names. These choices trade temporary extra capacity for temporary capacity reduction,
not guaranteed uninterrupted sessions or application correctness.

**Start with the [design overview](../../../docs/session-host-replacer.md)** for the replacement
process, capacity trade-offs and safeguards. This README provides deployment instructions,
configuration and detailed operator procedures.

## Features

### Core Capabilities

- Exact image selection with eligibility, replication, rollout-delay and rollback rules.
- SideBySide or DeleteFirst replacement with independent batch and capacity safeguards.
- Configurable minimum drain and active-session grace periods; expiry can interrupt sessions.
- Optional progressive scale-up and SideBySide shutdown retention for operator-initiated rollback.
- Explicit or cycle-based auto-detected target count, tag-based participation and scaling handoff.
- Verified name reuse, required device cleanup and persisted deployment/recovery state.

### Enterprise Features

- **Zero Trust Networking**: Private endpoints and VNet integration
- **Customer-Managed Encryption**: CMK support for function storage
- **Multi-Cloud**: Commercial, GCC, GCC High, DoD, US Government Secret, and US Government Top Secret environments
- **Comprehensive Monitoring**: Application Insights integration with pre-built dashboard
- **Template Spec Integration**: Consistent deployments with versioning
- **Last-Reported Visibility**: Azure Monitor Workbook separates timer health, cycle progress and inventory freshness
- **Dedicated Host Support**: Preserves and reuses dedicated host assignments (DeleteFirst mode)

### Performance & Efficiency Features

An idle reconciler returns after an operation lookup. With no active operation, initiation uses
read-only inventory, image and deployment checks to avoid creating an unnecessary operation.
An existing same-image fleet does not need SHR replacement-validation tags or all VMs online
to have no replacement work. Scheduled idle assessments publish settings and inventory/image observations;
active work refreshes evidence at safety gates.
These reduce redundant work; this guide makes no benchmarked latency, API-reduction or cost-saving
guarantee.

## Replacement Modes

The Session Host Replacer supports two replacement modes and a one-time maintenance override
for an existing DeleteFirst configuration.

### SideBySide Mode (Default)

**Best for**: Availability-first environments with temporary capacity headroom

**How it works**:

- Deploys new session hosts **before** deleting old ones
- Host pool can grow to twice its target size during replacement cycles
- New hosts are added, users naturally migrate, then old hosts are removed
- Readiness and online-capacity checks gate old-host retirement

**Characteristics**:

- ✅ **Capacity protection** - validate replacements before retiring old hosts; not a zero-downtime guarantee
- ✅ **Maximum safety** - new hosts validated before old ones removed
- ✅ **Availability protection** - blocks deletions if new hosts fail health checks
- ✅ **Shutdown retention option** - keep old hosts powered off for rollback
- ✅ **Auto-detect target count** - compatible with scaling plans
- ✅ **Progressive scale-up** - gradual rollouts with validation
- ❌ **Higher temporary cost** - pays for both old and new hosts during transition
- ❌ **Requires capacity headroom** - plan subnet and compute capacity for up to 2x the target

**Configuration parameters**:

- `replacementMode`: `SideBySide`
- `targetSessionHostCount`: 0 (auto-detect) or specific number
- `maxDeploymentBatchSize`: Maximum hosts per authorized deployment batch (default: 100)
- `minimumHostIndex`: Minimum starting index for hostname numbering - gap-filling logic starts from this index (default: 1, applies to both DeleteFirst and SideBySide modes)
- `enableShutdownRetention`: Keep old hosts shutdown for rollback (default: false)
- `shutdownRetentionDays`: Days to retain shutdown hosts (default: 3)

**Use cases**:

- Production environments with strict SLA requirements
- Large host pools where cost of temporary doubling is acceptable
- Environments requiring rollback capability
- Organizations with sufficient subnet IP space and Azure quotas

### DeleteFirst Mode

**Best for**: Cost optimization, resource-constrained environments, smaller host pools

**How it works**:

- Deletes idle old session hosts **first**, then deploys replacements
- Maintains minimum capacity percentage during replacements
- Reuses hostnames and dedicated host assignments from deleted hosts
- Gradual replacement controlled by max deletions per cycle

**Characteristics**:

- ✅ **Cost optimized** - no host pool doubling, pays only for needed capacity
- ✅ **Resource efficient** - lower IP address and quota consumption
- ✅ **Availability protection** - halts deletions if new hosts fail health checks
- ✅ **Hostname reuse** - leverages deleted names for new hosts
- ✅ **Dedicated host preservation** - maintains host group assignments
- ❌ **Temporary capacity reduction** - some hosts unavailable during replacement
- ⚠️ **Directory cleanup is identity-aware** - VM and AVD absence are always verified. Native Entra join requires Entra cleanup and, when Intune enrolled, Intune cleanup. Directory cleanup remains optional for AD DS and hybrid-joined machines.
- ❌ **Slower rollouts** - limited by max deletions per cycle

**Configuration parameters**:

- `replacementMode`: `DeleteFirst`
- `targetSessionHostCount`: 0 (auto-detect) or Specific number
- `maxDeletionsPerCycle`: Absolute replacement ceiling per cycle (default: 50)
- `minimumCapacityPercentage`: Safety floor for available capacity (default: 80%)
- `removeEntraDevice`: Remove Entra records; always enabled for native Entra join in every mode (default: `true`)
- `removeIntuneDevice`: Remove Intune records; always enabled for Intune-enrolled native Entra join (default: `true`)

**Use cases**:

- Dev/test environments with relaxed availability requirements
- Cost-sensitive deployments where temporary doubling is prohibitive
- Resource-constrained environments (limited IPs, quotas, or dedicated hosts)
- Smaller host pools where temporary capacity reduction is acceptable
- Environments using dedicated hosts where reuse is required

### One-Time Maintenance Override

**Best for**: Administrator-approved change windows, forced user sign-out, and intentional
whole-pool replacement, including a one-host pool.

The maintenance request temporarily expedites an existing `DeleteFirst` configuration; changing
`replacementMode` or redeploying the replacer is not required. SideBySide replacers are not
eligible. Disable any scaling plan assigned to the host pool, confirm that no replacement
deployment, pending recovery, replacer-owned drain, or shutdown-retention VM exists, and then
schedule the request:

Use the existing [guarded PowerShell command](tools/Start-SessionHostMaintenanceReplacement.ps1)
below for connected and air-gapped workflows. The separate maintenance add-on and scheduling
form have been removed; no additional Template Spec is needed.

For manual drain/restore instead of SHR-driven replacement, use
[`Set-SessionHostMaintenanceMode.ps1`](../../Set-SessionHostMaintenanceMode.ps1).
That script changes session acceptance and scaling-plan exclusion tags only; it does not schedule
replacement or sign out users.

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Start-SessionHostMaintenanceReplacement.ps1 `
  -FunctionAppName '<function-app-name>' `
  -ResourceGroupName '<function-app-resource-group>' `
  -ApprovedImageVersion 2.0.0 `
  -ScheduledDateTime '2026-04-18 22:00' `
  -TimeZoneId 'Eastern Standard Time' `
  -WindowDurationMinutes 240 `
  -MaxVmsRemoved 5 `
  -LogOffDelayMinutes 15 `
  -ForceSignOut `
  -Confirm:$false
```

For a one-host pool or any batch allowed to reduce available capacity to zero, also specify
`-AllowFullPoolOutage`. Use `-WhatIf` first. The script preserves unrelated Function App settings
and writes a non-secret JSON request; the app-setting update restarts the Function App before the
scheduled time. Normal replacement activity is suspended while the request is waiting to start.
Deployment monitoring, failed-deployment cleanup, and pending exact-name recovery continue so
scheduling a future request cannot strand work that was already in flight.

During the window, the function drains a batch, notifies AVD sessions, waits for the requested delay,
explicitly calls the AVD user-session logoff operation, verifies zero sessions, deletes the hosts,
and deploys the approved image with the same names and placement. The minute reconciler checks the
delay for an active batch independently of the initiation schedule. Invocations, restarts and
leases can delay checks; the cadence does not guarantee an exact sign-out time.

The durable request ID prevents replay. After the window closes, no new destructive batch starts,
but already draining or deleted hosts continue through recovery. After completion or expiry, the
Function App automatically resumes continuous DeleteFirst behavior. Do not redeploy the template
while a request is active because deployment initializes the `MaintenanceRequest` setting.
Scheduling and runtime both fail closed if shutdown-retention VMs are present; restore or remove
them through the approved process first.

To schedule a later request, first confirm in the workbook that the prior request completed or
expired and that no recovery or pending host mapping remains. Then run the command with
`-ReplaceExistingRequest`. This explicit switch prevents an accidental overwrite of an active
request.

### Behavior Comparison Matrix

| Feature | SideBySide | DeleteFirst | Maintenance override |
| --- | --- | --- | --- |
| **Operation** | Continuous | Continuous | Temporarily expedites configured DeleteFirst |
| **Capacity trade-off** | Temporary extra hosts; readiness-gated retirement | Temporary capacity reduction | Authorized outage possible |
| **User sign-out** | Grace-period removal | Grace-period removal | Notify, explicit AVD logoff, verify zero sessions |
| **Hostname reuse** | Available names, not old-to-new preservation | Exact names | Exact names |
| **Dedicated host support** | No | Yes | Yes |
| **Shutdown retention** | Yes (optional) | No | No |
| **Scaling plan** | Supported | Supported | Must be disabled |
| **One-host pool** | Supported | Blocked | Requires full-outage authorization |
| **Best for** | Production availability | Cost optimization | Controlled maintenance outage |

### Choosing the Right Mode

**Choose SideBySide if**:

- Availability takes priority over temporary resource cost
- You have sufficient subnet IP space and Azure quotas
- Cost of temporary doubling is acceptable
- You want rollback capability via shutdown retention
- You're using dynamic scaling plans (auto-detect target count)

**Choose DeleteFirst if**:

- Cost optimization is the priority
- Subnet IP space or quotas are constrained
- You're using dedicated hosts and need to preserve assignments
- Temporary capacity reduction is acceptable
- You can enable Graph API permissions for device cleanup

**Schedule a maintenance override on a DeleteFirst replacer if**:

- Users may be notified and forcibly signed out during an approved window
- A one-host or full-pool outage is explicitly authorized
- Autoscale can be disabled for the operation
- No shutdown-retention VMs remain from a prior SideBySide configuration

## Prerequisites

### Scaling Plan Exclusion Contract

If autoscale is enabled for the host pool, its scaling plan's **Exclusion tag** must match
SHR's `tagScalingPlanExclusion` (Function App setting `Tag_ScalingPlanExclusionTag`).
The default tag name is `ScalingPlanExclusion`; `SessionHostReplacer` is the VM tag's
ownership value, not the name to enter in the scaling plan.

For an enabled plan assigned **only to this host pool**, the leased worker automatically
repairs a blank or different exclusion name before cleanup or replacement begins. It reads
the full scaling plan to confirm membership; even a disabled reference to another pool
makes the plan shared. Initiation discovery stays read-only and hands repairable work to
the worker. Maintenance overrides do not repair plans; they still require autoscale disabled.

Search invocation logs for `SCALING_PLAN_REPAIR` to distinguish the outcomes:

- **Pending**: Read-only discovery found a repairable mismatch. Repair needs an authorized,
  leased worker; this message alone does not prove an operation was saved or the worker ran.
- **Completed**: The worker verified the repaired exclusion tag and exclusive plan membership.
- **Blocked**: The plan is shared, the SHR tag name is empty, worker repair is not authorized,
  or discovery could not verify the configuration. The message explains the blocker.
- **Failed**: A repair was attempted but a required read, tag migration, write or verification
  failed. Replacement is blocked; inspect the original failure and recovery state.

A shared plan with matching names remains supported. A shared mismatch, blank SHR tag name,
failed read/write, or unverifiable repair stops processing before replacement. Configure
matching nonempty names manually and use checked recovery if the operation is `NeedsAttention`.
Disabled or absent plans do not require a match.

When replacing a nonblank plan tag name, SHR first copies existing VM exclusions for this
pool to the new name and verifies them. Old tags are retained, and administrator ownership
is preserved so it cannot become a releasable SHR exclusion. Only `properties.exclusionTag`
is patched on the plan; schedules and assignments are not rewritten. SHR rechecks full
membership immediately before the patch, uses `If-Match` when an ETag is supplied, and
verifies the resulting plan. Do not edit plan assignments or exclusion tags concurrently:
the API does not always provide an ETag, so membership checking and updating are not
guaranteed atomic.

SHR establishes VM exclusion protection before draining a selected retirement host and
repairs missing protection on subsequent retirement passes. Existing administrator-owned
values, including empty values, are preserved. Reasserting drain does not restart an
existing grace period. `fixSessionHostTags` repairs participation and deployment-timestamp
tags only; retirement protection is independent of that setting.

### Required Before Deployment

#### 1. Managed Identity for Function App

The Session Host Replacer Function App supports two identity options:

##### Option A: System-Assigned Managed Identity

- **Automatically created** during deployment
- **Simpler setup** - no pre-created identity needed
- **Best for**: Environments without first-run device cleanup requirements or a small number of host pools
- **Limitation**: Graph permissions must be granted before the first schedule run. They must also be granted for each function app/host pool.

##### Option B: User-Assigned Managed Identity

- **Pre-created** before deployment
- **Regional requirement**: Must be in the same Azure region as the Function App because Microsoft.Web cannot attach a user-assigned identity across regional isolation boundaries
- **Best for**: Pre-authorizing required or optional device cleanup before the first replacer run
- **Best for**: Environments with a large number of host pools
- **Benefit**: Graph permissions can be granted before deployment

**Azure RBAC Permissions** (automatically granted during deployment for either identity type):

- `Desktop Virtualization Contributor` on Host Pool Resource Group
- `Reader` on Host Pool Subscription (for scaling plan queries)
- A subscription-scoped `FederalAVD SHR Scaling Plan Configuration (...)` custom role with
  only `Microsoft.DesktopVirtualization/scalingPlans/read` and `/write`, for unshared-plan
  exclusion repair. Deployment requires custom-role definition and assignment permissions
  in the host-pool subscription. RBAC permits plan updates; the unshared/property-only
  restriction is enforced by SHR's runtime checks, not by RBAC.
- `Contributor` on Session Host Resource Group  
- `Reader` on Image Gallery/Marketplace

**Microsoft Graph API Permissions** (must be granted manually):

- `Device.ReadWrite.All` - For Entra ID device deletion
- `DeviceManagementManagedDevices.ReadWrite.All` - For Intune device deletion

Standalone `Remove-VirtualMachine` calls honor the optional `ClientId` override throughout
immediate directory cleanup, deletion verification, and Graph endpoint retries. Otherwise,
cleanup uses the configured managed identity. With `DeferCleanup`, the caller remains
responsible for subsequent cleanup and its identity.

> [!IMPORTANT]
> **Every replacement mode:** Native Entra joined hosts require Entra cleanup and, when Intune
> enrolled, Intune cleanup. SideBySide can reuse vacant names after manual VM deletion, so the same
> predeployment safety gate applies. AD DS and hybrid-joined machines retain optional directory
> cleanup; Intune cleanup remains recommended when enrolled.
>
> Required cleanup failure blocks the entire deployment batch and stops further deletion in that
> invocation. Saved pending names retry on later runs. See the [safe-name-reuse contract](docs/replacement-flow.md#safe-name-reuse-in-every-mode)
> for exact checks, ambiguous device records, live-VM collisions, explicit-target requirements,
> and manual cleanup of failed VMs without ownership tags.
>
> **Repeat-safe deletion:** An Entra ID or Intune device-delete HTTP 404 is logged at Information
> level as "already absent," not as a Graph error or a newly successful deletion. Independent
> cleanup verification still must pass. Unexpected 404s on other Graph requests, permission
> failures, and other errors retain normal failure handling.
>
> Configure the corresponding Graph permissions **before** the first function execution. Use a User-Assigned Managed Identity to grant permissions before deployment, or grant them to the System-Assigned Identity after deployment and stop the function app for about an hour before the first run to allow time for the permissions to propagate.
>
> **Maintenance override:** Exact-name cleanup has the same requirement and is available only when
> the configured mode is DeleteFirst. Grant and propagate the required Graph permission before
> scheduling.
>
> Intune is not currently available in Azure Government Secret or Azure Government Top Secret.
> Disable Intune enrollment and cleanup unless your environment support team confirms availability. Grant
> only `Device.ReadWrite.All` for Entra cleanup.

#### 2. Grant Graph API Permissions to Managed Identity

**Why This Is Needed When Device Cleanup Is Enabled:**

- The Function App needs to clean up stale device registrations in Entra ID and Intune
- This removes stale directory records before DeleteFirst reuses hostnames
- Service principals/managed identities require **Application Permissions** (not delegated permissions)

**When to Grant Permissions:**

- **User-Assigned Identity**: Grant permissions **before** deployment
- **System-Assigned Identity**: Grant permissions **after** deployment (the identity is created during deployment)

**Steps to Grant Permissions:**

1. **Get the Managed Identity Object ID**:

   For User-Assigned Identity:

   ```powershell
   $uai = Get-AzUserAssignedIdentity -ResourceGroupName "<rg-name>" -Name "<identity-name>"
   $objectId = $uai.PrincipalId
   ```

   For System-Assigned Identity (after deployment):

   ```powershell
   $functionApp = Get-AzWebApp -ResourceGroupName "<rg-name>" -Name "<function-app-name>"
   $objectId = $functionApp.Identity.PrincipalId
   ```

2. Run the following commands from the repository root.

3. **Connect to the correct Microsoft Graph environment.**

   The permission helper intentionally does not select an environment, connect, or disconnect. This
   prevents it from guessing a cloud and lets it use the environment already authorized for your
   tenant.

   For Commercial Azure, Azure Government (GCC High), or Azure Government DoD, connect with the
   environment name supported by your installed Microsoft Graph PowerShell SDK:

   ```powershell
   $requiredScopes = @(
       'Application.Read.All'
       'AppRoleAssignment.ReadWrite.All'
   )

   # Commercial Azure
   Connect-MgGraph -Environment Global -Scopes $requiredScopes

   # Azure Government (GCC High) - use instead of the command above
   # Connect-MgGraph -Environment USGov -Scopes $requiredScopes

   # Azure Government DoD - use instead of the command above
   # Connect-MgGraph -Environment USGovDoD -Scopes $requiredScopes
   ```

   > [!IMPORTANT]
   > For Azure Government Secret and Azure Government Top Secret, do not use the public cloud
   > labels as Graph environment names. Follow the Microsoft Graph connection instructions
   > available inside your environment or from your environment support team. Configure and
   > connect the Microsoft Graph PowerShell SDK with the authorized environment-specific values,
   > requesting `Application.Read.All` and `AppRoleAssignment.ReadWrite.All`. This public
   > repository intentionally does not publish or infer restricted environment names or endpoints.
   > Authorized operators can start with the restricted
   > [Azure Government Secret differences guidance](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/overview/azure-government-secret-differences-from-global-azure?branch=live)
   > or
   > [Azure Government Top Secret differences guidance](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/overview/azure-government-top-secret-differences-from-global-azure?branch=live).

4. **Verify the active Graph context before changing permissions:**

   ```powershell
   Get-MgContext |
       Select-Object Account, TenantId, Environment, Scopes
   ```

   Confirm the account, tenant, and environment are correct and that both required scopes are
   present. The connected account must be authorized to grant Microsoft Graph application roles,
   such as through Privileged Role Administrator or Global Administrator.

5. **Run the permission helper against the existing context:**

   ```powershell
   # Entra ID device cleanup only
   .\deployments\add-ons\sessionHostReplacer\tools\Set-GraphPermissions.ps1 `
       -ManagedIdentityObjectId $objectId `
       -DeviceCleanupTarget Entra

   # Entra ID and Intune device cleanup
   # Use only where Intune is available and both cleanup options are enabled.
   # .\deployments\add-ons\sessionHostReplacer\tools\Set-GraphPermissions.ps1 `
   #     -ManagedIdentityObjectId $objectId `
   #     -DeviceCleanupTarget Entra, Intune
   ```

   The helper discovers the application-role IDs from the Microsoft Graph service principal in the
   active environment, grants only missing permissions, verifies the result, and preserves
   unrelated Graph permissions. It fails without an active context or when required scopes are
   missing. It does not disconnect the context.

   You should see the permissions for the selected cleanup targets reported as present:

   - `Entra` grants `Device.ReadWrite.All`.
   - `Intune` grants `DeviceManagementManagedDevices.ReadWrite.All`.

> [!IMPORTANT]
> Intune is not currently available in Azure Government Secret or Azure Government Top Secret.
> Leave Intune cleanup disabled and use `-DeviceCleanupTarget Entra` unless your environment
> support team confirms Intune availability. Do not assume that
> `DeviceManagementManagedDevices.ReadWrite.All` exists there.

**Understanding Graph API Permissions:**

For service principals and managed identities calling Graph API:

- ✅ **Application Permissions (App Roles)** - Required, appear in token's `roles` claim
- ✅ `Device.ReadWrite.All` IS sufficient for device deletion when used by service principals

**Manual Permission Grant (if the helper cannot be used):**

```powershell
# First connect to the correct Graph environment as described above.
$context = Get-MgContext
if (-not $context) {
    throw 'Connect to the correct Microsoft Graph environment before continuing.'
}

# Get managed identity and Graph service principals
$mi = Get-MgServicePrincipal -ServicePrincipalId <managed-identity-object-id>
$graph = Get-MgServicePrincipal `
    -Filter "appId eq '00000003-0000-0000-c000-000000000000'" `
    -Property 'id,appRoles'

# Add DeviceManagementManagedDevices.ReadWrite.All only when Intune cleanup is enabled and Intune
# is available in the active environment.
$permissions = @('Device.ReadWrite.All')
foreach ($permissionName in $permissions) {
    $appRole = $graph.AppRoles |
        Where-Object {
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

#### 3. Azure Function App Requirements

The deployment creates or uses an existing Function App:

- **New Deployment**: Creates Premium Windows plan (P0v3) with zone redundancy option
- **Existing Plan**: Must be one of the following:
  - **Premium v3 Windows Plans**: P0v3, P1v3, P2v3, P3v3 (P0v3 recommended for cost savings)
  - **Elastic Premium Plans**: EP1, EP2, EP3
  - **Premium v2 Plans**: P1v2, P2v2, P3v2
- ❌ **Not Compatible**: Consumption plans, Linux plans, or Standard/Basic tiers
- **Required Features**:
  - Always On (enabled by deployment)
  - VNet Integration support (if using private endpoints)
  - PowerShell 7.6 runtime with .NET 10 (the template and Portal defaults)
- 💡 **Cost Tip**: P0v3 is the most cost-effective option and fully supports all required features

The Portal lists runtime versions advertised by the selected region's Functions
stack API. Confirm that PowerShell 7.6 is available in the target cloud and region
before deployment. Updating the publisher alone does not upgrade an existing
Function App; redeploy the Replacer with the intended `powerShellVersion`.
Microsoft documents that [PowerShell 7.6 requires .NET 10](https://learn.microsoft.com/azure/azure-functions/functions-reference-powershell#running-local-on-a-specific-version).

#### 4. Network Requirements for Zero Trust Networking

Networking intent uses three sealed object parameters, each defaulting to `{}`:

- `infrastructureNetworkingConfig`: common `publicNetworkAccess` and `privateEndpoint` defaults, with
  independent `storage` and `functionApp` overrides. Each family supports its own
  `permittedIPs` and `serviceEndpointSubnetResourceIds`; lists are never merged.
- `privateEndpointSubnetResourceIds.storage` and `.functionApp`: independent existing
  nondelegated subnets for runtime Storage and app private endpoints.
- `privateDnsZoneResourceIds`: only `blob`, `table`, and `websites` are supported. Queue
  storage is disabled. Empty DNS IDs require approved external DNS, not public fallback.

**Parameter-name migration:** replace `paasNetworking` or `functionAppNetworkingConfig` with
`infrastructureNetworkingConfig` in ARM/Bicep parameter files and module calls. Preserve
the entire grouped value; the outer subnet and DNS object parameter names are unchanged.
The endpoint placement keys have changed as described below. The old parameter name is not accepted. This deployment-input
rename does not change runtime app settings or continuation/recovery state.

Other SHR deployment inputs now identify their resource or purpose explicitly:

| Previous parameter | Current parameter | Scope |
| --- | --- | --- |
| `zoneRedundant` | `appServicePlanZoneRedundant` | New App Service plan only |
| `privateLinkScopeResourceId` | `azureMonitorPrivateLinkScopeResourceId` | Azure Monitor Private Link Scope for Application Insights |
| `tagScalingPlanExclusionTag` | `tagScalingPlanExclusion` | Scaling-plan exclusion tag name; the runtime setting remains `Tag_ScalingPlanExclusionTag` |

These are input renames only, with unchanged types, defaults and behavior; old names are not
accepted. Shared-module input names and runtime settings are unchanged.
`sessionHostTemplateSpecResourceId` keeps its name: it accepts either a parent Template Spec ID
or a pinned version ID. The Portal selects the parent resource; the runtime resolves its version.

The Portal form has a dedicated **Networking** page after **Infrastructure**, separating
network access from Storage encryption. It starts with **Enable public access** (unchecked)
and **Enable virtual network integration** (checked). Binary networking settings use
checkboxes; scope and Storage access choices use dropdowns with descriptions.
The sections follow independent Function App networking decisions rather than one global
connectivity preset:

1. **Function App public access** - Off by default. When On, choose selected operator
   subnets or explicitly allow all networks. Selected subnet access requires eligible
   `Microsoft.Web` sources; an empty selection fails closed. All networks also exposes
   the public SCM support path and displays a warning.
  The checkbox is at the top of the page; public scope and subnet choices are in **Inbound Access**.
  Scope and subnet tooltips carry routine guidance; required dropdown validation rejects
  empty selections. Unrestricted-public-access and partial-inventory warnings remain.
2. **Enable virtual network integration** - On by default. This single top-level switch
  reveals a **Virtual Network** section with one existing same-region selector for all placement subnets.
  Selecting a VNet scopes subnet choices; it does not connect the app without the delegated
  outbound subnet. Service-endpoint allowlists remain subscription-wide.
3. **Inbound Access** - Public scope and subnet choices appear when public access is On.
  The Function App private endpoint checkbox appears when integration is On and app public access is Off.
   On by default, with its own subnet and
   optional private DNS integration. It is not required for timers: public access Off
   and app private endpoint Off is a valid headless configuration, but removes direct
   app/SCM access. Plan the deployment and support paths before choosing it.
4. **Outbound Access** - Shown when integration is On. Select the delegated outbound subnet in the shared VNet.
  There is no second integration toggle or VNet selector. The delegated subnet must be
  separate from every active private endpoint subnet.
5. **Connected Storage Network Access** - Availability follows the top-level integration toggle,
   independently of app inbound access. With integration On, all three choices are available:
   - **Public - all networks:** public access Enabled, no Storage private endpoints.
   - **Public restricted - service endpoints:** restricted public access, no private
     endpoints, and an explicit eligible Storage subnet list that includes the outbound
     integration subnet. The selector defaults to that previously selected outbound
     subnet once the subscription-wide inventory confirms a compatible Storage service
     endpoint. Storage choices display **VNet | subnet** and retain full subnet IDs.
     Approved operator and recovery subnets from other VNets can be added in the same
     selector. Regional Microsoft.Storage endpoints must match the Storage region;
     Microsoft.Storage.Global endpoints permit cross-region choices where supported.
     If the outbound subnet is
     ineligible, no invalid default is selected and the missing-outbound error remains.
   - **Private - private endpoints (default):** public access Disabled and Blob/Table
     private endpoints, with their subnet and optional DNS configuration.
   With integration Off, only **Public - all networks** is available and selected by
   default. Outputs also enforce Public and clear Storage private endpoint placement,
  DNS bindings, and subnet allowlists if an old Private or Restricted selection remains.
  App private endpoint placement and DNS bindings are also cleared while integration is Off.
   A visible warning explains this change; integration does not depend on first changing Storage.

The grouping follows the Function App creation walkthrough and the
[FunctionApps Template Spec reference](https://github.com/shawntmeyer/templateSpecs/tree/main/Solutions/FunctionApps),
without copying its separate master networking switch or advanced mixed Storage controls.
Storage has no independent private-endpoint toggle in this form. Exported or authored
parameter files retain the advanced mixed-policy capabilities of the entry template.

The shared selector uses an existing same-region VNet and filters endpoint placement to
nondelegated subnets. App and Storage private endpoints have independent subnet
selectors and independent DNS integration/subscription choices. The two endpoint
families may share one nondelegated subnet or use separate ones. Blob and Table DNS
belong to Storage; websites DNS belongs to the app. No Queue endpoint is required.
Each DNS subscription and zone selector is shown only when its resource has an active
private endpoint and Azure Private DNS integration is enabled.
The Storage DNS subscription dropdown reuses the Host Pool subscription inventory and
defaults to the subscription selected on Deployment Basics. It permits another listed
subscription for existing Blob/Table private DNS zones. Names include the subscription
ID to distinguish duplicate display names. A partial-inventory warning directs operators
to parameter files when the required subscription is not listed.
App and Storage private-endpoint placement and outbound integration use one subnet inventory
from the selected VNet. Restricted public service-endpoint sources retain their separate
subscription-wide inventory and may include other VNets. Filtering a returned inventory does
not prevent API paging; partial inventories retain a warning. Parameter files still support
independent placement and advanced policies outside this guided flow.

**Entry contract change:** `privateEndpointSubnetResourceIds` now accepts sealed
`storage` and `functionApp` keys instead of `sharedResources`. For the former shared
placement, put the same subnet ID in both keys. There is no legacy alias. Each active
endpoint family requires its own valid subnet ARM ID; inactive families need no ID.
`infrastructureNetworkingConfig.storage` and `.functionApp` retain independent public
access, private endpoint, IP rule, and service-endpoint subnet settings.

The Portal offers only valid dependency choices, and entry-template guards reject
disabled Storage without a private endpoint, missing integration for private or
subnet-restricted Storage, and an integration subnet reused for private endpoints.
These checks do not prove DNS, routes, firewall rules, or runtime connectivity.
The form requires Storage subnet sources for its Selected option; advanced IP-only
Storage policies can still be authored in parameter files without VNet integration.

App Service permits public access alongside an app private endpoint, but
[`Microsoft.Web` service-endpoint access restrictions cannot be combined with app
private endpoints](https://learn.microsoft.com/azure/app-service/overview-access-restrictions#access-restriction-rules-based-on-service-endpoints).
To match the Azure Portal creation wizard, enabling any app public access makes the
app private endpoint unavailable, including the All networks option. Inbound private-endpoint
controls are hidden while public access is On. App private endpoint
placement and DNS outputs are cleared even if an old hidden selection remains.
Turning public access Off makes the optional app private endpoint available again.
The dependency-limited Storage connectivity choice uses a DropDown because Form View's
schema supports expression-valued allowed lists there, but not on OptionsGroup radio controls.
Azure supports some combined public/private configurations after provisioning, but
these are advanced parameter-file choices, not options in this creation walkthrough.
The entry template rejects the unsupported Microsoft.Web subnet-rule combination;
IP-based public restrictions alongside an app endpoint remain supported through
parameter files, not a Portal IP grid.

Use exported or authored parameter files for advanced IP policies, endpoint placement
outside the form's selected VNet, or finer mixed policies. The shared networking
modules, runtime scripts, timer schedule, and hosting model are unchanged.
Keep the edited file as the source of truth for later deployments: re-exporting the simplified
form emits its selected policies, not prior advanced edits. Disabling private endpoints in an
incremental deployment does not delete endpoints created by an earlier deployment.

### Outbound dependency and support checks

Private endpoint placement is inbound connectivity, not outbound integration.
Whether integration is enabled or not, the replacer must reach runtime Storage
(Blob and Table), ARM, Microsoft Graph, authentication endpoints, and enabled monitoring
services. Integration alone does not grant those paths: validate DNS, NSGs, UDRs,
firewalls/NAT, and any route-all policy in the target cloud. The template does not
silently create egress rules or repair customer networks.

Before production, render the form in the Portal and test cold load, dependency
toggle transitions, subnet filtering, DNS selections, and exported parameters.
Deploy and verify timer execution, ARM/Graph/authentication access, runtime Storage,
monitoring, the chosen app/SCM operator path, and Table access for recovery.
Offline expression/build tests are not proof of those live outcomes.

Storage retains `AzureServices` bypass, and app/SCM
retains the existing `AzureCloud` allowance; these service exceptions mean the explicit
operator list is not the sole possible network source. Authentication remains required.
Consumed credentials/encryption Key Vault networking remains owner-managed. Credentials are
resolved by ARM template secret references; Storage CMK uses its dedicated encryption identity.
Do not assume arbitrary Function traffic is a trusted-service exception, or add mandatory
Key Vault subnet rules just because a vault is selected. Verify the existing vault's
template-deployment, authorization and applicable trusted-service prerequisites.
Function App operator and Restricted Storage source selectors reuse the subscription-wide
VNet inventory, sorted by VNet name. The outbound integration and private endpoint subnet
selectors remain scoped to their respective selected VNets.
See the [common Portal connectivity model](../../../docs/parameters.md#secure-first-portal-connectivity)
and [Microsoft's App Service restriction limitation](https://learn.microsoft.com/azure/app-service/overview-access-restrictions#access-restriction-rules-based-on-service-endpoints).

Backend resolution never implicitly adds private endpoint, session-host, or integration subnets
to allowlists. The form defaults Restricted Storage to the eligible outbound subnet after inventory
loading; review that selection and add any operator/recovery sources. The Function App inbound
source list remains independent.

**Outbound prerequisites:** integration routes all Function outbound traffic through the selected
subnet. Its DNS, NSGs, UDRs and firewall must allow runtime Storage, the target-cloud ARM and
authentication endpoints, Microsoft Graph when device cleanup is enabled, and configured
monitoring. Selecting a subnet neither configures nor validates those dependencies.

**Monitoring:** Disabling app or Storage public access does not make Application Insights private. Without
AMPLS, new Application Insights uses public ingestion and query endpoints. Selecting AMPLS
associates the component and disables its public ingestion/query access, but does not create
an AMPLS private endpoint, configure DNS, or change the existing workspace's networking.
The networking owner must provide connectivity for both the Function and query clients.
If publicly accessible infrastructure still needs private monitoring, enable outbound integration
in the form or a parameter file. See [Azure Monitor Private Link configuration](https://learn.microsoft.com/en-us/azure/azure-monitor/fundamentals/private-link-configure).

**Recovery access:** tools that inspect or recover SHR state need a separate approved path to
runtime Table Storage and appropriate Table data permissions. App/SCM operator access does
not authorize Storage access. Private Storage requires private routing/DNS; restricted public Storage needs an
allowed Storage source. Plan these operator sources separately from the Function's own
integration subnet.

**Operator access:** [timer triggers](https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-timer)
do not require inbound requests for scheduled execution, but SCM/Kudu,
code/file editing, and runtime-backed Portal operations still need a reachable app/SCM
path. Selected operator-subnet public access requires eligible `Microsoft.Web` sources.
An empty selection blocks form completion and exports disabled public access as a safety guard.
Scheduled execution still depends on reachable runtime Storage and other outbound dependencies.
For an operator public egress IP/CIDR instead, export and edit a parameter file before deploying.
Portal sign-in/RBAC alone does
not grant network access. Main app and SCM restrictions are shared, not separately
configurable. With private access, the operator needs private routing and DNS for both
app and SCM hostnames. Azure Private DNS zone groups create both records; external DNS
must provide both. See [Microsoft's SCM DNS guidance](https://learn.microsoft.com/azure/app-service/overview-private-endpoint#kuduscm-endpoint).
ARM-backed configuration may load without data-plane access; that does not guarantee
code editing or every Integration operation works. Validate these paths in the target
cloud. Choosing public access Off and the app private endpoint Off, or an explicit
parameter-file `functionApp: { publicNetworkAccess: 'Disabled', privateEndpoint: false }`,
is a headless choice for a new app: it provides no direct inbound app/SCM path,
while timer execution remains separate. A false PE flag does not delete an existing
private endpoint during incremental redeployment; cleanup is an explicit operator action.

**Breaking migration:** the former ten Storage/Function App scalar policy, allowlist,
and placement inputs and three DNS inputs are removed (118 to 108 root parameters).
Move policy and source fields into their family objects, choose endpoint placement
under both `storage` and `functionApp` keys, and move DNS IDs into the namespace object.
Both keys may use the same subnet. Explicitly retain former false PE
defaults if needed; an omitted value now means true. Regenerate Portal exports or
migrate a copy of customer parameters; no customer files are automatically changed.
The shared Function App composer keeps its existing native interface.

The session host VM subnet is also required for replacement hosts, but it does not require the
`Microsoft.Web/serverFarms` delegation.

#### 5. Other Required Resources

1. **Template Spec** (optional but recommended for portal-based deployments)
2. **Application Insights** (recommended for monitoring)
3. **Storage Account** (automatically created by deployment for Function App internal use)

### Software Requirements

1. **PowerShell 7.4+**
2. **Microsoft Graph PowerShell Module** (for granting permissions)

   ```powershell
   Install-Module Microsoft.Graph -Scope CurrentUser
   ```

3. **Azure PowerShell Module** (for deployment)

   ```powershell
   Install-Module Az -Scope CurrentUser
   ```

## Deployment

### Template Spec Portal Form (First Deployment)

From the repository root, publish the add-on Template Specs:

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName '<operations-resource-group>' `
  -Location 'eastus2' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $true
```

In the Azure portal, open **Template Specs**, select **AVD Session Host Replacer**, and choose
**Deploy**. On **Review + create**, select **Create**. After the deployment is submitted, select
**Download template and parameters** and retain the working parameter file for subsequent
PowerShell or CI/CD deployments.

On **Infrastructure**, **Session Host Replacer Resource Group** defaults to the session-host
resource-group name. Select another existing group in the deployment subscription if the
dedicated replacer resources should be separate. When redeploying SHR into an existing
dedicated group, select that same group; changing this selection does not migrate resources
or their operation/recovery state.

The Function App **Managed Identity Type** and **User-Assigned Managed Identity** controls
are also on **Infrastructure**. Their existing device-cleanup visibility and permission
requirements are unchanged. Session-host identity and artifact-access identity settings
remain with their respective Session Hosts controls.

### Blue Button (Azure Commercial / Government Alternative)

Click the button for your target cloud to open the deployment UI in Azure Portal:

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FSessionHostReplacer%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FSessionHostReplacer%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FSessionHostReplacer%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FSessionHostReplacer%2FuiFormDefinition.json)

**⚠️ Note:** Blue Button is unavailable in air-gapped clouds. Use the Template Spec form above.
See [deployment-guide.md](docs/deployment-guide.md) for update procedures after the initial deployment.

### Brownfield Deployments

**The Session Host Replacer is brownfield-compatible with standard-management host pools**,
regardless of whether they were originally deployed through the Azure portal, Terraform, ARM,
Bicep, or another tool. It doesn't support automated host pools with Session Host Configuration.

#### Prerequisites for Brownfield

- Existing host pool with session hosts
- Key Vault with credentials (VM admin, domain join if applicable)
- Subnet for new session hosts
- RBAC permissions on host pool and VM resource group

#### Naming Convention Considerations

Pass the same `namingConvention` and `identifier` values used in the host pool deployment. When deploying from the Portal, these are pre-populated from the `hpNamingConvention` and `hpIdentifier` tags on the host pool resource. Session host naming patterns (`virtualMachineNameConv`, `virtualMachineDiskNameConv`, `virtualMachineNicNameConv`, `availabilitySetNameConv`) are pre-populated from tags on the hosts resource group.

For an untagged host pool, the Portal emits an empty convention object and the shared
naming library applies the canonical policy defaults. Portal defaults and adopted-host
fallback patterns are literals checked by Pester; there is no hidden naming-policy
control whose initialization could leave the initial page blank or break navigation.

SHR uses the [common Function App naming bundle](../../shared/modules/orchestration/naming/README.md#adding-a-function-app-add-on)
with application identifier `${identifier}-shr`. An empty identifier uses the
actual host-pool resource name, not a generic placeholder. With identifier
`finance`, region `use` and illustrative hash `abc123`:

| Resource | Generated name |
| --- | --- |
| Function App | `fa-avd-finance-shr-abc123-use` |
| Runtime storage | `saavdfinanceshrabc123use` |
| Application Insights (when monitoring is enabled) | `appi-avd-finance-shr-use` |
| Storage CMK identity (when CMK is enabled) | `uai-avd-finance-shr-storage-cmk-use` |
| Shared hosting plan | `asp-avd-shr-use` |

Only the app and storage carry the shared six-character hash, seeded by the
Function App subscription, owning resource group and full region. When generated
Storage needs compaction, the full application identifier also seeds that hash
for both resources. Cloud selects the region map, not the hash. The VM resource
group does not seed infrastructure names.
The CMK identity retains the application purpose and region independently of
any explicit storage-name override. Each app still has its own Insights component;
the Log Analytics workspace can be shared.

Already-valid generated names retain their existing scope hash. If generated
Storage exceeds 24 characters, the bundle shortens only its readable identifier
to the remaining budget, retaining a trailing `shr` token when space permits.
The app keeps its full identifier, but both generated names use the same
six-character hash of scope plus full application identifier. For example,
`entkerbhyb-22` in `usw2` produces `fa-avd-entkerbhyb-22-shr-<hash>-usw2`
and `saavdentkershr<hash>usw2` (24 characters). Similar compacted prefixes have
different identifier-aware hashes; deterministic hashes do not guarantee global
availability. Fixed convention components that leave no readable identifier room
still fail with an explicit override/shortening instruction.

**Existing infrastructure:** compaction changes the generated app name as well
as Storage's hash. If an older deployment already created that pair, supply its
existing names as overrides before redeploying to avoid creating another pair.
An explicit Storage override bypasses compaction and keeps the app's legacy scope
hash; an app override is never changed to force a matching suffix.

The **Advanced >
Infrastructure Naming > Override resource names** controls are available for
tagged and untagged host pools. Explicit app, storage and CMK identity names take
precedence; changing the app name does not rename its purpose-based Insights.
`locationAbbreviation` takes precedence over `vmsLocationAbbreviation`, then the
shared region map supplies a default.

To share a plan, create it in the first deployment, optionally selecting
`appServicePlanResourceGroupName` and `appServicePlanNameOverride`. Subsequent
deployments supply `existingAppServicePlanResourceId`; they do not create or
manage the plan. A common plan name does not automatically adopt an existing
resource. Coordinate plan ownership and use compatible region, OS and SKU
settings. Other add-ons can follow the same common-helper/create-or-existing
pattern, choosing their own application and shared-plan purposes.

**Naming change:** the former SHR-specific adapter and hashed Insights recipe
are removed. This is not an automatic migration of existing resources. Before
upgrading an existing deployment, compare resolved names and explicitly retain
app/storage/identity names or plan IDs where required. The Insights name now
follows the application identifier; retaining its previous hashed name is not
supported by a separate compatibility path. The internal deployment-operation
prefix and session-host VM naming patterns are unchanged.

Configure session-host naming patterns with the `SHNAME` token. For example:

- For `avdvm-001`, use `virtualMachineNameConv: 'SHNAME'` (no prefix/suffix)
- For `vm-avdvm-001`, use `virtualMachineNameConv: 'vm-SHNAME'`
- For `avdvm-001-vm`, use `virtualMachineNameConv: 'SHNAME-vm'`

Resource-group naming tags take precedence over defaults. When those tags are absent, the defaults are `SHNAME` for VMs, `SHNAME-osdisk` for OS disks, and `SHNAME-nic` for NICs.

**Token Reference:**

- `SHNAME` = Session host name (e.g., `avdvm-001` becomes `vm-avdvm-001`)
- `##` = Availability set index (e.g., `avset-01`, `avset-02`)

See the [Brownfield Example](#brownfield-deployment-example) below for a complete deployment scenario.

### 1. Create Template Spec (Optional but Recommended)

A template spec is a resource type for storing an Azure Resource Manager template (ARM template) in Azure for later deployment. Template specs enable you to share ARM templates with other users in your organization through Azure RBAC controls.

**Benefits of using template specs:**

- Standard ARM/Bicep templates without external dependencies
- Azure RBAC for access control (no SAS tokens required)
- Users can deploy without write access to the template source
- Integrates with existing deployment processes (PowerShell, Azure Portal, DevOps)
- **Custom portal forms** for guided deployment experience

For more information, see [Template Specs | Microsoft Learn](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/template-specs?tabs=azure-powershell) and [Portal Forms for Template Specs](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/template-specs-create-portal-forms).

**To create the Session Host Replacer template spec:**

1. Connect to the correct Azure environment where `<Environment>` equals 'AzureCloud', 'AzureUSGovernment', or the air-gapped equivalent:

   ```powershell
    Connect-AzAccount -Environment '<environment>'
   ```

2. Ensure your context is set to the subscription where you want to store the template spec:

   ```powershell
    Set-AzContext -Subscription '<subscription-id>'
   ```

3. From the repository root, execute the script with the core Template Specs disabled:

   ```powershell
   .\tools\New-TemplateSpecs.ps1 `
      -ResourceGroupName '<resource-group-name>' `
      -Location '<location>' `
     -createCustomImage $false `
     -createImageManagement $false `
     -createHostPool $false `
     -CreateAddOns $true
   ```

   Example:

   ```powershell
   .\tools\New-TemplateSpecs.ps1 `
      -ResourceGroupName '<resource-group-name>' `
     -Location 'eastus2' `
     -createCustomImage $false `
     -createImageManagement $false `
     -createHostPool $false `
     -CreateAddOns $true
   ```

This publishes **AVD Session Host Replacer** with its custom UI form in the specified resource
group. Publishing does not deploy the add-on.

### 2. Deploy Infrastructure

Use the published Template Spec portal form for the first deployment. Use PowerShell with the
exported parameter file for subsequent deployments.

#### Option 1: Deploy via Azure Portal (Recommended)

The custom UI form provides a guided experience with tooltips and validation:

1. Navigate to **Template Specs** in the Azure Portal
2. Select the **sessionHostReplacer** template spec
3. Click **Deploy**
4. Fill out the form with your configuration:
   - **Basics**: Host pool selection, location
   - **Replacer Configuration**: Execution settings, replacement mode, schedule
   - **Identity**: Domain join configuration
   - **Session Hosts**: VM configuration, image, networking
   - **User Profiles**: FSLogix settings (optional)
   - **Infrastructure**: Replacer resource group (defaults to the hosts RG), App Service Plan, encryption, zero trust networking
   - **Monitoring**: Application Insights, Log Analytics workspace
   - **Advanced**: Resource-name overrides, session-host naming and resource tags (optional)
5. Review and click **Create**

For Azure Files with Office containers, supply
`fslogixLocalOfficeStorageAccountResourceIds` and, when remote Profile accounts are used,
`fslogixRemoteOfficeStorageAccountResourceIds`. Each Office array must contain separate
accounts paired with its Profile array in identical shard-group order. Verify the exported
parameters before enabling replacements. Existing shared-account Office data is not moved;
finish the storage/data transition before updating SHR, and follow existing stopped-operation
and active-cycle configuration precautions. Replacements receive both role mappings.
See [upgrade precautions](../../../docs/design.md#separate-profile-and-office-azure-files-accounts).

Portal exports and replacement deployments use `fslogixLocalProfileStorageAccountResourceIds` and
`fslogixRemoteProfileStorageAccountResourceIds` directly, with empty arrays as defaults.
Generic local/remote account aliases and legacy container labels are no longer accepted.
Use `ProfileContainer`, `ProfileOfficeContainer`, `CloudCacheProfileContainer`, or
`CloudCacheProfileOfficeContainer`. `fslogixOSSGroups` contains ordered group names for per-group
ObjectSpecific settings, not Entra object IDs used by the storage NTFS provisioning command.
With session-host FSLogix configuration enabled, nonempty OSS groups require
`ActiveDirectoryDomainServices` or `EntraDomainServices`. Current `EntraKerberos-Hybrid` creates
Entra-only joined hosts and rejects OSS even for synchronized AD groups. Use permission-based
sharding without Cloud Cache or use unsharded Cloud Cache; see
[the OSS identity boundary](../../../docs/features.md#object-specific-settings-and-session-host-identity).
Set `fslogixShardOptions` to the actual existing Azure Files sharding mode in parameter files;
its compatibility default is `None`. See [Cloud Cache and sharding](../../../docs/design.md#cloud-cache-and-sharding).

Before upgrading, stop new initiations and follow the active-cycle configuration precautions.
Republish the additional-host Template Spec and update SHR together; update an external
`sessionHostTemplateSpecResourceId` when one is supplied. Rename old generic account keys to
their explicit Profile counterparts and regenerate/review the Portal parameter export.
Resource-group tag names and shard order are unchanged. This does not migrate data, resize
accounts, or convert legacy/v2 storage. See the
[consumer contract migration](../../../docs/design.md#consumer-contract-migration-and-consistency).

The FSLogix container-size default is **30,000 MB**, matching the
[documented FSLogix default](https://learn.microsoft.com/en-us/fslogix/how-to-configure-profile-containers).
The Portal preserves an existing container-size tag instead of replacing it with that default.
Integrity monitoring defaults on; explicit selections remain configurable.
`diskSizeGB` accepts `0`, `32`, `64`, `128`, `256`, `512`, `1024`, or `2048`, matching the
session-host template. Zero inherits the image default; explicit sizes must accommodate the image.

The form automatically validates inputs and provides helpful descriptions for each parameter.

For an isolated per-pool rebuild boundary, select an existing **Session Host Replacer Resource
Group** on **Infrastructure**. Shared resource selections remain independent. This does not move
an existing deployment, and deleting the RG also deletes SHR operation/recovery state; do not
delete it during outstanding work. See [placement and safe rebuild prerequisites](docs/deployment-guide.md#dedicated-replacer-resource-group).

##### Brownfield Deployments with Custom Naming

For brownfield deployments with non-standard host pool naming (e.g., `prod-avd-hostpool-01` instead of `vdpool-avd-prod-eus`), use the **Custom Naming (Advanced)** step:

1. On the **Advanced** step, check **Infrastructure Naming > Override resource names**
2. Provide only the infrastructure names that need overrides:
   - **Function App Name**: (Optional) Globally unique name, 2-60 chars, alphanumeric and hyphens. Example: `func-avdshr-prod-eus2`
   - **Storage Account Name**: (Optional unless the generated name is too long) Globally unique name, 3-24 chars, lowercase alphanumeric only. Example: `stavdshrprod`
   - **Application Insights**: When monitoring is enabled, its name is generated automatically.
     It uses the shared convention, host-pool identifier, `shr` purpose and region,
     without a hash. A custom Function App name does not change it.
3. Fill out the **Session Host Resource Naming** section:
   - **Virtual Machine Naming Convention**: (Required) Pattern with `SHNAME` token. Example: `vm-SHNAME`
   - **OS Disk Naming Convention**: (Required) Pattern with `SHNAME` token. Example: `disk-SHNAME`
   - **Network Interface Naming Convention**: (Required) Pattern with `SHNAME` token. Example: `nic-SHNAME`
   - **Availability Set Naming Convention**: (Required) Pattern with `##` token. Example: `avset-##`

**Token Reference:**

- `SHNAME` = Session host name (e.g., `avdvm-001` becomes `vm-avdvm-001` with `vm-SHNAME` pattern)
- `##` = Availability set index (e.g., `01`, `02` becomes `avset-01`, `avset-02` with `avset-##` pattern)

**Critical:** Session host naming conventions MUST match your existing VMs! The form includes:

- Built-in validation for global uniqueness (Function App, Storage Account)
- Token validation (SHNAME and ## tokens required in naming patterns)
- Helpful examples and warnings

**When to use Custom Naming:**

- Host pool name doesn't follow standard patterns (`vdpool-*` or `*-vdpool`)
- Existing session hosts use non-standard naming
- You want explicit control over resource naming
- Deploying to existing infrastructure with specific naming requirements

**When Custom Naming is NOT needed:**

- Host pool follows standard patterns: `vdpool-avd-prod-eus` or `avd-prod-eus-vdpool`
- Session hosts follow the default pattern: `avdvm-001`, with related resources named `avdvm-001-osdisk` and `avdvm-001-nic`
- You're comfortable with automatically-derived names

#### Option 2: Deploy via PowerShell

```powershell
# Set parameters
$params = @{
    resourceGroupName = "<resource-group-name>"
    location = "eastus2"
    hostPoolResourceId = "<host-pool-resource-id>"
    # Optional: Pre-authorize Graph cleanup before the first run, required for native Entra join.
    # The identity must be in the same Azure region as the Function App.
    sessionHostReplacerUserAssignedIdentityResourceId = "<managed-identity-resource-id>"
    # ... other parameters
}

# Deploy using Template Spec
New-AzResourceGroupDeployment -ResourceGroupName $params.resourceGroupName `
    -TemplateSpecId "<template-spec-version-resource-id>" `
    -TemplateParameterObject $params

# OR deploy directly from bicep file
New-AzResourceGroupDeployment -ResourceGroupName $params.resourceGroupName `
    -TemplateFile ".\deployments\add-ons\sessionHostReplacer\main.json" `
    -TemplateParameterObject $params
```

#### Brownfield Deployment Example

**Recommended approach:** Use the Azure Portal with the custom UI form's **Custom Naming (Advanced)** step. The form provides built-in validation, helpful tooltips, and prevents common mistakes.

**PowerShell alternative:** For automation or CI/CD pipelines, you can deploy via PowerShell with naming override parameters:

Example deployment for an existing host pool with non-standard naming:

```powershell
# Existing environment details
$existingHostPoolId = "<host-pool-resource-id>"
$existingVMResourceGroupId = "<session-host-resource-group-resource-id>"
$existingKeyVaultId = "<credentials-key-vault-resource-id>"
$existingSubnetId = "<session-host-subnet-resource-id>"

# Deploy Session Host Replacer with naming overrides
$params = @{
    # Required - brownfield references
    hostPoolResourceId = $existingHostPoolId
    virtualMachinesResourceGroupId = $existingVMResourceGroupId
    credentialsKeyVaultResourceId = $existingKeyVaultId
    virtualMachineSubnetResourceId = $existingSubnetId
    
    # Required - naming overrides for non-standard host pool name
    functionAppNameOverride = "func-avdshr-prod-eus2"
    storageAccountNameOverride = "stavdshrprod"
    
    # Required - session host naming (MUST match existing VM naming!)
    # Existing VMs: vm-avdvm-001, vm-avdvm-002, etc.
    virtualMachineNameConv = "vm-SHNAME"
    virtualMachineDiskNameConv = "disk-SHNAME"
    virtualMachineNicNameConv = "nic-SHNAME"
    availabilitySetNameConv = "avset-##"
    
    # Required - session host configuration
    sessionHostNamePrefix = "avdvm"
    imageReference = @{ publisher = "MicrosoftWindowsDesktop"; offer = "windows-11"; sku = "win11-25h2-avd" }
    virtualMachineSize = "Standard_D4ads_v6"
    identitySolution = "ActiveDirectoryDomainServices"
    domainName = "corp.contoso.com"
    
    # Optional - replacement strategy
    replacementMode = "SideBySide"
    targetSessionHostCount = 0  # Auto-detect from current pool
    enableShutdownRetention = $true
    shutdownRetentionDays = 3
    
    # Device cleanup (requires Graph permissions; Entra cleanup is mandatory
    # for DeleteFirst when identitySolution selects an Entra join)
    removeEntraDevice = $true
    removeIntuneDevice = $true
}

New-AzResourceGroupDeployment -ResourceGroupName "<resource-group-name>" `
  -TemplateFile ".\deployments\add-ons\sessionHostReplacer\main.json" `
    -TemplateParameterObject $params
```

**Key differences for brownfield:**

- No dependency on how the host pool was originally created
- Works across subscriptions (function app, host pool, and VMs can all be in different subscriptions)
- Naming overrides prevent issues with non-standard host pool names
- Existing session hosts must be tagged to opt-in (see [Tag Session Hosts](#4-tag-session-hosts-for-automation))

### 3. Restart Function App (Required After Graph Permission Grant)

If you granted Graph API permissions **after** deployment (e.g., using system-assigned identity), the managed identity needs to pick up the new permissions:

1. **Stop** the Function App completely
2. Wait **2-3 minutes** for Azure AD token cache to clear
3. **Start** the Function App
4. Verify permissions appear in Application Insights logs

> **Why this is necessary:** Function Apps cache Azure AD tokens. Restarting ensures the new Graph API permissions are included in fresh tokens.
>
> **Note:** This step is only required if you granted Graph permissions after deployment. If using a user-assigned identity with pre-granted permissions, this step can be skipped.

### 4. Tag Session Hosts for Automation

Session hosts must be tagged to opt-in to automatic replacement:

```powershell
$vmName = "<vm-name>"
$resourceGroup = "<session-host-resource-group>"

Update-AzTag -ResourceId "/subscriptions/<subscription-id>/resourceGroups/$resourceGroup/providers/Microsoft.Compute/virtualMachines/$vmName" `
    -Operation Merge `
    -Tag @{
        "IncludeInAutoReplace" = "true"
        "AutoReplaceDeployTimestamp" = (Get-Date).ToString("o")
    }
```

> **Tip:** You can also set these tags in your session host deployment template to automatically opt in new hosts.

## How It Works

### Replacement Triggers

The Session Host Replacer operates in **Image-Version-Based Replacement** mode:

- Replaces session hosts when their image version differs from the latest available version
- Use this to ensure all hosts run the latest OS/application patches
- Replacement happens whenever a new image is published (subject to optional delay)
- **Ringed Roll-out Support**: Use `replaceSessionHostOnNewImageVersionDelayDays` to stage adoption
  based on image publication time (0-30 days). Validate the exact candidate in a dedicated,
  representative pilot host pool before production. A delay is not an approval gate: use the
  excluded-candidate promotion workflow below, or hold production SHR until explicit pilot approval.
  Follow the [Monthly Image Operations operator's guide](../../../docs/monthly-image-operations.md)
  for the air-gapped release workflow, exact-version checks, and troubleshooting.
- **Rollback Protection**: By default, the function will not replace hosts if their current image version is newer than the latest available version. Set `allowImageVersionRollback` to true to override this behavior

### Pilot Image Selection and Promotion

`includeExcludedImageVersions` is an opt-in **per-SHR** setting for dedicated pilot/validation
pools. It defaults to `false` and becomes the Function App setting `IncludeExcludedImageVersions`.
The Portal checkbox is **Pilot Pool: Include Images Excluded from Latest**.

| Gallery definition reference | Selection |
| --- | --- |
| Production: `includeExcludedImageVersions=false` | Highest numeric `major.minor.patch` version not excluded globally or in the target region, with completed regional replication |
| Pilot: `includeExcludedImageVersions=true` | Highest numeric `major.minor.patch` version regardless of global/regional exclusion flags, with completed regional replication |
| Specific gallery version reference | Stays pinned; the pilot option does not retarget it |
| Marketplace reference | Existing marketplace selection is unchanged |

Gallery ordering is numeric, not creation/publication-date or lexical order: `1.0.10` is newer
than `1.0.9`, even if `1.0.9` was published more recently. Publication date still controls the
configured rollout delay. Pilot selection does not bypass that delay, rollback protection,
regional replication, drain rules, health validation, or capacity safeguards.

**Upgrade note:** Earlier SHR releases sorted gallery versions by publication date and could fall
back past regional exclusions when no normal candidates existed. Upgrade both pilot and production
SHR code before relying on this release gate. Review the numeric target before resuming automation;
it can differ from the previously selected target. With pilot selection disabled, no eligible
version now means no image-based replacement, not an exclusion-bypassing fallback.

Use the same image definition in pilot and production:

1. Deploy the updated SHR code and persist `includeExcludedImageVersions=true` only in the pilot's
   deployment parameters. Keep it `false` for every production consumer. A runtime-only setting
   change does not install updated code and can be overwritten by template redeployment.
2. Build a higher numeric candidate with Image Build's `imageVersionExcludeFromLatest=true`.
   Set this **before publication**, not afterward; otherwise production might adopt it first.
3. Let pilot SHR adopt the excluded candidate. Validate the exact version's user/application
   behavior and record approval. SHR health checks are not business acceptance.
4. After approval, clear **Exclude from latest** on that same gallery version and any applicable
   regional exclusions. Confirm it is the highest eligible replicated version for production;
   do not rebuild or publish a different "production" image.
5. Monitor production adoption. Clearing a global exclusion releases the version to **all**
   eligible consumers, not one pool at a time. Use explicit Function App holds when per-pool
   release windows or sequential approval are required.

For an existing, already upgraded pilot Function App, preview the operational setting change:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1 `
    -FunctionAppName '<pilot-shr-name>' `
    -ResourceGroupName '<operations-resource-group>' `
    -IncludeExcludedImageVersions $true `
    -WhatIf
```

Remove `-WhatIf` only after review. Keep the corresponding deployment parameter in sync.
The helper review, `SETTINGS`/`IMAGE_SELECTION` traces, and workbook **Pilot Image Selection Policy**
table expose the configured policy. Do not promote another candidate during validation.
See the [monthly operator guide](../../../docs/monthly-image-operations.md) and Microsoft's
[gallery version guidance](https://learn.microsoft.com/en-us/azure/virtual-machines/image-version).

### Target Session Host Count

The `targetSessionHostCount` parameter defines your desired host pool size with two modes:

#### Explicit Count Mode

Set to a specific number (e.g., 100) to maintain that exact count throughout replacement cycles:

- Function always tries to maintain this specific number
- Does not adapt to manual scaling changes
- Best for static host pools with predictable capacity needs

#### Auto-Detect Mode (Recommended)

Set to `0` to automatically capture the current count when a replacement operation begins:

- Function captures registered and unresolved recovery hosts at operation start
- This count is retained while the operation's authorized batches finish
- The next operation captures the new current count rather than reusing the previous operation's target
- **Perfect for dynamic scaling plans**: Function adapts to whatever count your scaling plan has set
- **Manual scaling compatible**: Make temporary adjustments between image updates

**Example scenario with auto-detect**:

1. Scaling plan maintains 50 hosts during normal operations
2. New image version is detected
3. Function captures "50" as target for this replacement cycle
4. Function replaces all 50 hosts while maintaining that count
5. After replacement completes, scaling plan increases to 75 hosts
6. Next image update will use "75" as the target

Auto-detect mode is supported in both replacement modes. In DeleteFirst mode, the captured target is persisted with the recovery state so retries continue toward the same cycle target.

**Positive target changes are accepted during an active operation.** Increases and decreases
do not stop reconciliation merely because the count changed. An existing deployment, cleanup
intent and active batch retain their authorization; a count update does not cancel or rewrite them.
SideBySide adopts the requested target at the next scheduled, health- and handoff-checked batch
boundary. DeleteFirst finishes its authorized batch and uses the new target in the next operation.
Capacity floors, buffer space, image-replica ceilings and user-session protection still apply.
Reducing the target may require more than one batch; it does not immediately delete excess hosts.

Setting the target to `0` preserves the active operation's effective target, including an initiating
explicit target before its first batch. Auto-detection resumes on the next operation, rather than
counting temporary SideBySide duplicates. The configuration helper updates app settings but does
not inspect operation state: an accepted update is a requested target, not proof of immediate resizing.
`TARGET_UPDATE` logs record the previous and new effective targets when an authorized boundary adopts
the change. Keep the matching deployment parameters in sync.

New operations record their original configured target separately from the effective batch target
so other protected settings remain fingerprinted. Existing operations can retain their fingerprint
after a target change when it can be verified against the saved effective target or auto-detect
configuration. If an older operation has no checkpointed target and its original explicit value
cannot be verified, restore that value or finish it before upgrading; the worker does not guess.
An operation already stopped by the old count-change guard still requires the
[preview-first recovery procedure](#recover-a-stopped-operation); it is not resumed automatically.
Normal recovery now permits target-only changes but preserves saved intents and the active target.
Do not delete state or rewrite a fingerprint to bypass unrelated configuration checks.

### Tag Schema

Session hosts use these tags for automation:

| Tag | Purpose | Example Value | When Set |
| --- | --- | --- | --- |
| `IncludeInAutoReplace` | Opt-in to automation | `true` | At deployment or manually |
| `AutoReplaceDeployTimestamp` | Birth timestamp for tracking | `2024-12-01T10:00:00Z` | At deployment |
| `AutoReplacePendingDrainTimestamp` | When draining started | `2024-12-15T14:30:00Z` | When placed in drain mode |
| `AutoReplaceShutdownTimestamp` | When host was shutdown (SideBySide with retention) | `2024-12-20T16:00:00Z` | When shutdown for retention |
| `ScalingPlanExclusion` | Exclude from scaling | `SessionHostReplacer` | Set at deployment and before retirement; missing protection is repaired during retirement and retention. Administrator-owned values are preserved. Only SHR-owned values on exact-image validated, online, non-draining, non-retained hosts are released |

## Canonical Replacement Flow

The [canonical Session Host Replacer flow](docs/replacement-flow.md) is the authoritative
reference for:

- Shared inventory, image, scaling-plan, and readiness evaluation.
- SideBySide deployment, validation, drain, retention, and removal sequencing.
- DeleteFirst capacity floors, exact-name replacement, and single-host restrictions.
- The DeleteFirst 60-minute pre-RampUp, RampUp, and Peak destructive-work freeze and SideBySide
  active-target capacity checks.
- Progressive batch growth and mode-specific ceilings.
- Durable pending-host recovery after interruption, deployment failure, or delayed registration.
- Final fresh-state deletion checks and definitive deletion verification.

This README intentionally does not duplicate those state machines. It owns deployment,
configuration, monitoring, maintenance, and troubleshooting guidance.

## Roll Back to Shutdown-Retention Hosts

**Roll back with one command and one confirmation** from the repository root in a signed-in
PowerShell 7.4+ session:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Invoke-SessionHostRollback.ps1 `
  -FunctionAppName <function-app-name> `
  -FunctionAppResourceGroupName <function-app-resource-group>
```

The command discovers retained hosts **in this host pool**, shows the image and affected hosts,
and validates the plan before stopping SHR. It starts hosts in batches of up to ten concurrent
start requests, waits for AVD health, restores session acceptance, removes retention/drain controls,
and re-enables management. It drains and excludes the bad-image hosts from SHR and, when configured,
autoscale. Existing sessions are not signed out and no VMs are deleted; validate user access and
remove the drained bad-image hosts later through your approved process.

SHR restarts **pinned to the restored image for this pool only**. Gallery exclusions and other
pools are unchanged. The command preserves durable recovery evidence and conditionally supersedes
an interrupted operation only when its checkpointed deployments are fully provisioned and
registered, with no pending cleanup/recovery work.

- Add `-WhatIf` for a read-only preview.
- If multiple retained image generations exist, the error lists them. Rerun with
  `-ImageVersion <major.minor.patch>`; `-SessionHostName` optionally limits restored hosts.
- Guided resume requires enough healthy known-good hosts to meet the configured target
  (or the current managed count in auto-detect mode), Table data access, and private-network
  connectivity to SHR storage. It supports retained versions of the pool's configured Compute
  Gallery image definition, not marketplace images or cross-definition migrations.
  Unfinished ARM deployments, cleanup, maintenance, or recovery
  mappings block it **before stopping SHR**. Add `-RestoreOnly` for emergency restoration instead:
  restored hosts remain excluded, other hosts are untouched, and SHR remains stopped.
- On a failure after stopping SHR, the command keeps it stopped and prints the phase, started
  and restored hosts, and the retry command. Resolve the error and rerun that command; its pool
  checkpoint supports interrupted restoration. Do not redeploy SHR while this pin is in use:
  deployment parameters can overwrite the pinned `SessionHostParameters`.

**Remove the pin and resume normal image updates** after publishing a corrected higher version
or excluding the bad version:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Invoke-SessionHostRollback.ps1 `
  -FunctionAppName <function-app-name> `
  -FunctionAppResourceGroupName <function-app-resource-group> `
  -ResumeLatest
```

This restores gallery-definition selection, checks the currently selected eligible version,
and refuses to unpin if it would select a known bad image recorded by the rollback. It leaves
bad-image hosts drained/excluded. The `ShutdownRetentionRollback` app setting retains recovery
history; a `FollowingLatest` status means the image reference is no longer pinned.
No `AllowImageVersionRollback` change is needed: those hosts
are deliberately outside SHR management. `-StopFunctionApp` remains accepted for compatibility,
but stopping and restarting are now automatic in the default guided workflow. Use `-RestoreOnly`
for the earlier stop-after-restoration behavior. `-PassThru` now returns one operation summary
with `RestoredHosts`, `DrainedHosts`, `Image`, and `FunctionAppState`, rather than one object per host.

## Two-Timer Execution

SHR has one execution model: an initiation timer and a mode-specific reconciliation timer.
SideBySide reconciles every five minutes, staggered one minute after the initiation minute offset;
DeleteFirst retains every-minute reconciliation. New batch authorization lasts 15 minutes for
SideBySide or five minutes for DeleteFirst. The worker ownership lease remains 30 minutes.
See [timer schedule guidance](docs/deployment-guide.md#timer-schedule-guidance) for exact expressions,
custom-schedule behavior and upgrade requirements.
Deploy the complete SHR template; changing only an app setting or uploading one script does not
install this model. See the [execution overview](../../../docs/session-host-replacer.md#the-design-in-one-minute).

The `session-host-replacer-initiator` timer authorizes a replacement batch and selects an exact image.
The `session-host-replacer-worker` reconciliation timer then monitors deployment, validates health, releases
eligible hosts to autoscale and safely removes the approved old hosts without waiting for the next
initiation tick. It uses the same Function App, identity, storage account and lifecycle engine. Another
batch still requires the initiation schedule. This is not a new image-validation add-on.

When no operation is active, the timer first performs a read-only work assessment using the shared
planner. An existing same-image pool with no replacement or SHR-owned recovery work creates no
operation, even when autoscale has stopped hosts that lack SHR validation evidence.
The reconciler performs only the operation lookup when no active work exists; it does not
inventory the pool, select images or run the lifecycle engine. Pending capacity, replacement validation,
handoff, deployment or recovery work still reaches the worker.
Successful idle reconciliation emits no routine SHR application logs. State-read failures,
active work and stopped-operation observations remain visible. Native Functions invocation
telemetry remains enabled and supplies the workbook's timer-health/frequency views; absence
of an SHR timer message is not evidence that an idle worker failed to run.
Maintenance requests and shutdown-retention inventory conservatively retain worker processing.
Existing authorized operations resume on reconciliation ticks, independently of the initiation schedule.
After deploying this behavior, verify a scheduled tick against an existing scaled-down same-image
pool logs `Host pool is idle` and inventory/image snapshots without a new operation. Then verify due capacity/image work
starts a durable operation and active deployment/drain work continues between initiation ticks.

An older no-work operation can finish on its next worker tick only when it has no checkpointed
old-host scope, deployment intent/replacement names, recovery mappings, cleanup, maintenance,
retention, or SHR-owned host protection. It does not wake, validate, or recreate original hosts.
The next initiation tick can then select a newer eligible image. Installing SHR alone does not
force same-image replacement; explicit capacity and image-policy changes still drive planning.
Replacement registration/readiness checks use the checkpointed replacement names, not every
original host sharing the image. Fresh full-fleet capacity checks still gate retirement.

Republish the updated Template Spec and redeploy SHR with the same effective settings to apply
the code fix to an existing app; a repository commit does not update deployed code. Preserve
continuation/recovery state. Do not delete it or fabricate validation tags to bypass safety.
Already stopped `NeedsAttention` operations still require the documented checked recovery.

In **SideBySide**, that next scheduled batch does not have to wait for the previous old hosts to
finish draining. Once the previous replacements are healthy, registered and handed back to
autoscale, a later tick can authorize another deployment batch within the same pinned operation.
The worker continues retiring all previously authorized old hosts safely. A target of 20 and batch
ceiling of 10 can therefore deploy two batches while old hosts remain occupied, temporarily reaching
40 VMs. Batch-size and temporary-capacity ceilings still apply; quota and subnet capacity must allow
the surge. **DeleteFirst** still completes the current retirement/redeployment batch first.
See the [canonical deployment and retirement gates](docs/replacement-flow.md#sidebyside-deployment-and-retirement-are-separate-gates).

Gallery-backed deployments also have an automatic **20 VMs per regional image replica** ceiling.
SHR queries the selected exact version live before planning, including continuation passes, and
uses the smaller of this ceiling and existing batch allowances. Missing replica data, incomplete
replication or failed queries block new planning and are logged. Marketplace behavior is unchanged.
See the [live replica safeguard](docs/replacement-flow.md#live-gallery-replica-safeguard) for recovery,
shallow-replication restrictions and the `IMAGE_REPLICA_CAP` / batch/submission logs.

See [timer sequencing and coordination](docs/replacement-flow.md#two-timer-execution) for operation scope,
duplicate/crash handling, deadlines and lease behavior.

### Two-Timer Operations

Timer triggers are native to the Functions runtime. SHR no longer uses a queue binding, extension
bundle, prebuilt queue-extension package, queue endpoint or queue data-plane role.
Blob host storage and Table state access remain required, including managed identity and private
connectivity. Target-cloud runtime support still requires a live pilot.

Use the [upgrade procedure](docs/deployment-guide.md#upgrading-an-existing-deployment) for existing apps.
It preserves active durable operations rather than clearing them. The existing worker function name
is retained and its binding is changed to a timer, so an old queue listener is not left alongside it.

To hold **new batches** while allowing an active batch to finish, use the configuration helper:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1 `
    -FunctionAppName '<shr-name>' `
    -ResourceGroupName '<shr-resource-group>' `
    -InitiationEnabled $false
```

Use `$true` to resume initiation. App-setting changes restart the app, so an interrupted worker may
wait for its lease to expire before continuing. Persist the matching `initiationEnabled` parameter
for later redeployments. **Stopping the Function App stops both functions**; it does not cancel ARM
deployments, undo drain/deletion or disable autoscale.

Monitor `CONTINUATION |` logs and the operation's status/deadline. Transient failures preserve
resumable work; new-policy no-progress expiry blocks expansion while guarded recovery continues.
Confirmed unsafe states still require attention. Start with the
[operator triage and recovery steps](docs/operator-guide.md).
Partially executed or ambiguous work still requires explicit recovery. A corrected template reference
can take the checked automatic path below; the timer never silently discards an active batch.
Timer invocations do not use queue retries or poison handling. A transient failure before state
ownership is acquired is retried by the next timer tick. An interrupted owner may delay progress
until its 30-minute lease expires. Polling, restarts and leases mean the configured reconciliation
cadence is not a completion-time guarantee.

### Automatic recovery of a rejected template submission

After deploying the updated SHR code, a wrong `SessionHostTemplate` reference does not normally
require Table edits or a recovery script:

1. In the Function App's **Environment variables** (app settings), correct `SessionHostTemplate` to
   the **session-host VM Template Spec** resource ID, not the SHR infrastructure Template Spec.
   Save the change. App-setting changes restart the app; another restart is not a state reset.
2. Keep `InitiationEnabled=true` and wait for the next configured initiation invocation.
   The reconciler does not authorize automatic supersession.
3. Check Application Insights for `Superseded rejected operation` followed by a fresh operation
   initiation (or the idle message if nothing remains to do).

Persist the matching `sessionHostTemplateSpecResourceId` deployment parameter so a redeployment
does not undo the correction. This is not a new Portal button or an HTTP recovery endpoint.

The timer automatically replans only a **rejected first SideBySide deployment** with a saved
validation/HTTP 400 failure, an expired worker lease, and proof that **only the template reference
changed** among the protected settings. It checks both ARM's deployment inventory and the exact
deployment lookup. It also verifies the original pinned template predates the attempt and could
not accept the saved parameters; a generic HTTP 400 alone is not proof of submission rejection.
It verifies that no planned replacement VM or AVD registration exists, and refuses
missing/unhealthy/draining old batch hosts, pending cleanup/maintenance, and drain/retention/SHR-owned
scaling-exclusion tags. Read failures and malformed inventory or recovery mappings fail closed.
Accepted deployments, even failed ones, later batches, unchanged bad configuration, DeleteFirst,
and other protected-setting changes still require explicit recovery.

Name reservations are written before deployment submission. Reservations matching only the rejected
request's target names and VM IDs are preserved for fresh planning; they are not erased or mistaken
for proof that VMs were created. Other pending mappings block automatic replanning.

Before replacing the active operation, SHR saves its complete failed state in the existing
`shrContinuation` table under `<pool-key>-superseded-<operation-id>`, then conditionally marks the
active row `Superseded` using its ETag. The next operation records `SupersedesOperationId` and uses
fresh image selection, current settings, and a new initiation deadline. The old attempt is **not**
marked completed. Crashes or conditional-write conflicts cannot authorize duplicate operations;
the reconciler cannot resume a superseded attempt, even before the fresh operation is created.
The archive contains deployment parameters and must receive the same restricted Table access as
the active operation. The automatic supersession check never changes VM/AVD resources or clears recovery mappings;
the fresh worker still applies the normal readiness, capacity and cleanup gates.

### Change the active rollout target

Use [Request-SessionHostReplacerImageChange.ps1](tools/Request-SessionHostReplacerImageChange.ps1)
to preview and request an exact same-definition gallery version for future batches. This is a
durable operator request, not an app-setting edit or restart. SideBySide can switch after deployment
health and scaling handoff while old hosts continue draining; fresh scheduled authorization is
still required. See the [command and safety contract](docs/replacement-flow.md#change-the-rollout-image).

### Recover a stopped operation

Recovery is a **guarded resume of the same operation**, not an automatic fix for its root cause.
Recognized transient failures in `Running` normally use later worker ticks without this command.
Start with the [outage decision table](docs/operator-guide.md#connectivity-outage-when-should-i-intervene)
and [when to extend the progress window](docs/operator-guide.md#when-to-use-the-deadline-extension).

Recognized domain-join credential failures now stop **before failed-resource/history cleanup**.
Bounded extension instance-view evidence is captured opportunistically; unavailable diagnostics
do not block retry. For generic errors, use the
[explicit guest-log collector](docs/operator-guide.md#collect-guest-logs-when-deployment-errors-are-generic).
It requires separate privileged VM access and never runs automatically.
Correct the account/credentials source, then explicitly preview/apply
`-AcknowledgeCredentialFix` using the
[credential recovery procedure](docs/operator-guide.md#domain-join-credential-failure).
Other failed deployments retain guarded cleanup/retry; successful ARM deployment with missing
registration still waits for readiness. To notify operators on first observed failure, separately
deploy the [Action Group alert](docs/alerts-guide.md#deploy-the-first-failure-notification);
notifications are not configured by the main template.

For cases outside the automatic path, use
[Repair-SessionHostReplacerOperation.ps1](tools/Repair-SessionHostReplacerOperation.ps1) instead of
editing Table entities by hand. Run it from the repository root in PowerShell **7.4 or later**,
signed in through `Connect-AzAccount` to the Function App subscription. The operator needs Function
App read/config-list/stop/start, deployment/VM/AVD/Template Spec read permissions, **Storage Table
Data Contributor**, and network/DNS access to the configured Table endpoint. Private endpoints are recommended,
not required: public-endpoint deployments must allow the operator's access through their
configured public-access/firewall rules; private-endpoint deployments need private DNS/routing.
A storage firewall or 403 is a prerequisite failure, not a reason to bypass the approved network
restrictions or use account keys.

**1. Preview.** Fix the original connectivity/permission problem or restore the initiating settings,
then run:

```powershell
$recovery = @{
    FunctionAppName = '<shr-name>'
    ResourceGroupName = '<shr-resource-group>'
}
.\deployments\add-ons\sessionHostReplacer\tools\Repair-SessionHostReplacerOperation.ps1 @recovery
```

**2. Apply after reviewing the preview.** The command prompts before changing Azure:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Repair-SessionHostReplacerOperation.ps1 @recovery -Apply
```

Apply stops the app, rechecks the settings/operation/lease/deployments, backs up both state records
to a new restricted-access folder under `customer/shr-recovery/`, conditionally updates the same
operation using its ETag, verifies the exact saved state, and requests app startup. It does not
delete state, create a different operation, or directly invoke either function.
**The next reconciliation tick can resume work after startup**, independently of the
initiation schedule.
Normal health, capacity, image and cleanup gates remain in force. Confirm host startup, worker
progress and scaling handoff in Application Insights; a successful state update is not proof of
replacement completion.

Backups include the saved deployment request and can contain credentials and registration tokens.
Keep them private; do not attach them to issues, copy them into tracked folders, or commit them.
Use `-BackupDirectory` to choose another approved local parent directory. `-WhatIf -Apply` performs
the read-only checks without stopping the app, writing backups or changing state.

#### Correcting a wrong session-host Template Spec

If `SessionHostTemplate` pointed to the SHR infrastructure template instead of the **session-host
VM template**, correct `sessionHostTemplateSpecResourceId` in the deployment parameters and the
resulting app setting first. Prefer the
[automatic timer reconciliation](#automatic-recovery-of-a-rejected-template-submission) above.
The following explicit command remains available when a reviewed same-operation repair is needed;
a restart alone does not clear the failed operation.

Add **`-RepairTemplateReference` to both commands**:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Repair-SessionHostReplacerOperation.ps1 @recovery -RepairTemplateReference
.\deployments\add-ons\sessionHostReplacer\tools\Repair-SessionHostReplacerOperation.ps1 @recovery -RepairTemplateReference -Apply
```

This narrow repair requires the first SideBySide deployment, a saved validation/HTTP 400 failure,
no ARM deployment record, no target VM or AVD registration, and proof that **only the template
reference changed** among the fingerprinted settings. It resolves the corrected Template Spec using
SHR's existing version-selection helper and checks that its parameter contract accepts the saved
request. It changes only the saved template link and configuration fingerprint in addition to
normal recovery fields. The pinned image, host names, request parameters, generation and progress
remain intact. Expired credentials or registration tokens in the saved request need separate review.

If the deadline expired, explicitly approve `-ExtendDeadlineHours 24` on both preview and apply.
The command never extends a deadline silently.

If any check fails, stop and inspect the error; do not delete the Table rows or mark the operation
complete. Cleanup intents, unstarted batches, other configuration changes, and template repairs
after deployment acceptance require manual recovery. After an apply failure, verify the app is
stopped and inspect the backup/current state before retrying; successful writes are not rolled back.
For manual recovery, hold initiation, stop the app, wait for the lease to expire, preserve restricted
copies of both state records, and review ARM work, AVD health/sessions and the initiating configuration.
Only resume the same approved operation with an ETag-conditional update after that review; preserve
its ID, image, batch names, deployment intent and recovery mappings. Never clear exclusions to bypass
readiness.

Before production use, exercise a sparse initiation schedule, slow/unhealthy registration,
concurrent timers, a worker crash after ARM acceptance, drain periods, scaling-phase changes,
retention, an initiation hold and maintenance-window expiry in an isolated pool. Live managed identity,
private Blob/Table DNS, Portal rendering and target-cloud runtime availability require separate verification;
offline tests do not establish deployment success.

For the SideBySide pilot, also keep users on the first old-host batch and verify that the next
scheduled tick can deploy another batch after replacement health and scaling handoff, without
waiting for those users' grace period. Confirm that worker-only wake-ups never add a batch,
an initiation hold prevents further authorizations, unhealthy replacements block advancement, and
the configured batch and twice-target capacity ceilings hold. Test a restart with an unconsumed
authorization and verify that it cannot be reused for a different operation or batch.

## Configuration

### Function App Runtime

| Setting | Default | Description |
| --- | --- | --- |
| `powerShellVersion` | `7.4` | PowerShell worker version used by the Function App. The Template Spec form attempts to discover GA and preview versions available in the selected region. If the Portal returns no runtime metadata, the form offers PowerShell 7.6 preview and 7.4 as fallback choices. |

The deployed Function App remains pinned to the selected version. Publishing a newer Template Spec
does not change an existing app. To upgrade, redeploy the Session Host Replacer and explicitly select
the newer supported version. This allows the same template to create new apps on the current regional
default while existing apps continue running their configured version until a planned upgrade.

### Replacement Mode Parameters

| Setting | Default | Applies To | Description |
| --- | --- | --- | --- |
| `replacementMode` | `SideBySide` | All | Continuous base behavior: `SideBySide` or `DeleteFirst`. A one-time maintenance request can temporarily expedite a configured `DeleteFirst` replacer. |
| `targetSessionHostCount` | `0` | All | Target host pool size. Set to 0 for auto-detect mode in either replacement mode, or use a specific number for explicit count |
| `drainGracePeriodHours` | `24` | All | Grace period in hours for session hosts **with active sessions** before forced deletion (1-168 hours) |
| `minimumDrainMinutes` | `15` | All | Minimum drain time in minutes for session hosts **with zero sessions** before eligible for deletion (0-120 minutes). Acts as safety buffer for API lag and race conditions |

### SideBySide Mode Parameters

| Setting | Default | Description |
| --- | --- | --- |
| `maxDeploymentBatchSize` | `100` | Maximum deployments per function run (1-1000). Limits concurrent ARM deployments regardless of progressive scale-up percentage |
| `minimumHostIndex` | `1` | Minimum starting index for hostname numbering (1-999). Gap-filling logic starts from this index. Applies to both DeleteFirst and SideBySide modes |
| `enableShutdownRetention` | `false` | Shutdown (deallocate) old hosts instead of deleting them, enabling rollback to previous image |
| `shutdownRetentionDays` | `3` | Days to retain shutdown hosts before automatic deletion (1-7). Provides rollback window |

### DeleteFirst Mode Parameters

| Setting | Default | Description |
| --- | --- | --- |
| `maxDeletionsPerCycle` | `50` | Absolute ceiling for hosts deleted and replaced per cycle (1-100). Progressive scale-up can select a smaller batch, and the capacity floor can reduce it further |
| `minimumCapacityPercentage` | `80` | Static online healthy floor when no enabled scaling-plan schedule can be evaluated. With a scaling plan, RampDown and OffPeak use its target but retain at least one online healthy host; new destructive batches freeze 60 minutes before RampUp and throughout RampUp and Peak |

### Maintenance Override Request Fields

These fields are supplied by
[`Start-SessionHostMaintenanceReplacement.ps1`](tools/Start-SessionHostMaintenanceReplacement.ps1),
not by a Session Host Replacer redeployment or a separate maintenance Template Spec:

| Field | Constraint | Description |
| --- | --- | --- |
| `requestId` | Non-empty GUID | Durable replay-protection identity |
| `approvedImageVersion` | Exact version | Image version pinned for this operation |
| `scheduledDateTimeUtc` | Future ISO 8601 UTC | Window start |
| `windowDurationMinutes` | 30-1440 | Window length |
| `maxVmsRemoved` | 1-1000 | Maximum hosts in one destructive batch |
| `logOffDelayMinutes` | 0-60 | Notification interval, evaluated by the timer |
| `logOffMessage` | 1-260 characters | Message sent to active sessions |
| `forceSignOut` | Must be `true` | Explicit forced-sign-out authorization |
| `allowFullPoolOutage` | Boolean | Authorization to reduce available capacity to zero |

#### Dynamic Capacity from Scaling Plans

**DeleteFirst mode only**: The scaling plan remains enabled and continues to own ordinary host power management. The replacer protects draining and newly deployed hosts with its scaling-exclusion value, then releases validated replacements back to autoscale.

**How it works**:

- Function queries the scaling plan on each run
- Determines current phase (RampUp, Peak, RampDown, OffPeak)
- Applies a phase-aware replacement strategy:
  - **60 minutes before RampUp, RampUp, and Peak**: Starts no new destructive batch. Recovery, deployment monitoring, registration, validation, and release of healthy replacements continue.
  - **RampDown and OffPeak**: Uses the scaling-plan percentage to size safe batches, while retaining at least one online healthy host.
- Falls back to static `minimumCapacityPercentage` if no scaling plan found
- Caps a static percentage floor at target minus one while replacement is active so pools with at least two hosts can progress one host at a time

**Example scenario**:

- Your scaling plan: 90% (Peak), 80% (RampDown), 50% (OffPeak), 60% (RampUp)
- Your configured `minimumCapacityPercentage`: 70%
- **Replacement behavior**:
  - **Peak and RampUp**: No new destructive batch
  - **60 minutes before RampUp**: No new destructive batch; autoscale prepares capacity
  - **RampDown**: Safe batch sized from the 80% target
  - **OffPeak**: Safe batch sized from the 50% target, never below one online healthy host

**Benefits**:

- ✅ **Intelligent timing**: Aligns replacements with business usage patterns
- ✅ **Faster off-peak updates**: Aggressive during low-usage windows (can go below configured minimum)
- ✅ **Peak protection**: Starts no new destructive work while users are ramping up or at peak
- ✅ **Respects scaling intent**: Trusts that your scaling plan's off-peak percentages are appropriate
- ✅ **Automatic**: No manual coordination needed
- ✅ **Transparent**: Logs show which capacity source and phase logic is being used

**Safety features**:

- **One-host absolute floor**: A zero-percent OffPeak target never authorizes deletion of the last online healthy host
- **60-minute RampUp freeze**: Prevents a new destructive batch from competing with autoscale as it prepares user capacity
- **Example**: Run at 5:15 AM before a 6:00 AM RampUp -> continue recovery and validation, but start no new delete/deploy batch
- **Single-host protection**: Exact-name DeleteFirst replacement is blocked for a target of one because uninterrupted availability is impossible without temporary capacity

**Logging examples**:

```text
Destructive replacement is frozen during scaling phase 'OffPeak->RampUp (look-ahead)'.
FINAL_DELETE_SAFETY | OnlineHealthy: 10 | RequiredRemaining: 5 | Candidates: 5/8 | Frozen: False
Replacement capacity policy: minimum online healthy hosts=1, effective percentage=0%, destructive freeze=False
```

**Requirements**:

- Scaling plan must be assigned to the host pool
- Schedule must be configured with `rampUpMinimumHostsPct` and `rampDownMinimumHostsPct` values
- No additional configuration needed - feature is automatic when scaling plan is detected

### Progressive Scale-Up Parameters

| Setting | Default | Description |
| ------- | ------- | ----------- |
| `enableProgressiveScaleUp` | `false` | Enable percentage-based gradual deployment scale-up. Starts small and increases after consecutive successes |
| `initialDeploymentPercentage` | `20` | Starting batch size as percentage of total needed hosts (1-100%). Used when progressive scale-up is enabled |
| `scaleUpIncrementPercentage` | `40` | Percentage increase added after successful deployment runs (5-50%). Progressive increments until reaching 100% |
| `successfulRunsBeforeScaleUp` | `1` | Consecutive successful runs required before increasing percentage (1-5). More successes = more conservative |

### Image Version & Rollout Parameters

| Setting | Default | Description |
| --- | --- | --- |
| `replaceSessionHostOnNewImageVersionDelayDays` | `0` | Delay based on image publication time (0-30 days). Stages adoption; does not enforce pilot approval |
| `allowImageVersionRollback` | `false` | Allow replacement even if current version is newer than latest available. Prevents accidental downgrades by default |
| `includeExcludedImageVersions` | `false` | Pilot pools only: include globally/regionally excluded gallery versions in numeric selection. Replication and all other safeguards remain enforced |

### Tagging & Automation Parameters

| Setting | Default | Description |
| --- | --- | --- |
| `fixSessionHostTags` | `true` | Automatically add missing tags to session hosts during execution (IncludeInAutoReplace, AutoReplaceDeployTimestamp) |
| `includePreExistingSessionHosts` | `true` | Include session hosts that existed before automation deployment. If false, only new hosts are managed |
| `tagIncludeInAutomation` | `IncludeInAutoReplace` | Tag name identifying hosts included in automation. Must be set to `true` to enable automation |
| `tagDeployTimestamp` | `AutoReplaceDeployTimestamp` | Tag name for deployment timestamp (ISO 8601 format) |
| `tagPendingDrainTimestamp` | `AutoReplacePendingDrainTimestamp` | Tag name for drain start timestamp |
| `tagShutdownTimestamp` | `AutoReplaceShutdownTimestamp` | Tag name for shutdown timestamp (SideBySide with retention) |
| `tagScalingPlanExclusion` | `ScalingPlanExclusion` | Protects new, draining and retained hosts from autoscale. Only SHR-owned values are released, after exact-image health validation on non-draining, non-retained hosts. Cycle completion alone does not authorize removal |
| `tagValidatedImage` | `AutoReplaceValidatedImage` | Tag name for exact-image AVD health validation evidence. Allows a confirmed stopped, unexcluded host to count as scaling-plan-managed ready capacity. |

### Device Cleanup Parameters

| Setting | Default | Description |
| --- | --- | --- |
| `removeEntraDevice` | `true` | Always enabled for native Entra joined hosts in every mode, including SideBySide vacant-name recovery; optional for AD DS and hybrid-joined machines. Requires `Device.ReadWrite.All` when required or enabled. |
| `removeIntuneDevice` | `true` | Always enabled for Intune-enrolled native Entra joined hosts; optional and recommended for enrolled hybrid-joined machines. Requires `DeviceManagementManagedDevices.ReadWrite.All` when required or enabled. Intune is unavailable in Secret and Top Secret: disable enrollment and cleanup unless availability is confirmed. |

### Scheduling Parameters

| Setting | Default | Description |
| --- | --- | --- |
| `timerSchedule` | `0 0,30 * * * *` | Six-field NCRONTAB for new batch initiation, stored in `TimerSchedule`. Default authorizes at :00 and :30. Deployment derives `ContinuationTimerSchedule`: five-minute SideBySide reconciliation staggered by one minute, or every-minute DeleteFirst reconciliation. Redeploy to update both schedules together |
| `initiationEnabled` | `true` | Allow new timer-authorized batches. False still permits active-operation recovery and completion |
| `continuationTimeoutHours` | `168` | No-progress window for new operations (1-720 hours), excluding schedule-only waits. Blocks expansion while checkpointed recovery remains guarded; legacy operations retain their fixed deadline |

**Timer Schedule Examples**:

- `0 0,30 * * * *` - Every 30 minutes (at :00 and :30 past each hour)
- `0 15,45 * * * *` - Every 30 minutes starting at :15 (runs at :15 and :45)
- `0 0 * * * *` - Every hour on the hour
- `0 0 */2 * * *` - Every 2 hours
- `0 0 8-17 * * 1-5` - Every hour from 8 AM to 5 PM, Monday through Friday
- `0 0,30 8-17 * * 1-5` - Every 30 minutes from 8 AM to 5 PM, Monday through Friday

### Environment-Specific Settings

**Commercial Azure (Global):**

```json
{
    "ResourceManagerUri": "https://management.azure.com/",
    "GraphEndpoint": "https://graph.microsoft.com",
    "StorageSuffix": "core.windows.net"
}
```

**GCC High (USGov):**

```json
{
    "ResourceManagerUri": "https://management.usgovcloudapi.net/",
    "GraphEndpoint": "https://graph.microsoft.us",
    "StorageSuffix": "core.usgovcloudapi.net"
}
```

**DoD (USGovDoD):**

DoD tenants deploy into the same Azure US Government cloud, so the template configures the same
settings as GCC High, including `"GraphEndpoint": "https://graph.microsoft.us"`. At runtime, if a
Graph call to `https://graph.microsoft.us` returns 401 or 403, the function acquires a new token
for `https://dod-graph.microsoft.us` and retries the call against that endpoint. No DoD-specific
configuration is required.

> **Note:** Azure US Secret and US Top Secret clouds are supported via automatic environment detection during bicep deployment. The Graph endpoint is dynamically constructed as `https://graph${replace(environment().suffixes.storage, 'core', '')}` (for example, storage suffix `core.microsoft.scloud` produces `https://graph.microsoft.scloud`) and automatically configured in the Function App settings.

### Configuration Examples

#### Example 1: SideBySide with Zero-Downtime (Production)

```bicep
replacementMode: 'SideBySide'
targetSessionHostCount: 0  // Auto-detect for scaling plan compatibility
drainGracePeriodHours: 24  // 24-hour grace period for active sessions
minimumDrainMinutes: 30    // 30-minute safety buffer for zero-session hosts
maxDeploymentBatchSize: 100  // Deploy up to 100 hosts concurrently
enableProgressiveScaleUp: true
initialDeploymentPercentage: 10  // Start with 10% of needed hosts
scaleUpIncrementPercentage: 20   // Increase by 20% after successes
enableShutdownRetention: true    // Enable rollback capability
shutdownRetentionDays: 3         // Keep old hosts for 3 days
```

#### Example 2: DeleteFirst for Cost Optimization (Dev/Test)

```bicep
replacementMode: 'DeleteFirst'
targetSessionHostCount: 20  // Explicit count required
drainGracePeriodHours: 4    // Shorter grace period for dev
minimumDrainMinutes: 5      // Minimal safety buffer
maxDeletionsPerCycle: 5     // Replace 5 hosts per cycle
minimumCapacityPercentage: 70  // More aggressive (allow up to 30% reduction)
removeEntraDevice: true     // Recommended before hostname reuse
removeIntuneDevice: true    // Recommended before hostname reuse
```

#### Example 3: Gradual Ringed Rollout (Large Production)

```bicep
replacementMode: 'SideBySide'
targetSessionHostCount: 500
replaceSessionHostOnNewImageVersionDelayDays: 7  // Stage adoption; pilot approval still required
enableProgressiveScaleUp: true
initialDeploymentPercentage: 5   // Very conservative start (5% = 25 hosts)
scaleUpIncrementPercentage: 10   // Gradual increases
successfulRunsBeforeScaleUp: 2   // Require 2 consecutive successes
maxDeploymentBatchSize: 50       // Limit concurrent deployments
```

#### Example 4: Fast Rollout (Small Pool, Trusted Images)

```bicep
replacementMode: 'SideBySide'
targetSessionHostCount: 10
drainGracePeriodHours: 6   // Shorter grace period
minimumDrainMinutes: 0     // No safety buffer (delete immediately when zero sessions)
enableProgressiveScaleUp: false  // Deploy all at once
maxDeploymentBatchSize: 10       // Deploy all 10 simultaneously
replaceSessionHostOnNewImageVersionDelayDays: 0  // Immediate replacement
```

## Troubleshooting

Start with the [Operator Quick Guide](docs/operator-guide.md) to distinguish expected waits,
retryable failures and stopped work before applying the detailed fixes below.

### Common Issues

#### 1. Graph API 401 "Invalid Audience" Error

**Symptoms:**

- Logs show: "Access token validation failure. Invalid audience."
- Device deletion fails with 401

**Cause:** Token's audience claim doesn't match Graph endpoint

**Resolution:**

```powershell
# Verify token audience in Application Insights
traces
| where message contains "Token audience"
| order by timestamp desc
| take 10

# If wrong audience:
1. Verify GraphEndpoint setting matches environment
2. Restart Function App to clear token cache
3. Wait 5 minutes for new token acquisition
```

#### 2. Graph API 401 "Insufficient Privileges"

**Symptoms:**

- Logs show: "Insufficient privileges to complete the operation"
- Devices can be read but not deleted

**Cause:** Missing Device.ReadWrite.All permission in token

**Resolution:**

```powershell
# Connect to the correct Microsoft Graph environment as described in the prerequisites, then verify.
.\deployments\add-ons\sessionHostReplacer\tools\Set-GraphPermissions.ps1 `
  -ManagedIdentityObjectId '<object-id>' `
    -DeviceCleanupTarget Entra

# If granted but not in token:
# 1. Wait 10-60 minutes for Azure AD propagation
# 2. Stop Function App completely
# 3. Wait 2-3 minutes
# 4. Start Function App
# 5. Check logs for token roles - should include Device.ReadWrite.All
```

#### 3. Session Hosts Not Being Replaced

**Symptoms:**

- Function runs but doesn't drain/replace hosts
- No hosts in "pending delete" list

**Common Causes:**

**A. Missing/Invalid Tags:**

```powershell
# Check tags
$vm = Get-AzVM -ResourceGroupName "<session-host-resource-group>" -Name "<vm-name>"
$vm.Tags

# Required: IncludeInAutoReplace: "true" (case-sensitive)
# Required: AutoReplaceDeployTimestamp: ISO8601 timestamp

# Fix if fixSessionHostTags=false
Update-AzTag -ResourceId $vm.Id -Operation Merge -Tag @{
    "IncludeInAutoReplace" = "true"
    "AutoReplaceDeployTimestamp" = (Get-Date).ToString("o")
}
```

**B. Image Version Not Detected:**

Verify image version detection is working:

```kusto
traces
| where message contains "IMAGE_INFO"
| order by timestamp desc
| take 1
```

Check that latest version differs from current host versions.

#### 4. Deployment Fails

**Common Issues:**

- Template Spec not found/accessible
- Insufficient RBAC permissions
- Quota limits exceeded
- No available subnet IPs

Check deployment errors:

```kusto
exceptions
| where outerMessage contains "deployment"
| order by timestamp desc
```

```powershell
# Verify Template Spec exists
Get-AzTemplateSpec -ResourceGroupName "<template-spec-resource-group>" -Name "<template-spec-name>"

# Check managed identity RBAC
$mi = Get-AzUserAssignedIdentity -ResourceGroupName "<identity-resource-group>" -Name "<managed-identity-name>"
Get-AzRoleAssignment -ObjectId $mi.PrincipalId
```

#### 5. Device Not Deleted from Entra ID/Intune

**Resolution:**

```powershell
# Verify settings
$app = Get-AzFunctionApp -ResourceGroupName "<function-app-resource-group>" -Name "<function-app-name>"
$app.ApplicationSettings["RemoveEntraDevice"]  # Should be "true"
$app.ApplicationSettings["RemoveIntuneDevice"]  # Should be "true"

```

Check Graph API calls in logs:

```kusto
traces
| where message contains "Removing session host" or message contains "Entra" or message contains "Intune"
| order by timestamp desc
```

After connecting to the correct Microsoft Graph environment, verify Graph permissions:

```powershell
.\deployments\add-ons\sessionHostReplacer\tools\Set-GraphPermissions.ps1 `
  -ManagedIdentityObjectId '<object-id>' `
    -DeviceCleanupTarget Entra
```

#### 6. DeleteFirst Mode: Deployment Conflicts

**Symptoms:**

- Deployments fail with "resource already exists" errors
- Function logs show deletion success but deployment fails

**Cause:** Azure resource cleanup not complete before reusing names

**Resolution:**

The function automatically polls for deletion completion every 30 seconds for up to 10 minutes by default. If this happens:

1. Check if deletion verification completed:

```kusto
traces
| where message contains "VM" and message contains "deletion confirmed"
| order by timestamp desc
```

1. If verification timed out, manually verify VM deletion:

```powershell
Get-AzVM -ResourceGroupName "<session-host-resource-group>" -Name "<vm-name>"
# Should return 'ResourceNotFound' error
```

1. If VM still exists, deletion may have failed. Check deployment state:

```kusto
traces
| where message contains "CRITICAL ERROR" or message contains "deletion failures"
| order by timestamp desc
```

#### 7. Progressive Scale-Up Not Increasing

**Symptoms:**

- Deployments stay at initial percentage
- Consecutive successes not incrementing

**Causes & Solutions:**

**A. Previous deployment still running:**

```kusto
traces
| where message contains "Previous deployment is still running"
| order by timestamp desc
```

Wait for previous deployment to complete before next scale-up.

**B. Failed deployment between runs:**

```kusto
traces
| where message contains "Previous deployment failed"
| order by timestamp desc
```

Progressive scale-up resets on failure. Next successful deployment will restart from initial percentage.

**C. New cycle started:**

```kusto
traces
| where message contains "Detected new update cycle"
| order by timestamp desc
```

Scale-up resets when new image version detected or previous cycle completes.

#### 8. Auto-Detect Target Count Not Working

**Symptoms:**

- Target count shows as 0 or wrong number
- Logs show unexpected target count

**Causes & Solutions:**

**A. Deployment state is unavailable:**

Both modes support auto-detect. DeleteFirst requires deployment-state storage to persist the captured cycle target and recovery mappings. Verify that the managed identity has `Storage Table Data Contributor` on the storage account.

**B. Cycle not started yet:**

Auto-detect captures count when first outdated host is detected:

```kusto
traces
| where message contains "New cycle detection" or message contains "Starting new update cycle"
| order by timestamp desc
```

If no outdated hosts exist, auto-detect hasn't captured a count yet.

**C. Check current stored target:**

```kusto
traces
| where message contains "SETTINGS"
| order by timestamp desc
| take 1
```

Look for `TargetSessionHostCount` value. If "Auto", count will be captured at next cycle start.

#### 9. Shutdown Retention VMs Not Being Deleted

**Symptoms:**

- Old VMs remain in shutdown state beyond retention period
- Logs show shutdown VMs but no cleanup

**Resolution:**

Check for expired shutdown VMs:

```kusto
traces
| where message contains "Shutdown retention is enabled"
| where message contains "expired shutdown VM"
| order by timestamp desc
```

Verify `enableShutdownRetention` is true and `shutdownRetentionDays` is configured:

```powershell
$app = Get-AzFunctionApp -ResourceGroupName "<function-app-resource-group>" -Name "<function-app-name>"
$app.ApplicationSettings["EnableShutdownRetention"]   # Should be "true"
$app.ApplicationSettings["ShutdownRetentionDays"]     # Should be 1-7
```

#### 10. Minimum Drain Time Not Respected

**Symptoms:**

- Hosts with zero sessions deleted immediately
- Expected safety buffer not applied

**Cause:** `minimumDrainMinutes` set to 0 or drain timestamp not set properly

**Resolution:**

```kusto
traces
| where message contains "MinimumDrainMinutes"
| order by timestamp desc
| take 1
```

Check configuration:

```powershell
$app = Get-AzFunctionApp -ResourceGroupName "<function-app-resource-group>" -Name "<function-app-name>"
$app.ApplicationSettings["MinimumDrainMinutes"]  # Recommended: 15-30
```

Verify hosts have drain timestamp tag:

```powershell
$vm = Get-AzVM -ResourceGroupName "<session-host-resource-group>" -Name "<vm-name>"
$vm.Tags["AutoReplacePendingDrainTimestamp"]  # Should be ISO 8601 timestamp
```

#### 11. DeleteFirst Replacement Pauses Before RampUp or During Peak Hours

**Symptoms:**

- No new destructive batch starts even though hosts still need replacement
- Running deployments and health validation continue
- Validated hosts are released to autoscale

**Cause:** DeleteFirst freezes new destructive work 60 minutes before RampUp and throughout RampUp
and Peak so the scaling plan can prepare and maintain user capacity. SideBySide continues when its
latest-image readiness and final fresh-state checks preserve the active scaling target.

**Explanation:**

The function continues non-destructive work:

- Monitor running ARM deployments
- Recover unresolved exact-name replacements
- Validate registration, image identity, AVD status, health, and power state
- Remove replacer-owned scaling exclusions from validated hosts
- Start no additional drain or deletion operation

**Resolution Options:**

1. **Wait for RampDown or OffPeak** - The next safe invocation resumes destructive batching while retaining at least one online healthy host:

   ```kusto
   traces
   | where message contains "Destructive replacement is frozen"
   | order by timestamp desc
   | take 10
   ```

2. **Power on old hosts** - Makes them truly available to users while waiting for replacement:

   ```powershell
   # Identify powered-off hosts needing replacement
   $vms = Get-AzVM -ResourceGroupName "<session-host-resource-group>" -Status
   $poweredOff = $vms | Where-Object { $_.PowerState -eq 'VM deallocated' }

   # Power on specific hosts if needed for user capacity
   $poweredOff | ForEach-Object { Start-AzVM -ResourceGroupName $_.ResourceGroupName -Name $_.Name }
   ```

3. **Lower static minimum** (not recommended for production during business hours):

   ```bicep
   minimumCapacityPercentage: 50  // Allows more deletions but reduces user capacity protection
   ```

**Best Practice:** Let the phase-aware logic work as designed - scaling plan will power on old hosts if demand increases during Peak, while SessionHostReplacer maintains capacity floor and prioritizes powered-off hosts for replacement.

#### 12. Capacity Drops Too Low in DeleteFirst Mode

**Symptoms:**

- Too many hosts deleted at once
- Host pool capacity drops significantly

**Cause:** `minimumCapacityPercentage` set too low or `maxDeletionsPerCycle` too high

**Resolution:**

Adjust safety parameters:

```bicep
minimumCapacityPercentage: 80  // Increase to be more conservative (prevents dropping below 80%)
maxDeletionsPerCycle: 3         // Decrease for slower, safer replacements
```

Verify current settings:

```kusto
traces
| where message contains "SETTINGS"
| where message contains "MinimumCapacityPercent"
| order by timestamp desc
| take 1
```

#### 13. Failed Deployment Artifacts Not Cleaned Up

**Symptoms:**

- Orphaned VMs without session host registration
- VMs with names not following convention
- Failed deployments remain in resource group

**Resolution:**

Check for failed deployment cleanup:

```kusto
traces
| where message contains "failed deployments for cleanup" or message contains "orphaned VMs"
| order by timestamp desc
```

The function automatically cleans up failed deployments. If cleanup fails:

1. Manually identify orphaned VMs:

   ```powershell
   # Get all VMs in resource group
   $vms = Get-AzVM -ResourceGroupName "<session-host-resource-group>"

   # Get registered session hosts
   $hostPool = Get-AzWvdHostPool -ResourceGroupName "<host-pool-resource-group>" -Name "<host-pool-name>"
   $sessionHosts = Get-AzWvdSessionHost -HostPoolName $hostPool.Name -ResourceGroupName "<host-pool-resource-group>"

   # Find VMs not registered as session hosts
   $orphanedVMs = $vms | Where-Object {
       $vmName = $_.Name
       -not ($sessionHosts | Where-Object { $_.Name -like "*$vmName*" })
   }
   ```

2. Manually clean up orphaned resources
3. Check pending host mappings in deployment state (DeleteFirst mode only)

### Monitoring Best Practices

Review timer outcomes, cycle status/wait reason and inventory age separately. Investigate
`NeedsAttention` even when recent invocations succeed: polling a stopped operation is read-only
and does not replay the original error. Check deployment and registration recovery, cleanup
blockers, progressive batch growth and retained-host expiry during a rollout.

Use the [logging guide](docs/logging-guide.md#query-both-timers) for scoped queries and the
[suggested alerts](docs/alerts-guide.md) for conditions, example queries and operator responses.
These recommendations are not deployed by SHR; the legacy standalone pack does not implement
them. See its [coverage limitations](docs/alerts-guide.md#current-coverage-limitations).

Before each image release, review quota/subnet headroom, batch limits, grace periods, image
eligibility and the [pilot acceptance checklist](../../../docs/monthly-image-operations.md).

### Debug Logging

A query cannot enable verbose logging. Follow
[Temporarily collect Trace diagnostics](docs/logging-guide.md#temporarily-collect-trace-diagnostics)
to permit both PowerShell emission and Functions host collection. Include both timer functions
and their `.User` log categories; use native exceptions as well as traces when investigating a
failed invocation. Restore normal logging after diagnosis.

### Monitoring Dashboard

The Session Host Replacer includes a pre-built Azure Monitor Workbook that shows last-reported
automation status, cycle progress and host inventory. It reads telemetry, not live operation state.

**Access the Dashboard:**

1. Navigate to Azure Portal → **Monitor** → **Workbooks**
2. Select **AVD Session Host Replacer Dashboard**
3. Or open the resource group containing the selected Log Analytics workspace and select the
  **AVD Session Host Replacer - Enterprise Dashboard** workbook
4. **Select Host Pool**: Use the dropdown to filter by a specific host pool or view all
5. **Select Time Range**: Application Insights sources are resolved automatically; no component
   selection is required. Cycle and cycle-invocation controls appear only under
   **Investigation > Cycles**.
   The internal workspace and telemetry-source parameters are hidden in normal viewing mode;
   they remain available in edit mode.

The default **Operations** page starts with **Last Reported Inventory** KPIs and freshness,
then **Host Pool Consistency**, compact latest-cycle status and timer health. KPI counts sum
the latest reported snapshot for each selected host pool; an empty selection does not become
zero-valued health tiles. Image consistency is not host health/readiness, and pools without
eligible hosts have no meaningful image percentage. These are observations, not live inventory.
Use **Show trends and activity** for secondary charts; the engine action mix counts action
observations, not successful deployments. Cycle timelines, logs and detailed errors are on
**Investigation**, not Operations.

#### Trace one replacement cycle

1. Select the host pool and a time range that includes the cycle's initiation and latest progress.
2. Open **Page > Investigation**, choose **Investigate > Cycles**, and select its **Cycle** ID.
   This is the durable SHR operation ID, shared across both timers and
   successive invocations, not Application Insights' native operation ID.
3. Read the cycle summary: status, activity/reason, batch, pinned image definition/version, target,
   deadline, initiation hold, last observation and lease expiry. **Waiting** is not automatically
   failure, and an individual engine action is not proof the cycle completed.
4. Follow the chronological **cycle timeline**. It records authorization, deployment submission,
   cycle snapshots, lease waits and terminal outcomes. Detailed checkpoints/internal progress
   are diagnostic Trace events rather than repeated normal-level snapshots. **Open deployment** opens the
   existing ARM deployment resource; it does not deploy anything.
5. Select an **Invocation** to narrow the detailed trace/exception view. Leave it at **All** to
   follow the cycle across invocations. The timeline retains the whole selected cycle.
   Cycle invocation logs show **Timestamp**, **Level** and **Message**; click a message to read
   it in full. Routine telemetry snapshots are hidden from this normal log view.
   Use **Show technical cycle-log details** for raw structured records, correlation IDs and
   exception payloads.

#### Inspect a current SHR invocation

Select **Page > Investigation**, then **Investigate > Invocations**. The latest 200 native
completed request records show timestamp,
host pool, role (Initiator or Worker), outcome and duration. This includes the current initiator
and reconciliation worker, including idle ticks.
The retired single-timer function is excluded. Select an entry in
**Invocation to inspect** for its latest 500 trace/exception records in chronological order,
showing only **Timestamp**, **Level** and **Message**. Ordinary messages retain a short pool
label rather than repeated cycle/batch/trigger prefixes. Routine telemetry snapshots are hidden;
warnings, errors and native exceptions remain visible. Click a message to read it in full.
**Show technical details** loads the request's Function App, correlation IDs, role instance and
raw telemetry snapshots and full exception payloads on demand; these fields remain in the query logic but do not clutter the
normal list or selector. Narrow the time range to reach older executions. Cycle and cycle-invocation
filters do not constrain this page; host-pool and time filters do.
Use **Investigate > Errors and Recovery** for detailed error logs and failed-deployment activity.

Missing invocation IDs remain missing; the selector uses a separately labeled request-ID key.
Log correlation falls back to a nonempty native operation ID when invocation identity is absent.
Host-pool mapping uses the Application Insights component's `cm-resource-parent` resource tag,
not a recent pool-prefixed trace. Idle invocations therefore remain visible when a specific host
pool is selected, even if the time range contains no SHR application messages. Components must
be linked to the deployed workspace and tagged with their host-pool resource ID; missing tags or
Resource Graph visibility can prevent discovery. Missing, filtered or sampled telemetry is not
proof of success.

#### Test the workspace-scoped workbook

Test against the current main-branch SHR function code. Publish the workbook module to a new
test workbook ID so the existing workbook is preserved. The workbook-only deployment does not
upgrade function code or configuration; update the test SHR deployment separately if needed.
Use PowerShell with an approved Azure context and workload resource IDs:

```powershell
$WorkspaceId = '/subscriptions/<subscription>/resourceGroups/<workload-rg>/providers/Microsoft.OperationalInsights/workspaces/<workspace>'
$TestWorkbookId = [guid]::NewGuid().ToString()
New-AzResourceGroupDeployment `
    -ResourceGroupName '<workload-workspace-rg>' `
    -TemplateFile '.\deployments\add-ons\sessionHostReplacer\modules\workBook\workbook.bicep' `
    -workbookName $TestWorkbookId `
    -location '<approved-workbook-region>' `
    -logAnalyticsWorkspaceResourceId $WorkspaceId
```

Select the workspace's subscription before running. Record `$TestWorkbookId` to identify the test
copy; its display name matches the normal dashboard. The deployment identity needs workbook write
access to that resource group. Readers need workload workspace query access and component/resource
visibility for the pickers; no central workspace access is required or granted.

In Azure Government, verify **Operations**, **Configuration** and all three **Investigation**
views render. Confirm image consistency appears near the KPIs, Operations has no cycle/log
selectors, and changing the selected cycle does not filter the Operations status. Compare a
known request ID with one row in the workload workspace and a policy-exported copy centrally:
the history should show one execution. Select successful, failed and idle executions for both timers,
confirm outcome/duration and correlated native exceptions and traces, change host-pool/time
selections, and test missing identity/empty results. Include an idle-only time range with no SHR
messages and verify filtering by host pool still shows the native executions. Cycle pages require emitted cycle events;
idle ticks need not have an active cycle. Test with an operator lacking central workspace access.
Check the full exception detail payload only under approved telemetry permissions.

For the readable-log change, include two SHR apps sending to the same workspace, ideally with
identically named pools in separate resource groups. Select each pool and a cycle/invocation;
verify messages, counts, errors and deployment links remain isolated. Ordinary messages should
show only `[pool] message`, with routine snapshots available under the technical details rather
than the normal log list. Warnings and exceptions must remain visible. Confirm both an older
prefixed cycle and a new cycle can be followed without adding separate workbook controls.

Offline workbook tests require exactly one workload-workspace scope for every telemetry query
and reject `FunctionAppLogs`, `AzureDiagnostics`, and cross-resource `app()`/`workspace()` queries.
This keeps diagnostic-log copies out of the workbook's Application Insights result sets.

This changes only workbook queries. It does not remove stored copies, modify central diagnostic
policy, fix duplication within one workspace, or change the Portal's Application Insights-backed
invocation view. Existing saved workbook copies need their own update. Offline tests do not prove
live KQL execution, access or Portal rendering.

The timer-health table separates **Initiation** from **Reconciliation** and shows their last
observed starts, outcomes and failures. It does not mark sparse initiation schedules as delayed
using a fixed 35/45-minute threshold. A started invocation with no observed completion is not
silently treated as successful. The frequency chart counts both timers, including idle ticks.

An owned **lease** means another invocation must wait; normal owners release it after work,
while an interrupted owner may leave it until expiry. An expired lease permits checked takeover,
not bypassing safety checks. Holding initiation prevents new batch authority but does not stop
already authorized deployment monitoring or retirement. See [two-timer operations](#two-timer-operations).

**Last Reported Inventory** has its own freshness panel: idle reconciliation ticks are heartbeats, not
fresh host inventories. Scheduled idle assessments publish observations, and active engine passes
publish one inventory/image snapshot after inventory is available, including deployment/readiness
waits and early returns. `NoReplacementWork` describes planning, not host health;
`WaitingForHealth` remains incomplete. Missing data, an old inventory, or an `UpToDate` action observation must
not be read as proof that the current pool is healthy or that a cycle is complete. Sampling and
ingestion delays can leave gaps; expand the time range and consult correlated logs before
recovery. New cycle views require the updated function code and workbook; historical untyped
logs are not backfilled. See [logging and correlation](docs/logging-guide.md#cycle-correlation).

**Dashboard Features:**

- **📊 Key Performance Indicators**
  - Total session hosts
  - Hosts pending replacement
  - Hosts in drain mode
  - Hosts pending deletion
  - Hosts in shutdown retention (SideBySide mode)

- **🎯 Host Pool Consistency**
  - Latest-reported image configuration
  - Hosts on the latest image and needing replacement
  - Image alignment percentage and observation time, distinct from health/readiness

- **🔄 Deployment Progress**
  - Deployment activity timeline
  - Progressive scale-up status (current percentage, consecutive successes)
  - Success/failure tracking
  - Running vs. completed deployments

- **⏱️ Session Drain Status**
  - Hosts currently draining
  - Grace period countdowns
  - Active session counts
  - Minimum drain time compliance

- **🗑️ Deletion Activity**
  - Host deletion operations
  - Device cleanup (Entra ID + Intune)
  - Shutdown retention tracking (deallocated VMs awaiting rollback or expiration)
  - Expired shutdown VM cleanup (automatic after retention period)
  - Scaling plan exclusion management (protects retention VMs, allows scaling of new hosts)

- **⚙️ Configuration Summary**
  - Current replacement mode
  - Target host count (explicit or auto-detect)
  - Grace period and minimum drain settings
  - Progressive scale-up configuration
  - Batch size limits

- **⚠️ Errors and Warnings**
  - Recent errors with timestamps
  - Error trends over time
  - Failed deployment tracking
  - Critical alerts (DeleteFirst deletion failures)

- **📈 Historical Trends**
  - Function execution frequency
  - Average host pool size over time
  - Replacement cycle duration
  - Deployment success rate
  - Image version adoption timeline

![Example Session Host Replacer workbook showing configuration, replacement counts, and execution schedule](../../../docs/images/SessionHostReplacerWorkbook.png)

Example screenshot; layout and values vary by version.

**Customization:**

The workbook is fully customizable. You can:

- **Switch between host pools**: Dynamic dropdown populated from your environment
- Adjust time ranges (1 hour to 30 days)
- Add custom queries
- Modify visualizations
- Export data for reporting
- Filter by replacement mode

> **Multi-Host-Pool Support**: Each Session Host Replacer Function App has a corresponding
> Application Insights resource in the Function App resource group. Those Application Insights
> resources can send telemetry to the same Log Analytics workspace. Use the **Host Pool** parameter
> to filter the dashboard to a specific host pool or view aggregate data across all pools.

### Function App Log Collection

When monitoring is enabled, SHR keeps workspace-based Application Insights and
the `APPLICATIONINSIGHTS_CONNECTION_STRING` app setting for invocation telemetry,
traces and the workbook. It no longer creates the separate Function App diagnostic
setting that forwards `FunctionAppLogs` to Log Analytics. Storage diagnostics and
Application Insights private-link configuration are unchanged.

Removing this separate collection path can reduce duplicate collection, but is
not proof that all duplicate entries are resolved in Government or air-gapped
clouds. Verify new invocation telemetry, traces and the workbook in the target
cloud after the change; existing ingested entries remain in the workspace.
Function Monitor views still depend on working Application Insights ingestion.

**Existing deployments:** redeploying the updated template in incremental mode
does **not** delete the existing `diag-<FunctionAppName>` diagnostic setting.
After selecting the correct cloud and subscription, inspect the settings on the
SHR Function App and remove only this deployment-owned setting through the
approved operator process. For example, in Azure CLI:

```powershell
$shrFunctionAppResourceId = '/subscriptions/<subscription>/resourceGroups/<function-app-rg>/providers/Microsoft.Web/sites/<shr-function-app>'
$diagnosticSettingName = "diag-$(($shrFunctionAppResourceId -split '/')[-1])"
az monitor diagnostic-settings list --resource $shrFunctionAppResourceId
# After confirming this is the SHR-owned FunctionAppLogs setting:
az monitor diagnostic-settings delete --resource $shrFunctionAppResourceId --name $diagnosticSettingName
```

Do not remove unrelated diagnostic settings or use complete-mode deployment as
the migration mechanism. A centrally assigned diagnostic-settings policy may
recreate the setting; coordinate any required change with its owner.

### Enterprise Workbook Architecture

The Session Host Replacer uses a **centralized workbook** pattern for enterprise-wide visibility:

- **One Workbook per Log Analytics Workspace** deploys into the selected workspace's subscription
  and resource group
- **One Application Insights per Function App** deploys into the Function App resource group and
  uses the same host-pool identity components as the Function App
- **Workspace-Scoped Queries**: The workbook queries only its deployed workload workspace's
  `AppTraces`, `AppRequests` and `AppExceptions`; component IDs filter records within that boundary
- **Host Pool Filtering**: Select a host pool or view all monitored pools across regions; the
  workbook automatically resolves the associated Application Insights components

**Deployment Behavior:**

- **First Deployment for a Workspace**: Creates the workbook in the selected Log Analytics
  workspace resource group and specified `workbookLocation` (defaults to the deployment region)
- **Subsequent Deployments Using the Same Workspace**: Reuse and update the same deterministic
  workbook, even when their Function Apps and session hosts use different resource groups
- **Different Workspaces**: Receive separate workbooks so their monitoring boundaries remain
  independent
- Hidden Resource Graph discovery resolves components linked to this workspace using their
  `cm-resource-parent` host-pool resource IDs. The visible picker lists the associated host pools
  using resource-ID values, so same-named pools do not share a telemetry scope. The deployment
  injects the workspace query scope. Telemetry exported by policy
  to another workspace is not combined into the dashboard; those exports remain untouched.
- The workbook is associated with the selected Log Analytics workspace and is available from
  **Log Analytics workspace > Workbooks**. It can also be found by display name from
  **Azure Monitor > Workbooks**.

**Location Note:** The workbook's physical location doesn't affect its cross-region query
capabilities (similar to AVD Insights). Use the same `workbookLocation` selected when the workbook
was first created for that workspace. The deployment identity needs permission to create or update
workbooks in the workspace resource group, including when it is in a centralized monitoring
subscription.

This pattern:

- **Single Pane of Glass**: One dashboard for all regions and host pools
- **Flexible Filtering**: View one region, multiple regions, or all regions
- **Idempotent**: No conflicts when deploying to multiple regions
- **Cost Efficient**: One workbook vs N (per region)

### Reviewing and Updating an Existing Configuration

The workbook's **Configuration and Effective Behavior** table translates the latest Function App
settings and scaling-plan telemetry into operator-facing behavior. It shows whether replacement is
currently permitted, whether destructive work is frozen, the active scaling phase and target, and
the applicable mode-specific limits. The Function App link opens the deployed resource for further
inspection.

Operator-run helpers live in [`tools/`](tools/); the Function App runtime remains in
[`functions/`](functions/). Update saved automation paths to include `tools`; script filenames
and parameters are unchanged.

Use [`Set-SessionHostReplacerConfiguration.ps1`](tools/Set-SessionHostReplacerConfiguration.ps1)
to review or change supported operational settings:

```powershell
# Review the current configuration without changing it.
.\deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1 `
  -FunctionAppName '<function-app-name>' `
  -ResourceGroupName '<function-app-resource-group>'

# Preview a safer, smaller DeleteFirst batch.
.\deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1 `
  -FunctionAppName '<function-app-name>' `
  -ResourceGroupName '<function-app-resource-group>' `
  -MinimumCapacityPercentage 90 `
  -MaxDeletionsPerCycle 2 `
  -WhatIf
```

The script reads the complete app-settings collection, displays only supported non-secret
configuration, validates mode-specific combinations, shows a before-and-after diff, and writes the
complete collection back so unrelated Function App settings are preserved. App-setting changes
restart the Function App.

Supported by the helper does not mean mutable during an active operation:

| Setting category | Active-operation behavior |
| --- | --- |
| Initiation hold, drain timings, capacity percentage, batch ceilings, progressive-scale-up controls and retention days | Read by later invocations; existing authorized work and live safety checks still govern what can happen |
| Target host count | Positive changes apply at safe batch boundaries; `0` preserves the active target and enables auto-detection for the next operation |
| Retention enablement, rollback permission and excluded-image inclusion | Protected by the operation fingerprint; a change stops reconciliation in `NeedsAttention` |
| Continuation timeout | Establishes the deadline for a new operation; does not extend the active operation |
| Image publication-age delay | Does not replace the image already pinned to an active operation |

See [target-count changes](#target-session-host-count) and the
[coordination and recovery boundaries](docs/replacement-flow.md#coordination-and-recovery-boundaries)
before changing settings while work is in progress.

The script intentionally does not change replacement mode, timer schedule, identities, networking,
device-cleanup permissions, template references, or other deployment resources. Change those
through the Template Spec or Bicep deployment.

> **Configuration source of truth:** A later Template Spec redeployment writes the parameter values
> back to the Function App and can overwrite direct app-setting changes. Update the authoritative
> deployment parameters to match any operational change that should persist across redeployments.

Required permissions:

- Review: `Microsoft.Web/sites/read` and `Microsoft.Web/sites/config/list/action`
- Update: `Microsoft.Web/sites/config/write`

## Maintenance

### Updating the Function

Use the [complete-template upgrade procedure](docs/deployment-guide.md#upgrading-an-existing-deployment).
It covers holding initiation, stopping the app, preserving active state and installing both
bindings plus shared code before restart.

Do not update only one module or ZIP the source `functions` folder and publish it directly.
The deployment builds two function directories/bindings and installs shared code as `shr-cycle.ps1`;
the source folder alone is not that deployable layout. Historical queue transport and duplicate
diagnostic collection also require explicit, ownership-checked cleanup; incremental deployment
does not remove those resources.

For ongoing health checks, use [Monitoring Best Practices](#monitoring-best-practices) above.

## Additional Resources

- [Azure Functions PowerShell Documentation](https://learn.microsoft.com/en-us/azure/azure-functions/functions-reference-powershell)
- [Azure Virtual Desktop Documentation](https://learn.microsoft.com/en-us/azure/virtual-desktop/)
- [Microsoft Graph Permissions Reference](https://learn.microsoft.com/en-us/graph/permissions-reference)
- [Managed Identity Best Practices](https://learn.microsoft.com/en-us/azure/active-directory/managed-identities-azure-resources/managed-identity-best-practice-recommendations)

## License

See repository root LICENSE file.
