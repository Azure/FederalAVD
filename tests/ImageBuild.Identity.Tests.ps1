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

    It 'passes report parameters only when log storage is configured' {
        $parameters = $customize.resources.imageManifest.properties.parameters
        $parameters | Should -Match "if\(empty\(parameters\('logBlobContainerUri'\)\), createArray\(\)"
        $parameters | Should -Match "'ReportBlobUri'.*GroupPolicy-.*\.html"
        $parameters | Should -Match "'UserAssignedIdentityClientId'.*parameters\('imageVmIdentityClientId'\)"
        $parameters | Should -Match "'APIVersion'.*variables\('apiVersion'\)"
        $parameters | Should -Match "'BlobStorageSuffix'.*environment\(\).suffixes.storage"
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

Describe 'Image Build policy diagnostics' {
    BeforeAll {
        $scriptPath = Join-Path $root 'deployments\imageBuild\scripts\Get-ImageManifest.ps1'
        $parseErrors = $null
        $syntax = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
        if ($parseErrors) { throw ($parseErrors | Out-String) }
        function Write-Log { param([string]$Message) }
        function Invoke-PolicyDiagnostics { param($ReportBlobUri, $IdentityClientId, $IdentityApiVersion, $BlobSuffix) }
    }

    It 'invokes diagnostics <Expected> times when <Missing>' -TestCases @(
        @{ Missing = 'report URI is missing'; ReportUri = ''; ClientId = 'image-client'; Suffix = 'blob.core.windows.net'; Expected = 0 }
        @{ Missing = 'identity is missing'; ReportUri = 'https://example.blob.core.windows.net/logs/report.html'; ClientId = ''; Suffix = 'blob.core.windows.net'; Expected = 0 }
        @{ Missing = 'blob suffix is missing'; ReportUri = 'https://example.blob.core.windows.net/logs/report.html'; ClientId = 'image-client'; Suffix = ''; Expected = 0 }
        @{ Missing = 'all properties are present'; ReportUri = 'https://example.blob.core.windows.net/logs/report.html'; ClientId = 'image-client'; Suffix = 'blob.core.windows.net'; Expected = 1 }
    ) {
        param($ReportUri, $ClientId, $Suffix, $Expected)
        $condition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and
                $node.Extent.Text -match 'Invoke-PolicyDiagnostics -ReportBlobUri'
        }, $true)
        $condition | Should -Not -BeNullOrEmpty
        $ReportBlobUri = $ReportUri
        $UserAssignedIdentityClientId = $ClientId
        $BlobStorageSuffix = $Suffix
        $APIVersion = '2018-02-01'
        Mock Invoke-PolicyDiagnostics {}
        & ([scriptblock]::Create($condition.Extent.Text))
        Should -Invoke Invoke-PolicyDiagnostics -Times $Expected -Exactly
    }

    It 'uploads the computer policy report using the image identity' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-PolicyDiagnostics'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $script:reportFile = $null
        Mock gpupdate.exe { $script:refreshArguments = @($args); $global:LASTEXITCODE = 0 }
        Mock gpresult.exe {
            $script:reportArguments = @($args)
            $script:reportFile = $args[3]
            [IO.File]::WriteAllText($script:reportFile, '<html>policy report</html>')
            $global:LASTEXITCODE = 0
        }
        Mock Invoke-RestMethod { [pscustomobject]@{ access_token = 'test-token' } }
        Mock Invoke-WebRequest {
            Test-Path -LiteralPath $InFile -PathType Leaf | Should -BeTrue
            (Get-Content -LiteralPath $InFile -Raw) | Should -Be '<html>policy report</html>'
        }
        $uri = 'https://example.blob.core.windows.net/logs/build-policy.html'
        Invoke-PolicyDiagnostics -ReportBlobUri $uri -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net'
        Should -Invoke gpupdate.exe -Times 1 -Exactly
        Should -Invoke gpresult.exe -Times 1 -Exactly
        $script:refreshArguments | Should -Contain '/force'
        $script:refreshArguments | Should -Contain '/wait:-1'
        $script:reportArguments[0] | Should -Be '/scope'
        $script:reportArguments[1] | Should -Be 'computer'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -match 'client_id=image-client' -and $Headers.Metadata -eq 'true' }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -eq $uri -and $Method -eq 'Put' -and $Headers.Authorization -eq 'Bearer test-token' -and
                $Headers['x-ms-blob-type'] -eq 'BlockBlob' -and $ContentType -eq 'text/html'
        }
        Test-Path -LiteralPath $script:reportFile | Should -BeFalse
    }

    It 'rejects a report URI outside the configured blob endpoint' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-PolicyDiagnostics'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        Mock gpupdate.exe { $global:LASTEXITCODE = 0 }
        Mock gpresult.exe { throw 'Report collection must be skipped.' }
        Mock Invoke-RestMethod { throw 'Identity must not be queried.' }
        Mock Invoke-WebRequest { throw 'Upload must be skipped.' }
        { Invoke-PolicyDiagnostics -ReportBlobUri 'https://example.invalid/logs/report.html' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' } | Should -Not -Throw
        Should -Invoke gpresult.exe -Times 0
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'uploads a report with a stale warning when policy refresh fails' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-PolicyDiagnostics'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $script:messages = [Collections.Generic.List[string]]::new()
        Mock Write-Log { $script:messages.Add($Message) }
        Mock gpupdate.exe { $global:LASTEXITCODE = 1 }
        Mock gpresult.exe {
            [IO.File]::WriteAllText($args[3], '<html>policy report</html>')
            $global:LASTEXITCODE = 0
        }
        Mock Invoke-RestMethod { [pscustomobject]@{ access_token = 'test-token' } }
        Mock Invoke-WebRequest {}
        Invoke-PolicyDiagnostics -ReportBlobUri 'https://example.blob.core.windows.net/logs/report.html' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net'
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        ($script:messages -join "`n") | Should -Match 'WARNING: Group Policy refresh failed'
        ($script:messages -join "`n") | Should -Match 'WARNING: The Group Policy report may be stale'
    }

    It 'does not upload a failed policy report' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-PolicyDiagnostics'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $script:reportFile = $null
        Mock gpupdate.exe { $global:LASTEXITCODE = 0 }
        Mock gpresult.exe {
            $script:reportFile = $args[3]
            [IO.File]::WriteAllText($script:reportFile, 'incomplete')
            $global:LASTEXITCODE = 1
        }
        Mock Invoke-RestMethod { throw 'Identity must not be queried.' }
        Mock Invoke-WebRequest { throw 'Upload must be skipped.' }
        { Invoke-PolicyDiagnostics -ReportBlobUri 'https://example.blob.core.windows.net/logs/report.html' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' } | Should -Not -Throw
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Invoke-WebRequest -Times 0
        Test-Path -LiteralPath $script:reportFile | Should -BeFalse
    }

    It 'cleans up the report and redacts the token when upload fails' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-PolicyDiagnostics'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $script:messages = [Collections.Generic.List[string]]::new()
        $script:reportFile = $null
        Mock Write-Log { $script:messages.Add($Message) }
        Mock gpupdate.exe { $global:LASTEXITCODE = 0 }
        Mock gpresult.exe {
            $script:reportFile = $args[3]
            [IO.File]::WriteAllText($script:reportFile, '<html>policy report</html>')
            $global:LASTEXITCODE = 0
        }
        Mock Invoke-RestMethod { [pscustomobject]@{ access_token = 'test-token' } }
        Mock Invoke-WebRequest { throw 'Upload failed with test-token.' }
        { Invoke-PolicyDiagnostics -ReportBlobUri 'https://example.blob.core.windows.net/logs/report.html' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' } | Should -Not -Throw
        Test-Path -LiteralPath $script:reportFile | Should -BeFalse
        ($script:messages -join "`n") | Should -Match 'WARNING: Group Policy report collection or upload failed'
        ($script:messages -join "`n") | Should -Not -Match 'test-token'
    }
}
