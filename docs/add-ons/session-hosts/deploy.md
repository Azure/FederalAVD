[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Session Hosts

> **Before deploying:** Ensure the host pool has a registration token valid for the entire
> deployment. The add-on reads it and does not create one; without a valid token, deployment fails
> at `Initialize-SessionHost`. See [Prerequisites](plan.md#prerequisites) and
> [registration token troubleshooting](../../troubleshoot/README.md#session-host-deployment-fails-at-initialize-sessionhost-registration-token).

## Template Spec Portal Form (First Deployment)

Publish the add-on Template Specs with
[`New-TemplateSpecs.ps1`](../../../tools/New-TemplateSpecs.ps1), then open **Template Specs** in the
Azure portal and deploy **AVD Session Hosts**. On **Review + create**, select **Create**. After the
deployment is submitted, select **Download template and parameters** and retain the working
parameter file for subsequent PowerShell, Azure CLI, or Session Host Replacer deployments.
The host pool selector searches the selected subscription using Azure Resource Graph. Recently
created pools may take time to appear. Select a standard host pool only. The form shows an error
for pools tagged `hostPoolManagementType: Automated`, but cannot identify automated pools with a
missing or incorrect tag. The message does not block deployment. Automated pools manage their
own session hosts and are not supported.

## Blue Button (Azure Commercial / Government Alternative)

[![Deploy to Azure](../../images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2FuiFormDefinition.json)
[![Deploy to Azure Gov](../../images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHosts%2FuiFormDefinition.json)

Blue Button is unavailable in Secret and Top Secret; use Template Specs or PowerShell there.

The portal form walks through four steps:

| Step | Contents |
| ---- | -------- |
| **Deployment Basics** | Host pool subscription and selection; auto-reads host pool tags to pre-populate defaults |
| **Identity** | Identity solution, domain name, OU path (ADDS/EntraDS), credentials Key Vault |
| **Session Hosts** | Subscription/region/resource group, naming, network, image, VM size, availability, security, FSLogix, monitoring, customizations |
| **Review + Create** | ARM template validation and deployment |

## PowerShell (subsequent deployments)

Deploy `main.json` (the compiled ARM template) with your parameter values directly:

```powershell
New-AzResourceGroupDeployment `
  -ResourceGroupName '<vm-resource-group>' `
  -TemplateFile '.\deployments\add-ons\sessionHosts\main.json' `
  -hostPoolResourceId '<host-pool-resource-id>' `
  -credentialsKeyVaultResourceId '<key-vault-resource-id>' `
  -identitySolution 'ActiveDirectoryDomainServices' `
  -subnetResourceId '<subnet-resource-id>' `
  -imageReference @{ id = '<gallery-image-version-resource-id>' } `
  -virtualMachineSize 'Standard_D4s_v5' `
  -sessionHostNamePrefix '<session-host-prefix>' `
  -sessionHostCount 2 `
  -sessionHostIndex 1
```

**Next:** [Operate](operate.md).
