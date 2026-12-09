targetScope = 'subscription'

import { functionAppNames, resourceNameForType, namingConventionConfig } from '../../shared/modules/orchestration/naming/naming.bicep'
import { functionAppPaasNetworkingType, serviceNetworkingType, resolveFunctionAppNetworking, resolvePaasNetworking, requirePrivateEndpointSubnet } from '../../shared/modules/orchestration/networking/scenarios.bicep'
import { resolveNetworkAccess, serviceEndpointSubnetIds } from '../../shared/modules/orchestration/networking/functions.bicep'

@sealed()
type profileStorageTargetType = {
  storageAccountResourceId: string
  @minLength(1)
  fileShareNames: string[]
}

@sealed()
type profilePrivateEndpointSubnetsType = {
  storage: string?
  functionApp: string?
  keyVault: string?
}

@sealed()
type profilePrivateDnsZonesType = {
  blob: string?
  websites: string?
  vault: string?
}

@description('Optional. Shared Function App infrastructure naming convention.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Optional. Infrastructure identifier; empty uses the Function App resource group. Appends fpm.')
param identifier string = ''

@description('Optional. Partial resource-type abbreviation overrides.')
param namingResourceTypeCodes object = {}

@description('Optional. Complete Application Insights name override; otherwise generated.')
@maxLength(260)
param applicationInsightsNameOverride string = ''

@description('Optional. The name for a new App Service plan. Ignored when using an existing plan ID.')
@maxLength(40)
param appServicePlanNameOverride string = ''

@description('Optional. Existing same-region Windows Dedicated App Service plan ID. Empty creates a dedicated PremiumV3_P0v3 plan.')
param existingAppServicePlanResourceId string = ''

@description('Optional. The SKU for a new App Service plan. Ignored when using an existing plan ID.')
@allowed([
  'P0v3'
  'P1v3'
  'P2v3'
  'P3v3'
])
param appServicePlanSku string = 'P0v3'

@description('Optional. Independent runtime Storage and Function App inbound policies, matching SQM/SHR. Omitted fields use private endpoints and disabled public access.')
param infrastructureNetworkingConfig functionAppPaasNetworkingType = {}

@description('Optional. Networking for a new encryption vault only. Ignored when reusing an existing vault.')
param keyVaultNetworkingConfig serviceNetworkingType = {}

@description('Conditional. Independent existing nondelegated endpoint subnet IDs for storage, functionApp, and a new keyVault. Never used for outbound integration.')
param privateEndpointSubnetResourceIds profilePrivateEndpointSubnetsType = {}

@description('Optional. Existing Blob, websites and vault DNS zone IDs; omitted selected zones require approved external DNS.')
param privateDnsZoneResourceIds profilePrivateDnsZonesType = {}

@description('Optional. Existing Premium, RBAC-enabled encryption vault ID. Empty creates a vault. Reuse creates solution keys/RBAC but leaves vault settings and networking untouched.')
param encryptionKeyVaultResourceId string = ''

@description('Optional. The number of days after which FSLogix profile containers should be deleted.')
@minValue(1)
@maxValue(2555)
param deleteOlderThanDays int = 60

@description('Required. Explicit account resource IDs and nonempty share-name lists. Same tenant/cloud; subscriptions may differ. No subscription-wide discovery or fallback targets.')
@minLength(1)
param storageTargets profileStorageTargetType[]

@description('Optional. Resource ID for the delegated subnet used for outbound connectivity from the function app.')
param functionAppDelegatedSubnetResourceId string = ''

@description('Optional. Complete Function App name override; otherwise generated.')
@maxLength(60)
param functionAppNameOverride string = ''

@description('Optional. Complete new encryption vault name override; ignored when reusing a vault.')
@maxLength(24)
param keyVaultNameOverride string = ''

@description('Optional. Azure region for the resource group and resources.')
param location string = deployment().location

@description('Optional. Existing workspace ID. Nonempty enables Application Insights and FunctionAppLogs diagnostics.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Existing Azure Monitor Private Link Scope ID. Without it, enabled Insights uses public ingestion and query endpoints.')
param privateLinkScopeResourceId string = ''

@description('Required. Name for the resource group.')
@minLength(1)
@maxLength(90)
param functionAppResourceGroupName string

@description('Required. Timer schedule in six-field Functions NCRONTAB format.')
@minLength(11)
param schedule string = '0 0 21 * * *'

@description('Optional. Complete runtime Storage name override; otherwise generated with shared compaction.')
@maxLength(24)
param storageAccountNameOverride string = ''

@description('Optional. Metadata stored as key / value pairs on the resource group and resources.')
param tags object = {}

@description('Optional. Time zone for the timer schedule in the Function App.')
@allowed([
  'Central Standard Time'
  'Eastern Standard Time'
  'Mountain Standard Time'
  'Pacific Standard Time'
  'UTC'
])
param timeZone string = 'UTC'

