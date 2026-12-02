BeforeDiscovery {
    $entries = @(
        @{ Folder = 'hostpools'; Entry = 'hostpool'; Step = 'zeroTrust'; Section = 'paasConnectivity'; Shared = $false }
        @{ Folder = 'automatedHostPools'; Entry = 'automatedHostPool'; Step = 'zeroTrust'; Section = 'paasConnectivity'; Shared = $false }
        @{ Folder = 'sharedServices'; Entry = 'sharedServices'; Step = 'operations'; Section = 'permittedIPsSection'; Shared = $true }
    )
}

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
}

Describe 'Optional Key Vault client access: <Folder>' -ForEach $entries {
    BeforeAll {
        $source = Get-Content (Join-Path $root "deployments\$Folder\$Entry.bicep") -Raw
        $arm = Get-Content (Join-Path $root "deployments\$Folder\$Entry.json") -Raw |
            ConvertFrom-Json -AsHashtable -Depth 100
        $form = Get-Content (Join-Path $root "deployments\$Folder\uiFormDefinition.json") -Raw |
            ConvertFrom-Json -AsHashtable
        $sectionControl = ($form.view.properties.steps | Where-Object name -eq $Step).elements |
            Where-Object name -eq $Section
        $selector = $sectionControl.elements | Where-Object name -eq keyVaultServiceEndpointSubnets
        $module = $arm.resources[$(if ($Shared) { 'keyVaults' } else { 'sharedKeyVaults' })]
        $modeParameter = 'keyVaultPublicNetworkAccess'
        $modeVariable = if ($Shared) { 'effectiveKeyVaultPublicNetworkAccess' } else { 'forwardedKeyVaultPublicNetworkAccess' }
        $modes = if ($Shared) { @('Disabled', 'EnabledWithRestrictions', 'Enabled', 'Auto') } else {
            @('Disabled', 'EnabledWithRestrictions', 'Enabled')
        }
        $vectors = @(
            foreach ($mode in $modes) {
                foreach ($hasSubnets in @($false, $true)) {
                    foreach ($private in @($false, $true)) {
                        foreach ($ips in $(if ($Shared) { @('[]', "[' ', '']" , "['203.0.113.10']") } else { @('[]') })) {
                            $hasRules = $hasSubnets -or $ips -eq "['203.0.113.10']"
                            @{
                                Mode = $mode; HasSubnets = $hasSubnets; Private = $private; IPs = $ips
                                Expected = if ($mode -eq 'Auto') {
                                    if ($hasRules) { 'EnabledWithRestrictions' } elseif ($private) { 'Disabled' } else { 'Enabled' }
                                } elseif ($Shared -and $mode -eq 'EnabledWithRestrictions' -and -not $hasRules) {
                                    'Disabled'
                                } else { $mode }
                            }
                        }
                    }
                }
            }
        )
        $directory = Join-Path $TestDrive $Folder
        $null = New-Item -ItemType Directory -Path $directory -Force
        $dependency = [IO.Path]::GetRelativePath($directory,
            (Join-Path $root 'deployments\shared\modules\orchestration\networking\functions.bicep')).Replace('\', '/')
        $declarations = [Collections.Generic.List[string]]::new()
        $declarations.Add("targetScope = 'local'")
        if ($Shared) { $declarations.Add("import { resolveNetworkAccess } from '$dependency'") }
        $results = [Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $vectors.Count; $i++) {
            $vector = $vectors[$i]
            $declarations.Add("var $modeParameter$i = '$($vector.Mode)'")
            $subnets = if ($vector.HasSubnets) {
                "['/subscriptions/test/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/clients']"
            } else { '[]' }
            if ($Shared) {
                $declarations.Add("var keyVaultServiceEndpointSubnetResourceIds$i = $subnets")
                $declarations.Add("var permittedIPs$i = $($vector.IPs)")
                $declarations.Add("var privateEndpoint$i = $($vector.Private.ToString().ToLowerInvariant())")
            }
            $variables = if ($Shared) { @('keyVaultNetworkAccess', $modeVariable) } else { @() }
            foreach ($name in $variables) {
                $match = [regex]::Match($source, "(?ms)^var $name = .*?(?=^var |\z)")
                if (-not $match.Success) { throw "Cannot extract actual policy variable $name in $Folder" }
                $expression = $match.Value.Trim()
                foreach ($symbol in @($modeParameter, 'keyVaultServiceEndpointSubnetResourceIds',
                    'permittedIPs', 'privateEndpoint', 'keyVaultNetworkAccess', $modeVariable)) {
                    $expression = [regex]::Replace($expression, "\b$symbol\b", "$symbol$i")
                }
                $declarations.Add($expression)
            }
            if (-not $Shared) {
                $expression = $module.properties.parameters.keyVaultPublicNetworkAccess.value.Trim('[', ']')
                $expression = $expression.Replace("parameters('$modeParameter')", "$modeParameter$i")
                $declarations.Add("var $modeVariable$i = $expression")
            }
            $results.Add("$modeVariable$i")
        }
        $declarations.Add("output encodedResults string = base64(string({ results: [ $($results -join ', ') ] }))")
        $fixture = Join-Path $directory 'policy.bicep'
        [IO.File]::WriteAllText($fixture, ($declarations -join "`n"), [Text.UTF8Encoding]::new($false))
        $evaluated = (Invoke-TestNamingVectors -TemplateFile $fixture).results.value
    }

    It 'evaluates actual entry policy across modes, empty/subnet allowances, endpoint flags and Shared Services IP rules' {
        $evaluated.Count | Should -Be $vectors.Count
        for ($i = 0; $i -lt $vectors.Count; $i++) {
            $evaluated[$i] | Should -Be $vectors[$i].Expected -Because (
                "mode=$($vectors[$i].Mode), subnets=$($vectors[$i].HasSubnets), private=$($vectors[$i].Private), ips=$($vectors[$i].IPs)")
        }
    }

    It 'requires Shared Services client subnets but keeps Host Pool client subnets optional without auto-authorizing sources' {
        $selector.selectAll | Should -BeFalse
        $state = @{
            operations = @{ resources = @{ deploySecretsKeyVault = $true; deployEncryptionKeyVault = $true } }
        }
        Set-CuiValue $state "steps('$Step').$Section.scenario" 'Restricted'
        Set-CuiValue $state "steps('$Step').$Section.keyVaultServiceEndpointSubnets" @()
        if ($Shared) {
            Invoke-CuiExpression $selector.constraints.required $state | Should -BeTrue
            $selector.label | Should -Not -Match 'optional'
            $selector.toolTip | Should -Match 'Required for Restricted'
        } else {
            $selector.constraints.required | Should -BeFalse
            $selector.label | Should -Match 'optional'
            $selector.toolTip | Should -Match 'disables.*public access'
        }
        (Invoke-CuiExpression $selector.defaultValue $state).Count | Should -Be 0
        Invoke-CuiExpression $form.view.outputs.parameters[$modeParameter] $state |
            Should -Be $(if ($Shared) { 'EnabledWithRestrictions' } else { 'Disabled' })
        Set-CuiValue $state "steps('$Step').$Section.keyVaultServiceEndpointSubnets" @('/subnets/client')
        Invoke-CuiExpression $form.view.outputs.parameters[$modeParameter] $state | Should -Be 'EnabledWithRestrictions'
    }

    It 'forwards effective policy and preserves deny-default firewall and trusted-service bypass in shared vaults' {
        $module.properties.parameters.keyVaultPublicNetworkAccess.value |
            Should -Be $(if ($Shared) { "[variables('$modeVariable')]" } else { "[parameters('$modeParameter')]" })
        $module.properties.parameters.keyVaultServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('keyVaultServiceEndpointSubnetResourceIds')]"
        $module.properties.template.variables.secretsKvNetworkAcls.bypass | Should -Be 'AzureServices'
        $module.properties.template.variables.encryptionKvNetworkAcls.bypass | Should -Be 'AzureServices'
        $arm.parameters[$modeParameter].defaultValue | Should -Be 'Disabled'
        $arm.parameters.keyVaultServiceEndpointSubnetResourceIds.defaultValue.Count | Should -Be 0
        if ($Shared) {
            $arm.variables[$modeVariable] | Should -Match "'Disabled'"
        } else {
            $module.properties.parameters.keyVaultPermittedIPs.value | Should -Be "[parameters('keyVaultPermittedIPs')]"
            $arm.parameters.storagePublicNetworkAccess.defaultValue | Should -Be 'Disabled'
            $arm.parameters.backupPublicNetworkAccess.defaultValue | Should -Be 'Disabled'
            $arm.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
        }
    }
}
