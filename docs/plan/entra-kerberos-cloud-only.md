[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Entra Kerberos cloud-only
**Cloud-only** · [Hybrid](entra-kerberos-hybrid.md)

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
See Microsoft's [identity and client prerequisites](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune).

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

#### Creating the identity and assigning permissions

Create a user-assigned managed identity in the target Azure environment and connect Microsoft Graph
separately in its authorized environment. Follow the [Microsoft Entra Kerberos setup guidance](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune) and use the repository helpers below; these are not the Session Host Replacer device-cleanup permission helper.

To grant application permissions, use **Privileged Role Administrator** or **Global Administrator**;
**Application Administrator** cannot grant `Application.ReadWrite.All`. Creating the identity
requires **Contributor** or **Managed Identity Contributor** on the Azure subscription or resource group.
Connect Graph with `Application.Read.All` and `AppRoleAssignment.ReadWrite.All`, then verify
`Get-MgContext` before running from the repository root:

```powershell
Connect-AzAccount -Environment '<authorized-azure-environment-name>'
Set-AzContext -SubscriptionId '<subscription-id>'
$identity = Get-AzUserAssignedIdentity -ResourceGroupName '<resource-group-name>' -Name '<managed-identity-name>'
Connect-MgGraph -Environment '<authorized-graph-environment-name>' -Scopes @('Application.Read.All', 'AppRoleAssignment.ReadWrite.All')
Get-MgContext | Select-Object Account, TenantId, Environment, Scopes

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

Without the identity, apply the same default or selected-group RBAC policy and manually grant
[admin consent][^1], update the application's [Private Link identifier URIs][^2], and add
`kdc_enable_cloud_group_sids` to its [tags][^3] without replacing existing tags. If the deployment
did not create role assignments, grant `Storage File Data SMB Share Contributor` to each intended
group at `fileshares` scope.

> [!NOTE]
> When an application-update managed identity is supplied, shared orchestration performs these
> operations with
> [`Update-StorageAccountApplicationManifest.ps1`](../../deployments/shared/scripts/Update-StorageAccountApplicationManifest.ps1)
> and
> [`Grant-StorageAccountApplicationConsent.ps1`](../../deployments/shared/scripts/Grant-StorageAccountApplicationConsent.ps1).
> Without that identity, the manual steps above remain required.

## Post Deployment Manual Steps

Regardless of identity automation, exclude each storage account application from Conditional Access
policies requiring MFA; search for `[Storage Account] <your-storage-account-name>.file.<environmentSuffix>`.
See Microsoft's [MFA exclusion guidance](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune#disable-multifactor-authentication-on-the-storage-account).

[^1]: [Grant Admin Consent to the New Service Principal](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cregkey#grant-admin-consent-to-the-new-service-principal)
[^2]: [Update the identifier Uris](https://learn.microsoft.com/en-us/troubleshoot/azure/azure-storage/files/security/files-troubleshoot-smb-authentication?toc=%2Fazure%2Fstorage%2Ffiles%2Ftoc.json&tabs=azure-portal#error-1326---the-username-or-password-is-incorrect-when-using-private-link)
[^3]: [Enable Cloud Group Support](https://learn.microsoft.com/en-us/entra/identity/authentication/kerberos#group-sid-limit-in-entra-kerberos)

**Next:** [Plan hybrid Entra Kerberos](entra-kerberos-hybrid.md).
