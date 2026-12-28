targetScope = 'subscription'

import { requireSubnetResourceId } from '../shared/modules/orchestration/networking/scenarios.bicep'
import { servicePublicNetworkAccessMode } from '../shared/modules/orchestration/networking/functions.bicep'
import { artifactCustomizationType } from '../shared/modules/orchestration/customizations/types.bicep'
import { vmApplicationAssignmentType } from '../shared/modules/orchestration/sessionHostPolicy/vmApplicationTypes.bicep'
import { entraGroupType } from '../shared/modules/resourceModules/types/identityTypes.bicep'
import { scalingDayType } from '../shared/modules/resourceModules/desktopVirtualization/scalingPlans/types.bicep'
import { hostPoolNames, namingConventionConfig } from '../shared/modules/orchestration/naming/naming.bicep'
import { resolveKeyVaultDeployment, selectKeyVaultResourceId } from '../shared/modules/orchestration/keyVaults/keyVaults.bicep'
import { fslogixShareNames, validateCloudCacheSharding, validateObjectSpecificSettings } from '../shared/modules/orchestration/fslogix/fslogix.bicep'

// Portal presets emit independent access policies. Parameter files can override each policy,
// firewall allowlist and endpoint without changing the preset UI or predeploying resource owners.
// Common endpoint/subnet inputs remain defaults; explicit service inputs take precedence.
@description('Public access for new Azure Files accounts, independent of endpoints and allowlists.')
param storagePublicNetworkAccess servicePublicNetworkAccessMode = 'Disabled'

@description('New credential/encryption vault public access, independent of private endpoints.')
param keyVaultPublicNetworkAccess servicePublicNetworkAccessMode = 'Disabled'

@description('Public access for new Recovery Services vaults; no IP/subnet firewall is supported.')
param backupPublicNetworkAccess 'Disabled' | 'Enabled' = 'Disabled'

@description('Public IPv4 addresses/CIDRs allowed on new Azure Files accounts.')
param storagePermittedIPs string[] = []

@description('Public IPv4 addresses/CIDRs allowed on new credential/encryption vaults.')
param keyVaultPermittedIPs string[] = []

@description('Existing Storage endpoint subnet allowlist for new accounts; adopted resources unchanged.')
param storageServiceEndpointSubnetResourceIds string[] = []

@description('Existing Microsoft.KeyVault endpoint subnet allowlist for new vaults.')
param keyVaultServiceEndpointSubnetResourceIds string[] = []

@description('Default private endpoint flag for new Key Vault/Backup resources; independent of AVD.')
param deployPrivateEndpoints bool = true

@description('Create Key Vault endpoints independently of public access.')
param keyVaultPrivateEndpoint bool = deployPrivateEndpoints

@description('Create Backup endpoints independently of public access.')
param backupPrivateEndpoint bool = deployPrivateEndpoints

@description('Create new Azure Files endpoints independently of public access.')
param fslogixPrivateEndpoint bool = true

@description('Default subnet for new Key Vault/Backup endpoints; Portal uses one PaaS subnet.')
param operationsPrivateEndpointSubnetResourceId string = ''

@description('Override the common operations subnet for Key Vault endpoints.')
param keyVaultPrivateEndpointSubnetResourceId string = operationsPrivateEndpointSubnetResourceId

@description('Override the common operations subnet for Backup endpoints.')
param backupPrivateEndpointSubnetResourceId string = operationsPrivateEndpointSubnetResourceId

@description('New Azure Files endpoint subnet; no session-host subnet fallback.')
param fslogixPrivateEndpointSubnetResourceId string = ''

@description('Integrate Backup DNS; false requires external DNS and retains endpoints.')
param backupPrivateDnsZoneIntegration bool = true

@description('Conditional. Existing Backup private DNS zone ID; required when Backup DNS integration is enabled.')
param azureBackupPrivateDnsZoneResourceId string = ''

@description('Existing Blob private DNS zone ID for Backup private endpoint integration.')
param azureBlobPrivateDnsZoneResourceId string = ''

@description('Existing File private DNS zone ID for newly created Azure Files private endpoints.')
param azureFilePrivateDnsZoneResourceId string = ''

@description('Existing Vault private DNS zone ID for newly created Key Vault private endpoints.')
param azureKeyVaultPrivateDnsZoneResourceId string = ''

@description('Existing Queue private DNS zone ID for Backup private endpoint integration.')
param azureQueuePrivateDnsZoneResourceId string = ''

@description('Conditional. Independent subnet for the AVD host-pool connection private endpoint.')
param hostPoolPrivateEndpointSubnetResourceId string = ''

@description('Conditional. Independent subnet for the AVD workspace feed private endpoint.')
param workspaceFeedPrivateEndpointSubnetResourceId string = ''

@description('Conditional. Independent subnet for a newly created AVD global-feed private endpoint.')
param globalFeedPrivateEndpointSubnetResourceId string = ''

@description('Existing AVD feed private DNS zone ID.')
param avdPrivateDnsZoneResourceId string = ''

@description('Existing AVD global-feed private DNS zone ID.')
param globalFeedPrivateDnsZoneResourceId string = ''

type scalingTimeType = {
  hour: int
  minute: int
}

type dynamicScalingScheduleInputType = {
  name: string
  daysOfWeek: scalingDayType[]
  rampUpStartTime: string
  rampUpLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
  rampUpMinimumHostsPct: string
  rampUpCapacityThresholdPct: string
  rampUpMinimumHostPoolSize: string
  rampUpMaximumHostPoolSize: string
  peakStartTime: string
  peakLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
  rampDownStartTime: string
  rampDownLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
  rampDownMinimumHostsPct: string
  rampDownCapacityThresholdPct: string
  rampDownMinimumHostPoolSize: string
  rampDownMaximumHostPoolSize: string
  rampDownForceLogoffUsers: bool?
  rampDownWaitTimeMinutes: string?
  rampDownNotificationMessage: string?
  rampDownStopHostsWhen: ('ZeroSessions' | 'ZeroActiveSessions')?
  offPeakStartTime: string
  offPeakLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
}

@maxLength(16)
@description('Short identifier used to name resources for this automated host pool.')
param identifier string

@description('Session-host/supporting-resource region; Azure Commercial only.')
param location string

@description('Azure region for AVD control-plane resources.')
param controlPlaneLocation string = location

@description('Naming convention shared with the standard host-pool deployment.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Resource ID of the subnet used by automated session hosts.')
param virtualMachineSubnetResourceId string

@description('Existing credentials vault ID; empty creates a Shared Services secrets vault.')
param credentialsKeyVaultResourceId string = ''

@secure()
@description('Local administrator username for a new Shared Services secrets vault.')
param virtualMachineAdminUserName string = ''

@secure()
@description('Local administrator password for a new Shared Services secrets vault.')
param virtualMachineAdminPassword string = ''

@secure()
@description('Domain-join UPN for a new Shared Services secrets vault.')
param domainJoinUserPrincipalName string = ''

@secure()
@description('Conditional. Domain-join password stored in a newly created Shared Services secrets Key Vault.')
param domainJoinUserPassword string = ''

@description('Enable purge protection on the new AVD vault. CMK use always enables it.')
param keyVaultEnablePurgeProtection bool = true

@description('Soft-delete retention in days for the new AVD vault.')
@minValue(7)
@maxValue(90)
param keyVaultRetentionInDays int = 90

@description('Optional. Complete name override for the new combined Premium AVD vault.')
@maxLength(24)
param keyVaultNameOverride string = ''

@description('Versionless administrator username secret URI; empty uses the default vault secret.')
param vmAdministratorUsernameSecretUri string = ''

@description('Versionless administrator password secret URI; empty uses the default vault secret.')
param vmAdministratorPasswordSecretUri string = ''

@allowed([
  'ActiveDirectoryDomainServices'
  'EntraDomainServices'
  'EntraKerberos-Hybrid'
  'EntraKerberos-CloudOnly'
])
@description('Identity model used by the automated session hosts and FSLogix.')
param identitySolution string

@description('Allow Entra-joined automated session hosts to retrieve Microsoft Entra Kerberos TGTs at logon, independently of FSLogix storage authentication.')
param enableCloudKerberosTicketRetrieval bool = false

@description('AD DS domain name. Required for domain-joined session hosts.')
param domainName string = ''

@description('AD DS organizational unit path.')
param organizationalUnitPath string = ''

@description('Versionless domain-join username secret URI; empty uses the default vault secret.')
param domainJoinUsernameSecretUri string = ''

@description('Versionless domain-join password secret URI; empty uses the default vault secret.')
param domainJoinPasswordSecretUri string = ''

@description('Enroll Entra-joined session hosts in Microsoft Intune.')
param intuneEnrollment bool = false

@description('Prefix used by Azure Virtual Desktop when naming session-host VMs. Maximum 10 characters.')
@maxLength(10)
param virtualMachineNamePrefix string

@description('VM size used by automated session hosts.')
param virtualMachineSize string = 'Standard_D4ads_v5'

@description('Session-host count; review quota and dynamic-scaling ownership in the README.')
@minValue(1)
param sessionHostCount int = 1

@description('Marketplace image publisher. Ignored when customImageResourceId is supplied.')
param imagePublisher string = 'MicrosoftWindowsDesktop'

@description('Marketplace image offer. Ignored when customImageResourceId is supplied.')
param imageOffer string = 'office-365'

@description('Marketplace image SKU. Ignored when customImageResourceId is supplied.')
param imageSku string = 'win11-25h2-avd-m365'

@description('Exact marketplace image version; latest is not supported.')
param imageVersion string = ''

@description('Optional. Compute Gallery image definition ID to deploy the latest version at deployment time, or an image version ID to pin a specific version.')
param customImageResourceId string = ''

@allowed([
  'Standard_LRS'
  'StandardSSD_LRS'
  'Premium_LRS'
])
@description('Managed OS disk SKU.')
param diskSku string = 'Premium_LRS'

@minValue(0)
@description('OS disk size in GB. Set to zero to preserve the image default.')
param diskSizeGB int = 0

@description('Use ephemeral OS disk; VM size/placement must support the image capacity.')
param useEphemeralOsDisk bool = false

@allowed([
  'CacheDisk'
  'TempDisk'
])
@description('Local storage used for the ephemeral OS disk. Use TempDisk for VM resource-disk placement.')
param ephemeralOsDiskPlacement string = 'TempDisk'

@allowed([
  'Standard'
  'TrustedLaunch'
  'ConfidentialVM'
])
@description('Session-host security type.')
param securityType string = 'TrustedLaunch'

