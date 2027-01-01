[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan AVD Hybrid (Azure Arc)

Review operating system eligibility, licensing, billing traps, RBAC requirements, zero-meter
defaults, and sovereign cloud availability before deploying this add-on.

## Supported OS, licensing, and network prerequisites

Review Microsoft's official requirements before deploying:

- [AVD Hybrid overview](https://learn.microsoft.com/azure/virtual-desktop/hybrid-overview):
  - Windows Server 2016–2025 on VMs or headless physical servers must be AD DS-joined or
    hybrid-joined (Entra-only is unsupported due to the RDS licensing server dependency).
  - Single-session Windows 10/11 Enterprise on VMs or dedicated rack-mounted headless physical
    servers (never laptops or personal PCs). Windows 10 reached end of support on October 14, 2025
    and requires eligible Extended Security Updates (ESU) if still in use.
  - **Windows 10/11 Enterprise multi-session is not supported** on AVD Hybrid.
  - **Dual licensing required:** eligible OS user entitlement (RDS CAL with SA / RDS USL for
    Server; M365 / Windows Enterprise / VDA for client) plus the AVD Hybrid per-user service license.
- **No mixed pools:** do not mix Azure IaaS VMs and Azure Arc-enabled hosts in the same host pool.
- **No platform VM lifecycle:** Autoscale, Start VM on Connect, power management, and Session Host
  Configuration are unsupported. External hypervisor or cloud schedules own idle-cost management.
- **Network reachability:** session hosts must reach both
  [AVD required URLs](https://learn.microsoft.com/azure/virtual-desktop/required-fqdn-endpoint?tabs=azure)
  and
  [Azure Arc network endpoints](https://learn.microsoft.com/azure/azure-arc/network-requirements-consolidated?tabs=azure-cloud#azure-arc-enabled-servers).

## Billing traps to avoid

- **AVD per-user access pricing double-billing:** subscriptions enrolled in AVD per-user access
  pricing bill internal users even if they already hold eligible M365, Windows, or RDS licenses,
  and per-user access pricing is unsupported for Windows Server session hosts. Deploy internal AVD
  Hybrid pools only in subscriptions **not** enrolled in AVD per-user access pricing. See
  [Azure Virtual Desktop licensing](https://learn.microsoft.com/azure/virtual-desktop/licensing).
- **Windows Server 2025 Arc PAYG:** pay-as-you-go billing does not support AVMA for guest VMs
  (host PAYG does not cover guest VMs) and continues after shutdown or deprovisioning until
  disabled (billing stops within 24 hours on explicit disenrollment vs. up to 48 hours on Arc
  machine deletion).
- **Windows Server 2016 end of support (January 12, 2027):** Arc Extended Security Updates (ESU)
  carry up to a 5-calendar-day billing tail after deactivation or deletion, post-EOS one-time
  back-billing to January 12, 2027 (for new licenses, added cores, tenant/region moves, or
  reactivations/recreations), reactivation gap billing, and continued billing on
  activated-but-unlinked ESU license resources.

## Dedicated Arc resource group and caller RBAC

Place Azure Arc-enabled AVD session hosts in a **dedicated resource group containing only Arc AVD
session hosts** ([Deploy AVD Hybrid](https://learn.microsoft.com/azure/virtual-desktop/deploy-azure-virtual-desktop-hybrid)).
The host pool's system-assigned managed identity is granted `Reader`
(`acdd72a7-3385-48ef-bd42-f606fba81ae7`) strictly at that resource-group scope (never subscription
scope). Cross-subscription `arcSubscriptionId` targets (relative to the deployment subscription)
require explicit opt-in via `allowCrossSubscriptionArcResourceGroup = true`; cross-subscription
`existingHostPoolResourceId` or `existingFeedWorkspaceResourceId` targets are gated by caller
RBAC.

| Scope | Preferred role (least privilege) | Fallback | When needed |
| --- | --- | --- | --- |
| Subscription | Custom role with `Microsoft.Resources/deployments/write` | `Contributor` | All deployments (`New-AzSubscriptionDeployment` / `az deployment sub create`) |
| Subscription | Custom role with `Microsoft.Resources/subscriptions/resourceGroups/write` | `Contributor` | `createControlPlaneResourceGroup = true` |
| Control-plane RG | `Desktop Virtualization Contributor` + ABAC-constrained `Role Based Access Control Administrator` (scoped to `1d18fff3-a72a-46b5-b4a9-0b38a3cd7e63` — `Desktop Virtualization User`) + `Network Contributor` (if PE enabled) | `User Access Administrator` | `hostPoolMode = 'Create'` |
| Control-plane / workspace RG | Custom role with `Microsoft.Insights/diagnosticSettings/write` (plus `Microsoft.OperationalInsights/workspaces/read` on the target LAW) | `Monitoring Contributor` | `existingLogAnalyticsWorkspaceResourceId` is set |
| Workspace RG (separate from control-plane RG) | `Desktop Virtualization Workspace Contributor` | `Desktop Virtualization Contributor` | `workspaceMode = 'Update'` or custom `workspaceResourceGroupName` |
| Host-pool RG | Custom role with `Microsoft.DesktopVirtualization/hostPools/read` and `Microsoft.DesktopVirtualization/hostPools/listRegistrationTokens/action` | `Desktop Virtualization Host Pool Contributor` | `hostPoolMode = 'Existing'` with `arcMachineNames` |
| Dedicated Arc RG | ABAC-constrained `Role Based Access Control Administrator` (scoped to `acdd72a7-3385-48ef-bd42-f606fba81ae7` — `Reader`) | `User Access Administrator` | `assignArcResourceGroupReaderRole = true` |
| Dedicated Arc RG | `Azure Connected Machine Resource Administrator` (or `Microsoft.HybridCompute/machines/read` + `Microsoft.HybridCompute/machines/extensions/write`) | — | `arcMachineNames` is non-empty |

## Zero optional control-plane meters vs. federal hardening baseline

This add-on intentionally defaults to **zero optional metered Azure control-plane resources** so
control-plane and onboarding runs do not introduce surprise Azure infrastructure charges (external
OS/AVD Hybrid licensing and any optional Arc PAYG/ESU features are billed separately):

- `existingLogAnalyticsWorkspaceResourceId` defaults to `''` (no Log Analytics workspace created).
- `deployHostPoolPrivateEndpoint` defaults to `false` and `hostPoolPublicNetworkAccess` defaults to
  `'Enabled'`.
- No global workspace, workspace Private Endpoint, scaling plan, helper VM, or Azure IaaS VMs are
  created.

For regulated or federal Zero Trust deployments, apply this recommended hardening baseline:

- Enable `deployHostPoolPrivateEndpoint = true` and restrict `hostPoolPublicNetworkAccess` to
  `'EnabledForClientsOnly'`, `'Disabled'`, or `'EnabledForSessionHostsOnly'` (account for Private
  Link hourly and per-GB processing meters, plus egress). Note the network reachability trade-off:
  - `EnabledForClientsOnly` and `Disabled` require Azure Arc session hosts to reach the Private
    Endpoint via private DNS plus VPN or ExpressRoute.
  - `Disabled` routes **both** client and session-host traffic through per-GB Private Link meters
    (versus session-host-only under `EnabledForClientsOnly`).
  - `EnabledForSessionHostsOnly` restricts public client access instead of session-host access.
  - Keep the Private Endpoint subnet VNet in the host pool's region to avoid cross-region transfer
    and global peering charges.
- Attach an existing Log Analytics workspace via `existingLogAnalyticsWorkspaceResourceId`. Shared
  modules emit `categoryGroup: 'allLogs'` on Analytics-only log tables (including the
  non-applicable `AutoscaleEvaluationPooled` category / `WVDAutoscaleEvaluationPooled` table, plus
  `ConnectionGraphicsData`, `NetworkData`, `MultiLinkAdd`, and `SessionHostManagement`). Avoid
  setting daily ingestion caps on shared compliance or Sentinel workspaces because caps drop
  unrelated security and audit logs.
- Set restrictive `customRdpProperty` values disabling drive, clipboard, printer, and USB
  redirection (for example:
  `drivestoredirect:s:;redirectclipboard:i:0;redirectprinters:i:0;usbdevicestoredirect:s:`).
- Use short registration token lifetimes (1–4 hours) and revoke tokens after onboarding with
  `registrationTokenOperation: 'Delete'`.
- Isolate Arc session hosts in a dedicated resource group.

## Sovereign cloud availability

| Cloud | Status | Notes |
| --- | --- | --- |
| Azure Commercial | Supported (primary validation target) | Control plane, Portal form, `Create`/`Existing`/`None`/`Delete`, and Windows 11 Enterprise Arc onboarding live-tested; `WVDInsights` delivery, host-pool Private Endpoint, Windows Server RDSH auto-reboot, cross-subscription Arc RG opt-in, `RemoteApp`/`Personal`, and `workspaceMode: 'Update'` remain untested in a live deployment |
| Azure Government | Untested in a live deployment | Verify `CloudDeviceExtension` and API `2025-10-10` availability in your target Gov subscription or with your Microsoft account team |
| Azure Government Secret / Top Secret (air-gapped) | **Not supported (fail-closed)** | Requires live connectivity to Azure-hosted AVD brokering and Azure Arc endpoints; `tools/New-TemplateSpecs.ps1` sets `NotSupportedInAirGapped = $true` |

**Next:** [Deploy](deploy.md)
