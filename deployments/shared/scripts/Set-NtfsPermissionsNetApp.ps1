param
(
    [Parameter(Mandatory = $false)]
    [string]$AdminGroupNames,

    [Parameter(Mandatory = $true)]
    [ValidateSet('ProfileContainer', 'CloudCacheProfileContainer', 'ProfileOfficeContainer', 'CloudCacheProfileOfficeContainer')]
    [String]$ContainerType,

    [Parameter(Mandatory = $true)]
    [String]$DomainJoinUserPwd,

    [Parameter(Mandatory = $true)]
    [String]$DomainJoinUserPrincipalName,

    [Parameter(Mandatory = $false)]
    [String]$NetAppServers,

    [Parameter(Mandatory = $false)]
    [String]$UserGroupNames
)

$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'

Function Update-ACL {
    Param (
        [Parameter(Mandatory = $false)]
        [Array]$AdminGroups,
        [Parameter(Mandatory = $true)]
        [pscredential]$Credential,
        [Parameter(Mandatory = $true)]
        [String]$FileShare,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [Array]$UserGroups
    )
    New-PSDrive -Name 'Z' -PSProvider 'FileSystem' -Root $FileShare -Credential $Credential | Out-Null
    $ACL = Get-Acl -Path 'Z:'
    $CreatorOwner = [System.Security.Principal.Ntaccount]("Creator Owner")
    $ACL.PurgeAccessRules($CreatorOwner)
    $AuthenticatedUsers = [System.Security.Principal.Ntaccount]("Authenticated Users")
    $ACL.PurgeAccessRules($AuthenticatedUsers)
    $Users = [System.Security.Principal.Ntaccount]("Users")
    $ACL.PurgeAccessRules($Users)
    If ($AdminGroups.Count -gt 0) {
        ForEach ($Group in $AdminGroups) {
            $Ntaccount = [System.Security.Principal.Ntaccount]("$Group")
            $ACE = ([System.Security.AccessControl.FileSystemAccessRule]::new("$Ntaccount", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow"))
            $ACL.SetAccessRule($ACE)
        }
    }
    If ($UserGroups.Count -gt 0) {
        ForEach ($Group in $UserGroups) {
            $Ntaccount = [System.Security.Principal.Ntaccount]("$Group")
            $ACE = ([System.Security.AccessControl.FileSystemAccessRule]::new("$Ntaccount", "Modify", "None", "None", "Allow"))
            $ACL.SetAccessRule($ACE)
        }
    }
    Else {
        $ACE = ([System.Security.AccessControl.FileSystemAccessRule]::new("$AuthenticatedUsers", "Modify", "None", "None", "Allow"))
        $ACL.SetAccessRule($ACE)
    }
    $ACE = ([System.Security.AccessControl.FileSystemAccessRule]::new("$CreatorOwner", "Modify", "ContainerInherit,ObjectInherit", "InheritOnly", "Allow"))
    $ACL.SetAccessRule($ACE)
    Set-Acl -Path 'Z:' -AclObject $ACL | Out-Null
    Start-Sleep -Seconds 5 | Out-Null
    $ACL = Get-Acl -Path 'Z:'
    Remove-PSDrive -Name 'Z' -PSProvider 'FileSystem' -Force | Out-Null
    Start-Sleep -Seconds 5 | Out-Null
}

[array]$AdminGroups = @()
[array]$UserGroups = @()
if ($AdminGroupNames -and $AdminGroupNames.Trim() -and $AdminGroupNames.Trim() -ne '[]') {
    $AdminGroups = $AdminGroupNames.replace('\"', '"') | ConvertFrom-Json
}
if ($UserGroupNames -and $UserGroupNames.Trim() -and $UserGroupNames.Trim() -ne '[]') {
    $UserGroups = $UserGroupNames.replace('\"', '"') | ConvertFrom-Json
}
[array]$NetAppServers = $NetAppServers.replace('\"', '"') | ConvertFrom-Json

$DomainJoinUserName = $DomainJoinUserPrincipalName.Split('@')[0]
$DomainPassword = ConvertTo-SecureString -String $DomainJoinUserPwd -AsPlainText -Force
[pscredential]$DomainCredential = New-Object System.Management.Automation.PSCredential ($DomainJoinUserName, $DomainPassword)

$ProfileShare = "\\$($NetAppServers[0])\profile-containers"
Update-ACL -AdminGroups $AdminGroups -Credential $DomainCredential -FileShare $ProfileShare -UserGroups $UserGroups

If ($NetAppServers.Count -gt 1 -and $ContainerType -like '*Office*') {
    $OfficeShare = "\\$($NetAppServers[1])\office-containers"
    Update-ACL -AdminGroups $AdminGroups -Credential $DomainCredential -FileShare $OfficeShare -UserGroups $UserGroups
}