@description('Enable Secure Boot.')
param secureBootEnabled bool = true

@description('Enable virtual TPM.')
param vTpmEnabled bool = true

@allowed([
  'AvailabilityZones'
  'AvailabilitySets'
  'None'
])
@description('Session-host redundancy; see the README for dedicated-host and capacity constraints.')
param availability string = !empty(availabilityZones) ? 'AvailabilityZones' : 'None'

@description('Availability zones used for new session hosts when availability is AvailabilityZones.')
param availabilityZones int[] = []

@description('Maximum concurrent sessions per session host.')
@minValue(1)
param hostPoolMaxSessionLimit int = 4

@allowed([
  'BreadthFirst'
  'DepthFirst'
])
@description('Pooled host load-balancing algorithm.')
param loadBalancerType string = 'DepthFirst'

@description('Custom RDP properties applied to the host pool.')
param hostPoolRDPProperties string = ''

@description('Deploy the host pool in the validation environment.')
param hostPoolValidationEnvironment bool = false

@description('Allow session hosts to start when a user connects.')
param startVMOnConnect bool = true

@description('Deploy an AVD dynamic scaling plan that can create, delete, start, and stop session hosts.')
param deployDynamicScalingPlan bool = false

@description('AVD service principal object ID; required for Start VM on Connect or dynamic scaling.')
param avdServicePrincipalObjectId string = ''

@description('Tag name that excludes a session host from dynamic scaling operations.')
param scalingPlanExclusionTag string = 'ScalingPlanExclusion'

@description('Time zone used by the dynamic scaling schedule.')
param scalingPlanTimeZone string = 'Eastern Standard Time'

@description('Complete named schedules; required when deployDynamicScalingPlan is true.')
param dynamicScalingSchedules dynamicScalingScheduleInputType[] = []

@description('Existing AVD workspace resource ID. When empty, a workspace is created.')
param existingFeedWorkspaceResourceId string = ''

@allowed([
  'None'
  'HostPool'
  'FeedAndHostPool'
  'All'
])
@description('AVD routes using Private Link; None disables AVD endpoint deployment.')
param avdPrivateLinkPrivateRoutes string = empty(existingFeedWorkspaceResourceId) ? 'FeedAndHostPool' : 'HostPool'


@description('Public network access mode for remote session connections.')
param hostPoolPublicNetworkAccess 'Disabled' | 'Enabled' | 'EnabledForClientsOnly' = avdPrivateLinkPrivateRoutes == 'None' ? 'Enabled' : 'EnabledForClientsOnly'


@description('Public network access mode for workspace feed requests.')
param workspaceFeedPublicNetworkAccess 'Disabled' | 'Enabled' = 'Enabled'

@description('Existing global-feed workspace ID; prevents creating another workspace/endpoint.')
param existingGlobalFeedResourceId string = ''


@description('Friendly name shown for a newly created workspace.')
param workspaceFriendlyName string = ''

@maxLength(20)
@description('Desktop friendly name. Leave empty to skip renaming the session desktop.')
param desktopFriendlyName string = ''

@description('Entra group object IDs assigned access to the desktop application group.')
param appGroupSecurityGroupIds string[] = []

@description('Existing Log Analytics workspace resource ID used for AVD and storage diagnostics.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Existing AMPLS resource ID for newly created monitoring resources. Empty selects public monitoring; adopted resources retain their networking.')
param azureMonitorPrivateLinkScopeResourceId string = ''

@description('Existing Data Collection Rule resource ID. Required when enableMonitoring is true.')
param dataCollectionRuleResourceId string = ''

@description('Existing Data Collection Endpoint resource ID.')
param dataCollectionEndpointResourceId string = ''

@description('Deploy Azure Monitor Agent policy assignments for automated session hosts.')
param enableMonitoring bool = false

@description('Deprecated. Azure Monitor Agent now uses each session host system-assigned identity. Leave empty.')
@metadata({
  strongType: 'Microsoft.ManagedIdentity/userAssignedIdentities'
})
param monitoringUserAssignedIdentityResourceId string = ''

@description('Deploy and configure FSLogix storage before provisioning session hosts.')
param deployFSLogixStorage bool = true

@description('Configure FSLogix registry settings on automated session hosts.')
param fslogixConfigureSessionHosts bool = deployFSLogixStorage

@allowed([
  'AzureFiles'
  'AzureNetAppFiles'
])
@description('FSLogix backend; select Azure Files media and NetApp service level separately.')
param fslogixStorageService string = 'AzureFiles'

@allowed([
  'LocallyRedundant'
  'ZoneRedundant'
])
@description('Profile Azure Files redundancy.')
param fslogixProfileStorageRedundancy string = 'LocallyRedundant'

@allowed(['Standard', 'Premium'])
@description('Profile Azure Files media: Standard (HDD) or Premium (SSD). Unused with NetApp.')
param fslogixProfileStorageTier string = 'Premium'

@allowed(['Standard', 'Premium'])
@description('NetApp capacity-pool and volume service level. Unused with Azure Files.')
param fslogixNetAppServiceLevel string = 'Premium'

@maxLength(13)
@description('Profile Azure Files account prefix. Blank uses the naming convention; unused with NetApp.')
param fslogixProfileStorageAccountNamePrefix string = ''

@maxLength(13)
@description('Office account prefix; blank uses naming defaults. Must differ from Profile.')
param fslogixOfficeStorageAccountNamePrefix string = ''

@allowed(['Legacy', 'ProvisionedV2'])
@description('Profile Azure Files billing model. Existing accounts are not converted.')
param fslogixProfileStorageBillingModel string = 'Legacy'

@allowed(['Inherit', 'Legacy', 'ProvisionedV2'])
@description('Office Azure Files billing model. Inherit uses the Profile billing model.')
param fslogixOfficeStorageBillingModel string = 'Inherit'

@minValue(0)
@description('Profile provisioned v2 IOPS. Zero calculates recommended sizing from the Profile quota.')
param fslogixProfileProvisionedIops int = 0

@minValue(0)
@description('Profile v2 throughput in MiB/s; 0 calculates sizing from quota.')
param fslogixProfileProvisionedThroughputMiBps int = 0

@minValue(0)
@description('Office provisioned v2 IOPS. Zero calculates recommended sizing from the Office quota.')
param fslogixOfficeProvisionedIops int = 0

@minValue(0)
@description('Office v2 throughput in MiB/s; 0 calculates sizing from quota.')
param fslogixOfficeProvisionedThroughputMiBps int = 0

@allowed([
  'Inherit'
  'Standard'
  'Premium'
])
@description('Office Azure Files tier. Inherit uses the Profile tier; existing accounts are not changed.')
param fslogixOfficeStorageTier string = 'Inherit'

@allowed([
  'Inherit'
  'LocallyRedundant'
  'ZoneRedundant'
])
@description('Office Azure Files redundancy. Inherit uses the Profile redundancy.')
param fslogixOfficeStorageRedundancy string = 'Inherit'

@minValue(0)
@description('Office Azure Files share quota in GB. Zero inherits the Profile share quota.')
param fslogixOfficeShareSizeInGB int = 0

@allowed([
  'CloudCacheProfileContainer'
  'CloudCacheProfileOfficeContainer'
  'ProfileContainer'
  'ProfileOfficeContainer'
])
@description('FSLogix container layout.')
param fslogixContainerType string = 'ProfileContainer'

@minValue(1)
@description('Profile quota in GiB; Office inherits unless separately overridden for Azure Files.')
param fslogixProfileShareSizeInGB int = 100

@description('FSLogix profile size configured on session hosts, in MB.')
@minValue(1)
param fslogixProfileSizeInMBs int = 30000

@description('OU path for FSLogix storage computer objects. Defaults to the session-host OU path.')
param fslogixOUPath string = ''

@description('Identity ID for Entra Kerberos app updates/consent; Graph permissions required.')
param fslogixAppUpdateUserAssignedIdentityResourceId string = ''

@description('Starting index appended to newly created Azure Files storage account names.')
@minValue(0)
@maxValue(99)
param fslogixStorageIndex int = 1

@description('Number of days to retain deleted FSLogix Azure file shares.')
@minValue(1)
@maxValue(365)
param fslogixSoftDeleteRetentionDays int = 14

@description('Existing Azure Files Recovery Services vault ID; see README enrollment conditions.')
param existingFilesBackupVaultResourceId string = ''

@description('Enroll new Azure Files shares; Shared Services creates backup resources if needed.')
param enableFSLogixBackup bool = false

@description('Name of the Azure Files snapshot backup policy in the existing Recovery Services vault.')
param existingFilesBackupPolicyName string = 'filesharepolicy'

@minValue(1)
@maxValue(200)
@description('Daily backup retention; see README workload-specific limits and ownership.')
param backupRetentionDays int = 30

@allowed([
  'PlatformManaged'
  'CustomerManaged'
  'CustomerManagedHSM'
])
@description('Key management mode for newly created FSLogix Azure Files storage accounts.')
param fslogixKeyManagementStorage string = 'PlatformManaged'

@description('Existing Key Vault resource ID used for FSLogix Azure Files customer-managed keys.')
param fslogixEncryptionKeyVaultResourceId string = ''

@description('Number of days before FSLogix Azure Files customer-managed keys expire and rotate.')
@minValue(7)
param fslogixKeyExpirationInDays int = 180

@allowed([
  'None'
  'ShardOSS'
  'ShardPerms'
])
@description('FSLogix sharding and permission model.')
param fslogixShardOptions string = 'None'

@description('Groups granted administrative access to FSLogix storage.')
param fslogixAdminGroups entraGroupType[] = []

@description('Groups granted user access to FSLogix storage and used for sharding.')
param fslogixUserGroups entraGroupType[] = []

@description('Existing local Profile account IDs; see README conditions and account ordering.')
param fslogixExistingLocalProfileStorageAccountResourceIds string[] = []

@description('Existing remote Azure Files storage account resource IDs used by FSLogix Cloud Cache.')
param fslogixExistingRemoteProfileStorageAccountResourceIds string[] = []

@description('Existing local Office IDs paired by shard with Profile; accounts must not overlap.')
param fslogixExistingLocalOfficeStorageAccountResourceIds string[] = []

@description('Existing remote Office IDs paired by shard; required with remote Profile and Office.')
param fslogixExistingRemoteOfficeStorageAccountResourceIds string[] = []

@description('Existing local NetApp IDs: one Profile volume, or Profile then Office.')
param fslogixExistingLocalNetAppVolumeResourceIds string[] = []

