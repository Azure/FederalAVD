[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# AVD Hybrid (Azure Arc)

This subscription-scoped add-on deploys an Azure Virtual Desktop (AVD) Hybrid control plane and
optionally onboards existing Azure Arc-enabled Windows session hosts using
`Microsoft.AzureVirtualDesktop.CloudDeviceExtension`.

It uses the sibling shared module
[`deployManagedIdentity.bicep`](../../../deployments/shared/modules/resourceModules/desktopVirtualization/hostPools/deployManagedIdentity.bicep)
on GA API `2025-10-10` so host-pool system-assigned managed identities work without enabling the
legacy feature flag required on `2023-09-05`, while keeping the core standard host-pool template
unchanged.

## Operating modes

| Mode | Purpose | Control plane | Registration token |
| --- | --- | --- | --- |
| `Create` (default) | Deploy a new AVD Hybrid control plane, assign `Reader` on a dedicated Arc RG, and optionally onboard initial Arc hosts | Creates host pool (MI enabled, `startVMOnConnect: false`), app group, group RBAC (`principalType: 'Group'`), and creates or updates a feed workspace directly via `workspaces/deploy.bicep` | Explicit `registrationTokenOperation` (`None` default in Bicep for idempotent redeploys; `Update` default with 4-hour expiration in Portal `Create` mode; `Delete` to revoke) |
| `Existing` | Day-2 scale-out onto an existing host pool | Skipped | Reads an existing valid token via `listRegistrationTokens()` directly into `protectedSettings`; never passed as a parameter or emitted as an output |

## Architecture boundary and cloud support

This add-on is **not supported in Azure Government Secret or Top Secret (air-gapped clouds)** and
fails closed via `NotSupportedInAirGapped = $true` in `tools/New-TemplateSpecs.ps1` because it
requires live connectivity to Azure-hosted AVD brokering and Azure Arc endpoints.

It isolates AVD Hybrid from `deployments/hostpools/` to preserve Template Spec inline headroom,
keep `hostPools/deploy.bicep` on `2023-09-05` for sovereign and air-gapped clouds, and wire
`workspaces/deploy.bicep` directly without creating a global workspace or workspace Private
Endpoint. See [AVD Hybrid (Azure Arc) add-on](../../plan/architecture.md#avd-hybrid-azure-arc-add-on)
in the design guide for details.

**Next:** [Plan](plan.md)
