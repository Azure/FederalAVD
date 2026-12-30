metadata name = 'AVD Hybrid (Azure Arc) Add-On'
metadata description = 'Deploys a standalone AVD Hybrid control plane with host-pool managed identity, least-privilege Reader RBAC on a dedicated Azure Arc resource group, and optional CloudDeviceExtension session-host onboarding. Supports Create and Existing host-pool modes.'

targetScope = 'subscription'

import { namingConventionConfig, resourceNameForType } from '../../shared/modules/orchestration/naming/naming.bicep'

@allowed([
  'Create'
  'Existing'
])
@description('Optional. Create a new AVD Hybrid control plane or onboard Azure Arc session hosts onto an existing host pool.')
param hostPoolMode string = 'Create'

@description('Optional. Azure region for newly created control-plane resources.')
param location string = deployment().location

@description('Optional. Workload identifier used by the shared FederalAVD naming convention in Create mode.')
param identifier string = 'hybrid'

@description('Optional. Shared FederalAVD naming convention used to derive resource names in Create mode.')
param namingConvention namingConventionConfig = {}

@description('Optional. Tags keyed by Azure resource type.')
param tags object = {}

@description('Conditional. Control-plane resource group name. Required when hostPoolMode is Create and createControlPlaneResourceGroup is false; overrides the generated name when createControlPlaneResourceGroup is true.')
param controlPlaneResourceGroupName string = ''

@description('Optional. Create the control-plane resource group in Create mode.')
param createControlPlaneResourceGroup bool = true

@description('Optional. Explicit name override for the new host pool in Create mode.')
param hostPoolNameOverride string = ''

@allowed([
  'Pooled BreadthFirst'
  'Pooled DepthFirst'
  'Personal Automatic'
  'Personal Direct'
])
@description('Optional. Host pool desktop allocation and load-balancing model in Create mode.')
param hostPoolType string = 'Pooled BreadthFirst'

@minValue(1)
@description('Optional. Maximum concurrent sessions permitted per session host for pooled host pools.')
param maxSessionLimit int = 10

@description('Optional. Configures the new host pool as a validation environment.')
param validationEnvironment bool = false

@description('Optional. Custom RDP properties string for the new host pool.')
param customRdpProperty string = ''

@allowed([
  'Desktop'
  'RemoteApp'
])
@description('Optional. Preferred application group type and type of application group created in Create mode.')
param preferredAppGroupType string = 'Desktop'

@description('Optional. Explicit name override for the new application group in Create mode.')
param applicationGroupNameOverride string = ''

@description('Optional. Friendly name shown in the client for the new application group.')
param applicationGroupFriendlyName string = ''

@description('Optional. Microsoft Entra security group object IDs granted Desktop Virtualization User on the new application group.')
param appGroupSecurityGroups string[] = []

@allowed([
  'Create'
  'Update'
])
@description('Optional. Create a new feed workspace or link the new application group to an existing feed workspace in Create mode.')
param workspaceMode string = 'Create'

@description('Conditional. Existing feed workspace ARM resource ID. Required when hostPoolMode is Create and workspaceMode is Update.')
param existingFeedWorkspaceResourceId string = ''

@description('Optional. Explicit name override for the new feed workspace when workspaceMode is Create.')
param workspaceNameOverride string = ''

@description('Optional. Friendly name shown in the client for the new feed workspace.')
param workspaceFriendlyName string = ''

@description('Optional. Resource group name override for the new feed workspace. Defaults to the control-plane resource group.')
param workspaceResourceGroupName string = ''

@allowed([
  'Update'
  'None'
  'Delete'
])
@description('Optional. Registration token lifecycle action in Create mode. Defaults to None for idempotent redeploys; set Update to generate or rotate a token, or Delete to revoke an active token.')
param registrationTokenOperation string = 'None'

@minValue(1)
@maxValue(648)
@description('Optional. Hours until registration token expires when registrationTokenOperation is Update (1 to 648).')
param registrationTokenExpirationHours int = 24

@allowed([
  'Disabled'
  'Enabled'
  'EnabledForClientsOnly'
  'EnabledForSessionHostsOnly'
])
@description('Optional. Public network access mode for the host pool. Defaults to Enabled when deployHostPoolPrivateEndpoint is false.')
param hostPoolPublicNetworkAccess string = 'Enabled'

@description('Optional. Deploy a private endpoint (groupId connection) for the new host pool. Defaults to false for zero metered resources.')
param deployHostPoolPrivateEndpoint bool = false