@description('Cloud Cache remote NetApp IDs: none, one Profile, or Profile then Office.')
param fslogixExistingRemoteNetAppVolumeResourceIds string[] = []

@description('Resource ID of the subnet delegated to Microsoft.NetApp/volumes.')
param netAppVolumesSubnetResourceId string = ''

@description('Whether NetApp already has the required shared Active Directory connection.')
param existingSharedActiveDirectoryConnection bool = false



@description('Temporary FSLogix helper VM size; choose an available 2-vCPU SKU.')
param deploymentVirtualMachineSize string = 'Standard_D2ads_v5'

@description('Join helper VM with session-host credentials; requires DomainServices. NetApp auto-joins.')
param domainJoinDeploymentVirtualMachine bool = false




@description('Create a DES for helper/session-host OS disks with session-host policy enforcement.')
param deployDiskEncryptionSet bool = false

@description('Existing DES ID for the helper and session-host policy.')
param diskEncryptionSetResourceId string = ''

@description('Existing Key Vault resource ID used when creating the Disk Encryption Set.')
param encryptionKeyVaultResourceId string = ''

@allowed([
  'CustomerManaged'
  'CustomerManagedHSM'
  'PlatformManagedAndCustomerManaged'
  'PlatformManagedAndCustomerManagedHSM'
])
@description('Customer-managed encryption mode used when creating the Disk Encryption Set.')
param keyManagementDisks string = 'CustomerManagedHSM'

@description('Disable public network access for managed disks through policy.')
param disableManagedDiskPublicNetworkAccess bool = true

@description('Enable Guest Attestation policy for Trusted Launch and Confidential VM session hosts.')
param integrityMonitoring bool = true

@description('Enable encryption at host through policy.')
param encryptionAtHost bool = true

@description('Enable accelerated networking through policy.')
param enableAcceleratedNetworking bool = true

@description('Windows time zone for automated session hosts and update scheduling.')
param virtualMachinesTimeZone string = 'Eastern Standard Time'

@description('HTTPS URI of the private artifact container used by policy customizations.')
param artifactsContainerUri string = ''

@description('Resource ID of the managed identity that can read customization artifacts.')
param artifactsUserAssignedIdentityResourceId string = ''

@description('Ordered, idempotent policy-based session-host customizations.')
param sessionHostCustomizations artifactCustomizationType[] = []

@minLength(0)
@maxLength(25)
@description('Ordered Gallery application versions; exact or latest versions, maximum 25 per VM.')
param sessionHostVmApplications vmApplicationAssignmentType[] = []

@description('Maximum VMs replaced concurrently during a Session Host Configuration update.')
@minValue(1)
param updateMaxVmsRemoved int = 1

@description('User sign-out grace period before host removal, in minutes (0-60).')
@minValue(0)
@maxValue(60)
param updateLogOffDelayMinutes int = 30

@description('Message shown to users before an updated host is removed.')
param updateLogOffMessage string = 'This session host is being updated. Save your work and sign out.'

@description('Delete the original VM after a successful update.')
param deleteOriginalVm bool = true

@allowed([
  'KeepAll'
  'KeepOne'
  'KeepNone'
])
@description('Cleanup behavior for failed session-host provisioning.')
param failedSessionHostCleanupPolicy string = 'KeepOne'

@description('Tags keyed by Azure resource type.')
param tags object = {}

var encryptionKeyVaultIsRequired = deployDiskEncryptionSet && empty(diskEncryptionSetResourceId) || contains(
  fslogixKeyManagementStorage,
  'CustomerManaged'
)
var existingSharedEncryptionKeyVaultResourceId = !empty(encryptionKeyVaultResourceId)
  ? encryptionKeyVaultResourceId
  : fslogixEncryptionKeyVaultResourceId
var keyVaultDeployment = resolveKeyVaultDeployment(true, credentialsKeyVaultResourceId, existingSharedEncryptionKeyVaultResourceId, encryptionKeyVaultIsRequired)
var createKeyVault = keyVaultDeployment.createKeyVault
var fslogixBackupIsRequested = enableFSLogixBackup || !empty(existingFilesBackupVaultResourceId)
var deploySharedFilesBackup = fslogixBackupIsRequested && deployFSLogixStorage && startsWith(
  fslogixStorageService,
  'AzureFiles'
) && empty(existingFilesBackupVaultResourceId)
var deployAzureFilesStorage = deployFSLogixStorage && fslogixStorageService == 'AzureFiles'
var storagePrivateEndpoint = deployAzureFilesStorage && fslogixPrivateEndpoint
var effectiveKeyVaultPrivateEndpoint = createKeyVault && keyVaultPrivateEndpoint
var effectiveBackupPrivateEndpoint = deploySharedFilesBackup && backupPrivateEndpoint
var keyVaultPrivateEndpointSubnet = requireSubnetResourceId(keyVaultPrivateEndpointSubnetResourceId, effectiveKeyVaultPrivateEndpoint, 'keyVaultPrivateEndpointSubnetResourceId')
var backupPrivateEndpointSubnet = requireSubnetResourceId(backupPrivateEndpointSubnetResourceId, effectiveBackupPrivateEndpoint, 'backupPrivateEndpointSubnetResourceId')
var fslogixPrivateEndpointSubnet = requireSubnetResourceId(fslogixPrivateEndpointSubnetResourceId, storagePrivateEndpoint, 'fslogixPrivateEndpointSubnetResourceId')
var avdPrivateEndpointSubnets = {
  avdHostPool: requireSubnetResourceId(hostPoolPrivateEndpointSubnetResourceId, avdPrivateLinkPrivateRoutes != 'None', 'hostPoolPrivateEndpointSubnetResourceId')
  avdFeed: requireSubnetResourceId(workspaceFeedPrivateEndpointSubnetResourceId, contains(['FeedAndHostPool', 'All'], avdPrivateLinkPrivateRoutes), 'workspaceFeedPrivateEndpointSubnetResourceId')
  avdGlobalFeed: requireSubnetResourceId(globalFeedPrivateEndpointSubnetResourceId, avdPrivateLinkPrivateRoutes == 'All' && empty(existingGlobalFeedResourceId), 'globalFeedPrivateEndpointSubnetResourceId')
}
var filePrivateDnsZoneResourceId = storagePrivateEndpoint ? azureFilePrivateDnsZoneResourceId : ''
var vaultPrivateDnsZoneResourceId = effectiveKeyVaultPrivateEndpoint ? azureKeyVaultPrivateDnsZoneResourceId : ''
var backupPrivateDnsZoneResourceId = effectiveBackupPrivateEndpoint && backupPrivateDnsZoneIntegration
  ? (!empty(trim(azureBackupPrivateDnsZoneResourceId)) ? azureBackupPrivateDnsZoneResourceId : fail('azureBackupPrivateDnsZoneResourceId is required for newly created Backup private endpoints.'))
  : ''
var blobPrivateDnsZoneResourceId = effectiveBackupPrivateEndpoint ? azureBlobPrivateDnsZoneResourceId : ''
var queuePrivateDnsZoneResourceId = effectiveBackupPrivateEndpoint ? azureQueuePrivateDnsZoneResourceId : ''
var createFeedWorkspace = empty(existingFeedWorkspaceResourceId)
var manageFeedWorkspace = createFeedWorkspace || contains(['FeedAndHostPool', 'All'], avdPrivateLinkPrivateRoutes)
var effectiveNamingConvention = union(
  namingConvention,
  !empty(keyVaultNameOverride) ? { keyVaultNameOverride: keyVaultNameOverride } : {}
)

var naming = hostPoolNames(effectiveNamingConvention, toLower(identifier), {
  subscriptionId: subscription().subscriptionId
  cloud: environment().name
  virtualMachinesLocation: location
  controlPlaneLocation: controlPlaneLocation
  globalFeedLocation: avdPrivateLinkPrivateRoutes == 'All' ? controlPlaneLocation : ''
  existingFeedWorkspaceResourceId: existingFeedWorkspaceResourceId
  sharedServicesSubscriptionId: subscription().subscriptionId
})

var deploySharedMonitoring = enableMonitoring && empty(logAnalyticsWorkspaceResourceId)
var deploySharedOperationsResourceGroup = createKeyVault || deploySharedFilesBackup

module sharedMonitoring '../shared/modules/orchestration/monitoring/monitoring.bicep' = if (deploySharedMonitoring) {
  params: {
    location: location
    azureMonitorPrivateLinkScopeResourceId: azureMonitorPrivateLinkScopeResourceId
    dataCollectionEndpointName: naming.sharedDataCollectionEndpointName
    logAnalyticsWorkspaceName: naming.sharedLogAnalyticsWorkspaceName
    resourceGroupMonitoring: naming.sharedResourceGroupMonitoring
    tags: tags
  }
  dependsOn: [sharedMonitoringResourceGroup]
}

var effectiveLogAnalyticsWorkspaceResourceId = enableMonitoring
  ? (deploySharedMonitoring ? sharedMonitoring!.outputs.logAnalyticsWorkspaceResourceId : logAnalyticsWorkspaceResourceId)
  : ''
var effectiveDataCollectionRuleResourceId = enableMonitoring
  ? (deploySharedMonitoring ? sharedMonitoring!.outputs.avdInsightsDataCollectionRuleResourceId : dataCollectionRuleResourceId)
  : ''
var effectiveDataCollectionEndpointResourceId = enableMonitoring
  ? (deploySharedMonitoring ? sharedMonitoring!.outputs.dataCollectionEndpointResourceId : dataCollectionEndpointResourceId)
  : ''

module sharedKeyVault '../shared/modules/orchestration/keyVaults/keyVaults.bicep' = if (createKeyVault) {
  params: {
    resourceGroupName: naming.sharedResourceGroupOperations
    location: location
    createKeyVault: createKeyVault
    keyVaultName: naming.sharedKeyVaultName
    keyVaultEnableSoftDelete: true
    keyVaultEnablePurgeProtection: keyVaultEnablePurgeProtection
    keyVaultRetentionInDays: keyVaultRetentionInDays
    requireCmkProtection: keyVaultDeployment.requireCmkProtection
    domainJoinUserPassword: domainJoinUserPassword
    domainJoinUserPrincipalName: domainJoinUserPrincipalName
    virtualMachineAdminPassword: virtualMachineAdminPassword
    virtualMachineAdminUserName: virtualMachineAdminUserName
    keyVaultPrivateEndpoint: effectiveKeyVaultPrivateEndpoint
    keyVaultPrivateEndpointSubnetResourceId: keyVaultPrivateEndpointSubnet
    vaultPrivateDnsZoneResourceId: vaultPrivateDnsZoneResourceId
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    keyVaultPublicNetworkAccess: keyVaultPublicNetworkAccess
    keyVaultPermittedIPs: keyVaultPermittedIPs
    keyVaultServiceEndpointSubnetResourceIds: keyVaultServiceEndpointSubnetResourceIds
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    tags: tags
  }
  dependsOn: [sharedOperationsResourceGroup]
}

