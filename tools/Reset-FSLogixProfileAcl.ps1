#Requires -Version 7.2
<#
.SYNOPSIS
Repairs an existing Azure Files FSLogix share for Entra Kerberos hybrid identities.
.DESCRIPTION
Preview is the default. Resolves username_S-1-12-1-* folders through Microsoft Graph
to synchronized AD SIDs. With -Apply, replaces the root DACL, changes ownership of
each profile tree, and resets descendants to inherited permissions only.

Run on Windows against an already authenticated SMB share with authority to set
arbitrary owners and DACLs (for example, a storage-key connection). Uses an existing
Az.Accounts connection and direct Graph REST calls; no Microsoft.Graph SDK is needed.
The Az identity must have permission to read users' full profiles in Microsoft Graph.

All profiles must be offline. This operation is destructive, is not transactional,
does not create a backup, and does not change permissions inside VHD/VHDX files.
.PARAMETER SharePath
UNC share root or mapped drive root (for example, Z:\), not a subdirectory.
Mapped drives must target a share root and be visible in the current session.
Only cloud-SID profile directories may be present.
.PARAMETER TenantId
Expected tenant of the existing Az.Accounts connection.
.PARAMETER GraphEndpoint
Optional HTTPS Microsoft Graph origin. Defaults to MicrosoftGraphUrl from the
active Az environment. Specify the authorized endpoint for environments needing
an override; no public-cloud or alternate-endpoint fallback is attempted.
.PARAMETER AdministratorGroupSid
Optional AD group SID receiving Full Control throughout the share and ownership
of the root. No default. If omitted, no administrator ACE is added and the root
owner is preserved. BUILTIN\Administrators (S-1-5-32-544) is not accepted.
.PARAMETER ProfileUsersGroupSid
SIDs receiving Modify on the share root only. Defaults to Authenticated Users
(S-1-5-11). Override with synchronized AD security group SIDs to restrict access.
.PARAMETER Apply
Perform the reset after successful preflight and ShouldProcess confirmation.
.EXAMPLE
Connect-AzAccount -Environment AzureUSGovernment -Tenant $tenantId
.\tools\Reset-FSLogixProfileAcl.ps1 -SharePath '\\account.file.core.usgovcloudapi.net\profile-containers' -TenantId $tenantId
.EXAMPLE
.\tools\Reset-FSLogixProfileAcl.ps1 -SharePath $share -TenantId $tenantId -AdministratorGroupSid $adminSid -ProfileUsersGroupSid $usersSid -Apply -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^(\\\\[^\\/:*?"<>|]+\\[^\\/:*?"<>|]+\\?|[A-Za-z]:\\)$')]
    [string]$SharePath,

    [Parameter(Mandatory = $true)]
    [guid]$TenantId,

    [string]$GraphEndpoint,

    [ValidatePattern('^S-1-5-21-\d+-\d+-\d+-\d+$')]
    [string]$AdministratorGroupSid,

    [ValidatePattern('^(S-1-5-11|S-1-5-21-\d+-\d+-\d+-\d+)$')]
    [string[]]$ProfileUsersGroupSid = @('S-1-5-11'),

    [switch]$Apply
)

