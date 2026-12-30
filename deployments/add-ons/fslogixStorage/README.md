# FSLogix Storage Add-On

The FSLogix Storage add-on deploys Profile and Office Azure Files or Azure NetApp Files storage
independently of a FederalAVD host pool. It creates storage, optional private endpoints, temporary
configuration resources, identity assignments, customer-managed keys, diagnostics, and Azure Files
snapshot backup. It can be adopted by the standard or automated host-pool deployments.

The add-on provisions storage only. It does not create a host pool or session hosts. Existing
host-pool networking and storage resources are adopted without changing their public-access rules or
network ACLs.

The add-on uses the shared `deployments/shared/modules/orchestration/fslogix/fslogix.bicep` module.
The automated host-pool deployment composes the shared module directly; the standard host-pool
deployment also composes that module and consumes its backup outputs. Neither host-pool entry embeds
the standalone add-on template.

## Deploy

The add-on Template Spec is published by default through `New-TemplateSpecs.ps1` and
`CreateAddOns`. The `-AddOns` parameter narrows publication. It has no Blue Button entry.
Azure Government Secret and Top Secret deployments follow the
[air-gapped cloud guidance](../../../docs/plan/air-gapped-clouds.md).

Use the Template Spec portal form for the first deployment, or export the working parameter file
and reuse it with PowerShell or Azure CLI.

## Deployment

The portal form and Template Spec deployment behavior are described in the
[FSLogix Storage plan](../../../docs/add-ons/fslogix-storage/plan.md).

## Profile and Office storage accounts

Profile and Office Azure Files accounts are configured together through the storage and sharding
parameters. Azure NetApp Files volumes and Azure Files accounts use different ordering rules.
See [parameter reference](../../../docs/add-ons/fslogix-storage/reference.md).

## External Citrix or VDI hosts with Entra Kerberos and OSS

Hybrid-joined external Citrix or VDI hosts can use Microsoft Entra Kerberos and ordered group
sharding. This path requires OSS configuration on the external host and is not cloud-only OSS
support. See [identity options](../../../docs/add-ons/fslogix-storage/identity.md).

## Azure Files Snapshot Backup

Azure Files snapshot backup can reuse Shared Services or create a shared or dedicated vault.
Office container shares are excluded. See [backup operations](../../../docs/add-ons/fslogix-storage/backup.md).

## Documentation

- [Plan](../../../docs/add-ons/fslogix-storage/plan.md)
- [Deploy](../../../docs/add-ons/fslogix-storage/deploy.md)
- [Operate](../../../docs/add-ons/fslogix-storage/operate.md)
- [Monitor](../../../docs/add-ons/fslogix-storage/monitor.md)
- [Troubleshoot](../../../docs/add-ons/fslogix-storage/troubleshoot.md)
- [Identity and Kerberos](../../../docs/add-ons/fslogix-storage/identity.md)
- [Azure Files snapshot backup](../../../docs/add-ons/fslogix-storage/backup.md)
- [Reference](../../../docs/add-ons/fslogix-storage/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../../LICENSE).

**Next:** [FSLogix Storage overview](../../../docs/add-ons/fslogix-storage/plan.md).
