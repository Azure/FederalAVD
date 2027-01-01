[FederalAVD](../README.md) › Docs
**Overview**

# FederalAVD documentation

Find guidance for your task. If you are new to FederalAVD, start with the
[quick start](get-started/README.md), then choose the guides you need.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/docs-library-layout-dark.png">
  <img alt="Where FederalAVD docs live: the front door README, the docs library, and cover pages next to the code" src="images/docs-library-layout.png">
</picture>

## Get started

- [Quick start](get-started/README.md): choose a path, deploy, and validate.
- [Features](reference/features.md): review available capabilities.
- [Limitations](plan/limitations.md): check supported scenarios and cloud differences.

## Plan

- [Planning hub](plan/README.md): choose a management approach, architecture, and security options.
- [Host pool management](plan/host-pool-types.md): compare standard and automated host pools.
- [Compliance mappings](plan/compliance/README.md): review controls and configuration choices.
- [Business continuity](plan/bcdr.md): plan availability and recovery.
- [OneDrive and FSLogix](add-ons/fslogix-storage/plan.md#onedrive-fslogix-and-storage-sense): plan profile and storage settings.
- [Secure endpoint architecture](plan/secure-endpoint-architecture.md): understand the security model.

## Solutions

- [Solutions hub](solutions/README.md): follow the deployment order and find each solution.
- [Host pool deployment](solutions/host-pools/README.md): deploy a standard host pool.
- [Image build](solutions/image-build/README.md): build a custom session-host image.
- [Artifacts](solutions/image-management/artifacts.md): package and deploy software and configuration.
- [VM Applications](solutions/image-management/vm-applications.md): publish packages to a Compute Gallery.
- [Entra Kerberos, cloud-only](plan/entra-kerberos-cloud-only.md) and
  [hybrid](plan/entra-kerberos-hybrid.md): configure Azure Files identity.
- [VDI optimization](solutions/image-build/reference-vdi-optimization.md): review image settings and trade-offs.

## Add-ons

- [Add-on catalog](add-ons/README.md): choose operational add-ons.
- [Session Host Replacer](add-ons/session-host-replacer/README.md): understand controlled host replacement.
- [AVD Alerts](add-ons/avd-alerts/README.md): monitor host pools and infrastructure.
- [Storage Quota Manager](add-ons/storage-quota-manager/README.md): manage Azure Files share quotas.
- [Microsoft 365 routes](add-ons/m365-route-table-updater/README.md): plan route-table updates.

## Operate

- [Day-two operations](operate/README.md): plan routine operations.
- [Monthly image operations](operate/monthly-image-release.md): run the air-gapped image cycle.
- [Automation guide](operate/automation-pipelines.md): automate deployment and image refresh.
- [Update Image Artifacts](solutions/image-management/reference-artifact-script.md): download, package, and upload artifacts.
- [Shared-resource chargeback](plan/chargeback.md): attribute infrastructure costs.

## Troubleshoot

- [Troubleshooting](troubleshoot/README.md): investigate deployment and runtime problems.
- [Support](../SUPPORT.md): find help and report issues.

## Reference

- [Reference hub](reference/README.md): find parameters, naming, permissions, and other details.
- [Parameters](reference/parameters.md): look up deployment inputs and outputs.
- [Custom roles](reference/custom-roles.md): review operator permissions.
- [Air-gapped cloud guidance](plan/air-gapped-clouds.md): plan restricted-cloud deployments.
- [Naming convention](reference/naming-convention.md): review resource names and overrides.
- [Graph permissions](reference/graph-permissions.md): configure managed identity permissions.

Changing FederalAVD? See [For maintainers](contribute/README.md).

**Next:** [Get started with FederalAVD](get-started/README.md).
