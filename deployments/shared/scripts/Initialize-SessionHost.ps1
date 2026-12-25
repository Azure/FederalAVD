[CmdletBinding(SupportsShouldProcess = $true)]
param (
    # Agent Installation Parameters
    [Parameter(Mandatory = $false)]
    [string]$ApiVersion,
    
    [Parameter(Mandatory = $false)]
    [string]$StorageSuffix,

    [Parameter(Mandatory = $false)]
    [string]$RegistrationToken,
    
    [Parameter(Mandatory = $false)]
    [string]$AgentBootLoaderUrl,
    
    [Parameter(Mandatory = $false)]
    [string]$AgentUrl,

    [Parameter(Mandatory = $false)]
    [ValidateSet('true', 'false', '')]
    [string]$AADJoin,

    [Parameter(Mandatory = $false)]
    [string]$MdmId,
    
    [Parameter(Mandatory = $false)]
    [string]$UserAssignedIdentityClientId,

    # Session Host Configuration Parameters
    [Parameter(Mandatory = $true)]
    [string]$TimeZone,

    [Parameter(Mandatory = $false)]
    [ValidateSet('true', 'false')]
    [string]$EnableIPv6 = 'false',

    [Parameter(Mandatory = $false)]
    [string]$AmdVmSize = 'false',

    [Parameter(Mandatory = $false)]
    [string]$NvidiaVmSize = 'false',

    [Parameter(Mandatory = $false)]
    [string]$ConfigureFSLogix = 'false',

    [Parameter(Mandatory = $false)]
    [ValidateSet('ProfileContainer', 'CloudCacheProfileContainer', 'ProfileOfficeContainer', 'CloudCacheProfileOfficeContainer')]
    [string]$ContainerType = 'ProfileContainer',

    [Parameter(Mandatory = $false)]
    [string]$IdentitySolution = '',

    [Parameter(Mandatory = $false)]
    [ValidateSet('true', 'false')]
    [string]$EnableCloudKerberosTicketRetrieval = 'false',

    [Parameter(Mandatory = $false)]
    [string]$LocalNetAppServers = '[]',

    [Parameter(Mandatory = $false)]
    [string]$LocalProfileStorageAccountNames = '[]',

    [Parameter(Mandatory = $false)]
    [string]$LocalProfileStorageAccountKeys = '[]',

    [Parameter(Mandatory = $false)]
    [string]$LocalOfficeStorageAccountNames = '[]',

    [Parameter(Mandatory = $false)]
    [string]$LocalOfficeStorageAccountKeys = '[]',

    [Parameter(Mandatory = $false)]
    [string]$OSSGroups = '[]',

    [Parameter(Mandatory = $false)]
    [string]$RemoteNetAppServers = '[]',

    [Parameter(Mandatory = $false)]
    [string]$RemoteProfileStorageAccountNames = '[]',

    [Parameter(Mandatory = $false)]
    [string]$RemoteProfileStorageAccountKeys = '[]',

    [Parameter(Mandatory = $false)]
    [string]$RemoteOfficeStorageAccountNames = '[]',

    [Parameter(Mandatory = $false)]
    [string]$RemoteOfficeStorageAccountKeys = '[]',

    [Parameter(Mandatory = $false)]
    [string]$SizeInMBs = '30000',

    [Parameter(Mandatory = $false)]
    [string]$StorageService = ''
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12


$Script:Name = 'Initialize-SessionHost'
$Script:LogPath = Join-Path -Path $env:SystemRoot -ChildPath "Logs\$Script:Name.log"

#region Helper Functions

function Write-Log {
    Param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateSet("Info", "Warning", "Error")]
        $Category = 'Info',
        [Parameter(Mandatory = $true, Position = 1)]
        $Message
    )

    $DateTime = Get-Date -Format 'MM-dd-yyyy HH:mm:ss'
    $Content = "[$DateTime]`t$Category`t`t$Message" 
    Add-Content $Script:LogPath $content -ErrorAction Stop
}

