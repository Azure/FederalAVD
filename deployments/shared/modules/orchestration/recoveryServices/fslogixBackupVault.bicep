metadata name = 'FSLogix Azure Files Recovery Services vault'
metadata description = 'Creates or adopts an FSLogix backup vault and daily snapshot policy.'

// Creates or adopts a Recovery Services vault and optionally manages a daily Azure
// Files snapshot policy.

// Composes vault, Azure Files snapshot policy, and private-endpoint resource modules.
// The caller owns the deployment resource group, subnet, DNS zones, and diagnostic workspace.
// Public access and private-endpoint enablement are independent caller choices.
// Existing vault networking is never changed; manageBackupPolicy controls policy ownership.
// Storage registration and protection are managed separately by FSLogix orchestration.

targetScope = 'subscription'

@description('Required. Whether to create a new Recovery Services Vault.')
param createVault bool

@description('Optional. Whether to create or update the Azure Files snapshot backup policy.')
param manageBackupPolicy bool = true

@description('Conditional. Resource ID of an existing Recovery Services Vault. Required when createVault is false.')
param existingRecoveryServicesVaultResourceId string = ''

@description('Required. Name for the Recovery Services Vault when createVault is true.')
param vaultName string

@description('Required. Name of the operations resource group where the vault is or will be deployed.')
param resourceGroupOperations string

@description('Required. Azure region for the Recovery Services vault. The private endpoint uses its subnet virtual network region.')
param location string

@description('Optional. Resource ID of the Log Analytics workspace for vault diagnostics.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Required. Public access for a newly created vault: Enabled or Disabled, independent of privateEndpoint. Existing vault networking is owner-managed. Recovery Services vaults do not expose IP or service-endpoint subnet allowlists.')
@allowed([
  'Enabled'
  'Disabled'
])
param publicNetworkAccess string

@description('Required. Whether to deploy a private endpoint for the vault.')
param privateEndpoint bool

@description('Optional. Resource ID of the subnet for the vault private endpoint.')
param privateEndpointSubnetResourceId string = ''

@description('Optional. Resource ID of the Azure Backup private DNS zone.')
param backupPrivateDnsZoneResourceId string = ''

@description('Optional. Register endpoint DNS zones. False requires externally managed DNS.')
param privateDnsZoneIntegration bool = true

@description('Optional. Resource ID of the Azure Blob private DNS zone required by the backup private endpoint.')
param blobPrivateDnsZoneResourceId string = ''

@description('Optional. Resource ID of the Azure Queue private DNS zone required by the backup private endpoint.')
param queuePrivateDnsZoneResourceId string = ''

@description('Required. Name convention for private endpoints.')
param privateEndpointNameConv string

@description('Required. Name convention for private endpoint network interfaces.')
param privateEndpointNICNameConv string

@description('Required. Resource tags object.')
param tags object

@description('Required. Backup policy time zone, such as Eastern Standard Time.')
param timeZone string

@description('Optional. Name for the Azure Files snapshot backup policy.')
param fileSharePolicyName string = 'filesharepolicy'

@description('Optional. Number of daily snapshots to retain.')
@minValue(1)
@maxValue(200)
param backupRetentionDays int = 30

var backupPrivateDnsZoneResourceIds = filter([
  backupPrivateDnsZoneResourceId
  blobPrivateDnsZoneResourceId
  queuePrivateDnsZoneResourceId
], zoneResourceId => !empty(zoneResourceId))

var effectiveVaultSubscriptionId = createVault
  ? subscription().subscriptionId
  : split(existingRecoveryServicesVaultResourceId, '/')[2]
var effectiveVaultResourceGroupName = createVault
  ? resourceGroupOperations
  : split(existingRecoveryServicesVaultResourceId, '/')[4]
var effectiveVaultName = createVault
  ? vaultName
  : last(split(existingRecoveryServicesVaultResourceId, '/'))!

resource privateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if (createVault && privateEndpoint && !empty(privateEndpointSubnetResourceId)) {
  name: split(privateEndpointSubnetResourceId, '/')[8]
  scope: resourceGroup(
    split(privateEndpointSubnetResourceId, '/')[2],
    split(privateEndpointSubnetResourceId, '/')[4]
  )
}