function Resolve-FSLogixSharePath {
    param([Parameter(Mandatory = $true)][string]$Path)

    $target = $Path
    if ($Path -match '^[A-Za-z]:\\$') {
        $drive = Get-PSDrive -Name $Path.Substring(0, 1) -PSProvider FileSystem -ErrorAction Stop
        $target = if ($drive.DisplayRoot) { $drive.DisplayRoot } else { $drive.Root }
    }
    if ($target -notmatch '^\\\\[^\\/:*?"<>|]+\\[^\\/:*?"<>|]+\\?$') {
        throw "SharePath '$Path' must be a UNC share root or a drive mapped directly to a UNC share root."
    }
    return $target.TrimEnd('\')
}

function ConvertFrom-FSLogixCloudSid {
    param([Parameter(Mandatory = $true)][string]$Sid)

    if ($Sid -notmatch '^S-1-12-1-(\d+)-(\d+)-(\d+)-(\d+)$') {
        throw "Not a standard Entra cloud SID: '$Sid'."
    }
    $bytes = New-Object byte[] 16
    for ($index = 0; $index -lt 4; $index++) {
        $part = [uint32]::Parse($Matches[$index + 1], [Globalization.CultureInfo]::InvariantCulture)
        [BitConverter]::GetBytes($part).CopyTo($bytes, $index * 4)
    }
    return [guid]::new($bytes).ToString()
}

function Get-FSLogixGraphConnection {
    param([guid]$ExpectedTenantId, [string]$Endpoint)

    foreach ($command in @('Get-AzContext', 'Get-AzEnvironment', 'Get-AzAccessToken')) {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            throw "Missing $command. Install Az.Accounts and use Connect-AzAccount for the intended tenant and environment."
        }
    }
    $context = Get-AzContext -ErrorAction Stop
    if (-not $context -or $context.Tenant.Id -ne $ExpectedTenantId.ToString()) {
        throw 'Use Connect-AzAccount for the specified TenantId before running this tool.'
    }
    if ([string]::IsNullOrWhiteSpace($Endpoint)) {
        $environment = Get-AzEnvironment -Name $context.Environment.Name -ErrorAction Stop
        $Endpoint = $environment.ExtendedProperties['MicrosoftGraphUrl']
    }
    $uri = $null
    if (-not [uri]::TryCreate($Endpoint, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or
        $uri.AbsolutePath -ne '/') {
        throw 'No valid Microsoft Graph HTTPS origin is configured. Supply -GraphEndpoint with the authorized endpoint for this environment.'
    }
    Write-Verbose "Using Az tenant $($context.Tenant.Id), environment $($context.Environment.Name), Graph $($uri.GetLeftPart([UriPartial]::Authority))."
    [pscustomobject]@{
        Context = $context
        Endpoint = $uri.GetLeftPart([UriPartial]::Authority)
    }
}

function Get-FSLogixGraphUser {
    param([Parameter(Mandatory = $true)][object]$Connection, [guid]$ObjectId)

    $accessToken = Get-AzAccessToken -ResourceUrl "$($Connection.Endpoint)/" `
        -TenantId $Connection.Context.Tenant.Id -DefaultProfile $Connection.Context -ErrorAction Stop
    if (-not $accessToken -or $accessToken.TenantId -ne $Connection.Context.Tenant.Id) {
        throw 'Graph access token was not issued for the expected tenant.'
    }
    $token = $accessToken.Token
    if ($token -is [securestring]) {
        $token = [Net.NetworkCredential]::new('', $token).Password
    }
    if ([string]::IsNullOrWhiteSpace($token)) {
        throw 'No Microsoft Graph access token was returned.'
    }
    $headers = @{ Authorization = "Bearer $token"; Accept = 'application/json' }
    $uri = "$($Connection.Endpoint)/v1.0/users/${ObjectId}?`$select=id,userPrincipalName,onPremisesSecurityIdentifier,onPremisesSyncEnabled"
    Invoke-RestMethod -Uri $uri -Method Get -Headers $headers -MaximumRedirection 0 -TimeoutSec 60 -ErrorAction Stop
}

function Get-FSLogixProfilePlan {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][object]$GraphConnection
    )

    $folders = @(Get-ChildItem -LiteralPath $Root -Force -ErrorAction Stop)
    if ($folders.Count -eq 0) {
        throw 'The share is empty; this tool repairs existing cloud-SID profile folders.'
    }
    $cache = @{}
    foreach ($folder in $folders) {
        if (-not $folder.PSIsContainer -or
            ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $folder.Name -notmatch '^.+_(S-1-12-1-\d+-\d+-\d+-\d+)$') {
            throw "Unexpected share-root item '$($folder.FullName)'. Only username_cloudSID profile directories are supported."
        }
        $cloudSid = $Matches[1]
        $objectId = ConvertFrom-FSLogixCloudSid -Sid $cloudSid
        if (-not $cache.ContainsKey($objectId)) {
            $user = Get-FSLogixGraphUser -Connection $GraphConnection -ObjectId $objectId
            if (-not $user -or $user.Id -ne $objectId -or
                $user.OnPremisesSyncEnabled -ne $true -or
                $user.OnPremisesSecurityIdentifier -notmatch '^S-1-5-21-\d+-\d+-\d+-\d+$') {
                throw "Cloud SID '$cloudSid' did not resolve to a currently synchronized user with an on-premises SID."
            }
            if ([Security.Principal.SecurityIdentifier]::new($user.OnPremisesSecurityIdentifier).Value -ine $user.OnPremisesSecurityIdentifier) {
                throw "Graph returned a noncanonical or out-of-range AD SID for '$cloudSid'."
            }
            $cache[$objectId] = $user
        }
        $user = $cache[$objectId]
        [pscustomobject]@{
            FolderName = $folder.Name
            Path = $folder.FullName
            CloudSid = $cloudSid
            ObjectId = $objectId
            UserPrincipalName = $user.UserPrincipalName
            OnPremisesSid = $user.OnPremisesSecurityIdentifier
        }
    }
}

