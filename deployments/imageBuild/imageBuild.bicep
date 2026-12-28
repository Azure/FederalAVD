targetScope = 'subscription'

import { artifactCustomizationType, restartableArtifactCustomizationType } from '../shared/modules/orchestration/customizations/types.bicep'
import { namingPolicy, namePattern, regionAbbreviation, imageBuildRunId } from '../shared/modules/orchestration/naming/internal.bicep'

@sealed()
type imageVersionTargetRegionInputType = {
  name: string
  storageAccountType: ('Standard_LRS' | 'Standard_ZRS' | 'Premium_LRS' | 'PremiumV2_LRS')?
  regionalReplicaCount: int?
  diskEncryptionSetResourceId: string?
  confidentialVMDiskEncryptionSetResourceId: string?
}

// Builds a custom Windows image for Azure Virtual Desktop using a zero-trust architecture.
// Creates a temporary build VM, applies software customizations, captures the result to an Azure Compute Gallery,
// and cleans up all temporary resources. Does not require the Azure VM Image Builder service.

@description('Value appended to the deployment names.')
param timeStamp string = utcNow('yyyyMMddHHmmss')

@description('Deployment location. Note that the compute resources will be deployed to the region where the subnet is located.')
param location string = deployment().location

@description('Value to prepend to the deployment names.')
@maxLength(6)
param deploymentPrefix string = ''

// Required Existing Resources
@description('Azure Compute Gallery Resource Id.')
param computeGalleryResourceId string

@description('Optional. The full Uri of the artifacts storage container which contains (scripts, installers, etc) used during the image build.')
param artifactsContainerUri string = ''

@description('Optional. The resource Id of the user assigned managed identity used to access the artifacts storage account.')
param userAssignedIdentityResourceId string = ''

@description('The resource Id of the subnet to which the image build VM will be attached.')
param subnetResourceId string

@description('The resource Id of an existing resource group in which to create the vms to build the image. Leave blank to create a new resource group.')
param imageBuildResourceGroupId string = ''

@secure()
@description('Local administrator password for the build VMs. A new value is generated when omitted.')
param virtualMachineAdminPassword string = 'Aa1!${newGuid()}'

@secure()
@description('Local administrator username for the build VMs. A new value is generated when omitted.')
param virtualMachineAdminUserName string = take(replace(newGuid(), '-', ''), 20)

@description('Resource ID of an existing Key Vault containing VirtualMachineAdminPassword and VirtualMachineAdminUserName secrets. Takes precedence over manual credentials.')
param existingCredentialsKeyVaultResourceId string = ''

// Optional Custom Naming
@description('The custom name of the resource group where the image build vm and orchestration vm will be created. Leave blank to create a new resource group based on Cloud Adoption Framework naming principals.')
@maxLength(68)
param customBuildResourceGroupName string = ''

// Source Image Properties
@description('Optional. The resource Id of the source image to use for the image build. If not provided, the latest image from the specified publisher, offer, and sku will be used.')
param customSourceImageResourceId string = ''

@description('The Marketplace Image publisher')
param mpPublisher string

@description('The Marketplace Image offer')
param mpOffer string

@description('The Marketplace Image sku')
param mpSku string

@description('Optional. Determines if "EncryptionAtHost" is enabled on the VMs.')
param encryptionAtHost bool = true

@description('The size of the Image build and Orchestration VMs.')
@minLength(1)
param vmSize string = 'Standard_D4as_v6'

@allowed([
  0
  128
  256
  512
  1024
  2048
])
@description('Optional. The size of the OS disk in GB for the image build VM. When set to 0 it defaults to the image size - typically 128 GB.')
param diskSizeGB int = 0

// Image customizers
@description('Optional. List of Appx Apps to Remove. Default is [].')
param appsToRemove string[] = []

@description('Optional. Always download the newest bits from the web for FSLogix, Microsoft 365, OneDrive, and Teams. Overrides the default behavior of using the storage account.')
param downloadLatestMicrosoftContent bool = false

@description('Optional. Install FSLogix Agent.')
param installFsLogix bool = false

@description('Optional. List of Microsoft 365 Apps to install. Use Outlook for classic Outlook and OutlookForWindows for new Outlook. Default is [].')
param office365AppsToInstall string[] = []

@description('Optional. Install OneDrive Per Machine.')
param installOneDrive bool = false

@description('Optional. Install Microsoft Teams.')
param installTeams bool = false

@description('Require Teams WebRTC optimization for supported Linux thin clients or other approved WebRTC endpoints, independently of cloud.')
param requireTeamsWebRtc bool = false

@allowed([
  'Commercial'
  'GCC'
  'GCCH'
  'DoD'
  'GovSecret'
  'GovTopSecret'
  'Gallatin'
])
@description('Optional. The Teams Governmant Cloud type.')
param teamsCloudType string = 'Commercial'

// Specifies the VDI optimization profile for VMs provisioned from this image.
//   NonPersistent - Full optimization for pooled host pools (VMs replaced on a regular
//     cadence). All sections applied including update-channel lockdown.
//   NonPersistent-Full - Legacy alias for NonPersistent.
//   Persistent - Full VDI tuning; leaves software update channels and Windows Update tasks
//     intact for in-place servicing.
//   None - Skips profile optimization. vdiOptimizationAirGapped settings apply separately
//     when enabled.
//
// This replaces the former applyWindowsDesktopOptimizations + disableSoftwareUpdates parameters.
// Ref:
// https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/remote-desktop-services-vdi-optimize-configuration
@description('Selects the VDI optimization profile. None skips profile optimization; independent vdiOptimizationAirGapped settings can still apply.')
@allowed([
  'None'
  'NonPersistent'
  'NonPersistent-Full'
  'Persistent'
])
param vdiOptimizationProfile string = 'None'

