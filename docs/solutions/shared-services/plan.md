[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Shared Services

Choose independently owned resources and their consumer inputs before deployment. The entry
template runs at subscription scope.

## Deployment order

Use the required steps only: optional Networking → Shared Services when needed → optional Image
Management and Image Build → Host Pool. Deploy the encryption vault before Image Management
using customer-managed keys (CMK). An automated host pool can create its own credentials vault
unless an enterprise-owned shared vault must exist first.

Deploy monitoring before resources governed by `DeployIfNotExists` diagnostic policies that require
an existing workspace. Deploy a Recovery Services vault and policy before consumers that register
Azure Files shares. See [automation dependencies](../../operate/automation-pipelines.md).

Shared Services configures advanced Key Vault networking, not FSLogix storage access. Full host-pool
forms support Restricted and Advanced Azure Files networking inline. Use the
[FSLogix Storage add-on](../../../deployments/add-ons/fslogixStorage/README.md) for a separate
storage lifecycle, then select existing storage in the host pool. Adoption does not change storage ACLs.

## Permissions

The deployment identity must be able to:

- Create subscription deployments and resource groups in the operations subscription.
- Create the selected Key Vault, monitoring, Recovery Services, private endpoint, and
  diagnostic-setting resources.
- Deploy monitoring resources into the selected monitoring subscription, when different.
- Associate the workspace and DCE with an existing Azure Monitor Private Link Scope (AMPLS), when
  selected.
- Use and join the selected private endpoint subnet and private DNS zones.
- Read selected virtual networks so endpoint and new global-workspace locations are taken from the
  actual VNet, including when feed and global endpoints share one deduplicated VNet reference.

Downstream CMK deployments create keys in the encryption Key Vault. See
[Key Vault roles](../../reference/custom-roles.md#key-vault-roles) for deployment and administrator access.

## Private connectivity

When a new Key Vault or Backup private endpoint is enabled, provide
`privateEndpointSubnetResourceId` for an existing private endpoint subnet without service
delegations. Provide cloud-appropriate private DNS zones:

- Key Vault: `privatelink.vaultcore.azure.net` or the cloud-specific equivalent.
- Azure Backup: `privatelink.<region>.backup.windowsazure.com` or the cloud-specific equivalent.
- Blob: `privatelink.blob.<storage-suffix>`.
- Queue: `privatelink.queue.<storage-suffix>`.

The guided form filters existing networks and zones. The template does not create VNets, subnets,
private DNS zones, AMPLS private endpoints, or DNS links. Vaults use the Shared Services region;
private endpoints use the parent VNet region, which can differ. A Backup vault without a private
endpoint needs no endpoint subnet or VNet lookup.

Configure reachable Key Vault DNS for private clients; its DNS zone group is optional. When
creating a Backup vault with its private endpoint and DNS integration enabled, provide all three
Backup, Blob, and Queue zone IDs. Disable Backup DNS integration only when external DNS is configured.
Existing or adopted resources and monitoring-only deployments need no new Operations subnet;
adopted resources are not reconfigured.

## Key Vault and network access

The shared Premium vault uses Azure RBAC authorization, permits ARM template deployment, and is
enabled for disk encryption. Shared Services does not grant administrators or downstream deployment
identities broad data-plane access. Consumers still require their documented identity, RBAC setup,
and authorized network path. CMK use enforces soft delete and purge protection; downstream CMK
deployments create encryption keys. See [Key Vault roles](../../reference/custom-roles.md#key-vault-roles).

Credential inputs are optional and written only to a newly created vault. Omitted values do not
create empty secrets. Supply credentials as secure deployment parameters or populate the vault
through an approved secrets-management process. Do not commit secret values to parameter files.

The form asks whether the new vault will support current or planned customer-managed keys. Yes
restricts soft delete and purge protection to Enabled and forces both submitted values to true,
including after switching from a non-CMK selection. No allows purge protection to be Enabled or
Disabled. Soft delete remains Enabled for new vaults. Once enabled, neither protection can be disabled.

Parameter files can select public access independently of private endpoints. `Disabled` retains
supplied IP rules. `EnabledWithRestrictions` disables public access when both the subnet list and
nonblank IP allowances are empty, or enables deny-by-default restricted access when either has rules.
`Enabled` allows all networks. Explicit `Auto` infers public access and firewall behavior from the
private endpoint and configured rules.

With `Auto`, private endpoints without IPs or subnet rules disable public access; IP or subnet rules
enable restricted access; without endpoints or rules, all networks are allowed. See the
[shared access-mode contract](../../reference/parameters.md#paas-public-network-access).
Supported trusted-service operations retain the AzureServices bypass, including with public access
disabled; arbitrary VM, helper, or administrator access still needs an authorized network path.
See [Microsoft trusted-service guidance](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints#grant-access-to-trusted-azure-services).

For explicitly public access without a private endpoint, set `privateEndpoint: false` and
`keyVaultPublicNetworkAccess: Enabled`, or `EnabledWithRestrictions` with approved sources.
Set `backupPrivateEndpoint: false` and `backupPublicNetworkAccess: Enabled` for a public Backup
vault. Recovery Services supports Enabled/Disabled public access, not IP or subnet firewall allowlists.
`backupPrivateEndpoint` independently defaults to `true`.

Use explicit `Auto` when endpoint-and-rule inference is intended. Review customer parameter files
before redeployment: IP/subnet allowlists alone do not enable Key Vault public access when the
access mode is `Disabled`.

## AVD workspaces and feeds

Shared Services can create a workspace in a dedicated AVD control-plane resource group or update
an existing workspace. Update preserves application group references, name, location, resource
group, tags, friendly name, and description. Workspace public access and feed/global Private Link
are managed only when selected; otherwise existing settings are preserved.

Feed and global-feed subnets are independent of Operations and can be in different subscriptions,
resource groups, regions, or the same VNet. Shared Services reads and deduplicates selected VNets;
a new global-feed workspace uses the global endpoint VNet location. Global management can be
selected independently of the regional workspace. The global workspace is submitted with public
access `Enabled`, because Azure Virtual Desktop ignores private-only access for the workspace
owning the `global` subresource.

Endpoints use deterministic names; differently named existing endpoints remain separately owned.
Serialize host-pool deployments registering application groups to a shared workspace: each
performs a read-modify-write and concurrent registrations can overwrite references.

## Backup, monitoring, and cost

The optional FSLogix Recovery Services vault holds backup policy and metadata; snapshot data
remains in each Azure Files account. Consumers register eligible storage accounts and shares.
`office-containers` are not enrolled; only profile shares are protected for standard layouts.
Existing Office protected items must be stopped through the approved backup-management process
because incremental deployments do not remove them. Azure NetApp Files is not protected by this
Azure Files policy.

Optional monitoring deploys a workspace, AVD Insights DCR, and DCE, possibly in another subscription.
An existing platform-managed AMPLS can be attached; the platform owns its access modes, private
endpoint, DNS, and name resolution. Each session host uses its own system-assigned identity for
Azure Monitor Agent. See [monitoring](monitor.md).

Vaults, monitoring ingestion, endpoints, and backup can incur charges. Choose only required
resources and consult the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/).
Verify regional and cloud availability; transfer required templates and dependencies through
the approved process for air-gapped clouds.

**Next:** [Deploy Shared Services](deploy.md).
