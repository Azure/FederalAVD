metadata name = 'AVD Hybrid Arc session-host extensions'
metadata description = 'Deploys Microsoft.AzureVirtualDesktop.CloudDeviceExtension onto existing Azure Arc-enabled machines using the target host pool registration token via listRegistrationTokens().'

targetScope = 'resourceGroup'

@description('Required. Full ARM resource ID of the target AVD host pool.')
param hostPoolResourceId string

@maxLength(100)
@description('Required. Names of existing Azure Arc-enabled machines in the target resource group to onboard (maximum 100 per deployment).')
param arcMachineNames string[]

@description('Optional. Tags applied to each CloudDeviceExtension resource.')
param tags object = {}

@description('Optional. Value used to force re-execution of the extension when retrying onboarding.')
param forceUpdateTag string = ''

func isHexChar(c string) bool => contains('0123456789abcdef', toLower(c))

func isGuidFormat(value string) bool => length(value) == 36 && substring(value, 8, 1) == '-' && substring(value, 13, 1) == '-' && substring(value, 18, 1) == '-' && substring(value, 23, 1) == '-' && empty(filter(range(0, 36), i => !contains([8, 13, 18, 23], i) && !isHexChar(substring(value, i, 1))))

var hostPoolSegments = split(hostPoolResourceId, '/')
var hostPoolIdIsValid = length(hostPoolSegments) == 9 && empty(hostPoolSegments[0]) && toLower(hostPoolSegments[1]) == 'subscriptions' && isGuidFormat(hostPoolSegments[2]) && toLower(hostPoolSegments[3]) == 'resourcegroups' && !empty(hostPoolSegments[4]) && toLower(hostPoolSegments[5]) == 'providers' && toLower(hostPoolSegments[6]) == 'microsoft.desktopvirtualization' && toLower(hostPoolSegments[7]) == 'hostpools' && !empty(hostPoolSegments[8])
  ? true
  : fail('hostPoolResourceId must be a valid Microsoft.DesktopVirtualization/hostPools ARM resource ID.')

var arcMachineNamesNonBlankValid = empty(filter(arcMachineNames, n => empty(trim(n))))
  ? true
  : fail('arcMachineNames must not contain blank or whitespace-only entries.')

var normalizedArcMachineNames = map(arcMachineNames, n => toLower(trim(n)))

var arcMachineNamesUniqueValid = length(normalizedArcMachineNames) == length(union(normalizedArcMachineNames, []))
  ? true
  : fail('arcMachineNames must not contain duplicate machine names (case-insensitive).')

var inputsValid = hostPoolIdIsValid && arcMachineNamesNonBlankValid && arcMachineNamesUniqueValid

resource arcMachines 'Microsoft.HybridCompute/machines@2024-07-10' existing = [
  for machineName in arcMachineNames: {
    name: machineName
  }
]

// Delegate per-machine extension deployment so each extension inherits arcMachines[i].location
// (Bicep BCP120 prohibits direct runtime location lookup on the resource declaration itself)
// and reads the registration token directly into protectedSettings without any token parameter.
module cloudDeviceExtensions './arcMachineExtension.bicep' = [
  for (machineName, i) in arcMachineNames: {
    params: {
      machineName: machineName
      location: arcMachines[i].location
      hostPoolResourceId: inputsValid ? hostPoolResourceId : ''
      tags: tags
      forceUpdateTag: forceUpdateTag
    }
  }
]

@description('Number of Azure Arc session hosts targeted by this deployment.')
output enrolledMachineCount int = inputsValid ? length(arcMachineNames) : 0
@description('Resource IDs of the deployed CloudDeviceExtension resources.')
output extensionResourceIds string[] = [for (machineName, i) in arcMachineNames: cloudDeviceExtensions[i].outputs.extensionResourceId]
