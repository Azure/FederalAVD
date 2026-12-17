BeforeAll {
    $tool = Join-Path (Split-Path $PSScriptRoot -Parent) 'tools\Reset-FSLogixProfileAcl.ps1'
    $ast = [Management.Automation.Language.Parser]::ParseFile($tool, [ref]$null, [ref]$null)
    foreach ($definition in $ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst]
    }, $false)) {
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    function Get-AzContext { [CmdletBinding()]param() }
    function Get-AzEnvironment { [CmdletBinding()]param($Name) }
    function Get-AzAccessToken { [CmdletBinding()]param($ResourceUrl, $TenantId, $DefaultProfile) }

    $tenant = '11111111-2222-3333-4444-555555555555'
    $cloudSid = 'S-1-12-1-1-2-3-4'
    $objectId = '00000001-0002-0000-0300-000004000000'
    $userSid = 'S-1-5-21-1-2-3-1001'
    $adminSid = 'S-1-5-21-1-2-3-2001'
    $groupSid = 'S-1-5-21-1-2-3-2002'
    $share = '\\test.file.core.windows.net\profiles'
    $connection = [pscustomobject]@{
        Endpoint = 'https://graph.microsoft.us'
        Context = [pscustomobject]@{
            Tenant = @{ Id = $tenant }
            Environment = @{ Name = 'AzureUSGovernment' }
        }
    }

    function New-TestProfileItem {
        param($Path, $Name, $Directory = $true, $Attributes = [IO.FileAttributes]::Directory)
        [pscustomobject]@{
            FullName = $Path
            Name = $Name
            PSIsContainer = $Directory
            Attributes = $Attributes
            PSProvider = @{ Name = 'FileSystem' }
        }
    }
}