var createdKeyVaultResourceId = createKeyVault ? sharedKeyVault!.outputs.keyVaultResourceId : ''
var effectiveCredentialsKeyVaultResourceId = selectKeyVaultResourceId(credentialsKeyVaultResourceId, createdKeyVaultResourceId)
var effectiveEncryptionKeyVaultResourceId = selectKeyVaultResourceId(existingSharedEncryptionKeyVaultResourceId, createdKeyVaultResourceId)
var effectiveDiskEncryptionKeyVaultResourceId = deployDiskEncryptionSet
  ? (!empty(encryptionKeyVaultResourceId) ? encryptionKeyVaultResourceId : effectiveEncryptionKeyVaultResourceId)
  : ''
var effectiveFSLogixEncryptionKeyVaultResourceId = contains(fslogixKeyManagementStorage, 'CustomerManaged')
  ? (!empty(fslogixEncryptionKeyVaultResourceId) ? fslogixEncryptionKeyVaultResourceId : effectiveEncryptionKeyVaultResourceId)
  : ''

module sharedAvdWorkspace '../shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep' = if (manageFeedWorkspace) {
  params: {
    workspaceMode: createFeedWorkspace ? 'Create' : 'Update'
    manageWorkspace: manageFeedWorkspace
    workspaceName: naming.sharedWorkspaceName
    workspaceResourceId: existingFeedWorkspaceResourceId
    workspaceResourceGroupName: naming.sharedResourceGroupControlPlane
    createWorkspaceResourceGroup: true
    workspaceLocation: controlPlaneLocation
    workspaceFriendlyName: workspaceFriendlyName
    workspacePublicNetworkAccess: workspaceFeedPublicNetworkAccess
    workspaceFeedPrivateEndpointSubnetResourceId: avdPrivateEndpointSubnets.avdFeed
    avdPrivateDnsZoneResourceId: avdPrivateDnsZoneResourceId
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    manageGlobalWorkspace: avdPrivateLinkPrivateRoutes == 'All' && empty(existingGlobalFeedResourceId)
    globalWorkspaceMode: empty(existingGlobalFeedResourceId) ? 'Create' : 'Update'
    globalWorkspaceName: naming.globalFeedWorkspaceName
    globalWorkspaceResourceId: existingGlobalFeedResourceId
    globalWorkspaceResourceGroupName: naming.globalFeedResourceGroupName
    globalFeedPrivateEndpointSubnetResourceId: avdPrivateEndpointSubnets.avdGlobalFeed
    globalFeedPrivateDnsZoneResourceId: globalFeedPrivateDnsZoneResourceId
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    tags: tags
  }
  dependsOn: [controlPlaneResourceGroup]
}

var effectiveFeedWorkspaceResourceId = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.workspaceResourceId
  : existingFeedWorkspaceResourceId
var hostPoolPrivateLinkPrivateRoutes = avdPrivateLinkPrivateRoutes == 'None' ? 'None' : 'HostPool'

module sharedFilesBackup '../shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep' = if (deploySharedFilesBackup) {
  params: {
    createVault: true
    manageBackupPolicy: true
    vaultName: naming.sharedRecoveryServicesVaultNameFSLogix
    resourceGroupOperations: naming.sharedResourceGroupOperations
    location: location
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    publicNetworkAccess: backupPublicNetworkAccess
    privateEndpoint: effectiveBackupPrivateEndpoint
    privateDnsZoneIntegration: backupPrivateDnsZoneIntegration
    privateEndpointSubnetResourceId: backupPrivateEndpointSubnet
    backupPrivateDnsZoneResourceId: backupPrivateDnsZoneResourceId
    blobPrivateDnsZoneResourceId: blobPrivateDnsZoneResourceId
    queuePrivateDnsZoneResourceId: queuePrivateDnsZoneResourceId
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    tags: tags
    timeZone: 'UTC'
    fileSharePolicyName: existingFilesBackupPolicyName
    backupRetentionDays: backupRetentionDays
  }
  dependsOn: [sharedOperationsResourceGroup]
}

var effectiveFilesBackupVaultResourceId = fslogixBackupIsRequested
  ? (deploySharedFilesBackup
      ? sharedFilesBackup!.outputs.recoveryServicesVaultResourceId
      : existingFilesBackupVaultResourceId)
  : ''
var effectiveFilesBackupPolicyName = deploySharedFilesBackup
  ? sharedFilesBackup!.outputs.fileShareBackupPolicyName
  : (!empty(existingFilesBackupVaultResourceId) ? existingFilesBackupPolicyName : '')

resource credentialsKeyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: last(split(effectiveCredentialsKeyVaultResourceId, '/'))!
  scope: resourceGroup(split(effectiveCredentialsKeyVaultResourceId, '/')[2], split(effectiveCredentialsKeyVaultResourceId, '/')[4])
}

var commercialCloudIsValid = environment().name == 'AzureCloud'
  ? true
  : fail('Automated host pools are currently supported only in Azure Commercial.')
var hpBaseName = toLower(identifier)
var domainJoinRequired = contains(identitySolution, 'DomainServices')
var credentialsKeyVaultSecretBaseUri = 'https://${last(split(effectiveCredentialsKeyVaultResourceId, '/'))}${environment().suffixes.keyvaultDns}/secrets'
var effectiveVmAdministratorUsernameSecretUri = !empty(vmAdministratorUsernameSecretUri) ? vmAdministratorUsernameSecretUri : '${credentialsKeyVaultSecretBaseUri}/VirtualMachineAdminUserName'
var effectiveVmAdministratorPasswordSecretUri = !empty(vmAdministratorPasswordSecretUri) ? vmAdministratorPasswordSecretUri : '${credentialsKeyVaultSecretBaseUri}/VirtualMachineAdminPassword'
var helperVmUsernameSecretName = startsWith(toLower(effectiveVmAdministratorUsernameSecretUri), '${toLower(credentialsKeyVaultSecretBaseUri)}/') && length(split(effectiveVmAdministratorUsernameSecretUri, '/')) == 5 && !empty(last(split(effectiveVmAdministratorUsernameSecretUri, '/')))
  ? last(split(effectiveVmAdministratorUsernameSecretUri, '/'))!
  : fail('vmAdministratorUsernameSecretUri must be a versionless secret URI in credentialsKeyVaultResourceId for the deployment helper.')
var helperVmPasswordSecretName = startsWith(toLower(effectiveVmAdministratorPasswordSecretUri), '${toLower(credentialsKeyVaultSecretBaseUri)}/') && length(split(effectiveVmAdministratorPasswordSecretUri, '/')) == 5 && !empty(last(split(effectiveVmAdministratorPasswordSecretUri, '/')))
  ? last(split(effectiveVmAdministratorPasswordSecretUri, '/'))!
  : fail('vmAdministratorPasswordSecretUri must be a versionless secret URI in credentialsKeyVaultResourceId for the deployment helper.')
var effectiveDomainJoinUsernameSecretUri = !empty(domainJoinUsernameSecretUri) ? domainJoinUsernameSecretUri : '${credentialsKeyVaultSecretBaseUri}/DomainJoinUserPrincipalName'
var effectiveDomainJoinPasswordSecretUri = !empty(domainJoinPasswordSecretUri) ? domainJoinPasswordSecretUri : '${credentialsKeyVaultSecretBaseUri}/DomainJoinUserPassword'
var domainConfigurationIsValid = !domainJoinRequired || !empty(domainName)
  ? true
  : fail('Domain-joined automated session hosts require domainName.')
var deploymentVmDomainJoinIsValid = !domainJoinDeploymentVirtualMachine || (domainJoinRequired && !empty(domainName))
  ? true
  : fail('domainJoinDeploymentVirtualMachine requires ActiveDirectoryDomainServices or EntraDomainServices and a nonempty domainName.')
var monitoringConfigurationIsValid = !enableMonitoring || !empty(effectiveDataCollectionRuleResourceId)
  ? true
  : fail('dataCollectionRuleResourceId is required when enableMonitoring is true.')
var monitoringIdentityConfigurationIsValid = empty(monitoringUserAssignedIdentityResourceId)
  ? true
  : fail('monitoringUserAssignedIdentityResourceId is no longer supported. Azure Monitor Agent uses each session host system-assigned identity.')
var marketplaceImageConfigurationIsValid = !empty(customImageResourceId) || (!empty(imageVersion) && toLower(imageVersion) != 'latest')
  ? true
  : fail('Marketplace automated host pools require a concrete imageVersion. The latest sentinel is not supported by Session Host Configuration.')
var avdServicePrincipalIsValid = !(deployDynamicScalingPlan || startVMOnConnect) || !empty(avdServicePrincipalObjectId)
  ? true
  : fail('avdServicePrincipalObjectId is required when dynamic scaling or Start VM on Connect is enabled.')

func parseScalingTime(value string) scalingTimeType => {
  hour: int(first(split(value, ':')))
  minute: int(last(split(value, ':')))
}

