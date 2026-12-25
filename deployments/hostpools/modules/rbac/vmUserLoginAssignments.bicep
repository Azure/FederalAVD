targetScope = 'subscription'

param resourceGroupHosts string
param appGroupSecurityGroups string[]
param roleDefinitionId string = 'fb879df8-f326-4884-b1cf-06f3ad86be52'

module roleAssignment '../../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = [
  for i in range(0, length(appGroupSecurityGroups)): {
    scope: resourceGroup(resourceGroupHosts)
    params: {
      principalId: appGroupSecurityGroups[i]
      principalType: 'Group'
      roleDefinitionId: roleDefinitionId
    }
  }
]
