metadata name = 'Guest Attestation policy definition'
metadata description = 'Defines Guest Attestation deployment policy for eligible VMs.'

// Subscription DeployIfNotExists policy for successful Guest Attestation provisioning
// on Trusted Launch and Confidential VMs. The caller owns assignment and permissions.

targetScope = 'subscription'

@description('Optional. Name of the subscription policy definition to create or update.')
param policyDefinitionName string = 'avdSessionHostGuestAttestation-DeployIfNotExists'
var deploymentTemplate = loadJsonContent('templates/Extensions/GuestAttestation.json')

resource policyDefinition 'Microsoft.Authorization/policyDefinitions@2024-05-01' = {
  name: policyDefinitionName
  properties: {
    displayName: 'Deploy Guest Attestation on AVD session hosts'
    description: 'Deploys the Guest Attestation extension required for Trusted Launch and Confidential VM integrity monitoring.'
    mode: 'All'
    metadata: { category: 'Azure Virtual Desktop', solution: 'AVD Session Host Governance', component: 'Guest Attestation', version: '1.0.0' }
    parameters: { effect: { type: 'String', allowedValues: ['DeployIfNotExists', 'Disabled'], defaultValue: 'DeployIfNotExists' } }
    policyRule: {
      if: {
        allOf: [
          { field: 'type', equals: 'Microsoft.Compute/virtualMachines' }
          { field: 'Microsoft.Compute/virtualMachines/securityProfile.securityType', in: ['TrustedLaunch', 'ConfidentialVM'] }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Compute/virtualMachines/extensions'
          name: '[concat(field(\'name\'), \'/GuestAttestation\')]'
          evaluationDelay: 'AfterProvisioningSuccess'
          roleDefinitionIds: ['/providers/Microsoft.Authorization/roleDefinitions/9980e02c-c2be-4d73-94e8-173b1dc7cf3c']
          existenceCondition: {
            allOf: [
              { field: 'Microsoft.Compute/virtualMachines/extensions/publisher', equals: 'Microsoft.Azure.Security.WindowsAttestation' }
              { field: 'Microsoft.Compute/virtualMachines/extensions/type', equals: 'GuestAttestation' }
              { field: 'Microsoft.Compute/virtualMachines/extensions/provisioningState', equals: 'Succeeded' }
            ]
          }
          deployment: {
            properties: {
              mode: 'Incremental'
              parameters: {
                location: { value: '[field(\'location\')]' }
                virtualMachineName: { value: '[field(\'name\')]' }
              }
              template: deploymentTemplate
            }
          }
        }
      }
    }
  }
}

@description('Resource ID of the subscription policy definition created by this module.')
output policyDefinitionResourceId string = policyDefinition.id
