BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $arm = Get-Content (Join-Path $root 'deployments\imageBuild\imageBuild.json') -Raw | ConvertFrom-Json -Depth 100
    $form = Get-Content (Join-Path $root 'deployments\imageBuild\uiFormDefinition.json') -Raw | ConvertFrom-Json -Depth 100
    $source = Get-Content (Join-Path $root 'deployments\imageBuild\imageBuild.bicep') -Raw
    $script = Get-Content (Join-Path $root 'deployments\imageBuild\scripts\Invoke-Sysprep.ps1') -Raw
    $step = $form.view.properties.steps | Where-Object name -eq 'vmProps'
    $controls = ($step.elements | Where-Object name -eq 'credentials').elements
}

Describe 'Image Build credential selection' {
    It 'maps <Source> form outputs and visibility to the selected source' -TestCases @(
        @{ Source = 'manual'; Username = 'test-user'; Password = 'test-password'; Vault = ''; Manual = $true }
        @{ Source = 'keyVault'; Username = ''; Password = ''; Vault = '/vault'; Manual = $false }
    ) {
        param($Source, $Username, $Password, $Vault, $Manual)
        $steps = @{ vmProps = @{ credentials = @{
            source = $Source; localAdminUsername = 'test-user'; localAdminPassword = 'test-password'; keyVault = @{ id = '/vault' }
        } } }
        $parameters = $form.view.outputs.parameters
        Invoke-CuiExpression $parameters.virtualMachineAdminUserName $steps | Should -Be $Username
        Invoke-CuiExpression $parameters.virtualMachineAdminPassword $steps | Should -Be $Password
        Invoke-CuiExpression $parameters.existingCredentialsKeyVaultResourceId $steps | Should -Be $Vault
        foreach ($name in @('localAdminUsername', 'localAdminPassword')) {
            Invoke-CuiExpression ($controls | Where-Object name -eq $name).visible $steps | Should -Be $Manual
        }
        foreach ($name in @('keyVault', 'secretsInfo')) {
            Invoke-CuiExpression ($controls | Where-Object name -eq $name).visible $steps | Should -Be (-not $Manual)
        }
    }

    It 'rejects explicitly empty credentials unless a vault was selected' {
        $match = [regex]::Match($arm.variables.imageBuildResourceGroupName, "^\[if\((.*?), fail\('Supply both virtualMachineAdminUserName")
        $match.Success | Should -BeTrue
        $predicate = '[' + $match.Groups[1].Value.
            Replace("parameters('existingCredentialsKeyVaultResourceId')", "steps('inputs').vault").
            Replace("parameters('virtualMachineAdminUserName')", "steps('inputs').username").
            Replace("parameters('virtualMachineAdminPassword')", "steps('inputs').password") + ']'
        foreach ($vault in @('', '/vault')) {
            foreach ($username in @('', 'user')) {
                foreach ($password in @('', 'password')) {
                    $steps = @{ inputs = @{ vault = $vault; username = $username; password = $password } }
                    Invoke-CuiExpression $predicate $steps | Should -Be ($vault -eq '' -and ($username -eq '' -or $password -eq ''))
                }
            }
        }
    }

    It 'generates secure defaults when credential parameters are omitted' {
        $arm.parameters.virtualMachineAdminUserName.defaultValue | Should -Be "[take(replace(newGuid(), '-', ''), 20)]"
        $arm.parameters.virtualMachineAdminPassword.defaultValue | Should -Be "[format('Aa1!{0}', newGuid())]"
        $source | Should -Match "param virtualMachineAdminUserName string = take\(replace\(newGuid\(\), '-', ''\), 20\)"
        $source | Should -Match "param virtualMachineAdminPassword string = 'Aa1!\$\{newGuid\(\)\}'"
    }

    It 'uses secure parameters and vault references across both VMs and Sysprep' {
        foreach ($credential in @(
            @{ PublicName = 'virtualMachineAdminUserName'; ModuleName = 'adminUsername'; SecretName = 'VirtualMachineAdminUserName' }
            @{ PublicName = 'virtualMachineAdminPassword'; ModuleName = 'adminPassword'; SecretName = 'VirtualMachineAdminPassword' }
        )) {
            $publicName = $credential.PublicName
            $moduleName = $credential.ModuleName
            $secretName = $credential.SecretName
            $arm.parameters.$publicName.type | Should -Be 'secureString'
            foreach ($module in @('orchestrationVm', 'imageVm', 'generalizeImageVM')) {
                $deployment = $arm.resources.$module.properties
                $deployment.template.parameters.$moduleName.type | Should -Be 'secureString'
                $deployment.parameters.$moduleName | Should -Match "secretName', '$secretName'"
                $deployment.parameters.$moduleName | Should -Match "parameters\('$publicName'\)"
                $deployment.parameters.$moduleName | Should -Match "existingCredentialsKeyVaultResourceId"
            }
        }
        $source | Should -Not -Match "var adminPw|1qaz@WSX"
    }

    It 'passes both credentials as protected Run Command parameters and uses the selected account' {
        $resources = $arm.resources.generalizeImageVM.properties.template.resources
        $sysprep = $resources | Where-Object name -Match "'sysprep'"
        foreach ($credential in @(
            @{ Name = 'AdminUserName'; Parameter = 'adminUsername' }
            @{ Name = 'AdminPassword'; Parameter = 'adminPassword' }
        )) {
            ($sysprep.properties.protectedParameters | Where-Object name -eq $credential.Name).value |
                Should -Be "[parameters('$($credential.Parameter)')]"
            @($sysprep.properties.parameters | Where-Object name -eq $credential.Name).Count | Should -Be 0
        }
        $script | Should -Match 'Get-LocalUser -Name \$AdminUserName -ErrorAction Stop'
        $script | Should -Match '\[SysprepLauncher\]::LogonUser\(\$AdminAccount\.Name, ''\.'', \$AdminPassword'
        $script | Should -Not -Match "SID -like '\*-500'"
    }
}
