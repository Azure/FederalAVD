targetScope = 'subscription'

import { functionAppPaasNetworkingType, sessionHostReplacerPrivateDnsZoneResourceIdsType, resolveFunctionAppNetworking, requirePrivateEndpointSubnet } from '../../shared/modules/orchestration/networking/scenarios.bicep'
import { functionAppNames, resourceNameForType, namingConventionConfig } from '../../shared/modules/orchestration/naming/naming.bicep'
import { namingPolicy, namePattern } from '../../shared/modules/orchestration/naming/internal.bicep'

@description('Required. The location for all resources.')
param location string = deployment().location

@description('Required. Existing resource group for the Function App and supporting resources; independent of the managed storage targets.')
param functionAppResourceGroupName string

@description('Optional. Tags for all resources.')
param tags object = {}

@description('Optional. Shared Function App infrastructure naming convention.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Optional. Infrastructure identifier. Empty uses the Function App resource group name. Appends sqm.')
param identifier string = ''

@description('Optional. Partial resource-type abbreviation overrides for Function App infrastructure.')
param namingResourceTypeCodes object = {}

@description('Optional. Complete Function App name override; otherwise generated. Must be globally unique, 2-60 alphanumeric or hyphen characters.')
@maxLength(60)
param functionAppNameOverride string = ''

@description('Optional. Complete runtime storage account name override; otherwise generated. Must be globally unique, 3-24 lowercase alphanumeric characters.')
@maxLength(24)
param storageAccountNameOverride string = ''

@description('Optional. Storage encryption identity name override; otherwise generated.')
@maxLength(128)
param storageEncryptionIdentityNameOverride string = ''

@description('Optional. Complete App Service plan name override for a managed plan; does not select an existing plan by resource ID.')
@maxLength(40)
param appServicePlanNameOverride string = ''

@description('Optional. Existing same-region user-assigned identity for the Function App. Empty uses system-assigned identity.')
param storageQuotaManagerUserAssignedIdentityResourceId string = ''

@description('Optional. Existing App Service plan resource ID. Empty deploys a new plan.')
param existingAppServicePlanResourceId string = ''

@description('Optional. Resource group for a new App Service plan. Empty uses the Function App resource group; ignored when an existing plan ID is supplied.')
param appServicePlanResourceGroupName string = ''

@description('Optional. SKU for a new App Service plan; ignored when an existing plan ID is supplied.')
@allowed([
  'PremiumV3_P0v3'
  'PremiumV3_P1v3'
  'PremiumV3_P2v3'
  'PremiumV3_P3v3'
])
param appServicePlanSku string = 'PremiumV3_P0v3'

@description('Optional. Zone redundancy for a new App Service plan.')
param zoneRedundant bool = false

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

@description('Conditional. Existing encryption Key Vault resource ID when customer-managed runtime Storage encryption is selected.')
param encryptionKeyVaultResourceId string = ''

@description('Optional. Runtime storage key management solution.')
@allowed([
  'PlatformManaged'
  'CustomerManaged'
  'CustomerManagedHSM'
])
param keyManagementStorageAccounts string = 'PlatformManaged'

@description('Optional. Log Analytics workspace resource ID for Application Insights.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Deploy the quota and usage workbook in the Function App resource group when a Log Analytics workspace is selected.')
param deployWorkbook bool = true

@description('Optional. Emit a structured quota/usage snapshot for every supported share on every check. Changes and run/error events are always logged. Select a workspace to persist telemetry for workbooks.')
param enableDetailedLogging bool = true

@description('Optional. Private Link Scope resource ID for Application Insights.')
param privateLinkScopeResourceId string = ''

@description('Optional. PowerShell worker version supported by Functions v4 in the deployment region. Redeploy to change an existing app worker version.')
param powerShellVersion string = '7.6'

@description('Required. Explicit storage resource-group IDs in the same tenant and cloud. Deduplicated; all targets are equal and each receives an RG-scoped quota-management role assignment.')
@minLength(1)
@maxLength(20)
param storageResourceGroupIds string[]

@description('Optional. Existing quota-management role GUID or full resource ID. Empty creates a least-privilege custom role. Storage Account Contributor: 17d1049b-9a84-46fb-8f53-869881c3d3ab.')
param existingStorageQuotaManagerRoleDefinitionId string = ''

