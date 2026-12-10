metadata name = 'Windows OS partition expansion remediation'
metadata description = 'Deploys Windows system-partition expansion as a managed Run Command.'

// Embeds the standalone DiskPart-based system partition expansion script in a managed
// Run Command, independently of other guest initialization.

@description('Required. Existing Windows VM name.')
param virtualMachineName string
@description('Required. VM region.')
param location string
@minValue(0)
@maxValue(4095)
@description('Optional. Minimum Azure OS disk size in GiB; zero only expands available guest space.')
param diskSizeGB int = 0

resource virtualMachine 'Microsoft.Compute/virtualMachines@2024-03-01' existing = {
  name: virtualMachineName
}

resource expandOsDisk 'Microsoft.Compute/virtualMachines/runCommands@2023-09-01' = {
  parent: virtualMachine
  name: 'ExpandOSDisk-${diskSizeGB}'
  location: location
  properties: {
    source: {
      script: loadTextContent('../../../scripts/Expand-OSDisk.ps1')
    }
    parameters: [{ name: 'MinimumDiskSizeGB', value: string(diskSizeGB) }]
    timeoutInSeconds: 300
    asyncExecution: false
    treatFailureAsDeploymentFailure: true
  }
}
