[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](solutions/image-build/README.md) | [**Artifacts**](solutions/image-management/artifacts.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

↩ **Back to:** [Host Pool Deployment](solutions/host-pools/README.md)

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
See [OSS eligibility and the current FederalAVD identity boundary](reference/features.md#object-specific-settings-and-session-host-identity).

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
[external-host storage workflow](../deployments/add-ons/fslogixStorage/README.md#external-citrix-or-vdi-hosts-with-entra-kerberos-and-oss).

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
[host identity boundary](reference/features.md#object-specific-settings-and-session-host-identity).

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

Use [`Reset-FSLogixProfileAcl.ps1`](../tools/Reset-FSLogixProfileAcl.ps1) to migrate an
existing, dedicated Azure Files profile share whose directories are named
`username_S-1-12-1-...`. The script converts each cloud SID to its Entra object ID and
reads the synchronized user's `onPremisesSecurityIdentifier` from Microsoft Graph.
There is no username matching, SID guessing, or domain-controller lookup. It rejects
missing users, missing/invalid AD SIDs, users not currently synchronized, unexpected
root items, and reparse points before changing permissions.

#### Requirements

- Windows with PowerShell 7.2 or later and `Az.Accounts`. No Microsoft Graph SDK
  modules are required. The tool does not install modules or sign in.
- An existing `Connect-AzAccount` session for the specified tenant and correct cloud.
  Graph calls use `Get-AzAccessToken` and `Invoke-RestMethod`, following the repository's
  direct REST pattern. The session's identity/application must be authorized to
  read users' full profiles in Microsoft Graph.
  Delegated **`User.Read.All` requires administrator consent**; `User.Read` and
  `User.ReadBasic.All` are insufficient for reading other users' AD SIDs. After
  consent, an ordinary tenant member can generally run the lookup, subject to tenant
  restrictions. A service principal or managed identity can instead use application
  `User.Read.All` with administrator consent. Existing broader Graph read permissions
  can also satisfy the lookup. An Azure RBAC role alone does not grant Graph access,
  and acquiring a token does not grant missing Graph permissions. No Graph write
  permissions are needed.
- An already authenticated SMB connection with permission to set arbitrary owners
  and DACLs, such as a storage-key administrative connection. Graph permissions do
  not grant filesystem access. Supply a UNC share root or a mapped drive root such
  as `Z:\`; the mapping must point directly to the share root and be visible in the
  PowerShell session running the tool. Local drives and mappings to subdirectories
  are rejected. The tool resolves mapped drives to UNC paths before enumeration
  and native ACL operations; it does not create mappings or supply credentials.
  `ProfileUsersGroupSid` defaults to `Authenticated Users` (`S-1-5-11`).
  `AdministratorGroupSid` is optional with no default and accepts only AD SIDs,
  not `BUILTIN\Administrators`. Supply actual on-premises group SIDs, not Entra
  object IDs.
- All profile sessions signed out, VHD/VHDX containers detached, and other writers
  stopped throughout the operation. Allow a maintenance window for enumeration,
  per-item ownership changes, ACL resets, and verification.

```powershell
# Select the authorized Azure environment for your deployment.
Connect-AzAccount -Environment AzureUSGovernment -Tenant $tenantId
Get-AzContext | Select-Object Account, Tenant, Environment

$repair = @{
    SharePath = '\\account.file.core.usgovcloudapi.net\profile-containers'
    TenantId = $tenantId
}

# Alternatively, use an already authenticated mapping to the share root:
# $repair.SharePath = 'Z:\'
# Optional administrator grant and group-scoped profile creation:
# $repair.AdministratorGroupSid = 'S-1-5-21-111111111-222222222-333333333-2001'
# $repair.ProfileUsersGroupSid = @('S-1-5-21-111111111-222222222-333333333-2002')
# Optional authorized Microsoft Graph origin override (for example, DoD):
# $repair.GraphEndpoint = 'https://dod-graph.microsoft.us'

# Read-only preview: inspect every cloud-SID to AD-SID mapping.
.\tools\Reset-FSLogixProfileAcl.ps1 @repair | Format-Table FolderName, UserPrincipalName, OnPremisesSid

# Test the write gate without changing permissions.
.\tools\Reset-FSLogixProfileAcl.ps1 @repair -Apply -WhatIf

# Destructive reset, with a confirmation prompt.
.\tools\Reset-FSLogixProfileAcl.ps1 @repair -Apply
```

The Graph origin defaults to `MicrosoftGraphUrl` in the active Az environment's
extended properties, never the legacy Azure AD Graph URL. `-GraphEndpoint` overrides
that origin and is used for both the token audience and REST requests. There is no
automatic public-cloud fallback, cross-cloud retry, or HTTP redirect. For Secret
or Top Secret, use the authorized environment metadata or explicitly supply the
endpoint documented inside the enclave; this tool does not infer those values.
Graph errors, including denied access or missing users, stop preflight before any
ACL change. Tokens are obtained through the captured Az context for each uncached
user lookup so Az.Accounts can refresh credentials as needed.

`-Apply` replaces the **entire root DACL**, removing existing explicit grants and
denies. If `AdministratorGroupSid` is supplied, it also sets the root owner to that
group; otherwise the existing root owner is preserved. The new DACL has:

| Principal | Access | Applies to |
| --- | --- | --- |
| AD administrator group (only when supplied) | Full Control | This folder, subfolders and files |
| Profile-user groups (default: Authenticated Users) | Modify | This folder only |
| CREATOR OWNER | Modify | Subfolders and files only |

**Azure Files' built-in Administrators group is empty**, so the tool does not
default to or accept `S-1-5-32-544`. Supply `AdministratorGroupSid` with a real
synchronized AD administrator group SID when administrator Full Control is required.
If omitted, existing administrator grants are removed with the old DACL and none
are added; preserving the root owner does not grant inherited administrator access
to profile contents. This intentionally omits the administrator ACE from Microsoft's
recommended ACL; retain a storage-key administrative connection for the repair.
`Authenticated Users` broadly permits authenticated identities admitted by the
share-level authorization gate to create profile folders; override
`ProfileUsersGroupSid` to scope profile creation to selected AD groups.

Every profile directory, nested directory, and file is owned by the mapped **AD
user SID**. The script resets descendants parent-first to inherited permissions
only, regenerating CREATOR OWNER-derived user access. It verifies ownership,
inheritance, administrator Full Control when requested, user Modify, and absence of
unexpected ACEs. The user-access rules follow Microsoft's FSLogix-specific recommendation, not Azure Files'
general-purpose default ACL. Unlike the deployment-time
[`Set-NtfsPermissionsAzureFiles.ps1`](../deployments/shared/scripts/Set-NtfsPermissionsAzureFiles.ps1),
this repair targets existing content and permits an optional AD administrator
group grant. The deployment script is not invoked or changed.

**There is no backup, rollback, or transaction.** A failure can leave partial
changes; the tool stops with an error. Decide whether to retain a recovery copy
before running. Existing audit ACLs are not deliberately replaced. No folders are
renamed, no share-level RBAC or Kerberos settings are changed, and ACLs **inside**
VHD/VHDX files are not changed. The tool holds the file inventory in memory and
checks for inventory changes, but cannot prevent concurrent activity.

Afterward, independently validate share-level authorization (normally SMB Share
Contributor for profile users), remove storage-key connections from the **test
client**, and use fresh Kerberos-authenticated sessions to prove:

1. A user opens their existing profile rather than creating a new empty profile.
2. The user can modify their container but cannot open another user's container.
3. If an administrator group SID was supplied, its members retain expected access.

Existing cloud-SID folder names need not match filesystem owner SIDs. FSLogix
container discovery is a separate concern: confirm current naming settings and
session-host identity still locate these directories before changing names or
declaring the migration complete. Local NTFS tests do not establish Azure Files
or FSLogix runtime success.

Sources: [Microsoft FSLogix storage permissions](https://learn.microsoft.com/en-us/fslogix/how-to-configure-storage-permissions),
[Graph user properties](https://learn.microsoft.com/en-us/graph/api/resources/user),
[Get user permissions](https://learn.microsoft.com/en-us/graph/api/user-get), and
[Graph permissions reference](https://learn.microsoft.com/en-us/graph/permissions-reference#userreadall).

### With User Assigned Managed Identity (Recommended)

If you provide the Resource ID of the Managed Identity with the required permissions:

1. **Domain Name and Guid**: Added to the identity configuration for Entra Kerberos.
2. **App Registration Automation**: The solution automatically updates the App Registration associated with the Storage Account:
    - Adds Private Link URIs (e.g., `api://<storageAccountName>.privatelink.file.core.windows.net`) to `identifierUris`.
    - Adds `User.Read`, `openid`, and `profile` to `requiredResourceAccess`.
    - Grants Admin Consent for these permissions.

### Without User Assigned Managed Identity

If you do **not** provide the Managed Identity:

1. **Manual Configuration Required**: You must manually perform the following steps after deployment:
    - **Grant Admin Consent**[^1]:
        1. Navigate to **App registrations** in the Azure Portal.
        2. Select **All applications** and search for the storage account name.
        3. Select **API permissions** and click **Grant admin consent for [Tenant Name]**.
    - **Update Manifest (Private Link)**[^2]:
        1. Navigate to **App registrations** and select the storage account application.
        2. Select **Manifest**.
        3. Locate the `identifierUris` array and add the private link URIs (e.g., `api://<storageAccountName>.privatelink.file.core.windows.net`).
        4. Save the changes.

> [!NOTE]
> When an application-update managed identity is supplied, shared orchestration performs these
> operations with
> [`Update-StorageAccountApplicationManifest.ps1`](../deployments/shared/scripts/Update-StorageAccountApplicationManifest.ps1)
> and
> [`Grant-StorageAccountApplicationConsent.ps1`](../deployments/shared/scripts/Grant-StorageAccountApplicationConsent.ps1).
> Without that identity, the manual steps above remain required.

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
    E --> F["NTFS permissions<br/>Profile: all N shares, then Office: all N<br/>Shard i receives group i"]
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
- Check the share-root NTFS ACL on each shard and confirm that its assigned group, not another
  shard's group, can create a container. Test SMB access from representative session hosts.

The Graph Run Commands receive the same `StorageCount` and `StorageIndex` as hybrid domain
configuration and NTFS commands. They retry discovery of missing applications/service principals
and fail explicitly instead of accepting a partial set. This guards against propagation delays;
it does not replace live authentication and authorization checks.

For a partially completed deployment, inspect Run Command output and the helper VM transcripts
before cleanup, then repair each affected account through the approved operator process. Re-running
manifest updates preserves existing identifiers and does not duplicate Private Link entries.
Do not assume that redeploying a host pool forces unchanged successful Run Commands to execute.

Regardless of whether you use the Managed Identity or not, the following step is required:

- **MFA Exclusion**[^5]: The storage account application(s) must be excluded from Conditional Access policies requiring MFA.
    1. Navigate to **Entra ID > Security > Conditional Access**.
    2. Identify policies that enforce MFA for all cloud apps or specific apps.
    3. Exclude the storage account application (Service Principal) created by the deployment. The storage account app should have the same name as the storage account in the conditional access exclusion list. When searching for the storage account app in the conditional access exclusion list, search for: `[Storage Account] <your-storage-account-name>.file.<environmentSuffix>`. Remember to replace `<your-storage-account-name>` with the proper value.

[^1]: [Grant Admin Consent to the New Service Principal](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cregkey#grant-admin-consent-to-the-new-service-principal)
[^2]: [Update the identifier Uris](https://learn.microsoft.com/en-us/troubleshoot/azure/azure-storage/files/security/files-troubleshoot-smb-authentication?toc=%2Fazure%2Fstorage%2Ffiles%2Ftoc.json&tabs=azure-portal#error-1326---the-username-or-password-is-incorrect-when-using-private-link)
[^5]: [Exclude the Storage Account Application from MFA](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune#disable-multifactor-authentication-on-the-storage-account)
