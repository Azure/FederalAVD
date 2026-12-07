param
(
    [String]$DomainJoinUserPrincipalName,

    [String]$DomainJoinUserPwd,

    [String]$DomainName,

    [Parameter(Mandatory = $true)]
    [ValidateSet('profile-containers', 'office-containers')]
    [String]$ShareName,

    [string]$ShardAzureFilesStorage,

    [String]$StorageAccountPrefix,

    [String]$StorageCount,

    [String]$StorageIndex,

    [String]$StorageSuffix,

    [string]$UserAssignedIdentityClientId,

    [String]$UserGroups
)

$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'

function Convert-EntraIdObjectIdToSid {
    [CmdletBinding()]
    param([String] $ObjectId)

    $bytes = [Guid]::Parse($ObjectId).ToByteArray()
    $array = New-Object 'UInt32[]' 4

    [Buffer]::BlockCopy($bytes, 0, $array, 0, 16)
    $EntraIdSid = "S-1-12-1-$array".Replace(' ', '-')

    return $EntraIdSid
}

Function Convert-DomainGroupToSid {
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)]
        [string]$DomainName,

        [Parameter(Mandatory = $true)]
        [pscredential]$Credential,

        [Parameter(Mandatory = $true)]
        [string]$GroupName,

        [Parameter(Mandatory = $true)]
        [string]$Server
    )
    Try {
        return (Get-ADGroup -Identity $GroupName -Server $Server -Credential $Credential).SID.Value
    }
    Catch {
        throw "Failed to resolve group '$GroupName' in domain '$DomainName' through '$Server'."
    }
}

Function Invoke-WithRetry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [Parameter(Mandatory = $true)]
        [string]$OperationName,

        [int]$MaxAttempts = 8,
        [int]$DelaySeconds = 15
    )

    $attempt = 1
    while ($true) {
        try {
            return & $ScriptBlock
        }
        catch {
            if ($attempt -ge $MaxAttempts) {
                Write-Output "[$OperationName]: Failed after $attempt attempts."
                throw
            }

            Write-Output "[$OperationName]: Attempt $attempt failed: $($_.Exception.Message)"
            Write-Output "[$OperationName]: Waiting $DelaySeconds seconds before retrying..."
            Start-Sleep -Seconds $DelaySeconds
            $attempt++
        }
    }
}

Function Set-AzureFileSharePermissions {
    param(
        [string]$ClientId,
        [string]$FileShareName,
        [string]$StorageAccountName,
        [string]$StorageSuffix,
        [string]$SDDLString
    )

    try {
        $ResourceUrl = 'https://' + $StorageAccountName + '.file.' + $StorageSuffix + '/'
        $AccessToken = (Invoke-WithRetry -OperationName 'ManagedIdentityTokenRequest' -ScriptBlock {
            Invoke-RestMethod -Headers @{ Metadata = 'true' } -Uri $('http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=' + $ResourceUrl + '&client_id=' + $ClientId)
        }).access_token

        $Headers = @{
            'Authorization'            = 'Bearer ' + $AccessToken
            'Content-Type'             = 'application/json'
            'x-ms-date'                = (Get-Date).ToUniversalTime().ToString('R')
            'x-ms-version'             = '2024-11-04'
            'x-ms-file-request-intent' = 'backup'
        }

        $Body = @{
            permission = $SDDLString
            format     = 'sddl'
        } | ConvertTo-Json

        $Uri = $($ResourceUrl + $FileShareName + '?restype=share&comp=filepermission')

        $Response = Invoke-WithRetry -OperationName 'CreateFileSharePermission' -ScriptBlock {
            Invoke-WebRequest -Body $Body -Headers $Headers -Method 'PUT' -Uri $Uri -UseBasicParsing
        }
        $PermissionKey = $Response.Headers["x-ms-file-permission-key"]

        if (-not $PermissionKey) {
            throw "Failed to create permission key. Response Headers: $($Response.Headers | ConvertTo-Json -Depth 3)"
        }

        $Headers = @{
            'Authorization'            = 'Bearer ' + $AccessToken
            'x-ms-version'             = '2024-11-04'
            'x-ms-date'                = (Get-Date).ToUniversalTime().ToString('R')
            'x-ms-file-request-intent' = 'backup'
        }

        $GetUri = $($ResourceUrl + $FileShareName + '?restype=directory')
        try {
            Invoke-WithRetry -OperationName 'GetDirectoryProperties' -ScriptBlock {
                Invoke-WebRequest -Headers $Headers -Method 'GET' -Uri $GetUri -UseBasicParsing | Out-Null
            }
        }
        catch {
            Write-Output "[Set-AzureFileSharePermissions]: Directory may not exist or error getting properties: $($_.Exception.Message)"
        }

        $Headers = @{
            'Authorization'             = 'Bearer ' + $AccessToken
            'x-ms-date'                 = (Get-Date).ToUniversalTime().ToString('R')
            'x-ms-version'              = '2024-11-04'
            'x-ms-file-request-intent'  = 'backup'
            'x-ms-file-creation-time'   = 'preserve'
            'x-ms-file-last-write-time' = 'preserve'
            'x-ms-file-change-time'     = 'now'
            'x-ms-file-permission-key'  = $PermissionKey
        }

        $SetUri = $($ResourceUrl + $FileShareName + '?restype=directory&comp=properties')
        Invoke-WithRetry -OperationName 'SetDirectoryProperties' -ScriptBlock {
            Invoke-WebRequest -Headers $Headers -Method 'PUT' -Uri $SetUri -UseBasicParsing | Out-Null
        }
    }
    catch {
        Write-Error "[Set-AzureFileSharePermissions]: Failed to set NTFS permissions: $($_.Exception.Message)"
        Write-Error "[Set-AzureFileSharePermissions]: Full error: $($_ | Out-String)"
        throw
    }
}