var effectiveDynamicScalingSchedules = map(dynamicScalingSchedules, schedule => {
  name: schedule.name
  daysOfWeek: schedule.daysOfWeek
  rampUpStartTime: parseScalingTime(schedule.rampUpStartTime)
  rampUpLoadBalancingAlgorithm: schedule.?rampUpLoadBalancingAlgorithm ?? 'BreadthFirst'
  rampUpMinimumHostsPct: int(schedule.rampUpMinimumHostsPct)
  rampUpCapacityThresholdPct: int(schedule.rampUpCapacityThresholdPct)
  rampUpMinimumHostPoolSize: int(schedule.rampUpMinimumHostPoolSize)
  rampUpMaximumHostPoolSize: int(schedule.rampUpMaximumHostPoolSize)
  peakStartTime: parseScalingTime(schedule.peakStartTime)
  peakLoadBalancingAlgorithm: schedule.?peakLoadBalancingAlgorithm ?? 'BreadthFirst'
  rampDownStartTime: parseScalingTime(schedule.rampDownStartTime)
  rampDownLoadBalancingAlgorithm: schedule.?rampDownLoadBalancingAlgorithm ?? 'DepthFirst'
  rampDownMinimumHostsPct: int(schedule.rampDownMinimumHostsPct)
  rampDownCapacityThresholdPct: int(schedule.rampDownCapacityThresholdPct)
  rampDownMinimumHostPoolSize: int(schedule.rampDownMinimumHostPoolSize)
  rampDownMaximumHostPoolSize: int(schedule.rampDownMaximumHostPoolSize)
  rampDownForceLogoffUsers: schedule.?rampDownForceLogoffUsers ?? false
  rampDownWaitTimeMinutes: (schedule.?rampDownForceLogoffUsers ?? false)
    ? (empty(schedule.?rampDownWaitTimeMinutes ?? '') ? 30 : int(schedule.rampDownWaitTimeMinutes!))
    : 0
  rampDownNotificationMessage: (schedule.?rampDownForceLogoffUsers ?? false)
    ? (empty(schedule.?rampDownNotificationMessage ?? '') ? 'Save your work and sign out. This session host is being removed by autoscale.' : schedule.rampDownNotificationMessage!)
    : ''
  rampDownStopHostsWhen: schedule.?rampDownStopHostsWhen ?? 'ZeroSessions'
  offPeakStartTime: parseScalingTime(schedule.offPeakStartTime)
  offPeakLoadBalancingAlgorithm: schedule.?offPeakLoadBalancingAlgorithm ?? 'DepthFirst'
})
var invalidDynamicScalingLimits = filter(effectiveDynamicScalingSchedules, schedule => schedule.rampUpMinimumHostPoolSize > schedule.rampUpMaximumHostPoolSize || schedule.rampDownMinimumHostPoolSize > schedule.rampDownMaximumHostPoolSize)
var dynamicScalingLimitsAreValid = !deployDynamicScalingPlan || empty(invalidDynamicScalingLimits)
  ? true
  : fail('Dynamic scaling minimum host-pool sizes cannot exceed their corresponding maximum sizes.')
var dynamicScalingMaximumHostPoolSizes = flatten(map(effectiveDynamicScalingSchedules, schedule => [
  schedule.rampUpMaximumHostPoolSize
  schedule.rampDownMaximumHostPoolSize
]))
var maximumSessionHostCapacity = deployDynamicScalingPlan
  ? max(concat(dynamicScalingMaximumHostPoolSizes, [0]))
  : sessionHostCount
var availabilitySetCapacityIsValid = availability != 'AvailabilitySets'
  ? true
  : !deleteOriginalVm
      ? fail('Availability Sets require deleteOriginalVm to be true so replaced VMs do not permanently consume the single Availability Set capacity.')
      : maximumSessionHostCapacity + updateMaxVmsRemoved <= 200
          ? true
          : fail('Availability Set capacity is limited to 200 VMs. The initial sessionHostCount, or largest dynamic scaling maximum, plus updateMaxVmsRemoved must not exceed 200. For higher capacity, use Availability Zones when supported or select no infrastructure redundancy.')
var deployAvailabilitySet = availability == 'AvailabilitySets' && availabilitySetCapacityIsValid
var invalidDynamicScalingRampDownSettings = filter(effectiveDynamicScalingSchedules, schedule => schedule.rampDownWaitTimeMinutes < 0 || schedule.rampDownWaitTimeMinutes > 120 || schedule.rampDownForceLogoffUsers && empty(schedule.rampDownNotificationMessage))
var dynamicScalingRampDownSettingsAreValid = !deployDynamicScalingPlan || empty(invalidDynamicScalingRampDownSettings)
  ? true
  : fail('Dynamic scaling ramp-down waits must be between 0 and 120 minutes, and force logoff requires a notification message.')
var dynamicScalingScheduleNames = map(effectiveDynamicScalingSchedules, schedule => toLower(schedule.name))
var dynamicScalingScheduleDays = flatten(map(effectiveDynamicScalingSchedules, schedule => schedule.daysOfWeek))
var dynamicScalingSchedulesAreValid = !deployDynamicScalingPlan || !empty(effectiveDynamicScalingSchedules) && length(dynamicScalingScheduleNames) == length(union(dynamicScalingScheduleNames, dynamicScalingScheduleNames)) && length(dynamicScalingScheduleDays) == length(union(dynamicScalingScheduleDays, dynamicScalingScheduleDays))
  ? true
  : fail('Dynamic scaling requires at least one schedule, unique schedule names, and each day assigned to no more than one schedule.')
var availabilityConfigurationIsValid = availability == 'AvailabilityZones'
  ? (!empty(availabilityZones) ? true : fail('Select at least one availability zone when availability is AvailabilityZones.'))
  : (empty(availabilityZones) ? true : fail('Availability Zones and an Availability Set are mutually exclusive. Supply availabilityZones only when availability is AvailabilityZones.'))
var hostPoolPrivateEndpointConfigurationIsValid = hostPoolPrivateLinkPrivateRoutes == 'None' || !empty(avdPrivateEndpointSubnets.avdHostPool)
var workspaceConfigurationIsValid = !empty(effectiveFeedWorkspaceResourceId)
  ? true
  : fail('effectiveFeedWorkspaceResourceId is required. Create or adopt the workspace through the host-pool orchestrator or AVD Shared Services.')
var avdPrivateLinkConfigurationIsValid = workspaceConfigurationIsValid && hostPoolPrivateEndpointConfigurationIsValid
  ? true
  : fail('AVD Private Link requires independent avdHostPool, avdFeed and avdGlobalFeed subnet IDs for the selected routes.')
var fslogixStorageSolution 'AzureFiles' | 'AzureNetAppFiles' = fslogixStorageService
var fslogixDomainCredentialsRequired = contains(identitySolution, 'DomainServices') || fslogixStorageSolution == 'AzureNetAppFiles'
var fslogixFileShareNames = fslogixShareNames(fslogixContainerType)
var effectiveFslogixProfileStorageTier = fslogixStorageSolution != 'AzureNetAppFiles' || (fslogixProfileStorageRedundancy == 'LocallyRedundant' && fslogixProfileStorageBillingModel == 'Legacy' && fslogixOfficeStorageBillingModel == 'Inherit' && fslogixProfileProvisionedIops == 0 && fslogixProfileProvisionedThroughputMiBps == 0 && fslogixOfficeProvisionedIops == 0 && fslogixOfficeProvisionedThroughputMiBps == 0 && fslogixOfficeStorageTier == 'Inherit' && fslogixOfficeStorageRedundancy == 'Inherit' && fslogixOfficeShareSizeInGB == 0)
  ? fslogixProfileStorageTier
  : fail('Azure Files billing, redundancy and performance tuning cannot be used with Azure NetApp Files.')
var effectiveFslogixProfileStorageAccountNamePrefix = fslogixStorageSolution == 'AzureNetAppFiles' && !empty(fslogixProfileStorageAccountNamePrefix)
  ? fail('Profile storage account prefix overrides apply only to Azure Files.')
  : !empty(fslogixProfileStorageAccountNamePrefix) ? fslogixProfileStorageAccountNamePrefix : naming.fslogixProfileStorageAccountNamePrefix
var effectiveFslogixOfficeStorageAccountNamePrefix = fslogixStorageSolution == 'AzureNetAppFiles' && !empty(fslogixOfficeStorageAccountNamePrefix)
  ? fail('Office storage account prefix overrides apply only to Azure Files.')
  : !empty(fslogixOfficeStorageAccountNamePrefix) ? fslogixOfficeStorageAccountNamePrefix : naming.fslogixOfficeStorageAccountNamePrefix
var effectiveFslogixOfficeStorageBillingModel = fslogixOfficeStorageBillingModel == 'Inherit' ? fslogixProfileStorageBillingModel : fslogixOfficeStorageBillingModel == 'ProvisionedV2' ? 'ProvisionedV2' : 'Legacy'
var fslogixOfficeEnabled = contains(fslogixContainerType, 'Office')
var effectiveFslogixOfficeStorageTier = fslogixOfficeStorageTier == 'Inherit' ? effectiveFslogixProfileStorageTier : fslogixOfficeStorageTier
var effectiveFslogixOfficeStorageRedundancy = fslogixOfficeStorageRedundancy == 'Inherit' ? fslogixProfileStorageRedundancy : fslogixOfficeStorageRedundancy
var effectiveFslogixOfficeShareSizeInGB = fslogixOfficeShareSizeInGB == 0 ? fslogixProfileShareSizeInGB : fslogixOfficeShareSizeInGB
var fslogixStorageCount = fslogixShardOptions == 'None' ? 1 : length(fslogixUserGroups)
var deployFslogixStorageCmk = deployFSLogixStorage && fslogixStorageSolution == 'AzureFiles' && contains(fslogixKeyManagementStorage, 'CustomerManaged')
var fslogixShardingConfigurationIsValid = validateObjectSpecificSettings(identitySolution, (deployFSLogixStorage || fslogixConfigureSessionHosts) && fslogixShardOptions == 'ShardOSS') && ((!deployFSLogixStorage && !fslogixConfigureSessionHosts) || fslogixShardOptions == 'None' || !empty(fslogixUserGroups))
  ? true
  : fail('fslogixUserGroups must contain at least one group when sharding is enabled.')
var fslogixCloudCacheShardingIsValid = validateCloudCacheSharding(
  fslogixConfigureSessionHosts,
  fslogixStorageSolution,
  fslogixShardOptions,
  fslogixContainerType,
  fslogixShardOptions == 'ShardOSS' ? map(fslogixUserGroups, group => group.name) : [],
  deployFSLogixStorage ? fslogixStorageCount : length(fslogixExistingLocalProfileStorageAccountResourceIds)
)
var fslogixExistingLocalStorageConfigurationIsValid = !fslogixConfigureSessionHosts || deployFSLogixStorage || fslogixStorageSolution != 'AzureFiles' || length(fslogixExistingLocalProfileStorageAccountResourceIds) == fslogixStorageCount
var fslogixExistingRemoteStorageConfigurationIsValid = !fslogixConfigureSessionHosts || fslogixStorageSolution != 'AzureFiles' || empty(fslogixExistingRemoteProfileStorageAccountResourceIds) || length(fslogixExistingRemoteProfileStorageAccountResourceIds) == fslogixStorageCount
var existingProfileAccountIds = map(concat(fslogixExistingLocalProfileStorageAccountResourceIds, fslogixExistingRemoteProfileStorageAccountResourceIds), id => toLower(id))
var existingOfficeAccountIds = map(concat(fslogixExistingLocalOfficeStorageAccountResourceIds, fslogixExistingRemoteOfficeStorageAccountResourceIds), id => toLower(id))
var existingLocalOfficeCountIsValid = deployFSLogixStorage || length(fslogixExistingLocalOfficeStorageAccountResourceIds) == fslogixStorageCount
var existingRemoteOfficeCountIsValid = length(fslogixExistingRemoteOfficeStorageAccountResourceIds) == length(fslogixExistingRemoteProfileStorageAccountResourceIds)
var existingOfficeAccountsAreDistinct = empty(intersection(existingProfileAccountIds, existingOfficeAccountIds)) && length(union(existingOfficeAccountIds, [])) == length(existingOfficeAccountIds)
var fslogixExistingOfficeStorageConfigurationIsValid = !fslogixConfigureSessionHosts || fslogixStorageSolution != 'AzureFiles'
  ? true
  : fslogixOfficeEnabled
      ? existingLocalOfficeCountIsValid && existingRemoteOfficeCountIsValid && existingOfficeAccountsAreDistinct
      : empty(existingOfficeAccountIds)
