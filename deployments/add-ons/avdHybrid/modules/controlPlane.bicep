metadata name = 'AVD Hybrid control plane'
metadata description = 'Deploys an AVD Hybrid host pool with system-assigned managed identity, application group, group-based user role assignments, direct feed workspace creation or update, and optional host-pool private endpoint.'

targetScope = 'subscription'

@description('Required. Azure region for newly created control-plane resources.')
param location string

@description('Required. Resource group name for the host pool, application group, and optional private endpoint.')
param controlPlaneResourceGroupName string

@description('Required. Resource group name for the feed workspace when workspaceMode is Create.')
param workspaceResourceGroupName string

@description('Required. Name of the AVD host pool to create.')
param hostPoolName string

@allowed([
  'Pooled BreadthFirst'
  'Pooled DepthFirst'
  'Personal Automatic'
  'Personal Direct'
])
@description('Optional. Host pool desktop allocation and load-balancing model.')
param hostPoolType string = 'Pooled BreadthFirst'

@minValue(1)
@description('Optional. Maximum concurrent sessions permitted per session host for pooled host pools.')
param maxSessionLimit int = 10

@description('Optional. Configures the host pool as a validation environment.')
param validationEnvironment bool = false

@description('Optional. Custom RDP properties applied to the host pool.')
param customRdpProperty string = ''

@allowed([
  'Desktop'
  'RemoteApp'
])
@description('Optional. Preferred application group type and type of application group created by this deployment.')
param preferredAppGroupType string = 'Desktop'

@allowed([
  'Update'
  'None'
  'Delete'
])
@description('Optional. Registration token action. None omits registrationInfo so existing token state is preserved; Update generates or rotates a token; Delete revokes it.')
param registrationTokenOperation string = 'None'

@minValue(1)
@maxValue(648)
@description('Optional. Hours until registration token expires when registrationTokenOperation is Update (1 to 648).')
param registrationTokenExpirationHours int = 24

@description('Required. Name of the application group to create.')
param applicationGroupName string

@description('Optional. Friendly name shown in the client for the application group.')
param applicationGroupFriendlyName string = ''

@description('Optional. Microsoft Entra security group object IDs granted Desktop Virtualization User on the application group.')
param appGroupSecurityGroups string[] = []

@allowed([
  'Create'
  'Update'
])
@description('Optional. Create a new feed workspace or update an existing feed workspace to reference the new application group.')
param workspaceMode string = 'Create'

@description('Conditional. Existing feed workspace resource ID. Required when workspaceMode is Update.')
param existingFeedWorkspaceResourceId string = ''

@description('Conditional. Name of the new feed workspace when workspaceMode is Create.')
param workspaceName string = ''

@description('Optional. Friendly name shown in the client for the newly created feed workspace.')
param workspaceFriendlyName string = ''

@allowed([
  'Disabled'
  'Enabled'
  'EnabledForClientsOnly'
  'EnabledForSessionHostsOnly'
])
@description('Optional. Public network access mode for the host pool.')
param hostPoolPublicNetworkAccess string = 'Enabled'

@description('Optional. Deploy a private endpoint (groupId connection) for the host pool.')
param deployHostPoolPrivateEndpoint bool = false

@description('Conditional. Existing subnet resource ID for the host-pool private endpoint.')
param hostPoolPrivateEndpointSubnetResourceId string = ''

@description('Optional. Name of the host-pool private endpoint when deployHostPoolPrivateEndpoint is true.')
param hostPoolPrivateEndpointName string = ''

@description('Optional. Custom NIC name for the host-pool private endpoint when deployHostPoolPrivateEndpoint is true.')
param hostPoolPrivateEndpointNicName string = ''

@description('Optional. Existing AVD private DNS zone resource ID to attach to the host-pool private endpoint.')
param avdPrivateDnsZoneResourceId string = ''

@description('Optional. Existing Log Analytics workspace resource ID for WVDInsights diagnostics. Empty skips diagnostics.')
param existingLogAnalyticsWorkspaceResourceId string = ''

@description('Optional. Tags keyed by Azure resource type.')
param tags object = {}

