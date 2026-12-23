# FederalAVD

![FederalAVD secure, mission-ready virtual desktops banner](docs/images/federalavd-banner.jpg)

## Deploy, customize, secure, and operate Azure Virtual Desktop.

**FederalAVD** is an open-source deployment and automation solution for Azure Virtual Desktop (AVD), designed for Azure Commercial and supported US Government clouds.

Developed by Microsoft Cloud Solution Architects, FederalAVD simplifies deploying AVD infrastructure, creating custom Windows images, implementing security controls, and automating ongoing operations.

Whether you're evaluating AVD or building an enterprise environment, FederalAVD provides repeatable, configurable deployments that reduce manual effort and help standardize your implementation.

**[Get Started](docs/quick-start.md)** | **[Explore Features](docs/features.md)** | **[Documentation](docs/README.md)**

---

## Why FederalAVD?

Deploying AVD involves more than creating virtual machines. Networking, identity, images, profile storage, security, and ongoing maintenance must work together.

FederalAVD helps you:

- **Deploy consistently** using reusable Azure infrastructure templates.
- **Start small or scale up** from a disposable proof of concept to enterprise deployments.
- **Customize Windows images** with applications, updates, security configuration, and optimizations.
- **Implement security controls** including private networking, encryption, and managed identities.
- **Simplify operations** with automated session host replacement, monitoring, and maintenance.
- **Support sovereign clouds** with deployment methods designed for restricted environments.

FederalAVD combines supported Azure services with open-source deployment and operational automation maintained through this repository.

---

## What Can You Build?

FederalAVD provides modular capabilities. Use what you need without deploying unnecessary components.

| Capability | What It Does |
| :-- | :-- |
| **AVD Deployment** | Deploy pooled or personal host pools, session hosts, and workspaces. |
| **Networking** | Create VNets, subnets, routing, and private connectivity. |
| **Image Management** | Build and publish customized Windows images to Azure Compute Gallery. |
| **Applications** | Install software and apply configuration during image builds or deployment. |
| **FSLogix** | Deploy Azure Files profile storage and supported resiliency options. |
| **Security** | Configure encryption, private endpoints, and identity integration. |
| **Operations** | Automate monitoring, image maintenance, and session host replacement. |

[Explore All Capabilities](docs/features.md)

---

## Get Started

**New to FederalAVD? Choose the path that matches your goal.**

### 1. Try FederalAVD

**Best for:** First-time users exploring the solution.

Deploy a disposable AVD proof of concept with its own networking and a marketplace Windows image.

- Experience the deployment process.
- Explore the resulting AVD environment.
- Validate the deployment and remove it when finished.

This simplified deployment is intended for evaluation, not production.

**[Deploy Your First PoC](docs/quick-start.md#path-a--try-federalavd)**

### 2. Deploy a Host Pool

**Best for:** Teams deploying a production-ready AVD host pool with a marketplace image or an existing Compute Gallery image.

Use your existing network. The host-pool deployment can create or reuse Key Vault, FSLogix storage, monitoring, and backup inline.

- Select a marketplace image or an existing Compute Gallery image.
- Create or reuse supporting resources inline as your design requires.
- Configure host-pool security, access, profile storage, monitoring, and backup.
- Use this path for production; add separately deployed prerequisites when needed.

**[Deploy a Host Pool](docs/quick-start.md#path-b--deploy-a-host-pool)**

### 3. Build and Customize

**Best for:** Teams that need custom images or advanced prerequisites beyond the inline host-pool options.

The result is the same production-ready AVD Host Pool as Path B, with selected prerequisites built first.

- Build custom images with Image Management and Image Build.
- Add customer-managed keys, shared or standalone FSLogix storage, or a new network.
- Add Session Host Replacer or other selected operational capabilities.

**[Build and Customize](docs/quick-start.md#path-c--build-and-customize)** | **[Architecture & Design](docs/design.md)** | **[Security & Compliance](docs/compliance.md)**

---

## How FederalAVD Works

FederalAVD uses **Azure Resource Manager, Bicep, PowerShell, and Azure Template Specs** to deploy and configure infrastructure.

![Image-managed lifecycle: package artifacts, build the image, publish a Compute Gallery image version, replace session hosts, and run every host from the same image.](docs/images/image-managed-lifecycle.png)

For most first-time deployments, the recommended approach is to publish Template Specs and use their guided Azure portal forms.

### Typical Deployment Process

1. **Prepare** — Identify your subscription, region, networking, identity, and permissions.
2. **Choose** — Select the disposable Path A PoC or a production-ready host pool through Path B or Path C.
3. **Configure** — Use the Azure portal form to select infrastructure and security options.
4. **Deploy** — Azure provisions the selected resources.
5. **Validate** — Verify the environment and add operational capabilities as needed.

**Already have networking and a suitable image?** Deploy a production-ready host pool directly through Path B.

**Need a custom image or advanced prerequisites?** Follow Path C to build or deploy them first, then use the same AVD Host Pool deployment as Path B.

[View the Deployment Guide](docs/quick-start.md)

---

## Host Pool Management Options

FederalAVD supports two distinct approaches.

| | Standard Host Pool | Automated Host Pool |
| --- | :-- | :-- |
| **Host types** | Pooled and personal | Pooled only |
| **VM lifecycle** | Directly managed | Managed by AVD |
| **Image updates** | Customer workflow or Session Host Replacer | Native Session Host Update |
| **Cloud support** | Commercial and supported Government clouds | Commercial only |
| **Considerations** | Greater VM lifecycle control | Requires preview AVD capabilities |

Automated host pools use a different AVD management model, not simply additional automation.

[Compare Host Pool Management Options](docs/host-pool-management.md)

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

[Air-Gapped Cloud Guide](docs/air-gapped-clouds.md) | [Known Limitations](docs/limitations.md)

---

## Documentation

| I Want To... | Start Here |
| :-- | :-- |
| Deploy my first environment | [Quick Start](docs/quick-start.md) |
| Understand the architecture | [Architecture & Design](docs/design.md) |
| Deploy a host pool | [Host Pool Deployment](docs/hostpool-deployment.md) |
| Build custom Windows images | [Image Build](docs/image-build.md) |
| Manage applications and artifacts | [Artifacts Guide](docs/artifacts-guide.md) |
| Automate ongoing operations | [Add-Ons](docs/add-ons.md) |
| Configure security and compliance | [Compliance](docs/compliance.md) |
| Troubleshoot deployment issues | [Troubleshooting](docs/troubleshooting.md) |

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

FederalAVD is a Microsoft CSA-developed, open-source project distributed under the [MIT License](LICENSE).

The solution uses supported Azure services, but its custom automation is maintained through this GitHub project and is not a separately supported Microsoft product.

Deploying FederalAVD does not automatically establish regulatory compliance. Organizations must validate configurations against their applicable requirements.