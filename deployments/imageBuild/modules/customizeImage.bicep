targetScope = 'resourceGroup'

import { artifactCustomizationType, restartableArtifactCustomizationType } from '../../shared/modules/orchestration/customizations/types.bicep'

// The optimization profile to apply. NonPersistent applies full VDI optimization;
// Persistent applies full optimization minus
// update-channel lockdown; None skips optimization (AirGapped still applies).
@description('VDI optimization profile; None skips profile optimization but independent air-gapped settings can still apply.')
@allowed(['None', 'NonPersistent', 'NonPersistent-Full', 'Persistent'])
param vdiOptimizationProfile string

// When true, applies settings for air-gapped or internet-restricted environments: disables SmartScreen
// cloud lookups, online font providers, Teredo IPv6, WER uploads, and DiagTrack telemetry. Applies
// independently of vdiOptimizationProfile, including when profile is None.
@description('Apply restricted-network optimization settings independently of vdiOptimizationProfile, including when it is None.')
param vdiOptimizationAirGapped bool = false
param appsToRemove string[]
param cloud string
param downloads object
param downloadLatestMicrosoftContent bool
param location string = resourceGroup().location
param artifactsContainerUri string
param customizations restartableArtifactCustomizationType[]
param cleanupDesktop bool
param logBlobContainerUri string
param orchestrationVmName string
param imageVmName string
param installFsLogix bool
param installOneDrive bool
param installTeams bool
param requireTeamsWebRtc bool = false
param installUpdates bool
param office365AppsToInstall string[]
param teamsCloudType string
param buildTimestamp string
param updateService string
param imageVmIdentityClientId string
param orchestrationVmIdentityClientId string
param vdiCustomizations artifactCustomizationType[]
param wsusServer string

var apiVersion = startsWith(cloud, 'usn') ? '2017-08-01' : '2018-02-01'
var publicPolicyDownloads = loadJsonContent('../../shared/data/public.downloads.parameters.json')

#disable-next-line BCP329
var envSuffix = substring(environment().suffixes.storage, 5, length(environment().suffixes.storage) - 5)

var buildDir = 'c:\\BuildDir'
var restartVmScript = loadTextContent('../scripts/Restart-Vm.ps1')
var removeMicrosoftSoftwareRunCommandName = 'remove-microsoft-software-runCommands'

var customizers = [
  for customization in customizations: union(
    {
      name: replace(customization.name, ' ', '-')
      uri: startsWith(toLower(customization.blobNameOrUri), 'https://') || startsWith(toLower(customization.blobNameOrUri), 'http://')
        ? customization.blobNameOrUri
        : '${artifactsContainerUri}/${customization.blobNameOrUri}'
      restart: customization.?restart ?? false
    },
    empty(customization.?arguments ?? '') ? {} : { arguments: customization.arguments! },
    empty(customization.?successExitCodes ?? '') ? {} : { successExitCodes: customization.successExitCodes! }
  )
]

var vdiCustomizers = [
  for customization in vdiCustomizations: union(
    {
      name: replace(customization.name, ' ', '-')
      uri: startsWith(toLower(customization.blobNameOrUri), 'https://') || startsWith(toLower(customization.blobNameOrUri), 'http://')
        ? customization.blobNameOrUri
        : '${artifactsContainerUri}/${customization.blobNameOrUri}'
    },
    empty(customization.?arguments ?? '') ? {} : { arguments: customization.arguments! },
    empty(customization.?successExitCodes ?? '') ? {} : { successExitCodes: customization.successExitCodes! }
  )
]

var useBuildDir = !empty(customizations) || installFsLogix || !empty(office365AppsToInstall) || installOneDrive || installTeams || !empty(vdiCustomizations)

var customizationBatchSize = 20
var customizersCount = length(customizers)
var batchCount = customizersCount / customizationBatchSize + (customizersCount % customizationBatchSize > 0 ? 1 : 0)
var vdiCustomizersCount = length(vdiCustomizers)
var vdiBatchCount = vdiCustomizersCount / customizationBatchSize + (vdiCustomizersCount % customizationBatchSize > 0 ? 1 : 0)

