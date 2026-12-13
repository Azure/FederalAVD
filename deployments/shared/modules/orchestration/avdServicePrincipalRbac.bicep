metadata name = 'AVD service principal subscription roles'
metadata description = 'Grants AVD start-on-connect and scaling permissions.'

// Assigns subscription-scoped roles to an existing AVD service principal for start VM
// on connect and the selected scaling method. Does not create the service principal
// or configure host-pool scaling.

targetScope = 'subscription'

@description('Required. Object ID of the existing Azure Virtual Desktop service principal, not its application/client ID.')
param avdServicePrincipalObjectId string
@description('Optional. Scaling method that selects the subscription role assignments. None assigns the power-on role only when startVMOnConnect is true; other methods assign power-on/off, with the additional VM role for CreateDeletePowerManage.')
param scalingMethod 'None' | 'PowerManage' | 'CreateDeletePowerManage' = 'None'
@description('Required. Enables the power-on role assignment when scalingMethod is None. Does not change the host pool start-on-connect setting.')
param startVMOnConnect bool

var powerOnContributorRoleId = '489581de-a3bd-480d-9518-53dea7416b33'
var powerOnOffContributorRoleId = '40c5ff49-9181-41f8-ae61-143b0e78555e'
var virtualMachineContributorRoleId = 'a959dbd1-f747-45e3-8ba6-dd80f235f97c'

resource powerOnContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (scalingMethod == 'None' && startVMOnConnect) {
  name: guid(avdServicePrincipalObjectId, powerOnContributorRoleId, subscription().id)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', powerOnContributorRoleId)
    principalId: avdServicePrincipalObjectId
    principalType: 'ServicePrincipal'
  }
}

resource powerOnOffContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (scalingMethod != 'None') {
  name: guid(avdServicePrincipalObjectId, powerOnOffContributorRoleId, subscription().id)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', powerOnOffContributorRoleId)
    principalId: avdServicePrincipalObjectId
    principalType: 'ServicePrincipal'
  }
}

resource virtualMachineContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (scalingMethod == 'CreateDeletePowerManage') {
  name: guid(avdServicePrincipalObjectId, virtualMachineContributorRoleId, subscription().id)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', virtualMachineContributorRoleId)
    principalId: avdServicePrincipalObjectId
    principalType: 'ServicePrincipal'
  }
}