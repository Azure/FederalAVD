[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › [Compliance](README.md) › CMMC 2.0 Level 2
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](README.md)

# CMMC 2.0 Level 2

## CMMC 2.0 Level 2 (Defense Industrial Base / CUI)

**Reference:** [CMMC 2.0 Model](https://dodcio.defense.gov/CMMC/Model/) | [NIST SP 800-171 Rev 2](https://csrc.nist.gov/pubs/sp/800/171/r2/upd1/final)

CMMC Level 2 addresses **Controlled Unclassified Information (CUI)** using NIST SP 800-171
Rev. 2 requirements. Applicability, required assessment level, and timing depend on the
solicitation/contract and phased implementation; see the [official CMMC rollout guidance](https://www.defensesbirsttr.mil/Education/CMMC-Draft/).
Crosswalks to NIST SP 800-53 support evidence reuse but do not automatically transfer a FedRAMP
implementation or establish that every CMMC requirement is satisfied.

> **Assessment scope:** Follow the contract's required Level 2 self-assessment or C3PAO assessment. This mapping supports the evidence narrative; the organization's SSP and assessment evidence must cover all applicable requirements, including organizational, personnel, and physical requirements not addressed here.

| CMMC Domain | Practice | Requirement Summary | Implementation | Type |
| --- | --- | --- | --- | --- |
| **AC** Access Control | 3.1.1 | Limit system access to authorized users and processes | Entra ID authentication; RBAC scoped to minimum roles; no public session host ports | Automatic |
| **AC** | 3.1.2 | Limit system access to authorized transaction types | Azure RBAC enforces operation-level permissions on all resources | Automatic |
| **AC** | 3.1.12 | Monitor and control remote access sessions | All AVD session traffic brokered through control plane; private endpoints optional | Configurable (AVD Private Link inputs) |
| **AC** | 3.1.13 | Employ cryptographic mechanisms to protect remote access | TLS 1.2+ for all AVD sessions; HTTPS-only for all PaaS endpoints | Automatic |
| **AC** | 3.1.14 | Route remote access via managed access control points | AVD brokers user sessions. Verify NSGs, routes, and any permitted direct management access separately; brokering alone does not establish that it is the only access path. | Automatic (partial) + External |
| **AC** | 3.1.19 | Encrypt CUI on mobile devices and portable storage | Session-host disk encryption does not configure client mobile devices or portable media. Enforce and assess their encryption separately. | External (endpoint/media controls) |
| **AC** | 3.1.20 | Verify and control all connections to external systems | Private endpoints provide private service access. Independently configure public access, [trusted-service exceptions](../../reference/parameters.md#standard-host-pool-networking), egress controls, and approval of external connections; endpoint creation alone does not block external data flow. | Configurable (partial) + External |
| **AU** Audit & Accountability | 3.3.1 | Create and retain system audit logs to enable monitoring | AMA deployed to each session host; TerminalServices, System, and FSLogix events → Log Analytics. Key Vault audit logs enabled. Note: Windows Security event log not collected — see the [AU gap note](nist-fedramp.md#audit-and-accountability-au). | Automatic (partial) |
| **AU** | 3.3.2 | Ensure audit log actions are traceable to users | TerminalServices events include user session context; Key Vault records include caller identity | Automatic (partial) |
| **IA** Identification & Authentication | 3.5.1 | Identify all system users, processes, and devices | Entra ID provides authoritative identity for all users and managed identities for all services | Automatic |
| **IA** | 3.5.2 | Authenticate all users, processes, and devices | Entra ID MFA (via CA Policy); managed identity tokens for service-to-service | External (CA) / Automatic |
| **IA** | 3.5.3 | Use MFA for local and network access | MFA enforced via Entra ID Conditional Access (outside template scope; applies to same identity plane) | External (CA Policy) |
| **IA** | 3.5.10 | Store and transmit only cryptographically-protected passwords | Passwords stored in Azure Key Vault (encrypted at rest). Never in parameter files or environment variables. | Automatic |
| **IA** | 3.5.11 | Obscure feedback of authentication information | Entra ID and Key Vault handle credential display — no raw password exposure in template outputs | Automatic |
| **SC** System & Communications Protection | 3.13.1 | Monitor and control communications at external boundaries | Private endpoints + `publicNetworkAccess: Disabled` enforce deny-by-default at PaaS boundary | Configurable (service-specific private endpoint and public-access inputs) |
| **SC** | 3.13.2 | Employ architectural designs, software development techniques, and engineering principles | Subscription-scoped Bicep templates enforce consistent deployment; no ad-hoc resource creation | Automatic |
| **SC** | 3.13.5 | Implement subnetworks for publicly accessible system components | Session hosts deploy to private VNet subnets with no public IPs | Automatic |
| **SC** | 3.13.6 | Deny network communications traffic by default | New Storage, Key Vault, and Backup resources default to disabled public access; private DNS alone does not enforce network denial, and [service exceptions/overrides](../../reference/parameters.md#standard-host-pool-networking) still apply. | Configurable |
| **SC** | 3.13.8 | Implement cryptographic mechanisms to prevent unauthorized disclosure during transmission | TLS 1.2+ for AVD sessions; HTTPS-only for storage and Key Vault | Automatic |
| **SC** | 3.13.10 | Establish and manage cryptographic keys | CMK keys in Azure Key Vault with rotation policy. HSM option uses FIPS 140-3 Level 3 validated HSMs per current Microsoft guidance; verify the target service/cloud. | Configurable (`keyManagementDisks/Storage/RSV: CustomerManagedHSM`) |
| **SC** | 3.13.16 | Protect the confidentiality of CUI at rest | Azure encryption at rest with platform-managed keys or selected CMK provides implementation evidence. Validate the cryptographic protection and key management against applicable requirements; CMK and double encryption are not prescribed by this practice alone. | Inherited + Configurable (applicable key-management inputs) |
| **SI** System & Information Integrity | 3.14.1 | Identify, report, and correct information and information system flaws | Trusted Launch + vTPM measured boot detects firmware/OS integrity violations | Automatic |
| **SI** | 3.14.6 | Monitor organizational systems to detect attacks and indicators of potential attacks | AVD Insights DCR → Log Analytics. Azure Monitor alerts configurable. SIEM integration outside scope. | Automatic |
| **SI** | 3.14.7 | Identify unauthorized use of organizational systems | TerminalServices session events logged; Key Vault access audited. Security event log gap applies. | Automatic (partial) |

### CMMC Level 2 Configuration and Evidence

Use the [configuration choices above](README.md#summary-configuration-choices-to-review) as engineering
inputs, not a CMMC minimum or compliance guarantee. Determine the applicable contract
requirements and assessment scope, then collect deployed-resource, endpoint, logging,
cryptographic-module, procedural, and SSP evidence. A template parameter set alone cannot
satisfy all Level 2 technical or organizational requirements.
