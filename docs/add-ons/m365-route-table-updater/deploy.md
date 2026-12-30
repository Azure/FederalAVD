[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › M365 Route Table Updater
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy M365 Route Table Updater

Publish with `New-TemplateSpecs.ps1`; add-ons are published by default with `-CreateAddOns $true`.
Use `-AddOns` to narrow publication to `m365-route-table-updater`. The publisher skips this
add-on in Azure Government Secret or Top Secret, where it is unsupported.

## Template Spec Portal Form (First Deployment)

Publish the template spec using the `New-TemplateSpecs.ps1` tool or publish manually, then deploy from the Azure Portal. The guided form covers all required and optional parameters.

```powershell
New-AzTemplateSpec `
    -Name '<template-spec-name>' `
    -ResourceGroupName '<operations-resource-group>' `
    -Version '1.0' `
    -Location '<azure-location>' `
    -TemplateFile '.\deployments\add-ons\updateRouteTableWithM365Routes\main.json' `
    -UIFormDefinitionFile '.\deployments\add-ons\updateRouteTableWithM365Routes\uiFormDefinition.json'
```

On **Review + create**, select **Create**. After the deployment is submitted, select **Download
template and parameters** and retain the working parameter file for subsequent PowerShell or CI/CD
deployments.

> Supported in Azure Commercial and Azure Government (GCC High and DoD endpoint instances).

## Azure PowerShell (Subsequent Deployments)

```powershell
New-AzResourceGroupDeployment `
    -ResourceGroupName '<operations-resource-group>' `
    -TemplateFile '.\deployments\add-ons\updateRouteTableWithM365Routes\main.json' `
    -routeTableResourceId '<route-table-resource-id>' `
    -m365EndpointInstance 'worldwide'
```

## Azure CLI (Subsequent Deployments)

```bash
az deployment group create \
    --resource-group '<operations-resource-group>' \
    --template-file ./deployments/add-ons/updateRouteTableWithM365Routes/main.json \
  --parameters \
    routeTableResourceId='<route-table-resource-id>' \
      m365EndpointInstance='worldwide'
```

---

**Next:** [Operate](operate.md)
