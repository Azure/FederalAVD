[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Automated Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Automated host pools: Reference

## How it works

The subscription-scoped `automatedHostPool.bicep` is the published entry template. It composes
AVD Shared Services and directly deploys pool-specific resources, including a pooled host pool using
Session Host Configuration (`managementType: Automated`), in one flattened template. The published
ARM template is `deployments/automatedHostPools/automatedHostPool.json`.

Automated host pools require the `Microsoft.DesktopVirtualization/hostPools@2025-11-01-preview` API.
See [Automated Host Pool PowerShell Scripts](../../../deployments/automatedHostPools/scripts/README.md)
for solution-owned scripts and the distinction between automated and directly managed session-host
initialization.

`automatedHostPool.bicep` follows the standard host-pool orchestration model:

1. Calls Shared Services to create the AVD workspace or explicitly manage feed/global Private Link
  on an existing workspace, plus monitoring, Key Vaults, and shared FSLogix backup resources. An
  existing workspace selected with `None` or `HostPool` private routes bypasses this workspace PUT
  and is updated only by the later application-group association. New workspaces use shared naming
  so they can be reused across host pools.
2. Resolves the effective Shared Services resource IDs before deploying pool-specific resources.
3. Resolves names and creates or reuses the shared regional control-plane resource group, plus
  the pool-specific session-host, storage, and deployment-helper resource groups.
4. Starts Azure Virtual Desktop service-principal RBAC, the always-deployed temporary deployment
  helper, and FSLogix
  customer-managed-key resources as soon as their scopes exist. Independent preparation continues
  while RBAC completes.
5. After service-principal RBAC completes, creates the pooled automated host pool, application
  group, workspace association, host-pool connection Private Link endpoint, and dynamic scaling
  plan as one control-plane phase.
6. Grants the host-pool managed identity access to the host, network, image, credential-vault, and
  host-pool scopes, waits 90 seconds for Azure RBAC propagation, then creates
  `sessionHostConfigurations/default`.
7. Creates `sessionHostManagements/default` without a provisioning request, which is the API's
  zero-host state. The API does not accept an explicit `instanceCount: 0`.
8. In parallel, deploys optional FSLogix storage, creates or adopts the shared Recovery Services
  vault and Azure Files backup policy when backup is enabled, registers newly created shares, and
  deploys the policy/RBAC
  required for settings the native service does not expose. Policy definitions, assignments, and
  RBAC are deployed before VM creation; policy evaluation and guest remediation remain
  asynchronous.
9. Updates `sessionHostManagements/default` with the requested `instanceCount` only after the
  zero-host resource, storage-dependent policy inputs, and policy assignments are ready.
10. Removes the temporary deployment helper and its resource group after final session-host
  provisioning is submitted.

Shared monitoring (Log Analytics, DCR and DCE), the combined credentials/encryption Key Vault, and the
Azure Files Recovery Services vault follow the FSLogix storage/session-host `location`, not
`controlPlaneLocation`. Their shared Monitoring and Operations groups and generated names
use that same host region, matching Shared Services deployed there. Only AVD control-plane
resources retain `controlPlaneLocation`. Existing selections do not relocate resources or
re-register protected storage.

### Session Host Configuration Script

The automated-host-pool policy uses
`scripts/Initialize-SessionHost.ps1`. This deployment-owned script configures the time zone,
FSLogix, local policy, Defender exclusions, and OS partition expansion. It does not install or
register the AVD Agent because Azure Virtual Desktop performs agent provisioning for automated
session hosts. The directly managed host-pool solutions continue to use the shared initializer,
which includes AVD Agent installation and registration.

## Paired Profile and Office Azure Files accounts

The Portal naming step exposes independent **Custom Profile Storage Prefix** and **Custom Office
Storage Prefix** controls, mapped to `fslogixProfileStorageAccountNamePrefix` and
`fslogixOfficeStorageAccountNamePrefix`. Blank uses the corresponding naming-convention prefix.
Office prefixes use 3-13 lowercase alphanumeric characters and must differ from Profile prefixes;
both roles receive the same shard indices. Preserve existing prefixes when updating a deployment.

`ProfileOfficeContainer` and `CloudCacheProfileOfficeContainer` create a distinct Office account
for every Profile shard. New generated names use the `fslpc` (Profile) and `fsloc` (Office) role
prefixes with the same index; explicit naming overrides remain available. Both roles use the same
ordered user-group mapping, private endpoint and identity preparation, and independent CMK keys.
`fslogixLocalProfileStorageAccountResourceIds` contains only local Profile accounts;
`fslogixLocalOfficeStorageAccountResourceIds` contains only local Office accounts. Local outputs
report created or adopted accounts; corresponding remote Profile and Office outputs report the
supplied remote accounts.
The policy stage records local and remote account names in host resource-group lifecycle tags
`fslLocalProfileStorageAccountNames`, `fslRemoteProfileStorageAccountNames`,
`fslLocalOfficeStorageAccountNames`, and `fslRemoteOfficeStorageAccountNames`. Each tag contains
the role's ordered JSON array of names, preserving the configuration shard index for Portal defaults.

| Office setting | Default | Meaning |
| --- | --- | --- |
| `fslogixOfficeStorageTier` | `Inherit` | Profile tier, or explicit `Standard`/`Premium` |
| `fslogixOfficeStorageRedundancy` | `Inherit` | Profile redundancy, or explicit `LocallyRedundant`/`ZoneRedundant` |
| `fslogixOfficeShareSizeInGB` | `0` | Profile quota, or a positive Office quota in GB |

These settings affect newly deployed Azure Files Office storage only, not Azure NetApp Files or
existing accounts. Backup enrollment is **Profile-only**; Office accounts and shares are never
registered by this deployment.

The Portal defaults new Azure Files storage to **Premium (SSD) + Provisioned v2**. Bicep omission
retains backend `AzureFiles`, Profile media `Premium`, `LocallyRedundant`, 100 GiB and `Legacy` billing defaults.
`fslogixProfileStorageBillingModel` accepts `Legacy` or `ProvisionedV2` (default `Legacy`);
`fslogixOfficeStorageBillingModel` accepts those plus `Inherit` (default), which uses Profile billing.
Legacy Standard is HDD pay-as-you-go `StorageV2`; legacy Premium is SSD provisioned-v1 `FileStorage`.
V2 uses `FileStorage` with `StandardV2_LRS/ZRS` (HDD) or `PremiumV2_LRS/ZRS` (SSD).
Only LRS/ZRS are offered; verify target subscription/region SKU availability. There is no separate
Commercial-only gate for storage billing (the automated host-pool service itself still requires Commercial).

The same nonnullable interface is used by standard host pools and the storage add-on:
`fslogixStorageService` selects only `AzureFiles` or `AzureNetAppFiles`;
`fslogixProfileStorageTier` selects Azure Files media, and `fslogixNetAppServiceLevel` independently
selects NetApp `Standard`/`Premium` service level (default Premium). The sole Profile quota and
redundancy inputs are `fslogixProfileShareSizeInGB` and `fslogixProfileStorageRedundancy`.
`fslogixProfileStorageAccountNamePrefix` accepts blank for generated naming, including
`namingConvention.fslogixProfileStoragePrefix`. Old tuning aliases and composite backend/tier values
are removed. Existing account inputs use only the explicit
`fslogixExistingLocalProfileStorageAccountResourceIds` and
`fslogixExistingRemoteProfileStorageAccountResourceIds` arrays; generic account-ID aliases are removed.
The Portal exports canonical spellings only. Shared authentication, groups, count and index are unchanged.
Profile media is ignored with NetApp, NetApp service level is ignored with Azure Files, and nondefault
Azure Files billing, performance, redundancy and Office tuning is rejected with NetApp. NetApp uses
the Profile quota for both volumes. Explicit null tuning values are not accepted.

The canonical account policy uses definition
`avdSessionHostConfiguration-ProfileAccounts-DeployIfNotExists` and assignment
`avd-sh-config-profile`. Existing deployments require retirement of the legacy assignment and
renaming saved inputs/naming keys before redeployment; tags then refresh to the canonical names.
See [contract and policy migration](../../plan/architecture.md#consumer-contract-migration-and-consistency).

`fslogixProfileProvisionedIops`, `fslogixProfileProvisionedThroughputMiBps`,
`fslogixOfficeProvisionedIops`, and `fslogixOfficeProvisionedThroughputMiBps` default to `0`:
each role calculates recommended performance from its own quota, rather than copying Profile
performance into Office. Explicit nonzero performance requires v2. V2 quota is 32–262144 GiB;
legacy maximum is 102400 GiB (Premium minimum 100 GiB). V2 SSD permits 3000–102400 IOPS /
100–10340 MiB/s and HDD permits 500–50000 IOPS / 60–5120 MiB/s. No account SKU conversion or
data migration is performed. Microsoft
[recommends SSD for virtual desktop workloads, including Cloud Cache](https://learn.microsoft.com/azure/storage/files/virtual-desktop-workloads);
existing Standard selections remain supported without silently changing customer billing or tier.

When `deployFSLogixStorage` is false, provide `fslogixExistingLocalOfficeStorageAccountResourceIds`
alongside the existing local Profile IDs. For remote Cloud Cache storage, provide
`fslogixExistingRemoteOfficeStorageAccountResourceIds` alongside the remote Profile IDs. Each Office
array must have the same count and shard order as its corresponding Profile array, and all role
accounts must be distinct. Profile-only layouts require empty Office arrays. Invalid pairs fail
deployment or initialization rather than falling back to Profile accounts.

This is not a data migration: selecting a new account does not move, copy or automatically replace
existing containers. Plan migration and rollback separately, retaining existing resource IDs/names
where appropriate. The policy still checks successful provisioning of the named
`ConfigureSessionHost` Run Command; updating these inputs does not force already-compliant hosts
to rerun initialization. Validate new/replaced hosts and user sign-in, SID-to-shard mapping, local
and remote Cloud Cache failover, and Profile-only backup registration before production rollout.

When creating a workspace, production control-plane resources share one resource group per
control-plane region and naming convention, not one per persona. For example, the default convention places the `admin` and
`finance` host pools in `rg-avd-control-plane-eus` when their control-plane region is East US.
Host pools, application groups, and scaling plans still have persona-specific names; session-host
and storage resource groups remain persona-specific. Only the dedicated standard PoC deployment
uses its persona-specific consolidated resource group.

> **Resource group changes:** Changing the target resource group does not relocate existing
> resources. A different resource group produces different resource IDs and can create a second
> host pool instead of updating the existing one.

The core updates the existing workspace only to append its application-group reference and
preserves the workspace location, tags, friendly name, description, public-network setting, and
other application-group references. Deploy host pools that register to the same workspace
serially: concurrent read-modify-write updates can lose a reference.

Shared naming, AVD resources, FSLogix, Key Vault RBAC, and generic role-assignment modules are reused
rather than copied. Resources created by FederalAVD, including FSLogix storage, private endpoints,
customer-managed keys, and Disk Encryption Sets, use the same naming formulas as a standard host
pool with equivalent naming inputs.

For Microsoft Entra joined hosts, application-group assignments grant users access to the desktop.
The additional resource-group-level `Virtual Machine User Login` assignment used by the standard
host-pool deployment is not required for host pools using Session Host Configuration, so the
automated deployment does not create it.

## Identity and FSLogix sharding

FSLogix `ShardOSS` requires supported AD-domain-joined session hosts. `EntraKerberos-Hybrid`
describes synchronized users on Entra-only joined hosts; use `ShardPerms`, not OSS. Entra Domain
Services OSS is eligible in the forms and backend but is untested in a live deployment. Cloud Cache
with `ShardPerms` is rejected; use `None` or supported OSS configuration instead. Entry-template,
policy-assignment, and remediation guards reject unsupported requests. These guards do not force a
previously successful configuration Run Command to execute again.

The automated host-pool implementation automatically uses per-share Azure RBAC for Entra Kerberos
group restrictions. For `EntraKerberos-Hybrid`, its deployment VM does not resolve AD group SIDs
and does not require domain-controller line-of-sight or lookup credentials. Azure Files with AD DS
applies selected groups through per-share Azure RBAC; Entra Domain Services applies group NTFS ACLs;
Azure NetApp Files uses its NTFS workflow. See [the OSS identity boundary](../../reference/features.md#object-specific-settings-and-session-host-identity).

For Entra-joined hosts, **Enable Microsoft Entra Kerberos ticket retrieval** sets the client policy
independently of FSLogix. It supports Entra Kerberos workloads and the partial-TGT exchange for
synchronized users accessing on-premises AD resources. It does not create or publish the Entra
Kerberos server object; the domain must already have that object, supported domain-controller
updates, synchronized identity attributes, and network line-of-sight. `LoadCredKeyFromProfile`
remains separate and is applied only when FSLogix profile roaming is configured, so Entra credential
and software private-key material follows the loaded profile.

## Identities and RBAC

The deployment uses three identities for different operations:

| Identity | Role and scope | When assigned |
| --- | --- | --- |
| Host-pool managed identity | Desktop Virtualization Virtual Machine Contributor on the session-host resource group, network resource group, selected image resource group, and host pool | Always; the image scope is added only for a Compute Gallery image |
| Host-pool managed identity | Key Vault Secrets User on the credentials Key Vault | Always |
| Azure Virtual Desktop enterprise application | Desktop Virtualization Power On Contributor, or Power On Off Contributor plus Desktop Virtualization Virtual Machine Contributor, at subscription scope | Start VM on Connect or dynamic autoscaling, respectively |
| Azure Virtual Desktop enterprise application | Key Vault Secrets User on the credentials Key Vault | Dynamic autoscaling only, for session hosts created by the scaling plan |
| Host-pool managed identity and Azure Virtual Desktop enterprise application | Reader on the created Disk Encryption Set | Host-pool identity whenever a DES is created; enterprise application additionally when dynamic autoscaling is enabled |
| Policy user-assigned identity | VM, network, tag, monitoring, managed-identity, and disk permissions required by the enabled post-provisioning policies | Always created; optional permissions are assigned only when their features are enabled |

The host-pool managed identity is what Azure Virtual Desktop uses for Session Host Management
operations and their credential secrets. It is required even when no scaling plan is deployed.
The tested create/delete autoscale path submitted its Compute VM creation request as this same
host-pool managed identity. The Azure Virtual Desktop enterprise application still requires the
documented scaling-plan orchestration roles, and the deployment grants its dynamic-scaling access
before the plan is enabled.

## Encryption and Storage Network Access

The portal form follows the standard host-pool control layout: Encryption at Host is configured on
the Session Hosts page, while disk and FSLogix storage key management are configured on the Zero
Trust Configuration page. Customer-managed disk encryption deploys a Disk Encryption Set and
customer-managed FSLogix encryption configures the new Azure Files storage accounts. The entry
creates at most one Premium AVD vault and one vault private endpoint. New credentials and CMKs
share that vault. Existing credentials and encryption vault IDs remain independently selectable,
and direct deployment parameters can supply separate existing CMK vaults for the consumers.
There is one retention input and one complete-name override. See the
[unified contract and parameter migration](../../plan/architecture.md#existing-and-newly-created-key-vaults).

The automated entry orchestrator routes Key Vault ownership through Shared Services. For
production customer-managed encryption, create the shared encryption Key Vault through the
orchestrator or select an existing encryption vault. The deployment creates the disk
encryption key and Disk Encryption Set.
The Bicep default is `PlatformManaged`; the portal form defaults to `CustomerManagedHSM` for
Confidential VMs and `PlatformManagedAndCustomerManagedHSM` for other security types.

The form offers **Private connectivity** (default), **Public endpoint with service endpoints**,
and **Unrestricted public connectivity** (not recommended).
Private creates new PaaS endpoints with public access
Disabled, using one common subnet and DNS subscription. Public enables public access without
private endpoints or allowlists; authentication is still required.

Restricted requires at least one Azure Files subnet for new storage and defaults to the eligible
session-host subnet. Keep it selected; the omission warning is advisory if another subnet is
selected. Key Vault client subnets are optional. Restricted and Public permit unrestricted Backup
vault public access without a private endpoint. IP/CIDR rules and independent service controls
remain available in parameter files.

`storagePublicNetworkAccess` and `keyVaultPublicNetworkAccess` independently accept Disabled
(default), EnabledWithRestrictions, or Enabled; `backupPublicNetworkAccess` accepts Disabled/Enabled.
The preset exists only in the form, not the deployment contract. `deployPrivateEndpoints`
defaults true for new Key Vault/Backup endpoints; `fslogixPrivateEndpoint` defaults true for
new Azure Files. The common Portal subnet populates `operationsPrivateEndpointSubnetResourceId`
and `fslogixPrivateEndpointSubnetResourceId` as applicable. Required placement never falls
back to `virtualMachineSubnetResourceId`. Existing resource networking remains owner-managed.

The flat DNS inputs are `azureFilePrivateDnsZoneResourceId`, `azureKeyVaultPrivateDnsZoneResourceId`,
`azureBackupPrivateDnsZoneResourceId`, `azureBlobPrivateDnsZoneResourceId`, and
`azureQueuePrivateDnsZoneResourceId`. The **Integrate private DNS zones** checkbox controls
all namespaces, including Backup. Unchecked hides and clears the subscription/zone selectors
and exports `backupPrivateDnsZoneIntegration: false`; endpoints remain enabled and require
external DNS. The parameter defaults true, retaining the Backup zone requirement unless opted out.
Hidden/inactive PaaS subnet and zone values export empty strings.
AVD defaults to private host/feed routes for new feed workspaces and host-only private routes
for adopted feeds. Set `avdPrivateLinkPrivateRoutes: None` explicitly for public parameter-file
deployments. New monitoring defaults to existing AMPLS attachment in the form; the entry accepts
`azureMonitorPrivateLinkScopeResourceId` and disables workspace ingestion/query and DCE public
access when supplied. Adopted monitoring remains owner-managed.

`storageServiceEndpointSubnetResourceIds` and `keyVaultServiceEndpointSubnetResourceIds` are
optional empty-default string arrays forwarded to existing shared modules. Applicable service
endpoints must already exist, and selected host/helper subnets are never implicitly authorized.
The entry also exposes `storagePermittedIPs`, `keyVaultPermittedIPs`, `keyVaultPrivateEndpoint`,
`backupPrivateEndpoint`, `keyVaultPrivateEndpointSubnetResourceId` and
`backupPrivateEndpointSubnetResourceId`. Public policies and endpoint flags are independent;
service-specific inputs override the common endpoint/subnet defaults. Azure Files retains
`fslogixPrivateEndpoint` and `fslogixPrivateEndpointSubnetResourceId`. Export the form parameters,
edit advanced inputs and deploy/redeploy this same template. See the
[advanced inputs and migration example](../../reference/parameters.md#standard-host-pool-networking).

Use [Shared Services](../../../deployments/sharedServices/README.md) or the [FSLogix Storage add-on](../../../deployments/add-ons/fslogixStorage/README.md)
when a separate/shared owner lifecycle is wanted, not merely for advanced networking. Pass its Profile and
applicable Office account outputs to the matching `fslogixExistingLocal*StorageAccountResourceIds`
inputs; preserve shard order and supply remote arrays separately when using Cloud Cache.
Adopting storage does not modify its networking or add host subnets to its allowlists. Simple resources,
including eligible CMK resources, can still be created inline. Automated has no Disk Access
endpoint workflow; `disableManagedDiskPublicNetworkAccess` remains an independent policy setting.

Automated Host Pools do not show the VM-recovery networking InfoBox: their Azure Files snapshot
backup/restore does not require vault private endpoints, even when a Recovery Services vault is created.
See [Microsoft's workload-specific guidance](https://learn.microsoft.com/en-us/azure/backup/backup-azure-private-endpoints-concept#recommended-and-supported-scenarios).
Storage networking and authorization requirements still apply. Verify the actual backup and
restore workflow for your cloud and configuration.

AVD retains independent `hostPoolPrivateEndpointSubnetResourceId`,
`workspaceFeedPrivateEndpointSubnetResourceId`, `globalFeedPrivateEndpointSubnetResourceId`,
`avdPrivateDnsZoneResourceId`, and `globalFeedPrivateDnsZoneResourceId` inputs.
The separately overridable AVD DNS subscription defaults to active PaaS DNS, otherwise Basics.
Route choices, public-access controls and global-feed reuse are unchanged.

## Image Versions

Marketplace images require a concrete `imageVersion`. The Session Host Configuration API uses
`marketplaceInfo.exactVersion` and does not accept the `latest` sentinel supported by ordinary VM
image references. The portal form lists the versions available for the selected region, publisher,
offer, and SKU. Parameter-file deployments must provide one of those regional versions.

Compute Gallery images continue to use the selected gallery image-version resource ID.

## Ephemeral OS Disks

Set `useEphemeralOsDisk` to `true` and select `CacheDisk` or `TempDisk` with
`ephemeralOsDiskPlacement`. The Compute SKU capability reports temporary-disk support as
`ResourceDisk`, but the AVD Session Host Configuration API requires `TempDisk`; the portal form
performs this translation. The template sends `diffDiskSettings.option: Local` through Session Host
Configuration. During the AVD preview, the portal form displays a read-only Standard SSD OS disk
type and submits `StandardSSD_LRS`; it ignores persistent-disk expansion by submitting
`diskSizeGB` as `0`. The source image OS disk size, plus the 1 GiB VM guest-state reservation for
Trusted Launch or Confidential VMs, must fit the selected VM size's cache or resource-disk
capacity. Data that must survive host replacement belongs in FSLogix or another durable service.

Ephemeral OS disk session hosts cannot be deallocated. Autoscaling is optional. This solution only
offers dynamic create/delete autoscaling and does not offer a power-management-only scaling-plan
selection. Do not attach a separate power-management-only scaling plan to the host pool. If dynamic
autoscaling is used, follow Microsoft's
[Dynamic Autoscaling recommendations for ephemeral OS disks](https://learn.microsoft.com/en-us/azure/virtual-desktop/deploy/session-hosts/ephemeral-os-disks?tabs=portal#dynamic-autoscaling-recommendations):
set `deployDynamicScalingPlan` to `true`, and set both `rampUpMinimumHostsPct` and
`rampDownMinimumHostsPct` to `100` in every `dynamicScalingSchedules` entry. Together, those two
schedule settings keep the minimum percentage of active hosts at 100% in every phase, making
autoscale create and delete hosts instead of attempting to start and deallocate them.