// When true, applies settings for air-gapped or internet-restricted environments:
// disables SmartScreen cloud lookups, online font providers, Teredo IPv6, WER uploads, and
// DiagTrack telemetry (Section 7 of Optimize-AVDImage.ps1). Applies independently of
// vdiOptimizationProfile, including when profile is None. Recommended for air-gapped or
// proxy-only government deployments.
@description('Apply the image\'s air-gapped/restricted-network optimization settings independently of vdiOptimizationProfile, including when the profile is None.')
param vdiOptimizationAirGapped bool = false

// Image customizations run after the built-in Microsoft apps and before Windows Update.
// Each object contains the following properties:
// -name: Required. The name of the script or application that is running minus extension
// -blobNameOrUri: Required. The blob name when used with the artifactsContainerUri or the full URI of
// the file to download.
// -arguments: Optional. Arguments required by the installer or script being ran.
//   For .ps1/.zip: "-ParamName Value -SwitchParam"
//   For arrays: use @() syntax with single quotes - e.g. "-Domains @('a.com','b.com')" or "@('a.com', 'b.com')" (spaces after commas are fine).
//   Single quotes need no JSON escaping. Double quotes within arguments require \".
// -restart: Optional. Boolean. When true, the image VM restarts after this customization completes.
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
//     "arguments": "/verysilent /mergetasks=!runcode",
//     "restart": true
//   }
// ]
@description('Image customizations run after built-in Microsoft apps and before Windows Update; name and blobNameOrUri are required, and arguments and restart are optional.')
param customizations restartableArtifactCustomizationType[] = []

// VDI customizations run after Windows Update and before the optimization profile and cleanup.
// They do not support restarts, so applications can defer generating unique identifiers.
// Each object contains the following properties:
// -name: Required. The name of the script or application that is running minus extension
// -blobNameOrUri: Required. The blob name when used with the artifactsContainerUri or the full URI of
// the file to download.
// -arguments: Optional. Arguments required by the installer or script being ran.
//   For .ps1/.zip: "-ParamName Value -SwitchParam"
//   For arrays: use @() syntax with single quotes - e.g. "-Domains @('a.com','b.com')" or "@('a.com', 'b.com')" (spaces after commas are fine).
//   Single quotes need no JSON escaping. Double quotes within arguments require \".
//
//
// JSON example:
// [
//   {
//     "name": "ThirdPartyApp",
//     "blobNameOrUri": "ThirdPartyApp.zip",
//     "arguments": "MODE=VDI /norestart"
//   }
// ]
@description('VDI customizations run after Windows Update and before the optimization profile and cleanup; name and blobNameOrUri are required, arguments are optional, and restarts are not supported.')
param vdiCustomizations artifactCustomizationType[] = []

@description('Optional. Remove all links from the public desktop.')
param cleanupDesktop bool = false

@description('Optional. Collect image customization logs.')
param collectCustomizationLogs bool = false

@description('Optional. Resource ID of an existing storage account (deployed by imageManagement with deployBuildLogsStorageAccount = true) to use for build customization logs. Required when collectCustomizationLogs is true.')
param logStorageAccountResourceId string = ''

@description('Optional. Name of the blob container in the logs storage account to write customization logs to.')
param logContainerName string = 'image-customization-logs'

@description('Optional. Resource ID of the Disk Encryption Set for the image-version source region. Leave empty for platform-managed encryption.')
param diskEncryptionSetResourceId string = ''

@description('Optional. Resource ID of an existing Disk Encryption Set in the remote Compute Gallery region. Required to encrypt remote gallery image version replicas with a customer-managed key.')
param remoteDiskEncryptionSetResourceId string = ''

@description('Optional. Confidential VM encryption type applied to each image version replication target region. Only relevant when the image definition SecurityType is ConfidentialVM or ConfidentialVMSupported.')
@allowed([
  ''
  'EncryptedWithPmk'
  'EncryptedWithCmk'
  'EncryptedVMGuestStateOnlyWithPmk'
])
param galleryImageVersionConfidentialVMEncryptionType string = ''

@description('Optional. Resource ID of the Confidential VM Disk Encryption Set for the image-version source region. Only used when galleryImageVersionConfidentialVMEncryptionType is EncryptedWithCmk.')
param confidentialVMDiskEncryptionSetResourceId string = ''

@description('Optional. Resource ID of an existing Confidential VM Disk Encryption Set in the remote Compute Gallery region. Only used when galleryImageVersionConfidentialVMEncryptionType is EncryptedWithCmk.')
param remoteConfidentialVMDiskEncryptionSetResourceId string = ''

@description('Optional. Determines if the latest updates from the specified update service will be installed.')
param installUpdates bool = false

@allowed([
  'MU'
  'WSUS'
])
@description('Optional. Microsoft Update requires internet access and installs no updates in Azure Government Secret or Top Secret; select WSUS with an approved server URL or disable installUpdates.')
param updateService string = 'MU'

@description('Conditional. The WSUS Server Url if WSUS is specified. (i.e., https://wsus.corp.contoso.com:8531)')
param wsusServer string = ''

@description('Optional. The resource id of an existing Image Definition in the Compute gallery.')
param imageDefinitionResourceId string = ''

// Conditional. The name of the image Definition to create in the Compute Gallery.
// Only valid if [imageDefinitionResourceId] is not provided.
// If left blank, the image definition name will be built on Cloud Adoption Framework principals and
// based on the [imageDefinitonPublisher], [imageDefinitionOffer], and [imageDefinitionSku] values.
@description('Conditional. New Compute Gallery image definition name; ignored when imageDefinitionResourceId is supplied. Empty derives a name from publisher, offer, and SKU.')
@maxLength(80)
param customImageDefinitionName string = ''

@description('Conditional. The compute gallery image definition Publisher.')
@maxLength(128)
param imageDefinitionPublisher string = ''

@description('Conditional. The computer gallery image definition Offer.')
@maxLength(64)
param imageDefinitionOffer string = ''

@description('Conditional. The compute gallery image definition Sku.')
@maxLength(64)
param imageDefinitionSku string = ''

@description('Optional. Specifies whether the image definition supports the deployment of virtual machines with accelerated networking enabled.')
param imageDefinitionIsAcceleratedNetworkSupported bool = true

