# FSLogix Storage add-on reference

[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Identity](identity.md) · [Backup](backup.md)

## Portal defaults

The Template Spec uses `Standard` for `fslogixProfileStorageTier`, `Legacy` for `fslogixProfileStorageBillingModel`, `Standard_B2s` for `deploymentVirtualMachineSize`, and Private backup connectivity. The Portal uses Premium, ProvisionedV2, and Standard_D2ads_v5 instead.
Direct, PowerShell, and CI/CD deployments must set these explicitly to match the Portal: `fslogixProfileStorageTier`, `fslogixProfileStorageBillingModel`, and `deploymentVirtualMachineSize`.

## Deployment scope and naming

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | None (required) | - | Required. Azure region for FSLogix storage resources and deployment VM Run Commands. |
| `identifier` | string | `fslogix` | - | Identifier used by the shared FederalAVD naming convention. |
| `namingConvention` | namingConventionConfig | Shared Services convention | - | Uses the shared `resourceType`, `workload`, `purpose`, and `location` naming components with `avd` workload and `-` delimiter. |
| `storageResourceGroupName` | string | Empty | - | Resource group where FSLogix storage resources are deployed. Required for an existing resource group; overrides the generated name for a new resource group. |
| `createStorageResourceGroup` | bool | false | - | Create the FSLogix storage resource group before deploying storage resources. |
| `parentResourceId` | string | Empty | max 99, min 0 | Resource ID recorded as the Cost Management parent tag on deployed resources. |

## Temporary deployment resources

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `deploymentResourceGroupName` | string | Empty | - | Name override for the temporary resource group created for the deployment VM and identity. The resource group is deleted after storage configuration completes. |
| `deploymentVirtualMachineName` | string | Empty | - | Name override for the temporary deployment VM used for domain, application, and NTFS configuration. |
| `deploymentVirtualMachineDiskName` | string | Empty | - | Name override for the temporary deployment VM operating system disk. |
| `deploymentVirtualMachineNicName` | string | Empty | - | Name override for the temporary deployment VM network interface. |
| `deploymentVirtualMachineSize` | string | `Standard_B2s` | - | Size of the temporary deployment VM. |
| `domainJoinDeploymentVirtualMachine` | bool | false | - | Domain join the add-on-created deployment VM using the configured domain and credentials. Requires AD DS or Entra Domain Services. Azure NetApp Files retains its automatic domain join. |
| `deploymentVirtualMachineSubnetResourceId` | string | Empty | - | Conditional. Subnet resource ID required when this add-on creates a temporary deployment VM. Not used for Entra ID storage-account-key authentication or an externally managed deployment VM. |
| `deploymentVirtualMachineOrganizationalUnitPath` | string | Empty | - | OU path for a domain-joined deployment VM. When empty, uses organizationalUnitPath. |
| `deploymentUserAssignedIdentityName` | string | Empty | - | Name override for the temporary user-assigned identity used by storage configuration and cleanup scripts. |
| `manageDeploymentVirtualMachine` | bool | true | - | Create and clean up the deployment VM within this add-on. Disable when a parent deployment supplies an existing VM and identity. |
| `existingDeploymentUserAssignedIdentityClientId` | string | Empty | - | Client ID of an externally managed deployment identity. Required when manageDeploymentVirtualMachine is false. |

## Identity and credentials

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `identitySolution` | string | None (required) | 'ActiveDirectoryDomainServices', 'EntraDomainServices', 'EntraKerberos-Hybrid', 'EntraKerberos-CloudOnly', 'EntraId' | Required. Identity and storage authentication model. |
| `credentialsKeyVaultResourceId` | string | Empty | - | Resource ID of the Key Vault containing temporary VM administrator secrets and any required domain-join secrets. |
| `virtualMachineAdminUserName` | string | Generated | - | Local administrator username for the temporary VM. A new value is generated when omitted; the credentials Key Vault takes precedence. |
| `virtualMachineAdminPassword` | string | Generated | - | Local administrator password for the temporary VM. A new value is generated when omitted; the credentials Key Vault takes precedence. |
| `domainJoinUserPrincipalName` | string | Empty | - | Domain account UPN. Required for AD DS and Azure NetApp Files, and for Entra Kerberos Hybrid only when AD group names must be resolved for NTFS permissions or sharding. |
| `domainJoinUserPassword` | string | Empty | - | Domain join account password. |
| `domainName` | string | Empty | - | AD DS domain name used by domain-backed identity solutions. |
| `organizationalUnitPath` | string | Empty | - | OU path for storage computer objects. |
| `appUpdateUserAssignedIdentityResourceId` | string | Empty | - | Existing user-assigned identity resource ID with permissions to update and consent to storage account enterprise applications for Entra Kerberos. |

