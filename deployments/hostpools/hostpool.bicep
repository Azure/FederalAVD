targetScope = 'subscription'

import { requireSubnetResourceId } from '../shared/modules/orchestration/networking/scenarios.bicep'
import { servicePublicNetworkAccessMode } from '../shared/modules/orchestration/networking/functions.bicep'
import { artifactCustomizationType } from '../shared/modules/orchestration/customizations/types.bicep'
import { entraGroupType } from '../shared/modules/resourceModules/types/identityTypes.bicep'
import { scalingDayType } from '../shared/modules/resourceModules/desktopVirtualization/scalingPlans/types.bicep'
import { hostPoolNames, namingConventionConfig } from '../shared/modules/orchestration/naming/naming.bicep'
import { resolveKeyVaultDeployment, selectKeyVaultResourceId } from '../shared/modules/orchestration/keyVaults/keyVaults.bicep'
import { escapeArmArrayTag, fslogixShareNames, validateCloudCacheSharding, validateObjectSpecificSettings } from '../shared/modules/orchestration/fslogix/fslogix.bicep'

// Deploys an Azure Virtual Desktop host pool including the AVD control plane (host pool, workspace, application groups),
// session host VMs, FSLogix storage, monitoring, private networking, and optional Customer Managed Key encryption.
// Subscription-scoped; creates and manages multiple resource groups for compute, storage, and operations resources.

type pooledScalingScheduleInputType = {
  name: string
  daysOfWeek: scalingDayType[]
  rampUpStartTime: string
  rampUpLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
  rampUpMinimumHostsPct: string
  rampUpCapacityThresholdPct: string
  peakStartTime: string
  peakLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
  rampDownStartTime: string
  rampDownLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
  rampDownMinimumHostsPct: string
  rampDownCapacityThresholdPct: string
  rampDownForceLogoffUsers: bool?
  rampDownWaitTimeMinutes: string?
  rampDownNotificationMessage: string?
  rampDownStopHostsWhen: ('ZeroSessions' | 'ZeroActiveSessions')?
  offPeakStartTime: string
  offPeakLoadBalancingAlgorithm: ('BreadthFirst' | 'DepthFirst')?
}

type personalScalingScheduleInputType = {
  name: string
  daysOfWeek: scalingDayType[]
  rampUpStartTime: string
  rampUpAutoStartHosts: 'None' | 'WithAssignedUser' | 'All'
  rampUpStartVMOnConnect: 'Enable' | 'Disable'
  rampUpMinutesToWaitOnDisconnect: string
  rampUpActionOnDisconnect: 'None' | 'Deallocate' | 'Hibernate'
  rampUpMinutesToWaitOnLogoff: string
  rampUpActionOnLogoff: 'None' | 'Deallocate' | 'Hibernate'
  peakStartTime: string
  peakStartVMOnConnect: 'Enable' | 'Disable'
  peakMinutesToWaitOnDisconnect: string
  peakActionOnDisconnect: 'None' | 'Deallocate' | 'Hibernate'
  peakMinutesToWaitOnLogoff: string
  peakActionOnLogoff: 'None' | 'Deallocate' | 'Hibernate'
  rampDownStartTime: string
  rampDownStartVMOnConnect: 'Enable' | 'Disable'
  rampDownMinutesToWaitOnDisconnect: string
  rampDownActionOnDisconnect: 'None' | 'Deallocate' | 'Hibernate'
  rampDownMinutesToWaitOnLogoff: string
  rampDownActionOnLogoff: 'None' | 'Deallocate' | 'Hibernate'
  offPeakStartTime: string
  offPeakStartVMOnConnect: 'Enable' | 'Disable'
  offPeakMinutesToWaitOnDisconnect: string
  offPeakActionOnDisconnect: 'None' | 'Deallocate' | 'Hibernate'
  offPeakMinutesToWaitOnLogoff: string
  offPeakActionOnLogoff: 'None' | 'Deallocate' | 'Hibernate'
}

// Basics

@maxLength(16)
@description('Host-pool naming identifier; maximum 16 characters.')
param identifier string

@description('Deprecated; include the index in identifier.')
#disable-next-line no-unused-params
param index int = -1

// Optional. Naming convention controlling how all resources in this deployment are named.
// The default value produces names aligned with the Cloud Adoption Framework (CAF) naming convention:
// resourceType-workload-purpose-location.
// Note: purpose is a FederalAVD addition with no direct CAF equivalent — it provides per-resource
// uniqueness within a deployment.
// All properties are optional when using the default convention; override only what needs to change.
// Key properties:
//   components               — ordered array of name components, e.g. ["resourceType","workload","purpose","location"]
//   delimiter                — character inserted between components, e.g. "-"
//   workload                 — solution identifier inserted into names, e.g. "avd"
//   environment              — optional environment token, e.g. "prod"
//   freeform1                — static text slot before the workload
//   freeform2                — static text slot after the environment
//   vmsLocationAbbreviation  — override for the auto-resolved VMs region abbreviation
//   cpLocationAbbreviation   — override for the auto-resolved control plane region abbreviation
//   fslogixProfileStoragePrefix              — custom prefix for FSLogix storage accounts (max 13 lowercase alphanumeric)
//   virtualMachineNameConvOverride    — optional SHNAME pattern for VMs (default "SHNAME")
//   virtualMachineDiskNameConvOverride  — optional SHNAME pattern for VM OS disks (default "SHNAME-osdisk")
//   virtualMachineNicNameConvOverride   — optional SHNAME pattern for VM NICs (default "SHNAME-nic")
// Resource type abbreviations are provided separately via namingResourceTypeCodes.
// Produced automatically by the Portal UI; when deploying via ARM/Bicep CLI, omit to accept the
// defaults.
@description('Naming overrides; omitted properties retain defaults. Include purpose for uniqueness.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Optional. Complete name override for the new combined Premium AVD vault.')
@maxLength(24)
param keyVaultNameOverride string = ''

// Optional. Resource type abbreviation overrides. Any key present here overrides the corresponding
// default from deployments/shared/data/resourceAbbreviations.json. Omit any key to keep the standard
// abbreviation.
// Produced automatically by the Portal UI from the abbreviation fields on the Tags and Naming step.
// CLI deployments: pass only the keys you want to change, e.g. { virtualMachines: "win" }.
// Standard Cloud Adoption Framework defaults:
//   resourceGroups: "rg"          hostPools: "vdpool"         desktopApplicationGroups: "vddag"
//   workspaces: "vdws"            scalingPlans: "vdscaling"   virtualMachines: "vm"
//   osdisks: "disk"               diskEncryptionSets: "des"   diskAccesses: "da"
//   availabilitySets: "as"        storageAccounts: "sa"       netAppAccounts: "naa"
//   netAppCapacityPools: "nacp"   keyVaults: "kv"             userAssignedIdentities: "uai"
//   privateEndpoints: "pe"        networkInterfaces: "nic"    logAnalyticsWorkspaces: "law"
//   dataCollectionEndpoints: "dce"  recoveryServicesVaults: "rsv"
@description('Resource-type abbreviation overrides; unspecified keys retain shared defaults.')
param namingResourceTypeCodes object = {}

// Identity

@allowed([
  'ActiveDirectoryDomainServices' // User accounts are sourced from and Session Hosts are joined to same Active Directory domain.
  'EntraDomainServices' // User accounts are sourced from either Azure Active Directory or Active Directory Domain Services and Session Hosts are joined to Azure Active Directory Domain Services.
  'EntraKerberos-Hybrid' // User accounts are sourced from Active Directory and Session Hosts are joined to Entra Id.
  'EntraKerberos-CloudOnly' // User accounts and session hosts are in Entra ID only. FSLogix uses Entra Kerberos for authentication. Supported in Azure Public only.
  'EntraId' // User accounts and Session Hosts are located in Azure Active Directory Only (Cloud Only Scenario) 
])
@description('Identity and domain-join solution for session hosts and FSLogix.')
param identitySolution string

@description('Entra joined hosts only. Role assigned to the desktop groups on the hosts resource group so users can sign in.')
@allowed(['VirtualMachineUserLogin', 'CreateCustomRole', 'ExistingCustomRole'])
param sessionHostLoginRole string = 'VirtualMachineUserLogin'

@description('ExistingCustomRole only. Custom role definition GUID or resource ID.')
param existingSessionHostLoginRoleId string = ''

@description('Allow Entra-joined session hosts to retrieve Microsoft Entra Kerberos TGTs at logon, independently of FSLogix storage authentication.')
param enableCloudKerberosTicketRetrieval bool = false

@description('Determines if Entra Joined Virtual Machines automatically enroll in intune.')
param intuneEnrollment bool = false

@secure()
@description('Conditional. Local administrator password for the AVD session hosts')
param virtualMachineAdminPassword string = ''

@secure()
@description('Conditional. The Local Administrator Username for the Session Hosts')
param virtualMachineAdminUserName string = ''

@secure()
@description('Domain-join password; required for DomainServices identity solutions.')
param domainJoinUserPassword string = ''

@secure()
@description('Domain-join account UPN in the target domain; required for DomainServices solutions.')
param domainJoinUserPrincipalName string = ''

@description('The Resource Id of the Key Vault containing the credential secrets.')
param existingCredentialsKeyVaultResourceId string = ''

@description('AD DS domain name synchronized with Entra ID.')
param domainName string = ''

@description('Distinguished name of the session-host OU.')
param vmOUPath string = ''

// Control Plane

@minLength(1)
@description('AVD control-plane region.')
param controlPlaneLocation string = deployment().location

@minLength(1)
@description('VM/supporting-resource region; must match the session-host subnet VNet.')
param virtualMachinesLocation string = controlPlaneLocation

@description('AVD control-plane subscription; empty uses the deployment subscription.')
param controlPlaneSubscriptionId string = ''

@description('Existing workspace ID for desktop application-group registration.')
param existingFeedWorkspaceResourceId string = ''

@description('The friendly name for the AVD workspace that is displayed in the client.')
param workspaceFriendlyName string = ''

@description('The friendly name for the Desktop in the AVD workspace.')
param desktopFriendlyName string = ''

@allowed([
  'Pooled DepthFirst'
  'Pooled BreadthFirst'
  'Personal Automatic'
  'Personal Direct'
])
@description('Host-pool type; determines load balancing and assignment options.')
param hostPoolType string = 'Pooled DepthFirst'

@description('The maximum number of sessions per AVD session host.')
param hostPoolMaxSessionLimit int = 4

@description('Host-pool RDP settings; see the README for the Microsoft settings reference.')
param hostPoolRDPProperties string = ''

@description('The value determines whether the hostPool should receive early AVD updates for testing.')
param hostPoolValidationEnvironment bool = false

@description('Determines if the Start VM on Connect Feature is enabled for the Host Pool.')
param startVMOnConnect bool = true

// Optional.
// An array of objects, defining the security groups that are assigned permissions to the desktop
// application group created by this solution.
// Each object must contain the following properties from the Entra Id group:
//   id: Id
//   name: DisplayName
@description('Desktop application group security groups, each with id and name.')
param appGroupSecurityGroups entraGroupType[] = []

@description('Determines if the scaling plan is deployed to the host pool.')
param deployScalingPlan bool = false

@description('Complete schedules; required for Pooled pools when deployScalingPlan is true.')
param scalingPlanPooledSchedules pooledScalingScheduleInputType[] = []

@description('Complete schedules; required for Personal pools when deployScalingPlan is true.')
param scalingPlanPersonalSchedules personalScalingScheduleInputType[] = []

// Optional.
// The Object ID for the Windows Virtual Desktop Enterprise Application in Azure AD.
// The Object ID can found by selecting Microsoft Applications using the Application type filter in the
// Enterprise Applications blade of Entra Id.
// When Start VM On Connect is selected or you deploy a scaling plan, this object ID is assigned the
// proper role on the subscription.
@description('AVD service principal object ID for Start VM on Connect or scaling role assignments.')
param avdObjectId string = ''

@description('The tag used to exclude virtual machines from the scaling plan.')
param scalingPlanExclusionTag string = ''

// Session Hosts

@description('The TimeZone of the AVD session hosts.')
param virtualMachinesTimeZone string = 'Eastern Standard Time'

@minLength(1)
@maxLength(14)
@description('The Virtual Machine Name prefix.')
param virtualMachineNamePrefix string

@maxValue(5000)
@minValue(0)
@description('Session-host count; review quota and dynamic-scaling ownership in the README.')
param sessionHostCount int = 1

@maxValue(4999)
@minValue(0)
@description('Starting host index; use unused indices when adding capacity.')
param sessionHostIndex int = 1

@minValue(1)
@maxValue(4)
@description('Zero-padding width for generated session-host name indices and numeric suffix extraction.')
param vmNameIndexLength int = 3

@description('The resource ID of the subnet for the AVD session hosts.')
param virtualMachineSubnetResourceId string

@allowed([
  'Standard'
  'ConfidentialVM'
  'TrustedLaunch'
])
@description('Session-host security type; regional support varies.')
param securityType string = 'TrustedLaunch'

@description('Enable Secure Boot on the Trusted Luanch or Confidential VMs.')
param secureBootEnabled bool = true

@description('Enable the Virtual TPM on Trusted Launch or Confidential VMs.')
param vTpmEnabled bool = true

@description('Enable VM boot-integrity attestation and monitoring.')
param integrityMonitoring bool = true

// Optional. Encryption at host encrypts temporary disks and ephemeral OS disks with platform-managed
// keys,
// OS and data disk caches with the key specified in the "keyManagementDisks" parameter, and flows
// encrypted to the Storage service.
@description('Encrypt host caches and temporary/ephemeral disks with applicable keys.')
param encryptionAtHost bool = true

