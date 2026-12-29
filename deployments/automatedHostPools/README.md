# Automated AVD Host Pool Deployment

This page is the parameter reference for `automatedHostPool.bicep`.
Automated host pools are supported only in Azure Commercial.
For planning, deployment, and operations, see the
[Automated Host Pools guide](../../docs/solutions/automated-host-pools/README.md).

Parameters that behave the same as the standard template are listed by name below and documented in the [Host Pool Template Reference](../hostpools/README.md).

## Parameters specific to automated host pools

### Networking

| Parameter | Detailed guidance |
| --- | --- |
| `deployPrivateEndpoints` | Type: `bool`. Default: `true`. Optional. Deploy private endpoints for newly created Key Vault and Backup resources. Independent of AVD Private Link. Differs from the standard template: this is the default for `keyVaultPrivateEndpoint` and `backupPrivateEndpoint` only; the standard template also defaults `storagePrivateEndpoint` and `diskPrivateEndpoint`. |
| `fslogixPrivateEndpoint` | Type: `bool`. Default: `true`. Optional. Deploy private endpoints for newly created Azure Files resources independently of public access. The Portal Private scenario enables this and disables public access. |
| `fslogixPrivateEndpointSubnetResourceId` | Type: `string`. Default: `''`. Optional. Subnet for newly created Azure Files private endpoints. The Portal uses the common PaaS subnet; no session-host subnet fallback. |
| `azureBlobPrivateDnsZoneResourceId` | Type: `string`. Default: `''`. Optional. Existing Blob private DNS zone ID for Backup private endpoint integration. Differs from the standard template: this is used for Backup private endpoints only, not Disk Access. |
| `azureFilePrivateDnsZoneResourceId` | Type: `string`. Default: `''`. Optional. Existing File private DNS zone ID for newly created Azure Files private endpoints. |
| `hostPoolPrivateEndpointSubnetResourceId` | Type: `string`. Default: `''`. Optional. Independent subnet for the AVD host-pool connection private endpoint. |

### Core Deployment Settings

| Parameter | Detailed guidance |
| --- | --- |
| `location` | Type: `string`. Required. Azure region for session hosts and supporting resources. Automated host pools are supported only in Azure Commercial. |
| `controlPlaneLocation` | Type: `string`. Default: Derived: The control-plane region is the session-host and supporting-resource region. <!-- automatedHostPool.bicep:132 --> Optional. Azure region for AVD control-plane resources. Differs from the standard template: the default is the VM region rather than the deployment location, and the standard template requires a nonempty value. |

### Identity & Authentication

| Parameter | Detailed guidance |
| --- | --- |
| `credentialsKeyVaultResourceId` | Type: `string`. Default: `''`. Optional. Existing credentials vault ID. When empty, create one Premium AVD vault for credentials and any new CMKs. Existing encryption IDs remain independent. |
| `virtualMachineAdminUserName` | Type: `securestring`. Default: `''`. Optional. Local administrator username stored in a newly created Shared Services secrets Key Vault. Differs from the standard template: this value is passed to the new shared credentials vault; session hosts use Key Vault secrets, while the standard template can use the input directly without an existing vault. |
| `virtualMachineAdminPassword` | Type: `securestring`. Default: `''`. Optional. Local administrator password stored in a newly created Shared Services secrets Key Vault. Differs from the standard template: this value is passed to the new shared credentials vault; session hosts use Key Vault secrets, while the standard template can use the input directly without an existing vault. |
| `domainJoinUserPrincipalName` | Type: `securestring`. Default: `''`. Optional. Domain-join user principal name stored in a newly created Shared Services secrets Key Vault. Differs from the standard template: this value is passed to the new shared credentials vault; session hosts use Key Vault secrets, while the standard template can use the input directly without an existing vault. |
| `domainJoinUserPassword` | Type: `securestring`. Default: `''`. Optional. Domain-join password stored in a newly created Shared Services secrets Key Vault. Differs from the standard template: this value is passed to the new shared credentials vault; session hosts use Key Vault secrets, while the standard template can use the input directly without an existing vault. |
| `vmAdministratorUsernameSecretUri` | Type: `string`. Default: `''`. Optional. Versionless Key Vault secret URI containing the local VM administrator username. Defaults to VirtualMachineAdminUserName in credentialsKeyVaultResourceId. |
| `vmAdministratorPasswordSecretUri` | Type: `string`. Default: `''`. Optional. Versionless Key Vault secret URI containing the local VM administrator password. Defaults to VirtualMachineAdminPassword in credentialsKeyVaultResourceId. |
| `identitySolution` | Type: `string`. Allowed values or limits: `'ActiveDirectoryDomainServices'`, `'EntraDomainServices'`, `'EntraKerberos-Hybrid'`, `'EntraKerberos-CloudOnly'`. Required. Identity model used by the automated session hosts and FSLogix. Differs from the standard template: the standard template also accepts `EntraId`. |
| `domainName` | Type: `string`. Default: `''`. Optional. AD DS domain name. Required for domain-joined session hosts. Differs from the standard template: the automated guard fails with 'Domain-joined automated session hosts require domainName.' when it is empty for domain-joined hosts. |
| `organizationalUnitPath` | Type: `string`. Default: `''`. Optional. AD DS organizational unit path. |
| `domainJoinUsernameSecretUri` | Type: `string`. Default: `''`. Optional. Versionless Key Vault secret URI containing the domain-join username. Defaults to DomainJoinUserPrincipalName in credentialsKeyVaultResourceId. |
| `domainJoinPasswordSecretUri` | Type: `string`. Default: `''`. Optional. Versionless Key Vault secret URI containing the domain-join password. Defaults to DomainJoinUserPassword in credentialsKeyVaultResourceId. |