@description('Optional. Specifies whether the image definition supports creating VMs with support for hibernation.')
param imageDefinitionIsHibernateSupported bool = false

@description('Optional. Specifies whether the image definition supports capturing images of NVMe disks or Virtual Machines.')
param imageDefinitionIsHigherStoragePerformanceSupported bool = true

@allowed([
  'Standard'
  'ConfidentialVM'
  'ConfidentialVMSupported'
  'TrustedLaunch'
  'TrustedLaunchSupported'
  'TrustedLaunchAndConfidentialVmSupported'
  'TrustedLaunchAndConfidentialVMSupported'
])
param imageDefinitionSecurityType string = 'TrustedLaunch'

@description('''Optional. The image major version from 0 - 9999.
In order to specify a custom image version you must specify the [imageMajorVersion], [imageMinorVersion], and [imagePatch] integer from 0-9999.''')
@minValue(-1)
@maxValue(9999)
param imageMajorVersion int = -1

@description('''Optional. The image minor version from 0 - 9999.
In order to specify a custom image version you must specify the [imageMajorVersion], [imageMinorVersion], and [imagePatch] integer from 0-9999.''')
@minValue(-1)
@maxValue(9999)
param imageMinorVersion int = -1

@description('''Optional. The image patch version from 0 - 9999.
In order to specify a custom image version you must specify the [imageMajorVersion], [imageMinorVersion], and [imagePatch] integer from 0-9999.''')
@minValue(-1)
@maxValue(9999)
param imagePatch int = -1

@description('Optional. The number of days from now that the image version will reach end of life.')
param imageVersionEOLinDays int = 0

@description('Optional. The default image version replica count per region. A target region can override this with regionalReplicaCount.')
@minValue(1)
@maxValue(100)
param imageVersionDefaultReplicaCount int = 1

@description('Optional. The default storage account type used to store the image. A target region can override this with storageAccountType. This property is not updatable.')
@allowed([
  'Premium_LRS'
  'Standard_LRS'
  'Standard_ZRS'
])
param imageVersionDefaultStorageAccountType string = 'Standard_LRS'

@description('Optional. Exclude the primary gallery image version from latest. Regional exclusion flags are not configured.')
param imageVersionExcludeFromLatest bool = false

@description('Optional. Primary gallery image-version target-region overrides and additional replica regions. The source/build region is added automatically using the top-level defaults when omitted. Each additional CMK region must specify its matching regional Disk Encryption Set resource IDs.')
param imageVersionTargetRegions imageVersionTargetRegionInputType[] = []

@description('Optional. The resource Id of the remote compute gallery.')
param remoteComputeGalleryResourceId string = ''

@description('Optional. Exclude the remote gallery image version from latest. Regional exclusion flags are not configured.')
param remoteImageVersionExcludeFromLatest bool = false

@description('Optional. The default image version replica count in the remote region.')
param remoteImageVersionDefaultReplicaCount int = 1

@description('Optional. Specifies the storage account type to be used to store the image in the remote region. This property is not updatable.')
@allowed([
  'Premium_LRS'
  'Standard_LRS'
  'Standard_ZRS'
])
param remoteImageVersionStorageAccountType string = 'Standard_LRS'

@description('Optional. The tags to apply to all resources deployed by this template.')
param tags object = {}

// * VARIABLE DECLARATIONS * //

var buildTimestamp = startsWith(deployment().name, 'Microsoft.Template-')
  ? substring(deployment().name, 19, 14)
  : timeStamp
var buildRunId = imageBuildRunId(subscription().subscriptionId, deployment().name, buildTimestamp)

// Function to ensure unique names in customization arrays by appending index to duplicates
var uniqueCustomizers = map(range(0, length(customizations)), i => union(
  {
    name: length(filter(customizations, item => item.name == customizations[i].name)) > 1
      ? '${customizations[i].name}-${length(filter(take(customizations, i + 1), item => item.name == customizations[i].name))}'
      : customizations[i].name
    blobNameOrUri: customizations[i].blobNameOrUri
    restart: customizations[i].?restart ?? false
  },
  empty(customizations[i].?arguments ?? '') ? {} : { arguments: customizations[i].arguments! },
  empty(customizations[i].?successExitCodes ?? '') ? {} : { successExitCodes: customizations[i].successExitCodes! }
))

var uniqueVdiCustomizers = map(range(0, length(vdiCustomizations)), i => union(
  {
    name: length(filter(vdiCustomizations, item => item.name == vdiCustomizations[i].name)) > 1
      ? '${vdiCustomizations[i].name}-${length(filter(take(vdiCustomizations, i + 1), item => item.name == vdiCustomizations[i].name))}'
      : vdiCustomizations[i].name
    blobNameOrUri: vdiCustomizations[i].blobNameOrUri
  },
  empty(vdiCustomizations[i].?arguments ?? '') ? {} : { arguments: vdiCustomizations[i].arguments! },
  empty(vdiCustomizations[i].?successExitCodes ?? '') ? {} : { successExitCodes: vdiCustomizations[i].successExitCodes! }
))

var cloud = toLower(environment().name)
var locationAbbreviation = regionAbbreviation(location, environment().name)
var resourceAbbreviations = loadJsonContent('../shared/data/resourceAbbreviations.json')
var downloads = startsWith(cloud, 'usn')
  ? loadJsonContent('../shared/data/topsecret.downloads.parameters.json')
  : startsWith(cloud, 'uss')
      ? loadJsonContent('../shared/data/secret.downloads.parameters.json')
      : loadJsonContent('../shared/data/public.downloads.parameters.json')
var artifactsContainerUriNormalized = endsWith(artifactsContainerUri, '/')
  ? take(artifactsContainerUri, max(length(artifactsContainerUri) - 1, 0))
  : artifactsContainerUri

