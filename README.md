# FederalAVD

[![Validate Contributions](https://github.com/Azure/FederalAVD/actions/workflows/validate-contributions.yml/badge.svg?branch=main)](https://github.com/Azure/FederalAVD/actions/workflows/validate-contributions.yml)

![FederalAVD secure, mission-ready virtual desktops banner](docs/images/federalavd-banner.jpg)

**FederalAVD** is an open-source deployment and automation solution for Azure Virtual Desktop (AVD) in Azure Commercial and supported US Government clouds.

It deploys AVD with secure defaults and maps its settings to common federal and regulated-industry standards, so you start closer to an ATO.

**[Get Started](docs/get-started/README.md)** | **[Documentation](docs/README.md)** | **[Add-ons](docs/add-ons/README.md)**

## What you get

| Benefit | Details |
| --- | --- |
| **Deploy AVD fast** | Guided Azure portal forms for a PoC or a production host pool. |
| **Compliance head start** | Secure defaults, options for CMK/HSM, dedicated hosts, Confidential VMs and a DISA STIG image, plus control mappings for your SSP. |
| **Easy to run** | Use an image-managed lifecycle: update the image and replace hosts with the new version. |

[Explore features](docs/reference/features.md)

## Get Started

**New to FederalAVD? Choose the path that matches your goal.**

### 1. Try FederalAVD

Deploy a disposable evaluation environment with its own networking and a marketplace Windows image.

**[Deploy Your First PoC](docs/get-started/README.md#path-a--try-federalavd)**

### 2. Deploy a Host Pool

Deploy a production-ready host pool on your existing network with a marketplace or existing Compute Gallery image. Create or reuse Key Vault, FSLogix storage, monitoring, and backup inline as needed.

**[Deploy a Host Pool](docs/get-started/README.md#path-b--deploy-a-host-pool)**

### 3. Build and Customize

Build a custom image or deploy advanced prerequisites first, then deploy the same production-ready host pool as Path B.

**[Build and Customize](docs/get-started/README.md#path-c--build-and-customize)** | **[Architecture & Design](docs/plan/architecture.md)** | **[Security & Compliance](docs/plan/compliance/README.md)**

## Built for compliance

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/compliance-built-in-dark.png">
  <img alt="Compliance built in: secure defaults on by default, compliance options to turn on when required, and the controls you still own." src="docs/images/compliance-built-in.png">
</picture>

The **AVD Host Pool** Portal form starts from the most secure baseline. These protections are on in both the form and the template; verify image and regional support.

| Protection | Parameter | Default |
| --- | --- | --- |
| Trusted Launch | `securityType` | `TrustedLaunch` |
| Secure Boot | `secureBootEnabled` | `true` |
| Virtual TPM | `vTpmEnabled` | `true` |
| Encryption at host | `encryptionAtHost` | `true` |
| AVD Insights monitoring | `enableMonitoring` | `true` |
| Private endpoints for new PaaS resources | `deployPrivateEndpoints` | `true` |
| Public network access (Storage, Key Vault, Backup) | `storagePublicNetworkAccess`, `keyVaultPublicNetworkAccess`, `backupPublicNetworkAccess` | `Disabled` |
| AVD Private Link routes | `avdPrivateLinkPrivateRoutes` | `FeedAndHostPool` (new workspace) |
| Boot integrity monitoring | `integrityMonitoring` | `true` |
| Key Vault purge protection | `keyVaultEnablePurgeProtection` | `true` |

**Start with the Portal form.** It also defaults to HSM-backed double encryption for disks and turns on backup, and it collects the inputs those settings need. Direct Bicep deployments use minimal defaults so fewer parameters are required. To keep the secure baseline in code, select **Download template and parameters** after a Portal deployment and reuse that file.

The workspace feed stays publicly reachable by default (`workspaceFeedPublicNetworkAccess: Enabled`); set it to `Disabled` when your boundary requires it.

Pick your standard in [Compliance: start here](docs/plan/compliance/README.md#start-here). Deploying FederalAVD does not by itself make a system compliant; your configuration, evidence and authorizing official decide that.

## How FederalAVD Works

FederalAVD uses **Azure Resource Manager, Bicep, PowerShell, and Azure Template Specs** to deploy and configure infrastructure.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/image-managed-lifecycle-dark.png">
  <img alt="Image-managed lifecycle: package artifacts, build the image, publish a Compute Gallery image version, replace session hosts, and run every host from the same image." src="docs/images/image-managed-lifecycle.png">
</picture>

For first-time deployments, publish Template Specs and use their guided Azure portal forms.

---

## Host Pool Management Options

Standard host pools support pooled and personal desktops; automated host pools use AVD-managed pooled hosts and preview capabilities in Azure Commercial. If unsure, choose a standard host pool.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/host-pool-decision-dark.png">
  <img alt="Which host pool do I deploy? Government, Secret, Top Secret, or personal desktops: Standard. Otherwise choose Automated only if you want AVD to manage VMs and accept a preview API; if unsure, choose Standard." src="docs/images/host-pool-decision.png">
</picture>

[Compare Host Pool Management Options](docs/plan/host-pool-types.md)

---

## After day 1

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/day2-operations-dark.png">
  <img alt="Day 2 operations at a glance" src="docs/images/day2-operations.png">
</picture>

Start with [Run FederalAVD after day 1](docs/operate/README.md) for the connected-cloud operating routine.

---

## Azure Cloud Support

FederalAVD is designed to support deployments across:

- **Azure Commercial**
- **Azure Government**
- **Azure Government Secret**
- **Azure Government Top Secret**

Core deployment capabilities support these environments, subject to regional availability and service dependencies.

Some capabilities have additional restrictions. For example, automated host pools currently require Azure Commercial and a preview API.

Disconnected environments may require approved artifact-transfer procedures and locally published Template Specs.

[Air-Gapped Cloud Guide](docs/plan/air-gapped-clouds.md) | [Known Limitations](docs/plan/limitations.md)

---

## Documentation

| I Want To... | Start Here |
| :-- | :-- |
| Deploy my first environment | [Quick Start](docs/get-started/README.md) |
| Understand the architecture | [Architecture & Design](docs/plan/architecture.md) |
| Deploy a host pool | [Host Pool Deployment](docs/solutions/host-pools/README.md) |
| Configure security and compliance | [Compliance](docs/plan/compliance/README.md) |
| Troubleshoot deployment issues | [Troubleshooting](docs/troubleshoot/README.md) |
| Build custom Windows images | [Image Build](docs/solutions/image-build/README.md) |

**[Browse All Documentation](docs/README.md)**

---

## Need Help?

FederalAVD includes repository context for GitHub Copilot.

Open the repository in a Copilot-enabled development environment and ask:

- "How do I get started with FederalAVD?"
- "What do I need to deploy an AVD host pool?"
- "How do I create a custom Windows image?"
- "Which deployment components can reuse my existing infrastructure?"

See [Support](SUPPORT.md) for help. For bugs and feature requests, search existing [GitHub Issues](https://github.com/Azure/FederalAVD/issues) before opening a new issue.

---

## Project Information

FederalAVD is a Microsoft CSA-developed, open-source project distributed under the [MIT License](LICENSE). See also [Third-Party Notices](THIRD-PARTY-NOTICES.md).

The solution uses supported Azure services, but its custom automation is maintained through this GitHub project and is not a separately supported Microsoft product.
