// AVD Session Host Replacer Add-On
// Deploys automated session host lifecycle management for Azure Virtual Desktop

targetScope = 'subscription'

import { functionAppPaasNetworkingType, sessionHostReplacerPrivateDnsZoneResourceIdsType, resolveFunctionAppNetworking, requirePrivateEndpointSubnet } from '../../shared/modules/orchestration/networking/scenarios.bicep'
import { artifactCustomizationType } from '../../shared/modules/orchestration/customizations/types.bicep'
import { functionAppNames, resourceNameForType, namingConventionConfig } from '../../shared/modules/orchestration/naming/naming.bicep'
import { namingPolicy, namePattern, scopeIdUnique } from '../../shared/modules/orchestration/naming/internal.bicep'
import { validateCloudCacheSharding, validateOfficeStorageAccounts, validateObjectSpecificSettings } from '../../shared/modules/orchestration/fslogix/fslogix.bicep'

func initiationMinuteField(schedule string) string => filter(split(replace(trim(schedule), '\t', ' '), ' '), field => !empty(field))[1]

// Lists, ranges and steps use the first term's start; a wildcard starts at minute zero.
func initiationMinuteAnchor(minuteField string) int => int(replace(first(split(first(split(first(split(minuteField, ',')), '/')), '-')), '*', '0'))

@export()
func continuationTimerSchedule(mode string, schedule string) string => mode == 'DeleteFirst'
  ? '0 * * * * *'
  : '0 ${join(map(range(0, 12), tick => string((initiationMinuteAnchor(initiationMinuteField(schedule)) + 1) % 5 + tick * 5)), ',')} * * * *'

// ========== //
// Parameters //
// ========== //

// ================================================================================================
// Common Parameters
// These parameters apply to the overall deployment and are shared across multiple resources.
// ================================================================================================

@description('Required. The location for all resources.')
param location string = deployment().location

@description('Optional. Name of the resource group where the function app and its supporting resources are deployed. Defaults to the virtual machines resource group.')
param functionAppResourceGroupName string = last(split(virtualMachinesResourceGroupId, '/'))

@description('Optional. Tags for all resources.')
param tags object = {}

// ================================================================================================
// Naming Convention Parameters
// ================================================================================================

// Naming convention controlling how Function App infrastructure resources are named.
// Should match the convention used when deploying the host pool. Pre-populated from the
// hpNamingConvention tag on the host pool resource.
@description('Optional. Function App infrastructure naming convention; match the host pool convention. The Portal populates it from the hpNamingConvention tag.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Optional. Host-pool identifier from hpIdentifier; empty uses the host-pool resource name. Appends shr. Overlength Storage identifiers compact with a matching app hash; other overlength names require overrides.')
param identifier string = ''

// Optional. Overrides for resource type abbreviations used when computing infrastructure resource
// names. Only the keys you provide are overridden; all others use CAF defaults. Supported keys:
// functionApps, appServicePlans, applicationInsights, templateSpecs, userAssignedIdentities,
// privateEndpoints, networkInterfaces.
@description('Optional. Partial resource-type abbreviation overrides for Function App infrastructure. Unspecified keys retain shared defaults.')
param namingResourceTypeCodes object = {}

// ================================================================================================
// Brownfield Naming Override Parameters
// These parameters allow explicit control over resource naming for brownfield deployments.
// When specified, these override the naming convention for individual resources.
// ================================================================================================

// Optional. Explicit name for the Function App. If not provided, name is derived from host pool naming
// convention. Use this for brownfield deployments with non-standard host pool names. Must be globally
// unique and follow Azure naming rules (2-60 chars, alphanumeric and hyphens).
@description('Optional. Complete Function App name override; otherwise generated. Must be globally unique, 2-60 alphanumeric or hyphen characters.')
@maxLength(60)
param functionAppNameOverride string = ''

// Optional. Explicit name for the Storage Account (used by Function App). If not provided, name is
// derived from host pool naming convention. Use this for brownfield deployments with non-standard host
// pool names. Must be globally unique, 3-24 chars, lowercase alphanumeric only.
@description('Optional. Complete runtime storage account name override; otherwise generated. Must be globally unique, 3-24 lowercase alphanumeric characters.')
@maxLength(24)
param storageAccountNameOverride string = ''

// Optional. Explicit name for the storage encryption user-assigned identity. If not provided, name is
// derived from host pool naming convention. Use this for brownfield deployments where a CMK identity
// was previously created with a specific name. Must follow Azure naming rules (3-128 chars,
// alphanumeric, hyphens, underscores).
@description('Optional. Storage encryption identity name override; otherwise generated. Use 3-128 alphanumeric, hyphen, or underscore characters.')
@maxLength(128)
param storageEncryptionIdentityNameOverride string = ''

// Required. Naming convention for session host virtual machines. SHNAME is replaced with the session
// host name at deploy time (e.g., "SHNAME" becomes "avdhost001"). Pre-populated from the
// virtualMachineNameConv tag on the hosts resource group.
@description('Required. Session-host VM name pattern; SHNAME is replaced at deployment. The Portal reads the virtualMachineNameConv tag from the hosts resource group.')
param virtualMachineNameConv string = 'SHNAME'

@description('Required. Naming convention for session host OS disks. SHNAME is replaced with the session host name at deploy time. Pre-populated from the virtualMachineDiskNameConv tag on the hosts resource group.')
param virtualMachineDiskNameConv string = 'SHNAME-osdisk'

@description('Required. Naming convention for session host network interfaces. SHNAME is replaced with the session host name at deploy time. Pre-populated from the virtualMachineNicNameConv tag on the hosts resource group.')
param virtualMachineNicNameConv string = 'SHNAME-nic'

@description('Required. Naming convention for availability sets. ## is replaced with the set index (e.g., "avset-##" becomes "avset-01"). Pre-populated from the availabilitySetNameConv tag on the hosts resource group.')
param availabilitySetNameConv string = 'avset-##'

// Optional. Explicit name for the App Service Plan. If not provided, name is derived from the naming
// convention. Use this for brownfield deployments where an existing plan was created with a
// non-standard name, or when sharing an ASP across add-ons.
@description('Optional. Complete App Service plan name override for a managed plan; otherwise generated. Does not select an existing plan by resource ID.')
@maxLength(40)
param appServicePlanNameOverride string = ''

// ================================================================================================
// Function App Infrastructure Parameters
// These parameters configure the Azure Function App infrastructure including networking, 
// security, encryption, and monitoring capabilities.
// ================================================================================================

// Optional. The resource ID of the User-Assigned Managed Identity with Microsoft Graph API permissions
// (Device.ReadWrite.All, DeviceManagementManagedDevices.ReadWrite.All). The identity must be in the
// same Azure region as the Function App because Microsoft.Web enforces regional identity isolation. If
// not provided, the function app will use its system-assigned managed identity.
@description('Optional. Existing same-region app UAI with Device.ReadWrite.All and DeviceManagementManagedDevices.ReadWrite.All Graph permissions; empty uses system-assigned identity.')
param sessionHostReplacerUserAssignedIdentityResourceId string = ''

@description('Optional. The resource ID of an existing App Service Plan for the function app. If not provided, a new plan will be deployed.')
param existingAppServicePlanResourceId string = ''

// Optional. The name of the resource group to deploy the new App Service Plan into. Leave empty to
// deploy into the same resource group as the function app. Useful when sharing a single App Service
// Plan across multiple add-ons in a central operations resource group.
@description('Optional. Resource group for a new App Service plan. Empty uses the Function App resource group; ignored when an existing plan ID is supplied.')
param appServicePlanResourceGroupName string = ''

