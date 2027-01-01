[FederalAVD](../../README.md) › [Docs](../README.md) › [Troubleshoot](README.md) › Deployment permission errors
[Triage index](README.md) · **Deployment permission errors**

# Deployment permission errors

Use the error or symptom to find authorization and access recovery steps.

For other deployment failures, see [Deployment errors](deployment.md).

## Contents

- [Role Assignment Failure](#role-assignment-failure)
- [RBAC Propagation Delay](#rbac-propagation-delay)
- [Managed Identity Token Request Fails with HTTP 400](#managed-identity-token-request-fails-with-http-400)
- [LinkedAuthorizationFailed for DES, DCR, or DCE](#linkedauthorizationfailed-for-des-dcr-or-dce)
- [Storage Blob Data Access Fails with 403](#storage-blob-data-access-fails-with-403)
- [Key Vault Crypto Officer Missing — CMK Deployment Fails with Forbidden](#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden)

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

**Next:** [Troubleshooting triage](README.md).
