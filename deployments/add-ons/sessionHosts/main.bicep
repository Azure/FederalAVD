// ============================================================================
// main.bicep — Standalone session hosts deployment entry point
// Handles credentials (Key Vault lookup), naming convention auto-detection,
// and availability set index computation, then delegates VM deployment to
// the shared session-host orchestration module.
//
// Used as:
//   • A Template Spec loaded by the Session Host Replacer function app
//   • A standalone portal deployment for adding session hosts to an existing host pool
// ============================================================================
// targetScope = resourceGroup (default)

import { artifactCustomizationType } from '../../shared/modules/orchestration/customizations/types.bicep'
import { validateCloudCacheSharding, validateObjectSpecificSettings } from '../../shared/modules/orchestration/fslogix/fslogix.bicep'

@description('Optional. Override download URL for the AVD Agent Boot Loader installer. Leave empty to use the default Microsoft-hosted URL for the current cloud.')
param agentBootLoaderDownloadUrl string = ''

@description('Optional. Override download URL for the AVD Agent installer. Leave empty to use the default Microsoft-hosted URL for the current cloud.')
param agentDownloadUrl string = ''

@description('Optional. URI of the blob storage container holding scripts and artifacts for session host customizations.')
param artifactsContainerUri string = ''

@description('Optional. Resource ID of the user-assigned managed identity with Storage Blob Data Reader access to the artifacts container.')
param artifactsUserAssignedIdentityResourceId string = ''

@allowed([
  'AvailabilitySets'
  'AvailabilityZones'
  'None'
])
@description('Optional. VM availability strategy.')
param availability string = 'None'

@description('Optional. Naming convention for availability sets. Use ## token for the index (e.g., "avset-01"). Defaults to "avset-##".')
param availabilitySetNameConv string = 'avset-##'

@description('Optional. Availability zones to spread session hosts across when availability is AvailabilityZones.')
param availabilityZones string[] = []

@description('Optional. Resource ID of the AVD Insights data collection rule.')
param avdInsightsDataCollectionRulesResourceId string = ''

@description('Optional. When true, enables OS disk encryption with VMGuestState for confidential VMs.')
param confidentialVMOSDiskEncryption bool = false

@description('Required. Resource ID of the Key Vault containing VirtualMachineAdminPassword, VirtualMachineAdminUserName, DomainJoinUserPassword, and DomainJoinUserPrincipalName secrets.')
param credentialsKeyVaultResourceId string

@description('Optional. Resource ID of the Azure Monitor data collection endpoint.')
param dataCollectionEndpointResourceId string = ''

@description('Optional. Per-VM array of dedicated host group resource IDs. One entry per session host, a single-entry array applied to all, or empty for no assignment.')
param dedicatedHostGroupResourceIds string[] = []

@description('Optional. Per-VM array of dedicated host resource IDs. One entry per session host, a single-entry array applied to all, or empty for no assignment.')
param dedicatedHostResourceIds string[] = []

@description('Optional. Per-VM preferred availability zones (as zone strings). One entry per session host, or empty for no preference.')
param preferredZones string[] = []

@description('Optional. Resource ID of the disk access resource to restrict managed disk network access.')
param diskAccessId string = ''

@description('Optional. Resource ID of the disk encryption set for customer-managed key encryption.')
param diskEncryptionSetResourceId string = ''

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
@description('Optional. OS disk size in GB. 0 inherits the image default.')
param diskSizeGB int = 0

@allowed([
  'Standard_LRS'
  'StandardSSD_LRS'
  'Premium_LRS'
])

@description('Optional. Storage SKU for the OS disk.')
param diskSku string = 'Premium_LRS'

@description('Optional. Active Directory domain name for domain join. Leave empty for Entra ID join.')
param domainName string = ''

@description('Optional. Enable accelerated networking on session host NICs.')
param enableAcceleratedNetworking bool = true

@description('Optional. Enable IPv6 on session host NICs.')
param enableIPv6 bool = false

@description('Optional. Enable Azure Monitor on session hosts.')
param enableMonitoring bool = false

@description('Optional. Enable encryption at host for all disks and cache.')
param encryptionAtHost bool = true

@description('Optional. Configure FSLogix profile container settings on session hosts.')
param fslogixConfigureSessionHosts bool = false