@allowed([
  'PlatformManaged'
  'CustomerManaged'
  'CustomerManagedHSM'
  'PlatformManagedAndCustomerManaged'
  'PlatformManagedAndCustomerManagedHSM'
])
// Optional. The type of encryption key management used for the storage. (Default: "PlatformManaged")
// - Platform-managed keys (PMKs) are key encryption keys that are generated, stored, and managed
// entirely by Azure. Choose Platform Managed for the best balance of security and ease of use.
// - Customer-managed keys (CMKs) are key encryption keys that are generated, stored, and managed by
// you, the customer, in your Azure Key Vault. Choose Customer Managed if you need to meet specific
// compliance requirements.
// - Customer-managed keys (CMKs) storage in a premium KeyVault backed by a Hardware Security Module
// (HSM). The Hardware Security Module is FIPS 140 Level 3 validated.
// - Double encryption is 2 layers of encryption: an infrastructure encryption layer with platform
// managed keys and a disk encryption layer with customer managed keys defined by disk encryption sets.
// Choose Platform Managed and Customer Managed if you need double encryption. This option does not
// apply to confidential VMs.
// - Choose Platform Managed and Customer Managed with HSM if you must incorporate double encryption
// and protect the customer managed key with the Hardware Security Module. This option does not apply
// to confidential VMs.
@description('Disk key-management mode; double encryption is not supported for Confidential VMs.')
param keyManagementDisks string = 'PlatformManaged'

@description('The rotation period for the customer-managed keys in the Azure Key Vault.')
param keyExpirationInDays int = 180

@description('Enable Confidential VM disk encryption bound to the VM TPM.')
param confidentialVMOSDiskEncryption bool = false

// Optional. The object ID of the Confidential VM Orchestrator enterprise application with application
// ID "bf7b6499-ff71-4aa2-97a4-f372087be7f0".
// This is required when "confidentialVMOSDiskEncryption" is set to "true". Create the enterprise
// application in your tenant before deployment by following the environment-specific Microsoft Graph
// procedure in docs/solutions/host-pools/README.md.
@description('Existing orchestrator service principal ID; required for confidential disk encryption.')
param confidentialVMOrchestratorObjectId string = ''

@description('The resource Id of the Dedicated Host on which to deploy the Virtual Machines.')
param dedicatedHostResourceId string = ''

@description('Dedicated Host Group ID; requires Automatic Host Assignment.')
param dedicatedHostGroupResourceId string = ''

@allowed([
  0
  32
  64
  128
  256
  512
  1024
  2048
])
@description('OS disk size in GB; 0 uses the image size.')
param diskSizeGB int = 0

@allowed([
  'Standard_LRS'
  'StandardSSD_LRS'
  'Premium_LRS'
])
@description('OS disk storage SKU; Premium_LRS is recommended for production.')
param diskSku string = 'Premium_LRS'

@description('The VM SKU for the AVD session hosts.')
param virtualMachineSize string = 'Standard_D4ads_v5'

@description('The Number of cores for the AVD session hosts.')
param vCPUs int = 0

@description('The amount of memory in GB for the AVD session hosts.')
param memoryGB int = 0

@description('Determines whether or not to enable accelerated networking for the session host VMs.')
param enableAcceleratedNetworking bool = true

// Optional. Determines whether or not to enable IPv6 for the session host VMs. This is an edge case
// scenario and is not recommended for most deployments. WARNING: Without specific route table entries
// configured for IPv6 traffic, outbound communication will not work properly.
@description('Enable IPv6; requires explicitly configured IPv6 routing.')
param enableIPv6 bool = false

@description('Determines whether or not to enable hibernation for the session host VMs.')
param hibernationEnabled bool = false

@allowed([
  'AvailabilitySets'
  'AvailabilityZones'
  'None'
])
@description('Session-host redundancy; see the README for dedicated-host and capacity constraints.')
param availability string = 'AvailabilityZones'

@description('Allowed zones when availability is availabilityZones.')
param availabilityZones string[] = []

@description('Offer for the virtual machine image')
param imageOffer string = 'office-365'

@description('Publisher for the virtual machine image')
param imagePublisher string = 'MicrosoftWindowsDesktop'

@description('SKU for the virtual machine image')
param imageSku string = 'win11-25h2-avd-m365'

@description('Optional. Compute Gallery image definition ID to deploy the latest version at deployment time, or an image version ID to pin a specific version.')
param customImageResourceId string = ''

@description('License type for custom/gallery images; ignored for marketplace images.')
@allowed(['Windows_Client', 'Windows_Server'])
param customImageLicenseType string = 'Windows_Client'

@description('Customization artifacts container URI without a trailing slash.')
param artifactsContainerUri string = ''

@description('Artifacts reader identity ID; required for non-anonymous storage access.')
param artifactsUserAssignedIdentityResourceId string = ''

// Optional.
// Array of objects containing the following properties
// -name: The name of the script or application that is running minus extension
// -blobNameOrUri: The blob name when used with the artifactsContainerUri or the full URI of the file
// to download.
// -arguments: Arguments required by the installer or script being ran.
//
// JSON example:
// [
//   {
//     "name": "FSLogix",
//     "blobNameOrUri": "https://aka.ms/fslogix_download"
//   },
//   {
//     "name": "VSCode",
//     "blobNameOrUri": "VSCode.zip",
//     "arguments": "/verysilent /mergetasks=!runcode"
//   },
//   {
//     "name": "ConfigurePolicy",
//     "blobNameOrUri": "ConfigurePolicy.ps1",
//     "arguments": "-Environment Production"
//   }
// ]
@description('Customization objects with name, blobNameOrUri and installer/script arguments.')
param sessionHostCustomizations artifactCustomizationType[] = []

@description('AVD Agent Boot Loader URL override; empty uses the cloud default.')
param agentBootLoaderDownloadUrl string = ''

@description('AVD Agent URL override; empty uses the cloud default.')
param agentDownloadUrl string = ''

// User Profiles

@description('Determines whether resources to support FSLogix profile storage are deployed.')
param deployFSLogixStorage bool = false

@minValue(1)
@description('Profile quota in GiB; Office inherits unless separately overridden for Azure Files.')
param fslogixProfileShareSizeInGB int = 100

@description('The type of FSLogix containers to use for FSLogix.')
@allowed([
  'CloudCacheProfileContainer' // FSLogix Cloud Cache Profile Container
  'CloudCacheProfileOfficeContainer' // FSLogix Cloud Cache Profile & Office Container
  'ProfileContainer' // FSLogix Profile Container
  'ProfileOfficeContainer' // FSLogix Profile & Office Container
])
param fslogixContainerType string = 'ProfileContainer'

@description('FSLogix container SizeInMBs setting.')
param fslogixSizeInMBs int = 30000

// Optional.
// Determines whether or not to Shard Azure Files Storage by deploying more than one storage account,
// and if so how the Session Hosts are Configured.
// - If 'None' is selected, then no sharding is performed and only 1 storage account is deployed when
// deploying storage accounts.
// - If 'ShardOSS' is selected, then fslogixUserGroups are used to assign share permissions and
// configure the session hosts with Object Specific Settings.
// - If 'ShardPerms' is selected, then storage account permissions are assigned based on the groups
// defined in fslogixUserGroups.
@description('Storage sharding mode; see README group and permission requirements.')
@allowed([
  'None'
  'ShardOSS'
  'ShardPerms'
])
param fslogixShardOptions string = 'None'

// Optional.
// An array of objects, defining the administrator groups who will be granted full control access to
// the FSLogix share.
// Each object must contain the following properties from the Entra Id group:
//   id: Id
//   name: DisplayName
@description('Share administrator groups with id/name; receive full control.')
param fslogixAdminGroups entraGroupType[] = []

@description('Share user groups; each object requires Entra group id and name.')
param fslogixUserGroups entraGroupType[] = []

@description('Identity ID for Entra Kerberos app updates/consent; Graph permissions required.')
param fslogixAppUpdateUserAssignedIdentityResourceId string = ''

@allowed([
  'AzureNetAppFiles'
  'AzureFiles'
])
@description('FSLogix backend; select Azure Files media and NetApp service level separately.')
param fslogixStorageService string = 'AzureFiles'

@allowed([
  'LocallyRedundant'
  'ZoneRedundant'
])
@description('Profile Azure Files redundancy, independent from session host availability settings.')
param fslogixProfileStorageRedundancy string = 'LocallyRedundant'

@allowed(['Standard', 'Premium'])
@description('Profile Azure Files media: Standard (HDD) or Premium (SSD). Unused with NetApp.')
param fslogixProfileStorageTier string = 'Standard'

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

@allowed(['Inherit', 'Standard', 'Premium'])
@description('Office Azure Files tier; Inherit uses the Profile tier. Ignored for Azure NetApp Files.')
param fslogixOfficeStorageTier string = 'Inherit'

@allowed(['Inherit', 'LocallyRedundant', 'ZoneRedundant'])
@description('Office Azure Files redundancy; Inherit uses Profile redundancy.')
param fslogixOfficeStorageRedundancy string = 'Inherit'

@minValue(0)
@maxValue(262144)
@description('Office Azure Files quota; 0 inherits Profile. Ignored for NetApp.')
param fslogixOfficeShareSizeInGB int = 0

@description('Deleted Azure Files share retention in days (1-365).')
@minValue(1)
@maxValue(365)
param fslogixSoftDeleteRetentionDays int = 14

@description('OU path for FSLogix Storage or NetApp domain join.')
param fslogixOUPath string = ''

@description('Subnet delegated to Microsoft.NetApp/volumes; required for AzureNetAppFiles.')
param netAppVolumesSubnetResourceId string = ''

@description('Whether NetApp already has the required shared Active Directory connection.')
param existingSharedActiveDirectoryConnection bool = false

@description('Configure FSLogix agent on the session hosts via local registry keys.')
param fslogixConfigureSessionHosts bool = false

@description('Existing local NetApp volume IDs; list Profile before Office.')
param fslogixExistingLocalNetAppVolumeResourceIds string[] = []

@description('Existing local Profile account IDs; see README conditions and account ordering.')
param fslogixExistingLocalProfileStorageAccountResourceIds string[] = []

@description('Existing local Office IDs paired by shard with Profile; accounts must not overlap.')
param fslogixExistingLocalOfficeStorageAccountResourceIds string[] = []

@description('Existing remote NetApp volume IDs; list Profile before Office.')
param fslogixExistingRemoteNetAppVolumeResourceIds string[] = []

@description('Existing remote Profile account IDs; see README conditions and account ordering.')
param fslogixExistingRemoteProfileStorageAccountResourceIds string[] = []

@description('Existing remote Office IDs paired by shard; required with remote Profile and Office.')
param fslogixExistingRemoteOfficeStorageAccountResourceIds string[] = []

@maxValue(99)
@minValue(0)
@description('Starting storage-account index for the stamp; see README sharding guidance.')
param fslogixStorageIndex int = 1

@allowed([
  'PlatformManaged'
  'CustomerManaged'
  'CustomerManagedHSM'
])
@description('Key management mode for Azure Files (FSLogix) storage account encryption.')
param keyManagementStorage string = 'PlatformManaged'

@allowed([
  'PlatformManaged'
  'CustomerManaged'
  'CustomerManagedHSM'
])
@description('Key management mode for Recovery Services Vault encryption.')
param keyManagementRecoveryServicesVault string = 'PlatformManaged'


@description('Enable Personal VM backup or pooled new Azure Files share snapshot backup.')
param recoveryServices bool = false

@description('Recovery Services vault redundancy, independent of storage-account redundancy.')
@allowed(['LocallyRedundant', 'ZoneRedundant', 'GeoRedundant'])
param recoveryServicesVaultStorageRedundancy string = 'LocallyRedundant'

@description('Daily backup retention; see README workload-specific limits and ownership.')
@minValue(1)
@maxValue(365)
param backupRetentionDays int = 30

@description('Existing VM Recovery Services vault ID; used when recoveryServices is true.')
param existingVmBackupVaultResourceId string = ''

@description('Existing Azure Files Recovery Services vault ID; see README enrollment conditions.')
param existingFilesBackupVaultResourceId string = ''

@description('Name of the Azure Files backup policy in the existing shared Recovery Services vault.')
param existingFilesBackupPolicyName string = 'filesharepolicy'

@description('Existing encryption Key Vault ID; reuse for CMK instead of creating a vault.')
param existingEncryptionKeyVaultResourceId string = ''

@description('Create a combined Premium AVD vault when credentials need a new vault. CMK also creates it when no existing encryption vault is supplied.')
param deployKeyVault bool = false

@description('Enables soft delete on the new AVD vault. CMK use always enables it.')
param keyVaultEnableSoftDelete bool = true

@description('Enables purge protection on the new AVD vault. CMK use always enables it.')
param keyVaultEnablePurgeProtection bool = true

@description('AVD vault soft-delete retention; use 90 days in production.')
@minValue(7)
@maxValue(90)
param keyVaultRetentionInDays int = 90

// Monitoring

@description('Enable AVD Insights and automation monitoring resources.')
param enableMonitoring bool = true

@description('Monitoring subscription; empty uses the deployment subscription.')
param monitoringSubscriptionId string = ''

@description('Existing workspace ID; reuse when enableMonitoring is true.')
param existingLogAnalyticsWorkspaceResourceId string = ''

@description('Existing AVD Insights DCR ID; reuse when enableMonitoring is true.')
param existingAVDInsightsDataCollectionRuleResourceId string = ''

@description('Existing DCE ID; reuse instead of creating one.')
param existingDataCollectionEndpointResourceId string = ''

