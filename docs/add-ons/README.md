[FederalAVD](../../README.md) › [Docs](../README.md) › Add-ons
**Overview**

# Add-Ons

Add-ons extend the core FederalAVD deployment with operational automation, monitoring, and maintenance capabilities. Each add-on is deployed independently; its page identifies any required existing resources or deployment-order dependencies.

For the overall routine, start with [Run FederalAVD after day 1](../operate/README.md); use this guide to choose individual add-ons.

---

## Available Add-Ons

| Add-On | Purpose | When to Deploy |
| --- | --- | --- |
| [**AVD Alerts**](avd-alerts/README.md) | Azure Monitor alert rules for host pools, session hosts, FSLogix, VM performance, storage, and Service Health | Any production AVD environment |
| [**FSLogix Storage**](../../deployments/add-ons/fslogixStorage/README.md) | Provisions standalone Azure Files or Azure NetApp Files profile storage | When profile storage must be deployed independently of a host pool |
| [**FSLogix Profile Management**](../../deployments/add-ons/fslogixProfileManagement/readme.md) | Schedules cleanup of expired FSLogix profiles in Azure Files | After validating cleanup against disposable shares and maintaining profile backups |
| [**Image Validation**](../../deployments/add-ons/imageValidation/README.md) | Deploys a validation VM for candidate gallery images | After publishing a candidate image and before approving rollout |
| [**Session Host Replacer**](session-host-replacer/README.md) | Automatically drains and replaces session hosts when a new gallery image version is published | Standard-management host pools using custom images with recurring image builds; not automated host pools |
| [**Storage Quota Manager**](storage-quota-manager/README.md) | Automatically adjusts supported Azure Files SMB share quotas | Environments using Azure Files for FSLogix profile containers |
| [**Keep Microsoft 365 off the forced tunnel**](m365-route-table-updater/README.md) | Keeps Microsoft 365 route prefixes current | Force-tunneled networks; choose direct egress or Azure Firewall inspection |
| [**Deploy Additional Session Hosts**](session-hosts/README.md) | Deploys additional VMs into an existing host pool without modifying host pool infrastructure | Scaling up capacity in an existing host pool |
| [**Session Host Policy**](session-host-policy/README.md) | Applies shared application, monitoring, attestation, disk isolation, host encryption, DES, Availability Set, Accelerated Networking, and OS disk sizing policies | Standard or externally managed session hosts in a dedicated VM resource group |
| [**Run Commands on VMs**](run-commands-on-vms/README.md) | Executes one or more scripts on selected VMs in a resource group via ARM Run Commands | Ad-hoc patching, configuration, or diagnostics on session hosts |
| [**Update FSLogix Storage Key**](../../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md) | Distributes an existing storage account key to selected session hosts | Environments using Entra ID-only identities with FSLogix key-based auth after an operator changes a key |
| [**AVD Hybrid (Azure Arc)**](avd-hybrid/README.md) | Deploys a standalone AVD Hybrid control plane with managed identity, Arc RG `Reader` RBAC, and optional `CloudDeviceExtension` onboarding | Onboarding on-premises, edge, or non-Azure Windows hosts via Azure Arc (not supported in air-gapped clouds) |

---

## Deployment Methods

Deployment availability depends on the add-on and cloud:

| Method | Availability | Best For |
| --- | --- | --- |
| **Template Spec** | Varies by add-on and cloud | Every first deployment; guided configuration and parameter generation |
| **Blue Button (Azure Portal)** | Commercial and Government | Portal fallback when publishing a Template Spec is not practical |
| **PowerShell / Azure CLI** | Varies by add-on and cloud | Subsequent scripted or CI/CD deployments using exported parameters |

Use the Template Spec portal form for the first deployment of an add-on. On **Review + create**,
select **Create**. After the deployment is submitted, select **Download template and parameters**
and retain the working parameter file for subsequent PowerShell or CI/CD deployments. Hand-author
parameters only when the Template Spec UI is unavailable.

