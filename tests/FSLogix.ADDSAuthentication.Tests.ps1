BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'deployments\shared\scripts\Configure-StorageAccountforADDS.ps1'
    function Get-WindowsFeature { param($Name) }
    function Install-WindowsFeature { param($Name) }
    function Get-ADDomainController { param([switch]$Discover, $DomainName, $Service, [switch]$Writable, [switch]$ForceDiscover) }
    function Get-ADDomain { param($Identity, $Server, $Credential) }
    function Get-ADComputer { [CmdletBinding()] param($Credential, $Server, $Filter) }
    function Remove-ADComputer { [CmdletBinding(SupportsShouldProcess)] param($Credential, $Server, $Identity) }
    function New-ADComputer { param($Credential, $Server, $Name, $Path, $ServicePrincipalNames, $AccountPassword, $Description, [switch]$PassThru) }
    function Set-ADComputer { param($Credential, $Server, $Identity, $KerberosEncryptionType) }
    function Set-ADAccountPassword { param($Credential, $Server, $Identity, [switch]$Reset, $NewPassword) }

    function Add-ADDSStage([string]$Stage) {
        $script:stages.Add($Stage)
        if ($Stage -eq $script:failureStage) { throw "Simulated failure at $Stage" }
    }

    function Invoke-ADDSConfiguration {
        . $scriptPath @script:arguments | Out-Null
    }
}