@description('Optional. The SKU for the App Service Plan. Only applies if existingAppServicePlanResourceId is not provided. Default is P0v3 for cost optimization.')
@allowed([
  'PremiumV3_P0v3'
  'PremiumV3_P1v3'
  'PremiumV3_P2v3'
  'PremiumV3_P3v3'
])
param appServicePlanSku string = 'PremiumV3_P0v3'

@description('Optional. Whether to deploy the App Service Plan with zone redundancy. Only applies if existingAppServicePlanResourceId is not provided. Default is false.')
param appServicePlanZoneRedundant bool = false





@description('Conditional. Existing delegated subnet for outbound VNet integration. Required for private runtime Storage; independent of inbound private endpoints and firewall allowlists.')
param functionAppDelegatedSubnetResourceId string = ''

@description('Optional. Runtime Storage and Function App inbound networking. Omitted fields use private endpoints and disabled public access. Each family has independent IP and service-endpoint subnet lists.')
param infrastructureNetworkingConfig functionAppPaasNetworkingType = {}

@sealed()
type replacerPrivateEndpointSubnetResourceIdsType = {
  storage: string?
  functionApp: string?
}

@description('Conditional. Independent existing storage and functionApp private endpoint subnet IDs. They may share a nondelegated subnet, but must be separate from outbound integration.')
param privateEndpointSubnetResourceIds replacerPrivateEndpointSubnetResourceIdsType = {}

@description('Optional. Blob, Table and websites private DNS zone IDs. Empty values require approved external DNS; Queue is not used by this timer-only add-on.')
param privateDnsZoneResourceIds sessionHostReplacerPrivateDnsZoneResourceIdsType = {}

@description('Optional. The resource ID of the Key Vault for encryption. Required if keyManagementStorageAccounts is set to Customer.')
param encryptionKeyVaultResourceId string = ''

@description('Optional. Key management solution for storage accounts. Options: Platform, Customer.')
@allowed([
  'PlatformManaged'
  'CustomerManaged'
  'CustomerManagedHSM'
])
param keyManagementStorageAccounts string = 'PlatformManaged'

@description('Optional. Log Analytics Workspace resource ID for Application Insights.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Private Link Scope resource ID for Application Insights.')
param azureMonitorPrivateLinkScopeResourceId string = ''

// ================================================================================================
// Function App Runtime/Execution Parameters
// These parameters control the behavior and execution logic of the session host replacer function,
// including lifecycle policies, tagging strategies, device cleanup, and execution schedule.
// ================================================================================================

// Optional. PowerShell worker version for the Function App. Use a version supported by Azure Functions
// runtime v4 in the deployment region. Preview versions are permitted. Existing Function Apps change
// versions only when this template is redeployed with a different value.
@description('Optional. PowerShell worker version supported by Functions v4 in the deployment region. Redeploy to change an existing app\'s worker version.')
param powerShellVersion string = '7.6'

@description('Required. The resource ID of the Key Vault containing session host credential secrets (VirtualMachineAdminPassword, VirtualMachineAdminUserName, DomainJoinUserPassword, DomainJoinUserPrincipalName).')
param credentialsKeyVaultResourceId string

@description('Optional. Existing session-host Template Spec resource ID or pinned version resource ID. A parent ID resolves a version at runtime. Empty creates a new Template Spec.')
param sessionHostTemplateSpecResourceId string = ''

@description('Optional. Complete Template Spec name to create; otherwise uses the shared session-hosts purpose.')
param templateSpecName string = ''

@description('Optional. The version of the Template Spec. Default is 1.0.0.')
param templateSpecVersion string = '1.0.0'

// Optional. Timer schedule for the function app (NCrontab format: {second} {minute} {hour} {day}
// {month} {day-of-week}). Default runs every 30 minutes starting at minute 0 (runs at :00 and :30). To
// stagger across deployments, vary the minute (e.g., "0 15,45 * * * *" runs at :15 and :45 past each
// hour). For half-hourly execution during specific hours, use "0 0,30 8-17 * * 1-5" for 8 AM to 5 PM
// weekdays. The UI form automatically generates the correct format when you select hours and start
// minute.
@description('Optional. Six-field NCRONTAB timer schedule including seconds. Default runs at minutes 0 and 30 each hour; the Portal can generate this value.')
param timerSchedule string = '0 0,30 * * * *'

// InitiationEnabled is an operator hold for new cycles, not a worker drain/repair kill switch.
@description('Optional. Allow new replacement cycles to begin. False holds initiation while an active continuation cycle can still drain or repair. Default true.')
param initiationEnabled bool = true

@description('Optional. No-progress limit for new operations, excluding scheduled authorization waits. Blocks expansion but permits checkpointed recovery. Default 168 hours.')
@minValue(1)
@maxValue(720)
param continuationTimeoutHours int = 168

@description('Optional. Whether to deploy the Azure Monitor Workbook dashboard into the selected Log Analytics workspace resource group. Deployments that use the same workspace converge on the same workbook. Default is true.')
param deployWorkbook bool = true

@description('Optional. The Azure region for the centralized workbook deployment. Defaults to the function app location. The workbook location does not affect its ability to query cross-region Application Insights instances.')
param workbookLocation string = location

// Optional. Replacement mode strategy. SideBySide adds new hosts before deleting old ones. DeleteFirst
// continuously replaces idle hosts with a capacity floor. A guarded one-time maintenance request can
// temporarily expedite a configured DeleteFirst replacer without redeployment. Default is SideBySide.
@description('Optional. SideBySide adds hosts before retiring old ones; DeleteFirst replaces idle hosts subject to capacity safeguards.')
@allowed([
  'SideBySide'
  'DeleteFirst'
])
param replacementMode string = 'SideBySide'

@description('Optional. The grace period in hours after draining before deleting session hosts WITH active sessions. Default is 24 hours.')
@minValue(1)
@maxValue(168)
param drainGracePeriodHours int = 24

// Optional. Minimum drain time in minutes for session hosts with ZERO sessions before deletion. With
// hourly scheduling: 0=current run, 1-60=next run (~1hr), 61-120=second run (~2hrs). Values >0 provide
// safety buffer for API lag, race conditions, and admin intervention. Default is 15 minutes.
@description('Optional. Minimum drain time for hosts with no sessions before deletion. Nonzero values provide a safety buffer; default is 15 minutes.')
@minValue(0)
@maxValue(120)
param minimumDrainMinutes int = 15

// Optional. DeleteFirst safety floor used when no enabled scaling-plan schedule is evaluable. With a
// scaling plan, RampDown and OffPeak use its target but always retain at least one online healthy
// host; new destructive batches freeze 60 minutes before RampUp and throughout RampUp and Peak. The
// floor is capped at target minus one so pools with at least two hosts can progress one host at a
// time. Only applies when replacementMode is DeleteFirst. Default is 80%.
@description('Optional. DeleteFirst fallback healthy-capacity floor when no scaling schedule is evaluable. Scaling-plan guards also apply; default is 80%.')
@minValue(20)
@maxValue(100)
param minimumCapacityPercentage int = 80

// Optional. Absolute blast-radius ceiling for hosts deleted and replaced per cycle in DeleteFirst
// mode. Progressive scale-up can select a smaller batch, and the online healthy capacity floor can
// reduce it further. Lower values are slower and more conservative. Only applies when replacementMode
// is DeleteFirst. Default is 50.
@description('Optional. Absolute DeleteFirst deletion/replacement ceiling per cycle; batching and capacity safeguards can reduce it. Default is 50.')
@minValue(1)
@maxValue(100)
param maxDeletionsPerCycle int = 50