### Session Hosts

| Parameter | Detailed guidance |
| --- | --- |
| `virtualMachineNamePrefix` | Type: `string`. Allowed values or limits: max length 10. Required. Prefix used by Azure Virtual Desktop when naming session-host VMs. Maximum 10 characters. Differs from the standard template: the maximum is 10 characters; the standard template requires 1-14. |
| `sessionHostCount` | Type: `int`. Default: `1`. Allowed values or limits: min 1. Optional. Number of session hosts provisioned when dynamic scaling is disabled. Dynamic scaling schedules own initial and ongoing capacity when enabled. Differs from the standard template: the minimum is 1 and there is no entry-template maximum; the standard template allows 0-5000. |
| `imageVersion` | Type: `string`. Default: `''`. Optional. Exact marketplace image version. Required when no custom image is supplied; Session Host Configuration does not support the latest sentinel. |
| `diskSizeGB` | Type: `int`. Default: `0`. Allowed values or limits: min 0. Optional. OS disk size in GB. Set to zero to preserve the image default. Differs from the standard template: the entry accepts any nonnegative integer; the standard template restricts it to a fixed set. |
| `useEphemeralOsDisk` | Type: `bool`. Default: `false`. Optional. Use an ephemeral OS disk. The selected VM size must support the requested placement and have sufficient cache or resource disk capacity for the image. |
| `ephemeralOsDiskPlacement` | Type: `string`. Default: `'TempDisk'`. Allowed values or limits: `'CacheDisk'`, `'TempDisk'`. Optional. Local storage used for the ephemeral OS disk. Use TempDisk for VM resource-disk placement. |
| `availability` | Type: `string`. Default: Derived: Uses Availability Zones when zones are supplied, otherwise no infrastructure redundancy. <!-- automatedHostPool.bicep:276 --> Allowed values or limits: `'AvailabilityZones'`, `'AvailabilitySets'`, `'None'`. Optional. Infrastructure redundancy for session hosts. `AvailabilitySets` creates one managed Availability Set and requires update headroom within its 200-VM limit. Review dedicated-host and capacity constraints. Differs from the standard template: the default is derived from the zones; the standard template defaults to `AvailabilityZones`. |
| `availabilityZones` | Type: `int[]`. Default: `[]`. Optional. Availability zones used for new session hosts when availability is AvailabilityZones. Differs from the standard template: the automated input is `int[]`; the standard template uses `string[]`. |

### Control plane and scaling

