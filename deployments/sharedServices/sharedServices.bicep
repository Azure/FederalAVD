targetScope = 'subscription'

import { publicNetworkAccessMode, resolveNetworkAccess } from '../shared/modules/orchestration/networking/functions.bicep'
import { requireSubnetResourceId } from '../shared/modules/orchestration/networking/scenarios.bicep'
import { sharedServicesNames, namingConventionConfig } from '../shared/modules/orchestration/naming/naming.bicep'
import { resolveKeyVaultDeployment } from '../shared/modules/orchestration/keyVaults/keyVaults.bicep'

// Deploys one Premium AVD vault for credentials and customer-managed encryption into the operations resource group.
// Deploy this before any AVD solution that uses CMK or references a pre-provisioned credentials Key Vault.

// ── Location & Naming ──────────────────────────────────────────────────────────

@description('Required. The Azure region for all foundation resources.')
param location string = deployment().location

@description('Optional. Existing resource group used for operations, monitoring, and a newly created AVD workspace. The caller must create it before this deployment. Global-feed resources remain separately scoped.')
param consolidatedResourceGroupName string = ''

// AVD Key Vault

@description('Optional. Create one combined Premium AVD vault for missing credentials or encryption roles.')
param deployKeyVault bool = true

@description('Optional. The new vault will support current or planned customer-managed keys. Enforces soft delete and purge protection when true.')
param keyVaultSupportsCustomerManagedKeys bool = true

@description('Optional. Existing credentials vault ID. When deployKeyVault is enabled, a combined vault is created only for uncovered credential or encryption requirements; existing vaults are not modified or returned.')
#disable-next-line secure-secrets-in-params
param existingSecretsKeyVaultResourceId string = ''

@description('Optional. Enable soft delete on the new AVD vault. CMK use always enables it.')
param keyVaultEnableSoftDelete bool = true

@description('Optional. Enable purge protection on the new AVD vault. CMK use always enables it.')
param keyVaultEnablePurgeProtection bool = true

@description('Optional. The retention period in days for soft-deleted objects in the new AVD vault. Use 7 in test environments; keep 90 in production.')
@minValue(7)
@maxValue(90)
param keyVaultRetentionInDays int = 90

// Optional credential secrets are written only to a newly created vault, never an adopted vault.
// ARM getSecret() references need template deployment enabled on the vault and
// Microsoft.KeyVault/vaults/deploy/action for the deploying identity. See docs/reference/custom-roles.md#key-vault-roles.

@secure()
@description('Optional. Stored as VirtualMachineAdminPassword only in the new AVD vault.')
param virtualMachineAdminPassword string = ''

@secure()
@description('Optional. Stored as VirtualMachineAdminUserName only in the new AVD vault.')
param virtualMachineAdminUserName string = ''

@secure()
@description('Optional. Stored as DomainJoinUserPassword only in the new AVD vault.')
param domainJoinUserPassword string = ''

@secure()
@description('Optional. Stored as DomainJoinUserPrincipalName only in the new AVD vault.')
param domainJoinUserPrincipalName string = ''

// ── Encryption Key Vault ───────────────────────────────────────────────────────
// Used by AVD solutions using Customer-Managed Keys:
//   - Host Pool (disk encryption sets, FSLogix storage)
//   - Image Management (artifacts and build-log storage, gallery image-version disk encryption sets)
//   - Session Host Replacer / Storage Quota Manager (function app storage)
//
// Standard disk and storage CMK deployments create keys through Azure Resource Manager and assign
// Key Vault Crypto Service Encryption User at key scope to the encryption identity; the deploying
// identity needs no Key Vault data-plane role but must be able to create role assignments.
// Confidential VM disk CMK uses the deployment VM identity to create its key through the data plane.
// See docs/reference/custom-roles.md#key-vault-roles.

@description('Optional. Existing encryption vault ID. When deployKeyVault is enabled, a combined vault is created only for uncovered credential or encryption requirements; existing vaults are not modified or returned.')
param existingEncryptionKeyVaultResourceId string = ''

// ── Private Endpoints ──────────────────────────────────────────────────────────

