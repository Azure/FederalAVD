[FederalAVD](../../README.md) › [Docs](../README.md) › [Troubleshoot](README.md) › Deployment errors
[Triage index](README.md) · **Deployment errors**

# Deployment errors

Use the error or symptom to find deployment checks and recovery steps.

For authorization and access failures, see [Deployment permission errors](deployment-permissions.md).

## Contents

- [Credentials Are Visible in Nested Deployment Parameters](#credentials-are-visible-in-nested-deployment-parameters)
- [Existing Key Vault Is Defined More Than Once](#existing-key-vault-is-defined-more-than-once)
- [Redeployment](#redeployment)
- [WinError 193](#winerror-193)
- [Encryption at Host Not Enabled](#encryption-at-host-not-enabled)
- [Key Vault Name Conflict After Cleanup](#key-vault-name-conflict-after-cleanup)
- [Run Commands Stuck or Blocking Redeployment](#run-commands-stuck-or-blocking-redeployment)
- [Editing customer-examples/ Instead of customer/ — Changes Missing or Overwritten](#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten)
- [CMK Deployment Fails — Image Management Deployed Before AVD Shared Services](#cmk-deployment-fails--image-management-deployed-before-avd-shared-services)

## Credentials Are Visible in Nested Deployment Parameters

Older shared modules passed FSLogix domain credentials through an ordinary Run Command parameter
array, helper domain-join settings through an ordinary extensions array, and NetApp Active Directory
credentials through an ordinary object. VM `protectedParameters` and extension `protectedSettings`
protect the resource boundary, but do not redact an earlier nonsecure deployment parameter.

The corrected modules use secure object contracts across these boundaries. See
[secure deployment credential boundaries](../plan/architecture.md#secure-deployment-credential-boundaries).
Rebuild and republish every consuming template before retrying. Updating the source alone does not
replace scripts or contracts embedded in an existing published Template Spec.

Treat credentials visible in deployment history as exposed. Coordinate credential rotation, update
their Key Vault secrets or approved parameter source, review access to the affected deployment
records, and remediate historical records through the approved operator process. Redeployment does
not erase older records. Verify future redaction with synthetic credentials and a reader-level
account; do not print or copy real passwords while investigating.

## Existing Key Vault Is Defined More Than Once

Older standard host-pool and standalone FSLogix Storage templates declared separate existing
resources for credentials and encryption even when both selections identified the same vault.
ARM language version 2.0 could reject those duplicate resource identities.

The corrected templates reuse the credentials-vault reference when the resource IDs match,
ignoring case. Separate vault selections retain separate references. Automated host pools
already resolve these roles without duplicate vault declarations in their entry template.

An existing vault can serve both roles if it meets the credential and encryption requirements:
ARM template secret access, the required deployment and encryption permissions, and Premium SKU
when using RSA-HSM keys. This does not merge newly created credential and encryption vaults or
change their settings.

Rebuild and republish the affected template before retrying. Selecting distinct existing vaults
is a workaround when the published template has not yet been updated.

## Redeployment

If you need to redeploy this solution due to an error or to add resources, be sure the virtual machines (aka session hosts) are turned on.  For "pooled" host pools, you must disable scaling as well.  If the virtual machines are shutdown, the deployment will fail since virtual machine extensions cannot be updated when virtual machines are in a shutdown state.

> **Caution:** Confirm the exact VM name and resource group before deleting it; deletion can't be undone.

If you existing deployment resource groups, you should delete the virtual machine in this resource group in order to ensure a fresh virtual machine is used to run the deployment scripts leveraged by this solution.

## WinError 193

A `[WinError 193]` or `missing tolower` error can indicate a corrupt Bicep installation. Reinstall Bicep using the [Microsoft installation instructions](https://learn.microsoft.com/azure/azure-resource-manager/bicep/install), then retry the deployment.

## Encryption at Host Not Enabled

### Symptom

Deployment fails with an error similar to:

```text
Encryption at host is not enabled for this subscription.
To enable it, register the 'EncryptionAtHost' feature for provider 'Microsoft.Compute'.
```

### Problem

`encryptionAtHost: true` is the default in this solution for hostpool, imageBuild, and sessionHosts deployments. This feature must be explicitly registered on the subscription before any VMs using it can be deployed. The registration is a one-time operation per subscription.

### Solution

Register the feature and wait for it to complete before redeploying:

```powershell
Register-AzProviderFeature -FeatureName EncryptionAtHost -ProviderNamespace Microsoft.Compute

# Check registration state — wait until RegistrationState is 'Registered' (can take a few minutes)
Get-AzProviderFeature -FeatureName EncryptionAtHost -ProviderNamespace Microsoft.Compute
```

Once `RegistrationState` shows `Registered`, redeploy. If you cannot enable this feature in your environment, set `encryptionAtHost: false` in your parameters file.

## Key Vault Name Conflict After Cleanup

### Symptom

Deployment fails with an error similar to:

```text
A vault with the same name already exists in deleted state.
You need to either recover or purge existing key vault before creating the new one.
```

### Problem

Azure Key Vault names are globally unique and retained in soft-deleted state for 7–90 days after deletion (default is 90 days with purge protection enabled). If a previous deployment created a Key Vault with the same name and it was subsequently deleted, the name is unavailable until the soft-deleted vault is purged.

### Solution

Recover or purge the soft-deleted vault before redeploying:

```powershell
# List soft-deleted Key Vaults
Get-AzKeyVault -InRemovedState

# Option 1: Recover the vault (restores it to the original resource group)
Undo-AzKeyVaultRemoval -VaultName '<key-vault-name>' -ResourceGroupName '<resource-group-name>' -Location '<region>'

# Option 2: Purge the vault permanently (irreversible — use only if recovery is not needed)
Remove-AzKeyVault -VaultName '<key-vault-name>' -InRemovedState -Location '<region>' -Force
```

> **Note:** Purging a Key Vault is irreversible. All keys, secrets, and certificates in the vault are permanently deleted. Only purge if you are certain the vault contents are no longer needed.

### Prevention

In test or development environments, set `keyVaultRetentionInDays: 7` for the new combined vault to shorten retention before its deleted name can be reused. Keep the default of `90` in production. Existing vault retention is not changed by adoption.

## Run Commands Stuck or Blocking Redeployment

### Symptom

A deployment fails with a conflict or overwrite error on a Run Command resource, or redeployment of the `runCommandsOnVms` add-on or session hosts add-on fails because a Run Command with the same name already exists on one or more VMs.

### Problem

Azure VM Run Commands are persistent ARM resources (`Microsoft.Compute/virtualMachines/runCommands`). If a deployment failed or was interrupted, the Run Command resource remains on the VM in a `Running`, `Failed`, or `Succeeded` state. ARM uses the Run Command name as a unique key per VM, so re-deploying the same command while the resource still exists causes a conflict. Each VM also has a per-VM limit on the total number of Run Commands (~25); repeated deployments without cleanup can exhaust this limit.

### Solution

> **Caution:** These examples delete Run Command resources in bulk. List them first and confirm the VM and names; deletion can't be undone.

Remove the Run Command resources before redeploying. The VM does not need to be running to delete a Run Command ARM resource.

**PowerShell (Az module):**

```powershell
# List all run commands on a VM
Get-AzVMRunCommand -ResourceGroupName '<session-host-resource-group>' -VMName '<vm-name>'

# Remove a specific run command by name
Remove-AzVMRunCommand -ResourceGroupName '<session-host-resource-group>' -VMName '<vm-name>' -RunCommandName '<run-command-name>'

# Remove ALL run commands from a single VM
Get-AzVMRunCommand -ResourceGroupName '<session-host-resource-group>' -VMName '<vm-name>' |
    ForEach-Object {
        Remove-AzVMRunCommand -ResourceGroupName '<session-host-resource-group>' -VMName '<vm-name>' -RunCommandName $_.Name
    }

# Remove all run commands from multiple VMs
$resourceGroupName = '<session-host-resource-group>'
$vmNames = @('<first-vm-name>', '<second-vm-name>', '<third-vm-name>')
foreach ($vmName in $vmNames) {
    Get-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName |
        ForEach-Object {
            Remove-AzVMRunCommand -ResourceGroupName $resourceGroupName -VMName $vmName -RunCommandName $_.Name
        }
}
```

**Azure CLI:**

```bash
# List all run commands on a VM
az vm run-command list --resource-group '<session-host-resource-group>' --vm-name '<vm-name>'

# Remove a specific run command
az vm run-command delete --resource-group '<session-host-resource-group>' --vm-name '<vm-name>' --name '<run-command-name>' --yes

# Remove all run commands from a VM
az vm run-command list --resource-group '<session-host-resource-group>' --vm-name '<vm-name>' \
  --query '[].name' -o tsv | \
  xargs -I{} az vm run-command delete \
    --resource-group '<session-host-resource-group>' --vm-name '<vm-name>' --name {} --yes
```

**Azure portal:**

1. Navigate to the VM in the Azure portal.
2. Under **Operations**, select **Run command**.
3. Select the **Managed** tab to view persistent Run Command resources.
4. Click the run command to open it, then select **Delete**.

---

## Editing customer-examples/ Instead of customer/ — Changes Missing or Overwritten

### Symptom

- You edited a parameter file or artifact and the changes are gone after a `git pull`.
- A parameter file you modified does not appear in `git status`.
- You committed and pushed, but the file you changed is not in the remote repo.

### Problem

The `customer/` folder is **git-ignored by design** (via `.gitignore`). It is intended to hold your environment-specific, potentially sensitive configuration that should never be committed to the shared repo. However, `customer-examples/` *is* tracked — it contains the reference examples shipped with the solution. If you edit files inside `customer-examples/` directly, those changes **will** be overwritten the next time the repo is updated.

### Solution

Always copy example files into the appropriate `customer/` subfolder before editing:

```powershell
# Copy a host pool parameter example to your working location
Copy-Item customer-examples/parameters/hostpools/hostpool.parameters.example.json `
          customer/parameters/hostpools/myenv.parameters.json
```

- Edit only files under `customer/parameters/`, `customer/artifacts/`, etc.
- Do not edit files under `customer-examples/` unless you are intentionally updating the reference example for others (rare).
- If you need to version-control your customer files, manage that in a separate private repo and reference it alongside this repo.

---

## CMK Deployment Fails — Image Management Deployed Before AVD Shared Services

### Symptom

The [Image Management deployment](../solutions/image-management/deploy.md) (Step 2) fails with an error such as:

```text
Resource 'kv-avd-…' was not found.
```

or Image Management storage is created without the intended CMK, or the expected gallery Disk
Encryption Set is not created, even though `keyManagementStorageAccounts` or
`keyManagementGalleryImageVersions` selects a customer-managed option.

### Problem

When using Customer-Managed Keys, Image Management needs the encryption Key Vault resource ID at
deployment time. `keyManagementStorageAccounts` applies CMK to the artifacts and build-log storage
accounts. `keyManagementGalleryImageVersions` creates the Disk Encryption Set that Image Build uses
for build VM disks and published gallery image versions. If the Key Vault does not yet exist, the
resource reference fails. Deploying Step 2 before Step 1 is the most common cause.

### Solution

Follow the documented deployment sequence when Image Management uses CMK:

```text
Step 1 (sharedServices)  →  Step 2 (imageManagement)  →  Step 3 (imageBuild, optional)  →  Step 4 (hostpool)
```

Deploy AVD Shared Services (Step 1) first, wait for it to succeed, then proceed to Image Management
(Step 2). Run Image Build (Step 3) only when publishing a custom image. If you already deployed
Image Management without CMK, deploy Step 1 and then redeploy Step 2 with the required storage or
gallery image-version key-management options.

**Next:** [Troubleshooting triage](README.md).