// Host pool type coercion matching deployments/hostpools/modules/control-plane/controlPlane.bicep
var effectiveHostPoolType = contains(hostPoolType, 'Personal') ? 'Personal' : 'Pooled'
var effectiveLoadBalancerType = contains(hostPoolType, 'Pooled') ? split(hostPoolType, ' ')[1] : 'Persistent'
var effectivePersonalDesktopAssignmentType = contains(hostPoolType, 'Automatic')
  ? 'Automatic'
  : (contains(hostPoolType, 'Direct') ? 'Direct' : '')

var enableMonitoring = !empty(existingLogAnalyticsWorkspaceResourceId)
var diagnosticSettings = enableMonitoring
  ? {
      name: 'WVDInsights'
      workspaceId: existingLogAnalyticsWorkspaceResourceId
    }
  : null

var desktopVirtualizationUserRoleId = '1d18fff3-a72a-46b5-b4a9-0b38a3cd7e63'

var existingFeedWorkspaceSegments = split(existingFeedWorkspaceResourceId, '/')
var isUpdateWorkspace = workspaceMode == 'Update' && length(existingFeedWorkspaceSegments) == 9

resource existingFeedWorkspace 'Microsoft.DesktopVirtualization/workspaces@2023-09-05' existing = if (isUpdateWorkspace) {
  name: isUpdateWorkspace ? existingFeedWorkspaceSegments[8] : 'placeholder'
  scope: resourceGroup(
    isUpdateWorkspace ? existingFeedWorkspaceSegments[2] : subscription().subscriptionId,
    isUpdateWorkspace ? existingFeedWorkspaceSegments[4] : controlPlaneResourceGroupName
  )
}

var peSubnetSegments = split(hostPoolPrivateEndpointSubnetResourceId, '/')
var hasPeSubnet = deployHostPoolPrivateEndpoint && length(peSubnetSegments) == 11
var peVnetResourceId = hasPeSubnet ? join(take(peSubnetSegments, 9), '/') : ''
var peVnetSegments = split(peVnetResourceId, '/')

resource hostPoolPrivateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if (hasPeSubnet) {
  name: hasPeSubnet ? peVnetSegments[8] : 'placeholder'
  scope: resourceGroup(
    hasPeSubnet ? peVnetSegments[2] : subscription().subscriptionId,
    hasPeSubnet ? peVnetSegments[4] : controlPlaneResourceGroupName
  )
}

module hostPool '../../../shared/modules/resourceModules/desktopVirtualization/hostPools/deployManagedIdentity.bicep' = {
  scope: resourceGroup(controlPlaneResourceGroupName)
  params: {
    name: hostPoolName
    location: location
    tags: tags[?'Microsoft.DesktopVirtualization/hostPools'] ?? {}
    hostPoolType: effectiveHostPoolType
    loadBalancerType: effectiveLoadBalancerType
    maxSessionLimit: maxSessionLimit
    validationEnvironment: validationEnvironment
    customRdpProperty: customRdpProperty
    publicNetworkAccess: hostPoolPublicNetworkAccess
    startVMOnConnect: false
    vmTemplate: ''
    personalDesktopAssignmentType: effectivePersonalDesktopAssignmentType
    registrationTokenOperation: registrationTokenOperation
    registrationTokenExpirationHours: registrationTokenExpirationHours
    enableSystemAssignedIdentity: true
    preferredAppGroupType: preferredAppGroupType
    diagnosticSettings: diagnosticSettings
  }
}

module applicationGroup '../../../shared/modules/resourceModules/desktopVirtualization/applicationGroups/deploy.bicep' = {
  scope: resourceGroup(controlPlaneResourceGroupName)
  params: {
    name: applicationGroupName
    location: location
    tags: union(
      { 'cm-resource-parent': hostPool.outputs.resourceId },
      tags[?'Microsoft.DesktopVirtualization/applicationGroups'] ?? {}
    )
    hostPoolResourceId: hostPool.outputs.resourceId
    applicationGroupType: preferredAppGroupType
    friendlyName: applicationGroupFriendlyName
    diagnosticSettings: diagnosticSettings
  }
}

var effectiveAppGroupSecurityGroups = filter(appGroupSecurityGroups, id => !empty(trim(id)))

