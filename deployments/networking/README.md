# AVD Networking Infrastructure Template

> **📖 User Guide:** For deployment instructions and scenarios, see the [Quick Start Guide - Networking](../../docs/get-started/README.md#path-c--build-and-customize)
>
> **First deployment:** Use the Networking Template Spec portal form. On **Review + create**, select
> **Create**, then download the generated template and parameters after submission. Use the examples
> below only after that guided deployment, or as a fallback when the Template Spec UI is unavailable.

After changing the form or template, republish the Template Spec and deploy the updated version;
sandbox preview alone does not verify the published template-to-form parameter contract.

On **Virtual Network**, the **Deploy a new virtual network** checkbox controls only VNet
creation and starts checked, so the form creates a VNet by default. Clear it for DNS-only
deployments; the template parameter `deployVnet` defaults to `false`. On **Private DNS Zones**, independently choose to link to the new VNet, the configured hub, an existing
VNet, or not create or update links. The new-VNet and hub choices are available only
when creating a VNet and, for the hub choice, configuring hub peering. The existing-VNet
selector appears only when **Link to an existing VNet** is selected.

When VNet creation is skipped, the form exports an empty `namingConvention`
object without parsing the hidden new-VNet naming controls. The selected deployment
region is still required even though private DNS zones are global resources.

## Overview

This Azure Bicep template deploys a complete networking infrastructure for Azure Virtual Desktop (AVD) deployments. It creates a hub-spoke or standalone network architecture with security controls, routing options, and Azure service private endpoints.

## Purpose

Provide a production-ready network foundation for AVD with:

- Virtual network with customizable address space and subnets
- Network security groups (NSGs) for traffic control
- Routing options (NAT gateway, NVA force-tunnel, or existing/propagated routes)
- Optional hub peering for hybrid connectivity
- Private DNS zones for Azure services
- DDoS Network Protection (optional)
- NSG diagnostic logging

## Architecture

### Deployed Resources

```text
Subscription
├── Resource Group (VNet)
│   ├── Virtual Network
│   │   ├── Session Hosts Subnet (with NSG)
│   │   ├── Private Endpoints Subnet (with NSG, optional)
│   │   └── Function App Subnet (with NSG, optional)
│   ├── Network Security Groups (NSGs)
│   ├── NAT Gateway (optional)
│   ├── Public IP Address (for NAT gateway)
│   ├── Route Table (for NVA routing, optional)
│   ├── DDoS Protection Plan (optional)
│   └── VNet Peering to Hub (optional)
└── Resource Group (Private DNS Zones, optional)
    ├── privatelink.blob.core.windows.net (or .usgovcloudapi.net)
    ├── privatelink.file.core.windows.net (or .usgovcloudapi.net)
    ├── privatelink.queue.core.windows.net (or .usgovcloudapi.net)
    ├── privatelink.table.core.windows.net (or .usgovcloudapi.net)
    ├── privatelink.vaultcore.azure.net (or .usgovcloudapi.net)
    ├── privatelink.wvd.microsoft.com (or .azure.us)
    ├── privatelink-global.wvd.microsoft.com (or .azure.us)
    ├── privatelink.{region}.backup.windowsazure.com (or .us)
    └── privatelink.azurewebsites.net (or .us)
```

### Routing Options

| Option | Description | Use Case |
| --- | --- | --- |
| **NAT Gateway** (default) | Outbound internet via NAT gateway | Simplest option, Azure-managed outbound connectivity |
| **NVA Force-Tunnel** | All traffic routed through Network Virtual Appliance | Centralized inspection, hub-spoke with firewall |
| **NVA + AVD Bypass** | NVA routing with AVD service traffic bypass routes | Hybrid: Firewall for internet, direct AVD service connectivity |
| **Use Existing / Propagated Routes** | No NAT gateway, public IP, or route table created by this template | Hub VPN/ExpressRoute gateway routes or separately managed routing and egress |

All created subnets explicitly disable implicit Azure default outbound access. This does not
disable explicit egress through a NAT gateway, NVA, or hub gateway. For existing/propagated
routes, configure and validate an outbound path separately. Peering alone does not provide
outbound connectivity; hub gateway transit, use of the remote gateway, and propagation of the
required routes (including a default route when needed) must be configured. The form's **Use
Gateway on hub** option configures gateway transit and remote-gateway use on the peerings; it
does not configure the gateway or advertise routes.

NVA routing retains a local NAT gateway when AVD bypass or public-network RDP Shortpath is
enabled. Existing/propagated routing never creates a local NAT gateway or bypass routes, even
when those feature flags are supplied; the selected upstream egress path must provide any
required STUN/TURN connectivity.

## Prerequisites

### Required Information

- **Subscription ID** - Where to deploy the network
- **Location** - Azure region (e.g., `usgovvirginia`, `eastus2`)
- **Address Space** - CIDR range for VNet (e.g., `10.0.0.0/16`)
- **Subnet Ranges** - CIDR ranges for each subnet

### Optional Prerequisites

- **Hub VNet Resource ID** - For hub peering (hybrid connectivity)
- **Log Analytics Workspace Resource ID** - For NSG flow logs
- **NVA IP Address** - When using NVA routing

## Parameters

### Core Settings

#### `location`

- **Type:** String
- **Default:** `deployment().location`
- **Description:** Azure region for network resources

#### `deployVnet`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Whether to deploy the virtual network

#### `deployVnetResourceGroup`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Whether to deploy the VNet resource group

#### `vnetResourceGroupName`

- **Type:** String
- **Required when:** `deployVnet` is `true`
- **Description:** Resource group name for VNet

#### `vnetName`

- **Type:** String
- **Required when:** `deployVnet` is `true`
- **Description:** Virtual network name

#### `vnetAddressPrefixes`

- **Type:** Array
- **Required when:** `deployVnet` is `true`
- **Description:** Address prefixes for VNet
- **Example:** `["10.0.0.0/16"]`

### Subnet Configuration

#### `hostsSubnets`

- **Type:** Array
- **Required when:** `deployVnet` is `true`
- **Description:** Session host subnets configuration. Supports one or more subnets — all share the same NSG and routing configuration.
- **Schema:**

  ```json
  [
    {
      "name": "string",
      "addressPrefix": "string"
    }
  ]
  ```

- **Example (single subnet):**

  ```json
  [
    {
      "name": "<hosts-subnet-name>",
      "addressPrefix": "10.0.0.0/24"
    }
  ]
  ```

- **Example (multiple subnets):**

  ```json
  [
    { "name": "<first-hosts-subnet-name>", "addressPrefix": "10.0.0.0/24" },
    { "name": "<second-hosts-subnet-name>", "addressPrefix": "10.0.1.0/24" }
  ]
  ```

#### `privateEndpointsSubnet`

- **Type:** Object
- **Optional**
- **Description:** Private endpoints subnet configuration (for Zero Trust)
- **Example:**

  ```json
  {
    "name": "<private-endpoint-subnet-name>",
    "addressPrefix": "10.0.1.0/24"
  }
  ```

#### `functionAppSubnet`

- **Type:** Object
- **Optional**
- **Description:** Function app subnet configuration (for Storage Quota Manager)
- **Example:**

  ```json
  {
    "name": "<function-app-subnet-name>",
    "addressPrefix": "10.0.2.0/24"
  }
  ```

### Routing & Connectivity

#### `defaultRouting`

- **Type:** String
- **Default:** `nat`
- **Allowed Values:** `nat`, `nva`, `default`
- **Description:** Routing method for subnet traffic
  - `nat` - NAT gateway for outbound connectivity
  - `nva` - Route through Network Virtual Appliance (firewall)
  - `default` - Use existing/propagated routes; do not create or attach a NAT gateway or route table

Implicit Azure default outbound access is always disabled (`defaultOutboundAccess: false`) on
created subnets and is not configurable.

#### `includeAvdBypassRoutes`

- **Type:** Boolean
- **Default:** `false`
- **Description:** When using NVA routing, adds AVD service bypass routes to allow direct AVD service connectivity
- **Use when:** NVA force-tunnel with optimized AVD service traffic

#### `nvaIPAddress`

- **Type:** String
- **Required when:** `defaultRouting` is `nva`
- **Description:** IP address of the Network Virtual Appliance
- **Example:** `10.1.0.4`

#### `customDNSServers`

- **Type:** Array
- **Optional**
- **Description:** Custom DNS server IP addresses
- **Example:** `["10.1.0.10", "10.1.0.11"]`

### Hub Peering

#### `hubVnetResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of hub VNet for peering
- **Example:** `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Network/virtualNetworks/{vnet}`

#### `virtualNetworkGatewayOnHub`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Whether hub VNet has a virtual network gateway (VPN/ExpressRoute)

### AVD Shared Services

#### `deployDDoSNetworkProtection`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Deploy DDoS Network Protection plan

#### `logAnalyticsWorkspaceResourceId`

- **Type:** String
- **Optional**
- **Description:** Log Analytics workspace resource ID for NSG flow logs
- **Example:** `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.OperationalInsights/workspaces/{workspace}`

### Private DNS Zones

#### `privateDNSZonesSubscriptionId`

- **Type:** String
- **Default:** Current subscription
- **Description:** Subscription for private DNS zones deployment

#### `deployPrivateDNSZonesResourceGroup`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Deploy resource group for private DNS zones

#### `privateDNSZonesResourceGroupName`

- **Type:** String
- **Required when:** Any DNS zone is created
- **Description:** Resource group name for private DNS zones

#### Private DNS Zone Creation Flags

| Parameter | Service | When to Create |
| --- | --- | --- |
| `createAzureBlobZone` | Blob Storage | Using private endpoints for storage accounts |
| `createAzureFilesZone` | Files Storage | Using private endpoints for FSLogix profiles |
| `createAzureQueueZone` | Queue Storage | Using private endpoints for storage queues |
| `createAzureTableZone` | Table Storage | Using private endpoints for storage tables |
| `createAzureKeyVaultZone` | Key Vault | Using private endpoints for Key Vault |
| `createAvdFeedZone` | AVD Feed | Zero Trust AVD with private links |
| `createAvdGlobalFeedZone` | AVD Global Feed | Zero Trust AVD with private links |
| `createAzureBackupZone` | Azure Backup | Using Azure Backup with private endpoints |
| `createAzureWebAppZone` | Web Apps | Using private endpoints for Function Apps |

#### Existing Private DNS Zone IDs

If zones already exist, provide their resource IDs:

- `blobPrivateDnsZoneResourceId`
- `filePrivateDnsZoneResourceId`
- `queuePrivateDnsZoneResourceId`
- `tablePrivateDnsZoneResourceId`
- `vaultPrivateDnsZoneResourceId`
- `avdFeedZoneId`
- `avdGlobalFeedZoneId`
- `backupPrivateDnsZoneResourceId`
- `websitesPrivateDnsZoneResourceId`

#### `linkPrivateDnsZonesToNewVnet`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Link DNS zones to the newly created VNet

#### `privateDnsZonesVnetId`

- **Type:** String
- **Required when:** `linkPrivateDnsZonesToNewVnet` is `false` and DNS zones are used
- **Description:** Existing VNet resource ID to link DNS zones to

### Naming & Tagging

#### `namingConvention`

- **Type:** Shared typed object (`namingConventionConfig`)
- **Default:** Resource type first, workload `avd`, hyphen delimiter. `{}` also selects these defaults.
- **Description:** The same [naming convention](../../docs/reference/naming-convention.md) used by other
  FederalAVD deployments. Controls generated NAT gateway, public IP, route table and NSG names.
  Explicit resource group, VNet and subnet names, VNet-derived
  DDoS plan and peering names, and provider-required private DNS zone names are not rewritten.
- **Portal:** Select resource type first or last. Use a parameter file for other convention settings.

The old `nameConvResTypeAtEnd` parameter has been removed. Delete it from existing parameter
files. If it was `false`, omit `namingConvention` or pass `{}` to retain the same names. If it
was `true`, use this ARM parameter entry to retain the same names:

```json
"namingConvention": {
  "value": {
    "components": ["workload", "purpose", "location", "resourceType"]
  }
}
```

For example, the default NAT gateway name in `eastus2` remains `ng-avd-use2`; the
resource-type-last convention produces `avd-use2-ng`. Networking's generated names retain
their empty purpose slot; no new `networking` token or hash is added.

#### `tags`

- **Type:** Object
- **Optional**
- **Description:** Tags to apply to resources
- **Example:**

  ```json
  {
    "Environment": "Production",
    "Owner": "AVD-Team",
    "CostCenter": "IT-12345"
  }
  ```

### Air-Gapped Cloud Specific

#### `azureRecoveryServicesGeoCode`

- **Type:** String
- **Optional**
- **Description:** Recovery Services geo code for air-gapped clouds (e.g., `USN` for USNat)

## Usage Examples

### Example 1: Basic VNet with NAT Gateway (Default)

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\networking\networking.json" `
  -deployVnet $true `
  -deployVnetResourceGroup $true `
  -vnetResourceGroupName "<network-resource-group>" `
  -vnetName "<virtual-network-name>" `
  -vnetAddressPrefixes @("10.100.0.0/16") `
  -hostsSubnets @(@{name="<hosts-subnet-name>"; addressPrefix="10.100.0.0/24"}) `
  -defaultRouting "nat" `
  -Name "<deployment-name>"
```

### Example 2: VNet with Private Endpoints

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\networking\networking.json" `
  -deployVnet $true `
  -deployVnetResourceGroup $true `
  -vnetResourceGroupName "<network-resource-group>" `
  -vnetName "<virtual-network-name>" `
  -vnetAddressPrefixes @("10.100.0.0/16") `
  -hostsSubnets @(@{name="<hosts-subnet-name>"; addressPrefix="10.100.0.0/24"}) `
  -privateEndpointsSubnet @{name="<private-endpoint-subnet-name>"; addressPrefix="10.100.1.0/24"} `
  -defaultRouting "nat" `
  -createAzureBlobZone $true `
  -createAzureFilesZone $true `
  -deployPrivateDNSZonesResourceGroup $true `
  -privateDNSZonesResourceGroupName "<private-dns-resource-group>" `
  -linkPrivateDnsZonesToNewVnet $true `
  -Name "<deployment-name>"
```

### Example 3: NVA Force-Tunnel with AVD Bypass

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\networking\networking.json" `
  -deployVnet $true `
  -deployVnetResourceGroup $true `
  -vnetResourceGroupName "<network-resource-group>" `
  -vnetName "<virtual-network-name>" `
  -vnetAddressPrefixes @("10.100.0.0/16") `
  -hostsSubnets @(@{name="<hosts-subnet-name>"; addressPrefix="10.100.0.0/24"}) `
  -defaultRouting "nva" `
  -nvaIPAddress "10.1.0.4" `
  -includeAvdBypassRoutes $true `
  -Name "<deployment-name>"
```

### Example 4: Hub-Spoke with Peering

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\networking\networking.json" `
  -deployVnet $true `
  -deployVnetResourceGroup $true `
  -vnetResourceGroupName "<network-resource-group>" `
  -vnetName "<spoke-virtual-network-name>" `
  -vnetAddressPrefixes @("10.100.0.0/16") `
  -hostsSubnets @(@{name="<hosts-subnet-name>"; addressPrefix="10.100.0.0/24"}) `
  -defaultRouting "nva" `
  -nvaIPAddress "10.1.0.4" `
  -hubVnetResourceId "<hub-virtual-network-resource-id>" `
  -virtualNetworkGatewayOnHub $true `
  -privateDnsZonesVnetId "<hub-virtual-network-resource-id>" `
  -Name "<deployment-name>"
```

### Example 5: Using Parameter File

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile ".\deployments\networking\networking.json" `
  -TemplateParameterFile ".\customer\parameters\networking\<prefix>.networking.parameters.json" `
  -Name "<deployment-name>"
```

### Azure CLI

```bash
az deployment sub create \
  --location usgovvirginia \
  --template-file ./deployments/networking/networking.json \
  --parameters \
    deployVnet=true \
    deployVnetResourceGroup=true \
    vnetResourceGroupName="<network-resource-group>" \
    vnetName="<virtual-network-name>" \
    vnetAddressPrefixes='["10.100.0.0/16"]' \
    hostsSubnets='[{"name":"<hosts-subnet-name>","addressPrefix":"10.100.0.0/24"}]' \
    defaultRouting="nat" \
  --name '<deployment-name>'
```

## Outputs

### `vnetResourceId`

Resource ID of the virtual network created by this deployment. Empty when `deployVnet` is `false`.

### `subnetResourceIds`

Names, purposes, and resource IDs of the subnets actually created in the new virtual network. Empty
when `deployVnet` is `false`. Select records by `purpose` (`hosts`, `privateEndpoints`, or
`functionApp`) when wiring downstream deployments rather than relying on array position.

### `privateDnsZoneResourceIds`

Object containing the effective private DNS zone resource IDs, whether each zone was created by
this deployment or supplied as an existing zone. Properties are `backup`, `blob`,
`file`, `queue`, `table`, `vault`, `avdFeed`, `avdGlobalFeed`, and `websites`.
Pass each namespace value to its matching `*PrivateDnsZoneResourceId` input in
AVD Shared Services, Image Management, Host Pool, and add-on deployments; for example,
`privateDnsZoneResourceIds.blob` maps to `blobPrivateDnsZoneResourceId`.
One Blob zone can serve Storage, Backup, and managed-disk consumers without coupling
their networking policies. See the [DNS naming migration](../../docs/reference/parameters.md#private-dns-parameter-names).

- **Type:** String
- **Description:** Resource ID of the deployed virtual network
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-networking-usgv/providers/Microsoft.Network/virtualNetworks/vnet-avd-usgv`

## Security Considerations

### Network Segmentation

- **Separate subnets** for different workload types
- **NSGs** provide traffic filtering at subnet level
- **Private endpoints** eliminate public exposure of Azure services

### Routing Security

- **NAT Gateway** - Azure-managed, no inbound internet access
- **NVA Force-Tunnel** - All traffic inspected by firewall
- **AVD Bypass Routes** - Optimized AVD service connectivity while maintaining firewall for internet

### DNS Security

- **Private DNS zones** ensure Azure services resolve to private endpoints
- **Custom DNS** for integration with on-premises DNS servers

### Monitoring

- **NSG flow logs** capture all network traffic for auditing
- **Log Analytics** centralized log storage and analysis
- **DDoS Protection** mitigates volumetric attacks (optional)

## Cost Optimization

### Network Costs

| Resource | Cost Driver | Optimization |
| --- | --- | --- |
| **NAT Gateway** | Per gateway-hour, data processed | Use single NAT for multiple subnets |
| **Public IP** | Static IP reservation | Standard SKU for NAT gateway |
| **VNet Peering** | Data transfer between VNets | Peer only when needed (hub-spoke) |
| **Private Endpoints** | Per endpoint-hour | Consolidate where possible |
| **DDoS Protection** | Per protection plan | Share across multiple VNets |
| **NSG Flow Logs** | Log Analytics ingestion | Enable only for production |

### Right-Sizing

- Use appropriate address spaces (avoid over-provisioning)
- Create only needed private DNS zones
- Deploy DDoS protection only for production workloads

## Troubleshooting

### Common Issues

#### VNet deployment fails with "address space overlap"

- Ensure `vnetAddressPrefixes` don't overlap with hub VNet or other spokes
- Verify subnet ranges are within VNet address space

#### Peering fails with "remote gateway" error

- Set `virtualNetworkGatewayOnHub` to `true` when hub has VPN/ExpressRoute gateway
- Verify hub VNet resource ID is correct

#### Private DNS zone creation fails

- Verify `privateDNSZonesResourceGroupName` is provided when creating zones
- Check `deployPrivateDNSZonesResourceGroup` is `true` for new resource group

#### NSG flow logs not appearing

- Verify`logAnalyticsWorkspaceResourceId` is valid
- Check workspace is in same or paired region

#### NVA routing not working

- Verify `nvaIPAddress` is correct and NVA is operational
- Check route table is associated with subnet
- Verify NVA has IP forwarding enabled

## Additional Resources

- 📖 [Quick Start Guide - Networking](../../docs/get-started/README.md#path-c--build-and-customize)
- 📖 [Host Pool Deployment Guide](../../docs/solutions/host-pools/README.md)
- 🔧 [Azure Virtual Network Documentation](https://learn.microsoft.com/azure/virtual-network/)
- 🔧 [Azure Private Link Documentation](https://learn.microsoft.com/azure/private-link/)
- 🔧 [Azure NAT Gateway Documentation](https://learn.microsoft.com/azure/nat-gateway/)

## Support

For issues, questions, or contributions:

- **GitHub Issues:** [Azure/FederalAVD/issues](https://github.com/Azure/FederalAVD/issues)
- **Documentation:** [docs/](../../docs/)

## License

This project is licensed under the MIT License - see the [LICENSE](../../LICENSE) file for details.
