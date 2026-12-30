[FederalAVD](../../README.md) › [Docs](../README.md) › [Operate](README.md) › Repair FSLogix profile share ACLs
**Repair FSLogix profile share ACLs**

# Repair FSLogix profile share ACLs

Use this runbook for an existing storage-key profile share moving to identity-based access. Plan the identity and storage requirements in the [hybrid Entra Kerberos guide](../plan/entra-kerberos-hybrid.md) before starting.

## Repair an existing storage-key profile share

Use [`Reset-FSLogixProfileAcl.ps1`](../../tools/Reset-FSLogixProfileAcl.ps1) to migrate an
existing, dedicated Azure Files profile share whose directories are named
`username_S-1-12-1-...`. The script converts each cloud SID to its Entra object ID and
reads the synchronized user's `onPremisesSecurityIdentifier` from Microsoft Graph.
There is no username matching, SID guessing, or domain-controller lookup. It rejects
missing users, missing/invalid AD SIDs, users not currently synchronized, unexpected
root items, and reparse points before changing permissions.

### Requirements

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
[`Set-NtfsPermissionsAzureFiles.ps1`](../../deployments/shared/scripts/Set-NtfsPermissionsAzureFiles.ps1),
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

**Next:** [Verify every storage shard](../plan/entra-kerberos-hybrid.md#verify-every-storage-shard).
