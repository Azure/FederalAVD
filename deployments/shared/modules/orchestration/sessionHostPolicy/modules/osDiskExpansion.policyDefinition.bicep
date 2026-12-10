metadata name = 'Windows OS partition expansion policy definition'
metadata description = 'Defines Windows partition expansion policy with an optional capacity target.'

// Deploys a size-specific Run Command to expand available Windows system-partition
// space. A positive target also checks that the disk has reached the requested capacity.

targetScope = 'subscription'

var remediationTemplate = loadJsonContent('templates/RunCommand/ExpandOSDisk.json')

resource policyDefinition 'Microsoft.Authorization/policyDefinitions@2024-05-01' = {
  name: 'avdSessionHostOsDiskExpansion-DeployIfNotExists'
  properties: {
    displayName: 'Expand AVD Windows OS partitions'
    description: 'Expands available Windows system-partition space, optionally waiting for a minimum OS disk capacity.'
    mode: 'All'
    metadata: {
      category: 'Azure Virtual Desktop'
      solution: 'AVD Session Host Governance'
      version: '1.0.0'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['DeployIfNotExists', 'Disabled']
        defaultValue: 'DeployIfNotExists'
      }
      diskSizeGB: {
        type: 'Integer'
        defaultValue: 0
        metadata: { description: 'Optional minimum OS disk size in GiB and Run Command suffix. Zero expands available space without a capacity requirement.' }
      }
    }
    policyRule: {
      if: {
        allOf: [
          { field: 'type', equals: 'Microsoft.Compute/virtualMachines' }
          { field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.osType', equals: 'Windows' }
          {
            anyOf: [
              { value: '[parameters(\'diskSizeGB\')]', equals: 0 }
              { field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.diskSizeGB', greaterOrEquals: '[parameters(\'diskSizeGB\')]' }
            ]
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Compute/virtualMachines/runCommands'
          name: '[concat(field(\'name\'), \'/ExpandOSDisk-\', string(parameters(\'diskSizeGB\')))]'
          evaluationDelay: 'AfterProvisioningSuccess'
          roleDefinitionIds: ['/providers/Microsoft.Authorization/roleDefinitions/9980e02c-c2be-4d73-94e8-173b1dc7cf3c']
          existenceCondition: {
            field: 'Microsoft.Compute/virtualMachines/runCommands/provisioningState'
            equals: 'Succeeded'
          }
          deployment: {
            properties: {
              mode: 'Incremental'
              parameters: {
                location: { value: '[field(\'location\')]' }
                virtualMachineName: { value: '[field(\'name\')]' }
                diskSizeGB: { value: '[parameters(\'diskSizeGB\')]' }
              }
              template: remediationTemplate
            }
          }
        }
      }
    }
  }
}

@description('Windows partition expansion policy definition resource ID.')
output policyDefinitionResourceId string = policyDefinition.id