// Optional. Minimum host index for hostname numbering. Gap-filling logic starts from this index when
// deploying new hosts (e.g., 1 allows host01, host02; 10 allows host10, host11). Applies to both
// DeleteFirst and SideBySide modes. Default is 1.
@description('Optional. Lowest host-numbering index used by gap filling in both replacement modes. Default is 1.')
@minValue(0)
@maxValue(999)
param minimumHostIndex int = 1

// Optional. Enable shutdown retention for replaced session hosts in SideBySide mode. When enabled, old
// session hosts are shutdown (deallocated) instead of deleted, allowing for rollback. They are
// automatically deleted after the retention period expires. Only applies when replacementMode is
// SideBySide. Default is false.
@description('Optional. SideBySide only: deallocate replaced hosts for rollback, then delete them after shutdownRetentionDays. Default is false.')
param enableShutdownRetention bool = false

// Optional. Number of days to retain shutdown session hosts before automatic deletion in SideBySide
// mode. Provides rollback window in case issues are discovered with new hosts. Only applies when
// replacementMode is SideBySide and enableShutdownRetention is true. Default is 3 days.
@description('Optional. Retention days for replaced hosts when SideBySide shutdown retention is enabled. Default is 3.')
@minValue(1)
@maxValue(7)
param shutdownRetentionDays int = 3

// Required. The target number of session hosts to maintain in the host pool. Set to 0 for auto-detect
// mode: the function will automatically maintain whatever count exists when a replacement cycle
// begins, allowing you to manually scale between image updates.
@description('Required. Target host count. Zero detects and retains the host count present when a replacement cycle begins.')
@minValue(0)
@maxValue(1000)
param targetSessionHostCount int = 0

@description('Optional. Whether to fix session host tags during execution. Default is true.')
param fixSessionHostTags bool = true

@description('Optional. Whether to include pre-existing session hosts in automation. Default is true.')
param includePreExistingSessionHosts bool = true

@description('Optional. Tag name to identify session hosts included in automation. Default is IncludeInAutoReplace.')
param tagIncludeInAutomation string = 'IncludeInAutoReplace'

@description('Optional. Tag name for deploy timestamp. Default is AutoReplaceDeployTimestamp.')
param tagDeployTimestamp string = 'AutoReplaceDeployTimestamp'

@description('Optional. Tag name for pending drain timestamp. Default is AutoReplacePendingDrainTimestamp.')
param tagPendingDrainTimestamp string = 'AutoReplacePendingDrainTimestamp'

@description('Optional. Tag name for shutdown timestamp in SideBySide mode with shutdown retention. Default is AutoReplaceShutdownTimestamp.')
param tagShutdownTimestamp string = 'AutoReplaceShutdownTimestamp'

@description('Optional. Tag name for scaling plan exclusion. Default is ScalingPlanExclusion.')
param tagScalingPlanExclusion string = 'ScalingPlanExclusion'

@description('Optional. Tag name used to record successful AVD health validation for the exact deployed image. Default is AutoReplaceValidatedImage.')
param tagValidatedImage string = 'AutoReplaceValidatedImage'

// SideBySide can reuse names vacated by manual VM deletion, so native Entra join requires
// directory cleanup in every mode. AD DS hybrid-joined machines retain optional cleanup.
@description('Remove Entra records. Always enabled for native Entra join; optional for AD DS and hybrid-joined machines. Default is true.')
param removeEntraDevice bool = true

// Enrolled native Entra joined hosts require Intune cleanup; enrolled AD DS hybrid-joined machines
// retain optional, recommended cleanup. Intune is unavailable in Secret and Top Secret: disable
// enrollment and cleanup unless the environment support team confirms availability.
@description('Remove Intune records. Always enabled for enrolled native Entra join; optional for hybrid join. Default is true.')
param removeIntuneDevice bool = true

// Optional. Enable percentage-based progressive batching for both replacement modes. The function
// starts with a percentage of the remaining needed hosts and increases after successful deployment and
// registration. Mode-specific batch ceilings still apply. Default is false.
@description('Optional. Increase deployment batches after successful deployment and registration, within mode-specific ceilings. Default is false.')
param enableProgressiveScaleUp bool = false

@description('Optional. Initial deployment size as a percentage of the hosts still needed. Used when progressive scale-up is enabled. Default is 20%.')
@minValue(1)
@maxValue(100)
param initialDeploymentPercentage int = 20

@description('Optional. Percentage increment added after the configured number of successful deployment and registration runs. Used when progressive scale-up is enabled. Default is 40%.')
@minValue(5)
@maxValue(50)
param scaleUpIncrementPercentage int = 40

// Optional. Maximum number of hosts to deploy per run in SideBySide mode. Controls the pace of new
// deployments - function adds this many new hosts in parallel before deleting old ones. Lower values =
// slower rollout, higher values = faster but more resource-intensive. Only applies when
// replacementMode is SideBySide. Default is 100.
@description('Optional. Maximum hosts deployed per run in SideBySide mode; controls rollout pace and concurrency. Default is 100.')
@minValue(1)
@maxValue(1000)
param maxDeploymentBatchSize int = 100

@description('Optional. Number of consecutive successful deployment runs required before increasing the deployment percentage. Default is 1.')
@minValue(1)
@maxValue(5)
param successfulRunsBeforeScaleUp int = 1

@description('Optional. Minimum image publication age in days before image-based replacement. Applies to both replacement modes, including pilot pools. Default is 0.')
@minValue(0)
@maxValue(30)
param replaceSessionHostOnNewImageVersionDelayDays int = 0

@description('Optional. Allow replacement with an older image version. False prevents unintended rollbacks, including in pilot pools.')
param allowImageVersionRollback bool = false

// Use only on dedicated pilot pools. Publish candidates excluded from latest, validate the
// exact version in pilot, then clear the exclusion to release it to production. This does not
// bypass replication, publication-age delay, rollback protection, or host readiness checks.
@description('Optional. Pilot pools only: include gallery versions excluded from latest globally or regionally. Selects the highest numeric replicated version. Default is false; pinned and marketplace references are unchanged.')
param includeExcludedImageVersions bool = false

// ================================================================================================
// Session Host Configuration Parameters
// These parameters define the configuration for session hosts that will be deployed as replacements.
// They are passed to the Template Spec deployment when creating new session hosts.
// ================================================================================================
@description('Required. The resource ID of the resource group where virtual machines are deployed.')
param virtualMachinesResourceGroupId string

@description('Required. The resource ID of the AVD Host Pool where session hosts will be registered.')
param hostPoolResourceId string

@description('Required. The VM name prefix used for session hosts.')
param sessionHostNamePrefix string

@description('Optional. VM name index length for padding.')
param sessionHostNameIndexLength int = 2

@description('Required. Image reference for session host VMs. Use {"publisher":"...","offer":"...","sku":"..."} for marketplace images or {"id":"..."} for Compute Gallery images.')
param imageReference object

@description('Optional. The VM size for session hosts.')
param virtualMachineSize string = 'Standard_D4ads_v6'

@description('Required. The subnet resource ID for session host NICs.')
param virtualMachineSubnetResourceId string

@description('Optional. The identity solution for session hosts.')
@allowed([
  'ActiveDirectoryDomainServices'
  'EntraDomainServices'
  'EntraKerberos-Hybrid'
  'EntraKerberos-CloudOnly'
  'EntraId'
])
param identitySolution string = 'ActiveDirectoryDomainServices'

@description('Optional. Allow Entra-joined replacement hosts to retrieve Microsoft Entra Kerberos TGTs at logon, independently of FSLogix storage authentication.')
param enableCloudKerberosTicketRetrieval bool = false

@description('Optional. The domain name for domain join.')
param domainName string = ''

@description('Optional. The OU path for domain join.')
param ouPath string = ''

@description('Optional. Enable Intune enrollment for Entra joined VMs.')
param intuneEnrollment bool = false