| Parameter | Detailed guidance |
| --- | --- |
| `hostPoolMaxSessionLimit` | Type: `int`. Default: `4`. Allowed values or limits: min 1. Optional. Maximum concurrent sessions per session host. Differs from the standard template: the entry enforces a minimum of 1; the standard template has no entry-template minimum. |
| `loadBalancerType` | Type: `string`. Default: `'DepthFirst'`. Allowed values or limits: `'BreadthFirst'`, `'DepthFirst'`. Optional. Pooled host load-balancing algorithm. |
| `deployDynamicScalingPlan` | Type: `bool`. Default: `false`. Optional. Deploy an AVD dynamic scaling plan that can create, delete, start, and stop session hosts. |
| `avdServicePrincipalObjectId` | Type: `string`. Default: `''`. Optional. Object ID of the Azure Virtual Desktop service principal. Required when Start VM on Connect or dynamic scaling is enabled. |
| `scalingPlanExclusionTag` | Type: `string`. Default: `'ScalingPlanExclusion'`. Optional. Tag name that excludes a session host from dynamic scaling operations. Differs from the standard template: the default is `ScalingPlanExclusion`, not an empty string. |
| `scalingPlanTimeZone` | Type: `string`. Default: `'Eastern Standard Time'`. Optional. Time zone used by the dynamic scaling schedule. |
| `dynamicScalingSchedules` | Type: `object[]`. Default: `[]`. Optional. Required when deployDynamicScalingPlan is true. Complete named dynamic scaling schedules. Days may be grouped when they share a schedule. |
| `desktopFriendlyName` | Type: `string`. Default: `''`. Allowed values or limits: max length 20. Optional. Desktop friendly name. Leave empty to skip renaming the session desktop. Differs from the standard template: the entry limits the name to 20 characters; the standard template has no entry-template maximum. |
| `appGroupSecurityGroupIds` | Type: `string[]`. Default: `[]`. Optional. Entra group object IDs assigned access to the desktop application group. |
| `updateMaxVmsRemoved` | Type: `int`. Default: `1`. Allowed values or limits: min 1. Optional. Maximum VMs replaced concurrently during a Session Host Configuration update. |
| `updateLogOffDelayMinutes` | Type: `int`. Default: `30`. Allowed values or limits: min 0; max 60. Optional. Minutes users have to sign out before an updated host is removed. Must be between 0 and 60 minutes. |
| `updateLogOffMessage` | Type: `string`. Default: `'This session host is being updated. Save your work and sign out.'`. Optional. Message shown to users before an updated host is removed. |
| `deleteOriginalVm` | Type: `bool`. Default: `true`. Optional. Delete the original VM after a successful update. |
| `failedSessionHostCleanupPolicy` | Type: `string`. Default: `'KeepOne'`. Allowed values or limits: `'KeepAll'`, `'KeepOne'`, `'KeepNone'`. Optional. Cleanup behavior for failed session-host provisioning. |

### Monitoring

| Parameter | Detailed guidance |
| --- | --- |
| `logAnalyticsWorkspaceResourceId` | Type: `string`. Default: `''`. Optional. Existing Log Analytics workspace resource ID used for AVD and storage diagnostics. |
| `azureMonitorPrivateLinkScopeResourceId` | Type: `string`. Default: `''`. Optional. Existing AMPLS resource ID for newly created monitoring resources. Empty selects public monitoring; adopted resources retain their networking. Differs from the standard template: the scope applies only to newly created monitoring resources; empty selects public monitoring and adopted resources retain their networking. |
| `dataCollectionRuleResourceId` | Type: `string`. Default: `''`. Optional. Existing Data Collection Rule resource ID. Required when monitoring is enabled and an existing workspace is supplied. |
| `dataCollectionEndpointResourceId` | Type: `string`. Default: `''`. Optional. Existing Data Collection Endpoint resource ID. |
| `enableMonitoring` | Type: `bool`. Default: `false`. Optional. Deploy Azure Monitor Agent policy assignments for automated session hosts. Differs from the standard template: the default is `false`, rather than `true`. |
| `monitoringUserAssignedIdentityResourceId` | Type: `string`. Default: `''`. Optional. Deprecated. The deployment fails if this is set; Azure Monitor Agent uses each session host's system-assigned identity. |

### FSLogix storage

