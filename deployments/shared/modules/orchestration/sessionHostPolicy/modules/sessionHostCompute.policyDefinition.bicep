metadata name = 'Session host compute policy definition'
metadata description = 'Defines VM Encryption at Host and grow-only OS disk sizing policy.'

// Subscription Modify policy can enable encryption at host and set a positive OS disk
// size on Windows or unspecified-OS VM requests.

targetScope = 'subscription'

@description('Optional. Name of the subscription policy definition to create or update.')
param policyDefinitionName string = 'avdSessionHostCompute-Modify'
@description('Optional. Display name stored on the subscription policy definition.')
param policyDefinitionDisplayName string = 'Configure AVD session host compute settings'
@description('Optional. Description stored on the subscription policy definition; does not change its policy rule.')
param policyDefinitionDescription string = 'Configures encryption at host and an optional OS disk size during session host virtual machine creation or update.'

resource policyDefinition 'Microsoft.Authorization/policyDefinitions@2024-05-01' = {
  name: policyDefinitionName
  properties: {
    description: policyDefinitionDescription
    displayName: policyDefinitionDisplayName
    mode: 'Indexed'
    metadata: {
      category: 'Azure Virtual Desktop'
      solution: 'AVD Session Host Governance'
      component: 'Creation Settings'
      version: '1.1.0'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: [
          'Modify'
          'Disabled'
        ]
        defaultValue: 'Modify'
      }
      encryptionAtHost: {
        type: 'Boolean'
        defaultValue: true
      }
      diskSizeGB: {
        type: 'Integer'
        defaultValue: 0
        metadata: {
          description: 'OS disk size in GB. Zero preserves the image default.'
        }
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Compute/virtualMachines'
          }
          {
            anyOf: [
              {
                field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.osType'
                equals: 'Windows'
              }
              {
                field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.osType'
                exists: false
              }
            ]
          }
          {
            anyOf: [
              {
                allOf: [
                  {
                    value: '[parameters(\'encryptionAtHost\')]'
                    equals: true
                  }
                  {
                    field: 'Microsoft.Compute/virtualMachines/securityProfile.encryptionAtHost'
                    notEquals: true
                  }
                ]
              }
              {
                allOf: [
                  {
                    value: '[parameters(\'diskSizeGB\')]'
                    greater: 0
                  }
                  {
                    value: '[int(if(empty(string(field(\'Microsoft.Compute/virtualMachines/storageProfile.osDisk.diskSizeGB\'))), \'0\', string(field(\'Microsoft.Compute/virtualMachines/storageProfile.osDisk.diskSizeGB\'))))]'
                    less: '[parameters(\'diskSizeGB\')]'
                  }
                ]
              }
            ]
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          conflictEffect: 'audit'
          roleDefinitionIds: [
            '/providers/Microsoft.Authorization/roleDefinitions/9980e02c-c2be-4d73-94e8-173b1dc7cf3c'
          ]
          operations: [
            {
              condition: '[parameters(\'encryptionAtHost\')]'
              operation: 'AddOrReplace'
              field: 'Microsoft.Compute/virtualMachines/securityProfile.encryptionAtHost'
              value: true
            }
            {
              condition: '[greater(parameters(\'diskSizeGB\'), 0)]'
              operation: 'AddOrReplace'
              field: 'Microsoft.Compute/virtualMachines/storageProfile.osDisk.diskSizeGB'
              value: '[max(parameters(\'diskSizeGB\'), int(if(empty(string(field(\'Microsoft.Compute/virtualMachines/storageProfile.osDisk.diskSizeGB\'))), \'0\', string(field(\'Microsoft.Compute/virtualMachines/storageProfile.osDisk.diskSizeGB\')))))]'
            }
          ]
        }
      }
    }
  }
}

@description('Resource ID of the subscription policy definition created by this module.')
output policyDefinitionResourceId string = policyDefinition.id
