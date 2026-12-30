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
        $parameters | Should -Match "'ReportBlobUri'.*Image-Manifest-.*\.zip"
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
        foreach ($functionName in @('Read-LocalRegistryPolicy', 'ConvertTo-ManifestCsv', 'ConvertTo-LocalPolicyCsv', 'Export-ImageManifestEvidence', 'Invoke-ImageManifestPackage')) {
            $definition = $syntax.Find({
                param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
            }, $true)
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        function Write-Log { param([string]$Message) }
        function Invoke-ImageManifestPackage { param($ReportBlobUri, $IdentityClientId, $IdentityApiVersion, $BlobSuffix, $OperatingSystem, $Applications, $Hotfixes) }
    }

    It 'reads policy instructions in order and rejects malformed files' {
        $reader = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Read-LocalRegistryPolicy'
        }, $true)
        . ([scriptblock]::Create($reader.Extent.Text))
        $artifact = Join-Path $root 'customer-examples\artifacts\Configure-OneDrivePolicy\Configure-OneDrivePolicy.ps1'
        $artifactSyntax = [Management.Automation.Language.Parser]::ParseFile($artifact, [ref]$null, [ref]$null)
        $writer = $artifactSyntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Write-PRegFile'
        }, $true)
        . ([scriptblock]::Create($writer.Extent.Text))
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $entries = [Collections.Generic.List[hashtable]]::new()
        $entries.Add(@{ Key = 'Software\Policies\Example'; Name = '**DelVals.'; Type = 1; Size = 4; Data = [byte[]](32, 0, 0, 0) })
        $entries.Add(@{ Key = 'Software\Policies\Example'; Name = 'Value'; Type = 4; Size = 4; Data = [BitConverter]::GetBytes([uint32]42) })
        $path = Join-Path $TestDrive 'Registry.pol'
        Write-PRegFile -Path $path -Entries $entries
        $parsed = Read-LocalRegistryPolicy -Path $path
        $parsed.Count | Should -Be 2
        $parsed[0].Name | Should -Be '**DelVals.'
        $parsed[1].Name | Should -Be 'Value'
        [BitConverter]::ToUInt32($parsed[1].Data, 0) | Should -Be 42
        $formatter = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'ConvertTo-LocalPolicyCsv'
        }, $true)
        . ([scriptblock]::Create($formatter.Extent.Text))
        $report = ConvertTo-LocalPolicyCsv -Entries $parsed
        $report | Should -Match '"Path","ValueName","Value","Type"'
        $report | Should -Not -Match '\*\*DelVals\.'
        $report | Should -Not -Match 'raw-base64'
        $rows = @($report | ConvertFrom-Csv)
        $rows.Count | Should -Be 1
        $rows[0].Path | Should -Be 'Software\Policies\Example'
        $rows[0].ValueName | Should -Be 'Value'
        $rows[0].Value | Should -Be '42'
        $rows[0].Type | Should -Be 'REG_DWORD'
        (ConvertTo-LocalPolicyCsv -Entries @() | ConvertFrom-Csv).Count | Should -Be 0
        [IO.File]::WriteAllBytes($path, [byte[]](0x50, 0x52, 0x65, 0x67, 1))
        { Read-LocalRegistryPolicy -Path $path } | Should -Throw
    }

    It 'invokes diagnostics <Expected> times when <Missing>' -TestCases @(
        @{ Missing = 'report URI is missing'; ReportUri = ''; ClientId = 'image-client'; Suffix = 'blob.core.windows.net'; Expected = 0 }
        @{ Missing = 'identity is missing'; ReportUri = 'https://example.blob.core.windows.net/logs/report.zip'; ClientId = ''; Suffix = 'blob.core.windows.net'; Expected = 0 }
        @{ Missing = 'blob suffix is missing'; ReportUri = 'https://example.blob.core.windows.net/logs/report.zip'; ClientId = 'image-client'; Suffix = ''; Expected = 0 }
        @{ Missing = 'all properties are present'; ReportUri = 'https://example.blob.core.windows.net/logs/report.zip'; ClientId = 'image-client'; Suffix = 'blob.core.windows.net'; Expected = 1 }
    ) {
        param($ReportUri, $ClientId, $Suffix, $Expected)
        $condition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and
                $node.Extent.Text -match 'Invoke-ImageManifestPackage -ReportBlobUri'
        }, $true)
        $condition | Should -Not -BeNullOrEmpty
        $ReportBlobUri = $ReportUri
        $UserAssignedIdentityClientId = $ClientId
        $BlobStorageSuffix = $Suffix
        $APIVersion = '2018-02-01'
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        $apps = @()
        $hotfixes = @()
        Mock Invoke-ImageManifestPackage {}
        & ([scriptblock]::Create($condition.Extent.Text))
        Should -Invoke Invoke-ImageManifestPackage -Times $Expected -Exactly
    }

    It 'passes an empty application array when no applications were found' {
        $condition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and
                $node.Extent.Text -match 'Invoke-ImageManifestPackage -ReportBlobUri'
        }, $true)
        $ReportBlobUri = 'https://example.blob.core.windows.net/logs/report.zip'
        $UserAssignedIdentityClientId = 'image-client'
        $BlobStorageSuffix = 'blob.core.windows.net'
        $APIVersion = '2018-02-01'
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test' }
        $apps = $null
        $hotfixes = @()
        Mock Invoke-ImageManifestPackage {}
        & ([scriptblock]::Create($condition.Extent.Text))
        Should -Invoke Invoke-ImageManifestPackage -Times 1 -Exactly -ParameterFilter {
            $null -ne $Applications -and $Applications.Count -eq 0 -and
                $null -ne $Hotfixes -and $Hotfixes.Count -eq 0
        }
    }

    It 'collects policy files and native security and audit exports' {
        $policyRoot = Join-Path $TestDrive 'GroupPolicy'
        $machineDirectory = Join-Path $policyRoot 'Machine'
        $outputDirectory = Join-Path $TestDrive 'Evidence'
        [void][IO.Directory]::CreateDirectory($machineDirectory)
        [void][IO.Directory]::CreateDirectory($outputDirectory)
        [IO.File]::WriteAllBytes((Join-Path $machineDirectory 'Registry.pol'), [byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0))
        Mock secedit.exe {
            $index = [Array]::IndexOf($args, '/cfg')
            [IO.File]::WriteAllText($args[$index + 1], '[System Access]')
            $global:LASTEXITCODE = 0
        }
        Mock auditpol.exe {
            $fileArgument = @($args | Where-Object { $_ -like '/file:*' })[0]
            [IO.File]::WriteAllText($fileArgument.Substring(6), "Machine Name,System Audit Policy`r`n")
            $global:LASTEXITCODE = 0
        }
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        Export-ImageManifestEvidence -DestinationDirectory $outputDirectory -GroupPolicyRoot $policyRoot -OperatingSystem $operatingSystem -Applications @() -Hotfixes @()
        foreach ($name in @('OperatingSystem.csv', 'InstalledApplications.csv', 'WindowsHotfixes.csv', 'LocalPolicy/Machine-RegistryPolicy.csv', 'LocalPolicy/User-RegistryPolicy.csv', 'LocalPolicy/SecurityPolicy.inf', 'LocalPolicy/AuditPolicy.csv', 'CollectionStatus.txt')) {
            Test-Path -LiteralPath (Join-Path $outputDirectory $name) | Should -BeTrue
        }
        (Get-Content (Join-Path $outputDirectory 'CollectionStatus.txt') -Raw) | Should -Match 'LocalPolicy/User-RegistryPolicy.csv: collected.'
        Should -Invoke secedit.exe -Times 1 -Exactly
        Should -Invoke auditpol.exe -Times 1 -Exactly
    }

    It 'writes header-only inventory files when collections are null' {
        $outputDirectory = Join-Path $TestDrive 'NullInventory'
        [void][IO.Directory]::CreateDirectory($outputDirectory)
        Mock secedit.exe {
            $index = [Array]::IndexOf($args, '/cfg')
            [IO.File]::WriteAllText($args[$index + 1], '[System Access]')
            $global:LASTEXITCODE = 0
        }
        Mock auditpol.exe {
            $fileArgument = @($args | Where-Object { $_ -like '/file:*' })[0]
            [IO.File]::WriteAllText($fileArgument.Substring(6), "Machine Name,Policy`r`n")
            $global:LASTEXITCODE = 0
        }
        $os = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        Export-ImageManifestEvidence -DestinationDirectory $outputDirectory -GroupPolicyRoot (Join-Path $TestDrive 'MissingPolicy') -OperatingSystem $os -Applications $null -Hotfixes $null
        [IO.File]::ReadAllText((Join-Path $outputDirectory 'InstalledApplications.csv')) |
            Should -BeExactly ('"DisplayName","DisplayVersion","Publisher"' + "`r`n")
        [IO.File]::ReadAllText((Join-Path $outputDirectory 'WindowsHotfixes.csv')) |
            Should -BeExactly ('"HotFixID","Description","InstalledOn"' + "`r`n")
        Should -Invoke secedit.exe -Times 1 -Exactly
        Should -Invoke auditpol.exe -Times 1 -Exactly
    }

    It 'records an export failure without including a partial security file' {
        $outputDirectory = Join-Path $TestDrive 'PartialEvidence'
        [void][IO.Directory]::CreateDirectory($outputDirectory)
        [void][IO.Directory]::CreateDirectory((Join-Path $outputDirectory 'Machine-RegistryPolicy.csv'))
        Mock secedit.exe {
            $index = [Array]::IndexOf($args, '/cfg')
            [IO.File]::WriteAllText($args[$index + 1], 'partial')
            $global:LASTEXITCODE = 1
        }
        Mock auditpol.exe {
            $fileArgument = @($args | Where-Object { $_ -like '/file:*' })[0]
            [IO.File]::WriteAllText($fileArgument.Substring(6), "Machine Name,System Audit Policy`r`n")
            $global:LASTEXITCODE = 0
        }
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        Export-ImageManifestEvidence -DestinationDirectory $outputDirectory -GroupPolicyRoot (Join-Path $TestDrive 'MissingGroupPolicy') -OperatingSystem $operatingSystem -Applications @() -Hotfixes @()
        Test-Path -LiteralPath (Join-Path $outputDirectory 'LocalPolicy/SecurityPolicy.inf') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $outputDirectory 'LocalPolicy/AuditPolicy.csv') | Should -BeTrue
        $status = Get-Content (Join-Path $outputDirectory 'CollectionStatus.txt') -Raw
        $status | Should -Match 'LocalPolicy/Machine-RegistryPolicy.csv: collected.'
        $status | Should -Match 'LocalPolicy/SecurityPolicy.inf: FAILED'
    }

    It 'uploads the policy ZIP using the image identity without refreshing policy' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-ImageManifestPackage'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $script:reportFile = $null
        $script:collectionDirectory = $null
        $script:messages = [Collections.Generic.List[string]]::new()
        Mock gpupdate.exe { throw 'Policy refresh must not run.' }
        Mock gpresult.exe { throw 'gpresult must not run.' }
        Mock Write-Log { $script:messages.Add($Message) }
        Mock Export-ImageManifestEvidence -MockWith {
            param($DestinationDirectory, $OperatingSystem, $Applications, $Hotfixes, $GroupPolicyRoot)
            $script:collectionDirectory = $DestinationDirectory
            [IO.File]::WriteAllText((Join-Path $DestinationDirectory 'CollectionStatus.txt'), 'fixture')
        }
        Mock Invoke-RestMethod { [pscustomobject]@{ access_token = 'test-token' } }
        Mock Invoke-WebRequest {
            $script:reportFile = $InFile
            Test-Path -LiteralPath $InFile -PathType Leaf | Should -BeTrue
            $archive = [IO.Compression.ZipFile]::OpenRead($InFile)
            try { @($archive.Entries.FullName) | Should -Contain 'CollectionStatus.txt' }
            finally { $archive.Dispose() }
        }
        $expectedUploadUri = 'https://example.blob.core.windows.net/logs/build-policy.zip'
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        Invoke-ImageManifestPackage -ReportBlobUri $expectedUploadUri -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' -OperatingSystem $operatingSystem -Applications @() -Hotfixes @()
        ($script:messages -join "`n") | Should -Match 'Image manifest package uploaded'
        Should -Invoke gpupdate.exe -Times 0
        Should -Invoke gpresult.exe -Times 0
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -match 'client_id=image-client' -and $Headers.Metadata -eq 'true' }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -eq $expectedUploadUri -and $Method -eq 'Put' -and $Headers.Authorization -eq 'Bearer test-token' -and
                $Headers['x-ms-blob-type'] -eq 'BlockBlob' -and $ContentType -eq 'application/zip'
        }
        $script:reportFile | Should -Not -BeNullOrEmpty
        Test-Path -LiteralPath $script:reportFile | Should -BeFalse
        Test-Path -LiteralPath $script:collectionDirectory | Should -BeFalse
    }

    It 'rejects a report URI outside the configured blob endpoint' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-ImageManifestPackage'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        Mock Export-ImageManifestEvidence { throw 'Report collection must be skipped.' }
        Mock Invoke-RestMethod { throw 'Identity must not be queried.' }
        Mock Invoke-WebRequest { throw 'Upload must be skipped.' }
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        { Invoke-ImageManifestPackage -ReportBlobUri 'https://example.invalid/logs/report.zip' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' -OperatingSystem $operatingSystem -Applications @() -Hotfixes @() } | Should -Not -Throw
        Should -Invoke Export-ImageManifestEvidence -Times 0
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'does not upload when policy collection fails' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-ImageManifestPackage'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        Mock Export-ImageManifestEvidence { throw 'Collection failed.' }
        Mock Invoke-RestMethod { throw 'Identity must not be queried.' }
        Mock Invoke-WebRequest { throw 'Upload must be skipped.' }
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        { Invoke-ImageManifestPackage -ReportBlobUri 'https://example.blob.core.windows.net/logs/report.zip' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' -OperatingSystem $operatingSystem -Applications @() -Hotfixes @() } | Should -Not -Throw
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'cleans up the report and redacts the token when upload fails' {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-ImageManifestPackage'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $script:messages = [Collections.Generic.List[string]]::new()
        $script:reportFile = $null
        Mock Write-Log { $script:messages.Add($Message) }
        Mock Export-ImageManifestEvidence -MockWith {
            param($DestinationDirectory, $OperatingSystem, $Applications, $Hotfixes, $GroupPolicyRoot)
            [IO.File]::WriteAllText((Join-Path $DestinationDirectory 'CollectionStatus.txt'), 'fixture')
        }
        Mock Invoke-RestMethod { [pscustomobject]@{ access_token = 'test-token' } }
        Mock Invoke-WebRequest { $script:reportFile = $InFile; throw 'Upload failed with test-token.' }
        $operatingSystem = [pscustomobject]@{ ProductName = 'Test'; EditionID = 'Test'; DisplayVersion = 'Test'; Build = '1.0'; InstallDateUtc = ''; CollectedUtc = '2026-01-01 00:00:00' }
        { Invoke-ImageManifestPackage -ReportBlobUri 'https://example.blob.core.windows.net/logs/report.zip' -IdentityClientId 'image-client' -IdentityApiVersion '2018-02-01' -BlobSuffix 'blob.core.windows.net' -OperatingSystem $operatingSystem -Applications @() -Hotfixes @() } | Should -Not -Throw
        Test-Path -LiteralPath $script:reportFile | Should -BeFalse
        ($script:messages -join "`n") | Should -Match 'WARNING: Image manifest package collection or upload failed'
        ($script:messages -join "`n") | Should -Not -Match 'test-token'
    }
}