@description('Optional. Deploy one private endpoint for the new vault. Public access is controlled separately by keyVaultPublicNetworkAccess.')
param privateEndpoint bool = true

@description('Conditional. Existing subnet for selected Key Vault and Backup private endpoints. Required when either endpoint family is enabled.')
param privateEndpointSubnetResourceId string = ''

@description('Optional. Existing Azure Key Vault private DNS zone ID. Empty omits the endpoint DNS zone group; manage private DNS separately.')
param azureKeyVaultPrivateDnsZoneResourceId string = ''

// ── Permitted IPs ─────────────────────────────────────────────────────────────

@description('Optional. Array of permitted IP addresses or CIDR blocks allowed through the firewall of the new AVD vault. Use when managing from a trusted workstation outside the Azure network boundary.')
param permittedIPs array = []

@description('Optional. New Key Vault public access; Disabled by default. Auto infers endpoint and firewall behavior from privateEndpoint and configured rules; EnabledWithRestrictions without rules resolves to Disabled. AzureServices bypass remains.')
param keyVaultPublicNetworkAccess publicNetworkAccessMode = 'Disabled'

@description('Optional. Allowed subnet IDs for the new AVD vault. Each subnet must already have a Microsoft.KeyVault service endpoint; this deployment does not modify subnets or adopted vaults.')
param keyVaultServiceEndpointSubnetResourceIds string[] = []

// ── Monitoring ─────────────────────────────────────────────────────────────────

// Optional. Deploy a Log Analytics Workspace, AVD Insights Data Collection Rule, and Data Collection
// Endpoint into a dedicated monitoring resource group. Their resource IDs are returned as
// "logAnalyticsWorkspaceResourceId", "avdInsightsDataCollectionRuleResourceId", and
// "dataCollectionEndpointResourceId" - pass those to "existingLogAnalyticsWorkspaceResourceId",
// "existingAVDInsightsDataCollectionRuleResourceId", and "existingDataCollectionEndpointResourceId" on
// the host pool deployment (and "logAnalyticsWorkspaceResourceId" to the Image Management deployment)
// so every AVD solution shares one workspace and one DCE/DCR instead of the first host pool deployment
// creating its own.
@description('Optional. Create shared Log Analytics, AVD Insights DCR, and DCE resources in a monitoring resource group; pass their output IDs to consuming deployments.')
param deployMonitoring bool = false

@description('Optional. The subscription ID where the Log Analytics Workspace and related monitoring resources will be deployed. If not provided, the operations subscription is used.')
param logAnalyticsWorkspaceSubscriptionId string = ''

@description('Optional. The pricing tier for the deployed Log Analytics Workspace.')
param logAnalyticsWorkspaceSku string = 'PerGB2018'

@description('Optional. The data retention period in days for the deployed Log Analytics Workspace.')
@minValue(30)
@maxValue(730)
param logAnalyticsWorkspaceRetentionInDays int = 30

@description('Optional. The resource ID of an existing Log Analytics Workspace for Key Vault diagnostic logs. Ignored when "deployMonitoring" is true - the newly deployed workspace is used instead.')
param existingLogAnalyticsWorkspaceResourceId string = ''

@description('Optional. Existing AVD Insights Data Collection Rule resource ID returned to consuming host-pool deployments when monitoring is adopted.')
param existingAVDInsightsDataCollectionRuleResourceId string = ''

@description('Optional. Existing Data Collection Endpoint resource ID returned to consuming host-pool deployments when monitoring is adopted.')
param existingDataCollectionEndpointResourceId string = ''

// Optional. The resource ID of an existing Azure Monitor Private Link Scope (AMPLS) to associate with
// the deployed Log Analytics Workspace and Data Collection Endpoint. The AMPLS, private endpoint,
// access modes, and DNS configuration must be managed by the networking platform. Ignored when
// "deployMonitoring" is false.
@description('Optional. Existing platform-managed AMPLS for the deployed workspace and DCE. Ignored when deployMonitoring is false; the platform owns private connectivity and DNS.')
param azureMonitorPrivateLinkScopeResourceId string = ''

