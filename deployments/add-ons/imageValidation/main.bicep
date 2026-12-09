metadata name = 'Image Validation Add-On'
metadata description = 'The Image Validation add-on deploys an Azure Function App and supporting infrastructure to deploy and ensure the validation virtual machine is always using the latest image. This enables the security team to scan and validate your image before its release.'

targetScope = 'subscription'

import { artifactCustomizationType } from '../../shared/modules/orchestration/customizations/types.bicep'
import { functionAppNames, resourceNameForType, namingConventionConfig } from '../../shared/modules/orchestration/naming/naming.bicep'
import { functionAppPaasNetworkingType, serviceNetworkingType, resolveFunctionAppNetworking, resolvePaasNetworking, requirePrivateEndpointSubnet } from '../../shared/modules/orchestration/networking/scenarios.bicep'
import { resolveNetworkAccess, serviceEndpointSubnetIds } from '../../shared/modules/orchestration/networking/functions.bicep'

@sealed()
type imageValidationPrivateDnsZoneResourceIdsType = {
  blob: string?
  websites: string?
  vault: string?
}

@sealed()
type imageValidationPrivateEndpointSubnetResourceIdsType = {
  storage: string?
  functionApp: string?
}

@description('Optional. Shared infrastructure naming convention, matching other FederalAVD deployments.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Optional. Infrastructure identifier. Empty uses the resource group name. Appends imgv; use a short identifier if generated names exceed Azure limits.')
param identifier string = ''

@description('Optional. Partial resource-type abbreviation overrides. Unspecified keys retain shared defaults.')
param namingResourceTypeCodes object = {}

@description('Optional. Enable accelerated networking for the validation VM network interface.')
param acceleratedNetworking bool = true

@description('Optional. Complete Application Insights name override; empty generates a name. Created only when a workspace is selected.')
@maxLength(260)
param applicationInsightsName string = ''

@description('Optional. Complete name override for a new App Service plan; empty generates a name. Ignored when using an existing plan ID.')
@maxLength(40)
param appServicePlanName string = ''

@description('Optional. The SKU for a new App Service plan. Ignored when using an existing plan ID.')
@allowed([
  'P0v3'
  'P1v3'
  'P2v3'
  'P3v3'
])
param appServicePlanSku string = 'P0v3'

@description('Optional. Existing same-region Windows Dedicated App Service plan ID. Empty creates a dedicated PremiumV3_P0v3 plan.')
param appServicePlanResourceId string = ''

@description('Optional. URI of the storage container containing the customization artifacts.')
param artifactsContainerUri string = ''

@description('Optional. Resource ID of the user-assigned identity used to access the customization artifacts.')
param artifactsUserAssignedIdentityResourceId string = ''

@description('Optional. Enable boot diagnostics for the validation VM.')
param bootDiagnostics bool = true

// @description('Optional. Name of the disk access resource to protect the validation VM\'s disk.')
// param diskAccessName string = ''

@description('Optional. Disk controller type for the validation VM.')
@allowed([
  'SCSI'
  'NVMe'
])
param diskControllerType string = 'SCSI'

@description('Optional. Name of the disk encryption set resource to protect the validation VM\'s disk.')
param diskEncryptionSetName string = ''

@description('Optional. Encryption type for the disk encryption set.')
@allowed([
  'EncryptionAtRestWithCustomerKey'
  'EncryptionAtRestWithPlatformAndCustomerKeys'
  'ConfidentialVmEncryptedWithCustomerKey'
])
param diskEncryptionType string = 'EncryptionAtRestWithPlatformAndCustomerKeys'

@description('Optional. Complete validation VM OS-disk name override; empty uses <virtualMachineName>-osdisk.')
@maxLength(80)
param diskName string = ''

// @description('Optional. Network access configuration for the validation VM\'s disk.')
// @allowed([
//   'AllowAll'
//   'AllowPrivate'
//   'DenyAll'
// ])
// param diskNetworkAccess string = 'DenyAll'

@description('Optional. Enable encryption at host for the validation VM.')
param encryptionAtHost bool = true

@description('Optional. Existing Premium, RBAC-enabled encryption Key Vault ID. Empty creates a vault. Reuse creates solution keys and key-access roles but leaves vault settings and networking unchanged. Separate from the credentials vault.')
param encryptionKeyVaultResourceId string = ''