var fslogixExistingStorageConfigurationIsValid = fslogixExistingLocalStorageConfigurationIsValid && fslogixExistingRemoteStorageConfigurationIsValid && fslogixExistingOfficeStorageConfigurationIsValid
  ? true
  : fail('Existing FSLogix Azure Files storage requires one Profile account per shard and, when Office is enabled, one distinct Office account per Profile account in matching local/remote shard order. Office arrays must be empty for Profile-only containers.')
var fslogixExistingLocalNetAppConfigurationIsValid = !fslogixConfigureSessionHosts || deployFSLogixStorage || fslogixStorageSolution != 'AzureNetAppFiles' || length(fslogixExistingLocalNetAppVolumeResourceIds) == length(fslogixFileShareNames)
var fslogixExistingRemoteNetAppConfigurationIsValid = !fslogixConfigureSessionHosts || fslogixStorageSolution != 'AzureNetAppFiles' || empty(fslogixExistingRemoteNetAppVolumeResourceIds) || length(fslogixExistingRemoteNetAppVolumeResourceIds) == length(fslogixFileShareNames)
var fslogixExistingNetAppConfigurationIsValid = fslogixExistingLocalNetAppConfigurationIsValid && fslogixExistingRemoteNetAppConfigurationIsValid
  ? true
  : fail('Existing Azure NetApp Files storage must include one volume per FSLogix share, in profile-then-Office order. Remote volumes are optional but must follow the same rule when supplied.')
var fslogixStorageIdentityConfigurationIsValid = !deployFSLogixStorage || fslogixStorageSolution != 'AzureNetAppFiles' || contains(identitySolution, 'DomainServices')
  ? true
  : fail('Azure NetApp Files requires ActiveDirectoryDomainServices or EntraDomainServices.')
var fslogixStorageCmkConfigurationIsValid = !deployFslogixStorageCmk || !empty(existingSharedEncryptionKeyVaultResourceId) || createKeyVault
  ? true
  : fail('fslogixEncryptionKeyVaultResourceId is required when Azure Files uses customer-managed keys.')
var diskEncryptionSetConfigurationIsValid = !deployDiskEncryptionSet || (empty(diskEncryptionSetResourceId) && (!empty(existingSharedEncryptionKeyVaultResourceId) || createKeyVault))
  ? true
  : fail('When deployDiskEncryptionSet is true, encryptionKeyVaultResourceId is required and diskEncryptionSetResourceId must be empty.')
var effectiveDiskEncryptionSetName = contains(keyManagementDisks, 'PlatformManagedAndCustomerManaged')
  ? naming.diskEncryptionSetNamePlatformAndCustomerManaged
  : naming.diskEncryptionSetNameCustomerManaged
var effectiveDiskEncryptionSetResourceId = deployDiskEncryptionSet
  ? virtualMachinesDiskCmk!.outputs.diskEncryptionSetResourceId
  : diskEncryptionSetResourceId

