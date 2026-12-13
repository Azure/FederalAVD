targetScope = 'subscription'

import { namingConventionConfig, resourceNameForType } from '../../shared/modules/orchestration/naming/naming.bicep'
import { vmApplicationAssignmentType } from '../../shared/modules/orchestration/sessionHostPolicy/vmApplicationTypes.bicep'

@description('Optional. Shared FederalAVD naming convention used to generate resource names.')
param namingConvention namingConventionConfig = {}

@description('Required. Azure region for the policy assignment managed identity.')
param location string

@description('Required. Dedicated resource group containing the session host VMs to govern. Every VM in this resource group is in scope.')
param targetResourceGroupName string

@description('Optional override. Leave empty to generate the identity name using namingConvention.')
param policyIdentityName string = ''

@maxLength(25)
@description('Optional. Authoritative ordered VM Application list assigned to every VM in the target resource group. Leave empty to omit this capability.')
param vmApplications vmApplicationAssignmentType[] = []

@description('Optional. Deploy Azure Monitor Agent and associate the selected Data Collection Rule and optional Data Collection Endpoint.')
param enableMonitoring bool = false

@description('Conditional. Data Collection Rule resource ID. Required when enableMonitoring is true.')
param dataCollectionRuleResourceId string = ''

@description('Optional. Data Collection Endpoint resource ID associated when monitoring is enabled.')
param dataCollectionEndpointResourceId string = ''

@description('Optional. Deploy Guest Attestation to eligible Trusted Launch and Confidential VMs.')
param enableGuestAttestation bool = false

@description('Optional. Disable public network and export access on managed disks in the target resource group.')
param enableManagedDiskNetworkAccess bool = false

@description('Optional. Enforce encryption at host. Existing VMs require deallocation and a supported VM size; false leaves the setting unmanaged.')
param encryptionAtHost bool = false

@description('Optional. Existing Disk Encryption Set assigned to VM OS disks. The set and its key permissions must already be configured.')
param diskEncryptionSetResourceId string = ''

@description('Optional. Existing managed Availability Set assigned at VM creation only. Existing VMs cannot be moved into the set.')
param availabilitySetResourceId string = ''

@description('Optional. Enable accelerated networking on NICs in the dedicated resource group. Requires supported VMs and operator-managed deallocation for existing hosts.')
param enableAcceleratedNetworking bool = false

@minValue(0)
@maxValue(4095)
@description('Optional. Minimum OS disk capacity in GiB on VM creation/update requests, with dedicated Windows partition expansion. Zero leaves sizing unmanaged. Never shrinks disks or manages VM power state.')
param diskSizeGB int = 0

@description('Optional. Expand available Windows system-partition space without requiring a target capacity. Positive diskSizeGB also enables expansion.')
param enableOsDiskExpansion bool = false

@description('Optional. Create or update a deterministic policy remediation task for existing noncompliant VMs.')
param createRemediation bool = false

@description('Optional. Stable owner label recorded on the shared deterministic policy assignment.')
param ownerId string = 'FederalAVD-StandaloneSessionHostPolicy'

var atLeastOneCapabilityEnabled = !empty(vmApplications) || enableMonitoring || enableGuestAttestation || enableManagedDiskNetworkAccess || encryptionAtHost || !empty(diskEncryptionSetResourceId) || !empty(availabilitySetResourceId) || enableAcceleratedNetworking || diskSizeGB > 0 || enableOsDiskExpansion
  ? true
  : fail('Select at least one policy capability: VM Applications, monitoring, Guest Attestation, managed-disk isolation, encryption at host, Disk Encryption Set, Availability Set, accelerated networking, or OS disk sizing.')
var monitoringConfigurationIsValid = !enableMonitoring || !empty(dataCollectionRuleResourceId)
  ? true
  : fail('dataCollectionRuleResourceId is required when enableMonitoring is true.')
var ownershipTagName = 'FederalAVD-SessionHostPolicy-Owner'

resource targetResourceGroup 'Microsoft.Resources/resourceGroups@2024-03-01' existing = {
  name: targetResourceGroupName
}

var existingOwnerId = targetResourceGroup.tags[?ownershipTagName] ?? ''
var ownershipIsValid = empty(existingOwnerId) || existingOwnerId == ownerId
  ? true
  : fail('The target resource group is already managed by session-host policy owner "${existingOwnerId}". Use that ownerId or remove the existing policy deployment before assigning a new owner.')
