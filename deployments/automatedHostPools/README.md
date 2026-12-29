# Automated AVD Host Pool Deployment

This page is the parameter reference for `automatedHostPool.bicep`.
Automated host pools are supported only in Azure Commercial.
For planning, deployment, and operations, see the
[Automated Host Pools guide](../../docs/solutions/automated-host-pools/README.md).

## Extended parameter guidance

The entry template retains concise parameter help to reduce the published payload.
Detailed conditions and examples moved from emitted descriptions are retained below.
Types, defaults and validation remain defined in the Bicep entry template; networking
details and migration examples are in the [parameter guide](../../docs/reference/parameters.md#standard-host-pool-networking).

| Parameter | Detailed guidance |
| --- | --- |
| `availability` | Optional. Infrastructure redundancy for session hosts. AvailabilitySets creates one managed Availability Set and requires update headroom within its 200-VM limit. |
| `avdPrivateLinkPrivateRoutes` | Optional. AVD traffic routed through Private Link. All includes initial feed discovery, feed download, and remote session connections. |
| `avdServicePrincipalObjectId` | Optional. Object ID of the Azure Virtual Desktop service principal. Required when Start VM on Connect or dynamic scaling is enabled. |
| `backupPrivateDnsZoneIntegration` | Optional. Integrate Backup private DNS zones. False requires externally managed DNS; private endpoints remain enabled. |
| `backupRetentionDays` | Optional. Number of daily Azure Files snapshot recovery points retained when Shared Services creates the backup policy. |
| `credentialsKeyVaultResourceId` | Optional. Existing credentials vault ID. When empty, create one Premium AVD vault for credentials and any new CMKs. Existing encryption IDs remain independent. |
| `keyVaultEnablePurgeProtection` | Optional. Protect the new combined vault from purge during retention; defaults to true and is enforced for new CMK vaults. |
| `keyVaultRetentionInDays` | Optional. One retention interval for the new combined vault, from 7 to 90 days; defaults to 90. Existing vault settings are unchanged. |
| `customImageResourceId` | Optional. Compute Gallery image definition ID for the latest version at deployment time, or image version ID to pin a specific version. When supplied, the marketplace image parameters are ignored. |
| `deployDiskEncryptionSet` | Optional. Deploy a Disk Encryption Set for the deployment helper and session-host OS disks, with policy enforcement for session hosts. |
| `deploymentVirtualMachineSize` | Optional. VM size used by the temporary FSLogix deployment virtual machine. Select an available 2-vCPU SKU in the deployment region. |
| `deployPrivateEndpoints` | Optional. Deploy private endpoints for newly created Key Vault and Backup resources. Independent of AVD Private Link. |
| `diskEncryptionSetResourceId` | Optional. Existing Disk Encryption Set resource ID used by the deployment helper and session-host policy. |
| `domainJoinDeploymentVirtualMachine` | Optional. Join the deployment VM using the session-host domain, OU, and credentials. Requires AD DS or Entra Domain Services. Azure NetApp Files retains its automatic domain join. |
| `domainJoinPasswordSecretUri` | Optional. Versionless Key Vault secret URI containing the domain-join password. Defaults to DomainJoinUserPassword in credentialsKeyVaultResourceId. |
| `domainJoinUsernameSecretUri` | Optional. Versionless Key Vault secret URI containing the domain-join username. Defaults to DomainJoinUserPrincipalName in credentialsKeyVaultResourceId. |
| `domainJoinUserPrincipalName` | Conditional. Domain-join user principal name stored in a newly created Shared Services secrets Key Vault. |
| `dynamicScalingSchedules` | Required when deployDynamicScalingPlan is true. Complete named dynamic scaling schedules. Days may be grouped when they share a schedule. |
| `enableFSLogixBackup` | Optional. Register newly deployed FSLogix Azure Files shares for snapshot backup. When no existing vault is supplied, Shared Services creates the vault and policy. |
| `existingFilesBackupVaultResourceId` | Optional. Resource ID of an existing Recovery Services vault used to register newly deployed FSLogix Azure Files shares for snapshot backup. |
| `existingGlobalFeedResourceId` | Optional. Existing global-feed workspace resource ID. When supplied, the deployment does not create another global-feed workspace or endpoint. |
| `existingSharedActiveDirectoryConnection` | Optional. Indicates that the Azure NetApp Files account already has the required shared Active Directory connection. |
| `fslogixAppUpdateUserAssignedIdentityResourceId` | Optional. Existing user-assigned identity that automates Entra Kerberos application updates and consent. |
| `fslogixExistingLocalNetAppVolumeResourceIds` | Optional. Existing local Azure NetApp Files volume resource IDs used to configure FSLogix without deploying storage. Provide one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order. |
| `fslogixExistingLocalOfficeStorageAccountResourceIds` | Optional. Existing local Office Azure Files account IDs paired with Profile accounts in the same shard order. Required for Office when storage is not deployed; accounts must be distinct from all Profile accounts. |
| `fslogixExistingLocalProfileStorageAccountResourceIds` | Optional. Existing local Azure Files storage account resource IDs used to configure FSLogix without deploying storage. |
| `fslogixExistingRemoteNetAppVolumeResourceIds` | Optional. Existing remote Azure NetApp Files volume resource IDs used by FSLogix Cloud Cache. Provide none, one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order. |
| `fslogixExistingRemoteOfficeStorageAccountResourceIds` | Optional. Existing remote Office Azure Files account IDs paired with remote Profile accounts in the same shard order for Cloud Cache. |
| `fslogixOfficeProvisionedThroughputMiBps` | Optional. Office provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeStorageAccountNamePrefix` | Optional. Office Azure Files account prefix. Blank uses the naming convention; must differ from the Profile prefix. |
| `fslogixPrivateEndpoint` | Optional. Deploy private endpoints for newly created Azure Files resources. The Portal Private scenario enables this and disables public access. |
| `fslogixPrivateEndpointSubnetResourceId` | Conditional. Subnet for newly created Azure Files private endpoints. The Portal uses the common PaaS subnet; no session-host subnet fallback. |
| `fslogixProfileProvisionedThroughputMiBps` | Optional. Profile provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Profile quota. |
| `fslogixProfileShareSizeInGB` | Optional. Profile share or NetApp volume quota in GiB. Office inherits this quota unless overridden for Azure Files. |
| `fslogixStorageService` | Optional. FSLogix storage backend. Azure Files media and NetApp service level are selected separately. |
| `imageVersion` | Optional. Exact marketplace image version. Session Host Configuration does not support the latest sentinel. |
| `keyVaultPublicNetworkAccess` | Optional. Public access for new credential/encryption vaults, independent of endpoints and allowlists. |
| `keyVaultServiceEndpointSubnetResourceIds` | Optional. Allowed subnet IDs with existing Microsoft.KeyVault service endpoints for new vaults. Does not modify subnets or adopted vaults. |
| `location` | Required. Azure region for session hosts and supporting resources. Automated host pools are supported only in Azure Commercial. |
| `operationsPrivateEndpointSubnetResourceId` | Conditional. Subnet for newly created Key Vault and Backup private endpoints. The Portal uses the common PaaS subnet. |
| `sessionHostCount` | Optional. Number of session hosts provisioned when dynamic scaling is disabled. Dynamic scaling schedules own initial and ongoing capacity when enabled. |
| `sessionHostVmApplications` | Optional. Authoritative ordered list of Azure Compute Gallery application version references assigned to automated session hosts through Azure Policy. References may select a specific version or use /versions/latest. Azure supports at most 25 VM Applications per VM. |
| `storageServiceEndpointSubnetResourceIds` | Optional. Allowed subnet IDs with existing Storage service endpoints for new Azure Files accounts. Does not modify subnets or adopted storage. |
| `updateLogOffDelayMinutes` | Optional. Minutes users have to sign out before an updated host is removed. Must be between 0 and 60 minutes. |
| `useEphemeralOsDisk` | Optional. Use an ephemeral OS disk. The selected VM size must support the requested placement and have sufficient cache or resource disk capacity for the image. |
| `virtualMachineAdminPassword` | Conditional. Local administrator password stored in a newly created Shared Services secrets Key Vault. |
| `virtualMachineAdminUserName` | Conditional. Local administrator username stored in a newly created Shared Services secrets Key Vault. |
| `vmAdministratorPasswordSecretUri` | Optional. Versionless Key Vault secret URI containing the local VM administrator password. Defaults to VirtualMachineAdminPassword in credentialsKeyVaultResourceId. |
| `vmAdministratorUsernameSecretUri` | Optional. Versionless Key Vault secret URI containing the local VM administrator username. Defaults to VirtualMachineAdminUserName in credentialsKeyVaultResourceId. |

### Networking parameter migration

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
