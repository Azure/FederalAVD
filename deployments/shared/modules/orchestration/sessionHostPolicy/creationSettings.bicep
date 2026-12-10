metadata name = 'Session host creation settings policy orchestration'
metadata description = 'Composes session-host compute, placement, network, and disk policies.'

// Both consumers share policy definitions and deterministic assignments. Callers grant
// VM Contributor before invoking this module. Explicit remediation task creation lives
// in creationSettingsRemediation.bicep so automated pools do not embed unused templates.

targetScope = 'subscription'

// Availability-set placement is creation-time only and must never be remediated onto existing VMs.
// Callers own VM compatibility, maintenance windows, existing DES/key permissions and resource placement.
// Dedicated partition expansion is shared by standalone and automated host pools.

@description('Required. Region for policy assignments.')
param location string
@description('Required. Existing dedicated session-host resource group, including its NICs and managed disks.')
param targetResourceGroupName string
@description('Required. Existing policy remediation identity resource ID.')
param policyIdentityResourceId string
@description('Required. Principal ID of the policy remediation identity.')
param policyIdentityPrincipalId string
@description('Required. Stable assignment ownership label.')
param ownerId string
@description('Optional. Enforce encryption at host; false leaves the setting unmanaged.')
param encryptionAtHost bool = false
@minValue(0)
@maxValue(4095)
@description('Optional. Minimum OS disk size in GiB; zero leaves sizing unmanaged. Disks are never shrunk.')
param diskSizeGB int = 0
@description('Optional. Existing Disk Encryption Set for VM OS disks.')
param diskEncryptionSetResourceId string = ''
@description('Optional. Existing managed Availability Set for new VMs only.')
param availabilitySetResourceId string = ''
@description('Optional. Enforce accelerated networking on NICs in the target resource group.')
param enableAcceleratedNetworking bool = false
@description('Optional. Expand available Windows system-partition space, independently of whether a positive disk target is selected.')
param enableOsDiskExpansion bool = false

var configureCompute = encryptionAtHost || diskSizeGB > 0 || enableOsDiskExpansion
var configureOsDiskExpansion = enableOsDiskExpansion
var configureOsDiskSizing = diskSizeGB > 0 || configureOsDiskExpansion
var computeDefinitionName = 'avdSessionHostCompute-Modify'
var diskEncryptionSetDefinitionName = 'avdSessionHostDiskEncryptionSet-Modify'
var availabilitySetDefinitionName = 'avdSessionHostAvailabilitySet-Modify'
var acceleratedNetworkingDefinitionName = 'avdSessionHostAcceleratedNetworking-Modify'
var osDiskSizingInitiativeName = 'avdSessionHostOsDiskSizing'

module networkContributor '../../resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = if (enableAcceleratedNetworking) {
  scope: resourceGroup(targetResourceGroupName)
  params: {
    roleDefinitionId: '4d97b98b-1d4f-4787-a291-c67834d212e7'
    principalId: policyIdentityPrincipalId
    principalType: 'ServicePrincipal'
    assignmentDescription: 'Allows Azure Policy to enforce network interface settings for AVD session hosts.'
  }
}

module sessionHostComputePolicyDefinition 'modules/sessionHostCompute.policyDefinition.bicep' = if (configureCompute) { params: { policyDefinitionName: computeDefinitionName } }
module diskEncryptionSetPolicyDefinition 'modules/virtualMachine-diskEncryptionSet.policyDefinition.bicep' = if (!empty(diskEncryptionSetResourceId)) { params: { policyDefinitionName: diskEncryptionSetDefinitionName } }
module availabilitySetPolicyDefinition 'modules/virtualMachine-availabilitySet.policyDefinition.bicep' = if (!empty(availabilitySetResourceId)) { params: { policyDefinitionName: availabilitySetDefinitionName } }
module acceleratedNetworkingPolicyDefinition 'modules/networkInterfaceAcceleratedNetworking.policyDefinition.bicep' = if (enableAcceleratedNetworking) { params: { policyDefinitionName: acceleratedNetworkingDefinitionName } }
module osDiskExpansionPolicyDefinition 'modules/osDiskExpansion.policyDefinition.bicep' = if (configureOsDiskSizing) { params: {} }
module osDiskSizingInitiative 'modules/osDiskSizing.policySetDefinition.bicep' = if (configureOsDiskSizing) {
  params: {
    policySetDefinitionName: osDiskSizingInitiativeName
    sessionHostComputePolicyDefinitionResourceId: sessionHostComputePolicyDefinition!.outputs.policyDefinitionResourceId
    osDiskExpansionPolicyDefinitionResourceId: osDiskExpansionPolicyDefinition!.outputs.policyDefinitionResourceId
  }
}

