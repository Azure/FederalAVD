targetScope = 'subscription'

resource sessionHostLoginRoleDefinition 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'SessionHostLogin')
  properties: {
    roleName: 'Session Host User Login (${subscription().subscriptionId})'
    description: 'Least-privilege role for regular-user sign-in to Microsoft Entra joined session hosts. Replaces Virtual Machine User Login without its additional read permissions.'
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
