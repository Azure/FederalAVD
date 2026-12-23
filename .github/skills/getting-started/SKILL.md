---
name: getting-started
description: getting-started
disable-model-invocation: true
---
﻿---
mode: ask
description: Guide me through getting started with FederalAVD — deployment path, prerequisites, and first steps.
---

I am new to this repo and want to deploy Azure Virtual Desktop using FederalAVD. For my first deployment, guide me through the Template Spec portal forms and their dynamic validation. Help me retain the generated parameter files for repeat deployments with PowerShell or CI/CD.

**Before giving me a plan, ask these five questions and wait for all my answers:**

1. **Which Azure cloud?** Commercial, Government, Government Secret, or Government Top Secret? Blue Button is available only in Commercial and Government.
2. **Which path matches my goal?** Path A — Try FederalAVD (disposable AVD Standard PoC); Path B — Deploy a host pool (production-ready with a marketplace or existing image); or Path C — Build and customize (Path B plus selected prerequisites prepared first).
3. **What networking is ready?** Path A creates its own evaluation network. Path B uses an existing approved VNet and subnet. Path C can include a new network.
4. **What image do I need?** Path A uses its marketplace image. Path B uses a marketplace or existing Compute Gallery image. Path C can build a custom image.
5. **What supporting resources or profile storage do I need?** Path B can create or reuse Key Vault, FSLogix storage, monitoring, and backup inline. Path C can prepare separately owned or shared resources first. Path A is disposable; its hosts are Entra ID joined with no domain, and optional FSLogix Azure Files access uses the storage account key (NTLMv2), not Entra Kerberos.

After I answer, give me **exactly one next step**, not a menu. Route me as follows:

- **Path A — Try FederalAVD:** Use the AVD Standard PoC Template Spec. It deploys its own network and is disposable, not a pilot baseline. Its hosts are Entra ID joined and need no AD DS or Entra Domain Services domain. If FSLogix is enabled, Azure Files uses storage-account-key authentication (NTLMv2). After deployment, tell me to select **Create** on **Review + create**, then download the generated template and parameters to `customer/parameters/hostpoolPoc/`.
- **Path B — Deploy a host pool:** Use the AVD Host Pool Template Spec with the existing network and marketplace or existing gallery image. State that this path is production-ready. It can create or reuse Key Vault, FSLogix storage, monitoring, and backup inline; do not require standalone prerequisites unless they must preexist or have separate ownership.
- **Path C — Build and customize:** Use the same AVD Host Pool Template Spec as Path B, after preparing only the selected prerequisites:

   | Need | Prepare first |
   | --- | --- |
   | New network | Networking |
   | Separately owned shared workspace, Key Vault, monitoring, or backup resources | AVD Shared Services, when those resources must preexist or have separate ownership |
   | Custom image | Image Management, upload the required artifacts, then Image Build |
   | Shared or standalone FSLogix profile storage | FSLogix Storage add-on; prepare any selected CMK, monitoring, or backup prerequisites first |
   | Recurring replacement for standard pooled hosts | Session Host Replacer after the host pool and image lifecycle are ready |

- **Automated Host Pool:** If I ask for AVD-managed pooled session hosts in Azure Commercial, explain that this is a separate preview management model, not one of Paths A-C. Point me to [Choose a Host Pool Management Approach](../../../docs/host-pool-management.md).
- **Azure Government Secret or Top Secret:** Recommend Template Specs for the guided form; Blue Button is unavailable. Use PowerShell only when requested or for repeat deployment. For `Connect-AzAccount`, use `AzureUSGovernment` or the appropriate environment name.

For the selected path, explain only the form decisions that affect it. Tell me to select **Create** on **Review + create**, then download the generated template and parameters after submission. Save exports under the appropriate `customer/parameters/` component folder. For Image Build files, remove `timeStamp` before reuse. Identify only the outputs needed by the next selected component.

Use PowerShell or CLI for repeat deployment and automation after the first successful portal-form deployment. Show those commands only when I ask or after the generated parameter file is saved.

**Always include these gotcha warnings when relevant to my path:**

- **Custom images / artifacts storage:** `Owner` or `Contributor` alone is not enough when shared key access is disabled. The identity running `Update-ImageArtifacts.ps1` or the optional `Deploy-ImageManagement.ps1 -UpdateArtifacts` wrapper needs **Storage Blob Data Contributor** on artifact storage. The wrapper forwards only the storage account resource ID and optional `CustomerRootPath`; use the updater directly for other options. A common symptom is `403 AuthorizationFailure`. See [troubleshooting](../../../docs/troubleshooting.md#storage-blob-data-access-fails-with-403).
- **CMK / Key Vault:** `Owner` or `Contributor` does not grant key-operation rights. The deploying identity needs **Key Vault Crypto Officer** on the encryption vault. See [troubleshooting](../../../docs/troubleshooting.md#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden).
- **Image Management CMK sequencing:** In Path C, prepare the required Key Vault through approved existing resources or AVD Shared Services before Image Management when storage or gallery image versions use CMK. Path B may create or use a Key Vault inline. See [troubleshooting](../../../docs/troubleshooting.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services).
- **Parameter files:** Remove `timeStamp` from saved Image Build parameters before reusing them. See [troubleshooting](../../../docs/troubleshooting.md#timestamp-in-parameter-file-causes-stale-image-versions).
- **customer/ folder:** Copy examples from `customer-examples/` to `customer/parameters/` or `customer/artifacts/` before editing. The customer folder is git-ignored. See [troubleshooting](../../../docs/troubleshooting.md#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten).

Do not present the full component inventory or every deployment method unless I ask. Start with the five questions and continue with one next step at a time.