@description('Optional. The time zone for session hosts.')
param timeZone string = 'Eastern Standard Time'

@description('Optional. Availability configuration.')
@allowed([
  'AvailabilityZones'
  'AvailabilitySets'
  'None'
])
param availability string = 'None'

@description('Optional. Availability zones for session hosts.')
param availabilityZones string[] = []

@description('Optional. Security type for session hosts.')
@allowed([
  'Standard'
  'TrustedLaunch'
  'ConfidentialVM'
])
param securityType string = 'TrustedLaunch'

@description('Optional. Enable secure boot.')
param secureBootEnabled bool = true

@description('Optional. Enable vTPM.')
param vTpmEnabled bool = true

@description('Optional. Enable integrity monitoring.')
param integrityMonitoring bool = true

@description('Optional. Enable encryption at host.')
param encryptionAtHost bool = true

@description('Optional. Enable confidential VM OS disk encryption.')
param confidentialVMOSDiskEncryption bool = false

@description('Optional. OS disk size in GB. 0 uses image default.')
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
param diskSizeGB int = 0

@description('Optional. OS disk SKU.')
@allowed([
  'Premium_LRS'
  'StandardSSD_LRS'
  'Standard_LRS'
])
param diskSku string = 'Premium_LRS'

@description('Optional. Enable accelerated networking.')
param enableAcceleratedNetworking bool = true

@description('Optional. Enable IPv6 dynamic private IP on session hosts.')
param enableIPv6 bool = false

@description('Optional. Enable monitoring with Azure Monitor Agent.')
param enableMonitoring bool = false

@description('Optional. Existing disk encryption set resource ID.')
param diskEncryptionSetResourceId string = ''

@description('Optional. AVD Insights data collection rules resource ID.')
param avdInsightsDataCollectionRulesResourceId string = ''

@description('Optional. Data collection endpoint resource ID.')
param dataCollectionEndpointResourceId string = ''

@description('Optional. FSLogix configuration - enable session host configuration.')
param fslogixConfigureSessionHosts bool = false

@description('Optional. FSLogix container type.')
@allowed([
  'ProfileContainer'
  'ProfileOfficeContainer'
  'CloudCacheProfileContainer'
  'CloudCacheProfileOfficeContainer'
])
param fslogixContainerType string = 'ProfileContainer'

@description('Optional. FSLogix container size in MBs.')
param fslogixSizeInMBs int = 30000

@description('Optional. FSLogix storage service.')
@allowed([
  'AzureFiles'
  'AzureNetAppFiles'
])
param fslogixStorageService string = 'AzureFiles'

@description('Optional. Local Profile Azure Files account IDs in shard order.')
param fslogixLocalProfileStorageAccountResourceIds string[] = []
@description('Optional. Separate Office account IDs paired by shard index with local Profile accounts.')
param fslogixLocalOfficeStorageAccountResourceIds string[] = []

@description('Optional. Remote Profile Azure Files account IDs in shard order for Cloud Cache.')
param fslogixRemoteProfileStorageAccountResourceIds string[] = []
@description('Optional. Separate Office account IDs paired by shard index with remote Profile accounts.')
param fslogixRemoteOfficeStorageAccountResourceIds string[] = []

@description('Optional. FSLogix local NetApp volume resource IDs. Provide one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order.')
param fslogixLocalNetAppVolumeResourceIds string[] = []

@description('Optional. FSLogix remote NetApp volume resource IDs. Provide none, one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order.')
param fslogixRemoteNetAppVolumeResourceIds string[] = []

@description('Optional. Ordered group names for per-group FSLogix ObjectSpecific settings; paired with shard positions.')
param fslogixOSSGroups string[] = []

@allowed(['None', 'ShardPerms', 'ShardOSS'])
@description('Optional. Existing Azure Files sharding mode; required for Cloud Cache compatibility validation.')
param fslogixShardOptions string = 'None'

@description('Optional. Custom URL for AVD Agent Boot Loader MSI installer. When empty, defaults to publicly documented sources (go.microsoft.com links for public clouds, aka.ms perma-links for air-gapped clouds).')
param agentBootLoaderDownloadUrl string = ''

@description('Optional. Custom URL for AVD Agent MSI installer. When empty, defaults to publicly documented sources (go.microsoft.com links for public clouds, aka.ms perma-links for air-gapped clouds).')
param agentDownloadUrl string = ''

@description('Optional. Artifacts container URI for custom scripts.')
param artifactsContainerUri string = ''

@description('Optional. Artifacts user assigned identity resource ID.')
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
//   }
// ]
@description('Optional. Session-host customization objects with name, blobNameOrUri, and installer/script arguments.')
param sessionHostCustomizations artifactCustomizationType[] = []

// ========== //
// Variables  //
// ========== //

var resolvedNetworking = resolveFunctionAppNetworking(infrastructureNetworkingConfig)
var storagePublicNetworkAccess = resolvedNetworking.storage.publicNetworkAccess == 'Disabled' && !storagePrivateEndpoint
  ? fail('Runtime Storage with public access Disabled requires storage private endpoints. Enable infrastructureNetworkingConfig.storage.privateEndpoint or select an approved public Storage access policy.')
  : resolvedNetworking.storage.publicNetworkAccess
var storageServiceEndpointSubnetResourceIds = storagePublicNetworkAccess == 'EnabledWithRestrictions' && !storagePrivateEndpoint && !empty(trim(functionAppDelegatedSubnetResourceId)) && !contains(map(resolvedNetworking.storage.serviceEndpointSubnetResourceIds, id => toLower(trim(id))), toLower(trim(functionAppDelegatedSubnetResourceId)))
  ? fail('infrastructureNetworkingConfig.storage.serviceEndpointSubnetResourceIds must include functionAppDelegatedSubnetResourceId when restricted runtime Storage has no private endpoint. Enable a compatible Storage service endpoint on that subnet before deployment.')
  : resolvedNetworking.storage.serviceEndpointSubnetResourceIds
var storagePrivateEndpoint = resolvedNetworking.storage.privateEndpoint
var functionAppPublicNetworkAccess = resolvedNetworking.functionApp.publicNetworkAccess
var functionAppServiceEndpointSubnetResourceIds = functionAppPrivateEndpoint && functionAppPublicNetworkAccess == 'EnabledWithRestrictions' && !empty(resolvedNetworking.functionApp.serviceEndpointSubnetResourceIds)
  ? fail('Function App Microsoft.Web service-endpoint access restrictions cannot be combined with a Function App private endpoint. Disable the app private endpoint or use an approved IP-based parameter-file policy.')
  : resolvedNetworking.functionApp.serviceEndpointSubnetResourceIds
var functionAppPrivateEndpoint = resolvedNetworking.functionApp.privateEndpoint
var storagePrivateEndpointSubnetResourceId = storagePrivateEndpoint
  ? requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?storage ?? '', true, 'storage')
  : ''
var functionAppPrivateEndpointSubnetResourceId = functionAppPrivateEndpoint
  ? requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?functionApp ?? '', true, 'functionApp')
  : ''
var blobPrivateDnsZoneResourceId = privateDnsZoneResourceIds.?blob ?? ''
var tablePrivateDnsZoneResourceId = privateDnsZoneResourceIds.?table ?? ''
var websitesPrivateDnsZoneResourceId = privateDnsZoneResourceIds.?websites ?? ''
var functionAppOutboundSubnetResourceId = (storagePrivateEndpoint || (storagePublicNetworkAccess == 'EnabledWithRestrictions' && !empty(resolvedNetworking.storage.serviceEndpointSubnetResourceIds))) && empty(trim(functionAppDelegatedSubnetResourceId))
  ? fail('functionAppDelegatedSubnetResourceId is required to reach private or subnet-restricted runtime Storage. Private endpoint placement does not configure outbound VNet integration.')
  : !empty(trim(functionAppDelegatedSubnetResourceId)) && contains(map([storagePrivateEndpointSubnetResourceId, functionAppPrivateEndpointSubnetResourceId], id => toLower(trim(id))), toLower(trim(functionAppDelegatedSubnetResourceId)))
    ? fail('Function outbound integration must use a separate delegated subnet from all selected private endpoints.')
    : functionAppDelegatedSubnetResourceId

