[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Design
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](../reference/features.md) | [**Parameters**](../reference/parameters.md) | [**Compliance**](compliance/README.md) | [**BCDR**](bcdr.md)

# Design

This Azure Virtual Desktop (AVD) solution will deploy fully operational AVD hostpool(s) to an Azure subscription.

This page describes the Azure resource topology. See [Secure Endpoint Architecture](secure-endpoint-architecture.md)
for the control-layer, shared-responsibility, lifecycle, evidence, and AI access model implemented
through that topology.

## AVD client connectivity defaults

Standard and automated host pools default to `EnabledForClientsOnly` for remote-session
connections when AVD Private Link is selected. Session hosts must use private routes, while
authenticated clients, including BYOD without VPN, may use public routes. Newly managed
workspace feeds default to public access `Enabled`, alongside their feed private endpoint;
initial discovery remains public unless global Private Link is explicitly selected.

Existing shared workspaces default to host-pool-only private routes, preserving workspace
access settings. Selecting feed/global routes explicitly authorizes workspace networking
changes. Private-only clients are an explicit choice: set host-pool and feed public access
to `Disabled` only with client VPN/ExpressRoute connectivity and working private DNS.
Key Vault, storage, backup, and monitoring security defaults are independent and unchanged.
See [AVD Private Link](https://learn.microsoft.com/azure/virtual-desktop/private-link-overview).

## Design topics

- [Credentials and Key Vaults](credentials.md)
- [FSLogix architecture](fslogix-architecture.md)
- [Encryption keys](security-keys.md)
- [Identity](identity.md)
- [Resiliency configuration](resiliency-configuration.md)
- [Business continuity](bcdr.md)

## Naming and resource topology

The deployment utilizes the Cloud Adoption Framework naming conventions and organizes resources and resource groups in accordance with several available parameters:

- Persona Identifier (***identifier***): This parameter is used to uniquely identify the persona of the host pool(s). Each persona, or each group of users with distinct business functions and technical requirements, would require a specific host-pool configuration and thus we use the persona term to identify the host pool. For more information about personas see [User Personas | AVD Cloud Adoption Framework](https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/scenarios/azure-virtual-desktop/migrate-assess#user-personas).

- Host Pool Index (***index***): Deprecated and ignored. To run several host pools for one persona, include the number in the identifier, for example `hr01` and `hr02`.

- Naming Convention (`namingConvention`): An optional object parameter that controls how every resource in the deployment is named. The default value produces CAF-aligned names (`resourceType-avd-purpose-location`). The `purpose` component is a FederalAVD addition with no direct CAF equivalent — it disambiguates resources of the same type within a deployment. When customized, the engine assembles names from an ordered array of components (resourceType, purpose, location, workload, environment, freeform1, freeform2). See the **[Naming Convention guide](../reference/naming-convention.md)** for the full parameter schema, examples, and cross-solution alignment.

The authoritative naming policy and executable deployment naming logic are native
Bicep behind the single
[naming.bicep entry point](../../deployments/shared/modules/orchestration/naming/naming.bicep).
The public interface has six functions: `resourceNameForType`, `functionAppNames`,
`hostPoolNames`, `fslogixNames`, `sharedServicesNames` and `imageManagementNames`.
`resourceNameForType` accepts official Azure resource types without API versions,
not internal catalog keys. Ambiguous types require `context.namingVariant`:
`functionapp` for `Microsoft.Web/sites`, or `Desktop`/`RemoteApp` for
`Microsoft.DesktopVirtualization/applicationGroups`. The reverse lookup is derived
from the central type rules. Unsupported or missing selectors fail; bundles supply
their known variants internally. Names, hashes and abbreviation override keys are
unchanged. See the [resource naming interface](../reference/naming-convention.md#resource-naming-interface).
The shared sealed `namingConventionConfig` type defines optional settings and
supported component names. `customToken1`/`customToken2` are position-neutral
names for the existing freeform slots; old property and component spellings remain
aliases. Supplying conflicting alias values fails. No named preset selector is
provided until distinct layouts are agreed.
Networking accepts this same typed object; component order selects the layout.
Equivalent first/last component orders retain its generated names, while explicit
resource group, VNet and subnet names remain caller-owned.
Host pools, standalone FSLogix, Shared Services and Image Management call their
bundles directly; the library owns their location lookup and uniqueness seeds.
Policy data, role composition and resource-module helpers live in
[internal.bicep](../../deployments/shared/modules/orchestration/naming/internal.bicep);
its Bicep exports support repository-internal composition, not a public extension
contract. Internal roles are thin adapters to the same composer, formatter and
convention/type validators used by `resourceNameForType`. They retain explicit
role-specific purposes, casing/delimiters and workload exceptions; adapters do not
implement another naming engine. A new add-on can call the public generic API or
Function App bundle directly, without adding a role or adapter file. See the
[copyable quick start](../reference/naming-convention.md#add-on-developer-quick-start).
Stable resource hashes use one recipe: lowercased subscription, owning
resource group and full location. Cloud selects the region-abbreviation map,
but cloud, purpose, host-pool identifier, resource type and convention are not
hash inputs. Shared `sec` and `enc` vaults share a
suffix; their names do not depend on the consuming host pool. Image Management
and generated FSLogix storage prefixes use the same scope recipe with their
specialized readable patterns. Per-run build IDs, operation IDs and endpoint
shortening remain separate lifecycle identifiers.
This intentionally changes older generated hash-based names; there is no
automatic rename, resource adoption or data migration. Existing-resource IDs and
supported explicit names take precedence. Review the
[migration guidance](../reference/naming-convention.md#one-scope-one-hash) before redeployment.
Key Vault and Function App generation fails on overlength names instead of
silently truncating; explicit overrides are resolved first.
Standard host pools take an explicit `virtualMachinesLocation`, defaulting to
`controlPlaneLocation`.
Replacer uses the common Function App naming bundle, not a separate naming engine.
Portal forms use literal defaults and preserve user selections and host-pool
inheritance without a hidden policy snapshot. The publisher has explicit naming
defaults and purpose tokens. Pester checks both surfaces against the compiled
Bicep policy; no synchronization script or publication-time freshness gate is
required. Abbreviation and location catalogs remain shared JSON. Adding a deployment
naming role must not require unrelated form updates. Explicit names and
adopted-resource identities take precedence. See the
[shared naming contract and review](../../deployments/shared/modules/orchestration/naming/README.md#portal-and-deployment-boundary)
for ownership, naming constraints and the identifier-based API for new
add-ons. The generic API covers all 36 convention-named abbreviation types and
uses six-character hashes for globally named types and no hash for scope-local
types. VM resource names are distinct from Windows computer names.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/resource-groups-where-dark.png">
  <img alt="What gets created where: default resource-group names for identifier hr in USGov Virginia" src="../images/resource-groups-where.png">
</picture>

The table below lists what each group holds and when it is created. Example names assume these values:

- **identifier**: 'hr'
- **virtualMachinesLocation**: 'USGovVirginia' (must match the region of the session-host subnet)
- **controlPlaneLocation**: 'USGovVirginia'
- **namingConvention**: *(default — CAF convention)*

| Purpose | Resources | Example Name | Notes |
| ------- | :-------: | ------------ | ----- |
| Global Feed | global feed workspace | rg-avd-global-feed | Created only when a deployment creates the global-feed workspace: Shared Services with `manageGlobalAvdWorkspace` on and `globalAvdWorkspaceMode` set to `Create`, or a host pool with `avdPrivateLinkPrivateRoutes` set to `All` and no `existingGlobalFeedResourceId`. Update mode reuses the existing workspace's resource group. |
| Monitoring | Log Analytics Workspace<br>AVD Insights Data Collection Rule<br>Data Collection Endpoint | rg-avd-monitoring-va | One per session-host region. Created when monitoring is enabled and no existing workspace is supplied. |
| Operations | Combined Premium Key Vault for credentials and encryption<br>Recovery Services Vault (Azure Files backup, pooled host pools) | rg-avd-operations-va | One per session-host region; created only when a new Key Vault or Azure Files Recovery Services vault is needed. AVD Shared Services and standard or automated host pools create or reuse the shared vault through common orchestration. The FSLogix Storage add-on can adopt it for CMK. Consuming deployments register profile shares with the shared backup policy; Office shares are excluded. VM Recovery Services vaults for personal host pools remain per-host-pool resources in the Hosts resource group. |
| Control Plane | feed workspace<br>application groups<br>hostpools<br>scaling plans | rg-avd-control-plane-va | One per control-plane region. |
| Hosts | virtual machines<br>disk encryption set<br>Recovery Services Vault (VM backup, personal host pools only) | rg-avd-hr-hosts-va | One per identifier. Disk Encryption Set is created here when CMK is used for VM disks. Recovery Services Vault for VM backup is deployed here when `recoveryServices = true` on a personal host pool — one vault per host pool, not shared. |
| Storage | NetApp Storage Accounts<br>Storage Account(s)<br>storage encryption UAI | rg-avd-hr-storage-va | One per identifier; created only when FSLogix storage is deployed. Storage encryption User-Assigned Identity is created here when CMK is used for FSLogix storage. |
| Deployment | temporary deployment VM | rg-avd-hr-deployment-va | One per identifier; created only when the deployment needs a helper VM. The deployment deletes this group at the end of its run. |
| Image Management | Compute Gallery<br>artifact and build-log storage<br>managed identities | rg-avd-image-management-va | Created by Image Management. |
| Image Builds | image build VMs | rg-avd-image-builds-va | Created by Image Management by default. Image Build uses it when you pass its ID; otherwise each build creates a timestamped group. |

Shared Services can instead put Operations, Monitoring and a new AVD workspace into one existing resource group you name (`consolidatedResourceGroupName`); the global feed stays in its own group.

Standard and automated production host pools use the same regional Control Plane resource group
for all personas that share the control-plane subscription and naming convention. The persona
identifier distinguishes host pools, application groups, and scaling plans inside that group; it
does not appear in the group's purpose component. The dedicated PoC is the exception: its
resources remain in one persona-specific consolidated resource group.

When `existingFeedWorkspaceResourceId` is supplied, its resource group takes precedence over
the generated regional name. Both production deployments reuse that group without creating or
retagging it. Its subscription must match the target control-plane subscription: for standard
host pools, set `controlPlaneSubscriptionId` when it differs from the deployment subscription;
automated host pools use the deployment subscription. Keep the selected control-plane region
consistent with the workspace region.

Monitoring (Log Analytics, DCR and DCE), the combined credentials/encryption Key Vault, and FSLogix
Azure Files snapshot backup follow the storage/session-host region, not the control-plane
region. Standard and automated host pools create those shared resources in that region's
Monitoring and Operations groups, using the same naming rules as Shared Services deployed
in that region. The FSLogix Storage add-on uses the same shared `files` vault rule.
Key Vault regions are passed explicitly rather than inferred from resource group metadata.
The AVD host pool, workspace, application groups and scaling plan retain control-plane placement.

Existing resource IDs and supported explicit names retain their selection; these changes
do not relocate resources. With different host and control-plane regions, generated shared
resource names and Key Vault scope hashes now follow the host region. Review existing
deployments before redeployment rather than implicitly creating replacement shared services.
For an existing backup configuration, keep supplying the existing vault and policy IDs/names.
This correction does not move an existing vault or reassign protected storage automatically.
If changing vaults is required, use an approved operator transition; an Azure Files storage
account cannot be registered with two Recovery Services vaults simultaneously.

> **Resource group changes:** Changing the target resource group does not relocate existing
> resources. A different resource group produces different resource IDs and can create a second
> pool instead of updating the existing one.

Because the Monitoring and Operations resource groups are shared across all host pools in a region, costs for Log Analytics, Recovery Services Vaults, and Key Vaults cannot be attributed per host pool through Azure Cost Management alone. See [Chargeback for Shared Resources](chargeback.md) for query-based approaches that use the `cm-resource-parent` tags stamped on keys, protected items, and VMs.

The code is idempotent, allowing you to scale storage and sessions hosts, but the core management resources will persist and update for any subsequent deployments. Some of those resources are the host pool, application group, and log analytics workspace.

Both a personal or pooled host pool can be deployed with this solution. Either option will deploy a desktop application group with a role assignment. You can also deploy the required resources and configurations to fully enable FSLogix. This solution also automates many of the [features](../reference/features.md) that are usually enabled manually after deploying an AVD host pool.

For maintainers: see [docs/contribute](../contribute/README.md).

**Next:** [Plan overview](README.md).