var computeLocation = vnet.location
var depPrefix = !empty(deploymentPrefix) ? namePattern('deploymentPrefix', { prefix: deploymentPrefix }) : ''
// The auto-generated and custom names include the deployment timestamp and build run ID so each
// build gets a unique resource group name. This allows parallel builds and prevents naming conflicts.
// The orchestration VM deletes the entire resource group at the end of the build.
// Validate before resolving either the new or existing build resource-group scope.
var imageBuildResourceGroupName = empty(existingCredentialsKeyVaultResourceId) && (empty(virtualMachineAdminUserName) || empty(virtualMachineAdminPassword))
  ? fail('Supply both virtualMachineAdminUserName and virtualMachineAdminPassword, or existingCredentialsKeyVaultResourceId.')
  : installUpdates && updateService == 'MU' && (startsWith(cloud, 'uss') || startsWith(cloud, 'usn'))
  ? fail('updateService MU installs no updates in Azure Government Secret or Top Secret. Set updateService to WSUS with wsusServer, or set installUpdates to false.')
  : empty(imageBuildResourceGroupId)
  ? (empty(customBuildResourceGroupName)
      ? namePattern('imageBuildResourceGroup', {
          resourceGroups: resourceAbbreviations.resourceGroups
          prefix: depPrefix
          workload: namingPolicy.defaults.workload
          location: locationAbbreviation
          timestamp: buildTimestamp
          unique: take(buildRunId, namingPolicy.limits.uniqueSuffix)
        })
      : namePattern('imageBuildCustomResourceGroup', {
          name: customBuildResourceGroupName
          timestamp: buildTimestamp
          unique: take(buildRunId, namingPolicy.limits.uniqueSuffix)
        }))
  : last(split(imageBuildResourceGroupId, '/'))

var existingLogStorageAccountName = empty(logStorageAccountResourceId)
  ? ''
  : last(split(logStorageAccountResourceId, '/'))
var logContainerUri = collectCustomizationLogs && !empty(logStorageAccountResourceId)
  ? 'https://${existingLogStorageAccountName}.blob.${environment().suffixes.storage}/${logContainerName}/'
  : ''

var normalizedImageDefinitionSecurityType = imageDefinitionSecurityType == 'TrustedLaunchAndConfidentialVMSupported'
  ? 'TrustedLaunchAndConfidentialVmSupported'
  : imageDefinitionSecurityType

var existingImageDefinitionFeatures = empty(imageDefinitionResourceId) ? [] : (existingImageDefinition!.properties.?features ?? [])
var imageDefinitionFeatures = empty(imageDefinitionResourceId)
  ? filter(
      [
        imageDefinitionIsHibernateSupported ? { name: 'IsHibernateSupported', value: 'True' } : null
        imageDefinitionIsAcceleratedNetworkSupported ? { name: 'IsAcceleratedNetworkSupported', value: 'True' } : null
        imageDefinitionIsHigherStoragePerformanceSupported ? { name: 'DiskControllerTypes', value: 'SCSI, NVMe' } : null
        normalizedImageDefinitionSecurityType != 'Standard' ? { name: 'SecurityType', value: normalizedImageDefinitionSecurityType } : null
      ],
      item => item != null
    )
  : existingImageDefinitionFeatures

var galleryImageDefinitionHyperVGeneration = endsWith(mpSku, 'g2') || startsWith(mpSku, 'win11') ? 'V2' : 'V1'
var galleryImageDefinitionName = empty(imageDefinitionResourceId)
  ? empty(customImageDefinitionName)
      ? replace(
          namePattern('imageDefinition', {
            imageDefinitions: resourceAbbreviations.imageDefinitions
            publisher: replace(effectiveGalleryImageDefinitionPublisher, '-', '')
            offer: replace(effectiveGalleryImageDefinitionOffer, '-', '')
            sku: replace(effectiveGalleryImageDefinitionSku, '-', '')
          }),
          ' ',
          ''
        )
      : customImageDefinitionName
  : last(split(imageDefinitionResourceId, '/'))
var effectiveGalleryImageDefinitionOffer = !empty(imageDefinitionOffer)
  ? replace(imageDefinitionOffer, ' ', '')
  : mpOffer
var effectiveGalleryImageDefinitionPublisher = !empty(imageDefinitionPublisher)
  ? replace(imageDefinitionPublisher, ' ', '')
  : mpPublisher

var effectiveGalleryImageDefinitionSecurityType = empty(imageDefinitionResourceId)
  ? normalizedImageDefinitionSecurityType
    : !empty(filter(existingImageDefinitionFeatures, feature => feature.name == 'SecurityType'))
      ? filter(existingImageDefinitionFeatures, feature => feature.name == 'SecurityType')[0].value
      : 'Standard'
var effectiveGalleryImageDefinitionSku = !empty(imageDefinitionSku) ? replace(imageDefinitionSku, ' ', '') : mpSku
// build an image version from the ISO 8601 timestamp
var autoImageVersionName = '${substring(buildTimestamp, 0, 4)}.${substring(buildTimestamp, 4, 4)}.${substring(buildTimestamp, 8, 4)}'
var imageVersionName = imageMajorVersion != -1 && imageMinorVersion != -1 && imagePatch != -1
  ? '${imageMajorVersion}.${imageMinorVersion}.${imagePatch}'
  : autoImageVersionName

var defaultLocalImageVersionTargetRegions = [
  {
    name: computeLocation
    regionalReplicaCount: imageVersionDefaultReplicaCount
    storageAccountType: imageVersionDefaultStorageAccountType
    diskEncryptionSetResourceId: diskEncryptionSetResourceId
    confidentialVMDiskEncryptionSetResourceId: galleryImageVersionConfidentialVMEncryptionType == 'EncryptedWithCmk'
      ? confidentialVMDiskEncryptionSetResourceId
      : ''
  }
]