| Parameter | Detailed guidance |
| --- | --- |
| `deployFSLogixStorage` | Type: `bool`. Default: `true`. Optional. Deploy and configure FSLogix storage before provisioning session hosts. Differs from the standard template: the default is `true`, rather than `false`. |
| `fslogixConfigureSessionHosts` | Type: `bool`. Default: Derived: Follows whether FSLogix storage is deployed. <!-- automatedHostPool.bicep:375 --> Optional. Configure FSLogix registry settings on automated session hosts. Differs from the standard template: the default follows the storage deployment setting rather than being `false`. |
| `fslogixProfileStorageTier` | Type: `string`. Default: `'Premium'`. Allowed values or limits: `'Standard'`, `'Premium'`. Optional. Profile Azure Files media: Standard (HDD) or Premium (SSD). Unused with NetApp. Differs from the standard template: the default is `Premium`, rather than `Standard`. |
| `fslogixOfficeShareSizeInGB` | Type: `int`. Default: `0`. Allowed values or limits: min 0. Optional. Office Azure Files share quota in GB. Zero inherits the Profile share quota. Differs from the standard template: the standard template limits this input to 262144; this entry has no maximum. |
| `fslogixProfileSizeInMBs` | Type: `int`. Default: `30000`. Allowed values or limits: min 1. Optional. FSLogix profile size configured on session hosts, in MB. |
| `fslogixKeyManagementStorage` | Type: `string`. Default: `'PlatformManaged'`. Allowed values or limits: `'PlatformManaged'`, `'CustomerManaged'`, `'CustomerManagedHSM'`. Optional. Key management mode for newly created FSLogix Azure Files storage accounts. |
| `fslogixEncryptionKeyVaultResourceId` | Type: `string`. Default: `''`. Optional. Existing Key Vault resource ID used for FSLogix Azure Files customer-managed keys. |
| `fslogixKeyExpirationInDays` | Type: `int`. Default: `180`. Allowed values or limits: min 7. Optional. Number of days before FSLogix Azure Files customer-managed keys expire and rotate. |

### Backup

| Parameter | Detailed guidance |
| --- | --- |
| `enableFSLogixBackup` | Type: `bool`. Default: `false`. Optional. Register newly deployed FSLogix Azure Files shares for snapshot backup. When no existing vault is supplied, Shared Services creates the vault and policy. |
| `backupRetentionDays` | Type: `int`. Default: `30`. Allowed values or limits: min 1; max 200. Optional. Number of daily Azure Files snapshot recovery points retained when Shared Services creates the backup policy. The standalone Shared Services equivalent is `fslogixBackupRetentionDays`. Differs from the standard template: this entry allows 1-200 days; the standard template allows 1-365. |

### Security & Encryption

| Parameter | Detailed guidance |
| --- | --- |
| `deploymentVirtualMachineSize` | Type: `string`. Default: `'Standard_D2ads_v5'`. Optional. VM size used by the temporary FSLogix deployment virtual machine. Select an available 2-vCPU SKU in the deployment region. |
| `deployDiskEncryptionSet` | Type: `bool`. Default: `false`. Optional. Deploy a Disk Encryption Set for the deployment helper and session-host OS disks, with policy enforcement for session hosts. |
| `diskEncryptionSetResourceId` | Type: `string`. Default: `''`. Optional. Existing Disk Encryption Set resource ID used by the deployment helper and session-host policy. |
| `encryptionKeyVaultResourceId` | Type: `string`. Default: `''`. Optional. Existing Key Vault resource ID used when creating the Disk Encryption Set. |
| `keyManagementDisks` | Type: `string`. Default: `'CustomerManagedHSM'`. Allowed values or limits: `'CustomerManaged'`, `'CustomerManagedHSM'`, `'PlatformManagedAndCustomerManaged'`, `'PlatformManagedAndCustomerManagedHSM'`. Optional. Customer-managed encryption mode used when creating the Disk Encryption Set. These values apply only when `deployDiskEncryptionSet` is `true`; with its default `false`, disks use platform-managed keys. Differs from the standard template: the standard template also accepts and defaults to `PlatformManaged`. |

### Session hosts

