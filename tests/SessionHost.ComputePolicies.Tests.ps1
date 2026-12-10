BeforeAll {
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $policyRoot = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy'
    $creationSettings = Get-Content -LiteralPath (Join-Path $policyRoot 'creationSettings.bicep') -Raw
    $creationSettingsRemediation = Get-Content -LiteralPath (Join-Path $policyRoot 'creationSettingsRemediation.bicep') -Raw
    $computeDefinition = Get-Content -LiteralPath (Join-Path $policyRoot 'modules\sessionHostCompute.policyDefinition.bicep') -Raw
    $diskInitiative = Get-Content -LiteralPath (Join-Path $policyRoot 'modules\osDiskSizing.policySetDefinition.bicep') -Raw
    $expansionDefinition = Get-Content -LiteralPath (Join-Path $policyRoot 'modules\osDiskExpansion.policyDefinition.bicep') -Raw
    $expansionTemplate = Get-Content -LiteralPath (Join-Path $policyRoot 'modules\templates\RunCommand\ExpandOSDisk.json') -Raw | ConvertFrom-Json
    $addOn = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostPolicy\main.bicep') -Raw
    $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostPolicy\uiFormDefinition.json') -Raw | ConvertFrom-Json
    $arm = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostPolicy\main.json') -Raw | ConvertFrom-Json
    $computeStep = $form.view.properties.steps | Where-Object name -EQ 'compute'
    $scriptPath = Join-Path $policyRoot 'scripts\Expand-OSDisk.ps1'
    $expansionScript = [scriptblock]::Create((Get-Content -LiteralPath $scriptPath -Raw))
}

