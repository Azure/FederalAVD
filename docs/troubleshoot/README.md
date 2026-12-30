[FederalAVD](../../README.md) › [Docs](../README.md) › [Troubleshoot](README.md) › Troubleshooting
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](../reference/features.md) | [**Parameters**](../reference/parameters.md) | [**Compliance**](../plan/compliance/README.md) | [**BCDR**](../plan/bcdr.md)

# Troubleshooting

## Top 5 First-Deployment Mistakes

The most common errors on a first FederalAVD deployment. Each links to a full symptom → problem → fix section below.

> **Pre-flight tip:** Run `tools/Test-AvdVmSize.ps1 -Location <your-region>` before deploying to catch VM size availability and vCPU quota issues before they fail a 20-minute deployment. See [vCPU Quota Exhaustion](#vcpu-quota-exhaustion).

1. [Storage data-plane RBAC — 403 when uploading artifacts](#storage-blob-data-access-fails-with-403)
2. [Key Vault Crypto Officer missing — CMK deployment fails with Forbidden](#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden)
3. [timeStamp in parameter file causes stale versions or naming conflicts](#timestamp-in-parameter-file-causes-stale-image-versions)
4. [Editing `customer-examples/` instead of `customer/parameters/` — changes disappear on git pull](#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten)
5. [Image Management deployed before AVD Shared Services — CMK encryption fails](#cmk-deployment-fails--image-management-deployed-before-avd-shared-services)

## Session host and connection troubleshooting

If hosts do not join the domain or register, verify the domain-join credentials, VNet DNS,
connectivity to domain controllers and AVD endpoints, and the VM extension logs. For profile
failures, check FSLogix settings and event logs, storage permissions, and the selected storage
authentication method. If users cannot connect, check application-group assignments, the Desktop
Virtualization User role, host registration, and firewall rules.

For private-endpoint resolution failures, check the private DNS zone and VNet links, VNet DNS
settings, and name resolution from the session host.

```powershell
# Inspect VM extensions and custom script status
Get-AzVMExtension -ResourceGroupName $resourceGroup -VMName $vmName
Invoke-AzVMRunCommand -ResourceGroupName $resourceGroup -VMName $vmName `
    -CommandId 'RunPowerShellScript' `
    -ScriptString 'Get-Content C:\Packages\Plugins\Microsoft.Compute.CustomScriptExtension\*\Status\*.status'

# Inspect host registration and user sessions
Get-AzWvdSessionHost -ResourceGroupName $resourceGroup -HostPoolName $hostPoolName
Get-AzWvdUserSession -ResourceGroupName $resourceGroup -HostPoolName $hostPoolName
```

---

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

## FSLogix Initialization Rejects Permission-Based Sharding as Object Specific Settings

If initialization reports that Object Specific Settings require AD-domain-joined hosts despite
selecting `ShardPerms`, inspect the failed Run Command's `OSSGroups` parameter. Permission-based
sharding must pass `[]`; its storage permission groups are not OSS routing groups.

An older initializer incorrectly counted that empty JSON array as one item under Windows
PowerShell 5.1, triggering a redundant runtime OSS identity guard. Standard and automated
initializers no longer repeat this check. Deployment templates retain OSS eligibility validation;
the shared VM deployment also waits for successful domain joining before initialization.

Rebuild and republish the affected host-pool, PoC, additional-session-host, Session Host Replacer,
or session-host policy template before retrying the failed deployment or remediation through the
approved operator process. Updating the repository script alone does not replace the script
embedded in an existing Template Spec or an already submitted Run Command. If `OSSGroups` is
nonempty, correct the deployment inputs rather than bypassing the identity guard.

## FSLogix Initialization Fails With a Null-Valued Expression for Separate Office Accounts

If the initializer log points to `ToLowerInvariant()` in the Office account uniqueness check,
older standard session-host templates may have converted empty remote-account arrays into null
entries. This affects local-only Profile and Office configurations, including Entra Kerberos
shards; it does not mean that remote storage or storage-account keys are required.

The corrected initializer normalizes empty JSON arrays to empty PowerShell collections. Rebuild
and republish the affected host-pool, PoC, additional-session-host, or Session Host Replacer
template, then retry the failed host deployment through the approved operator process. Updating
the repository script does not change a Run Command already submitted to Azure.

## FSLogix Initialization Hangs When a Storage Key Starts With a Slash

Older templates passed Azure Files keys to `cmdkey.exe` without quoting the password value.
A valid Base64 key beginning with `/` could trigger a password prompt under Run Command, leaving
fresh EntraId/AzureFiles session hosts waiting until the 900-second initialization timeout and
preventing subsequent agent registration.

Use regenerated templates containing the self-contained native `CredWriteW` credential writer. The
same correction is included in the storage-key update add-on. Updating repository scripts alone
does not update an already published Template Spec or an existing submitted deployment.
Rebuild/republish the affected template and retry through the approved host-deployment process.
Do not regenerate an active account key merely to avoid its first character; coordinate all
consumers using the [key-update add-on's rotation precautions](../../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md#credential-storage-and-rotation-safety).

If the native write reports a Win32 error, verify the actual Run Command identity, permission to
use `Add-Type`, effective credential-storage policy and required restart. The
[credential-storage security option](https://learn.microsoft.com/en-us/windows/security/threat-protection/security-policy-settings/network-access-do-not-allow-storage-of-passwords-and-credentials-for-network-authentication)
can prohibit persistence, and local policy cannot guarantee overriding domain or MDM settings.
Never include storage keys in troubleshooting output.

## Redeployment

If you need to redeploy this solution due to an error or to add resources, be sure the virtual machines (aka session hosts) are turned on.  For "pooled" host pools, you must disable scaling as well.  If the virtual machines are shutdown, the deployment will fail since virtual machine extensions cannot be updated when virtual machines are in a shutdown state.

If you existing deployment resource groups, you should delete the virtual machine in this resource group in order to ensure a fresh virtual machine is used to run the deployment scripts leveraged by this solution.

## WinError 193

### Symptom

[WinError 193] %1 is not a valid Win32 application
... missing tolower

### Problem

Corrupt Bizep Install

### Solution

Reinstall Bicep by following the [Microsoft Bicep installation instructions](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/install).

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

## AVD Insights DCR reports missing Perf or Event tables

### Symptom

An initial monitoring deployment fails because the destination Log Analytics workspace lacks
`Perf`, `Event`, or both tables, but the same deployment succeeds when rerun.

### Cause and deployment behavior

Workspace creation alone is not the same prerequisite as destination-table provisioning.
FederalAVD's shared monitoring path explicitly provisions both built-in tables inside the workspace
module. The DCR depends on that entire module completing. This applies to newly deployed monitoring
from Shared Services, standard and automated host pools, and the PoC.

Use rebuilt templates containing the [monitoring table prerequisites](../plan/architecture.md#monitoring-table-prerequisites).
The table resources use Microsoft's standard schemas, without supplying custom columns or table
plan/retention overrides. Do not substitute `Perf_CL`/`Event_CL` or enable a legacy monitoring
solution merely to initialize tables. No deployment script or arbitrary wait is required by this
resource graph.

### Verification

1. In deployment operations, confirm the workspace and both `Microsoft.OperationalInsights/workspaces/tables`
   resources completed before the DCR deployment. An `AuthorizationFailed` on a table requires
   `Microsoft.OperationalInsights/workspaces/tables/write` at the workspace scope or higher.
2. Verify the tables through the workspace's management-plane **Tables** view/API, not merely a
   query returning no records. No ingested rows is not evidence that a table is missing.
3. If consuming an existing workspace/DCR instead, their owner must verify table readiness; the
   consuming host-pool deployment does not bootstrap adopted monitoring resources.
4. Validate the fix using a genuinely new workspace in the affected cloud. Also redeploy against
   an existing workspace and check its schemas, custom columns, plan and retention settings.
5. If the DCR still reports missing tables after both table resources succeeded, retain the exact
   error, deployment timestamps, correlation ID and target cloud/region for investigation of
   service propagation or API availability. Resource ordering is not proof of cross-service
   readiness; do not hide a recurring failure with an unbounded retry or fixed sleep.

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

## vCPU Quota Exhaustion

### Symptom

Deployment fails with an error similar to:

```text
Operation could not be completed as it results in exceeding approved Total Regional Cores quota.
Location: usgovvirginia, Current Limit: 10, Current Usage: 8, Additional Required: 4.
```

### Problem

Azure subscriptions, particularly in government cloud environments, have per-region vCPU quotas that may be lower than commercial defaults. Deploying multiple session hosts, a deployment VM, or a high-vCPU image build VM can exhaust the available quota.

### Quick check before deploying

Run `tools/Test-AvdVmSize.ps1` to check availability, zone restrictions, and vCPU quota in about 30 seconds — before committing to a full deployment run:

```powershell
# From the repo root, with an active Azure session
.\tools\Test-AvdVmSize.ps1 -Location '<your-region>'

# Override defaults to match your parameter file
.\tools\Test-AvdVmSize.ps1 -VmSize Standard_D8ads_v5 -Location usgovvirginia -SessionHostCount 5
```

The script checks the VM family quota and the total regional vCPU quota and prints `[PASS]` / `[FAIL]` / `[WARN]` for each check. If any check fails it prints the exact remediation options.

### Solution

Check current usage and submit a quota increase request:

```powershell
# Check current vCPU usage and limits for a region
Get-AzVMUsage -Location 'usgovvirginia' |
    Where-Object { $_.Name.Value -like '*cores*' -or $_.Name.Value -like '*vCPUs*' } |
    Select-Object @{n='Name';e={$_.Name.LocalizedValue}}, CurrentValue, Limit |
    Format-Table -AutoSize
```

To request a quota increase, go to **Azure Portal → Subscriptions → [your subscription] → Usage + quotas**, filter by the region and VM family, and select **Request Increase**. In government cloud, quota increase requests may require coordination with your cloud broker or sponsor.

As a short-term workaround, reduce `sessionHostCount` or switch to a smaller `virtualMachineSize` that uses fewer vCPUs per VM. Run `tools/Get-AvailableVMSkus.ps1 -Region <location>` to see all VM sizes available in the region.

### Automated scaling plan is absent after a failed deployment

An automated host-pool deployment can have `deployDynamicScalingPlan: true` while the overall
deployment fails on another parallel branch. Inspect deployment operations before diagnosing the
scaling configuration itself. `SkuNotAvailable` on the temporary FSLogix deployment helper, for
example, is a VM capacity failure rather than a scaling-plan failure.

Current automated templates deploy scaling as a control-plane branch after the host pool and AVD
service-principal RBAC. It does not depend on FSLogix, policy, or session-host provisioning. For
older Template Spec versions that serialized scaling after provisioning, publish the current
template and redeploy. Select an available deployment-helper size when the failed operation reports
`SkuNotAvailable`.

## Automated Hosts Remain Non-Compliant After Creation

### Symptom

New dynamically created session hosts appear in the host pool, but one or more expected settings
are temporarily absent, including monitoring associations, private customizations, managed-disk
network restrictions, or other automated-host policy settings.

### Problem

Automated host-pool policies use `AfterProvisioningSuccess` evaluation delay. Azure first completes
VM provisioning, then evaluates DeployIfNotExists or Modify assignments. Policy evaluation,
managed-identity role propagation, and remediation deployments are asynchronous, so the VM can be
visible before all settings are applied.

### Solution

In the Azure portal, open **Policy > Compliance**, select the assignment scoped to the automated
session-host resource group, and inspect the component policy state and latest deployment. Allow an
initial evaluation interval before treating the host as failed.

If the resource remains non-compliant, trigger a resource-group compliance scan:

```powershell
Start-AzPolicyComplianceScan -ResourceGroupName '<session-host-resource-group>'
```

After the scan completes, use an authorized Azure Policy or VM update workflow for non-compliant assignments.
Inspect the nested remediation deployment before retrying; an authorization, identity attachment,
artifact download, or VM provisioning error requires correcting that cause rather than repeatedly
starting remediation.

## Host Pool Registration Token Expired

### Symptom

Session hosts deploy successfully but never appear as **Available** in the host pool — they remain in an **Unavailable** or **Needs Assistance** state. The AVD agent on the VM may log errors indicating the registration token is invalid or expired. For a deployment failure during initialization, see [Session host deployment fails at Initialize-SessionHost](#session-host-deployment-fails-at-initialize-sessionhost-registration-token).

### Problem

The host pool registration token embedded in the deployment has a maximum validity of 27 days. If the token was generated well before deployment started, or if the deployment ran slowly and the token expired mid-deployment, session hosts will fail to register with the host pool broker.

### Solution

For session hosts already deployed but not registered, follow Microsoft's
[agent registration troubleshooting](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-desktop/troubleshoot-agent#error-invalid_registration_token-or-expired_machine_token).
For the Session Hosts add-on, generate a fresh token and redeploy as described below; do not put
the token value in a parameter file.

## Session host deployment fails at Initialize-SessionHost (registration token)

### Symptom

The Session Hosts add-on deployment fails at the `initializeSessionHost` Run Command with an error similar to:

```text
Unable to process template language expressions for resource
'/subscriptions/<subscription-id>/resourceGroups/<hosts-resource-group>/providers/Microsoft.Compute/virtualMachines/<vm-name>/runCommands/initializeSessionHost'
at line '1' and column '<n>'. 'The language expression property 'token' can't be evaluated.'
```

The key phrase is **`The language expression property 'token' can't be evaluated`**.

### Cause

The host pool registration token is missing or expired. The add-on reads the existing token; it
does not generate one.

### Solution

Generate a new host-pool registration token that remains valid for the entire deployment using
[Microsoft's registration-key instructions](https://learn.microsoft.com/azure/virtual-desktop/add-session-hosts-host-pool#generate-a-registration-key),
then redeploy the Session Hosts add-on. See the [add-on prerequisites](../add-ons/session-hosts/plan.md#prerequisites).
Do not copy the token into deployment parameters.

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

## Entra Kerberos Private-Endpoint Configuration Fails with HTTP 404

### Symptom

Azure Files storage deployment reaches NTFS permission configuration but fails with HTTP 404 when
Entra ID Kerberos and a private endpoint are enabled.

### Problem

The storage account enterprise application's identifier URIs must include the private-link FQDN
before NTFS permission configuration authenticates through that endpoint. FederalAVD updates the
application manifest before setting NTFS permissions and grants application consent afterward.

### Solution

Confirm the managed Run Commands executed in this order:

1. Storage application manifest update
2. NTFS permission configuration
3. Storage application consent grant

Within each Azure Files configuration phase, Profile and Office Run Commands execute serially
on the shared helper VM (Profile first, then Office), with explicit `Profile-` and `Office-`
command-name prefixes. Existing unprefixed Profile Run Command resources from older deployments
are not automatically renamed or removed; remove them only through the approved operator process.
Storage account and private endpoint loops
retain their existing concurrency. This avoids overlapping role commands on that VM, but does
not guarantee recovery from a stalled guest-agent or Azure provisioning-status update. Updating
the template does not change Run Commands already submitted to Azure; validate the ordering in
a fresh deployment.

Review these logs on the temporary deployment VM:

```text
C:\Windows\Logs\Update-StorageAccountApplicationManifest-*.log
C:\Windows\Logs\Set-NtfsPermissionsAzureFiles-*.log
C:\Windows\Logs\Grant-StorageAccountApplicationConsent-*.log
```

If the manifest update failed, verify that the deployment identity has the documented Microsoft
Graph permissions and that the private endpoint FQDN resolves from the deployment VM. Correct that
failure and redeploy; do not run NTFS permission configuration before the manifest update succeeds.

## Dynamic Scaling Cannot Create Session Hosts

### Symptom

An automated host pool deploys successfully, but its dynamic scaling plan cannot create new session
hosts or retrieve the domain-join credentials.

### Problem

The tested create/delete autoscale path submits Compute VM creation as the host-pool managed
identity, not as the deployment operator or policy identity. The Azure Virtual Desktop enterprise
application separately needs subscription-level scaling-plan orchestration roles and Key Vault
secret access. Its application ID is `9cdead84-a844-4324-93f2-b2e6bb768d07`; its object ID is
tenant-specific and must not be copied from another tenant.

### Solution

Resolve the enterprise application's object ID in the deployment tenant:

```powershell
$avdServicePrincipalObjectId = az ad sp list `
    --filter "appId eq '9cdead84-a844-4324-93f2-b2e6bb768d07'" `
    --query '[0].id' `
    --output tsv
```

Supply that value as `avdServicePrincipalObjectId` and redeploy. For create/delete dynamic scaling,
the template assigns **Desktop Virtualization Power On Off Contributor** and **Desktop
Virtualization Virtual Machine Contributor** at subscription scope, plus **Key Vault Secrets User**
on the credentials Key Vault. Verify those assignments if host creation still fails.
Also verify that the host-pool managed identity has its resource-scoped VM, network, image, host
pool, credentials Key Vault, and optional Disk Encryption Set roles.

---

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

## timeStamp in Parameter File Causes Stale Image Versions

### Symptom

A new image build runs but the resulting image gallery version or temporary build resource name reuses a value from a previous run. Subsequent builds may fail with a naming conflict, or image versions are not auto-incremented as expected.

### Problem

The Image Build `timeStamp` parameter is intentionally excluded from example parameter files - it is generated fresh on every build by the calling script or at deploy time. If you export an Image Build parameter file from a Template Spec UI deployment or ARM deployment history, the exported file includes the `timeStamp` value used for that run. Saving and reusing that file causes every subsequent build to supply the same fixed timestamp. Only Image Build exposes this parameter.

### Solution

After generating or exporting an Image Build parameter file, **remove the `timeStamp` entry** before saving it for reuse:

1. Open the parameter file in a text editor.
2. Delete the line that contains `"timeStamp"` (and its associated `"value"` pair).
3. Save the file. On the next deployment the value will be auto-generated.

```json
// Remove this block from your saved parameters file:
"timeStamp": {
    "value": "2026.0210.1435"
}
```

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

## Image Build Troubleshooting

### Build fails during artifact execution

Check the artifact PowerShell script for errors, verify the build identity has Storage Blob Data Reader on artifact storage, and inspect the image VM's Run Command output. Test the artifact on a disposable VM before rebuilding the image. See [Storage Blob Data Access Fails with 403](#storage-blob-data-access-fails-with-403) for data-plane role requirements.

### Windows Update times out or fails

Check that the configured update source is reachable from the build subnet and that `updateService` and, when selected, `wsusServer` are correct. Reduce the selected update scope at the source, start from a more recent marketplace image, or set `installUpdates` to `false` and manage updates separately. Inspect Run Command output and collected logs before retrying.

### Image is not available in a target region

Confirm `imageVersionTargetRegions` includes the intended region, then inspect the Compute Gallery version's replication status and wait for replication to complete. Confirm the region's replica count is sufficient for the deployment.

### Image Build logs

For steps configured with output logging, if `collectCustomizationLogs` is enabled, each build step's Run Command output is written to the configured existing blob container; the error stream is not uploaded. The selected user-assigned identity requires Storage Blob Data Contributor on log storage. Image Management can provision the storage and grant the role when `deployBuildLogsStorageAccount = true`.

```powershell
# Set this to the log storage account resource ID.
$logStorageAccountId = '/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Storage/storageAccounts/<name>'
$parts = $logStorageAccountId.Split('/')
$storageAccount = Get-AzStorageAccount -ResourceGroupName $parts[4] -Name $parts[8]
$ctx = $storageAccount.Context

# List log names in the configured container.
Get-AzStorageBlob -Container 'image-customization-logs' -Context $ctx |
    Select-Object Name, LastModified, Length

# Download a specific log after replacing the VM, artifact, and timestamp values.
Get-AzStorageBlob -Container 'image-customization-logs' `
    -Blob '<build-vm-name>-<artifact-name>-<timestamp>.log' -Context $ctx |
    Get-AzStorageBlobContent -Destination '.'

# View one blob's content directly.
$blob = Get-AzStorageBlob -Container 'image-customization-logs' `
    -Blob '<build-vm-name>-FSLogix-<timestamp>.log' -Context $ctx
$blob.ICloudBlob.DownloadText()
```

To inspect guest Run Commands, select the build VM in Azure Portal and open **Run Commands**, or query it with Az PowerShell:

```powershell
$buildResourceGroup = '<build-resource-group>'
$buildVm = Get-AzVM -ResourceGroupName $buildResourceGroup -Name '<build-vm-name>'
Get-AzVMRunCommand -ResourceGroupName $buildResourceGroup -VMName $buildVm.Name
```

For artifact download activity, enable diagnostic logs on artifact storage and review blob access events alongside the VM Run Command output.

---

## Artifacts

### Common issues

#### Issue: Artifact script not executing

**Symptoms:**

- Run Command completes but artifact script doesn't execute
- No errors in Invoke-Customization.ps1 log

**Solutions:**

1. **Check script exists in ZIP:**

   ```powershell
   # Extract and check contents
   Expand-Archive -Path ".\MyApp.zip" -DestinationPath ".\temp" -Force
   Get-ChildItem .\temp\ -Recurse
   # Must see .ps1 file in ROOT of extracted content
   ```

2. **Verify ZIP structure:**
   - ✅ Correct: `MyApp.zip\Deploy-MyApp.ps1`
   - ❌ Wrong: `MyApp.zip\MyApp\Deploy-MyApp.ps1` (extra folder level)

3. **Check Invoke-Customization log:**

   ```powershell
   # On the VM, check the log
   Get-Content "C:\Windows\Logs\MyApp.log"
   # Look for "Finding PowerShell script in"
   ```

#### Issue: Script fails with "File not found"

**Symptoms:**

- Script runs but can't find installer or supporting files
- Error: "Cannot find path..."

**Solutions:**

1. **Use correct path resolution:**

   ```powershell
   # Wrong - don't use hardcoded paths
   $Installer = "C:\Installers\app.msi"

   # Correct - use script location
   $ScriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
   $Installer = Get-ChildItem -Path $ScriptPath -Filter "*.msi" | Select-Object -First 1

   # Alternative
   $ScriptPath = $PSScriptRoot
   ```

2. **Verify files are in artifact:**

   ```powershell
   # Check artifact folder contents before zipping
   Get-ChildItem .\customer\artifacts\MyApp\ -Recurse
   ```

#### Issue: Parameters not being received

**Symptoms:**

- Script receives wrong parameter values or no parameters
- Parameters show as empty or default values

**Solutions:**

1. **Verify parameter declaration:**

   ```powershell
   # Script must use standard named parameters
   Param(
       [Parameter(Mandatory = $false)]
       [string]$InstallMode = 'Full',

       [Parameter(Mandatory = $false)]
       [switch]$SkipShortcuts
   )
   ```

2. **Check arguments format:**

   ```json
   // Correct format in deployment
   {
     "name": "MyScript",
     "blobNameOrUri": "MyScript.zip",
     "arguments": "-InstallMode Minimal -SkipShortcuts"
   }

   // Not: "arguments": "InstallMode=Minimal;SkipShortcuts=True"
   ```

3. **Test locally with same syntax:**

   ```powershell
   # Test exactly as Invoke-Customization will call it
   & .\Deploy-MyApp.ps1 -InstallMode Minimal -SkipShortcuts
   ```

4. **Add debug logging:**

   ```powershell
   # At start of script
   Write-Host "Received parameters:"
   Write-Host "  InstallMode: $InstallMode"
   Write-Host "  SkipShortcuts: $SkipShortcuts"
   ```

#### Issue: Installation returns non-zero exit code

**Symptoms:**

- Installer executes but returns error code
- Common codes: 1603, 1619, 1641, 3010

**Solutions:**

1. **Accept common success codes:**

   ```powershell
   $Process = Start-Process -FilePath $Installer -ArgumentList $Arguments -Wait -PassThru
   $ExitCode = $Process.ExitCode

   # 3010 = reboot required (still success)
   # 1641 = reboot initiated; accept it only when that behavior is intentional
   if ($ExitCode -eq 0 -or $ExitCode -eq 3010) {
       Write-Log "Installation successful (exit code: $ExitCode)"
       exit 0
   }
   else {
       Write-Log -Category Error -Message "Installation failed with exit code: $ExitCode"
       exit $ExitCode
   }
   ```

2. **Enable detailed logging:**

   ```powershell
   # For MSI
   $LogFile = Join-Path $env:TEMP "installer.log"
   $Arguments = "/i `"$Installer`" /qn /norestart /l*v `"$LogFile`""

   # For EXE (if supported)
   $Arguments = "/silent /log:`"$LogFile`""
   ```

3. **Verify prerequisites:**
   - Check if installer requires specific OS version
   - Verify architecture matches (x86 vs x64)
   - Ensure .NET Framework or VC++ redistributables are installed

### Diagnostic tools

#### View artifact versions

```powershell
# Check what's currently deployed
$StorageAccount = "<storage-account-name>"
$Container = "<container-name>"
$Context = (Get-AzStorageAccount -ResourceGroupName "<resource-group-name>" -Name $StorageAccount).Context

Get-AzStorageBlob -Container $Container -Context $Context |
    Select-Object Name, LastModified, Length |
    Format-Table -AutoSize
```

#### Download and inspect artifact

```powershell
# Download artifact for inspection
$BlobName = "MyApp.zip"
$LocalPath = ".\temp\$BlobName"

Get-AzStorageBlobContent -Container $Container -Blob $BlobName -Destination $LocalPath -Context $Context

# Extract and inspect
Expand-Archive -Path $LocalPath -DestinationPath ".\temp\extracted" -Force
Get-ChildItem .\temp\extracted\ -Recurse
```

#### Check Run Command logs

**Image Build:**

When `collectCustomizationLogs` is enabled and a logs storage account is supplied, supported Run
Commands send output to blob storage. The container defaults to `image-customization-logs` and can
be changed with `logContainerName`. See [Image Build logs](#image-build-logs) for details on accessing them.

Alternatively, check logs directly on the build VM while it is available, before build cleanup:

```powershell
# On build VM during image build
# Each customization creates its own log file
Get-Content (Join-Path $env:SystemRoot 'Logs\<customization-name>.log')

# List all customization logs
Get-ChildItem (Join-Path $env:SystemRoot 'Logs') -Filter '*.log' |
    Sort-Object LastWriteTime
```

**Session Host:**

```powershell
# On session host, check individual customization logs
Get-Content (Join-Path $env:SystemRoot 'Logs\<customization-name>.log')

# View all customization logs sorted by execution time
Get-ChildItem (Join-Path $env:SystemRoot 'Logs') -Filter '*.log' |
    Sort-Object LastWriteTime |
    ForEach-Object {
        Write-Host "`n=== $($_.Name) (Last Modified: $($_.LastWriteTime)) ===" -ForegroundColor Cyan
        Get-Content $_.FullName -Tail 20
    }

# Check VM Run Command execution status
Get-Content "C:\WindowsAzure\Logs\Plugins\Microsoft.CPlat.Core.RunCommandWindows\*\*\RunCommand.log" -Tail 100
```

### Getting help

If you encounter issues not covered here:

1. **Check existing documentation:**
   - [Update-ImageArtifacts Script Guide](../solutions/image-management/reference-artifact-script.md)
   - [Troubleshooting Guide](README.md)
   - [Quick Start Guide](../get-started/README.md)

2. **Review example artifacts:**
   - `customer-examples/artifacts/Microsoft-VSCode/` - Simple installer example
   - `customer-examples/artifacts/Configure-Office365Policy/` - Configuration example
   - `customer-examples/artifacts/Microsoft-FSLogix/` - Download and install example

3. **Search GitHub issues:**
   - [FederalAVD Issues](https://github.com/Azure/FederalAVD/issues)
   - Search for error messages or similar problems

4. **Create a new issue:**
   - Include artifact script code
   - Include relevant log excerpts
   - Describe expected vs. actual behavior
   - Mention Azure environment (Commercial, Government, etc.)
