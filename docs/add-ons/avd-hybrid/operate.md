[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate AVD Hybrid (Azure Arc)

Review day-2 operational behavior, batching limits, managed-identity removal steps, and the
ordered teardown sequence.

## Operational behavior

- **Windows Server RDSH reboot:** installing `CloudDeviceExtension` enables the RDSH role and
  **automatically reboots** the host. Pre-install RDSH to avoid an unexpected reboot.
- **Registration latency:** allow up to **15 minutes** after `CloudDeviceExtension` reports
  `Succeeded` for the session host to report `Available`.
- **Portal form token default:** the Portal form defaults `registrationTokenOperation` to
  `'Update'` (4-hour expiration) in `Create` mode to simplify initial onboarding; switch it to
  `'None'` for idempotent redeploys or `'Delete'` to revoke an active token.
- **Large fleets:** `arcMachineNames` enforces `@maxLength(100)` per deployment. Batch larger
  fleets in groups of up to 100 machines to remain safely below ARM's 800-object limit.
- **Idempotent redeploys (`Create` mode):** Bicep defaults `registrationTokenOperation` to
  `'None'` so redeploying the control plane preserves the current registration token state. After
  initial onboarding completes, revoke any active token with `registrationTokenOperation: 'Delete'`.
- **Concurrent workspace updates:** `feedWorkspaceUpdate` performs a non-atomic read-modify-write
  of `applicationGroupReferences`; serialize concurrent `workspaceMode: 'Update'` deployments
  targeting the same feed workspace.

## Remove a host-pool managed identity

Setting `enableSystemAssignedIdentity = false` in `deployManagedIdentity.bicep` only omits the
`identity` block from the ARM PUT payload and does **not** remove an already-assigned identity.
Removing an existing identity requires setting `IdentityType: 'None'` explicitly via PowerShell
or the Azure portal, then removing the `Reader` role assignment on the dedicated Azure Arc
resource group.

## Ordered teardown sequence

Execute teardown in this order to avoid orphaned extensions or deleting shared discovery
workspaces:

1. Remove `Microsoft.AzureVirtualDesktop.CloudDeviceExtension` from each Arc test machine and
   confirm the extension lookup returns `NotFound`.
2. Log off and unregister session hosts (`--force`) from the host pool and confirm they are absent.
3. Delete `hostPoolPrivateEndpoint` (and any residual NIC) if deployed, then delete the
   application group, host pool, and any feed workspace created by this add-on (accounting for a
   custom `workspaceResourceGroupName` when set). **Preserve any shared feed workspace
   (`workspaceMode: 'Update'`) and any shared `global` discovery workspace.** Delete the
   control-plane resource group only if it was created by this add-on and contains no other
   resources.
4. Before disconnecting Azure Arc, disenroll Windows Server 2025 Arc pay-as-you-go (billing stops
   within 24 hours vs. up to 48 hours on Arc deletion) and delete any activated Windows Server 2016
   Arc ESU license resources (unlinked licenses continue billing). Then run `azcmagent disconnect`
   on the host guest (or remove the Arc machine resource in Azure) and remove the dedicated Arc
   resource group `Reader` assignment if retaining the resource group.
5. Delete the dedicated Arc test resource group only if it contains no other resources.

**Next:** [Monitor](monitor.md)
