[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Networking

Choose the network and DNS resources needed by the deployments that will consume them.
The template supports an independently managed hub and DNS-only deployments.

## Prerequisites

Choose the subscription and deployment region. For a new VNet, provide its resource group, name,
address space and non-overlapping subnet prefixes. For NVA routing, supply the NVA IP address;
for peering, supply the hub VNet resource ID. An existing Log Analytics workspace is optional for
NSG diagnostic settings.

## Architecture and routing

The VNet resource group can contain the VNet, a shared host-subnet NSG, optional NAT gateway and
public IP, NVA route table, DDoS protection plan and hub peering. Private DNS zones can use a
separate subscription and resource group. Host subnets share the NSG; a Function App subnet is
delegated to `Microsoft.Web/serverFarms`. The deployment creates at most one private endpoint and
one Function App subnet from the supplied list.

| Routing | Behavior |
| --- | --- |
| `nat` | Deploy a NAT gateway for explicit outbound connectivity. |
| `nva` | Route through an NVA; optionally bypass it for AVD traffic. |
| `default` | Use existing or propagated routes; no local NAT gateway or route table is created. |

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

Managed-network RDP Shortpath adds an inbound UDP 3390 NSG rule. Public-network Shortpath does
not add that inbound rule; validate the applicable cloud's connectivity and upstream requirements.
See [RDP Shortpath](https://learn.microsoft.com/azure/virtual-desktop/shortpath).

## Private DNS zones

Commercial private DNS zones and Government suffixes include:

| Service | Azure Commercial zone | Azure Government |
| --- | --- | --- |
| Blob | `privatelink.blob.core.windows.net` | `.usgovcloudapi.net` |
| Files | `privatelink.file.core.windows.net` | `.usgovcloudapi.net` |
| Queue | `privatelink.queue.core.windows.net` | `.usgovcloudapi.net` |
| Table | `privatelink.table.core.windows.net` | `.usgovcloudapi.net` |
| Key Vault | `privatelink.vaultcore.azure.net` | `.usgovcloudapi.net` |
| AVD feed | `privatelink.wvd.microsoft.com` | `.azure.us` |
| AVD global feed | `privatelink-global.wvd.microsoft.com` | `.azure.us` |
| Backup | `privatelink.{region}.backup.windowsazure.com` | `.us` |
| Web Apps | `privatelink.azurewebsites.net` | `.us` |

Select only needed zones and link them to the new VNet or an existing VNet when required.
See [Azure private endpoint DNS](https://learn.microsoft.com/azure/private-link/private-endpoint-dns)
and verify the target cloud's authoritative zone names.

## Security and cost

Separate workload subnets and use NSGs, appropriate routing and private DNS to support the
selected access model. Private endpoint connectivity and public access are configured by the
service deployment, not by this network template alone.

NAT, public IPs, peering, DDoS protection and diagnostic ingestion can incur charges. Deploy
only the resources needed and use the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/).

**Next:** [Deploy Networking](deploy.md).