var defaultRemoteImageVersionTargetRegions = [
  {
    name: computeLocation
    regionalReplicaCount: remoteImageVersionDefaultReplicaCount
    storageAccountType: remoteImageVersionStorageAccountType
    diskEncryptionSetResourceId: diskEncryptionSetResourceId
    confidentialVMDiskEncryptionSetResourceId: galleryImageVersionConfidentialVMEncryptionType == 'EncryptedWithCmk'
      ? confidentialVMDiskEncryptionSetResourceId
      : ''
  }
  {
    name: remoteLocation
    regionalReplicaCount: remoteImageVersionDefaultReplicaCount
    storageAccountType: remoteImageVersionStorageAccountType
    diskEncryptionSetResourceId: remoteDiskEncryptionSetResourceId
    confidentialVMDiskEncryptionSetResourceId: remoteConfidentialVMDiskEncryptionSetResourceId
  }
]

var normalizedImageVersionTargetRegions = map(imageVersionTargetRegions, region => {
  name: toLower(region.name) == toLower(computeLocation) ? computeLocation : region.name
  regionalReplicaCount: region.?regionalReplicaCount ?? imageVersionDefaultReplicaCount
  storageAccountType: region.?storageAccountType ?? imageVersionDefaultStorageAccountType
  diskEncryptionSetResourceId: region.?diskEncryptionSetResourceId ?? (toLower(region.name) == toLower(computeLocation) ? diskEncryptionSetResourceId : '')
  confidentialVMDiskEncryptionSetResourceId: region.?confidentialVMDiskEncryptionSetResourceId ?? (toLower(region.name) == toLower(computeLocation) && galleryImageVersionConfidentialVMEncryptionType == 'EncryptedWithCmk' ? confidentialVMDiskEncryptionSetResourceId : '')
})

var localImageVersionTargetRegions = !empty(normalizedImageVersionTargetRegions)
  ? empty(filter(normalizedImageVersionTargetRegions, region => toLower(region.name) == toLower(computeLocation)))
      ? union(defaultLocalImageVersionTargetRegions, normalizedImageVersionTargetRegions)
      : normalizedImageVersionTargetRegions
  : defaultLocalImageVersionTargetRegions

var localImageVersionTargetRegionNames = map(localImageVersionTargetRegions, region => toLower(replace(region.name, ' ', '')))
var validatedLocalImageVersionTargetRegions = length(localImageVersionTargetRegionNames) == length(union(localImageVersionTargetRegionNames, localImageVersionTargetRegionNames))
  ? localImageVersionTargetRegions
  : fail('imageVersionTargetRegions must contain each region only once.')

// Note: auto-creation of a ConfidentialVM DES (ConfidentialVmEncryptedWithCustomerKey type) is a feature gap.
// CVM DES provisioning requires a Confidential VM Orchestrator service principal key-release role assignment
// that cannot be reliably automated here. Supply an existing DES via confidentialVMDiskEncryptionSetResourceId.
var effectiveConfidentialVmDiskEncryptionSetResourceId = galleryImageVersionConfidentialVMEncryptionType == 'EncryptedWithCmk'
  ? confidentialVMDiskEncryptionSetResourceId
  : ''

var localImageVersionTargetRegionsWithEncryption = map(validatedLocalImageVersionTargetRegions, region => union(
  {
    name: region.name
    regionalReplicaCount: region.regionalReplicaCount
    storageAccountType: region.storageAccountType
  },
  !empty(region.diskEncryptionSetResourceId) || !empty(galleryImageVersionConfidentialVMEncryptionType)
    ? {
        encryption: {
          osDiskImage: union(
            !empty(region.diskEncryptionSetResourceId)
              ? { diskEncryptionSetId: region.diskEncryptionSetResourceId }
              : {},
            !empty(galleryImageVersionConfidentialVMEncryptionType)
              ? {
                  securityProfile: union(
                    // any(): the '' default never reaches securityProfile (guarded by !empty above); Bicep 0.50+ cannot narrow the union.
                    { confidentialVMEncryptionType: any(galleryImageVersionConfidentialVMEncryptionType) },
                    !empty(region.confidentialVMDiskEncryptionSetResourceId)
                      ? {
                          secureVMDiskEncryptionSetId: region.confidentialVMDiskEncryptionSetResourceId
                        }
                      : {}
                  )
                }
              : {}
          )
        }
      }
    : {}
))

var remoteImageVersionTargetRegions = map(defaultRemoteImageVersionTargetRegions, region => union(
    {
      name: region.name
      regionalReplicaCount: remoteImageVersionDefaultReplicaCount
      storageAccountType: remoteImageVersionStorageAccountType
    },
    !empty(region.diskEncryptionSetResourceId) || !empty(galleryImageVersionConfidentialVMEncryptionType)
      ? {
          encryption: {
            osDiskImage: union(
              !empty(region.diskEncryptionSetResourceId)
                ? { diskEncryptionSetId: region.diskEncryptionSetResourceId }
                : {},
              !empty(galleryImageVersionConfidentialVMEncryptionType)
                ? {
                    securityProfile: union(
                      { confidentialVMEncryptionType: any(galleryImageVersionConfidentialVMEncryptionType) },
                      !empty(region.confidentialVMDiskEncryptionSetResourceId)
                        ? { secureVMDiskEncryptionSetId: region.confidentialVMDiskEncryptionSetResourceId }
                        : {}
                    )
                  }
                : {}
            )
          }
        }
      : {}
))

var imageVersionEndOfLifeDate = imageVersionEOLinDays > 0
  ? dateTimeAdd(buildTimestamp, 'P${imageVersionEOLinDays}D')
  : ''

var imageVmName = namePattern('imageBuildVm', { prefix: depPrefix, unique: buildRunId })
var orchestrationVmName = namePattern('imageBuildOrchestrationVm', { prefix: depPrefix, unique: buildRunId })

var vmSecurityType = effectiveGalleryImageDefinitionSecurityType == 'TrustedLaunch'
  ? 'TrustedLaunch'
  : effectiveGalleryImageDefinitionSecurityType == 'ConfidentialVM' ? 'ConfidentialVM' : 'Standard'

var remoteLocation = !empty(remoteComputeGalleryResourceId) ? remoteComputeGallery!.location : ''