var policyIdentityNamingContext = {
  subscriptionId: subscription().subscriptionId
  resourceGroupName: targetResourceGroupName
  location: location
  cloud: environment().name
}
var generatedPolicyIdentityName = resourceNameForType(
  namingConvention,
  'Microsoft.ManagedIdentity/userAssignedIdentities',
  'session-host-policy-remediation',
  policyIdentityNamingContext
)
var resolvedPolicyIdentityName = !empty(policyIdentityName) ? policyIdentityName : generatedPolicyIdentityName

module policyOwnershipTag '../../shared/modules/resourceModules/resources/resourceGroups/deploy.bicep' = {
  params: {
    name: targetResourceGroupName
    location: targetResourceGroup.location
    tags: union(targetResourceGroup.tags ?? {}, {
      '${ownershipTagName}': ownershipIsValid && atLeastOneCapabilityEnabled ? ownerId : ownerId
    })
  }
}

module policyIdentity '../../shared/modules/resourceModules/managedIdentity/userAssignedIdentities/deploy.bicep' = {
  scope: resourceGroup(targetResourceGroupName)
  params: {
    name: resolvedPolicyIdentityName
    location: location
  }
}

module systemIdentityPolicyDefinition '../../shared/modules/orchestration/sessionHostPolicy/modules/systemAssignedIdentity.policyDefinition.bicep' = if (enableMonitoring) {
  params: {}
}

module vmApplicationPolicy '../../shared/modules/orchestration/sessionHostPolicy/vmApplications.bicep' = if (!empty(vmApplications)) {
  params: {
    location: location
    targetResourceGroupName: targetResourceGroupName
    policyIdentityResourceId: policyIdentity.outputs.resourceId
    policyIdentityPrincipalId: policyIdentity.outputs.principalId
    vmApplications: vmApplications
    createRemediation: createRemediation
    manageVirtualMachineContributorRole: true
    ownerId: ownerId
  }
  dependsOn: [policyOwnershipTag]
}

module monitoringPolicy '../../shared/modules/orchestration/sessionHostPolicy/monitoring.bicep' = if (enableMonitoring) {
  params: {
    location: location
    targetResourceGroupName: targetResourceGroupName
    policyIdentityResourceId: policyIdentity.outputs.resourceId
    policyIdentityPrincipalId: policyIdentity.outputs.principalId
    systemIdentityPolicyDefinitionResourceId: systemIdentityPolicyDefinition!.outputs.policyDefinitionResourceId
    dataCollectionRuleResourceId: monitoringConfigurationIsValid ? dataCollectionRuleResourceId : dataCollectionRuleResourceId
    dataCollectionEndpointResourceId: dataCollectionEndpointResourceId
    assignSystemIdentityPolicy: true
    createRemediation: createRemediation
    ownerId: ownerId
  }
  dependsOn: [policyOwnershipTag]
}

module guestAttestationPolicy '../../shared/modules/orchestration/sessionHostPolicy/guestAttestation.bicep' = if (enableGuestAttestation) {
  params: {
    location: location
    targetResourceGroupName: targetResourceGroupName
    policyIdentityResourceId: policyIdentity.outputs.resourceId
    policyIdentityPrincipalId: policyIdentity.outputs.principalId
    createRemediation: createRemediation
    ownerId: ownerId
  }
  dependsOn: [policyOwnershipTag]
}

module managedDiskNetworkAccessPolicy '../../shared/modules/orchestration/sessionHostPolicy/managedDiskNetworkAccess.bicep' = if (enableManagedDiskNetworkAccess) {
  params: {
    location: location
    targetResourceGroupName: targetResourceGroupName
    policyIdentityResourceId: policyIdentity.outputs.resourceId
    policyIdentityPrincipalId: policyIdentity.outputs.principalId
    createAssignment: true
    createRemediation: createRemediation
    ownerId: ownerId
  }
  dependsOn: [policyOwnershipTag]
}

module creationSettingsVirtualMachineContributor '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = if (encryptionAtHost || diskSizeGB > 0 || enableOsDiskExpansion || !empty(diskEncryptionSetResourceId) || !empty(availabilitySetResourceId)) {
  scope: resourceGroup(targetResourceGroupName)
  params: {
    roleDefinitionId: '9980e02c-c2be-4d73-94e8-173b1dc7cf3c'
    principalId: policyIdentity.outputs.principalId
    principalType: 'ServicePrincipal'
    assignmentDescription: 'Allows Azure Policy to configure session host compute settings and OS disks.'
  }
  dependsOn: [policyOwnershipTag]
}

