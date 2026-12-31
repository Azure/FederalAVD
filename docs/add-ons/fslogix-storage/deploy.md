[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md) · [Key distribution](key-distribution.md)

# Deploy FSLogix Storage

## Template Spec deployment

Publish the add-on with `New-TemplateSpecs.ps1`. `-CreateAddOns` defaults to `$true`, publishing all
registered add-ons unless `-AddOns 'fslogix-storage'` narrows the selection. The add-on has no Blue
Button entry.

Review [plan prerequisites](plan.md), then:

1. Publish with `.\tools\New-TemplateSpecs.ps1`; use `-WhatIf` to preview first.
2. Open **Template Specs** in the Azure portal and deploy **AVD FSLogix Storage**.
3. Complete the form, select **Review + create**, and select **Create**.
4. After submission, select **Download template and parameters**. Keep the parameter file for
   repeat PowerShell or CI/CD deployments.

For Azure Government Secret and Top Secret, use [air-gapped cloud guidance](../../../docs/plan/air-gapped-clouds.md).
Air-gapped deployments cannot use the Azure Portal Blue Button flow.

## Portal form walkthrough

### Deployment Scope

Select the subscription, region, and either an existing storage resource group or a new one.
For Storage Purpose, select an existing host-pool persona, a future persona, or shared storage
(the default). An existing pool supplies its `hpIdentifier` as the editable persona default and
can supply `hpNamingConvention`; alternatively use the standard naming convention. Future personas
require an identifier. Shared storage defaults to `fslogix` and the `fslogix-storage` resource-group
purpose. Change the shared identifier only when separate shared scopes must coexist in one region.
The add-on uses the host-pool naming module.

### Identity

