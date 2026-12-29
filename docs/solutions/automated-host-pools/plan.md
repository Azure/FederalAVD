[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Automated Host Pools
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Automated host pools: Plan

## Resource Group Placement

The portal form does not ask for resource group names. Like the standard host-pool deployment in
this repository, the automated deployment derives them from the selected naming convention:

- A new workspace uses shared, region-level production naming. Select an existing workspace when
  multiple host pools share it.
- For production reuse, set `existingFeedWorkspaceResourceId` to the Shared Services-owned
  workspace. The host pool and application group remain pool-specific resources rather than
  becoming owners of the workspace resource group.
- Session hosts are deployed to a generated, dedicated session-host resource group. That resource
  group is also the scope for session-host policy and RBAC, so unrelated virtual machines must not
  share it.
- Newly deployed FSLogix storage uses a generated storage resource group. Its temporary deployment
  VM and identity use a separate generated deployment resource group that is removed after storage
  configuration completes.
- Existing FSLogix storage remains in its current resource group and is referenced by resource ID.

Customize the generated names with the **Tags and Naming** step. Resource-group selection is not
currently exposed as a separate portal control.

Use `keyVaultNameOverride` for the complete name of a new combined Premium AVD vault. It replaces
the former role-specific name overrides. Existing credentials and encryption vaults remain
independently selectable by resource ID; this change does not rename existing vaults.

## Prerequisites

- An Azure Commercial subscription with the required resource providers registered.
- An existing session-host subnet. Associate any required NSG with the subnet through the
  networking deployment; the automated host-pool deployment does not attach an NSG to session-host
  NICs.
- An RBAC-enabled Key Vault, created by this deployment or adopted from an existing vault. Supply
  `VirtualMachineAdminUserName` and `VirtualMachineAdminPassword`, or equivalent secrets selected as
  portal overrides. The host-pool
  identity receives Key Vault Secrets User on this vault. The deployment uses versionless secret
  URIs so secret rotation does not require a template update. Enable Azure Resource Manager
  template deployment on the vault. Its network settings must either disable public access while
  allowing trusted Azure services (recommended), or allow public access from all networks so Azure
  Virtual Desktop can resolve the secret references.
- For AD DS or Entra Domain Services, the vault must also contain
  `DomainJoinUserPrincipalName` and `DomainJoinUserPassword`.
- When monitoring is enabled, an existing AVD Insights Data Collection Rule and optional Data
  Collection Endpoint if adopting existing monitoring; otherwise the deployment creates shared
  monitoring and its Data Collection Rule.
- When VM Applications are enabled, existing application versions in an Azure Compute Gallery.
  Each selected version must be replicated to the session-host region. Azure supports at most 25
  VM Applications per VM, one version of each application, 2 GB per application package, and 50 GB
  total across all application packages. FederalAVD artifact ZIPs can be published with the
  [VM Application publishing workflow](../../vm-applications.md) before this deployment.
- When PaaS private endpoints are enabled, endpoint subnets for Shared Services operations
  resources and FSLogix storage, plus the applicable Key Vault, Azure Files, Azure Backup, Blob,
  and Queue private DNS zone resource IDs.
- To register newly deployed FSLogix Azure Files shares for backup, either allow the orchestrator
  to create the Shared Services Recovery Services vault and policy or select existing resources in
  the session-host region.
- AVD Private Link requires endpoint subnets for each selected route. Optional automatic DNS
  integration uses `privatelink.wvd.microsoft.com` and, for initial discovery, the cloud's
  `privatelink-global.wvd.microsoft.com` private DNS zone.
- Ephemeral OS disks require a VM size whose selected cache or resource disk can hold the image OS
  disk. Ephemeral OS disks are local to the VM and are recreated when Azure Virtual Desktop
  replaces the session host.
- Start VM on Connect or dynamic autoscaling requires the object ID of the Azure Virtual Desktop
  service principal. Start VM on Connect assigns Desktop Virtualization Power On Contributor.
  Dynamic autoscaling assigns Desktop Virtualization Power On Off Contributor and Desktop
  Virtual Machine Contributor at subscription scope.
- Dynamically created session hosts currently require outbound HTTPS access to
  `wvdhpustgr0prod.blob.core.windows.net` so the service can deploy the AVD Agent.

The deploying principal needs permission to create subscription deployments, resource groups,
policy definitions and assignments, managed identities, and role assignments at every referenced
scope. Backup registration also requires permission to register the storage accounts and create
protected items in the selected Recovery Services vault.

## Session Host Availability

Automated host pools support Availability Zones when the selected VM SKU exposes zones in the
session-host region. The deployment stores the selected zones in ascending order regardless of the
order in the portal selection or parameter file. After session hosts exist,
Azure Virtual Desktop does not allow the zone list in Session Host Configuration to change. Where
Availability Zones are unavailable or unsuitable, select **Availability
Set** to create one managed Availability Set in the dedicated session-host resource group. The
deployment uses one resource-group-scoped Azure Policy `Modify` assignment to add that set before the Compute
resource provider processes each VM creation request.

The `Modify` evaluation does not submit that creation request as the policy assignment's
user-assigned identity. Azure Policy rewrites the in-flight request, and the principal that
submitted the VM request remains the caller. Live validation showed both initial Session Host
Management and create/delete autoscale VM creation using the host-pool managed identity. The policy
identity is used for remediation operations, not creation-time request mutation. The VM-creation
principal therefore needs access to every resource referenced by the resulting VM request.

Availability Zones and managed Availability Sets are mutually exclusive. Azure supports at most 200
VMs in one Availability Set. Session Host Update creates each replacement before deleting its
original VM, so the deployment requires the initial `sessionHostCount`, or the largest ramp-up or
ramp-down maximum from dynamic scaling schedules, plus `updateMaxVmsRemoved` to be no greater than
200. For example, the default update batch of one permits at most 199 active hosts. Availability Sets
also require `deleteOriginalVm: true`; otherwise retained original VMs permanently consume set
capacity. Failed VMs retained by `failedSessionHostCleanupPolicy` consume capacity as well and should
be included in operational headroom. The policy uses a `deny` conflict effect because Availability Set
membership is immutable after VM creation; requests where Azure cannot apply the set fail instead of
silently creating a host outside it. When required capacity exceeds 200 VMs, continue using the
automated host pool and select Availability Zones when supported, or select no infrastructure
redundancy. Availability Set capacity alone does not require switching to a standard host pool.

## Feature Parity with Standard Host Pools

The automated deployment uses Session Host Configuration for native VM creation and Azure Policy
for supported settings that the preview API does not expose. The following standard host-pool
capabilities are therefore available and are not feature gaps:

| Capability | Automated implementation |
| --- | --- |
| Availability Sets | Creates one managed Availability Set and uses a creation-time `Modify` policy assignment to place every host in it. The configured maximum plus update batch must not exceed 200. |
| OS disk size and guest partition expansion | The shared OS disk initiative modifies the VM request and deploys a separate Windows partition-expansion Run Command. |
| Encryption at host and accelerated networking | Policy modifies VM requests for host encryption. Accelerated networking targets NIC requests unless the payload identifies a private endpoint; other NICs are also in scope. Validate new host and private-endpoint NIC requests because Azure Policy evaluates the request payload. The portal form capability-gates the setting against the selected VM size and gallery image. |
| Guest Attestation integrity monitoring | Policy deploys the Guest Attestation extension for Trusted Launch and Confidential VMs. |
| AVD Insights monitoring | Policy deploys Azure Monitor Agent and associates the selected DCR and optional DCE. |
| FSLogix configuration and storage | The deployment composes the shared FSLogix module before host creation, then policy configures the session hosts. |
| FSLogix Azure Files backup registration | Shared Services creates or adopts the Recovery Services vault and Azure Files snapshot backup policy, then newly deployed shares are registered. |
| Disk Encryption Set and managed-disk network isolation | The DES is created before the temporary deployment helper and directly encrypts its OS disk. Policy injects the same DES into service-created session hosts and disables managed-disk public and export access when selected. |
| Ordered private customizations | Policy attaches the artifact identity and runs provisioning-time configuration or bootstrap actions from the private artifact source in input order. This is not the preferred path for independently installable applications. |
| Compute Gallery VM Applications | Preferred runtime delivery for software with an independent lifecycle. Select up to 25 Gallery application version references and their installation order. References can pin a specific version or use `latest`. One resource-group-scoped policy assignment maintains the complete ordered array on every session host. |

The remaining feature parity gaps are explicit boundaries of the automated management model:

| Standard host-pool capability | Automated-host boundary or alternative |
| --- | --- |
| Azure Dedicated Hosts | The preview API does not expose dedicated host or host-group placement. Use the standard host-pool deployment when physical host isolation is required. |
| IPv6 NIC configuration | Azure Virtual Desktop creates the NIC and its IP configurations. Policy cannot safely add the standard template's optional IPv6 configuration. |
| Session-host VM, OS disk, and NIC naming | Native Session Host Management accepts only a VM name prefix. Azure Virtual Desktop owns the resulting VM, OS disk, and NIC names, so the standard deployment's `SHNAME` naming patterns, starting index, and index padding cannot be applied. FederalAVD-created supporting resources still use the shared naming module. |
| Personal host pools and hibernation | Automated Session Host Management is limited to pooled host pools. Use the standard deployment for personal desktops and their hibernation workflow. |
| GPU extension auto-detection | Bake GPU drivers into the image or supply the required driver installation as an ordered private customization. |

Some differences are deployment-workflow boundaries rather than missing session-host features:

| Standard deployment workflow | Automated deployment workflow |
| --- | --- |
| Create or select one shared credentials/encryption Key Vault | The orchestrator uses Shared Services to create one combined vault or adopt existing production vaults. Role-specific inputs can reference the same resource. |
| Create or select the monitoring stack | The orchestrator uses Shared Services to create shared monitoring or adopt an existing AVD Insights DCR, Log Analytics workspace, and DCE. |
| Create or select a Recovery Services vault and configure backup | The orchestrator uses Shared Services to create or adopt the shared FSLogix vault and policy, then the core registers newly deployed shares. Service-managed pooled VMs are replaceable and are not individually backed up by this deployment. |

See the policy module's [capability matrix](../../../deployments/automatedHostPools/policy/README.md#capability-matrix) and
[complete parity boundary](../../../deployments/automatedHostPools/policy/README.md#complete-parity-boundary) for implementation details.

**Next:** [Deploy](deploy.md).
