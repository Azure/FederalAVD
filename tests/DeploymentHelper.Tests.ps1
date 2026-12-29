BeforeDiscovery {
    $entryPointPaths = @(
        'deployments\hostpools\hostpool.json'
        'deployments\automatedHostPools\automatedHostPool.json'
        'deployments\add-ons\fslogixStorage\main.json'
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $helperPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\deploymentHelper\deploy.bicep'
    $entryPointPaths = @(
        'deployments\hostpools\hostpool.json'
        'deployments\automatedHostPools\automatedHostPool.json'
        'deployments\add-ons\fslogixStorage\main.json'
    )
}

Describe 'Deployment helper OS disk SKU' {
    BeforeAll {
        $helper = Get-Content -LiteralPath $helperPath -Raw
    }

    It 'uses a fixed Standard SSD independent of workload disk settings' {
        $helper | Should -Match "osDiskSku: 'StandardSSD_LRS'"
        $helper | Should -Not -Match '(?m)^param diskSku string\s*$'
    }

    It 'embeds the fixed helper SKU in <_>' -ForEach $entryPointPaths {
        $relativePath = $_
        $arm = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
        $arm | Should -Match '"osDiskSku"\s*:\s*\{\s*"value"\s*:\s*"StandardSSD_LRS"'
    }
}

Describe 'Deployment helper security resource group permissions' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
        $helper = Get-Content -LiteralPath $helperPath -Raw
    }

    It 'grants security RBAC administration only to clean up confidential disk key permissions' {
        $helper | Should -Not -Match 'CustomManaged'
        $helper | Should -Match '(?m)^var roleAssignmentsManagementRBACAdmin = !empty\(roleAssignmentsManagementConfidentialVMDiskEncryption\)\s*$'
        $helper | Should -Match "(?m)^var roleAssignmentsManagementConfidentialVMDiskEncryption = confidentialVMOSDiskEncryption && keyManagementDisks == 'CustomerManagedHSM'\s*$"
    }

    It 'embeds the same security RBAC condition in <_>' -ForEach $entryPointPaths {
        $template = Get-Content -LiteralPath (Join-Path $repoRoot $_) -Raw | ConvertFrom-Json -Depth 100
        $condition = $template.resources.deploymentHelper.properties.template.variables.roleAssignmentsManagementRBACAdmin
        $condition | Should -BeExactly "[if(not(empty(variables('roleAssignmentsManagementConfidentialVMDiskEncryption'))), createArray(createObject('roleDefinitionId', variables('roleDefinitions').RoleBasedAccessControlAdministrator, 'depName', 'Security-RBACAdmin', 'resourceGroup', parameters('resourceGroupSecurity'))), createArray())]"
    }

    It 'evaluates disk, storage, and confidential VM permission combinations' {
        $definitions = foreach ($name in @('roleAssignmentsManagementConfidentialVMDiskEncryption', 'roleAssignmentsManagementRBACAdmin')) {
            $match = [regex]::Match($helper, "(?ms)^var $name = .*?(?=^var )")
            if (-not $match.Success) { throw "Missing $name definition." }
            $match.Value
        }
        $cases = @(
            @{ Name = 'platform'; Disk = 'PlatformManaged'; Storage = 'PlatformManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'disk-cmk'; Disk = 'CustomerManaged'; Storage = 'PlatformManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'disk-hsm'; Disk = 'CustomerManagedHSM'; Storage = 'PlatformManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'disk-double'; Disk = 'PlatformManagedAndCustomerManaged'; Storage = 'PlatformManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'disk-double-hsm'; Disk = 'PlatformManagedAndCustomerManagedHSM'; Storage = 'PlatformManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'storage-cmk'; Disk = 'PlatformManaged'; Storage = 'CustomerManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'storage-hsm'; Disk = 'PlatformManaged'; Storage = 'CustomerManagedHSM'; Confidential = $false; Expected = 0 }
            @{ Name = 'combined'; Disk = 'CustomerManaged'; Storage = 'CustomerManaged'; Confidential = $false; Expected = 0 }
            @{ Name = 'confidential-other-key'; Disk = 'CustomerManaged'; Storage = 'PlatformManaged'; Confidential = $true; Expected = 0 }
            @{ Name = 'confidential'; Disk = 'CustomerManagedHSM'; Storage = 'PlatformManaged'; Confidential = $true; Expected = 1 }
            @{ Name = 'confidential-storage'; Disk = 'CustomerManagedHSM'; Storage = 'CustomerManagedHSM'; Confidential = $true; Expected = 1 }
        )
        foreach ($case in $cases) {
            $directory = Join-Path $TestDrive $case.Name
            New-Item -ItemType Directory -Path $directory -ErrorAction Stop | Out-Null
            $path = Join-Path $directory 'permissions.bicep'
            $confidential = $case.Confidential.ToString().ToLowerInvariant()
            $fixture = @"
targetScope = 'local'
var confidentialVMOSDiskEncryption = $confidential
var keyManagementDisks = '$($case.Disk)'
var keyManagementStorageAccounts = '$($case.Storage)'
var resourceGroupSecurity = 'security'
var roleDefinitions = { KeyVaultCryptoOfficer: 'crypto', RoleBasedAccessControlAdministrator: 'admin' }
$($definitions -join "`n")
output encodedResults string = base64(string({ crypto: roleAssignmentsManagementConfidentialVMDiskEncryption, admin: roleAssignmentsManagementRBACAdmin }))
"@
            [IO.File]::WriteAllText($path, $fixture, [Text.Encoding]::ASCII)
            $result = Invoke-TestNamingVectors -TemplateFile $path
            @($result.crypto.value).Count | Should -Be $case.Expected -Because $case.Name
            @($result.admin.value).Count | Should -Be $case.Expected -Because $case.Name
            if ($case.Expected) {
                $result.crypto.value[0].roleDefinitionId | Should -Be 'crypto'
                $result.admin.value[0].roleDefinitionId | Should -Be 'admin'
            }
        }
    }
}