Describe 'FSLogix AD DS AES256 authentication lifecycle' {
    BeforeEach {
        $script:originalTls = [Net.ServicePointManager]::SecurityProtocol
        $script:arguments = @{
            DomainJoinUserPwd = 'fixture-password'
            DomainJoinUserPrincipalName = 'join@example.test'
            DomainName = 'example.test'
            HostPoolName = 'fixture-pool'
            KerberosEncryptionType = 'AES256'
            OuPath = ''
            ResourceManagerUri = 'https://management.usgovcloudapi.net/'
            StorageAccountPrefix = 'profile'
            StorageAccountResourceGroupName = 'storage-rg'
            StorageCount = '1'
            StorageIndex = '7'
            StorageSuffix = 'core.usgovcloudapi.net'
            SubscriptionId = 'fixture-subscription'
            UserAssignedIdentityClientId = 'fixture-identity'
        }
        $script:stages = [Collections.Generic.List[string]]::new()
        $script:createdComputers = [Collections.Generic.List[object]]::new()
        $script:storageUpdates = [Collections.Generic.List[object]]::new()
        $script:passwordUpdates = [Collections.Generic.List[object]]::new()
        $script:keyLookups = @{}
        $script:missingInitialKey = $false
        $script:existingComputer = $false
        $script:failureStage = ''
        Mock Get-WindowsFeature { @{ Installed = $true } }
        Mock Install-WindowsFeature {}
        Mock Get-ADDomainController { @{ HostName = @('dc.example.test') } }
        Mock Get-ADDomain {
            @{
                ComputersContainer = 'CN=Computers,DC=example,DC=test'
                ObjectGUID = @{ Guid = '11111111-2222-3333-4444-555555555555' }
                DNSRoot = 'example.test'
                DomainSID = @{ Value = 'S-1-5-21-1-2-3' }
                Forest = 'example.test'
                NetBIOSName = 'EXAMPLE'
            }
        }
        Mock Get-ADComputer {
            Add-ADDSStage "lookup:$script:currentAccount"
            if ($script:existingComputer) {
                @{ DistinguishedName = "CN=$script:currentAccount,CN=Computers,DC=example,DC=test" }
            }
        }
        Mock Remove-ADComputer {
            param($Identity)
            Add-ADDSStage "remove:$($Identity.Split(',')[0].Substring(3))"
        }
        Mock New-ADComputer {
            param($Name, $Path, $ServicePrincipalNames, $AccountPassword, $Description)
            Add-ADDSStage "create:$Name"
            $script:createdComputers.Add([pscustomobject]@{
                Name = $Name; Path = $Path; Spn = $ServicePrincipalNames; Description = $Description
                Password = [Net.NetworkCredential]::new('', $AccountPassword).Password
            })
            @{
                DistinguishedName = "CN=$Name,$Path"
                SID = @{ Value = 'S-1-5-21-1-2-3-1001' }
                SamAccountName = "$Name`$"
            }
        }
        Mock Set-ADComputer {
            param($Identity)
            Add-ADDSStage "aes:$($Identity.Split(',')[0].Substring(3))"
        }
        Mock Set-ADAccountPassword {
            param($Identity, $NewPassword)
            Add-ADDSStage "password:$($Identity.Split(',')[0].Substring(3))"
            $script:passwordUpdates.Add([pscustomobject]@{
                Identity = $Identity
                Password = [Net.NetworkCredential]::new('', $NewPassword).Password
            })
        }
        Mock Invoke-RestMethod {
            param($Uri, $Method, $Body)
            if ($Uri -like 'http://169.254.169.254/*') { return @{ access_token = 'fixture-token' } }
            $requestMatch = [regex]::Match($Uri, '/storageAccounts/([^/?]+)(?:/([^?]+))?\?')
            if (-not $requestMatch.Success) {
                throw "Unexpected request: $Method $Uri"
            }
            $account = $requestMatch.Groups[1].Value
            $operation = $requestMatch.Groups[2].Value
            $script:currentAccount = $account
            switch ($operation) {
                'listKeys' {
                    $script:keyLookups[$account]++
                    $lookup = $script:keyLookups[$account]
                    Add-ADDSStage "list${lookup}:$account"
                    if ($script:missingInitialKey -and $lookup -eq 1) { return @{ keys = @() } }
                    return @{ keys = @(
                        @{ Keyname = 'kerb1'; Value = "$account-key-$lookup" }
                        @{ Keyname = 'kerb2'; Value = 'not-the-computer-password' }
                    ) }
                }
                'regenerateKey' {
                    Add-ADDSStage "regenerate:${account}:$(($Body | ConvertFrom-Json).keyName)"
                    return
                }
                '' {
                    if ($Method -ne 'PATCH') { throw "Unexpected method: $Method" }
                    Add-ADDSStage "patch:$account"
                    $script:storageUpdates.Add(($Body | ConvertFrom-Json))
                    return
                }
                default { throw "Unexpected operation: $operation" }
            }
        }
    }

    AfterEach {
        [Net.ServicePointManager]::SecurityProtocol = $script:originalTls
    }

    It 'preserves AES configuration, both rotations and final password synchronization in order' {
        Invoke-ADDSConfiguration
        @($script:stages) | Should -Be @(
            'list1:profile07', 'lookup:profile07', 'create:profile07', 'patch:profile07', 'aes:profile07',
            'regenerate:profile07:kerb1', 'regenerate:profile07:kerb2', 'list2:profile07', 'password:profile07'
        )
        $script:createdComputers[0].Password | Should -Be 'profile07-key-1'
        $script:createdComputers[0].Spn | Should -Be 'cifs/profile07.file.core.usgovcloudapi.net'
        $script:createdComputers[0].Description | Should -Be 'FSLogix for fixture-pool'
        $script:passwordUpdates[0].Password | Should -Be 'profile07-key-2'
        $auth = $script:storageUpdates[0].properties.azureFilesIdentityBasedAuthentication
        $auth.directoryServiceOptions | Should -Be 'AD'
        $auth.activeDirectoryProperties.samAccountName | Should -Be 'profile07'
        $auth.activeDirectoryProperties.azureStorageSid | Should -Be 'S-1-5-21-1-2-3-1001'
        $auth.activeDirectoryProperties.domainSid | Should -Be 'S-1-5-21-1-2-3'
        $auth.activeDirectoryProperties.domainGuid | Should -Be '11111111-2222-3333-4444-555555555555'
        $auth.activeDirectoryProperties.domainName | Should -Be 'example.test'
        $auth.activeDirectoryProperties.forestName | Should -Be 'example.test'
        $auth.activeDirectoryProperties.netBiosDomainName | Should -Be 'EXAMPLE'
        $auth.activeDirectoryProperties.accountType | Should -Be 'Computer'
        Should -Invoke Set-ADComputer -Times 1 -Exactly -ParameterFilter {
            $KerberosEncryptionType -eq 'AES256' -and $Server -eq 'dc.example.test' -and $Credential.UserName -eq 'join@example.test'
        }
        Should -Invoke Set-ADAccountPassword -Times 1 -Exactly -ParameterFilter { $Reset -and $Server -eq 'dc.example.test' }
        Should -Invoke Get-ADDomainController -Times 1 -Exactly -ParameterFilter { $Discover -and $Writable -and $ForceDiscover -and $Service -eq 'ADWS' }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -like 'http://169.254.169.254/*resource=https://management.usgovcloudapi.net&client_id=fixture-identity'
        }
    }

    It 'defaults to AES256 when the compatibility parameter is omitted' {
        $script:arguments.Remove('KerberosEncryptionType')
        Invoke-ADDSConfiguration
        Should -Invoke Set-ADComputer -Times 1 -Exactly -ParameterFilter { $KerberosEncryptionType -eq 'AES256' }
        $script:passwordUpdates.Count | Should -Be 1
    }

    It 'rejects RC4 before any domain or Azure operation' {
        $script:arguments.KerberosEncryptionType = 'RC4'
        { Invoke-ADDSConfiguration } | Should -Throw '*KerberosEncryptionType*'
        Should -Invoke Get-WindowsFeature -Times 0 -Exactly
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'creates a missing initial key without skipping the subsequent AES rotations' {
        $script:missingInitialKey = $true
        Invoke-ADDSConfiguration
        @($script:stages) | Should -Be @(
            'list1:profile07', 'regenerate:profile07:kerb1', 'list2:profile07', 'lookup:profile07',
            'create:profile07', 'patch:profile07', 'aes:profile07', 'regenerate:profile07:kerb1',
            'regenerate:profile07:kerb2', 'list3:profile07', 'password:profile07'
        )
        $script:createdComputers[0].Password | Should -Be 'profile07-key-2'
        $script:passwordUpdates[0].Password | Should -Be 'profile07-key-3'
    }

    It 'removes an existing computer before creating its replacement' {
        $script:existingComputer = $true
        Invoke-ADDSConfiguration
        $script:stages.IndexOf('remove:profile07') | Should -BeGreaterThan $script:stages.IndexOf('lookup:profile07')
        $script:stages.IndexOf('remove:profile07') | Should -BeLessThan $script:stages.IndexOf('create:profile07')
        Should -Invoke Remove-ADComputer -Times 1 -Exactly -ParameterFilter {
            -not $Confirm -and $Identity -eq 'CN=profile07,CN=Computers,DC=example,DC=test' -and $Server -eq 'dc.example.test'
        }
    }

    It 'uses the intended computer container for <OuPath>' -TestCases @(
        @{ OuPath = ''; ExpectedPath = 'CN=Computers,DC=example,DC=test' }
        @{ OuPath = 'OU=Storage,DC=example,DC=test'; ExpectedPath = 'OU=Storage,DC=example,DC=test' }
    ) {
        param($OuPath, $ExpectedPath)
        $script:arguments.OuPath = $OuPath
        Invoke-ADDSConfiguration
        $script:createdComputers[0].Path | Should -Be $ExpectedPath
    }

    It 'processes each indexed <Prefix> shard through the complete lifecycle' -TestCases @(
        @{ Prefix = 'profile' }
        @{ Prefix = 'office' }
    ) {
        param($Prefix)
        $script:arguments.StorageAccountPrefix = $Prefix
        $script:arguments.StorageCount = '2'
        Invoke-ADDSConfiguration
        $script:createdComputers.Name | Should -Be @("${Prefix}07", "${Prefix}08")
        $script:passwordUpdates.Password | Should -Be @("${Prefix}07-key-2", "${Prefix}08-key-2")
        $script:stages.IndexOf("password:${Prefix}07") | Should -BeLessThan $script:stages.IndexOf("list1:${Prefix}08")
        Should -Invoke Set-ADComputer -Times 2 -Exactly -ParameterFilter { $KerberosEncryptionType -eq 'AES256' }
    }

    It 'installs RSAT when it is missing' {
        Mock Get-WindowsFeature { @{ Installed = $false } }
        Invoke-ADDSConfiguration
        Should -Invoke Install-WindowsFeature -Times 1 -Exactly -ParameterFilter { $Name -eq 'RSAT-AD-PowerShell' }
    }

    It 'fails before Azure writes when domain discovery returns no hostname' {
        Mock Get-ADDomainController { @{ HostName = @() } }
        { Invoke-ADDSConfiguration } | Should -Throw '*no usable hostname*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        Should -Invoke New-ADComputer -Times 0 -Exactly
    }

    It 'propagates failure at <Stage> and never continues to later work' -TestCases @(
        @{ Stage = 'list1:profile07' }
        @{ Stage = 'create:profile07' }
        @{ Stage = 'patch:profile07' }
        @{ Stage = 'aes:profile07' }
        @{ Stage = 'regenerate:profile07:kerb1' }
        @{ Stage = 'regenerate:profile07:kerb2' }
        @{ Stage = 'list2:profile07' }
        @{ Stage = 'password:profile07' }
    ) {
        param($Stage)
        $script:arguments.StorageCount = '2'
        $script:failureStage = $Stage
        { Invoke-ADDSConfiguration } | Should -Throw "*Simulated failure at $Stage*"
        $script:stages[-1] | Should -Be $Stage
        $script:stages | Should -Not -Contain 'list1:profile08'
        $script:passwordUpdates.Count | Should -Be 0
    }

    It 'stops when initial key generation fails' {
        $script:missingInitialKey = $true
        $script:failureStage = 'regenerate:profile07:kerb1'
        { Invoke-ADDSConfiguration } | Should -Throw '*Simulated failure*'
        Should -Invoke New-ADComputer -Times 0 -Exactly
        Should -Invoke Set-ADAccountPassword -Times 0 -Exactly
    }

    It 'does not recreate a computer if deleting the existing account fails' {
        $script:existingComputer = $true
        $script:failureStage = 'remove:profile07'
        { Invoke-ADDSConfiguration } | Should -Throw '*Simulated failure*'
        Should -Invoke New-ADComputer -Times 0 -Exactly
        Should -Invoke Set-ADAccountPassword -Times 0 -Exactly
    }
}