var aspResourceGroupName = empty(appServicePlanResourceGroupName) ? functionAppResourceGroupName : appServicePlanResourceGroupName
var hostPoolName = last(split(hostPoolResourceId, '/'))
var hostPoolResourceGroupName = split(hostPoolResourceId, '/')[4]
var hostPoolSubscriptionId = split(hostPoolResourceId, '/')[2]
var virtualMachineResourceGroupLocation = reference(virtualMachinesResourceGroupId, '2021-04-01', 'Full').location
var virtualMachinesResourceGroupName = last(split(virtualMachinesResourceGroupId, '/'))
var virtualMachinesSubscriptionId = split(virtualMachinesResourceGroupId, '/')[2]
var templateSpecResourceGroupName = !empty(sessionHostTemplateSpecResourceId)
  ? split(sessionHostTemplateSpecResourceId, '/')[4]
  : functionAppResourceGroupName
var templateSpecSubscriptionId = !empty(sessionHostTemplateSpecResourceId)
  ? split(sessionHostTemplateSpecResourceId, '/')[2]
  : subscription().subscriptionId

var cloud = toLower(environment().name)
// the graph endpoint varies for USGov and other US clouds. The DoD cloud uses a different endpoint. It will be handled within the function app code.
var graphEndpoint = cloud == 'azureusgovernment'
  ? 'https://graph.microsoft.us'
  : startsWith(cloud, 'us') ? 'https://graph${replace(environment().suffixes.storage, 'core', '')}' : 'https://graph.microsoft.com'
// Preserve the deployment-operation prefix independently of infrastructure names.
var uniqueStringHosts = scopeIdUnique(virtualMachinesSubscriptionId, virtualMachinesResourceGroupName)

var effectiveIdentifier = !empty(identifier) ? identifier : hostPoolName
var applicationIdentifier = '${effectiveIdentifier}-${namingPolicy.identifiers.sessionHostReplacer}'
var effectiveNamingConvention = !empty(namingResourceTypeCodes) ? union(namingConvention, { resourceTypeCodes: namingResourceTypeCodes }) : namingConvention
var namingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: functionAppResourceGroupName
  location: location
  cloud: environment().name
}
var effectiveEnableShutdownRetention = replacementMode == 'SideBySide' && enableShutdownRetention
var isEntraJoined = contains([
  'EntraId'
  'EntraKerberos-Hybrid'
  'EntraKerberos-CloudOnly'
], identitySolution)
var effectiveRemoveEntraDevice = removeEntraDevice || isEntraJoined
var effectiveRemoveIntuneDevice = removeIntuneDevice || isEntraJoined && intuneEnrollment

var naming = functionAppNames(effectiveNamingConvention, applicationIdentifier, namingContext, {
  functionAppName: functionAppNameOverride
  storageAccountName: storageAccountNameOverride
  storageEncryptionIdentityName: storageEncryptionIdentityNameOverride
})
var appServicePlanName = !empty(existingAppServicePlanResourceId)
  ? last(split(existingAppServicePlanResourceId, '/'))
  : !empty(appServicePlanNameOverride) ? appServicePlanNameOverride
    : resourceNameForType(effectiveNamingConvention, 'Microsoft.Web/serverfarms', namingPolicy.identifiers.sessionHostReplacer, union(namingContext, {
      resourceGroupName: aspResourceGroupName
    }))
// Enterprise workbook - one deterministic workbook per selected Log Analytics workspace.
// The guarded fallbacks keep expressions valid when monitoring and workbook deployment are disabled.
var workbookSubscriptionId = !empty(logAnalyticsWorkspaceResourceId)
  ? split(logAnalyticsWorkspaceResourceId, '/')[2]
  : subscription().subscriptionId
var workbookResourceGroupName = !empty(logAnalyticsWorkspaceResourceId)
  ? split(logAnalyticsWorkspaceResourceId, '/')[4]
  : functionAppResourceGroupName
var workbookName = guid(toLower(logAnalyticsWorkspaceResourceId), 'session-host-replacer-workbook')

var storageEncryptionIdentityName = naming.storageEncryptionIdentityName
var templateSpecNameFinal = !empty(sessionHostTemplateSpecResourceId)
  ? last(split(sessionHostTemplateSpecResourceId, '/'))
  : !empty(templateSpecName) ? templateSpecName : resourceNameForType(effectiveNamingConvention, 'Microsoft.Resources/templateSpecs', namingPolicy.templateSpecs.sessionHosts, namingContext)
var encryptionKeyName = namePattern('storageCmkKey', { identifier: applicationIdentifier })

// Start storage CMK provisioning before the Function App prerequisites. This gives the
// key-scoped role assignment time to propagate before the initial CMK-enabled storage PUT.
module storageCmk '../../shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep' = if (keyManagementStorageAccounts != 'PlatformManaged') {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    keyVaultResourceId: encryptionKeyVaultResourceId
    keyManagementType: keyManagementStorageAccounts == 'CustomerManagedHSM' ? 'CustomerManagedHSM' : 'CustomerManaged'
    location: location
    tags: tags
    parentResourceId: hostPoolResourceId
    keyNames: [encryptionKeyName]
    identityName: storageEncryptionIdentityName
  }
}

// Extract compute gallery resource ID from custom image resource ID
// Image definition format: /subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/{imageName}
// Image version format: /subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/{imageName}/versions/{version}
// Gallery format: /subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}
var computeGalleryResourceId = contains(imageReference, 'id')
  ? join(take(split(imageReference.id, '/'), 9), '/')
  : ''

// Conditional Session Host Parameters
var paramAgentDownloadUrl = !empty(agentDownloadUrl) ? { agentDownloadUrl: agentDownloadUrl } : {}
var paramAgentBootLoaderDownloadUrl = !empty(agentBootLoaderDownloadUrl) ? { agentBootLoaderDownloadUrl: agentBootLoaderDownloadUrl } : {}
var paramArtifactsContainerUri = !empty(artifactsContainerUri) ? { artifactsContainerUri: artifactsContainerUri } : {}
var paramArtifactsUserAssignedIdentityResourceId = !empty(artifactsUserAssignedIdentityResourceId)
  ? { artifactsUserAssignedIdentityResourceId: artifactsUserAssignedIdentityResourceId }
  : {}
var paramAvailabilityZones = !empty(availabilityZones) ? { availabilityZones: availabilityZones } : {}
var paramAvdInsightsDataCollectionRulesResourceId = !empty(avdInsightsDataCollectionRulesResourceId)
  ? { avdInsightsDataCollectionRulesResourceId: avdInsightsDataCollectionRulesResourceId }
  : {}
var paramConfidentialVMOSDiskEncryption = confidentialVMOSDiskEncryption
  ? { confidentialVMOSDiskEncryption: confidentialVMOSDiskEncryption }
  : {}
var paramDataCollectionEndpointResourceId = !empty(dataCollectionEndpointResourceId)
  ? { dataCollectionEndpointResourceId: dataCollectionEndpointResourceId }
  : {}
var paramDiskEncryptionSetResourceId = !empty(diskEncryptionSetResourceId)
  ? { diskEncryptionSetResourceId: diskEncryptionSetResourceId }
  : {}