## Profile and Office storage accounts

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `fslogixStorageService` | string | `AzureFiles` | 'AzureFiles', 'AzureNetAppFiles' | FSLogix storage backend. Azure Files media and NetApp service level are selected separately. |
| `fslogixProfileStorageRedundancy` | string | `LocallyRedundant` | 'LocallyRedundant', 'ZoneRedundant' | Profile Azure Files redundancy. |
| `fslogixProfileStorageTier` | string | `Standard` | 'Standard', 'Premium' | Profile Azure Files media: Standard (HDD) or Premium (SSD). Unused with NetApp. |
| `fslogixNetAppServiceLevel` | string | `Premium` | 'Standard', 'Premium' | NetApp capacity-pool and volume service level. Unused with Azure Files. |
| `fslogixProfileStorageBillingModel` | string | `Legacy` | 'Legacy', 'ProvisionedV2' | Profile Azure Files billing model. Existing accounts are not converted. |
| `fslogixOfficeStorageBillingModel` | string | `Inherit` | 'Inherit', 'Legacy', 'ProvisionedV2' | Office Azure Files billing model. Inherit uses the Profile billing model. |
| `fslogixProfileProvisionedIops` | int | 0 | min 0 | Profile provisioned v2 IOPS. Zero calculates recommended sizing from the Profile quota. |
| `fslogixProfileProvisionedThroughputMiBps` | int | 0 | min 0, min 0 | Profile provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Profile quota. |
| `fslogixOfficeProvisionedIops` | int | 0 | min 0, min 0, min 0 | Office provisioned v2 IOPS. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeProvisionedThroughputMiBps` | int | 0 | min 0, min 0, min 0 | Office provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeStorageTier` | string | `Inherit` | 'Inherit', 'Standard', 'Premium' | Office Azure Files tier; Inherit uses Profile tier. Ignored for Azure NetApp Files. |
| `fslogixOfficeStorageRedundancy` | string | `Inherit` | 'Inherit', 'LocallyRedundant', 'ZoneRedundant' | Office Azure Files redundancy; Inherit uses Profile redundancy. |
| `fslogixOfficeShareSizeInGB` | int | 0 | max 262144, min 0 | Office Azure Files share quota in GB; 0 inherits shareSizeInGB. Ignored for Azure NetApp Files. |
| `fslogixContainerType` | string | `ProfileContainer` | 'CloudCacheProfileContainer', 'CloudCacheProfileOfficeContainer', 'ProfileContainer', 'ProfileOfficeContainer' | FSLogix container layout. |
| `profileSizeInMBs` | int | 30000 | min 1 | Profile container size configured on session hosts, in MB. |
| `fslogixProfileShareSizeInGB` | int | 100 | min 1, min 1 | Profile share or NetApp volume quota in GiB. Office inherits this quota unless overridden for Azure Files. |
| `fslogixProfileStorageAccountNamePrefix` | string | Empty | - | Profile Azure Files account prefix. Blank uses generated naming; the module appends a two-digit index. |
| `officeStorageAccountNamePrefix` | string | Empty | - | Separate Office Azure Files prefix override, 3-13 lowercase alphanumeric characters. Blank uses the generated fsloc prefix with the paired two-digit index. |
| `storageIndex` | int | 1 | max 99, min 0 | Starting index appended to Azure Files storage account names. |

## Sharding and groups

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `fslogixShardOptions` | string | `None` | 'None', 'ShardPerms', 'ShardOSS' | Azure Files storage sharding and permission model. |
| `fslogixAdminGroups` | entraGroupType[] | Empty list | - | Groups granted administrative access to FSLogix storage. |
| `fslogixUserGroups` | entraGroupType[] | Empty list | - | Groups granted user access to FSLogix storage and used for authorization and sharding. AD DS and Entra Kerberos groups are assigned through Azure RBAC; Entra Domain Services groups are resolved to NTFS SIDs. OSS still requires host-side traditional AD SIDs. |

## Storage networking

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `storagePublicNetworkAccess` | servicePublicNetworkAccessMode | `Disabled` | 'Disabled', 'Enabled', 'EnabledFromSelectedNetworks' | Public endpoint policy for newly created storage resources. Independent of private endpoints and other service families. |
| `storagePermittedIPs` | string[] | Empty list | - | Public IP addresses/CIDRs allowed for newly created storage resources. Retained in all access modes; does not grant authorization. |
| `storagePrivateEndpoint` | bool | Conditional | - | Deploy private endpoints for newly created storage resources. Defaults to true with Disabled public access and false otherwise; explicit overrides remain independent. |
| `storagePrivateEndpointSubnetResourceId` | string | Empty | - | Conditional. Existing private endpoint subnet resource ID; required when storagePrivateEndpoint is true. Does not modify the subnet. |
| `storageServiceEndpointSubnetResourceIds` | string[] | Empty list | - | Allowed subnet IDs for new Azure Files accounts with existing Storage service endpoints. Does not modify existing storage or subnets. |
| `filePrivateDnsZoneResourceId` | string | Empty | max 99, min 0 | Resource ID of the Azure Files private DNS zone. |
| `privateEndpointNameConvention` | string | Empty | max 99, min 0 | Required when privateEndpoint is true. Naming convention for private endpoints. Supports RESOURCE, SUBRESOURCE, and VNETID tokens. |
| `privateEndpointNicNameConvention` | string | Empty | - | Required when privateEndpoint is true. Naming convention for private endpoint NICs. Supports RESOURCE, SUBRESOURCE, and VNETID tokens. |