// Zero Trust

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

@description('Default private endpoint flag for new PaaS resources; independent of AVD.')
param deployPrivateEndpoints bool = true

@description('Create Azure Files endpoints independently of public access.')
param storagePrivateEndpoint bool = deployPrivateEndpoints

@description('Create Key Vault endpoints independently of public access.')
param keyVaultPrivateEndpoint bool = deployPrivateEndpoints

@description('Create Backup endpoints independently of public access.')
param backupPrivateEndpoint bool = deployPrivateEndpoints

@description('Create Disk Access endpoints for Personal backup.')
param diskPrivateEndpoint bool = deployPrivateEndpoints

@description('Default subnet for new Key Vault/Backup endpoints; Portal uses one PaaS subnet.')
param operationsPrivateEndpointSubnetResourceId string = ''

@description('Default subnet for new Storage/Disk Access endpoints.')
param hostPoolResourcesPrivateEndpointSubnetResourceId string = ''

@description('Override the common operations subnet for Key Vault endpoints.')
param keyVaultPrivateEndpointSubnetResourceId string = operationsPrivateEndpointSubnetResourceId

@description('Override the common operations subnet for Backup endpoints.')
param backupPrivateEndpointSubnetResourceId string = operationsPrivateEndpointSubnetResourceId

@description('Override the host-pool resources subnet for Azure Files endpoints.')
param storagePrivateEndpointSubnetResourceId string = hostPoolResourcesPrivateEndpointSubnetResourceId

@description('Override the host-pool resources subnet for Disk Access endpoints.')
param diskPrivateEndpointSubnetResourceId string = hostPoolResourcesPrivateEndpointSubnetResourceId

@description('Integrate Backup DNS; false requires external DNS and retains endpoints.')
param backupPrivateDnsZoneIntegration bool = true

@description('Conditional. Existing Backup private DNS zone ID; required when Backup DNS integration is enabled.')
param azureBackupPrivateDnsZoneResourceId string = ''

@description('Existing Blob private DNS zone ID shared by Backup and Disk Access integration.')
param azureBlobPrivateDnsZoneResourceId string = ''

@description('Existing File private DNS zone ID for newly created Azure Files private endpoints.')
param azureFilesPrivateDnsZoneResourceId string = ''

@description('Existing Vault private DNS zone ID for newly created Key Vault private endpoints.')
param azureKeyVaultPrivateDnsZoneResourceId string = ''

@description('Existing Queue private DNS zone ID for Backup private endpoint integration.')
param azureQueuePrivateDnsZoneResourceId string = ''

@description('Conditional. Independent subnet for the AVD host-pool connection private endpoint.')
param hostpoolPrivateEndpointSubnetResourceId string = ''

@description('Conditional. Independent subnet for the AVD workspace feed private endpoint.')
param workspaceFeedPrivateEndpointSubnetResourceId string = ''

@description('Conditional. Independent subnet for a newly created AVD global-feed private endpoint.')
param globalFeedPrivateEndpointSubnetResourceId string = ''

@description('Existing AVD feed private DNS zone ID.')
param avdPrivateDnsZoneResourceId string = ''

@description('Existing AVD global-feed private DNS zone ID.')
param globalFeedPrivateDnsZoneResourceId string = ''

@description('AMPLS ID; use one scope per network sharing DNS.')
param azureMonitorPrivateLinkScopeResourceId string = ''

@allowed([
  'None'
  'HostPool'
  'FeedAndHostPool'
  'All'
])
@description('AVD routes using Private Link; None disables AVD endpoint deployment.')
param avdPrivateLinkPrivateRoutes string = empty(existingFeedWorkspaceResourceId) ? 'FeedAndHostPool' : 'HostPool'



@allowed([
  'Disabled'
  'Enabled'
  'EnabledForClientsOnly'
])
// Optional. Allow public access to the hostpool through the control plane. Applicable only when
// "avdPrivateLinkPrivateRoutes" is not equal to "None".
//   "Enabled" allows this resource to be accessed from both public and private networks.
//   "Disabled" allows this resource to only be accessed via private endpoints.
//   "EnabledForClientsOnly" allows this resource to be accessed only when the session hosts are configured to use private routes.
@description('Host-pool public-access mode when AVD Private Link routes are selected.')
param hostPoolPublicNetworkAccess string = avdPrivateLinkPrivateRoutes == 'None' ? 'Enabled' : 'EnabledForClientsOnly'


@allowed([
  'Disabled'
  'Enabled'
])
// Optional. Defines the public access configuration for the workspace feed. Applicable when
// "avdPrivateLinkPrivateRoutes" is "FeedAndHostPool" or "All".
//   "Enabled" allows the AVD workspace to be accessed from both public and private networks.
//   "Disabled" allows this resource to only be accessed via private endpoints.
@description('Feed public access for FeedAndHostPool/All; Disabled requires endpoints.')
param workspaceFeedPublicNetworkAccess string = 'Enabled'

@description('Existing global-feed workspace ID; prevents creating another workspace/endpoint.')
param existingGlobalFeedResourceId string = ''

// Tags

@description('Key / value pairs of metadata for the Azure resource groups and resources.')
param tags object = {}

// Non-Specified Values

@description('The vm size of the management VM.')
param deploymentVmSize string = 'Standard_B2s'

@description('Join helper VM with session-host credentials; requires DomainServices. NetApp auto-joins.')
param domainJoinDeploymentVirtualMachine bool = false

var cmkIsRequested = contains(keyManagementStorage, 'CustomerManaged') || contains(
  keyManagementRecoveryServicesVault,
  'CustomerManaged'
) || contains(keyManagementDisks, 'CustomerManaged') || confidentialVMOSDiskEncryption
var keyVaultDeployment = resolveKeyVaultDeployment(deployKeyVault, existingCredentialsKeyVaultResourceId, existingEncryptionKeyVaultResourceId, cmkIsRequested)
var createKeyVault = keyVaultDeployment.createKeyVault
var deploySharedFilesBackup = recoveryServices && !contains(hostPoolType, 'Personal') && deployFSLogixStorage && startsWith(
  fslogixStorageService,
  'AzureFiles'
) && empty(existingFilesBackupVaultResourceId)
var createFeedWorkspace = empty(existingFeedWorkspaceResourceId)
var manageFeedWorkspace = createFeedWorkspace || contains(['FeedAndHostPool', 'All'], avdPrivateLinkPrivateRoutes)
var deploySharedMonitoring = enableMonitoring && empty(existingLogAnalyticsWorkspaceResourceId)
var deploySharedOperationsResourceGroup = createKeyVault || deploySharedFilesBackup
var sharedOperationsResourceGroupName = naming.sharedResourceGroupOperations
var sharedMonitoringResourceGroupName = naming.sharedResourceGroupMonitoring
var storageCreated = deployFSLogixStorage && split(hostPoolType, ' ')[0] == 'Pooled' && fslogixStorageService == 'AzureFiles'
var backupCreated = deploySharedFilesBackup || (deployRecoveryServices && empty(existingVmBackupVaultResourceId))
var sharedPrivateEndpoint = backupPrivateEndpoint && deploySharedFilesBackup
var keyVaultPrivateEndpointSubnet = requireSubnetResourceId(keyVaultPrivateEndpointSubnetResourceId, createKeyVault && keyVaultPrivateEndpoint, 'keyVaultPrivateEndpointSubnetResourceId')
var backupPrivateEndpointSubnet = requireSubnetResourceId(backupPrivateEndpointSubnetResourceId, backupCreated && backupPrivateEndpoint, 'backupPrivateEndpointSubnetResourceId')
var storagePrivateEndpointSubnet = requireSubnetResourceId(storagePrivateEndpointSubnetResourceId, storageCreated && storagePrivateEndpoint, 'storagePrivateEndpointSubnetResourceId')
var diskPrivateEndpointSubnet = requireSubnetResourceId(diskPrivateEndpointSubnetResourceId, deployDiskAccessResource, 'diskPrivateEndpointSubnetResourceId')
var avdPrivateEndpointSubnets = {
  avdHostPool: requireSubnetResourceId(hostpoolPrivateEndpointSubnetResourceId, avdPrivateLinkPrivateRoutes != 'None', 'hostpoolPrivateEndpointSubnetResourceId')
  avdFeed: requireSubnetResourceId(workspaceFeedPrivateEndpointSubnetResourceId, contains(['FeedAndHostPool', 'All'], avdPrivateLinkPrivateRoutes), 'workspaceFeedPrivateEndpointSubnetResourceId')
  avdGlobalFeed: requireSubnetResourceId(globalFeedPrivateEndpointSubnetResourceId, avdPrivateLinkPrivateRoutes == 'All' && empty(existingGlobalFeedResourceId), 'globalFeedPrivateEndpointSubnetResourceId')
}
var backupPrivateDnsZoneResourceId = backupPrivateDnsZoneIntegration && backupCreated && backupPrivateEndpoint && empty(trim(azureBackupPrivateDnsZoneResourceId))
  ? fail('azureBackupPrivateDnsZoneResourceId is required when creating a Backup private endpoint.')
  : azureBackupPrivateDnsZoneResourceId
var blobPrivateDnsZoneResourceId = azureBlobPrivateDnsZoneResourceId
var queuePrivateDnsZoneResourceId = azureQueuePrivateDnsZoneResourceId

module sharedMonitoring '../shared/modules/orchestration/monitoring/monitoring.bicep' = if (deploySharedMonitoring) {
  scope: subscription(effectiveMonitoringSubscription)
  params: {
    azureMonitorPrivateLinkScopeResourceId: azureMonitorPrivateLinkScopeResourceId
    dataCollectionEndpointName: naming.sharedDataCollectionEndpointName
    location: virtualMachinesLocation
    logAnalyticsWorkspaceName: naming.sharedLogAnalyticsWorkspaceName
    resourceGroupMonitoring: sharedMonitoringResourceGroupName
    tags: tags
  }
  dependsOn: [
    sharedMonitoringResourceGroup
  ]
}

var sharedLogAnalyticsWorkspaceResourceId = enableMonitoring
  ? (deploySharedMonitoring ? sharedMonitoring!.outputs.logAnalyticsWorkspaceResourceId : existingLogAnalyticsWorkspaceResourceId)
  : ''
var sharedDataCollectionRuleResourceId = enableMonitoring
  ? (deploySharedMonitoring
      ? sharedMonitoring!.outputs.avdInsightsDataCollectionRuleResourceId
      : existingAVDInsightsDataCollectionRuleResourceId)
  : ''
var sharedDataCollectionEndpointResourceId = enableMonitoring
  ? (deploySharedMonitoring
      ? sharedMonitoring!.outputs.dataCollectionEndpointResourceId
      : existingDataCollectionEndpointResourceId)
  : ''

module sharedKeyVault '../shared/modules/orchestration/keyVaults/keyVaults.bicep' = if (createKeyVault) {
  scope: subscription(effectiveControlPlaneSubscription)
  params: {
    resourceGroupName: sharedOperationsResourceGroupName
    location: virtualMachinesLocation
    createKeyVault: createKeyVault
    keyVaultName: naming.sharedKeyVaultName
    keyVaultEnableSoftDelete: keyVaultEnableSoftDelete
    keyVaultEnablePurgeProtection: keyVaultEnablePurgeProtection
    keyVaultRetentionInDays: keyVaultRetentionInDays
    requireCmkProtection: keyVaultDeployment.requireCmkProtection
    domainJoinUserPassword: domainJoinUserPassword
    domainJoinUserPrincipalName: domainJoinUserPrincipalName
    virtualMachineAdminPassword: virtualMachineAdminPassword
    virtualMachineAdminUserName: virtualMachineAdminUserName
    keyVaultPrivateEndpoint: keyVaultPrivateEndpoint
    keyVaultPrivateEndpointSubnetResourceId: keyVaultPrivateEndpointSubnet
    vaultPrivateDnsZoneResourceId: azureKeyVaultPrivateDnsZoneResourceId
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    keyVaultPublicNetworkAccess: keyVaultPublicNetworkAccess
    keyVaultPermittedIPs: keyVaultPermittedIPs
    keyVaultServiceEndpointSubnetResourceIds: keyVaultServiceEndpointSubnetResourceIds
    logAnalyticsWorkspaceResourceId: sharedLogAnalyticsWorkspaceResourceId
    tags: tags
  }
  dependsOn: [
    sharedOperationsResourceGroup
  ]
}

var createdKeyVaultResourceId = createKeyVault ? sharedKeyVault!.outputs.keyVaultResourceId : ''
var effectiveCredentialsKeyVaultResourceId = selectKeyVaultResourceId(existingCredentialsKeyVaultResourceId, createdKeyVaultResourceId)
var effectiveEncryptionKeyVaultResourceId = selectKeyVaultResourceId(existingEncryptionKeyVaultResourceId, createdKeyVaultResourceId)

module sharedAvdWorkspace '../shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep' = if (manageFeedWorkspace) {
  scope: subscription(effectiveControlPlaneSubscription)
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
    logAnalyticsWorkspaceResourceId: sharedLogAnalyticsWorkspaceResourceId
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
  dependsOn: [
    controlPlaneResourceGroup
  ]
}

var sharedWorkspaceResourceId = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.workspaceResourceId
  : existingFeedWorkspaceResourceId