var paramDomainName = !empty(domainName) ? { domainName: domainName } : {}
var paramEnableMonitoring = enableMonitoring ? { enableMonitoring: enableMonitoring } : {}
var paramIntuneEnrollment = intuneEnrollment ? { intuneEnrollment: intuneEnrollment } : {}
var paramOuPath = !empty(ouPath) ? { ouPath: ouPath } : {}
var paramSessionHostCustomizations = !empty(sessionHostCustomizations)
  ? { sessionHostCustomizations: sessionHostCustomizations }
  : {}

// FSLogix conditional parameters
var objectSpecificSettingsAreValid = validateObjectSpecificSettings(identitySolution, fslogixConfigureSessionHosts && !empty(fslogixOSSGroups))
var cloudCacheShardingIsValid = validateCloudCacheSharding(
  fslogixConfigureSessionHosts,
  fslogixStorageService,
  fslogixShardOptions,
  fslogixContainerType,
  fslogixOSSGroups,
  length(fslogixLocalProfileStorageAccountResourceIds)
)
var validatedOfficeStorageAccounts = fslogixConfigureSessionHosts && fslogixStorageService == 'AzureFiles'
  ? validateOfficeStorageAccounts(
      fslogixLocalProfileStorageAccountResourceIds,
      fslogixRemoteProfileStorageAccountResourceIds,
      fslogixLocalOfficeStorageAccountResourceIds,
      fslogixRemoteOfficeStorageAccountResourceIds,
      contains(fslogixContainerType, 'Office'),
      fslogixOSSGroups
    )
  : { local: [], remote: [] }
// Use the same consumer contract as the session-host template; disabled FSLogix adds no inputs.
var fslogixParameters = objectSpecificSettingsAreValid && cloudCacheShardingIsValid && fslogixConfigureSessionHosts
  ? {
      fslogixConfigureSessionHosts: true
      fslogixContainerType: fslogixContainerType
      fslogixLocalProfileStorageAccountResourceIds: fslogixLocalProfileStorageAccountResourceIds
      fslogixLocalOfficeStorageAccountResourceIds: validatedOfficeStorageAccounts.local
      fslogixLocalNetAppVolumeResourceIds: fslogixLocalNetAppVolumeResourceIds
      fslogixRemoteProfileStorageAccountResourceIds: fslogixRemoteProfileStorageAccountResourceIds
      fslogixRemoteOfficeStorageAccountResourceIds: validatedOfficeStorageAccounts.remote
      fslogixRemoteNetAppVolumeResourceIds: fslogixRemoteNetAppVolumeResourceIds
      fslogixOSSGroups: fslogixOSSGroups
      fslogixSizeInMBs: fslogixSizeInMBs
      fslogixStorageService: fslogixStorageService
    }
  : {}

// Session Host Parameters - Passed to Template Spec Deployment
// These parameters are passed to the function app which will use them when deploying new session hosts
var sessionHostParameters = union(
  {
    availability: availability
    availabilitySetNameConv: availabilitySetNameConv
    credentialsKeyVaultResourceId: credentialsKeyVaultResourceId
    diskSizeGB: diskSizeGB
    diskSku: diskSku
    enableAcceleratedNetworking: enableAcceleratedNetworking
    enableIPv6: enableIPv6
    encryptionAtHost: encryptionAtHost
    hostPoolResourceId: hostPoolResourceId
    identitySolution: identitySolution
    enableCloudKerberosTicketRetrieval: enableCloudKerberosTicketRetrieval
    imageReference: imageReference
    integrityMonitoring: integrityMonitoring
    location: virtualMachineResourceGroupLocation
    virtualMachineNicNameConv: virtualMachineNicNameConv
    virtualMachineDiskNameConv: virtualMachineDiskNameConv
    secureBootEnabled: secureBootEnabled
    securityType: securityType
    sessionHostNameIndexLength: sessionHostNameIndexLength
    subnetResourceId: virtualMachineSubnetResourceId
    tags: tags
    timeZone: timeZone
    virtualMachineNameConv: virtualMachineNameConv
    virtualMachineSize: virtualMachineSize
    vTpmEnabled: vTpmEnabled
  },
  paramAgentBootLoaderDownloadUrl,
  paramAgentDownloadUrl,
  paramArtifactsContainerUri,
  paramArtifactsUserAssignedIdentityResourceId,
  paramAvailabilityZones,
  paramAvdInsightsDataCollectionRulesResourceId,
  paramConfidentialVMOSDiskEncryption,
  paramDataCollectionEndpointResourceId,
  paramDiskEncryptionSetResourceId,
  paramDomainName,
  paramEnableMonitoring,
  paramIntuneEnrollment,
  paramOuPath,
  paramSessionHostCustomizations,
  fslogixParameters
)

// Conditional Template Spec for Session Host Deployment
module templateSpec '../../shared/modules/resourceModules/resources/templateSpecs/deploy.bicep' = if (empty(sessionHostTemplateSpecResourceId)) {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    name: templateSpecNameFinal
    location: location
    tags: tags[?'Microsoft.Resources/templateSpecs'] ?? {}
    version: templateSpecVersion
    description: 'Deploys AVD session hosts into an existing host pool resource group. Can be used standalone via the portal or as the Session Host Replacer deployment template'
    displayName: 'AVD Session Hosts'
    mainTemplate: loadJsonContent('../sessionHosts/main.json')
    uiFormDefinition: loadJsonContent('../sessionHosts/uiFormDefinition.json')
  }
}

// Conditional App Service Plan deployment
module hostingPlan '../../shared/modules/resourceModules/web/serverfarms/deploy.bicep' = if (empty(existingAppServicePlanResourceId)) {
  scope: resourceGroup(aspResourceGroupName)
  params: {
    functionAppKind: 'functionApp'
    hostingPlanType: 'FunctionsPremium'
    location: location
    name: appServicePlanName
    planPricing: appServicePlanSku
    tags: tags
    zoneRedundant: appServicePlanZoneRedundant
  }
}

var monitoringResourceGroupId = !empty(avdInsightsDataCollectionRulesResourceId)
  ? '/subscriptions/${split(avdInsightsDataCollectionRulesResourceId, '/')[2]}/resourceGroups/${split(avdInsightsDataCollectionRulesResourceId, '/')[4]}'
  : !empty(dataCollectionEndpointResourceId)
      ? '/subscriptions/${split(dataCollectionEndpointResourceId, '/')[2]}/resourceGroups/${split(dataCollectionEndpointResourceId, '/')[4]}'
      : ''

var hostPoolResourceGroupId = '/subscriptions/${hostPoolSubscriptionId}/resourceGroups/${hostPoolResourceGroupName}'

var roleAssignmentsResourceGroups = union(
  [
    {
      resourceGroupId: hostPoolResourceGroupId
      roleDefinitionId: 'e307426c-f9b6-4e81-87de-d99efb3c32bc'
      roleDescription: 'DVHPCont' // Desktop Virtualization Host Pool Contributor
    }
  ],
  !empty(monitoringResourceGroupId)
    ? [
        {
          resourceGroupId: virtualMachinesResourceGroupId
          roleDefinitionId: '749f88d5-cbae-40b8-bcfc-e573ddc772fa' // Monitoring Contributor (needed for data collection rule associations on VMs)
          roleDescription: 'MonCont'
        }
      ]
    : [],
  !empty(monitoringResourceGroupId) && monitoringResourceGroupId != virtualMachinesResourceGroupId
    ? [
        {
          resourceGroupId: monitoringResourceGroupId
          roleDefinitionId: '749f88d5-cbae-40b8-bcfc-e573ddc772fa' // Monitoring Contributor
          roleDescription: 'MonCont'
        }
      ]
    : []
)

