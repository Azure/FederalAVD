[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Plan](../README.md) › Compliance Control Mapping
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](../../solutions/host-pools/README.md) | [**Image Build**](../../solutions/image-build/README.md) | [**Artifacts**](../../solutions/image-management/artifacts.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](README.md) | [**BCDR**](../bcdr.md)

# Compliance Control Mapping

FederalAVD deploys Azure Virtual Desktop with secure defaults and configurable settings mapped to NIST SP 800-53 / FedRAMP High, DoD SRG IL4/IL5, CMMC 2.0, HIPAA, CJIS, IRS 1075, StateRAMP, and Zero Trust. This page maps workload-layer template capabilities; platform inheritance and service scope vary by cloud. See [Secure Endpoint Architecture](../secure-endpoint-architecture.md) for the shared-responsibility and evidence model.

## Start here

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/compliance-built-in-dark.png">
  <img alt="Compliance built in: secure defaults on by default, compliance options to turn on when required, and the controls you still own." src="../../images/compliance-built-in.png">
</picture>

### What you get by default

- VM security: Trusted Launch, Secure Boot/vTPM, host encryption.
- Monitoring: AVD Insights on; Windows Security events need separate collection.
- New PaaS network defaults: private endpoints; public access disabled.
- AVD Private Link: FeedAndHostPool for new workspaces; feed stays public.
- Integrity/purge protection: on for supported VMs and new vaults.
- Options: CMK/HSM, Dedicated Hosts, Confidential VMs, DISA STIG hardening.

