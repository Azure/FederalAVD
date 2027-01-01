[FederalAVD](../../README.md) › [Docs](../README.md) › [Get started](README.md) › Get started with FederalAVD
[Home](../../README.md) | [Documentation](../README.md) | [Host Pool Deployment](../solutions/host-pools/README.md) | [Troubleshooting](../troubleshoot/README.md)

# Get started with FederalAVD

Deploy your first Azure Virtual Desktop (AVD) environment without having to understand every FederalAVD component first. **Choose your goal, prepare the essentials, deploy, and validate.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/quick-start-paths-dark.png">
  <img alt="Three FederalAVD deployment paths: try FederalAVD, deploy a host pool, and build and customize" src="../images/quick-start-paths.png">
</picture>

*Choose the smallest path that meets your goal. Paths B and C both produce a production-ready host pool.*

## 1. Choose your path

| Your goal | Recommended starting point | What to expect |
| --- | --- | --- |
| **Try FederalAVD** | **AVD Standard PoC** | Disposable evaluation environment with its own network and a marketplace image. |
| **Deploy a host pool** | **AVD Host Pool** | Production-ready on your existing network with a marketplace or existing image; optionally create or reuse Key Vault, FSLogix storage, monitoring, and backup inline. |
| **Build and customize** | **AVD Host Pool** plus selected prerequisites | Custom images, customer-managed keys, shared or standalone FSLogix storage, new networking, Session Host Replacer, and other advanced prerequisites. |

**Using AVD-managed pooled session hosts in Azure Commercial?** Consider the separate **AVD Automated Host Pool** option. It uses preview AVD capabilities and a different VM lifecycle model. Read [Choose a Host Pool Management Approach](../plan/host-pool-types.md) before deciding. For Government, Secret, and Top Secret, use the standard-management path where supported.

> **Evaluation is not production.** The Standard PoC uses simplified settings and is intended to be removed after testing. It may be blocked by policy in regulated subscriptions. Do not weaken production policies just to run it.

## 2. Check prerequisites

### Everyone