var commonScriptParams = [
  {
    name: 'APIVersion'
    value: apiVersion
  }
  {
    name: 'BlobStorageSuffix'
    value: 'blob.${environment().suffixes.storage}'
  }
  {
    name: 'BuildDir'
    value: buildDir
  }
  {
    name: 'UserAssignedIdentityClientId'
    value: imageVmIdentityClientId
  }
]

var restartVMParameters = [
  {
    name: 'ResourceManagerUri'
    value: environment().resourceManager
  }
  {
    name: 'UserAssignedIdentityClientId'
    value: orchestrationVmIdentityClientId
  }
  {
    name: 'VmResourceId'
    value: imageVm.id
  }
]

var teamsUris = !startsWith(cloud, 'us')
  ? downloadLatestMicrosoftContent || empty(artifactsContainerUri)
      ? [
          downloads.TeamsBootstrapper.DownloadUrl
          downloads.Teams64BitMSIX.DownloadUrl
          downloads.WebView2RunTime.DownloadUrl
          downloads.VisualStudioRedistributables.DownloadUrl
          downloads.RemoteDesktopWebRTCRedirectorService.DownloadUrl
        ]
      : [
          '${artifactsContainerUri}/${downloads.TeamsBootstrapper.DestinationFileName}'
          '${artifactsContainerUri}/${downloads.Teams64BitMSIX.DestinationFileName}'
          '${artifactsContainerUri}/${downloads.WebView2RunTime.DestinationFileName}'
          '${artifactsContainerUri}/${downloads.VisualStudioRedistributables.DestinationFileName}'
          '${artifactsContainerUri}/${downloads.RemoteDesktopWebRTCRedirectorService.DestinationFileName}'
        ]
  : empty(artifactsContainerUri)
      ? [
          replace(downloads.TeamsBootstrapper.DownloadUrl, 'ENVSUFFIX', envSuffix)
          replace(downloads.Teams64BitMSIX.DownloadUrl, 'ENVSUFFIX', envSuffix)
        ]
      : downloadLatestMicrosoftContent
          ? [
              replace(downloads.TeamsBootstrapper.DownloadUrl, 'ENVSUFFIX', envSuffix)
              replace(downloads.Teams64BitMSIX.DownloadUrl, 'ENVSUFFIX', envSuffix)
              '${artifactsContainerUri}/${downloads.WebView2RunTime.DestinationFileName}'
              '${artifactsContainerUri}/${downloads.VisualStudioRedistributables.DestinationFileName}'
              '${artifactsContainerUri}/${downloads.RemoteDesktopWebRTCRedirectorService.DestinationFileName}'
            ]
          : [
              '${artifactsContainerUri}/${downloads.TeamsBootstrapper.DestinationFileName}'
              '${artifactsContainerUri}/${downloads.Teams64BitMSIX.DestinationFileName}'
              '${artifactsContainerUri}/${downloads.WebView2RunTime.DestinationFileName}'
              '${artifactsContainerUri}/${downloads.VisualStudioRedistributables.DestinationFileName}'
              '${artifactsContainerUri}/${downloads.RemoteDesktopWebRTCRedirectorService.DestinationFileName}'
            ]
var teamsDestFileNames = length(teamsUris) == 2
  ? [
      downloads.TeamsBootstrapper.DestinationFileName
      downloads.Teams64BitMSIX.DestinationFileName
    ]
  : [
      downloads.TeamsBootstrapper.DestinationFileName
      downloads.Teams64BitMSIX.DestinationFileName
      downloads.WebView2RunTime.DestinationFileName
      downloads.VisualStudioRedistributables.DestinationFileName
      downloads.RemoteDesktopWebRTCRedirectorService.DestinationFileName
    ]

resource imageVm 'Microsoft.Compute/virtualMachines@2022-11-01' existing = {
  name: imageVmName
}

resource orchestrationVm 'Microsoft.Compute/virtualMachines@2022-03-01' existing = {
  name: orchestrationVmName
}