@description('Optional. Tenant-unique display name for the new custom role. Empty uses the Function App name. Ignored when selecting an existing role.')
@maxLength(256)
param storageQuotaManagerRoleNameOverride string = ''

@description('Optional. Six-field NCRONTAB timer schedule including seconds. Default checks every 15 minutes.')
param timerSchedule string = '0 */15 * * * *'

var requestedStorageResourceGroupIds = union(map(storageResourceGroupIds, id => toLower(trim(id))), [])
var targetStorageResourceGroupIds = map(requestedStorageResourceGroupIds, id => length(split(id, '/')) == 5 && startsWith(id, '/subscriptions/') && (split(id, '/')[?3] ?? '') == 'resourcegroups' && !empty(last(split(id, '/'))) && !contains(id, '?') && !contains(id, '#')
  ? id
  : fail('Storage targets must be full /subscriptions/<id>/resourceGroups/<name> resource-group IDs, without trailing slashes or query strings.'))
var aspResourceGroupName = empty(appServicePlanResourceGroupName) ? functionAppResourceGroupName : appServicePlanResourceGroupName
var effectiveIdentifier = !empty(identifier) ? identifier : functionAppResourceGroupName
var applicationIdentifier = '${effectiveIdentifier}-${namingPolicy.identifiers.storageQuotaManager}'
var effectiveNamingConvention = !empty(namingResourceTypeCodes) ? union(namingConvention, { resourceTypeCodes: namingResourceTypeCodes }) : namingConvention
var namingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: functionAppResourceGroupName
  location: location
  cloud: environment().name
}
var naming = functionAppNames(effectiveNamingConvention, applicationIdentifier, namingContext, {
  functionAppName: functionAppNameOverride
  storageAccountName: storageAccountNameOverride
  storageEncryptionIdentityName: storageEncryptionIdentityNameOverride
})
var appServicePlanName = !empty(existingAppServicePlanResourceId)
  ? last(split(existingAppServicePlanResourceId, '/'))
  : !empty(appServicePlanNameOverride) ? appServicePlanNameOverride
    : resourceNameForType(effectiveNamingConvention, 'Microsoft.Web/serverfarms', namingPolicy.identifiers.storageQuotaManager, union(namingContext, {
      resourceGroupName: aspResourceGroupName
    }))
var encryptionKeyName = namePattern('storageCmkKey', { identifier: applicationIdentifier })

var resolvedNetworking = resolveFunctionAppNetworking(infrastructureNetworkingConfig)
var storagePublicNetworkAccess = resolvedNetworking.storage.publicNetworkAccess == 'Disabled' && !storagePrivateEndpoint
  ? fail('Runtime Storage with public access Disabled requires storage private endpoints. Enable infrastructureNetworkingConfig.storage.privateEndpoint or select an approved public Storage access policy.')
  : resolvedNetworking.storage.publicNetworkAccess
var storagePermittedIPs = resolvedNetworking.storage.permittedIPs
var storagePrivateEndpoint = resolvedNetworking.storage.privateEndpoint
var storageServiceEndpointSubnetResourceIds = storagePublicNetworkAccess == 'EnabledWithRestrictions' && !storagePrivateEndpoint && !empty(trim(functionAppDelegatedSubnetResourceId)) && !contains(map(resolvedNetworking.storage.serviceEndpointSubnetResourceIds, id => toLower(trim(id))), toLower(trim(functionAppDelegatedSubnetResourceId)))
  ? fail('infrastructureNetworkingConfig.storage.serviceEndpointSubnetResourceIds must include functionAppDelegatedSubnetResourceId when restricted runtime Storage has no private endpoint. Enable a compatible Storage service endpoint on that subnet before deployment.')
  : resolvedNetworking.storage.serviceEndpointSubnetResourceIds
var functionAppPublicNetworkAccess = resolvedNetworking.functionApp.publicNetworkAccess
var functionAppPermittedIPs = resolvedNetworking.functionApp.permittedIPs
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
var functionAppOutboundSubnetResourceId = (storagePrivateEndpoint || (storagePublicNetworkAccess == 'EnabledWithRestrictions' && !empty(resolvedNetworking.storage.serviceEndpointSubnetResourceIds))) && empty(trim(functionAppDelegatedSubnetResourceId))
  ? fail('functionAppDelegatedSubnetResourceId is required to reach private or subnet-restricted runtime Storage. Private endpoint placement does not configure outbound VNet integration.')
  : !empty(trim(functionAppDelegatedSubnetResourceId)) && contains(map([storagePrivateEndpointSubnetResourceId, functionAppPrivateEndpointSubnetResourceId], id => toLower(trim(id))), toLower(trim(functionAppDelegatedSubnetResourceId)))
    ? fail('Function outbound integration must use a separate delegated subnet from all selected private endpoints.')
    : functionAppDelegatedSubnetResourceId