module appGroupRoleAssignments '../../../shared/modules/resourceModules/desktopVirtualization/applicationGroups/roleAssignment.bicep' = if (!empty(effectiveAppGroupSecurityGroups)) {
  scope: resourceGroup(controlPlaneResourceGroupName)
  params: {
    applicationGroupName: applicationGroupName
    assignments: [
      for principalId in effectiveAppGroupSecurityGroups: {
        principalId: trim(principalId)
        roleDefinitionId: desktopVirtualizationUserRoleId
        principalType: 'Group'
      }
    ]
  }
  dependsOn: [applicationGroup]
}

// Call workspaces/deploy.bicep directly to guarantee applicationGroupReferences linkage
// without creating a global workspace or workspace private endpoint.
module feedWorkspaceCreate '../../../shared/modules/resourceModules/desktopVirtualization/workspaces/deploy.bicep' = if (workspaceMode == 'Create') {
  scope: resourceGroup(workspaceResourceGroupName)
  params: {
    name: workspaceName
    location: location
    tags: tags[?'Microsoft.DesktopVirtualization/workspaces'] ?? {}
    friendlyName: workspaceFriendlyName
    publicNetworkAccess: 'Enabled'
    applicationGroupResourceIds: [applicationGroup.outputs.resourceId]
    diagnosticSettings: diagnosticSettings
  }
}

module feedWorkspaceUpdate '../../../shared/modules/resourceModules/desktopVirtualization/workspaces/deploy.bicep' = if (isUpdateWorkspace) {
  scope: resourceGroup(
    isUpdateWorkspace ? existingFeedWorkspaceSegments[2] : subscription().subscriptionId,
    isUpdateWorkspace ? existingFeedWorkspaceSegments[4] : controlPlaneResourceGroupName
  )
  params: {
    name: existingFeedWorkspace!.name
    location: existingFeedWorkspace!.location
    tags: existingFeedWorkspace!.tags ?? {}
    friendlyName: existingFeedWorkspace!.properties.?friendlyName ?? ''
    description: existingFeedWorkspace!.properties.?description ?? ''
    publicNetworkAccess: existingFeedWorkspace!.properties.?publicNetworkAccess == 'Disabled' ? 'Disabled' : 'Enabled'
    applicationGroupResourceIds: union(
      map(existingFeedWorkspace!.properties.?applicationGroupReferences ?? [], resId => toLower(resId)),
      [toLower(applicationGroup.outputs.resourceId)]
    )
  }
}

module hostPoolPrivateEndpoint '../../../shared/modules/resourceModules/network/privateEndpoints/deploy.bicep' = if (hasPeSubnet) {
  scope: resourceGroup(controlPlaneResourceGroupName)
  params: {
    name: hostPoolPrivateEndpointName
    location: hostPoolPrivateEndpointVirtualNetwork!.location
    tags: union(
      { 'cm-resource-parent': hostPool.outputs.resourceId },
      tags[?'Microsoft.Network/privateEndpoints'] ?? {}
    )
    subnetResourceId: hostPoolPrivateEndpointSubnetResourceId
    privateLinkServiceId: hostPool.outputs.resourceId
    groupId: 'connection'
    customNetworkInterfaceName: hostPoolPrivateEndpointNicName
    privateDNSZoneIds: !empty(avdPrivateDnsZoneResourceId) ? [avdPrivateDnsZoneResourceId] : []
  }
}

@description('Resource ID of the created AVD host pool.')
output hostPoolResourceId string = hostPool.outputs.resourceId
@description('Name of the created AVD host pool.')
output hostPoolName string = hostPool.outputs.name
@description('Microsoft Entra principal ID of the host pool system-assigned managed identity.')
output hostPoolPrincipalId string = hostPool.outputs.principalId
@description('Resource ID of the created AVD application group.')
output applicationGroupResourceId string = applicationGroup.outputs.resourceId
@description('Resource ID of the created or updated AVD feed workspace.')
output workspaceResourceId string = workspaceMode == 'Create'
  ? feedWorkspaceCreate!.outputs.resourceId
  : feedWorkspaceUpdate!.outputs.resourceId
@description('Resource ID of the host-pool private endpoint, or an empty string when not deployed.')
output hostPoolPrivateEndpointResourceId string = hasPeSubnet ? hostPoolPrivateEndpoint!.outputs.resourceId : ''
