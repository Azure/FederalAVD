[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › [Compliance](README.md) › DoD SRG IL4 / IL5 and Confidential Computing
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](README.md)

# DoD SRG IL4 / IL5 and Confidential Computing

## DoD Cloud Computing SRG — Impact Level 4 (IL4)

**Reference:** [DoD Cloud Computing SRG](https://public.cyber.mil/dccs/dccs-documents/) | [Azure Government IL4 documentation](https://learn.microsoft.com/en-us/azure/compliance/offerings/offering-dod-il4)

The DoD SRG uses FedRAMP baselines with additional requirements. A FedRAMP High platform
authorization does not by itself authorize the mission owner's IL4 workload. Confirm the applicable
SRG requirements, service scope, contract, and authorization conditions.

| Requirement | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- |
| Data must reside in US Government regions | Deploy to `usgovvirginia`, `usgovarizona`, or `usgovtexas` (or US DoD regions). The solution supports all Azure Government regions. | Configurable | `location` parameter |
| Encryption in transit for all data flows | TLS enforced on all PaaS endpoints. AVD session traffic encrypted. Storage accounts reject HTTP. | Automatic | Built-in |
| Encryption and customer key control | CMK can provide owner key control for disks, FSLogix storage, and personal VM backup. Select it according to the workload's authorization requirements, organizational policies, or security design. IL4 and NIST/FedRAMP labels alone do not establish a blanket CMK or disk double-encryption mandate. Assess snapshot data and vault metadata separately. | Inherited + Configurable | Applicable `keyManagementDisks`, `keyManagementStorage`, and `keyManagementRecoveryServicesVault` selections |
| Restricted network exposure | Configure private endpoints and public access restrictions; endpoint creation alone does not disable public access. Advanced firewall requirements use the Host Pool entry's service-specific parameter-file inputs. | Configurable | Host Pool `storagePublicNetworkAccess`, `keyVaultPublicNetworkAccess`, `backupPublicNetworkAccess`, independent endpoint/subnet overrides, and separate AVD Private Link inputs |
| Audit logging | Log Analytics workspace + AVD Insights DCR active. Key Vault and RSV diagnostic logs enabled. | Automatic | `enableMonitoring: true` (default) |
| MFA for all administrative access | Enforced via Entra ID Conditional Access Policy — outside this solution's scope but applies to the same identity plane. | External | Entra ID CA Policy |

---

## DoD Cloud Computing SRG — Impact Level 5 (IL5)

**Reference:** [Azure Government IL5 documentation](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5)

IL5 adds separation requirements. Microsoft's documented cryptographic-separation approach
uses owner-managed keys held in FIPS-validated HSMs; its applicability depends on the service,
region, and approved design. This is an IL5-specific implementation requirement, not a
universal requirement for every government workload.

> **Dedicated Hosts are mandatory in US Gov regions.** Per the DoD SRG and [Azure Government IL5 guidance](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5#virtual-machines): *"When you deploy VMs in Azure Government regions US Gov Arizona, US Gov Texas, and US Gov Virginia, you must use Azure Dedicated Host."* In the dedicated DoD regions (US DoD Central, US DoD East) physical separation is provided by design and Dedicated Hosts are not required.
>
> **Unsupported configurations:** If the required isolation cannot be provided, consult the AO and cloud provider about approved alternatives. Do not assume that cost or an internal risk acceptance overrides the platform authorization's conditions.

**Existing wording requiring review:** The earlier Features guidance stated the following. It is
not verified as an approved exemption and must not be used to bypass the isolation requirements
above:

> **Exemptions:** If Dedicated Hosts are operationally or financially infeasible, you may request a technical exception through your Authorizing Official (AO). Any exception must be documented in your SSP with compensating controls and a formal written risk acceptance.

| Requirement | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- |
| Compute isolation — dedicated physical hosts (US Gov AZ/TX/VA) | Standard session hosts can use pre-provisioned Azure Dedicated Host(s) or a Dedicated Host Group. Verify the selected host SKU, region, and placement. | Configurable | `dedicatedHostResourceId` or `dedicatedHostGroupResourceId` |
| HSM-backed CMK for cryptographic separation | Use owner-managed, HSM-protected keys for resources within the documented cryptographic-separation scope. This solution creates RSA-HSM keys in Premium Key Vaults when an HSM mode is selected. Current Microsoft documentation identifies FIPS 140-3 Level 3 validated HSMs for Key Vault Premium and Managed HSM; verify service and cloud scope. Disk double encryption is a separate policy/design choice, and snapshot vault metadata needs its own applicability assessment. | Configurable | Applicable `CustomerManagedHSM` or supported `PlatformManagedAndCustomerManagedHSM` selections |
| HSM keys for image pipeline resources in scope | Select HSM-backed CMK for storage accounts and gallery image versions where required by the approved image pipeline design. Do not infer a requirement for every logging or metadata resource solely from the IL5 label. | Configurable | `keyManagementStorageAccounts: CustomerManagedHSM`, `keyManagementGalleryImageVersions: CustomerManagedHSM` |
| Disk encryption and owner key control | This solution offers managed-disk SSE with a CMK-backed Disk Encryption Set. Microsoft documents other encryption paths too; validate the selected mechanism against the current authorization requirements. Encryption at host complements disk encryption but does not provide customer key control by itself. Require double encryption only where the applicable policy or design calls for it. | Configurable | `keyManagementDisks: CustomerManagedHSM` or supported `PlatformManagedAndCustomerManagedHSM`; `encryptionAtHost` |
| VM private disk export/import access (optional) | A Disk Access private endpoint provides private disk export/import connectivity. Verify the disk's network access policy and public access settings separately; an endpoint alone does not block every public path. | Configurable | `deployPrivateEndpoints: true`, `hostPoolResourcesPrivateEndpointSubnetResourceId`, and Personal host pool disk/backup configuration |

### Example IL5-Oriented Settings — Not a Complete Authorization Baseline

These are illustrative **standard host-pool** settings for a design using dedicated compute,
HSM-backed CMK, private connectivity, and backup. They are not universally required values or
a complete parameter file. Replace placeholder IDs, supply the remaining deployment inputs,
and review the applicable authorization and policy assignments. For Confidential VMs, use a
supported CMK mode rather than the double-encryption example.

```json
{
  "dedicatedHostGroupResourceId": { "value": "<dedicated-host-group-resource-id>" },
  "keyManagementDisks": { "value": "PlatformManagedAndCustomerManagedHSM" },
  "keyManagementStorage": { "value": "CustomerManagedHSM" },
  "keyManagementRecoveryServicesVault": { "value": "CustomerManagedHSM" },
  "storagePublicNetworkAccess": { "value": "Disabled" },
  "keyVaultPublicNetworkAccess": { "value": "Disabled" },
  "backupPublicNetworkAccess": { "value": "Disabled" },
  "deployPrivateEndpoints": { "value": true },
  "operationsPrivateEndpointSubnetResourceId": { "value": "<operations-private-endpoint-subnet-resource-id>" },
  "hostPoolResourcesPrivateEndpointSubnetResourceId": { "value": "<host-pool-private-endpoint-subnet-resource-id>" },
  "recoveryServicesVaultStorageRedundancy": { "value": "GeoRedundant" },
  "fslogixProfileStorageRedundancy": { "value": "ZoneRedundant" },
  "recoveryServices": { "value": true }
}
```

And for image management:

```json
{
  "keyManagementStorageAccounts": { "value": "CustomerManagedHSM" },
  "keyManagementGalleryImageVersions": { "value": "CustomerManagedHSM" }
}
```

---

## Confidential Computing (Optional Deep Isolation)

For workloads requiring hardware-level memory encryption and attestation (beyond IL5 compute isolation):

| Capability | Implementation | Parameter |
| --- | --- | --- |
| Hardware-isolated VM execution | Confidential VMs use AMD SEV-SNP or Intel TDX to encrypt VM memory in hardware. The hypervisor cannot read guest memory. | `securityType: ConfidentialVM` |
| Confidential OS disk encryption | Optional confidential OS disk encryption uses a secure-release key and attestation policy; VM type and HSM selection alone do not enable it. | `securityType: ConfidentialVM`, `confidentialVMOSDiskEncryption: true`, and supported CMK configuration |
| Key release policy | Secure-release keys are exportable only to an attested environment matching their release policy. Do not describe these keys as never leaving the HSM or receiving ordinary CMK automatic rotation. Validate policy/cloud compatibility and manage their lifecycle separately. | Confidential OS disk encryption path; see [Key Vault key release and attestation](https://learn.microsoft.com/en-us/azure/key-vault/keys/secure-keys#key-release-and-attestation) |
