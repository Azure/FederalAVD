BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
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

    It 'uses the host identity for standard form sharding: <Family> / <Authentication>' -TestCases @(
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraId'; ExpectedVisible = $true; ExpectedOSS = $true; ExpectedSharding = 'ShardOSS'; ExpectedGroups = 2; ExpectedCount = 2; ExpectedQuery = 4194304 }
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraKerberos-CloudOnly'; ExpectedVisible = $true; ExpectedOSS = $true; ExpectedSharding = 'ShardOSS'; ExpectedGroups = 2; ExpectedCount = 2; ExpectedQuery = 4194304 }
        @{ Family = 'EntraDomainServices'; Authentication = 'EntraId'; ExpectedVisible = $true; ExpectedOSS = $true; ExpectedSharding = 'ShardOSS'; ExpectedGroups = 2; ExpectedCount = 2; ExpectedQuery = 32 }
        @{ Family = 'EntraDomainServices'; Authentication = 'EntraKerberos-Hybrid'; ExpectedVisible = $true; ExpectedOSS = $true; ExpectedSharding = 'ShardOSS'; ExpectedGroups = 2; ExpectedCount = 2; ExpectedQuery = 32 }
        @{ Family = 'EntraID'; Authentication = 'EntraId'; ExpectedVisible = $false; ExpectedOSS = $true; ExpectedSharding = 'None'; ExpectedGroups = 0; ExpectedCount = 1; ExpectedQuery = 32 }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-Hybrid'; ExpectedVisible = $true; ExpectedOSS = $false; ExpectedSharding = 'ShardPerms'; ExpectedGroups = 2; ExpectedCount = 2; ExpectedQuery = 4194304 }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-CloudOnly'; ExpectedVisible = $true; ExpectedOSS = $false; ExpectedSharding = 'ShardPerms'; ExpectedGroups = 2; ExpectedCount = 2; ExpectedQuery = 32 }
    ) {
        param($Family, $Authentication, $ExpectedVisible, $ExpectedOSS, $ExpectedSharding, $ExpectedGroups, $ExpectedCount, $ExpectedQuery)
        $groups = @(
            @{ id = '11111111-1111-1111-1111-111111111111'; name = 'Shard A' }
            @{ id = '22222222-2222-2222-2222-222222222222'; name = 'Shard B' }
        )
        $selection = if ($Family -eq 'EntraID' -and $Authentication -ne 'EntraId') { 'ShardPerms' } else { 'ShardOSS' }
        $steps = @{
            hosts = @{ identity = @{ machineIdentity = $Family } }
            userProfiles = @{
                userIdentity = $Authentication
                configureSessionHosts = $true
                deployStorage = $true
                profileSolution = 'FSLogix'
                automateEntraKerberosTasks = $true
                managedIdentity = 'fixture-managed-identity'
                storageService = 'AzureFiles'
                azureFiles = @{
                    shardingOption = $selection
                    restrictUserAccess = $false
                    userGroupPickerBlade = @{ transformed = @{ groups = $groups } }
                }
                azureNetAppFiles = @{
                    restrictUserAccess = $false
                    userGroupPickerBlade = @{ transformed = @{ groups = @() } }
                }
            }
        }
        $azureFiles = $standardControls | Where-Object name -eq 'azureFiles'
        $azureFilesControls = @(Get-TestFormElement -Elements $azureFiles.elements)
        $sharding = $azureFilesControls | Where-Object name -eq 'shardingOption'
        $selector = $azureFilesControls | Where-Object name -eq 'userGroupSelector'
        $storageIndex = $azureFilesControls | Where-Object name -eq 'storageIndex'
        $kerberosInfo = $standardControls | Where-Object name -eq 'entraKerberosInfoBox'
        $kerberosEnabled = $Family -eq 'EntraID' -and $Authentication -like 'EntraKerberos*'
        $options = @(Invoke-CuiExpression -Expression $sharding.constraints.allowedValues -Steps $steps -PortalLambdaScope)

        (Invoke-TestNamingFormExpression -Expression $sharding.visible -Steps $steps) | Should -Be $ExpectedVisible
        ($options.value -contains 'ShardOSS') | Should -Be $ExpectedOSS
        (Invoke-TestNamingFormExpression -Expression $selector.visible -Steps $steps) | Should -Be $ExpectedVisible
        $azureFilesControls.name | Should -Not -Contain 'storageCount'
        (Invoke-TestNamingFormExpression -Expression $storageIndex.max -Steps $steps) | Should -Be (99 - $ExpectedCount)
        (Invoke-TestNamingFormExpression -Expression $standardPicker.bladeReference.parameters.queries -Steps $steps) | Should -Be $ExpectedQuery
        (Invoke-TestNamingFormExpression -Expression $standardForm.view.outputs.parameters.fslogixShardOptions -Steps $steps) | Should -Be $ExpectedSharding
        (Invoke-TestNamingFormExpression -Expression $kerberosInfo.visible -Steps $steps) | Should -Be $kerberosEnabled
        $expectedIdentity = if ($kerberosEnabled) { 'fixture-managed-identity' } else { '' }
        (Invoke-TestNamingFormExpression -Expression $standardForm.view.outputs.parameters.fslogixAppUpdateUserAssignedIdentityResourceId -Steps $steps) | Should -Be $expectedIdentity
        $actualGroups = Invoke-TestNamingFormExpression -Expression $standardForm.view.outputs.parameters.fslogixUserGroups -Steps $steps
        @($actualGroups | Where-Object { $null -ne $_ }).Count | Should -Be $ExpectedGroups
        $steps.userProfiles.azureFiles.userGroupPickerBlade.transformed.groups = @()
        (Invoke-TestNamingFormExpression -Expression $storageIndex.max -Steps $steps) | Should -Be 98
    }

    It 'filters standard <Family> choices for <Container> with host configuration <ConfigureHosts>' -TestCases @(
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraId'; Container = 'CloudCacheProfileContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardOSS') }
        @{ Family = 'EntraDomainServices'; Authentication = 'EntraId'; Container = 'CloudCacheProfileOfficeContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardOSS') }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-Hybrid'; Container = 'CloudCacheProfileContainer'; ConfigureHosts = $true; Expected = @('None') }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-CloudOnly'; Container = 'ProfileContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardPerms') }
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraId'; Container = 'ProfileContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardPerms', 'ShardOSS') }
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraId'; Container = 'CloudCacheProfileContainer'; ConfigureHosts = $false; Expected = @('None', 'ShardPerms', 'ShardOSS') }
    ) {
        param($Family, $Authentication, $Container, $ConfigureHosts, $Expected)
        $section = $standardControls | Where-Object name -eq 'azureFiles'
        $selector = $section.elements | Where-Object name -eq 'shardingOption'
        $steps = @{
            hosts = @{ identity = @{ machineIdentity = $Family } }
            userProfiles = @{ userIdentity = $Authentication; fslogixContainerType = $Container; configureSessionHosts = $ConfigureHosts }
        }
        $options = @(Invoke-CuiExpression -Expression $selector.constraints.allowedValues -Steps $steps -PortalLambdaScope)
        $options.value | Should -Be $Expected
        $options.description | Should -Not -Contain ''
    }

    It 'validates existing standard storage account counts from the active shard groups' {
        $steps = @{
            hosts = @{ identity = @{ machineIdentity = 'EntraDomainServices' } }
            userProfiles = @{
                userIdentity = 'EntraId'
                configureSessionHosts = $true
                deployStorage = $false
                fslogixContainerType = 'CloudCacheProfileContainer'
                azureFiles = @{
                    shardingOption = 'ShardOSS'
                    userGroupPickerBlade = @{ transformed = @{ groups = @('group-a', 'group-b') } }
                    existingLocalStorageAccounts = @('local-a', 'local-b')
                    existingRemoteStorageAccounts = @('remote-a', 'remote-b')
                }
            }
        }
        $azureFiles = $standardControls | Where-Object name -eq 'azureFiles'
        $azureFilesControls = @(Get-TestFormElement -Elements $azureFiles.elements)
        $local = $azureFilesControls | Where-Object name -eq 'wrongNumberOfLocalStorageAccounts'
        $remote = $azureFilesControls | Where-Object name -eq 'wrongNumberOfRemoteStorageAccounts'
        (Invoke-TestNamingFormExpression -Expression $local.visible -Steps $steps) | Should -BeFalse
        (Invoke-TestNamingFormExpression -Expression $remote.visible -Steps $steps) | Should -BeFalse
        $steps.userProfiles.azureFiles.existingLocalStorageAccounts = @('local-a')
        $steps.userProfiles.azureFiles.existingRemoteStorageAccounts = @('remote-a')
        (Invoke-TestNamingFormExpression -Expression $local.visible -Steps $steps) | Should -BeTrue
        (Invoke-TestNamingFormExpression -Expression $remote.visible -Steps $steps) | Should -BeTrue
        $steps.userProfiles.azureFiles.existingRemoteStorageAccounts = @()
        (Invoke-TestNamingFormExpression -Expression $remote.visible -Steps $steps) | Should -BeFalse
    }

    It 'uses the host identity for automated form sharding: <Family> / <Authentication>' -TestCases @(
        @{ Family = 'ActiveDirectoryDomainServices'; Authentication = 'EntraKerberos-CloudOnly'; ExpectedSharding = 'ShardOSS'; ExpectedQuery = 4194304; ExpectedKerberos = $false }
        @{ Family = 'EntraDomainServices'; Authentication = 'EntraKerberos-Hybrid'; ExpectedSharding = 'ShardOSS'; ExpectedQuery = 32; ExpectedKerberos = $false }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-Hybrid'; ExpectedSharding = 'ShardPerms'; ExpectedQuery = 4194304; ExpectedKerberos = $true }
        @{ Family = 'EntraID'; Authentication = 'EntraKerberos-CloudOnly'; ExpectedSharding = 'ShardPerms'; ExpectedQuery = 32; ExpectedKerberos = $true }
    ) {
        param($Family, $Authentication, $ExpectedSharding, $ExpectedQuery, $ExpectedKerberos)
        $groups = @(
            @{ id = '11111111-1111-1111-1111-111111111111'; name = 'Shard A' }
            @{ id = '22222222-2222-2222-2222-222222222222'; name = 'Shard B' }
        )
        $steps = @{
            hosts = @{ identity = @{ machineIdentity = $Family } }
            profiles = @{
                userIdentity = $Authentication
                profileSolution = 'FSLogix'
                configureSessionHosts = $true
                deployStorage = $true
                automateEntraKerberosTasks = $true
                managedIdentity = @{ id = 'fixture-managed-identity' }
                storage = @{ service = 'AzureFiles'; shardOptions = 'ShardOSS'; shardOptionsEntra = 'ShardPerms' }
                access = @{ restrictUserAccess = $false; userGroupPickerBlade = @{ transformed = @{ groups = $groups } } }
            }
        }
        $domain = $automatedControls | Where-Object name -eq 'shardOptions'
        $entra = $automatedControls | Where-Object name -eq 'shardOptionsEntra'
        $kerberosInfo = $automatedControls | Where-Object name -eq 'entraKerberosInfoBox'
        $kerberosRbac = $automatedControls | Where-Object name -eq 'entraKerberosRbacInfo'
        (Invoke-TestNamingFormExpression -Expression $domain.visible -Steps $steps) | Should -Be (-not $ExpectedKerberos)
        (Invoke-TestNamingFormExpression -Expression $entra.visible -Steps $steps) | Should -Be $ExpectedKerberos
        $domainOptions = @(Invoke-CuiExpression -Expression $domain.constraints.allowedValues -Steps $steps -PortalLambdaScope)
        $entraOptions = @(Invoke-CuiExpression -Expression $entra.constraints.allowedValues -Steps $steps -PortalLambdaScope)
        $domainOptions.value | Should -Contain 'ShardOSS'
        $entraOptions.value | Should -Not -Contain 'ShardOSS'
        (Invoke-TestNamingFormExpression -Expression $automatedPicker.bladeReference.parameters.queries -Steps $steps) | Should -Be $ExpectedQuery
        (Invoke-TestNamingFormExpression -Expression $automatedForm.view.outputs.parameters.fslogixShardOptions -Steps $steps) | Should -Be $ExpectedSharding
        (Invoke-TestNamingFormExpression -Expression $kerberosInfo.visible -Steps $steps) | Should -Be $ExpectedKerberos
        (Invoke-TestNamingFormExpression -Expression $kerberosRbac.visible -Steps $steps) | Should -Be $ExpectedKerberos
        $expectedIdentity = if ($ExpectedKerberos) { 'fixture-managed-identity' } else { '' }
        (Invoke-TestNamingFormExpression -Expression $automatedForm.view.outputs.parameters.fslogixAppUpdateUserAssignedIdentityResourceId -Steps $steps) | Should -Be $expectedIdentity
        $actualGroups = Invoke-TestNamingFormExpression -Expression $automatedForm.view.outputs.parameters.fslogixUserGroups -Steps $steps
        @($actualGroups | Where-Object { $null -ne $_ }).Count | Should -Be 2
    }

    It 'filters automated <Control> choices for <Container> with host configuration <ConfigureHosts>' -TestCases @(
        @{ Control = 'shardOptions'; Container = 'CloudCacheProfileContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardOSS') }
        @{ Control = 'shardOptions'; Container = 'ProfileOfficeContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardPerms', 'ShardOSS') }
        @{ Control = 'shardOptionsEntra'; Container = 'CloudCacheProfileOfficeContainer'; ConfigureHosts = $true; Expected = @('None') }
        @{ Control = 'shardOptionsEntra'; Container = 'ProfileContainer'; ConfigureHosts = $true; Expected = @('None', 'ShardPerms') }
        @{ Control = 'shardOptions'; Container = 'CloudCacheProfileContainer'; ConfigureHosts = $false; Expected = @('None', 'ShardPerms', 'ShardOSS') }
        @{ Control = 'shardOptionsEntra'; Container = 'CloudCacheProfileContainer'; ConfigureHosts = $false; Expected = @('None', 'ShardPerms') }
    ) {
        param($Control, $Container, $ConfigureHosts, $Expected)
        $selector = $automatedControls | Where-Object name -eq $Control
        $steps = @{ profiles = @{ configureSessionHosts = $ConfigureHosts; storage = @{ containerType = $Container } } }
        $options = @(Invoke-CuiExpression -Expression $selector.constraints.allowedValues -Steps $steps -PortalLambdaScope)
        $options.value | Should -Be $Expected
        $options.description | Should -Not -Contain ''
    }

    It 'shows the standalone Kerberos RBAC notice only for active Kerberos storage: <Family>' -TestCases @(
        @{ Family = 'ActiveDirectoryDomainServices'; Expected = $false }
        @{ Family = 'EntraDomainServices'; Expected = $false }
        @{ Family = 'EntraID'; Expected = $true }
    ) {
        param($Family, $Expected)
        $steps = New-StorageFormSteps -Family $Family -Authentication 'EntraKerberos-Hybrid' -Sharding 'ShardPerms'
        $notice = $storageControls | Where-Object name -eq 'entraKerberosRbacInfo'
        (Invoke-TestNamingFormExpression -Expression $notice.visible -Steps $steps) | Should -Be $Expected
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
        Invoke-TestNamingFormExpression -Expression $restriction.visible -Steps $netAppSteps | Should -BeFalse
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

Describe 'Evaluated FSLogix Cloud Cache sharding eligibility' {
    BeforeAll {
        $fixtureDirectory = Join-Path $TestDrive 'cloud-cache-sharding'
        New-Item -ItemType Directory -Path $fixtureDirectory -ErrorAction Stop | Out-Null
        $modulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\fslogix\fslogix.bicep'
        $relativeModule = [IO.Path]::GetRelativePath($fixtureDirectory, $modulePath).Replace('\', '/')
        function Invoke-CloudCacheShardingEligibility {
            param([bool]$ConfigureHosts, [string]$Storage, [string]$Sharding, [string]$Container, [int]$OSSGroupCount = 0, [int]$LocalProfileAccountCount = 1)
            $fixture = Join-Path $fixtureDirectory 'eligibility.bicep'
            $literal = $ConfigureHosts.ToString().ToLowerInvariant()
            $ossLiteral = if ($OSSGroupCount -gt 0) { "['group1','group2']" } else { '[]' }
            [IO.File]::WriteAllLines($fixture, @(
                "targetScope = 'local'"
                "import { validateCloudCacheSharding } from '$relativeModule'"
                "output encodedResults string = base64(string({ valid: validateCloudCacheSharding($literal, '$Storage', '$Sharding', '$Container', $ossLiteral, $LocalProfileAccountCount) }))"
            ))
            (Invoke-TestNamingVectors -TemplateFile $fixture).valid.value
        }
    }

    It 'validates <Sharding> with <Container>, host configuration <ConfigureHosts>, and <Storage>' -TestCases @(
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'ShardPerms'; Container = 'CloudCacheProfileContainer'; OSSGroupCount = 0; LocalProfileAccountCount = 1; Valid = $false }
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'ShardPerms'; Container = 'CloudCacheProfileOfficeContainer'; OSSGroupCount = 0; LocalProfileAccountCount = 1; Valid = $false }
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'ShardPerms'; Container = 'ProfileContainer'; OSSGroupCount = 0; LocalProfileAccountCount = 1; Valid = $true }
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'ShardOSS'; Container = 'CloudCacheProfileContainer'; OSSGroupCount = 2; LocalProfileAccountCount = 2; Valid = $true }
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'None'; Container = 'CloudCacheProfileContainer'; OSSGroupCount = 0; LocalProfileAccountCount = 1; Valid = $true }
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'None'; Container = 'CloudCacheProfileContainer'; OSSGroupCount = 0; LocalProfileAccountCount = 2; Valid = $false }
        @{ ConfigureHosts = $true; Storage = 'AzureFiles'; Sharding = 'None'; Container = 'CloudCacheProfileContainer'; OSSGroupCount = 2; LocalProfileAccountCount = 2; Valid = $true }
        @{ ConfigureHosts = $false; Storage = 'AzureFiles'; Sharding = 'ShardPerms'; Container = 'CloudCacheProfileContainer'; Valid = $true }
        @{ ConfigureHosts = $true; Storage = 'AzureNetAppFiles'; Sharding = 'ShardPerms'; Container = 'CloudCacheProfileContainer'; Valid = $true }
    ) {
        param($ConfigureHosts, $Storage, $Sharding, $Container, $OSSGroupCount, $LocalProfileAccountCount, $Valid)
        if ($Valid) {
            Invoke-CloudCacheShardingEligibility -ConfigureHosts $ConfigureHosts -Storage $Storage -Sharding $Sharding -Container $Container -OSSGroupCount $OSSGroupCount -LocalProfileAccountCount $LocalProfileAccountCount | Should -BeTrue
        }
        else {
            { Invoke-CloudCacheShardingEligibility -ConfigureHosts $ConfigureHosts -Storage $Storage -Sharding $Sharding -Container $Container -OSSGroupCount $OSSGroupCount -LocalProfileAccountCount $LocalProfileAccountCount } |
                Should -Throw '*Local naming vectors failed*'
        }
    }
}

