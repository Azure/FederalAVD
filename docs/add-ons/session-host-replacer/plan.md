[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Plan Session Host Replacer

## Before you deploy

- **Host pool:** use an existing standard-management host pool. Automated pools with Session Host Configuration use native Session Host Update instead.
- **Identity and Azure roles:** choose system-assigned or pre-created user-assigned identity and review required scopes in [managed identity prerequisites](plan.md#managed-identity-prerequisites).
- **Graph permissions:** native Entra-joined hosts require Entra cleanup; Intune-enrolled native Entra hosts also require Intune cleanup. Prefer granting permissions to a user-assigned identity before deployment. See [Graph permission setup](deploy.md#grant-graph-api-permissions-to-managed-identity).
- **Scaling plan:** if assigned, its Exclusion tag must match `tagScalingPlanExclusion` (default `ScalingPlanExclusion`). See the [configuration reference](reference.md#scaling-plan-exclusion-contract).
- **Network:** plan Function App outbound access, Storage access, and operator access separately. Start with the [networking guide](plan.md).
- **Image source:** use a tested marketplace image or the intended Compute Gallery definition/version. Review image eligibility and pilot promotion before enabling production replacement.
- **Template Spec:** use the guided Template Spec form for the first deployment. Keep its exported parameter file for repeat deployments.
- **Monitoring (optional):** a workbook requires `logAnalyticsWorkspaceResourceId`; `deployWorkbook` defaults to `true`, but no workbook is deployed without a workspace ID.


## Session Host Replacer networking guide

This guide describes the network paths needed by Session Host Replacer (SHR) and by its operators. Use it to plan access before deployment; it does not configure or validate customer DNS, routes, firewalls, or network security groups.

## Network paths

SHR uses Azure Functions timers to start and continue replacement work. Timer execution does not require inbound requests to the Function App, but the Function App still needs its outbound dependencies and an operator needs an approved way to reach the app, its SCM endpoint, and runtime state when those tasks require it.

Private endpoints control inbound access to a service; they do not provide outbound connectivity from the Function App. VNet integration controls the app's outbound path; it does not create private endpoints, DNS, firewall rules, or access to Storage by itself. Private endpoints are recommended, not required. Public endpoints must use the approved public access and firewall rules for the target environment.

## Function App outbound dependencies

The Function App must reach the services used by the selected deployment and cleanup settings. Validate DNS resolution, routes, NSGs, firewalls/NAT, and any route-all policy from the app's actual subnet in the target cloud.

| Destination | Used for |
| --- | --- |
| Azure Resource Manager and the AVD resource provider | Reading and updating the host pool, session hosts, VMs, deployments, images, and scaling plans. |
| Managed identity endpoint and cloud authentication endpoints | Acquiring tokens for Azure and Microsoft Graph. |
| Runtime Storage Blob and Table endpoints | Functions host storage, locks, durable operation state, and recovery state. Both data paths must remain reachable. |
| Microsoft Graph | Entra device cleanup, and Intune cleanup when enabled and available in the target cloud. |
| Application Insights and monitoring endpoints | Invocation telemetry and workbook data when monitoring is configured. |
| Microsoft 365 or other software endpoints | Only when a configured artifact or deployment-time process needs them; these are not a general SHR runtime dependency. |

The Function App's managed identity permissions and network reachability are separate requirements. Network access does not grant RBAC or Graph application permissions. The [deployment guide](plan.md#managed-identity-prerequisites) covers identity and role setup; the [configuration reference](reference.md#device-cleanup) covers cleanup settings.

Disabling app or Storage public access does not make Application Insights private. Without an
Azure Monitor Private Link Scope (AMPLS), a new Application Insights component uses public
ingestion and query endpoints. Selecting an AMPLS associates the component and disables its
public ingestion/query access, but does not create an AMPLS private endpoint, configure DNS, or
change the existing workspace's network. The networking owner must provide connectivity for both
the Function App and query clients. See [Azure Monitor Private Link configuration](https://learn.microsoft.com/azure/azure-monitor/fundamentals/private-link-configure).

## Function App and operator network access

The Function App and SCM/Kudu endpoints share the app's access restrictions. Portal sign-in and Azure RBAC do not bypass those restrictions. Operators who need code/file access or runtime-backed management operations need a reachable app and SCM path, plus the required Azure permissions.

A private app endpoint requires private routing and DNS for both app and SCM names. Azure Private DNS zone groups add both records; customer-managed DNS must provide both. Public access can instead be restricted to approved sources. An empty or overly narrow allowlist can block the operator even when the Function App is running.

Keep the operator workstation's path separate from the Function App's outbound path. Recovery and configuration tools may need the Storage Table endpoint and Table data permissions in addition to app access. App/SCM access alone does not provide access to durable operation state. See the [operator guide](operate.md#operator-access-at-a-glance) and [deployment guide](plan.md#operator-rbac-and-access-setup).

## Runtime Storage access

SHR uses Blob host storage and Table state. For private Storage, the Function App and approved operator machines need private DNS and routing to the relevant Blob and Table endpoints. For restricted public Storage, the source rules must permit the Function App's outbound subnet and the approved operator/recovery sources. An operator that can read Azure resource metadata can still lack Entra-authenticated Table data access.

Azure service exceptions or trusted-service bypasses do not make the explicitly configured operator list the only possible network source. Do not assume arbitrary Function App traffic is covered by a trusted-service exception. Keep any required Key Vault networking and access owner-managed; template secret references are not a reason to open general runtime access to a vault.

Storage retains its existing `AzureServices` bypass, and app/SCM retains the existing `AzureCloud`
allowance. Authentication is still required. These exceptions are not a substitute for the app's
normal outbound dependencies or an approved operator path. Credentials are resolved through ARM
template secret references; Storage CMK uses its dedicated encryption identity. Verify the
selected Key Vault's template-deployment, authorization, and trusted-service prerequisites rather
than adding mandatory Key Vault subnet rules solely because a vault is selected.

## Deployment networking inputs

The deployment separates Function App access, runtime Storage access, and endpoint placement. The main inputs include `infrastructureNetworkingConfig`, `privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds`. Use the [configuration reference](reference.md#networking-inputs) for the accepted object shape and the [deployment guide](deploy.md#upgrading-an-existing-deployment) for renamed parameters and migration steps.

A private-endpoint subnet must be eligible for private endpoint placement and must not be the delegated outbound integration subnet. App and Storage endpoint placement can use one shared nondelegated subnet or separate subnets. The Storage service endpoint source list and private endpoint placement are separate choices; selecting one does not implicitly authorize the other.

Backend resolution does not add private-endpoint, session-host, integration, operator, or recovery
subnets to runtime allowlists. Review each Storage and Function App source list explicitly; the
form's eligible outbound-subnet default is a convenience, not proof that every required source is
authorized.

## Verify before production

1. Confirm the Function App can reach runtime Blob and Table Storage, ARM, authentication, and Microsoft Graph when cleanup is enabled.
2. Confirm operators can reach both the app and SCM paths they need, and can reach Table Storage for state inspection or recovery.
3. Verify private DNS, public access restrictions, UDRs, NSGs, firewalls/NAT, and service-endpoint rules from each actual source network.
4. Validate the chosen path in an isolated deployment in every target cloud. A template build or offline check does not prove DNS, route, firewall, identity, or runtime connectivity.

For Azure Government Secret and Top Secret, follow the authorized cloud's internal endpoint and network guidance. This public repository does not infer or publish restricted endpoint values. See [Session Host Replacer in air-gapped clouds](../../air-gapped-clouds.md#session-host-replacer-in-air-gapped-clouds).
## Scope

SHR has one execution model, regardless of SideBySide or DeleteFirst replacement mode:

| Function | Trigger | Responsibility |
| --- | --- | --- |
| `session-host-replacer-initiator` | Configurable `%TimerSchedule%` | Assess work and authorize new batches |
| `session-host-replacer-worker` | Derived `%ContinuationTimerSchedule%` | Reconcile every five minutes for SideBySide or every minute for DeleteFirst |

Both use the same lifecycle engine, managed identity, Blob host storage and Table state.
The reconciler never independently selects a newer image or authorizes another batch.
Native timer triggers need no queue extension bundle or prebuilt extension package.

## Operator RBAC and Access Setup

Provision access for the **human/operator group** separately from the Function App's managed
identity. The runtime identity's deployment and Graph permissions do not authorize a signed-in
operator, and operator permissions do not repair the runtime identity.
The [Operator Quick Guide](operate.md#operator-access-at-a-glance) maps tasks to named roles.

### Built-in role profiles

Use the following sufficient built-in combinations, scoped to this deployment. They are not a
requirement to grant broad subscription access; approved custom roles can be narrower.

| Profile | Named roles and assignment scopes |
| --- | --- |
| Troubleshooter (no resource/state changes) | **Reader** on the SHR resource group, session-host VM resource group and host-pool resource group; **Reader** on any gallery, session-host Template Spec and workbook outside those scopes; **Log Analytics Reader** on the workload workspace; **Storage Table Data Reader** on the SHR storage account or specific state tables. |
| Image-change operator | Troubleshooter access, plus **Website Contributor** on the SHR Function App to read its configuration. Preview uses **Storage Table Data Reader** on `shrContinuation`; Apply requires **Storage Table Data Contributor** on that table. |
| Recovery/configuration operator | Troubleshooter access, plus **Website Contributor** on the SHR Function App for configuration reads/writes and stop/start. Checked recovery preview uses **Storage Table Data Reader** on `shrContinuation`; Apply requires **Storage Table Data Contributor** on both `shrContinuation` and `sessionHostDeploymentState`. |
| Optional guest-log collector | **Reader** on the selected session-host VM for preview, plus `Microsoft.Compute/virtualMachines/runCommand/action` for Apply. **Virtual Machine Contributor** on that VM is a sufficient privileged option; prefer an approved narrower role when practical. No Table/app-settings access is needed for this collector. |

Table Data Contributor includes read access; it does not need a duplicate Table Data Reader
assignment at the same scope. Storage-account-level assignments cover both tables and simplify
Storage Explorer discovery; table-scoped assignments limit data access, but still pair them with
**Reader** on the storage account for resource discovery. Table roles cannot be scoped to one
SHR row: a table can contain other pools' sensitive saved requests. Use the approved storage
isolation and access-review model.

Reader on the VM and host-pool **resource groups** is intentional: recovery enumerates ARM
deployments, VMs and AVD registrations. Include separately selected scopes/subscriptions and the
gallery/Template Spec resources; access to the Function App's RG alone is not sufficient.
The workbook queries the selected **Log Analytics workspace**, so component-only monitoring
access is not a substitute. Its Application Insights components and host pools must also be
visible for discovery, and the workbook resource may live in a different RG.

**Website Contributor is privileged:** it includes `Microsoft.Web/sites/*`, allowing app
modification/deletion and access to sensitive configuration. For read-only configuration previews,
an approved custom role can instead grant `Microsoft.Web/sites/read` and
`Microsoft.Web/sites/config/list/action`. Checked recovery additionally needs
`Microsoft.Web/sites/stop/action` and `Microsoft.Web/sites/start/action`; the configuration
helper additionally needs `Microsoft.Web/sites/config/write`. Grant only the tasks approved for
the operator; do not treat preview access as harmless.

Routine troubleshooting and checked recovery do **not** require **Owner**, **User Access
Administrator**, **Virtual Machine Contributor**, or **Desktop Virtualization Contributor** on
the operator. The optional [guest-log collector](troubleshoot.md#collect-guest-logs-when-deployment-errors-are-generic)
is an explicit exception: it executes a read-only payload as SYSTEM through Run Command and needs
the separate VM permission above. Resource provisioning/redeployment, assigning roles, manually changing hosts,
and Graph/Intune administration are separate tasks with separate approvals/permissions.
Azure RBAC roles do not grant Microsoft Graph application permissions or Intune access.
See [runtime identity prerequisites](plan.md#managed-identity-prerequisites) and
[Graph permissions](deploy.md#grant-graph-api-permissions-to-managed-identity).

### Access acceptance check

Before handing the deployment to operators:

1. Assign/activate approved group roles (including PIM activation where applicable); allow RBAC
   propagation and refresh the sign-in if needed. Do not test solely as a subscription Owner.
2. With the operator identity, open the workbook and query the workload workspace; inspect a
   known ARM deployment and its operation details, plus the gallery and session-host Template Spec.
3. Use Entra authentication to read `shrContinuation` and, when needed,
   `sessionHostDeploymentState`. **Reader**, **Contributor** and **Storage Account Contributor**
   alone are not Entra Table data roles; do not switch to account keys to make the check pass.
4. Run the relevant tool's read-only preview against an eligible operation. A safety refusal
   (for example, an active lease) is not evidence that every later permission check passed.
   Verify recovery Apply separately in an isolated pilot; it stops/restarts the app and writes state.
5. Test connectivity from the Function App and operator workstation independently.
   Private endpoints are recommended, not required. Public deployments need permitted public
   access/firewall/IP rules; private deployments need private DNS and routing. RBAC grants
   neither network path. Validate cloud-specific role/service availability in the target environment.
6. If guest collection is approved, test it on an isolated SHR Windows VM with the intended
   operator identity, ready agent and approved agent endpoint access. Confirm restricted local
   report ACLs, source outcomes and actual Run Command delivery in each target cloud. The runtime
   identity uses `Microsoft.Compute/virtualMachines/extensions/read` for supplemental instance
   view (included in the existing VM Contributor grant); custom runtime roles need that read
   permission or diagnostics report `Unavailable`. No runtime Run Command permission is added.

Microsoft references: [Reader](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/general#reader),
[Website Contributor](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/web-and-mobile#website-contributor),
[Log Analytics Reader](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/monitor#log-analytics-reader),
[Table data authorization](https://learn.microsoft.com/azure/storage/tables/authorize-access-azure-active-directory),
[Table role scopes](https://learn.microsoft.com/azure/storage/tables/assign-azure-role-data-access)
and [workspace access](https://learn.microsoft.com/azure/azure-monitor/logs/manage-access).

## Managed Identity Prerequisites

The Function App uses either a system-assigned identity created with the app or a pre-created
user-assigned identity. Use a user-assigned identity when its Graph permissions must exist before
the first function execution or when one identity is intentionally shared across apps. It must be
in the same region as the Function App.

Deployment grants the selected identity the Azure roles needed by the configured resources:

- **Desktop Virtualization Contributor** on the host-pool resource group.
- **Reader** on the host-pool subscription for scaling-plan queries.
- The scoped `FederalAVD SHR Scaling Plan Configuration (...)` custom role, limited to
  `Microsoft.DesktopVirtualization/scalingPlans/read` and `/write`, for verified unshared-plan
  exclusion repair. The deployer needs permission to create the role and assign it in that
  subscription. Runtime checks, not RBAC, enforce the unshared-plan/property-only constraints.
- **Contributor** on the session-host resource group.
- **Reader** on the image gallery or marketplace resources.

Azure roles do not grant Microsoft Graph application permissions. Native Entra-joined hosts require
Entra device cleanup in every replacement mode. Intune-enrolled native Entra-joined hosts also
require Intune cleanup. AD DS and hybrid-joined hosts retain the cleanup options described in the
[configuration reference](reference.md#device-cleanup). Do not assume Intune is
available in Azure Government Secret or Top Secret; follow the target environment's support
guidance.

Commands below use PowerShell 7.4 or later **on your workstation**, `Az.Accounts`,
`Microsoft.Graph`, and the correct cloud/subscription context. Install the modules if needed:

```powershell
Install-Module Az -Scope CurrentUser
Install-Module Microsoft.Graph -Scope CurrentUser
```

## Function App prerequisites

A new deployment creates a Premium Windows plan (P0v3, with the configured zone-redundancy
option) unless an existing compatible plan is supplied. Existing plans must be Premium v3
(P0v3-P3v3), Elastic Premium (EP1-EP3), or Premium v2 (P1v2-P3v2). Consumption, Linux, and
Standard/Basic plans are not supported. The Function App requires Always On. VNet integration
support is needed when using private network paths.

The Bicep `powerShellVersion` default is `7.6`; select a runtime supported by Functions v4 in the
deployment region. PowerShell 7.6 requires .NET 10. PowerShell 7.4 or later on your workstation
is for the operator commands and is separate from the Function App runtime. See the
[configuration reference](reference.md#function-app-runtime) and [Microsoft's
PowerShell reference](https://learn.microsoft.com/azure/azure-functions/functions-reference-powershell#running-local-on-a-specific-version).

The Template Spec is optional for CLI deployments but recommended for first deployments using
the guided form. Application Insights is enabled when a Log Analytics workspace is supplied;
runtime Storage is created by the deployment for Function App use.


**Next:** [Documentation library](../../README.md).
