[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Identity](identity.md) · [Backup](backup.md) · [Key distribution](key-distribution.md)

# FSLogix Storage add-on reference

## Portal defaults

The Template Spec uses `Standard` for `fslogixProfileStorageTier`, `Legacy` for `fslogixProfileStorageBillingModel`, `Standard_B2s` for `deploymentVirtualMachineSize`, and Private backup connectivity. The Portal uses Premium, ProvisionedV2, and Standard_D2ads_v5 (the VM size applies only when a temporary VM is created; Entra ID doesn't use one) instead.
Direct, PowerShell, and CI/CD deployments must set these explicitly to match the Portal: `fslogixProfileStorageTier`, `fslogixProfileStorageBillingModel`, and `deploymentVirtualMachineSize`.

## Deployment scope and naming

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | None (required) | - | Required. Azure region for FSLogix storage resources and deployment VM Run Commands. |
| `identifier` | string | `fslogix` | - | Identifier used by the shared FederalAVD naming convention. |
| `namingConvention` | namingConventionConfig | Shared Services convention | - | Uses the shared `resourceType`, `workload`, `purpose`, and `location` naming components with `avd` workload and `-` delimiter. |
| `storageResourceGroupName` | string | Empty | - | Resource group where FSLogix storage resources are deployed. Required for an existing resource group; overrides the generated name for a new resource group. |
| `createStorageResourceGroup` | bool | false | - | Create the FSLogix storage resource group before deploying storage resources. |
| `parentResourceId` | string | Empty | - | Resource ID recorded as the Cost Management parent tag on deployed resources. |

## Temporary deployment resources

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `deploymentResourceGroupName` | string | Empty | - | Name override for the temporary resource group created for the deployment VM and identity. The resource group is deleted after storage configuration completes. |
| `deploymentVirtualMachineName` | string | Empty | - | Name override for an add-on-managed helper, or name of the external helper when required and manageDeploymentVirtualMachine is false. |
| `deploymentVirtualMachineDiskName` | string | Empty | - | Name override for the temporary deployment VM operating system disk. |
| `deploymentVirtualMachineNicName` | string | Empty | - | Name override for the temporary deployment VM network interface. |
| `deploymentVirtualMachineSize` | string | `Standard_B2s` | - | Size of the temporary deployment VM. Not used with Entra ID; no temporary VM is created. |
| `domainJoinDeploymentVirtualMachine` | bool | false | - | Domain join the add-on-created deployment VM using the configured domain and credentials. Requires AD DS or Entra Domain Services. Azure NetApp Files retains its automatic domain join. |
| `deploymentVirtualMachineSubnetResourceId` | string | Empty | - | Conditional. Subnet resource ID required when this add-on creates a temporary deployment VM. Not used for Entra ID storage-account-key authentication or an externally managed deployment VM. |
| `deploymentVirtualMachineOrganizationalUnitPath` | string | Empty | - | OU path for a domain-joined deployment VM. When empty, uses organizationalUnitPath. |
| `deploymentUserAssignedIdentityName` | string | Empty | - | Name override for the temporary user-assigned identity used by storage configuration and cleanup scripts. |
| `manageDeploymentVirtualMachine` | bool | true | - | Create and clean up the deployment VM within this add-on. Disable when a parent deployment supplies an existing VM and identity. |
| `existingDeploymentUserAssignedIdentityClientId` | string | Empty | - | Client ID of an externally managed deployment identity. Required with the external VM name when a helper is needed and manageDeploymentVirtualMachine is false. |

## Identity and credentials

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `identitySolution` | string | None (required) | `ActiveDirectoryDomainServices`, `EntraDomainServices`, `EntraKerberos-Hybrid`, `EntraKerberos-CloudOnly`, `EntraId` | Required. Identity and storage authentication model. |
| `credentialsKeyVaultResourceId` | string | Empty | - | Resource ID of the Key Vault containing temporary VM administrator secrets and any required domain-join secrets. |
| `virtualMachineAdminUserName` | string | Generated | - | Local administrator username for the temporary VM. A new value is generated when omitted; the credentials Key Vault takes precedence. |
| `virtualMachineAdminPassword` | string | Generated | - | Local administrator password for the temporary VM. A new value is generated when omitted; the credentials Key Vault takes precedence. |
| `domainJoinUserPrincipalName` | string | Empty | - | Domain account UPN for AD DS, Entra Domain Services, and Azure NetApp Files. The standalone add-on does not pass domain credentials for Entra Kerberos. |
| `domainJoinUserPassword` | string | Empty | - | Domain join account password. |
| `domainName` | string | Empty | - | AD DS domain name used by domain-backed identity solutions. |
| `organizationalUnitPath` | string | Empty | - | OU path for storage computer objects. |
| `appUpdateUserAssignedIdentityResourceId` | string | Empty | - | Existing user-assigned identity resource ID with permissions to update and consent to storage account enterprise applications for Entra Kerberos. |

## Profile and Office storage accounts

### How the accounts are built

Azure Files creates separate Profile and Office accounts for Office-container modes: one per role,
or one pair per shard, sharing group order and `storageIndex`. Generated prefixes are `fslpc` and
`fsloc`; optional overrides must differ and preserve room for a two-digit index. CMK creates distinct
indexed keys for each role using one encryption identity. Office shares are not enrolled in backup.

| Media and billing | Account kind | LRS / ZRS SKUs |
| --- | --- | --- |
| Standard, pay-as-you-go | `StorageV2` | `Standard_LRS` / `Standard_ZRS` |
| Premium, provisioned v1 | `FileStorage` | `Premium_LRS` / `Premium_ZRS` |
| Standard, provisioned v2 | `FileStorage` | `StandardV2_LRS` / `StandardV2_ZRS` |
| Premium, provisioned v2 | `FileStorage` | `PremiumV2_LRS` / `PremiumV2_ZRS` |

`StorageV2` is an account kind, not provisioned v2 billing. Office tier, redundancy, billing, and
quota inherit Profile settings unless overridden. Zero provisioned IOPS or throughput calculates
recommended sizing from that role's quota; nonzero values require v2. V2 quotas are 32–262144 GiB;
legacy quotas have a 102400 GiB maximum and Premium has a 100 GiB minimum. V2 SSD permits
3000–102400 IOPS and 100–10340 MiB/s; HDD permits 500–50000 IOPS and 60–5120 MiB/s.
Check SKU availability in the selected cloud, subscription, and region. See
[Azure Files scale targets](https://learn.microsoft.com/azure/storage/files/storage-files-scale-targets#storage-account-data-plane-limits).

NetApp uses its independent service level and Profile quota for both volumes and rejects nondefault
Azure Files-only billing, performance, redundancy, and Office overrides. Changes do not automatically
migrate data or convert account SKUs. See [operating and migration responsibilities](operate.md).

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `fslogixStorageService` | string | `AzureFiles` | `AzureFiles`, `AzureNetAppFiles` | FSLogix storage backend. Azure Files media and NetApp service level are selected separately. |
| `fslogixProfileStorageRedundancy` | string | `LocallyRedundant` | `LocallyRedundant`, `ZoneRedundant` | Profile Azure Files redundancy. |
| `fslogixProfileStorageTier` | string | `Standard` | `Standard`, `Premium` | Profile Azure Files media: Standard (HDD) or Premium (SSD). Unused with NetApp. |
| `fslogixNetAppServiceLevel` | string | `Premium` | `Standard`, `Premium` | NetApp capacity-pool and volume service level. Unused with Azure Files. |
| `fslogixProfileStorageBillingModel` | string | `Legacy` | `Legacy`, `ProvisionedV2` | Profile Azure Files billing model. Existing accounts are not converted. |
| `fslogixOfficeStorageBillingModel` | string | `Inherit` | `Inherit`, `Legacy`, `ProvisionedV2` | Office Azure Files billing model. Inherit uses the Profile billing model. |
| `fslogixProfileProvisionedIops` | int | 0 | min 0 | Profile provisioned v2 IOPS. Zero calculates recommended sizing from the Profile quota. |
| `fslogixProfileProvisionedThroughputMiBps` | int | 0 | min 0 | Profile provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Profile quota. |
| `fslogixOfficeProvisionedIops` | int | 0 | min 0 | Office provisioned v2 IOPS. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeProvisionedThroughputMiBps` | int | 0 | min 0 | Office provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeStorageTier` | string | `Inherit` | `Inherit`, `Standard`, `Premium` | Office Azure Files tier; Inherit uses Profile tier. Ignored for Azure NetApp Files. |
| `fslogixOfficeStorageRedundancy` | string | `Inherit` | `Inherit`, `LocallyRedundant`, `ZoneRedundant` | Office Azure Files redundancy; Inherit uses Profile redundancy. |
| `fslogixOfficeShareSizeInGB` | int | 0 | min 0, max 262144 | Office Azure Files share quota in GB; 0 inherits fslogixProfileShareSizeInGB. Ignored for Azure NetApp Files. |
| `fslogixContainerType` | string | `ProfileContainer` | `CloudCacheProfileContainer`, `CloudCacheProfileOfficeContainer`, `ProfileContainer`, `ProfileOfficeContainer` | FSLogix container layout. |
| `profileSizeInMBs` | int | 30000 | min 1 | Profile container size configured on session hosts, in MB. |
| `fslogixProfileShareSizeInGB` | int | 100 | min 1 | Profile share or NetApp volume quota in GiB. Office inherits this quota unless overridden for Azure Files. |
| `fslogixProfileStorageAccountNamePrefix` | string | Empty | max length 13 | Profile Azure Files account prefix. Blank uses generated naming; the module appends a two-digit index. |
| `officeStorageAccountNamePrefix` | string | Empty | max length 13 | Separate Office Azure Files prefix override, 3-13 lowercase alphanumeric characters. Blank uses the generated fsloc prefix with the paired two-digit index. |
| `storageIndex` | int | 1 | min 0, max 99 | Starting index appended to Azure Files storage account names. |

## Sharding and groups

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `fslogixShardOptions` | string | `None` | `None`, `ShardOSS`, `ShardPerms` | Azure Files storage sharding and permission model. |
| `fslogixAdminGroups` | entraGroupType[] | Empty list | - | Groups granted administrative access to FSLogix storage. |
| `fslogixUserGroups` | entraGroupType[] | Empty list | - | Groups granted user access to FSLogix storage and used for authorization and sharding. AD DS and Entra Kerberos groups are assigned through Azure RBAC; Entra Domain Services groups are resolved to NTFS SIDs. OSS still requires host-side traditional AD SIDs. |

## Storage networking

`storagePublicNetworkAccess` defaults to `Disabled`; `storagePermittedIPs` can be staged without
enabling public access. Restricted access denies unmatched traffic even with empty allowlists.
Configured `AzureServices` exceptions remain, including when public access is disabled. NetApp and
existing Recovery Services vaults are not reconfigured by these controls. See
[PaaS public network access](../../reference/parameters.md#paas-public-network-access).

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `storagePublicNetworkAccess` | servicePublicNetworkAccessMode | `Disabled` | `Disabled`, `EnabledWithRestrictions`, `Enabled` | Public endpoint policy for newly created Azure Files storage accounts. Independent of private endpoints and other service families. |
| `storagePermittedIPs` | string[] | Empty list | - | Public IP addresses/CIDRs allowed for newly created storage resources. Retained in all access modes; does not grant authorization. |
| `storagePrivateEndpoint` | bool | Conditional | - | Deploy private endpoints for newly created storage resources. Defaults to true with Disabled public access and false otherwise; explicit overrides remain independent. |
| `storagePrivateEndpointSubnetResourceId` | string | Empty | - | Conditional. Existing private endpoint subnet resource ID; required when storagePrivateEndpoint is true. Does not modify the subnet. |
| `storageServiceEndpointSubnetResourceIds` | string[] | Empty list | - | Allowed subnet IDs for new Azure Files accounts with existing Storage service endpoints. Does not modify existing storage or subnets. |
| `filePrivateDnsZoneResourceId` | string | Empty | - | Resource ID of the Azure Files private DNS zone. |
| `privateEndpointNameConvention` | string | Empty | - | Optional naming convention override for private endpoints; blank uses the generated convention. Supports RESOURCE, SUBRESOURCE, and VNETID tokens. |
| `privateEndpointNicNameConvention` | string | Empty | - | Optional naming convention override for private endpoint NICs; blank uses the generated convention. Supports RESOURCE, SUBRESOURCE, and VNETID tokens. |

## Encryption and monitoring

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `keyManagementStorage` | string | `PlatformManaged` | `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM` | Storage encryption key management mode. |
| `existingEncryptionKeyVaultResourceId` | string | Empty | - | Resource ID of the existing Key Vault where Azure Files customer-managed keys are created. |
| `keyExpirationInDays` | int | 180 | min 7 | Number of days before Azure Files customer-managed keys expire and rotate. |
| `encryptionUserAssignedIdentityName` | string | Empty | - | Name override for the user-assigned identity created for Azure Files customer-managed encryption. |
| `logAnalyticsWorkspaceResourceId` | string | Empty | - | Resource ID of an existing Log Analytics workspace for storage diagnostics. |
| `softDeleteRetentionDays` | int | 14 | min 1, max 365 | Number of days to retain deleted Azure file shares. |

## Backup

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `recoveryServicesVaultResourceId` | string | Empty | - | Resource ID of an existing Recovery Services vault used for Azure Files backup. |
| `fileSharePolicyName` | string | `filesharepolicy` | - | Name of the Azure Files backup policy in the Recovery Services vault. |
| `deployFSLogixBackupVault` | bool | false | - | Create a Recovery Services vault and snapshot backup policy when no existing vault ID is supplied. Azure Files only. |
| `backupVaultScope` | string | `Shared` | `Shared`, `Dedicated` | Shared uses the regional operations resource group; Dedicated uses the storage resource group. |
| `backupConnectivity` | string | `Private` | `Public`, `Private`, `Custom` | New Recovery Services vault connectivity preset, independent of storage. Private is the default; Public enables public access without an endpoint. Custom uses independent overrides. Existing vaults are unchanged. |
| `backupPrivateEndpoint` | bool | Conditional | - | Deploy a new Recovery Services vault private endpoint. Defaults from backupConnectivity; explicit overrides are independent of public access. |
| `backupPublicNetworkAccess` | string | Conditional | `Enabled`, `Disabled` | New Recovery Services vault public access. Defaults from backupConnectivity; no IP or subnet allowlists are supported. |
| `backupPrivateDnsZoneIntegration` | bool | true | - | Integrate Backup endpoint DNS zones. When an endpoint is deployed, false requires externally managed DNS. |
| `backupPrivateEndpointSubnetResourceId` | string | Empty | - | Conditional. Existing nondelegated subnet for a new Recovery Services vault endpoint. Required when that endpoint is deployed; it uses the subnet virtual network region. |
| `backupPrivateDnsZoneResourceId` | string | Empty | - | Conditional. Existing Azure Backup private DNS zone ID; required for a new private vault endpoint when Backup DNS integration is enabled. |
| `blobPrivateDnsZoneResourceId` | string | Empty | - | Conditional. Existing Blob private DNS zone ID; required for a new private vault endpoint when Backup DNS integration is enabled. |
| `queuePrivateDnsZoneResourceId` | string | Empty | - | Conditional. Existing Queue private DNS zone ID; required for a new private vault endpoint when Backup DNS integration is enabled. |
| `backupVaultName` | string | Empty | - | Name override for a newly deployed Recovery Services vault. |
| `backupResourceGroupName` | string | Empty | - | Operations resource group name override for a new Shared Recovery Services vault. Dedicated always uses the storage resource group. |
| `fslogixBackupRetentionDays` | int | 30 | min 1, max 200 | Daily snapshot retention for a newly deployed backup policy. |
| `fslogixBackupTimeZone` | string | `UTC` | - | Windows time zone for the new backup policy daily schedule at 23:00. |

## Azure NetApp Files

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `existingSharedActiveDirectoryConnection` | bool | false | - | Indicates that the Azure NetApp account already has the required Active Directory connection. |
| `netAppDeploymentMode` | string | `CreateAll` | `CreateAll`, `ExistingAccountNewPool`, `ExistingAccountAndPool` | Controls whether the Azure NetApp Files account and capacity pool are created or reused. Volumes are always created. |
| `netAppAccountName` | string | Empty | - | Azure NetApp Files account name. |
| `netAppCapacityPoolName` | string | Empty | - | Azure NetApp Files capacity pool name. |
| `netAppVolumesSubnetResourceId` | string | Empty | - | Resource ID of the subnet delegated to Microsoft.NetApp/volumes. |
| `smbServerLocation` | string | Empty | - | Short location token used in the Azure NetApp Files SMB server name. |

## Cloud Cache

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `remoteProfileStorageAccountResourceIds` | string[] | Empty list | - | Existing remote Azure Files storage account resource IDs included in the session-host configuration output. |
| `remoteOfficeStorageAccountResourceIds` | string[] | Empty list | - | Conditional. Remote Office Azure Files account IDs paired with remoteProfileStorageAccountResourceIds in the same shard order. Required with remote Profile accounts and Office containers; cannot overlap Profile accounts. |
| `remoteNetAppVolumeResourceIds` | string[] | Empty list | - | Existing remote Azure NetApp Files volume resource IDs included in the session-host configuration output. |

## Tags

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `tags` | object | Empty object | - | Tags keyed by Azure resource type, matching the host pool deployment tag contract. |

## Outputs

The deployment returns Azure Files account IDs, NetApp volume IDs and SMB server FQDNs for
monitoring, backup, RBAC, and operational integration. The `fslogixConfiguration` object contains:
`identitySolution`, `storageService`, `containerType`, `localProfileStorageAccountResourceIds`,
`remoteProfileStorageAccountResourceIds`, `localOfficeStorageAccountResourceIds`,
`remoteOfficeStorageAccountResourceIds`, `localNetAppServerFqdns`, `remoteNetAppServerFqdns`,
`objectSpecificSettingsGroups`, and `profileSizeInMBs`.

| Output | Type | Pass to | Description |
| --- | --- | --- | --- |
| `fslogixConfiguration` | object | Automated policy template `fslogixConfiguration`; Host Pool expansion parameters | FSLogix identity, account, NetApp, and object-specific-settings configuration. |
| `netAppServerFqdns` | array | Automated host-pool or NetApp consumer configuration | NetApp SMB server fully qualified names. |
| `netAppVolumeResourceIds` | array | Automated host-pool or NetApp volume consumers | NetApp volume resource IDs. |
| `profileStorageAccountResourceIds` | array | Host Pool `fslogixExistingLocalProfileStorageAccountResourceIds` or remote Profile parameter | Profile Azure Files account resource IDs. |
| `officeStorageAccountResourceIds` | array | Host Pool `fslogixExistingLocalOfficeStorageAccountResourceIds` or remote Office parameter | Office Azure Files account resource IDs. |
| `fslogixBackupVaultResourceId` | string | Later add-on `recoveryServicesVaultResourceId`; Pooled Host Pool `existingFilesBackupVaultResourceId` | Snapshot Recovery Services vault ID. |
| `fslogixBackupPolicyName` | string | Later add-on `fileSharePolicyName`; Pooled Host Pool `existingFilesBackupPolicyName` | Snapshot backup policy name. |
| `fslogixBackupPolicyResourceId` | string | Reference only | Snapshot backup policy resource ID. |