Describe 'Cloud Cache sharding Portal compatibility' {
    It 'filters <Entry> options and warns when existing sharding metadata differs' -TestCases @(
        @{ Entry = 'add-ons\sessionHosts' }
        @{ Entry = 'add-ons\sessionHostReplacer' }
    ) {
        param($Entry)
        $form = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry\uiFormDefinition.json") -Raw | ConvertFrom-Json
        $controls = @(Get-TestFormElement -Elements $form.view.properties.steps.elements)
        $selector = $controls | Where-Object name -eq 'shardingOption'
        $warning = $controls | Where-Object name -eq 'existingShardingMismatchWarning'
        $cases = @(
            @{ Family = 'ActiveDirectoryDomainServices'; Container = 'CloudCacheProfileContainer'; Tag = 'ShardOSS'; Selected = 'ShardOSS'; Default = 'Sharding via Object Specific Settings'; Expected = @('None', 'ShardOSS'); Warning = $false }
            @{ Family = 'EntraDomainServices'; Container = 'ProfileContainer'; Tag = 'ShardPerms'; Selected = 'ShardPerms'; Default = 'Sharding via Permissions'; Expected = @('None', 'ShardPerms', 'ShardOSS'); Warning = $false }
            @{ Family = 'EntraID'; Container = 'CloudCacheProfileContainer'; Tag = 'ShardPerms'; Selected = 'None'; Default = 'No Sharding'; Expected = @('None'); Warning = $true }
            @{ Family = 'EntraID'; Container = 'ProfileContainer'; Tag = 'ShardPerms'; Selected = 'ShardPerms'; Default = 'Sharding via Permissions'; Expected = @('None', 'ShardPerms'); Warning = $false }
            @{ Family = 'EntraID'; Container = 'CloudCacheProfileContainer'; Tag = ''; Selected = 'None'; Default = 'No Sharding'; Expected = @('None'); Warning = $false }
            @{ Family = 'EntraDomainServices'; Container = 'CloudCacheProfileContainer'; Tag = 'ShardPerms'; Selected = 'ShardOSS'; Default = 'No Sharding'; Expected = @('None', 'ShardOSS'); Warning = $true }
        )
        foreach ($case in $cases) {
            $steps = @{
                basics = @{ hostsRGProps = @{ tags = @{ fslSharding = $case.Tag } } }
                hosts = @{ identity = @{ machineIdentity = $case.Family } }
                userProfiles = @{ configureSessionHosts = $true; fslogixContainerType = $case.Container; azureFiles = @{ shardingOption = $case.Selected } }
            }
            $options = @(Invoke-CuiExpression -Expression $selector.constraints.allowedValues -Steps $steps -PortalLambdaScope)
            $options.value | Should -Be $case.Expected
            $options.description | Should -Not -Contain ''
            Invoke-CuiExpression -Expression $selector.defaultValue -Steps $steps | Should -Be $case.Default
            Invoke-CuiExpression -Expression $warning.visible -Steps $steps | Should -Be $case.Warning
        }
    }

    It 'shows the correct replacer remote guidance for <Identity> with <Sharding>' -TestCases @(
        @{ Family = 'EntraID'; Identity = 'EntraKerberos-Hybrid'; Sharding = 'None'; Single = $true; Multiple = $false }
        @{ Family = 'EntraID'; Identity = 'EntraKerberos-CloudOnly'; Sharding = 'ShardPerms'; Single = $false; Multiple = $true }
        @{ Family = 'EntraID'; Identity = 'EntraId'; Sharding = 'ShardPerms'; Single = $true; Multiple = $false }
        @{ Family = 'ActiveDirectoryDomainServices'; Identity = 'EntraId'; Sharding = 'ShardOSS'; Single = $false; Multiple = $true }
        @{ Family = 'EntraDomainServices'; Identity = 'EntraId'; Sharding = 'None'; Single = $true; Multiple = $false }
    ) {
        param($Family, $Identity, $Sharding, $Single, $Multiple)
        $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json') -Raw | ConvertFrom-Json
        $controls = @(Get-TestFormElement -Elements $form.view.properties.steps.elements)
        $singleControl = $controls | Where-Object name -eq 'singleSACCTextBox'
        $multipleControl = $controls | Where-Object name -eq 'morethanOneSACCTextBox'
        $steps = @{
            hosts = @{ identity = @{ machineIdentity = $Family } }
            userProfiles = @{
                configureSessionHosts = $true
                userIdentity = $Identity
                fslogixContainerType = 'CloudCacheProfileContainer'
                azureFiles = @{ shardingOption = $Sharding }
            }
        }
        Invoke-TestNamingFormExpression -Expression $singleControl.visible -Steps $steps | Should -Be $Single
        Invoke-TestNamingFormExpression -Expression $multipleControl.visible -Steps $steps | Should -Be $Multiple
    }

    It 'emits and consumes the Cloud Cache guard in <Entry>' -TestCases @(
        @{ Entry = 'hostpools\hostpool'; Variable = 'fslogixCloudCacheShardingIsValid' }
        @{ Entry = 'automatedHostPools\automatedHostPool'; Variable = 'fslogixCloudCacheShardingIsValid' }
        @{ Entry = 'add-ons\sessionHosts\main'; Variable = 'cloudCacheShardingIsValid' }
        @{ Entry = 'add-ons\sessionHostReplacer\main'; Variable = 'cloudCacheShardingIsValid' }
    ) {
        param($Entry, $Variable)
        $source = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.bicep") -Raw
        $source | Should -Match 'validateCloudCacheSharding\('
        $arm = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.json") -Raw
        $arm | Should -Match ([regex]::Escape("variables('$Variable')"))
        $arm | Should -Match 'FSLogix Cloud Cache cannot use permission-based sharding'
    }

    It 'warns about active permission shards in <Entry> without silently changing the mode' -TestCases @(
        @{ Entry = 'hostpools' }
        @{ Entry = 'automatedHostPools' }
        @{ Entry = 'add-ons\sessionHosts' }
        @{ Entry = 'add-ons\sessionHostReplacer' }
    ) {
        param($Entry)
        $form = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry\uiFormDefinition.json") -Raw | ConvertFrom-Json
        $controls = @(Get-TestFormElement -Elements $form.view.properties.steps.elements)
        $notice = $controls | Where-Object name -eq 'cloudCacheShardingError'
        $steps = @{
            hosts = @{ identity = @{ machineIdentity = 'EntraID' } }
            userProfiles = @{
                configureSessionHosts = $true
                userIdentity = 'EntraKerberos-Hybrid'
                fslogixContainerType = 'CloudCacheProfileContainer'
                storageService = 'AzureFiles'
                azureFiles = @{ shardingOption = 'ShardPerms' }
            }
            profiles = @{
                configureSessionHosts = $true
                storage = @{ service = 'AzureFiles'; containerType = 'CloudCacheProfileContainer'; shardOptions = 'ShardOSS'; shardOptionsEntra = 'ShardPerms' }
            }
        }
        Invoke-TestNamingFormExpression -Expression $notice.visible -Steps $steps | Should -BeTrue
        if ($Entry -like 'add-ons*') {
            Invoke-TestNamingFormExpression -Expression $form.view.outputs.parameters.fslogixShardOptions -Steps $steps | Should -Be 'ShardPerms'
            $selector = $controls | Where-Object name -eq 'shardingOption'
            Invoke-TestNamingFormExpression -Expression $selector.visible -Steps $steps | Should -BeTrue
            $options = @(Invoke-CuiExpression -Expression $selector.constraints.allowedValues -Steps $steps -PortalLambdaScope)
            $options.value | Should -Not -Contain 'ShardOSS'
            $steps.hosts.identity.machineIdentity = 'EntraDomainServices'
            $options = @(Invoke-CuiExpression -Expression $selector.constraints.allowedValues -Steps $steps -PortalLambdaScope)
            $options.value | Should -Contain 'ShardOSS'
        }
        $steps.hosts.identity.machineIdentity = 'EntraDomainServices'
        $steps.profiles.storage.shardOptions = 'ShardPerms'
        Invoke-TestNamingFormExpression -Expression $notice.visible -Steps $steps | Should -BeTrue
        $steps.userProfiles.azureFiles.shardingOption = 'ShardOSS'
        $steps.profiles.storage.shardOptions = 'ShardOSS'
        Invoke-TestNamingFormExpression -Expression $notice.visible -Steps $steps | Should -BeFalse
        $steps.userProfiles.azureFiles.shardingOption = 'ShardPerms'
        $steps.profiles.storage.shardOptions = 'ShardPerms'
        $steps.userProfiles.configureSessionHosts = $false
        $steps.profiles.configureSessionHosts = $false
        Invoke-TestNamingFormExpression -Expression $notice.visible -Steps $steps | Should -BeFalse
        if ($Entry -like 'add-ons*') {
            Invoke-TestNamingFormExpression -Expression $form.view.outputs.parameters.fslogixShardOptions -Steps $steps | Should -Be 'None'
        }
        $steps.userProfiles.configureSessionHosts = $true
        $steps.profiles.configureSessionHosts = $true
        $steps.userProfiles.fslogixContainerType = 'ProfileContainer'
        $steps.profiles.storage.containerType = 'ProfileContainer'
        Invoke-TestNamingFormExpression -Expression $notice.visible -Steps $steps | Should -BeFalse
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
        $initializerAst = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
        if ($parseErrors) { throw ($parseErrors | Out-String) }
    }

    It 'leaves OSS eligibility and domain-join enforcement to deployment orchestration' {
        $source | Should -Not -Match 'Assert-FSLogixObjectSpecificSettings|PartOfDomain'
    }

    It 'sets the Cloud Cache provider registration threshold for <Container>' -TestCases @(
        @{ Container = 'ProfileContainer'; ExpectedPaths = @() }
        @{ Container = 'ProfileOfficeContainer'; ExpectedPaths = @() }
        @{ Container = 'CloudCacheProfileContainer'; ExpectedPaths = @('HKLM:\SOFTWARE\FSLogix\Profiles') }
        @{ Container = 'CloudCacheProfileOfficeContainer'; ExpectedPaths = @('HKLM:\SOFTWARE\FSLogix\Profiles', 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC') }
    ) {
        param($Container, $ExpectedPaths)
        $branches = @($initializerAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.IfStatementAst] -and
            $node.Extent.Text -match 'HealthyProvidersRequiredForRegister' -and
            ($node.Clauses[0].Item1.Extent.Text -match '^\$LocalOfficeContainerPaths.Count -gt 0$' -or
                ($node.Clauses[0].Item1.Extent.Text -match '^\$CloudCacheBool -eq \$True$' -and
                    $node.Extent.Text -match "Path = 'HKLM:\\SOFTWARE\\FSLogix\\Profiles'"))
        }, $true))
        $branches.Count | Should -Be 2
        [System.Collections.ArrayList]$RegSettings = @()
        $CloudCacheBool = $Container -like '*CloudCache*'
        $LocalOfficeContainerPaths = if ($Container -like '*Office*') { @('office') } else { @() }
        $LocalOfficeStorageAccountKeysArray = @()
        $SizeInMBsInt = 30000
        foreach ($branch in $branches) {
            & ([scriptblock]::Create($branch.Extent.Text))
        }
        $settings = @($RegSettings | Where-Object Name -eq 'HealthyProvidersRequiredForRegister')
        $settings.Count | Should -Be @($ExpectedPaths).Count
        foreach ($path in $ExpectedPaths) {
            $setting = @($settings | Where-Object Path -eq $path)
            $setting.Count | Should -Be 1
            $setting[0].PropertyType | Should -Be 'DWord'
            $setting[0].Value | Should -Be 1
        }
        ([regex]::Matches($source, "Name = 'HealthyProvidersRequiredForRegister'")).Count | Should -Be 2
    }

    It 'preserves the fatal error path and ASCII-only source' {
        $source | Should -Match '(?s)catch \{[^}]*Write-Log.*?-Category Error.*?exit 1'
        $source | Should -Match 'FSLogix Cloud Cache with more than one local Profile storage account requires one Object Specific Settings group per account\. Permission-based sharding cannot be used with Cloud Cache\.'
        $source | Should -Match '\$CloudCacheBool -and \$LocalProfileStorageAccountNamesArray\.Count -gt 1 -and \$OSSGroupsArray\.Count -eq 0'
        $source | Should -Not -Match '[^\x00-\x7F]'
    }
}