@description('Conditional. Existing subnet ARM resource ID for the host-pool private endpoint. Required when deployHostPoolPrivateEndpoint is true.')
param hostPoolPrivateEndpointSubnetResourceId string = ''

@description('Optional. Existing AVD private DNS zone ARM resource ID linked to the host-pool private endpoint.')
param avdPrivateDnsZoneResourceId string = ''

@description('Optional. Existing Log Analytics workspace ARM resource ID for WVDInsights diagnostics. Defaults to empty for zero metered resources.')
param existingLogAnalyticsWorkspaceResourceId string = ''

@description('Conditional. Existing host pool ARM resource ID. Required when hostPoolMode is Existing.')
param existingHostPoolResourceId string = ''

@description('Optional. Assign Reader role to the host pool system-assigned managed identity on the dedicated Azure Arc session-host resource group.')
param assignArcResourceGroupReaderRole bool = true

@description('Optional. Subscription ID containing the dedicated Azure Arc session-host resource group.')
param arcSubscriptionId string = subscription().subscriptionId

@description('Optional. Explicit opt-in required when arcSubscriptionId differs from the deployment subscription.')
param allowCrossSubscriptionArcResourceGroup bool = false

@description('Conditional. Dedicated resource group name containing only Azure Arc-enabled AVD session hosts. Required when assignArcResourceGroupReaderRole is true or arcMachineNames is non-empty.')
param arcResourceGroupName string = ''

@maxLength(100)
@description('Optional. Existing Azure Arc-enabled machine names in arcResourceGroupName to onboard with CloudDeviceExtension (maximum 100 per deployment).')
param arcMachineNames string[] = []

@description('Optional. Value used to force re-execution of CloudDeviceExtension when retrying onboarding.')
param forceUpdateTag string = ''

func isHexChar(c string) bool => contains('0123456789abcdef', toLower(c))

func isGuidFormat(value string) bool => length(value) == 36 && substring(value, 8, 1) == '-' && substring(value, 13, 1) == '-' && substring(value, 18, 1) == '-' && substring(value, 23, 1) == '-' && empty(filter(range(0, 36), i => !contains([8, 13, 18, 23], i) && !isHexChar(substring(value, i, 1))))

func isArmResourceId(resourceId string, provider string, resourceType string) bool => length(split(resourceId, '/')) == 9 && empty(split(resourceId, '/')[0]) && toLower(split(resourceId, '/')[1]) == 'subscriptions' && isGuidFormat(split(resourceId, '/')[2]) && toLower(split(resourceId, '/')[3]) == 'resourcegroups' && !empty(split(resourceId, '/')[4]) && toLower(split(resourceId, '/')[5]) == 'providers' && toLower(split(resourceId, '/')[6]) == toLower(provider) && toLower(split(resourceId, '/')[7]) == toLower(resourceType) && !empty(split(resourceId, '/')[8])

func isSubnetResourceId(subnetResourceId string) bool => length(split(subnetResourceId, '/')) == 11 && empty(split(subnetResourceId, '/')[0]) && toLower(split(subnetResourceId, '/')[1]) == 'subscriptions' && isGuidFormat(split(subnetResourceId, '/')[2]) && toLower(split(subnetResourceId, '/')[3]) == 'resourcegroups' && !empty(split(subnetResourceId, '/')[4]) && toLower(split(subnetResourceId, '/')[5]) == 'providers' && toLower(split(subnetResourceId, '/')[6]) == 'microsoft.network' && toLower(split(subnetResourceId, '/')[7]) == 'virtualnetworks' && !empty(split(subnetResourceId, '/')[8]) && toLower(split(subnetResourceId, '/')[9]) == 'subnets' && !empty(split(subnetResourceId, '/')[10])

var isCreateMode = hostPoolMode == 'Create'
var isExistingMode = hostPoolMode == 'Existing'
var arcTargetRequired = assignArcResourceGroupReaderRole || !empty(arcMachineNames)
var isCrossSubArc = toLower(arcSubscriptionId) != toLower(subscription().subscriptionId)

// Explicit fail(...) invariants (threaded into output so Bicep cannot eliminate checks)
var controlPlaneRgValid = !isCreateMode || createControlPlaneResourceGroup || !empty(controlPlaneResourceGroupName)
  ? true
  : fail('controlPlaneResourceGroupName is required when hostPoolMode is Create and createControlPlaneResourceGroup is false.')