| Parameter | Detailed guidance |
| --- | --- |
| `disableManagedDiskPublicNetworkAccess` | Type: `bool`. Default: `true`. Optional. Disable public network access for managed disks through policy. |
| `integrityMonitoring` | Type: `bool`. Default: `true`. Optional. Enable Guest Attestation policy for Trusted Launch and Confidential VM session hosts. Differs from the standard template: the `sessionHostPolicy` module applies this through session-host policy rather than at VM deployment. |
| `encryptionAtHost` | Type: `bool`. Default: `true`. Optional. Enable encryption at host through policy. Differs from the standard template: the `sessionHostPolicy` module applies this through session-host policy rather than at VM deployment. |
| `enableAcceleratedNetworking` | Type: `bool`. Default: `true`. Optional. Enable accelerated networking through policy. Differs from the standard template: the `sessionHostPolicy` module applies this through session-host policy rather than at VM deployment. |
| `virtualMachinesTimeZone` | Type: `string`. Default: `'Eastern Standard Time'`. Optional. Windows time zone for automated session hosts and update scheduling. Differs from the standard template: this also sets the time zone for session-host update schedules. |
| `artifactsContainerUri` | Type: `string`. Default: `''`. Optional. HTTPS URI of the private artifact container used by policy customizations. Differs from the standard template: the `sessionHostPolicy` module applies customizations through session-host policy rather than at VM deployment. |
| `artifactsUserAssignedIdentityResourceId` | Type: `string`. Default: `''`. Optional. Resource ID of the managed identity that can read customization artifacts. Differs from the standard template: the `sessionHostPolicy` module applies customizations through session-host policy rather than at VM deployment. |
| `sessionHostCustomizations` | Type: `object[]`. Default: `[]`. Optional. Ordered, idempotent policy-based session-host customizations. Differs from the standard template: the `sessionHostPolicy` module applies these through session-host policy rather than at VM deployment. |
| `sessionHostVmApplications` | Type: `object[]`. Default: `[]`. Allowed values or limits: min length 0; max length 25. Optional. Authoritative ordered list of Azure Compute Gallery application version references assigned to automated session hosts through Azure Policy. References may select a specific version or use /versions/latest. Azure supports at most 25 VM Applications per VM. |

## Parameters shared with the standard template

These parameters share the standard template's type, default, allowed values, limits and description meaning and are used by this template; see the [Host Pool Template Reference](../hostpools/README.md).

### Networking

