[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Networking
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Networking

Keep the submitted parameter file with your approved deployment configuration. Review the
complete desired subnet list and routing before redeploying a change.

## Use deployment outputs

Select `subnetResourceIds` records by `purpose`, not by array position. Pass the selected subnet
resource ID to the appropriate host pool, Image Build, Shared Services or other consumer input.
When a VNet is not created, the array and `vnetResourceId` are empty.

`privateDnsZoneResourceIds` returns effective created or supplied zone IDs by namespace. Match
each value to the consuming deployment's DNS input; parameter names differ by consumer. For
example, `blob` maps to Image Management's `azureBlobPrivateDnsZoneResourceId`.
See [DNS parameter names](../../reference/parameters.md#private-dns-parameter-names).

**Next:** [Monitor Networking](monitor.md).