var arcRgValid = !arcTargetRequired || !empty(arcResourceGroupName)
  ? true
  : fail('arcResourceGroupName is required when assignArcResourceGroupReaderRole is true or arcMachineNames is non-empty.')

var arcSubGuidValid = !arcTargetRequired || isGuidFormat(arcSubscriptionId)
  ? true
  : fail('arcSubscriptionId must be a valid GUID.')

var crossSubOptInValid = !arcTargetRequired || !isCrossSubArc || allowCrossSubscriptionArcResourceGroup
  ? true
  : fail('Set allowCrossSubscriptionArcResourceGroup to true to target an Azure Arc resource group in a different subscription.')

var existingHostPoolIdValid = !isExistingMode || isArmResourceId(existingHostPoolResourceId, 'Microsoft.DesktopVirtualization', 'hostPools')
  ? true
  : fail('existingHostPoolResourceId must be a valid Microsoft.DesktopVirtualization/hostPools ARM resource ID when hostPoolMode is Existing.')

var existingFeedWorkspaceIdValid = !isCreateMode || workspaceMode != 'Update' || isArmResourceId(existingFeedWorkspaceResourceId, 'Microsoft.DesktopVirtualization', 'workspaces')
  ? true
  : fail('existingFeedWorkspaceResourceId must be a valid Microsoft.DesktopVirtualization/workspaces ARM resource ID when workspaceMode is Update.')

var peSubnetValid = !isCreateMode || !deployHostPoolPrivateEndpoint || (!empty(hostPoolPrivateEndpointSubnetResourceId) && isSubnetResourceId(hostPoolPrivateEndpointSubnetResourceId))
  ? true
  : fail('hostPoolPrivateEndpointSubnetResourceId must be a valid subnet ARM resource ID when deployHostPoolPrivateEndpoint is true.')

var networkingNoPublicWithoutPeValid = !isCreateMode || deployHostPoolPrivateEndpoint || hostPoolPublicNetworkAccess != 'Disabled'
  ? true
  : fail('hostPoolPublicNetworkAccess cannot be Disabled when deployHostPoolPrivateEndpoint is false.')

var networkingPeRequiresRestrictedPublicValid = !isCreateMode || !deployHostPoolPrivateEndpoint || hostPoolPublicNetworkAccess != 'Enabled'
  ? true
  : fail('When deployHostPoolPrivateEndpoint is true, set hostPoolPublicNetworkAccess to Disabled, EnabledForClientsOnly, or EnabledForSessionHostsOnly.')

var createModeTokenDeleteWithMachinesValid = !isCreateMode || empty(arcMachineNames) || registrationTokenOperation != 'Delete'
  ? true
  : fail('registrationTokenOperation cannot be Delete when onboarding arcMachineNames in Create mode.')

var avdPrivateDnsZoneIdValid = !isCreateMode || !deployHostPoolPrivateEndpoint || empty(avdPrivateDnsZoneResourceId) || isArmResourceId(avdPrivateDnsZoneResourceId, 'Microsoft.Network', 'privateDnsZones')
  ? true
  : fail('avdPrivateDnsZoneResourceId must be a valid Microsoft.Network/privateDnsZones ARM resource ID when specified.')

var logAnalyticsWorkspaceIdValid = !isCreateMode || empty(existingLogAnalyticsWorkspaceResourceId) || isArmResourceId(existingLogAnalyticsWorkspaceResourceId, 'Microsoft.OperationalInsights', 'workspaces')
  ? true
  : fail('existingLogAnalyticsWorkspaceResourceId must be a valid Microsoft.OperationalInsights/workspaces ARM resource ID when specified.')

var arcMachineNamesNonBlankValid = empty(filter(arcMachineNames, n => empty(trim(n))))
  ? true
  : fail('arcMachineNames must not contain blank or whitespace-only entries.')

var normalizedArcMachineNames = map(arcMachineNames, n => toLower(trim(n)))

var arcMachineNamesUniqueValid = length(normalizedArcMachineNames) == length(union(normalizedArcMachineNames, []))
  ? true
  : fail('arcMachineNames must not contain duplicate machine names (case-insensitive).')

var allInputsValid = controlPlaneRgValid && arcRgValid && arcSubGuidValid && crossSubOptInValid && existingHostPoolIdValid && existingFeedWorkspaceIdValid && peSubnetValid && networkingNoPublicWithoutPeValid && networkingPeRequiresRestrictedPublicValid && createModeTokenDeleteWithMachinesValid && avdPrivateDnsZoneIdValid && logAnalyticsWorkspaceIdValid && arcMachineNamesNonBlankValid && arcMachineNamesUniqueValid