var assignments = concat(
  encryptionAtHost ? [{
    name: 'avd-sh-compute'
    policyDefinitionResourceId: subscriptionResourceId('Microsoft.Authorization/policyDefinitions', computeDefinitionName)
    displayName: 'Configure AVD session host Encryption at Host'
    description: 'Enforces encryption at host during VM creation or update, independently of OS disk sizing.'
    parameters: {
      effect: { value: 'Modify' }
      encryptionAtHost: { value: encryptionAtHost }
      diskSizeGB: { value: 0 }
    }
    nonComplianceMessage: 'Session host virtual machines must use the selected compute settings.'
  }] : [],
  !empty(diskEncryptionSetResourceId) ? [{
    name: 'avd-sh-disk-encryption'
    policyDefinitionResourceId: subscriptionResourceId('Microsoft.Authorization/policyDefinitions', diskEncryptionSetDefinitionName)
    displayName: 'Configure AVD session host Disk Encryption Set'
    description: 'Assigns the selected Disk Encryption Set to session host OS disks during creation or update.'
    parameters: {
      effect: { value: 'Modify' }
      diskEncryptionSetResourceId: { value: diskEncryptionSetResourceId }
    }
    nonComplianceMessage: 'Session host OS disks must use the selected Disk Encryption Set.'
  }] : [],
  !empty(availabilitySetResourceId) ? [{
    name: 'avd-sh-availability-set'
    policyDefinitionResourceId: subscriptionResourceId('Microsoft.Authorization/policyDefinitions', availabilitySetDefinitionName)
    displayName: 'Assign AVD session hosts to the managed Availability Set'
    description: 'Assigns new session host VMs to the selected managed Availability Set. Existing VMs require recreation.'
    parameters: {
      effect: { value: 'Modify' }
      availabilitySetResourceId: { value: availabilitySetResourceId }
    }
    nonComplianceMessage: 'Session host virtual machines must use the selected managed Availability Set.'
  }] : [],
  enableAcceleratedNetworking ? [{
    name: 'avd-sh-accelerated-network'
    policyDefinitionResourceId: subscriptionResourceId('Microsoft.Authorization/policyDefinitions', acceleratedNetworkingDefinitionName)
    displayName: 'Configure accelerated networking on AVD session hosts'
    description: 'Enables accelerated networking on session host network interfaces during creation or update.'
    parameters: {
      effect: { value: 'Modify' }
      enableAcceleratedNetworking: { value: true }
    }
    nonComplianceMessage: 'Session host network interfaces must enable accelerated networking.'
  }] : [],
  configureOsDiskSizing ? [{
    name: 'avd-sh-os-disk-sizing'
    policyDefinitionResourceId: subscriptionResourceId('Microsoft.Authorization/policySetDefinitions', osDiskSizingInitiativeName)
    displayName: 'Configure AVD session host OS disk sizing'
    description: 'Sets VM-request OS disk capacity with optional dedicated Windows partition expansion.'
    parameters: {
      diskSizeGB: { value: diskSizeGB }
      partitionExpansionEffect: { value: configureOsDiskExpansion ? 'DeployIfNotExists' : 'Disabled' }
    }
    nonComplianceMessage: 'Session host OS disk sizing and selected partition expansion must complete.'
  }] : []
)
var assignmentNames = concat(
  encryptionAtHost ? ['avd-sh-compute'] : [],
  !empty(diskEncryptionSetResourceId) ? ['avd-sh-disk-encryption'] : [],
  !empty(availabilitySetResourceId) ? ['avd-sh-availability-set'] : [],
  enableAcceleratedNetworking ? ['avd-sh-accelerated-network'] : [],
  configureOsDiskSizing ? ['avd-sh-os-disk-sizing'] : []
)

module policyAssignments 'modules/policyAssignment.bicep' = [for (name, index) in assignmentNames: {
  scope: resourceGroup(targetResourceGroupName)
  params: {
    name: name
    location: location
    policyIdentityResourceId: policyIdentityResourceId
    policyDefinitionResourceId: assignments[index].policyDefinitionResourceId
    displayName: assignments[index].displayName
    description: assignments[index].description
    parameters: assignments[index].parameters
    nonComplianceMessage: assignments[index].nonComplianceMessage
    ownerId: ownerId
  }
  dependsOn: [
    networkContributor
    sessionHostComputePolicyDefinition
    diskEncryptionSetPolicyDefinition
    availabilitySetPolicyDefinition
    acceleratedNetworkingPolicyDefinition
    osDiskSizingInitiative
  ]
}]

@description('Encryption at Host assignment ID, or empty when unmanaged.')
output sessionHostComputePolicyAssignmentResourceId string = encryptionAtHost ? resourceId(subscription().subscriptionId, targetResourceGroupName, 'Microsoft.Authorization/policyAssignments', 'avd-sh-compute') : ''
@description('Disk Encryption Set assignment ID, or empty when unmanaged.')
output diskEncryptionSetPolicyAssignmentResourceId string = !empty(diskEncryptionSetResourceId) ? resourceId(subscription().subscriptionId, targetResourceGroupName, 'Microsoft.Authorization/policyAssignments', 'avd-sh-disk-encryption') : ''
@description('Availability Set assignment ID, or empty when unmanaged.')
output availabilitySetPolicyAssignmentResourceId string = !empty(availabilitySetResourceId) ? resourceId(subscription().subscriptionId, targetResourceGroupName, 'Microsoft.Authorization/policyAssignments', 'avd-sh-availability-set') : ''
@description('Accelerated networking assignment ID, or empty when unmanaged.')
output acceleratedNetworkingPolicyAssignmentResourceId string = enableAcceleratedNetworking ? resourceId(subscription().subscriptionId, targetResourceGroupName, 'Microsoft.Authorization/policyAssignments', 'avd-sh-accelerated-network') : ''
@description('OS disk initiative assignment ID, or empty when unmanaged.')
output osDiskSizingPolicyAssignmentResourceId string = configureOsDiskSizing ? resourceId(subscription().subscriptionId, targetResourceGroupName, 'Microsoft.Authorization/policyAssignments', 'avd-sh-os-disk-sizing') : ''