### Template Spec — All Add-Ons

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName '<operations-resource-group>' `
  -Location 'eastus2' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $true
```

This publishes all add-on templates supported in the active cloud as Template Specs in the specified resource group. Publishing
does not deploy the add-ons. In the Azure portal, open **Template Specs**, select the required
add-on, and choose **Deploy**.

### Template Spec — Selected Add-Ons

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -Location 'usgovvirginia' `
  -createCustomImage $false `
  -createImageManagement $false `
  -createHostPool $false `
  -AddOns 'session-host-replacer' `
  -WhatIf
```

Remove `-WhatIf` to publish. This selects only the Session Host Replacer catalog entry,
not every add-on. Its deployment creates the required Session Hosts Template Spec
unless an existing one is supplied; standalone Session Hosts publication is unnecessary.

Use `-AddOns 'session-host-replacer','alerts'` for multiple selections. Names are the
catalog purposes shown below, are case-insensitive, and are published once in catalog
order. Omit `-AddOns` to select all registered add-ons supported in the active cloud;
`-AddOns @()` excludes all add-ons while retaining any enabled core templates.
Unknown or blank names fail before publication. The script also fails if no templates
are selected. Do not combine `-AddOns` with `-CreateAddOns $false`.

| Add-On | Selector |
| --- | --- |
| Run Commands on VMs | `run-commands-on-vms` |
| Update FSLogix Storage Key | `update-storage-account-key-on-session-hosts` |
| FSLogix Storage | `fslogix-storage` |
| FSLogix Profile Management | `fslogix-profile-management` |
| Image Validation | `image-validation` |
| Storage Quota Manager | `storage-quota-manager` |
| Session Host Replacer | `session-host-replacer` |
| Additional Session Hosts | `session-hosts` |
| Session Host Policy | `session-host-policy` |
| AVD Alerts | `alerts` |
| M365 Route Table Updater | `m365-route-table-updater` |
| AVD Hybrid (Azure Arc) | `avd-hybrid` |

FSLogix Profile Management is included in the default all-add-on selection when
`-CreateAddOns $true`. Use `-AddOns 'fslogix-profile-management'` to select it alone.
Its publishing purpose is `fslogix-profile-management`; with default naming in `eastus`,
the Template Spec name is `ts-avd-fslogix-profile-management-use`.

---

## Add-On Selection Guide

### Always deploy

- **AVD Alerts** — Every production AVD environment benefits from alerting.

### Deploy when using custom images in a standard host pool

- **Session Host Replacer** — Automates the drain-and-replace cycle triggered by new image
  versions. Without it, deploy and validate replacement hosts, use
  `Set-SessionHostMaintenanceMode.ps1` to drain the selected old-host range, and then delete the old
  VMs through an approved operator workflow.

Automated host pools use native Session Host Configuration and Session Host Update. Don't attach
Session Host Replacer or the Session Hosts add-on because Azure Virtual Desktop exclusively owns
their VM lifecycle. See [Choose a Host Pool Management Approach](../plan/host-pool-types.md).

### Deploy when using Azure Files for FSLogix

- **Storage Quota Manager** - Uses a timer-triggered Function App to adjust supported Azure Files SMB share capacity quotas and prevent quota exhaustion.

### Deploy when force-tunneling internet traffic

- [**Keep Microsoft 365 off the forced tunnel**](m365-route-table-updater/README.md) - Refreshes Microsoft 365 routes and helps you choose where to attach the route table.

### Deploy when onboarding non-Azure Windows session hosts via Azure Arc

- [**AVD Hybrid (Azure Arc)**](avd-hybrid/README.md) - Provides a dedicated control plane and
  `CloudDeviceExtension` onboarding for Arc-enabled Windows Server or single-session client hosts
  without modifying the standard Azure IaaS host-pool orchestrator. Defaults to zero optional
  metered Azure control-plane resources (diagnostics and host-pool Private Endpoint opt-in) and
  `registrationTokenOperation: 'None'` in Bicep (Portal `Create` defaults to `'Update'` with a
  4-hour expiration); enable Private Endpoints, restricted `publicNetworkAccess`, Log Analytics
  diagnostics, restrictive `customRdpProperty`, and short registration token TTLs for federal Zero
  Trust hardening. Unavailable in air-gapped clouds.

