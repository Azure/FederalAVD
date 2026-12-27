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
        $module = $arm.resources[$(if ($Shared) { 'keyVault' } else { 'sharedKeyVault' })]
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

    It 'describes optional client subnets without auto-authorizing sources' {
        $selector.selectAll | Should -BeFalse
        $state = @{
            operations = @{ resources = @{ deployKeyVault = $true; useExistingCredentialsKv = $false; useExistingEncryptionKv = $false } }
            hosts = @{
                identity = @{ source = 'manual'; deployKeyVault = $true }
                credentials = @{ source = 'manual' }
                diskEncryption = @{ confidentialVMOSDiskEncryption = $false }
            }
            zeroTrust = @{ keyManagement = @{
                useExistingEncryptionKv = $true
                keyManagementDisks = 'PlatformManaged'
                keyManagementStorage = 'PlatformManaged'
                keyManagementRecoveryServicesVault = 'PlatformManaged'
            } }
            controlPlane = @{ hostPool = @{ type = 'Pooled' } }
            userProfiles = @{ profileSolution = 'None'; deployStorage = $false; storageService = 'AzureFiles' }
            profiles = @{ profileSolution = 'None'; deployStorage = $false; storage = @{ service = 'AzureFiles' } }
            operationsAndMonitoring = @{ backup = @{ recoveryServices = $false; useExistingRecoveryServicesVault = $true } }
        }
        Set-CuiValue $state "steps('$Step').$Section.scenario" 'Restricted'
        Set-CuiValue $state "steps('$Step').$Section.keyVaultServiceEndpointSubnets" @()
        if ($Shared) {
            Invoke-CuiExpression $selector.constraints.required $state | Should -BeTrue
            $selector.toolTip | Should -Match 'Required.*restricted'
        } else {
            $selector.constraints.required | Should -BeFalse
            $selector.toolTip | Should -Match '\bOptionally\b'
        }
        (Invoke-CuiExpression $selector.defaultValue $state).Count | Should -Be 0
        Invoke-CuiExpression $form.view.outputs.parameters[$modeParameter] $state |
            Should -Be 'EnabledWithRestrictions'
        Set-CuiValue $state "steps('$Step').$Section.keyVaultServiceEndpointSubnets" @('/subnets/client')
        Invoke-CuiExpression $form.view.outputs.parameters[$modeParameter] $state | Should -Be 'EnabledWithRestrictions'

        foreach ($scenario in @('Private', 'Public')) {
            Set-CuiValue $state "steps('$Step').$Section.scenario" $scenario
            if ($Shared) { Invoke-CuiExpression $selector.constraints.required $state | Should -BeFalse }
            Invoke-CuiExpression $form.view.outputs.parameters[$modeParameter] $state |
                Should -Be $(if ($scenario -eq 'Private') { 'Disabled' } else { 'Enabled' })
        }

        Set-CuiValue $state "steps('$Step').$Section.scenario" 'Restricted'
        Set-CuiValue $state "steps('hosts').identity.deployKeyVault" $false
        Set-CuiValue $state "steps('hosts').credentials.source" 'existing'
        Set-CuiValue $state "steps('operations').resources.deployKeyVault" $false
        Set-CuiValue $state "steps('operations').resources.useExistingCredentialsKv" $true
        Set-CuiValue $state "steps('operations').resources.useExistingEncryptionKv" $true
        if ($Shared) { Invoke-CuiExpression $selector.constraints.required $state | Should -BeFalse }

        Set-CuiValue $state "steps('zeroTrust').keyManagement.useExistingEncryptionKv" $false
        Set-CuiValue $state "steps('zeroTrust').keyManagement.keyManagementDisks" 'CustomerManaged'
        Set-CuiValue $state "steps('operations').resources.deployKeyVault" $true
        Set-CuiValue $state "steps('operations').resources.useExistingEncryptionKv" $false
        if ($Shared) { Invoke-CuiExpression $selector.constraints.required $state | Should -BeTrue }

        $publicAccessControl = if ($Shared) { 'paasPublicNetworkAccess' } else { 'keyVaultPublicNetworkAccess' }
        $ipControl = if ($Shared) { 'permittedIPs' } else { 'keyVaultPermittedIPs' }
        $ipColumn = if ($Shared) { 'ipAddress' } else { 'value' }
        Set-CuiValue $state "steps('$Step').$Section.scenario" 'Custom'
        Set-CuiValue $state "steps('$Step').$Section.$publicAccessControl" 'EnabledWithRestrictions'
        Set-CuiValue $state "steps('$Step').$Section.$ipControl" @(@{ $ipColumn = '203.0.113.10' })
        if ($Shared) { Invoke-CuiExpression $selector.constraints.required $state | Should -BeFalse }
        Set-CuiValue $state "steps('$Step').$Section.$ipControl" @(@{ $ipColumn = '' })
        if ($Shared) { Invoke-CuiExpression $selector.constraints.required $state | Should -BeTrue }
        foreach ($publicAccess in @('Disabled', 'Enabled')) {
            Set-CuiValue $state "steps('$Step').$Section.$publicAccessControl" $publicAccess
            if ($Shared) { Invoke-CuiExpression $selector.constraints.required $state | Should -BeFalse }
        }
    }

    It 'forwards effective policy and preserves deny-default firewall and trusted-service bypass in shared vaults' {
        $module.properties.parameters.keyVaultPublicNetworkAccess.value |
            Should -Be $(if ($Shared) { "[variables('$modeVariable')]" } else { "[parameters('$modeParameter')]" })
        $module.properties.parameters.keyVaultServiceEndpointSubnetResourceIds.value |
            Should -Be "[parameters('keyVaultServiceEndpointSubnetResourceIds')]"
        $module.properties.template.variables.keyVaultNetworkAcls.bypass | Should -Be 'AzureServices'
        $module.properties.template.variables.ContainsKey('encryptionKvNetworkAcls') | Should -BeFalse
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

    It 'offers one retention control and no separate role creation or retention outputs' {
        $settings = if ($Shared) {
            ($form.view.properties.steps | Where-Object name -eq operations).elements | Where-Object name -eq kvSettings
        } else {
            ($form.view.properties.steps | Where-Object name -eq zeroTrust).elements | Where-Object name -eq keyManagement
        }
        $retention = @($settings.elements | Where-Object name -in @('retentionDays', 'keyVaultRetentionInDays'))
        $retention.Count | Should -Be 1
        $retention[0].min | Should -Be 7
        $retention[0].max | Should -Be 90
        $retention[0].defaultValue | Should -Be 90
        $form.view.outputs.parameters.Keys | Should -Contain 'keyVaultRetentionInDays'
        ($form | ConvertTo-Json -Depth 100) | Should -Not -Match 'deploySecretsKeyVault|deployEncryptionKeyVault|secretsKvRetentionInDays|encKvRetentionInDays|encryptionKeyVaultRetentionInDays'
        if ($Shared) {
            $resources = ($form.view.properties.steps | Where-Object name -eq operations).elements | Where-Object name -eq resources
            $resources.elements.name | Should -Not -Contain 'existingCredentialsKeyVault'
            $resources.elements.name | Should -Not -Contain 'existingEncryptionKeyVault'
            foreach ($createVault in @($false, $true)) {
                $state = @{ operations = @{ resources = @{ deployKeyVault = $createVault } } }
                Invoke-CuiExpression $settings.visible $state | Should -Be $createVault
            }
        }
    }

    It 'selects vault subscriptions independently and restricts region only for disk CMKs' {
        if ($Shared) {
            ($form | ConvertTo-Json -Depth 100) | Should -Not -Match 'credentialsKeyVaultSubscription|encryptionKeyVaultSubscription'
            return
        }
        $state = @{
            basics = @{
                subscription = @{ displayName = 'Workload'; subscriptionId = 'workload' }
                subscriptionsApi = @{ value = @(
                    @{ displayName = 'Workload'; subscriptionId = 'workload' }
                    @{ displayName = 'Security'; subscriptionId = 'security' }
                ) }
            }
            hosts = @{
                scope = @{ subscription = @{ displayName = 'Workload' }; location = @{ name = 'eastus' } }
                location = @{ name = 'eastus' }
                diskEncryption = @{ confidentialVMOSDiskEncryption = $false }
                credentials = @{ source = 'existing'; credentialsKeyVaultSubscription = 'credentials-subscription' }
            }
            zeroTrust = @{ keyManagement = @{
                useExistingEncryptionKv = $true
                encryptionKeyVaultSubscription = 'encryption-subscription'
                keyManagementDisks = 'PlatformManaged'
                keyManagementStorage = 'CustomerManaged'
                keyManagementRecoveryServicesVault = 'PlatformManaged'
            } }
            operations = @{ resources = @{
                useExistingCredentialsKv = $true
                useExistingEncryptionKv = $true
                credentialsKeyVaultSubscription = 'credentials-subscription'
                encryptionKeyVaultSubscription = 'encryption-subscription'
            } }
        }
        $settings = if ($Shared) {
            ($form.view.properties.steps | Where-Object name -eq operations).elements | Where-Object name -eq resources
        } else {
            ($form.view.properties.steps | Where-Object name -eq zeroTrust).elements | Where-Object name -eq keyManagement
        }
        $subscription = $settings.elements | Where-Object name -eq encryptionKeyVaultSubscription
        Invoke-CuiExpression $subscription.defaultValue $state | Should -BeExactly 'Workload'
        Invoke-CuiExpression $subscription.visible $state | Should -BeTrue
        $choices = Invoke-CuiExpression $subscription.constraints.allowedValues $state
        @($choices.value) | Should -Be @('workload', 'security')
        $vault = $settings.elements | Where-Object name -eq existingEncryptionKeyVault
        $assertSubscription = {
            param($Candidate)
            Invoke-CuiExpression $Candidate.scope.subscriptionId $state |
                Should -BeExactly 'encryption-subscription' -ErrorAction Stop
        }
        & $assertSubscription $vault
        $mutant = $vault.Clone()
        $mutant.scope = $vault.scope.Clone()
        $mutant.scope.subscriptionId = "[steps('basics').subscription.subscriptionId]"
        { & $assertSubscription $mutant } | Should -Throw
        $vault.resourceType | Should -BeExactly 'Microsoft.KeyVault/vaults'
        if ($Shared) {
            $vault.scope.ContainsKey('location') | Should -BeFalse
            $credentials = $settings.elements | Where-Object name -eq existingCredentialsKeyVault
            Invoke-CuiExpression $credentials.scope.subscriptionId $state | Should -BeExactly 'credentials-subscription'
        } else {
            $assertStorageRegion = {
                param($Candidate)
                Invoke-CuiExpression $Candidate.scope.location $state | Should -BeExactly '' -ErrorAction Stop
            }
            & $assertStorageRegion $vault
            $mutant.scope.location = "[steps('hosts').location.name]"
            { & $assertStorageRegion $mutant } | Should -Throw
            foreach ($diskMode in @('CustomerManaged', 'CustomerManagedHSM')) {
                $state.zeroTrust.keyManagement.keyManagementDisks = $diskMode
                $assertDiskRegion = {
                    param($Candidate)
                    Invoke-CuiExpression $Candidate.scope.location $state | Should -BeExactly 'eastus' -ErrorAction Stop
                }
                & $assertDiskRegion $vault
                $mutant.scope.location = ''
                { & $assertDiskRegion $mutant } | Should -Throw
            }
            if ($Folder -eq 'hostpools') {
                $state.zeroTrust.keyManagement.keyManagementDisks = 'PlatformManaged'
                $state.hosts.diskEncryption.confidentialVMOSDiskEncryption = $true
                Invoke-CuiExpression $vault.scope.location $state | Should -BeExactly 'eastus'
            } else {
                $credentialsSection = ($form.view.properties.steps | Where-Object name -eq hosts).elements | Where-Object name -eq credentials
                $credentials = $credentialsSection.elements | Where-Object name -eq keyVault
                Invoke-CuiExpression $credentials.scope.subscriptionId $state | Should -BeExactly 'credentials-subscription'
            }
            $state.zeroTrust.keyManagement.keyManagementDisks = 'PlatformManaged'
            $state.zeroTrust.keyManagement.keyManagementStorage = 'PlatformManaged'
            $state.zeroTrust.keyManagement.keyManagementRecoveryServicesVault = 'PlatformManaged'
            $state.hosts.diskEncryption.confidentialVMOSDiskEncryption = $false
            Invoke-CuiExpression $subscription.visible $state | Should -BeFalse
        }
    }

    It 'routes independent selected vault IDs without substituting the deployment subscription' {
        if ($Shared) {
            $form.view.outputs.parameters.Keys | Should -Not -Contain 'existingSecretsKeyVaultResourceId'
            $form.view.outputs.parameters.Keys | Should -Not -Contain 'existingEncryptionKeyVaultResourceId'
            return
        }
        $credentialsId = '/subscriptions/credentials-subscription/resourceGroups/security/providers/Microsoft.KeyVault/vaults/credentials'
        $encryptionId = '/subscriptions/encryption-subscription/resourceGroups/security/providers/Microsoft.KeyVault/vaults/encryption'
        $state = @{
            basics = @{ subscription = @{ subscriptionId = 'workload' } }
            hosts = @{
                identity = @{ source = 'keyVault'; keyVault = @{ id = $credentialsId } }
                credentials = @{ source = 'existing'; credentialsKeyVaultSubscription = 'credentials-subscription'; keyVault = @{ id = $credentialsId } }
            }
            zeroTrust = @{ keyManagement = @{
                useExistingEncryptionKv = $true
                existingEncryptionKeyVault = @{ id = $encryptionId }
                keyManagementDisks = 'CustomerManaged'
                keyManagementStorage = 'PlatformManaged'
                keyManagementRecoveryServicesVault = 'PlatformManaged'
            } }
            operations = @{ resources = @{
                useExistingCredentialsKv = $true
                useExistingEncryptionKv = $true
                existingCredentialsKeyVault = @{ id = $credentialsId }
                existingEncryptionKeyVault = @{ id = $encryptionId }
            } }
        }
        $credentialsOutput = switch ($Folder) {
            hostpools { 'existingCredentialsKeyVaultResourceId' }
            automatedHostPools { 'credentialsKeyVaultResourceId' }
            sharedServices { 'existingSecretsKeyVaultResourceId' }
        }
        $encryptionOutput = if ($Folder -eq 'automatedHostPools') { 'encryptionKeyVaultResourceId' } else { 'existingEncryptionKeyVaultResourceId' }
        Invoke-CuiExpression $form.view.outputs.parameters[$credentialsOutput] $state | Should -BeExactly $credentialsId
        Invoke-CuiExpression $form.view.outputs.parameters[$encryptionOutput] $state | Should -BeExactly $encryptionId
        if ($Folder -eq 'hostpools') {
            $identity = ($form.view.properties.steps | Where-Object name -eq hosts).elements | Where-Object name -eq identity
            ($identity.elements | Where-Object name -eq keyVault).ContainsKey('scope') | Should -BeFalse
        }
        if ($Folder -eq 'automatedHostPools') {
            $credentials = ($form.view.properties.steps | Where-Object name -eq hosts).elements | Where-Object name -eq credentials
            $api = $credentials.elements | Where-Object name -eq credentialsKeyVaultApi
            Invoke-CuiExpression $api.condition $state | Should -BeTrue
            Invoke-CuiExpression $api.request.path $state | Should -BeExactly "$credentialsId`?api-version=2023-07-01"
            $state.hosts.credentials.source = 'create'
            Invoke-CuiExpression $api.condition $state | Should -BeFalse
            $pickers = @($credentials.elements | Where-Object type -eq Microsoft.Solutions.BladeInvokeControl)
            $pickers.Count | Should -Be 4
            foreach ($picker in $pickers) {
                $state.hosts.credentials.source = 'create'
                Invoke-CuiExpression $picker.bladeReference.parameters.subscriptionId $state | Should -BeExactly ''
                $state.hosts.credentials.source = 'existing'
                $state.hosts.credentials.credentialsKeyVaultSubscription = 'another-subscription'
                Invoke-CuiExpression $api.condition $state | Should -BeFalse
                Invoke-CuiExpression $picker.bladeReference.parameters.subscriptionId $state | Should -BeExactly ''
                $state.hosts.credentials.credentialsKeyVaultSubscription = 'credentials-subscription'
                Invoke-CuiExpression $picker.bladeReference.parameters.subscriptionId $state |
                    Should -BeExactly 'credentials-subscription'
                $state.hosts.credentials.keyVault.id = ''
                Invoke-CuiExpression $api.condition $state | Should -BeFalse
                Invoke-CuiExpression $picker.bladeReference.parameters.subscriptionId $state | Should -BeExactly ''
                $state.hosts.credentials.keyVault.id = $credentialsId
            }
        }
    }
}

Describe 'Vault picker expression array indexing' {
    It 'evaluates and round-trips <Expression>' -TestCases @(
        @{ Expression = "[split('first/second/third', '/')[0]]"; Expected = 'first' }
        @{ Expression = "[split('first/second/third', '/')[2]]"; Expected = 'third' }
        @{ Expression = "[steps('basics').subscriptions[1].subscriptionId]"; Expected = 'second' }
    ) {
        param($Expression, $Expected)
        $state = @{ basics = @{ subscriptions = @(
            @{ subscriptionId = 'first' }
            @{ subscriptionId = 'second' }
        ) } }
        Invoke-CuiExpression $Expression $state | Should -BeExactly $Expected
        $serialized = '[' + (ConvertFrom-CuiAst (ConvertTo-CuiAst $Expression)) + ']'
        Invoke-CuiExpression $serialized $state | Should -BeExactly $Expected
    }
}