Choose the storage authentication family and method. For temporary VM credentials, select
**Manual Entry** or **Key Vault**. Manual entry needs local administrator credentials and, when
applicable, domain credentials. Key Vault mode uses one existing vault containing
`VirtualMachineAdminUserName`, `VirtualMachineAdminPassword`, and, for domain-backed selections,
`DomainJoinUserPrincipalName` and `DomainJoinUserPassword`.
See [identity](identity.md) and [credentials prerequisites](plan.md#credentials).

Direct deployments may supply secure `virtualMachineAdminUserName` and
`virtualMachineAdminPassword`; omitted values are generated, not retained, and may change on
redeployment. A nonempty `credentialsKeyVaultResourceId` takes precedence. Existing vault-based
domain credential configurations need the two VM administrator secrets before deploying an
add-on-managed helper. Explicit empty VM credentials without a vault are rejected when the helper
is required.

The optional Entra Kerberos application-update identity may be in any region of the selected
subscription. Assign its Microsoft Graph permissions first; the form does not verify them.

### Storage Configuration

Select Azure Files or Azure NetApp Files, container type, and applicable groups and sharding.
Azure Files performance is capacity-based and automatic by default. Select **Override automatic
Azure Files performance** to supply provisioned v2 IOPS or throughput. Office tier, billing,
redundancy, and quota inherit Profile settings unless **Customize Office storage settings** is
selected. Turning overrides off exports automatic performance and inheritance, without changing
the template defaults.

The form checks the selected subscription and region's SKU inventory. It defaults to ZRS when
available and warns for LRS; when no matching SKU is available, an empty option requires a new
selection. Provisioned v2 availability checks do not fall back to legacy inventory or billing.
Office ZRS is checked against the effective Office tier, including inherited Profile redundancy.
Direct deployments default to `LocallyRedundant`; select `ZoneRedundant` explicitly if needed.

For Cloud Cache, select a remote region and existing Azure Files accounts, or select a remote NetApp
account, capacity pool, and volumes.
The deployment resolves selected NetApp volume IDs to SMB server FQDNs. Optional remote selections
must match the number of local accounts or volumes, in Profile-then-Office and shard order.
See [Cloud Cache operations](operate.md#cloud-cache-and-expansion).

For Azure NetApp Files, create an account, pool, and volumes; create a pool and volumes in an
existing account; or create volumes in an existing pool. An existing account needs a valid AD
connection. The add-on always creates new FSLogix volumes.

### Zero Trust Configuration

Select encryption, storage networking, monitoring, and recovery. Storage networking is hidden for
NetApp and independent of backup and the temporary VM network.

| Storage Network Access | Behavior |
| --- | --- |
| Private connectivity | Default: private endpoints enabled and public access disabled. |
| Public endpoint - restricted access | Allow selected IP/CIDRs, eligible service-endpoint subnets, or both; no private endpoint. |
| Public endpoint - unrestricted access | Public access from all networks; use only as a last resort. |
| Advanced configuration | Choose private endpoints and public access independently, including mixed access. |

Private endpoint and Azure Private DNS integration checkboxes default to selected. The IP/CIDR grid
accepts up to five entries. Restricted access needs at least one IP/CIDR or eligible subnet allowance.
Returning from Advanced to a preset replaces the custom choices.
The form exports service-endpoint subnets only for restricted public access and clears private
endpoint subnet and DNS outputs when the selected scenario does not deploy private endpoints.

The Storage access subnets selector lists only subnets with `Microsoft.Storage` in the storage region
or `Microsoft.Storage.Global`; other or unconfigured service endpoints are excluded. It starts with
no selections and remains visible while inventory loads. Entries are identified as
`VNETName | SubnetName`. The Azure Files private DNS selector defaults to the first
matching File zone in the selected DNS subscription; review the zone and resource group when several
match. An empty-value option appears when inventory is unavailable or empty.

Service endpoints use the public Storage endpoint, not a private IP. Private endpoint traffic is
independent of public allowlists and depends on DNS. Explicitly empty CLI allowlists deny unmatched
public traffic; trusted Azure service exceptions remain. See
[service endpoint subnet allowlists](../../reference/parameters.md#service-endpoint-subnet-allowlists)
and [public network access](../../reference/parameters.md#paas-public-network-access).
Configure backup connectivity independently; see [backup](backup.md).

### Temporary Deployment Resources

Select the VM subnet, size, and optional domain join when a helper is needed. The storage-account-key
path shows an information box instead and does not require VM network, subnet, size, or OU inputs.
Direct deployments can omit `deploymentVirtualMachineSubnetResourceId` on that path or when using an
externally managed helper. The add-on requires it when creating a helper.
For AD DS or Entra Domain Services, optional domain join is unchecked by default. NetApp hides the
checkbox and requires domain join. The Portal exposes a helper OU override for NetApp; other optional
joins reuse the storage OU. See [temporary deployment identity](identity.md#temporary-deployment-identity).

### Tags and Naming

Tags are per resource type, not inherited from the storage resource group. For example, select
`Microsoft.Storage/storageAccounts` to tag both Profile and Office accounts:

```json
"tags": {
  "value": {
    "Microsoft.Storage/storageAccounts": { "Workload": "FSLogix" }
  }
}
```

Private endpoints and newly created resource groups use their own tag bags. Existing remote accounts
and resource groups are not retagged. An existing host-pool selection applies its resource ID as
`cm-resource-parent` to newly created resources; shared and future-persona modes do not.

Generated Azure Files account prefixes use `fslpc` for Profile and `fsloc` for Office. Optional
individual overrides are limited to 13 characters so the two-digit index fits AD computer names;
blank overrides use generated names. Copy the
[Office separation example](../../../customer-examples/parameters/add-ons/fslogixStorage-office.parameters.json)
to `customer/parameters/` before customization.

## Parameter-file deployments

`storagePublicNetworkAccess` defaults to `Disabled`. When `storagePrivateEndpoint` is omitted, it
defaults to true for `Disabled` and false for `Enabled` or `EnabledWithRestrictions`. Explicit
values override that behavior; a private endpoint needs a subnet resource ID. Rebuild and republish
the template to use updated defaults.

For service-endpoint-only access, set `storagePublicNetworkAccess` to `EnabledWithRestrictions`
and supply `storageServiceEndpointSubnetResourceIds`. Enable the appropriate Storage service
endpoint on those existing subnets first. Explicitly setting `storagePrivateEndpoint` to true also
requires `storagePrivateEndpointSubnetResourceId`.

**Next:** [Operate FSLogix Storage](operate.md)
