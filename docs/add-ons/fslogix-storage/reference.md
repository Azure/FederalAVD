# FSLogix Storage add-on reference

[FederalAVD](../../../../README.md) > [Docs](../../../README.md) > [Add-ons](../../README.md) > FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Identity](identity.md) · [Backup](backup.md)

## Portal defaults
The template default is Standard for `tier`, Legacy for `billing model`, Standard_B2s for `deploymentVirtualMachineSize`, and Private for backup connectivity. The Portal form uses Premium, ProvisionedV2, and Standard_D2ads_v5 instead.

## Profile and Office storage accounts

### Parameters

| Parameter | Type | Default | Allowed / limits | Description |
|---|---|---|---|---|
| `location` | `string` | None | Per type and template validation | Required. Azure region for FSLogix storage resources and deployment VM Run Commands. |
| `identifier` | `string` | 'fslogix' | Per type and template validation | Optional. Identifier used by the shared FederalAVD naming convention. |
| `namingConvention` | `namingConventionConfig` | { | Per type and template validation | Optional. Naming convention used to derive resource names when explicit overrides are not supplied. |
| `storageResourceGroupName` | `string` | '' | Per type and template validation | Optional. Resource group where FSLogix storage resources are deployed. Required for an existing resource group; overrides the generated name for a new resource group. |
| `createStorageResourceGroup` | `bool` | false | Per type and template validation | Optional. Create the FSLogix storage resource group before deploying storage resources. |
| `deploymentResourceGroupName` | `string` | '' | Per type and template validation | Optional. Name override for the temporary resource group created for the deployment VM and identity. The resource group is deleted after storage configuration completes. |
| `deploymentVirtualMachineName` | `string` | '' | Per type and template validation | Optional. Name override for the temporary deployment VM used for domain, application, and NTFS configuration. |
| `deploymentVirtualMachineDiskName` | `string` | '' | Per type and template validation | Optional. Name override for the temporary deployment VM operating system disk. |
| `deploymentVirtualMachineNicName` | `string` | '' | Per type and template validation | Optional. Name override for the temporary deployment VM network interface. |
| `deploymentVirtualMachineSize` | `string` | 'Standard_B2s' | Per type and template validation | Optional. Size of the temporary deployment VM. |
| `domainJoinDeploymentVirtualMachine` | `bool` | false | Per type and template validation | Optional. Domain join the add-on-created deployment VM using the configured domain and credentials. Requires AD DS or Entra Domain Services. Azure NetApp Files retains its automatic domain join. |
| `deploymentVirtualMachineSubnetResourceId` | `string` | '' | Per type and template validation | Conditional. Subnet resource ID required when this add-on creates a temporary deployment VM. Not used for Entra ID storage-account-key authentication or an externally managed deployment VM. |
| `deploymentUserAssignedIdentityName` | `string` | '' | Per type and template validation | Optional. Name override for the temporary user-assigned identity used by storage configuration and cleanup scripts. |
| `manageDeploymentVirtualMachine` | `bool` | true | Per type and template validation | Optional. Create and clean up the deployment VM within this add-on. Disable when a parent deployment supplies an existing VM and identity. |
| `existingDeploymentUserAssignedIdentityClientId` | `string` | '' | Per type and template validation | Optional. Client ID of an externally managed deployment identity. Required when manageDeploymentVirtualMachine is false. |
| `identitySolution` | `string` | None | See parameter description | Required. Identity and storage authentication model. |
| `credentialsKeyVaultResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID of the Key Vault containing temporary VM administrator secrets and any required domain-join secrets. |
| `virtualMachineAdminUserName` | `string` | take(replace(newGuid(), '-', ''), 20) | Per type and template validation | Local administrator username for the temporary VM. A new value is generated when omitted; the credentials Key Vault takes precedence. |
| `virtualMachineAdminPassword` | `string` | 'Aa1!${newGuid()}' | Per type and template validation | Local administrator password for the temporary VM. A new value is generated when omitted; the credentials Key Vault takes precedence. |
| `domainJoinUserPrincipalName` | `string` | '' | Per type and template validation | Optional. Domain account UPN. Required for AD DS and Azure NetApp Files, and for Entra Kerberos Hybrid only when AD group names must be resolved for NTFS permissions or sharding. |
| `domainJoinUserPassword` | `string` | '' | Per type and template validation | Optional. Domain join account password. |
| `domainName` | `string` | '' | Per type and template validation | Optional. AD DS domain name used by domain-backed identity solutions. |
| `organizationalUnitPath` | `string` | '' | Per type and template validation | Optional. OU path for storage computer objects. |
| `deploymentVirtualMachineOrganizationalUnitPath` | `string` | '' | Per type and template validation | Optional. OU path for a domain-joined deployment VM. When empty, uses organizationalUnitPath. |
| `appUpdateUserAssignedIdentityResourceId` | `string` | '' | Per type and template validation | Optional. Existing user-assigned identity resource ID with permissions to update and consent to storage account enterprise applications for Entra Kerberos. |
| `fslogixStorageService` | `string` | 'AzureFiles' | See parameter description | Optional. FSLogix storage backend. Azure Files media and NetApp service level are selected separately. |
| `fslogixProfileStorageRedundancy` | `string` | 'LocallyRedundant' | See parameter description | Optional. Profile Azure Files redundancy. |
| `fslogixProfileStorageTier` | `string` | 'Standard' | See parameter description | Optional. Profile Azure Files media: Standard (HDD) or Premium (SSD). Unused with NetApp. |
| `fslogixNetAppServiceLevel` | `string` | 'Premium' | See parameter description | Optional. NetApp capacity-pool and volume service level. Unused with Azure Files. |
| `fslogixProfileStorageBillingModel` | `string` | 'Legacy' | See parameter description | Optional. Profile Azure Files billing model. Existing accounts are not converted. |
| `fslogixOfficeStorageBillingModel` | `string` | 'Inherit' | See parameter description | Optional. Office Azure Files billing model. Inherit uses the Profile billing model. |
| `fslogixProfileProvisionedIops` | `int` | 0 | Per type and template validation | Optional. Profile provisioned v2 IOPS. Zero calculates recommended sizing from the Profile quota. |
| `fslogixProfileProvisionedThroughputMiBps` | `int` | 0 | Per type and template validation | Optional. Profile provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Profile quota. |
| `fslogixOfficeProvisionedIops` | `int` | 0 | Per type and template validation | Optional. Office provisioned v2 IOPS. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeProvisionedThroughputMiBps` | `int` | 0 | Per type and template validation | Optional. Office provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeStorageTier` | `string` | 'Inherit' | Per type and template validation | Optional. Office Azure Files tier; Inherit uses Profile tier. Ignored for Azure NetApp Files. |
| `fslogixOfficeStorageRedundancy` | `string` | 'Inherit' | Per type and template validation | Optional. Office Azure Files redundancy; Inherit uses Profile redundancy. |
| `fslogixOfficeShareSizeInGB` | `int` | 0 | Per type and template validation | Optional. Office Azure Files share quota in GB; 0 inherits shareSizeInGB. Ignored for Azure NetApp Files. |
| `fslogixContainerType` | `string` | 'ProfileContainer' | See parameter description | Optional. FSLogix container layout. |
| `profileSizeInMBs` | `int` | 30000 | Per type and template validation | Optional. Profile container size configured on session hosts, in MB. |
| `fslogixProfileShareSizeInGB` | `int` | 100 | Per type and template validation | Optional. Profile share or NetApp volume quota in GiB. Office inherits this quota unless overridden for Azure Files. |
| `fslogixShardOptions` | `string` | 'None' | See parameter description | Optional. Azure Files storage sharding and permission model. |
| `fslogixAdminGroups` | `entraGroupType[]` | [] | Per type and template validation | Optional. Groups granted administrative access to FSLogix storage. |
| `fslogixUserGroups` | `entraGroupType[]` | [] | Per type and template validation | Optional. Groups granted user access to FSLogix storage and used for authorization and sharding. AD DS and Entra Kerberos groups are assigned through Azure RBAC; Entra Domain Services groups are resolved to NTFS SIDs. OSS still requires host-side traditional AD SIDs. |
| `fslogixProfileStorageAccountNamePrefix` | `string` | '' | Per type and template validation | Optional. Profile Azure Files account prefix. Blank uses generated naming; the module appends a two-digit index. |
| `officeStorageAccountNamePrefix` | `string` | '' | Per type and template validation | Optional. Separate Office Azure Files prefix override, 3-13 lowercase alphanumeric characters. Blank uses the generated fsloc prefix with the paired two-digit index. |
| `storageIndex` | `int` | 1 | Per type and template validation | Optional. Starting index appended to Azure Files storage account names. |
| `parentResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID recorded as the Cost Management parent tag on deployed resources. |
| `filePrivateDnsZoneResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID of the Azure Files private DNS zone. |
| `privateEndpointNameConvention` | `string` | '' | Per type and template validation | Required when privateEndpoint is true. Naming convention for private endpoints. Supports RESOURCE, SUBRESOURCE, and VNETID tokens. |
| `privateEndpointNicNameConvention` | `string` | '' | Per type and template validation | Required when privateEndpoint is true. Naming convention for private endpoint NICs. Supports RESOURCE, SUBRESOURCE, and VNETID tokens. |
| `storageServiceEndpointSubnetResourceIds` | `string[]` | [] | Per type and template validation | Optional. Allowed subnet IDs for new Azure Files accounts with existing Storage service endpoints. Does not modify existing storage or subnets. |
| `logAnalyticsWorkspaceResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID of an existing Log Analytics workspace for storage diagnostics. |
| `keyManagementStorage` | `string` | 'PlatformManaged' | Per type and template validation | Optional. Storage encryption key management mode. |
| `existingEncryptionKeyVaultResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID of the existing Key Vault where Azure Files customer-managed keys are created. |
| `keyExpirationInDays` | `int` | 180 | Per type and template validation | Optional. Number of days before Azure Files customer-managed keys expire and rotate. |
| `encryptionUserAssignedIdentityName` | `string` | '' | Per type and template validation | Optional. Name override for the user-assigned identity created for Azure Files customer-managed encryption. |
| `softDeleteRetentionDays` | `int` | 14 | Per type and template validation | Optional. Number of days to retain deleted Azure file shares. |
| `recoveryServicesVaultResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID of an existing Recovery Services vault used for Azure Files backup. |
| `fileSharePolicyName` | `string` | 'filesharepolicy' | Per type and template validation | Optional. Name of the Azure Files backup policy in the Recovery Services vault. |
| `deployFSLogixBackupVault` | `bool` | false | Per type and template validation | Optional. Create a Recovery Services vault and snapshot backup policy when no existing vault ID is supplied. Azure Files only. |
| `backupVaultScope` | `string` | 'Shared' | See parameter description | Optional. Shared uses the regional operations resource group; Dedicated uses the storage resource group. |
| `backupConnectivity` | `string` | 'Private' | See parameter description | Optional. New Recovery Services vault connectivity preset, independent of storage. Private is the default; Public enables public access without an endpoint. Custom uses independent overrides. Existing vaults are unchanged. |
| `backupPrivateEndpoint` | `bool` | Conditional | Per type and template validation | Optional. Deploy a new Recovery Services vault private endpoint. Defaults from backupConnectivity; explicit overrides are independent of public access. |
| `backupPublicNetworkAccess` | `'Enabled' | 'Disabled'` | Conditional | See parameter description | Optional. New Recovery Services vault public access. Defaults from backupConnectivity; no IP or subnet allowlists are supported. |
| `backupPrivateDnsZoneIntegration` | `bool` | true | Per type and template validation | Optional. Integrate Backup endpoint DNS zones. False requires externally managed DNS; endpoints are still created. |
| `backupPrivateEndpointSubnetResourceId` | `string` | '' | Per type and template validation | Conditional. Existing nondelegated subnet for a new private Recovery Services vault endpoint. Required with Private backupConnectivity; the endpoint uses the subnet virtual network region. |
| `backupPrivateDnsZoneResourceId` | `string` | '' | Per type and template validation | Conditional. Existing Azure Backup private DNS zone ID for a new private Recovery Services vault. |
| `blobPrivateDnsZoneResourceId` | `string` | '' | Per type and template validation | Conditional. Existing Blob private DNS zone ID for the shared backup private-endpoint configuration. |
| `queuePrivateDnsZoneResourceId` | `string` | '' | Per type and template validation | Conditional. Existing Queue private DNS zone ID for the shared backup private-endpoint configuration. |
| `backupVaultName` | `string` | '' | Per type and template validation | Optional. Name override for a newly deployed Recovery Services vault. |
| `backupResourceGroupName` | `string` | '' | Per type and template validation | Optional. Operations resource group name override for a new Shared Recovery Services vault. Dedicated always uses the storage resource group. |
| `fslogixBackupRetentionDays` | `int` | 30 | Per type and template validation | Optional. Daily snapshot retention for a newly deployed backup policy. |
| `fslogixBackupTimeZone` | `string` | 'UTC' | Per type and template validation | Optional. Windows time zone for the new backup policy daily schedule at 23:00. |
| `existingSharedActiveDirectoryConnection` | `bool` | false | Per type and template validation | Optional. Indicates that the Azure NetApp account already has the required Active Directory connection. |
| `netAppDeploymentMode` | `string` | 'CreateAll' | See parameter description | Optional. Controls whether the Azure NetApp Files account and capacity pool are created or reused. Volumes are always created. |
| `netAppAccountName` | `string` | '' | Per type and template validation | Optional. Azure NetApp Files account name. |
| `netAppCapacityPoolName` | `string` | '' | Per type and template validation | Optional. Azure NetApp Files capacity pool name. |
| `netAppVolumesSubnetResourceId` | `string` | '' | Per type and template validation | Optional. Resource ID of the subnet delegated to Microsoft.NetApp/volumes. |
| `smbServerLocation` | `string` | '' | Per type and template validation | Optional. Short location token used in the Azure NetApp Files SMB server name. |
| `remoteProfileStorageAccountResourceIds` | `string[]` | [] | Per type and template validation | Optional. Existing remote Azure Files storage account resource IDs included in the session-host configuration output. |
| `remoteOfficeStorageAccountResourceIds` | `string[]` | [] | Per type and template validation | Conditional. Remote Office Azure Files account IDs paired with remoteProfileStorageAccountResourceIds in the same shard order. Required with remote Profile accounts and Office containers; cannot overlap Profile accounts. |
| `remoteNetAppVolumeResourceIds` | `string[]` | [] | Per type and template validation | Optional. Existing remote Azure NetApp Files volume resource IDs included in the session-host configuration output. |
| `tags` | `object` | {} | Per type and template validation | Optional. Tags keyed by Azure resource type, matching the host pool deployment tag contract. |
| `storagePublicNetworkAccess` | `servicePublicNetworkAccessMode` | 'Disabled' | See parameter description | Optional. Public endpoint policy for newly created storage resources. Independent of private endpoints and other service families. |
| `storagePermittedIPs` | `string[]` | [] | Per type and template validation | Optional. Public IP addresses/CIDRs allowed for newly created storage resources. Retained in all access modes; does not grant authorization. |
| `storagePrivateEndpoint` | `bool` | Conditional | Per type and template validation | Optional. Deploy private endpoints for newly created storage resources. Defaults to true with Disabled public access and false otherwise; explicit overrides remain independent. |
| `storagePrivateEndpointSubnetResourceId` | `string` | '' | Per type and template validation | Conditional. Existing private endpoint subnet resource ID; required when storagePrivateEndpoint is true. Does not modify the subnet. |

### Outputs

| Output | Type | Consumer | Description |
|---|---|---|---|
| `fslogixConfiguration` | `object` | automatedHostPools/policy/main.bicep:89 | FSLogix identity and account configuration. |
| `netAppServerFqdns` | `array` | Automated Host Pool and host-pool consumers | NetApp SMB server fully qualified names. |
| `netAppVolumeResourceIds` | `array` | Automated Host Pool volume consumers | NetApp volume resource IDs. |
| `profileStorageAccountResourceIds` | `array` | automatedHostPools/automatedHostPool.bicep:528-540 | Profile Azure Files account resource IDs. |
| `officeStorageAccountResourceIds` | `array` | automatedHostPools/automatedHostPool.bicep:528-540 | Office Azure Files account resource IDs. |
| `fslogixBackupVaultResourceId` | `string` | hostpools/hostpool.bicep:647 | Snapshot Recovery Services vault ID. |
| `fslogixBackupPolicyName` | `string` | hostpools/hostpool.bicep:650 | Snapshot backup policy name. |
| `fslogixBackupPolicyResourceId` | `string` | No consumer in this repo | Snapshot backup policy resource ID. |