// Azure Files snapshots remain in the storage account, so the vault stores backup metadata only.
module recoveryServicesVault '../../resourceModules/recoveryServices/vaults/deploy.bicep' = if (createVault) {
  scope: resourceGroup(resourceGroupOperations)
  params: {
    name: vaultName
    location: location
    diagnosticSettings: !empty(logAnalyticsWorkspaceResourceId) ? { workspaceId: logAnalyticsWorkspaceResourceId } : null
    publicNetworkAccess: publicNetworkAccess
    storageType: 'LocallyRedundant'
    tags: tags[?'Microsoft.RecoveryServices/vaults'] ?? {}
    cmkKeyUri: ''
    cmkUserAssignedIdentityResourceId: ''
    cmkUseSystemAssignedIdentity: false
  }
}

module fileShareBackupPolicy '../../resourceModules/recoveryServices/vaults/backupPolicies/deploy.bicep' = if (manageBackupPolicy) {
  scope: resourceGroup(effectiveVaultSubscriptionId, effectiveVaultResourceGroupName)
  params: {
    recoveryServicesVaultName: effectiveVaultName
    name: fileSharePolicyName
    properties: {
      backupManagementType: 'AzureStorage'
      workLoadType: 'AzureFileShare'
      schedulePolicy: {
        schedulePolicyType: 'SimpleSchedulePolicy'
        scheduleRunFrequency: 'Daily'
        scheduleRunTimes: ['23:00']
      }
      retentionPolicy: {
        retentionPolicyType: 'LongTermRetentionPolicy'
        dailySchedule: {
          retentionTimes: ['23:00']
          retentionDuration: {
            count: backupRetentionDays
            durationType: 'Days'
          }
        }
      }
      timeZone: timeZone
    }
  }
  #disable-next-line no-unnecessary-dependson
  dependsOn: [recoveryServicesVault]
}

module vaultPrivateEndpoint '../../resourceModules/network/privateEndpoints/deploy.bicep' = if (createVault && privateEndpoint && !empty(privateEndpointSubnetResourceId) && (!privateDnsZoneIntegration || !empty(backupPrivateDnsZoneResourceId))) {
  scope: resourceGroup(resourceGroupOperations)
  params: {
    name: replace(
      replace(replace(privateEndpointNameConv, 'SUBRESOURCE', 'AzureBackup'), 'RESOURCE', vaultName),
      'VNETID',
      split(privateEndpointSubnetResourceId, '/')[8]
    )
    customNetworkInterfaceName: replace(
      replace(replace(privateEndpointNICNameConv, 'SUBRESOURCE', 'AzureBackup'), 'RESOURCE', vaultName),
      'VNETID',
      split(privateEndpointSubnetResourceId, '/')[8]
    )
    location: privateEndpointVirtualNetwork!.location
    subnetResourceId: privateEndpointSubnetResourceId
    privateLinkServiceId: recoveryServicesVault!.outputs.resourceId
    groupId: 'AzureBackup'
    privateDNSZoneIds: privateDnsZoneIntegration ? backupPrivateDnsZoneResourceIds : []
    tags: tags[?'Microsoft.Network/privateEndpoints'] ?? {}
  }
}

@description('Resource ID of the newly deployed vault or the caller-supplied existing vault.')
output recoveryServicesVaultResourceId string = createVault
  ? recoveryServicesVault!.outputs.resourceId
  : existingRecoveryServicesVaultResourceId

@description('Selected Azure Files backup policy name, returned whether or not this module manages the policy.')
output fileShareBackupPolicyName string = fileSharePolicyName

@description('Constructed policy resource ID in the selected vault; when manageBackupPolicy is false, existence is the caller responsibility.')
output fileShareBackupPolicyResourceId string = '/subscriptions/${effectiveVaultSubscriptionId}/resourceGroups/${effectiveVaultResourceGroupName}/providers/Microsoft.RecoveryServices/vaults/${effectiveVaultName}/backupPolicies/${fileSharePolicyName}'
