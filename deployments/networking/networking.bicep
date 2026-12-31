targetScope = 'subscription'
import { namingConventionConfig } from '../shared/modules/orchestration/naming/naming.bicep'
import { regionAbbreviation, resourceName } from '../shared/modules/orchestration/naming/internal.bicep'

// Deploys the core networking infrastructure for Azure Virtual Desktop: Virtual Network, subnets,
// Network Security Groups, route tables, and optional Azure Firewall or NVA routing configuration.

@description('The region to deploy the network resources to.')
param location string = deployment().location

@description('Determines whether or not to deploy the virtual network.')
param deployVnet bool = false

@description('Determines whether or not to deploy the resource group for the virtual network.')
param deployVnetResourceGroup bool = false

@description('Conditional. The name of the resource group to deploy the virtual network to. Required when "deployVnet" is "true".')
param vnetResourceGroupName string = ''

@description('Conditional. The name of the virtual network. Required when "deployVnet" is "true".')
param vnetName string = ''

@description('Conditional. The address prefixes for the virtual network. Required when "deployVnet" is "true".')
param vnetAddressPrefixes array = []

@description('Optional. The subnets to create within the virtual network. Each item must include "name", "addressPrefix", and "purpose" (hosts | privateEndpoints | functionApp).')
param subnets array = []

@description('Optional. The routing method for virtual network subnets. Use default for existing or propagated routes without a managed NAT gateway or route table.')
@allowed([
  'default'
  'nva'
  'nat'
])
param defaultRouting string = 'nat'

@description('Optional. When using NVA routing, determines if AVD service bypass routes should be added to the route table. These routes allow AVD service traffic to bypass the NVA.')
param includeAvdBypassRoutes bool = false

@description('Optional. Enables RDP Shortpath for managed networks (ExpressRoute or VPN). Adds an NSG rule allowing inbound UDP 3390 from VirtualNetwork.')
param rdpShortpathManagedNetworks bool = false

@description('Optional. Enables public-network RDP Shortpath using STUN/ICE. Creates a NAT Gateway for nat routing, or for NVA routing when AVD bypass routes or public Shortpath are enabled. Adds no inbound UDP 3390 rule; that rule is managed-network only.')
param rdpShortpathPublicNetworks bool = false

@description('Optional. Shared naming convention for generated network resource names. Explicit resource group, VNet and subnet names remain unchanged.')
param namingConvention namingConventionConfig = {
  components: ['resourceType', 'workload', 'purpose', 'location']
  delimiter: '-'
  workload: 'avd'
}

@description('Conditional. The IP Address the network virtual appliance. Required when "defaultRouting" is "nva".')
param nvaIPAddress string = ''

@description('Optional. The custom DNS servers to use for the virtual network.')
param customDNSServers array = []

@description('Optional. Determines if DDoS network protection should be deployed.')
param deployDDoSNetworkProtection bool = false

@description('Optional. The resource id of the hub virtual network to which the virtual network should be peered.')
param hubVnetResourceId string = ''

@description('Optional. Determines if a virtual network gateway is present on the hub virtual network.')
param virtualNetworkGatewayOnHub bool = false

@description('Optional. The resource Id of an existing log analytics workspace to which to send nsg diagnostic logs.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. The subscription id of the subscription to where the private DNS zones should be deployed.')
param privateDNSZonesSubscriptionId string = subscription().subscriptionId

@description('Optional. Determines if the private DNS zones resource group should be deployed.')
param deployPrivateDNSZonesResourceGroup bool = false

@description('Conditional. The name of the private DNS zones resource group. Required when any of the private DNS Zones are deployed based on the "createZone" parameters.')
param privateDNSZonesResourceGroupName string = ''

@description('Optional. Determines if the Azure Backup private DNS zone should be created.')
param createAzureBackupZone bool = false

@description('Optional. The Air-Gapped Cloud Recovery Services RegionCode.')
param azureRecoveryServicesGeoCode string = ''

@description('Optional. The Resource Id of the existing Azure Backup Private DNS Zone.')
param backupPrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the Azure Blob Storage private DNS zone should be created.')
param createAzureBlobZone bool = false

@description('Optional. The Resource Id of the existing Azure Blob Storage Private DNS Zone.')
param blobPrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the Azure Files Storage private DNS zone should be created.')
param createAzureFilesZone bool = false

@description('Optional. The Resource Id of the existing Azure Files Storage Private DNS Zone.')
param filePrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the Azure Queue Storage private DNS zone should be created.')
param createAzureQueueZone bool = false

@description('Optional. The Resource Id of the existing Azure Queue Storage Private DNS Zone.')
param queuePrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the Azure Table Storage private DNS zone should be created.')
param createAzureTableZone bool = false

@description('Optional. The Resource Id of the existing Azure Table Storage Private DNS Zone.')
param tablePrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the Azure Key Vault private DNS zone should be created.')
param createAzureKeyVaultZone bool = false

@description('Optional. The Resource Id of the existing Azure Key Vault Private DNS Zone.')
param vaultPrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the AVD feed private DNS zone should be created.')
param createAvdFeedZone bool = false

