[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Add-Ons**](add-ons.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

# Keep Microsoft 365 off the forced tunnel

## What it does

Many federal networks send all traffic on-premises with a default route (forced tunneling). That slows Microsoft 365 and Teams and uses VPN/ExpressRoute bandwidth. This add-on keeps a route table filled with Microsoft 365 address ranges pointing to the internet, so that traffic takes the direct path, and refreshes them on a schedule.

![Two ways to use the M365 route table](images/m365-routes-two-patterns.png)

_Attach the managed route table to the host pool subnet (A) or to the Azure Firewall subnet (B)._

The runbook preserves other routes, except a legacy non-M365 route whose CIDR conflicts with a desired M365 range.

## Choose where to attach it

| | A. Host pool subnet | B. Azure Firewall subnet |
| --- | --- | --- |
| Path for M365 | Session host -> Microsoft 365 | Session host -> Azure Firewall -> Microsoft 365 |
| Inspection and logging | M365 bypasses the firewall | Firewall inspects and logs M365 |
| Latency | Lowest | One extra hop |
| Needs | Route table on each session host subnet; its default route points to your firewall or on-prem | Firewall with the management network interface (forced tunneling mode); firewall rules that allow Microsoft 365, including Teams media (UDP) |
| Good fit | Teams-heavy pools; security team accepts direct M365 egress | Security team requires all egress through the firewall |

### Pattern A: host pool subnet

Use one route table per host pool subnet, or share one route table across several subnets. The table keeps your own routes, such as `0.0.0.0/0` to the firewall or gateway; the runbook adds only `M365-*` routes. A legacy non-M365 route is removed if its CIDR conflicts with a desired M365 route.

### Pattern B: Azure Firewall subnet

Keep `0.0.0.0/0` on each session-host subnet pointed to the firewall's private IP. Attach the managed route table to `AzureFirewallSubnet`; keep its default route to on-premises (or use gateway route propagation) alongside the `M365-*` routes. Azure Firewall requires a management network interface for forced tunneling, and it SNATs this traffic to its public IP; see [Azure Firewall forced tunneling](https://learn.microsoft.com/azure/firewall/forced-tunneling) for the management NIC and split-tunneling setup.

## Which Microsoft 365 list to choose

- `worldwide` covers Commercial and GCC.
- `usgovgcchigh` covers GCC High.
- `usgovdod` covers DoD.

Two instances can share one route table. Their route-name prefixes and version tags do not collide.

## What gets added

The runbook adds every Microsoft 365 endpoint range that has IP addresses, across Optimize, Allow, and Default categories. It includes IPv4 and IPv6 and skips duplicate CIDRs. Microsoft's guidance focuses direct connectivity on Optimize; this add-on routes all published ranges. See [Microsoft 365 network connectivity principles](https://learn.microsoft.com/microsoft-365/enterprise/microsoft-365-network-connectivity-principles) and the [Microsoft 365 IP/URL web service](https://learn.microsoft.com/microsoft-365/enterprise/microsoft-365-ip-web-service).

## Plan for

- Azure limits the number of routes per route table. The runbook does not check this limit; see [Azure networking limits](https://learn.microsoft.com/azure/azure-resource-manager/management/azure-subscription-service-limits#networking-limits).
- Treat the `M365-*` route-name prefixes as reserved for this runbook.
- The runbook normally preserves non-M365 routes. It removes a legacy non-M365 route when its CIDR matches a desired M365 route, because Azure rejects duplicate prefixes.
- Routes change when Microsoft publishes a new endpoint version. Before go-live, inspect a session host NIC's effective routes and confirm the M365 prefixes use next hop **Internet**.

## How it works

1. A schedule starts the runbook at the configured interval.
2. The runbook checks the selected Microsoft 365 endpoint version against its per-instance route-table tag. If the version is unchanged, it exits.
3. It downloads the selected endpoint list from Microsoft's IP/URL web service.
4. It builds routes from endpoint entries with IP addresses and skips duplicate CIDRs.
5. It replaces that instance's managed routes in one route-table update, while preserving other routes except conflicting legacy CIDRs.
6. It stores the endpoint version in a per-instance tag.

## Security defaults

- The Automation Account has `publicNetworkAccess: false` and `disableLocalAuth: true`.
- A system-assigned managed identity authenticates to Azure; no credentials are stored.
- The identity receives Network Contributor on the route table's resource group.

## Deploy the add-on

See the [M365 Route Table Updater deployment reference](../deployments/add-ons/updateRouteTableWithM365Routes/README.md).