module sharedFilesBackup '../shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep' = if (deploySharedFilesBackup) {
  scope: subscription(effectiveControlPlaneSubscription)
  params: {
    createVault: true
    manageBackupPolicy: true
    vaultName: naming.sharedRecoveryServicesVaultNameFSLogix
    resourceGroupOperations: sharedOperationsResourceGroupName
    location: virtualMachinesLocation
    logAnalyticsWorkspaceResourceId: sharedLogAnalyticsWorkspaceResourceId
    publicNetworkAccess: backupPublicNetworkAccess
    privateEndpoint: sharedPrivateEndpoint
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
    backupRetentionDays: min(backupRetentionDays, 200)
  }
  dependsOn: [
    sharedOperationsResourceGroup
  ]
}

var sharedFilesBackupVaultResourceId = deploySharedFilesBackup
  ? sharedFilesBackup!.outputs.recoveryServicesVaultResourceId
  : existingFilesBackupVaultResourceId
var hostPoolPrivateLinkPrivateRoutes = avdPrivateLinkPrivateRoutes == 'None' ? 'None' : 'HostPool'

// Variables

var effectiveControlPlaneSubscription = empty(controlPlaneSubscriptionId)
  ? subscription().subscriptionId
  : controlPlaneSubscriptionId
var effectiveMonitoringSubscription = empty(monitoringSubscriptionId)
  ? subscription().subscriptionId
  : monitoringSubscriptionId
var rbacSubs = union([effectiveControlPlaneSubscription], [subscription().subscriptionId])

var createDeploymentVm = (deployFSLogixStorage && identitySolution != 'EntraId') || confidentialVMOSDiskEncryption || !empty(desktopFriendlyName)
var deploymentVmDomainJoinIsValid = !domainJoinDeploymentVirtualMachine || (createDeploymentVm && contains(identitySolution, 'DomainServices') && !empty(domainName) && (!empty(existingCredentialsKeyVaultResourceId) || (!empty(domainJoinUserPrincipalName) && !empty(domainJoinUserPassword))))
  ? true
  : fail('domainJoinDeploymentVirtualMachine requires an otherwise-required deployment VM, ActiveDirectoryDomainServices or EntraDomainServices, domainName, and domain-join credentials or existingCredentialsKeyVaultResourceId.')
var sessionHostLoginRoleConfigurationIsValid = contains(identitySolution, 'DomainServices') || sessionHostLoginRole != 'ExistingCustomRole' || !empty(existingSessionHostLoginRoleId)
  ? true
  : fail('existingSessionHostLoginRoleId is required when Entra-joined hosts use ExistingCustomRole.')
// Top-level CMK: run keys + DES/UAI + role assignments early so RBAC propagation
// completes during the monitoring/controlPlane phases — well before VMs or storage deploy.
var deployDiskCmk = contains(keyManagementDisks, 'CustomerManaged') && !confidentialVMOSDiskEncryption
var deployStorageCmk = deployFSLogixStorage && fslogixStorageService == 'AzureFiles' && keyManagementStorage != 'PlatformManaged'
var deployRecoveryServicesAzureFiles = recoveryServices && !contains(hostPoolType, 'Personal') && deployFSLogixStorage && startsWith(fslogixStorageService, 'AzureFiles')
// CVM CMK: CVM keys must be created via Key Vault data plane (Run Command) because ARM key PUT
// does not support key release policies. The DES is then created by the shared CMK module with skipKeyCreation=true.
var deployCvmDiskCmk = confidentialVMOSDiskEncryption

var deployDiskAccessResource = contains(hostPoolType, 'Personal') && recoveryServices && diskPrivateEndpoint

var effectiveDiskAccessId = deployDiskAccessResource ? diskAccess!.outputs.diskAccessId : ''

var hostPoolVmTemplate = {
  namePrefix: virtualMachineNamePrefix //1
  hibernate: hibernationEnabled // 2
  osDiskType: diskSku // 3
  diskSizeGB: diskSizeGB // 4
  securityType: securityType
  secureBoot: secureBootEnabled
  vTPM: vTpmEnabled
  vmInfrastructureType: 'Cloud'
  virtualProcessorCount: vCPUs == 0 ? null : vCPUs
  memoryGB: memoryGB == 0 ? null : memoryGB
  minimumMemoryGB: memoryGB == 0 ? null : memoryGB
  dynamicMemoryConfig: false
}

// Conditional Host Resource Group Tags

var scalingPlanSchedules = [
  for schedule in scalingPlanPooledSchedules: {
    name: string(schedule.name)
    daysOfWeek: schedule.daysOfWeek
    rampUpStartTime: {
      hour: first(split(string(schedule.rampUpStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.rampUpStartTime), ':')[0]))
        : int(split(string(schedule.rampUpStartTime), ':')[0])
      minute: first(split(string(schedule.rampUpStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.rampUpStartTime), ':')[1]))
        : int(split(string(schedule.rampUpStartTime), ':')[1])
    }
    peakStartTime: {
      hour: first(split(string(schedule.peakStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.peakStartTime), ':')[0]))
        : int(split(string(schedule.peakStartTime), ':')[0])
      minute: first(split(string(schedule.peakStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.peakStartTime), ':')[1]))
        : int(split(string(schedule.peakStartTime), ':')[1])
    }
    rampDownStartTime: {
      hour: first(split(string(schedule.rampDownStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.rampDownStartTime), ':')[0]))
        : int(split(string(schedule.rampDownStartTime), ':')[0])
      minute: first(split(string(schedule.rampDownStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.rampDownStartTime), ':')[1]))
        : int(split(string(schedule.rampDownStartTime), ':')[1])
    }
    offPeakStartTime: {
      hour: first(split(string(schedule.offPeakStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.offPeakStartTime), ':')[0]))
        : int(split(string(schedule.offPeakStartTime), ':')[0])
      minute: first(split(string(schedule.offPeakStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.offPeakStartTime), ':')[1]))
        : int(split(string(schedule.offPeakStartTime), ':')[1])
    }
    rampUpLoadBalancingAlgorithm: schedule.?rampUpLoadBalancingAlgorithm ?? 'BreadthFirst'
    rampUpMinimumHostsPct: int(schedule.rampUpMinimumHostsPct)
    rampUpCapacityThresholdPct: int(schedule.rampUpCapacityThresholdPct)
    peakLoadBalancingAlgorithm: schedule.?peakLoadBalancingAlgorithm ?? 'BreadthFirst'
    rampDownLoadBalancingAlgorithm: schedule.?rampDownLoadBalancingAlgorithm ?? 'DepthFirst'
    rampDownMinimumHostsPct: int(schedule.rampDownMinimumHostsPct)
    rampDownCapacityThresholdPct: int(schedule.rampDownCapacityThresholdPct)
    rampDownForceLogoffUsers: schedule.?rampDownForceLogoffUsers ?? false
    rampDownWaitTimeMinutes: (schedule.?rampDownForceLogoffUsers ?? false)
      ? (empty(schedule.?rampDownWaitTimeMinutes ?? '') ? 30 : int(schedule.rampDownWaitTimeMinutes!))
      : 0
    rampDownNotificationMessage: (schedule.?rampDownForceLogoffUsers ?? false)
      ? (empty(schedule.?rampDownNotificationMessage ?? '') ? 'Save your work and sign out. This session host is being removed by autoscale.' : schedule.rampDownNotificationMessage!)
      : null
    rampDownStopHostsWhen: schedule.?rampDownStopHostsWhen ?? 'ZeroSessions'
    offPeakLoadBalancingAlgorithm: schedule.?offPeakLoadBalancingAlgorithm ?? 'DepthFirst'
  }
]

var scalingPlanPersonalSchedulesCustom = [
  for schedule in scalingPlanPersonalSchedules: {
    name: string(schedule.name)
    daysOfWeek: schedule.daysOfWeek
    rampUpStartTime: {
      hour: first(split(string(schedule.rampUpStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.rampUpStartTime), ':')[0]))
        : int(split(string(schedule.rampUpStartTime), ':')[0])
      minute: first(split(string(schedule.rampUpStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.rampUpStartTime), ':')[1]))
        : int(split(string(schedule.rampUpStartTime), ':')[1])
    }
    rampUpAutoStartHosts: schedule.rampUpAutoStartHosts
    rampUpStartVMOnConnect: schedule.rampUpStartVMOnConnect
    rampUpMinutesToWaitOnDisconnect: int(schedule.rampUpMinutesToWaitOnDisconnect)
    rampUpActionOnDisconnect: schedule.rampUpActionOnDisconnect
    rampUpMinutesToWaitOnLogoff: int(schedule.rampUpMinutesToWaitOnLogoff)
    rampUpActionOnLogoff: schedule.rampUpActionOnLogoff
    peakStartTime: {
      hour: first(split(string(schedule.peakStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.peakStartTime), ':')[0]))
        : int(split(string(schedule.peakStartTime), ':')[0])
      minute: first(split(string(schedule.peakStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.peakStartTime), ':')[1]))
        : int(split(string(schedule.peakStartTime), ':')[1])
    }
    peakStartVMOnConnect: schedule.peakStartVMOnConnect
    peakMinutesToWaitOnDisconnect: int(schedule.peakMinutesToWaitOnDisconnect)
    peakActionOnDisconnect: schedule.peakActionOnDisconnect
    peakMinutesToWaitOnLogoff: int(schedule.peakMinutesToWaitOnLogoff)
    peakActionOnLogoff: schedule.peakActionOnLogoff
    rampDownStartTime: {
      hour: first(split(string(schedule.rampDownStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.rampDownStartTime), ':')[0]))
        : int(split(string(schedule.rampDownStartTime), ':')[0])
      minute: first(split(string(schedule.rampDownStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.rampDownStartTime), ':')[1]))
        : int(split(string(schedule.rampDownStartTime), ':')[1])
    }
    rampDownStartVMOnConnect: schedule.rampDownStartVMOnConnect
    rampDownMinutesToWaitOnDisconnect: int(schedule.rampDownMinutesToWaitOnDisconnect)
    rampDownActionOnDisconnect: schedule.rampDownActionOnDisconnect
    rampDownMinutesToWaitOnLogoff: int(schedule.rampDownMinutesToWaitOnLogoff)
    rampDownActionOnLogoff: schedule.rampDownActionOnLogoff
    offPeakStartTime: {
      hour: first(split(string(schedule.offPeakStartTime), ':')[0]) == '0'
        ? int(last(split(string(schedule.offPeakStartTime), ':')[0]))
        : int(split(string(schedule.offPeakStartTime), ':')[0])
      minute: first(split(string(schedule.offPeakStartTime), ':')[1]) == '0'
        ? int(last(split(string(schedule.offPeakStartTime), ':')[1]))
        : int(split(string(schedule.offPeakStartTime), ':')[1])
    }
    offPeakStartVMOnConnect: schedule.offPeakStartVMOnConnect
    offPeakMinutesToWaitOnDisconnect: int(schedule.offPeakMinutesToWaitOnDisconnect)
    offPeakActionOnDisconnect: schedule.offPeakActionOnDisconnect
    offPeakMinutesToWaitOnLogoff: int(schedule.offPeakMinutesToWaitOnLogoff)
    offPeakActionOnLogoff: schedule.offPeakActionOnLogoff
  }
]

var pooledScalingScheduleNames = map(scalingPlanSchedules, schedule => toLower(schedule.name))
var pooledScalingScheduleDays = flatten(map(scalingPlanSchedules, schedule => schedule.daysOfWeek))
var pooledScalingSchedulesAreValid = !deployScalingPlan || contains(hostPoolType, 'Personal') || !empty(scalingPlanSchedules) && length(pooledScalingScheduleNames) == length(union(pooledScalingScheduleNames, pooledScalingScheduleNames)) && length(pooledScalingScheduleDays) == length(union(pooledScalingScheduleDays, pooledScalingScheduleDays))
  ? true
  : fail('Pooled scaling requires at least one schedule, unique schedule names, and each day assigned to no more than one schedule.')
var invalidPooledScalingRampDownSettings = filter(scalingPlanSchedules, schedule => schedule.rampDownWaitTimeMinutes < 0 || schedule.rampDownWaitTimeMinutes > 120 || schedule.rampDownForceLogoffUsers && empty(schedule.?rampDownNotificationMessage))
var pooledScalingRampDownSettingsAreValid = !deployScalingPlan || contains(hostPoolType, 'Personal') || empty(invalidPooledScalingRampDownSettings)
  ? true
  : fail('Pooled scaling ramp-down waits must be between 0 and 120 minutes, and force logoff requires a notification message.')

var personalScalingScheduleNames = map(scalingPlanPersonalSchedulesCustom, schedule => toLower(schedule.name))
var personalScalingScheduleDays = flatten(map(scalingPlanPersonalSchedulesCustom, schedule => schedule.daysOfWeek))
var personalScalingSchedulesAreValid = !deployScalingPlan || !contains(hostPoolType, 'Personal') || !empty(scalingPlanPersonalSchedulesCustom) && length(personalScalingScheduleNames) == length(union(personalScalingScheduleNames, personalScalingScheduleNames)) && length(personalScalingScheduleDays) == length(union(personalScalingScheduleDays, personalScalingScheduleDays))
  ? true
  : fail('Personal scaling requires at least one schedule, unique schedule names, and each day assigned to no more than one schedule.')

var personalScalingWaitValues = flatten(map(scalingPlanPersonalSchedulesCustom, schedule => [
  schedule.rampUpMinutesToWaitOnDisconnect
  schedule.rampUpMinutesToWaitOnLogoff
  schedule.peakMinutesToWaitOnDisconnect
  schedule.peakMinutesToWaitOnLogoff
  schedule.rampDownMinutesToWaitOnDisconnect
  schedule.rampDownMinutesToWaitOnLogoff
  schedule.offPeakMinutesToWaitOnDisconnect
  schedule.offPeakMinutesToWaitOnLogoff
]))
var personalScalingWaitValuesAreValid = !deployScalingPlan || !contains(hostPoolType, 'Personal') || empty(filter(personalScalingWaitValues, wait => wait < 0 || wait > 360))
  ? true
  : fail('Personal scaling disconnect and logoff wait values must be between 0 and 360 minutes.')

