[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Networking reference

These are the subscription-scoped entry template inputs and outputs. Defaults apply to direct
template deployments; the Portal form can select different values.

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | `deployment().location` | Azure region | Region for network resources. |
| `deployVnet` | bool | `false` | `true`, `false` | Create the VNet; the Portal defaults to checked. |
| `deployVnetResourceGroup` | bool | `false` | `true`, `false` | Create the VNet resource group. |
| `vnetResourceGroupName` | string | `''` | Required when creating a VNet | VNet resource group name. |
| `vnetName` | string | `''` | Required when creating a VNet | VNet name. |
| `vnetAddressPrefixes` | array | `[]` | Required when creating a VNet | VNet address prefixes. |
| `subnets` | array | `[]` | See subnet shape below | Subnet objects to create. |
| `defaultRouting` | string | `nat` | `default`, `nva`, `nat` | Select existing routes, NVA or NAT routing. |
| `includeAvdBypassRoutes` | bool | `false` | `true`, `false` | Add AVD bypass routes for NVA routing. |
| `rdpShortpathManagedNetworks` | bool | `false` | `true`, `false` | Enable the managed-network Shortpath NSG rule. |
| `rdpShortpathPublicNetworks` | bool | `false` | `true`, `false` | Enable public-network Shortpath routing support. |
| `namingConvention` | object | See note below | `namingConventionConfig` | Shared generated-resource naming. |
| `nvaIPAddress` | string | `''` | Required for `nva` | Network virtual appliance IP. |
| `customDNSServers` | array | `[]` | DNS server IP addresses | VNet custom DNS servers. |
| `deployDDoSNetworkProtection` | bool | `false` | `true`, `false` | Create and associate a DDoS protection plan. |
| `hubVnetResourceId` | string | `''` | Existing VNet resource ID | Hub VNet for peering. |
| `virtualNetworkGatewayOnHub` | bool | `false` | `true`, `false` | Configure gateway transit and remote-gateway use for peering. |
| `logAnalyticsWorkspaceResourceId` | string | `''` | Existing workspace ID | Send NSG diagnostic logs to this workspace. |
| `privateDNSZonesSubscriptionId` | string | `subscription().subscriptionId` | Subscription ID | Subscription for private DNS zones. |
| `deployPrivateDNSZonesResourceGroup` | bool | `false` | `true`, `false` | Create the private DNS resource group. |
| `privateDNSZonesResourceGroupName` | string | `''` | Required when creating zones | Private DNS resource group name. |
| `createAzureBackupZone` | bool | `false` | `true`, `false` | Create the Backup private DNS zone. |
| `azureRecoveryServicesGeoCode` | string | `''` | Target-cloud region code | Recovery Services geo code for the target air-gapped cloud. |
| `backupPrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Backup zone. |
| `createAzureBlobZone` | bool | `false` | `true`, `false` | Create the Blob private DNS zone. |
| `blobPrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Blob zone. |
| `createAzureFilesZone` | bool | `false` | `true`, `false` | Create the Files private DNS zone. |
| `filePrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Files zone. |
| `createAzureQueueZone` | bool | `false` | `true`, `false` | Create the Queue private DNS zone. |
| `queuePrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Queue zone. |
| `createAzureTableZone` | bool | `false` | `true`, `false` | Create the Table private DNS zone. |
| `tablePrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Table zone. |
| `createAzureKeyVaultZone` | bool | `false` | `true`, `false` | Create the Key Vault private DNS zone. |
| `vaultPrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Key Vault zone. |
| `createAvdFeedZone` | bool | `false` | `true`, `false` | Create the AVD feed private DNS zone. |
| `avdFeedZoneId` | string | `''` | Existing zone ID | Use an existing AVD feed zone. |
| `createAvdGlobalFeedZone` | bool | `false` | `true`, `false` | Create the AVD global feed private DNS zone. |
| `avdGlobalFeedZoneId` | string | `''` | Existing zone ID | Use an existing AVD global feed zone. |
| `createAzureWebAppZone` | bool | `false` | `true`, `false` | Create the Web App private DNS zone. |
| `websitesPrivateDnsZoneResourceId` | string | `''` | Existing zone ID | Use an existing Web App zone. |
| `linkPrivateDnsZonesToNewVnet` | bool | `false` | `true`, `false` | Link zones to the newly created VNet. |
| `privateDnsZonesVnetId` | string | `''` | Existing VNet ID | Select an existing VNet for zone links. |
| `tags` | object | `{}` | Resource-type keyed tag bags | Tags for deployed resources. |

### subnets

Each `subnets` item must include `name`, `addressPrefix`, and `purpose`, where purpose is
`hosts`, `privateEndpoints`, or `functionApp`. Host items may include `serviceEndpoints`.
Multiple host subnets are supported; only the first private endpoint and first Function App
item are used. The input is an untyped array: validate its contents before deployment.

```json
[
  { "name": "<hosts-subnet-name>", "addressPrefix": "10.100.0.0/24", "purpose": "hosts" },
  { "name": "<private-endpoint-subnet-name>", "addressPrefix": "10.100.1.0/24", "purpose": "privateEndpoints" }
]
```

### namingConvention

The default has components `resourceType`, `workload`, `purpose`, `location`, delimiter `-`
and workload `avd`. It controls generated NAT gateway, public IP, route table and NSG names;
explicit resource group, VNet and subnet names remain unchanged. VNet-derived DDoS plan and
peering names and provider-required DNS zone names are not rewritten. The Portal offers
resource type first or last; use a parameter file for other settings. See
[naming conventions](../../reference/naming-convention.md).

### DNS and routing notes

When `privateDnsZonesVnetId` is nonempty it takes precedence over linking to the new VNet.
When creating zones, provide the DNS resource group name; existing zones can be linked without
creating new zones. When creating the Backup zone in an air-gapped cloud, set
`azureRecoveryServicesGeoCode` to the deployment region's Recovery Services geo code from
authorized target-cloud documentation.
See [routing and private DNS planning](plan.md#private-dns-zones).

The network module creates an inbound Shortpath NSG rule only for managed-network Shortpath.
Public Shortpath relies on outbound connectivity; see [routing](plan.md#architecture-and-routing).

## Outputs

| Output | Type | Description |
| --- | --- | --- |
| `vnetResourceId` | string | Created VNet ID; empty when VNet creation is disabled. |
| `subnetResourceIds` | array | Created subnet records with name, purpose and resource ID; empty when no VNet is created. |
| `privateDnsZoneResourceIds` | object | Effective created or supplied zone IDs keyed by `backup`, `blob`, `file`, `queue`, `table`, `vault`, `avdFeed`, `avdGlobalFeed`, and `websites`. |

**Next:** [Networking overview](README.md).