Describe 'Deployment helper administrator credentials' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $helper = Get-Content -LiteralPath $helperPath -Raw
        $standard = Get-Content (Join-Path $repoRoot 'deployments\hostpools\hostpool.json') -Raw | ConvertFrom-Json -Depth 100
        $automated = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json') -Raw | ConvertFrom-Json -Depth 100
        $storage = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.json') -Raw | ConvertFrom-Json -Depth 100
        $form = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $identity = $form.view.properties.steps | Where-Object name -eq 'identity'
    }

    It 'accepts secure helper credentials and does not derive a predictable password' {
        foreach ($name in @('virtualMachineAdminUserName', 'virtualMachineAdminPassword')) {
            $helper | Should -Match "(?s)@secure\(\)\s*@description\('[^']*'\)\s*param $name string"
            foreach ($template in @($standard, $automated, $storage)) {
                $template.resources.deploymentHelper.properties.template.parameters.$name.type | Should -Be 'secureString'
                $vm = $template.resources.deploymentHelper.properties.template.resources.virtualMachine
                $target = if ($name -eq 'virtualMachineAdminUserName') { 'adminUsername' } else { 'adminPassword' }
                $vm.properties.parameters.$target.value | Should -Be "[parameters('$name')]"
            }
        }
        $helper | Should -Not -Match "var virtualMachineAdminPassword\s*="
        foreach ($name in @('domainJoinUserPrincipalName', 'domainJoinUserPassword')) {
            $helper | Should -Match "(?s)@secure\(\)\s*@description\('[^']*'\)\s*param $name string"
        }
        $helper | Should -Match "Password: domainJoinUserPassword"
        $helper | Should -Match "User: domainJoinUserPrincipalName"
    }

    It 'uses the same manual or vault credentials as standard session hosts' {
        foreach ($name in @('virtualMachineAdminUserName', 'virtualMachineAdminPassword')) {
            $helperCredential = $standard.resources.deploymentHelper.properties.parameters.$name | ConvertTo-Json -Depth 30 -Compress
            $hostCredential = $standard.resources.sessionHosts.properties.parameters.$name | ConvertTo-Json -Depth 30 -Compress
            $helperCredential | Should -BeExactly $hostCredential
        }
    }

    It 'uses the same validated secret names as automated session hosts' {
        $parameters = $automated.resources.deploymentHelper.properties.parameters
        foreach ($case in @(
            @{ Field = 'virtualMachineAdminUserName'; Override = 'vmAdministratorUsernameSecretUri'; Default = 'VirtualMachineAdminUserName' }
            @{ Field = 'virtualMachineAdminPassword'; Override = 'vmAdministratorPasswordSecretUri'; Default = 'VirtualMachineAdminPassword' }
        )) {
            $reference = $parameters.($case.Field).reference
            $reference.keyVault.id | Should -Match "credentialsKeyVaultResourceId"
            $reference.secretName | Should -Match ([regex]::Escape("parameters('$($case.Override)')"))
            $reference.secretName | Should -Match $case.Default
            $reference.secretName | Should -Match "startsWith"
            $reference.secretName | Should -Match "fail\("
        }
    }

    It 'provides generated defaults and uses the existing vault for add-on VM credentials' {
        foreach ($name in @('virtualMachineAdminUserName', 'virtualMachineAdminPassword')) {
            $storage.parameters.$name.type | Should -Be 'secureString'
            $storage.parameters.$name.defaultValue | Should -Match 'newGuid\('
            $value = $storage.resources.deploymentHelper.properties.parameters.$name | ConvertTo-Json -Depth 30 -Compress
            $value | Should -Match 'credentialsKeyVaultResourceId'
            $value | Should -Match 'reference'
            $value | Should -Match ([regex]::Escape("parameters('$name')"))
            $value | Should -Match 'fail\('
        }
    }

    It 'resolves matching automated secret URIs and rejects different vaults and versions' {
        . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
        $source = Get-Content (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep') -Raw
        $definitions = foreach ($name in @(
            'effectiveVmAdministratorUsernameSecretUri', 'effectiveVmAdministratorPasswordSecretUri',
            'helperVmUsernameSecretName', 'helperVmPasswordSecretName'
        )) {
            $match = [regex]::Match($source, "(?ms)^var $name = .*?(?=^var )")
            if (-not $match.Success) { throw "Missing $name definition." }
            $match.Value
        }
        $cases = @(
            @{ Name = 'defaults'; Username = ''; Password = ''; Expected = @('VirtualMachineAdminUserName', 'VirtualMachineAdminPassword') }
            @{ Name = 'custom'; Username = 'https://vault.example.test/secrets/admin-user'; Password = 'https://vault.example.test/secrets/admin-pass'; Expected = @('admin-user', 'admin-pass') }
            @{ Name = 'wrong-vault'; Username = 'https://other.example.test/secrets/admin-user'; Password = ''; Expected = $null }
            @{ Name = 'versioned'; Username = ''; Password = 'https://vault.example.test/secrets/admin-pass/version'; Expected = $null }
        )
        foreach ($case in $cases) {
            $directory = Join-Path $TestDrive $case.Name
            New-Item -ItemType Directory -Path $directory -ErrorAction Stop | Out-Null
            $path = Join-Path $directory 'secrets.bicep'
            $fixture = @"
targetScope = 'local'
var credentialsKeyVaultSecretBaseUri = 'https://vault.example.test/secrets'
param vmAdministratorUsernameSecretUri string = '$($case.Username)'
param vmAdministratorPasswordSecretUri string = '$($case.Password)'
$($definitions -join "`n")
output encodedResults string = base64(string({ username: helperVmUsernameSecretName, password: helperVmPasswordSecretName }))
"@
            [IO.File]::WriteAllText($path, $fixture, [Text.Encoding]::ASCII)
            if ($null -eq $case.Expected) {
                { Invoke-TestNamingVectors -TemplateFile $path } | Should -Throw '*versionless secret URI*'
            } else {
                $result = Invoke-TestNamingVectors -TemplateFile $path
                $result.username.value | Should -Be $case.Expected[0]
                $result.password.value | Should -Be $case.Expected[1]
            }
        }
    }

    It 'selects the right inputs for <Machine> / <Method> / <Source>' -TestCases @(
        @{ Machine = 'ActiveDirectoryDomainServices'; Method = ''; Source = 'manual'; Vm = $true; Domain = $true }
        @{ Machine = 'ActiveDirectoryDomainServices'; Method = ''; Source = 'keyVault'; Vm = $true; Domain = $true }
        @{ Machine = 'EntraDomainServices'; Method = ''; Source = 'manual'; Vm = $true; Domain = $true }
        @{ Machine = 'EntraDomainServices'; Method = ''; Source = 'keyVault'; Vm = $true; Domain = $true }
        @{ Machine = 'EntraID'; Method = 'EntraKerberos-Hybrid'; Source = 'manual'; Vm = $true; Domain = $false }
        @{ Machine = 'EntraID'; Method = 'EntraKerberos-Hybrid'; Source = 'keyVault'; Vm = $true; Domain = $false }
        @{ Machine = 'EntraID'; Method = 'EntraKerberos-CloudOnly'; Source = 'manual'; Vm = $true; Domain = $false }
        @{ Machine = 'EntraID'; Method = 'EntraKerberos-CloudOnly'; Source = 'keyVault'; Vm = $true; Domain = $false }
        @{ Machine = 'EntraID'; Method = 'EntraId'; Source = 'manual'; Vm = $false; Domain = $false }
        @{ Machine = 'EntraID'; Method = 'EntraId'; Source = 'keyVault'; Vm = $false; Domain = $false }
    ) {
        param($Machine, $Method, $Source, $Vm, $Domain)
        $state = @{
            identity = @{
                machineIdentity = $Machine
                identitySolution = $Method
                credentialSource = $Source
                credentialsKeyVault = @{ id = '/vault/example' }
                localAdminUsername = 'localuser'
                localAdminPassword = 'local-password'
                domainJoinUserPrincipalName = 'user@example.test'
                domainJoinUserPassword = 'domain-password'
            }
        }
        $manual = $Vm -and $Source -eq 'manual'
        $vault = $Vm -and $Source -eq 'keyVault'
        foreach ($controlName in @('localAdminUsername', 'localAdminPassword')) {
            $control = $identity.elements | Where-Object name -eq $controlName
            Invoke-CuiExpression $control.visible $state | Should -Be $manual
        }
        $control = $identity.elements | Where-Object name -eq 'credentialsKeyVault'
        Invoke-CuiExpression $control.visible $state | Should -Be $vault
        $control = $identity.elements | Where-Object name -eq 'domainJoinUserPassword'
        Invoke-CuiExpression $control.visible $state | Should -Be ($Domain -and $manual)
        $outputs = $form.view.outputs.parameters
        Invoke-CuiExpression $outputs.credentialsKeyVaultResourceId $state | Should -Be $(if ($vault) { '/vault/example' } else { '' })
        Invoke-CuiExpression $outputs.virtualMachineAdminUserName $state | Should -Be $(if ($manual) { 'localuser' } else { '' })
        Invoke-CuiExpression $outputs.virtualMachineAdminPassword $state | Should -Be $(if ($manual) { 'local-password' } else { '' })
        Invoke-CuiExpression $outputs.domainJoinUserPassword $state | Should -Be $(if ($Domain -and $manual) { 'domain-password' } else { '' })
    }
}