// Naming resolution (Create mode only)
var subscriptionNamingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: ''
  location: location
  cloud: environment().name
}

var effectiveControlPlaneResourceGroupName = isCreateMode
  ? (!empty(controlPlaneResourceGroupName)
      ? controlPlaneResourceGroupName
      : resourceNameForType(namingConvention, 'Microsoft.Resources/resourceGroups', '${identifier}-control-plane', subscriptionNamingContext))
  : ''

var effectiveWorkspaceResourceGroupName = isCreateMode
  ? (!empty(workspaceResourceGroupName) ? workspaceResourceGroupName : effectiveControlPlaneResourceGroupName)
  : ''

var cpNamingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: effectiveControlPlaneResourceGroupName
  location: location
  cloud: environment().name
}

var wsNamingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: effectiveWorkspaceResourceGroupName
  location: location
  cloud: environment().name
}

var effectiveHostPoolName = isCreateMode
  ? (!empty(hostPoolNameOverride)
      ? hostPoolNameOverride
      : resourceNameForType(namingConvention, 'Microsoft.DesktopVirtualization/hostPools', identifier, cpNamingContext))
  : ''

var effectiveApplicationGroupName = isCreateMode
  ? (!empty(applicationGroupNameOverride)
      ? applicationGroupNameOverride
      : resourceNameForType(
          namingConvention,
          'Microsoft.DesktopVirtualization/applicationGroups',
          identifier,
          union(cpNamingContext, { namingVariant: preferredAppGroupType })
        ))
  : ''

var effectiveWorkspaceName = isCreateMode && workspaceMode == 'Create'
  ? (!empty(workspaceNameOverride)
      ? workspaceNameOverride
      : resourceNameForType(namingConvention, 'Microsoft.DesktopVirtualization/workspaces', identifier, wsNamingContext))
  : ''

var effectiveHostPoolPrivateEndpointName = isCreateMode && deployHostPoolPrivateEndpoint
  ? resourceNameForType(namingConvention, 'Microsoft.Network/privateEndpoints', '${identifier}-connection', cpNamingContext)
  : ''

var effectiveHostPoolPrivateEndpointNicName = isCreateMode && deployHostPoolPrivateEndpoint
  ? resourceNameForType(namingConvention, 'Microsoft.Network/networkInterfaces', '${identifier}-connection-pe', cpNamingContext)
  : ''

var existingHostPoolSegments = split(existingHostPoolResourceId, '/')
var canReadExistingHostPool = isExistingMode && existingHostPoolIdValid

resource existingHostPool 'Microsoft.DesktopVirtualization/hostPools@2025-10-10' existing = if (canReadExistingHostPool) {
  name: canReadExistingHostPool ? existingHostPoolSegments[8] : 'placeholder'
  scope: resourceGroup(
    canReadExistingHostPool ? existingHostPoolSegments[2] : subscription().subscriptionId,
    canReadExistingHostPool ? existingHostPoolSegments[4] : 'placeholder'
  )
}

var existingHostPoolPrincipalId = canReadExistingHostPool ? (existingHostPool!.?identity.?principalId ?? '') : ''
var validatedExistingPrincipalId = isExistingMode && assignArcResourceGroupReaderRole && empty(existingHostPoolPrincipalId)
  ? fail('The existing host pool does not have a system-assigned managed identity. Enable managed identity on the host pool or set assignArcResourceGroupReaderRole to false.')
  : existingHostPoolPrincipalId

var readerRoleDefinitionId = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'

module controlPlaneResourceGroup '../../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = if (isCreateMode && createControlPlaneResourceGroup) {
  params: {
    name: allInputsValid ? effectiveControlPlaneResourceGroupName : ''
    location: location
    tags: tags[?'Microsoft.Resources/resourceGroups'] ?? {}
  }
}

