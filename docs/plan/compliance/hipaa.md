[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › [Compliance](README.md) › HIPAA Security Rule
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](README.md)

# HIPAA Security Rule

## HIPAA Security Rule (Healthcare)

**Reference:** [45 CFR Part 164, Subpart C — Security Standards](https://www.hhs.gov/hipaa/for-professionals/security/index.html) | [NIST SP 800-66 Rev 2 (HIPAA Implementation Guide)](https://csrc.nist.gov/pubs/sp/800/66/r2/final)

HIPAA Technical Safeguards (§164.312) govern the technology and policy that protects ePHI (electronic Protected Health Information). FederalAVD supports the technical safeguards of a HIPAA-aligned AVD deployment for healthcare organizations, health plans, and their business associates.

> **HIPAA flexibility note:** HIPAA uses "Required" and "Addressable" specifications. Addressable specifications must be implemented if reasonable and appropriate; if not, the organization must document why and implement an equivalent measure. This table notes which specification type applies.

| §164.312 Specification | Type | Requirement | Implementation | Parameter |
| --- | --- | --- | --- | --- |
| **(a)(1)** Access Control — Unique User Identification | Required | Each user must have a unique identifier | Entra ID assigns unique user identities; no shared accounts in AVD | Automatic |
| **(a)(2)(i)** Unique User ID | Required | Assign unique name/number for tracking identity | Entra ID UPN/Object ID for all users and service principals | Automatic |
| **(a)(2)(iii)** Automatic Logoff | Addressable | Terminate session after inactivity | Configured via AVD host pool idle timeout and Windows session timeout policy (outside template scope) | External (GP/Intune) |
| **(a)(2)(iv)** Encryption and Decryption | Addressable | Mechanism to encrypt and decrypt ePHI | Managed disks and Azure Files provide encryption at rest with platform-managed keys; optional CMK provides customer key control. Select and document the mechanism through the HIPAA risk analysis, not a blanket CMK requirement. | Inherited + Configurable (applicable key-management inputs) |
| **(b)** Audit Controls | Required | Hardware/software/procedural mechanisms that record and examine activity | AMA + DCR deployed to each session host. Key Vault audit logs to Log Analytics. Note: Windows Security event log not collected — supplemental DCR required for full ePHI access audit trail. | Automatic (partial) |
| **(c)(1)** Integrity — Electronic Mechanism | Addressable | Protect ePHI from improper alteration or destruction | Trusted Launch vTPM provides measured boot. Azure Backup (RSV) for profile and file share protection. | Automatic + Configurable (`recoveryServices: true`) |
| **(d)** Person or Entity Authentication | Required | Verify that a person seeking access is the one claimed | Entra ID authentication for all AVD sessions. MFA via Conditional Access Policy (outside template scope). | External (CA Policy) |
| **(e)(1)** Transmission Security — Integrity Controls | Addressable | Guard against improper modification of ePHI in transit | TLS 1.2+ for all AVD session traffic | Automatic |
| **(e)(2)(ii)** Transmission Security — Encryption | Addressable | Encrypt ePHI in transit when deemed appropriate | TLS 1.2+ for PaaS endpoints. Configured private endpoints provide a private route; public access is controlled separately. | Configurable (service-specific private endpoint and public-access inputs) |

### Example HIPAA-Oriented Security Settings

This is an optional hardened profile, not a HIPAA-prescribed minimum or a complete parameter
file. Assess the applicable safeguards and supply private endpoint placement and other required
inputs for the selected deployment. CMK and private endpoints are implementation choices, not
universal HIPAA requirements.

```json
{
  "keyManagementDisks": { "value": "CustomerManaged" },
  "keyManagementStorage": { "value": "CustomerManaged" },
  "storagePublicNetworkAccess": { "value": "Disabled" },
  "keyVaultPublicNetworkAccess": { "value": "Disabled" },
  "backupPublicNetworkAccess": { "value": "Disabled" },
  "deployPrivateEndpoints": { "value": true },
  "recoveryServices": { "value": true },
  "enableMonitoring": { "value": true }
}
```

> **Business Associate Agreements:** Review Microsoft's [Azure HIPAA guidance](https://learn.microsoft.com/en-us/azure/compliance/offerings/offering-hipaa-us) and verify that the applicable licensing terms include a BAA and that the selected services are in scope before processing ePHI.
