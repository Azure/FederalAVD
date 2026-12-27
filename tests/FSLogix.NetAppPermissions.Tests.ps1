BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $scriptPath = Join-Path $repoRoot 'deployments\shared\scripts\Set-NtfsPermissionsNetApp.ps1'
    $forms = @{}
    foreach ($entry in @('hostpools', 'automatedHostPools', 'add-ons\fslogixStorage')) {
        $forms[$entry] = Get-Content (Join-Path $repoRoot "deployments\$entry\uiFormDefinition.json") -Raw |
            ConvertFrom-Json
    }
    $groups = @(@{ id = '11111111-1111-1111-1111-111111111111'; name = 'Domain Users' })

    function Get-Section($Form, $Step, $Section) {
        $stepObject = $Form.view.properties.steps | Where-Object name -eq $Step
        if ($Section) { return ($stepObject.elements | Where-Object name -eq $Section).elements }
        return $stepObject.elements
    }

    function New-NetAppFormState {
        @{
            hosts = @{ identity = @{ machineIdentity = 'ActiveDirectoryDomainServices' } }
            identity = @{ machineIdentity = 'ActiveDirectoryDomainServices'; identitySolution = 'ActiveDirectoryDomainServices' }
            userProfiles = @{
                configureSessionHosts = $true; deployStorage = $true; storageService = 'AzureNetAppFiles'
                userIdentity = 'ActiveDirectoryDomainServices'
                azureNetAppFiles = @{ restrictUserAccess = $true; userGroupPickerBlade = @{ transformed = @{ groups = $groups } } }
                azureFiles = @{ restrictUserAccess = $false; shardingOption = 'ShardPerms'; userGroupPickerBlade = @{ transformed = @{ groups = $groups } } }
            }
            profiles = @{
                configureSessionHosts = $true; deployStorage = $true
                storage = @{ service = 'AzureNetAppFiles'; shardOptions = 'ShardPerms'; shardOptionsEntra = 'None' }
                access = @{ restrictUserAccess = $false; netAppRestrictUserAccess = $true; userGroupPickerBlade = @{ transformed = @{ groups = $groups } } }
            }
            storage = @{
                storageService = 'AzureNetAppFiles'; shardOptions = 'ShardPerms'; shardOptionsCloudOnly = 'None'
                restrictUserAccess = $false; netAppRestrictUserAccess = $true
                userGroupPickerBlade = @{ transformed = @{ groups = $groups } }
            }
        }
    }
}