@description('Optional. Storage encryption identity name override. Cleanup uses the Function system-assigned identity.')
@maxLength(128)
param storageEncryptionIdentityNameOverride string = ''

var requestedTargets = map(storageTargets, target => {
  storageAccountResourceId: toLower(trim(target.storageAccountResourceId))
  fileShareNames: union(target.fileShareNames, [])
})
var targetIds = map(requestedTargets, target => target.storageAccountResourceId)
var normalizedTargets = length(union(targetIds, [])) != length(targetIds)
  ? fail('Duplicate storage account targets are not allowed. Supply one share-name list per account.')
  : map(requestedTargets, target => length(split(target.storageAccountResourceId, '/')) == 9 && startsWith(target.storageAccountResourceId, '/subscriptions/') && (split(target.storageAccountResourceId, '/')[?3] ?? '') == 'resourcegroups' && (split(target.storageAccountResourceId, '/')[?5] ?? '') == 'providers' && (split(target.storageAccountResourceId, '/')[?6] ?? '') == 'microsoft.storage' && (split(target.storageAccountResourceId, '/')[?7] ?? '') == 'storageaccounts' && !empty(last(split(target.storageAccountResourceId, '/'))) && !contains(target.storageAccountResourceId, '?') && !contains(target.storageAccountResourceId, '#')
    ? target
    : fail('Storage targets must use full Azure Storage account resource IDs, without trailing slashes or query strings.'))
var targetShares = flatten(map(normalizedTargets, target => map(target.fileShareNames, shareName => {
  accountId: target.storageAccountResourceId
  shareName: shareName
})))
var reuseEncryptionKeyVault = !empty(trim(encryptionKeyVaultResourceId))
var applicationIdentifier = '${empty(identifier) ? functionAppResourceGroupName : identifier}-fpm'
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
var resolvedNames = {
  functionAppName: naming.functionAppName
  storageAccountName: naming.storageAccountName
  storageEncryptionIdentityName: naming.storageEncryptionIdentityName
  applicationInsightsName: !empty(applicationInsightsNameOverride) ? applicationInsightsNameOverride : naming.applicationInsightsName
  appServicePlanName: !empty(existingAppServicePlanResourceId) ? last(split(existingAppServicePlanResourceId, '/')) : !empty(appServicePlanNameOverride) ? appServicePlanNameOverride : resourceNameForType(effectiveNamingConvention, 'Microsoft.Web/serverfarms', 'fpm', namingContext)
  keyVaultName: reuseEncryptionKeyVault ? last(split(trim(encryptionKeyVaultResourceId), '/')) : !empty(keyVaultNameOverride) ? keyVaultNameOverride : resourceNameForType(effectiveNamingConvention, 'Microsoft.KeyVault/vaults', 'fpm', namingContext)
}
var resolvedNetworking = resolveFunctionAppNetworking(infrastructureNetworkingConfig)
var storagePublicNetworkAccess = resolvedNetworking.storage.publicNetworkAccess == 'Disabled' && !resolvedNetworking.storage.privateEndpoint
  ? fail('Runtime Storage with public access Disabled requires a private endpoint.')
  : resolvedNetworking.storage.publicNetworkAccess
var storageServiceEndpointSubnetResourceIds = storagePublicNetworkAccess == 'EnabledWithRestrictions' && !resolvedNetworking.storage.privateEndpoint && !empty(trim(functionAppDelegatedSubnetResourceId)) && !contains(serviceEndpointSubnetIds(resolvedNetworking.storage.serviceEndpointSubnetResourceIds), toLower(trim(functionAppDelegatedSubnetResourceId)))
  ? fail('infrastructureNetworkingConfig.storage.serviceEndpointSubnetResourceIds must include functionAppDelegatedSubnetResourceId for restricted runtime Storage without a private endpoint.')
  : resolvedNetworking.storage.serviceEndpointSubnetResourceIds
var functionAppServiceEndpointSubnetResourceIds = resolvedNetworking.functionApp.privateEndpoint && resolvedNetworking.functionApp.publicNetworkAccess == 'EnabledWithRestrictions' && !empty(resolvedNetworking.functionApp.serviceEndpointSubnetResourceIds)
  ? fail('Function App Microsoft.Web service-endpoint access restrictions cannot be combined with a Function App private endpoint.')
  : resolvedNetworking.functionApp.serviceEndpointSubnetResourceIds
