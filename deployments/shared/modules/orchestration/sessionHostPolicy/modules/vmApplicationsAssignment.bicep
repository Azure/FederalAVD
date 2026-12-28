metadata name = 'VM Applications policy assignment'
metadata description = 'Assigns VM Application policy.'

// Assigns the supplied VM Application Modify definition at the dedicated session-host
// resource group with ownership metadata.

targetScope = 'resourceGroup'

type normalizedVmApplicationAssignment = {
  packageReferenceId: string
  order: int
  treatFailureAsDeploymentFailure: bool
}

@description('Required. Azure region for the resources deployed by this module.')
param location string
@description('Required. Resource ID of the existing user-assigned identity used by Azure Policy for remediation.')
param policyIdentityResourceId string
@description('Required. Resource ID of the existing policy definition or initiative to assign.')
param policyDefinitionResourceId string
@description('Required. Authoritative ordered array of objects with packageReferenceId, order, and treatFailureAsDeploymentFailure for Gallery application versions.')
param vmApplications normalizedVmApplicationAssignment[]
@description('Required. Stable ownership label recorded in policy assignment metadata.')
param ownerId string

resource policyAssignment 'Microsoft.Authorization/policyAssignments@2024-05-01' = {
  name: 'avd-sh-vm-applications'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${policyIdentityResourceId}': {}
    }
  }
  properties: {
    displayName: 'Configure VM Applications on AVD session hosts'
    description: 'Configures the selected ordered Azure Compute Gallery application versions as the authoritative VM Application list on every VM in the dedicated target resource group.'
    enforcementMode: 'Default'
    metadata: {
      category: 'Azure Virtual Desktop'
      component: 'VM Applications'
      managedBy: 'FederalAVD'
      ownerId: ownerId
    }
    policyDefinitionId: policyDefinitionResourceId
    parameters: {
      effect: {
        value: 'Modify'
      }
      galleryApplications: {
        value: vmApplications
      }
    }
    nonComplianceMessages: [
      {
        message: 'The session host must use the selected ordered Azure Compute Gallery application versions.'
      }
    ]
  }
}

@description('Resource ID of the session-host policy assignment.')
output policyAssignmentResourceId string = policyAssignment.id