module roleAssignmentsKeyVault '../../shared/modules/resourceModules/keyVault/vaults/roleAssignment.bicep' = {
  scope: resourceGroup(split(credentialsKeyVaultResourceId, '/')[2], split(credentialsKeyVaultResourceId, '/')[4])
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        roleDefinitionId: 'f25e0fa2-a7c8-4377-a976-54943a77a395' // Key Vault Contributor
        principalType: 'ServicePrincipal'
      }
    ]
    keyVaultName: last(split(credentialsKeyVaultResourceId, '/'))
  }
}

module roleAssignmentVirtualMachinesSubscription '../../shared/modules/resourceModules/authorization/roleAssignments/subscription/deploy.bicep' = {
  scope: subscription(virtualMachinesSubscriptionId)
  params: {
    principalId: functionApp.outputs.functionAppPrincipalId
    roleDefinitionId: '9980e02c-c2be-4d73-94e8-173b1dc7cf3c' // Virtual Machine Contributor
    principalType: 'ServicePrincipal'
  }
}

module roleAssignmentHostPoolSubscription '../../shared/modules/resourceModules/authorization/roleAssignments/subscription/deploy.bicep' = {
  scope: subscription(hostPoolSubscriptionId)
  params: {
    principalId: functionApp.outputs.functionAppPrincipalId
    roleDefinitionId: 'acdd72a7-3385-48ef-bd42-f606fba81ae7' // Reader - needed to read scaling plans that may be in different resource groups
    principalType: 'ServicePrincipal'
  }
}

module scalingPlanPermissions 'modules/scalingPlanPermissions.bicep' = {
  scope: subscription(hostPoolSubscriptionId)
  params: {
    principalId: functionApp.outputs.functionAppPrincipalId
  }
}

module roleAssignmentsRGs '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = [
  for rgRole in roleAssignmentsResourceGroups: {
    scope: resourceGroup(split(rgRole.resourceGroupId, '/')[2], split(rgRole.resourceGroupId, '/')[4])
    params: {
      principalId: functionApp.outputs.functionAppPrincipalId
      roleDefinitionId: rgRole.roleDefinitionId
      principalType: 'ServicePrincipal'
    }
  }
]

module roleAssignmentTemplateSpec '../../shared/modules/resourceModules/resources/templateSpecs/roleAssignment.bicep' = {
  scope: resourceGroup(templateSpecSubscriptionId, templateSpecResourceGroupName)
  params: {
    templateSpecName: !empty(sessionHostTemplateSpecResourceId)
      ? last(split(sessionHostTemplateSpecResourceId, '/'))
      : templateSpec!.outputs.name
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        roleDefinitionId: 'acdd72a7-3385-48ef-bd42-f606fba81ae7' // Reader
        principalType: 'ServicePrincipal'
      }
    ]
  }
}

module roleAssignmentComputeGallery '../../shared/modules/resourceModules/compute/galleries/roleAssignment.bicep' = if (contains(imageReference, 'id')) {
  scope: resourceGroup(split(computeGalleryResourceId, '/')[2], split(computeGalleryResourceId, '/')[4])
  params: {
    galleryName: empty(computeGalleryResourceId) ? '' : last(split(computeGalleryResourceId, '/'))
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        roleDefinitionId: 'acdd72a7-3385-48ef-bd42-f606fba81ae7' // Reader
        principalType: 'ServicePrincipal'
      }
    ]
  }
}

module roleAssignmentUaiArtifacts '../../shared/modules/resourceModules/managedIdentity/userAssignedIdentities/roleAssignment.bicep' = if (!empty(artifactsUserAssignedIdentityResourceId)) {
  scope: resourceGroup(
    split(artifactsUserAssignedIdentityResourceId, '/')[2],
    split(artifactsUserAssignedIdentityResourceId, '/')[4]
  )
  params: {
    identityName: empty(artifactsUserAssignedIdentityResourceId)
      ? ''
      : last(split(artifactsUserAssignedIdentityResourceId, '/'))
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        roleDefinitionId: 'f1a07417-d97a-45cb-824c-7a7467783830' // Managed Identity Operator
        principalType: 'ServicePrincipal'
      }
    ]
  }
}