@description('Optional. Independent runtime Storage and Function App inbound networking. Omitted fields use private endpoints and disabled public access.')
param functionAppNetworkingConfig functionAppPaasNetworkingType = {}

@description('Optional. Independent networking for the new encryption Key Vault. Does not change the existing credentials vault. Defaults to private endpoints and disabled public access.')
param keyVaultNetworkingConfig serviceNetworkingType = {}

@description('Conditional. Existing storage and functionApp endpoint subnets, matching SQM. A new vault uses the storage endpoint subnet. Independent of the VM and delegated outbound subnets.')
param privateEndpointSubnetResourceIds imageValidationPrivateEndpointSubnetResourceIdsType = {}

@description('Optional. Blob, websites and vault private DNS zone IDs. Empty values require approved external DNS; unused zones are ignored.')
param privateDnsZoneResourceIds imageValidationPrivateDnsZoneResourceIdsType = {}

@description('Conditional. Existing Microsoft.Web/serverFarms-delegated outbound integration subnet in the app region. Required for private runtime Storage; independent of inbound and endpoint placement.')
param functionAppDelegatedSubnetResourceId string = ''

@description('Optional. Complete Function App name override; empty generates a globally unique name.')
@maxLength(60)
param functionAppName string = ''

@description('Required. License type for the image.')
@allowed([
  'Windows_Client'
  'Windows_Server'
])
param imageLicenseType string = 'Windows_Client'

@description('Required. Existing image version resource ID under imageDefinitionResourceId for the validation VM.')
@minLength(1)
param imageVersionResourceId string

@description('Optional. Enable hardware integrity monitoring for the validation VM.')
param integrityMonitoring bool = true

@description('Optional. Complete name override for a new encryption Key Vault; empty generates a name. Ignored when encryptionKeyVaultResourceId is supplied. Separate from the credentials vault.')
@maxLength(24)
param keyVaultName string = ''

@description('Required. Existing credentials Key Vault ID containing LocalAdminUsername and LocalAdminPassword secrets. Enable template deployment and authorize the deployment principal.')
@minLength(1)
param keyVaultResourceId string

@description('Optional. Azure region for new resources and, when created, the resource group. Does not change an adopted group location.')
param location string = deployment().location

@description('Optional. Existing workspace ID. Nonempty enables Application Insights and FunctionAppLogs diagnostics.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Complete validation VM NIC name override; empty uses <virtualMachineName>-nic.')
@maxLength(80)
param networkInterfaceName string = ''

@description('Optional. Existing Azure Monitor Private Link Scope ID. Without it, enabled Insights uses public ingestion and query endpoints.')
param privateLinkScopeResourceId string = ''

@description('Required. Available static IPv4 address in the validation VM subnet.')
@minLength(7)
param privateIPAddress string

@description('Optional. Create/manage the resource group, preserving the legacy default. False adopts an existing group without changing its location or tags.')
param createResourceGroup bool = true

@description('Required. Complete resource group name. Set createResourceGroup false to use an existing group without managing its metadata.')
@minLength(1)
@maxLength(90)
param resourceGroupName string

@description('Required. Timer schedule in six-field Functions NCRONTAB format or a supported app-setting reference.')
@minLength(11)
param schedule string = '0 0 21 * * *'

@description('Optional. Enable secure boot for the validation VM.')
param secureBoot bool = true

@description('Optional. Security type for the validation VM.')
@allowed([
  'TrustedLaunch'
  'ConfidentialVM'
  'Standard'
])
param securityType string = 'TrustedLaunch'

@description('Optional. Complete runtime Storage name override; empty generates a globally unique name with shared Storage compaction.')
@maxLength(24)
param storageAccountName string = ''

@description('Required. Existing validation VM subnet. Does not select private endpoint placement or add service-endpoint firewall rules.')
@minLength(1)
param virtualMachineSubnetResourceId string

@description('Optional. Tags applied to all resources that support tags.')
param tags object = {}

@description('Optional. Complete VM Template Spec name override; empty generates a name.')
@maxLength(90)
param templateSpecName string = ''

@description('Optional. Time zone for the timer schedule in the Function App.')
@allowed([
  'Central Standard Time'
  'Eastern Standard Time'
  'Mountain Standard Time'
  'Pacific Standard Time'
  'UTC'
])
param timeZone string = 'UTC'

@description('Optional. Complete storage encryption identity name override; empty generates a name. The Function runtime uses system-assigned identity.')
@maxLength(128)
param userAssignedIdentityName string = ''