var storageEndpointSubnetId = resolvedNetworking.storage.privateEndpoint ? requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?storage ?? '', true, 'storage') : ''
var appEndpointSubnetId = resolvedNetworking.functionApp.privateEndpoint ? requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?functionApp ?? '', true, 'functionApp') : ''
var resolvedKeyVaultNetworking = resolvePaasNetworking({
  keyVault: reuseEncryptionKeyVault ? { publicNetworkAccess: 'Disabled', privateEndpoint: false } : keyVaultNetworkingConfig
}, false, !reuseEncryptionKeyVault, false).keyVault
var vaultEndpointSubnetId = resolvedKeyVaultNetworking.privateEndpoint ? requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?keyVault ?? '', true, 'keyVault') : ''
var integrationSubnetId = (resolvedNetworking.storage.privateEndpoint || (storagePublicNetworkAccess == 'EnabledWithRestrictions' && !empty(storageServiceEndpointSubnetResourceIds))) && empty(trim(functionAppDelegatedSubnetResourceId))
  ? fail('functionAppDelegatedSubnetResourceId is required for private or subnet-restricted runtime Storage.')
  : !empty(trim(functionAppDelegatedSubnetResourceId)) && contains(map([storageEndpointSubnetId, appEndpointSubnetId, vaultEndpointSubnetId], id => toLower(trim(id))), toLower(trim(functionAppDelegatedSubnetResourceId)))
    ? fail('Outbound integration must use a separate delegated subnet from private endpoints.')
    : functionAppDelegatedSubnetResourceId
var blobDnsZoneId = resolvedNetworking.storage.privateEndpoint ? privateDnsZoneResourceIds.?blob ?? '' : ''
var appDnsZoneId = resolvedNetworking.functionApp.privateEndpoint ? privateDnsZoneResourceIds.?websites ?? '' : ''
var vaultDnsZoneId = resolvedKeyVaultNetworking.privateEndpoint ? privateDnsZoneResourceIds.?vault ?? '' : ''
var keyVaultSubnetIds = serviceEndpointSubnetIds(resolvedKeyVaultNetworking.serviceEndpointSubnetResourceIds)
var keyVaultIPs = filter(resolvedKeyVaultNetworking.permittedIPs, ip => !empty(trim(ip)))
var vaultAccess = resolveNetworkAccess(resolvedKeyVaultNetworking.publicNetworkAccess, resolvedKeyVaultNetworking.privateEndpoint, !empty(keyVaultSubnetIds) || !empty(keyVaultIPs))

resource rg 'Microsoft.Resources/resourceGroups@2019-10-01'  = {
  name: functionAppResourceGroupName
  location: location
  tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
}

module keyVault '../../shared/modules/resourceModules/keyVault/vaults/deploy.bicep' = if (!reuseEncryptionKeyVault) {
  scope: rg
  params: {
    location: location
    name: resolvedNames.keyVaultName
    networkAcls: {
      bypass: 'AzureServices'
      defaultAction: vaultAccess.defaultAction
      ipRules: map(keyVaultIPs, ip => { value: trim(ip) })
      virtualNetworkRules: map(keyVaultSubnetIds, id => { id: id, ignoreMissingVnetServiceEndpoint: false })
    }
    publicNetworkAccess: vaultAccess.publicNetworkAccess
    tags: tags[?'Microsoft.KeyVault/vaults'] ?? {}
  }
}

var resolvedEncryptionKeyVaultResourceId = reuseEncryptionKeyVault ? trim(encryptionKeyVaultResourceId) : keyVault!.outputs.resourceId

module keyVaultPrivateEndpoint '../../shared/modules/resourceModules/network/privateEndpoints/deploy.bicep' = if (resolvedKeyVaultNetworking.privateEndpoint) {
  scope: rg
  params: {
    groupId: 'vault'
    location: location
    name: 'pe-${resolvedNames.keyVaultName}'
    privateDNSZoneIds: empty(vaultDnsZoneId) ? [] : [vaultDnsZoneId]
    privateLinkServiceId: keyVault!.outputs.resourceId
    subnetResourceId: vaultEndpointSubnetId
    tags: tags[?'Microsoft.Network/privateEndpoints'] ?? {}
  }
}

module keys '../../shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep' = {
  scope: rg
  params: {
    keyVaultResourceId: resolvedEncryptionKeyVaultResourceId
    keyManagementType: 'CustomerManagedHSM'
    keyNames: [resolvedNames.storageAccountName]
    identityName: resolvedNames.storageEncryptionIdentityName
    location: location
    tags: tags
  }
}

module serverFarm '../../shared/modules/resourceModules/web/serverfarms/deploy.bicep' = if (empty(existingAppServicePlanResourceId)) {
  scope: rg
  params: {
    functionAppKind: 'functionapp'
    hostingPlanType: 'Dedicated'
    location: location
    name: resolvedNames.appServicePlanName
    planPricing: 'PremiumV3_${appServicePlanSku}'
    tags: tags
    zoneRedundant: false
  }
}

