import { resolvedCustomizationType } from '../../shared/modules/orchestration/customizations/types.bicep'
import { runCommandParameterType } from '../../shared/modules/resourceModules/compute/virtualMachines/runCommands/deploy.bicep'

param customizations resolvedCustomizationType[]
param location string
param imageVmName string
param orchestrationVmName string
param imageVmIdentityClientId string
param orchestrationVmIdentityClientId string
param logBlobContainerUri string
param buildTimestamp string
param commonScriptParams runCommandParameterType[]
param restartVMParameters runCommandParameterType[]
param batchIndex int
param batchContext string
param resourceManagerUri string
param subscriptionId string
param resourceGroupName string

resource orchestrationVm 'Microsoft.Compute/virtualMachines@2022-03-01' existing = {
  name: orchestrationVmName
}

var removeRunCommandName = 'remove-${batchContext}-runCommands-batch-${batchIndex}'

@batchSize(1)
module applyCustomizations 'applyCustomization.bicep' = [
  for customization in customizations: {
    name: '${take(customization.name, 50)}-${uniqueString(resourceGroup().id, imageVmName, batchContext, string(batchIndex), customization.name)}'
    params: {
      customization: customization
      location: location
      imageVmName: imageVmName
      orchestrationVmName: orchestrationVmName
      imageVmIdentityClientId: imageVmIdentityClientId
      logBlobContainerUri: logBlobContainerUri
      buildTimestamp: buildTimestamp
      commonScriptParams: commonScriptParams
      restartVMParameters: restartVMParameters
    }
  }
]

resource removeRunCommands 'Microsoft.Compute/virtualMachines/runCommands@2023-09-01' = {
  parent: orchestrationVm
  name: removeRunCommandName
  location: location
  properties: {
    asyncExecution: false
    parameters: [
      {
        name: 'ResourceManagerUri'
        value: resourceManagerUri
      }
      {
        name: 'SubscriptionId'
        value: subscriptionId
      }
      {
        name: 'UserAssignedIdentityClientId'
        value: orchestrationVmIdentityClientId
      }
      {
        name: 'ImageVmName'
        value: imageVmName
      }
      {
        name: 'ImageBuildResourceGroup'
        value: resourceGroupName
      }
      {
        name: 'OrchestrationVmName'
        value: orchestrationVmName
      }
      {
        name: 'CurrentRunCommandName'
        value: removeRunCommandName
      }
    ]
    source: {
      script: loadTextContent('../scripts/Remove-ImageBuildRunCommands.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    applyCustomizations
  ]
}
