[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md)

# Deploy FSLogix Storage

## Template Spec deployment

Publish the add-on with `New-TemplateSpecs.ps1`. `-CreateAddOns` defaults to `$true`, publishing all
registered add-ons unless `-AddOns 'fslogix-storage'` narrows the selection. The add-on has no Blue
Button entry.

Deploy a new configuration from the Template Spec Portal form, then export or save the parameter
file for repeat PowerShell or CI/CD deployments. Review [plan prerequisites](plan.md) before
deployment.

For Azure Government Secret and Top Secret, use [air-gapped cloud guidance](../../../docs/plan/air-gapped-clouds.md).
Air-gapped deployments cannot use the Azure Portal Blue Button flow.

**Next:** [Operate FSLogix Storage](operate.md)
