[FederalAVD](../../README.md) › [Docs](../README.md) › [Troubleshoot](README.md) › Deployment errors
[Triage index](README.md) · **Deployment errors**

# Deployment errors

Use the error or symptom to find deployment checks and recovery steps.

## Contents

- [Role Assignment Failure](#role-assignment-failure)
- [Credentials Are Visible in Nested Deployment Parameters](#credentials-are-visible-in-nested-deployment-parameters)
- [Existing Key Vault Is Defined More Than Once](#existing-key-vault-is-defined-more-than-once)
- [Redeployment](#redeployment)
- [WinError 193](#winerror-193)
- [Encryption at Host Not Enabled](#encryption-at-host-not-enabled)
- [Key Vault Name Conflict After Cleanup](#key-vault-name-conflict-after-cleanup)
- [RBAC Propagation Delay](#rbac-propagation-delay)
- [Managed Identity Token Request Fails with HTTP 400](#managed-identity-token-request-fails-with-http-400)
- [LinkedAuthorizationFailed for DES, DCR, or DCE](#linkedauthorizationfailed-for-des-dcr-or-dce)
- [Run Commands Stuck or Blocking Redeployment](#run-commands-stuck-or-blocking-redeployment)
- [Storage Blob Data Access Fails with 403](#storage-blob-data-access-fails-with-403)
- [Key Vault Crypto Officer Missing — CMK Deployment Fails with Forbidden](#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden)
- [Editing customer-examples/ Instead of customer/ — Changes Missing or Overwritten](#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten)
- [CMK Deployment Fails — Image Management Deployed Before AVD Shared Services](#cmk-deployment-fails--image-management-deployed-before-avd-shared-services)

## Role Assignment Failure

### Symptom

You receive an error similar to the following:

```json
{
    "status": "Failed",
    "error": {
        "code": "RoleAssignmentUpdateNotPermitted",
        "message": "Tenant ID, application ID, principal ID, and scope are not allowed to be updated."
    }
}
```

### Problem

This error means ARM attempted to PUT a role assignment resource at a specific GUID, but that GUID already exists with different immutable properties (principal ID, tenant ID, or scope). There are two common causes:

**Cause 1 — Orphaned role assignment.** A role assignment exists whose principal (user, group, service principal, or managed identity) has since been deleted. ARM uses a deterministic GUID formula (`guid(scope, principalId, roleDefinitionId)`) to name role assignments. If the managed identity was deleted and recreated, the new principal has a different object ID, which changes the deterministic GUID ARM wants to use — but the old GUID (pointing at the now-deleted principal) may still exist, and ARM cannot update its `principalId`.

**Cause 2 — Portal-created assignment at a conflicting GUID.** If someone manually created a role assignment through the portal, Azure generates a random GUID for it. If that random GUID happens to match the deterministic GUID this solution's ARM template computes for a *different* role assignment (different role, principal, or scope), ARM will try to overwrite an immutable field on the portal-created assignment and fail. More commonly, the portal assignment creates a *duplicate* for the same principal+role+scope combination, which ARM then cannot reconcile with its own resource.

### Solution

**Step 1 — Find and remove orphaned assignments** (principal no longer exists):

```powershell
$orphanedRoleAssignments = Get-AzRoleAssignment | Where-Object -Property DisplayName -eq $null
if ($orphanedRoleAssignments.Count -eq 0) {
    Write-Output "No orphaned role assignments found."
} else {
    Write-Output "Found $($orphanedRoleAssignments.Count) orphaned role assignment(s)."
    $orphanedRoleAssignments | ForEach-Object {
        Write-Output "Removing: RoleAssignmentId=$($_.RoleAssignmentName) | ObjectId=$($_.ObjectId) | Role=$($_.RoleDefinitionName) | Scope=$($_.Scope)"
        Remove-AzRoleAssignment -ObjectId $_.ObjectId -RoleDefinitionName $_.RoleDefinitionName -Scope $_.Scope
    }
}
```

**Step 2 — Find and remove portal-created duplicates** for a specific principal+role+scope:

```powershell
# Substitute the values from your failed deployment
$scope           = '/subscriptions/<subscriptionId>/resourceGroups/<resourceGroupName>'
$roleDefinition  = 'Contributor'   # e.g. Contributor, Key Vault Crypto Officer
$principalId     = '<objectId>'    # object ID of the managed identity or service principal

# List ALL assignments for this combination — there should be exactly one
Get-AzRoleAssignment -Scope $scope -RoleDefinitionName $roleDefinition -ObjectId $principalId |
    Format-List RoleAssignmentName, RoleDefinitionName, ObjectId, Scope, DisplayName

# Remove any duplicates (keep at most one, or remove all and let ARM recreate)
Get-AzRoleAssignment -Scope $scope -RoleDefinitionName $roleDefinition -ObjectId $principalId |
    ForEach-Object {
        Write-Output "Removing assignment: $($_.RoleAssignmentName)"
        Remove-AzRoleAssignment -RoleAssignmentId $_.RoleAssignmentId
    }
```

After removing the conflicting assignment(s), redeploy — ARM will recreate the assignment at its deterministic GUID.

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

## RBAC Propagation Delay

### Symptom

A deployment that succeeds on subsequent runs fails on the first run with a 403 or `AuthorizationFailed` error, typically during a Run Command or storage access step shortly after role assignments are created.

### Problem

Azure role assignments can take several minutes to propagate through the authorization system after being created. This solution creates managed identity role assignments early in the deployment (e.g., Storage Blob Data Contributor, Key Vault Crypto Officer) and then immediately uses those identities in later stages. In some environments — particularly fresh subscriptions or subscriptions with slow RBAC replication — the propagation window exceeds the deployment stage gap.

### Solution

Simply redeploy. The role assignments are already in place from the first run and will be fully propagated by the time the second deployment reaches the failing stage. No changes to parameters are needed.

If the failure recurs consistently, check that the managed identity being used is the correct one — a mismatch between the identity expected by the deployment and the one that holds the role is a common cause of persistent 403 errors.

## Managed Identity Token Request Fails with HTTP 400

### Symptom

A private customization or artifact download fails and its log contains messages such as:

```text
Category=IdentityUnavailable; HTTP=400
Managed identity token request failed after 12 attempts.
```

### Problem

HTTP 400 from the Azure Instance Metadata Service (IMDS) is ambiguous. It can mean that the
requested user-assigned identity is not attached to the VM, the supplied client ID is wrong, or a
newly attached identity has not propagated to IMDS yet. This happens before Storage RBAC is
evaluated, so adding a Storage role does not correct an IMDS HTTP 400.

FederalAVD private customizations retry transient IMDS failures for up to 12 attempts with a
10-second delay. A failure after all attempts usually indicates an attachment or client-ID problem
rather than a short propagation delay.

### Solution

Confirm that the expected user-assigned identity is attached to the affected VM:

```powershell
az vm identity show `
    --resource-group '<session-host-resource-group>' `
    --name '<vm-name>' `
    --output json
```

Compare the attached identity's `clientId` with the customization deployment's
`UserAssignedIdentityClientId`. Also confirm that VM routing or proxy configuration does not send
the link-local IMDS address `169.254.169.254` through a proxy or virtual appliance.

For a newly attached identity, wait several minutes and rerun the failed customization or policy
remediation. If the identity is absent, correct the policy or deployment parameters that supply
`artifactsUserAssignedIdentityResourceId` and redeploy.

Customization logs are written to `C:\Windows\Logs\<customization-name>.log` on the VM.

## LinkedAuthorizationFailed for DES, DCR, or DCE

### Symptom

Deployment or Azure Policy remediation fails with `LinkedAuthorizationFailed`. The message names a
principal that can modify the target VM or association but cannot read or use a linked resource
such as a Disk Encryption Set (DES), Data Collection Rule (DCR), or Data Collection Endpoint (DCE).

### Problem

Authorization on the session-host resource group does not automatically grant access to resources
linked from a VM or monitoring association. The identity named in the error needs permission at the
linked resource scope, which can be in another resource group or subscription.

For automated host pools, the relevant identities and minimum linked-resource roles are:

| Identity | Linked resource | Required role |
| --- | --- | --- |
| Automated host-pool managed identity | Existing DES | Reader |
| Automated policy assignment identity | DCR | Reader |
| Automated policy assignment identity | DCE | Monitoring Contributor |

### Solution

Read the error's `client` or principal object ID and `linked scope`; do not assume the deployment
operator is the failing identity. Verify the assignment directly on the linked resource:

```powershell
Get-AzRoleAssignment `
    -ObjectId '<principal-object-id-from-error>' `
    -Scope '<linked-resource-id-from-error>' |
    Format-Table RoleDefinitionName, Scope
```

Redeploy the current automated host-pool template to create the expected assignments. If approved
existing resources are supplied from a scope where the deployment cannot create role assignments,
have the resource owner grant the role shown above and then rerun the failed deployment or policy
remediation.

## Run Commands Stuck or Blocking Redeployment

### Symptom

A deployment fails with a conflict or overwrite error on a Run Command resource, or redeployment of the `runCommandsOnVms` add-on or session hosts add-on fails because a Run Command with the same name already exists on one or more VMs.

### Problem

Azure VM Run Commands are persistent ARM resources (`Microsoft.Compute/virtualMachines/runCommands`). If a deployment failed or was interrupted, the Run Command resource remains on the VM in a `Running`, `Failed`, or `Succeeded` state. ARM uses the Run Command name as a unique key per VM, so re-deploying the same command while the resource still exists causes a conflict. Each VM also has a per-VM limit on the total number of Run Commands (~25); repeated deployments without cleanup can exhaust this limit.

### Solution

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

## Storage Blob Data Access Fails with 403

### Symptom

Running `Update-ImageArtifacts.ps1` (or any script that uploads to the artifacts or build-logs storage account) fails with:

```text
403 AuthorizationFailure
This request is not authorized to perform this operation using this permission.
```

or

```text
AuthorizationFailed: The client '…' does not have authorization to perform action
'Microsoft.Storage/storageAccounts/…'
```

### Problem

Azure Storage accounts in this solution have **shared key access disabled by default** (`allowSharedKeyAccess: false`). In this mode, data-plane operations (reading and writing blobs) require an explicit data-plane role. The `Owner` and `Contributor` built-in roles are **control-plane only** — they do not grant blob read/write access when shared key is disabled.

### Solution

Assign the appropriate data-plane role to the identity that runs the upload or deployment scripts:

| Operation | Required role | Scope |
| --- | --- | --- |
| Upload artifacts (`Update-ImageArtifacts.ps1`) | **Storage Blob Data Contributor** | Artifacts storage account |
| Image build log collection | **Storage Blob Data Contributor** | Build logs storage account |
| Image build reads artifacts | **Storage Blob Data Reader** | Artifacts storage account |

```powershell
# Example: grant Storage Blob Data Contributor on the artifacts storage account to your user
$storageAccountId = '/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Storage/storageAccounts/<name>'
$principalId      = (Get-AzADUser -UserPrincipalName (Get-AzContext).Account.Id).Id

New-AzRoleAssignment -ObjectId $principalId `
    -RoleDefinitionName 'Storage Blob Data Contributor' `
    -Scope $storageAccountId
```

After assigning the role, wait a few minutes for RBAC propagation (see [RBAC Propagation Delay](#rbac-propagation-delay)) then retry.

## Key Vault Crypto Officer Missing — CMK Deployment Fails with Forbidden

### Symptom

A deployment that uses Customer-Managed Keys (CMK) fails with:

```text
Forbidden: The user, group, or application does not have keys get/wrapKey/unwrapKey permission
on key vault '…'.
```

or similar 403/Forbidden errors against Key Vault key operations.

### Problem

Key Vault operates a **data-plane permission model separate from Azure RBAC control-plane**. `Owner` and `Contributor` grant management rights over the Key Vault resource itself but do **not** grant permission to perform key operations (Get, WrapKey, UnwrapKey) on keys stored inside the vault when the vault uses Azure RBAC authorization (`enableRbacAuthorization: true`, which is the default in this solution).

### Solution

For the standard host pool's disk and FSLogix storage CMK, the deployer does not need this role: the deployment creates those keys through Azure Resource Manager and assigns **Key Vault Crypto Service Encryption User** on each key to the identity that encrypts. For `wrapKey` or `unwrapKey` errors, first confirm that the disk encryption set or storage encryption identity has that role on the key, or on the vault or a higher scope it inherits from. Confidential VM disk CMK creates its key through Run Command, and the deployment VM's identity receives **Key Vault Crypto Officer**. Assign **Key Vault Crypto Officer** to the deploying identity only when it creates or manages keys through the Key Vault data plane.

When an identity must create or manage keys through the Key Vault data plane, assign it **Key Vault Crypto Officer** scoped to the encryption Key Vault:

```powershell
$keyVaultId  = '/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<name>'
$principalId = (Get-AzADUser -UserPrincipalName (Get-AzContext).Account.Id).Id

New-AzRoleAssignment -ObjectId $principalId `
    -RoleDefinitionName 'Key Vault Crypto Officer' `
    -Scope $keyVaultId
```

For Key Vault roles used by deployment and automation identities, see [Key Vault roles](../reference/custom-roles.md#key-vault-roles).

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