@allowed([
  'CloudCacheProfileContainer'
  'CloudCacheProfileOfficeContainer'
  'ProfileContainer'
  'ProfileOfficeContainer'
])
@description('Optional. FSLogix container type.')
param fslogixContainerType string = 'ProfileContainer'

@description('Optional. Resource IDs of local Azure NetApp Files volumes for FSLogix. Provide one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order.')
param fslogixLocalNetAppVolumeResourceIds string[] = []

@description('Optional. Local Profile Azure Files account IDs in shard order.')
param fslogixLocalProfileStorageAccountResourceIds string[] = []
@description('Optional. Separate Office account IDs paired by shard index with local Profile accounts; required when Office containers use Azure Files.')
param fslogixLocalOfficeStorageAccountResourceIds string[] = []

@description('Optional. Ordered group names for per-group FSLogix ObjectSpecific settings; paired with shard positions.')
param fslogixOSSGroups string[] = []

@allowed(['None', 'ShardPerms', 'ShardOSS'])
@description('Optional. Existing Azure Files sharding mode; required for Cloud Cache compatibility validation.')
param fslogixShardOptions string = 'None'

@description('Optional. Resource IDs of remote Azure NetApp Files volumes for FSLogix cloud cache failover. Provide none, one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order.')
param fslogixRemoteNetAppVolumeResourceIds string[] = []

@description('Optional. Remote Profile Azure Files account IDs in shard order for Cloud Cache.')
param fslogixRemoteProfileStorageAccountResourceIds string[] = []
@description('Optional. Separate Office account IDs paired by shard index with remote Profile accounts.')
param fslogixRemoteOfficeStorageAccountResourceIds string[] = []

@description('Optional. Maximum size of FSLogix VHD/VHDX in megabytes.')
param fslogixSizeInMBs int = 30000

@allowed([
  'AzureFiles'
  'AzureNetAppFiles'
])
@description('Optional. Storage service backing FSLogix containers.')
param fslogixStorageService string = 'AzureFiles'

@description('Optional. Enable VM hibernation on session hosts.')
param hibernationEnabled bool = false

@description('Required. Resource ID of the AVD host pool that session hosts will be registered with.')
param hostPoolResourceId string

@allowed([
  'ActiveDirectoryDomainServices'
  'EntraDomainServices'
  'EntraId'
  'EntraKerberos-CloudOnly'
  'EntraKerberos-Hybrid'
])
@description('Required. Identity join method for session hosts.')
param identitySolution string

@description('Optional. Allow Entra-joined session hosts to retrieve Microsoft Entra Kerberos TGTs at logon, independently of FSLogix storage authentication.')
param enableCloudKerberosTicketRetrieval bool = false

@description('Required. Image reference for session host VMs. Use {"publisher":"...","offer":"...","sku":"..."} for marketplace images or {"id":"..."} for Compute Gallery images.')
param imageReference object

@description('Optional. License type applied to VMs when imageReference uses a custom/gallery image ("id"). Ignored for marketplace images.')
@allowed(['Windows_Client', 'Windows_Server'])
param customImageLicenseType string = 'Windows_Client'

@description('Optional. Enable Guest Attestation extension for boot integrity monitoring.')
param integrityMonitoring bool = true

@description('Optional. Enroll session hosts in Microsoft Intune.')
param intuneEnrollment bool = false

@description('Optional. Azure region for session host VMs.')
param location string = resourceGroup().location

@description('Optional. Naming convention for NICs. SHNAME is replaced with the session host name at deploy time. Defaults to "SHNAME-nic".')
param virtualMachineNicNameConv string = 'SHNAME-nic'

@description('Optional. Naming convention for OS disks. SHNAME is replaced with the session host name at deploy time. Defaults to "SHNAME-osdisk".')
param virtualMachineDiskNameConv string = 'SHNAME-osdisk'

@description('Optional. OU path in Active Directory for session host computer accounts.')
param ouPath string = ''

@description('Optional. Enable Secure Boot on session host VMs.')
param secureBootEnabled bool = true

@allowed([
  'Standard'
  'TrustedLaunch'
  'ConfidentialVM'
])
@description('Optional. VM security profile type.')
param securityType string = 'TrustedLaunch'

@description('Optional. Custom script extension configurations for post-provisioning session host customization.')
param sessionHostCustomizations artifactCustomizationType[] = []