// ── Shared AVD Workspace ──────────────────────────────────────────────────────

@description('Optional. Create or update and manage a shared AVD workspace in the AVD control-plane resource group.')
param manageAvdWorkspace bool = false

@allowed([
  'Create'
  'Update'
])
@description('Optional. Create a shared AVD workspace, or update an existing workspace while preserving all application group references.')
param avdWorkspaceMode string = 'Create'

@description('Conditional. Existing AVD workspace resource ID. Required when avdWorkspaceMode is Update.')
param existingAvdWorkspaceResourceId string = ''

@description('Optional. Friendly name for a newly created shared AVD workspace.')
param avdWorkspaceFriendlyName string = ''

@description('Optional. Complete resource-group name override for a newly created AVD workspace. Use this to give a PoC workspace a host-pool-specific lifecycle boundary.')
param avdControlPlaneResourceGroupNameOverride string = ''

@description('Optional. Complete name override for a newly created AVD workspace.')
param avdWorkspaceNameOverride string = ''

@description('Optional. Public network access mode managed on the shared AVD workspace.')
param avdWorkspacePublicNetworkAccess 'Disabled' | 'Enabled' = empty(workspaceFeedPrivateEndpointSubnetResourceId) ? 'Enabled' : 'Disabled'

@description('Optional. Subnet resource ID for the deterministically named workspace feed private endpoint. Empty disables feed endpoint management.')
param workspaceFeedPrivateEndpointSubnetResourceId string = ''

@description('Optional. AVD feed Private DNS zone resource ID for the workspace feed private endpoint.')
param avdPrivateDnsZoneResourceId string = ''

@description('Optional. Create or update and manage the global-feed workspace and its deterministically named private endpoint.')
param manageGlobalAvdWorkspace bool = false

@allowed([
  'Create'
  'Update'
])
@description('Optional. Create a global-feed workspace, or update an existing global-feed workspace while preserving all application group references.')
param globalAvdWorkspaceMode string = 'Create'

@description('Conditional. Existing global-feed workspace resource ID. Required when globalAvdWorkspaceMode is Update.')
param existingGlobalAvdWorkspaceResourceId string = ''

@description('Optional. Complete resource-group name override for a newly created global-feed workspace.')
param globalFeedResourceGroupNameOverride string = ''

@description('Optional. Complete name override for a newly created global-feed workspace.')
param globalFeedWorkspaceNameOverride string = ''

@description('Conditional. Subnet resource ID for the deterministically named global-feed private endpoint. Required when manageGlobalAvdWorkspace is true.')
param globalFeedPrivateEndpointSubnetResourceId string = ''

@description('Optional. AVD global-feed Private DNS zone resource ID.')
param globalFeedPrivateDnsZoneResourceId string = ''

// FSLogix Backup

@description('Optional. Deploy a shared Recovery Services vault and Azure Files snapshot backup policy for FSLogix storage. The vault is shared by pooled host pools and standalone FSLogix storage deployments in this subscription and region.')
param deployFSLogixBackupVault bool = false

@description('Optional. Existing shared FSLogix Recovery Services vault resource ID. When supplied, no Recovery Services vault or policy is created.')
param existingFSLogixBackupVaultResourceId string = ''

@description('Optional. Existing Azure Files backup policy name in existingFSLogixBackupVaultResourceId.')
param existingFSLogixBackupPolicyName string = 'filesharepolicy'

@description('Optional. Name of the shared Azure Files snapshot backup policy.')
param fslogixBackupPolicyName string = 'filesharepolicy'

@description('Optional. Number of daily Azure Files snapshots retained by the shared backup policy.')
@minValue(1)
@maxValue(200)
param fslogixBackupRetentionDays int = 30

@description('Optional. Time zone used by the shared Azure Files snapshot backup policy.')
param fslogixBackupTimeZone string = 'UTC'

// Backup defaults to a private endpoint independently of the Key Vault privateEndpoint parameter.
@description('Optional. Deploy a private endpoint for a newly created Recovery Services vault. Defaults to true independently of Key Vault privateEndpoint.')
param backupPrivateEndpoint bool = true