var personalScalingActions = flatten(map(scalingPlanPersonalSchedulesCustom, schedule => [
  schedule.rampUpActionOnDisconnect
  schedule.rampUpActionOnLogoff
  schedule.peakActionOnDisconnect
  schedule.peakActionOnLogoff
  schedule.rampDownActionOnDisconnect
  schedule.rampDownActionOnLogoff
  schedule.offPeakActionOnDisconnect
  schedule.offPeakActionOnLogoff
]))
var personalScalingHibernateIsValid = !deployScalingPlan || !contains(hostPoolType, 'Personal') || !contains(personalScalingActions, 'Hibernate') || hibernationEnabled && !deployFSLogixStorage && !fslogixConfigureSessionHosts
  ? true
  : fail('Personal scaling Hibernate actions require VM hibernation and are not supported when FSLogix is deployed or configured.')

var scalingPlanConfigurationIsValid = pooledScalingSchedulesAreValid && pooledScalingRampDownSettingsAreValid && personalScalingSchedulesAreValid && personalScalingWaitValuesAreValid && personalScalingHibernateIsValid

//  BATCH SESSION HOSTS
// The batching calculation is performed in the sessionHosts module to encapsulate deployment logic
//  BATCH AVAILABILITY SETS
// The following variables are used to determine the number of availability sets.
var maxAvSetMembers = 200 // This is the max number of session hosts that can be deployed in an availability set.
var beginAvSetRange = sessionHostIndex / maxAvSetMembers // This determines the availability set to start with.
var endAvSetRange = (sessionHostCount + sessionHostIndex) / maxAvSetMembers // This determines the availability set to end with.
var availabilitySetsCount = length(range(beginAvSetRange, (endAvSetRange - beginAvSetRange) + 1))

resource existingCredentialsKeyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = if (!empty(existingCredentialsKeyVaultResourceId)) {
  name: last(split(existingCredentialsKeyVaultResourceId, '/'))!
  scope: resourceGroup(split(existingCredentialsKeyVaultResourceId, '/')[2], split(existingCredentialsKeyVaultResourceId, '/')[4])
}

// Deployments

var hpBaseName = toLower(identifier)

// Explicit location inputs keep centralized naming independent of runtime resource lookups.
var effectiveNamingConvention = union(
  namingConvention,
  !empty(namingResourceTypeCodes) ? { resourceTypeCodes: namingResourceTypeCodes } : {},
  !empty(keyVaultNameOverride) ? { keyVaultNameOverride: keyVaultNameOverride } : {}
)

var naming = hostPoolNames(effectiveNamingConvention, hpBaseName, {
  subscriptionId: subscription().subscriptionId
  cloud: environment().name
  virtualMachinesLocation: virtualMachinesLocation
  controlPlaneLocation: controlPlaneLocation
  globalFeedLocation: avdPrivateLinkPrivateRoutes == 'All' ? controlPlaneLocation : ''
  existingFeedWorkspaceResourceId: existingFeedWorkspaceResourceId
  sharedServicesSubscriptionId: effectiveControlPlaneSubscription
})

var effectiveControlPlaneResourceGroup = naming.resourceGroupControlPlane
var effectiveHostsResourceGroup = naming.resourceGroupHosts
var effectiveStorageResourceGroup = naming.resourceGroupStorage

// ============================================================================
// Derived Variables
// All vars below depend on the naming convention block above.
// ============================================================================

// Resource Group ID tags — used on resources for cost management / chargeback
// Custom Tags for Host Pool
var hostsResourceGroupIdTag = {
  hostsResourceGroupId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${effectiveHostsResourceGroup}'
}
var storageResourceGroupIdTag = deployFSLogixStorage
  ? {
      storageResourceGroupId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${effectiveStorageResourceGroup}'
    }
  : {}

// Disk encryption set name — selects the right DES convention based on key management settings

// FSLogix storage configuration
var effectiveFslogixProfileStorageTier = fslogixStorageService != 'AzureNetAppFiles' || (fslogixProfileStorageRedundancy == 'LocallyRedundant' && fslogixProfileStorageBillingModel == 'Legacy' && fslogixOfficeStorageBillingModel == 'Inherit' && fslogixProfileProvisionedIops == 0 && fslogixProfileProvisionedThroughputMiBps == 0 && fslogixOfficeProvisionedIops == 0 && fslogixOfficeProvisionedThroughputMiBps == 0 && fslogixOfficeStorageTier == 'Inherit' && fslogixOfficeStorageRedundancy == 'Inherit' && fslogixOfficeShareSizeInGB == 0)
  ? fslogixProfileStorageTier
  : fail('Azure Files billing, redundancy and performance tuning cannot be used with Azure NetApp Files.')
var effectiveFslogixProfileStorageAccountNamePrefix = startsWith(fslogixStorageService, 'AzureNetAppFiles') && !empty(fslogixProfileStorageAccountNamePrefix)
  ? fail('Profile storage account prefix overrides apply only to Azure Files.')
  : !empty(fslogixProfileStorageAccountNamePrefix) ? fslogixProfileStorageAccountNamePrefix : naming.fslogixProfileStorageAccountNamePrefix
var effectiveFslogixOfficeStorageAccountNamePrefix = startsWith(fslogixStorageService, 'AzureNetAppFiles') && !empty(fslogixOfficeStorageAccountNamePrefix)
  ? fail('Office storage account prefix overrides apply only to Azure Files.')
  : !empty(fslogixOfficeStorageAccountNamePrefix) ? fslogixOfficeStorageAccountNamePrefix : naming.fslogixOfficeStorageAccountNamePrefix
var effectiveFslogixOfficeStorageBillingModel = fslogixOfficeStorageBillingModel == 'Inherit' ? fslogixProfileStorageBillingModel : fslogixOfficeStorageBillingModel == 'ProvisionedV2' ? 'ProvisionedV2' : 'Legacy'
var fslogixFileShareNames = fslogixShareNames(fslogixContainerType)
var fslogixOfficeEnabled = contains(fslogixContainerType, 'OfficeContainer')
var effectiveFslogixOfficeStorageTier = fslogixOfficeStorageTier == 'Inherit' ? effectiveFslogixProfileStorageTier : fslogixOfficeStorageTier
var effectiveFslogixOfficeStorageRedundancy = fslogixOfficeStorageRedundancy == 'Inherit' ? fslogixProfileStorageRedundancy : fslogixOfficeStorageRedundancy
var effectiveFslogixOfficeShareSizeInGB = fslogixOfficeShareSizeInGB == 0 ? fslogixProfileShareSizeInGB : fslogixOfficeShareSizeInGB
var fslogixStorageCount = identitySolution == 'EntraId' || fslogixShardOptions == 'None' ? 1 : length(fslogixUserGroups)
var effectiveFslogixExistingLocalProfileStorageAccountResourceIds = identitySolution == 'EntraId'
  ? take(fslogixExistingLocalProfileStorageAccountResourceIds, 1)
  : fslogixExistingLocalProfileStorageAccountResourceIds
var effectiveFslogixExistingRemoteProfileStorageAccountResourceIds = identitySolution == 'EntraId'
  ? take(fslogixExistingRemoteProfileStorageAccountResourceIds, 1)
  : fslogixExistingRemoteProfileStorageAccountResourceIds
var effectiveFslogixExistingLocalOfficeStorageAccountResourceIds = identitySolution == 'EntraId'
  ? take(fslogixExistingLocalOfficeStorageAccountResourceIds, 1)
  : fslogixExistingLocalOfficeStorageAccountResourceIds
var effectiveFslogixExistingRemoteOfficeStorageAccountResourceIds = identitySolution == 'EntraId'
  ? take(fslogixExistingRemoteOfficeStorageAccountResourceIds, 1)
  : fslogixExistingRemoteOfficeStorageAccountResourceIds
var existingFslogixProfileAccountIds = map(concat(
  deployFSLogixStorage ? map(range(0, fslogixStorageCount), i => resourceId(subscription().subscriptionId, effectiveStorageResourceGroup, 'Microsoft.Storage/storageAccounts', '${effectiveFslogixProfileStorageAccountNamePrefix}${padLeft(i + fslogixStorageIndex, 2, '0')}')) : fslogixExistingLocalProfileStorageAccountResourceIds,
  fslogixExistingRemoteProfileStorageAccountResourceIds
), id => toLower(id))
var existingFslogixOfficeAccountIds = map(concat(
  deployFSLogixStorage && fslogixOfficeEnabled ? map(range(0, fslogixStorageCount), i => resourceId(subscription().subscriptionId, effectiveStorageResourceGroup, 'Microsoft.Storage/storageAccounts', '${effectiveFslogixOfficeStorageAccountNamePrefix}${padLeft(i + fslogixStorageIndex, 2, '0')}')) : fslogixExistingLocalOfficeStorageAccountResourceIds,
  fslogixExistingRemoteOfficeStorageAccountResourceIds
), id => toLower(id))
var fslogixExistingOfficeStorageConfigurationIsValid = !fslogixConfigureSessionHosts || !startsWith(fslogixStorageService, 'AzureFiles') || !fslogixOfficeEnabled || ((deployFSLogixStorage || length(fslogixExistingLocalOfficeStorageAccountResourceIds) == length(fslogixExistingLocalProfileStorageAccountResourceIds)) && length(fslogixExistingRemoteOfficeStorageAccountResourceIds) == length(fslogixExistingRemoteProfileStorageAccountResourceIds) && empty(intersection(existingFslogixProfileAccountIds, existingFslogixOfficeAccountIds)) && length(existingFslogixProfileAccountIds) == length(union(existingFslogixProfileAccountIds, existingFslogixProfileAccountIds)) && length(existingFslogixOfficeAccountIds) == length(union(existingFslogixOfficeAccountIds, existingFslogixOfficeAccountIds)))
  ? true
  : fail('Office Azure Files containers require separate, non-overlapping Office account IDs paired one-for-one with each local and remote Profile array, in the same shard order. No Profile-account fallback or data migration is performed.')
var fslogixShardingConfigurationIsValid = validateObjectSpecificSettings(identitySolution, (deployFSLogixStorage || fslogixConfigureSessionHosts) && fslogixShardOptions == 'ShardOSS') && ((!deployFSLogixStorage && !fslogixConfigureSessionHosts) || identitySolution == 'EntraId' || fslogixShardOptions == 'None' || !empty(fslogixUserGroups))
  ? true
  : fail('fslogixUserGroups must contain at least one group when sharding is enabled.')
var fslogixCloudCacheShardingIsValid = validateCloudCacheSharding(
  fslogixConfigureSessionHosts,
  fslogixStorageService,
  fslogixShardOptions,
  fslogixContainerType,
  fslogixShardOptions == 'ShardOSS' ? map(fslogixUserGroups, group => group.name) : [],
  deployFSLogixStorage ? fslogixStorageCount : length(effectiveFslogixExistingLocalProfileStorageAccountResourceIds)
)
var fslogixExistingLocalStorageConfigurationIsValid = !fslogixConfigureSessionHosts || deployFSLogixStorage || !startsWith(fslogixStorageService, 'AzureFiles') || length(effectiveFslogixExistingLocalProfileStorageAccountResourceIds) == fslogixStorageCount
var fslogixExistingRemoteStorageConfigurationIsValid = !fslogixConfigureSessionHosts || !startsWith(fslogixStorageService, 'AzureFiles') || empty(effectiveFslogixExistingRemoteProfileStorageAccountResourceIds) || length(effectiveFslogixExistingRemoteProfileStorageAccountResourceIds) == fslogixStorageCount
var fslogixExistingStorageConfigurationIsValid = fslogixExistingLocalStorageConfigurationIsValid && fslogixExistingRemoteStorageConfigurationIsValid
  ? true
  : fail('Existing FSLogix Azure Files storage must include one local account, and when supplied one remote account, per shard. Storage Account Keys use one account per location.')
var fslogixExistingLocalNetAppConfigurationIsValid = !fslogixConfigureSessionHosts || deployFSLogixStorage || !startsWith(fslogixStorageService, 'AzureNetAppFiles') || length(fslogixExistingLocalNetAppVolumeResourceIds) == length(fslogixFileShareNames)
var fslogixExistingRemoteNetAppConfigurationIsValid = !fslogixConfigureSessionHosts || !startsWith(fslogixStorageService, 'AzureNetAppFiles') || empty(fslogixExistingRemoteNetAppVolumeResourceIds) || length(fslogixExistingRemoteNetAppVolumeResourceIds) == length(fslogixFileShareNames)
var fslogixExistingNetAppConfigurationIsValid = fslogixExistingLocalNetAppConfigurationIsValid && fslogixExistingRemoteNetAppConfigurationIsValid
  ? true
  : fail('Existing Azure NetApp Files storage must include one volume per FSLogix share, in profile-then-Office order. Remote volumes are optional but must follow the same rule when supplied.')

// NOTE: the name formula below must stay in sync with azureFiles.bicep: '${profileStorageAccountNamePrefix}${padLeft(i + storageIndex, 2, '0')}'
var fslLocalProfileStorageAccountNames = deployFSLogixStorage && startsWith(fslogixStorageService, 'AzureFiles')
  ? {
      fslLocalProfileStorageAccountNames: escapeArmArrayTag(string(map(
        range(0, fslogixStorageCount),
        i => '${effectiveFslogixProfileStorageAccountNamePrefix}${padLeft(i + fslogixStorageIndex, 2, '0')}'
      )))
    }
  : !empty(effectiveFslogixExistingLocalProfileStorageAccountResourceIds)
      ? {
          fslLocalProfileStorageAccountNames: escapeArmArrayTag(string(map(
            effectiveFslogixExistingLocalProfileStorageAccountResourceIds,
            id => last(split(id, '/'))
          )))
        }
      : {}
