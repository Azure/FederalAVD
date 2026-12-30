[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Plan Session Hosts
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Session Hosts

## Prerequisites

Before deploying session hosts, ensure the following are in place:

1. **Existing AVD host pool** with a registration token valid for the entire deployment. Generate
   the token shortly before deployment; do not copy it into parameters. See Microsoft's
   [registration-key instructions](https://learn.microsoft.com/azure/virtual-desktop/add-session-hosts-host-pool#generate-a-registration-key).

2. **Credentials Key Vault** containing the required secrets (see [Key Vault Secrets](reference.md#key-vault-secrets)).

3. **Subnet** with available IP addresses in the target region.

4. **Image** — a marketplace image SKU or an Azure Compute Gallery image version.

5. *(Optional)* **Artifacts storage** — if using session host customizations, the artifacts container URI and a user-assigned managed identity with `Storage Blob Data Reader` access.

6. *(Optional)* **Monitoring resources** — AVD Insights data collection rule, data collection endpoint resource IDs.

---

## Required Permissions

This template deploys at **resource group scope** — no subscription-level role is required for deployment submission (unlike `hostpool.bicep`).

### Role assignments summary

| Role | Scope | Required for |
| ---- | ----- | ------------ |
| `Contributor` | **Hosts resource group** | Create VMs, NICs, OS disks, availability sets, extensions, Run Commands, DCR associations |
| `Desktop Virtualization Host Pool Contributor` | **Host pool resource group** | Read host pool properties and call `listRegistrationTokens` to obtain the registration token |
| Role granting `Microsoft.KeyVault/vaults/deploy/action` | **Credentials Key Vault** | Allow ARM to resolve credentials via `getSecret()` at deployment time |
| `Storage Blob Data Reader` | **Artifacts storage account** | *(Optional)* Download customization scripts and installers from the artifacts container |
| `Backup Contributor` | **Recovery Services Vault** | *(Optional)* Enroll VMs in a backup policy when `recoveryServicesVaultResourceId` is supplied (personal host pools) |

See [Key Vault roles](../../reference/custom-roles.md#key-vault-roles) for vault settings and identity access.

> **Note on `Contributor` scope:** Contributor on the hosts RG is the minimum practical scope. The VM, NIC, disk, extension, and Run Command resource types span three different resource providers (`Microsoft.Compute`, `Microsoft.Network`, `Microsoft.Insights`) and no single narrower built-in role covers all of them. For a tighter custom role definition see [Custom RBAC Roles — Session Hosts Add-On Operator](../../reference/custom-roles.md#5-session-hosts-add-on-operator).

### Comparison with `hostpool.bicep`

The full `hostpool.bicep` template (`targetScope = 'subscription'`) additionally requires `Microsoft.Resources/deployments/write` at **subscription scope** even when no subscription-level resources are being created. This add-on template avoids that requirement because `main.bicep` defaults to `targetScope = 'resourceGroup'`, making it suitable for operators who are constrained to resource group scope.

---

**Next:** [Deploy](deploy.md).