[`storagePublicNetworkAccess`](../hostpools/README.md#networking-1), [`backupPublicNetworkAccess`](../hostpools/README.md#networking-1), [`storagePermittedIPs`](../hostpools/README.md#networking-1), [`keyVaultPermittedIPs`](../hostpools/README.md#networking-1), [`keyVaultPrivateEndpoint`](../hostpools/README.md#networking-1), [`backupPrivateEndpoint`](../hostpools/README.md#networking-1), [`keyVaultPrivateEndpointSubnetResourceId`](../hostpools/README.md#networking-1), [`backupPrivateEndpointSubnetResourceId`](../hostpools/README.md#networking-1), [`azureBackupPrivateDnsZoneResourceId`](../hostpools/README.md#networking-1), [`azureKeyVaultPrivateDnsZoneResourceId`](../hostpools/README.md#networking-1), [`azureQueuePrivateDnsZoneResourceId`](../hostpools/README.md#networking-1), [`workspaceFeedPrivateEndpointSubnetResourceId`](../hostpools/README.md#networking-1), [`globalFeedPrivateEndpointSubnetResourceId`](../hostpools/README.md#networking-1), [`avdPrivateDnsZoneResourceId`](../hostpools/README.md#networking-1), [`globalFeedPrivateDnsZoneResourceId`](../hostpools/README.md#networking-1)

### Extended parameter guidance

[`keyVaultPublicNetworkAccess`](../hostpools/README.md#extended-parameter-guidance), [`storageServiceEndpointSubnetResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`keyVaultServiceEndpointSubnetResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`operationsPrivateEndpointSubnetResourceId`](../hostpools/README.md#extended-parameter-guidance), [`backupPrivateDnsZoneIntegration`](../hostpools/README.md#extended-parameter-guidance), [`keyVaultNameOverride`](../hostpools/README.md#extended-parameter-guidance), [`customImageResourceId`](../hostpools/README.md#extended-parameter-guidance), [`diskSku`](../hostpools/README.md#extended-parameter-guidance), [`hostPoolRDPProperties`](../hostpools/README.md#extended-parameter-guidance), [`existingFeedWorkspaceResourceId`](../hostpools/README.md#extended-parameter-guidance), [`avdPrivateLinkPrivateRoutes`](../hostpools/README.md#extended-parameter-guidance), [`hostPoolPublicNetworkAccess`](../hostpools/README.md#extended-parameter-guidance), [`workspaceFeedPublicNetworkAccess`](../hostpools/README.md#extended-parameter-guidance), [`existingGlobalFeedResourceId`](../hostpools/README.md#extended-parameter-guidance), [`fslogixOfficeStorageAccountNamePrefix`](../hostpools/README.md#extended-parameter-guidance), [`fslogixProfileProvisionedThroughputMiBps`](../hostpools/README.md#extended-parameter-guidance), [`fslogixOfficeProvisionedThroughputMiBps`](../hostpools/README.md#extended-parameter-guidance), [`fslogixAppUpdateUserAssignedIdentityResourceId`](../hostpools/README.md#extended-parameter-guidance), [`fslogixSoftDeleteRetentionDays`](../hostpools/README.md#extended-parameter-guidance), [`fslogixShardOptions`](../hostpools/README.md#extended-parameter-guidance), [`fslogixAdminGroups`](../hostpools/README.md#extended-parameter-guidance), [`fslogixUserGroups`](../hostpools/README.md#extended-parameter-guidance), [`fslogixExistingLocalProfileStorageAccountResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`fslogixExistingRemoteProfileStorageAccountResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`fslogixExistingLocalOfficeStorageAccountResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`fslogixExistingRemoteOfficeStorageAccountResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`fslogixExistingLocalNetAppVolumeResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`fslogixExistingRemoteNetAppVolumeResourceIds`](../hostpools/README.md#extended-parameter-guidance), [`existingSharedActiveDirectoryConnection`](../hostpools/README.md#extended-parameter-guidance), [`domainJoinDeploymentVirtualMachine`](../hostpools/README.md#extended-parameter-guidance)

### Core Deployment Settings

[`identifier`](../hostpools/README.md#identifier), [`namingConvention`](../hostpools/README.md#namingconvention)

### Session Hosts

[`virtualMachineSubnetResourceId`](../hostpools/README.md#virtualmachinesubnetresourceid), [`virtualMachineSize`](../hostpools/README.md#virtualmachinesize)

### Security & Encryption

[`keyVaultEnablePurgeProtection`](../hostpools/README.md#keyvaultenablepurgeprotection), [`keyVaultRetentionInDays`](../hostpools/README.md#keyvaultretentionindays), [`securityType`](../hostpools/README.md#securitytype)

### Identity & Authentication

[`enableCloudKerberosTicketRetrieval`](../hostpools/README.md#enablecloudkerberosticketretrieval)

### Identity and access

[`intuneEnrollment`](../hostpools/README.md#identity-and-access)

### Session hosts

[`imagePublisher`](../hostpools/README.md#session-hosts-1), [`imageOffer`](../hostpools/README.md#session-hosts-1), [`imageSku`](../hostpools/README.md#session-hosts-1)

### Security and encryption

[`secureBootEnabled`](../hostpools/README.md#security-and-encryption), [`vTpmEnabled`](../hostpools/README.md#security-and-encryption)

### Control Plane

[`hostPoolValidationEnvironment`](../hostpools/README.md#hostpoolvalidationenvironment), [`startVMOnConnect`](../hostpools/README.md#startvmonconnect)

### Control plane and scaling

[`workspaceFriendlyName`](../hostpools/README.md#control-plane-and-scaling)

### Storage

[`fslogixStorageService`](../hostpools/README.md#fslogixstorageservice), [`fslogixProfileStorageRedundancy`](../hostpools/README.md#fslogixprofilestorageredundancy), [`fslogixProfileStorageAccountNamePrefix`](../hostpools/README.md#storage), [`fslogixProfileStorageBillingModel`](../hostpools/README.md#storage), [`fslogixOfficeStorageBillingModel`](../hostpools/README.md#storage), [`fslogixOfficeStorageTier`](../hostpools/README.md#storage), [`fslogixOfficeStorageRedundancy`](../hostpools/README.md#storage), [`fslogixProfileShareSizeInGB`](../hostpools/README.md#fslogixprofilesharesizeingb), [`fslogixOUPath`](../hostpools/README.md#fslogixoupath), [`fslogixStorageIndex`](../hostpools/README.md#fslogixstorageindex), [`netAppVolumesSubnetResourceId`](../hostpools/README.md#netappvolumessubnetresourceid)

### FSLogix storage

[`fslogixNetAppServiceLevel`](../hostpools/README.md#fslogix-storage), [`fslogixProfileProvisionedIops`](../hostpools/README.md#fslogix-storage), [`fslogixOfficeProvisionedIops`](../hostpools/README.md#fslogix-storage), [`fslogixContainerType`](../hostpools/README.md#fslogix-storage)

### Backup

[`existingFilesBackupVaultResourceId`](../hostpools/README.md#existingfilesbackupvaultresourceid), [`existingFilesBackupPolicyName`](../hostpools/README.md#existingfilesbackuppolicyname)

### Tags

[`tags`](../hostpools/README.md#tags)

## Outputs

| Name | Type | Description |
| --- | --- | --- |
| `hostPoolResourceId` | `string` | Host pool resource ID. <!-- automatedHostPool.bicep:1503 --> |
| `workspaceResourceId` | `string` | Workspace resource ID. <!-- automatedHostPool.bicep:1504 --> |
| `applicationGroupResourceId` | `string` | Application group resource ID. <!-- automatedHostPool.bicep:1505 --> |
| `sessionHostConfigurationResourceId` | `string` | Session Host Configuration resource ID. <!-- automatedHostPool.bicep:1506 --> |
| `sessionHostManagementResourceId` | `string` | Effective Session Host Management resource ID. <!-- automatedHostPool.bicep:1507 --> |
| `sessionHostResourceGroupId` | `string` | Session-host resource group ID. <!-- automatedHostPool.bicep:1510 --> |
| `fslogixLocalProfileStorageAccountResourceIds` | `array` | Local Profile storage account resource IDs. <!-- automatedHostPool.bicep:1511 --> |
| `fslogixLocalOfficeStorageAccountResourceIds` | `array` | Local Office storage account resource IDs. <!-- automatedHostPool.bicep:1512 --> |
| `fslogixRemoteProfileStorageAccountResourceIds` | `array` | Remote Profile storage account resource IDs. <!-- automatedHostPool.bicep:1513 --> |
| `fslogixRemoteOfficeStorageAccountResourceIds` | `array` | Remote Office storage account resource IDs. <!-- automatedHostPool.bicep:1514 --> |
| `policyIdentityResourceId` | `string` | Policy managed identity resource ID. <!-- automatedHostPool.bicep:1515 --> |
| `scalingPlanResourceId` | `string` | Scaling plan resource ID. <!-- automatedHostPool.bicep:1516 --> |
| `hostPoolPrivateEndpointResourceId` | `string` | Host-pool private endpoint resource ID. <!-- automatedHostPool.bicep:1517 --> |
| `workspaceFeedPrivateEndpointResourceId` | `string` | Managed workspace feed private endpoint resource ID, when applicable. <!-- automatedHostPool.bicep:1518 --> |
| `globalFeedWorkspaceResourceId` | `string` | Managed or existing global-feed workspace resource ID. <!-- automatedHostPool.bicep:1521 --> |
| `globalFeedPrivateEndpointResourceId` | `string` | Managed global-feed private endpoint resource ID, when applicable. <!-- automatedHostPool.bicep:1524 --> |

## Networking parameter migration

Remove experimental `paasNetworking`, `privateEndpointSubnetResourceIds`, and
`privateDnsZoneResourceIds` objects; the established flat names above are restored.
Use the flat service-endpoint subnet arrays for Restricted. For IP rules or independent service
policies, configure the resource owners through parameter files before deployment and adopt their outputs.
The former Auto public mode is not supported, and private defaults do not preserve former
implicit VM-subnet placement. Regenerate form exports or migrate a customer-owned copy.
See [networking inputs](../../docs/reference/parameters.md#standard-host-pool-networking) and copy the
[starter parameters](../../customer-examples/parameters/automatedHostPools/example.automatedHostPool.parameters.json)
into `customer\parameters\automatedHostPools\` before customization.

Every endpoint is deployed in the Azure region of its selected
subnet's parent virtual network, including when that region differs from the resource group's
location.

The form shows PaaS Private DNS integration only when PaaS private endpoints are enabled and
this deployment creates an Azure Files storage account, credentials Key Vault, or encryption
Key Vault. Zone selectors appear only for their consumers: Azure Files for new file storage,
Key Vault for new vaults, and Backup/Blob/Queue for a new Recovery Services vault. Adopting
existing resources does not expose DNS controls for endpoints this deployment does not create.
Disabling storage deployment or selecting a profile solution other than FSLogix also removes
any DNS controls that would otherwise depend on a previously selected storage encryption setting.

AVD Private Link is configured separately from PaaS private endpoints. The automated deployment
supports the same route choices as the standard host pool:

- `HostPool`: private remote-session connections through the host-pool `connection` endpoint.
- `FeedAndHostPool`: adds the workspace `feed` endpoint for private feed download.
- `All`: adds or reuses the single global-feed workspace and its `global` endpoint for private
  initial feed discovery.

The separate **Enable AVD Private DNS Zone Integration** checkbox appears only when AVD Private
Link is enabled. The AVD **Private DNS zone subscription** selector defaults to the PaaS DNS
subscription (or the Basics subscription when PaaS DNS is inactive) and can select another accessible
subscription. Both AVD zone dropdowns use the AVD inventory and pass full zone
resource IDs to the deployment. Parameter-file zone IDs remain independently configurable. The deploying
identity must have permission to associate those zones with the private endpoints.
With integration enabled, **AVD Connection and Feed Private DNS Zone** is used for every route choice,
including `HostPool` (remote session connections only); workspace feed downloads
share that zone when selected. **Global Feed Private DNS Zone** appears only for `All` when no
existing global-feed workspace is detected and this deployment will create the global endpoint.
Disabling AVD DNS integration emits no AVD zone IDs. Disabling optional PaaS DNS integration
emits no File/Vault/Blob/Queue zone IDs, but new Backup endpoints still require their Backup zone.

When `existingFeedWorkspaceResourceId` is empty, the orchestrator creates a workspace and
control-plane resource group with shared, region-level production names. Before redeploying an
older environment that must retain its existing workspace, set `existingFeedWorkspaceResourceId`
to that workspace's resource ID.

When `existingFeedWorkspaceResourceId` is supplied, the workspace is treated as shared
infrastructure. The core preserves and appends its application-group reference. Shared Services
changes workspace public access or manages workspace-feed/global-feed endpoints only when those
options are explicitly selected in the orchestrator; otherwise the existing settings are
preserved.

The selected workspace's resource group also becomes the resource group for the host pool,
application group, and scaling plan, even if its name differs from the generated naming convention.
The deployment does not recreate or retag that existing resource group. Automated host pools
require the workspace to be in the deployment subscription; a mismatch fails explicitly. Keep
the selected control-plane region consistent with the workspace region.

Host-pool and workspace public network access remain explicit controls. Private DNS-zone groups are
created when DNS integration is enabled; otherwise DNS records must be managed separately.

The managed disk network-access control separately deploys policy that disables public network and
export access for session-host managed disks. It does not control FSLogix storage networking.

For persistent OS disks, the portal form exposes the same `diskSizeGB` choices as the standard
host-pool form. The automated deployment uses Azure Policy `Modify` to inject the selected OS disk
size into each VM creation request. The shared OS disk initiative deploys a separate partition
expansion Run Command, using the same script and policy as the standalone Session Host Policy
add-on. Initialization no longer expands the partition. Leave `diskSizeGB` at `0` to preserve
image capacity while still expanding available contiguous guest space, including on ephemeral
OS disks. A positive target adds a capacity-readiness check and size-specific completion marker.
Check both initialization and expansion success before admitting users. Existing successful
initialization commands are not forced to rerun by this change; the new expansion member is
evaluated independently and existing hosts require remediation as needed.