@description('Optional. Customizations applied to the validation VM.')
param virtualMachineCustomizations artifactCustomizationType[] = []

@description('Required. The name for the validation VM.')
@minLength(1)
@maxLength(15)
param virtualMachineName string

@description('Required. The size of the virtual machine supported by the selected image and region.')
param virtualMachineSize string

@description('Optional. Enable vTPM for the validation VM.')
param vTpm bool = true

var reuseEncryptionKeyVault = !empty(trim(encryptionKeyVaultResourceId))
var applicationIdentifier = '${empty(identifier) ? resourceGroupName : identifier}-imgv'
var effectiveNamingConvention = !empty(namingResourceTypeCodes) ? union(namingConvention, { resourceTypeCodes: namingResourceTypeCodes }) : namingConvention
var namingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: resourceGroupName
  location: location
  cloud: environment().name
}
var naming = functionAppNames(effectiveNamingConvention, applicationIdentifier, namingContext, {
  functionAppName: functionAppName
  storageAccountName: storageAccountName
  storageEncryptionIdentityName: userAssignedIdentityName
})
var resolvedNames = {
  functionAppName: empty(functionAppName) ? naming.functionAppName : functionAppName
  storageAccountName: empty(storageAccountName) ? naming.storageAccountName : storageAccountName
  applicationInsightsName: empty(applicationInsightsName) ? naming.applicationInsightsName : applicationInsightsName
  storageEncryptionIdentityName: empty(userAssignedIdentityName) ? naming.storageEncryptionIdentityName : userAssignedIdentityName
  appServicePlanName: !empty(appServicePlanResourceId) ? last(split(appServicePlanResourceId, '/')) : !empty(appServicePlanName) ? appServicePlanName : resourceNameForType(effectiveNamingConvention, 'Microsoft.Web/serverfarms', 'imgv', namingContext)
  keyVaultName: reuseEncryptionKeyVault ? last(split(trim(encryptionKeyVaultResourceId), '/')) : !empty(keyVaultName) ? keyVaultName : resourceNameForType(effectiveNamingConvention, 'Microsoft.KeyVault/vaults', 'imgv', namingContext)
  templateSpecName: !empty(templateSpecName) ? templateSpecName : resourceNameForType(effectiveNamingConvention, 'Microsoft.Resources/templateSpecs', applicationIdentifier, namingContext)
  diskName: !empty(diskName) ? diskName : '${virtualMachineName}-osdisk'
  networkInterfaceName: !empty(networkInterfaceName) ? networkInterfaceName : '${virtualMachineName}-nic'
}
// Complete legacy app/storage names retain their existing private endpoint names on redeployment.
var privateEndpointNaming = !empty(functionAppName) && !empty(storageAccountName) ? {
  endpoint: 'pe-RESOURCE-SUBRESOURCE'
  nic: 'nic-pe-RESOURCE-SUBRESOURCE'
} : {
  endpoint: naming.privateEndpointNameConv
  nic: naming.privateEndpointNICNameConv
}

var resolvedNetworking = resolveFunctionAppNetworking(functionAppNetworkingConfig)
var resolvedKeyVaultNetworking = resolvePaasNetworking({
  keyVault: reuseEncryptionKeyVault ? { publicNetworkAccess: 'Disabled', privateEndpoint: false } : keyVaultNetworkingConfig
}, false, !reuseEncryptionKeyVault, false).keyVault
var storagePublicNetworkAccess = resolvedNetworking.storage.publicNetworkAccess == 'Disabled' && !resolvedNetworking.storage.privateEndpoint
  ? fail('Runtime Storage with public access Disabled requires storage private endpoints.')
  : resolvedNetworking.storage.publicNetworkAccess
var storageServiceEndpointSubnetResourceIds = storagePublicNetworkAccess == 'EnabledWithRestrictions' && !resolvedNetworking.storage.privateEndpoint && !empty(trim(functionAppDelegatedSubnetResourceId)) && !contains(serviceEndpointSubnetIds(resolvedNetworking.storage.serviceEndpointSubnetResourceIds), toLower(trim(functionAppDelegatedSubnetResourceId)))
  ? fail('functionAppNetworkingConfig.storage.serviceEndpointSubnetResourceIds must include functionAppDelegatedSubnetResourceId when restricted runtime Storage has no private endpoint. Enable a compatible Storage service endpoint on that subnet before deployment.')
  : resolvedNetworking.storage.serviceEndpointSubnetResourceIds
