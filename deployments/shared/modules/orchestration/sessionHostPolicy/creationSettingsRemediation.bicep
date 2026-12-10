metadata name = 'Session host compute remediation'
metadata description = 'Creates selected compute and disk policy remediation tasks.'

targetScope = 'resourceGroup'

@description('Optional. Remediate Encryption at Host.')
param encryptionAtHost bool = false
@minValue(0)
@maxValue(4095)
@description('Optional. Positive minimum OS disk capacity selects VM disk-size remediation.')
param diskSizeGB int = 0
@description('Optional. Remediate the assigned Disk Encryption Set.')
param configureDiskEncryptionSet bool = false
@description('Optional. Remediate accelerated networking.')
param enableAcceleratedNetworking bool = false
@description('Optional. Remediate Windows partition expansion, including without a capacity target.')
param enableOsDiskExpansion bool = false

var remediationTasks = concat(
  encryptionAtHost ? [{
    name: 'avd-sh-compute'
    assignmentName: 'avd-sh-compute'
    referenceId: ''
  }] : [],
  configureDiskEncryptionSet ? [{
    name: 'avd-sh-disk-encryption'
    assignmentName: 'avd-sh-disk-encryption'
    referenceId: ''
  }] : [],
  enableAcceleratedNetworking ? [{
    name: 'avd-sh-accelerated-network'
    assignmentName: 'avd-sh-accelerated-network'
    referenceId: ''
  }] : [],
  diskSizeGB > 0 ? [{
    name: 'avd-sh-os-disk-size'
    assignmentName: 'avd-sh-os-disk-sizing'
    referenceId: 'configureVmOsDiskSize'
  }] : [],
  enableOsDiskExpansion ? [{
    name: 'avd-sh-os-disk-expand'
    assignmentName: 'avd-sh-os-disk-sizing'
    referenceId: 'expandWindowsOsPartition'
  }] : []
)

module remediations 'modules/remediation.bicep' = [for task in remediationTasks: {
  params: {
    name: task.name
    policyAssignmentId: resourceId('Microsoft.Authorization/policyAssignments', task.assignmentName)
    policyDefinitionReferenceId: task.referenceId
  }
}]

@description('Resource IDs of the selected remediation tasks.')
output remediationResourceIds string[] = [for task in remediationTasks: resourceId('Microsoft.PolicyInsights/remediations', task.name)]