function Get-FSLogixProfileInventory {
    param([Parameter(Mandatory = $true)][object[]]$Plan)

    foreach ($profile in $Plan) {
        $queue = [Collections.Generic.Queue[string]]::new()
        $queue.Enqueue($profile.Path)
        while ($queue.Count -gt 0) {
            $item = Get-Item -LiteralPath $queue.Dequeue() -Force -ErrorAction Stop
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Reparse points are not supported: '$($item.FullName)'."
            }
            [pscustomobject]@{
                Path = $item.FullName
                IsDirectory = [bool]$item.PSIsContainer
                OwnerSid = $profile.OnPremisesSid
            }
            if ($item.PSIsContainer) {
                foreach ($child in @(Get-ChildItem -LiteralPath $item.FullName -Force -ErrorAction Stop)) {
                    $queue.Enqueue($child.FullName)
                }
            }
        }
    }
}

function Invoke-FSLogixIcacls {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)

    $output = & "$env:SystemRoot\System32\icacls.exe" @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "icacls failed (exit $LASTEXITCODE) for '$($Arguments[0])': $($output -join [Environment]::NewLine)"
    }
    Write-Verbose ($output -join [Environment]::NewLine)
}

function New-FSLogixRootSecurity {
    param([string]$AdminSid, [string[]]$UsersSid)

    $security = [Security.AccessControl.DirectorySecurity]::new()
    $security.SetAccessRuleProtection($true, $false)
    if ($AdminSid) {
        $security.SetOwner([Security.Principal.SecurityIdentifier]::new($AdminSid))
        $security.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new($AdminSid),
            'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
        ))
    }
    $security.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        [Security.Principal.SecurityIdentifier]::new('S-1-3-0'),
        'Modify', 'ContainerInherit,ObjectInherit', 'InheritOnly', 'Allow'
    ))
    foreach ($sid in @($UsersSid | Select-Object -Unique)) {
        $security.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new($sid),
            'Modify', 'None', 'None', 'Allow'
        ))
    }
    return $security
}

function Assert-FSLogixProfileSecurity {
    param([object]$Item, [string]$AdminSid)

    $security = Get-Acl -LiteralPath $Item.Path -ErrorAction Stop
    if ($security.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $Item.OwnerSid -or
        $security.AreAccessRulesProtected) {
        throw "Owner or inheritance verification failed: '$($Item.Path)'."
    }
    $modify = [Security.AccessControl.FileSystemRights]::Modify -bor [Security.AccessControl.FileSystemRights]::Synchronize
    $hasUserAccess = $false
    $hasAdminAccess = $false
    foreach ($rule in $security.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        $sid = $rule.IdentityReference.Value
        $inheritOnly = ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0
        if (-not $rule.IsInherited -or $rule.AccessControlType -ne 'Allow') {
            throw "Unexpected explicit or deny ACE: '$($Item.Path)'."
        }
        if ($sid -eq $AdminSid -and $rule.FileSystemRights -eq [Security.AccessControl.FileSystemRights]::FullControl) {
            if (-not $inheritOnly) { $hasAdminAccess = $true }
        }
        elseif ($sid -eq $Item.OwnerSid -and $rule.FileSystemRights -eq $modify) {
            if (-not $inheritOnly) { $hasUserAccess = $true }
        }
        elseif ($sid -ne 'S-1-3-0' -or -not $inheritOnly -or $rule.FileSystemRights -ne $modify) {
            throw "Unexpected inherited access for '$sid': '$($Item.Path)'."
        }
    }
    if (-not $hasUserAccess) {
        throw "Missing inherited user Modify: '$($Item.Path)'."
    }
    if ($AdminSid -and -not $hasAdminAccess) {
        throw "Missing inherited administrator Full Control: '$($Item.Path)'."
    }
}