---

## Zero Trust Alignment

Storage Quota Manager and Session Host Replacer use the shared Function App framework, not
Automation Accounts. Their runtime storage and app inbound networking have independent controls,
with private connectivity by default. Private runtime storage requires outbound VNet integration
and DNS. SQM's quota operations use ARM only; Functions host coordination uses separate runtime
Blob storage. See [Storage Quota Manager](storage-quota-manager/README.md) for the full deployment contract.

Each Automation Account add-on is designed to the same Zero Trust baseline as the core FederalAVD deployment:

| Control | All Automation Add-Ons |
| --- | --- |
| No public inbound access | `publicNetworkAccess: false` on all Automation Accounts |
| No stored credentials | System-assigned managed identity only; `disableLocalAuth: true` |
| Least-privilege RBAC | Each add-on's managed identity is scoped to the minimum required resource group |
| Diagnostic logging | Automation Account job logs → Log Analytics workspace |

### Why no Private Link or Hybrid Worker is required

All Automation Account add-ons in this solution share the same execution pattern:

- Runbooks authenticate exclusively with the system-assigned **managed identity** — no stored credentials, no shared keys
- Runbooks communicate only with **Azure Resource Manager (ARM) over HTTPS** — no private endpoints, no VNet resources, no on-premises targets
- Inbound public access is **blocked** (`publicNetworkAccess: false`)

Runbooks call Azure Resource Manager over HTTPS using managed identities. Inbound blocking limits access to the Automation Account, but it does not by itself establish a boundary or Zero Trust outcome. Assess egress, data paths, audit coverage, and retention against the selected baseline and cloud.

For ARM-only workloads, the cloud worker avoids the need for a private network path to target resources:

- All calls are identity-bound — no ambient credential exists on the worker
- No sensitive data is processed or stored on the worker
- No private network access occurs from the worker
- All operations are recorded in Azure Activity Logs and Automation job logs

This execution pattern can provide implementation evidence for the following control objectives without Private Link or a Hybrid Worker; assess it with the full boundary and workload evidence:

| Control | Potential implementation evidence |
| --- | --- |
| **SC-7 / SC-7(5)** Boundary Protection | Inbound public access blocked; all outbound calls go to identity-gated ARM endpoints |
| **AC-4** Information Flow Enforcement | Runbook calls target the ARM endpoints needed by the operation over TLS 1.2+; validate outbound policy separately |
| **AC-3** Access Enforcement | Managed identity enforces least-privilege per explicit role assignment; no shared credential |
| **IA-2 / IA-5** Identity & Authentication | System-assigned managed identity — no password, no stored secret, no shared key |
| **SC-12 / SC-13** Cryptographic Protection | All ARM traffic over TLS 1.2+; identity tokens are short-lived and cryptographically signed |
| **AU-2 / AU-6** Audit & Logging | Automation Account job logs and Azure Activity Logs forwarded to Log Analytics |

### When Private Link and a Hybrid Worker are required

A Hybrid Runbook Worker and Private Link are required only when a runbook must reach resources that are inaccessible from the cloud worker, such as:

- Storage accounts or Key Vaults configured with **private endpoints only**
- SQL, PostgreSQL, or Cosmos DB with private endpoint access
- Virtual machines over WinRM or SSH
- Internal REST APIs behind a firewall or NSG
- On-premises resources

These ARM-only runbooks do not need a private path to those resource types. Use a Hybrid Runbook Worker and private connectivity when a runbook must reach private resources, and assess that design against the workload's requirements.

See the individual add-on pages and [compliance.md](../plan/compliance/README.md) for full control mapping details.

**Next:** [Run FederalAVD after day 1](../operate/README.md).