var vmAcceleratedNetworking = !empty(filter(
    imageDefinitionFeatures,
    feature => feature!.name == 'IsAcceleratedNetworkSupported'
  ))
  ? bool(filter(imageDefinitionFeatures, feature => feature!.name == 'IsAcceleratedNetworkSupported')[0]!.value)
  : false
var vmDiskControllerType = !empty(filter(imageDefinitionFeatures, feature => feature!.name == 'DiskControllerTypes'))
  ? contains(filter(imageDefinitionFeatures, feature => feature!.name == 'DiskControllerTypes')[0]!.value, 'NVMe')
      ? 'NVMe'
      : 'SCSI'
  : 'SCSI'

// * Prerequisite Resources * //

resource vnet 'Microsoft.Network/virtualNetworks@2023-05-01' existing = {
  name: split(subnetResourceId, '/')[8]
  scope: resourceGroup(split(subnetResourceId, '/')[2], split(subnetResourceId, '/')[4])
}

// * Resource Group * //

// imageBuildRg is intentionally ephemeral — a new uniquely-named resource group is
// created for every build run (the name includes buildTimestamp, which is derived
// from utcNow). This emulates the Azure Image Builder pattern: the build infrastructure
// (image VM, orchestration VM, storage) is isolated per run, and the orchestration VM
// deletes the entire resource group at the end of the build, leaving no residual
// resources. The non-deterministic name is by design and the linter warning
// (use-stable-resource-identifiers) can be safely suppressed for this resource.
resource imageBuildRg 'Microsoft.Resources/resourceGroups@2023-07-01' = if (empty(imageBuildResourceGroupId)) {
  #disable-next-line use-stable-resource-identifiers
  name: imageBuildResourceGroupName
  location: location
  tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
}

// * Managed Identity * //

resource existingCredentialsKeyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = if (!empty(existingCredentialsKeyVaultResourceId)) {
  scope: resourceGroup(split(existingCredentialsKeyVaultResourceId, '/')[2], split(existingCredentialsKeyVaultResourceId, '/')[4])
  name: last(split(existingCredentialsKeyVaultResourceId, '/'))
}

resource existingUserAssignedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' existing = if (!empty(userAssignedIdentityResourceId)) {
  scope: resourceGroup(split(userAssignedIdentityResourceId, '/')[2], split(userAssignedIdentityResourceId, '/')[4])
  name: last(split(userAssignedIdentityResourceId, '/'))
}

// * Image Definition * //

resource existingImageDefinition 'Microsoft.Compute/galleries/images@2024-03-03' existing = if (!empty(imageDefinitionResourceId)) {
  name: !empty(imageDefinitionResourceId)
    ? '${split(imageDefinitionResourceId, '/')[8]}/${last(split(imageDefinitionResourceId, '/'))}'
    : 'placeholder/placeholder'
  scope: resourceGroup(
    !empty(imageDefinitionResourceId) ? split(imageDefinitionResourceId, '/')[2] : subscription().subscriptionId,
    !empty(imageDefinitionResourceId) ? split(imageDefinitionResourceId, '/')[4] : 'placeholder'
  )
}

module imageDefinition '../shared/modules/resourceModules/compute/galleries/images/deploy.bicep' = if (empty(imageDefinitionResourceId)) {
  scope: resourceGroup(split(computeGalleryResourceId, '/')[2], split(computeGalleryResourceId, '/')[4])
  params: {
    location: location
    features: imageDefinitionFeatures
    galleryName: last(split(computeGalleryResourceId, '/'))
    name: galleryImageDefinitionName
    hyperVGeneration: galleryImageDefinitionHyperVGeneration
    osType: 'Windows'
    osState: 'Generalized'
    publisher: effectiveGalleryImageDefinitionPublisher
    offer: effectiveGalleryImageDefinitionOffer
    sku: effectiveGalleryImageDefinitionSku
    tags: union(tags[?'Microsoft.Compute/galleries/images'] ?? {}, {
      sourceImagePublisher: mpPublisher
      sourceImageOffer: mpOffer
      sourceImageSku: mpSku
    })
  }
}

resource remoteComputeGallery 'Microsoft.Compute/galleries@2024-03-03' existing = if (!empty(remoteComputeGalleryResourceId)) {
  name: last(split(remoteComputeGalleryResourceId, '/'))
  scope: resourceGroup(split(remoteComputeGalleryResourceId, '/')[2], split(remoteComputeGalleryResourceId, '/')[4])
}

module remoteImageDefinition '../shared/modules/resourceModules/compute/galleries/images/deploy.bicep' = if (!empty(remoteComputeGalleryResourceId)) {
  scope: resourceGroup(split(remoteComputeGalleryResourceId, '/')[2], split(remoteComputeGalleryResourceId, '/')[4])
  params: {
    galleryName: last(split(remoteComputeGalleryResourceId, '/'))
    location: remoteLocation
    name: empty(imageDefinitionResourceId) ? galleryImageDefinitionName : last(split(imageDefinitionResourceId, '/'))
    features: imageDefinitionFeatures
    hyperVGeneration: empty(imageDefinitionResourceId)
      ? galleryImageDefinitionHyperVGeneration
      : any(existingImageDefinition!.properties.hyperVGeneration)
    osType: 'Windows'
    osState: 'Generalized'
    publisher: empty(imageDefinitionResourceId)
      ? effectiveGalleryImageDefinitionPublisher
      : existingImageDefinition!.properties.identifier.publisher
    offer: empty(imageDefinitionResourceId)
      ? effectiveGalleryImageDefinitionOffer
      : existingImageDefinition!.properties.identifier.offer
    sku: empty(imageDefinitionResourceId)
      ? effectiveGalleryImageDefinitionSku
      : existingImageDefinition!.properties.identifier.sku
    tags: union(tags[?'Microsoft.Compute/galleries/images'] ?? {}, {
      sourceImagePublisher: mpPublisher
      sourceImageOffer: mpOffer
      sourceImageSku: mpSku
    })
  }
}

// * Role Assignments * //

