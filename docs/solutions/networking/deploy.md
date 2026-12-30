[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Networking

Use the Networking Template Spec form for a first deployment and save its parameter file for
repeat deployments. The template is subscription-scoped.

## Portal form

The Networking form is published only when [`New-TemplateSpecs.ps1`](../../../tools/New-TemplateSpecs.ps1)
is run with `-createNetwork $true`. From the repository root, preview, then publish:

```powershell
.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createNetwork $true -WhatIf
.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createNetwork $true
```

Deploy Networking from **Template Specs**, then download the template and parameters after submission.
Republish after a form or template change; a sandbox preview does not validate the published pair.

The **Deploy a new virtual network** checkbox starts checked; the Bicep `deployVnet` default is
`false`. Clear the checkbox for a DNS-only deployment. On **Private DNS Zones**, select the new
VNet, configured hub, an existing VNet, or no link. New-VNet and hub choices require a new VNet;
the hub choice also requires hub peering. The existing-VNet selector appears only for that choice.
When VNet creation is skipped, the form exports an empty `namingConvention` object without parsing
hidden naming controls. A deployment region is still required although private DNS zones are global.

For Azure Government Secret and Top Secret, publish a Template Spec in the target cloud or use
an approved parameter-file deployment; see [air-gapped cloud guidance](../../plan/air-gapped-clouds.md).

## Parameter-file deployment

Export the Portal parameters or create an ARM parameter file under `customer\parameters\networking\`.
Use an approved location and deployment name:

```powershell
New-AzSubscriptionDeployment `
  -Location '<azure-location>' `
  -TemplateFile '.\deployments\networking\networking.json' `
  -TemplateParameterFile '.\customer\parameters\networking\<prefix>.networking.parameters.json' `
  -Name '<deployment-name>'
```

Azure CLI can use the same file:

```powershell
az deployment sub create --location '<azure-location>' `
  --template-file '.\deployments\networking\networking.json' `
  --parameters '@customer/parameters/networking/<prefix>.networking.parameters.json' `
  --name '<deployment-name>'
```

For direct input, use the [`subnets` array](reference.md#subnets); each item includes a `purpose`.
For NVA routing also provide `nvaIPAddress`. For hub peering provide `hubVnetResourceId` and
set `virtualNetworkGatewayOnHub` when gateway transit is required.

## Direct deployment examples

Choose one scenario. Define the common inputs in PowerShell, replacing all placeholders:

```powershell
$common = @{
  Location = '<azure-location>'
  TemplateFile = '.\deployments\networking\networking.json'
  Name = '<deployment-name>'
  deployVnet = $true
  deployVnetResourceGroup = $true
  vnetResourceGroupName = '<network-resource-group>'
  vnetName = '<virtual-network-name>'
  vnetAddressPrefixes = @('10.100.0.0/16')
  subnets = @(@{ name = '<hosts-subnet-name>'; addressPrefix = '10.100.0.0/24'; purpose = 'hosts' })
}
```

For a basic NAT deployment:

```powershell
New-AzSubscriptionDeployment @common -defaultRouting 'nat'
```

For NAT with a private endpoint subnet and Blob and Files DNS zones:

```powershell
$common.subnets += @{ name = '<private-endpoint-subnet-name>'; addressPrefix = '10.100.1.0/24'; purpose = 'privateEndpoints' }
New-AzSubscriptionDeployment @common -defaultRouting 'nat' -createAzureBlobZone $true `
  -createAzureFilesZone $true -deployPrivateDNSZonesResourceGroup $true `
  -privateDNSZonesResourceGroupName '<private-dns-resource-group>' -linkPrivateDnsZonesToNewVnet $true
```

For NVA routing with AVD bypass:

```powershell
New-AzSubscriptionDeployment @common -defaultRouting 'nva' `
  -nvaIPAddress '<nva-ip-address>' -includeAvdBypassRoutes $true
```

For hub peering with a hub gateway and DNS links to the hub:

```powershell
New-AzSubscriptionDeployment @common -defaultRouting 'nva' -nvaIPAddress '<nva-ip-address>' `
  -hubVnetResourceId '<hub-virtual-network-resource-id>' -virtualNetworkGatewayOnHub $true `
  -privateDnsZonesVnetId '<hub-virtual-network-resource-id>'
```

For Azure CLI in PowerShell 7, supply the same array through the `subnets` parameter:

```powershell
az deployment sub create --location '<azure-location>' `
  --template-file '.\deployments\networking\networking.json' --name '<deployment-name>' `
  --parameters deployVnet=true deployVnetResourceGroup=true `
  vnetResourceGroupName='<network-resource-group>' vnetName='<virtual-network-name>' `
  vnetAddressPrefixes='["10.100.0.0/16"]' `
  subnets='[{"name":"<hosts-subnet-name>","addressPrefix":"10.100.0.0/24","purpose":"hosts"}]' defaultRouting=nat
```

**Next:** [Operate Networking](operate.md).