@minValue(1)
@maxValue(4)
@description('Optional. Number of digits in the zero-padded VM index (used for both naming modes).')
param sessionHostNameIndexLength int = 2

@description('Optional. Explicit array of session host computer names (e.g. ["avd01","avd02"]). When non-empty, takes precedence over convention mode. Used by the Session Host Replacer.')
param sessionHostNames string[] = []

@description('Optional. Short prefix for session host computer names in convention mode (e.g. "avd"). Ignored when sessionHostNames is non-empty.')
param sessionHostNamePrefix string = ''

@minValue(0)
@description('Optional. Number of session hosts to deploy in convention mode. Ignored when sessionHostNames is non-empty.')
param sessionHostCount int = 0

@minValue(0)
@description('Optional. Starting index for VM name generation in convention mode. Ignored when sessionHostNames is non-empty.')
param sessionHostIndex int = 0

@description('Required. Resource ID of the subnet where session host NICs will be placed.')
param subnetResourceId string

@description('Optional. Tags applied to all deployed resources, keyed by resource type.')
param tags object = {}

@description('Optional. Windows time zone for session host VMs.')
param timeZone string = 'Eastern Standard Time'

@description('Optional. Naming convention for VM names. SHNAME is replaced with the session host name at deploy time. Defaults to "SHNAME".')
param virtualMachineNameConv string = 'SHNAME'

@description('Required. Azure VM size for session hosts.')
param virtualMachineSize string

@description('Optional. Enable virtual TPM on session host VMs.')
param vTpmEnabled bool = true

@description('Optional. Resource ID of an existing Recovery Services Vault to register session host VMs with for backup. When provided, VMs will be enrolled in the backup policy specified by vmBackupPolicyName. Intended for personal host pools.')
param recoveryServicesVaultResourceId string = ''

@description('Optional. Name of the backup policy within the Recovery Services Vault to apply to session host VMs. Defaults to the standard AVD VM policy name when empty.')
param vmBackupPolicyName string = ''

// ── Effective session host names (for availability set index calculation) ─────
var generatedSessionHostNames = [
  for i in range(sessionHostIndex, sessionHostCount): '${sessionHostNamePrefix}${padLeft(i, sessionHostNameIndexLength, '0')}'
]
var effectiveSessionHostNames = !empty(sessionHostNames) ? sessionHostNames : generatedSessionHostNames

// ── Availability set index calculation ───────────────────────────────────────
var vmNumbersForAvSet = [
  for name in effectiveSessionHostNames: int(substring(
    name,
    length(name) - sessionHostNameIndexLength,
    sessionHostNameIndexLength
  ))
]
var minVmNumber = min(vmNumbersForAvSet)
var maxVmNumber = max(vmNumbersForAvSet)
var maxAvSetMembers = 200
var beginAvSetRange = minVmNumber / maxAvSetMembers
var endAvSetRange = maxVmNumber / maxAvSetMembers
var calculatedAvailabilitySetsCount = endAvSetRange - beginAvSetRange + 1
var calculatedAvailabilitySetsIndex = beginAvSetRange

var effectiveVmBackupPolicyName = !empty(vmBackupPolicyName) ? vmBackupPolicyName : 'AvdPolicyVm'
var objectSpecificSettingsAreValid = validateObjectSpecificSettings(identitySolution, fslogixConfigureSessionHosts && !empty(fslogixOSSGroups))
var cloudCacheShardingIsValid = validateCloudCacheSharding(
  fslogixConfigureSessionHosts,
  fslogixStorageService,
  fslogixShardOptions,
  fslogixContainerType,
  fslogixOSSGroups,
  length(fslogixLocalProfileStorageAccountResourceIds)
)

// ── Credentials from Key Vault ────────────────────────────────────────────────
resource kvCredentials 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: last(split(credentialsKeyVaultResourceId, '/'))
  scope: resourceGroup(split(credentialsKeyVaultResourceId, '/')[2], split(credentialsKeyVaultResourceId, '/')[4])
}