module storageCmk '../../shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep' = if (keyManagementStorageAccounts != 'PlatformManaged') {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    keyVaultResourceId: encryptionKeyVaultResourceId
    keyManagementType: keyManagementStorageAccounts == 'CustomerManagedHSM' ? 'CustomerManagedHSM' : 'CustomerManaged'
    location: location
    tags: tags
    keyNames: [encryptionKeyName]
    identityName: naming.storageEncryptionIdentityName
  }
}

module hostingPlan '../../shared/modules/resourceModules/web/serverfarms/deploy.bicep' = if (empty(existingAppServicePlanResourceId)) {
  scope: resourceGroup(aspResourceGroupName)
  params: {
    functionAppKind: 'functionApp'
    hostingPlanType: 'FunctionsPremium'
    location: location
    name: appServicePlanName
    planPricing: appServicePlanSku
    tags: tags
    zoneRedundant: zoneRedundant
  }
}

module functionApp '../../shared/modules/orchestration/functionApp/functionApp.bicep' = {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    location: location
    applicationInsightsName: naming.applicationInsightsName
    blobPrivateDnsZoneResourceId: privateDnsZoneResourceIds.?blob ?? ''
    tablePrivateDnsZoneResourceId: privateDnsZoneResourceIds.?table ?? ''
    websitesPrivateDnsZoneResourceId: privateDnsZoneResourceIds.?websites ?? ''
    enableApplicationInsights: !empty(logAnalyticsWorkspaceResourceId)
    enableFunctionAppDiagnosticSettings: false
    enableQueueStorage: false
    enableTableStorage: true
    encryptionKeyName: encryptionKeyName
    encryptionKeyVaultResourceId: encryptionKeyVaultResourceId
    functionAppAppSettings: [
      {
        name: 'TimerSchedule'
        value: !empty(trim(timerSchedule)) ? timerSchedule : fail('A timerTrigger requires a nonempty schedule.')
      }
      {
        name: 'StorageResourceGroupIds'
        value: string(targetStorageResourceGroupIds)
      }
      {
        name: 'EnableDetailedLogging'
        value: string(enableDetailedLogging)
      }
      {
        name: 'AzureFunctionsJobHost__logging__applicationInsights__samplingSettings__excludedTypes'
        value: 'Trace;Request;Exception'
      }
      {
        name: 'AzureFunctionsJobHost__logging__logLevel__Function'
        value: 'Information'
      }
      {
        name: 'AzureFunctionsJobHost__logging__logLevel__Worker'
        value: 'Information'
      }
      {
        name: 'AzureFunctionsJobHost__functionTimeout'
        value: '00:10:00'
      }
    ]
    functionAppDelegatedSubnetResourceId: functionAppOutboundSubnetResourceId
    functionAppName: naming.functionAppName
    functionAppUserAssignedIdentityResourceId: storageQuotaManagerUserAssignedIdentityResourceId
    hostPoolResourceId: ''
    keyManagementStorageAccounts: keyManagementStorageAccounts
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    storagePrivateEndpoint: storagePrivateEndpoint
    functionAppPrivateEndpoint: functionAppPrivateEndpoint
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    storagePrivateEndpointSubnetResourceId: storagePrivateEndpointSubnetResourceId
    functionAppPrivateEndpointSubnetResourceId: functionAppPrivateEndpointSubnetResourceId
    privateLinkScopeResourceId: privateLinkScopeResourceId
    powerShellVersion: powerShellVersion
    serverFarmId: !empty(existingAppServicePlanResourceId) ? existingAppServicePlanResourceId : hostingPlan!.outputs.hostingPlanId
    storageAccountName: naming.storageAccountName
    storageEncryptionIdentityName: naming.storageEncryptionIdentityName
    storagePermittedIPs: storagePermittedIPs
    functionAppPermittedIPs: functionAppPermittedIPs
    storageServiceEndpointSubnetResourceIds: storageServiceEndpointSubnetResourceIds
    functionAppServiceEndpointSubnetResourceIds: functionAppServiceEndpointSubnetResourceIds
    storagePublicNetworkAccess: storagePublicNetworkAccess
    functionAppPublicNetworkAccess: functionAppPublicNetworkAccess
    tags: tags
  }
  dependsOn: [storageCmk]
}

