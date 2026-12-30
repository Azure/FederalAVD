# Update FSLogix Storage Account Key on Hosts

This add-on distributes a selected existing Azure Files storage account key to session hosts
that use FSLogix storage-key authentication. It does not generate, regenerate, or rotate keys.

## Deploy

The add-on Template Spec is published by default through `New-TemplateSpecs.ps1` with
`-CreateAddOns $true`. Use `-AddOns` to select the
`update-storage-account-key-on-session-hosts` catalog purpose.

Use the Template Spec Portal form for the first deployment, then export its parameter file for
repeat deployments. The Blue Buttons below are alternatives for Azure Commercial and Government.

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2Ffederalavd%2Fmain%2Fdeployments%2Fadd-ons%2FupdateStorageAccountKeyOnSessionHosts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2Ffederalavd%2Fmain%2Fdeployments%2Fadd-ons%2FupdateStorageAccountKeyOnSessionHosts%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2Ffederalavd%2Fmain%2Fdeployments%2Fadd-ons%2FupdateStorageAccountKeyOnSessionHosts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2Ffederalavd%2Fmain%2Fdeployments%2Fadd-ons%2FupdateStorageAccountKeyOnSessionHosts%2FuiFormDefinition.json)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../../LICENSE).

**Next:** [Key distribution](../../../docs/add-ons/fslogix-storage/key-distribution.md)