// When creating a new resource group, grant the orchestration VM's system-assigned identity Contributor
// on the build RG. Contributor allows the cleanup script to delete the entire RG after the build.
// When an existing resource group is provided, all required roles must be pre-granted on the supplied UAI
// (use the imageManagement deployment with deployImageBuildResourceGroup=true to pre-stage this).
module roleAssignmentContributorBuildRg '../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = if (empty(imageBuildResourceGroupId)) {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    principalId: orchestrationVm.outputs.principalId
    roleDefinitionId: 'b24988ac-6180-42a0-ab88-20f7382dd24c' // Contributor
    principalType: 'ServicePrincipal'
  }
}

// * Orchestration VM * //

module orchestrationVm '../shared/modules/resourceModules/compute/virtualMachines/deploy.bicep' = {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    location: computeLocation
    name: orchestrationVmName
    nicName: replace(namingPolicy.patterns.nic, 'SHNAME', orchestrationVmName)
    osDiskName: replace(namingPolicy.patterns.osDisk, 'SHNAME', orchestrationVmName)
    #disable-next-line BCP422
    adminPassword: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminPassword')
      : virtualMachineAdminPassword
    #disable-next-line BCP422
    adminUsername: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminUserName')
      : virtualMachineAdminUserName
    enableAcceleratedNetworking: vmAcceleratedNetworking
    encryptionAtHost: encryptionAtHost
    imagePublisher: 'MicrosoftWindowsServer'
    imageOffer: 'WindowsServer'
    imageSku: '2019-datacenter-core-g2'
    licenseType: 'Windows_Server'
    diskControllerType: vmDiskControllerType
    securityType: 'TrustedLaunch'
    secureBootEnabled: true
    vTpmEnabled: true
    diskEncryptionSetResourceId: diskEncryptionSetResourceId
    subnetResourceId: subnetResourceId
    tags: tags[?'Microsoft.Compute/virtualMachines'] ?? {}
    systemAssignedIdentity: empty(imageBuildResourceGroupId)
    // The temporary-RG orchestration VM uses its system identity for ARM; it also
    // needs the supplied identity when it writes Run Command logs to blob storage.
    userAssignedIdentityResourceIds: !empty(userAssignedIdentityResourceId) && (!empty(imageBuildResourceGroupId) || !empty(logContainerUri))
      ? [userAssignedIdentityResourceId]
      : []
    vmSize: vmSize
  }
  dependsOn: [
    imageBuildRg
  ]
}

// * Image VM * //

module imageVm '../shared/modules/resourceModules/compute/virtualMachines/deploy.bicep' = {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    hibernationEnabled: !empty(filter(imageDefinitionFeatures, feature => feature!.name == 'IsHibernateSupported'))
      ? bool(filter(imageDefinitionFeatures, feature => feature!.name == 'IsHibernateSupported')[0]!.value)
      : false
    location: computeLocation
    name: imageVmName
    nicName: replace(namingPolicy.patterns.nic, 'SHNAME', imageVmName)
    osDiskName: replace(namingPolicy.patterns.osDisk, 'SHNAME', imageVmName)
    #disable-next-line BCP422
    adminPassword: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminPassword')
      : virtualMachineAdminPassword
    #disable-next-line BCP422
    adminUsername: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminUserName')
      : virtualMachineAdminUserName
    customImageResourceId: customSourceImageResourceId
    imagePublisher: mpPublisher
    imageOffer: mpOffer
    imageSku: mpSku
    osDiskSku: 'Premium_LRS'
    osDiskSizeGB: diskSizeGB
    diskControllerType: vmDiskControllerType
    encryptionAtHost: encryptionAtHost
    enableAcceleratedNetworking: vmAcceleratedNetworking
    securityType: vmSecurityType
    secureBootEnabled: vmSecurityType == 'TrustedLaunch' ? true : false
    vTpmEnabled: vmSecurityType == 'TrustedLaunch' ? true : false
    // For CVM builds, prefer the CVM DES on the image VM OS disk; fall back to the standard gallery DES when no CVM DES is provided
    // (e.g. when EncryptedWithPmk guest state is selected but a policy requires a DES on all VM disks).
    // For all other builds, apply the standard gallery DES.
    diskEncryptionSetResourceId: vmSecurityType == 'ConfidentialVM'
      ? (!empty(effectiveConfidentialVmDiskEncryptionSetResourceId)
          ? effectiveConfidentialVmDiskEncryptionSetResourceId
          : diskEncryptionSetResourceId)
      : diskEncryptionSetResourceId
    subnetResourceId: subnetResourceId
    tags: tags[?'Microsoft.Compute/virtualMachines'] ?? {}
    userAssignedIdentityResourceIds: !empty(userAssignedIdentityResourceId)
      ? [userAssignedIdentityResourceId]
      : []
    vmSize: vmSize
  }
  dependsOn: [
    imageBuildRg
  ]
}

// * Resize OS Disk Partition * //

module resizeDisk '../shared/modules/resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = if (diskSizeGB != 0 && diskSizeGB != 128) {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    location: computeLocation
    name: 'ResizeDisk'
    virtualMachineName: imageVm.outputs.name
    script: loadTextContent('scripts/Resize-Disk.ps1')
    treatFailureAsDeploymentFailure: true
  }
}

// * Image Customizations * //

module customizeImage 'modules/customizeImage.bicep' = {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    cloud: cloud
    appsToRemove: appsToRemove
    location: computeLocation
    cleanupDesktop: cleanupDesktop
    customizations: uniqueCustomizers
    buildTimestamp: buildTimestamp
    installFsLogix: installFsLogix
    installOneDrive: installOneDrive
    installTeams: installTeams
    requireTeamsWebRtc: requireTeamsWebRtc
    vdiOptimizationProfile: vdiOptimizationProfile
    vdiOptimizationAirGapped: vdiOptimizationAirGapped
    imageVmIdentityClientId: empty(userAssignedIdentityResourceId)
      ? ''
      : existingUserAssignedIdentity!.properties.clientId
    orchestrationVmIdentityClientId: empty(imageBuildResourceGroupId) || empty(userAssignedIdentityResourceId)
      ? ''
      : existingUserAssignedIdentity!.properties.clientId
    orchestrationVmName: orchestrationVm.outputs.name
    office365AppsToInstall: office365AppsToInstall
    imageVmName: imageVm.outputs.name
    teamsCloudType: teamsCloudType
    logBlobContainerUri: logContainerUri
    installUpdates: installUpdates
    updateService: updateService
    wsusServer: wsusServer
    artifactsContainerUri: artifactsContainerUriNormalized
    downloads: downloads
    downloadLatestMicrosoftContent: downloadLatestMicrosoftContent
    vdiCustomizations: uniqueVdiCustomizers
  }
  dependsOn: [
    resizeDisk
    roleAssignmentContributorBuildRg
  ]
}