## Encryption and monitoring

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `keyManagementStorage` | string | `PlatformManaged` | - | Storage encryption key management mode. |
| `existingEncryptionKeyVaultResourceId` | string | Empty | - | Resource ID of the existing Key Vault where Azure Files customer-managed keys are created. |
| `keyExpirationInDays` | int | 180 | min 7 | Number of days before Azure Files customer-managed keys expire and rotate. |
| `encryptionUserAssignedIdentityName` | string | Empty | min 7 | Name override for the user-assigned identity created for Azure Files customer-managed encryption. |
| `logAnalyticsWorkspaceResourceId` | string | Empty | - | Resource ID of an existing Log Analytics workspace for storage diagnostics. |
| `softDeleteRetentionDays` | int | 14 | max 365, min 1, min 7 | Number of days to retain deleted Azure file shares. |

## Backup

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `recoveryServicesVaultResourceId` | string | Empty | max 365, min 1, min 7 | Resource ID of an existing Recovery Services vault used for Azure Files backup. |
| `fileSharePolicyName` | string | `filesharepolicy` | max 365, min 1 | Name of the Azure Files backup policy in the Recovery Services vault. |
| `deployFSLogixBackupVault` | bool | false | max 365, min 1 | Create a Recovery Services vault and snapshot backup policy when no existing vault ID is supplied. Azure Files only. |
| `backupVaultScope` | string | `Shared` | 'Shared', 'Dedicated' | Shared uses the regional operations resource group; Dedicated uses the storage resource group. |
| `backupConnectivity` | string | `Private` | 'Private', 'Public', 'Custom' | New Recovery Services vault connectivity preset, independent of storage. Private is the default; Public enables public access without an endpoint. Custom uses independent overrides. Existing vaults are unchanged. |
| `backupPrivateEndpoint` | bool | Conditional | - | Deploy a new Recovery Services vault private endpoint. Defaults from backupConnectivity; explicit overrides are independent of public access. |
| `backupPublicNetworkAccess` | string | Conditional | 'Enabled', 'Disabled' | New Recovery Services vault public access. Defaults from backupConnectivity; no IP or subnet allowlists are supported. |
| `backupPrivateDnsZoneIntegration` | bool | true | - | Integrate Backup endpoint DNS zones. False requires externally managed DNS; endpoints are still created. |
| `backupPrivateEndpointSubnetResourceId` | string | Empty | - | Conditional. Existing nondelegated subnet for a new private Recovery Services vault endpoint. Required with Private backupConnectivity; the endpoint uses the subnet virtual network region. |
| `backupPrivateDnsZoneResourceId` | string | Empty | - | Conditional. Existing Azure Backup private DNS zone ID for a new private Recovery Services vault. |
| `blobPrivateDnsZoneResourceId` | string | Empty | - | Conditional. Existing Blob private DNS zone ID for the shared backup private-endpoint configuration. |
| `queuePrivateDnsZoneResourceId` | string | Empty | - | Conditional. Existing Queue private DNS zone ID for the shared backup private-endpoint configuration. |
| `backupVaultName` | string | Empty | - | Name override for a newly deployed Recovery Services vault. |
| `backupResourceGroupName` | string | Empty | - | Operations resource group name override for a new Shared Recovery Services vault. Dedicated always uses the storage resource group. |
| `fslogixBackupRetentionDays` | int | 30 | max 200, min 1 | Daily snapshot retention for a newly deployed backup policy. |
| `fslogixBackupTimeZone` | string | `UTC` | max 200, min 1 | Windows time zone for the new backup policy daily schedule at 23:00. |

## Azure NetApp Files

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `existingSharedActiveDirectoryConnection` | bool | false | max 200, min 1 | Indicates that the Azure NetApp account already has the required Active Directory connection. |
| `netAppDeploymentMode` | string | `CreateAll` | 'CreateAll', 'ReuseAccount', 'ReuseCapacityPool' | Controls whether the Azure NetApp Files account and capacity pool are created or reused. Volumes are always created. |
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
