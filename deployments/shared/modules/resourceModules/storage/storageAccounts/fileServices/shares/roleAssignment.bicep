metadata name = 'Azure Files share role assignments'
metadata description = 'Assigns existing roles at an existing Azure Files share without changing the account, file service, or share.'

import { roleAssignmentType } from '../../../../authorization/roleAssignments/types.bicep'

@description('Required. Existing storage account name in the deployment resource group.')
param storageAccountName string

@description('Required. Existing Azure Files share name.')
param shareName string

@description('Required. Role assignments scoped only to this share.')
param assignments roleAssignmentType[]

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
  resource fileService 'fileServices' existing = {
    name: 'default'
    resource share 'shares' existing = {
      name: shareName
    }
  }
}

var formattedAssignments = [for assignment in assignments: union(assignment, {
  roleDefinitionId: contains(assignment.roleDefinitionId, '/providers/Microsoft.Authorization/roleDefinitions/')
    ? assignment.roleDefinitionId
    : '/providers/Microsoft.Authorization/roleDefinitions/${assignment.roleDefinitionId}'
})]

resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for assignment in formattedAssignments: {
  scope: storageAccount::fileService::share
  name: guid(storageAccount::fileService::share.id, assignment.principalId, assignment.roleDefinitionId)
  properties: {
    roleDefinitionId: assignment.roleDefinitionId
    principalId: assignment.principalId
    principalType: assignment.?principalType ?? 'ServicePrincipal'
    description: assignment.?description
  }
}]

@description('Share-scoped role assignment IDs.')
output resourceIds array = [for (assignment, i) in formattedAssignments: roleAssignment[i].id]