- [ ] Access to the intended Azure subscription and region.
- [ ] **Owner**, or **Contributor + User Access Administrator**, or equivalent permissions at the scopes where resources and role assignments will be created.
- [ ] An Entra security group containing test users with the [licenses required for AVD](https://learn.microsoft.com/en-us/azure/virtual-desktop/licensing).
- [ ] PowerShell with **Az.Accounts** and **Az.Resources**. See [Install Azure PowerShell](https://learn.microsoft.com/en-us/powershell/azure/install-azure-powershell).
- [ ] Path A, or Microsoft Entra joined hosts in Paths B and C: a tenant administrator to configure [Entra single sign-on](https://learn.microsoft.com/en-us/azure/virtual-desktop/configure-single-sign-on).

### Host pool (Paths B and C)

- [ ] An approved VNet and session-host subnet, or the [Networking deployment](../solutions/networking/README.md).
- [ ] DNS and identity design that permits AVD, management, and profile-storage traffic.
- [ ] For the form's default AD DS join: a domain-join account with OU permissions, and VNet DNS that resolves your domain controllers. See [Domain and feature prerequisites](../solutions/host-pools/plan.md#domain-and-feature-prerequisites). **Enable Microsoft Entra single sign-on** on the Session Hosts step is checked by default; clear it unless these hosts are Microsoft Entra hybrid joined and a Kerberos server object exists.
- [ ] To avoid a domain, choose **Microsoft Entra ID** join. **Enable Microsoft Entra single sign-on** is checked by default; complete [tenant setup](https://learn.microsoft.com/azure/virtual-desktop/configure-single-sign-on) first. Without single sign-on, only Windows clients on devices joined, hybrid joined or registered to the same tenant can connect. See the [host pool reference](../solutions/host-pools/reference.md#identity).
- [ ] The `EncryptionAtHost` feature is registered on the subscription. The forms turn encryption at host on by default; registration is a one-time step per subscription. See [Encryption at Host Not Enabled](../troubleshoot/deployment.md#encryption-at-host-not-enabled).

**Also check:** Required resource providers, including `Microsoft.DesktopVirtualization`, are registered; the VM image, quota, and AVD dependencies are available in the target region.

**Also check:** Optional artifact uploads require **Storage Blob Data Contributor** on the artifacts storage account; see [Troubleshooting](../troubleshoot/deployment-permissions.md#storage-blob-data-access-fails-with-403). Disk and FSLogix storage customer-managed keys need no Key Vault data-plane role to deploy; administrators need one afterward to view or manage keys and secrets; see [Key Vault roles](../reference/custom-roles.md#key-vault-roles).

For Azure Secret or Top Secret, start with [Air-Gapped Cloud Considerations](../plan/air-gapped-clouds.md) to prepare approved files, endpoints, and deployment tooling.

Publishing the tracked ARM templates does not require Bicep. For Bicep authoring or compilation, see [Install Bicep tools](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/install).

## 3. Prepare the repository and publish deployment forms

FederalAVD's recommended first-deployment experience uses **Azure Template Specs** with guided Azure portal forms. This helps you select valid inputs without hand-authoring a large parameter file.

1. Clone or download [Azure/FederalAVD](https://github.com/Azure/FederalAVD) and open a PowerShell session at the repository root.
2. Sign in to the intended cloud and subscription. Use `AzureCloud` for Commercial or `AzureUSGovernment` for Government; for Secret or Top Secret, first follow the [cloud-specific connection instructions](../plan/air-gapped-clouds.md#connect-to-the-target-cloud).

   ```powershell
   Connect-AzAccount -Environment '<environment-name>'
   Set-AzContext -Subscription '<subscription-id>'
   Get-AzContext | Select-Object Account, Subscription, Environment
   ```

   If you downloaded a trusted ZIP, unblock its files from the repository root:

   ```powershell
   Get-ChildItem -Recurse | Unblock-File
   ```

3. Choose an available region in that cloud. From the repository root, preview with `-WhatIf`, then publish. This creates or reuses the operations resource group and publishes forms; it does not deploy workloads.

   ```powershell
   .\tools\New-TemplateSpecs.ps1 -Location '<region>' -createHostPoolPoc $true -WhatIf
   .\tools\New-TemplateSpecs.ps1 -Location '<region>' -createHostPoolPoc $true
   ```

   Add `-createNetwork $true` and/or `-createSharedServices $true` when needed; add `-createAutomatedHostPool $true` for the Commercial-only automated host pool.

4. In the target subscription, open **Template Specs**, select the published resource and version, and choose **Deploy**. The labels **AVD Standard PoC**, **AVD Host Pool**, and **AVD Automated Host Pool** are display names. With default naming, their resource names are `ts-avd-hostpool-poc-<location>`, `ts-avd-hostpool-<location>`, and `ts-avd-automated-hostpool-<location>`; the location is normally an abbreviation. The publisher reports the actual names. Custom naming can change them.

**Why publish first?** The Portal form starts from the most secure baseline, shows only the choices that apply, and collects the inputs that baseline needs; direct Bicep deployments use minimal defaults. After submitting a deployment, select **Download template and parameters** and retain the parameters for repeatable future deployments. Store your organization-owned parameters under [`customer/parameters/`](../../customer/README.md), not in tracked example folders. For Image Build, remove the generated `timeStamp` parameter before reuse.

The publisher defaults to the Host Pool, Custom Image, Image Management, and all cataloged add-ons, not the PoC or other prerequisites. Publishing again normally creates a new major version. Use `Get-Help .\tools\New-TemplateSpecs.ps1 -Full` for the current options.

## 4. Deploy your chosen path

### Path A — Try FederalAVD

Use **AVD Standard PoC** when you want a disposable demonstration, not a pilot or production environment.

1. Confirm the target subscription permits the evaluation resources and that the selected region offers a Windows 11 multi-session + Microsoft 365 Apps marketplace image (publisher `MicrosoftWindowsDesktop`, offer `office-365`, for example `win11-25h2-avd-m365`).
2. Open the published **AVD Standard PoC** Template Spec form.
3. Complete the required inputs, including region, local administrator credentials, and the Entra security group containing your test users. The hosts are Microsoft Entra ID joined; no AD DS or Entra Domain Services domain is required. Users sign in with their own accounts, not the local administrator credentials.
4. FSLogix uses restricted storage access on the PoC subnet by default; no change is needed.
5. Confirm Microsoft Entra single sign-on is configured for Windows Cloud Login and review Conditional Access.
6. Select **Review + create**, validate the settings, and select **Create**.
7. When deployment completes, follow [Validate your deployment](#5-validate-your-deployment).
8. **Delete the consolidated PoC resource group** after testing, clean up related directory or device records, and verify cleanup. Keep or separately remove the Template Spec publishing resource group.

The PoC creates its own evaluation network. Its default FSLogix option deploys two session hosts; the NAT Gateway also incurs charges. It is not a shortcut around enterprise security and operational requirements.

### Path B — Deploy a host pool

Use AVD Host Pool when a marketplace image or an existing Compute Gallery image meets your needs.

1. Confirm the session-host subnet, connectivity, identity, and region.
2. Open the published **AVD Host Pool** Template Spec form.
3. Select your existing networking and image resources.
4. Choose whether the deployment should create or reuse supported workspace, FSLogix storage, Key Vault, monitoring, and backup resources.
5. Configure host pool type, session hosts, access, and required security settings. To match a standard (FedRAMP High, IL5, CMMC and so on), see [Compliance: start here](../plan/compliance/README.md#start-here).
6. Review the deployment, create it, and [validate the result](#5-validate-your-deployment).

**You do not need to deploy every standalone component first.** The full host-pool orchestrator can compose supporting shared services. Use standalone deployments when resources must preexist, be shared across consumers, or have independent ownership and lifecycle.

For the detailed parameter walkthrough, see [Host Pool Deployment](../solutions/host-pools/README.md).

### Path C — Build and customize

Use this path when you need to build your own image or add advanced options such as customer-managed keys or shared FSLogix storage. The result is the same AVD Host Pool as Path B.

| If you need... | Prepare this first |
| --- | --- |
| A new approved network | [Networking](../solutions/networking/README.md) |
| Centrally owned workspace, vaults, monitoring, or shared resources | [AVD Shared Services](../solutions/shared-services/README.md) |
| Custom Windows images | [Image Management](../solutions/image-management/README.md), then [Image Build](../solutions/image-build/README.md) |
| Customer-managed keys for Image Management or the FSLogix Storage add-on | An approved encryption Key Vault (often via Shared Services) **before** either one |
| Shared or standalone FSLogix storage | [FSLogix Storage add-on](../../deployments/add-ons/fslogixStorage/README.md) |
| Recurring host replacement for standard pooled hosts | [Session Host Replacer](../add-ons/session-host-replacer/README.md), after the host pool and image lifecycle are ready |

**Typical examples:**

- **Marketplace image, existing network:** Host Pool only.
- **Custom image:** Image Management → upload artifacts → Image Build → Host Pool.
- **Custom image with CMK:** Approved encryption vault → Image Management → upload artifacts → Image Build → Host Pool.
- **Shared workspace and profiles:** Shared Services → FSLogix Storage → Host Pool(s).

For a custom image, use the **AVD Image Management** form, then [upload artifacts](../solutions/image-management/reference-artifact-script.md) to its artifacts storage account. Deploy the **AVD Custom Image** form using the Image Management outputs and wait for the gallery image version to be available in the host region before selecting it in **AVD Host Pool**. Follow the [Image Build Guide](../solutions/image-build/README.md) for the required networking and identity inputs.

Use the [Design Guide](../plan/architecture.md), [Compliance: start here](../plan/compliance/README.md#start-here), and [Host Pool Management Decision Guide](../plan/host-pool-types.md) to confirm production choices.

## 5. Validate your deployment

A successful Azure deployment status is **not** the same as a working desktop. Check the end-to-end user experience.

- [ ] Azure reports the deployment succeeded; review any warnings or failed nested deployments.
- [ ] The expected host pool, application group, and workspace exist.
- [ ] Session hosts are registered and show an appropriate healthy/available state.
- [ ] The intended user group has access to the published desktop or application.
- [ ] A test user can discover the resource, connect, sign in, and launch a session using an approved client. For Commercial and Government, see [Connect with Windows App](https://learn.microsoft.com/en-us/windows-app/get-started-connect-devices-desktops-apps); for Secret or Top Secret, use the client and feed approved for that environment.
- [ ] If FSLogix is enabled, the profile attaches and persists as designed after sign-out and sign-in.
- [ ] Required networking, DNS, security, monitoring, and backup controls are validated for the chosen environment.

If a check fails, use [Troubleshooting](../troubleshoot/README.md). For an evaluation deployment, record what worked and what needs changing before moving to a full host pool.

## 6. Save your configuration and plan operations

After a successful full deployment:

1. Start with [Run FederalAVD after day 1](../operate/README.md) for the connected-cloud operating routine.
1. Download and retain the validated deployment parameters in your organization-owned [`customer/`](../../customer/README.md) area.
1. Record the image version, host pool management model, network and storage dependencies, and owners of recurring operations.
1. Review [Add-ons](../add-ons/README.md), [Monitoring and Alerts](../add-ons/avd-alerts/README.md), [Business Continuity](../plan/bcdr.md), and [Monthly Image Operations](../operate/monthly-image-release.md) only as they become relevant.
1. For custom images, establish a tested image build, pilot validation, rollout, and rollback process before production updates.

## Common first-deployment mistakes

- **Trying to deploy everything:** Start with the host pool if networking and image prerequisites already exist.
- **Using the PoC as a production baseline:** Use Path B or Path C for a production-ready host pool; Path A is disposable evaluation.
- **Missing data-plane roles:** Blob uploads and Key Vault key operations require their own permissions.
- **Wrong VM region or subnet:** Session-host VM location must align with the selected VNet location.
- **Assuming all clouds expose identical services:** Check [Cloud Limitations](../plan/limitations.md) and [Air-Gapped Clouds](../plan/air-gapped-clouds.md).

For specific errors and fixes, see [Troubleshooting](../troubleshoot/README.md).

---

**Next:** [Host Pool Deployment](../solutions/host-pools/README.md) · [Custom Image Build](../solutions/image-build/README.md) · [Complete Documentation](../README.md)