// ── Session hosts ─────────────────────────────────────────────────────────────
// Delegates to the shared RG-scoped session-host orchestration module.
module sessionHosts '../../shared/modules/orchestration/sessionHosts/sessionHosts.bicep' = {
  params: {
    agentBootLoaderDownloadUrl: agentBootLoaderDownloadUrl
    agentDownloadUrl: agentDownloadUrl
    artifactsContainerUri: artifactsContainerUri
    artifactsUserAssignedIdentityResourceId: artifactsUserAssignedIdentityResourceId
    availability: availability
    availabilitySetNameConv: availabilitySetNameConv
    availabilitySetsCount: calculatedAvailabilitySetsCount
    availabilitySetsIndex: calculatedAvailabilitySetsIndex
    availabilityZones: availabilityZones
    avdInsightsDataCollectionRulesResourceId: avdInsightsDataCollectionRulesResourceId
    confidentialVMOSDiskEncryption: confidentialVMOSDiskEncryption
    dataCollectionEndpointResourceId: dataCollectionEndpointResourceId
    dedicatedHostGroupResourceIds: dedicatedHostGroupResourceIds
    dedicatedHostResourceIds: dedicatedHostResourceIds
    preferredZones: preferredZones
    diskAccessId: diskAccessId
    diskEncryptionSetResourceId: diskEncryptionSetResourceId
    diskSizeGB: diskSizeGB
    diskSku: diskSku
    domainJoinUserPassword: contains(identitySolution, 'DomainServices')
      ? kvCredentials.getSecret('DomainJoinUserPassword')
      : ''
    domainJoinUserPrincipalName: contains(identitySolution, 'DomainServices')
      ? kvCredentials.getSecret('DomainJoinUserPrincipalName')
      : ''
    domainName: domainName
    enableAcceleratedNetworking: enableAcceleratedNetworking
    enableIPv6: enableIPv6
    enableMonitoring: enableMonitoring
    encryptionAtHost: encryptionAtHost
    fslogixConfigureSessionHosts: objectSpecificSettingsAreValid && cloudCacheShardingIsValid && fslogixConfigureSessionHosts
    fslogixContainerType: fslogixContainerType
    fslogixLocalNetAppVolumeResourceIds: fslogixLocalNetAppVolumeResourceIds
    fslogixLocalProfileStorageAccountResourceIds: fslogixLocalProfileStorageAccountResourceIds
    fslogixLocalOfficeStorageAccountResourceIds: fslogixLocalOfficeStorageAccountResourceIds
    fslogixOSSGroups: fslogixOSSGroups
    fslogixRemoteNetAppVolumeResourceIds: fslogixRemoteNetAppVolumeResourceIds
    fslogixRemoteProfileStorageAccountResourceIds: fslogixRemoteProfileStorageAccountResourceIds
    fslogixRemoteOfficeStorageAccountResourceIds: fslogixRemoteOfficeStorageAccountResourceIds
    fslogixSizeInMBs: fslogixSizeInMBs
    fslogixStorageService: fslogixStorageService
    hibernationEnabled: hibernationEnabled
    hostPoolResourceId: hostPoolResourceId
    identitySolution: identitySolution
    enableCloudKerberosTicketRetrieval: enableCloudKerberosTicketRetrieval
    imageReference: imageReference
    customImageLicenseType: customImageLicenseType
    imageOffer: ''
    imagePublisher: ''
    imageSku: ''
    integrityMonitoring: integrityMonitoring
    intuneEnrollment: intuneEnrollment
    location: location
    virtualMachineNicNameConv: virtualMachineNicNameConv
    virtualMachineDiskNameConv: virtualMachineDiskNameConv
    ouPath: ouPath
    secureBootEnabled: secureBootEnabled
    securityType: securityType
    sessionHostCustomizations: sessionHostCustomizations
    sessionHostNames: effectiveSessionHostNames
    vmNameIndexLength: sessionHostNameIndexLength
    virtualMachineNameConv: virtualMachineNameConv
    virtualMachineSize: virtualMachineSize
    virtualMachineAdminPassword: kvCredentials.getSecret('VirtualMachineAdminPassword')
    virtualMachineAdminUserName: kvCredentials.getSecret('VirtualMachineAdminUserName')
    vTpmEnabled: vTpmEnabled
    subnetResourceId: subnetResourceId
    tags: tags
    timeZone: timeZone
    recoveryServicesVaultResourceId: recoveryServicesVaultResourceId
    vmBackupPolicyName: effectiveVmBackupPolicyName
  }
}

output virtualMachineNames array = sessionHosts.outputs.virtualMachineNames