Describe 'Session-host compute policy contracts' {
    It 'keeps all new capabilities opt-in and accepts each as the only capability' {
        foreach ($name in @('encryptionAtHost', 'enableAcceleratedNetworking', 'enableOsDiskExpansion')) {
            $arm.parameters.$name.defaultValue | Should -BeFalse
            $addOn | Should -Match "var atLeastOneCapabilityEnabled = [^\r\n]*$name"
        }
        foreach ($name in @('diskEncryptionSetResourceId', 'availabilitySetResourceId')) {
            $arm.parameters.$name.defaultValue | Should -Be ''
            $addOn | Should -Match "var atLeastOneCapabilityEnabled = [^\r\n]*!empty\($name\)"
        }
        $arm.parameters.diskSizeGB.defaultValue | Should -Be 0
        $arm.parameters.diskSizeGB.minValue | Should -Be 0
        $arm.parameters.diskSizeGB.maxValue | Should -Be 4095
        $addOn | Should -Match 'var atLeastOneCapabilityEnabled = [^\r\n]*diskSizeGB > 0'
        $addOn | Should -Match 'enableOsDiskExpansion: enableOsDiskExpansion \|\| diskSizeGB > 0'
    }

    It 'preserves deterministic names and never remediates availability-set placement' {
        foreach ($name in @('avd-sh-compute', 'avd-sh-disk-encryption', 'avd-sh-availability-set', 'avd-sh-accelerated-network', 'avd-sh-os-disk-sizing')) {
            $creationSettings | Should -Match "name: '$name'"
        }
        $remediationNames = [regex]::Match($creationSettingsRemediation, '(?s)var remediationTasks = (.*?)module remediations').Groups[1].Value
        $remediationNames | Should -Not -Match 'avd-sh-availability-set'
        $remediationNames | Should -Match 'avd-sh-os-disk-size'
        $remediationNames | Should -Match 'avd-sh-os-disk-expand'
        $creationSettings | Should -Not -Match 'createRemediation|module remediations'
        $addOn | Should -Match 'module creationSettingsRemediation .* = if \(createRemediation &&'
        $addOn | Should -Match 'dependsOn: \[creationSettingsPolicy\]'
    }

    It 'grants both VM and NIC remediation roles before assignments' {
        $addOn | Should -Match "roleDefinitionId: '9980e02c-c2be-4d73-94e8-173b1dc7cf3c'"
        $creationSettings | Should -Match "roleDefinitionId: '4d97b98b-1d4f-4787-a291-c67834d212e7'"
        $assignmentDependencies = [regex]::Match($creationSettings, '(?s)module policyAssignments .*?dependsOn: \[(.*?)\]').Groups[1].Value
        $assignmentDependencies | Should -Match 'networkContributor'
        foreach ($definition in @('sessionHostComputePolicyDefinition', 'diskEncryptionSetPolicyDefinition', 'availabilitySetPolicyDefinition', 'acceleratedNetworkingPolicyDefinition', 'osDiskSizingInitiative')) {
            $assignmentDependencies | Should -Match $definition
        }
        $creationSettings | Should -Not -Match 'manageVirtualMachineContributorRole|module virtualMachineContributor'
        $addOn | Should -Match 'dependsOn: \[policyOwnershipTag, creationSettingsVirtualMachineContributor\]'
        $core = $arm.resources.creationSettingsPolicy.properties.template
        @($core.resources.PSObject.Properties.Name) | Should -Not -Contain 'virtualMachineContributor'
        @($core.resources.PSObject.Properties.Name) | Should -Not -Contain 'remediations'
        @($core.parameters.PSObject.Properties.Name) | Should -Not -Contain 'createRemediation'
        @($core.parameters.PSObject.Properties.Name) | Should -Not -Contain 'manageVirtualMachineContributorRole'
    }

    It 'uses grow-only values even when encryption at host independently triggers compute modification' {
        $computeDefinition | Should -Match "less: '\[parameters\(\\'diskSizeGB\\'\)\]'"
        $computeDefinition | Should -Match "value: '\[max\(parameters\(\\'diskSizeGB\\'\), int\(if\(empty\(string\(field\("
        $computeDefinition | Should -Not -Match "condition: '[^\r\n]*field\("
    }

    It 'groups VM-request sizing and optional partition expansion without managed-disk growth' {
        $diskInitiative | Should -Match "resource policySetDefinition 'Microsoft.Authorization/policySetDefinitions@"
        @([regex]::Matches($diskInitiative, 'policyDefinitionReferenceId:')).Count | Should -Be 2
        $diskInitiative | Should -Match "policyDefinitionReferenceId: 'configureVmOsDiskSize'"
        $diskInitiative | Should -Match "policyDefinitionReferenceId: 'expandWindowsOsPartition'"
        @([regex]::Matches($diskInitiative, "diskSizeGB: \{ value: '\[parameters\(\\'diskSizeGB\\'\)\]' \}")).Count | Should -Be 2
        $diskInitiative | Should -Match 'encryptionAtHost: \{ value: false \}'
        $diskInitiative | Should -Match "partitionExpansionEffect:"
        $creationSettings | Should -Match 'partitionExpansionEffect: \{ value: configureOsDiskExpansion'
        $creationSettings | Should -Not -Match 'managedOsDiskSize'
        Test-Path -LiteralPath (Join-Path $policyRoot 'modules\managedOsDiskSize.policyDefinition.bicep') | Should -BeFalse
    }

    It 'keeps encryption assignment independent and remediates initiative members explicitly' {
        $creationSettings | Should -Match "encryptionAtHost \? \[\{\s+name: 'avd-sh-compute'"
        $encryptionAssignment = [regex]::Match($creationSettings, "(?s)encryptionAtHost \? \[\{(.*?)\}\] : \[\]").Groups[1].Value
        $encryptionAssignment | Should -Match 'diskSizeGB: \{ value: 0 \}'
        $creationSettingsRemediation | Should -Match "(?s)diskSizeGB > 0 \? \[\{\s+name: 'avd-sh-os-disk-size'\s+assignmentName: 'avd-sh-os-disk-sizing'\s+referenceId: 'configureVmOsDiskSize'"
        $creationSettingsRemediation | Should -Match "(?s)enableOsDiskExpansion \? \[\{\s+name: 'avd-sh-os-disk-expand'\s+assignmentName: 'avd-sh-os-disk-sizing'\s+referenceId: 'expandWindowsOsPartition'"
        $creationSettingsRemediation | Should -Match 'policyDefinitionReferenceId: task.referenceId'
        $creationSettingsRemediation | Should -Match "policyAssignmentId: resourceId\('Microsoft.Authorization/policyAssignments', task.assignmentName\)"
        $creationSettingsRemediation | Should -Not -Match 'availabilitySet'
    }

    It 'embeds only the dedicated expansion script and fails the Run Command on script failure' {
        $command = $expansionTemplate.resources | Where-Object type -EQ 'Microsoft.Compute/virtualMachines/runCommands'
        $variableMatch = [regex]::Match($command.properties.source.script, "^\[variables\('([^']+)'\)\]$")
        $embeddedScript = $expansionTemplate.variables.($variableMatch.Groups[1].Value)
        $embeddedScript | Should -BeExactly (Get-Content -LiteralPath $scriptPath -Raw)
        $command.properties.treatFailureAsDeploymentFailure | Should -BeTrue
        $command.properties.asyncExecution | Should -BeFalse
        $command.name | Should -Match 'ExpandOSDisk-'
        $embeddedScript | Should -Not -Match 'FSLogix|Set-TimeZone|Set-RegistryValue'
        @($command.properties.parameters.name) | Should -Be @('MinimumDiskSizeGB')
    }

    It 'uses successful size-specific completion for Windows disks with an optional minimum' {
        $expansionDefinition | Should -Match 'ExpandOSDisk-'
        $expansionDefinition | Should -Match "diskSizeGB"
        $expansionDefinition | Should -Match "defaultValue: 0"
        $expansionDefinition | Should -Match "value: '\[parameters\(\\'diskSizeGB\\'\)\]', equals: 0"
        $expansionDefinition | Should -Match "osType', equals: 'Windows'"
        $expansionDefinition | Should -Match "diskSizeGB', greaterOrEquals:"
        $expansionDefinition | Should -Match "runCommands/provisioningState'"
        $expansionDefinition | Should -Match "equals: 'Succeeded'"
        $expansionDefinition | Should -Match "evaluationDelay: 'AfterProvisioningSuccess'"
    }
}

