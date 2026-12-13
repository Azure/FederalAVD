metadata name = 'Shared Key Vault orchestration'
metadata description = 'Composes a Premium Key Vault for credentials and encryption.'

// Deploys one Premium vault for credentials and encryption, with optional credential
// secrets, diagnostics, firewall allowances, and a private endpoint.

targetScope = 'subscription'
import { servicePublicNetworkAccessMode, resolveNetworkAccess, serviceEndpointSubnetIds } from '../networking/functions.bicep'

@export()
@description('Resolves one new vault deployment from missing credentials and required encryption roles. Existing vaults remain owner-managed.')
func resolveKeyVaultDeployment(deployKeyVault bool, credentialsKeyVaultResourceId string, encryptionKeyVaultResourceId string, encryptionRequired bool) {
  createKeyVault: bool
  requireCmkProtection: bool
} => {
  createKeyVault: (deployKeyVault && empty(credentialsKeyVaultResourceId)) || (encryptionRequired && empty(encryptionKeyVaultResourceId))
  requireCmkProtection: encryptionRequired && empty(encryptionKeyVaultResourceId)
}

@export()
@description('Selects an explicit existing vault ID first, otherwise the newly created combined vault ID; empty IDs remain empty.')
func selectKeyVaultResourceId(existingKeyVaultResourceId string, createdKeyVaultResourceId string) string =>
  !empty(existingKeyVaultResourceId) ? existingKeyVaultResourceId : createdKeyVaultResourceId

@description('Required. Name of the existing target resource group in the deployment subscription.')
param resourceGroupName string
@description('Required. Azure region for the vault, independent of resource group metadata location. Private endpoints use their subnet virtual network region.')
param location string
@description('Optional. Resource ID of an existing Key Vault private DNS zone; empty omits the private endpoint DNS zone group.')
param vaultPrivateDnsZoneResourceId string = ''
@description('Optional. Whether to create one Premium AVD vault and store any supplied nonempty credential secrets.')
param createKeyVault bool = true
@description('Required. Name of the combined Premium AVD vault.')
param keyVaultName string
@secure()
@description('Optional. Domain account password to store as a credential secret; empty skips this secret.')
param domainJoinUserPassword string = ''
@secure()
@description('Optional. Domain account UPN to store as a credential secret; empty skips this secret.')
param domainJoinUserPrincipalName string = ''
@description('Optional. Whether to enable soft delete on the new vault. CMK use always enables it.')
param keyVaultEnableSoftDelete bool = true
@description('Optional. Whether to enable purge protection on the new vault. CMK use always enables it.')
param keyVaultEnablePurgeProtection bool = true
@description('Optional. Soft-delete retention interval in days for the new vault.')
@minValue(7)
@maxValue(90)
param keyVaultRetentionInDays int = 90
@description('Optional. Whether the new vault requires mandatory soft delete and purge protection for customer-managed encryption.')
param requireCmkProtection bool = false

