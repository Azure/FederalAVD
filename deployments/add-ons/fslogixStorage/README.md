# FSLogix Storage Add-On

The FSLogix Storage add-on deploys reusable Profile and Office Azure Files or Azure NetApp Files
storage independently of a FederalAVD host pool. It configures storage, optional private networking,
identity, customer-managed keys, diagnostics, and Azure Files snapshot backup.

Use it for storage shared across host pools, storage whose lifecycle differs from a host pool,
or external Citrix or VDI hosts that require ordered FSLogix sharding.

The add-on uses `deployments/shared/modules/orchestration/fslogix/fslogix.bicep`. The automated
host-pool deployment composes this template directly, and the standard host-pool deployment also
composes the shared module. Neither host-pool entry embeds the standalone add-on template.

## Deploy

The add-on Template Spec is published by default through `New-TemplateSpecs.ps1` and
`CreateAddOns`. The `-AddOns` parameter narrows publication. It has no Blue Button entry.
Azure Government Secret and Top Secret deployments follow the
[air-gapped cloud guidance](../../../docs/plan/air-gapped-clouds.md).

Use the Template Spec portal form for the first deployment, or export the working parameter file
and reuse it with PowerShell or Azure CLI.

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

**Next:** [FSLogix Storage overview](../../../docs/add-ons/fslogix-storage/README.md)