var hostPoolResourceId = '/subscriptions/${subscription().subscriptionId}/resourceGroups/${naming.resourceGroupControlPlane}/providers/Microsoft.DesktopVirtualization/hostPools/${naming.hostPoolName}'
var parentResourceTag = { 'cm-resource-parent': hostPoolResourceId }
var hostPoolCustomTags = union(
  {
    hostsResourceGroupId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${naming.resourceGroupHosts}'
    hostPoolManagementType: 'Automated'
    hpIdentifier: hpBaseName
    hpNamingConvention: string({
      components: namingConvention.?components ?? ['resourceType', 'workload', 'purpose', 'location']
      delimiter: namingConvention.?delimiter ?? '-'
      workload: !empty(namingConvention.?workload ?? '') ? namingConvention.?workload ?? 'avd' : 'avd'
      vmsLocationAbbreviation: naming.vmLocationAbbreviation
    })
  },
  deployFSLogixStorage
    ? { storageResourceGroupId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${naming.resourceGroupStorage}' }
    : {}
)

module controlPlaneResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (createFeedWorkspace) {
  params: {
    name: naming.resourceGroupControlPlane
    location: controlPlaneLocation
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module sharedOperationsResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deploySharedOperationsResourceGroup) {
  params: {
    name: naming.sharedResourceGroupOperations
    location: location
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module sharedMonitoringResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deploySharedMonitoring) {
  params: {
    name: naming.sharedResourceGroupMonitoring
    location: location
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module sessionHostResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = {
  params: {
    name: naming.resourceGroupHosts
    location: commercialCloudIsValid ? location : location
    tags: union(tags[?'Microsoft.Resources/resourceGroups'] ?? {}, parentResourceTag)
  }
}

module availabilitySet 'modules/availabilitySet.bicep' = if (deployAvailabilitySet) {
  params: {
    resourceGroupName: naming.resourceGroupHosts
    nameConvention: naming.availabilitySetNameConv
    location: location
    tags: union(parentResourceTag, tags[?'Microsoft.Compute/availabilitySets'] ?? {})
  }
  dependsOn: [sessionHostResourceGroup]
}

module storageResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deployFSLogixStorage) {
  params: {
    name: naming.resourceGroupStorage
    location: location
    tags: union(tags[?'Microsoft.Resources/resourceGroups'] ?? {}, parentResourceTag)
  }
}

module deploymentResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = {
  params: {
    name: naming.resourceGroupDeployment
    location: location
    tags: union(tags[?'Microsoft.Resources/resourceGroups'] ?? {}, parentResourceTag)
  }
}

// Start subscription-level AVD service-principal RBAC early so it can propagate while the
// control plane, storage, policy, and session-host configuration are prepared.
module avdServicePrincipalRbac '../shared/modules/orchestration/avdServicePrincipalRbac.bicep' = if (deployDynamicScalingPlan || startVMOnConnect) {
  params: {
    avdServicePrincipalObjectId: avdServicePrincipalIsValid ? avdServicePrincipalObjectId : avdServicePrincipalObjectId
    scalingMethod: deployDynamicScalingPlan ? 'CreateDeletePowerManage' : 'None'
    startVMOnConnect: startVMOnConnect
  }
}

module virtualMachinesDiskCmk '../shared/modules/orchestration/customerManagedKeys/diskCmk.bicep' = if (deployDiskEncryptionSet) {
  params: {
    resourceGroupName: naming.resourceGroupHosts
    keyVaultResourceId: diskEncryptionSetConfigurationIsValid ? effectiveDiskEncryptionKeyVaultResourceId : effectiveDiskEncryptionKeyVaultResourceId
    keyManagementType: keyManagementDisks
    keyExpirationInDays: 180
    location: location
    tags: tags
    parentResourceId: hostPoolResourceId
    keyName: naming.encryptionKeyNameVMs
    diskEncryptionSetName: effectiveDiskEncryptionSetName
  }
  dependsOn: [sessionHostResourceGroup]
}

module deploymentHelper '../shared/modules/orchestration/deploymentHelper/deploy.bicep' = {
  params: {
    confidentialVMOSDiskEncryption: false
    deploymentVmSize: deploymentVirtualMachineSize
    desktopFriendlyName: desktopFriendlyName
    diskEncryptionSetResourceId: effectiveDiskEncryptionSetResourceId
    #disable-next-line BCP422
    domainJoinUserPassword: fslogixDomainCredentialsRequired
      ? credentialsKeyVault.getSecret(last(split(effectiveDomainJoinPasswordSecretUri, '/'))!)
      : ''
    #disable-next-line BCP422
    domainJoinUserPrincipalName: fslogixDomainCredentialsRequired
      ? credentialsKeyVault.getSecret(last(split(effectiveDomainJoinUsernameSecretUri, '/'))!)
      : ''
    domainName: domainName
    domainJoinDeploymentVirtualMachine: deploymentVmDomainJoinIsValid && (domainJoinDeploymentVirtualMachine || (deployFSLogixStorage && fslogixStorageSolution == 'AzureNetAppFiles'))
    encryptionAtHost: true
    fslogix: deployFSLogixStorage
    fslogixAppUpdateUserAssignedIdentityResourceId: fslogixAppUpdateUserAssignedIdentityResourceId
    hostPoolName: naming.hostPoolName
    identitySolution: identitySolution
    keyManagementDisks: 'PlatformManaged'
    keyManagementStorageAccounts: fslogixKeyManagementStorage
    location: location
    ouPath: organizationalUnitPath
    resourceGroupControlPlane: naming.resourceGroupControlPlane
    resourceGroupDeployment: naming.resourceGroupDeployment
    resourceGroupHosts: naming.resourceGroupHosts
    resourceGroupSecurity: naming.resourceGroupHosts
    resourceGroupStorage: naming.resourceGroupStorage
    tags: tags
    userAssignedIdentityNameConv: naming.userAssignedIdentityNameConv
    virtualMachineName: naming.depVirtualMachineName
    virtualMachineNICName: naming.depVirtualMachineNicName
    virtualMachineDiskName: naming.depVirtualMachineDiskName
    virtualMachineSubnetResourceId: virtualMachineSubnetResourceId
    virtualMachineAdminUserName: credentialsKeyVault.getSecret(helperVmUsernameSecretName)
    virtualMachineAdminPassword: credentialsKeyVault.getSecret(helperVmPasswordSecretName)
    manageHostResourcePermissions: false
  }
  dependsOn: [
    deploymentResourceGroup
    storageResourceGroup
    controlPlaneResourceGroup
  ]
}

module controlPlane 'modules/controlPlane.bicep' = {
  params: {
    resourceGroupName: naming.resourceGroupControlPlane
    location: controlPlaneLocation
    hostPoolName: naming.hostPoolName
    applicationGroupName: naming.desktopApplicationGroupName
    existingFeedWorkspaceResourceId: effectiveFeedWorkspaceResourceId
    desktopFriendlyName: desktopFriendlyName
    deploymentVirtualMachineName: deploymentHelper.outputs.virtualMachineName
    deploymentUserAssignedIdentityClientId: deploymentHelper.outputs.deploymentUserAssignedIdentityClientId
    deploymentResourceGroupName: naming.resourceGroupDeployment
    deploymentLocation: location
    appGroupSecurityGroupIds: appGroupSecurityGroupIds
    maxSessionLimit: hostPoolMaxSessionLimit
    loadBalancerType: loadBalancerType
    customRdpProperty: hostPoolRDPProperties
    validationEnvironment: hostPoolValidationEnvironment
    startVMOnConnect: startVMOnConnect
    sessionHostResourceGroupName: naming.resourceGroupHosts
    subnetResourceId: virtualMachineSubnetResourceId
    customImageResourceId: customImageResourceId
    sessionHostVmApplications: sessionHostVmApplications
    credentialsKeyVaultResourceId: effectiveCredentialsKeyVaultResourceId
    diskEncryptionSetResourceId: effectiveDiskEncryptionSetResourceId
    avdServicePrincipalObjectId: deployDynamicScalingPlan ? avdServicePrincipalObjectId : ''
    sessionHostConfigurationProperties: {
      // Ascending order keeps the stored value consistent with portal edits, which submit zones numerically.
      availabilityZones: availabilityConfigurationIsValid && availability == 'AvailabilityZones'
        ? sort(availabilityZones, (a, b) => a < b)
        : null
      diskInfo: {
        managedDisk: {
          type: diskSku
        }
        diffDiskSettings: useEphemeralOsDisk
          ? {
              option: 'Local'
              // Compute SKU capabilities call this placement ResourceDisk, but the AVD API enum is TempDisk.
              placement: any(ephemeralOsDiskPlacement)
            }
          : null
      }
      domainInfo: {
        joinType: domainJoinRequired ? 'ActiveDirectory' : 'AzureActiveDirectory'
        activeDirectoryInfo: domainJoinRequired
          ? {
              domainCredentials: {
                usernameKeyVaultSecretUri: domainConfigurationIsValid ? effectiveDomainJoinUsernameSecretUri : effectiveDomainJoinUsernameSecretUri
                passwordKeyVaultSecretUri: effectiveDomainJoinPasswordSecretUri
              }
              domainName: domainName
              ouPath: organizationalUnitPath
            }
          : null
        azureActiveDirectoryInfo: !domainJoinRequired && intuneEnrollment
          ? {
              mdmProviderGuid: '0000000a-0000-0000-c000-000000000000'
            }
          : null
      }
      imageInfo: !empty(customImageResourceId)
        ? {
            type: 'Custom'
            customInfo: {
              resourceId: customImageResourceId
            }
          }
        : {
            type: 'Marketplace'
            marketplaceInfo: {
              publisher: imagePublisher
              offer: imageOffer
              sku: imageSku
              exactVersion: marketplaceImageConfigurationIsValid ? imageVersion : imageVersion
            }
          }
      networkInfo: {
        subnetId: virtualMachineSubnetResourceId
      }
      securityInfo: {
        type: securityType
        secureBootEnabled: secureBootEnabled
        vTpmEnabled: vTpmEnabled
      }
      vmAdminCredentials: {
        usernameKeyVaultSecretUri: effectiveVmAdministratorUsernameSecretUri
        passwordKeyVaultSecretUri: effectiveVmAdministratorPasswordSecretUri
      }
      vmLocation: location
      vmNamePrefix: virtualMachineNamePrefix
      vmResourceGroup: naming.resourceGroupHosts
      vmSizeId: virtualMachineSize
      vmTags: union(
        tags[?'Microsoft.Compute/virtualMachines'] ?? {},
        {
          'cm-resource-parent': resourceId(
            subscription().subscriptionId,
            naming.resourceGroupControlPlane,
            'Microsoft.DesktopVirtualization/hostPools',
            naming.hostPoolName
          )
        }
      )
    }
    sessionHostManagementPrepareProperties: {
      failedSessionHostCleanupPolicy: failedSessionHostCleanupPolicy
      scheduledDateTimeZone: virtualMachinesTimeZone
      update: {
        deleteOriginalVm: deleteOriginalVm
        logOffDelayMinutes: updateLogOffDelayMinutes
        logOffMessage: updateLogOffMessage
        maxVmsRemoved: updateMaxVmsRemoved
      }
    }
    deployDynamicScalingPlan: deployDynamicScalingPlan
    scalingPlanName: naming.scalingPlanName
    scalingPlanTimeZone: avdServicePrincipalIsValid && dynamicScalingLimitsAreValid && dynamicScalingRampDownSettingsAreValid && dynamicScalingSchedulesAreValid
      ? scalingPlanTimeZone
      : scalingPlanTimeZone
    scalingPlanExclusionTag: scalingPlanExclusionTag
    dynamicScalingSchedules: effectiveDynamicScalingSchedules
    hostPoolCustomTags: hostPoolCustomTags
    avdPrivateLinkPrivateRoutes: avdPrivateLinkConfigurationIsValid ? hostPoolPrivateLinkPrivateRoutes : hostPoolPrivateLinkPrivateRoutes
    hostPoolPrivateEndpointSubnetResourceId: avdPrivateEndpointSubnets.avdHostPool
    avdPrivateDnsZoneResourceId: avdPrivateDnsZoneResourceId
    hostPoolPublicNetworkAccess: hostPoolPublicNetworkAccess
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    tags: tags
  }
  dependsOn: [
    avdServicePrincipalRbac
    controlPlaneResourceGroup
  ]
}

module fslogixStorageCmk '../shared/modules/orchestration/customerManagedKeys/storageCmk.bicep' = if (deployFslogixStorageCmk && fslogixStorageCmkConfigurationIsValid) {
  params: {
    resourceGroupName: naming.resourceGroupStorage
    keyVaultResourceId: effectiveFSLogixEncryptionKeyVaultResourceId
    keyManagementType: contains(fslogixKeyManagementStorage, 'HSM') ? 'CustomerManagedHSM' : 'CustomerManaged'
    keyExpirationInDays: fslogixKeyExpirationInDays
    location: location
    tags: tags
    parentResourceId: hostPoolResourceId
    storageKeyNames: concat(
      map(range(0, fslogixStorageCount), i => replace(naming.encryptionKeyNameFSLogixProfile, '##', padLeft(i + fslogixStorageIndex, 2, '0'))),
      fslogixOfficeEnabled ? map(range(0, fslogixStorageCount), i => replace(naming.encryptionKeyNameFSLogixOffice, '##', padLeft(i + fslogixStorageIndex, 2, '0'))) : []
    )
    identityName: replace(naming.userAssignedIdentityNameConv, 'TOKEN', 'storage${naming.delimiter}cmk')
  }
  dependsOn: [storageResourceGroup]
}

module fslogixStorage '../shared/modules/orchestration/fslogix/fslogix.bicep' = if (deployFSLogixStorage) {
  params: {
    activeDirectoryConnection: fslogixStorageIdentityConfigurationIsValid ? existingSharedActiveDirectoryConnection : existingSharedActiveDirectoryConnection
    createNetAppAccount: true
    createNetAppCapacityPool: true
    appUpdateUserAssignedIdentityResourceId: fslogixAppUpdateUserAssignedIdentityResourceId
    filePrivateDnsZoneResourceId: filePrivateDnsZoneResourceId
    deploymentUserAssignedIdentityClientId: deploymentHelper.outputs.deploymentUserAssignedIdentityClientId
    deploymentVirtualMachineName: deploymentHelper.outputs.virtualMachineName
    #disable-next-line BCP422
    domainJoinUserPassword: fslogixDomainCredentialsRequired
      ? credentialsKeyVault.getSecret(last(split(effectiveDomainJoinPasswordSecretUri, '/'))!)
      : ''
    #disable-next-line BCP422
    domainJoinUserPrincipalName: fslogixDomainCredentialsRequired
      ? credentialsKeyVault.getSecret(last(split(effectiveDomainJoinUsernameSecretUri, '/'))!)
      : ''
    domainName: domainName
    encryptionKeyVaultUri: deployFslogixStorageCmk
      ? 'https://${last(split(effectiveFSLogixEncryptionKeyVaultResourceId, '/'))}${environment().suffixes.keyvaultDns}/'
      : ''
    encryptionUserAssignedIdentityResourceId: deployFslogixStorageCmk
      ? fslogixStorageCmk!.outputs.storageEncryptionIdentityResourceId
      : ''
    fslogixAdminGroups: fslogixAdminGroups
    fslogixProfileEncryptionKeyNameConv: naming.encryptionKeyNameFSLogixProfile
    officeEncryptionKeyNameConv: naming.encryptionKeyNameFSLogixOffice
    fslogixContainerType: fslogixContainerType
    fslogixShardOptions: fslogixShardingConfigurationIsValid ? fslogixShardOptions : fslogixShardOptions
    fslogixSoftDeleteRetentionDays: fslogixSoftDeleteRetentionDays
    profileStorageRedundancy: fslogixProfileStorageRedundancy
    fslogixUserGroups: fslogixUserGroups
    recoveryServicesVaultResourceId: effectiveFilesBackupVaultResourceId
    fileSharePolicyName: effectiveFilesBackupPolicyName
    hostPoolResourceId: controlPlane.outputs.hostPoolResourceId
    identitySolution: identitySolution
    keyManagementStorageAccounts: fslogixKeyManagementStorage
    location: location
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    netAppAccountName: naming.netAppAccountName
    netAppCapacityPoolName: naming.netAppCapacityPoolName
    netAppVolumesSubnetResourceId: netAppVolumesSubnetResourceId
    ouPath: empty(fslogixOUPath) ? organizationalUnitPath : fslogixOUPath
    storagePublicNetworkAccess: storagePublicNetworkAccess
    storagePermittedIPs: storagePermittedIPs
    storageServiceEndpointSubnetResourceIds: storageServiceEndpointSubnetResourceIds
    storagePrivateEndpoint: storagePrivateEndpoint
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    storagePrivateEndpointSubnetResourceId: fslogixPrivateEndpointSubnet
    resourceGroupDeployment: naming.resourceGroupDeployment
    resourceGroupStorage: naming.resourceGroupStorage
    profileShareSizeInGB: fslogixProfileShareSizeInGB
    profileStorageBillingModel: fslogixProfileStorageBillingModel
    officeStorageBillingModel: effectiveFslogixOfficeStorageBillingModel
    profileProvisionedIops: fslogixProfileProvisionedIops
    profileProvisionedThroughputMiBps: fslogixProfileProvisionedThroughputMiBps
    officeProvisionedIops: fslogixOfficeProvisionedIops
    officeProvisionedThroughputMiBps: fslogixOfficeProvisionedThroughputMiBps
    officeShareSizeInGB: effectiveFslogixOfficeShareSizeInGB
    smbServerLocation: naming.vmsLocAbbr
    profileStorageAccountNamePrefix: effectiveFslogixProfileStorageAccountNamePrefix
    officeStorageAccountNamePrefix: effectiveFslogixOfficeStorageAccountNamePrefix
    storageCount: fslogixStorageCount
    storageIndex: fslogixStorageIndex
    profileStorageTier: effectiveFslogixProfileStorageTier
    officeStorageTier: effectiveFslogixOfficeStorageTier
    netAppServiceLevel: fslogixNetAppServiceLevel
    officeStorageRedundancy: effectiveFslogixOfficeStorageRedundancy
    storageSolution: fslogixStorageSolution
    tags: tags
  }
  dependsOn: [storageResourceGroup]
}

module existingNetAppVolumeFqdns '../shared/modules/orchestration/fslogix/modules/getNetAppVolumeSmbServerFqdns.bicep' = if (fslogixConfigureSessionHosts && ((!deployFSLogixStorage && !empty(fslogixExistingLocalNetAppVolumeResourceIds)) || !empty(fslogixExistingRemoteNetAppVolumeResourceIds))) {
  params: {
    localNetAppVolumeResourceIds: fslogixExistingLocalNetAppVolumeResourceIds
    remoteNetAppVolumeResourceIds: fslogixExistingRemoteNetAppVolumeResourceIds
    fslogixContainerType: fslogixContainerType
  }
}

var existingFslogixConfiguration = {
  identitySolution: identitySolution
  storageService: fslogixStorageSolution
  containerType: fslogixContainerType
  localProfileStorageAccountResourceIds: fslogixExistingLocalProfileStorageAccountResourceIds
  remoteProfileStorageAccountResourceIds: fslogixExistingRemoteProfileStorageAccountResourceIds
  localOfficeStorageAccountResourceIds: fslogixExistingLocalOfficeStorageAccountResourceIds
  remoteOfficeStorageAccountResourceIds: fslogixExistingRemoteOfficeStorageAccountResourceIds
  localNetAppServerFqdns: empty(fslogixExistingLocalNetAppVolumeResourceIds) ? [] : existingNetAppVolumeFqdns!.outputs.localNetAppVolumeSmbServerFqdns
  remoteNetAppServerFqdns: empty(fslogixExistingRemoteNetAppVolumeResourceIds) ? [] : existingNetAppVolumeFqdns!.outputs.remoteNetAppVolumeSmbServerFqdns
  objectSpecificSettingsGroups: fslogixShardOptions == 'ShardOSS' ? map(fslogixUserGroups, group => group.name) : []
  profileSizeInMBs: fslogixProfileSizeInMBs
}

var deployedFslogixConfiguration = {
  identitySolution: identitySolution
  storageService: fslogixStorageSolution
  containerType: fslogixContainerType
  localProfileStorageAccountResourceIds: fslogixStorage!.outputs.profileStorageAccountResourceIds
  remoteProfileStorageAccountResourceIds: fslogixExistingRemoteProfileStorageAccountResourceIds
  localOfficeStorageAccountResourceIds: fslogixStorage!.outputs.officeStorageAccountResourceIds
  remoteOfficeStorageAccountResourceIds: fslogixExistingRemoteOfficeStorageAccountResourceIds
  localNetAppServerFqdns: fslogixStorage!.outputs.netAppServerFqdns
  remoteNetAppServerFqdns: empty(fslogixExistingRemoteNetAppVolumeResourceIds) ? [] : existingNetAppVolumeFqdns!.outputs.remoteNetAppVolumeSmbServerFqdns
  objectSpecificSettingsGroups: fslogixShardOptions == 'ShardOSS' ? map(fslogixUserGroups, group => group.name) : []
  profileSizeInMBs: fslogixProfileSizeInMBs
}

module sessionHostPolicy 'policy/main.bicep' = {
  params: {
    location: location
    sessionHostResourceGroupName: naming.resourceGroupHosts
    hostPoolResourceId: controlPlane.outputs.hostPoolResourceId
    policyIdentityName: naming.policyRemediationIdentityName
    diskEncryptionSetResourceId: effectiveDiskEncryptionSetResourceId
    availabilitySetResourceId: deployAvailabilitySet ? availabilitySet!.outputs.resourceId : ''
    disableManagedDiskPublicNetworkAccess: disableManagedDiskPublicNetworkAccess
    enableMonitoring: monitoringConfigurationIsValid && monitoringIdentityConfigurationIsValid
      ? enableMonitoring
      : enableMonitoring
    dataCollectionRuleResourceId: effectiveDataCollectionRuleResourceId
    dataCollectionEndpointResourceId: effectiveDataCollectionEndpointResourceId
    integrityMonitoring: integrityMonitoring
    encryptionAtHost: encryptionAtHost
    diskSizeGB: diskSizeGB
    enableAcceleratedNetworking: enableAcceleratedNetworking
    virtualMachinesTimeZone: virtualMachinesTimeZone
    configureFSLogix: fslogixShardingConfigurationIsValid && fslogixCloudCacheShardingIsValid && fslogixExistingStorageConfigurationIsValid && fslogixExistingNetAppConfigurationIsValid
      ? fslogixConfigureSessionHosts
      : fslogixConfigureSessionHosts
    enableCloudKerberosTicketRetrieval: enableCloudKerberosTicketRetrieval
    fslogixConfiguration: deployFSLogixStorage ? deployedFslogixConfiguration : existingFslogixConfiguration
    artifactsContainerUri: artifactsContainerUri
    artifactsUserAssignedIdentityResourceId: artifactsUserAssignedIdentityResourceId
    sessionHostCustomizations: sessionHostCustomizations
    sessionHostVmApplications: sessionHostVmApplications
    tags: tags
  }
  dependsOn: [sessionHostResourceGroup]
}

module policyPropagationWait 'modules/waitForPolicyPropagation.bicep' = {
  params: {
    resourceGroupName: naming.resourceGroupDeployment
    virtualMachineName: deploymentHelper.outputs.virtualMachineName
    location: location
  }
  dependsOn: [sessionHostPolicy]
}

module finalSessionHostManagement 'modules/sessionHostManagement.bicep' = if (!deployDynamicScalingPlan) {
  params: {
    resourceGroupName: naming.resourceGroupControlPlane
    hostPoolName: naming.hostPoolName
    properties: {
      failedSessionHostCleanupPolicy: failedSessionHostCleanupPolicy
      provisioning: {
        instanceCount: sessionHostCount
        canaryPolicy: 'Auto'
        setDrainMode: false
      }
      scheduledDateTimeZone: virtualMachinesTimeZone
      update: {
        deleteOriginalVm: deleteOriginalVm
        logOffDelayMinutes: updateLogOffDelayMinutes
        logOffMessage: updateLogOffMessage
        maxVmsRemoved: updateMaxVmsRemoved
      }
    }
  }
  dependsOn: [
    controlPlane
    policyPropagationWait
  ]
}

module activateDynamicScalingPlan 'modules/activateDynamicScalingPlan.bicep' = if (deployDynamicScalingPlan) {
  params: {
    resourceGroupName: naming.resourceGroupControlPlane
    scalingPlanName: naming.scalingPlanName
    location: controlPlaneLocation
    tags: tags[?'Microsoft.DesktopVirtualization/scalingPlans'] ?? {}
    scalingPlanTimeZone: scalingPlanTimeZone
    scalingPlanExclusionTag: scalingPlanExclusionTag
    hostPoolResourceId: controlPlane.outputs.hostPoolResourceId
  }
  dependsOn: [
    policyPropagationWait
  ]
}

module cleanupDeploymentHelper '../shared/modules/orchestration/deploymentHelper/cleanup.bicep' = {
  params: {
    location: location
    resourceGroupDeployment: naming.resourceGroupDeployment
    resourceGroupHosts: naming.resourceGroupHosts
    userAssignedIdentityClientId: deploymentHelper.outputs.deploymentUserAssignedIdentityClientId
    deploymentVirtualMachineName: deploymentHelper.outputs.virtualMachineName
    roleAssignmentIds: deploymentHelper.outputs.deploymentUserAssignedIdentityRoleAssignmentIds
    virtualMachineNames: []
    removeHostRunCommands: false
  }
  dependsOn: [policyPropagationWait]
}

output hostPoolResourceId string = controlPlane.outputs.hostPoolResourceId
output workspaceResourceId string = controlPlane.outputs.workspaceResourceId
output applicationGroupResourceId string = controlPlane.outputs.applicationGroupResourceId
output sessionHostConfigurationResourceId string = controlPlane.outputs.sessionHostConfigurationResourceId
output sessionHostManagementResourceId string = deployDynamicScalingPlan
  ? controlPlane.outputs.sessionHostManagementPrepareResourceId
  : finalSessionHostManagement!.outputs.resourceId
output sessionHostResourceGroupId string = sessionHostResourceGroup.outputs.resourceId
output fslogixLocalProfileStorageAccountResourceIds array = deployFSLogixStorage ? fslogixStorage!.outputs.profileStorageAccountResourceIds : fslogixExistingLocalProfileStorageAccountResourceIds
output fslogixLocalOfficeStorageAccountResourceIds array = deployFSLogixStorage ? fslogixStorage!.outputs.officeStorageAccountResourceIds : fslogixExistingLocalOfficeStorageAccountResourceIds
output fslogixRemoteProfileStorageAccountResourceIds array = fslogixExistingRemoteProfileStorageAccountResourceIds
output fslogixRemoteOfficeStorageAccountResourceIds array = fslogixExistingRemoteOfficeStorageAccountResourceIds
output policyIdentityResourceId string = sessionHostPolicy.outputs.policyIdentityResourceId
output scalingPlanResourceId string = controlPlane.outputs.scalingPlanResourceId
output hostPoolPrivateEndpointResourceId string = controlPlane.outputs.hostPoolPrivateEndpointResourceId
output workspaceFeedPrivateEndpointResourceId string = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.workspaceFeedPrivateEndpointResourceId
  : ''
output globalFeedWorkspaceResourceId string = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.globalWorkspaceResourceId
  : existingGlobalFeedResourceId
output globalFeedPrivateEndpointResourceId string = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.globalFeedPrivateEndpointResourceId
  : ''
