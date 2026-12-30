metadata name = 'AVD Hybrid Arc machine extension'
metadata description = 'Deploys Microsoft.AzureVirtualDesktop.CloudDeviceExtension onto a single existing Azure Arc-enabled machine using the target host pool registration token via listRegistrationTokens().'

targetScope = 'resourceGroup'

@description('Required. Name of the existing Azure Arc-enabled machine in the target resource group.')
param machineName string

@description('Required. Azure region of the target Azure Arc-enabled machine.')
param location string

@description('Required. Full ARM resource ID of the target AVD host pool.')
param hostPoolResourceId string

@description('Optional. Tags applied to the CloudDeviceExtension resource.')
param tags object = {}

@description('Optional. Value used to force re-execution of the extension when retrying onboarding.')
param forceUpdateTag string = ''

var hostPoolSegments = split(hostPoolResourceId, '/')

resource hostPool 'Microsoft.DesktopVirtualization/hostPools@2025-10-10' existing = {
  name: hostPoolSegments[8]
  scope: resourceGroup(hostPoolSegments[2], hostPoolSegments[4])
}

resource arcMachine 'Microsoft.HybridCompute/machines@2024-07-10' existing = {
  name: machineName
}

// Registration token is read directly into protectedSettings; never passed as a parameter or emitted as an output.
// Do not set enableAutomaticUpgrade: true unless Microsoft Learn confirms CloudDeviceExtension supports it.
resource cloudDeviceExtension 'Microsoft.HybridCompute/machines/extensions@2024-07-10' = {
  parent: arcMachine
  name: 'Microsoft.AzureVirtualDesktop.CloudDeviceExtension'
  location: location
  tags: tags
  properties: {
    publisher: 'Microsoft.AzureVirtualDesktop'
    type: 'CloudDeviceExtension'
    autoUpgradeMinorVersion: true
    forceUpdateTag: !empty(forceUpdateTag) ? forceUpdateTag : null
    protectedSettings: {
      registrationToken: !empty(hostPool.listRegistrationTokens().value)
        ? last(hostPool.listRegistrationTokens().value)!.token
        : fail('Host pool does not have a valid registration token. Generate a registration token before onboarding Azure Arc session hosts.')
    }
  }
}

@description('Resource ID of the deployed CloudDeviceExtension resource.')
output extensionResourceId string = cloudDeviceExtension.id