module functionApp '../../shared/modules/orchestration/functionApp/functionApp.bicep' = {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    location: location
    applicationInsightsName: naming.applicationInsightsName
    blobPrivateDnsZoneResourceId: blobPrivateDnsZoneResourceId
    websitesPrivateDnsZoneResourceId: websitesPrivateDnsZoneResourceId
    tablePrivateDnsZoneResourceId: tablePrivateDnsZoneResourceId
    enableApplicationInsights: !empty(logAnalyticsWorkspaceResourceId)
    enableFunctionAppDiagnosticSettings: false
    enableQueueStorage: false
    enableTableStorage: true
    encryptionKeyName: encryptionKeyName
    encryptionKeyVaultResourceId: encryptionKeyVaultResourceId
    functionAppAppSettings: union(
      [
        {
          name: 'TimerSchedule'
          value: !empty(trim(timerSchedule)) ? timerSchedule : fail('A timerTrigger requires a nonempty schedule.')
        }
        {
          name: 'ContinuationTimerSchedule'
          value: continuationTimerSchedule(replacementMode, timerSchedule)
        }
        {
          name: 'InitiationEnabled'
          value: string(initiationEnabled)
        }
        {
          name: 'ContinuationTimeoutHours'
          value: string(continuationTimeoutHours)
        }
        {
          name: 'AzureWebJobs.session-host-replacer-worker.Disabled'
          value: 'false'
        }
        {
          name: 'AzureWebJobs.session-host-replacer-initiator.Disabled'
          value: 'false'
        }
        {
          name: 'AzureWebJobs.session-host-replacer.Disabled'
          value: 'true'
        }
        {
          name: 'AzureFunctionsJobHost__functionTimeout'
          value: '00:10:00'
        }
      ],
      [
        {
          name: 'DeploymentPrefix'
          value: 'shr-${uniqueStringHosts}'
        }
        {
          name: 'DrainGracePeriodHours'
          value: string(drainGracePeriodHours)
        }
        {
          name: 'MinimumDrainMinutes'
          value: string(minimumDrainMinutes)
        }
        {
          name: 'ReplacementMode'
          value: replacementMode
        }
        {
          name: 'MaintenanceRequest'
          value: ''
        }
        {
          name: 'MinimumCapacityPercentage'
          value: string(minimumCapacityPercentage)
        }
      ],
      replacementMode == 'DeleteFirst'
        ? [
            {
              name: 'MaxDeletionsPerCycle'
              value: string(maxDeletionsPerCycle)
            }
          ]
        : [],
      [
        {
          name: 'EnableProgressiveScaleUp'
          value: string(enableProgressiveScaleUp)
        }
        {
          name: 'FixSessionHostTags'
          value: string(fixSessionHostTags)
        }
        {
          name: 'GraphEndpoint'
          value: graphEndpoint
        }
        {
          name: 'HostPoolName'
          value: hostPoolName
        }
        {
          name: 'HostPoolResourceGroupName'
          value: hostPoolResourceGroupName
        }
        {
          name: 'HostPoolSubscriptionId'
          value: hostPoolSubscriptionId
        }
        {
          name: 'IncludePreExistingSessionHosts'
          value: string(includePreExistingSessionHosts)
        }
        {
          name: 'InitialDeploymentPercentage'
          value: string(initialDeploymentPercentage)
        }
      ],
      replacementMode == 'SideBySide'
        ? [
            {
              name: 'MaxDeploymentBatchSize'
              value: string(maxDeploymentBatchSize)
            }
          ]
        : [],
      [
        {
          name: 'MinimumHostIndex'
          value: string(minimumHostIndex)
        }
        {
          name: 'EnableShutdownRetention'
          value: string(effectiveEnableShutdownRetention)
        }
      ],
      replacementMode == 'SideBySide'
        ? [
            {
              name: 'ShutdownRetentionDays'
              value: string(shutdownRetentionDays)
            }
          ]
        : [],
      [
        {
          name: 'RemoveEntraDevice'
          value: string(effectiveRemoveEntraDevice)
        }
        {
          name: 'RemoveIntuneDevice'
          value: string(effectiveRemoveIntuneDevice)
        }
        {
          name: 'ReplaceSessionHostOnNewImageVersionDelayDays'
          value: string(replaceSessionHostOnNewImageVersionDelayDays)
        }
        {
          name: 'AllowImageVersionRollback'
          value: string(allowImageVersionRollback)
        }
        {
          name: 'IncludeExcludedImageVersions'
          value: string(includeExcludedImageVersions)
        }
        {
          name: 'ScaleUpIncrementPercentage'
          value: string(scaleUpIncrementPercentage)
        }
        {
          name: 'SessionHostNameIndexLength'
          value: string(sessionHostNameIndexLength)
        }
        {
          name: 'SessionHostNamePrefix'
          value: sessionHostNamePrefix
        }
        {
          name: 'SessionHostParameters'
          value: string(sessionHostParameters)
        }
        {
          name: 'SessionHostTemplate'
          value: !empty(sessionHostTemplateSpecResourceId)
            ? sessionHostTemplateSpecResourceId
            : templateSpec!.outputs.resourceId
        }
        {
          name: 'SubscriptionId'
          value: subscription().subscriptionId
        }
        {
          name: 'SuccessfulRunsBeforeScaleUp'
          value: string(successfulRunsBeforeScaleUp)
        }
        {
          name: 'Tag_DeployTimestamp'
          value: tagDeployTimestamp
        }
        {
          name: 'Tag_IncludeInAutomation'
          value: tagIncludeInAutomation
        }
        {
          name: 'Tag_PendingDrainTimestamp'
          value: tagPendingDrainTimestamp
        }
        {
          name: 'Tag_ShutdownTimestamp'
          value: tagShutdownTimestamp
        }
        {
          name: 'Tag_ScalingPlanExclusionTag'
          value: tagScalingPlanExclusion
        }
        {
          name: 'Tag_ValidatedImage'
          value: tagValidatedImage
        }
        {
          name: 'TargetSessionHostCount'
          value: string(targetSessionHostCount)
        }
        {
          name: 'VirtualMachinesResourceGroupName'
          value: virtualMachinesResourceGroupName
        }
        {
          name: 'VirtualMachinesSubscriptionId'
          value: virtualMachinesSubscriptionId
        }
        {
          name: 'WEBSITE_TIME_ZONE'
          value: timeZone
        }
      ]
    )
    functionAppDelegatedSubnetResourceId: functionAppOutboundSubnetResourceId
    functionAppName: naming.functionAppName
    functionAppUserAssignedIdentityResourceId: sessionHostReplacerUserAssignedIdentityResourceId
    hostPoolResourceId: hostPoolResourceId
    keyManagementStorageAccounts: keyManagementStorageAccounts
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    storagePrivateEndpoint: storagePrivateEndpoint
    functionAppPrivateEndpoint: functionAppPrivateEndpoint
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    storagePrivateEndpointSubnetResourceId: storagePrivateEndpointSubnetResourceId
    functionAppPrivateEndpointSubnetResourceId: functionAppPrivateEndpointSubnetResourceId
    privateLinkScopeResourceId: azureMonitorPrivateLinkScopeResourceId
    powerShellVersion: powerShellVersion
    serverFarmId: !empty(existingAppServicePlanResourceId) ? existingAppServicePlanResourceId : hostingPlan!.outputs.hostingPlanId
    storageAccountName: naming.storageAccountName
    storageAccountRoleDefinitionIds: [
      '0a9a7e1f-b9d0-4cc4-a60d-0319b160aaa3' // Storage Table Data Contributor (for deployment state management)
    ]
    storageEncryptionIdentityName: storageEncryptionIdentityName
    storagePermittedIPs: resolvedNetworking.storage.permittedIPs
    functionAppPermittedIPs: resolvedNetworking.functionApp.permittedIPs
    storageServiceEndpointSubnetResourceIds: storageServiceEndpointSubnetResourceIds
    functionAppServiceEndpointSubnetResourceIds: functionAppServiceEndpointSubnetResourceIds
    storagePublicNetworkAccess: storagePublicNetworkAccess
    functionAppPublicNetworkAccess: functionAppPublicNetworkAccess
    tags: tags
  }
  dependsOn: [storageCmk]
}

// Deploy shared files once; the worker depends on this deployment to avoid concurrent writes.
var sharedFunctionFiles = {
  '../shr-cycle.ps1': loadTextContent('functions/run.ps1')
  '../host.json': string({
    version: '2.0'
  })
}

module functionCode '../../shared/modules/resourceModules/web/sites/functions/deploy.bicep' = {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    files: union({
      'run.ps1': loadTextContent('functions/scheduler.ps1')
      '../profile.ps1': loadTextContent('functions/profile.ps1')
      '../requirements.psd1': loadTextContent('functions/requirements.psd1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Core.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Core.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Continuation.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Continuation.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Deployment.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Deployment.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Maintenance.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Maintenance.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.ImageManagement.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.ImageManagement.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Planning.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Planning.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.DeviceCleanup.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.DeviceCleanup.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Lifecycle.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Lifecycle.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.Monitoring.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.Monitoring.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.psm1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.psm1')
      '../Modules/SessionHostReplacer/SessionHostReplacer.psd1': loadTextContent('functions/Modules/SessionHostReplacer/SessionHostReplacer.psd1')
    }, sharedFunctionFiles)
    functionAppName: functionApp.outputs.functionAppName
    functionName: 'session-host-replacer-initiator'
    schedule: '%TimerSchedule%'
  }
  dependsOn: [scalingPlanPermissions]
}

module workerCode '../../shared/modules/resourceModules/web/sites/functions/deploy.bicep' = {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    files: {
      'run.ps1': loadTextContent('functions/worker.ps1')
    }
    functionAppName: functionApp.outputs.functionAppName
    functionName: 'session-host-replacer-worker'
    schedule: '%ContinuationTimerSchedule%'
  }
  dependsOn: [functionCode]
}

module workbook 'modules/workBook/workbook.bicep' = if (deployWorkbook && !empty(logAnalyticsWorkspaceResourceId)) {
  scope: resourceGroup(workbookSubscriptionId, workbookResourceGroupName)
  params: {
    workbookName: workbookName
    location: workbookLocation
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    tags: union({ 'cm-resource-parent': logAnalyticsWorkspaceResourceId }, tags[?'Microsoft.Insights/workbooks'] ?? {})
  }
}

// ========== //
// Outputs    //
// ========== //

@description('The name of the deployed function app.')
output functionAppName string = functionApp.outputs.functionAppName

@description('The principal ID of the identity used by the function app (either user-assigned or system-assigned).')
output functionAppPrincipalId string = functionApp.outputs.functionAppPrincipalId

@description('The type of managed identity used by the function app.')
output identityType string = !empty(sessionHostReplacerUserAssignedIdentityResourceId)
  ? 'UserAssigned'
  : 'SystemAssigned'

@description('The resource ID of the monitoring workbook.')
output workbookId string = (deployWorkbook && !empty(logAnalyticsWorkspaceResourceId))
  ? workbook!.outputs.workbookId
  : ''