@description('Optional. Public access for a newly created Recovery Services vault, independently of its private endpoint. Recovery Services has no IP or subnet firewall allowlists.')
param backupPublicNetworkAccess 'Enabled' | 'Disabled' = backupPrivateEndpoint ? 'Disabled' : 'Enabled'

@description('Optional. Integrate Backup endpoint DNS zones. False requires externally managed DNS; endpoints are still created.')
param backupPrivateDnsZoneIntegration bool = true

@description('Conditional. Resource ID of the Azure Backup private DNS zone used by the FSLogix Recovery Services vault private endpoint.')
param azureBackupPrivateDnsZoneResourceId string = ''

@description('Conditional. Resource ID of the Azure Blob private DNS zone used by the FSLogix Recovery Services vault private endpoint.')
param azureBlobPrivateDnsZoneResourceId string = ''

@description('Conditional. Resource ID of the Azure Queue private DNS zone used by the FSLogix Recovery Services vault private endpoint.')
param azureQueuePrivateDnsZoneResourceId string = ''

// ── Tags ───────────────────────────────────────────────────────────────────────

@description('Optional. Tags to apply to deployed resources, keyed by resource type (e.g., "Microsoft.KeyVault/vaults", "Microsoft.Resources/resourceGroups").')
param tags object = {}

// ── Non-Specified Values ───────────────────────────────────────────────────────

// Optional. Naming convention controlling how all resources in this deployment are named.
// The default value produces names aligned with the Cloud Adoption Framework (CAF) naming convention:
// resourceType-workload-purpose-location.
// Note: 'purpose' is a FederalAVD addition with no direct CAF equivalent — it provides per-resource
// uniqueness within a deployment.
// Component requirements:
//   purpose      — REQUIRED. It carries the owning-scope uniqueness hash for the combined AVD vault;
//                  the naming engine rejects conventions without it for resources with a purpose.
//   resourceType — Strongly recommended. Without it resource names carry no type identifier.
//   location     - Optional. The full region always participates in the common scope hash;
//                  omitting this component only removes the readable location segment.
//   workload, freeform1, environment, freeform2 — Optional static tokens.
// Key properties:
//   components          — ordered array of name components, e.g. ["resourceType","workload","purpose","location"]
//   delimiter           — character inserted between components, e.g. "-"
//   workload            — solution identifier inserted into names, e.g. "avd"
//   freeform1, environment, freeform2 — optional static/context tokens
//   locationAbbreviation — override for the region abbreviation
//   resourceTypeCodes   — object with per-resource-type abbreviation overrides
//     { resourceGroups, keyVaults, logAnalyticsWorkspaces, dataCollectionEndpoints, workspaces, privateEndpoints, networkInterfaces }
// This object is produced automatically when deploying via the Azure Portal UI.
// When deploying via ARM/Bicep CLI, omit to accept the defaults or override individual properties.
@description('Optional. Shared naming-convention overrides. Include purpose for the vault uniqueness hash; omitted properties retain shared defaults.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Optional. Complete name override for the new combined Premium AVD vault.')
@maxLength(24)
param keyVaultNameOverride string = ''

// ── Naming Convention ──────────────────────────────────────────────────────────

var effectiveLogAnalyticsWorkspaceSubscription = empty(logAnalyticsWorkspaceSubscriptionId)
  ? subscription().subscriptionId
  : logAnalyticsWorkspaceSubscriptionId
var keyVaultDeployment = resolveKeyVaultDeployment(deployKeyVault, existingSecretsKeyVaultResourceId, existingEncryptionKeyVaultResourceId, deployKeyVault)
var createKeyVault = keyVaultDeployment.createKeyVault
var createFSLogixBackupVault = deployFSLogixBackupVault && empty(existingFSLogixBackupVaultResourceId)
var deployOperationsResourceGroup = createKeyVault || createFSLogixBackupVault
var keyVaultNetworkAccess = resolveNetworkAccess(keyVaultPublicNetworkAccess, privateEndpoint, !empty(filter(permittedIPs, ip => !empty(trim(ip)))) || !empty(keyVaultServiceEndpointSubnetResourceIds))
var effectiveKeyVaultPublicNetworkAccess = (keyVaultPublicNetworkAccess == 'EnabledWithRestrictions' && empty(keyVaultServiceEndpointSubnetResourceIds) && empty(filter(permittedIPs, ip => !empty(trim(ip))))) || keyVaultNetworkAccess.publicNetworkAccess == 'Disabled'
  ? 'Disabled'
  : keyVaultNetworkAccess.defaultAction == 'Deny' ? 'EnabledWithRestrictions' : 'Enabled'