@description('Optional. The Resource Id of the existing AVD Feed Private DNS Zone.')
param avdFeedZoneId string = ''

@description('Optional. Determines if the AVD global feed private DNS zone should be created.')
param createAvdGlobalFeedZone bool = false

@description('Optional. The Resource Id of the existing AVD Global Feed Private DNS Zone.')
param avdGlobalFeedZoneId string = ''

@description('Optional. Determines if the Azure Web App private DNS zone should be created.')
param createAzureWebAppZone bool = false

@description('Optional. The Resource Id of the existing Azure Web App Private DNS Zone.')
param websitesPrivateDnsZoneResourceId string = ''

@description('Optional. Determines if the private DNS zones should be linked to a new virtual network.')
param linkPrivateDnsZonesToNewVnet bool = false

@description('Conditional. The resource id of the virtual network to link the private DNS zones to. Required when "linkPrivateDnsZonesToNewVnet" is "false" and any of the private DNS Zones are deployed or resource Ids provided.')
param privateDnsZonesVnetId string = ''

@description('Optional. The tags by resource type to apply to the resources.')
param tags object = {}

var createPrivateDNSZones = createAzureBackupZone || createAzureBlobZone || createAzureFilesZone || createAzureQueueZone || createAzureTableZone || createAzureKeyVaultZone || createAvdFeedZone || createAvdGlobalFeedZone || createAzureWebAppZone

var cloud = toLower(environment().name)
var cloudSuffix = replace(replace(replace(environment().resourceManager, 'https://management.azure.', ''), 'https://management.', ''), '/', '')

var locations = startsWith(cloud, 'us') ? (loadJsonContent('../shared/data/locations.json')).other : (loadJsonContent('../shared/data/locations.json'))[environment().name]
var locationAbbreviation = !empty(namingConvention.?locationAbbreviation ?? '') ? (namingConvention.?locationAbbreviation ?? '') : regionAbbreviation(location, environment().name)
var recoveryServicesGeo = startsWith(cloud, 'us') ? azureRecoveryServicesGeoCode : locations[location].recoveryServicesGeo
var natGatewayName = resourceName(namingConvention, 'networkNatGateway', locationAbbreviation, '', '')
var publicIPName = resourceName(namingConvention, 'networkPublicIP', locationAbbreviation, '', '')
var routeTableName = resourceName(namingConvention, 'networkRouteTable', locationAbbreviation, '', '')
var nsgName = resourceName(namingConvention, 'networkSecurityGroup', locationAbbreviation, '', '')

var privateDnsZones_AzureVirtualDesktop = {
  AzureCloud: 'privatelink.wvd.microsoft.com'
  AzureUSGovernment: 'privatelink.wvd.azure.us'
}

var privateDnsZones_AzureVirtualDesktopGlobalFeed = {
  AzureCloud: 'privatelink-global.wvd.microsoft.com'
  AzureUSGovernment: 'privatelink-global.wvd.azure.us'
}

var privateDnsZoneSuffixes_AzureWebApps = {
  AzureCloud: 'net'
  AzureUSGovernment: 'us'
}

var privateDnsZoneSuffixes_Backup = {
  AzureCloud: 'com'
  AzureUSGovernment: 'us'
}

var backupPrivateDnsZone = createAzureBackupZone ? startsWith(cloud, 'us') ? 'privatelink.${recoveryServicesGeo}.backup.windowsazure.${cloudSuffix}' : 'privatelink.${recoveryServicesGeo}.backup.windowsazure.${privateDnsZoneSuffixes_Backup[environment().name]}' : ''
var blobPrivateDnsZone = createAzureBlobZone ? 'privatelink.blob.${environment().suffixes.storage}' : ''
var filePrivateDnsZone = createAzureFilesZone ? 'privatelink.file.${environment().suffixes.storage}' : ''
var queuePrivateDnsZone = createAzureQueueZone ? 'privatelink.queue.${environment().suffixes.storage}' : ''
var tablePrivateDnsZone = createAzureTableZone ? 'privatelink.table.${environment().suffixes.storage}' : ''
var vaultPrivateDnsZone = createAzureKeyVaultZone ? 'privatelink${replace(environment().suffixes.keyvaultDns, 'vault', 'vaultcore')}' : ''
var avdFeedPrivateDnsZone = createAvdFeedZone ? startsWith(cloud, 'us') ? 'privatelink.wvd.${cloudSuffix}' : privateDnsZones_AzureVirtualDesktop[environment().name] : ''
var avdGlobalFeedPrivateDnsZone = createAvdGlobalFeedZone ? startsWith(cloud, 'us') ? 'privatelink-global.wvd.${cloudSuffix}' : privateDnsZones_AzureVirtualDesktopGlobalFeed[environment().name] : ''
var websitesPrivateDnsZone = createAzureWebAppZone ? startsWith(cloud, 'us') ? 'privatelink.azurewebsites.${cloudSuffix}' : 'privatelink.azurewebsites.${privateDnsZoneSuffixes_AzureWebApps[environment().name]}' : ''

