[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › [Compliance](README.md) › Federal Zero Trust
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](README.md)

# Federal Zero Trust

## Federal Zero Trust Standards

Federal agencies are required to implement Zero Trust Architecture (ZTA) under multiple mandates. The following standards apply to AVD deployments in federal environments.

### Applicable Standards

| Standard | Issuing Body | Scope | Key Requirement |
| --- | --- | --- | --- |
| [OMB M-22-09](https://www.whitehouse.gov/wp-content/uploads/2022/01/M-22-09.pdf) | OMB | All federal civilian agencies | Directed agencies to meet specific ZT targets by the end of FY2024; that deadline has passed. The memo established five ZT pillars and directed adoption of CISA ZTMM. |
| [CISA Zero Trust Maturity Model v2.0](https://www.cisa.gov/resources-tools/resources/zero-trust-maturity-model) | CISA | All federal civilian agencies | Primary maturity framework. Five pillars (Identity, Devices, Networks, Applications & Workloads, Data) with Traditional → Initial → Advanced → Optimal maturity levels. Recommended implementation framework for M-22-09. |
| [NIST SP 800-207](https://csrc.nist.gov/pubs/sp/800/207/final) | NIST | All federal agencies | Foundational ZTA architectural guidance. Defines the core principle: "never trust, always verify" — access decisions made per-request based on identity, device, and context, not network location. |
| [DoD Zero Trust Strategy (2022)](https://dodcio.defense.gov/Portals/0/Documents/Library/ZTStrategy.pdf) | DoD CIO | DoD components | DoD-specific ZT execution roadmap. Seven pillars (User, Device, Application & Workload, Data, Network & Environment, Automation & Orchestration, Visibility & Analytics). Targets ZT "Target Level" by FY2027. |
| [DoD Zero Trust Reference Architecture v2.0](https://dodcio.defense.gov/Portals/0/Documents/Library/ZT-RA.pdf) | DoD CIO | DoD components | Detailed technical reference. Maps ZT capabilities to DoD pillars and defines 91 ZT activities and 152 target capabilities. |

### CISA Zero Trust Maturity Model — AVD Control Mapping

The CISA ZTMM v2.0 is an implementation framework for federal civilian agencies. This solution
provides capabilities across all five pillars. The maturity labels below indicate potential
alignment, not an assessed maturity level or a claim that CMK, HSM, or any single feature achieves
Advanced/Optimal maturity. Validate the complete capability and organizational implementation.

#### Pillar 1: Identity

> ZTMM principle: Strong authentication for every access request; no implicit trust based on network location; privileged access management; continuous validation.

| ZTMM Capability | Implementation | Maturity Level | Type |
| --- | --- | --- | --- |
| MFA for all users | Entra ID authentication for all AVD sessions. MFA enforcement via Conditional Access Policy (outside template scope, same identity plane). | Advanced | External (Entra ID CA) |
| Phishing-resistant MFA for privileged users | FIDO2 / Windows Hello for Business (supported by Entra ID). | Advanced | External (Entra ID CA) |
| Non-person entity (NPE) authentication via managed identities | Managed identities cover many Azure service operations. Entra ID FSLogix Azure Files has a key-based SMB path; Run Command output can use a supplied SAS URI. Review those [documented exceptions](README.md#built-in-and-default-security-capabilities). | Advanced (partial) | Path-dependent |
| Privileged access management | Key Vault secrets for domain join and VM admin credentials. RBAC scoped to minimum required roles. | Advanced | Automatic |
| Continuous access evaluation | CAE requires participating clients and resource services. These templates do not establish that identity/token revocation terminates an existing AVD desktop session; validate supported client/service behavior and session revocation controls separately. See [CAE guidance](https://learn.microsoft.com/en-us/entra/identity/conditional-access/concept-continuous-access-evaluation). | Advanced (potential alignment) | External (identity, client, and service configuration) |

#### Pillar 2: Devices

> ZTMM principle: Device compliance verification before access; hardware-based attestation; continuous monitoring of device health.

| ZTMM Capability | Implementation | Maturity Level | Type |
| --- | --- | --- | --- |
| Device inventory and compliance | Host join type follows `machineIdentity`; optional Intune enrollment defaults to false and is unavailable in Secret and Top Secret. | Initial | Configurable |
| Hardware-based attestation | Trusted Launch enables vTPM and Secure Boot. Guest Attestation deploys only when `integrityMonitoring` is enabled; the form maps Standard to false. | Advanced | Configurable (`securityType`, `integrityMonitoring`) |
| Measured boot / boot integrity monitoring | The `integrityMonitoring` setting enables attestation/monitoring for supported non-Standard VM security types; the form defaults it on for Trusted Launch and Confidential VM. | Advanced | Configurable |
| Confidential computing attestation | Confidential VMs use AMD SEV-SNP or Intel TDX with hardware attestation — the hypervisor cannot read or modify guest memory. | Optimal | Configurable (`securityType: ConfidentialVM`) |
| Encryption of device storage | Azure provides platform-managed encryption by default. CMK and disk double encryption are separate options; encryption at host protects temp disks and host caches. | Requires assessment | Inherited + Configurable |

#### Pillar 3: Networks

> ZTMM principle: Micro-segmentation; encrypted traffic; deny-by-default; no implicit trust based on network location.

| ZTMM Capability | Implementation | Maturity Level | Type |
| --- | --- | --- | --- |
| Network micro-segmentation | When private connectivity is selected, applicable new PaaS resources use private endpoints. Standard host-pool NICs attach to a private subnet and have no public-IP resource; egress, NSGs, and routes remain environment-owned. | Advanced | Configurable + External |
| Deny by default for PaaS | New Storage, Key Vault, and Backup resources default to disabled public access in the standard host-pool path. Verify [trusted-service exceptions](../../reference/parameters.md#standard-host-pool-networking), adopted resources, and overrides. | Advanced → Optimal | Configurable |
| Encrypted traffic (data in transit) | All AVD session traffic over TLS 1.2+. All PaaS endpoints HTTPS-only. | Optimal | Automatic |
| Private endpoint name resolution | Private DNS zones resolve PaaS FQDNs to private addresses when linked networks and client resolvers are configured. Exfiltration prevention requires additional network and DNS controls. | Advanced (potential alignment) | Configurable (service-specific DNS inputs) |
| Private connectivity to AVD control plane | AVD Private Link routes selected feed and host-pool traffic privately. The feed stays publicly reachable by default unless `workspaceFeedPublicNetworkAccess` is set to Disabled and the required endpoints/DNS are configured. | Configurable | `avdPrivateLinkPrivateRoutes`, `hostPoolPublicNetworkAccess`, `workspaceFeedPublicNetworkAccess` |
| Azure Monitor private link | Azure Monitor data collection traffic routed through a network-managed AMPLS private link scope — no monitoring data over public internet. | Advanced | Reuse existing (`azureMonitorPrivateLinkScopeResourceId`) |

#### Pillar 4: Applications and Workloads

> ZTMM principle: Application-level access control; least-privilege service access; secure pipelines; no implicit trust for internal services.

| ZTMM Capability | Implementation | Maturity Level | Type |
| --- | --- | --- | --- |
| Managed identity for workload authentication | Automation accounts, image-build artifact access, and Key Vault access use managed identities where supported. Entra ID FSLogix Azure Files can use storage-account keys for SMB; see the [documented exception](README.md#built-in-and-default-security-capabilities). | Advanced (partial) | Path-dependent |
| Least-privilege service access | Role assignments are scoped to the minimum required resource and role. | Advanced | Automatic |
| Secure image pipeline | Image Build executes customizations through `Microsoft.Compute/virtualMachines/runCommands`; supported Azure access uses managed identity. Images publish to Azure Compute Gallery, where access is controlled by RBAC and any gallery-sharing configuration; the Gallery itself receives no private endpoint from Image Management. See [Image build approach](../../solutions/image-build/plan.md#image-build-approach). | Advanced | Automatic (imageBuild template) |
| Key Vault for application secrets | When the Key Vault source is selected, domain-join and VM admin secrets are retrieved from Key Vault. Manual credential input is also supported. | Configurable (potential alignment) | `existingCredentialsKeyVaultResourceId` |

#### Pillar 5: Data

> ZTMM principle: Data protection at rest and in transit; appropriate cryptographic key management; classification and labeling; data access auditing.

| ZTMM Capability | Implementation | Maturity Level | Type |
| --- | --- | --- | --- |
| Encryption at rest | Azure provides platform-managed encryption for managed disks and storage; CMK and infrastructure/disk double encryption are separate configurable choices. CMK alone does not establish Optimal maturity. | Requires assessment | Inherited + Configurable (applicable key-management inputs) |
| HSM-backed key protection | HSM modes create RSA-HSM keys in Premium Key Vaults. Verify the actual FIPS-validated module for the target service/cloud. Confidential secure-release keys can leave the HSM only under their attestation policy. | Requires assessment | Configurable (applicable HSM selections) |
| Key lifecycle management | Ordinary CMK paths configure rotation/expiry policies; services must adopt new key versions. Confidential secure-release keys need separate lifecycle management. Rotation does not necessarily re-encrypt all underlying data. | Advanced (potential alignment) | Configurable (`keyExpirationInDays`, selected key path) |
| Data access auditing | Key Vault audit logs (AuditEvent) capture all key operations (wrap/unwrap/get). Sent to Log Analytics. | Advanced | Automatic (`enableMonitoring: true`) |
| Data in transit encryption | TLS 1.2+ for all data flows. Azure Files SMB 3.0 with encryption. | Optimal | Automatic |

### DoD Zero Trust Alignment

For DoD components, the [DoD ZT Strategy](https://dodcio.defense.gov/Portals/0/Documents/Library/ZTStrategy.pdf) maps to the same underlying capabilities across seven DoD pillars. The key DoD-specific additions beyond the CISA ZTMM mapping above:

| DoD Pillar | DoD-Specific Requirement | Implementation |
| --- | --- | --- |
| **User** | CAC/PIV authentication for privileged access | Entra ID supports certificate-based authentication (CBA) with CAC/PIV — configured via Conditional Access Policy outside template scope |
| **Device** | Applicable IL5 compute isolation | Existing Azure Dedicated Host placement (`dedicatedHostResourceId` or `dedicatedHostGroupResourceId`) for applicable US Gov AZ/TX/VA VM deployments |
| **Data** | Key control and cryptographic separation where required | HSM-backed CMK for resources in the applicable IL5 separation scope; do not treat it as a blanket requirement for all DoD sensitive data |
| **Visibility & Analytics** | Continuous monitoring with automated response | SIEM integration with Log Analytics workspace (Microsoft Sentinel or third-party — outside template scope) |
| **Automation & Orchestration** | Policy-driven remediation for non-compliant resources | The automated host-pool policy stage assigns VM identity, AMA, DCR/DCE, configuration, encryption, and tagging policies to the dedicated service-managed session-host resource group |