var operationsPrivateEndpointSubnetResourceId = requireSubnetResourceId(privateEndpointSubnetResourceId, (createKeyVault && privateEndpoint) || (createFSLogixBackupVault && backupPrivateEndpoint), 'privateEndpointSubnetResourceId')
var backupDnsConfigurationIsValid = !createFSLogixBackupVault || !backupPrivateEndpoint || !backupPrivateDnsZoneIntegration || (!empty(trim(azureBackupPrivateDnsZoneResourceId)) && !empty(trim(azureBlobPrivateDnsZoneResourceId)) && !empty(trim(azureQueuePrivateDnsZoneResourceId)))
  ? true
  : fail('Backup private endpoints require Azure Backup, Blob, and Queue private DNS zone resource IDs.')

var naming = sharedServicesNames(namingConvention, {
  subscriptionId: subscription().subscriptionId
  cloud: environment().name
  location: location
}, {
  consolidatedResourceGroupName: consolidatedResourceGroupName
  keyVaultName: keyVaultNameOverride
  controlPlaneResourceGroupName: avdControlPlaneResourceGroupNameOverride
  workspaceName: avdWorkspaceNameOverride
  globalFeedResourceGroupName: globalFeedResourceGroupNameOverride
  globalFeedWorkspaceName: globalFeedWorkspaceNameOverride
})

var operationsResourceGroupName = naming.operationsResourceGroupName
var monitoringResourceGroupName = naming.monitoringResourceGroupName
var controlPlaneResourceGroupName = naming.controlPlaneResourceGroupName
var avdWorkspaceName = naming.avdWorkspaceName
var globalFeedResourceGroupName = naming.globalFeedResourceGroupName
var globalFeedWorkspaceName = naming.globalFeedWorkspaceName
var fslogixBackupVaultName = naming.fslogixBackupVaultName
var logAnalyticsWorkspaceName = naming.logAnalyticsWorkspaceName
var dataCollectionEndpointName = naming.dataCollectionEndpointName
var privateEndpointNameConv = naming.privateEndpointNameConv
var privateEndpointNICNameConv = naming.privateEndpointNICNameConv

// ── Resource Group ─────────────────────────────────────────────────────────────

module operationsResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deployOperationsResourceGroup && empty(consolidatedResourceGroupName)) {
  scope: subscription()
  params: {
    location: location
    name: operationsResourceGroupName
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

// ── Log Analytics Workspace ─────────────────────────────────────────────────────

module monitoringResourceGroup '../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (deployMonitoring && empty(consolidatedResourceGroupName)) {
  scope: subscription(effectiveLogAnalyticsWorkspaceSubscription)
  params: {
    location: location
    name: monitoringResourceGroupName
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

var effectiveAzureMonitorPrivateLinkScopeResourceId = deployMonitoring ? azureMonitorPrivateLinkScopeResourceId : ''

// DCE + DCR are generic per region/workspace (not tied to any host pool) - creating them once here
// lets every host pool that reuses this workspace share the same DCE/DCR via "existingAVDInsightsDataCollectionRuleResourceId"
// and "existingDataCollectionEndpointResourceId", instead of the first host pool deployment creating them.
module monitoring '../shared/modules/orchestration/monitoring/monitoring.bicep' = if (deployMonitoring) {
  scope: subscription(effectiveLogAnalyticsWorkspaceSubscription)
  params: {
    azureMonitorPrivateLinkScopeResourceId: effectiveAzureMonitorPrivateLinkScopeResourceId
    dataCollectionEndpointName: dataCollectionEndpointName
    location: location
    logAnalyticsWorkspaceName: logAnalyticsWorkspaceName
    logAnalyticsWorkspaceRetention: logAnalyticsWorkspaceRetentionInDays
    logAnalyticsWorkspaceSku: logAnalyticsWorkspaceSku
    resourceGroupMonitoring: monitoringResourceGroupName
    tags: tags
  }
  dependsOn: [monitoringResourceGroup]
}

var avdWorkspaceConfigurationIsValid = !manageAvdWorkspace || avdWorkspaceMode == 'Create' && empty(existingAvdWorkspaceResourceId) || avdWorkspaceMode == 'Update' && !empty(existingAvdWorkspaceResourceId)
  ? true
  : fail('AVD workspace management requires an empty existingAvdWorkspaceResourceId for Create, or a workspace resource ID for Update.')
var globalAvdWorkspaceConfigurationIsValid = !manageGlobalAvdWorkspace || !empty(globalFeedPrivateEndpointSubnetResourceId) && (globalAvdWorkspaceMode == 'Create' && empty(existingGlobalAvdWorkspaceResourceId) || globalAvdWorkspaceMode == 'Update' && !empty(existingGlobalAvdWorkspaceResourceId))
  ? true
  : fail('Global-feed workspace management requires an endpoint subnet and an empty existingGlobalAvdWorkspaceResourceId for Create, or a workspace resource ID for Update.')

module avdWorkspace '../shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep' = if ((manageAvdWorkspace || manageGlobalAvdWorkspace) && avdWorkspaceConfigurationIsValid && globalAvdWorkspaceConfigurationIsValid) {
  scope: subscription()
  params: {
    workspaceMode: avdWorkspaceMode
    manageWorkspace: manageAvdWorkspace
    workspaceName: avdWorkspaceName
    workspaceResourceId: existingAvdWorkspaceResourceId
    workspaceResourceGroupName: controlPlaneResourceGroupName
    createWorkspaceResourceGroup: empty(consolidatedResourceGroupName)
    workspaceLocation: location
    workspaceFriendlyName: avdWorkspaceFriendlyName
    workspacePublicNetworkAccess: avdWorkspacePublicNetworkAccess
    workspaceFeedPrivateEndpointSubnetResourceId: workspaceFeedPrivateEndpointSubnetResourceId
    avdPrivateDnsZoneResourceId: avdPrivateDnsZoneResourceId
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    manageGlobalWorkspace: manageGlobalAvdWorkspace
    globalWorkspaceMode: globalAvdWorkspaceMode
    globalWorkspaceName: globalFeedWorkspaceName
    globalWorkspaceResourceId: existingGlobalAvdWorkspaceResourceId
    globalWorkspaceResourceGroupName: globalFeedResourceGroupName
    globalFeedPrivateEndpointSubnetResourceId: globalFeedPrivateEndpointSubnetResourceId
    globalFeedPrivateDnsZoneResourceId: globalFeedPrivateDnsZoneResourceId
    privateEndpointNameConv: privateEndpointNameConv
    privateEndpointNICNameConv: privateEndpointNICNameConv
    tags: tags
  }
}

// Resolves to the newly deployed workspace when requested, otherwise falls back to whatever
// existing workspace resource ID (if any) was passed in for Key Vault diagnostic settings.
var effectiveLogAnalyticsWorkspaceResourceId = deployMonitoring
  ? monitoring!.outputs.logAnalyticsWorkspaceResourceId
  : existingLogAnalyticsWorkspaceResourceId
var effectiveAvdInsightsDataCollectionRuleResourceId = deployMonitoring
  ? monitoring!.outputs.avdInsightsDataCollectionRuleResourceId
  : existingAVDInsightsDataCollectionRuleResourceId
var effectiveDataCollectionEndpointResourceId = deployMonitoring
  ? monitoring!.outputs.dataCollectionEndpointResourceId
  : existingDataCollectionEndpointResourceId

// ── Key Vaults ─────────────────────────────────────────────────────────────────

module keyVault '../shared/modules/orchestration/keyVaults/keyVaults.bicep' = if (createKeyVault) {
  scope: subscription()
  params: {
    resourceGroupName: operationsResourceGroupName
    location: location
    createKeyVault: createKeyVault
    keyVaultName: naming.keyVaultName
    keyVaultEnableSoftDelete: keyVaultEnableSoftDelete
    keyVaultEnablePurgeProtection: keyVaultEnablePurgeProtection
    keyVaultRetentionInDays: keyVaultRetentionInDays
    requireCmkProtection: keyVaultSupportsCustomerManagedKeys
    domainJoinUserPassword: domainJoinUserPassword
    domainJoinUserPrincipalName: domainJoinUserPrincipalName
    virtualMachineAdminPassword: virtualMachineAdminPassword
    virtualMachineAdminUserName: virtualMachineAdminUserName
    keyVaultPrivateEndpoint: privateEndpoint
    keyVaultPrivateEndpointSubnetResourceId: operationsPrivateEndpointSubnetResourceId
    vaultPrivateDnsZoneResourceId: azureKeyVaultPrivateDnsZoneResourceId
    privateEndpointNameConv: privateEndpointNameConv
    privateEndpointNICNameConv: privateEndpointNICNameConv
    keyVaultPermittedIPs: permittedIPs
    keyVaultServiceEndpointSubnetResourceIds: keyVaultServiceEndpointSubnetResourceIds
    keyVaultPublicNetworkAccess: effectiveKeyVaultPublicNetworkAccess
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    tags: tags
  }
  dependsOn: [operationsResourceGroup]
}

var createdKeyVaultResourceId = createKeyVault ? keyVault!.outputs.keyVaultResourceId : ''

// Shared FSLogix Recovery Services vault

module fslogixBackupVault '../shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep' = if (createFSLogixBackupVault && backupDnsConfigurationIsValid) {
  params: {
    createVault: true
    manageBackupPolicy: true
    vaultName: fslogixBackupVaultName
    resourceGroupOperations: operationsResourceGroupName
    location: location
    logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId
    publicNetworkAccess: backupPublicNetworkAccess
    privateEndpoint: backupPrivateEndpoint
    privateDnsZoneIntegration: backupPrivateDnsZoneIntegration
    privateEndpointSubnetResourceId: operationsPrivateEndpointSubnetResourceId
    backupPrivateDnsZoneResourceId: azureBackupPrivateDnsZoneResourceId
    blobPrivateDnsZoneResourceId: azureBlobPrivateDnsZoneResourceId
    queuePrivateDnsZoneResourceId: azureQueuePrivateDnsZoneResourceId
    privateEndpointNameConv: privateEndpointNameConv
    privateEndpointNICNameConv: privateEndpointNICNameConv
    tags: tags
    timeZone: fslogixBackupTimeZone
    fileSharePolicyName: fslogixBackupPolicyName
    backupRetentionDays: fslogixBackupRetentionDays
  }
  dependsOn: [operationsResourceGroup]
}

var effectiveFSLogixBackupVaultResourceId = createFSLogixBackupVault
  ? fslogixBackupVault!.outputs.recoveryServicesVaultResourceId
  : existingFSLogixBackupVaultResourceId
var effectiveFSLogixBackupPolicyName = createFSLogixBackupVault
  ? fslogixBackupVault!.outputs.fileShareBackupPolicyName
  : (!empty(existingFSLogixBackupVaultResourceId) ? existingFSLogixBackupPolicyName : '')
var effectiveFSLogixBackupPolicyResourceId = !empty(effectiveFSLogixBackupVaultResourceId)
  ? '${effectiveFSLogixBackupVaultResourceId}/backupPolicies/${effectiveFSLogixBackupPolicyName}'
  : ''

// ── Outputs ────────────────────────────────────────────────────────────────────

@description('The name of the security resource group.')
output resourceGroupName string = deployOperationsResourceGroup ? operationsResourceGroupName : ''

@description('Resource ID of the shared AVD vault created by this deployment; empty when not created. Supply for credentials or encryption in consuming deployments.')
output keyVaultResourceId string = createdKeyVaultResourceId

@description('The name of the monitoring resource group. Empty if the Log Analytics Workspace is not deployed.')
output monitoringResourceGroupName string = deployMonitoring ? monitoringResourceGroupName : ''

@description('The name of the Log Analytics Workspace. Empty if not deployed.')
output logAnalyticsWorkspaceName string = deployMonitoring ? logAnalyticsWorkspaceName : ''

// The resource ID of the Log Analytics Workspace. Empty if not deployed. Pass as
// "existingLogAnalyticsWorkspaceResourceId" to the host pool deployment and
// "logAnalyticsWorkspaceResourceId" to the Image Management deployment.
@description('Shared Log Analytics workspace resource ID; empty when not deployed. Supply to host-pool and Image Management diagnostic settings.')
output logAnalyticsWorkspaceResourceId string = effectiveLogAnalyticsWorkspaceResourceId

@description('Created AVD Insights Data Collection Rule ID when monitoring is deployed; otherwise the supplied existing ID, or empty.')
output avdInsightsDataCollectionRuleResourceId string = effectiveAvdInsightsDataCollectionRuleResourceId

@description('Created Data Collection Endpoint ID when monitoring is deployed; otherwise the supplied existing ID, or empty.')
output dataCollectionEndpointResourceId string = effectiveDataCollectionEndpointResourceId

@description('The resource ID of the existing Azure Monitor Private Link Scope associated with the monitoring resources. Empty when monitoring or AMPLS integration is disabled.')
output azureMonitorPrivateLinkScopeResourceId string = effectiveAzureMonitorPrivateLinkScopeResourceId

@description('The resource ID of the created or adopted shared AVD workspace. Empty when workspace management is disabled.')
output avdWorkspaceResourceId string = manageAvdWorkspace ? avdWorkspace!.outputs.workspaceResourceId : ''

@description('The resource ID of the deterministically named shared workspace feed private endpoint. Empty when feed endpoint management is disabled.')
output workspaceFeedPrivateEndpointResourceId string = manageAvdWorkspace ? avdWorkspace!.outputs.workspaceFeedPrivateEndpointResourceId : ''

@description('The resource ID of the created or adopted global-feed workspace. Empty when global-feed management is disabled.')
output globalFeedWorkspaceResourceId string = manageGlobalAvdWorkspace ? avdWorkspace!.outputs.globalWorkspaceResourceId : ''

@description('The resource ID of the deterministically named global-feed private endpoint. Empty when global-feed management is disabled.')
output globalFeedPrivateEndpointResourceId string = manageGlobalAvdWorkspace ? avdWorkspace!.outputs.globalFeedPrivateEndpointResourceId : ''

@description('The AVD control-plane resource group name. For an adopted workspace, this is the workspace existing resource group. Empty when workspace management is disabled.')
output avdControlPlaneResourceGroupName string = manageAvdWorkspace ? avdWorkspace!.outputs.controlPlaneResourceGroupName : ''

@description('The resource ID of the AVD control-plane resource group. For an adopted workspace, this is the workspace existing resource group. Empty when workspace management is disabled.')
output avdControlPlaneResourceGroupResourceId string = manageAvdWorkspace ? avdWorkspace!.outputs.controlPlaneResourceGroupResourceId : ''

// The resource ID of the shared FSLogix Recovery Services vault. Pass as
// "existingFilesBackupVaultResourceId" to standard or automated pooled host pool deployments, or
// "recoveryServicesVaultResourceId" to the FSLogix Storage add-on.
@description('Shared FSLogix Recovery Services vault resource ID, for reuse by pooled host pools and the standalone FSLogix Storage add-on.')
output fslogixBackupVaultResourceId string = effectiveFSLogixBackupVaultResourceId

@description('The name of the shared Azure Files snapshot backup policy. Pass as "existingFilesBackupPolicyName" to standard or automated pooled host pool deployments, or "fileSharePolicyName" to the FSLogix Storage add-on.')
output fslogixBackupPolicyName string = effectiveFSLogixBackupPolicyName

@description('The resource ID of the shared Azure Files snapshot backup policy.')
output fslogixBackupPolicyResourceId string = effectiveFSLogixBackupPolicyResourceId