module functionApp '../../shared/modules/orchestration/functionApp/functionApp.bicep' = {
  scope: rg
  params: {
    applicationInsightsName: resolvedNames.applicationInsightsName
    blobPrivateDnsZoneResourceId: blobDnsZoneId
    websitesPrivateDnsZoneResourceId: appDnsZoneId
    enableApplicationInsights: !empty(logAnalyticsWorkspaceResourceId)
    enableQueueStorage: false
    enableTableStorage: false
    encryptionKeyName: resolvedNames.storageAccountName
    encryptionKeyVaultResourceId: resolvedEncryptionKeyVaultResourceId
    functionAppAppSettings: [
      {
        name: 'AzureFunctionsJobHost__functionTimeout'
        value: '01:30:00'
      }
      {
        name: 'WEBSITE_TIME_ZONE'
        value: timeZone
      }
      {
        name: 'Cloud'
        value: environment().name
      }
      {
        name: 'DeleteOlderThanDays'
        value: string(deleteOlderThanDays)
      }
      {
        name: 'StorageTargets'
        value: string(normalizedTargets)
      }
      {
        name: 'ResourceManagerUrl'
        value: environment().resourceManager
      }
    ]
    functionAppDelegatedSubnetResourceId: integrationSubnetId
    functionAppName: resolvedNames.functionAppName
    hostPoolResourceId: ''
    keyManagementStorageAccounts: 'CustomerManagedHSM'
    location: location
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    storagePublicNetworkAccess: storagePublicNetworkAccess
    functionAppPublicNetworkAccess: resolvedNetworking.functionApp.publicNetworkAccess
    storagePermittedIPs: resolvedNetworking.storage.permittedIPs
    functionAppPermittedIPs: resolvedNetworking.functionApp.permittedIPs
    storageServiceEndpointSubnetResourceIds: storageServiceEndpointSubnetResourceIds
    functionAppServiceEndpointSubnetResourceIds: functionAppServiceEndpointSubnetResourceIds
    storagePrivateEndpoint: resolvedNetworking.storage.privateEndpoint
    functionAppPrivateEndpoint: resolvedNetworking.functionApp.privateEndpoint
    privateEndpointNameConv: naming.privateEndpointNameConv
    privateEndpointNICNameConv: naming.privateEndpointNICNameConv
    storagePrivateEndpointSubnetResourceId: storageEndpointSubnetId
    functionAppPrivateEndpointSubnetResourceId: appEndpointSubnetId
    privateLinkScopeResourceId: privateLinkScopeResourceId
    serverFarmId: empty(existingAppServicePlanResourceId) ? serverFarm!.outputs.hostingPlanId : existingAppServicePlanResourceId
    storageAccountName: resolvedNames.storageAccountName
    storageEncryptionIdentityName: resolvedNames.storageEncryptionIdentityName
    tags: tags
  }
  dependsOn: [
    keys
  ]
}

// Read account metadata without subscription-wide discovery permissions.
module roleAssignmentReader '../../shared/modules/resourceModules/storage/storageAccounts/roleAssignment.bicep' = [for target in normalizedTargets: {
  scope: resourceGroup(split(target.storageAccountResourceId, '/')[2], split(target.storageAccountResourceId, '/')[4])
  params: {
    storageAccountName: last(split(target.storageAccountResourceId, '/'))
    assignments: [{
      principalId: functionApp.outputs.functionAppPrincipalId
      principalType: 'ServicePrincipal'
      roleDefinitionId: 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
    }]
  }
}]

// Privileged data access is limited to explicitly approved existing shares.
module roleAssignmentStorageFileDataPrivilegedContributor '../../shared/modules/resourceModules/storage/storageAccounts/fileServices/shares/roleAssignment.bicep' = [for target in targetShares: {
  scope: resourceGroup(split(target.accountId, '/')[2], split(target.accountId, '/')[4])
  params: {
    storageAccountName: last(split(target.accountId, '/'))
    shareName: target.shareName
    assignments: [{
      principalId: functionApp.outputs.functionAppPrincipalId
      principalType: 'ServicePrincipal'
      roleDefinitionId: '69566ab7-960f-475b-8e7c-b3118f30c6bd'
    }]
  }
}]

module function '../../shared/modules/resourceModules/web/sites/functions/deploy.bicep' = {
  scope: rg
  params: {
    files: {
      'requirements.psd1': loadTextContent('scripts/requirements.psd1')
      'run.ps1': loadTextContent('scripts/run.ps1')
      '../profile.ps1': loadTextContent('scripts/profile.ps1')
    }
    functionAppName: functionApp.outputs.functionAppName
    functionName: 'FsLogixProfileManagement'
    schedule: schedule
  }
  dependsOn: [
    roleAssignmentReader
    roleAssignmentStorageFileDataPrivilegedContributor
  ]
}

@description('Resolved infrastructure names. Overrides do not discover or migrate resources.')
output generatedNames object = resolvedNames
