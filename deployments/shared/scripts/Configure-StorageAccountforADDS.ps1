param
(
    [Parameter(Mandatory = $true)]
    [String]$DomainJoinUserPwd,

    [Parameter(Mandatory = $true)]
    [String]$DomainJoinUserPrincipalName,

    [Parameter(Mandatory = $true)]
    [String]$DomainName,

    [Parameter(Mandatory = $false)]
    [String]$HostPoolName,

    [Parameter(Mandatory = $false)]
    [ValidateSet("AES256")]
    [String]$KerberosEncryptionType = 'AES256',

    [Parameter(Mandatory = $false)]
    [String]$OuPath,

    [Parameter(Mandatory = $false)]
    [string]$ResourceManagerUri,

    [Parameter(Mandatory = $false)]
    [String]$StorageAccountPrefix,

    [Parameter(Mandatory = $false)]
    [String]$StorageAccountResourceGroupName,

    [Parameter(Mandatory = $false)]
    [String]$StorageCount,

    [Parameter(Mandatory = $false)]
    [String]$StorageIndex,

    [Parameter(Mandatory = $false)]
    [String]$StorageSuffix,

    [Parameter(Mandatory = $false)]
    [string]$SubscriptionId,

    [Parameter(Mandatory = $false)]
    [string]$UserAssignedIdentityClientId
)

