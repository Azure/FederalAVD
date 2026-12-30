[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](solutions/image-build/README.md) | [**Artifacts**](solutions/image-management/artifacts.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

↩ **Back to:** [Host Pool Deployment](solutions/host-pools/README.md)

# Entra Kerberos for Azure Files (Cloud-Only Identities)

## Overview

This solution supports using **Entra Kerberos** for authentication to Azure Files for cloud-only identities. This allows you to use FSLogix with Azure Files without requiring an on-premises Active Directory or Entra Domain Services.

Session hosts are Microsoft Entra joined, and users are cloud-only identities in Microsoft Entra ID.

> [!NOTE]
> Microsoft Entra Kerberos for cloud-only identities is available in every Azure Public region and
> is not available in Azure Government. FederalAVD automatically uses per-share Azure RBAC for
> selected groups, so there is no domain-SID lookup path for cloud-only identities. NTFS permissions
> continue to provide per-profile directory isolation.

For the official Microsoft documentation see [Enable Microsoft Entra Kerberos Authentication for hybrid and cloud-only identities on Azure Files](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune).

## Authorization Matrix

| Selection | Share boundary | Profile isolation | Host behavior |
| --- | --- | --- | --- |
| No restriction, `None` | Standard share permission | Authenticated Users + Creator Owner | Standard `VHDLocations` |
| Restrict groups, `None` | Selected cloud groups at `fileshares` Azure RBAC scope | Authenticated Users + Creator Owner | Standard `VHDLocations` |
| `ShardPerms` | Group N at shard N only | Authenticated Users + Creator Owner | Ordered paths; denied shares are skipped. Not compatible with Cloud Cache. |
| `ShardOSS` | Not supported | Not supported | Not exposed for cloud-only identities |

## Prerequisites

| Area | Requirement |
| --- | --- |
| Identity | `EntraKerberos-CloudOnly`; cloud-only users and security groups |
| Hosts | Microsoft Entra joined |
| Client OS | Windows 11 Enterprise/Pro single or multi-session, or Windows Server 2025 |
| Azure Files | `AADKERB`; cloud-group application tag `kdc_enable_cloud_group_sids` |
| Session host | `CloudKerberosTicketRetrievalEnabled=1` |
| Graph automation | Application identity optional; required permissions are listed below |
| Conditional Access | Exclude the storage application from MFA |
| Region | Azure Public only for cloud-only identities |

Windows 10 and Windows Server 2022 do not meet the cloud-only client prerequisites.

### User Assigned Managed Identity (Optional)

Providing a **User Assigned Managed Identity** is **optional** but recommended. It allows the solution to fully automate the configuration of the Storage Account for Entra Kerberos, specifically the App Registration updates required for Private Link, tag for including Entra groups in security identifiers, and API permissions.

The solution uses a User Assigned Managed Identity to perform the following actions against Microsoft Graph:

1. **Update App Registration**: Adds the required tag `kdc_enable_cloud_group_sids` and `identifierUris` for Private Link (e.g., `api://<storageAccountName>.file.core.windows.net`).
2. **Configure API Permissions**: Adds `User.Read`, `openid`, and `profile` permissions to the App Registration.
3. **Grant Admin Consent**: Grants admin consent for the added permissions so that the storage account can accept Kerberos tickets.

#### Required Permissions

The User Assigned Managed Identity requires the following **Application** permissions (not Delegated) in Microsoft Graph:

| Permission | Type | Reason |
| :--- | :--- | :--- |
| `Application.ReadWrite.All` | Application | Required to search for and update the App Registration created by the Storage Account, including adding `identifierUris` and `requiredResourceAccess`. |
| `DelegatedPermissionGrant.ReadWrite.All` | Application | Required to grant Admin Consent (`oauth2PermissionGrants`) for the API permissions. |

#### Creating the Identity and Assigning Permissions

You can use the following PowerShell script to create the User Assigned Managed Identity and assign the required Graph permissions.

Use `tools/Set-EntraKerberosManagedIdentityPermissions.ps1` to grant the two permissions, then use
`tools/Test-EntraKerberosManagedIdentityPermissions.ps1` to verify them. These tools are separate
from the Session Host Replacer permission helper, which grants device-cleanup permissions.

> [!IMPORTANT]
> To run this script successfully, you need permissions in two scopes:
>
> 1. **Entra ID**: You must be a **Privileged Role Administrator** or **Global Administrator**. The `Application Administrator` role is **insufficient** because it cannot grant `Application.ReadWrite.All` for the Microsoft Graph API.
> 2. **Azure Subscription/Resource Group**: You must be a **Contributor** or **Managed Identity Contributor** to create the User Assigned Managed Identity resource.

```powershell
# Parameters
$SubscriptionId = "<Your Subscription ID>"
$ResourceGroupName = "<Your Resource Group Name>"
$IdentityName = "<managed-identity-name>"
$Location = "<Region>"
$Environment = "<authorized-azure-environment-name>"

# Connect to Azure
Connect-AzAccount -Environment $Environment
Set-AzContext -SubscriptionId $SubscriptionId

# 1. Create the User Assigned Managed Identity
$identity = Get-AzUserAssignedIdentity -ResourceGroupName $ResourceGroupName -Name $IdentityName -ErrorAction SilentlyContinue
if (-not $identity) {
    New-AzUserAssignedIdentity -ResourceGroupName $ResourceGroupName -Name $IdentityName -Location $Location
    $identity = Get-AzUserAssignedIdentity -ResourceGroupName $ResourceGroupName -Name $IdentityName
}
Write-Host "Identity Created: $($identity.Name)"

# 2. Connect Microsoft Graph separately.
# Follow the connection instructions for the target environment. Do not infer the Graph
# environment name or endpoint from the Azure environment in Secret or Top Secret.
$requiredScopes = @('Application.Read.All', 'AppRoleAssignment.ReadWrite.All')
Connect-MgGraph -Environment '<authorized-graph-environment-name>' -Scopes $requiredScopes
Get-MgContext | Select-Object Account, TenantId, Environment, Scopes

# 3. Grant and verify the application-update identity permissions.
.\tools\Set-EntraKerberosManagedIdentityPermissions.ps1 `
    -ManagedIdentityObjectId $identity.PrincipalId `
    -ManagedIdentityClientId $identity.ClientId

.\tools\Test-EntraKerberosManagedIdentityPermissions.ps1 `
    -ManagedIdentityObjectId $identity.PrincipalId
```

For Azure Government Secret and Azure Government Top Secret, obtain both authorized environment
names from the environment-specific instructions available inside the enclave or from the
environment support team. This repository intentionally does not publish or infer those values.

## What the Solution Does

| Stage | Behavior |
| --- | --- |
| Storage | Creates Azure Files with `AADKERB` |
| Standard access | Uses `StorageFileDataSmbShareContributor` as the default share permission |
| Selected groups / `ShardPerms` | Sets default permission to `None` and creates per-group, per-`fileshares` RBAC assignments |
| Profile directories | Uses standard FSLogix Authenticated Users + Creator Owner permissions |
| Session hosts | Enables Cloud Kerberos ticket retrieval, keeps `WinHttpAutoProxySvc` at Manual and `iphlpsvc` at Automatic, and starts both services |

### With User Assigned Managed Identity (Recommended)

If you provide the Resource ID of the Managed Identity with the required permissions:

1. **App Registration Automation**: The solution automatically updates the App Registration associated with the Storage Account:
    * Adds Private Link URIs (e.g., `api://<storageAccountName>.privatelink.file.core.windows.net`) to `identifierUris`.
    * Adds `User.Read`, `openid`, and `profile` to `requiredResourceAccess`.
    * Grants Admin Consent for these permissions.
    * **Cloud Group Support**: Merges `kdc_enable_cloud_group_sids` into the existing application tags, enabling support for Entra groups (mandatory for cloud-only identities) without replacing other tags.
2. **Selected-group access**: FederalAVD creates file-share RBAC assignments; it does not replace the standard root NTFS ACL with group entries.

### Without User Assigned Managed Identity

If you do **not** provide the Managed Identity:

1. **Authorization**: Storage access uses the same default or selected-group RBAC policy shown above.
2. **Manual Configuration Required**: You must manually perform the following steps after deployment:
    * **Grant Admin Consent**[^1]:
        1. Navigate to **App registrations** in the Azure Portal.
        2. Select **All applications** and search for the storage account name.
        3. Select **API permissions** and click **Grant admin consent for [Tenant Name]**.
    * **Update Manifest (Private Link)**[^2]:
        1. Navigate to **App registrations** and select the storage account application.
        2. Select **Manifest**.
        3. Locate the `identifierUris` array and add the private link URIs (e.g., `api://<storageAccountName>.privatelink.file.core.windows.net`).
        4. Save the changes.
    * **Enable Cloud Groups**[^3]:
        1. In the **Manifest**, locate the `tags` array.
        2. Add `"kdc_enable_cloud_group_sids"` to the array.
        3. Save the changes.
    * **File-share RBAC**: If the deployment did not create role assignments, assign `Storage File Data SMB Share Contributor` to the intended group at the `fileshares` scope.

> [!NOTE]
> When an application-update managed identity is supplied, shared orchestration performs these
> operations with
> [`Update-StorageAccountApplicationManifest.ps1`](../deployments/shared/scripts/Update-StorageAccountApplicationManifest.ps1)
> and
> [`Grant-StorageAccountApplicationConsent.ps1`](../deployments/shared/scripts/Grant-StorageAccountApplicationConsent.ps1).
> Without that identity, the manual steps above remain required.

## Post Deployment Manual Steps

Regardless of whether you use the Managed Identity or not, the following step is required:

* **MFA Exclusion**: The storage account application(s) must be excluded from Conditional Access policies requiring MFA.
    1. Navigate to **Entra ID > Security > Conditional Access**.
    2. Identify policies that enforce MFA for all cloud apps or specific apps.
    3. Exclude the storage account application (Service Principal) created by the deployment. The storage account app should have the same name as the storage account in the conditional access exclusion list. When searching for the storage account app in the conditional access exclusion list, search for: `[Storage Account] <your-storage-account-name>.file.<environmentSuffix>`. Remember to replace `<your-storage-account-name>` with the proper value.

[^1]: [Grant Admin Consent to the New Service Principal](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cregkey#grant-admin-consent-to-the-new-service-principal)
[^2]: [Update the identifier Uris](https://learn.microsoft.com/en-us/troubleshoot/azure/azure-storage/files/security/files-troubleshoot-smb-authentication?toc=%2Fazure%2Fstorage%2Ffiles%2Ftoc.json&tabs=azure-portal#error-1326---the-username-or-password-is-incorrect-when-using-private-link)
[^3]: [Enable Cloud Group Support](https://learn.microsoft.com/en-us/entra/identity/authentication/kerberos#group-sid-limit-in-entra-kerberos)
