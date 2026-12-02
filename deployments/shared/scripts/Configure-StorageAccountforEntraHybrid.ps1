param
(
    [Parameter(Mandatory = $true)]
    [string]$DefaultSharePermission,

    [Parameter(Mandatory = $true)]
    [String]$DomainJoinUserPwd,

    [Parameter(Mandatory = $true)]
    [String]$DomainJoinUserPrincipalName,

    [Parameter(Mandatory = $true)]
    [String]$DomainName,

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
    $DomainController = Get-ADDomainController -Discover -DomainName $DomainName -Service ADWS -ForceDiscover
    [string]$DomainControllerHostName = ($DomainController.HostName | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($DomainControllerHostName)) {
        throw "Domain controller discovery returned no usable hostname for $DomainName."
    }
    Write-Output "Using domain controller: $DomainControllerHostName"

    $Domain = Get-ADDomain -Identity $DomainName -Server $DomainControllerHostName -Credential $DomainCredential

    [int]$StCount = $StorageCount.replace('\"', '"')
    [int]$StIndex = $StorageIndex.replace('\"', '"')

    $ResourceManagerUri = $ResourceManagerUri.Replace('\"', '"')
    $StorageAccountPrefix = $StorageAccountPrefix.ToLower().replace('\"', '"')
    $StorageAccountResourceGroupName = $StorageAccountResourceGroupName.Replace('\"', '"')
    $SubscriptionId = $SubscriptionId.replace('\"', '"')
    $UserAssignedIdentityClientId = $UserAssignedIdentityClientId.replace('\"', '"')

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
        $Body = (@{
                properties = @{
                    azureFilesIdentityBasedAuthentication = @{
                        activeDirectoryProperties = @{
                            domainGuid        = $Domain.ObjectGUID.Guid
                            domainName        = $Domain.DNSRoot
                        }
                        directoryServiceOptions   = 'AADKERB'
                        defaultSharePermission = $DefaultSharePermission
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
    }

}
catch {
    Write-Error "Entra Kerberos for Hybrid Identities integration failed: $($_.Exception.Message)"
    Write-Error "Full error details: $($_ | Out-String)"
    throw
}