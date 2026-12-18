<#
.SYNOPSIS
    Removes the default Authenticated Users folder-creation grant from the system drive root.
.DESCRIPTION
    Removes only the explicit, root-only CreateDirectories allow entry for SID
    S-1-5-11. Preserves all other entries, including subfolder permissions.
    Does nothing if the entry is already absent. No downloads are required.
.EXAMPLE
    .\Restrict-SystemDriveRoot.ps1
.NOTES
    Run elevated or as SYSTEM during image customization. This is additional
    hardening, not a Windows STIG requirement or an ADMX-backed policy.
    Existing folders and alternative write grants are not changed. Applications
    that create folders in the drive root as a standard user may be affected.
    Validate with a standard user on the target image before production use.
.LINK
    https://learn.microsoft.com/en-us/dotnet/api/system.security.accesscontrol.filesystemsecurity.removeaccessrulespecific
.LINK
    https://learn.microsoft.com/en-us/dotnet/api/system.security.accesscontrol.filesystemrights
#>

$ErrorActionPreference = 'Stop'

$rootPath = "$env:SystemDrive\"
$acl = Get-Acl -LiteralPath $rootPath
$rules = @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) | Where-Object {
    $_.IdentityReference.Value -eq 'S-1-5-11' -and
    $_.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow -and
    $_.FileSystemRights -eq [System.Security.AccessControl.FileSystemRights]::CreateDirectories -and
    $_.InheritanceFlags -eq [System.Security.AccessControl.InheritanceFlags]::None -and
    $_.PropagationFlags -eq [System.Security.AccessControl.PropagationFlags]::None
})

if ($rules.Count -eq 0) {
    Write-Output "No default root-folder creation grant found on $rootPath; no changes needed."
    return
}

foreach ($rule in $rules) {
    $acl.RemoveAccessRuleSpecific($rule)
}

Set-Acl -LiteralPath $rootPath -AclObject $acl
Write-Output "Removed the Authenticated Users root-folder creation grant from $rootPath."