var fslRemoteProfileStorageAccountNames = !empty(effectiveFslogixExistingRemoteProfileStorageAccountResourceIds)
  ? {
      fslRemoteProfileStorageAccountNames: escapeArmArrayTag(string(map(
        effectiveFslogixExistingRemoteProfileStorageAccountResourceIds,
        id => last(split(id, '/'))
      )))
    }
  : {}
var fslLocalOfficeStorageAccountNames = fslogixOfficeEnabled && startsWith(fslogixStorageService, 'AzureFiles')
  ? (deployFSLogixStorage
      ? { fslLocalOfficeStorageAccountNames: escapeArmArrayTag(string(map(range(0, fslogixStorageCount), i => '${effectiveFslogixOfficeStorageAccountNamePrefix}${padLeft(i + fslogixStorageIndex, 2, '0')}'))) }
      : { fslLocalOfficeStorageAccountNames: escapeArmArrayTag(string(map(effectiveFslogixExistingLocalOfficeStorageAccountResourceIds, id => last(split(id, '/'))))) })
  : {}
var fslRemoteOfficeStorageAccountNames = fslogixOfficeEnabled && !empty(effectiveFslogixExistingRemoteOfficeStorageAccountResourceIds)
  ? { fslRemoteOfficeStorageAccountNames: escapeArmArrayTag(string(map(effectiveFslogixExistingRemoteOfficeStorageAccountResourceIds, id => last(split(id, '/'))))) }
  : {}
// NOTE: the resource ID path below must stay in sync with azureNetAppFiles.bicep scoped to effectiveStorageResourceGroup.
var fslLocalNetAppVolumeResourceIds = deployFSLogixStorage && startsWith(fslogixStorageService, 'AzureNetAppFiles')
  ? {
      fslLocalNetAppVolumeResourceIds: escapeArmArrayTag(string(map(
        fslogixFileShareNames,
        share =>
          '/subscriptions/${subscription().subscriptionId}/resourceGroups/${effectiveStorageResourceGroup}/providers/Microsoft.NetApp/netAppAccounts/${naming.netAppAccountName}/capacityPools/${naming.netAppCapacityPoolName}/volumes/${share}'
      )))
    }
  : !empty(fslogixExistingLocalNetAppVolumeResourceIds)
      ? { fslLocalNetAppVolumeResourceIds: escapeArmArrayTag(string(fslogixExistingLocalNetAppVolumeResourceIds)) }
      : {}
var fslRemoteNetAppVolumeResourceIds = !empty(fslogixExistingRemoteNetAppVolumeResourceIds)
  ? { fslRemoteNetAppVolumeResourceIds: escapeArmArrayTag(string(fslogixExistingRemoteNetAppVolumeResourceIds)) }
  : {}

// FSLogix configuration tags for hosts resource group.
// Applied whenever any storage is associated (deployed or existing) so that the hosts RG
// carries the configuration for future reference.
var hasAssociatedFslStorage = deployFSLogixStorage || !empty(effectiveFslogixExistingLocalProfileStorageAccountResourceIds) || !empty(fslogixExistingLocalNetAppVolumeResourceIds)
var fslogixConfigurationTags = hasAssociatedFslStorage
  ? union(
      { fslContainerType: fslogixContainerType },
      { fslContainerSizeInMBs: fslogixSizeInMBs },
      { fslStorageService: fslogixStorageService },
      { fslSharding: fslogixShardOptions },
      fslLocalProfileStorageAccountNames,
      fslRemoteProfileStorageAccountNames,
      fslLocalOfficeStorageAccountNames,
      fslRemoteOfficeStorageAccountNames,
      fslLocalNetAppVolumeResourceIds,
      fslRemoteNetAppVolumeResourceIds
    )
  : {}

// Disk encryption set name — selects the right DES convention based on key management settings
var diskEncryptionSetName = confidentialVMOSDiskEncryption
  ? naming.diskEncryptionSetNameConfidentialVMs
  : startsWith(keyManagementDisks, 'CustomerManaged')
      ? naming.diskEncryptionSetNameCustomerManaged
      : contains(keyManagementDisks, 'PlatformManagedAndCustomerManaged')
          ? naming.diskEncryptionSetNamePlatformAndCustomerManaged
          : null

// Automatically enable Microsoft Entra single sign-on (enablerdsaadauth:i:1) for Entra-joined
// session hosts while preserving custom properties, avoiding duplicates, and respecting any
// explicitly supplied enablerdsaadauth entry (for example enablerdsaadauth:i:0).
var normalizedHostPoolRDPProperties = trim(hostPoolRDPProperties)
var hostPoolRDPPropertyEntries = filter(
  map(split(normalizedHostPoolRDPProperties, ';'), entry => trim(entry)),
  entry => !empty(entry)
)
var hasExplicitEntraSsoRdpProperty = !empty(filter(
  hostPoolRDPPropertyEntries,
  entry => startsWith(toLower(entry), 'enablerdsaadauth:')
))
var effectiveHostPoolRDPProperties = contains(identitySolution, 'DomainServices') || hasExplicitEntraSsoRdpProperty
  ? hostPoolRDPProperties
  : empty(hostPoolRDPPropertyEntries)
      ? 'enablerdsaadauth:i:1;'
      : '${join(hostPoolRDPPropertyEntries, ';')};enablerdsaadauth:i:1;'

// VM configuration tags — stamped on the hosts RG for operational reference
var vmIntuneEnrollment = contains(identitySolution, 'DomainServices') ? {} : { vmIntuneEnrollment: intuneEnrollment }
var vmDomain = contains(identitySolution, 'DomainServices') && !empty(domainName) ? { vmDomain: domainName } : {}
var vmOU = contains(identitySolution, 'DomainServices') && !empty(vmOUPath) ? { vmOUPath: vmOUPath } : {}
var vmCustomImageId = empty(customImageResourceId) ? {} : { vmCustomImageId: customImageResourceId }
var vmImagePublisher = !empty(customImageResourceId) || empty(imagePublisher) ? {} : { vmImagePublisher: imagePublisher }
var vmImageOffer = !empty(customImageResourceId) || empty(imageOffer) ? {} : { vmImageOffer: imageOffer }
var vmImageSku = !empty(customImageResourceId) || empty(imageSku) ? {} : { vmImageSku: imageSku }
var vmDiskEncryptionSetName = empty(diskEncryptionSetName) ? {} : { vmDiskEncryptionSetName: diskEncryptionSetName }

// VM configuration tags for hosts resource group
var vmConfigurationTags = union(
  {
    vmIdentityType: identitySolution
    vmEnableCloudKerberosTicketRetrieval: enableCloudKerberosTicketRetrieval
    vmNamePrefix: virtualMachineNamePrefix
    vmIndexPadding: vmNameIndexLength
    vmOSDiskType: diskSku
    vmDiskSizeGB: diskSizeGB
    vmSize: virtualMachineSize
    vmAvailability: availability == 'AvailabilityZones'
      ? 'Availability Zones'
      : availability == 'AvailabilitySets' ? 'Availability Sets' : 'No infrastructure redundancy required'
    vmEncryptionAtHost: encryptionAtHost
    vmAcceleratedNetworking: enableAcceleratedNetworking
    vmIPv6: enableIPv6
    vmHibernate: hibernationEnabled
    vmSecurityType: securityType
    vmSecureBoot: secureBootEnabled
    vmVirtualTPM: vTpmEnabled
    vmIntegrityMonitoring: integrityMonitoring
    vmSubnetId: virtualMachineSubnetResourceId
    virtualMachineNameConv: naming.virtualMachineNameConv
    virtualMachineDiskNameConv: naming.virtualMachineDiskNameConv
    virtualMachineNicNameConv: naming.virtualMachineNicNameConv
    availabilitySetNameConv: naming.availabilitySetNameConv
  },
  vmDomain,
  vmOU,
  vmCustomImageId,
  vmImagePublisher,
  vmImageOffer,
  vmImageSku,
  vmIntuneEnrollment,
  vmDiskEncryptionSetName
)

