metadata name = 'Managed disk network policy definition'
metadata description = 'Defines policy disabling managed-disk public and export access.'

// Subscription Modify policy sets managed disk public network access to Disabled
// and network access policy to DenyAll. Assign only within the dedicated host group.

targetScope = 'subscription'

@description('Optional. Name of the subscription policy definition to create or update.')
param policyDefinitionName string = 'avdSessionHostManagedDiskNetworkAccess-Modify'

resource policyDefinition 'Microsoft.Authorization/policyDefinitions@2024-05-01' = {
  name: policyDefinitionName
  properties: {
    displayName: 'Disable public access on AVD session host managed disks'
    description: 'Disables public network access and denies all network export access on managed disks in the session host resource group.'
    mode: 'Indexed'
    metadata: {
      category: 'Azure Virtual Desktop'
      solution: 'AVD Session Host Governance'
      component: 'Managed Disk Network Access'
      version: '1.0.0'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: ['Modify', 'Disabled']
        defaultValue: 'Modify'
      }
    }
    policyRule: {
      if: {
        allOf: [
          { field: 'type', equals: 'Microsoft.Compute/disks' }
          {
            anyOf: [
              { field: 'Microsoft.Compute/disks/publicNetworkAccess', notEquals: 'Disabled' }
              { field: 'Microsoft.Compute/disks/networkAccessPolicy', notEquals: 'DenyAll' }
            ]
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          conflictEffect: 'audit'
          roleDefinitionIds: ['/providers/Microsoft.Authorization/roleDefinitions/60fc6e62-5479-42d4-8bf4-67625fcc2840']
          operations: [
            { operation: 'AddOrReplace', field: 'Microsoft.Compute/disks/publicNetworkAccess', value: 'Disabled' }
            { operation: 'AddOrReplace', field: 'Microsoft.Compute/disks/networkAccessPolicy', value: 'DenyAll' }
          ]
        }
      }
    }
  }
}

@description('Resource ID of the subscription policy definition created by this module.')
output policyDefinitionResourceId string = policyDefinition.id
