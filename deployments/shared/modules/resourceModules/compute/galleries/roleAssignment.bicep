metadata name = 'Compute gallery role assignments'
metadata description = 'Assigns roles on an existing Compute Gallery.'

// Applies deterministic role assignments at an existing compute gallery in the
// deployment resource group.

import { roleAssignmentType } from '../../authorization/roleAssignments/types.bicep'

@description('Name of the existing compute gallery.')
param galleryName string

@description('Role assignments to apply to this gallery.')
param assignments roleAssignmentType[]

resource gallery 'Microsoft.Compute/galleries@2022-03-03' existing = {
  name: galleryName
}

var formattedAssignments = [for assignment in assignments: union(assignment, {
  roleDefinitionId: contains(assignment.roleDefinitionId, '/providers/Microsoft.Authorization/roleDefinitions/')
    ? assignment.roleDefinitionId
    : '/providers/Microsoft.Authorization/roleDefinitions/${assignment.roleDefinitionId}'
})]

resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for (assignment, i) in formattedAssignments: {
    scope: gallery
    name: guid(gallery.id, assignment.principalId, assignment.roleDefinitionId)
    properties: {
      roleDefinitionId: assignment.roleDefinitionId
      principalId: assignment.principalId
      principalType: assignment.?principalType ?? 'ServicePrincipal'
      description: assignment.?description
    }
  }
]

@description('Array of role assignment resource IDs in the same order as the assignments input.')
output resourceIds array = [for (assignment, i) in formattedAssignments: roleAssignment[i].id]