var functionAppServiceEndpointSubnetResourceIds = resolvedNetworking.functionApp.privateEndpoint && resolvedNetworking.functionApp.publicNetworkAccess == 'EnabledWithRestrictions' && !empty(resolvedNetworking.functionApp.serviceEndpointSubnetResourceIds)
  ? fail('Function App Microsoft.Web service-endpoint access restrictions cannot be combined with a Function App private endpoint.')
  : resolvedNetworking.functionApp.serviceEndpointSubnetResourceIds
var storagePrivateEndpointSubnetResourceId = requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?storage ?? '', resolvedNetworking.storage.privateEndpoint || resolvedKeyVaultNetworking.privateEndpoint, 'storage')
var functionAppPrivateEndpointSubnetResourceId = requirePrivateEndpointSubnet(privateEndpointSubnetResourceIds.?functionApp ?? '', resolvedNetworking.functionApp.privateEndpoint, 'functionApp')
var integrationSubnetId = (resolvedNetworking.storage.privateEndpoint || (storagePublicNetworkAccess == 'EnabledWithRestrictions' && !empty(storageServiceEndpointSubnetResourceIds))) && empty(trim(functionAppDelegatedSubnetResourceId))
  ? fail('functionAppDelegatedSubnetResourceId is required to reach private or subnet-restricted runtime Storage. Private endpoint placement does not configure outbound VNet integration.')
  : !empty(trim(functionAppDelegatedSubnetResourceId)) && contains(map([storagePrivateEndpointSubnetResourceId, functionAppPrivateEndpointSubnetResourceId], id => toLower(trim(id))), toLower(trim(functionAppDelegatedSubnetResourceId)))
    ? fail('Function outbound integration must use a separate delegated subnet from all selected private endpoints.')
    : functionAppDelegatedSubnetResourceId
var blobDnsZoneId = resolvedNetworking.storage.privateEndpoint ? privateDnsZoneResourceIds.?blob ?? '' : ''
var appDnsZoneId = resolvedNetworking.functionApp.privateEndpoint ? privateDnsZoneResourceIds.?websites ?? '' : ''
var vaultDnsZoneId = resolvedKeyVaultNetworking.privateEndpoint ? privateDnsZoneResourceIds.?vault ?? '' : ''
var keyVaultSubnetIds = serviceEndpointSubnetIds(resolvedKeyVaultNetworking.serviceEndpointSubnetResourceIds)
var keyVaultPermittedIPs = filter(resolvedKeyVaultNetworking.permittedIPs, ip => !empty(trim(ip)))
var keyVaultNetworkAccess = resolveNetworkAccess(resolvedKeyVaultNetworking.publicNetworkAccess, resolvedKeyVaultNetworking.privateEndpoint, !empty(keyVaultPermittedIPs) || !empty(keyVaultSubnetIds))
var keyVaultNetworkAcls = {
  bypass: 'AzureServices'
  defaultAction: keyVaultNetworkAccess.defaultAction
  ipRules: map(keyVaultPermittedIPs, ip => { value: trim(ip) })
  virtualNetworkRules: map(keyVaultSubnetIds, id => { id: id, ignoreMissingVnetServiceEndpoint: false })
}
var integrityMonitoringValidation = integrityMonitoring && (!secureBoot || !vTpm) && securityType != 'Standard'
  ? fail('Integrity monitoring requires Secure Boot and vTPM to be enabled.')
  : integrityMonitoring

resource rg 'Microsoft.Resources/resourceGroups@2021-04-01' = if (createResourceGroup) {
  name: resourceGroupName
  location: location
  tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
}

resource roleDefinition_keyVaultDeployAction 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'KeyVaultDeployAction')
  properties: {
    roleName: 'KeyVaultDeployAction_${subscription().subscriptionId}'
    description: 'Allows a principal to get but not view Key Vault secrets for an ARM template deployment.'
    assignableScopes: union([
      subscription().id
    ], [
      '/subscriptions/${split(keyVaultResourceId, '/')[2]}'
    ])
    permissions: [
      {
        actions: [
          'Microsoft.KeyVault/vaults/deploy/action'
        ]
      }
    ]
  }
}