// CBS check before any customization work begins.
// Marketplace images are sometimes published with pending CBS state (a WU cycle ran
// during image preparation but the VM was not rebooted before capture). Running with
// a dirty component store can cause Windows Update failures, FSLogix/Office install
// issues, and unpredictable customization behaviour. This step costs ~60s in the
// clean case and a full reboot only when the marketplace image actually needs it.
module conditionalRestartPreBuild 'conditionalRestart.bicep' = {
  params: {
    imageVmName: imageVmName
    location: location
    logBlobContainerUri: logBlobContainerUri
    orchestrationVmName: orchestrationVmName
    imageVmIdentityClientId: imageVmIdentityClientId
    orchestrationVmIdentityClientId: orchestrationVmIdentityClientId
    buildTimestamp: buildTimestamp
    context: 'PreBuild'
  }
}

resource createBuildDir 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (useBuildDir) {
  name: 'create-BuildDir'
  location: location
  parent: imageVm
  properties: {
    parameters: [
      {
        name: 'BuildDir'
        value: buildDir
      }
    ]
    source: {
      script: '''
        param(
          [string]$BuildDir
        )
        New-Item -Path $BuildDir -ItemType Directory -Force | Out-Null
      '''
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    conditionalRestartPreBuild
  ]
}

resource removeAppxPackages 'Microsoft.Compute/virtualMachines/runCommands@2024-03-01' = if (!empty(appsToRemove)) {
  name: 'remove-appxPackages'
  location: location
  parent: imageVm
  properties: {
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Remove-AppxPackages-${buildTimestamp}.log'
    parameters: [
      {
        name: 'AppsToRemove'
        value: string(appsToRemove)
      }
    ]
    source: {
      script: loadTextContent('../scripts/Remove-AppXPackages.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    conditionalRestartPreBuild
  ]
}

resource fslogix 'Microsoft.Compute/virtualMachines/runCommands@2023-07-01' = if (installFsLogix) {
  name: 'fslogix'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-FSLogix-${buildTimestamp}.log'
    parameters: union(commonScriptParams, [
      {
        name: 'Name'
        value: 'FSLogix'
      }
      {
        name: 'Uri'
        value: downloadLatestMicrosoftContent || empty(artifactsContainerUri)
          ? replace(downloads.FSLogix.DownloadUrl, 'ENVSUFFIX', envSuffix)
          : '${artifactsContainerUri}/${downloads.FSLogix.DestinationFileName}'
      }
    ])
    source: {
      script: loadTextContent('../scripts/Install-FSLogix.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    removeAppxPackages
    conditionalRestartPreBuild
  ]
}

resource office 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (!empty(office365AppsToInstall)) {
  name: 'm365Apps'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Office-${buildTimestamp}.log'
    parameters: union(commonScriptParams, [
      {
        name: 'Environment'
        value: cloud
      }
      {
        name: 'AppsToInstall'
        value: string(office365AppsToInstall)
      }
      {
        name: 'Name'
        value: 'Office-365-ProPlus'
      }
      {
        name: 'Uri'
        value: downloadLatestMicrosoftContent || empty(artifactsContainerUri)
          ? replace(downloads.Office365DeploymentTool.DownloadUrl, 'ENVSUFFIX', envSuffix)
          : '${artifactsContainerUri}/${downloads.Office365DeploymentTool.DestinationFileName}'
      }
    ])
    source: {
      script: loadTextContent('../scripts/Install-M365Applications.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    removeAppxPackages
    fslogix
  ]
}

resource onedrive 'Microsoft.Compute/virtualMachines/runCommands@2023-07-01' = if (installOneDrive) {
  name: 'onedrive'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-OneDrive-${buildTimestamp}.log'
    parameters: union(commonScriptParams, [
      {
        name: 'Name'
        value: 'OneDrive'
      }
      {
        name: 'Uri'
        value: downloadLatestMicrosoftContent || empty(artifactsContainerUri)
          ? replace(downloads.OneDrive.DownloadUrl, 'ENVSUFFIX', envSuffix)
          : '${artifactsContainerUri}/${downloads.OneDrive.DestinationFileName}'
      }
    ])
    source: {
      script: loadTextContent('../scripts/Install-OneDrive.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    removeAppxPackages
    fslogix
    office
  ]
}

resource teams 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (installTeams) {
  name: 'teams'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Teams-${buildTimestamp}.log'
    parameters: union(commonScriptParams, [
      {
        name: 'Name'
        value: 'Teams'
      }
      {
        name: 'Uris'
        value: string(teamsUris)
      }
      {
        name: 'DestFileNames'
        value: string(teamsDestFileNames)
      }
      {
        name: 'TeamsCloudType'
        value: teamsCloudType
      }
      {
        name: 'RequireWebRtc'
        value: string(requireTeamsWebRtc)
      }
    ])
    source: {
      script: loadTextContent('../scripts/Install-Teams.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    removeAppxPackages
    fslogix
    office
    onedrive
  ]
}

resource removeRunCommandsMicrosoftSoftware 'Microsoft.Compute/virtualMachines/runCommands@2023-09-01' = if (!empty(customizations) || !empty(vdiCustomizations)) {
  parent: orchestrationVm
  name: removeMicrosoftSoftwareRunCommandName
  location: location
  properties: {
    asyncExecution: false
    parameters: [
      {
        name: 'ResourceManagerUri'
        value: environment().resourceManager
      }
      {
        name: 'SubscriptionId'
        value: subscription().subscriptionId
      }
      {
        name: 'UserAssignedIdentityClientId'
        value: orchestrationVmIdentityClientId
      }
      {
        name: 'ImageVmName'
        value: imageVmName
      }
      {
        name: 'ImageBuildResourceGroup'
        value: resourceGroup().name
      }
      {
        name: 'OrchestrationVmName'
        value: orchestrationVmName
      }
      {
        name: 'CurrentRunCommandName'
        value: removeMicrosoftSoftwareRunCommandName
      }
    ]
    source: {
      script: loadTextContent('../scripts/Remove-ImageBuildRunCommands.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    removeAppxPackages
    fslogix
    onedrive
    office
    teams
  ]
}

resource restartMicrosoftSoftware 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (installFsLogix || !empty(office365AppsToInstall) || installOneDrive || installTeams) {
  name: 'restart-post-microsoft-software'
  location: location
  parent: orchestrationVm
  properties: {
    asyncExecution: false
    parameters: restartVMParameters
    source: {
      script: restartVmScript
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    removeAppxPackages
    fslogix
    office
    onedrive
    teams
    removeRunCommandsMicrosoftSoftware
  ]
}

@batchSize(1)
module customizationBatch 'applyCustomizationsBatch.bicep' = [
  for i in range(0, batchCount): {
    params: {
      batchIndex: i
      batchContext: 'custom'
      commonScriptParams: commonScriptParams
      customizations: map(
        filter(range(0, customizationBatchSize), j => (i * customizationBatchSize + j) < customizersCount),
        j => {
          name: customizers[i * customizationBatchSize + j].name
          uri: customizers[i * customizationBatchSize + j].uri
          arguments: customizers[i * customizationBatchSize + j].?arguments
          successExitCodes: customizers[i * customizationBatchSize + j].?successExitCodes
          restart: customizers[i * customizationBatchSize + j].restart
        }
      )
      buildTimestamp: buildTimestamp
      imageVmName: imageVmName
      location: location
      logBlobContainerUri: logBlobContainerUri
      orchestrationVmName: orchestrationVmName
      resourceGroupName: resourceGroup().name
      resourceManagerUri: environment().resourceManager
      subscriptionId: subscription().subscriptionId
      imageVmIdentityClientId: imageVmIdentityClientId
      orchestrationVmIdentityClientId: orchestrationVmIdentityClientId
      restartVMParameters: restartVMParameters
    }
    dependsOn: [
      createBuildDir
      removeRunCommandsMicrosoftSoftware
      restartMicrosoftSoftware
    ]
  }
]

resource restartCustomizations 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (!empty(customizations)) {
  name: 'restart-post-customizations'
  location: location
  parent: orchestrationVm
  properties: {
    asyncExecution: false
    parameters: restartVMParameters
    source: {
      script: restartVmScript
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    customizationBatch
  ]
}

resource microsoftUpdates 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (installUpdates) {
  name: 'microsoft-updates'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Install-Updates-${buildTimestamp}.log'
    parameters: updateService == 'WSUS'
      ? [
          {
            name: 'Service'
            value: updateService
          }
          {
            name: 'WSUSServer'
            value: wsusServer
          }
        ]
      : [
          {
            name: 'Service'
            value: updateService
          }
        ]
    source: {
      script: loadTextContent('../scripts/Invoke-WindowsUpdate.ps1')
    }
    timeoutInSeconds: 3600
    treatFailureAsDeploymentFailure: false
  }
  dependsOn: [
    removeRunCommandsMicrosoftSoftware
    customizationBatch
    restartMicrosoftSoftware
    restartCustomizations
  ]
}

resource restartUpdates 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (installUpdates) {
  name: 'restart-post-updates'
  location: location
  parent: orchestrationVm
  properties: {
    asyncExecution: false
    parameters: concat(restartVMParameters, [
      {
        name: 'StableSeconds'
        value: '180'
      }
      {
        name: 'ReadyTimeoutSeconds'
        value: '1800'
      }
      {
        name: 'PollIntervalSeconds'
        value: '5'
      }
    ])
    source: {
      script: restartVmScript
    }
    timeoutInSeconds: 2100
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    microsoftUpdates
  ]
}

module conditionalRestartPostUpdates 'conditionalRestart.bicep' = if (installUpdates) {
  params: {
    imageVmName: imageVmName
    location: location
    logBlobContainerUri: logBlobContainerUri
    orchestrationVmName: orchestrationVmName
    imageVmIdentityClientId: imageVmIdentityClientId
    orchestrationVmIdentityClientId: orchestrationVmIdentityClientId
    buildTimestamp: buildTimestamp
    context: 'PostUpdates'
  }
  dependsOn: [
    restartUpdates
  ]
}

@batchSize(1)
module vdiCustomizationBatches 'applyCustomizationsBatch.bicep' = [
  for i in range(0, vdiBatchCount): {
    params: {
      batchIndex: i
      batchContext: 'vdi'
      commonScriptParams: commonScriptParams
      customizations: map(
        filter(range(0, customizationBatchSize), j => (i * customizationBatchSize + j) < vdiCustomizersCount),
        j => {
          name: vdiCustomizers[i * customizationBatchSize + j].name
          uri: vdiCustomizers[i * customizationBatchSize + j].uri
          arguments: vdiCustomizers[i * customizationBatchSize + j].?arguments
          successExitCodes: vdiCustomizers[i * customizationBatchSize + j].?successExitCodes
          restart: false
        }
      )
      buildTimestamp: buildTimestamp
      imageVmName: imageVmName
      location: location
      logBlobContainerUri: logBlobContainerUri
      orchestrationVmName: orchestrationVmName
      resourceGroupName: resourceGroup().name
      resourceManagerUri: environment().resourceManager
      subscriptionId: subscription().subscriptionId
      imageVmIdentityClientId: imageVmIdentityClientId
      orchestrationVmIdentityClientId: orchestrationVmIdentityClientId
      restartVMParameters: restartVMParameters
    }
    dependsOn: [
      createBuildDir
      removeRunCommandsMicrosoftSoftware
      restartMicrosoftSoftware
      restartCustomizations
      conditionalRestartPostUpdates
    ]
  }
]

resource cleanupPublicDesktop 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (cleanupDesktop) {
  name: 'clean-PublicDesktop'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    source: {
      script: '''
        Remove-Item "$Env:Public\Desktop\*" -Force -ErrorAction SilentlyContinue
      '''
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    restartMicrosoftSoftware
    restartCustomizations
    conditionalRestartPostUpdates
    vdiCustomizationBatches
  ]
}

resource optimizeImage 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = if (vdiOptimizationProfile != 'None' || vdiOptimizationAirGapped) {
  name: 'optimize-image'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Optimize-AVDImage-${buildTimestamp}.log'
    parameters: union(commonScriptParams, [
      {
        name: 'OptimizationProfile'
        value: vdiOptimizationProfile == 'NonPersistent-Full' ? 'NonPersistent' : vdiOptimizationProfile
      }
      {
        name: 'AirGapped'
        value: string(vdiOptimizationAirGapped)
      }
      {
        name: 'EdgePolicyUri'
        value: !empty(artifactsContainerUri)
          ? '${artifactsContainerUri}/${publicPolicyDownloads.EdgePolicyTemplates.DestinationFileName}'
          : vdiOptimizationAirGapped ? '' : publicPolicyDownloads.EdgePolicyTemplates.DownloadUrl
      }
      {
        name: 'OfficePolicyUri'
        value: !empty(artifactsContainerUri)
          ? '${artifactsContainerUri}/${publicPolicyDownloads.OfficePolicyTemplates.DestinationFileName}'
          : vdiOptimizationAirGapped ? '' : publicPolicyDownloads.OfficePolicyTemplates.DownloadUrl
      }
    ])
    source: {
      script: loadTextContent('../scripts/Optimize-AVDImage.ps1')
    }
    timeoutInSeconds: 1800
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    createBuildDir
    restartMicrosoftSoftware
    restartCustomizations
    conditionalRestartPostUpdates
    vdiCustomizationBatches
  ]
}

resource cleanupImage 'Microsoft.Compute/virtualMachines/runCommands@2023-03-01' = {
  name: 'cleanup-image'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Cleanup-Image-${buildTimestamp}.log'
    parameters: [
      {
        name: 'BuildDir'
        value: buildDir
      }
    ]
    source: {
      script: loadTextContent('../scripts/Invoke-DiskCleanup.ps1')
    }
    treatFailureAsDeploymentFailure: false
  }
  dependsOn: [
    createBuildDir
    restartMicrosoftSoftware
    restartCustomizations
    conditionalRestartPostUpdates
    vdiCustomizationBatches
    optimizeImage
  ]
}

// Capture an inventory of installed applications and Windows patches before
// sysprep. The output is written to the log blob so every gallery image version
// has a permanent, queryable manifest of what was baked in.
resource imageManifest 'Microsoft.Compute/virtualMachines/runCommands@2023-07-01' = {
  name: 'image-manifest'
  location: location
  parent: imageVm
  properties: {
    asyncExecution: false
    outputBlobManagedIdentity: empty(logBlobContainerUri)
      ? null
      : {
          clientId: imageVmIdentityClientId
        }
    outputBlobUri: empty(logBlobContainerUri)
      ? null
      : '${logBlobContainerUri}${imageVmName}-Image-Manifest-${buildTimestamp}.log'
    parameters: empty(logBlobContainerUri)
      ? []
      : [
          {
            name: 'ReportBlobUri'
            value: '${logBlobContainerUri}${imageVmName}-Image-Manifest-${buildTimestamp}.zip'
          }
          {
            name: 'UserAssignedIdentityClientId'
            value: imageVmIdentityClientId
          }
          {
            name: 'APIVersion'
            value: apiVersion
          }
          {
            name: 'BlobStorageSuffix'
            value: 'blob.${environment().suffixes.storage}'
          }
        ]
    source: {
      script: loadTextContent('../scripts/Get-ImageManifest.ps1')
    }
    treatFailureAsDeploymentFailure: true
  }
  dependsOn: [
    cleanupImage
  ]
}

// CBS check and conditional restart before sysprep.
// Skipped when vdiCustomizers are present — restarts after vdiCustomizations
// are not permitted, and vdiCustomizations should not install OS components
// that dirty CBS. When vdiCustomizers are absent, cleanupImage is the last
// write step and CBS is checked to ensure sysprep runs on a settled system.

module conditionalRestartPostCleanup 'conditionalRestart.bicep' = if (empty(vdiCustomizers)) {
  params: {
    imageVmName: imageVmName
    location: location
    logBlobContainerUri: logBlobContainerUri
    orchestrationVmName: orchestrationVmName
    imageVmIdentityClientId: imageVmIdentityClientId
    orchestrationVmIdentityClientId: orchestrationVmIdentityClientId
    buildTimestamp: buildTimestamp
    context: 'PostCleanup'
  }
  dependsOn: [
    imageManifest
  ]
}