Start-Transcript -Path "c:\Windows\Logs\Set-NtfsPermissionsAzureFiles-$(Get-Date -Format 'yyyyMMdd-HHmm').log" -Force
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $DomainName = $DomainName.Replace('\"', '"').Trim()
    $DomainControllerHostName = ''
    $DomainCredential = $null

    [array]$UserGroupSids = @()
    if ($UserGroups -and $UserGroups -ne '[]') {
        [array]$UserGroupsArray = $UserGroups.replace('\"', '"') | ConvertFrom-Json
        $DomainGroups = @($UserGroupsArray | Where-Object { -not [guid]::TryParse($_, [ref]([guid]::Empty)) })
        if ($DomainGroups.Count -gt 0) {
            if ([string]::IsNullOrWhiteSpace($DomainName) -or [string]::IsNullOrWhiteSpace($DomainJoinUserPrincipalName) -or [string]::IsNullOrWhiteSpace($DomainJoinUserPwd)) {
                throw 'Domain name and domain credentials are required to resolve domain group names.'
            }
            $RsatInstalled = (Get-WindowsFeature -Name 'RSAT-AD-PowerShell').Installed
            if (!$RsatInstalled) {
                Install-WindowsFeature -Name 'RSAT-AD-PowerShell' | Out-Null
            }
            $DomainPassword = ConvertTo-SecureString -String $DomainJoinUserPwd -AsPlainText -Force
            $DomainCredential = New-Object System.Management.Automation.PSCredential ($DomainJoinUserPrincipalName, $DomainPassword)
            $DomainController = Get-ADDomainController -Discover -DomainName $DomainName -Service ADWS -ForceDiscover
            [string]$DomainControllerHostName = ($DomainController.HostName | Select-Object -First 1)
            if ([string]::IsNullOrWhiteSpace($DomainControllerHostName)) {
                throw "Domain controller discovery returned no usable hostname for $DomainName."
            }
            Write-Output "Using domain controller '$DomainControllerHostName' to resolve domain groups."
        }
        ForEach ($UserGroup in $UserGroupsArray) {
            $output = [guid]::Empty
            if ([guid]::TryParse($UserGroup, [ref]$output)) {
                $sid = Convert-EntraIdObjectIdToSid -ObjectId $UserGroup
                $UserGroupSids += $sid
            }
            Else {
                $sid = Convert-DomainGroupToSID -DomainName $DomainName -Credential $DomainCredential -GroupName $UserGroup -Server $DomainControllerHostName
                $UserGroupSids += $sid
            }
        }
    }

    # Base SDDL string with default permissions:
    # O:BA = Owner: Built-in Administrators
    # G:SY = Group: System
    # D:PAI = DACL: Protected, Auto-Inherited
    # (A;OICIIO;0x1301bf;;;CO) = Allow Object/Container Inherit, Creator Owner: Modify
    # (A;OICI;FA;;;SY) = Allow Object/Container Inherit, System: Full Access
    # (A;OICI;FA;;;BA) = Allow Object/Container Inherit, Built-in Administrators: Full Access
    $SDDLStartString = 'O:BAG:SYD:PAI(A;OICIIO;0x1301bf;;;CO)(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)'
    $SDDLAuthenticatedUsersString = '(A;;0x1301bf;;;AU)'

    if ($UserGroupSids.Count -gt 0) {
        $SDDLUserGroupsString = @()
        ForEach ($GroupSid in $UserGroupSids) {
            # (A;;0x1301bf;;;SID) = Allow, Modify rights (0x1301bf), for specific SID
            $SDDLUserGroupsString += '(A;;0x1301bf;;;' + $GroupSid + ')'
        }
    }

    [int]$StCount = $StorageCount.replace('\"', '"')
    [int]$StIndex = $StorageIndex.replace('\"', '"')
    $StorageAccountPrefix = $StorageAccountPrefix.ToLower().replace('\"', '"')
    $UserAssignedIdentityClientId = $UserAssignedIdentityClientId.replace('\"', '"')
    for ($i = 0; $i -lt $StCount; $i++) {
        $StorageAccountName = $StorageAccountPrefix + ($i + $StIndex).ToString().PadLeft(2, '0')

        if ($UserGroupSids.Count -eq 0) {
            $SDDLString = ($SDDLStartString + $SDDLAuthenticatedUsersString) -replace ' ', ''
        }
        Elseif ($ShardAzureFilesStorage -eq 'true') {
            # SHARDED MODE: Each storage account gets a specific user group
            $SDDLString = ($SDDLStartString + $SDDLUserGroupsString[$i]) -replace ' ', ''
        }
        Else {
            # NON-SHARDED MODE: All storage accounts get the same user groups
            $SDDLString = ($SDDLStartString + $SDDLUserGroupsString) -replace ' ', ''
        }
        Set-AzureFileSharePermissions -FileShareName $ShareName -StorageAccountName $StorageAccountName -StorageSuffix $StorageSuffix -SDDLString $SDDLString -ClientId $UserAssignedIdentityClientId
    }
    Stop-Transcript
}
catch {
    throw
}
