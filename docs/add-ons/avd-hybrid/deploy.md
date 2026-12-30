[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy AVD Hybrid (Azure Arc)

Use the Template Spec Portal form for your first deployment so you can export a working parameter
file for repeatable CLI or PowerShell runs. Run all commands below from the repository root.

## Publish the Template Spec

`New-TemplateSpecs.ps1` publishes all supported add-ons by default with `-CreateAddOns $true`.
Use `-AddOns 'avd-hybrid'` to publish only this add-on:

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName '<operations-resource-group>' `
  -Location '<region>' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -AddOns 'avd-hybrid'
```

In air-gapped clouds, `New-TemplateSpecs.ps1` skips `avd-hybrid` by default and fails closed if
`-AddOns 'avd-hybrid'` is requested explicitly.

Open **Template Specs** in the Azure portal, select the published `avd-hybrid` Template Spec,
and choose **Deploy**. On **Review + create**, select **Create**, then save the exported
parameter file via **Download template and parameters**. Blue Buttons on the [add-on cover page](../../../deployments/add-ons/avdHybrid/README.md) are
alternatives for Azure Commercial and Azure Government only (Azure Government is untested in a live
deployment).

## Azure CLI (`Create` mode with zero-meter defaults)

Copy `.\customer-examples\parameters\add-ons\avdHybrid.parameters.json` to your private
`customer\parameters\` folder, replace `<subscription-id>` and target resource group names, then
deploy:

```powershell
az deployment sub create `
  --name 'avd-hybrid-create' `
  --location '<region>' `
  --template-file '.\deployments\add-ons\avdHybrid\main.bicep' `
  --parameters '@.\customer\parameters\avdHybrid.parameters.json'
```

## PowerShell (`Create` mode, generate a short-lived token, then revoke)

```powershell
# Initial deployment generating a 2-hour registration token
New-AzSubscriptionDeployment `
  -Name 'avd-hybrid-initial' `
  -Location '<region>' `
  -TemplateFile '.\deployments\add-ons\avdHybrid\main.bicep' `
  -TemplateParameterFile '.\customer\parameters\avdHybrid.parameters.json' `
  -registrationTokenOperation 'Update' `
  -registrationTokenExpirationHours 2 `
  -arcMachineNames @('<arc-host-01>')

# Revoke token after session hosts report Available
New-AzSubscriptionDeployment `
  -Name 'avd-hybrid-revoke-token' `
  -Location '<region>' `
  -TemplateFile '.\deployments\add-ons\avdHybrid\main.bicep' `
  -TemplateParameterFile '.\customer\parameters\avdHybrid.parameters.json' `
  -registrationTokenOperation 'Delete' `
  -arcMachineNames @()
```

## PowerShell (`Existing` mode day-2 onboarding)

Generate a valid registration token on the target host pool beforehand (Portal **Overview** ->
**Registration key** -> **Generate new key**, or `New-AzWvdRegistrationInfo`; see
[Add session hosts to a host pool](https://learn.microsoft.com/azure/virtual-desktop/add-session-hosts-host-pool?tabs=portal%2Cgui&pivots=host-pool-standard)),
then run:

```powershell
New-AzSubscriptionDeployment `
  -Name 'avd-hybrid-day2-host02' `
  -Location '<region>' `
  -TemplateFile '.\deployments\add-ons\avdHybrid\main.bicep' `
  -hostPoolMode 'Existing' `
  -existingHostPoolResourceId '/subscriptions/<subscription-id>/resourceGroups/<control-plane-rg>/providers/Microsoft.DesktopVirtualization/hostPools/<host-pool-name>' `
  -assignArcResourceGroupReaderRole $false `
  -arcResourceGroupName '<arc-resource-group>' `
  -arcMachineNames @('<arc-host-02>')
```

This example passes `-assignArcResourceGroupReaderRole $false` assuming the host pool's managed
identity already has `Reader` on the dedicated Arc resource group. Omit that flag (default `true`)
only if you need to create the assignment and hold Arc RG RBAC admin permissions.

The registration token is read directly into `protectedSettings` via `listRegistrationTokens()`;
never pass a token as a parameter. In the Portal form, `Existing` mode (and `Create` mode with
`registrationTokenOperation: 'None'`) requires checking the registration token confirmation box
when onboarding one or more Arc machines.

**Next:** [Operate](operate.md)
