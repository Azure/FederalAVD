targetScope = 'subscription'

resource sessionHostLoginRoleDefinition 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'SessionHostLogin')
  properties: {
    roleName: 'Session Host Login (${subscription().displayName})'
    description: 'Sign in to Microsoft Entra joined session hosts as a regular user. Created by FederalAVD.'
    type: 'CustomRole'
    assignableScopes: [subscription().id]
    permissions: [
      {
        actions: []
        notActions: []
        dataActions: [
          'Microsoft.Compute/virtualMachines/login/action'
        ]
        notDataActions: []
      }
    ]
  }
}

output roleDefinitionId string = sessionHostLoginRoleDefinition.id