Describe 'Session-host compute Portal controls' {
    It 'maps every parameter and gates optional selections' {
        @($form.view.outputs.parameters.PSObject.Properties.Name | Sort-Object) |
            Should -Be @($arm.parameters.PSObject.Properties.Name | Sort-Object)
        $steps = @{ compute = @{ enableDiskEncryptionSet = $false; enableAvailabilitySet = $false; enableOsDiskSizing = $false } }
        foreach ($name in @('diskEncryptionSetResourceId', 'availabilitySetResourceId')) {
            Invoke-CuiExpression $form.view.outputs.parameters.$name $steps | Should -Be ''
        }
        Invoke-CuiExpression $form.view.outputs.parameters.diskSizeGB $steps | Should -Be 0
        Invoke-CuiExpression $form.view.outputs.parameters.enableOsDiskExpansion $steps | Should -BeFalse
        $steps.compute.enableOsDiskSizing = $true
        $steps.compute.diskSizeGB = ''
        Invoke-CuiExpression $form.view.outputs.parameters.diskSizeGB $steps | Should -Be 0
        Invoke-CuiExpression $form.view.outputs.parameters.enableOsDiskExpansion $steps | Should -BeTrue
        $steps.compute.diskSizeGB = '256'
        Invoke-CuiExpression $form.view.outputs.parameters.diskSizeGB $steps | Should -BeOfType ([int])
        Invoke-CuiExpression $form.view.outputs.parameters.diskSizeGB $steps | Should -Be 256
        $steps.compute.enableDiskEncryptionSet = $true
        $steps.compute.diskEncryptionSet = @{ id = '/example/des' }
        Invoke-CuiExpression $form.view.outputs.parameters.diskEncryptionSetResourceId $steps | Should -Be '/example/des'
        $steps.compute.enableAvailabilitySet = $true
        $steps.compute.availabilitySet = @{ id = '/example/set' }
        Invoke-CuiExpression $form.view.outputs.parameters.availabilitySetResourceId $steps | Should -Be '/example/set'
    }

    It 'accepts a blank optional target or positive integers from 1 through 4095' {
        $sizeControl = $computeStep.elements | Where-Object name -EQ 'diskSizeGB'
        $sizeControl.constraints.required | Should -BeFalse
        $sizeControl.defaultValue | Should -Be ''
        '' | Should -Match $sizeControl.constraints.regex
        foreach ($size in 1..4095) {
            [string]$size | Should -Match $sizeControl.constraints.regex
        }
        foreach ($invalid in @('0', '4096', '9999', '-1', '1.5', '01', ' 256', '256 ')) {
            $invalid | Should -Not -Match $sizeControl.constraints.regex
        }
    }

    It 'keeps the existing capabilities separate and all new switches disabled by default' {
        @($computeStep.elements | Where-Object type -EQ 'Microsoft.Common.CheckBox').Count | Should -Be 5
        foreach ($control in @($computeStep.elements | Where-Object type -EQ 'Microsoft.Common.CheckBox')) {
            $control.constraints.required | Should -BeFalse
            @($control.PSObject.Properties.Name) | Should -Not -Contain 'defaultValue'
        }
        foreach ($name in @('diskEncryptionSet', 'availabilitySet')) {
            $control = $computeStep.elements | Where-Object name -EQ $name
            $control.type | Should -Be 'Microsoft.Solutions.ResourceSelector'
            $control.constraints.required | Should -BeTrue
        }
    }
}