module controlPlane './modules/controlPlane.bicep' = if (isCreateMode) {
  params: {
    location: location
    controlPlaneResourceGroupName: allInputsValid ? effectiveControlPlaneResourceGroupName : ''
    workspaceResourceGroupName: effectiveWorkspaceResourceGroupName
    hostPoolName: effectiveHostPoolName
    hostPoolType: hostPoolType
    maxSessionLimit: maxSessionLimit
    validationEnvironment: validationEnvironment
    customRdpProperty: customRdpProperty
    preferredAppGroupType: preferredAppGroupType
    registrationTokenOperation: registrationTokenOperation
    registrationTokenExpirationHours: registrationTokenExpirationHours
    applicationGroupName: effectiveApplicationGroupName
    applicationGroupFriendlyName: applicationGroupFriendlyName
    appGroupSecurityGroups: appGroupSecurityGroups
    workspaceMode: workspaceMode
    existingFeedWorkspaceResourceId: existingFeedWorkspaceResourceId
    workspaceName: effectiveWorkspaceName
    workspaceFriendlyName: workspaceFriendlyName
    hostPoolPublicNetworkAccess: hostPoolPublicNetworkAccess
    deployHostPoolPrivateEndpoint: deployHostPoolPrivateEndpoint
    hostPoolPrivateEndpointSubnetResourceId: hostPoolPrivateEndpointSubnetResourceId
    hostPoolPrivateEndpointName: effectiveHostPoolPrivateEndpointName
    hostPoolPrivateEndpointNicName: effectiveHostPoolPrivateEndpointNicName
    avdPrivateDnsZoneResourceId: avdPrivateDnsZoneResourceId
    existingLogAnalyticsWorkspaceResourceId: existingLogAnalyticsWorkspaceResourceId
    tags: tags
  }
  dependsOn: [controlPlaneResourceGroup]
}

module arcResourceGroupReaderRole '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = if (assignArcResourceGroupReaderRole) {
  scope: resourceGroup(
    allInputsValid ? arcSubscriptionId : subscription().subscriptionId,
    allInputsValid ? arcResourceGroupName : ''
  )
  params: {
    roleDefinitionId: readerRoleDefinitionId
    principalId: isCreateMode ? controlPlane!.outputs.hostPoolPrincipalId : validatedExistingPrincipalId
    principalType: 'ServicePrincipal'
    assignmentDescription: 'Allows the AVD Hybrid host pool managed identity to read Azure Arc session-host resources in this dedicated resource group.'
  }
}

module arcSessionHostExtensions './modules/arcSessionHostExtensions.bicep' = if (!empty(arcMachineNames)) {
  scope: resourceGroup(
    allInputsValid ? arcSubscriptionId : subscription().subscriptionId,
    allInputsValid ? arcResourceGroupName : ''
  )
  params: {
    hostPoolResourceId: isCreateMode ? controlPlane!.outputs.hostPoolResourceId : existingHostPoolResourceId
    arcMachineNames: arcMachineNames
    tags: tags[?'Microsoft.HybridCompute/machines/extensions'] ?? {}
    forceUpdateTag: forceUpdateTag
  }
  dependsOn: [
    arcResourceGroupReaderRole
  ]
}

@description('Resource ID of the created or target AVD host pool.')
output hostPoolResourceId string = allInputsValid
  ? (isCreateMode ? controlPlane!.outputs.hostPoolResourceId : existingHostPoolResourceId)
  : ''
@description('Microsoft Entra principal ID of the host pool system-assigned managed identity, or an empty string if absent.')
output hostPoolPrincipalId string = isCreateMode
  ? controlPlane!.outputs.hostPoolPrincipalId
  : existingHostPoolPrincipalId
@description('Resource ID of the created application group, or an empty string in Existing mode.')
output applicationGroupResourceId string = isCreateMode ? controlPlane!.outputs.applicationGroupResourceId : ''
@description('Resource ID of the created or updated feed workspace, or an empty string in Existing mode.')
output workspaceResourceId string = isCreateMode ? controlPlane!.outputs.workspaceResourceId : ''
@description('Resource ID of the host-pool private endpoint, or an empty string when not deployed.')
output hostPoolPrivateEndpointResourceId string = isCreateMode ? controlPlane!.outputs.hostPoolPrivateEndpointResourceId : ''
@description('Resource ID of the Reader role assignment on the dedicated Azure Arc resource group, or an empty string when skipped.')
output arcReaderRoleAssignmentResourceId string = assignArcResourceGroupReaderRole ? arcResourceGroupReaderRole!.outputs.resourceId : ''
@description('Number of Azure Arc session hosts targeted by CloudDeviceExtension deployment.')
output enrolledMachineCount int = !empty(arcMachineNames) ? arcSessionHostExtensions!.outputs.enrolledMachineCount : 0
@description('Resource IDs of the deployed CloudDeviceExtension resources.')
output extensionResourceIds string[] = !empty(arcMachineNames) ? arcSessionHostExtensions!.outputs.extensionResourceIds : []