@description('Optional. Resource ID of an existing Log Analytics workspace; empty omits optional diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''
@description('Optional. Whether to create Key Vault private endpoints. Public access is controlled separately by keyVaultPublicNetworkAccess.')
param keyVaultPrivateEndpoint bool = false
@description('Optional. Resource ID of the existing subnet for private endpoints; required when endpoint creation is selected.')
param keyVaultPrivateEndpointSubnetResourceId string = ''
@description('Optional. Private endpoint name pattern using RESOURCE, SUBRESOURCE, and VNETID substitution tokens.')
param privateEndpointNameConv string = ''
@description('Optional. Private endpoint NIC name pattern using RESOURCE, SUBRESOURCE, and VNETID substitution tokens.')
param privateEndpointNICNameConv string = ''
@description('Optional. Key-value pairs to apply as tags to the Azure resources.')
param tags object = {}
@secure()
@description('Optional. Local administrator password to store as a credential secret; empty skips this secret.')
param virtualMachineAdminPassword string = ''
@secure()
@description('Optional. Local administrator account name to store as a credential secret; empty skips this secret.')
param virtualMachineAdminUserName string = ''

@description('Optional. Array of permitted IP addresses or CIDR blocks allowed through the new vault firewall.')
param keyVaultPermittedIPs array = []

@description('Optional. Allowed subnet IDs for the new vault with existing Microsoft.KeyVault service endpoints. Does not modify subnets.')
param keyVaultServiceEndpointSubnetResourceIds string[] = []

@description('Optional. Public-access policy for the new vault. IP/subnet rules and AzureServices bypass are retained in all modes.')
param keyVaultPublicNetworkAccess servicePublicNetworkAccessMode = 'Disabled'

var privateEndpointVnetName = !empty(keyVaultPrivateEndpointSubnetResourceId) && keyVaultPrivateEndpoint
  ? split(keyVaultPrivateEndpointSubnetResourceId, '/')[8]
  : ''
import { privateEndpointName } from '../naming/internal.bicep'

var secretList = union(
  !empty(domainJoinUserPassword) ? [{ name: 'DomainJoinUserPassword', value: domainJoinUserPassword }] : [],
  !empty(domainJoinUserPrincipalName)
    ? [{ name: 'DomainJoinUserPrincipalName', value: domainJoinUserPrincipalName }]
    : [],
  !empty(virtualMachineAdminPassword)
    ? [{ name: 'VirtualMachineAdminPassword', value: virtualMachineAdminPassword }]
    : [],
  !empty(virtualMachineAdminUserName)
    ? [{ name: 'VirtualMachineAdminUserName', value: virtualMachineAdminUserName }]
    : []
)

var deployKeyVaultPrivateEndpoint = createKeyVault && keyVaultPrivateEndpoint && !empty(keyVaultPrivateEndpointSubnetResourceId)

resource privateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if (deployKeyVaultPrivateEndpoint) {
  name: split(keyVaultPrivateEndpointSubnetResourceId, '/')[8]
  scope: resourceGroup(
    split(keyVaultPrivateEndpointSubnetResourceId, '/')[2],
    split(keyVaultPrivateEndpointSubnetResourceId, '/')[4]
  )
}

// AzureServices bypass supports template deployment and encryption integrations. It remains
// configured even with public access disabled; Disabled is not a private-only guarantee for trusted services.
var effectivePermittedIPs = filter(keyVaultPermittedIPs, ip => !empty(trim(ip)))
var keyVaultSubnetIds = serviceEndpointSubnetIds(keyVaultServiceEndpointSubnetResourceIds)
var networkAccess = resolveNetworkAccess(keyVaultPublicNetworkAccess, keyVaultPrivateEndpoint, !empty(effectivePermittedIPs) || !empty(keyVaultSubnetIds))

var ipRules = [for ip in effectivePermittedIPs: { value: ip, action: 'Allow' }]
var keyVaultVnetRules = [for id in keyVaultSubnetIds: { id: id, ignoreMissingVnetServiceEndpoint: false }]

var keyVaultNetworkAcls = {
  bypass: 'AzureServices'
  defaultAction: networkAccess.defaultAction
  ipRules: ipRules
  virtualNetworkRules: keyVaultVnetRules
}


module keyVault '../../resourceModules/keyVault/vaults/deploy.bicep' = if (createKeyVault) {
  scope: resourceGroup(resourceGroupName)
  params: {
    name: keyVaultName
    location: location
    tags: tags[?'Microsoft.KeyVault/vaults'] ?? {}
    sku: 'premium'
    enableSoftDelete: requireCmkProtection || keyVaultEnableSoftDelete
    softDeleteRetentionInDays: keyVaultRetentionInDays
    enablePurgeProtection: requireCmkProtection || keyVaultEnablePurgeProtection
    enabledForTemplateDeployment: true
    enabledForDiskEncryption: true
    diagnosticSettings: !empty(logAnalyticsWorkspaceResourceId)
      ? { workspaceId: logAnalyticsWorkspaceResourceId }
      : null
    networkAcls: keyVaultNetworkAcls
    publicNetworkAccess: networkAccess.publicNetworkAccess
  }
}

module keyVaultPrivateEndpointDeployment '../../resourceModules/network/privateEndpoints/deploy.bicep' = if (deployKeyVaultPrivateEndpoint) {
  scope: resourceGroup(resourceGroupName)
  params: {
    name: privateEndpointName(privateEndpointNameConv, keyVaultName, 'vault', privateEndpointVnetName)
    customNetworkInterfaceName: privateEndpointName(privateEndpointNICNameConv, keyVaultName, 'vault', privateEndpointVnetName)
    tags: tags[?'Microsoft.Network/privateEndpoints'] ?? {}
    location: privateEndpointVirtualNetwork!.location
    subnetResourceId: keyVaultPrivateEndpointSubnetResourceId
    privateLinkServiceId: keyVault!.outputs.resourceId
    groupId: 'vault'
    privateDNSZoneIds: !empty(vaultPrivateDnsZoneResourceId) ? [vaultPrivateDnsZoneResourceId] : []
  }
}

module secrets '../../resourceModules/keyVault/vaults/secrets/deploy.bicep' = [
  for secret in secretList: if (createKeyVault) {
    scope: resourceGroup(resourceGroupName)
    params: {
      keyVaultName: keyVaultName
      name: secret.name
      value: secret.value
    }
    dependsOn: [keyVault]
  }
]

@description('Created combined vault resource ID, or an empty string when creation is disabled.')
output keyVaultResourceId string = createKeyVault ? keyVault!.outputs.resourceId : ''

@description('Created combined vault URI, or an empty string when creation is disabled.')
output keyVaultUri string = createKeyVault ? keyVault!.outputs.uri : ''
