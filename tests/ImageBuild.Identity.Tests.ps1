BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    $arm = Get-Content (Join-Path $root 'deployments\imageBuild\imageBuild.json') -Raw | ConvertFrom-Json -Depth 100
    $customize = $arm.resources.customizeImage.properties.template
}

Describe 'Image Build VM identity separation' {
    It 'attaches the image identity when supplied and preserves temporary orchestration system identity' {
        $image = $arm.resources.imageVm.properties.parameters
        $orchestrator = $arm.resources.orchestrationVm.properties.parameters
        $image.userAssignedIdentityResourceIds | Should -Be "[if(not(empty(parameters('userAssignedIdentityResourceId'))), createObject('value', createArray(parameters('userAssignedIdentityResourceId'))), createObject('value', createArray()))]"
        $orchestrator.systemAssignedIdentity.value | Should -Be "[empty(parameters('imageBuildResourceGroupId'))]"
        $orchestrator.userAssignedIdentityResourceIds | Should -Be "[if(and(not(empty(parameters('userAssignedIdentityResourceId'))), or(not(empty(parameters('imageBuildResourceGroupId'))), not(empty(variables('logContainerUri'))))), createObject('value', createArray(parameters('userAssignedIdentityResourceId'))), createObject('value', createArray()))]"
    }

    It 'derives distinct image and orchestration identity values for customization and generalization' {
        $imageIdentity = "[if(empty(parameters('userAssignedIdentityResourceId')), createObject('value', ''), createObject('value', reference('existingUserAssignedIdentity').clientId))]"
        $orchestrationIdentity = "[if(or(empty(parameters('imageBuildResourceGroupId')), empty(parameters('userAssignedIdentityResourceId'))), createObject('value', ''), createObject('value', reference('existingUserAssignedIdentity').clientId))]"
        foreach ($name in @('customizeImage', 'generalizeImageVM')) {
            $parameters = $arm.resources.$name.properties.parameters
            $parameters.imageVmIdentityClientId | Should -Be $imageIdentity
            $parameters.orchestrationVmIdentityClientId | Should -Be $orchestrationIdentity
        }
    }

    It 'uses image identity for shared installer parameters and orchestration identity for restart' {
        ($customize.variables.commonScriptParams | Where-Object name -EQ UserAssignedIdentityClientId).value |
            Should -Be "[parameters('imageVmIdentityClientId')]"
        ($customize.variables.restartVMParameters | Where-Object name -EQ UserAssignedIdentityClientId).value |
            Should -Be "[parameters('orchestrationVmIdentityClientId')]"
        foreach ($name in @('fslogix', 'office', 'onedrive', 'teams', 'optimizeImage')) {
            $customize.resources.$name.properties.parameters | Should -Match "variables\('commonScriptParams'\)"
        }
        foreach ($name in @('customizationBatch', 'vdiCustomizationBatches')) {
            $p = $customize.resources.$name.properties.parameters
            $p.commonScriptParams.value | Should -Be "[variables('commonScriptParams')]"
            $p.imageVmIdentityClientId.value | Should -Be "[parameters('imageVmIdentityClientId')]"
            $p.orchestrationVmIdentityClientId.value | Should -Be "[parameters('orchestrationVmIdentityClientId')]"
            $p.restartVMParameters.value | Should -Be "[variables('restartVMParameters')]"
            $batch = $customize.resources.$name.properties.template.resources
            ($batch.removeRunCommands.properties.parameters | Where-Object name -EQ UserAssignedIdentityClientId).value |
                Should -Be "[parameters('orchestrationVmIdentityClientId')]"
            $batch.applyCustomizations.properties.parameters.imageVmIdentityClientId.value |
                Should -Be "[parameters('imageVmIdentityClientId')]"
            $apply = $batch.applyCustomizations.properties.template.resources
            $apply.applyCustomization.properties.outputBlobManagedIdentity |
                Should -Match "parameters\('imageVmIdentityClientId'\)"
        }
    }

    It 'uses the image identity for image-VM log uploads' {
        foreach ($name in @('removeAppxPackages', 'fslogix', 'office', 'onedrive', 'teams', 'microsoftUpdates', 'optimizeImage', 'cleanupImage', 'imageManifest')) {
            $customize.resources.$name.properties.outputBlobManagedIdentity |
                Should -Match "parameters\('imageVmIdentityClientId'\)"
        }
        $generalize = $arm.resources.generalizeImageVM.properties.template.resources
        ($generalize | Where-Object name -Match "'sysprep'").properties.outputBlobManagedIdentity |
            Should -Match "parameters\('imageVmIdentityClientId'\)"
    }

    It 'uses the supplied log identity on both VMs and the orchestration identity for ARM' {
        $restart = $customize.resources.conditionalRestartPreBuild.properties.template.resources
        $restart.Count | Should -Be 2
        foreach ($resource in $restart) {
            $resource.properties.outputBlobManagedIdentity |
                Should -Match "parameters\('imageVmIdentityClientId'\)"
        }
        $conditional = $restart | Where-Object name -Match 'conditional-restart'
        ($conditional.properties.parameters | Where-Object name -EQ UserAssignedIdentityClientId).value |
            Should -Be "[parameters('orchestrationVmIdentityClientId')]"
        $generalize = $arm.resources.generalizeImageVM.properties.template.resources
        $generalizeCommand = $generalize | Where-Object name -Match "'generalizeImageVm'"
        ($generalizeCommand.properties.parameters | Where-Object name -EQ UserAssignedIdentityClientId).value |
            Should -Be "[parameters('orchestrationVmIdentityClientId')]"
        ($customize.resources.removeRunCommandsMicrosoftSoftware.properties.parameters |
            Where-Object name -EQ UserAssignedIdentityClientId).value |
            Should -Be "[parameters('orchestrationVmIdentityClientId')]"
    }
}
