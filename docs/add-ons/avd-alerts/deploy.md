[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# Deploy AVD Alerts

Publish with `New-TemplateSpecs.ps1`: `-CreateAddOns $true` is the default and
`-AddOns 'alerts'` narrows the add-on selection. Publish first, then deploy the selected
Template Spec from the Portal; retain the exported parameters for repeat deployments.

For redeployments with storage accounts, set `createJobSchedules` to `false`; the examples
below omit this setting. See [redeployment guidance](operate.md#redeployment).

## Template Spec Portal Form (First Deployment)

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName '<operations-resource-group>' `
  -Location 'eastus2' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $true
```

In the Azure portal, open **Template Specs**, select **AVD Alerts**, and choose **Deploy**. On
**Review + create**, select **Create**. After the deployment is submitted, select **Download
template and parameters** and retain the working parameter file for subsequent PowerShell or CI/CD
deployments.

## Blue Button (Azure Commercial / Government only)

> Not available in air-gapped (Secret / Top Secret) clouds.

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FavdAlerts%2FuiFormDefinition.json)

## PowerShell (Subsequent Deployments)

```powershell
New-AzSubscriptionDeployment `
  -Location 'eastus2' `
  -TemplateFile '.\deployments\add-ons\avdAlerts\main.json' `
  -resourceGroupName '<monitoring-resource-group>' `
  -createResourceGroup $true `
  -logAnalyticsWorkspaceResourceId '<log-analytics-workspace-resource-id>' `
  -actionGroupResourceId '<action-group-resource-id>' `
  -hostPoolInfo @(
    @{
      hostPoolResourceId = '<host-pool-resource-id>'
      vmResourceGroupId  = '<vm-resource-group-resource-id>'
      hostPoolType       = 'Pooled'
    }
  )
```

## Azure CLI (Subsequent Deployments)

```bash
az deployment sub create \
  --location eastus2 \
  --template-file ./deployments/add-ons/avdAlerts/main.json \
  --parameters \
    resourceGroupName='<monitoring-resource-group>' \
    createResourceGroup=true \
    logAnalyticsWorkspaceResourceId='<log-analytics-workspace-resource-id>' \
    actionGroupResourceId='<action-group-resource-id>' \
    hostPoolInfo='[{"hostPoolResourceId":"<host-pool-resource-id>","vmResourceGroupId":"<vm-resource-group-resource-id>","hostPoolType":"Pooled"}]'
```

## Alternate PowerShell example

```powershell
New-AzSubscriptionDeployment `
  -Location 'eastus2' `
  -TemplateFile '.\deployments\add-ons\avdAlerts\main.json' `
  -resourceGroupName '<operations-resource-group>' `
  -logAnalyticsWorkspaceResourceId '<log-analytics-workspace-resource-id>' `
  -actionGroupResourceId '<action-group-resource-id>' `
  -hostPoolInfo @(@{hostPoolResourceId='<host-pool-resource-id>'; vmResourceGroupId='<vm-resource-group-resource-id>'; hostPoolType='Pooled'})
```

**Next:** [Operate](operate.md)
