# Storage Quota Manager Add-On

Automatically adjust supported Azure Files SMB share capacity quotas across selected storage
resource groups. Use the add-on to manage FSLogix profile-share capacity with a shared policy.

## Deploy

`New-TemplateSpecs.ps1` publishes add-ons by default with `-CreateAddOns $true`;
`-AddOns 'storage-quota-manager'` narrows selection. Use the Portal Template Spec form or an
exported parameter file. Blue Buttons are alternatives for Commercial and Government only.

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json)

- [Overview](../../../docs/add-ons/storage-quota-manager/README.md)
- [Plan](../../../docs/add-ons/storage-quota-manager/plan.md)
- [Deploy](../../../docs/add-ons/storage-quota-manager/deploy.md)
- [Operate](../../../docs/add-ons/storage-quota-manager/operate.md)
- [Monitor](../../../docs/add-ons/storage-quota-manager/monitor.md)
- [Troubleshoot](../../../docs/add-ons/storage-quota-manager/troubleshoot.md)
- [Reference](../../../docs/add-ons/storage-quota-manager/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues).

**Next:** [Storage Quota Manager overview](../../../docs/add-ons/storage-quota-manager/README.md)
