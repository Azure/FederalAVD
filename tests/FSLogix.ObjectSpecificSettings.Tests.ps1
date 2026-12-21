BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
}

Describe 'Standalone storage external OSS controls' {
    BeforeAll {
        $formText = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\uiFormDefinition.json') -Raw
        $storageForm = $formText | ConvertFrom-Json
        $storageStep = $storageForm.view.properties.steps | Where-Object name -eq 'storage'
        $storageControls = @(Get-TestFormElement -Elements $storageStep.elements)
        $identityStep = $storageForm.view.properties.steps | Where-Object name -eq 'identity'
        $identityControls = @(Get-TestFormElement -Elements $identityStep.elements)
        $standardForm = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json') -Raw |
            ConvertFrom-Json
        $standardControls = @(Get-TestFormElement -Elements $standardForm.view.properties.steps.elements)
        $standardPicker = $standardControls | Where-Object {
            $_.name -eq 'userGroupPickerBlade' -and
            $_.bladeReference.parameters.queries -like "*steps('userProfiles')*"
        }
        $automatedForm = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json') -Raw |
            ConvertFrom-Json
        $automatedControls = @(Get-TestFormElement -Elements $automatedForm.view.properties.steps.elements)
        $automatedPicker = $automatedControls | Where-Object {
            $_.name -eq 'userGroupPickerBlade' -and
            $_.bladeReference.parameters.queries -like "*steps('profiles')*"
        }

        function New-StorageFormSteps {
            param(
                [string]$Family = 'EntraID',
                [string]$Authentication = 'EntraKerberos-Hybrid',
                [string]$Sharding = 'ShardOSS',
                [string]$CloudSharding = 'ShardPerms',
                [bool]$LeastPrivilege = $false
            )
            @{
                identity = @{
                    machineIdentity = $Family
                    identitySolution = $Authentication
                    credentialSource = 'manual'
                    domainName = 'domain.fixture.invalid'
                    domainJoinUserPrincipalName = 'domain-lookup@fixture.invalid'
                    domainJoinUserPassword = 'domain-fixture-input'
                }
                storage = @{
                    storageService = 'AzureFiles'
                    shardOptions = $Sharding
                    shardOptionsCloudOnly = $CloudSharding
                    restrictUserAccess = $LeastPrivilege
                    userGroupPickerBlade = @{
                        transformed = @{
                            groups = @(
                                @{ id = '11111111-1111-1111-1111-111111111111'; name = 'Shard A' }
                                @{ id = '22222222-2222-2222-2222-222222222222'; name = 'Shard B' }
                            )
                        }
                    }
                }
            }
        }
    }

    It 'selects storage authentication rather than claiming to join consumer hosts' {
        $family = $identityControls | Where-Object name -eq 'machineIdentity'
        $family.label | Should -Be 'Storage Authentication Family'
        $family.defaultValue | Should -Be 'Microsoft Entra Kerberos or storage account keys'
        $family.constraints.allowedValues.label | Should -Contain $family.defaultValue
        $family.constraints.allowedValues.value | Should -Be @('ActiveDirectoryDomainServices', 'EntraDomainServices', 'EntraID')
        $note = $storageControls | Where-Object name -eq 'hybridOssHostRequirements'
        $note.options.text | Should -Match 'Citrix'
        $note.options.text | Should -Match 'hybrid-Entra joined'
        $note.options.text | Should -Match 'Entra-only hosts remain unsupported'
        $note.options.text | Should -Not -Match '^\['
    }

    It 'exports the active sharding choice for <Family> / <Authentication>' -TestCases @(
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-Hybrid'; MainVisible = $true; CloudVisible = $false; Expected = 'ShardOSS' }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-CloudOnly'; MainVisible = $false; CloudVisible = $true; Expected = 'ShardPerms' }
        @{ Family = 'EntraID'; Authentication = 'EntraId'; MainVisible = $false; CloudVisible = $false; Expected = 'None' }
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraKerberos-CloudOnly'; MainVisible = $true; CloudVisible = $false; Expected = 'ShardOSS' }
        @{ Family = 'EntraDomainServices'; Authentication = 'EntraKerberos-Hybrid'; MainVisible = $true; CloudVisible = $false; Expected = 'ShardOSS' }
    ) {
        param($Family, $Authentication, $MainVisible, $CloudVisible, $Expected)
        $steps = New-StorageFormSteps -Family $Family -Authentication $Authentication
        $main = $storageControls | Where-Object name -eq 'shardOptions'
        $cloud = $storageControls | Where-Object name -eq 'shardOptionsCloudOnly'
        Invoke-TestNamingFormExpression -Expression $main.visible -Steps $steps | Should -Be $MainVisible
        Invoke-TestNamingFormExpression -Expression $cloud.visible -Steps $steps | Should -Be $CloudVisible
        Invoke-TestNamingFormExpression -Expression $storageForm.view.outputs.parameters.fslogixShardOptions -Steps $steps | Should -Be $Expected
        $expectedIdentity = if ($Family -eq 'EntraID') { $Authentication } else { $Family }
        Invoke-TestNamingFormExpression -Expression $storageForm.view.outputs.parameters.identitySolution -Steps $steps | Should -Be $expectedIdentity
    }

    It 'does not expose or export AD lookup inputs for Entra Kerberos <Sharding>' -TestCases @(
        @{ Sharding = 'ShardOSS' }
        @{ Sharding = 'ShardPerms' }
    ) {
        param($Sharding)
        $steps = New-StorageFormSteps -Sharding $Sharding
        $storageControls.name | Should -Not -Contain 'hybridDomainName'
        $storageControls.name | Should -Not -Contain 'hybridCredentialSource'
        $outputs = $storageForm.view.outputs.parameters
        Invoke-TestNamingFormExpression -Expression $outputs.domainName -Steps $steps | Should -Be ''
        Invoke-TestNamingFormExpression -Expression $outputs.domainJoinUserPrincipalName -Steps $steps | Should -Be ''
        Invoke-TestNamingFormExpression -Expression $outputs.domainJoinUserPassword -Steps $steps | Should -Be ''
        $groups = @(Invoke-TestNamingFormExpression -Expression $outputs.fslogixUserGroups -Steps $steps)
        $groups.name | Should -Be @('Shard A', 'Shard B')
    }

    It 'exports manual domain inputs only for domain-backed identities' {
        $steps = New-StorageFormSteps -Family 'ActiveDirectoryDomainServices' -Sharding 'ShardPerms'
        $outputs = $storageForm.view.outputs.parameters
        Invoke-TestNamingFormExpression -Expression $outputs.domainName -Steps $steps | Should -Be 'domain.fixture.invalid'
        Invoke-TestNamingFormExpression -Expression $outputs.domainJoinUserPrincipalName -Steps $steps | Should -Be 'domain-lookup@fixture.invalid'
        Invoke-TestNamingFormExpression -Expression $outputs.domainJoinUserPassword -Steps $steps | Should -Be 'domain-fixture-input'
    }

    It 'filters synchronized groups for hybrid identities in every entry form' {
        $standardHybridSteps = @{
            hosts = @{ identity = @{ machineIdentity = 'EntraID' } }
            userProfiles = @{ userIdentity = 'EntraKerberos-Hybrid' }
        }
        $automatedHybridSteps = @{
            hosts = @{ identity = @{ machineIdentity = 'EntraID' } }
            profiles = @{ userIdentity = 'EntraKerberos-Hybrid' }
        }
        Invoke-TestNamingFormExpression -Expression $standardPicker.bladeReference.parameters.queries -Steps $standardHybridSteps |
            Should -Be 4194304
        Invoke-TestNamingFormExpression -Expression $automatedPicker.bladeReference.parameters.queries -Steps $automatedHybridSteps |
            Should -Be 4194304

        $standardCloudSteps = @{
            hosts = @{ identity = @{ machineIdentity = 'EntraID' } }
            userProfiles = @{ userIdentity = 'EntraKerberos-CloudOnly' }
        }
        $automatedCloudSteps = @{
            hosts = @{ identity = @{ machineIdentity = 'EntraID' } }
            profiles = @{ userIdentity = 'EntraKerberos-CloudOnly' }
        }
        Invoke-TestNamingFormExpression -Expression $standardPicker.bladeReference.parameters.queries -Steps $standardCloudSteps |
            Should -Be 32
        Invoke-TestNamingFormExpression -Expression $automatedPicker.bladeReference.parameters.queries -Steps $automatedCloudSteps |
            Should -Be 32
    }

    It 'does not require AD lookup for unsharded Entra storage with least privilege <LeastPrivilege>' -TestCases @(
        @{ LeastPrivilege = $false }
        @{ LeastPrivilege = $true }
    ) {
        param($LeastPrivilege)
        $steps = New-StorageFormSteps -Sharding 'None' -LeastPrivilege $LeastPrivilege
        $outputs = $storageForm.view.outputs.parameters
        Invoke-TestNamingFormExpression -Expression $outputs.domainName -Steps $steps | Should -Be ''
        Invoke-TestNamingFormExpression -Expression $outputs.domainJoinUserPrincipalName -Steps $steps | Should -Be ''
        Invoke-TestNamingFormExpression -Expression $outputs.domainJoinUserPassword -Steps $steps | Should -Be ''
    }

    It 'ignores stale hybrid lookup inputs when a domain authentication family is selected' {
        $steps = New-StorageFormSteps -Family 'EntraDomainServices'
        $storageControls.name | Should -Not -Contain 'hybridDomainName'
        Invoke-TestNamingFormExpression -Expression $storageForm.view.outputs.parameters.domainName -Steps $steps | Should -Be 'domain.fixture.invalid'
        $picker = $storageControls | Where-Object name -eq 'userGroupPickerBlade'
        Invoke-TestNamingFormExpression -Expression $picker.bladeReference.parameters.queries -Steps $steps | Should -Be 32
    }

    It 'retains literal options and uses the active selector in every dependent binding' {
        $main = $storageControls | Where-Object name -eq 'shardOptions'
        $cloud = $storageControls | Where-Object name -eq 'shardOptionsCloudOnly'
        $main.constraints.allowedValues.value | Should -Be @('None', 'ShardPerms', 'ShardOSS')
        $cloud.constraints.allowedValues.value | Should -Be @('None', 'ShardPerms')
        foreach ($control in @($main, $cloud)) {
            $control.type | Should -Be 'Microsoft.Common.DropDown'
            $control.multiLine | Should -BeTrue
            $control.constraints.allowedValues.GetType().IsArray | Should -BeTrue
            $control.constraints.allowedValues.description | Should -Not -Contain $null
            $control.constraints.allowedValues.description | Should -Not -Contain ''
            $control.defaultValue | Should -Be 'No Sharding'
        }
        $binding = "if(and(equals(steps('identity').machineIdentity, 'EntraID'), equals(steps('identity').identitySolution, 'EntraKerberos-CloudOnly')), steps('storage').shardOptionsCloudOnly, steps('storage').shardOptions)"
        foreach ($parameterName in @('fslogixShardOptions', 'fslogixUserGroups')) {
            $storageForm.view.outputs.parameters.PSObject.Properties[$parameterName].Value |
                Should -Match ([regex]::Escape($binding))
        }
        $storageForm.view.outputs.parameters.domainName | Should -Not -Match 'hybrid'
        $storageForm.view.outputs.parameters.domainJoinUserPrincipalName | Should -Not -Match 'hybrid'
        $storageForm.view.outputs.parameters.credentialsKeyVaultResourceId | Should -Not -Match 'hybrid'
    }

    It 'puts sharding first and hides the group restriction control while sharding is active' {
        $main = $storageControls | Where-Object name -eq 'shardOptions'
        $restriction = $storageControls | Where-Object name -eq 'restrictUserAccess'
        [array]::IndexOf($storageControls, $main) | Should -BeLessThan ([array]::IndexOf($storageControls, $restriction))
        $storageControls.name | Should -Not -Contain 'ntfsAccessDescription'
        $storageControls.name | Should -Not -Contain 'shardingIntroduction'

        Invoke-TestNamingFormExpression -Expression $restriction.visible -Steps (New-StorageFormSteps -Sharding 'None') |
            Should -BeTrue
        Invoke-TestNamingFormExpression -Expression $restriction.visible -Steps (New-StorageFormSteps -Sharding 'ShardPerms') |
            Should -BeFalse

        $netAppSteps = New-StorageFormSteps -Sharding 'ShardPerms'
        $netAppSteps.storage.storageService = 'AzureNetAppFiles'
        Invoke-TestNamingFormExpression -Expression $restriction.visible -Steps $netAppSteps | Should -BeTrue
    }

    It 'keeps the cloud-only regional note in the authentication option descriptions' {
        $storageControls.name | Should -Not -Contain 'cloudOnlyRbacRegionWarning'
        $addonIdentity = $identityControls | Where-Object name -eq 'identitySolution'
        $addonIdentity.multiLine | Should -BeTrue
        $addonIdentity.constraints.allowedValues |
            Where-Object value -eq 'EntraKerberos-CloudOnly' |
            Select-Object -ExpandProperty description |
            Should -Match 'Azure Public only'

        $hostPoolWarningNames = @($standardControls | Where-Object name -eq 'cloudOnlyRbacRegionInfoBox')
        $hostPoolWarningNames.Count | Should -Be 0
        $hostPoolIdentity = $standardControls | Where-Object name -eq 'userIdentity'
        $hostPoolIdentity.multiLine | Should -BeTrue
        $hostPoolIdentity.constraints.allowedValues |
            Where-Object value -eq 'EntraKerberos-CloudOnly' |
            Select-Object -ExpandProperty description |
            Should -Match 'Azure Public only'
    }
}