module creationSettingsPolicy '../../shared/modules/orchestration/sessionHostPolicy/creationSettings.bicep' = if (encryptionAtHost || diskSizeGB > 0 || enableOsDiskExpansion || !empty(diskEncryptionSetResourceId) || !empty(availabilitySetResourceId) || enableAcceleratedNetworking) {
  params: {
    location: location
    targetResourceGroupName: targetResourceGroupName
    policyIdentityResourceId: policyIdentity.outputs.resourceId
    policyIdentityPrincipalId: policyIdentity.outputs.principalId
    ownerId: ownerId
    encryptionAtHost: encryptionAtHost
    diskSizeGB: diskSizeGB
    diskEncryptionSetResourceId: diskEncryptionSetResourceId
    availabilitySetResourceId: availabilitySetResourceId
    enableAcceleratedNetworking: enableAcceleratedNetworking
    enableOsDiskExpansion: enableOsDiskExpansion || diskSizeGB > 0
  }
  dependsOn: [policyOwnershipTag, creationSettingsVirtualMachineContributor]
}

module creationSettingsRemediation '../../shared/modules/orchestration/sessionHostPolicy/creationSettingsRemediation.bicep' = if (createRemediation && (encryptionAtHost || diskSizeGB > 0 || enableOsDiskExpansion || !empty(diskEncryptionSetResourceId) || enableAcceleratedNetworking)) {
  scope: resourceGroup(targetResourceGroupName)
  params: {
    encryptionAtHost: encryptionAtHost
    diskSizeGB: diskSizeGB
    configureDiskEncryptionSet: !empty(diskEncryptionSetResourceId)
    enableAcceleratedNetworking: enableAcceleratedNetworking
    enableOsDiskExpansion: enableOsDiskExpansion || diskSizeGB > 0
  }
  dependsOn: [creationSettingsPolicy]
}

output policyIdentityResourceId string = policyIdentity.outputs.resourceId
output vmApplicationPolicyDefinitionResourceId string = !empty(vmApplications) ? vmApplicationPolicy!.outputs.policyDefinitionResourceId : ''
output vmApplicationPolicyAssignmentResourceId string = !empty(vmApplications) ? vmApplicationPolicy!.outputs.policyAssignmentResourceId : ''
output vmApplicationRemediationResourceId string = !empty(vmApplications) ? vmApplicationPolicy!.outputs.remediationResourceId : ''
output monitoringPolicyAssignmentResourceId string = enableMonitoring ? monitoringPolicy!.outputs.monitoringPolicyAssignmentResourceId : ''
output monitoringRemediationResourceIds string[] = enableMonitoring ? monitoringPolicy!.outputs.remediationResourceIds : []
output guestAttestationPolicyAssignmentResourceId string = enableGuestAttestation ? guestAttestationPolicy!.outputs.policyAssignmentResourceId : ''
output guestAttestationRemediationResourceId string = enableGuestAttestation ? guestAttestationPolicy!.outputs.remediationResourceId : ''
output managedDiskNetworkAccessPolicyAssignmentResourceId string = enableManagedDiskNetworkAccess ? managedDiskNetworkAccessPolicy!.outputs.policyAssignmentResourceId : ''
output managedDiskNetworkAccessRemediationResourceId string = enableManagedDiskNetworkAccess ? managedDiskNetworkAccessPolicy!.outputs.remediationResourceId : ''
output targetResourceGroupResourceId string = targetResourceGroup.id
output sessionHostComputePolicyAssignmentResourceId string = encryptionAtHost ? creationSettingsPolicy!.outputs.sessionHostComputePolicyAssignmentResourceId : ''
output diskEncryptionSetPolicyAssignmentResourceId string = !empty(diskEncryptionSetResourceId) ? creationSettingsPolicy!.outputs.diskEncryptionSetPolicyAssignmentResourceId : ''
output availabilitySetPolicyAssignmentResourceId string = !empty(availabilitySetResourceId) ? creationSettingsPolicy!.outputs.availabilitySetPolicyAssignmentResourceId : ''
output acceleratedNetworkingPolicyAssignmentResourceId string = enableAcceleratedNetworking ? creationSettingsPolicy!.outputs.acceleratedNetworkingPolicyAssignmentResourceId : ''
output osDiskSizingPolicyAssignmentResourceId string = diskSizeGB > 0 || enableOsDiskExpansion ? creationSettingsPolicy!.outputs.osDiskSizingPolicyAssignmentResourceId : ''
output creationSettingsRemediationResourceIds string[] = createRemediation && (encryptionAtHost || diskSizeGB > 0 || enableOsDiskExpansion || !empty(diskEncryptionSetResourceId) || enableAcceleratedNetworking) ? creationSettingsRemediation!.outputs.remediationResourceIds : []