// * VM Generalization * //

module generalizeImageVM 'modules/generalizeVm.bicep' = {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    #disable-next-line BCP422
    adminPassword: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminPassword')
      : virtualMachineAdminPassword
    #disable-next-line BCP422
    adminUsername: !empty(existingCredentialsKeyVaultResourceId)
      ? existingCredentialsKeyVault!.getSecret('VirtualMachineAdminUserName')
      : virtualMachineAdminUserName
    buildTimestamp: buildTimestamp
    imageVmName: imageVm.outputs.name
    location: location
    logBlobContainerUri: logContainerUri
    orchestrationVmName: orchestrationVm.outputs.name
    imageVmIdentityClientId: empty(userAssignedIdentityResourceId)
      ? ''
      : existingUserAssignedIdentity!.properties.clientId
    orchestrationVmIdentityClientId: empty(imageBuildResourceGroupId) || empty(userAssignedIdentityResourceId)
      ? ''
      : existingUserAssignedIdentity!.properties.clientId
  }
  dependsOn: [
    customizeImage
  ]
}

// * Capture Image * //

module captureImage 'modules/captureImage.bicep' = {
  params: {
    computeGalleryResourceId: computeGalleryResourceId
    hyperVGeneration: galleryImageDefinitionHyperVGeneration
    imageBuildResourceGroupName: imageBuildResourceGroupName
    imageDefinitionSecurityType: effectiveGalleryImageDefinitionSecurityType
    imageName: !empty(imageDefinitionResourceId)
      ? last(split(imageDefinitionResourceId, '/'))
      : imageDefinition!.outputs.name
    imageVersionDefaultReplicaCount: imageVersionDefaultReplicaCount
    imageVersionDefaultStorageAccountType: imageVersionDefaultStorageAccountType
    imageVersionExcludeFromLatest: imageVersionExcludeFromLatest
    imageVersionName: imageVersionName
    imageVersionReplicationRegions: localImageVersionTargetRegionsWithEncryption
    imageVersionEndOfLifeDate: imageVersionEndOfLifeDate
    location: computeLocation
    tags: tags
    diskEncryptionSetId: diskEncryptionSetResourceId
    confidentialVMEncryptionType: galleryImageVersionConfidentialVMEncryptionType
    secureVMDiskEncryptionSetId: effectiveConfidentialVmDiskEncryptionSetResourceId
    virtualMachineResourceId: imageVm.outputs.resourceId
  }
  dependsOn: [
    generalizeImageVM
  ]
}

// * Cleanup Temporary Resources * //

module removeImageBuildResources '../shared/modules/resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = {
  scope: resourceGroup(imageBuildResourceGroupName)
  params: {
    asyncExecution: true
    location: computeLocation
    name: 'RemoveImageBuildResources'
    virtualMachineName: orchestrationVm.outputs.name
    script: loadTextContent('scripts/Remove-ImageBuildResources.ps1')
    treatFailureAsDeploymentFailure: false
    parameters: [
      { name: 'ResourceManagerUri', value: environment().resourceManager }
      {
        name: 'UserAssignedIdentityClientId'
        value: empty(imageBuildResourceGroupId)
          ? ''
          : existingUserAssignedIdentity!.properties.clientId
      }
      {
        name: 'ResourceGroupId'
        value: empty(imageBuildResourceGroupId)
          ? '/subscriptions/${subscription().subscriptionId}/resourceGroups/${imageBuildResourceGroupName}'
          : ''
      }
      {
        name: 'ImageResourceId'
        value: contains(effectiveGalleryImageDefinitionSecurityType, 'Supported')
          ? captureImage.outputs.managedImageId
          : ''
      }
      { name: 'ImageVmResourceId', value: imageVm.outputs.resourceId }
      { name: 'ManagementVmResourceId', value: orchestrationVm.outputs.resourceId }
    ]
  }
  dependsOn: [
    remoteImageVersion
  ]
}

module remoteImageVersion '../shared/modules/resourceModules/compute/galleries/images/versions/deploy.bicep' = if (!empty(remoteComputeGalleryResourceId)) {
  scope: resourceGroup(split(remoteComputeGalleryResourceId, '/')[2], split(remoteComputeGalleryResourceId, '/')[4])
  params: {
    location: computeLocation
    name: imageVersionName
    galleryName: last(split(remoteComputeGalleryResourceId, '/'))
    imageDefinitionName: remoteImageDefinition!.outputs.name
    endOfLifeDate: imageVersionEndOfLifeDate
    excludeFromLatest: remoteImageVersionExcludeFromLatest
    replicaCount: remoteImageVersionDefaultReplicaCount
    storageAccountType: remoteImageVersionStorageAccountType
    sourceId: contains(effectiveGalleryImageDefinitionSecurityType, 'Supported') ? captureImage.outputs.managedImageId : ''
    virtualMachineId: !contains(effectiveGalleryImageDefinitionSecurityType, 'Supported') ? imageVm.outputs.resourceId : ''
    targetRegions: remoteImageVersionTargetRegions
    tags: tags[?'Microsoft.Compute/galleries/images/versions'] ?? {}
  }
}

output imageDefinitionId string = empty(imageDefinitionResourceId)
  ? imageDefinition!.outputs.resourceId
  : imageDefinitionResourceId