resource roleDefinition_subnetJoinAction 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'SubnetJoinAction')
  properties: {
    roleName: 'SubnetJoinAction_${subscription().subscriptionId}'
    description: 'Allows a principal to join subnets for an ARM template deployment.'
    assignableScopes: union([
      subscription().id
    ], [
      '/subscriptions/${split(virtualMachineSubnetResourceId, '/')[2]}'
    ])
    permissions: [
      {
        actions: [
          'Microsoft.Network/virtualNetworks/subnets/join/action'
        ]
      }
    ]
  }
}

module networkInterface '../../shared/modules/resourceModules/network/networkInterfaces/deploy.bicep' = {
  scope: rg
  params: {
    enableAcceleratedNetworking: acceleratedNetworking
    location: location
    name: resolvedNames.networkInterfaceName
    subnetResourceId: virtualMachineSubnetResourceId
    privateIPAddress: privateIPAddress
    privateIPAllocationMethod: 'Static'
    tags: tags[?'Microsoft.Network/networkInterfaces'] ?? {}
  }
}

// module diskAccess '../../shared/modules/resourceModules/compute/diskAccesses/deploy.bicep' = if (diskNetworkAccess == 'AllowPrivate') {
//   scope: rg
//   params: {
//     name: diskAccessName
//     location: location
//     tags: tags[?'Microsoft.Compute/diskAccesses'] ?? {}
//   }
// }

// module diskAccessPrivateEndpoint '../../shared/modules/resourceModules/network/privateEndpoints/deploy.bicep' = if (diskNetworkAccess == 'AllowPrivate') {
//   scope: rg
//   params: {
//     groupId: 'disks'
//     location: location
//     name: 'pe-${diskAccessName}'
//     privateDNSZoneIds: [
//       blobDnsZoneId
//     ]
//     privateLinkServiceId: diskAccess!.outputs.resourceId
//     subnetResourceId: virtualMachineSubnetResourceId
//     tags: tags[?'Microsoft.Network/privateEndpoints'] ?? {}
//   }
// }

module templateSpec '../../shared/modules/resourceModules/resources/templateSpecs/deploy.bicep' = {
  scope: rg
  params: {
    description: 'Deploys a virtual machine to validate a new image version.'
    displayName: take('Image Validation for ${split(imageVersionResourceId, '/')[10]}', 64)
    location: location
    mainTemplate: loadJsonContent('modules/validationVirtualMachine.json')
    name: resolvedNames.templateSpecName
    tags: tags[?'Microsoft.Resources/templateSpecs'] ?? {}
  }
}

// Reuse owns only solution keys and their role assignments, never the existing vault or its network.
module keyVault '../../shared/modules/resourceModules/keyVault/vaults/deploy.bicep' = if (!reuseEncryptionKeyVault) {
  scope: rg
  params: {
    location: location
    name: resolvedNames.keyVaultName
    networkAcls: keyVaultNetworkAcls
    publicNetworkAccess: keyVaultNetworkAccess.publicNetworkAccess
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
    subnetResourceId: storagePrivateEndpointSubnetResourceId
    tags: tags[?'Microsoft.Network/privateEndpoints'] ?? {}
  }
}

module keys '../../shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep' = {
  scope: rg
  params: {
    keyVaultResourceId: resolvedEncryptionKeyVaultResourceId
    keyManagementType: 'CustomerManagedHSM'
    keyNames: union(
      [resolvedNames.storageAccountName],
      empty(diskEncryptionSetName)
        ? []
        : [
            diskEncryptionSetName
          ]
    )
    identityName: resolvedNames.storageEncryptionIdentityName
    location: location
    tags: tags
  }
}

module diskEncryptionSet '../../shared/modules/resourceModules/compute/diskEncryptionSets/deploy.bicep' = if (!empty(diskEncryptionSetName)) {
  scope: rg
  params: {
    encryptionType: diskEncryptionType
    keyName: diskEncryptionSetName
    keyVaultResourceId: resolvedEncryptionKeyVaultResourceId
    location: location
    name: diskEncryptionSetName
    tags: tags[?'Microsoft.Compute/diskEncryptionSets'] ?? {}
  }
  dependsOn: [
    keys
  ]
}

