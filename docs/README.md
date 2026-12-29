[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

# FederalAVD Documentation

Find the right guide by what you are trying to do. **New to FederalAVD? Start with the three steps below**, then return here only when you need more depth.

---

## Start here

| Step | Read | Why |
| :-: | :-- | :-- |
| **1** | [Quick Start](quick-start.md) | Choose a path, publish the guided forms, deploy, and validate. |
| **2** | [Choose a Host Pool Management Approach](hostpool-management.md) | Decide between standard and automated host pools before your first full deployment. |
| **3** | [Solution Limitations](limitations.md) | Check known constraints and cloud differences before you design. |
| **4** | [Compliance: start here](compliance.md#start-here) | Pick the settings that match your standard. |

**Just want to see it work?** [Path A — Try FederalAVD](quick-start.md#path-a--try-federalavd) deploys a disposable proof of concept.

**Something failed?** See [Common first-deployment mistakes](quick-start.md#common-first-deployment-mistakes) and [Troubleshooting](troubleshooting.md).

---

## Find a guide by goal

| I want to... | Go to |
| :-- | :-- |
| Understand what FederalAVD can do | [Features](features.md) · [Design](design.md) |
| Deploy my first environment | [Quick Start](quick-start.md) |
| Deploy a host pool with a marketplace or existing image | [Deploy a Host Pool](quick-start.md#path-b--deploy-a-host-pool) · [Host Pool Deployment](hostpool-deployment.md) |
| Build custom images or add advanced options | [Build and Customize](quick-start.md#path-c--build-and-customize) · [Design](design.md) · [BCDR](bcdr.md) |
| Build a custom Windows image | [Image Build](image-build.md) · [Artifacts](artifacts-guide.md) |
| Add applications to images or hosts | [Artifacts](artifacts-guide.md) · [VM Applications](vm-applications.md) |
| Meet security and compliance requirements | [Compliance: start here](compliance.md#start-here) · [Full control mapping](compliance.md) · [Secure Endpoint Architecture](secure-endpoint-architecture.md) |
| Deploy in Azure Secret or Top Secret | [Air-Gapped Cloud Considerations](air-gapped-clouds.md) |
| Automate ongoing operations | [Add-Ons](add-ons.md) · [Session Host Replacer](session-host-replacer.md) |
| Look up a parameter | [Parameters Reference](parameters.md) |

---

## Plan

| Guide | Use it to... |
| :-- | :-- |
| [Features](features.md) | See capabilities, encryption options, multi-subscription support, and Zero Trust alignment. |
| [Design](design.md) | Understand resource organization, resource group layout, and CAF alignment. |
| [Choose a Host Pool Management Approach](hostpool-management.md) | Compare standard and automated host pools: lifecycle ownership, cloud support, scaling, and image updates. |
| [Secure Endpoint Architecture](secure-endpoint-architecture.md) | Understand the security and lifecycle operating model behind the solution. |
| [Solution Limitations](limitations.md) | Review unsupported scenarios, feature gaps, and workarounds. |
| [Naming Convention](naming-convention.md) | Customize how deployed resources are named. |

## Deploy

| Guide | Use it to... |
| :-- | :-- |
| [Quick Start](quick-start.md) | Complete a first deployment using guided Azure portal forms. |
| [Host Pool Deployment](hostpool-deployment.md) | Walk through standard host pool parameters, post-deployment tasks, and scaling. |
| [Automated Host Pool Deployment](../deployments/automatedHostPools/README.md) | Deploy pooled host pools where AVD manages session hosts (Azure Commercial only, preview). |
| [End-to-End Automation](automation-guide.md) | Automate deployments and image refreshes with CI/CD pipelines. |

## Build images and applications

| Guide | Use it to... |
| :-- | :-- |
| [Custom Image Build](image-build.md) | Build session host images with FederalAVD's Run Command–based builder (no Azure Image Builder required). |
| [VDI Optimization](vdi-optimization.md) | Review image optimization profiles, settings, trade-offs, and verification steps. |
| [Artifacts and Image Management](artifacts-guide.md) | Package, upload, and run software and configuration artifacts. |
| [Update-ImageArtifacts.ps1](update-image-artifacts.md) | Download, package, and upload artifacts to the artifacts storage account. |
| [OneDrive, FSLogix, and Storage Sense](onedrive-fslogix.md) | Configure OneDrive Known Folder Move, Files On-Demand, FSLogix profile containers, and Storage Sense. |
| [VM Applications](vm-applications.md) | Publish artifact packages as Azure Compute Gallery VM Applications. |

## Secure and configure identity

| Guide | Use it to... |
| :-- | :-- |
| [Compliance Control Mapping](compliance.md) | Map configurations to NIST 800-53, FedRAMP High, DoD SRG, CMMC, and other frameworks. |
| [Custom RBAC Roles](custom-roles.md) | Grant least-privilege permissions to deployment operators. |
| [Grant Graph API Permissions](grant-graph-perms.md) | Grant Microsoft Graph permissions to automation managed identities. |
| [Entra Kerberos (Cloud-Only)](entra-kerberos-cloud-only.md) | Configure FSLogix Azure Files authentication for cloud-only identities. |
| [Entra Kerberos (Hybrid)](entra-kerberos-hybrid.md) | Configure FSLogix Azure Files authentication for hybrid identities. |

## Operate

| Guide | Use it to... |
| :-- | :-- |
| [Day 2 Operations](operations.md) | **Start here for operations.** |
| [Add-Ons Overview](add-ons.md) | Choose operational add-ons for specific tasks. |
| [Session Host Replacer](session-host-replacer.md) | Drain and replace standard pooled hosts when a new image version is published. |
| [AVD Alerts](avd-alerts.md) | Deploy Azure Monitor alerts for capacity, host health, FSLogix, and storage. |
| [Storage Quota Manager](storage-quota-manager.md) | Adjust Azure Files share quotas automatically. |
| [Keep Microsoft 365 off the forced tunnel](m365-route-table-updater.md) | Choose where to attach the route table and keep Microsoft 365 routes current. |
| [BCDR](bcdr.md) | Plan availability zones, replication, backup, and recovery. |
| [Chargeback for Shared Resources](chargeback-shared-resources.md) | Attribute shared infrastructure costs using deployment tags. |

## Azure Government Secret and Top Secret

| Guide | Use it to... |
| :-- | :-- |
| [Air-Gapped Cloud Considerations](air-gapped-clouds.md) | Follow the first-deployment checklist, artifact transfer process, and private DNS guidance. **Start here.** |
| [Monthly Image Operations](monthly-image-operations.md) | Run the monthly transfer, build, pilot, and rollout process. |

## Reference

| Guide | Use it to... |
| :-- | :-- |
| [Parameters Reference](parameters.md) | Look up parameters for every deployment template. |
| [Naming Convention](naming-convention.md) | See the full `namingConvention` schema and examples. |
| [Troubleshooting](troubleshooting.md) | Fix common deployment, image build, and FSLogix errors. |

---

**Need help?** See [Support](../SUPPORT.md), or search [GitHub Issues](https://github.com/Azure/FederalAVD/issues) before opening a new issue.
