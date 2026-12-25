# AVD Session Hosts Add-On

> **Part of the [Federal AVD Solution](../../../README.md)** | See also: [Host Pool Deployment Guide](../../../docs/hostpool-deployment.md) | [Session Host Replacer](../sessionHostReplacer/README.md)

Deploy additional session hosts into an existing standard-management Azure Virtual Desktop host
pool without modifying any host pool infrastructure.

> **Standard host pools only.** This add-on creates VMs and registers them with a host-pool token.
> Don't use it with an automated host pool that has Session Host Configuration, where Azure Virtual
> Desktop exclusively owns session-host creation and lifecycle. See
> [Choose a Host Pool Management Approach](../../../docs/host-pool-management.md).
>
> **Registration token required.** The host pool must have a registration token valid for the
> entire deployment. The add-on reads the existing token; it does not create one. Without a valid
> token, deployment fails at `Initialize-SessionHost`. See
> [registration token troubleshooting](../../../docs/troubleshooting.md#session-host-deployment-fails-at-initialize-sessionhost-registration-token).

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Prerequisites](#prerequisites)
- [Deployment](#deployment)
- [Parameters](#parameters)
- [Naming Convention](#naming-convention)
- [Key Vault Secrets](#key-vault-secrets)
- [Session Host Replacer Integration](#session-host-replacer-integration)

---

## Overview

The Session Hosts add-on provides a standalone Bicep template (`main.bicep`) that deploys virtual machines directly into an existing AVD host pool. It is designed for two scenarios:

1. **Standalone portal deployment** — manually scale out a host pool by adding more session hosts through the Azure portal UI form.
2. **Template Spec target for the Session Host Replacer** — the [Session Host Replacer](../sessionHostReplacer/README.md) function app loads this template as a Template Spec to perform automated, rolling session host replacements.

The template delegates VM creation to the same shared orchestration module used by the full host pool deployment, ensuring complete feature parity including FSLogix, monitoring, security baselines, and customizations.

---

## Features

- **Flexible naming** — convention mode (prefix + auto-incrementing index) or an explicit list of computer names
- **Configurable naming conventions** — uses `SHNAME`, `SHNAME-nic`, `SHNAME-osdisk`, and `avset-##` defaults unless naming parameters are supplied; the portal form can populate them from tags
- **All identity solutions** — Active Directory Domain Services, Entra Domain Services, Entra ID (cloud-only), Entra Kerberos (cloud-only), and Entra Kerberos (hybrid)
- **Marketplace and custom images** — supports marketplace SKUs or Azure Compute Gallery image versions
- **Availability strategies** — None, Availability Zones, or Availability Sets (with automatic index calculation)
- **FSLogix configuration** — Azure Files or Azure NetApp Files, all container types, cloud cache failover
- **Security** — Trusted Launch, Confidential VM, encryption at host, customer-managed keys, disk access restrictions, Secure Boot, vTPM
- **Monitoring** — Azure Monitor agent with data collection rules and endpoints
- **Post-provisioning customizations** — custom script extension configurations
- **Dedicated host support** — per-VM dedicated host group and host assignments
- **Backup** — optional enrollment in a Recovery Services Vault backup policy (personal host pools)
- **IPv6** — optional dual-stack NIC configuration
- **Intune enrollment** — automatic enrollment for Entra ID-joined hosts
- **Multi-cloud** — Azure Commercial, Azure Government, Azure Government Secret, and Azure Government Top Secret

---

## Prerequisites

Before deploying session hosts, ensure the following are in place:

1. **Existing AVD host pool** with a registration token valid for the entire deployment.
   [Microsoft documents](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-desktop/troubleshoot-agent#step-3-generate-a-new-registration-key-for-the-vm)
   an expiration from at least one hour to no more than 27 days after generation. Generate a token
   shortly before deployment using one of these methods, without copying its value into parameters:

   - **Portal:** Open the host pool, select **Overview > Registration key > Generate new key**,
     choose an expiration date and time, and select **OK**.
   - **PowerShell:** With `Az.DesktopVirtualization` installed and the host-pool subscription selected:

     ```powershell
     $expiry = (Get-Date).ToUniversalTime().AddHours(24).ToString('yyyy-MM-ddTHH:mm:ss.fffffffZ')
     New-AzWvdRegistrationInfo -ResourceGroupName '<host-pool-resource-group>' `
       -HostPoolName '<host-pool-name>' -ExpirationTime $expiry | Out-Null
     ```

   - **Azure CLI:** In PowerShell, with the `desktopvirtualization` extension available and the
     host-pool subscription selected:

     ```powershell
     $expiry = (Get-Date).ToUniversalTime().AddHours(24).ToString('yyyy-MM-ddTHH:mm:ss.fffffffZ')
     az desktopvirtualization hostpool update --resource-group '<host-pool-resource-group>' `
       --name '<host-pool-name>' --registration-info "expiration-time=$expiry" `
       'registration-token-operation=Update' --output none
     ```

   These examples use 24 hours; choose a lifetime that covers your deployment. For other shells,
   see [Microsoft's registration-key instructions](https://learn.microsoft.com/en-us/azure/virtual-desktop/add-session-hosts-host-pool#generate-a-registration-key).

2. **Credentials Key Vault** containing the required secrets (see [Key Vault Secrets](#key-vault-secrets)).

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
| `Key Vault Secrets User` | **Credentials Key Vault** | Read `VirtualMachineAdminPassword`, `VirtualMachineAdminUserName`, `DomainJoinUserPassword`, `DomainJoinUserPrincipalName` secrets via `getSecret()` at deployment time |
| `Storage Blob Data Reader` | **Artifacts storage account** | *(Optional)* Download customization scripts and installers from the artifacts container |
| `Key Vault Secrets User` | **Disk encryption Key Vault** | *(Optional)* Read the CMK key URI when `diskEncryptionSetResourceId` is provided |
| `Backup Contributor` | **Recovery Services Vault** | *(Optional)* Enroll VMs in a backup policy when `deployRecoveryServices = true` (personal host pools) |

> **Note on `Contributor` scope:** Contributor on the hosts RG is the minimum practical scope. The VM, NIC, disk, extension, and Run Command resource types span three different resource providers (`Microsoft.Compute`, `Microsoft.Network`, `Microsoft.Insights`) and no single narrower built-in role covers all of them. For a tighter custom role definition see [Custom RBAC Roles — Session Hosts Add-On Operator](../../../docs/custom-roles.md#5-session-hosts-add-on-operator).

### Comparison with `hostpool.bicep`

The full `hostpool.bicep` template (`targetScope = 'subscription'`) additionally requires `Microsoft.Resources/deployments/write` at **subscription scope** even when no subscription-level resources are being created. This add-on template avoids that requirement because `main.bicep` defaults to `targetScope = 'resourceGroup'`, making it suitable for operators who are constrained to resource group scope.

---

## Deployment

> **Before deploying:** Ensure the host pool has a registration token valid for the entire
> deployment. The add-on reads it and does not create one; without a valid token, deployment fails
> at `Initialize-SessionHost`. See [Prerequisites](#prerequisites) and
> [registration token troubleshooting](../../../docs/troubleshooting.md#session-host-deployment-fails-at-initialize-sessionhost-registration-token).

### Template Spec Portal Form (First Deployment)

Publish the add-on Template Specs with
[`New-TemplateSpecs.ps1`](../../../tools/New-TemplateSpecs.ps1), then open **Template Specs** in the
Azure portal and deploy **AVD Session Hosts**. On **Review + create**, select **Create**. After the
deployment is submitted, select **Download template and parameters** and retain the working
parameter file for subsequent PowerShell, Azure CLI, or Session Host Replacer deployments.

### Blue Button (Azure Commercial / Government Alternative)

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2FuiFormDefinition.json)
[![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2FuiFormDefinition.json)

The portal form walks through four steps:

| Step | Contents |
| ---- | -------- |
| **Deployment Basics** | Host pool subscription and selection; auto-reads host pool tags to pre-populate defaults |
| **Identity** | Identity solution, domain name, OU path (ADDS/EntraDS), credentials Key Vault |
| **Session Hosts** | Subscription/region/resource group, naming, network, image, VM size, availability, security, FSLogix, monitoring, customizations |
| **Review + Create** | ARM template validation and deployment |

### PowerShell / Azure CLI (Subsequent Deployments)

Deploy `main.json` (the compiled ARM template) with your parameter values directly:

```powershell
New-AzResourceGroupDeployment `
  -ResourceGroupName '<vm-resource-group>' `
  -TemplateFile '.\deployments\add-ons\sessionHosts\main.json' `
  -hostPoolResourceId '<host-pool-resource-id>' `
  -credentialsKeyVaultResourceId '<key-vault-resource-id>' `
  -identitySolution 'ActiveDirectoryDomainServices' `
  -subnetResourceId '<subnet-resource-id>' `
  -imageReference @{ id = '<gallery-image-version-resource-id>' } `
  -virtualMachineSize 'Standard_D4s_v5' `
  -sessionHostNamePrefix '<session-host-prefix>' `
  -sessionHostCount 2 `
  -sessionHostIndex 1
```

---

## Parameters

### Required Parameters

| Parameter | Type | Description |
| --------- | :--: | ----------- |
| `hostPoolResourceId` | string | Resource ID of the AVD host pool to register session hosts with |
| `credentialsKeyVaultResourceId` | string | Resource ID of the Key Vault containing VM and domain join credentials |
| `identitySolution` | string | Identity join method: `ActiveDirectoryDomainServices`, `EntraDomainServices`, `EntraId`, `EntraKerberos-CloudOnly`, `EntraKerberos-Hybrid` |
| `enableCloudKerberosTicketRetrieval` | bool | Optional Entra-joined host opt-in for Entra Kerberos ticket retrieval, independent of FSLogix or pool type |
| `subnetResourceId` | string | Resource ID of the subnet where session host NICs will be placed |
| `virtualMachineSize` | string | Azure VM SKU for the session hosts (e.g. `Standard_D4s_v5`) |

### Session Host Count and Naming

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `sessionHostCount` | int | `0` | Number of session hosts to deploy (convention mode) |
| `sessionHostIndex` | int | `0` | Starting index for VM name generation (convention mode) |
| `sessionHostNamePrefix` | string | `''` | Short name prefix (e.g. `avd`); ignored when `sessionHostNames` is set |
| `sessionHostNameIndexLength` | int | `2` | Number of zero-padded digits in the index (1–4) |
| `sessionHostNames` | array | `[]` | Explicit list of computer names; overrides convention mode when non-empty |

### Image

| Parameter | Type | Default | Description |
| --------- | :--: | :------: | ----------- |
| `imageReference` | object | *(required)* | Image reference for session host VMs. Use `{"publisher":"...","offer":"...","sku":"..."}` for marketplace images or `{"id":"..."}` for Compute Gallery images. |

### Availability

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `availability` | string | `None` | Availability strategy: `None`, `AvailabilityZones`, `AvailabilitySets` |
| `availabilityZones` | array | `[]` | Availability zones to spread hosts across (when `availability` is `AvailabilityZones`) |
| `availabilitySetNameConv` | string | `avset-##` | Availability set naming convention. Use `##` token for the index (e.g., `avset-01`). Pre-populated from host pool tags. |
| `dedicatedHostGroupResourceIds` | array | `[]` | Per-VM dedicated host group resource IDs |
| `dedicatedHostResourceIds` | array | `[]` | Per-VM dedicated host resource IDs |
| `preferredZones` | array | `[]` | Per-VM preferred availability zones |

### Security

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `securityType` | string | `TrustedLaunch` | VM security profile: `Standard`, `TrustedLaunch`, `ConfidentialVM` |
| `secureBootEnabled` | bool | `true` | Enable Secure Boot |
| `vTpmEnabled` | bool | `true` | Enable virtual TPM |
| `encryptionAtHost` | bool | `true` | Enable encryption at host for all disks and cache |
| `confidentialVMOSDiskEncryption` | bool | `false` | Enable OS disk encryption with VMGuestState (Confidential VMs only) |
| `diskEncryptionSetResourceId` | string | `''` | Resource ID of the disk encryption set for customer-managed key encryption |
| `diskAccessId` | string | `''` | Resource ID of a disk access resource to restrict managed disk network access |
| `integrityMonitoring` | bool | `true` | Enable Guest Attestation extension for boot integrity monitoring |

### Disk

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `diskSku` | string | `Premium_LRS` | OS disk storage SKU: `Standard_LRS`, `StandardSSD_LRS`, `Premium_LRS` |
| `diskSizeGB` | int | `0` | OS disk size: `0`, `32`, `64`, `128`, `256`, `512`, `1024`, or `2048`; `0` inherits the image default and explicit sizes must accommodate the image |

### Network

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `enableAcceleratedNetworking` | bool | `true` | Enable accelerated networking on session host NICs |
| `enableIPv6` | bool | `false` | Enable IPv6 dual-stack NICs and configure Windows to prefer IPv4 while retaining IPv6. Restart required; initialization does not restart the VM. False leaves Windows preferences unchanged. See [initialization behavior](../../shared/scripts/README.md#initialize-sessionhostps1). |

### FSLogix

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `fslogixConfigureSessionHosts` | bool | `false` | Configure FSLogix profile container settings on session hosts |
| `fslogixContainerType` | string | `ProfileContainer` | FSLogix container type: `ProfileContainer`, `ProfileOfficeContainer`, `CloudCacheProfileContainer`, `CloudCacheProfileOfficeContainer` |
| `fslogixStorageService` | string | `AzureFiles` | Storage backend: `AzureFiles`, `AzureNetAppFiles` |
| `fslogixShardOptions` | string | `None` | Existing Azure Files mode: `None`, `ShardPerms`, or `ShardOSS`. Supply the actual mode for Cloud Cache compatibility validation. |
| `fslogixLocalProfileStorageAccountResourceIds` | array | `[]` | Local Profile Azure Files account IDs in shard order |
| `fslogixLocalOfficeStorageAccountResourceIds` | array | `[]` | Separate local Office accounts, paired with Profile accounts in the same shard order; required for Office containers on Azure Files |
| `fslogixLocalNetAppVolumeResourceIds` | array | `[]` | Local Azure NetApp Files volume resource IDs. Provide one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order. |
| `fslogixRemoteProfileStorageAccountResourceIds` | array | `[]` | Remote Profile Azure Files account IDs in shard order for Cloud Cache |
| `fslogixRemoteOfficeStorageAccountResourceIds` | array | `[]` | Separate remote Office accounts, paired with remote Profile accounts in the same shard order |
| `fslogixRemoteNetAppVolumeResourceIds` | array | `[]` | Remote Azure NetApp Files volume resource IDs for cloud cache failover. Provide none, one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order. |
| `fslogixOSSGroups` | array | `[]` | Ordered group names for per-group FSLogix ObjectSpecific settings; requires `ActiveDirectoryDomainServices` or `EntraDomainServices` hosts when FSLogix configuration is enabled |
| `fslogixSizeInMBs` | int | `30000` | Maximum FSLogix VHD/VHDX size in megabytes; the documented FSLogix default |

For Azure Files with Office containers, select separate local Office accounts and, when
remote Profile accounts are used, separate remote Office accounts. Pair arrays in the same
order as Profile accounts and shard groups. Check the exported parameter file before
deploying multiple shards; the Portal picker is not a data migration or automatic pairing
tool. Old host-group tags without Office mappings require explicit selections.
See the [upgrade and data-transition precautions](../../../docs/design.md#separate-profile-and-office-azure-files-accounts).

Portal exports and SHR use the explicit Profile input names. Generic local/remote account aliases
are no longer accepted; rename those keys in old parameter files. Republish this Template Spec and
update SHR together before replacements use the new consumer contract.
These inputs consume existing SMB storage regardless of legacy/v2 billing and never convert
or resize the selected accounts. Storage provisioning and performance tuning belong in the
host-pool producer or the standalone FSLogix Storage add-on.

### Monitoring

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `enableMonitoring` | bool | `false` | Enable Azure Monitor agent on session hosts |
| `avdInsightsDataCollectionRulesResourceId` | string | `''` | Resource ID of the AVD Insights data collection rule |
| `dataCollectionEndpointResourceId` | string | `''` | Resource ID of the Azure Monitor data collection endpoint |

### Artifacts and Customizations

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `artifactsContainerUri` | string | `''` | URI of the blob storage container holding scripts and artifacts |
| `artifactsUserAssignedIdentityResourceId` | string | `''` | Resource ID of the managed identity with `Storage Blob Data Reader` access |
| `sessionHostCustomizations` | array | `[]` | Post-provisioning customizations. Each object accepts `name`, `blobNameOrUri`, optional `arguments`, and optional comma-separated `successExitCodes` (default `0,3010`). |

### Identity and Domain Join

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `domainName` | string | `''` | Active Directory domain name; leave empty for Entra ID join |
| `ouPath` | string | `''` | Distinguished Name of the OU for session host computer accounts |
| `intuneEnrollment` | bool | `false` | Enroll session hosts in Microsoft Intune (Entra ID join only) |

### Backup

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `recoveryServicesVaultResourceId` | string | `''` | Resource ID of a Recovery Services Vault for VM backup enrollment |
| `vmBackupPolicyName` | string | `''` | Backup policy name within the vault; defaults to `AvdPolicyVm` when empty |

### Other

| Parameter | Type | Default | Description |
| --------- | :--: | :-----: | ----------- |
| `location` | string | RG location | Azure region for session host VMs |
| `timeZone` | string | `Eastern Standard Time` | Windows time zone for session host VMs |
| `hibernationEnabled` | bool | `false` | Enable VM hibernation |
| `tags` | object | `{}` | Tags applied to all deployed resources, keyed by resource type |
| `agentBootLoaderDownloadUrl` | string | `''` | Override AVD Agent Boot Loader download URL (air-gapped clouds) |
| `agentDownloadUrl` | string | `''` | Override AVD Agent download URL (air-gapped clouds) |
| `virtualMachineNameConv` | string | `SHNAME` | VM naming convention. `SHNAME` is replaced with the session host name at deploy time. Pre-populated from host pool tags. |
| `virtualMachineNicNameConv` | string | `SHNAME-nic` | NIC naming convention. `SHNAME` is replaced with the session host name at deploy time. Pre-populated from host pool tags. |
| `virtualMachineDiskNameConv` | string | `SHNAME-osdisk` | OS disk naming convention. `SHNAME` is replaced with the session host name at deploy time. Pre-populated from host pool tags. |

---

## Naming Convention

VM, NIC, OS disk, and availability set naming patterns are passed directly via parameters (`virtualMachineNameConv`, `virtualMachineNicNameConv`, `virtualMachineDiskNameConv`, `availabilitySetNameConv`). The defaults are `SHNAME`, `SHNAME-nic`, `SHNAME-osdisk`, and `avset-##`. This keeps the VM name equal to the session host name and derives the NIC and OS disk names from it.

When deploying through the Session Host Replacer, these values are pre-populated from tags on the hosts resource group (`virtualMachineNameConv`, `virtualMachineNicNameConv`, `virtualMachineDiskNameConv`, `availabilitySetNameConv`). Pass the same values here to ensure new session hosts are consistent with existing ones.

---

## Key Vault Secrets

The credentials Key Vault must contain the following secrets before deployment:

| Secret Name | Required When | Description |
| ----------- | ------------- | ----------- |
| `VirtualMachineAdminUserName` | Always | Local administrator username for the session host VMs |
| `VirtualMachineAdminPassword` | Always | Local administrator password for the session host VMs |
| `DomainJoinUserPrincipalName` | `identitySolution` contains `DomainServices` | UPN of the domain join service account (e.g. `domjoin@contoso.com`) |
| `DomainJoinUserPassword` | `identitySolution` contains `DomainServices` | Password for the domain join service account |

---

## Session Host Replacer Integration

This template is designed to be published as an Azure Template Spec and consumed by the [Session Host Replacer](../sessionHostReplacer/README.md) function app. When used in that context:

- The Session Host Replacer passes an explicit `sessionHostNames` array (overriding convention mode) to control exactly which VMs are created.
- The Replacer passes configured naming parameters when provided; otherwise, the template uses its `SHNAME`-based and `avset-##` defaults. It does not infer them from the host pool name.
- Before deploying, the Replacer checks the existing registration token and attempts to reuse it when at least two hours remain; otherwise it creates a token valid for eight hours. The add-on itself only reads the token.
- The same Key Vault and host pool configuration used during the original host pool deployment are reused.

See the [Session Host Replacer documentation](../sessionHostReplacer/README.md) and [New-TemplateSpecs.ps1](../../../tools/New-TemplateSpecs.ps1) for publishing instructions.
