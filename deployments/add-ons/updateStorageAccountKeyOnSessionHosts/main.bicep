@description('Required. Names of the session-host virtual machines on which to update the storage credential.')
param vmNames array = []

@description('Optional. Azure region for the VM run-command resources.')
param location string = resourceGroup().location

@description('Required. Resource ID of the Azure Storage account whose key credential will be updated.')
param storageAccountResourceId string

@description('Required. Storage account key number to use in the session-host credential. Allowed values are 1 and 2.')
@allowed([1, 2])
param storageAccountKey int

var keyIndex = storageAccountKey - 1

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
    name: last(split(storageAccountResourceId, '/'))
    scope: resourceGroup(split(storageAccountResourceId, '/')[2], split(storageAccountResourceId, '/')[4])
}

resource vms 'Microsoft.Compute/virtualMachines@2024-03-01' existing = [for (vm, i) in vmNames: {
    name: vm
    scope: resourceGroup()
}]

resource runCommand 'Microsoft.Compute/virtualMachines/runCommands@2023-09-01' = [for (vm, i) in vmNames: {
    location: location
    name: 'Update-Storage-Account-Key'
    
    parent: vms[i]
    properties: {
        source: {
            script: loadTextContent('../../shared/scripts/Update-StorageAccountCredential.ps1')
        }

        protectedParameters: [
            {
                name: 'StorageAccountName'
                value: last(split(storageAccountResourceId, '/'))
            }
            {
                name: 'StorageAccountSuffix'
                value: environment().suffixes.storage
            }
            {
                name: 'StorageAccountKey'
                value: storageAccount.listKeys().keys[keyIndex].value
            }
        ]
        timeoutInSeconds: 30
        treatFailureAsDeploymentFailure: true
    }
}]