module keyVaultKeysRoleAssignment '../../shared/modules/resourceModules/keyVault/vaults/keys/roleAssignment.bicep' = if (!empty(diskEncryptionSetName)) {
  scope: resourceGroup(reuseEncryptionKeyVault ? split(trim(encryptionKeyVaultResourceId), '/')[2] : subscription().subscriptionId, reuseEncryptionKeyVault ? split(trim(encryptionKeyVaultResourceId), '/')[4] : resourceGroupName)
  params: {
    assignments: [
      {
        principalId: diskEncryptionSet!.outputs.principalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: 'e147488a-f6f5-4113-8e2d-b22465e65bf6' // Key Vault Crypto Service Encryption User
      }
    ]
    keyVaultName: resolvedNames.keyVaultName
    keyName: diskEncryptionSetName
  }
}

module serverFarm '../../shared/modules/resourceModules/web/serverfarms/deploy.bicep' = if (empty(appServicePlanResourceId)) {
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
    functionAppAppSettings: concat([
      {
        name: 'acceleratedNetworking'
        value: string(acceleratedNetworking)
      }
      {
        name: 'artifactsContainerUri'
        value: artifactsContainerUri
      }
      {
        name: 'artifactsUserAssignedIdentityResourceId'
        value: artifactsUserAssignedIdentityResourceId
      }
      {
        name: 'AzureFunctionsJobHost__functionTimeout'
        value: '01:30:00'
      }
      {
        name: 'bootDiagnostics'
        value: string(bootDiagnostics)
      }
      {
        name: 'diskAccessResourceId'
        value: '' //diskNetworkAccess == 'AllowPrivate' ? diskAccess!.outputs.resourceId : ''
      }
      {
        name: 'diskControllerType'
        value: diskControllerType
      }
      {
        name: 'diskEncryptionSetResourceId'
        value: empty(diskEncryptionSetName) ? '' : diskEncryptionSet!.outputs.resourceId
      }
      {
        name: 'diskName'
        value: resolvedNames.diskName
      }
      {
        name: 'diskNetworkAccess'
        value: 'AllowAll' //diskNetworkAccess
      }
      {
        name: 'encryptionAtHost'
        value: string(encryptionAtHost)
      }
      {
        name: 'imageVersionResourceId'
        value: imageVersionResourceId
      }
      {
        name: 'integrityMonitoring'
        value: string(integrityMonitoringValidation)
      }
      {
        name: 'keyVaultResourceId'
        value: keyVaultResourceId
      }
      {
        name: 'licenseType'
        value: imageLicenseType
      }
      {
        name: 'location'
        value: location
      }
      {
        name: 'networkInterfaceName'
        value: resolvedNames.networkInterfaceName
      }
      {
        name: 'privateIPAddress'
        value: privateIPAddress
      }
      {
        name: 'resourceGroupName'
        value: resourceGroupName
      }
      {
        name: 'secureBoot'
        value: string(secureBoot)
      }
      {
        name: 'securityType'
        value: securityType
      }
      {
        name: 'subnetResourceId'
        value: virtualMachineSubnetResourceId
      }
      {
        name: 'subscriptionId'
        value: subscription().subscriptionId
      }
      {
        name: 'tags'
        value: string(tags[?'Microsoft.Compute/virtualMachines'] ?? {})
      }
      {
        name: 'templateSpecResourceId'
        value: templateSpec.outputs.versionResourceId
      }
      {
        name: 'virtualMachineName'
        value: virtualMachineName
      }
      {
        name: 'virtualMachineSize'
        value: virtualMachineSize
      }
      {
        name: 'vmCustomizations'
        value: string(virtualMachineCustomizations)
      }
      {
        name: 'vTpm'
        value: string(vTpm)
      }
      {
        name: 'WEBSITE_TIME_ZONE'
        value: timeZone
      }
    ])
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
    privateEndpointNameConv: privateEndpointNaming.endpoint
    privateEndpointNICNameConv: privateEndpointNaming.nic
    storagePrivateEndpointSubnetResourceId: resolvedNetworking.storage.privateEndpoint ? storagePrivateEndpointSubnetResourceId : ''
    functionAppPrivateEndpointSubnetResourceId: functionAppPrivateEndpointSubnetResourceId
    privateLinkScopeResourceId: privateLinkScopeResourceId
    serverFarmId: empty(appServicePlanResourceId) ? serverFarm!.outputs.hostingPlanId : appServicePlanResourceId
    storageAccountName: resolvedNames.storageAccountName
    storageEncryptionIdentityName: resolvedNames.storageEncryptionIdentityName
    tags: tags
  }
  dependsOn: [
    keys
  ]
}

