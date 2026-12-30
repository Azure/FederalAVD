[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot AVD Hybrid (Azure Arc)

Diagnose common onboarding failures, registration token issues, and fail-closed template
validation errors.

## Partial failure recovery

If host 2 of N fails during onboarding, re-run in `Existing` mode targeting only the failed
machine names, pass `-assignArcResourceGroupReaderRole $false` if the host pool's managed identity
already has `Reader` on the dedicated Arc RG, and set a new `forceUpdateTag` value so ARM
re-executes `CloudDeviceExtension` on those hosts. Do not rotate registration tokens via `Create`
mode against already-enrolled hosts.

If a `Create`-mode deployment with `deployHostPoolPrivateEndpoint = true` fails mid-run, inspect
the control-plane resource group and delete any already-provisioned `hostPoolPrivateEndpoint` (and
its NIC) before retrying or abandoning the deployment so hourly Private Link meters do not accrue.

## Common failure modes

| Symptom | Likely cause | Resolution |
| --- | --- | --- |
| `Host pool does not have a valid registration token` | `Existing` mode or `Create` mode with `registrationTokenOperation: 'None'` ran without an active token, or the token expired before extension deployment | Generate a short-lived registration token on the host pool (Portal **Overview** -> **Registration key** -> **Generate new key** or `New-AzWvdRegistrationInfo`), then re-run |
| `The existing host pool does not have a system-assigned managed identity` | `Existing` mode has `assignArcResourceGroupReaderRole = true`, but the target host pool lacks a system-assigned identity | Enable a system-assigned managed identity on the host pool (API `2025-10-10` or Portal), or set `assignArcResourceGroupReaderRole = false` if the host pool's system-assigned managed identity already holds `Reader` on the dedicated Arc RG |
| `CloudDeviceExtension` succeeds, but host is not `Available` | Registration latency or outbound connectivity blocked | Wait up to 15 minutes; verify outbound reachability to both [AVD required URLs](https://learn.microsoft.com/azure/virtual-desktop/required-fqdn-endpoint?tabs=azure) and [Azure Arc network endpoints](https://learn.microsoft.com/azure/azure-arc/network-requirements-consolidated?tabs=azure-cloud#azure-arc-enabled-servers) |
| Unexpected reboot on Windows Server | Installing `CloudDeviceExtension` enables the RDSH role and triggers an automatic reboot | Pre-install the RDSH role before onboarding production Windows Server hosts |
| `Skipping AVD Hybrid (Azure Arc): not supported in this cloud.` or `avd-hybrid is not supported in this cloud. Nothing has been published.` | Default skip or explicit `-AddOns 'avd-hybrid'` selection in an air-gapped cloud | Expected fail-closed guard; AVD Hybrid requires live Azure-hosted AVD brokering and Azure Arc endpoints |

## Fail-closed input validation errors

`main.bicep` and `arcSessionHostExtensions.bicep` fail fast before creating resources when any
safety invariant is violated:

- **Control-plane RG missing:** `controlPlaneResourceGroupName` is required when `hostPoolMode` is
  `Create` and `createControlPlaneResourceGroup` is `false`.
- **Arc RG or subscription invalid:** `arcResourceGroupName` is required (and `arcSubscriptionId`
  must be a valid GUID) whenever `assignArcResourceGroupReaderRole` is `true` or `arcMachineNames`
  is non-empty.
- **Cross-subscription opt-in missing:** set `allowCrossSubscriptionArcResourceGroup` to `true`
  when targeting an Arc resource group in a different subscription.
- **Invalid resource IDs:** `existingHostPoolResourceId`, `existingFeedWorkspaceResourceId`,
  `hostPoolPrivateEndpointSubnetResourceId`, `avdPrivateDnsZoneResourceId` (when set with Private
  Endpoint enabled), and `existingLogAnalyticsWorkspaceResourceId` (when set) must be full,
  well-formed ARM resource IDs for their respective resource types.
- **Private Endpoint / public access mismatch:** `hostPoolPublicNetworkAccess` cannot be
  `Disabled` when `deployHostPoolPrivateEndpoint` is `false`. When `deployHostPoolPrivateEndpoint`
  is `true`, set `hostPoolPublicNetworkAccess` to `Disabled`, `EnabledForClientsOnly`, or
  `EnabledForSessionHostsOnly` (never `Enabled`).
- **Contradictory token action:** `registrationTokenOperation` cannot be `'Delete'` when
  `arcMachineNames` is non-empty in `Create` mode.
- **Invalid Arc machine names:** `arcMachineNames` must not contain blank/whitespace entries or
  case-insensitive duplicate names.

**Next:** [Reference](reference.md)
