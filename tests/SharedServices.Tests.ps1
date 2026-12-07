BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $bicepPath = Join-Path $repoRoot 'deployments\sharedServices\sharedServices.bicep'
    $armPath = Join-Path $repoRoot 'deployments\sharedServices\sharedServices.json'
    $formPath = Join-Path $repoRoot 'deployments\sharedServices\uiFormDefinition.json'
    $workspaceModulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\avdWorkspace\avdWorkspace.bicep'
    $keyVaultModulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\keyVaults\keyVaults.bicep'
    $azureFilesModulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\fslogix\modules\azureFiles.bicep'
    $backupVaultModulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\recoveryServices\fslogixBackupVault.bicep'
    $readmePath = Join-Path $repoRoot 'deployments\sharedServices\README.md'
}

Describe 'Shared Services AVD workspace ownership' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $formJson = Get-Content -LiteralPath $formPath -Raw
        $workspaceModule = Get-Content -LiteralPath $workspaceModulePath -Raw
        $keyVaultModule = Get-Content -LiteralPath $keyVaultModulePath -Raw
        $azureFilesModule = Get-Content -LiteralPath $azureFilesModulePath -Raw
        $backupVaultModule = Get-Content -LiteralPath $backupVaultModulePath -Raw
        $readme = Get-Content -LiteralPath $readmePath -Raw
    }

    It 'creates or updates a shared workspace and exposes downstream outputs' {
        $bicep | Should -Match 'param manageAvdWorkspace bool = false'
        $bicep | Should -Match "param avdWorkspaceMode string = 'Create'"
        $bicep | Should -Match 'param existingAvdWorkspaceResourceId string'
        $bicep | Should -Match 'output avdWorkspaceResourceId string'
        $bicep | Should -Match 'output workspaceFeedPrivateEndpointResourceId string'
        $bicep | Should -Match 'output globalFeedWorkspaceResourceId string'
        $bicep | Should -Match 'output globalFeedPrivateEndpointResourceId string'
    }

    It 'returns effective IDs for created or adopted shared resources' {
        $bicep | Should -Match 'param existingLogAnalyticsWorkspaceResourceId string'
        $bicep | Should -Match 'param existingAVDInsightsDataCollectionRuleResourceId string'
        $bicep | Should -Match 'param existingDataCollectionEndpointResourceId string'
        $bicep | Should -Match 'param existingSecretsKeyVaultResourceId string'
        $bicep | Should -Match 'param existingEncryptionKeyVaultResourceId string'
        $bicep | Should -Match 'param existingFSLogixBackupVaultResourceId string'
        $bicep | Should -Match 'param existingFSLogixBackupPolicyName string'
        $bicep | Should -Match 'output logAnalyticsWorkspaceResourceId string'
        $bicep | Should -Match 'output avdInsightsDataCollectionRuleResourceId string'
        $bicep | Should -Match 'output dataCollectionEndpointResourceId string'
        $bicep | Should -Match 'output keyVaultResourceId string = createdKeyVaultResourceId'
        $bicep | Should -Match 'output fslogixBackupVaultResourceId string'
        $bicep | Should -Match 'output fslogixBackupPolicyResourceId string'
    }

    It 'emits only the created vault resource ID, not role-specific IDs, names or URIs' {
        $arm = Get-Content $armPath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        @($arm.outputs.Keys | Where-Object { $_ -match 'KeyVault' }) | Should -Be @('keyVaultResourceId')
        $arm.outputs.keyVaultResourceId.type | Should -Be 'string'
        $arm.outputs.keyVaultResourceId.value | Should -Be "[if(variables('createKeyVault'), reference('keyVault').outputs.keyVaultResourceId.value, '')]"
    }

    It 'supports host-pool-specific PoC naming without duplicating shared-resource orchestration' {
        $bicep | Should -Match 'param avdWorkspaceNameOverride string'
        $bicep | Should -Match 'param avdControlPlaneResourceGroupNameOverride string'
        $bicep | Should -Match 'param globalFeedWorkspaceNameOverride string'
        $bicep | Should -Match 'param globalFeedResourceGroupNameOverride string'
    }

    It 'does not create the operations resource group when every operations resource is adopted' {
        $bicep | Should -Match 'var deployOperationsResourceGroup = createKeyVault \|\| createFSLogixBackupVault'
        $bicep | Should -Match "module operationsResourceGroup '.+' = if \(deployOperationsResourceGroup && empty\(consolidatedResourceGroupName\)\)"
    }

    It 'preserves updated workspace metadata and application-group references' {
        $workspaceModule | Should -Match 'existingWorkspace!\.properties\.applicationGroupReferences'
        $workspaceModule | Should -Match 'effectiveWorkspaceApplicationGroupReferences'
        $workspaceModule | Should -Match 'effectiveWorkspaceTags'
        $workspaceModule | Should -Match 'effectiveWorkspaceFriendlyName'
        $workspaceModule | Should -Match 'effectiveWorkspaceDescription'
    }

    It 'adds diagnostics only to newly created workspaces' {
        $workspaceModule | Should -Match 'param logAnalyticsWorkspaceResourceId string'
        $workspaceModule | Should -Match 'var workspaceDiagnosticSettings = !updateWorkspace && !empty\(logAnalyticsWorkspaceResourceId\)'
        $workspaceModule | Should -Match 'var globalWorkspaceDiagnosticSettings = !updateGlobalWorkspace && !empty\(logAnalyticsWorkspaceResourceId\)'
        $workspaceModule | Should -Match 'diagnosticSettings: workspaceDiagnosticSettings'
        $workspaceModule | Should -Match 'diagnosticSettings: globalWorkspaceDiagnosticSettings'
        $bicep | Should -Match 'logAnalyticsWorkspaceResourceId: effectiveLogAnalyticsWorkspaceResourceId'
    }

    It 'returns updated global workspaces without requiring a new private endpoint' {
        $workspaceModule | Should -Match 'output globalWorkspaceResourceId string = manageGlobalWorkspace'
        $workspaceModule | Should -Match ': globalWorkspaceResourceId'
        $workspaceModule | Should -Match "module globalFeedPrivateEndpoint '.+' = if \(manageGlobalWorkspace && !empty\(globalFeedPrivateEndpointSubnetResourceId\)\)"
        $workspaceModule | Should -Match 'output globalFeedPrivateEndpointResourceId string = manageGlobalWorkspace && !empty\(globalFeedPrivateEndpointSubnetResourceId\)'
    }

    It 'does not expose an ineffective global workspace public-access setting' {
        $workspaceModule | Should -Not -Match 'param globalWorkspacePublicNetworkAccess'
        $workspaceModule | Should -Match "publicNetworkAccess: 'Enabled'"
        $bicep | Should -Not -Match 'param globalAvdWorkspacePublicNetworkAccess'
        $formJson | Should -Not -Match 'globalWorkspacePublicNetworkAccess'
        $formJson | Should -Not -Match 'globalAvdWorkspacePublicNetworkAccess'
    }

    It 'honors the subscription in updated workspace resource IDs' {
        $workspaceModule | Should -Match "effectiveWorkspaceSubscriptionId = updateWorkspace \? split\(workspaceResourceId, '/'\)\[2\]"
        $workspaceModule | Should -Match 'scope: resourceGroup\(effectiveWorkspaceSubscriptionId, effectiveWorkspaceResourceGroupName\)'
        $workspaceModule | Should -Match "effectiveGlobalWorkspaceSubscriptionId = updateGlobalWorkspace"
        $workspaceModule | Should -Match 'scope: resourceGroup\(effectiveGlobalWorkspaceSubscriptionId, effectiveGlobalWorkspaceResourceGroupName\)'
    }

    It 'uses conditional endpoint virtual networks and their actual locations' {
        $workspaceModule | Should -Match "resource workspaceFeedVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if"
        $workspaceModule | Should -Match "resource globalFeedVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if"
        $workspaceModule | Should -Match 'location: workspaceFeedVirtualNetwork!\.location'
        $workspaceModule | Should -Match 'location: globalFeedVirtualNetwork!\.location'
        $workspaceModule | Should -Not -Match 'indexOf\('
    }

    It 'uses each selected subnet parent virtual network location for PaaS private endpoints' {
        $keyVaultModule | Should -Match "resource privateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing"
        $keyVaultModule | Should -Match 'location: privateEndpointVirtualNetwork!\.location'
        $azureFilesModule | Should -Match "resource privateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing"
        $azureFilesModule | Should -Match 'location: privateEndpointVirtualNetwork!\.location'
        $backupVaultModule | Should -Match "resource privateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing"
        $backupVaultModule | Should -Match 'location: privateEndpointVirtualNetwork!\.location'
    }

    It 'maps every new form output to a Bicep parameter' {
        $parameterNames = @($bicep | Select-String -Pattern '(?m)^param\s+([A-Za-z0-9_]+)' -AllMatches | ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value })
        foreach ($outputName in $form.view.outputs.parameters.PSObject.Properties.Name) {
            ($parameterNames -contains $outputName) | Should -Be $true
        }
    }

    It 'does not require a private endpoint virtual network to determine the backup vault region' {
        $vaultStart = $backupVaultModule.IndexOf('module recoveryServicesVault ')
        $vaultEnd = $backupVaultModule.IndexOf('module fileShareBackupPolicy ')
        $vaultBlock = $backupVaultModule.Substring($vaultStart, $vaultEnd - $vaultStart)
        $vaultBlock | Should -Match '(?m)^\s*location: location\s*$'
        $vaultBlock | Should -Not -Match 'privateEndpointVirtualNetwork'
    }

    It 'uses the subnet virtual network region only inside the conditional backup private endpoint' {
        $endpointStart = $backupVaultModule.IndexOf('module vaultPrivateEndpoint ')
        $endpointBlock = $backupVaultModule.Substring($endpointStart)
        $endpointBlock | Should -Match 'if \(createVault && privateEndpoint && !empty\(privateEndpointSubnetResourceId\) && \(!privateDnsZoneIntegration \|\| !empty\(backupPrivateDnsZoneResourceId\)\)\)'
        $endpointBlock | Should -Match 'location: privateEndpointVirtualNetwork!\.location'
    }

    It 'embeds independent backup vault and private endpoint locations in all consuming templates' {
        foreach ($case in @(
            @{ Path = 'deployments\sharedServices\sharedServices.json'; Module = 'fslogixBackupVault' }
            @{ Path = 'deployments\hostpools\hostpool.json'; Module = 'sharedFilesBackup' }
            @{ Path = 'deployments\automatedHostPools\automatedHostPool.json'; Module = 'sharedFilesBackup' }
        )) {
            $template = Get-Content -LiteralPath (Join-Path $repoRoot $case.Path) -Raw | ConvertFrom-Json
            $backupTemplate = $template.resources.($case.Module).properties.template
            $backupTemplate.resources.recoveryServicesVault.properties.parameters.location.value |
                Should -Be "[parameters('location')]"
            $backupTemplate.resources.vaultPrivateEndpoint.properties.parameters.location.value |
                Should -Match 'privateEndpointVirtualNetwork'
        }
    }

    It 'separates AVD control-plane ownership, endpoints, and DNS into sections' {
        $controlPlaneStep = $form.view.properties.steps | Where-Object { $_.name -eq 'avdControlPlane' }
        $sectionNames = @($controlPlaneStep.elements | Where-Object {
            $_.type -eq 'Microsoft.Common.Section'
        } | ForEach-Object { $_.name })

        ($sectionNames -join ',') | Should -Be 'sharedWorkspace,workspaceFeedEndpoint,globalFeed,privateDns'
        $formJson | Should -Match "steps\('avdControlPlane'\)\.sharedWorkspace\.manageWorkspace"
        $formJson | Should -Match "steps\('avdControlPlane'\)\.workspaceFeedEndpoint\.manageFeedEndpoint"
        $formJson | Should -Match "steps\('avdControlPlane'\)\.globalFeed\.manageGlobalWorkspace"
        $formJson | Should -Match "steps\('avdControlPlane'\)\.privateDns\.enablePrivateDNSIntegration"
    }

    It 'limits workspace public access to feed endpoint management and supports shared DNS zones' {
        $outputs = $form.view.outputs.parameters
        $globalFeedDns = $outputs.globalFeedPrivateDnsZoneResourceId

        $outputs.avdWorkspacePublicNetworkAccess |
            Should -Match "workspaceFeedEndpoint\.manageFeedEndpoint"
        $globalFeedDns |
            Should -Match "reuseFeedPrivateDnsZoneForGlobalFeed"
        $globalFeedDns |
            Should -Match "privateDns\.feedPrivateDnsZone\.id"
        $globalFeedDns |
            Should -Match "privateDns\.globalPrivateDnsZone\.id"
    }

    It 'uses update for existing workspace management throughout the deployment contract' {
        $formJson | Should -Match '"label": "Update an existing workspace"'
        $formJson | Should -Match '"label": "Update an existing global-feed workspace"'
        ([regex]::Matches($formJson, '"value": "Update"').Count) | Should -Be 2
        $formJson | Should -Not -Match '"value": "Adopt"'
        $bicep | Should -Not -Match "'Adopt'"
        $workspaceModule | Should -Not -Match "'Adopt'"
    }

    It 'documents the shared owner and host-pool consumer contract' {
        $readme | Should -Match 'dedicated AVD'
        $readme | Should -Match 'existingFeedWorkspaceResourceId'
        $readme | Should -Match 'application group'
        $formJson | Should -Match 'Existing application group references'
    }
}