// Resource Groups
module sharedOperationsResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deploySharedOperationsResourceGroup) {
  scope: subscription(effectiveControlPlaneSubscription)
  params: {
    location: virtualMachinesLocation
    name: sharedOperationsResourceGroupName
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module sharedMonitoringResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deploySharedMonitoring) {
  scope: subscription(effectiveMonitoringSubscription)
  params: {
    location: virtualMachinesLocation
    name: sharedMonitoringResourceGroupName
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module deploymentResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (createDeploymentVm) {
  params: {
    location: virtualMachinesLocation
    name: naming.resourceGroupDeployment
    tags: union(tags[?'Microsoft.Resources/resourceGroups'] ?? {}, {
      'cm-resource-parent': '${subscription().id}/resourceGroups/${effectiveControlPlaneResourceGroup}/providers/Microsoft.DesktopVirtualization/hostpools/${naming.hostPoolName}'
    })
  }
}

module controlPlaneResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (createFeedWorkspace) {
  scope: subscription(effectiveControlPlaneSubscription)
  params: {
    location: controlPlaneLocation
    name: effectiveControlPlaneResourceGroup
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module hostsResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = {
  params: {
    location: sessionHostLoginRoleConfigurationIsValid && deploymentVmDomainJoinIsValid ? virtualMachinesLocation : virtualMachinesLocation
    name: effectiveHostsResourceGroup
    tags: union(tags[?'Microsoft.Resources/resourceGroups'] ?? {}, vmConfigurationTags, fslogixConfigurationTags, {
      'cm-resource-parent': '${subscription().id}/resourceGroups/${effectiveControlPlaneResourceGroup}/providers/Microsoft.DesktopVirtualization/hostpools/${naming.hostPoolName}'
    })
  }
}

module storageResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deployFSLogixStorage) {
  params: {
    location: virtualMachinesLocation
    name: effectiveStorageResourceGroup
    tags: union(tags[?'Microsoft.Resources/resourceGroups'] ?? {}, {
      'cm-resource-parent': '${subscription().id}/resourceGroups/${effectiveControlPlaneResourceGroup}/providers/Microsoft.DesktopVirtualization/hostpools/${naming.hostPoolName}'
    })
  }
}

// PowerOn/PowerOff/Restart VM Run Command permissions for AVD Service Principal
module avdServicePrincipalRbac '../shared/modules/orchestration/avdServicePrincipalRbac.bicep' = [
  for (subId, i) in rbacSubs: if (!empty(avdObjectId) && (deployScalingPlan || startVMOnConnect)) {
    scope: subscription(subId)
    params: {
      avdServicePrincipalObjectId: avdObjectId
      scalingMethod: deployScalingPlan ? 'PowerManage' : 'None'
      startVMOnConnect: startVMOnConnect
    }
  }
]

module sessionHostLoginRoleDefinition 'modules/rbac/sessionHostLoginRoleDefinition.bicep' = if (!contains(identitySolution, 'DomainServices') && sessionHostLoginRole == 'CreateCustomRole') {
  params: {}
}

// Session-host sign-in role for Entra ID-joined session hosts
module roleAssignment_VirtualMachineUserLogin 'modules/rbac/vmUserLoginAssignments.bicep' = if (!contains(identitySolution, 'DomainServices')) {
  params: {
    resourceGroupHosts: effectiveHostsResourceGroup
    appGroupSecurityGroups: map(appGroupSecurityGroups, group => group.id)
    roleDefinitionId: sessionHostLoginRole == 'VirtualMachineUserLogin'
      ? 'fb879df8-f326-4884-b1cf-06f3ad86be52'
      : sessionHostLoginRole == 'CreateCustomRole'
          ? sessionHostLoginRoleDefinition!.outputs.roleDefinitionId
          : contains(toLower(existingSessionHostLoginRoleId), '/providers/microsoft.authorization/roledefinitions/')
            ? existingSessionHostLoginRoleId
            : subscriptionResourceId('Microsoft.Authorization/roleDefinitions', last(split(existingSessionHostLoginRoleId, '/')))
  }
  dependsOn: [
    hostsResourceGroup
  ]
}

// Deployment VM for Prerequisites
module deploymentHelper '../shared/modules/orchestration/deploymentHelper/deploy.bicep' = if (createDeploymentVm) {
  params: {
    confidentialVMOSDiskEncryption: confidentialVMOSDiskEncryption
    deploymentVmSize: deploymentVmSize
    desktopFriendlyName: desktopFriendlyName
    diskEncryptionSetResourceId: deployDiskCmk ? virtualMachinesDiskCmk!.outputs.diskEncryptionSetResourceId : ''
    #disable-next-line BCP422
    domainJoinUserPassword: contains(identitySolution, 'DomainServices')
      ? !empty(domainJoinUserPassword)
          ? domainJoinUserPassword
          : !empty(existingCredentialsKeyVaultResourceId) ? existingCredentialsKeyVault!.getSecret('DomainJoinUserPassword') : ''
      : ''
    #disable-next-line BCP422
    domainJoinUserPrincipalName: contains(identitySolution, 'DomainServices')
      ? !empty(domainJoinUserPrincipalName)
          ? domainJoinUserPrincipalName
          : !empty(existingCredentialsKeyVaultResourceId) ? existingCredentialsKeyVault!.getSecret('DomainJoinUserPrincipalName') : ''
      : ''
    domainName: domainName
    domainJoinDeploymentVirtualMachine: domainJoinDeploymentVirtualMachine || fslogixStorageService == 'AzureNetAppFiles'
    encryptionAtHost: encryptionAtHost
    fslogix: deployFSLogixStorage
    fslogixAppUpdateUserAssignedIdentityResourceId: fslogixAppUpdateUserAssignedIdentityResourceId
    hostPoolName: naming.hostPoolName
    identitySolution: identitySolution
    keyManagementDisks: keyManagementDisks
    location: virtualMachinesLocation
    ouPath: vmOUPath
    resourceGroupControlPlane: effectiveControlPlaneResourceGroup
    resourceGroupDeployment: naming.resourceGroupDeployment
    resourceGroupHosts: effectiveHostsResourceGroup
    // When an existing KV is provided it lives in a pre-existing RG; use that RG for the
    // KeyVaultCryptoOfficer / RBACAdmin role assignments instead of the calculated operations
    // RG name, which may not exist if no inline KV or Recovery Services vault is being deployed.
    resourceGroupSecurity: !empty(effectiveEncryptionKeyVaultResourceId)
      ? split(effectiveEncryptionKeyVaultResourceId, '/')[4]
      : naming.resourceGroupOperations
    resourceGroupStorage: effectiveStorageResourceGroup
    tags: tags
    userAssignedIdentityNameConv: naming.userAssignedIdentityNameConv
    virtualMachineName: naming.depVirtualMachineName
    virtualMachineNICName: naming.depVirtualMachineNicName
    virtualMachineDiskName: naming.depVirtualMachineDiskName
    virtualMachineSubnetResourceId: virtualMachineSubnetResourceId
    #disable-next-line BCP422
    virtualMachineAdminUserName: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminUserName')
      : virtualMachineAdminUserName
    #disable-next-line BCP422
    virtualMachineAdminPassword: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminPassword')
      : virtualMachineAdminPassword
  }
  dependsOn: [
    deploymentResourceGroup
  ]
}

var effectiveEncryptionKeyVaultUri = !empty(effectiveEncryptionKeyVaultResourceId)
  ? 'https://${last(split(effectiveEncryptionKeyVaultResourceId, '/'))}${environment().suffixes.keyvaultDns}/'
  : ''

// Disk CMK: DES + key + role assignment — runs in parallel with monitoring/controlPlane,
// giving sufficient RBAC propagation buffer before sessionHosts needs the DES.
// Confidential VM disk encryption is handled separately by cvmDiskCmk below.
module virtualMachinesDiskCmk '../shared/modules/orchestration/customerManagedKeys/diskCmk.bicep' = if (deployDiskCmk) {
  params: {
    resourceGroupName: effectiveHostsResourceGroup
    keyVaultResourceId: effectiveEncryptionKeyVaultResourceId
    keyManagementType: contains(keyManagementDisks, 'HSM')
      ? (contains(keyManagementDisks, 'Platform') ? 'PlatformManagedAndCustomerManagedHSM' : 'CustomerManagedHSM')
      : (contains(keyManagementDisks, 'Platform') ? 'PlatformManagedAndCustomerManaged' : 'CustomerManaged')
    keyExpirationInDays: keyExpirationInDays
    location: virtualMachinesLocation
    tags: tags
    parentResourceId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${effectiveControlPlaneResourceGroup}/providers/Microsoft.DesktopVirtualization/hostPools/${naming.hostPoolName}'
    keyName: naming.encryptionKeyNameVMs
    diskEncryptionSetName: !contains(keyManagementDisks, 'Platform')
      ? naming.diskEncryptionSetNameCustomerManaged
      : naming.diskEncryptionSetNamePlatformAndCustomerManaged
  }
  dependsOn: [
    hostsResourceGroup
  ]
}

// CVM CMK: two-step flow — Run Command creates the key with a release policy (Key Vault data plane),
// then the shared CMK module creates the DES + role assignments (ARM, skipKeyCreation=true).
// Must run after deploymentHelper so the deployment VM and its Key Vault Crypto Officer role
// assignment are in place before the Run Command executes.
module cvmDiskCmk 'modules/cmk/cvmDiskCmk.bicep' = if (deployCvmDiskCmk) {
  params: {
    resourceGroupHosts: effectiveHostsResourceGroup
    resourceGroupDeployment: naming.resourceGroupDeployment
    keyVaultResourceId: effectiveEncryptionKeyVaultResourceId
    keyVaultUri: effectiveEncryptionKeyVaultUri
    keyName: naming.encryptionKeyNameConfidentialVMs
    diskEncryptionSetName: naming.diskEncryptionSetNameConfidentialVMs
    confidentialVMOrchestratorObjectId: confidentialVMOrchestratorObjectId
    deploymentVirtualMachineName: deploymentHelper!.outputs.virtualMachineName
    deploymentUserAssignedIdentityClientId: deploymentHelper!.outputs.deploymentUserAssignedIdentityClientId
    location: virtualMachinesLocation
    tags: tags
    hostPoolResourceId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${effectiveControlPlaneResourceGroup}/providers/Microsoft.DesktopVirtualization/hostPools/${naming.hostPoolName}'
  }
  dependsOn: [
    hostsResourceGroup
  ]
}

// Effective DES resource ID: inline disk CMK or CVM CMK output, or empty when platform-managed.
var effectiveDiskEncryptionSetResourceId = deployDiskCmk
  ? virtualMachinesDiskCmk!.outputs.diskEncryptionSetResourceId
  : deployCvmDiskCmk ? cvmDiskCmk!.outputs.diskEncryptionSetResourceId : ''

// Storage CMK: UAI + keys + role assignments for FSLogix AzureFiles storage accounts.
// Runs in parallel with monitoring/controlPlane so role assignments propagate before azureFiles deploys.
module storageCmk '../shared/modules/orchestration/customerManagedKeys/storageCmk.bicep' = if (deployStorageCmk) {
  params: {
    resourceGroupName: effectiveStorageResourceGroup
    keyVaultResourceId: effectiveEncryptionKeyVaultResourceId
    keyManagementType: contains(keyManagementStorage, 'HSM') ? 'CustomerManagedHSM' : 'CustomerManaged'
    keyExpirationInDays: keyExpirationInDays
    location: virtualMachinesLocation
    tags: tags
    parentResourceId: '/subscriptions/${subscription().subscriptionId}/resourceGroups/${effectiveControlPlaneResourceGroup}/providers/Microsoft.DesktopVirtualization/hostPools/${naming.hostPoolName}'
    storageKeyNames: concat(
      map(range(0, fslogixStorageCount), i => replace(naming.encryptionKeyNameFSLogixProfile, '##', padLeft(i + fslogixStorageIndex, 2, '0'))),
      fslogixOfficeEnabled ? map(range(0, fslogixStorageCount), i => replace(naming.encryptionKeyNameFSLogixOffice, '##', padLeft(i + fslogixStorageIndex, 2, '0'))) : []
    )
    identityName: replace(naming.userAssignedIdentityNameConv, 'TOKEN', 'storage${naming.delimiter}cmk')
  }
  dependsOn: [
    storageResourceGroup
  ]
}

var effectiveLogAnalyticsWorkspaceResourceId = enableMonitoring ? sharedLogAnalyticsWorkspaceResourceId : ''
var effectiveAvdInsightsDataCollectionRuleResourceId = enableMonitoring ? sharedDataCollectionRuleResourceId : ''
var effectiveDataCollectionEndpointResourceId = enableMonitoring ? sharedDataCollectionEndpointResourceId : ''

// AVD Control Plane Resources: workspace, host pool, and desktop application group
module controlPlane 'modules/control-plane/controlPlane.bicep' = {
  scope: subscription(effectiveControlPlaneSubscription)
  params: {
    appGroupSecurityGroups: map(appGroupSecurityGroups, group => group.id)
    avdPrivateDnsZoneResourceId: avdPrivateDnsZoneResourceId
    avdPrivateLinkPrivateRoutes: hostPoolPrivateLinkPrivateRoutes
    controlPlaneRegion: controlPlaneLocation
    deployScalingPlan: deployScalingPlan
    deploymentUserAssignedIdentityClientId: createDeploymentVm
      ? deploymentHelper!.outputs.deploymentUserAssignedIdentityClientId
      : ''
    deploymentVirtualMachineName: createDeploymentVm ? deploymentHelper!.outputs.virtualMachineName : ''
    desktopApplicationGroupName: naming.desktopApplicationGroupName
    desktopFriendlyName: desktopFriendlyName
    enableMonitoring: enableMonitoring
    existingFeedWorkspaceResourceId: sharedWorkspaceResourceId
    hostPoolCustomTags: union(hostsResourceGroupIdTag, storageResourceGroupIdTag, {
      hpIdentifier: hpBaseName
      hpNamingConvention: string({
        components: namingConvention.?components ?? ['resourceType', 'workload', 'purpose', 'location']
        delimiter: namingConvention.?delimiter ?? '-'
        workload: !empty(namingConvention.?workload ?? '') ? namingConvention.?workload ?? 'avd' : 'avd'
        vmsLocationAbbreviation: naming.vmLocationAbbreviation
      })
    })
    hostPoolMaxSessionLimit: hostPoolMaxSessionLimit
    hostPoolName: naming.hostPoolName
    hostPoolPrivateEndpointSubnetResourceId: avdPrivateEndpointSubnets.avdHostPool
    hostPoolPublicNetworkAccess: hostPoolPublicNetworkAccess
    hostPoolRDPProperties: effectiveHostPoolRDPProperties
    hostPoolType: hostPoolType
    hostPoolValidationEnvironment: hostPoolValidationEnvironment
    hostPoolVmTemplate: hostPoolVmTemplate
    virtualMachinesRegion: virtualMachinesLocation
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    resourceGroupControlPlane: effectiveControlPlaneResourceGroup
    resourceGroupDeployment: naming.resourceGroupDeployment
    scalingPlanName: naming.scalingPlanName
    scalingPlanPooledSchedules: scalingPlanSchedules
    scalingPlanPersonalSchedules: scalingPlanPersonalSchedulesCustom
    scalingPlanExclusionTag: scalingPlanExclusionTag
    startVMOnConnect: startVMOnConnect
    tags: tags
    virtualMachinesTimeZone: scalingPlanConfigurationIsValid ? virtualMachinesTimeZone : virtualMachinesTimeZone
  }
  dependsOn: [
    avdServicePrincipalRbac
    controlPlaneResourceGroup
  ]
}

// VM Recovery Services: vault deployment is handled inside modules/hosts/hosts.bicep.
var deployRecoveryServices = recoveryServices && contains(hostPoolType, 'Personal')

var effectiveFilesBackupVaultResourceId = deployRecoveryServicesAzureFiles ? sharedFilesBackupVaultResourceId : ''
var effectiveFilesBackupPolicyName = deployRecoveryServicesAzureFiles
  ? (deploySharedFilesBackup ? sharedFilesBackup!.outputs.fileShareBackupPolicyName : existingFilesBackupPolicyName)
  : ''
var effectiveFilesBackupPolicyResourceId = deployRecoveryServicesAzureFiles
  ? '${effectiveFilesBackupVaultResourceId}/backupPolicies/${effectiveFilesBackupPolicyName}'
  : ''

// FSLogix Storage
module fslogix '../shared/modules/orchestration/fslogix/fslogix.bicep' = if (deployFSLogixStorage && split(hostPoolType, ' ')[0] == 'Pooled') {
  params: {
    activeDirectoryConnection: existingSharedActiveDirectoryConnection
    appUpdateUserAssignedIdentityResourceId: fslogixAppUpdateUserAssignedIdentityResourceId
    filePrivateDnsZoneResourceId: azureFilesPrivateDnsZoneResourceId
    deploymentUserAssignedIdentityClientId: createDeploymentVm
      ? deploymentHelper!.outputs.deploymentUserAssignedIdentityClientId
      : ''
    deploymentVirtualMachineName: createDeploymentVm ? deploymentHelper!.outputs.virtualMachineName : ''
    #disable-next-line BCP422
    domainJoinUserPassword: contains(identitySolution, 'DomainServices')
      ? !empty(domainJoinUserPassword)
          ? domainJoinUserPassword
          : !empty(existingCredentialsKeyVaultResourceId) ? existingCredentialsKeyVault!.getSecret('DomainJoinUserPassword') : ''
      : ''
    #disable-next-line BCP422
    domainJoinUserPrincipalName: contains(identitySolution, 'DomainServices')
      ? !empty(domainJoinUserPrincipalName)
          ? domainJoinUserPrincipalName
          : !empty(existingCredentialsKeyVaultResourceId) ? existingCredentialsKeyVault!.getSecret('DomainJoinUserPrincipalName') : ''
      : ''
    domainName: domainName
    encryptionKeyVaultUri: effectiveEncryptionKeyVaultUri
    fslogixAdminGroups: fslogixAdminGroups
    fslogixProfileEncryptionKeyNameConv: naming.encryptionKeyNameFSLogixProfile
    officeEncryptionKeyNameConv: naming.encryptionKeyNameFSLogixOffice
    fslogixContainerType: fslogixContainerType
    fslogixShardOptions: fslogixShardOptions
    fslogixUserGroups: fslogixUserGroups
    hostPoolResourceId: controlPlane!.outputs.hostPoolResourceId
    identitySolution: identitySolution
    keyManagementStorageAccounts: keyManagementStorage
    location: virtualMachinesLocation
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    netAppVolumesSubnetResourceId: netAppVolumesSubnetResourceId
    netAppAccountName: naming.netAppAccountName
    netAppCapacityPoolName: naming.netAppCapacityPoolName
    ouPath: empty(fslogixOUPath) ? vmOUPath : fslogixOUPath
    storagePrivateEndpoint: storagePrivateEndpoint
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    storagePrivateEndpointSubnetResourceId: storagePrivateEndpointSubnet
    resourceGroupDeployment: naming.resourceGroupDeployment
    resourceGroupStorage: effectiveStorageResourceGroup
    profileShareSizeInGB: fslogixProfileShareSizeInGB
    profileStorageBillingModel: fslogixProfileStorageBillingModel
    officeStorageBillingModel: effectiveFslogixOfficeStorageBillingModel
    profileProvisionedIops: fslogixProfileProvisionedIops
    profileProvisionedThroughputMiBps: fslogixProfileProvisionedThroughputMiBps
    officeProvisionedIops: fslogixOfficeProvisionedIops
    officeProvisionedThroughputMiBps: fslogixOfficeProvisionedThroughputMiBps
    smbServerLocation: naming.vmsLocAbbr
    profileStorageAccountNamePrefix: effectiveFslogixProfileStorageAccountNamePrefix
    officeStorageAccountNamePrefix: effectiveFslogixOfficeStorageAccountNamePrefix
    officeStorageTier: effectiveFslogixOfficeStorageTier
    officeStorageRedundancy: effectiveFslogixOfficeStorageRedundancy
    officeShareSizeInGB: effectiveFslogixOfficeShareSizeInGB
    storageCount: fslogixShardingConfigurationIsValid && fslogixCloudCacheShardingIsValid ? fslogixStorageCount : fslogixStorageCount
    storageIndex: fslogixStorageIndex
    profileStorageTier: effectiveFslogixProfileStorageTier
    profileStorageRedundancy: fslogixProfileStorageRedundancy
    netAppServiceLevel: fslogixNetAppServiceLevel
    storageSolution: fslogixStorageService
    storagePublicNetworkAccess: storagePublicNetworkAccess
    storagePermittedIPs: storagePermittedIPs
    storageServiceEndpointSubnetResourceIds: storageServiceEndpointSubnetResourceIds
    tags: tags
    encryptionUserAssignedIdentityResourceId: deployStorageCmk ? storageCmk!.outputs.storageEncryptionIdentityResourceId : ''
    fslogixSoftDeleteRetentionDays: fslogixSoftDeleteRetentionDays
    recoveryServicesVaultResourceId: deployRecoveryServicesAzureFiles ? effectiveFilesBackupVaultResourceId : ''
    fileSharePolicyName: effectiveFilesBackupPolicyName
  }
  dependsOn: [
    storageResourceGroup
  ]
}

// Session Hosts
module diskAccess 'modules/hosts/modules/diskAccess.bicep' = if (deployDiskAccessResource) {
  params: {
    resourceGroupHosts: effectiveHostsResourceGroup
    diskAccessName: naming.diskAccessName
    location: virtualMachinesLocation
    hostPoolResourceId: controlPlane!.outputs.hostPoolResourceId
    tags: tags
    deployPrivateEndpoint: diskPrivateEndpoint
    privateEndpointSubnetResourceId: diskPrivateEndpointSubnet
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    blobPrivateDnsZoneResourceId: blobPrivateDnsZoneResourceId
  }
}

module sessionHosts 'modules/hosts/hosts.bicep' = {
  params: {
    resourceGroupHosts: effectiveHostsResourceGroup
    agentBootLoaderDownloadUrl: agentBootLoaderDownloadUrl
    agentDownloadUrl: agentDownloadUrl
    artifactsContainerUri: artifactsContainerUri
    artifactsUserAssignedIdentityResourceId: artifactsUserAssignedIdentityResourceId
    avdInsightsDataCollectionRulesResourceId: effectiveAvdInsightsDataCollectionRuleResourceId
    availability: availability
    availabilitySetNameConv: naming.availabilitySetNameConv
    availabilitySetsCount: availabilitySetsCount
    availabilitySetsIndex: beginAvSetRange
    availabilityZones: availabilityZones
    confidentialVMOSDiskEncryption: confidentialVMOSDiskEncryption
    customImageResourceId: customImageResourceId
    customImageLicenseType: customImageLicenseType
    dataCollectionEndpointResourceId: effectiveDataCollectionEndpointResourceId
    dedicatedHostGroupResourceId: dedicatedHostGroupResourceId
    dedicatedHostResourceId: dedicatedHostResourceId
    diskAccessId: effectiveDiskAccessId
    diskSizeGB: diskSizeGB
    diskSku: diskSku
    #disable-next-line BCP422
    domainJoinUserPassword: contains(identitySolution, 'DomainServices')
      ? !empty(domainJoinUserPassword)
          ? domainJoinUserPassword
          : !empty(existingCredentialsKeyVaultResourceId) ? existingCredentialsKeyVault!.getSecret('DomainJoinUserPassword') : ''
      : ''
    #disable-next-line BCP422
    domainJoinUserPrincipalName: contains(identitySolution, 'DomainServices')
      ? !empty(domainJoinUserPrincipalName)
          ? domainJoinUserPrincipalName
          : !empty(existingCredentialsKeyVaultResourceId) ? existingCredentialsKeyVault!.getSecret('DomainJoinUserPrincipalName') : ''
      : ''
    domainName: domainName
    enableAcceleratedNetworking: enableAcceleratedNetworking
    enableIPv6: enableIPv6
    enableMonitoring: enableMonitoring
    encryptionAtHost: encryptionAtHost
    diskEncryptionSetResourceId: effectiveDiskEncryptionSetResourceId
    fslogixConfigureSessionHosts: fslogixShardingConfigurationIsValid && fslogixCloudCacheShardingIsValid && fslogixExistingStorageConfigurationIsValid && fslogixExistingNetAppConfigurationIsValid && fslogixExistingOfficeStorageConfigurationIsValid
      ? fslogixConfigureSessionHosts
      : fslogixConfigureSessionHosts
    fslogixContainerType: fslogixContainerType
    fslogixLocalProfileStorageAccountResourceIds: deployFSLogixStorage
      ? fslogix!.outputs.profileStorageAccountResourceIds
      : effectiveFslogixExistingLocalProfileStorageAccountResourceIds
    fslogixLocalOfficeStorageAccountResourceIds: deployFSLogixStorage
      ? fslogix!.outputs.officeStorageAccountResourceIds
      : effectiveFslogixExistingLocalOfficeStorageAccountResourceIds
    fslogixLocalNetAppVolumeResourceIds: deployFSLogixStorage
      ? fslogix!.outputs.netAppVolumeResourceIds
      : fslogixExistingLocalNetAppVolumeResourceIds
    fslogixOSSGroups: fslogixShardOptions == 'ShardOSS' ? map(fslogixUserGroups, group => group.name) : []
    fslogixRemoteNetAppVolumeResourceIds: fslogixExistingRemoteNetAppVolumeResourceIds
    fslogixRemoteProfileStorageAccountResourceIds: effectiveFslogixExistingRemoteProfileStorageAccountResourceIds
    fslogixRemoteOfficeStorageAccountResourceIds: effectiveFslogixExistingRemoteOfficeStorageAccountResourceIds
    fslogixSizeInMBs: fslogixSizeInMBs
    fslogixStorageService: fslogixStorageService
    hibernationEnabled: hibernationEnabled
    hostPoolResourceId: controlPlane!.outputs.hostPoolResourceId
    identitySolution: identitySolution
    enableCloudKerberosTicketRetrieval: enableCloudKerberosTicketRetrieval
    imageOffer: imageOffer
    imagePublisher: imagePublisher
    imageSku: imageSku
    integrityMonitoring: integrityMonitoring
    intuneEnrollment: intuneEnrollment
    location: virtualMachinesLocation
    virtualMachineDiskNameConv: naming.virtualMachineDiskNameConv
    ouPath: vmOUPath
    virtualMachineNicNameConv: naming.virtualMachineNicNameConv
    securityType: securityType
    secureBootEnabled: secureBootEnabled
    sessionHostCount: sessionHostCount
    sessionHostCustomizations: sessionHostCustomizations
    sessionHostIndex: sessionHostIndex
    vmNameIndexLength: vmNameIndexLength
    subnetResourceId: virtualMachineSubnetResourceId
    tags: tags
    timeZone: virtualMachinesTimeZone
    #disable-next-line BCP422
    virtualMachineAdminPassword: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminPassword')
      : virtualMachineAdminPassword
    #disable-next-line BCP422
    virtualMachineAdminUserName: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminUserName')
      : virtualMachineAdminUserName
    virtualMachineNameConv: naming.virtualMachineNameConv
    virtualMachineNamePrefix: virtualMachineNamePrefix
    virtualMachineSize: virtualMachineSize
    vTpmEnabled: vTpmEnabled
    // VM backup — vault is deployed inside hosts.bicep when deployRecoveryServices is true.
    deployRecoveryServices: deployRecoveryServices
    createVault: empty(existingVmBackupVaultResourceId)
    existingVmBackupVaultResourceId: existingVmBackupVaultResourceId
    vaultName: naming.recoveryServicesVaultNameVMs
    vaultStorageRedundancy: recoveryServicesVaultStorageRedundancy
    backupRetentionDays: backupRetentionDays
    keyManagementType: keyManagementRecoveryServicesVault
    keyExpirationInDays: keyExpirationInDays
    encryptionKeyVaultResourceId: effectiveEncryptionKeyVaultResourceId
    encryptionKeyVaultUri: effectiveEncryptionKeyVaultUri
    encryptionKeyName: naming.encryptionKeyNameRecoveryServices
    vaultPublicNetworkAccess: backupPublicNetworkAccess
    deployBackupPrivateEndpoints: backupPrivateEndpoint
    backupPrivateDnsZoneIntegration: backupPrivateDnsZoneIntegration
    vaultPrivateEndpointSubnetResourceId: backupPrivateEndpointSubnet
    backupPrivateDnsZoneResourceId: backupPrivateDnsZoneResourceId
    blobPrivateDnsZoneResourceId: blobPrivateDnsZoneResourceId
    queuePrivateDnsZoneResourceId: queuePrivateDnsZoneResourceId
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
  }
  dependsOn: [
    hostsResourceGroup
  ]
}

// Clean Up Deployment VM and Role Assignments
module cleanupDeploymentHelper '../shared/modules/orchestration/deploymentHelper/cleanup.bicep' = if (createDeploymentVm) {
  params: {
    location: virtualMachinesLocation
    resourceGroupDeployment: naming.resourceGroupDeployment
    resourceGroupHosts: effectiveHostsResourceGroup
    userAssignedIdentityClientId: createDeploymentVm
      ? deploymentHelper!.outputs.deploymentUserAssignedIdentityClientId
      : ''
    deploymentVirtualMachineName: createDeploymentVm ? deploymentHelper!.outputs.virtualMachineName : ''
    roleAssignmentIds: createDeploymentVm
      ? deploymentHelper!.outputs.deploymentUserAssignedIdentityRoleAssignmentIds
      : []
    virtualMachineNames: sessionHosts.outputs.virtualMachineNames
  }
}

// Outputs
output hostPoolResourceId string = controlPlane!.outputs.hostPoolResourceId
output workspaceResourceId string = empty(sharedWorkspaceResourceId)
  ? controlPlane!.outputs.workspaceResourceId
  : sharedWorkspaceResourceId
output credentialsKeyVaultResourceId string = effectiveCredentialsKeyVaultResourceId
output encryptionKeyVaultResourceId string = effectiveEncryptionKeyVaultResourceId
output logAnalyticsWorkspaceResourceId string = effectiveLogAnalyticsWorkspaceResourceId
output avdInsightsDataCollectionRuleResourceId string = effectiveAvdInsightsDataCollectionRuleResourceId
output dataCollectionEndpointResourceId string = effectiveDataCollectionEndpointResourceId
output fslogixBackupVaultResourceId string = effectiveFilesBackupVaultResourceId
output fslogixBackupPolicyName string = effectiveFilesBackupPolicyName
output fslogixBackupPolicyResourceId string = effectiveFilesBackupPolicyResourceId
output fslogixLocalProfileStorageAccountResourceIds array = deployFSLogixStorage
  ? fslogix!.outputs.profileStorageAccountResourceIds
  : effectiveFslogixExistingLocalProfileStorageAccountResourceIds
output fslogixLocalOfficeStorageAccountResourceIds array = deployFSLogixStorage
  ? fslogix!.outputs.officeStorageAccountResourceIds
  : effectiveFslogixExistingLocalOfficeStorageAccountResourceIds
output fslogixRemoteProfileStorageAccountResourceIds array = effectiveFslogixExistingRemoteProfileStorageAccountResourceIds
output fslogixRemoteOfficeStorageAccountResourceIds array = effectiveFslogixExistingRemoteOfficeStorageAccountResourceIds
@description('Deprecated: misspelled. Use hostResourceGroupId.')
output hostResouceGroupId string = subscriptionResourceId('Microsoft.Resources/resourceGroups', effectiveHostsResourceGroup)
output hostResourceGroupId string = subscriptionResourceId('Microsoft.Resources/resourceGroups', effectiveHostsResourceGroup)
output virtualMachineNames array = sessionHosts.outputs.virtualMachineNames
output workspaceFeedPrivateEndpointResourceId string = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.workspaceFeedPrivateEndpointResourceId
  : ''
output globalFeedWorkspaceResourceId string = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.globalWorkspaceResourceId
  : existingGlobalFeedResourceId
output globalFeedPrivateEndpointResourceId string = manageFeedWorkspace
  ? sharedAvdWorkspace!.outputs.globalFeedPrivateEndpointResourceId
  : ''