function Invoke-FSLogixAclReset {
    param([string]$Root, [object[]]$Inventory, [string]$AdminSid, [string[]]$UsersSid)

    $rootOwnerSid = if ($AdminSid) {
        $AdminSid
    } else {
        (Get-Acl -LiteralPath $Root -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value
    }
    # Set owners before regenerating CREATOR OWNER inheritance.
    foreach ($item in $Inventory) {
        Invoke-FSLogixIcacls -Arguments @($item.Path, '/setowner', "*$($item.OwnerSid)", '/L')
    }
    $expectedRoot = New-FSLogixRootSecurity -AdminSid $AdminSid -UsersSid $UsersSid
    # Persist only modified owner/DACL sections, without requesting SACL privileges.
    [IO.FileSystemAclExtensions]::SetAccessControl([IO.DirectoryInfo]::new($Root), $expectedRoot)
    $actualRoot = Get-Acl -LiteralPath $Root -ErrorAction Stop
    $ruleKey = {
        param($Rule)
        '{0}:{1}:{2}:{3}:{4}:{5}' -f $Rule.IdentityReference.Value, [int]$Rule.FileSystemRights,
            [int]$Rule.InheritanceFlags, [int]$Rule.PropagationFlags, [int]$Rule.AccessControlType, $Rule.IsInherited
    }
    $expectedRules = @($expectedRoot.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) |
        ForEach-Object { & $ruleKey $_ } | Sort-Object)
    $actualRules = @($actualRoot.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) |
        ForEach-Object { & $ruleKey $_ } | Sort-Object)
    if (-not $actualRoot.AreAccessRulesProtected -or
        $actualRoot.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $rootOwnerSid -or
        (Compare-Object $expectedRules $actualRules)) {
        throw 'Root owner/DACL verification failed. Changes may already have been applied.'
    }
    # Inventory is parent-first so every reset uses the repaired parent's DACL.
    foreach ($item in $Inventory) {
        Invoke-FSLogixIcacls -Arguments @($item.Path, '/reset', '/L')
    }
    foreach ($item in $Inventory) {
        Assert-FSLogixProfileSecurity -Item $item -AdminSid $AdminSid
    }
}

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') {
    throw 'This tool requires Windows SMB and Windows ACL support.'
}
$SharePath = Resolve-FSLogixSharePath -Path $SharePath
$root = Get-Item -LiteralPath $SharePath -Force -ErrorAction Stop
if (-not $root.PSIsContainer -or $root.PSProvider.Name -ne 'FileSystem' -or
    ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'SharePath must be a filesystem share root without a reparse point.'
}
$groupSids = @($ProfileUsersGroupSid)
if ($AdministratorGroupSid) { $groupSids += $AdministratorGroupSid }
foreach ($sid in $groupSids) {
    if ([Security.Principal.SecurityIdentifier]::new($sid).Value -ine $sid) {
        throw "Noncanonical or out-of-range group SID: '$sid'."
    }
}
if ($AdministratorGroupSid -in $ProfileUsersGroupSid) {
    throw 'Use separate administrator and profile-user groups.'
}
$graphConnection = Get-FSLogixGraphConnection -ExpectedTenantId $TenantId -Endpoint $GraphEndpoint
$plan = @(Get-FSLogixProfilePlan -Root $SharePath -GraphConnection $graphConnection)
$inventory = @(Get-FSLogixProfileInventory -Plan $plan)
if (-not $Apply) {
    Write-Warning "Preview only: $($plan.Count) profiles, $($inventory.Count) directories/files. No permissions changed. Use -Apply only while all profiles are offline."
    $plan
    return
}
if (-not $PSCmdlet.ShouldProcess($SharePath, "Replace root DACL and reset ownership/inherited ACLs on $($inventory.Count) items; no backup or rollback; all profiles must be offline")) {
    return
}
try {
    Invoke-FSLogixAclReset -Root $SharePath -Inventory $inventory -AdminSid $AdministratorGroupSid -UsersSid $ProfileUsersGroupSid
    $after = @(Get-FSLogixProfileInventory -Plan $plan)
    if (Compare-Object @($inventory.Path | Sort-Object) @($after.Path | Sort-Object)) {
        throw 'The profile inventory changed during the reset. Keep profiles offline and investigate.'
    }
    $rootItems = @(Get-ChildItem -LiteralPath $SharePath -Force -ErrorAction Stop)
    if (Compare-Object @($plan.Path | Sort-Object) @($rootItems.FullName | Sort-Object)) {
        throw 'The share-root inventory changed during the reset. Keep profiles offline and investigate.'
    }
}
catch {
    throw "ACL reset stopped; changes may be partial and were not rolled back. Keep profiles offline. $($_.Exception.Message)"
}
Write-Information "Verified filesystem owners and ACLs for $($plan.Count) profiles. A live Kerberos/FSLogix access test is still required." -InformationAction Continue
$plan
