[Home](../README.md) | [Documentation](README.md) | [Host Pool Deployment](hostpool-deployment.md) | [Troubleshooting](troubleshooting.md)

# Get started with FederalAVD

Deploy your first Azure Virtual Desktop (AVD) environment without having to understand every FederalAVD component first. **Choose your goal, prepare the essentials, deploy, and validate.**

![Three FederalAVD deployment paths: evaluation, existing infrastructure, and production](images/quick-start-paths.png)

*Choose the smallest deployment that meets your goal. The paths below are alternatives, not mandatory sequential stages.*

## 1. Choose your path

| Your goal | Recommended starting point | What to expect |
| --- | --- | --- |
| **Try FederalAVD** | **AVD Standard PoC** | Disposable evaluation environment with its own network and a marketplace image. |
| **Deploy into existing infrastructure** | **AVD Host Pool** | Use your approved network and image; create or reuse supporting services as appropriate. |
| **Build for production** | **AVD Host Pool**, plus only the prerequisites your design requires | Shared services, custom images, CMK, storage resilience, and operational automation when needed. |

**Using AVD-managed pooled session hosts in Azure Commercial?** Consider the separate **AVD Automated Host Pool** option. It uses preview AVD capabilities and a different VM lifecycle model. Read [Choose a Host Pool Management Approach](host-pool-management.md) before deciding. For Government, Secret, and Top Secret, use the standard-management path where supported.

> **Evaluation is not production.** The Standard PoC uses simplified settings and is intended to be removed after testing. It may be blocked by policy in regulated subscriptions. Do not weaken production policies just to run it.

<a id="prerequisites"></a><a id="required-deployer-roles-by-deployment"></a><a id="security-group"></a><a id="domain-services"></a>

## 2. Check prerequisites

Before deploying, confirm:

- [ ] You have access to the intended Azure subscription and region.
- [ ] Your deployment identity has **Owner**, or **Contributor + User Access Administrator**, or approved equivalent permissions at the scopes where resources and role assignments will be created, including subscription scope for deployments that create resource groups.
- [ ] You have an appropriate Microsoft Entra security group containing your test users and the [licenses required for AVD](https://learn.microsoft.com/en-us/azure/virtual-desktop/licensing).
- [ ] Required resource providers, including `Microsoft.DesktopVirtualization`, are registered; the VM image, VM quotas, and AVD service dependencies are available in your target cloud and region.
- [ ] For a full host pool, you have an approved VNet and session-host subnet, or will deploy [Networking](../deployments/networking/README.md) first.
- [ ] Your identity, DNS, and network design permits the required AVD, management, and profile-storage connectivity.
- [ ] You have PowerShell and the **Az.Accounts** and **Az.Resources** modules on the publishing workstation. See [Install Azure PowerShell](https://learn.microsoft.com/en-us/powershell/azure/install-azure-powershell).

For Azure Secret or Top Secret, start with [Air-Gapped Cloud Considerations](air-gapped-clouds.md) to prepare approved files, endpoints, and deployment tooling.

<a id="bicep-installation"></a>Publishing the tracked ARM templates does not require Bicep. For Bicep authoring or compilation, see [Install Bicep tools](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/install).

**Additional permissions for optional features:** Uploading image artifacts can require **Storage Blob Data Contributor**; customer-managed keys can require **Key Vault Crypto Officer**. Azure control-plane roles alone do not grant these data-plane permissions. See [Troubleshooting](troubleshooting.md).

<a id="recommended-first-deployment-workflow"></a>

## 3. Prepare the repository and publish deployment forms

FederalAVD's recommended first-deployment experience uses **Azure Template Specs** with guided Azure portal forms. This helps you select valid inputs without hand-authoring a large parameter file.

1. Clone or download [Azure/FederalAVD](https://github.com/Azure/FederalAVD) and open a PowerShell session at the repository root.
2. Sign in to the intended cloud and subscription. Use `AzureCloud` for Commercial or `AzureUSGovernment` for Government; for Secret or Top Secret, first follow the [cloud-specific connection instructions](air-gapped-clouds.md#configure-and-connect-with-azure-powershell).

	```powershell
	Connect-AzAccount -Environment '<environment-name>'
	Set-AzContext -Subscription '<subscription-id>'
	Get-AzContext | Select-Object Account, Subscription, Environment
	```

	If you downloaded a trusted ZIP, unblock its files from the repository root:

	```powershell
	Get-ChildItem -Recurse | Unblock-File
	```

3. Choose an available region in that cloud and publish the specs needed for your path. From the repository root, preview with `-WhatIf`, then run the same command without it. Publishing creates or reuses the operations resource group and publishes forms; it does not deploy workloads.

	For the PoC only:

	```powershell
	.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createHostPoolPoc $true -createHostPool $false -createCustomImage $false -CreateAddOns $false -WhatIf
	.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createHostPoolPoc $true -createHostPool $false -createCustomImage $false -CreateAddOns $false
	```

	For a standard host pool only:

	```powershell
	.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createHostPool $true -createCustomImage $false -CreateAddOns $false -WhatIf
	.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createHostPool $true -createCustomImage $false -CreateAddOns $false
	```

	For production prerequisites, add `-createNetwork $true`, `-createSharedServices $true`, `-createImageManagement $true`, and `-createCustomImage $true` as needed. For the FSLogix Storage add-on, replace `-CreateAddOns $false` with `-AddOns 'fslogix-storage'`. To publish the Commercial-only automated host pool, add `-createAutomatedHostPool $true`. See the [publisher](../tools/New-TemplateSpecs.ps1) for other options.

4. In the target subscription, open **Template Specs**, select the published resource and version, and choose **Deploy**. The labels **AVD Standard PoC**, **AVD Host Pool**, and **AVD Automated Host Pool** are display names. With default naming, their resource names are `ts-avd-hostpool-poc-<location>`, `ts-avd-hostpool-<location>`, and `ts-avd-automated-hostpool-<location>`; the location is normally an abbreviation. The publisher reports the actual names. Custom naming can change them.

**Why publish first?** The guided portal form exposes relevant choices and conditional settings. After submitting a deployment, select **Download template and parameters** and retain the parameters for repeatable future deployments. Store your organization-owned parameters under [`customer/parameters/`](../customer/README.md), not in tracked example folders. For Image Build, remove the generated `timeStamp` parameter before reuse.

The publisher defaults to the Host Pool, Custom Image, and all add-ons, not the PoC or other prerequisites. Publishing again normally creates a new major version. Use `Get-Help .\tools\New-TemplateSpecs.ps1 -Full` for the current options.

## 4. Deploy your chosen path

<a id="step-4-deploy-host-pool"></a><a id="poc-fast-path"></a>

### Path A — Try FederalAVD

Use **AVD Standard PoC** when you want a disposable demonstration, not a pilot or production environment.

1. Confirm the target subscription permits the evaluation resources and that the selected region has a `MicrosoftWindowsDesktop` / `office-365` SKU starting with `win11`, containing `avd` and `m365`, and excluding `entn` and `ltsc`. The form selects the first match in reverse name order; the Bicep default is `win11-25h2-avd-m365`.
2. Open the published **AVD Standard PoC** Template Spec form.
3. Complete the required inputs, including region, local administrator credentials, and the Entra security group containing your test users. The hosts are Entra joined; users sign in with their own accounts, not the local administrator credentials.
4. If FSLogix is enabled, set Storage public network access to **Enabled with restrictions**. The PoC creates and allows a Storage service endpoint on its host subnet; its default **Disabled** blocks ordinary host access because no private endpoint is created. Alternatively, disable FSLogix for a one-host connectivity test.
5. Have a tenant administrator configure [Microsoft Entra single sign-on](https://learn.microsoft.com/en-us/azure/virtual-desktop/configure-single-sign-on) for Windows Cloud Login and review Conditional Access.
6. Select **Review + create**, validate the settings, and select **Create**.
7. When deployment completes, follow [Validate your deployment](#5-validate-your-deployment).
8. **Delete the consolidated PoC resource group** after testing, clean up related directory or device records, and verify cleanup. Keep or separately remove the Template Spec publishing resource group.

The PoC creates its own evaluation network. Its default FSLogix option deploys two session hosts; the NAT Gateway also incurs charges. It is not a shortcut around enterprise security and operational requirements.

### Path B — Deploy into existing infrastructure

Use **AVD Host Pool** when your organization already has an approved landing zone and a suitable marketplace or Compute Gallery image.

1. Confirm the session-host subnet, connectivity, identity, and region.
2. Open the published **AVD Host Pool** Template Spec form.
3. Select your existing networking and image resources.
4. Choose whether the deployment should create or reuse supported workspace, FSLogix storage, Key Vault, monitoring, and backup resources.
5. Configure host pool type, session hosts, access, and required security settings.
6. Review the deployment, create it, and [validate the result](#5-validate-your-deployment).

**You do not need to deploy every standalone component first.** The full host-pool orchestrator can compose supporting shared services. Use standalone deployments when resources must preexist, be shared across consumers, or have independent ownership and lifecycle.

For the detailed parameter walkthrough, see [Host Pool Deployment](hostpool-deployment.md).

### Path C — Build a production environment

Plan a **full host pool deployment**, and first deploy any independent prerequisites your design requires.

| If you need... | Prepare this first |
| --- | --- |
| <a id="step-0-deploy-networking-infrastructure-greenfield"></a>A new approved network | [Networking](../deployments/networking/README.md) |
| <a id="step-1-deploy-avd-shared-services"></a>Centrally owned workspace, vaults, monitoring, or shared resources | [AVD Shared Services](../deployments/sharedServices/README.md) |
| <a id="step-2-deploy-image-management-resources"></a>Custom Windows images | [Image Management](../deployments/imageManagement/README.md), then [Image Build](image-build.md) |
| CMK-protected image-management resources | An approved encryption Key Vault (often via Shared Services) **before** Image Management |
| Shared or secondary-region FSLogix storage | [FSLogix Storage add-on](../deployments/add-ons/fslogixStorage/README.md) |
| Recurring host replacement for standard pooled hosts | [Session Host Replacer](session-host-replacer.md), after the host pool and image lifecycle are ready |

**Typical examples:**

- **Marketplace image, existing network:** Host Pool only.
- **Custom image:** Image Management → upload artifacts → Image Build → Host Pool.
- **Custom image with CMK:** Approved encryption vault → Image Management → upload artifacts → Image Build → Host Pool.
- **Shared workspace and profiles:** Shared Services → FSLogix Storage → Host Pool(s).

For a custom image, use the **AVD Image Management** form, then [upload artifacts](update-image-artifacts.md) to its artifacts storage account. Deploy the **AVD Custom Image** form using the Image Management outputs and wait for the gallery image version to be available in the host region before selecting it in **AVD Host Pool**. Follow the [Image Build Guide](image-build.md) for the required networking and identity inputs.

Use the [Design Guide](design.md), [Compliance Guidance](compliance.md), and [Host Pool Management Decision Guide](host-pool-management.md) to confirm production choices. Compliance depends on the actual configuration and authorization process, not on deployment of the template alone.

## 5. Validate your deployment

A successful Azure deployment status is **not** the same as a working desktop. Check the end-to-end user experience.

- [ ] Azure reports the deployment succeeded; review any warnings or failed nested deployments.
- [ ] The expected host pool, application group, and workspace exist.
- [ ] Session hosts are registered and show an appropriate healthy/available state.
- [ ] The intended user group has access to the published desktop or application.
- [ ] A test user can discover the resource, connect, sign in, and launch a session using an approved client. For Commercial and Government, see [Connect with Windows App](https://learn.microsoft.com/en-us/windows-app/get-started-connect-devices-desktops-apps); for Secret or Top Secret, use the client and feed approved for that environment.
- [ ] If FSLogix is enabled, the profile attaches and persists as designed after sign-out and sign-in.
- [ ] Required networking, DNS, security, monitoring, and backup controls are validated for the chosen environment.

If a check fails, use [Troubleshooting](troubleshooting.md). For an evaluation deployment, record what worked and what needs changing before moving to a full host pool.

## 6. Save your configuration and plan operations

After a successful full deployment:

1. Download and retain the validated deployment parameters in your organization-owned [`customer/`](../customer/README.md) area.
2. Record the image version, host pool management model, network and storage dependencies, and owners of recurring operations.
3. Review [Add-ons](add-ons.md), [Monitoring and Alerts](avd-alerts.md), [Business Continuity](bcdr.md), and [Monthly Image Operations](monthly-image-operations.md) only as they become relevant.
4. For custom images, establish a tested image build, pilot validation, rollout, and rollback process before production updates.

## Common first-deployment mistakes

- **Trying to deploy everything:** Start with the host pool if networking and image prerequisites already exist.
- **Using the PoC as a production baseline:** Use the full host pool form for pilot and production settings.
- **Missing data-plane roles:** Blob uploads and Key Vault key operations require their own permissions.
- **Wrong VM region or subnet:** Session-host VM location must align with the selected VNet location.
- **Assuming all clouds expose identical services:** Check [Cloud Limitations](limitations.md) and [Air-Gapped Clouds](air-gapped-clouds.md).

For specific errors and fixes, see [Troubleshooting](troubleshooting.md).

---

**Next:** [Host Pool Deployment](hostpool-deployment.md) · [Custom Image Build](image-build.md) · [Complete Documentation](README.md)

### Image attribution

Visual in this file was generated with Microsoft Copilot.
