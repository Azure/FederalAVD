# AVD Hybrid (Azure Arc) add-on

Deploy a standalone Azure Virtual Desktop (AVD) Hybrid control plane with host-pool managed identity
and optional `Microsoft.AzureVirtualDesktop.CloudDeviceExtension` onboarding for existing Azure
Arc-enabled Windows session hosts. This add-on is not supported in air-gapped clouds.

## Deploy

`New-TemplateSpecs.ps1` publishes supported add-ons by default with `-CreateAddOns $true`;
`-AddOns 'avd-hybrid'` narrows selection. Use the Portal Template Spec form or an exported
parameter file. Blue Buttons are alternatives for Azure Commercial and Government only (Azure
Government is untested in a live deployment).

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdHybrid%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdHybrid%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdHybrid%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdHybrid%2FuiFormDefinition.json)

- [Overview](../../../docs/add-ons/avd-hybrid/README.md)
- [Plan](../../../docs/add-ons/avd-hybrid/plan.md)
- [Deploy](../../../docs/add-ons/avd-hybrid/deploy.md)
- [Operate](../../../docs/add-ons/avd-hybrid/operate.md)
- [Monitor](../../../docs/add-ons/avd-hybrid/monitor.md)
- [Troubleshoot](../../../docs/add-ons/avd-hybrid/troubleshoot.md)
- [Reference](../../../docs/add-ons/avd-hybrid/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../../LICENSE).

**Next:** [AVD Hybrid (Azure Arc) overview](../../../docs/add-ons/avd-hybrid/README.md)