Describe 'Deployment helper optional domain join across solutions' {
    BeforeDiscovery {
        $cases = @(
            @{
                Name = 'standard host pool'
                Template = 'deployments\hostpools\hostpool.json'
                Form = 'deployments\hostpools\uiFormDefinition.json'
                Step = 'operationsAndMonitoring'
                Section = 'deploymentVm'
                Size = 'size'
                Identity = "steps('hosts').identity.machineIdentity"
                NetAppDeployment = "and(not(equals(steps('controlPlane').hostPool.type, 'Personal')), equals(steps('userProfiles').profileSolution, 'FSLogix'), steps('userProfiles').deployStorage, equals(steps('userProfiles').storageService, 'AzureNetAppFiles'))"
                RequiredVariable = 'createDeploymentVm'
                KeyVaultParameter = 'existingCredentialsKeyVaultResourceId'
                JoinExpression = "[or(parameters('domainJoinDeploymentVirtualMachine'), equals(parameters('fslogixStorageService'), 'AzureNetAppFiles'))]"
                JoinOutput = "[and(contains(steps('hosts').identity.machineIdentity, 'DomainServices'), if(and(not(equals(steps('controlPlane').hostPool.type, 'Personal')), equals(steps('userProfiles').profileSolution, 'FSLogix'), steps('userProfiles').deployStorage, equals(steps('userProfiles').storageService, 'AzureNetAppFiles')), true, and(or(and(equals(steps('userProfiles').profileSolution, 'FSLogix'), steps('userProfiles').deployStorage), steps('hosts').diskEncryption.confidentialVMOSDiskEncryption, not(empty(steps('controlPlane').naming.desktopFriendlyName))), steps('operationsAndMonitoring').deploymentVm.domainJoin)))]"
            }
            @{
                Name = 'FSLogix storage add-on'
                Template = 'deployments\add-ons\fslogixStorage\main.json'
                Form = 'deployments\add-ons\fslogixStorage\uiFormDefinition.json'
                Step = 'deployment'
                Section = ''
                Size = 'deploymentVirtualMachineSize'
                Identity = "steps('identity').machineIdentity"
                NetAppDeployment = "startsWith(steps('storage').storageService, 'AzureNetAppFiles')"
                RequiredVariable = 'deployDeploymentVirtualMachine'
                KeyVaultParameter = 'credentialsKeyVaultResourceId'
                JoinExpression = "[or(parameters('domainJoinDeploymentVirtualMachine'), equals(variables('storageSolution'), 'AzureNetAppFiles'))]"
                JoinOutput = "[and(contains(steps('identity').machineIdentity, 'DomainServices'), if(startsWith(steps('storage').storageService, 'AzureNetAppFiles'), true, steps('deployment').domainJoin))]"
            }
        )
    }

    Context '<Name>' -ForEach $cases {
        BeforeAll {
            $case = $_
            $template = Get-Content -LiteralPath (Join-Path $repoRoot $case.Template) -Raw | ConvertFrom-Json
            $form = Get-Content -LiteralPath (Join-Path $repoRoot $case.Form) -Raw | ConvertFrom-Json
            $step = $form.view.properties.steps | Where-Object name -eq $case.Step
            $elements = if ($case.Section) {
                ($step.elements | Where-Object name -eq $case.Section).elements
            }
            else {
                $step.elements
            }
            $checkbox = $elements | Where-Object name -eq 'domainJoin'
            $helperParameters = $template.resources.deploymentHelper.properties.parameters
        }

        It 'defaults direct deployments and the optional checkbox to no requested join' {
            $template.parameters.domainJoinDeploymentVirtualMachine.type | Should -Be 'bool'
            $template.parameters.domainJoinDeploymentVirtualMachine.defaultValue | Should -Be $false
            $checkbox.type | Should -Be 'Microsoft.Common.CheckBox'
            ($checkbox.PSObject.Properties.Name -contains 'defaultValue') | Should -Be $false
            $checkbox.constraints.required | Should -Not -Be $true
        }

        It 'places the checkbox after size and hides it for mandatory NetApp joins or unsupported identities' {
            $names = @($elements.name)
            $names.IndexOf('domainJoin') | Should -Be ($names.IndexOf($case.Size) + 1)
            $checkbox.visible | Should -Be "[and(contains($($case.Identity), 'DomainServices'), not($($case.NetAppDeployment)))]"
            $form.view.outputs.parameters.domainJoinDeploymentVirtualMachine | Should -Be $case.JoinOutput
        }

        It 'preserves helper creation conditions and automatic NetApp domain join' {
            $template.resources.deploymentHelper.condition | Should -Be "[variables('$($case.RequiredVariable)')]"
            $template.variables.($case.RequiredVariable) | Should -Not -Match "parameters\('domainJoinDeploymentVirtualMachine'\)"
            $helperParameters.domainJoinDeploymentVirtualMachine.value | Should -Be $case.JoinExpression
        }

        It 'rejects unsupported identity, missing credentials, and missing or externally owned helper cases' {
            $guard = $template.variables.deploymentVmDomainJoinIsValid
            $guard | Should -Match "not\(parameters\('domainJoinDeploymentVirtualMachine'\)\)"
            $guard | Should -Match ([regex]::Escape("variables('$($case.RequiredVariable)')"))
            $guard | Should -Match "contains\(parameters\('identitySolution'\), 'DomainServices'\)"
            $guard | Should -Match "not\(empty\(parameters\('domainName'\)\)\)"
            $guard | Should -Match ([regex]::Escape("parameters('$($case.KeyVaultParameter)')"))
            $guard | Should -Match "parameters\('domainJoinUserPrincipalName'\)"
            $guard | Should -Match "parameters\('domainJoinUserPassword'\)"
            $guard | Should -Match 'fail\('
            $validationConsumer = if ($case.Section) {
                $template.resources.hostsResourceGroup.properties.parameters.location
            }
            else {
                $template.resources.fslogix.properties.parameters.activeDirectoryConnection
            }
            $validationConsumer | Should -Match "variables\('deploymentVmDomainJoinIsValid'\)"
        }

        It 'reuses manual and Key Vault domain credentials without new credential inputs' {
            $helperParameters.domainName.value | Should -Be "[parameters('domainName')]"
            foreach ($name in @('domainJoinUserPrincipalName', 'domainJoinUserPassword')) {
                $helperParameters.$name | Should -Match ([regex]::Escape("parameters('$name')"))
                $helperParameters.$name | Should -Match "createObject\('reference',"
                $helperParameters.$name | Should -Match ([regex]::Escape("parameters('$($case.KeyVaultParameter)')"))
                $helperParameters.$name | Should -Match ([regex]::Escape("'secretName', '$($name.Substring(0, 1).ToUpper() + $name.Substring(1))'"))
            }
        }

        It 'retains the existing domain-joined helper OU selection' {
            if ($case.Section) {
                $helperParameters.ouPath.value | Should -Be "[parameters('vmOUPath')]"
            }
            else {
                $helperParameters.ouPath |
                    Should -Be "[if(not(empty(parameters('deploymentVirtualMachineOrganizationalUnitPath'))), createObject('value', parameters('deploymentVirtualMachineOrganizationalUnitPath')), createObject('value', parameters('organizationalUnitPath')))]"
            }
        }
}
    }