$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $RsatInstalled = (Get-WindowsFeature -Name 'RSAT-AD-PowerShell').Installed
    if (!$RsatInstalled) {
        Install-WindowsFeature -Name 'RSAT-AD-PowerShell' | Out-Null
    }

    $DomainName = $DomainName.Replace('\"', '"').Trim()

    $DomainPassword = ConvertTo-SecureString -String $DomainJoinUserPwd -AsPlainText -Force
    [pscredential]$DomainCredential = New-Object System.Management.Automation.PSCredential ($DomainJoinUserPrincipalName, $DomainPassword)

    Write-Output "Discovering a domain controller for $DomainName..."
    $DomainController = Get-ADDomainController -Discover -DomainName $DomainName -Service ADWS -Writable -ForceDiscover
    [string]$DomainControllerHostName = ($DomainController.HostName | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($DomainControllerHostName)) {
        throw "Domain controller discovery returned no usable hostname for $DomainName."
    }
    Write-Output "Using domain controller: $DomainControllerHostName"

    $Domain = Get-ADDomain -Identity $DomainName -Server $DomainControllerHostName -Credential $DomainCredential

    [int]$StCount = $StorageCount.replace('\"', '"')
    [int]$StIndex = $StorageIndex.replace('\"', '"')

    $OuPath = $OuPath.Replace('\"', '"')
    $ComputerObjectPath = if ([string]::IsNullOrWhiteSpace($OuPath)) { $Domain.ComputersContainer } else { $OuPath }
    $ResourceManagerUri = $ResourceManagerUri.Replace('\"', '"')
    $StorageAccountPrefix = $StorageAccountPrefix.ToLower().replace('\"', '"')
    $StorageAccountResourceGroupName = $StorageAccountResourceGroupName.Replace('\"', '"')
    $SubscriptionId = $SubscriptionId.replace('\"', '"')
    $UserAssignedIdentityClientId = $UserAssignedIdentityClientId.replace('\"', '"')

    $FilesSuffix = ".file.$($StorageSuffix.Replace('\"', '"'))"

    $ResourceManagerUri = if ($ResourceManagerUri[-1] -eq '/') { $ResourceManagerUri.Substring(0, $ResourceManagerUri.Length - 1) } else { $ResourceManagerUri }

    $AzureManagementAccessToken = (Invoke-RestMethod `
            -Headers @{Metadata = "true" } `
            -Uri $('http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=' + $ResourceManagerUri + '&client_id=' + $UserAssignedIdentityClientId)).access_token

    $AzureManagementHeader = @{
        'Content-Type'  = 'application/json'
        'Authorization' = 'Bearer ' + $AzureManagementAccessToken
    }
    for ($i = 0; $i -lt $StCount; $i++) {
        $StorageAccountName = $StorageAccountPrefix + ($i + $StIndex).ToString().PadLeft(2, '0')

        $KerberosKey = ((Invoke-RestMethod `
                    -Headers $AzureManagementHeader `
                    -Method 'POST' `
                    -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '/listKeys?api-version=2023-05-01&$expand=kerb')).keys | Where-Object { $_.Keyname -contains 'kerb1' }).Value

        if (!$KerberosKey) {
            $null = Invoke-RestMethod `
                -Body (@{keyName = 'kerb1' } | ConvertTo-Json) `
                -Headers $AzureManagementHeader `
                -Method 'POST' `
                -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '/regenerateKey?api-version=2023-05-01')

            $Key = ((Invoke-RestMethod `
                        -Headers $AzureManagementHeader `
                        -Method 'POST' `
                        -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '/listKeys?api-version=2023-05-01&$expand=kerb')).keys | Where-Object { $_.Keyname -contains 'kerb1' }).Value
        }
        else {
            $Key = $KerberosKey
        }

        $ComputerPassword = ConvertTo-SecureString -String $Key.Replace("'", "") -AsPlainText -Force

        $SPN = 'cifs/' + $StorageAccountName + $FilesSuffix

        $Description = "FSLogix for $HostPoolName"

        $Computer = Get-ADComputer -Credential $DomainCredential -Server $DomainControllerHostName -Filter { Name -eq $StorageAccountName } -ErrorAction SilentlyContinue
        if ($Computer) {
            Remove-ADComputer -Credential $DomainCredential -Server $DomainControllerHostName -Identity $Computer.DistinguishedName -Confirm:$false
        }
        try {
            $ComputerObject = New-ADComputer -Credential $DomainCredential -Server $DomainControllerHostName -Name $StorageAccountName -Path $ComputerObjectPath -ServicePrincipalNames $SPN -AccountPassword $ComputerPassword -Description $Description -PassThru
        }
        catch {
            Write-Error "Failed to create computer account: $($_.Exception.Message)"
            throw
        }

        $Body = (@{
                properties = @{
                    azureFilesIdentityBasedAuthentication = @{
                        activeDirectoryProperties = @{
                            accountType       = 'Computer'
                            azureStorageSid   = $ComputerObject.SID.Value
                            domainGuid        = $Domain.ObjectGUID.Guid
                            domainName        = $Domain.DNSRoot
                            domainSid         = $Domain.DomainSID.Value
                            forestName        = $Domain.Forest
                            netBiosDomainName = $Domain.NetBIOSName
                            samAccountName    = $StorageAccountName
                        }
                        directoryServiceOptions   = 'AD'
                    }
                }
            } | ConvertTo-Json -Depth 6 -Compress)

        try {
            $null = Invoke-RestMethod `
                -Body $Body `
                -Headers $AzureManagementHeader `
                -Method 'PATCH' `
                -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '?api-version=2023-05-01')
        }
        catch {
            Write-Error "Failed to configure storage account AD authentication: $($_.Exception.Message)"
            throw
        }

        try {
            Set-ADComputer -Credential $DomainCredential -Server $DomainControllerHostName -Identity $ComputerObject.DistinguishedName -KerberosEncryptionType 'AES256' | Out-Null
        }
        catch {
            Write-Error "Failed to set AES256 encryption on computer account: $($_.Exception.Message)"
            throw
        }

        # Rotate both keys after enabling AES256, then synchronize the computer password.
        try {
            $null = Invoke-RestMethod `
                -Body (@{keyName = 'kerb1' } | ConvertTo-Json) `
                -Headers $AzureManagementHeader `
                -Method 'POST' `
                -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '/regenerateKey?api-version=2023-05-01')
        }
        catch {
            Write-Error "Failed to regenerate kerb1 key: $($_.Exception.Message)"
            throw
        }

        try {
            $null = Invoke-RestMethod `
                -Body (@{keyName = 'kerb2' } | ConvertTo-Json) `
                -Headers $AzureManagementHeader `
                -Method 'POST' `
                -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '/regenerateKey?api-version=2023-05-01')
        }
        catch {
            Write-Error "Failed to regenerate kerb2 key: $($_.Exception.Message)"
            throw
        }

        try {
            $Key = ((Invoke-RestMethod `
                        -Headers $AzureManagementHeader `
                        -Method 'POST' `
                        -Uri $($ResourceManagerUri + '/subscriptions/' + $SubscriptionId + '/resourceGroups/' + $StorageAccountResourceGroupName + '/providers/Microsoft.Storage/storageAccounts/' + $StorageAccountName + '/listKeys?api-version=2023-05-01&$expand=kerb')).keys | Where-Object { $_.Keyname -contains 'kerb1' }).Value
        }
        catch {
            Write-Error "Failed to retrieve new kerb1 key: $($_.Exception.Message)"
            throw
        }

        try {
            $NewPassword = ConvertTo-SecureString -String $Key -AsPlainText -Force
            Set-ADAccountPassword -Credential $DomainCredential -Server $DomainControllerHostName -Identity $ComputerObject.DistinguishedName -Reset -NewPassword $NewPassword | Out-Null
        }
        catch {
            Write-Error "Failed to update computer account password: $($_.Exception.Message)"
            throw
        }
    }
}
catch {
    Write-Error "AD DS integration failed: $($_.Exception.Message)"
    Write-Error "Full error details: $($_ | Out-String)"
    throw
}