var privateDnsZones = [
  backupPrivateDnsZone
  blobPrivateDnsZone
  filePrivateDnsZone
  queuePrivateDnsZone
  tablePrivateDnsZone
  vaultPrivateDnsZone
  avdFeedPrivateDnsZone
  avdGlobalFeedPrivateDnsZone
  websitesPrivateDnsZone
]

var dedupedPrivateDnsZones = union(privateDnsZones, privateDnsZones)

var existingPrivateDnsZones = [
  backupPrivateDnsZoneResourceId
  blobPrivateDnsZoneResourceId
  filePrivateDnsZoneResourceId
  queuePrivateDnsZoneResourceId
  tablePrivateDnsZoneResourceId
  vaultPrivateDnsZoneResourceId
  avdFeedZoneId
  avdGlobalFeedZoneId
  websitesPrivateDnsZoneResourceId
]

var dedupedExistingPrivateDnsZones = union(existingPrivateDnsZones, existingPrivateDnsZones)

module vnetResources 'modules/vnet-sub-module.bicep' = if (deployVnet) {
  params: {
    customDNSServers: customDNSServers
    deployVnetResourceGroup: deployVnetResourceGroup
    defaultRouting: defaultRouting
    includeAvdBypassRoutes: includeAvdBypassRoutes
    rdpShortpathManagedNetworks: rdpShortpathManagedNetworks
    rdpShortpathPublicNetworks: rdpShortpathPublicNetworks
    deployDDoSNetworkProtection: deployDDoSNetworkProtection
    subnets: subnets
    hubVnetName: !empty(hubVnetResourceId) ? last(split(hubVnetResourceId, '/')) : ''
    hubVnetResourceGroup: !empty(hubVnetResourceId) ? split(hubVnetResourceId, '/')[4] : ''
    hubVnetSubscriptionId: !empty(hubVnetResourceId) ? split(hubVnetResourceId, '/')[2] : ''
    location: location
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    natGatewayName: natGatewayName
    nsgName: nsgName
    nvaIPAddress: !empty(nvaIPAddress) ? nvaIPAddress : ''
    publicIPName: publicIPName
    routeTableName: routeTableName
    tags: tags
    virtualNetworkGatewayOnHub: virtualNetworkGatewayOnHub
    vnetAddressPrefixes: vnetAddressPrefixes
    vnetName: vnetName
    vnetResourceGroupName: vnetResourceGroupName
  }
}

module privateDNSZonesResources 'modules/privateDNS-sub-module.bicep' = if (createPrivateDNSZones || linkPrivateDnsZonesToNewVnet || !empty(privateDnsZonesVnetId)) {
  scope: subscription(privateDNSZonesSubscriptionId)
  params: {
    createPrivateDNSZones: createPrivateDNSZones
    deployPrivateDNSZonesResourceGroup: deployPrivateDNSZonesResourceGroup
    existingPrivateDnsZoneIds: filter(dedupedExistingPrivateDnsZones, (zone) => !empty(zone))
    location: location
    privateDNSZonesResourceGroupName: privateDNSZonesResourceGroupName
    privateDnsZonesToCreate: filter(dedupedPrivateDnsZones, (zone) => !empty(zone))
    privateDnsZonesVnetId: !empty(privateDnsZonesVnetId)
      ? privateDnsZonesVnetId
      : (linkPrivateDnsZonesToNewVnet ? vnetResources!.outputs.vNetResourceId : '')
    tags: tags
  }
}

output vnetResourceId string = deployVnet ? vnetResources!.outputs.vNetResourceId : ''

@description('Names, purposes, and resource IDs of the subnets created in the new virtual network. Empty when deployVnet is false.')
output subnetResourceIds array = deployVnet ? vnetResources!.outputs.subnetResourceIds : []

@description('Effective private DNS zone resource IDs, whether zones were created by this deployment or supplied as existing resources.')
output privateDnsZoneResourceIds object = {
  backup: createAzureBackupZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${backupPrivateDnsZone}' : backupPrivateDnsZoneResourceId
  blob: createAzureBlobZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${blobPrivateDnsZone}' : blobPrivateDnsZoneResourceId
  file: createAzureFilesZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${filePrivateDnsZone}' : filePrivateDnsZoneResourceId
  queue: createAzureQueueZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${queuePrivateDnsZone}' : queuePrivateDnsZoneResourceId
  table: createAzureTableZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${tablePrivateDnsZone}' : tablePrivateDnsZoneResourceId
  vault: createAzureKeyVaultZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${vaultPrivateDnsZone}' : vaultPrivateDnsZoneResourceId
  avdFeed: createAvdFeedZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${avdFeedPrivateDnsZone}' : avdFeedZoneId
  avdGlobalFeed: createAvdGlobalFeedZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${avdGlobalFeedPrivateDnsZone}' : avdGlobalFeedZoneId
  websites: createAzureWebAppZone ? '/subscriptions/${privateDNSZonesSubscriptionId}/resourceGroups/${privateDNSZonesResourceGroupName}/providers/Microsoft.Network/privateDnsZones/${websitesPrivateDnsZone}' : websitesPrivateDnsZoneResourceId
}