Parameters and values: [Built for compliance](../../../README.md#built-for-compliance).

### Choose settings for your standard

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/pick-your-standard-dark.png">
  <img alt="Pick your standard: choose your standard, its cloud, and the settings to turn on." src="../../images/pick-your-standard.png">
</picture>

| Standard | Typical cloud | Turn on | Guide |
| --- | --- | --- | --- |
| Any production deployment | Any | Defaults; STIG/CIS image; MFA/Conditional Access; Windows Security events to SIEM. | [Responsibilities](#what-this-solution-does-not-cover) |
| FedRAMP High / NIST 800-53 High, CMMC 2.0 L2, IRS 1075, CJIS, HIPAA, StateRAMP | Commercial, GCC High / Azure Government | CMK where policy requires (`keyManagementDisks`, `keyManagementStorage`, `keyManagementRecoveryServicesVault`); `recoveryServices: true`; `workspaceFeedPublicNetworkAccess: Disabled` if required. | [FedRAMP/NIST](nist-fedramp.md#nist-sp-800-53-rev-5--fedramp-high), [CMMC](cmmc.md#cmmc-20-level-2-defense-industrial-base--cui), [IRS](other-frameworks.md#irs-publication-1075-federal-tax-information), [CJIS](cjis.md#cjis-security-policy-law-enforcement--criminal-justice), [HIPAA](hipaa.md#hipaa-security-rule-healthcare), [StateRAMP](other-frameworks.md#stateramp-state-and-local-government) |
| DoD IL4 | Azure Government | US Gov/DoD region; CMK per policy. | [IL4](dod-srg.md#dod-cloud-computing-srg--impact-level-4-il4) |
| DoD IL5 | Azure Government (DoD regions or US Gov with dedicated hosts) | Dedicated Host in US Gov AZ/TX/VA; HSM keys for in-scope resources; DISA STIG image. | [IL5](dod-srg.md#dod-cloud-computing-srg--impact-level-5-il5) |
| Secret (IL6) / Top Secret (ICD 503) | Azure Government Secret / Top Secret | Air-gapped publishing; AVD Shared Services logging/key baseline; DISA STIG image. | [Air-Gapped Clouds](../air-gapped-clouds.md) |
| Hardware memory isolation (optional) | Where supported | `securityType: ConfidentialVM`. | [Confidential Computing](dod-srg.md#confidential-computing-optional-deep-isolation) |

**Portal form = secure baseline.** The form defaults to HSM-backed disk double encryption and backup. Bicep defaults are minimal (`PlatformManaged`, `recoveryServices: false`) to reduce required parameters; reuse Portal-downloaded parameters to keep the baseline in code.

Starting points only. Confirm with your ISSO or authorizing official.

### What you still own

- Set user/admin MFA and Conditional Access; see [What This Solution Does Not Cover](#what-this-solution-does-not-cover).
- Send Windows Security events to a SIEM; AVD Insights omits them.
- Maintain your SSP, evidence, assessment, and ATO package.

### Jump to your framework

[NIST/FedRAMP](nist-fedramp.md#nist-sp-800-53-rev-5--fedramp-high) · [IL4](dod-srg.md#dod-cloud-computing-srg--impact-level-4-il4) · [IL5](dod-srg.md#dod-cloud-computing-srg--impact-level-5-il5) · [Confidential](dod-srg.md#confidential-computing-optional-deep-isolation) · [Zero Trust](zero-trust.md#federal-zero-trust-standards) · [CMMC](cmmc.md#cmmc-20-level-2-defense-industrial-base--cui) · [HIPAA](hipaa.md#hipaa-security-rule-healthcare) · [CJIS](cjis.md#cjis-security-policy-law-enforcement--criminal-justice) · [StateRAMP](other-frameworks.md#stateramp-state-and-local-government) · [IRS 1075](other-frameworks.md#irs-publication-1075-federal-tax-information) · [ISO 27001](other-frameworks.md#isoiec-270012022-international--commercial)

---

## How Controls Are Implemented

Use these implementation types to distinguish default, selected, partial, external, and inherited capabilities in the selected deployment path:

| Category | Meaning |
| --- | --- |
| **Automatic** | Applied by the relevant deployment path without an additional feature switch; verify that the resource and path are actually used. |
| **Configurable** | Applied when the relevant feature and parameters are selected. Defaults are deployment choices, not a determination of compliance with a framework. |
| **Partial** | Provides some implementation evidence; additional technical or organizational controls are needed. |
| **External / Organizational** | Requires configuration or procedures outside these templates. |
| **Inherited** | Relies on the applicable platform control and its authorization evidence. |

---

## Built-In and Default Security Capabilities

The following capabilities apply to the relevant resources and deployment paths. Monitoring,
credential storage, private connectivity, and VM security features can be conditional or configurable.
Adopted resources require separate configuration evidence; their existence does not prove these settings.

| Capability | What It Does | Relevant Controls |
| --- | --- | --- |
| **Infrastructure encryption** | Where `requireInfrastructureEncryption: true` is configured for a supported storage account kind, Azure Storage adds an independent infrastructure encryption layer. Some kinds omit this property; it is separate from CMK and managed-disk double encryption. | SC-28, SC-28(1) |
| **Managed identities for service access** | Managed identities cover many Azure service operations, including artifact access, Key Vault, and automation. Some paths use storage account keys or SAS-capable URIs; see the exceptions below. | IA-5(1), IA-5(7) |
| **Key Vault for secrets** | Key Vault credential paths keep domain join and VM admin credentials out of parameter values. Other supported credential paths require separate handling and evidence. | IA-5(1), SC-12 |
| **Scoped RBAC assignments** | Resource, key, share, resource-group, and subscription scopes are used according to the workflow. Some orchestration paths require Contributor or RBAC administration roles; review the exact grants rather than assuming every assignment is resource-level least privilege. | AC-3, AC-6 |
| **Trusted Launch (default)** | Standard session hosts default to `securityType: TrustedLaunch`, enabling vTPM and Secure Boot. These provide boot-integrity protections and evidence; they do not replace image hardening or runtime monitoring. | SI-3, SI-7 |
| **Encryption at Host** | `encryptionAtHost: true` is the default. Encrypts the VM temp disk and OS/data disk host cache at the physical host before data reaches Azure Storage. | SC-28(1) |
| **Key Vault and RSV audit logs** | All Key Vaults and the Recovery Services Vault emit diagnostic logs (AuditEvent, resource logs) to Log Analytics when `enableMonitoring: true` (the default). | AU-2, AU-3, AU-12 |
| **AVD Insights Data Collection** | The Azure Monitor Agent (AMA) extension and AVD Insights DCR are deployed directly to each session host VM at provisioning time. The DCR collects TerminalServices session events (connect/disconnect), System events (all levels), FSLogix operational events, Application errors/warnings, and AVD-specific performance counters. Sent to Log Analytics via the Data Collection Endpoint. **Does not collect Windows Security event log** — see [What This Solution Does Not Cover](#what-this-solution-does-not-cover). | AU-2, AU-12, SI-4 |
| **TLS in transit** | All AVD session traffic uses RDP over TLS 1.2+. All Azure PaaS endpoints (storage, Key Vault) enforce HTTPS-only. | SC-8, SC-8(1) |
| **Private DNS Zones** | Private DNS supports resolution of private endpoint addresses when zones, links, and client resolvers are configured correctly. It does not by itself prevent DNS exfiltration or implement DNSSEC. | SC-20, SC-21 (partial) |

Managed identities are the default for Azure service access, not universal. The Entra ID FSLogix Azure Files path obtains storage-account keys with `listKeys` and passes them to session-host initialization as protected Run Command parameters; the [Update Storage Account Key add-on](../../../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md) retrieves and distributes an existing account key, but does not rotate it. Function Apps receive a generated Application Insights connection string. Run Command stdout/stderr output accepts a SAS URI or a managed-identity-accessible blob URI. These are runtime/configuration paths, not literal credentials committed in templates.

> **⚠️ Log Analytics Workspace may be a compliance prerequisite, not just a CMK prerequisite.** Government/commercial subscriptions under FedRAMP High, DoD IL4/IL5, or CMMC governance frequently have management-group-level Azure Policy initiatives assigned that include **`DeployIfNotExists`** diagnostic-settings policies — for example, the built-in [*Deploy Diagnostic Settings for Key Vault to Log Analytics workspace*](https://portal.azure.com/#blade/Microsoft_Azure_Policy/PolicyDetailBlade/definitionId/%2Fproviders%2FMicrosoft.Authorization%2FpolicyDefinitions%2Fbef3f64c-5290-43b7-85b0-9b254eef4c47) policy (ID `bef3f64c-5290-43b7-85b0-9b254eef4c47`) and its newer replacement, [*Enable logging by category group for Key vaults ... to Log Analytics*](https://portal.azure.com/#blade/Microsoft_Azure_Policy/PolicyDetailBlade/definitionId/%2Fproviders%2FMicrosoft.Authorization%2FpolicyDefinitions%2F6b359d8f-f88d-4052-aa7c-32015963ecc1) (ID `6b359d8f-f88d-4052-aa7c-32015963ecc1`). These policies require a **target Log Analytics Workspace resource ID** to be specified as a policy assignment parameter before they can remediate (auto-configure diagnostic settings on) newly created Key Vaults, storage accounts, and other resources. If no workspace exists yet when this solution's Key Vaults or storage accounts are created, policy remediation either fails or leaves the resource flagged non-compliant until someone manually re-runs remediation against the correct workspace.
>
> **Recommendation:** In any workload subscription with these policy initiatives assigned, deploy [AVD Shared Services](../../solutions/shared-services/README.md) with `deployMonitoring: true` **first**, then supply its `logAnalyticsWorkspaceResourceId` output to your policy assignment parameters. By default monitoring uses the operations subscription; set `logAnalyticsWorkspaceSubscriptionId` when the target workspace must live in a centralized monitoring subscription. In policy-governed environments, deploy Shared Services monitoring before the host pool, not only when CMK is needed.

**Secret (IL6) and Top Secret (ICD 503) posture:** For Azure Government Secret and Top Secret, deploy AVD Shared Services as
the default baseline even when it is not a hard template dependency. Its centralized logging,
monitoring, secrets, and key-management capabilities support implementation evidence for AU-2,
AU-3, AU-12, SI-4, IA-5, and SC-12. Omit the deployment only when approved shared services provide
equivalent capabilities and the responsible control owners have documented that coverage.

---

## Summary: Configuration Choices to Review

Review these choices against the system boundary, assigned policies, service availability, and
recovery requirements. The names below are standard host-pool entry inputs; other solutions can
expose different subsets.

| Parameter | Configuration Choice | Applicability |
| --- | --- | --- |
| `keyManagementDisks` | Platform-managed, CMK, or supported double-encryption mode | Customer key control, authorization conditions, and enabled disk policies; Confidential VM restrictions apply |
| `keyManagementStorage` | Platform-managed or CMK, with optional HSM protection | Storage key-control requirements and applicable policies |
| `keyManagementRecoveryServicesVault` | Platform-managed or CMK, with optional HSM protection | Personal VM Recovery Services vault; assess snapshot-tier data and metadata separately |
| `storagePublicNetworkAccess`, `keyVaultPublicNetworkAccess`, `backupPublicNetworkAccess`, service endpoint flags | Secure default: public access Disabled and new PaaS private endpoints enabled | Advanced restrictions are configured through the same Host Pool entry's independent IP/subnet, endpoint and placement parameters |
| `operationsPrivateEndpointSubnetResourceId`, `hostPoolResourcesPrivateEndpointSubnetResourceId` | Common placement defaults; the Portal supplies one selection | Each active new endpoint requires its service-specific subnet or common default; AVD placement remains independent |
| Applicable `azure*PrivateDnsZoneResourceId` inputs | Existing namespace-specific zone IDs | Client resolution, zone links, and resolver configuration; Backup zone required when integration is enabled, otherwise externally managed DNS is required |
| `fslogixProfileStorageRedundancy` | Locally redundant, zone redundant, or other supported option | Availability and recovery design; zone redundancy is not a universal framework mandate |
| `recoveryServicesVaultStorageRedundancy` | Supported local, zone, or geo-redundancy option | Backup availability, permitted data locations, and restore requirements |
| `recoveryServices` | Enable when this deployment supplies the required backup capability | Alternative approved backup arrangements require their own evidence |
| `dedicatedHostResourceId` / `dedicatedHostGroupResourceId` | Existing dedicated compute placement | Applicable IL5 region/VM isolation requirements; not required by every framework |
| `securityType` | `TrustedLaunch` default or supported `ConfidentialVM` configuration | Boot integrity and confidential-computing design |
| `encryptionAtHost` | `true` default | Host cache/temp-disk protection; does not select CMK |
| `enableMonitoring` | `true` default | Verify diagnostic coverage, collection, retention, alerting, and external SIEM requirements |

---

## What This Solution Does Not Cover

These organizational and operational responsibilities are outside the deployment templates and should be documented in the SSP.

| Area | Requirement | Where to Address |
| --- | --- | --- |
| **Windows Security event log** | AU-2/AU-3 — full security audit trail (logon/logoff, privilege use, account management) | Supplemental security DCR or SIEM agent targeting `Security!*` event log |
| **MFA / Conditional Access** | IA-2(1), IA-2(2) — MFA for all privileged and non-privileged accounts | Entra ID Conditional Access Policy |
| **STIG / CIS hardening** | OS-level hardening of session host images — CM-6, CM-7, SI-3, SI-7 | See note below |
| **Incident Response** | IR-4, IR-5, IR-6 — detection, response, and reporting procedures | SIEM integration with Log Analytics workspace |
| **Vulnerability Management** | RA-5 — regular scanning of session hosts | Microsoft Defender for Cloud / Defender for Endpoint |
| **Network segmentation** | SC-7 deeper — NSG rules between subnets | Networking template + NSG configuration |
| **Zero Trust policy enforcement** | CISA ZTMM Optimal — continuous access evaluation, automated response | Conditional Access + Microsoft Sentinel or equivalent |
| **Personnel security** | PS controls | Organizational policy |
| **Physical security** | PE controls | Inherited from Azure platform authorization |

### OS Hardening — STIG / CIS / NIST Options

Session host OS hardening (CM-6, CM-7, SI-3, SI-7) is not applied by the infrastructure templates — it must be addressed in the image or at VM runtime. Three approaches are supported, and they can be combined:

#### Option 1 — Apply-STIGsAVD.ps1 (Recommended for DoD)

A ready-to-use script is included in this repository at [`customer-examples/artifacts/DoD-STIGs/Apply-STIGsAVD.ps1`](../../../customer-examples/artifacts/DoD-STIGs/Apply-STIGsAVD.ps1).

The script uses Microsoft's [LGPO.exe](https://www.microsoft.com/en-us/download/details.aspx?id=55319) to apply DISA STIG GPO packages from [public.cyber.mil](https://public.cyber.mil/stigs/gpo) to the local machine. It handles:

- Windows 10 and Windows 11 STIG GPOs, including correct handling of Windows Enterprise multi-session SKU 175
- Windows Server 2022 and 2025 Member Server STIG GPOs; Windows Server 2016/2019 and domain controllers are rejected, and Domain Controller GPO backups are excluded
- Microsoft Edge, Firewall, Defender Antivirus, Internet Explorer STIGs
- Microsoft 365 / Office / Teams STIGs (detected automatically)
- Third-party application STIGs: Adobe Acrobat Pro/Reader, Google Chrome, Mozilla Firefox
- AVD-specific exceptions (remote interactive logon rights, ECC curve SSL fix that breaks AVD, firewall settings for non-domain joined VMs)
- Individual STIG release stamping to `HKLM:\Software\DoD\STIG` for deployment evidence

For Windows Server, the script reads each GPO backup's `Backup.xml` metadata and applies only the
matching Member Server computer/user GPOs from the mixed MS/DC package. Server stamps include the
role (for example, `DoD WinSvr 2022 MS = v2r9`). Supplemental Windows 11 V-ID remediations do not
run on Server and are not claimed as Server compliance. A review of Server 2022 V2R10 and Server
2025 V1R3 identified additional non-GPO checks for Server features, event-log file ACLs, physical
wireless/Bluetooth devices, certificate files and stores, software/update status, account
governance, and other organization-specific evidence. The artifact README documents the current
automation and intentional AVD deviations. It removes prohibited Simple TCP/IP, Telnet, TFTP,
SMBv1, and PowerShell 2.0 Server features and disables physical Wi-Fi and Bluetooth on Server 2025.
Do not treat application of the GPO package or these supplemental actions alone as evidence that
every manual Server finding is satisfied.

**Deploy in image build (recommended):** Baking STIGs into the golden image means every session host starts hardened without per-VM execution time at deployment. Follow the standard artifacts workflow:

**Step 1 — Copy the example artifact to your customer artifacts folder:**

```powershell
Copy-Item -Path "customer-examples\artifacts\DoD-STIGs" `
          -Destination "customer\artifacts\" -Recurse -Force
```

**Step 2 — Upload to blob storage using `Update-ImageArtifacts.ps1`:**

`Update-ImageArtifacts.ps1` packages `customer/artifacts/DoD-STIGs/` as `DoD-STIGs.zip` and uploads it to the artifacts storage account. It also downloads the STIG GPO package from the URL in `downloads.json` into the artifact folder before packaging. See [Artifacts Guide](../../solutions/image-management/artifacts.md) and [Update-ImageArtifacts.ps1 guide](../../solutions/image-management/reference-artifact-script.md) for full instructions.

```powershell
.\deployments\Update-ImageArtifacts.ps1 -StorageAccountResourceId "<artifactsStorageAccountResourceId>"
```

> **Keep the STIG GPO package URL current.** The `DoDSTIGGPOPackage` entry in `customer/parameters/imageManagement/downloads.json` contains a direct link to the quarterly STIG GPO release from DISA — for example:
>
> ```json
> "DownloadUrl": "https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip/U_STIG_GPO_Package_October_2025.zip"
> ```
>
> DISA publishes a new package quarterly (typically January, April, July, October). The filename embeds the month and year. **Update the `DownloadUrl` in your `customer/parameters/imageManagement/downloads.json` whenever a new quarterly package is released**, then re-run `Update-ImageArtifacts.ps1` and build and validate a clean image. The latest packages are listed at [public.cyber.mil/stigs/gpo](https://public.cyber.mil/stigs/gpo). The script detects each applicable STIG's `v<major>r<revision>` release directly from the extracted package folder name; no package-level version argument is required.

**Step 3 — Add to the `customizations` parameter in your image build parameter file:**

```json
"customizations": {
  "value": [
    {
      "name": "DoD-STIGs",
      "blobNameOrUri": "DoD-STIGs.zip",
      "arguments": ""
    }
  ]
}
```

Pass arguments to override defaults — for example, to target only specific applications:

```json
{
  "name": "DoD-STIGs",
  "blobNameOrUri": "DoD-STIGs.zip",
  "arguments": "-ApplicationsToSTIG @('Google Chrome','Mozilla Firefox') -SearchForApplications"
}
```

For PowerShell artifacts, write the `arguments` string in native PowerShell syntax: `@()` for
arrays, `$true` or `$false` for booleans, and a parameter name without a value for a switch.
PowerShell binds these values to the artifact's parameter types. See [`customer-examples/artifacts/DoD-STIGs/README.md`](../../../customer-examples/artifacts/DoD-STIGs/README.md) for all parameters.

**Deploy at VM runtime:** To apply the current STIG package to an existing fleet, add the same artifact reference to the `sessionHostCustomizations` parameter in the host pool deployment instead of `customizations` in the image build. The mechanism is identical; only the parameter name differs. For a new STIG release, prefer building and validating a clean image because incremental application does not guarantee that settings removed from the newer release are deleted.

```json
"sessionHostCustomizations": {
  "value": [
    {
      "name": "DoD-STIGs",
      "blobNameOrUri": "DoD-STIGs.zip",
      "arguments": "-ExecutionProfile SessionHost"
    }
  ]
}
```

**Offline / air-gapped environments:** Pre-download the LGPO tool and STIG GPO package and place them in the `customer/artifacts/DoD-STIGs/` folder before running `Update-ImageArtifacts.ps1`. The script will package the pre-staged files without attempting to download them (LGPO and STIG packages are not in the air-gapped base downloads files). See [`customer-examples/artifacts/DoD-STIGs/README.md`](../../../customer-examples/artifacts/DoD-STIGs/README.md) for the exact file names expected.

#### Option 2 — DISA STIG GPOs and Intune Policies (Group Policy / MDM)

DISA publishes the full STIG GPO package and Intune-compatible policy packages directly:

| Resource | URL | Format |
| --- | --- | --- |
| STIG GPO packages (latest quarterly release) | [public.cyber.mil/stigs/gpo](https://public.cyber.mil/stigs/gpo) | ZIP (GPO backup format) |
| STIG Viewer (for reviewing individual findings) | [public.cyber.mil/stigs/srg-stig-tools](https://public.cyber.mil/stigs/srg-stig-tools) | Java app / XCCDF |
| Intune DISA STIG policy packages | [dl.dod.cyber.mil/wp-content/uploads/stigs/zip/](https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip/) | ZIP (`.intunewin` or JSON) |
| Cyber.mil STIG library (all STIGs) | [public.cyber.mil/stigs](https://public.cyber.mil/stigs) | XCCDF / SCC / ZIP |

For Entra-joined (cloud-only) AVD fleets, import the Intune policy packages into Microsoft Intune and assign them to the session host device group. For hybrid-joined fleets, use Group Policy Objects applied via Active Directory.

#### Option 3 — NIST / CIS Baselines

For non-DoD organizations using NIST or CIS benchmarks instead of DISA STIGs:

| Baseline | Publisher | URL | Notes |
| --- | --- | --- | --- |
| NIST National Checklist Program (NCP) — Windows 11 | NIST | [nvd.nist.gov/ncp/repository](https://nvd.nist.gov/ncp/repository) | SCAP/XCCDF format; DISA STIGs are listed here too |
| CIS Benchmark — Microsoft Windows 11 | CIS | [cisecurity.org/benchmark/microsoft_windows_desktop](https://www.cisecurity.org/benchmark/microsoft_windows_desktop) | PDF + GPO files (CIS member download) |
| CIS Benchmark — Microsoft Windows Server | CIS | [cisecurity.org/cis-benchmarks](https://www.cisecurity.org/cis-benchmarks) | PDF + GPO files |
| CIS Hardened Images (Azure Marketplace) | CIS | Available in Azure Marketplace | Pre-hardened VM images; use as custom image source in `customImageResourceId` |
| Microsoft Security Baselines | Microsoft | [microsoft.com/en-us/download/details.aspx?id=55319](https://www.microsoft.com/en-us/download/details.aspx?id=55319) | LGPO-based; included in Security Compliance Toolkit |
| Azure Policy guest configuration — Windows baselines | Microsoft | [learn.microsoft.com/en-us/azure/governance/policy/samples/guest-configuration-baseline-windows](https://learn.microsoft.com/en-us/azure/governance/policy/samples/guest-configuration-baseline-windows) | Azure Policy initiative; audit or enforce via policy |

> **Recommended combination for FedRAMP High / DoD:** Apply the DISA STIG GPO package via `Apply-STIGsAVD.ps1` in the image build to satisfy CM-6 / SI-7 baseline requirements. Layer CIS Level 2 or Microsoft Security Baseline on top for defense-in-depth. Use Azure Policy guest configuration to continuously audit for drift after deployment.
