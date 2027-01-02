[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Identity
[Plan overview](README.md) · **Identity**

# Identity

Choose the session-host join and profile-storage authentication method for your environment. Review the [hybrid](entra-kerberos-hybrid.md) and [cloud-only](entra-kerberos-cloud-only.md) Entra Kerberos guides for their prerequisites and operating steps.

## Identity Solutions

This solution supports five different identity configurations to meet various organizational requirements. The `identitySolution` parameter determines how user authentication, session host domain membership, and azure files authentication are handled.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/identity-profile-storage-dark.png">
  <img alt="Identity picker: Active Directory Domain Services and Entra Domain Services use domain-joined hosts; Entra Kerberos hybrid, Entra Kerberos cloud-only and Entra ID storage keys use Entra-joined hosts. AD DS is the only option for Azure NetApp Files, cloud-only Entra Kerberos is Azure Commercial only, and with storage keys every host can open every profile." src="../images/identity-profile-storage.png">
</picture>

In the Portal form, choose **Session Host Join Type** under **Session Hosts > Virtual Machine Identity**. For **Microsoft Entra joined** hosts that use FSLogix, also choose **FSLogix Authentication Method** on **User Profiles**. The form sets `identitySolution` from those choices.

### Active Directory Domain Services (ADDS)

This is the traditional hybrid identity model where both user accounts and session hosts exist in the same Active Directory domain.

**Requirements:**

- Active Directory Domain Services domain controllers deployed in Azure or on-premises
- Entra Id Connect for identity synchronization
- Network connectivity between Azure and on-premises (VPN/ExpressRoute) if domain controllers are not deployed to Azure.
- Custom DNS configuration pointing to domain controllers

**Session Host Behavior:**

- Session hosts are domain-joined to the Active Directory domain
- Users authenticate using their traditional domain credentials
- Group Policy can be applied from domain controllers

**FSLogix Storage:**

- Supports both Azure Files and Azure NetApp Files
- Azure Files storage accounts are registered in Active Directory by creating storage computer
  objects; the temporary deployment VM remains in a workgroup
- Azure NetApp Files domain integration still requires the temporary deployment VM to join the domain
- Kerberos authentication with AES256 for Azure Files; created Azure NetApp Files AD connections separately enable AES encryption
- See [FSLogix Profile Storage](fslogix-architecture.md#fslogix-profile-storage) for complete configuration details

**Parameter Configuration:**

Use a Key Vault reference for the domain-join password; keep the secret out of the documentation and parameter file. The host-pool template reads the `DomainJoinUserPassword` secret from `existingCredentialsKeyVaultResourceId` when the password parameter is empty.

```bicep
identitySolution = 'ActiveDirectoryDomainServices'
domainName = 'contoso.com'                                   // Required: Domain FQDN
domainJoinUserPrincipalName = 'svc-avd@contoso.com'          // Required (unless existingCredentialsKeyVaultResourceId is provided)
domainJoinUserPassword = ''                                  // Keep empty when using the Key Vault reference
existingCredentialsKeyVaultResourceId = '<resourceId>'       // Key Vault containing DomainJoinUserPassword
vmOUPath = 'OU=AVD,OU=Computers,DC=contoso,DC=com'           // Optional: Session hosts; storage objects inherit this when fslogixOUPath is empty
```

### Entra Domain Services

This cloud-managed domain service option provides domain services without requiring on-premises domain controllers.

**Requirements:**

- Entra Domain Services (managed domain)
- User accounts can be native to Entra Id or be synchronized from Active Directory Domain Services
- Virtual network integration with Entra Id Domain Services

**Session Host Behavior:**

- Session hosts are domain-joined to the Entra Domain Services managed domain
- Users authenticate using synchronized identities
- Managed Group Policy through Entra Id Domain Services

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Azure Files storage accounts are registered with Entra Domain Services; the temporary deployment
  VM remains in a workgroup and uses explicit credentials for directory operations
- See [FSLogix Profile Storage](fslogix-architecture.md#fslogix-profile-storage) for complete configuration details

**Parameter Configuration:**

```bicep
identitySolution = 'EntraDomainServices'
domainName = 'contoso.com'                                   // Required: Domain FQDN
domainJoinUserPrincipalName = 'svc-avd@contoso.com'          // Required (unless existingCredentialsKeyVaultResourceId is provided)
domainJoinUserPassword = ''                                  // Keep empty when using the Key Vault reference
existingCredentialsKeyVaultResourceId = '<resourceId>'       // Key Vault containing DomainJoinUserPassword
vmOUPath = 'OU=AADDC Computers,DC=contoso,DC=com'            // Optional: Session hosts; storage objects inherit this when fslogixOUPath is empty
```

### Entra Kerberos (Hybrid)

This hybrid approach allows session hosts to be Entra joined while still supporting traditional Active Directory user accounts for Azure Files access.

**Requirements:**

- On-premises Active Directory Domain Services
- Entra Id Connect with Password Hash Synchronization or Pass-through Authentication
- Entra Id Kerberos functionality enabled
- No AD lookup account or helper-VM domain-controller connectivity for Azure Files group restrictions.
  Selected Entra groups are authorized to matching file shares through Azure RBAC.

**Session Host Behavior:**

- Session hosts are Entra Id joined (not domain-joined)
- Users authenticate with Entra Id credentials that are synced from Active Directory
- Device management through Intune (if `intuneEnrollment = true`)

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Storage accounts use Entra Id Kerberos authentication
- User accounts must exist in Active Directory (synchronized to Entra Id)
- See [FSLogix Profile Storage](fslogix-architecture.md#fslogix-profile-storage) for complete configuration details

> [!IMPORTANT]
> Hybrid group restriction uses per-share Azure RBAC and does not require an AD lookup account,
> domain credentials, or helper-VM domain-controller connectivity. A Graph identity is optional for
> storage application and consent automation.
>
> See [Entra Kerberos for Azure Files with Hybrid Identities](../plan/entra-kerberos-hybrid.md).

**Parameter Configuration:**

```bicep
identitySolution = 'EntraKerberos-Hybrid'
fslogixAppUpdateUserAssignedIdentityResourceId = '<resourceId>' // Optional: manifest and consent automation
```

### Entra Kerberos (Cloud-Only)

This is a pure cloud identity solution using only Entra Id identities with no on-premises dependencies.

**Requirements:**

- Entra Id tenant with user accounts
- No on-premises Active Directory required

**Session Host Behavior:**

- Session hosts are Entra Id joined
- Users authenticate with Entra Id credentials
- Device management through Intune (if `intuneEnrollment = true`)

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Storage accounts use Entra Kerberos authentication
- See [FSLogix Profile Storage](fslogix-architecture.md#fslogix-profile-storage) for complete configuration details

> [!IMPORTANT]
> For Entra Kerberos with Cloud Only Identities, this solution can automate the required App Registration updates (Private Link URIs, group support tag, and admin consent), if you provide a User Assigned Managed Identity with the correct permissions.
>
>
> See [Entra Kerberos Cloud Only Support for Azure Files](../plan/entra-kerberos-cloud-only.md) for details on the required permissions and manual steps if you choose not to use the automation.

**Limitations:**

- **Azure Commercial only.** Microsoft supports Entra Kerberos for cloud-only identities only in Azure Public regions, so this option is not available in Azure Government, Secret, or Top Secret. See [regional availability](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable#regional-availability-for-microsoft-entra-kerberos).

**Parameter Configuration:**

```bicep
identitySolution = 'EntraKerberos-CloudOnly'
fslogixAppUpdateUserAssignedIdentityResourceId = '<resourceId>' // Optional: Required for automated configuration
```

### Entra Id (using Storage Account Keys)

**Configuration:** `identitySolution = 'EntraId'`

This is a pure cloud identity solution using only Entra Id identities with no on-premises dependencies.

**Requirements:**

- Entra Id tenant with user accounts
- No on-premises Active Directory required
- Optional: Intune enrollment for device management

**Session Host Behavior:**

- Session hosts are Entra Id joined
- Users authenticate with Entra Id credentials
- Device management through Intune (if `intuneEnrollment = true`)

**FSLogix Storage:**

- Supports Azure Files only (Azure NetApp Files not supported)
- Session hosts use storage account keys for authentication (no Kerberos)
- Single storage account only - no sharding or NTFS permissions
- See [FSLogix Profile Storage](fslogix-architecture.md#fslogix-profile-storage) for complete configuration details

**Parameter Configuration:**

```bicep
identitySolution = 'EntraId'
```

**Next:** [FSLogix architecture](fslogix-architecture.md).
