[**Home**](../../README.md) | [**Quick Start**](../quick-start.md) | [**Host Pool Deployment**](../hostpool-deployment.md) | [**Image Build**](../image-build.md) | [**Artifacts**](../artifacts-guide.md) | [**Features**](../features.md) | [**Parameters**](../parameters.md) | [**Compliance**](../compliance.md) | [**BCDR**](../bcdr.md)

[Back to Compliance](../compliance.md)

## Encryption Requirements, Policy Mappings, and Configuration Choices

Keep three layers separate when selecting encryption settings:

1. **Framework controls:** NIST SP 800-53 Rev. 5 SC-12, SC-13, and SC-28 address
   key management and cryptographic protection using organization-defined requirements.
   They do not universally mandate Azure customer-managed keys, double encryption, or a
   particular Key Vault SKU. Applicable baselines, contracts, and authorization conditions
   can impose additional requirements.
2. **Microsoft mappings:** Defender for Cloud and Azure Policy map specific Azure
   configuration checks to broader controls. A mapped recommendation is not the literal
   text of the control, and a policy compliance result is only part of the evidence.
3. **Assigned policy behavior:** Findings and enforcement depend on the assigned initiative
   version, cloud, scope, parameters, effect, and exemptions. A recommendation's existence
   does not mean that it is enabled or required for every workload.

Managed disks and Azure Storage are encrypted at rest with platform-managed keys by default.
CMK provides customer control of key management; choose CMK, double encryption, and HSM
protection according to the applicable requirements or a deliberate security design.
Do not assume either that CMK is universally mandatory or that platform-managed keys satisfy
every applicable authorization or policy.

For example, policy **"Managed disks should be double encrypted with both platform-managed
and customer-managed keys"** (`ca91455f-eace-4f96-be59-e6e2c35b4816`) checks
`Microsoft.Compute/diskEncryptionSets/encryptionType` for
`EncryptionAtRestWithPlatformAndCustomerKeys`. It does not inspect every managed disk or
establish full encryption compliance. The reviewed NIST SP 800-53 Rev. 5 and FedRAMP High
built-in definitions map it to **SC-12** and default its effect to **Audit**; the actual
assignment may differ. Confidential VM encryption types do not satisfy this double-encryption
check merely by using HSM-backed CMK; review applicability and any approved exemption separately.

