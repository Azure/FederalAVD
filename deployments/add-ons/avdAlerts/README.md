# AVD Alerts Add-On

Deploy Azure Monitor alerts for AVD host pools, session hosts, profiles, storage, and Service
Health. Use the add-on when centralized operational alerting and response are needed.

## Deploy

`New-TemplateSpecs.ps1` publishes add-ons by default with `-CreateAddOns $true`;
`-AddOns 'alerts'` narrows selection. Use the Portal Template Spec form or an exported
parameter file. The Blue Buttons are alternatives for Commercial and Government only.

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2FuiFormDefinition.json)

- [Overview](../../../docs/add-ons/avd-alerts/README.md)
- [Plan](../../../docs/add-ons/avd-alerts/plan.md)
- [Deploy](../../../docs/add-ons/avd-alerts/deploy.md)
- [Operate](../../../docs/add-ons/avd-alerts/operate.md)
- [Monitor](../../../docs/add-ons/avd-alerts/monitor.md)
- [Troubleshoot](../../../docs/add-ons/avd-alerts/troubleshoot.md)
- [Reference](../../../docs/add-ons/avd-alerts/reference.md)
- [Host and profile response](../../../docs/add-ons/avd-alerts/respond-host-and-profile-alerts.md)
- [VM, storage and platform response](../../../docs/add-ons/avd-alerts/respond-vm-storage-and-platform-alerts.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues).

**Next:** [AVD Alerts overview](../../../docs/add-ons/avd-alerts/README.md)