Describe 'NetApp group restriction form contract' {
    It 'shows the NetApp session host heading only with local or remote volume controls' -TestCases @(
        @{ Configure = $false; Deploy = $false; CloudCache = $false; Expected = $false }
        @{ Configure = $false; Deploy = $false; CloudCache = $true; Expected = $false }
        @{ Configure = $false; Deploy = $true; CloudCache = $false; Expected = $false }
        @{ Configure = $false; Deploy = $true; CloudCache = $true; Expected = $false }
        @{ Configure = $true; Deploy = $false; CloudCache = $false; Expected = $true }
        @{ Configure = $true; Deploy = $false; CloudCache = $true; Expected = $true }
        @{ Configure = $true; Deploy = $true; CloudCache = $false; Expected = $false }
        @{ Configure = $true; Deploy = $true; CloudCache = $true; Expected = $true }
    ) {
        param($Configure, $Deploy, $CloudCache, $Expected)
        $controls = Get-Section $forms.hostpools 'userProfiles' 'azureNetAppFiles'
        $heading = $controls | Where-Object name -eq 'configureSessionHostsHeader'
        $local = $controls | Where-Object name -eq 'localVolumesHeader'
        $remote = $controls | Where-Object name -eq 'remoteVolumeHeader'
        $state = New-NetAppFormState
        $state.userProfiles.configureSessionHosts = $Configure
        $state.userProfiles.deployStorage = $Deploy
        $state.userProfiles.fslogixContainerType = if ($CloudCache) { 'ProfileContainer-CloudCache' } else { 'ProfileContainer' }
        $visible = Invoke-CuiExpression $heading.visible $state
        $visible | Should -Be $Expected
        $visible | Should -Be ((Invoke-CuiExpression $local.visible $state) -or (Invoke-CuiExpression $remote.visible $state))
    }

    It 'defaults to restricted access and exports groups only for the active choice in <Entry>' -TestCases @(
        @{ Entry = 'hostpools'; Step = 'userProfiles'; Section = 'azureNetAppFiles'; Check = 'restrictUserAccess' }
        @{ Entry = 'automatedHostPools'; Step = 'profiles'; Section = 'access'; Check = 'netAppRestrictUserAccess' }
        @{ Entry = 'add-ons\fslogixStorage'; Step = 'storage'; Section = ''; Check = 'netAppRestrictUserAccess' }
    ) {
        param($Entry, $Step, $Section, $Check)
        $form = $forms[$Entry]
        $controls = Get-Section $form $Step $Section
        $checkbox = $controls | Where-Object name -eq $Check
        $selector = $controls | Where-Object name -eq 'userGroupSelector'
        $picker = $controls | Where-Object name -eq 'userGroupPickerBlade'
        $state = New-NetAppFormState
        $values = switch ($Entry) {
            'hostpools' { $state.userProfiles.azureNetAppFiles }
            'automatedHostPools' { $state.profiles.access }
            default { $state.storage }
        }
        $checkbox.type | Should -Be 'Microsoft.Common.DropDown'
        $checkbox.defaultValue | Should -Be 'Restrict to selected groups'
        @($checkbox.constraints.allowedValues.value) | Should -Be @($true, $false)
        $selector.constraints.required | Should -BeTrue
        (Invoke-CuiExpression $selector.visible $state) | Should -BeTrue
        $query = $picker.bladeReference.parameters.queries
        if ($query -is [string]) { $query = Invoke-CuiExpression $query $state }
        $query | Should -Be 4194304
        $output = $form.view.outputs.parameters.fslogixUserGroups
        (Invoke-CuiExpression $output $state).Count | Should -Be 1
        $values.userGroupPickerBlade.transformed.groups = @()
        (Invoke-CuiExpression $selector.visible $state) | Should -BeTrue
        (Invoke-CuiExpression $output $state).Count | Should -Be 0
        $values.userGroupPickerBlade.transformed.groups = $groups
        $values[$Check] = $false
        (Invoke-CuiExpression $selector.visible $state) | Should -BeFalse
        (Invoke-CuiExpression $output $state).Count | Should -Be 0
        $values[$Check] = $true
        (Invoke-CuiExpression $output $state).Count | Should -Be 1
        if ($Entry -eq 'hostpools') { $state.userProfiles.deployStorage = $false }
        if ($Entry -eq 'automatedHostPools') { $state.profiles.deployStorage = $false }
        if ($Entry -ne 'add-ons\fslogixStorage') {
            (Invoke-CuiExpression $selector.visible $state) | Should -BeFalse
            (Invoke-CuiExpression $output $state).Count | Should -Be 0
        }
    }

    It 'keeps Azure Files selection separate after a storage service switch in <Entry>' -TestCases @(
        @{ Entry = 'automatedHostPools'; Step = 'profiles'; Section = 'access' }
        @{ Entry = 'add-ons\fslogixStorage'; Step = 'storage'; Section = '' }
    ) {
        param($Entry, $Step, $Section)
        $form = $forms[$Entry]
        $controls = Get-Section $form $Step $Section
        $azureChoice = $controls | Where-Object name -eq 'restrictUserAccess'
        $netAppChoice = $controls | Where-Object name -eq 'netAppRestrictUserAccess'
        $state = New-NetAppFormState
        $azureChoice.defaultValue | Should -BeFalse
        $netAppChoice.defaultValue | Should -Be 'Restrict to selected groups'
        (Invoke-CuiExpression $netAppChoice.visible $state) | Should -BeTrue
        (Invoke-CuiExpression $azureChoice.visible $state) | Should -BeFalse
        if ($Entry -eq 'automatedHostPools') {
            $state.profiles.storage.service = 'AzureFiles'
            $state.profiles.storage.shardOptions = 'None'
        } else {
            $state.storage.storageService = 'AzureFiles'
            $state.storage.shardOptions = 'None'
        }
        (Invoke-CuiExpression $netAppChoice.visible $state) | Should -BeFalse
        (Invoke-CuiExpression $azureChoice.visible $state) | Should -BeTrue
        (Invoke-CuiExpression $form.view.outputs.parameters.fslogixUserGroups $state).Count | Should -Be 0
    }

    It 'uses the domain picker for optional NetApp administrators in <Entry>' -TestCases @(
        @{ Entry = 'hostpools'; Step = 'userProfiles'; Section = 'shareManagement'; Picker = 'groupPickerBlade' }
        @{ Entry = 'automatedHostPools'; Step = 'profiles'; Section = 'access'; Picker = 'adminGroupPickerBlade' }
        @{ Entry = 'add-ons\fslogixStorage'; Step = 'storage'; Section = ''; Picker = 'adminGroupPickerBlade' }
    ) {
        param($Entry, $Step, $Section, $Picker)
        $controls = Get-Section $forms[$Entry] $Step $Section
        $picker = $controls | Where-Object name -eq $Picker
        $state = New-NetAppFormState
        (Invoke-CuiExpression $picker.bladeReference.parameters.queries $state) | Should -Be 4194304
        switch ($Entry) {
            'hostpools' { $state.userProfiles.storageService = 'AzureFiles' }
            'automatedHostPools' { $state.profiles.storage.service = 'AzureFiles' }
            default { $state.storage.storageService = 'AzureFiles' }
        }
        (Invoke-CuiExpression $picker.bladeReference.parameters.queries $state) | Should -Be 32
    }
}

