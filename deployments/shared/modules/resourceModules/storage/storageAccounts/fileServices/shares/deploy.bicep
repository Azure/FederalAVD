metadata name = 'Azure file share'
metadata description = 'Deploys an Azure file share with a selected quota, tier, and protocol.'

// Targets the default File service of an existing storage account. The account must
// support the selected settings.

@description('Required. Name of the existing storage account in the deployment resource group.')
param storageAccountName string
@description('Required. Name of the azure file share within its parent resource.')
param name string

@description('Quota in GiB.')
param shareQuota int = 100

@allowed(['TransactionOptimized', 'Hot', 'Cool', 'Premium', ''])
@description('Optional. Azure file share access tier; must be compatible with the parent storage account SKU.')
param accessTier string = 'TransactionOptimized'

@description('Optional. Enabled protocols for the share.')
@allowed(['SMB', 'NFS', ''])
param enabledProtocol string = 'SMB'

@minValue(0)
@description('Optional. Provisioned-v2 IOPS; zero omits this property.')
param provisionedIops int = 0

@minValue(0)
@description('Optional. Provisioned-v2 throughput in MiB/s; zero omits this property.')
param provisionedThroughputMiBps int = 0

resource storageAccount 'Microsoft.Storage/storageAccounts@2024-01-01' existing = {
  name: storageAccountName
}

resource fileService 'Microsoft.Storage/storageAccounts/fileServices@2024-01-01' existing = {
  parent: storageAccount
  name: 'default'
}

resource fileShare 'Microsoft.Storage/storageAccounts/fileServices/shares@2024-01-01' = {
  parent: fileService
  name: name
  properties: {
    shareQuota: shareQuota
    accessTier: !empty(accessTier) ? accessTier : null
    enabledProtocols: !empty(enabledProtocol) ? enabledProtocol : null
    provisionedIops: provisionedIops > 0 ? provisionedIops : null
    provisionedBandwidthMibps: provisionedThroughputMiBps > 0 ? provisionedThroughputMiBps : null
  }
}

@description('Resource ID of the azure file share.')
output resourceId string = fileShare.id
@description('Azure resource name of the azure file share.')
output name string = fileShare.name
