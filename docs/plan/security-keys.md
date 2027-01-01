[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Encryption keys
[Plan overview](README.md) · **Encryption keys**

# Encryption keys

Review the available customer-managed key parameters and their service-specific requirements before deployment.

## Customer Managed Keys for Encryption

Customer-managed keys (CMK) allow your organization to hold and control the encryption keys protecting data at rest, rather than delegating that responsibility to Microsoft-managed keys. **The default for all key management parameters in this solution is `PlatformManaged` — CMK is opt-in.** Compliance environments should explicitly select a CMK option appropriate to their requirements.

### Services and Parameters

CMK is applied across the solution through five parameters, each independently controlled:

| Parameter | Template | Protects |
| --- | --- | --- |
| `keyManagementDisks` | `hostpool.bicep` | Session host VM managed disks (OS + data) via Disk Encryption Set |
| `keyManagementStorage` | `hostpool.bicep` | FSLogix Azure Files storage accounts |
| `keyManagementRecoveryServicesVault` | `hostpool.bicep` | Recovery Services Vault (personal host pool VM backup) |
| `keyManagementStorageAccounts` | `imageManagement.bicep` | Artifacts and build logs storage accounts |
| `keyManagementGalleryImageVersions` | `imageManagement.bicep` | Compute Gallery image versions via Disk Encryption Set |

Each parameter accepts: `PlatformManaged` (default), `CustomerManaged`, or `CustomerManagedHSM`. The disk parameters additionally accept `PlatformManagedAndCustomerManaged` and `PlatformManagedAndCustomerManagedHSM` for double encryption (two independent key layers on managed disks).

> **Storage accounts always use infrastructure encryption** (`requireInfrastructureEncryption: true`) regardless of the CMK setting — the platform encryption layer is always present. Enabling CMK on a storage account therefore always produces double encryption without requiring a separate parameter value.

### Compliance Guidance

The following historical control-mapping statements require authorization-owner review. They are
not current compliance guidance; selecting CMK alone does not establish a control outcome.

> [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) **SC-28 (Protection of Information at Rest)** requires cryptographic mechanisms to protect the confidentiality and integrity of information at rest. **SC-28(1)** extends this to cryptographic protection for specific categories of data. CMK satisfies these controls by ensuring your organization retains key custody — Microsoft cannot decrypt your data without access to your Key Vault.
>
> Microsoft's [Secure Future Initiative (SFI)](https://www.microsoft.com/en-us/security/blog/2024/05/03/security-above-all-else-expanding-microsofts-secure-future-initiative/) identifies key management and identity-bound encryption as foundational to a Zero Trust security posture. Storing keys in Azure Key Vault Premium with HSM protection (FIPS 140 Level 3 validated) and configuring automatic key rotation aligns with SFI's principle of protecting identities and secrets at every layer.
>
> For IL5 environments, CMK with HSM protection is required. See [IL5 Isolation](compliance/dod-srg.md#dod-cloud-computing-srg--impact-level-5-il5).

**Reference:** [Azure Server-Side Encryption - Microsoft Docs](https://learn.microsoft.com/azure/virtual-machines/disk-encryption)

**Deployed Resources:**

- Azure Key Vault Premium (when CMK is selected inline)
  - Key Encryption Keys (one per protected scope — VM disks, FSLogix storage accounts, Recovery Services Vault, or gallery image versions)
  - Automatic key rotation policy (configurable via `keyExpirationInDays`, default 180 days)
- User-Assigned Managed Identity (for PaaS CMK — FSLogix storage accounts)
- System-Assigned Managed Identity (for Recovery Services Vault CMK — SAI is always used; Azure also requires it when the vault has a private endpoint)
- Disk Encryption Set (for disk and gallery image version CMK)

> **Recovery Services Vault CMK with private endpoints:** A personal host pool can use CMK and a private endpoint for its VM Recovery Services vault. `backupPrivateEndpoint`, `backupPublicNetworkAccess`, `keyVaultPrivateEndpoint`, and `keyVaultPublicNetworkAccess` are separate settings; `backupPrivateEndpoint` and `keyVaultPrivateEndpoint` default from `deployPrivateEndpoints`. Azure Backup is a [trusted Microsoft service](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints#trusted-services) and may use the Key Vault firewall bypass when public access is disabled. Validate the selected network path and key access; these settings provide implementation evidence but do not by themselves establish control outcomes. See [Personal Host Pool VM Backup](../plan/bcdr.md#personal-host-pool-vm-backup) in the BCDR guide for full details.

**Next:** [DoD SRG guidance](compliance/dod-srg.md).