Describe 'OSS deployment and Portal boundaries' {
    It 'derives the Cloud Cache guard for <Entry> with two local accounts and no OSS groups' -TestCases @(
        @{ Entry = 'add-ons\sessionHosts\main' }
        @{ Entry = 'add-ons\sessionHostReplacer\main' }
    ) {
        param($Entry)
        $source = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.bicep") -Raw
        $source | Should -Match 'validateCloudCacheSharding\('
        $source | Should -Match 'fslogixOSSGroups'
        $source | Should -Match 'length\(fslogixLocalProfileStorageAccountResourceIds\)'
    }

    It 'does not rely on fslogixShardOptions for add-on Cloud Cache derivation' -TestCases @(
        @{ Entry = 'add-ons\sessionHosts\main' }
        @{ Entry = 'add-ons\sessionHostReplacer\main' }
    ) {
        param($Entry)
        $source = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.bicep") -Raw
        $source | Should -Match 'cloudCacheShardingIsValid'
        $source | Should -Match 'fslogixLocalProfileStorageAccountResourceIds'
        $source | Should -Match 'fslogixOSSGroups'
        $source | Should -Not -Match 'validateCloudCacheSharding\([^\n]*fslogixShardOptions[^\n]*\)'
    }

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
        @{ Source = 'add-ons\sessionHosts\main.bicep'; Consumer = 'fslogixConfigureSessionHosts: objectSpecificSettingsAreValid && cloudCacheShardingIsValid && fslogixConfigureSessionHosts' }
        @{ Source = 'add-ons\sessionHostReplacer\main.bicep'; Consumer = 'var fslogixParameters = objectSpecificSettingsAreValid && cloudCacheShardingIsValid && fslogixConfigureSessionHosts' }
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
        $steps = @{ profiles = @{ configureSessionHosts = $true; storage = @{ containerType = 'ProfileContainer' } } }
        $domainOptions = @(Invoke-CuiExpression -Expression $domain.constraints.allowedValues -Steps $steps -PortalLambdaScope)
        $entraOptions = @(Invoke-CuiExpression -Expression $entra.constraints.allowedValues -Steps $steps -PortalLambdaScope)
        $domain.visible | Should -Match 'DomainServices'
        $domainOptions.value | Should -Be @('None', 'ShardPerms', 'ShardOSS')
        $entra.visible | Should -Match 'EntraID'
        $entraOptions.value | Should -Be @('None', 'ShardPerms')
        foreach ($control in @($domain, $entra)) {
            $control.type | Should -Be 'Microsoft.Common.DropDown'
            $control.multiLine | Should -BeTrue
            $control.defaultValue | Should -Be 'No Sharding'
        }
        $domainOptions.description | Should -Not -Contain $null
        $domainOptions.description | Should -Not -Contain ''
        $entraOptions.description | Should -Not -Contain $null
        $entraOptions.description | Should -Not -Contain ''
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
        $branches = [regex]::Matches($sharding.constraints.allowedValues, "parse\('([^']+)'\)")
        $domainOptions = $branches[0].Groups[1].Value | ConvertFrom-Json
        $entraOptions = $branches[1].Groups[1].Value | ConvertFrom-Json
        $domainOptions.value | Should -Be @('None', 'ShardPerms', 'ShardOSS')
        $entraOptions.value | Should -Be @('None', 'ShardPerms')
        $domainOptions.description | Should -Not -Contain ''
        $entraOptions.description | Should -Not -Contain ''
        $controls.name | Should -Not -Contain 'shardHeader'
        $controls.name | Should -Not -Contain 'shardingInfoBox1'
        $controls.name | Should -Not -Contain 'objectSpecificSettingsIdentity'
    }
}
