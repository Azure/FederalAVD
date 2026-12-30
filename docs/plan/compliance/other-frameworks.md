[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › [Compliance](README.md) › StateRAMP, IRS 1075, and ISO 27001
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](README.md)

# StateRAMP, IRS 1075, and ISO 27001

## StateRAMP (State and Local Government)

**Reference:** [GovRAMP Document Library](https://govramp.org/document-library)

StateRAMP is the state and local government equivalent of FedRAMP, using the same NIST SP 800-53 control baseline. StateRAMP authorization levels map directly to FedRAMP:

| StateRAMP Level | FedRAMP Equivalent | Applicability |
| --- | --- | --- |
| StateRAMP Ready | FedRAMP Ready | Pre-authorization status |
| StateRAMP Authorized — Low | FedRAMP Low | Low-impact state systems |
| StateRAMP Authorized — Moderate | FedRAMP Moderate | Most state agency systems |
| StateRAMP Authorized — High | FedRAMP High | High-impact state systems (CJI, tax, health) |

StateRAMP uses NIST-based controls, but a FedRAMP-oriented parameter profile does not establish
StateRAMP authorization or satisfy every requirement. Verify the applicable program baseline,
assessment evidence, organization-defined requirements, and assigned policies. Do not infer
mandatory CMK/HSM or acceptability of a Key Vault tier solely from a Moderate/High label.

> **StateRAMP and CJIS:** Some state/local deployments are in scope for both frameworks (for example, a portal used for law enforcement and general government). Apply the applicable CJIS Advanced Authentication requirements in addition to relevant StateRAMP controls; configure MFA through Entra ID Conditional Access.

---

## IRS Publication 1075 (Federal Tax Information)

**Reference:** [IRS Publication 1075 (Rev. 10-2021)](https://www.irs.gov/pub/irs-pdf/p1075.pdf)

IRS Publication 1075 (P1075) governs the handling of Federal Tax Information (FTI) by federal, state, and local agencies receiving tax data from the IRS. It is based on NIST SP 800-53 Moderate and adds IRS-specific safeguards.

| P1075 Area | Requirement | Implementation | Notes |
| --- | --- | --- | --- |
| **Exhibit 7** — Encryption at Rest | FTI must be encrypted at rest using FIPS 140-2 validated cryptography | Azure disk/storage encryption provides data protection; optional CMK supports customer key control. Validate the actual cryptographic modules and accepted FIPS evidence against the applicable P1075 requirements. Key Vault SKU, CMK, or double encryption alone is not a compliance determination. | Applicable `keyManagementDisks` / `keyManagementStorage` selection and cryptographic-module evidence |
| **Exhibit 7** — Encryption in Transit | FTI must be encrypted in transit (TLS 1.2 minimum) | TLS 1.2+ on all AVD sessions and PaaS endpoints | Automatic |
| **Exhibit 7** — Access Control | Role-based access; limit FTI access to authorized individuals | Entra ID + RBAC. MFA required via CA Policy. | External (CA) + Automatic |
| **Exhibit 7** — Audit Logging | Log all access to FTI systems; retain 3+ years | Log Analytics workspace. Retention configurable (`logAnalyticsWorkspaceRetention`). Note: Windows Security event log required for full FTI access audit. | Configurable |
| **Exhibit 7** — Network Protection | Separate FTI systems from non-FTI systems | Private endpoints + VNet isolation + dedicated subnets | Configurable (service-specific private endpoint inputs) |
| **Exhibit 7** — Media Protection | Protect/sanitize media containing FTI | Azure managed disk encryption + secure delete. Azure Backup with RSV for retention management. | Automatic + Configurable |
| **Section 4** — Incident Response | Report FTI incidents to IRS within 24 hours | Organizational process; SIEM integration with Log Analytics enables detection | External (IR process) |
| **Section 4** — Annual Reviews | Annual P1075 compliance review | Organizational process; this mapping supports evidence collection | Organizational |

> **P1075 log retention:** IRS P1075 requires retaining audit logs for a minimum of 3 years. The default `logAnalyticsWorkspaceRetention` of 30 days is insufficient. Set a longer retention in Log Analytics (up to 2 years in hot tier) and configure Azure Monitor Log Analytics workspace archival or export to long-term storage for the remainder.

---

## ISO/IEC 27001:2022 (International / Commercial)

**Reference:** [ISO/IEC 27001:2022](https://www.iso.org/standard/27001) | [Azure ISO 27001 compliance documentation](https://learn.microsoft.com/en-us/azure/compliance/offerings/offering-iso-27001)

ISO 27001 is an internationally recognized information security management system (ISMS) standard used by commercial organizations and international government entities. Annex A controls map closely to NIST 800-53.

> **Platform inheritance:** Microsoft publishes ISO/IEC 27001:2022 audit evidence. Verify that the selected cloud, service, and region are within the current published scope; the deploying organization remains responsible for workload-layer controls documented here.

| ISO 27001 Annex A Control | Title | Implementation | Type |
| --- | --- | --- | --- |
| **A.5.15** Access Control | Manage access rights | Entra ID + RBAC + managed identities | Automatic |
| **A.5.33** Protection of Records | Protect records from loss, destruction, falsification | Azure Backup (RSV) for VM and file share protection | Configurable (`recoveryServices: true`) |
| **A.8.5** Secure Authentication | Secure authentication mechanisms | Entra ID MFA (CA Policy); managed identities; Key Vault for secrets | External + Automatic |
| **A.8.7** Protection Against Malware | Protection against malware | Trusted Launch Secure Boot + vTPM; Defender for Endpoint integration | Automatic |
| **A.8.9** Configuration Management | Manage configurations of hardware, software, services | Bicep defines repeatable desired configuration. Drift detection, change control, and remediation require separate policy or operational evidence. | Automatic (partial) + External |
| **A.8.10** Information Deletion | Delete information when no longer required | Soft delete on Key Vault and Storage; RSV retention policies | Configurable |
| **A.8.15** Logging | Produce, store, protect, and analyze event logs | AMA + DCR + Log Analytics + Key Vault audit logs | Automatic |
| **A.8.20** Network Security | Secure and manage networks | Private endpoints, VNet isolation, private DNS | Configurable |
| **A.8.24** Use of Cryptography | Appropriate cryptography and key management | Azure encryption at rest plus optional CMK/HSM and ordinary CMK lifecycle policies support the organization's cryptographic policy. Validate requirements through the ISMS and Statement of Applicability; this mapping does not mandate CMK/HSM on every resource. | Inherited + Configurable |
| **A.8.25** Secure Development Life Cycle | Policies for secure software development | Infrastructure-as-code in Git; image build pipeline with integrity verification | Automatic |

> **Certification path:** Achieving ISO/IEC 27001 certification requires an accredited certification body (CB) audit of the organization's ISMS, not just the technical controls. This mapping supports the technical evidence package for Annex A controls but does not substitute for the full ISMS and Statement of Applicability (SoA).