Describe 'Evaluated FSLogix OSS identity eligibility' {
    BeforeAll {
        $fixtureDirectory = Join-Path $TestDrive 'oss'
        New-Item -ItemType Directory -Path $fixtureDirectory -ErrorAction Stop | Out-Null
        $modulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\fslogix\fslogix.bicep'
        $relativeModule = [IO.Path]::GetRelativePath($fixtureDirectory, $modulePath).Replace('\', '/')
        function Invoke-OSSEligibility {
            param([string]$Identity, [bool]$Requested)
            $fixture = Join-Path $fixtureDirectory 'eligibility.bicep'
            $literal = $Requested.ToString().ToLowerInvariant()
            [IO.File]::WriteAllLines($fixture, @(
                "targetScope = 'local'"
                "import { validateObjectSpecificSettings } from '$relativeModule'"
                "output encodedResults string = base64(string({ valid: validateObjectSpecificSettings('$Identity', $literal) }))"
            ))
            (Invoke-TestNamingVectors -TemplateFile $fixture).valid.value
        }
    }

    It 'allows OSS for <Identity>' -TestCases @(
        @{ Identity = 'ActiveDirectoryDomainServices' }
        @{ Identity = 'EntraDomainServices' }
    ) {
        param($Identity)
        Invoke-OSSEligibility -Identity $Identity -Requested $true | Should -BeTrue
    }

    It 'rejects requested OSS for <Identity>' -TestCases @(
        @{ Identity = 'EntraKerberos-Hybrid' }
        @{ Identity = 'EntraKerberos-CloudOnly' }
        @{ Identity = 'EntraId' }
    ) {
        param($Identity)
        { Invoke-OSSEligibility -Identity $Identity -Requested $true } |
            Should -Throw '*Local naming vectors failed*'
    }

    It 'preserves configurations without OSS for <Identity>' -TestCases @(
        @{ Identity = 'ActiveDirectoryDomainServices' }
        @{ Identity = 'EntraDomainServices' }
        @{ Identity = 'EntraKerberos-Hybrid' }
        @{ Identity = 'EntraKerberos-CloudOnly' }
        @{ Identity = 'EntraId' }
    ) {
        param($Identity)
        Invoke-OSSEligibility -Identity $Identity -Requested $false | Should -BeTrue
    }
}

Describe 'Initializer OSS validation ownership in <RelativePath>' -ForEach @(
    @{ RelativePath = 'deployments\shared\scripts\Initialize-SessionHost.ps1' }
    @{ RelativePath = 'deployments\automatedHostPools\scripts\Initialize-SessionHost.ps1' }
) {
    BeforeAll {
        $scriptPath = Join-Path $repoRoot $RelativePath
        $source = Get-Content -LiteralPath $scriptPath -Raw
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
        if ($parseErrors) { throw ($parseErrors | Out-String) }
    }

    It 'leaves OSS eligibility and domain-join enforcement to deployment orchestration' {
        $source | Should -Not -Match 'Assert-FSLogixObjectSpecificSettings|PartOfDomain'
    }

    It 'preserves the fatal error path and ASCII-only source' {
        $source | Should -Match '(?s)catch \{[^}]*Write-Log.*?-Category Error.*?exit 1'
        $source | Should -Not -Match '[^\x00-\x7F]'
    }
}

Describe 'OSS deployment and Portal boundaries' {
    It 'consumes the shared sharding guard in <Entry>' -TestCases @(
        @{ Entry = 'hostpools\hostpool' }
        @{ Entry = 'automatedHostPools\automatedHostPool' }
    ) {
        param($Entry)
        $source = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.bicep") -Raw
        $source | Should -Match 'validateObjectSpecificSettings\(identitySolution, \(deployFSLogixStorage \|\| fslogixConfigureSessionHosts\) && fslogixShardOptions == ''ShardOSS''\)'
        $json = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.json") -Raw
        $json | Should -Match 'variables\(''fslogixShardingConfigurationIsValid''\)'
        $json | Should -Match 'validateObjectSpecificSettings\(parameters\(''identitySolution''\)'
        $json | Should -Match 'FSLogix Object Specific Settings require AD-domain-joined session hosts'
    }

    It 'guards every emitted initialization command in <Template>' -TestCases @(
        @{ Template = 'hostpools\hostpool.json' }
        @{ Template = 'hostpoolPoc\hostpoolPoc.json' }
        @{ Template = 'automatedHostPools\automatedHostPool.json' }
        @{ Template = 'add-ons\sessionHosts\main.json' }
        @{ Template = 'add-ons\sessionHostReplacer\main.json' }
        @{ Template = 'shared\modules\orchestration\sessionHostPolicy\modules\templates\RunCommand\ConfigureSessionHost.json' }
    ) {
        param($Template)
        $json = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Template") -Raw
        $commands = [regex]::Matches($json, '"name": "ConfigureFSLogix",\s*"value": "(?<Expression>[^"]+)"')
        $commands.Count | Should -BeGreaterThan 0
        foreach ($command in $commands) {
            $command.Groups['Expression'].Value | Should -Match 'variables\(''objectSpecificSettingsAreValid''\)'
        }
    }

    It 'guards direct and deferred session-host configurations in <Source>' -TestCases @(
        @{ Source = 'add-ons\sessionHosts\main.bicep'; Consumer = 'fslogixConfigureSessionHosts: objectSpecificSettingsAreValid && fslogixConfigureSessionHosts' }
        @{ Source = 'add-ons\sessionHostReplacer\main.bicep'; Consumer = 'var fslogixParameters = objectSpecificSettingsAreValid && fslogixConfigureSessionHosts' }
        @{ Source = 'automatedHostPools\policy\main.bicep'; Consumer = 'value: objectSpecificSettingsAreValid && pairedStorageAccountsAreValid && storageKeyConfigurationIsValid && configureFSLogix' }
    ) {
        param($Source, $Consumer)
        $text = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Source") -Raw
        $text | Should -Match 'validateObjectSpecificSettings\(.*?(?:fslogixConfigureSessionHosts|configureFSLogix) && !empty\('
        $text | Should -Match ([regex]::Escape($Consumer))
    }

    It 'does not impose host eligibility on standalone storage provisioning' {
        $source = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.bicep') -Raw
        $source | Should -Not -Match 'validateObjectSpecificSettings\('
    }

    It 'keeps the standard restriction without dropping permissions sharding' {
        $entry = 'hostpools'
            $form = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$entry\uiFormDefinition.json") -Raw | ConvertFrom-Json
            $step = $form.view.properties.steps | Where-Object name -in @('profiles', 'userProfiles')
            $controls = @($step.elements | ForEach-Object { $_.elements })
            $selector = $controls | Where-Object name -in @('shardingOption', 'shardOptions')
            $selector.type | Should -Be 'Microsoft.Common.DropDown'
            $selector.multiLine | Should -BeTrue
            $selector.constraints.allowedValues | Should -BeOfType [string]
            $selector.constraints.allowedValues | Should -Match "if\(.*?(?:EntraID|EntraKerberos)"
            $selector.toolTip | Should -Match 'Entra Kerberos'
            $branches = [regex]::Matches($selector.constraints.allowedValues, "parse\('([^']+)'\)")
            $restricted = $branches[0].Groups[1].Value | ConvertFrom-Json
            $restricted.value | Should -Be @('None', 'ShardPerms')
            $restricted.description | Should -Not -Contain ''
            $supported = $branches[1].Groups[1].Value | ConvertFrom-Json
            $supported.value | Should -Contain 'ShardOSS'
            $supported.description | Should -Not -Contain ''

            $restriction = $controls | Where-Object {
                $_.name -eq 'restrictUserAccess' -and $_.visible -match 'shardingOption'
            }
            $restriction.toolTip | Should -Match 'Creator Owner'
            $restriction.visible | Should -Match "equals\(steps\('userProfiles'\)\.azureFiles\.shardingOption, 'None'\)"
            [array]::IndexOf($controls, $selector) | Should -BeLessThan ([array]::IndexOf($controls, $restriction))
            $controls.name | Should -Not -Contain 'leastPrivShardHeader'
            $controls.name | Should -Not -Contain 'objectSpecificSettingsIdentity'
    }

    It 'offers schema-valid automated options separately and selects the active value in every binding' {
        $text = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json') -Raw
        $form = $text | ConvertFrom-Json
        $step = $form.view.properties.steps | Where-Object name -eq 'profiles'
        $controls = ($step.elements | Where-Object name -eq 'storage').elements
        $domain = $controls | Where-Object name -eq 'shardOptions'
        $entra = $controls | Where-Object name -eq 'shardOptionsEntra'
        $domain.visible | Should -Match 'DomainServices'
        $domain.constraints.allowedValues.value | Should -Be @('None', 'ShardPerms', 'ShardOSS')
        $entra.visible | Should -Match 'EntraID'
        $entra.constraints.allowedValues.value | Should -Be @('None', 'ShardPerms')
        foreach ($control in @($domain, $entra)) {
            $control.type | Should -Be 'Microsoft.Common.DropDown'
            $control.multiLine | Should -BeTrue
            $control.defaultValue | Should -Be 'No Sharding'
            $control.constraints.allowedValues.description | Should -Not -Contain $null
            $control.constraints.allowedValues.description | Should -Not -Contain ''
        }
        $accessControls = ($step.elements | Where-Object name -eq 'access').elements
        $restriction = $accessControls | Where-Object name -eq 'restrictUserAccess'
        $restriction.visible | Should -Match "equals\(if\(equals\(steps\('hosts'\)\.identity\.machineIdentity, 'EntraID'\)"
        $restriction.visible | Should -Match "'None'\)"
        $binding = "if(equals(steps('hosts').identity.machineIdentity, 'EntraID'), steps('profiles').storage.shardOptionsEntra, steps('profiles').storage.shardOptions)"
        $form.view.outputs.parameters.fslogixShardOptions | Should -Match ([regex]::Escape($binding))
        $text.Replace($binding, 'ACTIVE_SHARD_OPTIONS') | Should -Not -Match "steps\('profiles'\)\.storage\.shardOptions"
        $controls.name | Should -Not -Contain 'objectSpecificSettingsIdentity'
    }

    It 'uses described sharding dropdowns in <Entry>' -TestCases @(
        @{ Entry = 'add-ons\sessionHosts' }
        @{ Entry = 'add-ons\sessionHostReplacer' }
    ) {
        param($Entry)
        $form = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry\uiFormDefinition.json") -Raw |
            ConvertFrom-Json
        $controls = @(Get-TestFormElement -Elements $form.view.properties.steps.elements)
        $sharding = $controls | Where-Object name -eq 'shardingOption'

        $sharding.type | Should -Be 'Microsoft.Common.DropDown'
        $sharding.multiLine | Should -BeTrue
        $sharding.constraints.allowedValues | Should -BeOfType [string]
        $match = [regex]::Match($sharding.constraints.allowedValues, "parse\('(.+)'\)")
        $options = $match.Groups[1].Value | ConvertFrom-Json
        $options.value | Should -Be @('None', 'ShardPerms', 'ShardOSS')
        $options.description | Should -Not -Contain ''
        $controls.name | Should -Not -Contain 'shardHeader'
        $controls.name | Should -Not -Contain 'shardingInfoBox1'
        $controls.name | Should -Not -Contain 'objectSpecificSettingsIdentity'
    }
}