resource quotaRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = if (empty(existingStorageQuotaManagerRoleDefinitionId)) {
  name: guid(subscription().id, functionAppResourceGroupName, naming.functionAppName, 'storage-quota-manager')
  properties: {
    roleName: !empty(storageQuotaManagerRoleNameOverride) ? storageQuotaManagerRoleNameOverride : '${naming.functionAppName} - Storage Quota Manager'
    description: 'Reads Azure Files quota and usage and updates share capacity and cooldown metadata. No account keys or file-data access.'
    type: 'CustomRole'
    assignableScopes: targetStorageResourceGroupIds
    permissions: [{
      actions: [
        'Microsoft.Storage/storageAccounts/read'
        'Microsoft.Storage/storageAccounts/fileServices/shares/read'
        'Microsoft.Storage/storageAccounts/fileServices/shares/write'
        'Microsoft.Storage/storageAccounts/fileServices/usages/read'
      ]
      notActions: []
      dataActions: []
      notDataActions: []
    }]
  }
}

module roleAssignment '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = [for targetResourceGroupId in targetStorageResourceGroupIds: {
  scope: resourceGroup(split(targetResourceGroupId, '/')[2], split(targetResourceGroupId, '/')[4])
  params: {
    principalId: functionApp.outputs.functionAppPrincipalId
    roleDefinitionId: !empty(existingStorageQuotaManagerRoleDefinitionId) ? existingStorageQuotaManagerRoleDefinitionId : quotaRole!.id
    principalType: 'ServicePrincipal'
  }
}]

module functionCode '../../shared/modules/resourceModules/web/sites/functions/deploy.bicep' = {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    files: {
      'run.ps1': loadTextContent('functions/run.ps1')
      '../host.json': string({ version: '2.0' })
    }
    functionAppName: functionApp.outputs.functionAppName
    functionName: 'storage-quota-manager'
    schedule: '%TimerSchedule%'
  }
  dependsOn: [roleAssignment]
}

@description('Name of the deployed Function App.')
output functionAppName string = functionApp.outputs.functionAppName

@description('Principal ID of the identity used by the Function App.')
output functionAppPrincipalId string = functionApp.outputs.functionAppPrincipalId

@description('Managed identity type used by the Function App.')
output identityType string = !empty(storageQuotaManagerUserAssignedIdentityResourceId) ? 'UserAssigned' : 'SystemAssigned'

@description('Role definition assigned for quota management; runtime Storage permissions are separate.')
output storageQuotaManagerRoleDefinitionId string = !empty(existingStorageQuotaManagerRoleDefinitionId) ? existingStorageQuotaManagerRoleDefinitionId : quotaRole!.id

@description('Deduplicated resource-group allowlist managed by this Function App.')
output managedStorageResourceGroupIds array = targetStorageResourceGroupIds

module workbook 'modules/workBook/workbook.bicep' = if (deployWorkbook && !empty(logAnalyticsWorkspaceResourceId)) {
  scope: resourceGroup(functionAppResourceGroupName)
  params: {
    workbookName: guid(subscription().id, functionAppResourceGroupName, naming.functionAppName, 'storage-quota-manager-workbook')
    functionAppName: naming.functionAppName
    location: location
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    applicationInsightsResourceId: resourceId(functionAppResourceGroupName, 'Microsoft.Insights/components', naming.applicationInsightsName)
    storageResourceGroupIds: targetStorageResourceGroupIds
    tags: tags[?'Microsoft.Insights/workbooks'] ?? {}
  }
}

@description('Resource ID of the workbook in the Function App resource group; empty when disabled or no workspace is selected.')
output workbookId string = (deployWorkbook && !empty(logAnalyticsWorkspaceResourceId)) ? workbook!.outputs.workbookId : ''

@description('Portal link to the quota and usage workbook; empty when not deployed.')
output workbookUrl string = (deployWorkbook && !empty(logAnalyticsWorkspaceResourceId)) ? '${environment().portal}/#resource${workbook!.outputs.workbookId}' : ''
