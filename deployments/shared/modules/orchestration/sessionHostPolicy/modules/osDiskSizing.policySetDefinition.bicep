metadata name = 'Session host OS disk sizing initiative'
metadata description = 'Groups VM OS disk sizing and Windows partition expansion policies.'

// Combines VM-request OS disk sizing with optional dedicated Windows partition expansion.

targetScope = 'subscription'

@description('Optional. Name of the subscription OS disk sizing initiative.')
param policySetDefinitionName string = 'avdSessionHostOsDiskSizing'
@description('Required. Shared VM compute Modify definition resource ID.')
param sessionHostComputePolicyDefinitionResourceId string
@description('Required. Dedicated Windows partition expansion definition resource ID.')
param osDiskExpansionPolicyDefinitionResourceId string

resource policySetDefinition 'Microsoft.Authorization/policySetDefinitions@2024-05-01' = {
  name: policySetDefinitionName
  properties: {
    displayName: 'Configure AVD session host OS disk sizing'
    description: 'Sets a minimum OS disk capacity on VM requests and optionally expands the Windows system partition.'
    metadata: { category: 'Azure Virtual Desktop', solution: 'AVD Session Host Governance', component: 'OS Disk Sizing', version: '1.0.0' }
    parameters: {
      diskSizeGB: {
        type: 'Integer'
        defaultValue: 0
        metadata: { description: 'Minimum OS disk capacity in GiB. Zero leaves sizing unmanaged.' }
      }
      partitionExpansionEffect: {
        type: 'String'
        allowedValues: ['DeployIfNotExists', 'Disabled']
        defaultValue: 'Disabled'
      }
    }
    policyDefinitions: [
      {
        policyDefinitionReferenceId: 'configureVmOsDiskSize'
        policyDefinitionId: sessionHostComputePolicyDefinitionResourceId
        parameters: {
          effect: { value: 'Modify' }
          encryptionAtHost: { value: false }
          diskSizeGB: { value: '[parameters(\'diskSizeGB\')]' }
        }
      }
      {
        policyDefinitionReferenceId: 'expandWindowsOsPartition'
        policyDefinitionId: osDiskExpansionPolicyDefinitionResourceId
        parameters: {
          effect: { value: '[parameters(\'partitionExpansionEffect\')]' }
          diskSizeGB: { value: '[parameters(\'diskSizeGB\')]' }
        }
      }
    ]
  }
}

@description('OS disk sizing and partition expansion initiative resource ID.')
output policySetDefinitionResourceId string = policySetDefinition.id