function Invoke-MsiWithRetry {
    param (
        [Parameter(Mandatory = $true)]
        [string]$DisplayName,
        
        [Parameter(Mandatory = $true)]
        [string[]]$ArgumentList,
        
        [Parameter(Mandatory = $true)]
        [string]$LogPath    
    )

    $ArgumentList += "/liwemo+! `"$LogPath`""
   
    $MaxRetries = 20
    $RetryDelay = 30
    $RetryCount = 0
    $ExitCode = $null
    
    do {        
        if ($RetryCount -gt 0) {
            Write-Log -Message "Retrying Install $DisplayName in $RetryDelay seconds (Exit code: $ExitCode) - Retry $RetryCount"
            Start-Sleep -Seconds $RetryDelay
        }
        Write-Log -Message "Installing $DisplayName"
        $Process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $ArgumentList -Wait -PassThru -NoNewWindow
        $ExitCode = $Process.ExitCode        
        $RetryCount++
    } while ($ExitCode -eq 1618 -and $RetryCount -lt $MaxRetries) # 1618 = ERROR_INSTALL_ALREADY_RUNNING
    
    if ($ExitCode -eq 1618) {
        $ErrorMsg = "Install $DisplayName failed after $MaxRetries attempts with Exit code $ExitCode (ERROR_INSTALL_ALREADY_RUNNING). Review MSI log: $LogPath"
        Write-Log -Category Error -Message $ErrorMsg
        throw $ErrorMsg
    }
    
    Write-Log -Message "Install $DisplayName finished with Exit code: $ExitCode"
    
    # Exit codes: 0 = success, 3010 = success but restart required
    if ($ExitCode -notin @(0, 3010)) {
        $ErrorMsg = "Install $DisplayName failed with Exit code $ExitCode. Review MSI log: $LogPath"
        Write-Log -Category Error -Message $ErrorMsg
        throw $ErrorMsg
    }
    
    return $ExitCode
}

function Get-RegistrationTokenClaims {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Token
    )
    
    try {
        $ClaimsSection = $Token.Split('.')[1].Replace('-', '+').Replace('_', '/')
        
        # Pad with '=' to make it valid base64
        while ($ClaimsSection.Length % 4) {
            $ClaimsSection += '='
        }
        
        $ClaimsByteArray = [System.Convert]::FromBase64String($ClaimsSection)
        $ClaimsJson = [System.Text.Encoding]::ASCII.GetString($ClaimsByteArray)
        $Claims = $ClaimsJson | ConvertFrom-Json
        
        return $Claims
    }
    catch {
        Write-Log -Category Error -Message "Failed to parse registration token: $($_.Exception.Message)"
        throw
    }
}

function Get-AgentDownloadUrl {
    param (
        [Parameter(Mandatory = $true)]
        [string]$BrokerAgentApi
    )
    
    try {
        Write-Log -Message "Querying broker for agent download URL: $BrokerAgentApi"
        
        $Response = Invoke-WebRequest -Uri $BrokerAgentApi -UseBasicParsing
        $ResponseJson = $Response.Content | ConvertFrom-Json
        
        Write-Log -Message "Obtained agent endpoint: $($ResponseJson.agentEndpoint)"
        
        return $ResponseJson.agentEndpoint
    }
    catch {
        Write-Log -Category Error -Message "Failed to get agent download URL: $($_.Exception.Message)"
        return $null
    }
}

function Get-LatestAgentInstaller {
    param (
        [Parameter(Mandatory = $true)]
        [string]$RegistrationToken,
        
        [Parameter(Mandatory = $true)]
        [string]$DownloadFolder
    )
    
    try {
        # Parse the registration token to get broker endpoint
        $Claims = Get-RegistrationTokenClaims -Token $RegistrationToken
        
        if (-not $Claims.GlobalBrokerResourceIdUri) {
            Write-Log -Message "Unable to obtain broker endpoint from registration token"
            return $null
        }
        
        # Build the agent API URL
        $BrokerUri = [System.UriBuilder]$Claims.GlobalBrokerResourceIdUri
        $BrokerUri.Path = 'api/agentMsi/v1/agentVersion'
        $BrokerAgentApi = $BrokerUri.Uri.AbsoluteUri
        
        Write-Log -Message "Broker agent API: $BrokerAgentApi"
        
        # Get the agent download URL
        $AgentDownloadUrl = Get-AgentDownloadUrl -BrokerAgentApi $BrokerAgentApi
        
        if (-not $AgentDownloadUrl) {
            Write-Log -Message "Unable to obtain agent download URL from broker"
            return $null
        }
        
        # Create download folder
        if (-not (Test-Path $DownloadFolder)) {
            New-Item -Path $DownloadFolder -ItemType Directory -Force | Out-Null
        }
        
        $AgentPath = Join-Path $DownloadFolder 'RDAgent.msi'
        
        # Try primary endpoint
        try {
            Write-Log -Message "Downloading agent from: $AgentDownloadUrl"
            Invoke-WebRequest -Uri $AgentDownloadUrl -OutFile $AgentPath -UseBasicParsing
            Write-Log -Message "Successfully downloaded agent to: $AgentPath"
            return $AgentPath
        }
        catch {
            Write-Log -Message "Failed to download from primary endpoint: $($_.Exception.Message)"
        }
        
        # Try private link endpoint
        try {
            $PrivateLinkUri = [System.UriBuilder]$AgentDownloadUrl
            $PrivateLinkUri.Host = "$($Claims.EndpointPoolId).$($PrivateLinkUri.Host)"
            $PrivateLinkUrl = $PrivateLinkUri.Uri.AbsoluteUri
            
            Write-Log -Message "Trying private link endpoint: $PrivateLinkUrl"
            Invoke-WebRequest -Uri $PrivateLinkUrl -OutFile $AgentPath -UseBasicParsing
            Write-Log -Message "Successfully downloaded agent from private link endpoint"
            return $AgentPath
        }
        catch {
            Write-Log -Category Error -Message "Failed to download from private link endpoint: $($_.Exception.Message)"
        }
        
        return $null
    }
    catch {
        Write-Log -Category Error -Message "Error getting latest agent installer: $($_.Exception.Message)"
        return $null
    }
}

function Get-InstallerFromUrl {
    param (
        [string]$ApiVersion = $script:ApiVersion,
        [string]$StorageSuffix = $script:StorageSuffix,
        [string]$ClientId = $script:UserAssignedIdentityClientId,
        [string]$Url,
        [string]$DestinationPath,
        [string]$DisplayName,
        [int]$MaxAttempts = 3,
        [int]$RetryDelaySeconds = 10,
        [int]$TimeoutSeconds = 120
    )

    $ProgressPreference = 'SilentlyContinue'
    For ($Attempt = 1; $Attempt -le $MaxAttempts; $Attempt++) {
        Try {
            $Headers = @{}

            # If URL is Azure Storage and we have a managed identity, authenticate
            if (-not [string]::IsNullOrEmpty($StorageSuffix) -and $Url -match $StorageSuffix -and -not [string]::IsNullOrEmpty($ClientId)) {
                Write-Log -Message "Authenticating to Azure Storage using managed identity"
                $StorageEndpoint = ($Url -split "://")[0] + "://" + ($Url -split "/")[2] + "/"
                $TokenUri = "http://169.254.169.254/metadata/identity/oauth2/token?api-version=$ApiVersion&resource=$StorageEndpoint&client_id=$ClientId"
                $AccessToken = ((Invoke-WebRequest -Headers @{Metadata = $true } -Uri $TokenUri -UseBasicParsing -TimeoutSec 30).Content | ConvertFrom-Json).access_token
                $Headers['x-ms-version'] = '2017-11-09'
                $Headers['Authorization'] = "Bearer $AccessToken"
            }

            Write-Log -Message "Downloading $DisplayName from: $Url (attempt $Attempt of $MaxAttempts)"
            Invoke-WebRequest -Uri $Url -OutFile $DestinationPath -Headers $Headers -UseBasicParsing -TimeoutSec $TimeoutSeconds
            Write-Log -Message "Successfully downloaded $DisplayName to: $DestinationPath"
            return $true
        }
        Catch {
            $FailureMessage = $_.Exception.Message
            Remove-Item -Path $DestinationPath -Force -ErrorAction SilentlyContinue
            If ($Attempt -eq $MaxAttempts) {
                Write-Log -Category Error -Message "Failed to download $DisplayName after $MaxAttempts attempts: $FailureMessage"
                return $false
            }

            Write-Log -Category Warning -Message "Download attempt $Attempt of $MaxAttempts for $DisplayName failed: $FailureMessage. Retrying in $RetryDelaySeconds seconds."
            Start-Sleep -Seconds $RetryDelaySeconds
        }
    }
}

function Wait-ForBootLoaderService {
    $ServiceName = 'RDAgentBootLoader'
    $MaxRetries = 18
    $RetryDelay = 10
    $RetryCount = 0
    
    while (-not (Get-Service $ServiceName -ErrorAction SilentlyContinue)) {
        if ($RetryCount -ge $MaxRetries) {
            $ErrorMsg = "Service $ServiceName not found after $MaxRetries retries"
            Write-Log -Category Error -Message $ErrorMsg
            throw $ErrorMsg
        }
        
        Write-Log -Message "Service $ServiceName not found. Retrying in $RetryDelay seconds (Retry $RetryCount of $MaxRetries)"
        Start-Sleep -Seconds $RetryDelay
        $RetryCount++
    }
    
    Write-Log -Message "Starting service: $ServiceName"
    Start-Service $ServiceName
    
    Write-Log -Message "Service $ServiceName started successfully"
}

function Get-SessionHostName {
    $Wmi = Get-WmiObject win32_computersystem
    
    if ($Wmi.Domain -eq 'WORKGROUP') {
        return $Wmi.DNSHostName
    }
    
    return "$($Wmi.DNSHostName).$($Wmi.Domain)"
}

Function ConvertFrom-JsonString {
    [CmdletBinding()]
    param (
        [string]$JsonString,
        [string]$Name,
        [switch]$SensitiveValues      
    )
    If ($JsonString -ne '[]' -and $null -ne $JsonString) {
        [array]$Array = $JsonString.replace('\', '') | ConvertFrom-Json
        If ($Array.Length -gt 0) {
            If ($SensitiveValues) { Write-Log -message "Array '$Name' has $($Array.Length) members" } Else { Write-Log -message "$($Name): '$($Array -join "', '")'" }
            Return $Array
        }
        Else {
            Return
        }            
    }
    Else {
        Return
    }    
}

Function Convert-GroupToSID {
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)]
        [string]$DomainName,

        [Parameter(Mandatory = $true)]
        [string]$GroupName
    )
    Begin {
        [string]$groupSID = ''
    }
    Process {
        Try {
            $groupSID = (New-Object System.Security.Principal.NTAccount("$GroupName")).Translate([System.Security.Principal.SecurityIdentifier]).Value
        }
        Catch {
            Try {
                $groupSID = (New-Object System.Security.Principal.NTAccount($DomainName, "$GroupName")).Translate([System.Security.Principal.SecurityIdentifier]).Value
            }
            Catch {
                Write-Error -Message "Failed to convert group name '$GroupName' to SID."
            }
        }
        Write-Output -InputObject $groupSID
    }
}

Function Set-RegistryValue {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Name,
        [Parameter()]
        [string]$Path,
        [Parameter()]
        [string]$PropertyType,
        [Parameter()]
        $Value
    )
    If (!(Test-Path -Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    $RemoteValue = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    If ($RemoteValue) {
        $CurrentValue = Get-ItemPropertyValue -Path $Path -Name $Name
        If ($Value -ne $CurrentValue) {
            Write-Log -message "Registry update: $Name = $Value (was: $CurrentValue)"
            Set-ItemProperty -Path $Path -Name $Name -Value $Value -Force | Out-Null
        }
    }
    Else {
        Write-Log -message "Registry create: $Name = $Value"
        New-ItemProperty -Path $Path -Name $Name -PropertyType $PropertyType -Value $Value -Force | Out-Null
    }
}

Function Set-LocalMachinePolicyValue {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Key,
        [Parameter(Mandatory = $true)]
        [string[]]$Name,
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [object]$Value,
        [Parameter(Mandatory = $false)]
        [ValidateSet('DWord', 'String')]
        [string]$Type = 'DWord',
        [Parameter(Mandatory = $false)]
        [string]$GroupPolicyRoot = "$env:SystemRoot\System32\GroupPolicy"
    )

    $Utf16 = [System.Text.Encoding]::Unicode
    $PolicyPath = Join-Path -Path $GroupPolicyRoot -ChildPath 'Machine\Registry.pol'
    $Entries = [System.Collections.Generic.List[hashtable]]::new()

    If (Test-Path -Path $PolicyPath) {
        $Raw = [System.IO.File]::ReadAllBytes($PolicyPath)
        If ($Raw.Length -lt 8 -or [System.Text.Encoding]::ASCII.GetString($Raw, 0, 4) -ne 'PReg') {
            Throw "Invalid Registry.pol header: $PolicyPath"
        }
        $Position = 8
        While ($Position -lt $Raw.Length) {
            If ($Position + 1 -ge $Raw.Length) { Break }
            If ($Raw[$Position] -ne 0x5B -or $Raw[$Position + 1] -ne 0x00) {
                $Position++
                Continue
            }
            $Position += 2
            $Start = $Position
            While ($Position + 1 -lt $Raw.Length -and -not ($Raw[$Position] -eq 0 -and $Raw[$Position + 1] -eq 0)) { $Position += 2 }
            $EntryKey = $Utf16.GetString($Raw, $Start, $Position - $Start)
            $Position += 4
            $Start = $Position
            While ($Position + 1 -lt $Raw.Length -and -not ($Raw[$Position] -eq 0 -and $Raw[$Position + 1] -eq 0)) { $Position += 2 }
            $EntryName = $Utf16.GetString($Raw, $Start, $Position - $Start)
            $Position += 4
            $EntryType = [BitConverter]::ToUInt32($Raw, $Position)
            $Position += 6
            $EntrySize = [BitConverter]::ToUInt32($Raw, $Position)
            $Position += 6
            $EntryData = If ($EntrySize -gt 0) { [byte[]]$Raw[$Position..($Position + $EntrySize - 1)] } Else { [byte[]]@() }
            $Position += $EntrySize + 2
            $Entries.Add(@{ Key = $EntryKey; Name = $EntryName; Type = $EntryType; Data = $EntryData })
        }
    }

    $EntryType = If ($Type -eq 'DWord') { [uint32]4 } Else { [uint32]1 }
    $EntryData = If ($Type -eq 'DWord') {
        [BitConverter]::GetBytes([uint32]$Value)
    }
    Else {
        $Utf16.GetBytes("$Value`0")
    }
    ForEach ($ValueName in $Name) {
        @($Entries | Where-Object { $_.Key -ieq $Key -and $_.Name -ieq $ValueName }) | ForEach-Object { $Entries.Remove($_) | Out-Null }
        $Entries.Add(@{ Key = $Key; Name = $ValueName; Type = $EntryType; Data = $EntryData })
    }

    $Stream = [System.IO.MemoryStream]::new()
    $Writer = [System.IO.BinaryWriter]::new($Stream)
    Try {
        $Writer.Write([System.Text.Encoding]::ASCII.GetBytes('PReg'))
        $Writer.Write([uint32]1)
        ForEach ($Entry in $Entries) {
            $Writer.Write([byte[]](0x5B, 0x00))
            $Writer.Write($Utf16.GetBytes($Entry.Key))
            $Writer.Write([byte[]](0x00, 0x00, 0x3B, 0x00))
            $Writer.Write($Utf16.GetBytes($Entry.Name))
            $Writer.Write([byte[]](0x00, 0x00, 0x3B, 0x00))
            $Writer.Write([uint32]$Entry.Type)
            $Writer.Write([byte[]](0x3B, 0x00))
            $Writer.Write([uint32]$Entry.Data.Length)
            $Writer.Write([byte[]](0x3B, 0x00))
            If ($Entry.Data.Length -gt 0) { $Writer.Write([byte[]]$Entry.Data) }
            $Writer.Write([byte[]](0x5D, 0x00))
        }
        $Writer.Flush()
        $Bytes = $Stream.ToArray()
    }
    Finally {
        $Writer.Dispose()
        $Stream.Dispose()
    }

    $PolicyDirectory = Split-Path -Path $PolicyPath -Parent
    If (-not (Test-Path -Path $PolicyDirectory)) { New-Item -Path $PolicyDirectory -ItemType Directory -Force | Out-Null }
    $TemporaryPath = "$PolicyPath.tmp"
    [System.IO.File]::WriteAllBytes($TemporaryPath, $Bytes)
    If ((Get-Item -Path $TemporaryPath).Length -ne $Bytes.Length) {
        Remove-Item -Path $TemporaryPath -Force -ErrorAction SilentlyContinue
        Throw "Registry.pol verification failed: $TemporaryPath"
    }
    Move-Item -Path $TemporaryPath -Destination $PolicyPath -Force

    $GptPath = Join-Path -Path $GroupPolicyRoot -ChildPath 'gpt.ini'
    $ExistingGpt = If (Test-Path -Path $GptPath) { Get-Content -Path $GptPath -Raw } Else { '' }
    $MachineVersion = [uint16]1
    $UserVersion = [uint16]0
    If ($ExistingGpt -match 'Version\s*=\s*(\d+)') {
        $CurrentVersion = [uint32]$Matches[1]
        $MachineVersion = [uint16]($CurrentVersion -band 0xFFFF)
        $UserVersion = [uint16](($CurrentVersion -shr 16) -band 0xFFFF)
    }
    $MachineVersion++
    $CombinedVersion = ([uint32]$UserVersion -shl 16) -bor [uint32]$MachineVersion
    $RegistryCse = '{35378EAC-683F-11D2-A89A-00C04FBBCFA2}'
    $MachineAdministrativeTemplates = '{D02B1F72-3407-48AE-BA88-E8213C6761F1}'
    $MachineExtensions = If ($ExistingGpt -match 'gPCMachineExtensionNames\s*=\s*(.+)') { $Matches[1].Trim() } Else { '' }
    If ($MachineExtensions -notlike "*$RegistryCse*") { $MachineExtensions += "[$RegistryCse$MachineAdministrativeTemplates]" }
    $UserExtensions = If ($ExistingGpt -match 'gPCUserExtensionNames\s*=\s*(.+)') { $Matches[1].Trim() } Else { '' }
    $GptContent = "[General]`r`n"
    If ($MachineExtensions) { $GptContent += "gPCMachineExtensionNames=$MachineExtensions`r`n" }
    If ($UserExtensions) { $GptContent += "gPCUserExtensionNames=$UserExtensions`r`n" }
    $GptContent += "Version=$CombinedVersion`r`n"
    [System.IO.File]::WriteAllText($GptPath, $GptContent, [System.Text.Encoding]::ASCII)
    Write-Log -Message "Local Group Policy update: $($Name.Count) $Type value(s) under $Key"
}

