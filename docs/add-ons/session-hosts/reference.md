[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts reference
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Session Hosts reference

## Outputs

| Output | Description |
| --- | --- |
| `virtualMachineNames` | Names of the deployed session host VMs. |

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
| `enableIPv6` | bool | `false` | Enable IPv6 dual-stack NICs and configure Windows to prefer IPv4 while retaining IPv6. Restart required; initialization does not restart the VM. False leaves Windows preferences unchanged. See [initialization behavior](../../../deployments/shared/scripts/README.md#initialize-sessionhostps1). |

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
tool. Host-group tags without Office mappings require explicit selections.
See the [upgrade and data-transition precautions](../../plan/architecture.md#separate-profile-and-office-azure-files-accounts).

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

This template is designed to be published as an Azure Template Spec and consumed by the [Session Host Replacer](../../../deployments/add-ons/sessionHostReplacer/README.md) function app. When used in that context:

- The Session Host Replacer passes an explicit `sessionHostNames` array (overriding convention mode) to control exactly which VMs are created.
- The Replacer passes configured naming parameters when provided; otherwise, the template uses its `SHNAME`-based and `avset-##` defaults. It does not infer them from the host pool name.
- Before deploying, the Replacer checks the existing registration token and attempts to reuse it when at least two hours remain; otherwise it creates a token valid for eight hours. The add-on itself only reads the token.
- The same Key Vault and host pool configuration used during the original host pool deployment are reused.

See the [Session Host Replacer documentation](../../../deployments/add-ons/sessionHostReplacer/README.md) and [New-TemplateSpecs.ps1](../../../tools/New-TemplateSpecs.ps1) for publishing instructions.

**Next:** [Add-ons](../README.md).
