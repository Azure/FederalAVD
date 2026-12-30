[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › [Compliance](README.md) › CJIS Security Policy
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](README.md)

# CJIS Security Policy

## CJIS Security Policy (Law Enforcement / Criminal Justice)

**Reference:** [FBI CJIS Security Policy Resource Center](https://le.fbi.gov/cjis-division/cjis-security-policy-resource-center)

Validate the mappings, section references, and requirements against the applicable policy version before use.

The CJIS Security Policy governs access to Criminal Justice Information (CJI) and applies to all agencies and contractors with access to FBI CJIS systems. AVD is commonly used as a secure remote access mechanism for law enforcement personnel accessing CJI.

| CJIS Section | Requirement | Implementation | Type |
| --- | --- | --- | --- |
| **5.5** Access Control | Ensure only authorized individuals access CJI | Entra ID authentication + RBAC; no public exposure of session hosts | Automatic |
| **5.6.2.1** Advanced Authentication (MFA) | Apply MFA to remote access to CJI where required by the applicable CJIS policy | Configure Entra ID Conditional Access; policy is outside template scope. | External (CA Policy) |
| **5.6.2.2** Advanced Authentication — Phishing-Resistant | FIDO2 or certificate-based auth for privileged access | Entra ID supports FIDO2 and CBA with CAC/PIV | External (CA Policy) |
| **5.8.1** Boundary Protection | Isolate CJI systems from non-CJI systems | Private endpoints, VNet isolation, dedicated subnets. No session host public IPs. | Configurable (service-specific private endpoint inputs) |
| **5.8.2** Encryption — Data at Rest | Encrypt CJI at rest using FIPS-validated cryptography (AES-256) | Azure disk/storage services perform data encryption; optional CMK in Key Vault controls the wrapping keys, not an AES data-encryption operation performed in Key Vault. Verify the approved cryptographic module, algorithm, and key-management configuration for the applicable policy version. | Inherited + Configurable (applicable key-management inputs) |
| **5.8.3** Encryption — Data in Transit | Encrypt CJI in transit (minimum AES-128, FIPS-validated) | TLS 1.2+ (AES-256 cipher suites) for all AVD session and PaaS traffic | Automatic |
| **5.8.4** Encryption — Key Management | Keys protected from unauthorized access; stored separately from encrypted data | Platform-managed key controls require Azure evidence; selected CMK paths use Key Vault access controls and configurable audit logging. A CMK label alone does not provide sufficient key-management evidence. | Inherited + Configurable |
| **5.9** Formal Audits | Log access to CJI; retain audit logs | AMA + DCR deployed to session hosts. Key Vault access logs. Note: Windows Security event log gap — supplemental DCR required for full CJI access audit. | Automatic (partial) |
| **5.10** Personnel Security | Background checks, training (organizational, outside template scope) | — | Organizational |
| **5.11** Physical Protection | Physical security of terminals accessing CJI | Azure datacenter physical security inherited from platform. End-user device policies outside scope. | Inherited / External |
| **5.12** Systems and Communications Protection | Protect CJI during storage and transmission | Private endpoints support private PaaS connectivity; verify public access settings and actual client, session, management, and data routes. Private DNS and PaaS endpoints alone do not prove that no CJI traverses public internet. | Configurable (partial) |
| **5.13** Formal Audits — System Audit | System must generate audit records for CJI access | Key Vault audit logs + TerminalServices session events collected. Windows Security event log required separately. | Automatic (partial) |

> **CJIS audit gap:** CJIS §5.9 requires logging of CJI access events. The AVD Insights DCR captures session connect/disconnect events but **not** the Windows Security event log (logon events 4624/4634, privilege use 4672). For deployments subject to this requirement, add a DCR or SIEM agent targeting the Security event log.

**CJIS channel partner / CJIS Systems Agency (CSA):** Deploying organizations must obtain a signed CJIS Security Addendum with their state CSA. The Azure Government CJIS compliance package and [FBI CJIS audit documentation](https://learn.microsoft.com/en-us/azure/compliance/offerings/offering-cjis) cover the platform layer.