Describe 'Shared partition expansion execution' {
    It 'accepts an omitted target at the script, template, policy and initiative boundaries' {
        $expansionTemplate.parameters.diskSizeGB.defaultValue | Should -Be 0
        $expansionTemplate.parameters.diskSizeGB.minValue | Should -Be 0
        $diskInitiative | Should -Match '(?s)diskSizeGB: \{\s+type: .Integer.\s+defaultValue: 0'
        $creationSettings | Should -Match 'var configureOsDiskExpansion = enableOsDiskExpansion\r?\n'
        $creationSettings | Should -Match 'var configureOsDiskSizing = diskSizeGB > 0 \|\| configureOsDiskExpansion'
    }

    It 'uses the dedicated command for automated hosts without duplicating initialization expansion' {
        $adapter = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments/automatedHostPools/policy/main.bicep') -Raw
        $initializer = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments/automatedHostPools/scripts/Initialize-SessionHost.ps1') -Raw
        $adapter | Should -Match 'enableOsDiskExpansion: true'
        $initializer | Should -Not -Match 'diskpart|Get-Partition|Resizing OS Disk'
    }
}

Describe 'Standalone Windows OS partition expansion' {
    BeforeAll {
        function Update-HostStorageCache { [CmdletBinding()] param() }
        function Get-Partition { [CmdletBinding()] param($DriveLetter) }
        function Get-Disk { [CmdletBinding()] param($Number) }
        function diskpart.exe { param($Switch, $ScriptPath) }
    }

    BeforeEach {
        $script:originalSystemDrive = $env:SystemDrive
        $script:originalTemp = $env:TEMP
        $env:SystemDrive = 'Z:'
        $env:TEMP = $TestDrive
        $script:partitionSize = 127GB
        $script:diskSize = 256GB
        $script:freeExtent = 128GB
        $script:diskpartCalls = 0
        $script:diskpartScript = ''
        Mock Update-HostStorageCache {}
        Mock Get-Partition {
            [pscustomobject]@{ DiskNumber = 3; PartitionNumber = 2; Size = $script:partitionSize }
        }
        Mock Get-Disk {
            [pscustomobject]@{ Size = $script:diskSize; LargestFreeExtent = $script:freeExtent }
        }
        Mock diskpart.exe {
            $script:diskpartCalls++
            $script:diskpartScript = Get-Content -LiteralPath $ScriptPath -Raw
            $script:partitionSize = 255GB
            $script:freeExtent = 1MB
            $global:LASTEXITCODE = 0
            'DiskPart successfully extended the volume.'
        }
    }

    AfterEach {
        $env:SystemDrive = $script:originalSystemDrive
        $env:TEMP = $script:originalTemp
    }

    It 'expands the discovered system partition and verifies capacity without assuming C or disk zero' {
        . $expansionScript -MinimumDiskSizeGB 256 | Out-Null
        $script:diskpartCalls | Should -Be 1
        $script:diskpartScript | Should -Match "select disk 3\r\nselect partition 2\r\nextend"
        Should -Invoke Get-Partition -Times 2 -Exactly -ParameterFilter { $DriveLetter -eq 'Z' }
        $script:partitionSize | Should -Be 255GB
        @(Get-ChildItem -LiteralPath $TestDrive -Filter 'FederalAVD-ExpandOSDisk-*.txt').Count | Should -Be 0
    }

    It 'is idempotent when no significant unallocated space remains, including larger disks' {
        $script:diskSize = 512GB
        $script:partitionSize = 511GB
        $script:freeExtent = 1MB
        . $expansionScript -MinimumDiskSizeGB 256 | Out-Null
        $script:diskpartCalls | Should -Be 0
        $script:partitionSize | Should -Be 511GB
    }

    It 'expands available space when the target is omitted or zero' -ForEach @(
        @{ Arguments = @{} }
        @{ Arguments = @{ MinimumDiskSizeGB = 0 } }
    ) {
        . $expansionScript @Arguments | Out-Null
        $script:diskpartCalls | Should -Be 1
        $script:partitionSize | Should -Be 255GB
    }

    It 'does nothing without a target when the partition already fills the disk' {
        $script:diskSize = 128GB
        $script:freeExtent = 1MB
        . $expansionScript | Out-Null
        $script:diskpartCalls | Should -Be 0
    }

    It 'fails before DiskPart when the Azure disk has not reached the requested minimum' {
        $script:diskSize = 128GB
        { . $expansionScript -MinimumDiskSizeGB 256 } | Should -Throw '*Deallocate the VM*'
        $script:diskpartCalls | Should -Be 0
    }

    It 'does not hide DiskPart failures and cleans up its unique script' {
        Mock diskpart.exe {
            $global:LASTEXITCODE = 5
            'DiskPart encountered an error.'
        }
        { . $expansionScript -MinimumDiskSizeGB 256 } | Should -Throw '*exit code 5*'
        @(Get-ChildItem -LiteralPath $TestDrive -Filter 'FederalAVD-ExpandOSDisk-*.txt').Count | Should -Be 0
    }

    It 'fails when DiskPart reports success but a blocked layout leaves the partition unchanged' {
        Mock diskpart.exe { $global:LASTEXITCODE = 0 }
        { . $expansionScript -MinimumDiskSizeGB 256 } | Should -Throw '*recovery partition*'
    }

    It 'fails if only part of the unallocated space was consumed' {
        Mock diskpart.exe {
            $global:LASTEXITCODE = 0
            $script:partitionSize = 200GB
            $script:freeExtent = 55GB
        }
        { . $expansionScript -MinimumDiskSizeGB 256 } | Should -Throw '*unallocated space*'
    }

    It 'propagates storage enumeration errors rather than claiming success' {
        Mock Update-HostStorageCache { throw 'Storage refresh failed' }
        { . $expansionScript -MinimumDiskSizeGB 256 } | Should -Throw '*Storage refresh failed*'
        $script:diskpartCalls | Should -Be 0
    }

    It 'has valid PowerShell syntax and ASCII-only content' {
        $tokens = $null
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)
        @($errors).Count | Should -Be 0
        @((Get-Content $scriptPath) | Where-Object { $_ -match '[^\x00-\x7E]' }).Count | Should -Be 0
    }
}
