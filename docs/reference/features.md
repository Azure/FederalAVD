[FederalAVD](../../README.md) › [Docs](../README.md) › [Reference](README.md) › Features
[Reference overview](README.md) · **Features** · [Parameters](parameters.md)

# Features

Use this index to find FederalAVD capabilities and their deployment choices. Select a guide for
prerequisites, defaults, operational steps, and cloud-specific limitations.

## Identity & access

- [Identity solutions](../plan/identity.md): choose session-host join and profile authentication.
- [Multi-subscription deployments](../plan/multi-subscription.md): separate resources across subscriptions.
- [Secure endpoint architecture](../plan/secure-endpoint-architecture.md): combine identity, network, image, policy, and monitoring controls; see Microsoft's [Zero Trust guidance](https://learn.microsoft.com/security/zero-trust/azure-infrastructure-avd).

## Profiles & storage

- [FSLogix architecture](../plan/fslogix-architecture.md): select profile storage, containers, and sharding.
- [FSLogix Storage](../add-ons/fslogix-storage/README.md): deploy Azure Files or Azure NetApp Files storage independently.
- [Storage naming](naming-convention.md): review naming conventions and storage account names.

## Host pools & images

- [Host-pool management](../plan/host-pool-types.md): compare standard and automated session-host management.
- [GPU drivers](../solutions/host-pools/reference.md#gpu-drivers-and-vm-security): deploy supported driver extensions for recognized VM sizes; see [GPU acceleration](https://learn.microsoft.com/azure/virtual-desktop/configure-vm-gpu).
- [VM Applications](../solutions/image-management/reference.md#vm-applications): publish and assign independently versioned artifact packages.
- [Start VM on Connect](../solutions/host-pools/reference.md#gpu-drivers-and-vm-security): enable on-demand host start; see [Microsoft Learn](https://learn.microsoft.com/azure/virtual-desktop/start-virtual-machine-connect).
- [Trusted Launch](../solutions/host-pools/reference.md#gpu-drivers-and-vm-security): configure secure boot and vTPM; see [Microsoft Learn](https://learn.microsoft.com/azure/virtual-machines/trusted-launch).
- [Confidential VMs](../solutions/host-pools/reference.md#gpu-drivers-and-vm-security): select supported confidential VM images and sizes; see [Microsoft Learn](https://learn.microsoft.com/azure/confidential-computing/confidential-vm-overview).

## Resiliency

- [Business continuity](../plan/bcdr.md): plan availability, profile recovery, and backups.
- [Resiliency configuration](../plan/resiliency-configuration.md): review zone, storage, and multi-region parameter examples.
- [Backups](../plan/bcdr.md): plan pooled profile-share and personal VM protection.

## Security & compliance

FederalAVD combines configurable identity, network, encryption, monitoring, and lifecycle
controls in a Zero Trust design. Customers select and validate the controls and operating
procedures appropriate to their environment.

- [Customer-managed keys](../plan/security-keys.md): select encryption key management per service.
- [DoD IL4 and IL5](../plan/compliance/dod-srg.md): review isolation and authorization considerations.
- [Compliance mappings](../plan/compliance/README.md): review control evidence and customer responsibilities.

## Operations & add-ons

- [Monitoring](../solutions/shared-services/monitor.md): provision or reuse AVD Insights and diagnostic resources.
- [Autoscale](../solutions/host-pools/plan.md): plan scaling and session-host capacity.
- [Storage Quota Manager](../add-ons/storage-quota-manager/plan.md): increase or decrease supported provisioned v1, provisioned v2, and pay-as-you-go Azure Files share quotas.
- [Session Host Replacer](../add-ons/session-host-replacer/README.md): replace eligible standard-pool session hosts with newer images.
- [Run Commands on VMs](../add-ons/run-commands-on-vms/README.md): run selected scripts on VMs.
- [Update Storage Account Key on Session Hosts](../add-ons/update-storage-account-key-on-session-hosts/README.md): distribute an existing key to selected session hosts.

**Next:** [Parameter reference](parameters.md).