#endregion Helper Functions

#region FSLogix Redirections XML Templates

$redirectionsXMLStart = @'
<?xml version="1.0" encoding="UTF-8"?>
<FrxProfileFolderRedirection ExcludeCommonFolders="0">
<Excludes>
'@

$redirectionsXMLExcludesTeams = @'
<Exclude Copy="0">AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\Logs</Exclude>
<Exclude Copy="0">AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\PerfLog</Exclude>
<Exclude Copy="0">AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\EBWebView\WV2Profile_tfw\GPUCache</Exclude>
<Exclude Copy="0">AppData\Local\Packages\Microsoft.Windows.StartMenuExperienceHost_cw5n1h2txyewy\TempState</Exclude>
'@

$redirectionsXMLExcludesAzCLI = @'
<Exclude Copy="0">.Azure</Exclude>
'@

$redirectionsXMLEnd = @'
</Excludes>
<Includes>
</Includes>
</FrxProfileFolderRedirection>
'@

#endregion FSLogix Redirections XML Templates

function Set-StorageAccountCredential {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$TargetName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$UserName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Password
    )

    if (-not ('FederalAVD.StorageCredential' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace FederalAVD
{
    public static class StorageCredential
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct Credential
        {
            public uint Flags;
            public uint Type;
            public string TargetName;
            public string Comment;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
            public uint CredentialBlobSize;
            public IntPtr CredentialBlob;
            public uint Persist;
            public uint AttributeCount;
            public IntPtr Attributes;
            public string TargetAlias;
            public string UserName;
        }

        [DllImport("advapi32.dll", EntryPoint = "CredWriteW", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CredWrite(ref Credential credential, uint flags);

        public static void Write(string targetName, string userName, string password)
        {
            if (String.IsNullOrEmpty(targetName) || String.IsNullOrEmpty(userName) || String.IsNullOrEmpty(password))
                throw new ArgumentException("Credential target, user name and password must not be empty.");
            if (password.Length > 1280)
                throw new ArgumentException("Credential password exceeds the Windows credential size limit.");

            IntPtr passwordBuffer = Marshal.StringToCoTaskMemUni(password);
            try
            {
                Credential credential = new Credential();
                credential.Type = 2; // CRED_TYPE_DOMAIN_PASSWORD: used by SMB authentication.
                credential.TargetName = targetName;
                credential.UserName = userName;
                credential.CredentialBlobSize = (uint)(password.Length * 2);
                credential.CredentialBlob = passwordBuffer;
                credential.Persist = 2; // CRED_PERSIST_LOCAL_MACHINE: same identity, across logon sessions.

                if (!CredWrite(ref credential, 0))
                {
                    int error = Marshal.GetLastWin32Error();
                    throw new Win32Exception(error, "Writing the storage credential failed (Win32 error " + error + ").");
                }
            }
            finally
            {
                Marshal.ZeroFreeCoTaskMemUnicode(passwordBuffer);
            }
        }
    }
}
'@
    }

    [FederalAVD.StorageCredential]::Write($TargetName, $UserName, $Password)
}

#region Main Script

try {
    Write-Log -Message '========================================='
    Write-Log -Message 'AVD Session Host Initialization Starting'
    Write-Log -Message '========================================='
    
    Write-Log -Message "TimeZone=$TimeZone | ConfigureFSLogix=$ConfigureFSLogix | AmdVmSize=$AmdVmSize | NvidiaVmSize=$NvidiaVmSize"
    Write-Log -Message "AADJoin=$AADJoin | AgentBootLoaderUrl=$AgentBootLoaderUrl$(if ($AgentUrl) { " | AgentUrl=$AgentUrl" })$(if ($MdmId) { " | MdmId=$MdmId" })"
    [bool]$ConfigureFSLogixBool = [System.Convert]::ToBoolean($ConfigureFSLogix)
    
    #region Phase 1: Session Host Configuration
    
    Write-Log -Message ''
    Write-Log -Message '========================================='
    Write-Log -Message 'Phase 1: Session Host Configuration'
    Write-Log -Message '========================================='
    
    # Configure Time Zone
    Set-TimeZone -Id "$TimeZone"
    Write-Log -Message "Time Zone set to: $TimeZone"

    if ($EnableIPv6 -eq 'true') {
        # Non-ADMX machine setting: 0x20 prefers IPv4 without disabling IPv6; restart required.
        # https://learn.microsoft.com/troubleshoot/windows-server/networking/configure-ipv6-in-windows
        $ipv6ParametersPath = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
        New-Item -Path $ipv6ParametersPath -Force -ErrorAction Stop | Out-Null
        New-ItemProperty -Path $ipv6ParametersPath -Name 'DisabledComponents' -PropertyType DWord -Value 0x20 -Force -ErrorAction Stop | Out-Null
        Write-Log -Message 'IPv4 preference configured with IPv6 enabled (DisabledComponents=0x20). Restart the session host for this setting to take effect; initialization does not restart it.'
    }
    
    # Initialize registry settings array
    $RegSettings = New-Object System.Collections.ArrayList
    
    # Enable Time Zone Redirection
    Set-LocalMachinePolicyValue -Key 'Software\Policies\Microsoft\Windows NT\Terminal Services' -Name 'fEnableTimeZoneRedirection' -Value 1
    
    # Add GPU Settings if applicable
    if ($AmdVmSize -eq 'true' -or $NvidiaVmSize -eq 'true') {
        Write-Log -Message "Adding GPU Settings"
        Set-LocalMachinePolicyValue -Key 'Software\Policies\Microsoft\Windows NT\Terminal Services' -Name 'bEnumerateHWBeforeSW' -Value 1
        Set-LocalMachinePolicyValue -Key 'Software\Policies\Microsoft\Windows NT\Terminal Services' -Name 'AVC444ModePreferred' -Value 1
        Set-LocalMachinePolicyValue -Key 'Software\Policies\Microsoft\Windows NT\Terminal Services' -Name 'AVChardwareEncodePreferred' -Value 1
    }

    # Cloud Kerberos ticket retrieval is shared by Entra Kerberos storage access and the
    # Entra Kerberos server-object flow for on-premises resources. Microsoft documents this
    # direct machine registry setting as an alternative to configuring the Group Policy.
    If ($EnableCloudKerberosTicketRetrieval -eq 'true' -or $IdentitySolution -match 'EntraKerberos') {
        Write-Log -message "Enabling Cloud Kerberos ticket retrieval"
        Set-RegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters' -Name 'CloudKerberosTicketRetrievalEnabled' -PropertyType 'DWord' -Value 1

        $CloudKerberosServices = @(
            @{ Name = 'WinHttpAutoProxySvc'; StartupType = 'Manual' }
            @{ Name = 'iphlpsvc'; StartupType = 'Automatic' }
        )
        ForEach ($CloudKerberosService in $CloudKerberosServices) {
            $Service = Get-Service -Name $CloudKerberosService.Name -ErrorAction Stop
            If ($Service.StartType -ne $CloudKerberosService.StartupType) {
                Set-Service -Name $CloudKerberosService.Name -StartupType $CloudKerberosService.StartupType -ErrorAction Stop
            }
            If ($Service.Status -ne 'Running') {
                Start-Service -Name $CloudKerberosService.Name -ErrorAction Stop
            }
        }
    }
    
    # Configure FSLogix if specified
    If ($ConfigureFSLogixBool) {
        Write-Log -Message ''
        Write-Log -Message 'Configuring FSLogix'
        Write-Log -Message "IdentitySolution: $IdentitySolution"
        
        $CloudCacheBool = $ContainerType -like '*CloudCache*'
        $ProfileShareName = 'profile-containers'
        $OfficeShareName = if ($ContainerType -like '*Office*') { 'office-containers' } else { $null }
        Write-Log -Message "ContainerType: $ContainerType"
        Write-Log -Message "CloudCache: $CloudCacheBool"
        
        Write-Log -message "ProfileShareName: $ProfileShareName"
        Write-Log -message "OfficeShareName: $OfficeShareName"
        Write-Log -message "StorageService: $StorageService"
        
        if ($SizeInMBs -ne '' -and $null -ne $SizeInMBs) {
            [int]$SizeInMBsInt = $SizeInMBs
            Write-Log -message "SizeInMBs: $SizeInMBsInt"
        }
        Else {
            [int]$SizeInMBsInt = 30000
            Write-Log -message "SizeInMBs not specified. Defaulting to: $SizeInMBsInt"
        }
        
        $AzCLIInstalled = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match 'Azure CLI' } | Select-Object -First 1
        $TeamsInstalled = Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq 'MSTeams' }
        
        # Create Array Lists for storage paths
        [System.Collections.ArrayList]$LocalProfileContainerPaths = @()
        [System.Collections.ArrayList]$LocalCloudCacheProfileContainerPaths = @()
        [System.Collections.ArrayList]$LocalOfficeContainerPaths = @()
        [System.Collections.ArrayList]$LocalCloudCacheOfficeContainerPaths = @()
        [System.Collections.ArrayList]$RemoteProfileContainerPaths = @()
        [System.Collections.ArrayList]$RemoteCloudCacheProfileContainerPaths = @()
        [System.Collections.ArrayList]$RemoteOfficeContainerPaths = @()
        [System.Collections.ArrayList]$RemoteCloudCacheOfficeContainerPaths = @()
        
        # Process storage accounts based on service type
        switch ($StorageService) {
            'AzureFiles' {
                Write-Log -message "Gathering Azure Files Storage Account Parameters"
                [array]$OSSGroupsArray = @(ConvertFrom-JsonString -JsonString $OSSGroups -Name 'OSSGroups')
                [array]$LocalProfileStorageAccountNamesArray = @(ConvertFrom-JsonString -JsonString $LocalProfileStorageAccountNames -Name 'LocalProfileStorageAccountNames')

                if ($CloudCacheBool -and $LocalProfileStorageAccountNamesArray.Count -gt 1 -and $OSSGroupsArray.Count -eq 0) {
                    throw 'FSLogix Cloud Cache with more than one local Profile storage account requires one Object Specific Settings group per account. Permission-based sharding cannot be used with Cloud Cache.'
                }
                [array]$LocalProfileStorageAccountKeysArray = @(ConvertFrom-JsonString -JsonString $LocalProfileStorageAccountKeys -Name 'LocalProfileStorageAccountKeys' -SensitiveValues)
                [array]$RemoteProfileStorageAccountNamesArray = @(ConvertFrom-JsonString -JsonString $RemoteProfileStorageAccountNames -Name 'RemoteProfileStorageAccountNames')
                [array]$RemoteProfileStorageAccountKeysArray = @(ConvertFrom-JsonString -JsonString $RemoteProfileStorageAccountKeys -Name 'RemoteProfileStorageAccountKeys' -SensitiveValues)
                [array]$LocalOfficeStorageAccountNamesArray = @(ConvertFrom-JsonString -JsonString $LocalOfficeStorageAccountNames -Name 'LocalOfficeStorageAccountNames')
                [array]$LocalOfficeStorageAccountKeysArray = @(ConvertFrom-JsonString -JsonString $LocalOfficeStorageAccountKeys -Name 'LocalOfficeStorageAccountKeys' -SensitiveValues)
                [array]$RemoteOfficeStorageAccountNamesArray = @(ConvertFrom-JsonString -JsonString $RemoteOfficeStorageAccountNames -Name 'RemoteOfficeStorageAccountNames')
                [array]$RemoteOfficeStorageAccountKeysArray = @(ConvertFrom-JsonString -JsonString $RemoteOfficeStorageAccountKeys -Name 'RemoteOfficeStorageAccountKeys' -SensitiveValues)

                if ($OfficeShareName) {
                    if ($LocalOfficeStorageAccountNamesArray.Count -ne $LocalProfileStorageAccountNamesArray.Count -or
                        $LocalOfficeStorageAccountNamesArray.Count -eq 0 -or
                        $RemoteOfficeStorageAccountNamesArray.Count -ne $RemoteProfileStorageAccountNamesArray.Count) {
                        throw 'Office containers require separate local and remote Azure Files accounts paired with the Profile accounts in shard order.'
                    }
                    $profileNames = @($LocalProfileStorageAccountNamesArray) + @($RemoteProfileStorageAccountNamesArray)
                    $officeNames = @($LocalOfficeStorageAccountNamesArray) + @($RemoteOfficeStorageAccountNamesArray)
                    if (($RemoteProfileStorageAccountNamesArray.Count -gt 0 -and
                            $RemoteProfileStorageAccountNamesArray.Count -ne $LocalProfileStorageAccountNamesArray.Count) -or
                        ($OSSGroupsArray.Count -gt 0 -and $OSSGroupsArray.Count -ne $LocalProfileStorageAccountNamesArray.Count)) {
                        throw 'Office shards require matching local, remote and Object Specific Settings group counts.'
                    }
                    if (@($officeNames | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique).Count -ne $officeNames.Count) {
                        throw 'Each Office shard requires a distinct storage account.'
                    }
                    if (@($officeNames | Where-Object { $_ -in $profileNames }).Count -gt 0) {
                        throw 'Profile and Office containers must use different Azure Files storage accounts.'
                    }
                }
                elseif ($LocalOfficeStorageAccountNamesArray.Count -gt 0 -or $RemoteOfficeStorageAccountNamesArray.Count -gt 0) {
                    throw 'Office storage accounts were supplied but Office containers are disabled.'
                }
                foreach ($accountSet in @(
                    @{ Names = $LocalProfileStorageAccountNamesArray; Keys = $LocalProfileStorageAccountKeysArray }
                    @{ Names = $RemoteProfileStorageAccountNamesArray; Keys = $RemoteProfileStorageAccountKeysArray }
                    @{ Names = $LocalOfficeStorageAccountNamesArray; Keys = $LocalOfficeStorageAccountKeysArray }
                    @{ Names = $RemoteOfficeStorageAccountNamesArray; Keys = $RemoteOfficeStorageAccountKeysArray }
                )) {
                    if ($accountSet.Keys.Count -gt 0 -and $accountSet.Keys.Count -ne $accountSet.Names.Count) {
                        throw 'Each supplied Azure Files account-key collection must match its account-name collection.'
                    }
                }
                if ($OfficeShareName -and (
                    ($LocalProfileStorageAccountKeysArray.Count -gt 0) -ne ($LocalOfficeStorageAccountKeysArray.Count -gt 0) -or
                    ($RemoteProfileStorageAccountKeysArray.Count -gt 0) -ne ($RemoteOfficeStorageAccountKeysArray.Count -gt 0))) {
                    throw 'Storage-key authentication requires a key for each paired Profile and Office account.'
                }
                
                # Process Local Storage Accounts
                Write-Log -message "Processing Local Storage Accounts"
                For ($i = 0; $i -lt $LocalProfileStorageAccountNamesArray.Count; $i++) {
                    $SAFQDN = "$($LocalProfileStorageAccountNamesArray[$i]).file.$StorageSuffix"
                    Write-Log -message "Local storage [$i]: $SAFQDN"

                    $LocalProfileContainerPaths.Add("\\$($SAFQDN)\$($ProfileShareName)") | Out-Null
                    $LocalCloudCacheProfileContainerPaths.Add("type=smb,connectionString=\\$($SAFQDN)\$($ProfileShareName)") | Out-Null
                }
                
                # Process Remote Storage Accounts
                If ($RemoteProfileStorageAccountNamesArray.Count -gt 0) {
                    Write-Log -message "Processing Remote Storage Accounts"
                    For ($i = 0; $i -lt $RemoteProfileStorageAccountNamesArray.Count; $i++) {
                        $SAFQDN = "$($RemoteProfileStorageAccountNamesArray[$i]).file.$StorageSuffix"
                        Write-Log -message "Remote storage [$i]: $SAFQDN"

                        $RemoteProfileContainerPaths.Add("\\$($SAFQDN)\$($ProfileShareName)") | Out-Null
                        $RemoteCloudCacheProfileContainerPaths.Add("type=smb,connectionString=\\$($SAFQDN)\$($ProfileShareName)") | Out-Null
                    }
                }
                # Machine VHD Locations / CCD Locations retain their supported MULTI_SZ encoding.
                # https://learn.microsoft.com/fslogix/reference-configuration-settings
                foreach ($name in $LocalOfficeStorageAccountNamesArray) {
                    $SAFQDN = "$name.file.$StorageSuffix"
                    $LocalOfficeContainerPaths.Add("\\$SAFQDN\$OfficeShareName") | Out-Null
                    $LocalCloudCacheOfficeContainerPaths.Add("type=smb,connectionString=\\$SAFQDN\$OfficeShareName") | Out-Null
                }
                foreach ($name in $RemoteOfficeStorageAccountNamesArray) {
                    $SAFQDN = "$name.file.$StorageSuffix"
                    $RemoteOfficeContainerPaths.Add("\\$SAFQDN\$OfficeShareName") | Out-Null
                    $RemoteCloudCacheOfficeContainerPaths.Add("type=smb,connectionString=\\$SAFQDN\$OfficeShareName") | Out-Null
                }
            }
            'AzureNetAppFiles' {
                Write-Log -message "Gathering Azure NetApp Files Storage Account Parameters"
                [array]$LocalNetAppServersArray = @(ConvertFrom-JsonString -JsonString $LocalNetAppServers -Name 'LocalNetAppServers')
                [array]$RemoteNetAppServersArray = @(ConvertFrom-JsonString -JsonString $RemoteNetAppServers -Name 'RemoteNetAppServers')
                
                Write-Log -message "Local NetApp: $($LocalNetAppServersArray[0])"
                $LocalProfileContainerPaths.Add("\\$($LocalNetAppServersArray[0])\$($ProfileShareName)") | Out-Null
                $LocalCloudCacheProfileContainerPaths.Add("type=smb,connectionString=\\$($LocalNetAppServersArray[0])\$($ProfileShareName)") | Out-Null
                
                If ($LocalNetAppServersArray.Length -gt 1 -and $OfficeShareName) {            
                    $LocalOfficeContainerPaths.Add("\\$($LocalNetAppServersArray[1])\$($OfficeShareName)") | Out-Null
                    $LocalCloudCacheOfficeContainerPaths.Add("type=smb,connectionString=\\$($LocalNetAppServersArray[1])\$($OfficeShareName)") | Out-Null
                }
                
                If ($RemoteNetAppServersArray.Count -gt 0) {
                    Write-Log -message "Remote NetApp: $($RemoteNetAppServersArray[0])"
                    $RemoteProfileContainerPaths.Add("\\$($RemoteNetAppServersArray[0])\$($ProfileShareName)") | Out-Null
                    $RemoteCloudCacheProfileContainerPaths.Add("type=smb,connectionString=\\$($RemoteNetAppServersArray[0])\$($ProfileShareName)") | Out-Null
                    
                    If ($RemoteNetAppServersArray.Length -gt 1 -and $OfficeShareName) {
                        $RemoteOfficeContainerPaths.Add("\\$($RemoteNetAppServersArray[1])\$($OfficeShareName)") | Out-Null
                        $RemoteCloudCacheOfficeContainerPaths.Add("type=smb,connectionString=\\$($RemoteNetAppServersArray[1])\$($OfficeShareName)") | Out-Null
                    }        
                }
            }
        }
        
        # Add Common FSLogix Registry Settings
        $RegSettings.Add([PSCustomObject]@{ Name = 'CleanupInvalidSessions'; Path = 'HKLM:\SOFTWARE\FSLogix\Apps'; PropertyType = 'DWord'; Value = 1 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'Enabled'; Path = 'HKLM:\SOFTWARE\Fslogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'DeleteLocalProfileWhenVHDShouldApply'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'FlipFlopProfileDirectoryName'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'PreventLoginWithFailure'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'PreventLoginWithTempProfile'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'ReAttachIntervalSeconds'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 15 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'ReAttachRetryCount'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 3 })
        $RegSettings.Add([PSCustomObject]@{ Name = 'SizeInMBs'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = $SizeInMBsInt })
        $RegSettings.Add([PSCustomObject]@{ Name = 'VolumeType'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'String'; Value = 'VHDX' })

        If ($LocalProfileStorageAccountKeysArray.Count -gt 0) {
            $RegSettings.Add([PSCustomObject]@{Name = 'AccessNetworkAsComputerObject'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        }
        
        if ($CloudCacheBool -eq $True) {
            # Microsoft's Cloud Cache examples recommend 1 to block sign-in without a healthy provider; PreventLoginWithFailure and PreventLoginWithTempProfile provide the user experience.
            $RegSettings.Add([PSCustomObject]@{ Name = 'HealthyProvidersRequiredForRegister'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'ClearCacheOnLogoff'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'DWord'; Value = 1 })
        }
        
        # Office Container Settings
        If ($LocalOfficeContainerPaths.Count -gt 0) {
            $RegSettings.Add([PSCustomObject]@{ Name = 'Enabled'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })   
            $RegSettings.Add([PSCustomObject]@{ Name = 'FlipFlopProfileDirectoryName'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'LockedRetryCount'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 3 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'LockedRetryInterval'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 15 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'PreventLoginWithFailure'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'PreventLoginWithTempProfile'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })    
            $RegSettings.Add([PSCustomObject]@{ Name = 'ReAttachIntervalSeconds'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 15 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'ReAttachRetryCount'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 3 })
            $RegSettings.Add([PSCustomObject]@{ Name = 'SizeInMBs'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = $SizeInMBsInt })
            $RegSettings.Add([PSCustomObject]@{ Name = 'VolumeType'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'String'; Value = 'VHDX' })

            If ($LocalOfficeStorageAccountKeysArray.Count -gt 0) {
                $RegSettings.Add([PSCustomObject]@{ Name = 'AccessNetworkAsComputerObject'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })
            }
            
            If ($CloudCacheBool -eq $True) {
                $RegSettings.Add([PSCustomObject]@{ Name = 'HealthyProvidersRequiredForRegister'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })
                $RegSettings.Add([PSCustomObject]@{ Name = 'ClearCacheOnLogoff'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'DWord'; Value = 1 })
            }   
        }
        
        # Object Specific Settings or Standard VHDLocations/CCDLocations
        If ($OSSGroupsArray.Count -gt 0) {
            Write-Log -message "Adding Object Specific Settings"
            $DomainName = Get-CimInstance -ClassName Win32_ComputerSystem | Select-Object -ExpandProperty Domain
            Write-Log -message "DomainName: $DomainName"
            
            For ($i = 0; $i -lt $OSSGroupsArray.Count; $i++) {
                Write-Log -message "Getting SID for $($OSSGroupsArray[$i])"        
                $OSSGroupSID = Convert-GroupToSID -DomainName $DomainName -GroupName $OSSGroupsArray[$i]
                [string]$LocalProfileContainerPath = $LocalProfileContainerPaths[$i]
                [string]$LocalCloudCacheProfileContainerPath = $LocalCloudCacheProfileContainerPaths[$i]

                If ($RemoteProfileContainerPaths.Count -gt 0) {
                    [string]$RemoteProfileContainerPath = $RemoteProfileContainerPaths[$i]
                    [string]$RemoteCloudCacheProfileContainerPath = $RemoteCloudCacheProfileContainerPaths[$i]
                    [array]$ProfileContainerPathsForGroup = @($LocalProfileContainerPath, $RemoteProfileContainerPath)
                    [array]$CloudCacheProfileContainerPathsForGroup = @($LocalCloudCacheProfileContainerPath, $RemoteCloudCacheProfileContainerPath)
                }
                Else {
                    [array]$ProfileContainerPathsForGroup = @($LocalProfileContainerPath)
                    [array]$CloudCacheProfileContainerPathsForGroup = @($LocalCloudCacheProfileContainerPath)
                }

                If ($CloudCacheBool -eq $True) {
                    Write-Log -message "Adding Cloud Cache Profile Container Settings: $OSSGroupSID : '$($CloudCacheProfileContainerPathsForGroup -join "', '")'"
                    $RegSettings.Add([PSCustomObject]@{ Name = 'CCDLocations'; Path = "HKLM:\SOFTWARE\FSLogix\Profiles\ObjectSpecific\$OSSGroupSID"; PropertyType = 'MultiString'; Value = $CloudCacheProfileContainerPathsForGroup })
                }
                Else {
                    Write-Log -message "Adding Profile Container Settings: $OSSGroupSID : '$($ProfileContainerPathsForGroup -join "', '")'"
                    $RegSettings.Add([PSCustomObject]@{ Name = 'VHDLocations'; Path = "HKLM:\SOFTWARE\FSLogix\Profiles\ObjectSpecific\$OSSGroupSID"; PropertyType = 'MultiString'; Value = $ProfileContainerPathsForGroup })
                }   

                If ($LocalOfficeContainerPaths.Count -gt 0) {
                    [string]$LocalOfficeContainerPath = $LocalOfficeContainerPaths[$i]
                    [string]$LocalCloudCacheOfficeContainerPath = $LocalCloudCacheOfficeContainerPaths[$i]
                    
                    If ($RemoteOfficeContainerPaths.Count -gt 0) {
                        [string]$RemoteOfficeContainerPath = $RemoteOfficeContainerPaths[$i]
                        [string]$RemoteCloudCacheOfficeContainerPath = $RemoteCloudCacheOfficeContainerPaths[$i]
                        [array]$OfficeContainerPathsForGroup = @($LocalOfficeContainerPath, $RemoteOfficeContainerPath)
                        [array]$CloudCacheOfficeContainerPathsForGroup = @($LocalCloudCacheOfficeContainerPath, $RemoteCloudCacheOfficeContainerPath)
                    }
                    Else {
                        [array]$OfficeContainerPathsForGroup = @($LocalOfficeContainerPath)
                        [array]$CloudCacheOfficeContainerPathsForGroup = @($LocalCloudCacheOfficeContainerPath)
                    }
                    
                    If ($CloudCacheBool -eq $True) {
                        Write-Log -message "Adding Cloud Cache Office Container Settings: $OSSGroupSID : '$($CloudCacheOfficeContainerPathsForGroup -join "', '")'"
                        $RegSettings.Add([PSCustomObject]@{ Name = 'CCDLocations'; Path = "HKLM:\SOFTWARE\Policies\FSLogix\ODFC\ObjectSpecific\$OSSGroupSID"; PropertyType = 'MultiString'; Value = $CloudCacheOfficeContainerPathsForGroup })
                    }
                    Else {
                        Write-Log -message "Adding Office Container Settings: $OSSGroupSID : '$($OfficeContainerPathsForGroup -join "', '")'"
                        $RegSettings.Add([PSCustomObject]@{ Name = 'VHDLocations'; Path = "HKLM:\SOFTWARE\Policies\FSLogix\ODFC\ObjectSpecific\$OSSGroupSID"; PropertyType = 'MultiString'; Value = $OfficeContainerPathsForGroup })
                    }
                }  
            }          
        }
        Else {
            # No OSS Groups, use standard VHDLocations/CCDLocations
            If ($RemoteProfileContainerPaths.Count -gt 0) {
                $ProfileContainerPaths = $LocalProfileContainerPaths + $RemoteProfileContainerPaths
                $CloudCacheProfileContainerPaths = $LocalCloudCacheProfileContainerPaths + $RemoteCloudCacheProfileContainerPaths
            }
            Else {
                $ProfileContainerPaths = $LocalProfileContainerPaths
                $CloudCacheProfileContainerPaths = $LocalCloudCacheProfileContainerPaths
            }
            
            If ($CloudCacheBool -eq $True) {
                Write-Log -message "Adding Cloud Cache Profile Container Settings: '$($CloudCacheProfileContainerPaths -join "', '")'"   
                $RegSettings.Add([PSCustomObject]@{ Name = 'CCDLocations'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'MultiString'; Value = $CloudCacheProfileContainerPaths })             
            }
            Else {
                Write-Log -message "Adding Profile Container Settings: '$($ProfileContainerPaths -join "', '")'"
                $RegSettings.Add([PSCustomObject]@{ Name = 'VHDLocations'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'MultiString'; Value = $ProfileContainerPaths })
            }
            
            If ($LocalOfficeContainerPaths.Count -gt 0) {
                If ($RemoteOfficeContainerPaths.Count -gt 0) {
                    $OfficeContainerPaths = $LocalOfficeContainerPaths + $RemoteOfficeContainerPaths
                    $CloudCacheOfficeContainerPaths = $LocalCloudCacheOfficeContainerPaths + $RemoteCloudCacheOfficeContainerPaths
                }
                Else {
                    $OfficeContainerPaths = $LocalOfficeContainerPaths
                    $CloudCacheOfficeContainerPaths = $LocalCloudCacheOfficeContainerPaths
                }
                
                If ($CloudCacheBool -eq $True) {
                    Write-Log -message "Adding Cloud Cache Office Container Settings: '$($CloudCacheOfficeContainerPaths -join "', '")'"
                    $RegSettings.Add([PSCustomObject]@{ Name = 'CCDLocations'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'MultiString'; Value = $CloudCacheOfficeContainerPaths })
                }
                Else {
                    Write-Log -message "Adding Office Container Settings: '$($OfficeContainerPaths -join "', '")'"
                    $RegSettings.Add([PSCustomObject]@{ Name = 'VHDLocations'; Path = 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'; PropertyType = 'MultiString'; Value = $OfficeContainerPaths })
                }
            }    
        }
        
        # FSLogix Redirections for Teams and Az CLI
        If ($TeamsInstalled -or $AzCLIInstalled) {
            $customRedirFolder = "$env:ProgramData\FSLogix_CustomRedirections"
            Write-Log -message "Creating custom redirections.xml file in $customRedirFolder"
            If (-not (Test-Path $customRedirFolder )) {
                New-Item -Path $customRedirFolder -ItemType Directory -Force | Out-Null
            }
            $customRedirFilePath = "$customRedirFolder\redirections.xml"
            $redirectionsXMLContent = $redirectionsXMLStart
            if ($AzCLIInstalled) {
                $redirectionsXMLContent = $redirectionsXMLContent + "`n" + $redirectionsXMLExcludesAzCLI
            }
            if ($TeamsInstalled) {
                $redirectionsXMLContent = $redirectionsXMLContent + "`n" + $redirectionsXMLExcludesTeams
            }
            $redirectionsXMLContent = $redirectionsXMLContent + "`n" + $redirectionsXMLEnd
            $redirectionsXMLContent | Out-File -FilePath $customRedirFilePath -Encoding unicode
            
            $RegSettings.Add([PSCustomObject]@{ Name = 'RedirXMLSourceFolder'; Path = 'HKLM:\SOFTWARE\FSLogix\Profiles'; PropertyType = 'String'; Value = $customRedirFolder })
        }
        
        # Non-ADMX: load Entra credential and software private-key material from the roaming
        # FSLogix profile. This is profile-roaming behavior, not an Azure Files or Kerberos control.
        # https://learn.microsoft.com/fslogix/how-to-configure-profile-container-entra-id-hybrid
        If ($IdentitySolution -in @('EntraId', 'EntraKerberos-Hybrid', 'EntraKerberos-CloudOnly')) {
            Write-Log -message "Adding Entra Load Cred Key From Profile Setting"
            $RegSettings.Add([PSCustomObject]@{ Name = 'LoadCredKeyFromProfile'; Path = 'HKLM:\Software\Policies\Microsoft\AzureADAccount'; PropertyType = 'DWord'; Value = 1 })
        }

        # Preserve the existing EntraId credential-storage policy setup before writing keys.
        # Domain/MDM policy may override local configuration; policy changes may require a restart.
        If ($IdentitySolution -eq 'EntraId') {
            Write-Log -message "EntraId identity with storage keys detected - setting 'DisableDomainCreds' to 0 (Disabled) via secedit so FSLogix storage key credentials can be stored in Credential Manager."
            $seceditInf = Join-Path -Path $env:TEMP -ChildPath 'avd-disable-domain-creds.inf'
            $seceditDb  = Join-Path -Path $env:TEMP -ChildPath 'avd-disable-domain-creds.sdb'
            $seceditLog = Join-Path -Path $env:TEMP -ChildPath 'avd-disable-domain-creds.log'
            $infLines = @(
                '[Unicode]'
                'Unicode=yes'
                '[Version]'
                'signature="$CHICAGO$"'
                'Revision=1'
                '[Registry Values]'
                'MACHINE\System\CurrentControlSet\Control\Lsa\DisableDomainCreds=4,0'
            )
            [System.IO.File]::WriteAllLines($seceditInf, $infLines, [System.Text.Encoding]::Unicode)
            $secedit = Start-Process -FilePath 'secedit.exe' `
                -ArgumentList "/configure /cfg `"$seceditInf`" /db `"$seceditDb`" /log `"$seceditLog`" /quiet" `
                -Wait -PassThru -NoNewWindow
            Write-Log -Message "secedit.exe exited with code [$($secedit.ExitCode)]."
            If ($secedit.ExitCode -ne 0) {
                Write-Log -Category Warning -Message "secedit returned a non-zero exit code. Review log at '$seceditLog'."
            }
            Remove-Item -Path $seceditInf, $seceditDb, $seceditLog -Force -ErrorAction SilentlyContinue
        }

        if ($StorageService -eq 'AzureFiles') {
            $LocalCredentialStorageAccountNamesArray = @($LocalProfileStorageAccountNamesArray) + @($LocalOfficeStorageAccountNamesArray)
            $LocalCredentialStorageAccountKeysArray = @($LocalProfileStorageAccountKeysArray) + @($LocalOfficeStorageAccountKeysArray)
            $RemoteCredentialStorageAccountNamesArray = @($RemoteProfileStorageAccountNamesArray) + @($RemoteOfficeStorageAccountNamesArray)
            $RemoteCredentialStorageAccountKeysArray = @($RemoteProfileStorageAccountKeysArray) + @($RemoteOfficeStorageAccountKeysArray)
        }
        If ($StorageService -eq 'AzureFiles' -and
            ($LocalCredentialStorageAccountKeysArray.Count -gt 0 -or $RemoteCredentialStorageAccountKeysArray.Count -gt 0)) {
            For ($i = 0; $i -lt $LocalCredentialStorageAccountNamesArray.Count; $i++) {
                If ($LocalCredentialStorageAccountKeysArray.Count -gt 0 -and $LocalCredentialStorageAccountKeysArray[$i]) {
                    $SAFQDN = "$($LocalCredentialStorageAccountNamesArray[$i]).file.$StorageSuffix"
                    Write-Log -Message "Adding storage key for '$SAFQDN' to Credential Manager"
                    Set-StorageAccountCredential -TargetName $SAFQDN `
                        -UserName "localhost\$($LocalCredentialStorageAccountNamesArray[$i])" -Password $LocalCredentialStorageAccountKeysArray[$i]
                }
            }
            For ($i = 0; $i -lt $RemoteCredentialStorageAccountNamesArray.Count; $i++) {
                If ($RemoteCredentialStorageAccountKeysArray.Count -gt 0 -and $RemoteCredentialStorageAccountKeysArray[$i]) {
                    $SAFQDN = "$($RemoteCredentialStorageAccountNamesArray[$i]).file.$StorageSuffix"
                    Write-Log -Message "Adding storage key for '$SAFQDN' to Credential Manager"
                    Set-StorageAccountCredential -TargetName $SAFQDN `
                        -UserName "localhost\$($RemoteCredentialStorageAccountNamesArray[$i])" -Password $RemoteCredentialStorageAccountKeysArray[$i]
                }
            }
        }

        # Microsoft Defender Antivirus Local Group Policy exclusions for FSLogix
        # Omit broad temporary VHDX exclusions: defaults use direct access, not differencing disks.
        # Keep temporary locations scanned; see docs/hostpool-deployment.md for the rationale.
        $LocalPathExclusions = @(
            "$env:ProgramData\FSLogix",
            "$env:ProgramFiles\FSLogix\Apps",
            "$env:SystemDrive\Users\*\AppData\Local\FSLogix"
        )
        
        # Build UNC path exclusions for containers and their companion files.
        $UncPathExclusions = @()
        $ContainerPaths = @($LocalProfileContainerPaths) + @($LocalOfficeContainerPaths) + @($RemoteProfileContainerPaths) + @($RemoteOfficeContainerPaths)
        $ContainerPatterns = '*.vhdx', '*.vhdx.lock', '*.vhdx.meta', '*.vhdx.metadata'
        ForEach ($ContainerPath in ($ContainerPaths | Where-Object { $_ } | Select-Object -Unique)) {
            $UncPathExclusions += $ContainerPatterns | ForEach-Object { "$ContainerPath\*\$_" }
        }

        [string[]]$PathExclusions = @($LocalPathExclusions + $UncPathExclusions | Select-Object -Unique)

        $ProcessExclusions = @(
            "$env:ProgramFiles\FSLogix\Apps\frxsvc.exe",
            "$env:ProgramFiles\FSLogix\Apps\frxccds.exe"
        )

        Try {
            $DefenderExclusionsKey = 'Software\Policies\Microsoft\Windows Defender\Exclusions'
            Set-LocalMachinePolicyValue -Key $DefenderExclusionsKey -Name 'Exclusions_Paths' -Value 1
            Set-LocalMachinePolicyValue -Key $DefenderExclusionsKey -Name 'Exclusions_Processes' -Value 1
            Set-LocalMachinePolicyValue -Key "$DefenderExclusionsKey\Paths" -Name $PathExclusions -Value '' -Type String
            Set-LocalMachinePolicyValue -Key "$DefenderExclusionsKey\Processes" -Name $ProcessExclusions -Value '' -Type String
            Write-Log -Message "Configured $($PathExclusions.Count) Defender path exclusions and $($ProcessExclusions.Count) process exclusions in Local Group Policy"
        }
        Catch {
            Write-Log -Category Warning -Message "Failed to configure Defender exclusions in Local Group Policy: $_"
        }

        # Add local administrator to FSLogix exclude lists
        $LocalAdministrator = (Get-LocalUser | Where-Object { $_.SID -like '*-500' }).Name
        $LocalGroups = 'FSLogix Profile Exclude List', 'FSLogix ODFC Exclude List'
        ForEach ($Group in $LocalGroups) {
            If (-not (Get-LocalGroupMember -Group $Group -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "*$LocalAdministrator" })) {
                Write-Log -message "Adding $LocalAdministrator to $Group"
                Add-LocalGroupMember -Group $Group -Member $LocalAdministrator -ErrorAction SilentlyContinue
            }
        }
    }

    Try {
        $GroupPolicyUpdate = Start-Process -FilePath 'gpupdate.exe' -ArgumentList '/target:computer /force /wait:60' -Wait -PassThru -NoNewWindow
        If ($GroupPolicyUpdate.ExitCode -ne 0) {
            Throw "gpupdate.exe exited with code $($GroupPolicyUpdate.ExitCode)"
        }
        Write-Log -Message "Computer Group Policy refreshed successfully"
    }
    Catch {
        Write-Log -Category Warning -Message "Failed to refresh computer Group Policy: $_"
    }
    
    # Apply all registry settings
    ForEach ($Setting in $RegSettings) {
        Set-RegistryValue -Name $Setting.Name -Path $Setting.Path -PropertyType $Setting.PropertyType -Value $Setting.Value
    }
    
    # Resize OS Disk
    Write-Log -Message "Resizing OS Disk"
    try {
        $DriveLetter = $env:SystemDrive.TrimEnd(':')
        Update-HostStorageCache -ErrorAction SilentlyContinue
        $Part = Get-Partition -DriveLetter $DriveLetter -ErrorAction Stop
        $CurrentSizeGB = [math]::Round($Part.Size / 1GB, 2)
        Write-Log -Message "Current partition size: $CurrentSizeGB GB (drive: $DriveLetter)"

        # Use diskpart to extend - bypasses VDS entirely, no timing race on first boot.
        $diskpartScript = "select disk $($Part.DiskNumber)`r`nselect partition $($Part.PartitionNumber)`r`nextend"
        $scriptPath = Join-Path $env:TEMP 'diskpart_extend.txt'
        [System.IO.File]::WriteAllText($scriptPath, $diskpartScript, [System.Text.Encoding]::ASCII)
        $diskpartOutput = & diskpart /s $scriptPath 2>&1
        Remove-Item $scriptPath -Force -ErrorAction SilentlyContinue
        Write-Log -Message "Diskpart result: $($diskpartOutput -join ' | ')"

        $PartAfter = Get-Partition -DriveLetter $DriveLetter -ErrorAction SilentlyContinue
        if ($PartAfter -and $PartAfter.Size -gt $Part.Size) {
            $NewSizeGB = [math]::Round($PartAfter.Size / 1GB, 2)
            Write-Log -Message "OS Disk resized successfully: $CurrentSizeGB GB -> $NewSizeGB GB"
        } else {
            Write-Log -Message "OS Disk is already at maximum size. No resize needed."
        }
    }
    catch {
        Write-Log -Message "Failed to resize OS Disk: $($_.Exception.Message)" -Category 'Warning'
        Write-Log -Message "Continuing with deployment..."
    }
    
    Write-Log -Message "Phase 1: Session Host Configuration Complete"
    
    #endregion Phase 1: Session Host Configuration

    If ([string]::IsNullOrWhiteSpace($RegistrationToken)) {
        Throw 'RegistrationToken is required.'
    }

    If ([string]::IsNullOrWhiteSpace($AgentBootLoaderUrl)) {
        Throw 'AgentBootLoaderUrl is required.'
    }
    
    #region Phase 2: AVD Agent Installation and Registration
    
    Write-Log -Message ''
    Write-Log -Message '========================================='
    Write-Log -Message 'Phase 2: AVD Agent Installation'
    Write-Log -Message '========================================='
    
    # Install RDS-RD-Server feature if this is a Server OS
    $IsServer = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue).InstallationType -eq 'Server'
    Write-Log -Message "Operating System Type: $(if ($IsServer) { 'Server' } else { 'Client' })"
    if ($IsServer) {
        $rdFeature = Get-WindowsFeature -Name 'RDS-RD-Server' -ErrorAction SilentlyContinue
        if ($rdFeature -and -not $rdFeature.Installed) {
            Write-Log -Message 'Installing RDS-RD-Server feature'
            Install-WindowsFeature -Name 'RDS-RD-Server' -ErrorAction Stop | Out-Null
            Write-Log -Message 'RDS-RD-Server feature installed successfully'
        }
    }
    
    # Check if already registered
    $RDInfraReg = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\RDInfraAgent' -ErrorAction SilentlyContinue
    
    if ($RDInfraReg -and $RDInfraReg.IsRegistered -eq 1 -and $RDInfraReg.RegistrationToken -eq '') {
        Write-Log -Message 'VM is already registered with RDInfraAgent. Skipping installation.'
        exit 0
    }
    
    Write-Log -Message 'VM is not registered. Proceeding with agent installation...'
    
    # Create temporary download folder
    $DownloadFolder = Join-Path -Path $env:TEMP -ChildPath "AVDAgentInstall_$(Get-Date -Format 'yyyyMMddHHmmss')"
    New-Item -Path $DownloadFolder -ItemType Directory -Force | Out-Null
    
    $AgentInstalled = $false
    $BootLoaderInstallerPath = $null

    ForEach ($AgentSource in @('AgentUrl', 'Endpoint')) {
        Try {
            $AgentInstallerPath = Join-Path -Path $DownloadFolder -ChildPath 'RDAgent.msi'
            Remove-Item -Path $AgentInstallerPath -Force -ErrorAction SilentlyContinue
            If ($AgentSource -eq 'AgentUrl') {
                If ([string]::IsNullOrWhiteSpace($AgentUrl)) { Continue }
                Write-Log -Message 'Downloading RD Agent from provided AgentUrl'
                If (-not (Get-InstallerFromUrl -Url $AgentUrl -DestinationPath $AgentInstallerPath -DisplayName 'RD Agent')) {
                    Throw 'Failed to download RD Agent from provided AgentUrl.'
                }
            }
            Else {
                Write-Log -Message 'Falling back to RD Agent download from Azure endpoint'
                $AgentInstallerPath = Get-LatestAgentInstaller -RegistrationToken $RegistrationToken -DownloadFolder $DownloadFolder
                If (-not $AgentInstallerPath) {
                    Throw 'Failed to download RD Agent from Azure endpoint.'
                }
            }

            Write-Log -Message "Installing RD Infra Agent from: $AgentInstallerPath"
            Invoke-MsiWithRetry `
                -DisplayName 'RD Infra Agent' `
                -ArgumentList @('/i', $AgentInstallerPath, '/quiet', '/qn', '/norestart', '/passive', "REGISTRATIONTOKEN=$RegistrationToken") `
                -LogPath "$env:TEMP\RDAgentInstall.log" | Out-Null
            $AgentInstalled = $true
            Break
        }
        Catch {
            Write-Log -Category Warning -Message "RD Agent download or installation failed using ${AgentSource}: $($_.Exception.Message)"
        }
    }

    If (-not $AgentInstalled) {
        Throw 'Failed to download or install RD Agent from all available sources (AgentUrl and Azure endpoint).'
    }
    
    # Get Agent Boot Loader Installer
    Write-Log -Message 'Downloading agent boot loader from provided URL'
    $BootLoaderInstallerPath = Join-Path -Path $DownloadFolder -ChildPath 'RDAgentBootLoader.msi'
    $Success = Get-InstallerFromUrl -Url $AgentBootLoaderUrl -DestinationPath $BootLoaderInstallerPath -DisplayName 'RD Agent Boot Loader'

    if (-not $Success) {
        throw 'Failed to download RD Agent Boot Loader'
    }

    # Install RD Agent Boot Loader
    Write-Log -Message "Installing RD Agent Boot Loader from: $BootLoaderInstallerPath"
    
    Invoke-MsiWithRetry `
        -DisplayName 'RD Agent Boot Loader' `
        -ArgumentList @("/i", $BootLoaderInstallerPath, "/quiet", "/qn", "/norestart", "/passive") `
        -LogPath "$env:TEMP\RDAgentBootLoaderInstall.log"
    
    # Wait for and start the boot loader service
    Wait-ForBootLoaderService
    
    # Clean up download folder
    try {
        Write-Log -Message "Cleaning up download folder: $DownloadFolder"
        Remove-Item -Path $DownloadFolder -Force -Recurse -ErrorAction SilentlyContinue
    }
    catch {
        Write-Log -Message "Warning: Failed to clean up download folder: $($_.Exception.Message)"
    }
      
    # Get and log the session host name
    $SessionHostName = Get-SessionHostName
    Write-Log -Message "Successfully registered session host: $SessionHostName"
    
    Write-Log -Message "Phase 2: AVD Agent Installation Complete"
    
    #endregion Phase 2: AVD Agent Installation and Registration
    
    Write-Log -Message ''
    Write-Log -Message '========================================='
    Write-Log -Message 'Session Host Initialization Complete'
    Write-Log -Message '========================================='
    Write-Log -Message "Log file location: $Script:LogPath"    
    exit 0
}
catch {
    Write-Log -Category Error -Message "Initialization failed: $($_.Exception.Message)"
    Write-Log -Category Error -Message "Stack Trace: $($_.ScriptStackTrace)"
    Write-Log -Message "Log file location: $Script:LogPath"
    Write-Error -Message "Initialization failed: $($_.Exception.Message). Review $Script:LogPath on the VM." -ErrorAction Continue
    exit 1
}

#endregion Main Script
