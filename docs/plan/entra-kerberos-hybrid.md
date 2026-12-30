[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Entra Kerberos hybrid
[Cloud-only](entra-kerberos-cloud-only.md) · **Hybrid**

# Entra Kerberos for Azure Files (Hybrid)

## Overview

This solution supports **Microsoft Entra Kerberos** for Azure Files, allowing you to authenticate hybrid identities for Azure Files access without requiring line-of-sight to on-premises domain controllers for the storage account itself.

Microsoft supports Azure Files Entra Kerberos clients that are Microsoft Entra joined or Microsoft
Entra hybrid joined. FederalAVD's current `EntraKerberos-Hybrid` mode creates **Entra-only joined
session hosts**, with user identities synchronized from on-premises Active Directory to Microsoft
Entra ID via Entra Connect Sync or Entra Cloud Sync. "Hybrid" describes the users, not the VM join.

These hosts support **permission-based FSLogix sharding (`ShardPerms`)**, not Object Specific
Settings (`ShardOSS`). Microsoft requires traditional AD SIDs and hybrid-Entra joined VMs for OSS
with synchronized identities. Group SID lookup and Kerberos tickets do not remove that requirement.
See [OSS eligibility and the current FederalAVD identity boundary](../reference/features.md#object-specific-settings-and-session-host-identity).

For Entra Kerberos identities, FederalAVD automatically assigns each selected Entra group to only
its matching Profile and Office Azure file shares. The default storage-account share permission is
`None`, so unauthorized shares are denied at the Azure RBAC layer and FSLogix continues to the
next ordered `VHDLocations` entry. Standard and automated host-pool deployments and the standalone
FSLogix Storage add-on use the same policy. The temporary deployment VM does not resolve group
SIDs and does not require domain-controller line-of-sight for hybrid share restrictions.

For the official Microsoft documentation see [Enable Microsoft Entra Kerberos Authentication for hybrid and cloud-only identities on Azure Files](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune).

For **standalone storage** serving independently managed Citrix or other VDI hosts,
`identitySolution: 'EntraKerberos-Hybrid'` selects storage authentication only. It does not join the
hosts. The storage add-on can also provision OSS shards for supported AD DS hybrid-Entra joined
hosts; the external VDI team owns host-side OSS configuration. Follow the
[external-host storage workflow](../add-ons/fslogix-storage/identity.md#external-citrix-or-vdi-hosts-with-entra-kerberos-and-oss).

## Authorization Matrix

| Selection | Share boundary | Profile isolation | Host behavior |
| --- | --- | --- | --- |
| No restriction, `None` | Standard share permission | Authenticated Users + Creator Owner | Standard `VHDLocations` |
| Restrict groups, `None` | Selected groups at `fileshares` Azure RBAC scope | Authenticated Users + Creator Owner | Standard `VHDLocations` |
| `ShardPerms` | Group N at shard N only | Authenticated Users + Creator Owner | Ordered paths; denied shares are skipped. Not compatible with Cloud Cache. |
| `ShardOSS` | Storage is provisioned, but does not replace OSS host mappings | Identity-specific | Not supported for FederalAVD Entra-only hosts |

## Prerequisites

| Area | Requirement |
| --- | --- |
| Identity | `EntraKerberos-Hybrid`; users synchronized from AD DS |
| Groups | AD-created security groups synchronized to Entra; selected group order is stable |
| Hosts | Microsoft Entra joined; `ShardPerms` or no sharding |
| Client OS | Supported Windows 10/11 or Windows Server 2022/2025 build |
| Azure Files | `AADKERB`; private endpoint identifier URIs when Private Link is used |
| Session host | `CloudKerberosTicketRetrievalEnabled=1` |
| Graph automation | Application identity optional for manifest/consent automation; not used for RBAC |
| Conditional Access | Exclude the storage application from MFA |
| AD lookup | Not required for hybrid group share RBAC |

No direct SID input is exposed. `ShardOSS` remains subject to the
[host identity boundary](../reference/features.md#object-specific-settings-and-session-host-identity).
See Microsoft's [identity and client prerequisites](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune).

### User Assigned Managed Identity (Optional)

Providing a **User Assigned Managed Identity** is **optional** but recommended. It allows the
solution to automate the Microsoft Graph operations required for Entra Kerberos, specifically the
application updates required for Private Link and API permissions. NTFS configuration is a separate
operation performed by the temporary deployment VM and does not require this Graph identity.

The solution uses a User Assigned Managed Identity to perform the following actions against Microsoft Graph:

1. **Update App Registration**: Adds the required `identifierUris` for Private Link (e.g., `api://<storageAccountName>.file.core.windows.net`).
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

The solution always performs the following actions when **Entra Kerberos (Hybrid)** is selected:

1. **Storage Account Creation**: Creates the Azure Storage Account.
2. **Identity Configuration**: Enables Entra Kerberos authentication on the storage account.
3. **Session Host Configuration**: Automatically configures the session hosts to retrieve the Kerberos token from the cloud.

### Authorization Boundary

- **Storage share:** Selected groups receive `Storage File Data SMB Share Contributor` at the `fileshares` data scope.
- **Profile directory:** Standard Authenticated Users/Creator Owner NTFS permissions protect each profile.
- **Sharding:** `ShardPerms` gives group N access to shard N; FSLogix continues after denied shares.
- **Graph identity:** Automates application/consent work only; it does not grant user access.

### Repair an existing storage-key profile share

An existing storage-key profile share moving to identity-based access may need its profile ACLs repaired. Follow the [FSLogix profile ACL repair runbook](../operate/repair-fslogix-profile-acl.md) for the prerequisites, safeguards, and validation.

### With User Assigned Managed Identity (Recommended)

Hybrid domain name and GUID are added when the domain name and both domain lookup credentials
are supplied, independently of the application-update identity.

When a private endpoint and the managed identity with the required permissions are supplied,
the solution updates each storage account application: it adds Private Link URIs to
`identifierUris`, adds `User.Read`, `openid`, and `profile` to `requiredResourceAccess`, and grants
admin consent.

### Without User Assigned Managed Identity

Without the identity or a private endpoint, perform the applicable application updates and
[grant admin consent][^1] manually for each storage account. When Private Link is used, add the
[Private Link identifier URIs][^2] without replacing existing identifiers.

> [!NOTE]
> When an application-update managed identity and private endpoint are supplied, shared orchestration performs these
> operations with
> [`Update-StorageAccountApplicationManifest.ps1`](../../deployments/shared/scripts/Update-StorageAccountApplicationManifest.ps1)
> and
> [`Grant-StorageAccountApplicationConsent.ps1`](../../deployments/shared/scripts/Grant-StorageAccountApplicationConsent.ps1).
> Otherwise, the applicable manual steps above remain required.

### Configuration flow and account coverage

For hybrid identities with Private Link, domain lookup credentials and an application-update
identity, the shared Azure Files orchestration runs this sequence:

```mermaid
flowchart TD
    A["Resolve Profile and optional Office prefixes<br/>N shards per role; same starting index"]
    A --> B["Create all storage accounts with AADKERB<br/>Accounts deploy in parallel"]
    B --> C["Configure file services, then shares, then private endpoints<br/>All accounts complete before configuration commands"]
    C --> D["Hybrid domain information<br/>Profile: all N accounts, then Office: all N"]
    D --> E["Manifest update<br/>Profile: all N applications, then Office: all N<br/>Add every Private Link identifier counterpart"]
    E --> F["NTFS permissions<br/>Profile: all N shares, then Office: all N<br/>Authenticated Users and Creator Owner"]
    F --> G["Admin consent<br/>Profile: all N enterprise applications, then Office: all N"]
    G --> H["Operator validation on every shard<br/>Domain properties, manifest, consent, ACL and SMB access"]
```

Each phase completes both roles before the next phase starts. A role is one Run Command,
not one account: two shards with Office enabled create four accounts and eight configuration
Run Commands (two roles times four phases). Each command processes two accounts.

Scripts receive the role prefix, `StorageCount` and `StorageIndex`, **not an array of account
resource IDs**. Hybrid and NTFS scripts construct every expected indexed account name.
Manifest and consent scripts construct every expected indexed application-name prefix and require
exactly one matching application for each account; missing applications are retried and then fail.
Consent separately waits for each service principal. All stages use the same role and shard range.
Existing/adopted or remote storage accounts are not configured by this create-storage path.

Storage resources deploy in parallel where safe; configuration commands and their account loops
run serially on the single helper VM. This avoids command overlap and preserves authentication
ordering. Work is linear in the number of accounts. Hybrid AD discovery and the ARM token are
acquired once per role; Graph scripts acquire a token once per command. NTFS obtains a
storage-specific token per account. There is still repeated Graph work: consent looks up the Microsoft
Graph service principal for every account, and each role resolves its groups separately. This is
bounded redundancy, not a missed-account or quadratic loop.

Conditional paths matter:

- Hybrid domain information is patched only when domain name and both lookup credentials exist.
- Hybrid manifest and consent commands require Private Link and the application-update identity.
  Without that identity, the corresponding manual operations remain required.
- Cloud-only uses the same role/range processing, skips hybrid domain lookup, and enables the
  cloud group SID tag during manifest configuration. Its Graph commands do not require Private Link.
- Disabling Office containers omits the Office role entirely.

Offline regression tests prove parameter wiring, two-shard processing and group/ACL mapping,
not successful authentication in a tenant. Run the live checks below on every deployed account.

### Verify every storage shard

Apply these checks to **every Profile and Office account**, not only the first shard:

- Verify the storage account's Azure Files identity configuration is `AADKERB` and, when domain
  lookup credentials were supplied, contains the expected domain name and GUID.
- In each app registration manifest, preserve every existing file endpoint identifier and add
  its Private Link counterpart. This includes bare `HTTP/`, `HOST/`, and `CIFS/` entries as well
  as `api://<tenantId>/...` entries, using the storage suffix for your cloud. Follow Microsoft's
  [Private Link error 1326 guidance][^2]; do not replace public endpoint identifiers.
- Verify tenant-wide admin consent for `openid`, `profile`, and `User.Read` on every storage
  enterprise application.
- Check each shard's file-share Azure RBAC assignment and its standard share-root NTFS ACL (Authenticated Users and Creator Owner). Confirm that its assigned group, not another shard's group, can create a container. Test SMB access from representative session hosts.

The Graph Run Commands receive the same `StorageCount` and `StorageIndex` as hybrid domain
configuration and NTFS commands. They retry discovery of missing applications/service principals
and fail explicitly instead of accepting a partial set. This guards against propagation delays;
it does not replace live authentication and authorization checks.

For a partially completed deployment, inspect Run Command output and the helper VM transcripts
before cleanup, then repair each affected account through the approved operator process. Re-running
manifest updates preserves existing identifiers and does not duplicate Private Link entries.
Do not assume that redeploying a host pool forces unchanged successful Run Commands to execute.

Regardless of identity automation, exclude each storage account application from Conditional Access
policies requiring MFA; search for `[Storage Account] <your-storage-account-name>.file.<environmentSuffix>`.
Follow Microsoft's [MFA exclusion guidance][^5].

[^1]: [Grant Admin Consent to the New Service Principal](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cregkey#grant-admin-consent-to-the-new-service-principal)
[^2]: [Update the identifier Uris](https://learn.microsoft.com/en-us/troubleshoot/azure/azure-storage/files/security/files-troubleshoot-smb-authentication?toc=%2Fazure%2Fstorage%2Ffiles%2Ftoc.json&tabs=azure-portal#error-1326---the-username-or-password-is-incorrect-when-using-private-link)
[^5]: [Exclude the Storage Account Application from MFA](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune#disable-multifactor-authentication-on-the-storage-account)

**Next:** [Repair existing profile share ACLs](../operate/repair-fslogix-profile-acl.md).