**Sources checked 2026-11-28:** [NIST control catalog](https://csrc.nist.gov/projects/risk-management/sp800-53-controls),
[Microsoft's NIST mapping guidance](https://learn.microsoft.com/en-us/azure/compliance/offerings/offering-nist-800-53),
[Defender data recommendations](https://learn.microsoft.com/en-us/azure/defender-for-cloud/recommendations-reference-data),
[disk double-encryption policy](https://github.com/Azure/azure-policy/blob/master/built-in-policies/policyDefinitions/Compute/DoubleEncryptionRequired_Deny.json),
[NIST initiative](https://github.com/Azure/azure-policy/blob/master/built-in-policies/policySetDefinitions/Regulatory%20Compliance/NIST_SP_800-53_R5.json),
and [FedRAMP High initiative](https://github.com/Azure/azure-policy/blob/master/built-in-policies/policySetDefinitions/Regulatory%20Compliance/FedRAMP_H_audit.json).
Recheck the assigned definitions and deployed resources when preparing assessment evidence.

---

> **⚠️ Log Analytics Workspace may be a compliance prerequisite, not just a CMK prerequisite.** Government/commercial subscriptions under FedRAMP High, DoD IL4/IL5, or CMMC governance frequently have management-group-level Azure Policy initiatives assigned that include **`DeployIfNotExists`** diagnostic-settings policies — for example, the built-in [*Deploy Diagnostic Settings for Key Vault to Log Analytics workspace*](https://portal.azure.com/#blade/Microsoft_Azure_Policy/PolicyDetailBlade/definitionId/%2Fproviders%2FMicrosoft.Authorization%2FpolicyDefinitions%2Fbef3f64c-5290-43b7-85b0-9b254eef4c47) policy (ID `bef3f64c-5290-43b7-85b0-9b254eef4c47`) and its newer replacement, [*Enable logging by category group for Key vaults ... to Log Analytics*](https://portal.azure.com/#blade/Microsoft_Azure_Policy/PolicyDetailBlade/definitionId/%2Fproviders%2FMicrosoft.Authorization%2FpolicyDefinitions%2F6b359d8f-f88d-4052-aa7c-32015963ecc1) (ID `6b359d8f-f88d-4052-aa7c-32015963ecc1`). These policies require a **target Log Analytics Workspace resource ID** to be specified as a policy assignment parameter before they can remediate (auto-configure diagnostic settings on) newly created Key Vaults, storage accounts, and other resources. If no workspace exists yet when this solution's Key Vaults or storage accounts are created, policy remediation either fails or leaves the resource flagged non-compliant until someone manually re-runs remediation against the correct workspace.
>
> **Recommendation:** In any workload subscription with these policy initiatives assigned, deploy [AVD Shared Services](../../deployments/sharedServices/README.md) with `deployMonitoring: true` **first**, then supply its `logAnalyticsWorkspaceResourceId` output to your policy assignment parameters. By default monitoring uses the operations subscription; set `logAnalyticsWorkspaceSubscriptionId` when the target workspace must live in a centralized monitoring subscription. This turns Step 1 from an optional CMK-only step into an effective compliance prerequisite for policy-governed environments.

**Secret (IL6) and Top Secret (ICD 503) posture:** For Azure Government Secret and Top Secret, deploy AVD Shared Services as
the default baseline even when it is not a hard template dependency. Its centralized logging,
monitoring, secrets, and key-management capabilities support implementation evidence for AU-2,
AU-3, AU-12, SI-4, IA-5, and SC-12. Omit the deployment only when approved shared services provide
equivalent capabilities and the responsible control owners have documented that coverage.

---

## NIST SP 800-53 Rev 5 / FedRAMP High

**Reference:** [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) | [FedRAMP legacy security controls baselines](https://www.fedramp.gov/legacy/)

FedRAMP's legacy materials are for reference during its transition; check the [current rules](https://www.fedramp.gov/2026/) before using these mappings.

### Access Control (AC)

| Control | Title | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- | --- |
| AC-3 | Access Enforcement | RBAC role assignments scoped to minimum required resources (Storage File Data SMB Share Contributor, Key Vault Crypto Service Encryption User, etc.) | Automatic | Built-in |
| AC-6 | Least Privilege | Workflow-specific RBAC assignments provide access-control evidence. Review resource-group and subscription grants, including deployment-helper Contributor/RBAC administration permissions, against the approved least-privilege design. | Automatic (partial) | Built-in role assignments; selected orchestration path |
| AC-17 | Remote Access | AVD session traffic is brokered through Azure Virtual Desktop control plane — direct RDP port exposure to session hosts is not required. Combined with private endpoints, no session host ports need to be internet-accessible. | Configurable | AVD Private Link inputs; independent of Backup/disk endpoints |

### Audit and Accountability (AU)

> **Gap — Windows Security event log:** The AVD Insights DCR implements the [Microsoft-prescribed data sources](https://learn.microsoft.com/en-us/azure/virtual-desktop/insights) for the AVD Insights workbook. It does **not** collect the Windows Security event log (`Security!*`). For full AU-2 / AU-3 coverage — logon/logoff events (4624/4634), privilege use (4672), account management (4720), policy change (4719) — a supplemental DCR or SIEM agent targeting `Security!*` must be deployed separately. This is typically provided by a SIEM solution (Microsoft Sentinel, Splunk, etc.) and is outside the scope of this deployment template.

| Control | Title | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- | --- |
| AU-2 | Event Logging | AVD Insights DCR collects TerminalServices session events (connect/disconnect via `TerminalServices-RemoteConnectionManager/Admin` and `TerminalServices-LocalSessionManager/Operational`), all System events, FSLogix operational/admin events, and Application errors/warnings. Key Vault AuditEvent logs and RSV diagnostic logs flow to Log Analytics. Windows Security event log is **not** collected — see gap note above. | Automatic (partial) | `enableMonitoring: true` (default) |
| AU-3 | Content of Audit Records | DCR records include timestamp, source channel, event ID, level, and message. TerminalServices events include user session context (session ID, user name). Key Vault audit records include caller identity, operation name, result, and client IP. Gap: Security event log records with full user-identity-and-outcome fields (required for AU-3 privileged-access coverage) are not collected at the VM layer. | Automatic (partial) | `enableMonitoring: true` (default) |
| AU-9 | Protection of Audit Information | Log Analytics workspace data is protected by Azure RBAC. Session hosts hold only the `Monitoring Metrics Publisher` role on the DCR — write-only access to their own log stream, no read access to the workspace. | Automatic | Built-in |
| AU-12 | Audit Record Generation | Standard session hosts receive the AMA extension (`AzureMonitorWindowsAgent`) and DCR association (`Microsoft.Insights/dataCollectionRuleAssociations`) directly from `virtualMachines.bicep`. For service-managed hosts, the automated host-pool policy stage enables the VM system-assigned identity and assigns built-in AMA and DCR/DCE policies to the dedicated session-host resource group. | Automatic | `enableMonitoring: true` (default) |

### Identification and Authentication (IA)

| Control | Title | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- | --- |
| IA-2 | Identification and Authentication | AVD user authentication is handled by Entra ID (all identity solutions). MFA enforcement is a conditional access policy outside the scope of this solution but applies to the same identity plane. | Automatic | Identity solution selection |
| IA-3 | Device Identification | Host join type follows `machineIdentity`; AD DS hosts are hybrid Entra joined only when synchronized. Intune enrollment is optional (`intuneEnrollment`, default `false`) and unavailable in Secret and Top Secret. | Configurable | `machineIdentity`, `intuneEnrollment` |
| IA-5(1) | Authenticator Management — Password-Based | When the Key Vault credential source is selected, VM admin and domain-join secrets are retrieved from Key Vault. Manual entry is also supported; protect secure parameter inputs and do not commit secret values. | Configurable | `virtualMachineAdminPasswordKvSecretName`, domain-join Key Vault inputs |
| IA-5(7) | Authenticator Management — No Embedded Credentials | Managed identities are used for many Azure service operations. Entra ID FSLogix Azure Files uses storage account keys for SMB credentials, and Run Command log output can use a supplied SAS URI; see the scoped exceptions above. | Partial / path-dependent | Managed identities; FSLogix Entra ID key path; Run Command output URI |

### System and Communications Protection (SC)

| Control | Title | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- | --- |
| SC-7 | Boundary Protection | Deploy private endpoints and independently disable ordinary public endpoint access. Storage/Key Vault retain documented trusted-service exceptions; verify client DNS and connectivity rather than treating endpoint creation as a public-access restriction. | Configurable | Host Pools: `deployPrivateEndpoints: true`, `storagePublicNetworkAccess: Disabled`, `keyVaultPublicNetworkAccess: Disabled`, `backupPublicNetworkAccess: Disabled`; Automated also uses `fslogixPrivateEndpoint`. Service-specific overrides are supported in the same entry; see [networking inputs](../parameters.md#standard-host-pool-networking). |
| SC-7(5) | Boundary Protection — Deny by Default | An explicit public mode of `Disabled` resolves to `publicNetworkAccess: Disabled` and firewall `defaultAction: Deny`, independently of endpoint flags. Trusted-service exceptions remain applicable. | Configurable | Host Pools: `storagePublicNetworkAccess: Disabled`, `keyVaultPublicNetworkAccess: Disabled`, `backupPublicNetworkAccess: Disabled`. Other entries retain their independent service-family policies. |
| SC-8 | Transmission Confidentiality | All AVD session traffic uses TLS 1.2+. AVD workspace and host pool can be configured with private link to prevent feed URL traversal over public internet. | Configurable | `hostPoolPublicNetworkAccess`, `workspaceFeedPublicNetworkAccess` |
| SC-8(1) | Cryptographic Protection | All Azure PaaS endpoints enforce HTTPS-only. Storage accounts reject HTTP. Key Vaults enforce TLS. | Automatic | Built-in |
| SC-12 | Cryptographic Key Establishment and Management | Ordinary CMK paths configure Key Vault rotation and expiry policies (`keyExpirationInDays`, default 180 days). Confidential VM secure-release keys have a separate lifecycle and do not receive that automatic rotation policy. Platform-managed key lifecycle evidence is inherited from Azure. | Inherited + Configurable | Key management selection, `keyExpirationInDays`, confidential disk encryption configuration |
| SC-20 | Secure Name/Address Resolution | Private DNS supports private endpoint name resolution within linked networks. It does not by itself provide DNSSEC or all name-resolution authenticity requirements. | Configurable (partial) | Applicable endpoint settings + [consumer-specific DNS inputs](../parameters.md#private-dns-parameter-names) |
| SC-28 | Protection of Information at Rest — VM disks | Managed disks use platform-managed encryption by default. Optional CMK uses a Disk Encryption Set; double-encryption modes add an independent infrastructure layer. Select the mode against actual authorization and policy requirements, not the NIST/FedRAMP label alone. Confidential VMs do not support the double-encryption modes; see [encryption and policy distinctions](#encryption-requirements-policy-mappings-and-configuration-choices). | Inherited + Configurable | `keyManagementDisks`: `PlatformManaged`, CMK, or supported double-encryption mode |
| SC-28 | Protection of Information at Rest — FSLogix storage | Azure Files is encrypted at rest with platform-managed keys by default. Optional CMK provides customer key control. Storage infrastructure encryption is a separate setting, not proof that CMK is required. | Inherited + Configurable | `keyManagementStorage`: `PlatformManaged`, `CustomerManaged`, or `CustomerManagedHSM` |
| SC-28 | Protection of Information at Rest — Recovery Services Vault (personal host pool VM backup) | Azure Backup provides encryption at rest. When CMK is selected, the personal host pool vault uses a host-pool-scoped key and its system-assigned identity. Verify the selected backup and key configuration. | Inherited + Configurable | `recoveryServices: true`; applicable `keyManagementRecoveryServicesVault` selection |
| SC-28 | Protection of Information at Rest — shared FSLogix snapshot vault (pooled host pools) | For snapshot-tier Azure Files backup, profile data and snapshots remain in the storage account and use its encryption configuration; the operations vault holds backup metadata. This is not proof that SC-28 is fully satisfied, nor a blanket exemption for vault metadata. Vaulted Azure Files backup has a different data location and must be assessed separately. | Configurable; assess data and metadata separately | Storage encryption, backup tier, and applicable vault requirements |
| SC-28(1) | Cryptographic Protection — supplemental | Encryption at host protects VM temp disks and host caches. Infrastructure encryption is separate and applies only where enabled for a supported storage account kind; it is not an all-storage guarantee. | Configurable / conditional | `encryptionAtHost`; `requireInfrastructureEncryption` |

### System and Information Integrity (SI)

| Control | Title | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- | --- |
| SI-3 | Malicious Code Protection | Trusted Launch enables Secure Boot and vTPM. Microsoft Defender for Endpoint can be deployed via Custom Script Extension. | Automatic | `securityType: TrustedLaunch` (default) |
| SI-4 | System Monitoring | AVD Insights DCR collects AVD-specific performance counters (CPU, memory, disk queue depth, user input delay) and TerminalServices/FSLogix session events for the AVD Insights workbook. Azure Monitor metric alerts and log query alerts can be configured against the Log Analytics workspace. Note: threat-detection (SI-4(2)) requires a SIEM integration outside the scope of this template. | Automatic | `enableMonitoring: true` (default) |
| SI-7 | Software, Firmware, and Information Integrity | Trusted Launch vTPM provides measured boot — any modification to boot firmware or early-stage OS components is detected and logged. Confidential VMs add hardware-level attestation. | Configurable | `securityType: TrustedLaunch` (default) or `ConfidentialVM` |

### Contingency Planning (CP)

| Control | Title | Implementation | Type | Parameter / Feature |
| --- | --- | --- | --- | --- |
| CP-6 | Alternate Storage Site | Recovery Services Vault storage redundancy can be set to GeoRedundant to replicate backup data to a paired region. | Configurable | `recoveryServicesVaultStorageRedundancy: GeoRedundant` |
| CP-7 | Alternate Processing Site | Supported cross-region backup restore can contribute to alternate-site planning, but does not establish an alternate processing site or satisfy CP-7 by itself. Validate restore capacity, dependencies, data locations, and measured RPO/RTO against the contingency plan. **Azure Site Recovery (ASR) is not implemented**; any assigned ASR-specific policy and proposed exemption must be reviewed separately. See [bcdr.md](../bcdr.md#azure-site-recovery-asr-is-not-implemented). | Configurable (partial) | Backup/restore configuration and contingency-plan evidence |
| CP-9 | Information System Backup — FSLogix profiles | Azure Backup snapshot policy protects FSLogix Azure Files shares (pooled) or VM disks (personal). | Configurable | `recoveryServices: true` |
| CP-9 | Information System Backup — zone resilience | Azure Files storage can be deployed with Zone Redundant Storage to survive an availability zone failure without restore. | Configurable | `fslogixProfileStorageRedundancy: ZoneRedundant` |

---