// Role assignment gives the Virtual Machine Contributor role to the function app to manage the validation virtual machine resources
module resourceGroupRoleAssignment '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = {
  scope: rg
  params: {
    principalId: functionApp.outputs.functionAppPrincipalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: '9980e02c-c2be-4d73-94e8-173b1dc7cf3c' // Virtual Machine Contributor
  }
}

// Role assignment gives the subnet join action to the function app to allow the addition of network interfaces to the virtual network (least privilege access)
module virtualNetworkRoleAssignment '../../shared/modules/resourceModules/network/virtualNetworks/roleAssignment.bicep' = {
  scope: resourceGroup(split(virtualMachineSubnetResourceId, '/')[2], split(virtualMachineSubnetResourceId, '/')[4])
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: roleDefinition_subnetJoinAction.id
      }
    ]
    virtualNetworkName: split(virtualMachineSubnetResourceId, '/')[8]
  }
}

// Role assignment gives the key vault deploy action to the function app to allow access to the key vault secrets for deployment (least privilege access)
module keyVaultRoleAssignment '../../shared/modules/resourceModules/keyVault/vaults/roleAssignment.bicep' = {
  scope: resourceGroup(split(keyVaultResourceId, '/')[2], split(keyVaultResourceId, '/')[4])
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: roleDefinition_keyVaultDeployAction.id
      }
    ]
    keyVaultName: last(split(keyVaultResourceId, '/'))
  }
}

// Role assignment gives the Reader role to the function app to allow the assignment of the disk encryption set to the validation virtual machine (least privilege access)
module diskEncryptionSetRoleAssignment '../../shared/modules/resourceModules/compute/diskEncryptionSets/roleAssignment.bicep' = if (!empty(diskEncryptionSetName)) {
  scope: rg
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: 'acdd72a7-3385-48ef-bd42-f606fba81ae7' // Reader
      }
    ]
    diskEncryptionSetName: split(diskEncryptionSet!.outputs.resourceId, '/')[8]
  }
}

// Role assignment gives the Reader role to the function app to allow the deployment of the compute gallery image (least privilege access)
module galleryRoleAssignment '../../shared/modules/resourceModules/compute/galleries/roleAssignment.bicep' = {
  scope: resourceGroup(split(imageVersionResourceId, '/')[2], split(imageVersionResourceId, '/')[4])
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: 'acdd72a7-3385-48ef-bd42-f606fba81ae7' // Reader
      }
    ]
    galleryName: split(imageVersionResourceId, '/')[8]
  }
}

// Role assignment gives the Template Spec Reader role to the function app to allow the deployment of the template spec (least privilege access)
module templateSpecRoleAssignment '../../shared/modules/resourceModules/resources/templateSpecs/roleAssignment.bicep' = {
  scope: rg
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: '392ae280-861d-42bd-9ea5-08ee6d83b80e' // Template Spec Reader
      }
    ]
    templateSpecName: templateSpec.outputs.name
  }
}

// Role assignment gives the Managed Identity Operator role to the function app to allow the assignment of the managed identity to the validation virtual machine (least privilege access)
module identityRoleAssignment '../../shared/modules/resourceModules/managedIdentity/userAssignedIdentities/roleAssignment.bicep' = if (!empty(artifactsUserAssignedIdentityResourceId)) {
  scope: resourceGroup(split(artifactsUserAssignedIdentityResourceId, '/')[2], split(artifactsUserAssignedIdentityResourceId, '/')[4])
  params: {
    assignments: [
      {
        principalId: functionApp.outputs.functionAppPrincipalId
        principalType: 'ServicePrincipal'
        roleDefinitionId: 'f1a07417-d97a-45cb-824c-7a7467783830' // Managed Identity Operator
      }
    ]
    identityName: split(artifactsUserAssignedIdentityResourceId, '/')[8]
  }
}

module function '../../shared/modules/resourceModules/web/sites/functions/deploy.bicep' = {
  scope: rg
  params: {
    files: {
      'requirements.psd1': loadTextContent('./scripts/requirements.psd1')
      'run.ps1': loadTextContent('./scripts/run.ps1')
      '../profile.ps1': loadTextContent('./scripts/profile.ps1')
    }

    functionAppName: functionApp.outputs.functionAppName
    functionName: 'ImageValidation'
    schedule: schedule
  }
}

@description('Resolved resource names, including explicit overrides. Changing names does not migrate existing resources.')
output generatedNames object = union(resolvedNames, {
  resourceGroupName: resourceGroupName
  virtualMachineName: virtualMachineName
})