Describe 'FSLogix share path resolution' {
    It 'normalizes UNC share roots without looking up a drive' {
        Mock Get-PSDrive { throw 'Unexpected drive lookup' }
        Resolve-FSLogixSharePath -Path "$share\" | Should -Be $share
        Resolve-FSLogixSharePath -Path $share | Should -Be $share
        Should -Invoke Get-PSDrive -Times 0
    }

    It 'resolves a persistent mapped drive through its UNC display root' {
        Mock Get-PSDrive { [pscustomobject]@{ Root = 'Z:\'; DisplayRoot = "$share\" } }
        Resolve-FSLogixSharePath -Path 'Z:\' | Should -Be $share
        Should -Invoke Get-PSDrive -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'Z' -and $PSProvider -eq 'FileSystem'
        }
    }

    It 'resolves a PowerShell drive rooted at a UNC share' {
        Mock Get-PSDrive { [pscustomobject]@{ Root = $share; DisplayRoot = $null } }
        Resolve-FSLogixSharePath -Path 'Z:\' | Should -Be $share
    }

    It 'rejects local drives and mappings to share subdirectories' {
        foreach ($target in @('C:\', 'C:\local', "$share\subdirectory")) {
            Mock Get-PSDrive { [pscustomobject]@{ Root = 'Z:\'; DisplayRoot = $target } }
            { Resolve-FSLogixSharePath -Path 'Z:\' } | Should -Throw '*share root*'
        }
    }

    It 'rejects relative paths and subdirectories without resolving them' {
        foreach ($path in @('Z:', 'Z:\subdirectory', "$share\subdirectory", '.')) {
            { Resolve-FSLogixSharePath -Path $path } | Should -Throw '*share root*'
        }
    }

    It 'surfaces an unavailable drive rather than attempting a different path' {
        Mock Get-PSDrive { throw 'Drive is unavailable in this session' }
        { Resolve-FSLogixSharePath -Path 'Z:\' } | Should -Throw '*Drive is unavailable*'
    }
}

Describe 'FSLogix cloud SID identity resolution' {
    BeforeEach {
        Mock Get-AzAccessToken {
            [pscustomobject]@{ TenantId = $tenant; Token = (ConvertTo-SecureString 'test-token' -AsPlainText -Force) }
        }
        $script:graphUser = [pscustomobject]@{
            Id = $objectId
            UserPrincipalName = 'user@example.test'
            OnPremisesSecurityIdentifier = $userSid
            OnPremisesSyncEnabled = $true
        }
        Mock Invoke-RestMethod { $script:graphUser }
        Mock Get-ChildItem {
            New-TestProfileItem -Path "$share\user_$cloudSid" -Name "user_$cloudSid"
        }
    }

    It 'converts the four unsigned cloud SID components to the exact object GUID' {
        ConvertFrom-FSLogixCloudSid $cloudSid | Should -Be $objectId
        ConvertFrom-FSLogixCloudSid 'S-1-12-1-4294967295-4294967295-4294967295-4294967295' |
            Should -Be 'ffffffff-ffff-ffff-ffff-ffffffffffff'
    }

    It 'rejects malformed, non-cloud and overflowing SIDs' {
        foreach ($sid in @('S-1-5-21-1-2-3-4', 'S-1-12-1-1-2-3', 'S-1-12-1-4294967296-2-3-4')) {
            { ConvertFrom-FSLogixCloudSid $sid } | Should -Throw
        }
    }

    It 'looks up the exact object rather than matching the username' {
        $plan = @(Get-FSLogixProfilePlan -Root $share -GraphConnection $connection)
        $plan.Count | Should -Be 1
        $plan[0].OnPremisesSid | Should -Be $userSid
        $plan[0].CloudSid | Should -Be $cloudSid
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq "https://graph.microsoft.us/v1.0/users/${objectId}?`$select=id,userPrincipalName,onPremisesSecurityIdentifier,onPremisesSyncEnabled" -and
            $Method -eq 'Get' -and $MaximumRedirection -eq 0 -and $Headers.Authorization -eq 'Bearer test-token'
        }
        Should -Invoke Get-AzAccessToken -Times 1 -Exactly -ParameterFilter {
            $ResourceUrl -eq 'https://graph.microsoft.us/' -and $TenantId -eq $tenant -and
            $DefaultProfile.Tenant.Id -eq $tenant
        }
    }

    It 'preserves usernames containing underscores and caches repeated identities' {
        Mock Get-ChildItem {
            New-TestProfileItem -Path "$share\first_name_$cloudSid" -Name "first_name_$cloudSid"
            New-TestProfileItem -Path "$share\other_$cloudSid" -Name "other_$cloudSid"
        }
        $plan = @(Get-FSLogixProfilePlan -Root $share -GraphConnection $connection)
        $plan.Count | Should -Be 2
        $plan[0].FolderName | Should -Be "first_name_$cloudSid"
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
    }

    It 'rejects missing or invalid on-premises SIDs, wrong objects and unsynchronized users' {
        foreach ($sid in @($null, '', $cloudSid, 'S-1-5-21-4294967296-2-3-4')) {
            $script:graphUser.OnPremisesSecurityIdentifier = $sid
            { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw
        }
        $script:graphUser.OnPremisesSecurityIdentifier = $userSid
        $script:graphUser.OnPremisesSyncEnabled = $false
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*currently synchronized*'
        $script:graphUser.OnPremisesSyncEnabled = $true
        $script:graphUser.Id = $tenant
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*currently synchronized*'
    }

    It 'surfaces Graph authorization and missing-user errors' {
        Mock Invoke-RestMethod { throw 'Graph denied or user not found' }
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*Graph denied*'
    }

    It 'rejects root files, unrelated folders, reparse points and empty shares' {
        Mock Get-ChildItem { New-TestProfileItem "$share\file.txt" 'file.txt' $false }
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*Unexpected share-root item*'
        Mock Get-ChildItem { New-TestProfileItem "$share\other" 'other' }
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*Unexpected share-root item*'
        Mock Get-ChildItem {
            New-TestProfileItem "$share\user_$cloudSid" "user_$cloudSid" $true ([IO.FileAttributes]::ReparsePoint)
        }
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*Unexpected share-root item*'
        Mock Get-ChildItem {}
        { Get-FSLogixProfilePlan -Root $share -GraphConnection $connection } | Should -Throw '*empty*'
    }
}

Describe 'FSLogix direct Graph authentication' {
    BeforeEach {
        Mock Get-AzAccessToken {
            [pscustomobject]@{ TenantId = $tenant; Token = (ConvertTo-SecureString 'test-token' -AsPlainText -Force) }
        }
        Mock Get-AzContext { $connection.Context }
        Mock Get-AzEnvironment {
            [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.us/' } }
        }
        Mock Invoke-RestMethod { [pscustomobject]@{ id = $objectId } }
    }

    It 'uses the active Az environment Microsoft Graph origin, not legacy Azure AD Graph' {
        $result = Get-FSLogixGraphConnection -ExpectedTenantId $tenant
        $result.Endpoint | Should -Be 'https://graph.microsoft.us'
        Should -Invoke Get-AzEnvironment -Times 1 -Exactly -ParameterFilter { $Name -eq 'AzureUSGovernment' }
    }

    It 'uses an explicit endpoint for both the token audience and REST request without fallback' {
        $result = Get-FSLogixGraphConnection -ExpectedTenantId $tenant -Endpoint 'https://dod-graph.microsoft.us/'
        $null = Get-FSLogixGraphUser -Connection $result -ObjectId $objectId
        Should -Invoke Get-AzEnvironment -Times 0
        Should -Invoke Get-AzAccessToken -Times 1 -Exactly -ParameterFilter {
            $ResourceUrl -eq 'https://dod-graph.microsoft.us/'
        }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            [string]$Uri -like 'https://dod-graph.microsoft.us/v1.0/users/*'
        }
    }

    It 'rejects missing endpoint metadata rather than defaulting to public Graph' {
        Mock Get-AzEnvironment { [pscustomobject]@{ ExtendedProperties = @{} } }
        { Get-FSLogixGraphConnection -ExpectedTenantId $tenant } | Should -Throw '*Graph HTTPS origin*'
        Should -Invoke Get-AzAccessToken -Times 0
    }

    It 'rejects insecure, credential-bearing and non-origin endpoints' {
        foreach ($endpoint in @(
            'http://graph.microsoft.us', 'https://user@graph.microsoft.us',
            'https://graph.microsoft.us/v1.0', 'https://graph.microsoft.us/?query=1',
            'https://graph.microsoft.us/#fragment'
        )) {
            { Get-FSLogixGraphConnection -ExpectedTenantId $tenant -Endpoint $endpoint } |
                Should -Throw '*Graph HTTPS origin*'
        }
        Should -Invoke Get-AzAccessToken -Times 0
    }

    It 'requires an existing Az login' {
        Mock Get-AzContext { $null }
        { Get-FSLogixGraphConnection -ExpectedTenantId $tenant } | Should -Throw '*Connect-AzAccount*'
        Should -Invoke Get-AzAccessToken -Times 0
    }

    It 'accepts legacy plaintext Az tokens as well as current secure tokens' {
        Mock Get-AzAccessToken { [pscustomobject]@{ TenantId = $tenant; Token = 'legacy-test-token' } }
        $null = Get-FSLogixGraphUser -Connection $connection -ObjectId $objectId
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Headers.Authorization -eq 'Bearer legacy-test-token'
        }
    }

    It 'rejects missing tokens or unexpected token tenants before sending REST requests' {
        Mock Get-AzAccessToken { [pscustomobject]@{ TenantId = $tenant; Token = '' } }
        { Get-FSLogixGraphUser -Connection $connection -ObjectId $objectId } | Should -Throw '*No Microsoft Graph access token*'
        Mock Get-AzAccessToken { [pscustomobject]@{ TenantId = $objectId; Token = 'wrong-tenant' } }
        { Get-FSLogixGraphUser -Connection $connection -ObjectId $objectId } | Should -Throw '*expected tenant*'
        Should -Invoke Invoke-RestMethod -Times 0
    }

    It 'surfaces token acquisition failures without attempting REST requests' {
        Mock Get-AzAccessToken { throw 'Token acquisition denied' }
        { Get-FSLogixGraphUser -Connection $connection -ObjectId $objectId } | Should -Throw '*Token acquisition denied*'
        Should -Invoke Invoke-RestMethod -Times 0
    }

    It 'contains no Graph SDK command dependency' {
        $commands = @($ast.FindAll({
            param($node)
            $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -match '-Mg'
        }, $true))
        $commands.Count | Should -Be 0
    }
}

Describe 'FSLogix repair preflight and write gates' {
    BeforeEach {
        Mock Get-AzAccessToken {
            [pscustomobject]@{ TenantId = $tenant; Token = (ConvertTo-SecureString 'test-token' -AsPlainText -Force) }
        }
        Mock Get-AzContext { $connection.Context }
        Mock Get-AzEnvironment {
            [pscustomobject]@{ ExtendedProperties = @{ MicrosoftGraphUrl = 'https://graph.microsoft.us/' } }
        }
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                Id = $objectId
                UserPrincipalName = 'user@example.test'
                OnPremisesSecurityIdentifier = $userSid
                OnPremisesSyncEnabled = $true
            }
        }
        Mock Get-Item {
            if ($LiteralPath -eq $share) {
                New-TestProfileItem $share 'profiles'
            }
            else {
                New-TestProfileItem "$share\user_$cloudSid" "user_$cloudSid"
            }
        }
        Mock Get-ChildItem {
            if ($LiteralPath -eq $share) {
                New-TestProfileItem "$share\user_$cloudSid" "user_$cloudSid"
            }
        }
        Mock Get-Acl { throw 'Unexpected ACL access' }
        $arguments = @{
            SharePath = $share
            TenantId = $tenant
            AdministratorGroupSid = $adminSid
            ProfileUsersGroupSid = $groupSid
            WarningAction = 'SilentlyContinue'
        }
    }

    It 'previews by default without reading or writing ACLs' {
        $result = @(& $tool @arguments)
        $result.Count | Should -Be 1
        $result[0].OnPremisesSid | Should -Be $userSid
        Should -Invoke Get-Acl -Times 0
    }

    It 'supports Apply WhatIf without attempting ACL changes' {
        { & $tool @arguments -Apply -WhatIf } | Should -Not -Throw
        Should -Invoke Get-Acl -Times 0
    }

    It 'defaults only profile access to Authenticated Users without an administrator grant' {
        $arguments.Remove('AdministratorGroupSid')
        $arguments.Remove('ProfileUsersGroupSid')
        $result = @(& $tool @arguments)
        $result.Count | Should -Be 1
        $defaults = & ([scriptblock]::Create(
            'param(' + (($ast.ParamBlock.Parameters |
                Where-Object { $_.Name.VariablePath.UserPath -in @('AdministratorGroupSid', 'ProfileUsersGroupSid') } |
                ForEach-Object { $_.Extent.Text }) -join ',') +
            '); @{ Administrator = $AdministratorGroupSid; Users = $ProfileUsersGroupSid }'
        ))
        $defaults.Administrator | Should -BeNullOrEmpty
        $defaults.Users | Should -Be @('S-1-5-11')
        Should -Invoke Get-Acl -Times 0
    }

    It 'accepts an AD administrator group and mixed Authenticated Users and AD user groups' {
        $arguments.ProfileUsersGroupSid = @('S-1-5-11', $groupSid)
        { & $tool @arguments } | Should -Not -Throw
    }

    It 'rejects built-in Administrators before Graph lookups or ACL changes' {
        $arguments.AdministratorGroupSid = 'S-1-5-32-544'
        { & $tool @arguments -Apply -Confirm:$false } | Should -Throw
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Get-Acl -Times 0
    }

    It 'previews a mapped drive using the normalized UNC path' {
        Mock Get-PSDrive { [pscustomobject]@{ Root = 'Z:\'; DisplayRoot = $share } }
        $arguments.SharePath = 'Z:\'
        $result = @(& $tool @arguments)
        $result.Count | Should -Be 1
        $result[0].Path | Should -Be "$share\user_$cloudSid"
        Should -Invoke Get-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq $share }
        Should -Invoke Get-Acl -Times 0
    }

    It 'rejects out-of-range group SID components before Graph lookups' {
        $arguments.ProfileUsersGroupSid = 'S-1-5-21-4294967296-2-3-4'
        { & $tool @arguments } | Should -Throw '*out-of-range group SID*'
        Should -Invoke Invoke-RestMethod -Times 0
    }

    It 'rejects an Az connection to a different tenant before any user lookup' {
        Mock Get-AzContext { [pscustomobject]@{ Tenant = @{ Id = $objectId }; Environment = @{ Name = 'AzureCloud' } } }
        { & $tool @arguments -Apply -Confirm:$false } | Should -Throw '*specified TenantId*'
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Get-Acl -Times 0
    }

    It 'rejects subdirectory paths at parameter binding' {
        foreach ($path in @("$share\subdirectory", 'Z:\subdirectory', 'Z:')) {
            $arguments.SharePath = $path
            { & $tool @arguments } | Should -Throw
        }
    }

    It 'rejects overlapping administrator and profile-user groups' {
        $arguments.ProfileUsersGroupSid = $adminSid
        { & $tool @arguments } | Should -Throw '*separate*groups*'
        Should -Invoke Invoke-RestMethod -Times 0
    }

    It 'completes identity preflight before an Apply can change ACLs' {
        Mock Invoke-RestMethod { throw 'Unresolved identity' }
        { & $tool @arguments -Apply -Confirm:$false } | Should -Throw '*Unresolved identity*'
        Should -Invoke Get-Acl -Times 0
    }
}

Describe 'FSLogix ACL construction and inheritance' {
    It 'builds exactly the recommended root DACL and deduplicates user groups' {
        $security = New-FSLogixRootSecurity -AdminSid $adminSid -UsersSid @($groupSid, $groupSid)
        $rules = @($security.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
        $rules.Count | Should -Be 3
        $security.AreAccessRulesProtected | Should -BeTrue
        $security.GetOwner([Security.Principal.SecurityIdentifier]).Value | Should -Be $adminSid
        $creator = $rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-3-0' }
        $creator.PropagationFlags.ToString() | Should -Be 'InheritOnly'
        $creator.InheritanceFlags.ToString() | Should -Be 'ContainerInherit, ObjectInherit'
        $users = $rules | Where-Object { $_.IdentityReference.Value -eq $groupSid }
        $users.InheritanceFlags.ToString() | Should -Be 'None'
        $users.FileSystemRights.ToString() | Should -Be 'Modify, Synchronize'
        $admin = $rules | Where-Object { $_.IdentityReference.Value -eq $adminSid }
        $admin.FileSystemRights.ToString() | Should -Be 'FullControl'
    }

    It 'omits administrator access and root ownership changes when no administrator SID is supplied' {
        $security = New-FSLogixRootSecurity -UsersSid 'S-1-5-11'
        $rules = @($security.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
        $rules.Count | Should -Be 2
        $security.GetOwner([Security.Principal.SecurityIdentifier]) | Should -BeNullOrEmpty
        $rules.IdentityReference.Value | Should -Not -Contain 'S-1-5-32-544'
        @($rules | Where-Object FileSystemRights -eq FullControl).Count | Should -Be 0
        $users = $rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-11' }
        $users.FileSystemRights.ToString() | Should -Be 'Modify, Synchronize'
        $users.InheritanceFlags.ToString() | Should -Be 'None'
    }

    It 'preserves the root owner and verifies inherited user access without an administrator grant on real NTFS' {
        $root = Join-Path $TestDrive 'no-administrator'
        $profile = Join-Path $root 'profile'
        $null = New-Item -ItemType Directory -Path $profile -Force
        $file = Join-Path $profile 'profile.vhdx'
        [IO.File]::WriteAllText($file, 'test')
        $owner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $originalOwner = (Get-Acl -LiteralPath $root).GetOwner([Security.Principal.SecurityIdentifier]).Value
        $inventory = @(
            [pscustomobject]@{ Path = $profile; OwnerSid = $owner }
            [pscustomobject]@{ Path = $file; OwnerSid = $owner }
        )
        Invoke-FSLogixAclReset -Root $root -Inventory $inventory -UsersSid $owner
        $security = Get-Acl -LiteralPath $root
        $security.GetOwner([Security.Principal.SecurityIdentifier]).Value | Should -Be $originalOwner
        $rules = @($security.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
        $rules.Count | Should -Be 2
        @($rules | Where-Object FileSystemRights -eq FullControl).Count | Should -Be 0
        foreach ($item in $inventory) {
            { Assert-FSLogixProfileSecurity -Item $item } | Should -Not -Throw
        }
        { Assert-FSLogixProfileSecurity -Item $inventory[0] -AdminSid $adminSid } |
            Should -Throw '*Missing inherited administrator Full Control*'
    }

    It 'inventories hidden files and bracketed names in parent-first order' {
        $root = Join-Path $TestDrive 'inventory'
        $profile = Join-Path $root 'profile'
        $nested = Join-Path $profile 'nested'
        $null = New-Item -ItemType Directory -Path $nested -Force
        $file = Join-Path $nested '[profile].vhdx'
        [IO.File]::WriteAllText($file, 'test')
        (Get-Item -LiteralPath $file).Attributes = [IO.FileAttributes]::Hidden
        $plan = @([pscustomobject]@{ Path = $profile; OnPremisesSid = $userSid })
        $inventory = @(Get-FSLogixProfileInventory -Plan $plan)
        $inventory.Path | Should -Be @($profile, $nested, $file)
        $inventory.OwnerSid | Should -Be @($userSid, $userSid, $userSid)
    }

    It 'rejects nested reparse points before permitting a reset' {
        Mock Get-Item {
            New-TestProfileItem '\\test\profiles\link' 'link' $true ([IO.FileAttributes]::ReparsePoint)
        }
        $plan = @([pscustomobject]@{ Path = '\\test\profiles\link'; OnPremisesSid = $userSid })
        { Get-FSLogixProfileInventory -Plan $plan } | Should -Throw '*Reparse points*'
    }

    It 'regenerates owner-specific inherited Modify and removes old explicit access on real NTFS' {
        $root = Join-Path $TestDrive 'inheritance'
        $profile = Join-Path $root 'profile'
        $nested = Join-Path $profile 'nested'
        $null = New-Item -ItemType Directory -Path $nested -Force
        $file = Join-Path $nested '[profile].vhdx'
        [IO.File]::WriteAllText($file, 'test')
        $owner = [Security.Principal.WindowsIdentity]::GetCurrent().User
        $old = [Security.AccessControl.DirectorySecurity]::new()
        $old.SetOwner($owner)
        $old.SetAccessRuleProtection($true, $false)
        $old.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new('S-1-1-0'),
            'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
        ))
        [IO.FileSystemAclExtensions]::SetAccessControl([IO.DirectoryInfo]::new($profile), $old)
        foreach ($path in @($profile, $nested, $file)) {
            Invoke-FSLogixIcacls -Arguments @($path, '/setowner', "*$($owner.Value)", '/L')
        }
        $security = New-FSLogixRootSecurity -AdminSid $adminSid -UsersSid $owner.Value
        # The local test cannot assign arbitrary owners; keep its actual token owner.
        $security.SetOwner($owner)
        [IO.FileSystemAclExtensions]::SetAccessControl([IO.DirectoryInfo]::new($root), $security)
        foreach ($path in @($profile, $nested, $file)) {
            Invoke-FSLogixIcacls -Arguments @($path, '/reset', '/L')
            $item = [pscustomobject]@{ Path = $path; OwnerSid = $owner.Value }
            { Assert-FSLogixProfileSecurity -Item $item -AdminSid $adminSid } | Should -Not -Throw
        }
    }

    It 'sets all owners before replacing the root and resetting each item parent-first' {
        $root = Join-Path $TestDrive 'ordering'
        $null = New-Item -ItemType Directory -Path $root
        $owner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $script:operations = [Collections.Generic.List[string]]::new()
        Mock Invoke-FSLogixIcacls { $script:operations.Add(($Arguments -join '|')) }
        Mock Assert-FSLogixProfileSecurity {}
        $inventory = @(
            [pscustomobject]@{ Path = "$root\profile"; OwnerSid = $userSid }
            [pscustomobject]@{ Path = "$root\profile\file"; OwnerSid = $userSid }
        )
        Invoke-FSLogixAclReset -Root $root -Inventory $inventory -AdminSid $owner -UsersSid $groupSid
        $script:operations.ToArray() | Should -Be @(
            "$root\profile|/setowner|*$userSid|/L"
            "$root\profile\file|/setowner|*$userSid|/L"
            "$root\profile|/reset|/L"
            "$root\profile\file|/reset|/L"
        )
        Should -Invoke Assert-FSLogixProfileSecurity -Times 2 -Exactly
    }

    It 'surfaces native icacls failures rather than continuing successfully' {
        { Invoke-FSLogixIcacls -Arguments @((Join-Path $TestDrive 'missing'), '/reset') } |
            Should -Throw '*icacls failed*'
    }
}