Describe 'NetApp permission script real ACL construction' {
    BeforeEach {
        $global:FederalAvdNetAppTestAcls = [System.Collections.Generic.List[object]]::new()
        Mock New-PSDrive {}
        Mock Remove-PSDrive {}
        Mock Start-Sleep {}
        Mock Get-Acl { [System.Security.AccessControl.DirectorySecurity]::new() }
        Mock Set-Acl {
            param($Path, [Parameter(ValueFromPipeline = $true)]$AclObject)
            $global:FederalAvdNetAppTestAcls.Add($AclObject)
        }
    }

    AfterEach {
        Remove-Variable -Name FederalAvdNetAppTestAcls -Scope Global
    }

    It 'applies the <Mode> ACL to profile and office volumes' -TestCases @(
        @{ Mode = 'standard'; UserNames = '[]'; ExpectedSid = 'S-1-5-11'; AbsentSid = 'S-1-5-32-545' }
        @{ Mode = 'selected'; UserNames = '["BUILTIN\\Users"]'; ExpectedSid = 'S-1-5-32-545'; AbsentSid = 'S-1-5-11' }
    ) {
        param($Mode, $UserNames, $ExpectedSid, $AbsentSid)
        & $scriptPath -ContainerType 'ProfileOfficeContainer' -NetAppServers '["profile.example","office.example"]' `
            -DomainJoinUserPrincipalName 'fixture@example.test' -DomainJoinUserPwd 'fixture-password' `
            -AdminGroupNames '["BUILTIN\\Administrators"]' -UserGroupNames $UserNames
        $global:FederalAvdNetAppTestAcls.Count | Should -Be 2
        foreach ($acl in $global:FederalAvdNetAppTestAcls) {
            $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
            $rules.IdentityReference.Value | Should -Contain $ExpectedSid
            $rules.IdentityReference.Value | Should -Not -Contain $AbsentSid
            $rules.IdentityReference.Value | Should -Contain 'S-1-3-0'
            $rules.IdentityReference.Value | Should -Contain 'S-1-5-32-544'
            $userRule = $rules | Where-Object { $_.IdentityReference.Value -eq $ExpectedSid }
            $userRule.FileSystemRights.ToString() | Should -Match 'Modify'
            $userRule.InheritanceFlags.ToString() | Should -Be 'None'
            $creatorRule = $rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-3-0' }
            $creatorRule.PropagationFlags.ToString() | Should -Be 'InheritOnly'
            $creatorRule.InheritanceFlags.ToString() | Should -Match 'ContainerInherit'
            $creatorRule.InheritanceFlags.ToString() | Should -Match 'ObjectInherit'
            ($rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-32-544' }).FileSystemRights.ToString() | Should -Match 'FullControl'
        }
        Should -Invoke Set-Acl -Times 2 -Exactly
    }

    It 'applies only the profile ACL for a profile-only container' {
        & $scriptPath -ContainerType 'ProfileContainer' -NetAppServers '["profile.example","office.example"]' `
            -DomainJoinUserPrincipalName 'fixture@example.test' -DomainJoinUserPwd 'fixture-password' `
            -AdminGroupNames '[]' -UserGroupNames '[]'
        $global:FederalAvdNetAppTestAcls.Count | Should -Be 1
        Should -Invoke Set-Acl -Times 1 -Exactly
    }

    It 'stops when profile ACL application fails' {
        Mock Set-Acl { throw 'ACL failure' }
        { & $scriptPath -ContainerType 'ProfileOfficeContainer' -NetAppServers '["profile.example","office.example"]' `
            -DomainJoinUserPrincipalName 'fixture@example.test' -DomainJoinUserPwd 'fixture-password' `
            -AdminGroupNames '[]' -UserGroupNames '[]' } | Should -Throw '*ACL failure*'
        Should -Invoke Set-Acl -Times 1 -Exactly
    }
}
