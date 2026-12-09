[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

# Parameters Reference

Parameter documentation lives alongside each deployment template. Find the section for your solution below.

FSLogix `ShardOSS` and nonempty `fslogixOSSGroups` require supported domain-joined session hosts.
Current `EntraKerberos-Hybrid` means hybrid users on Entra-only joined hosts, so use `ShardPerms`
instead. Parameter-file and policy-remediation guards reject unsupported OSS requests explicitly.
See [the OSS identity boundary](features.md#object-specific-settings-and-session-host-identity).

The [Image Validation parameter reference](../deployments/add-ons/imageValidation/README.md#parameters)
covers shared infrastructure naming and complete name overrides, explicit VM/resource-group
names, existing/new group selection, existing image-version and credentials inputs,
VM network/security settings, artifact customizations, and resource-type tags.
Image Validation builds its own runtime settings; it does not expose an additional
app-settings parameter.
Its `createResourceGroup` parameter defaults to `true` for compatibility; set it
to `false` to adopt an existing group without modifying its location or tags.
The Portal sets this flag from the group selector.

The [FSLogix Profile Management configuration reference](../deployments/add-ons/fslogixProfileManagement/readme.md#configuration-and-permissions)
covers `fileShareName` (compatibility default `profilecontainers`; set `profile-containers` explicitly for current host-pool shares). Set it through the Portal's
**Script > Settings** or a deployment parameter to select one existing Azure Files
share name across all configured subscriptions and storage accounts.

---

## Core Deployments

| Solution | Parameters | Examples |
| --- | --- | --- |
| 🌐 **Networking** | [networking/README.md](../deployments/networking/README.md) | [parameter files](../deployments/networking/README.md) |
| 🧪 **Standard PoC** | [hostpoolPoc/README.md](../deployments/hostpoolPoc/README.md) | [example parameters](../customer-examples/parameters/hostpoolPoc/poc.hostpoolPoc.parameters.json) |
| 🔒 **AVD Shared Services (AVD Workspace, Feed/Global Private Link, Key Vaults, Monitoring, and FSLogix Backup)** | [sharedServices/README.md — Parameters](../deployments/sharedServices/README.md#parameters) | [shared-services examples](../customer-examples/parameters/sharedServices/) |
| 📦 **Image Management** | [imageManagement/README.md — Parameters](../deployments/imageManagement/README.md#parameters) | [imageManagement/README.md — Examples](../deployments/imageManagement/README.md#examples) |
| 🎨 **Image Build** | [imageBuild/README.md — Parameters](../deployments/imageBuild/README.md#parameters) | [imageBuild/README.md — Examples](../deployments/imageBuild/README.md#examples) |
| 🏢 **Host Pool (standard management)** | [hostpools/README.md — Parameters](../deployments/hostpools/README.md#parameters) | [hostpools/README.md — Examples](../deployments/hostpools/README.md#examples) |
| 🏢 **Automated Host Pool (Session Host Configuration)** | [automatedHostPools/README.md](../deployments/automatedHostPools/README.md) | [starter parameters](../customer-examples/parameters/automatedHostPools/example.automatedHostPool.parameters.json) |

For automated host pools, `desktopFriendlyName` is optional (default `''`, maximum 20 characters).
Leave **Session Desktop Friendly Name** blank, omit the deployment parameter, or pass an empty
string to skip renaming the session desktop.

Standard and automated host pools and the FSLogix Storage add-on accept
`domainJoinDeploymentVirtualMachine` (default `false`). For AD DS or Entra Domain Services, it
joins an otherwise-required temporary helper using existing domain information and credentials.
Host pools reuse the session-host OU; the add-on uses its deployment VM OU override or storage OU.
The add-on cannot join externally managed helpers. Azure NetApp Files retains its automatic helper
domain join. See the [standard host-pool guidance](../deployments/hostpools/README.md#deployment-vm-domain-join)
and [FSLogix Storage guidance](../deployments/add-ons/fslogixStorage/README.md#deployment).

The [FSLogix Storage backup contract](../deployments/add-ons/fslogixStorage/README.md#azure-files-snapshot-backup)
supports existing vaults or opt-in shared/dedicated vault creation with `deployFSLogixBackupVault`,
`backupVaultScope`, name overrides, `fslogixBackupRetentionDays`, and `fslogixBackupTimeZone`.
New add-on vaults also accept `backupConnectivity` (`Public` by default, or `Private`).
Private connectivity requires `backupPrivateEndpointSubnetResourceId` and the existing
`backupPrivateDnsZoneResourceId`, `blobPrivateDnsZoneResourceId`, and `queuePrivateDnsZoneResourceId`
zones. It is independent of storage networking; existing vaults are never reconfigured.
All shared FSLogix backup registration excludes `office-containers`; previously enrolled Office
shares require explicit operator removal from protection.

Standard host pools and the FSLogix Storage add-on use separate Azure Files accounts whenever
Office containers are enabled. `fslogixOfficeStorageTier` and `fslogixOfficeStorageRedundancy`
default to `Inherit`; `fslogixOfficeShareSizeInGB = 0` inherits the Profile quota. Existing Office
account arrays must be explicitly paired with Profile arrays in shard order and cannot overlap.
Generated accounts use central `fslpc` / `fsloc` prefixes; preserve explicit Profile prefixes when
updating an existing deployment. No data migration, account rename/deletion, or removal of
existing Office backup protection occurs automatically. Azure NetApp Files retains separate volumes.
See [standard host-pool storage](../deployments/hostpools/README.md#profile-and-office-account-separation)
and the [add-on role-array contract](../deployments/add-ons/fslogixStorage/README.md#profile-and-office-storage-accounts).
The disposable Standard PoC remains Profile-only.

**Breaking change:** `fslogixStorageKerberosEncryptionType` has been removed from the standard
and automated host-pool templates. Remove that entry from existing parameter files before
deploying the updated templates. New Azure Files storage always uses AES256 Kerberos tickets;
there is no encryption selector in the shared FSLogix modules. Azure NetApp Files never consumed
this parameter and separately enables AES encryption on created AD connections.
Azure Files requires encrypted SMB 3.1.1 with AES-GCM channels; only the explicit `EntraId`
storage-key path retains NTLMv2. Existing/adopted storage is not reconfigured.
See [Azure Files security and client compatibility](design.md#azure-files-security-and-client-compatibility)
for supported-client prerequisites, migration and per-shard live validation.

Azure Files media is `Standard` (HDD) or `Premium` (SSD). Billing is independently selected
with `fslogixProfileStorageBillingModel` (`Legacy`, the Bicep default, or `ProvisionedV2`)
and `fslogixOfficeStorageBillingModel` (`Inherit`, `Legacy`, or `ProvisionedV2`).
New Portal deployments default to SSD provisioned v2; omitted parameters in old files preserve
legacy behavior. V2 uses `FileStorage` with `StandardV2_LRS/ZRS` or `PremiumV2_LRS/ZRS`.
`StorageV2` does not mean provisioned-v2 billing. Cloud Cache retains existing support;
Microsoft recommends SSD. See the
[tier/billing and Cloud Cache guidance](../deployments/add-ons/fslogixStorage/README.md#profile-and-office-storage-accounts).

| Setting | Canonical input |
| --- | --- |
| Backend | `fslogixStorageService`: `AzureFiles` or `AzureNetAppFiles` |
| Profile Azure Files media | `fslogixProfileStorageTier`: `Standard` (HDD) or `Premium` (SSD) |
| Azure NetApp Files service level | `fslogixNetAppServiceLevel`: `Standard` or `Premium` |
| Profile Azure Files redundancy | `fslogixProfileStorageRedundancy`: `LocallyRedundant` or `ZoneRedundant` |
| Profile share / NetApp volume quota | `fslogixProfileShareSizeInGB`: positive integer, default 100 GiB |
| Profile account prefix | `fslogixProfileStorageAccountNamePrefix`: blank uses generated naming, including `namingConvention.fslogixProfileStoragePrefix` |

Standard and automated host pools also accept `fslogixOfficeStorageAccountNamePrefix`; the
standalone storage add-on retains its existing `officeStorageAccountNamePrefix` parameter.
Blank uses `namingConvention.fslogixOfficeStoragePrefix`, normally `fsloc` plus a unique string.
The Portal forms expose separate Profile and Office prefix controls. Office prefixes must contain
3-13 lowercase letters or numbers and differ from the effective Profile prefix. The same shard
index is appended to each role. For example:

```json
"fslogixProfileStorageAccountNamePrefix": { "value": "myprofiles" },
"fslogixOfficeStorageAccountNamePrefix": { "value": "myoffice" }
```

With starting index 1 and two shards, these produce `myprofiles01`, `myprofiles02`, `myoffice01`,
and `myoffice02`. Explicit account prefixes override the corresponding naming-convention prefix
without changing the encryption-key naming convention. Preserve both effective prefixes when
updating a deployment; changing a prefix creates different account names and does not migrate data.

These names, types and meanings are identical across standard host pools, automated host pools and
the storage add-on. Direct Bicep defaults preserve Standard media for standard/add-on deployments
and Premium media for automated host pools; all Portal forms retain Premium SSD/provisioned-v2 defaults.
Generic tuning aliases and composite backend/tier values have been removed, as have account-ID aliases
and the storage add-on's generic prefix alias. Use the canonical Profile account inputs
and tags; see [migration requirements](design.md#consumer-contract-migration-and-consistency).
Shared authentication, shard count/index and group inputs remain neutral. Backend selection remains in
`fslogixStorageService`. Profile media is ignored with NetApp; NetApp service level is ignored with
Azure Files. NetApp rejects nondefault Azure Files billing, performance, redundancy and Office
overrides. Its Profile quota remains the quota for both NetApp volumes. Explicit null values are
not accepted for these tuning inputs; use blank for generated Profile account naming.

For each role, `fslogixProfileProvisionedIops` / `fslogixOfficeProvisionedIops` and
`fslogixProfileProvisionedThroughputMiBps` / `fslogixOfficeProvisionedThroughputMiBps` default
to zero, selecting the recommendation calculated from that role's capacity. Nonzero performance
inputs require v2. V2 global limits are 32-262144 GiB, SSD 3000-102400 IOPS / 100-10340 MiB/s,
and HDD 500-50000 IOPS / 60-5120 MiB/s. Regional/account limits can be lower; validate the target
environment. Capacity and performance are billed as provisioned, not as consumed.
Existing-resource arrays do not resize, convert or migrate accounts. See the
[design compatibility contract](design.md#provisioned-v2-sizing-and-compatible-interfaces).

---

FSLogix share names are fixed by `fslogixContainerType`, not independently configurable.
Profile modes use `profile-containers`; Profile + Office modes additionally use
`office-containers`. The same selection determines Cloud Cache. SHR and additional-host templates
accept only the four canonical container values and explicit local/remote Profile and Office arrays.
Generic consumer account input aliases and legacy container labels have been removed.
The storage add-on retains its derived `fileShareNames` output. Legacy policy share-name
parameters remain accepted for compatibility but do not override the container type.
See the [container configuration contract](design.md#container-type-is-the-fslogix-configuration-source-of-truth).

## Naming Convention

Most FederalAVD deployments control resource names through the `namingConvention` parameter. The default value produces CAF-compliant names. When customized, pass the same parameter object to solutions that support it for a consistent enterprise naming strategy. Image Validation also supports optional complete-name overrides. Azure Virtual Desktop owns automated session-host VM, OS disk, and NIC names and exposes only a VM name prefix; see [Solution Limitations](limitations.md#automated-host-pool-limitations).

See the **[Naming Convention guide](naming-convention.md)** for:

- Full `namingConvention` parameter schema and property descriptions
- How the built-in CAF default works
- The eight naming segments and how `purpose` drives per-resource uniqueness
- How to align naming across hostpool, sharedServices, imageManagement, and add-ons
- Named examples for six common conventions

The parameter uses the shared `namingConventionConfig` type; `{}` and partial
overrides are supported. Prefer `customToken1`/`customToken2` for static custom
slots. Existing `freeform1`/`freeform2` properties and component names remain
aliases; if both spellings are supplied, their values must agree. See the
[add-on quick start](naming-convention.md#add-on-developer-quick-start) for a
complete naming-only Bicep example. No named preset selector is currently provided.

Networking also accepts this typed object. Its former `nameConvResTypeAtEnd` boolean
has been removed; see the [Networking migration example](../deployments/networking/README.md#namingconvention)
for the equivalent resource-type-last component order. Explicit network resource group,
VNet and subnet names remain explicit.

---

## Standard Host-Pool Locations

| Parameter | Default | Purpose |
| --- | --- | --- |
| `controlPlaneLocation` | Subscription deployment location | AVD host pool, workspace, application groups and scaling plan |
| `virtualMachinesLocation` | `controlPlaneLocation` | Session hosts, storage, deployment helpers, monitoring, Key Vaults, backup and their naming context |

Both use Azure location names such as `eastus2` or `usgovvirginia`, not display
labels or naming abbreviations. The Portal passes both selections explicitly.
Naming-context and deployment inputs use `Location`; existing
child modules keep their public parameter contracts.

Set both parameters explicitly for split-location deployments. Empty locations
are invalid, and scripted deployments must check the VM
location against the subnet's VNet before deployment. See
[explicit deployment locations](hostpool-deployment.md#explicit-deployment-locations).

---

## AVD Private Link Portal Defaults

The standard and automated Host Pool forms retain all three private-routing
choices. When AVD Private Link is enabled and the Control Plane step selects an
existing feed workspace, routing defaults to remote session connections only
(`HostPool`) and remote session public access defaults to clients only
(`EnabledForClientsOnly`). This avoids managing the existing workspace's feed
networking unless the operator explicitly selects a feed-routing option.

For a new feed workspace, routing defaults to feed download and remote session
connections (`FeedAndHostPool`); remote session public access defaults to
`Enabled`. These are editable Portal defaults, not restrictions.

---

## PaaS Public Network Access

Standard and Automated Host Pools use the [simplified flat networking contract](#standard-host-pool-networking) below.
Image Management uses its [restored flat contract](#image-management-networking);
Session Host Replacer retains its [typed networking contract](#typed-networking-solution-rollout).
Shared Services retains [flat networking parameters with private defaults](#shared-services-subnet-placement-by-ownership).
Other add-ons and Host Pool PoC retain their existing flat contracts.

FSLogix Storage and Host Pool PoC
use independent networking policies per service family. Each policy applies only
to resources created by the deployment, not adopted resources, AVD connection/feed
access, Recovery Services vaults, NetApp Files, or monitoring.

FSLogix Profile Management retains its original `endpointType` (`private`, `service`,
`public`), `subnetResourceId`, `functionAppDelegatedSubnetResourceId`, and
`azureBlobPrivateDnsZoneResourceId` / `azureFunctionAppPrivateDnsZoneResourceId` /
`azureKeyVaultPrivateDnsZoneResourceId` inputs. Its parent translates those inputs
to the current shared modules. See its
[networking and compatibility reference](../deployments/add-ons/fslogixProfileManagement/readme.md#configuration-and-permissions)
for mode-specific requirements and parameter-file migration.

Image Validation uses SQM-style independent `functionAppNetworkingConfig` policies
for runtime Storage and Function inbound access, plus `keyVaultNetworkingConfig`
for its new encryption vault. `virtualMachineSubnetResourceId` is independent of
`privateEndpointSubnetResourceIds.storage`, `.functionApp`, and delegated outbound integration.
The Portal copies SQM's public-access/integration checkboxes and Inbound, Outbound,
and Connected Storage controls; only vault DNS is additional. A new vault follows
Connected Storage and uses the `.storage` endpoint slot. Restricted Storage subnets
must also have `Microsoft.KeyVault` service endpoints for a new vault.
Optional `encryptionKeyVaultResourceId` reuses a Premium, RBAC-enabled encryption
vault instead of creating one; new-vault naming/network settings and vault DNS are
ignored. It still creates solution keys and key-scoped access assignments in the
vault's owning resource group/subscription, without changing the vault itself.
The existing credentials vault remains the separate required `keyVaultResourceId`.
`privateDnsZoneResourceIds` accepts `blob`, `websites`, and `vault` IDs, or approved
external DNS. The combined `endpointType`, `subnetResourceId`, and three `azure*`
DNS inputs were removed; existing parameter files require an explicit migration.
See its [networking and migration reference](../deployments/add-ons/imageValidation/README.md#parameter-file-compatibility).

| Setting | Storage | Key Vault | Function App inbound |
| --- | --- | --- | --- |
| Public-access mode | `storagePublicNetworkAccess` | `keyVaultPublicNetworkAccess` | `functionAppPublicNetworkAccess` |
| IP/CIDR allowlist | `storagePermittedIPs` | `keyVaultPermittedIPs` | `functionAppPermittedIPs` |
| Deploy private endpoints | `storagePrivateEndpoint` | `keyVaultPrivateEndpoint` | `functionAppPrivateEndpoint` |
| Private endpoint subnet | `storagePrivateEndpointSubnetResourceId` | `keyVaultPrivateEndpointSubnetResourceId` | `functionAppPrivateEndpointSubnetResourceId` |

The private endpoint subnet row applies to flat service-specific entry points and native module inputs.
Host Pools use the flat placement inputs below. Image Management uses one flat subnet input;
Session Host Replacer uses a typed shared-resource slot.

For FSLogix Storage, an omitted `storagePrivateEndpoint` defaults to `true` when
`storagePublicNetworkAccess` is `Disabled` (the default), and `false` when it is
`Enabled` or `EnabledWithRestrictions`. Explicit boolean values remain independent
overrides. Azure Files requires a nonempty `storagePrivateEndpointSubnetResourceId`
when private endpoints are enabled.

Only applicable families are exposed by each entry template. Storage settings apply
to all newly created accounts, including Profile/Office accounts, artifacts/logs
accounts, or Function runtime storage as appropriate. Key Vault settings apply to
all newly created credentials/encryption vaults. There are no per-instance overrides.

### Standard Host Pool networking

Standard and Automated Host Pools create PaaS resources with simple networking or consume existing
resources whose networking is managed by their owner. Their Portal forms offer only:

- **Private connectivity** (default): private endpoints and disabled public access, with one PaaS
  subnet and one DNS subscription. Namespace-specific DNS zones remain selectable.
- **Unrestricted public connectivity**: enabled public access with no PaaS private endpoints or
  network allowlists. Authentication and authorization are still required. Hidden PaaS subnet
  and DNS selections export empty strings.

The host-pool entry templates do not accept IP/CIDR or service-endpoint allowlists, Restricted
public mode, or per-resource networking objects. Advanced firewall configuration and separate
PaaS placement belong to standalone Shared Services and FSLogix Storage deployments. Predeploy
only the resources that need those capabilities and select their existing IDs in the host pool.
Shared Services is not a universal prerequisite; simple host pools can still create resources
inline, including CMK resources. Adoption does not overwrite the owner's networking.

For advanced **FSLogix Azure Files storage networking**, deploy the
[FSLogix Storage add-on](../deployments/add-ons/fslogixStorage/README.md) before either host-pool
solution, even when only one pool will use the storage. Do not use inline host-pool FSLogix
provisioning for restricted public access, IP/CIDR or service-endpoint allowlists, or independent
storage private-endpoint placement. Select existing storage and pass the add-on's Profile and
applicable Office outputs to the matching `fslogixExistingLocal*StorageAccountResourceIds` inputs.
Keep remote Cloud Cache arrays separate and preserve role/shard ordering. Prepare DNS, authorized
initialization access, and session-host connectivity before consumption; adoption does not
silently authorize a host subnet.

| Input | Standard | Automated |
| --- | --- | --- |
| Public access for new PaaS | `paasPublicNetworkAccess`: `Disabled` (default) or `Enabled` | Same |
| New Key Vault/Backup endpoints | `deployPrivateEndpoints`, default `true` | Same |
| New Azure Files endpoints | `deployPrivateEndpoints` | `fslogixPrivateEndpoint`, default `true` |
| Key Vault/Backup subnet | `operationsPrivateEndpointSubnetResourceId` | Same |
| Storage subnet | `hostPoolResourcesPrivateEndpointSubnetResourceId` (also Disk Access) | `fslogixPrivateEndpointSubnetResourceId` |
| File zone | `azureFilesPrivateDnsZoneResourceId` | `azureFilePrivateDnsZoneResourceId` |
| Other PaaS zones | `azureKeyVaultPrivateDnsZoneResourceId`, `azureBackupPrivateDnsZoneResourceId`, `azureBlobPrivateDnsZoneResourceId`, `azureQueuePrivateDnsZoneResourceId` | Same |

The Portal populates applicable PaaS subnet inputs from one selection. CLI private endpoint flags
and public-access modes remain explicit and independent; disabling endpoints does not enable public
access. Required subnet inputs have no implicit default and never fall back to the session-host subnet.
New Backup private endpoints always require the Backup zone, including when optional PaaS DNS
integration is disabled. File, Vault, Blob and Queue integration can be disabled only with an
approved alternative DNS process. Standard Backup and Disk Access use the same Blob zone input.
Disk Access retains the Personal-host-pool plus backup workflow, including adopted backup vaults.
Automated has no Disk Access endpoint workflow; its managed-disk deny-export policy is separate.

AVD routing, public access, three independent subnet selections, and AVD DNS integration remain
separate from PaaS. AMPLS linkage is unchanged. See [host-pool placement](#host-pool-subnet-placement).

#### Migrating host-pool parameter files

The established flat subnet and DNS names are retained. Remove experimental `paasNetworking`,
`privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds` root inputs from host-pool
files; they are not accepted. Move PaaS settings into the flat inputs above, and AVD subnet/DNS
IDs into the inputs below. There are no compatibility aliases or automatic customer-file changes.

Remove `permittedIPs`, `fslogixPermittedIPs`, service-specific IP/subnet arrays, and
`EnabledWithRestrictions` from host-pool files. To preserve advanced networking, predeploy and
adopt the appropriate resources rather than discarding their firewall requirements. The former
`Auto` public-access mode is not accepted. Review omitted defaults: public access is Disabled,
endpoints default on, and Automated FSLogix placement no longer falls back to the VM subnet.
Regenerate/export parameters from the simplified form or migrate a customer-owned copy.

### Typed networking solution rollout

Session Host Replacer uses sealed
`functionAppNetworkingConfig`, `privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds` objects.
Its form retains Private, Restricted, Public and Custom networking. Host Pools, Shared Services, and
Image Management use flat networking contracts.

**SHR parameter-name migration:** rename `parameters.paasNetworking` to
`parameters.functionAppNetworkingConfig` in existing ARM parameter files, retaining
the complete `value` object unchanged. For Bicep parameter files or module calls,
rename the parameter/argument to `functionAppNetworkingConfig`. The old name is no
longer accepted. Do not rename the subnet or DNS objects, change their values, or
modify runtime Function App settings or continuation state for this interface-only change.
The object configures this add-on's runtime Storage and Function App inbound access,
not existing FSLogix storage accounts.

| Solution | Families | Endpoint placement | DNS namespaces |
| --- | --- | --- | --- |
| Session Host Replacer | `storage`, `functionApp` | `sharedResources` | `blob`, `table`, `websites` |

Each object defaults to `{}`; omitted fields normalize to private endpoints and disabled public
access. Family overrides preserve explicit false and independent IP/subnet arrays. Restricted
connectivity without a private endpoint requires usable allowed sources for each newly created
applicable family. Recovery Services has no IP/subnet firewall equivalent.
Existing/adopted resources remain owner-managed. Native resource-module inputs are unchanged.

For these typed entries, move former service public/private settings and allowlists into the
corresponding family object, subnet placement into `privateEndpointSubnetResourceIds.sharedResources`,
and zone IDs into the supported namespace members. Select only applicable keys from Networking
outputs rather than passing the entire object into a narrower sealed parameter.

Session Host Replacer keeps runtime Storage and operator app/SCM sources independent. Private
Storage also requires separate `functionAppDelegatedSubnetResourceId` outbound integration;
integration never implicitly authorizes that subnet in Storage. See
[Replacer networking](../deployments/add-ons/sessionHostReplacer/README.md#4-network-requirements-for-zero-trust-networking).
Offline checks do not prove Portal rendering, DNS resolution, or client connectivity.

### Image Management networking

Image Management restores `main`'s flat parameter names and CLI defaults:

| Parameter | Default | Description |
| --- | --- | --- |
| `storageNetworkAccess` | `PublicEndpoint` | `PublicEndpoint`, `PrivateEndpoint`, or `ServiceEndpoint`; selects whether private endpoints are created |
| `paasPublicNetworkAccess` | `Auto` | Public-access mode: `Auto`, `Disabled`, `EnabledWithRestrictions`, or `Enabled` |
| `storagePermittedIPs` | `[]` | Independent IP/CIDR allowlist for both created Storage accounts |
| `storageServiceEndpointSubnetResourceIds` | `[]` | Independent allowlist of existing service-endpoint subnet IDs |
| `privateEndpointSubnetResourceId` | `''` | Existing subnet shared by both private endpoints; required only for created accounts using `PrivateEndpoint` |
| `azureBlobPrivateDnsZoneResourceId` | `''` | Optional existing Blob private DNS zone for both private endpoints |

Auto preserves `main`'s firewall inference: without rules, PrivateEndpoint disables public access
and other topologies allow it; with rules, public access is enabled with a deny-by-default firewall.
For explicit policy, Disabled retains rules but disables public access; Enabled allows the public
endpoint; EnabledWithRestrictions denies sources not in the allowlists, subject to the existing
`AzureServices` bypass. `ServiceEndpoint` does not configure subnets or independently override Auto.

The form keeps its Private default and emits explicit policy, with Restricted and Custom options.
It clears inapplicable fields when no Storage accounts are created. Existing encryption Key Vault
and Compute Gallery networking remain unchanged.

For parameter files exported from the experimental nested contract, resolve the effective
`paasNetworking.storage` settings (including inherited defaults), then move public mode, IPs,
and subnet IDs into the matching flat parameters. Map effective private endpoints to
`storageNetworkAccess: PrivateEndpoint`; otherwise use ServiceEndpoint for restricted access or
PublicEndpoint. Move `privateEndpointSubnetResourceIds.sharedResources` to
`privateEndpointSubnetResourceId` and `privateDnsZoneResourceIds.blob` to
`azureBlobPrivateDnsZoneResourceId`, then remove all three nested root inputs. Preserve values
explicitly: omitted nested settings defaulted private/disabled, while restored omitted CLI
settings are public/Auto. There are no nested aliases.
See the [Image Management networking guide](../deployments/imageManagement/README.md#networking--security).

### FSLogix module parameter alignment

The shared FSLogix composer and its Azure Files adapter use Storage-prefixed inputs.
Host Pool callers map their flat Storage placement input into the Storage subnet input;
single-service callers keep Storage-prefixed subnet parameters. This breaks the former internal module contract;
shared composer inputs remain separate parameters with unchanged types and defaults.
Standard and Automated Host Pools map their simple flat inputs into those existing module inputs and do not supply allowlists.

| Former module input | Entry, FSLogix composer, and Azure Files adapter input | Resource-level destination |
| --- | --- | --- |
| `paasPublicNetworkAccess` | `storagePublicNetworkAccess` | `publicNetworkAccess` and `networkAcls.defaultAction` |
| `permittedIPs` | `storagePermittedIPs` | `networkAcls.ipRules` |
| `privateEndpoint` | `storagePrivateEndpoint` | Private endpoint deployment condition |
| `privateEndpointSubnetResourceId` | `storagePrivateEndpointSubnetResourceId` | Private endpoint module `subnetResourceId`, then `properties.subnet.id` |

`storageServiceEndpointSubnetResourceIds` remains unchanged and supplies
`networkAcls.virtualNetworkRules`. `filePrivateDnsZoneResourceId` remains namespace-based.
The public mode defaults to `Disabled`; its shared type is a string enumeration,
not an object. Private endpoint deployment remains independent of public access.
Resource-module interfaces, NetApp Files, and backup behavior are unchanged.
See [deployment intent and Azure-shaped inputs](design.md#deployment-intent-and-azure-shaped-inputs)
for the adapter boundary and an example of the mode-to-API translation.

### Key Vault module parameter alignment

The shared Key Vault composer uses `keyVaultPublicNetworkAccess`,
`keyVaultPermittedIPs`, `keyVaultPrivateEndpoint`, and
`keyVaultPrivateEndpointSubnetResourceId`, replacing its former
`paasPublicNetworkAccess`, `permittedIPs`, `privateEndpoint`, and
`privateEndpointSubnetResourceId` inputs respectively.
Host Pool callers map their operations subnet and Shared Services callers map their Operations
subnet into the Key Vault subnet input; other callers retain their service-specific subnet input. Module argument keys use
the current Key Vault names. Types, defaults, DNS inputs, subnet allowlists,
and resource-module interfaces are unchanged. Settings still apply to both newly
created credential and encryption vaults, not adopted vaults.

### Host-pool subnet placement

Both forms select one PaaS VNet/subnet from the Hosts subscription and region when newly created
private endpoints need it. The selection populates `operationsPrivateEndpointSubnetResourceId`
for Key Vault/Backup and the Standard `hostPoolResourcesPrivateEndpointSubnetResourceId` or
Automated `fslogixPrivateEndpointSubnetResourceId` for Storage. Standard Disk Access also uses
the host-pool-resource subnet, including when its Backup vault is adopted.

One PaaS DNS subscription serves namespace-specific zone selectors. PaaS DNS integration is
independent of AVD DNS integration. Backup DNS is mandatory whenever a new Backup endpoint is
created; optional namespace integration does not suppress it. Missing required placement/DNS
fails explicitly. Public and entirely adopted PaaS paths export no new PaaS placement or zone IDs.
Existing endpoints, firewall rules, and subnet service endpoints are not reconfigured.

| AVD input | Consumer |
| --- | --- |
| Standard `hostpoolPrivateEndpointSubnetResourceId` / Automated `hostPoolPrivateEndpointSubnetResourceId` | Host-pool connection endpoint |
| `workspaceFeedPrivateEndpointSubnetResourceId` | Workspace-feed endpoint |
| `globalFeedPrivateEndpointSubnetResourceId` | Newly created global-feed discovery endpoint |
| `avdPrivateDnsZoneResourceId` | Connection/feed DNS |
| `globalFeedPrivateDnsZoneResourceId` | Global-feed DNS |

`HostPool` requires the connection subnet; `FeedAndHostPool` also requires the feed subnet;
`All` requires the global subnet only when creating a new global endpoint. Each selection is
independent, with no PaaS fallback. An adopted global feed needs no new endpoint subnet.
Standard uses the Control Plane VNet inventory; Automated uses its deployment subscription's
Hosts inventory. Neither applies an AVD region filter, allowing central global-feed placement.

The separate AVD DNS subscription defaults to the active PaaS DNS selection, otherwise Basics,
and is always overridable. Hidden values from Public or inactive PaaS do not influence that
default. AVD enablement, route/public-access choices and existing-workspace behavior are unchanged.

### Shared Services subnet placement by ownership

Shared Services retains main's flat parameters and resource-oriented Portal layout.
Operations selects `privateEndpointSubnetResourceId` for Key Vault and Backup endpoints.
AVD Control Plane selects independent `workspaceFeedPrivateEndpointSubnetResourceId` and
`globalFeedPrivateEndpointSubnetResourceId` values; those networks may differ from Operations
and from each other. Monitoring's AMPLS connectivity remains platform-owned.

`privateEndpoint` controls Key Vault endpoints and now defaults to `true` in ARM/CLI and the Portal.
`paasPublicNetworkAccess` defaults to `Disabled`; explicit `Auto` remains available for legacy inference.
`permittedIPs` retains its empty-array default; `keyVaultServiceEndpointSubnetResourceIds`
adds an independent allowlist of existing Microsoft.KeyVault-enabled subnets. Subnets are never
modified. `backupPrivateEndpoint` defaults to `privateEndpoint`, and
`backupPublicNetworkAccess` defaults to Disabled with a Backup endpoint, otherwise Enabled.
The Portal likewise defaults Backup to Private Endpoint with public access Disabled.
Explicit Backup values allow independent connectivity.
Backup endpoints require Azure Backup, Blob, and Queue DNS IDs even when optional Key Vault
DNS integration is disabled. Adopted resources are not reconfigured.

**Migration from public defaults:** when new Key Vault or Backup endpoints are created,
omitting networking now requires `privateEndpointSubnetResourceId`; private Backup also requires
all three DNS IDs. Monitoring-only and entirely adopted resource paths require no new Operations
subnet. To preserve public Key Vault deployments, explicitly set `privateEndpoint: false` and
`paasPublicNetworkAccess: Enabled` or `EnabledWithRestrictions`. For public Backup, explicitly set
`backupPrivateEndpoint: false` and `backupPublicNetworkAccess: Enabled`. Existing IP/subnet rules
do not turn on public access under the new Disabled default. AVD workspace/feed defaults remain unchanged.

The grouped Shared Services networking contract is withdrawn. If using a parameter file
exported from that approach, move `paasNetworking.keyVault` values into the flat Key Vault
inputs, Backup values into the new flat Backup controls, and namespace DNS values into
`azureKeyVaultPrivateDnsZoneResourceId`, `azureBackupPrivateDnsZoneResourceId`,
`azureBlobPrivateDnsZoneResourceId`, `azureQueuePrivateDnsZoneResourceId`,
`avdPrivateDnsZoneResourceId`, and `globalFeedPrivateDnsZoneResourceId`.
Replace the shared subnet object with Operations and selected AVD subnet inputs; a nonempty
workspace-feed subnet enables the feed endpoint when workspace management is selected.
See [Shared Services networking](../deployments/sharedServices/README.md#networking-and-diagnostics).

### Private DNS parameter names

DNS inputs identify namespaces rather than resource owners. Networking policies
remain service-prefixed and independent. The table below describes native modules and the
non-host-pool entries other than Shared Services. Host Pools and Shared Services retain their established flat azure-prefixed
names listed above. Existing Azure DNS zones are not renamed.

| Former name | Current name | Consumer |
| --- | --- | --- |
| `azureFilePrivateDnsZoneResourceId` / `azureFilesPrivateDnsZoneResourceId` / `storageFilePrivateDnsZoneResourceId` | `filePrivateDnsZoneResourceId` | FSLogix Azure Files |
| `azureBlobPrivateDnsZoneResourceId` / `storageBlobPrivateDnsZoneResourceId` | `blobPrivateDnsZoneResourceId` | Image Management, Function runtime Storage, Backup, or managed disks |
| `azureQueuePrivateDnsZoneResourceId` / `storageQueuePrivateDnsZoneResourceId` | `queuePrivateDnsZoneResourceId` | Function runtime Storage or Backup |
| `azureTablePrivateDnsZoneResourceId` / `storageTablePrivateDnsZoneResourceId` | `tablePrivateDnsZoneResourceId` | Function runtime Storage |
| `azureKeyVaultPrivateDnsZoneResourceId` / `keyVaultPrivateDnsZoneResourceId` | `vaultPrivateDnsZoneResourceId` | Key Vault |
| `azureFunctionAppPrivateDnsZoneResourceId` / `functionAppPrivateDnsZoneResourceId` | `websitesPrivateDnsZoneResourceId` | Function App |
| `azureBackupPrivateDnsZoneResourceId` | `backupPrivateDnsZoneResourceId` | Recovery Services Backup |

Networking also replaces `azureBlobZoneId`, `azureFilesZoneId`, `azureQueueZoneId`,
`azureTableZoneId`, `azureKeyVaultZoneId`, `azureWebAppZoneId`, and
`azureBackupZoneId` with the corresponding current names above. Its
`privateDnsZoneResourceIds` output uses `blob`, `file`, `queue`, `table`, `vault`,
`websites`, and `backup` keys. For example, pass
`privateDnsZoneResourceIds.blob` to `blobPrivateDnsZoneResourceId` in native modules or
`azureBlobPrivateDnsZoneResourceId` at a Host Pool or Image Management entry.
AVD feed/global-feed contracts and DNS creation switches are unchanged.

Private DNS zone dropdowns are searchable and automatically default to the first
matching namespace in the selected DNS subscription, using its display label rather
than its resource ID. The submitted value remains the full zone resource ID.
Cold or empty inventories show an empty-value availability option rather than
evaluating `first()` on an empty list. When multiple zones match, review the selected
zone and resource group before deployment; no zone is created by this selection.

Standard Host Pools retain `deployPrivateEndpoints` for new PaaS endpoints, including eligible
Backup and Disk Access paths. Automated retains `deployPrivateEndpoints` for Key Vault/Backup
and `fslogixPrivateEndpoint` for Storage. Shared Services uses flat Backup controls
and an Operations subnet, with separate AVD feed/global placement. Backup enablement and AVD remain independently configured.
Use full zone resource IDs and validate links/resolvers in the intended cloud.

Other entries retain their service-family contracts: standalone Storage uses Storage-prefixed
private endpoint inputs, and Function add-ons separate Storage/Function networking. Image
Validation uses `virtualMachineSubnetResourceId` for its VM; Profile Management's outbound
integration, inbound restrictions and private placement remain independent.

The following public-mode and source-list guidance applies to advanced service-family entries,
not Standard or Automated Host Pools. Host Pools accept only Disabled and Enabled.

| Value | Public endpoint | Firewall default action |
| --- | --- | --- |
| `Disabled` | Disabled regardless of IP/subnet rules or private endpoint selection | Deny |
| `EnabledWithRestrictions` | Enabled alongside any private endpoints | Deny unmatched traffic, including with empty rule lists |
| `Enabled` | Enabled alongside any private endpoints | Allow all networks, regardless of stored allow rules |

New entry-template and Portal public modes default to `Disabled`, independently
of private endpoint deployment. Select an explicit public mode for each service.
For example, Storage can allow service-endpoint subnets while Key Vault's public
access is Disabled. A Disabled mode without a reachable private path requires operator
attention; the Portal displays a warning rather than silently enabling public access.

The Portal groups each service into three sibling sections: private endpoints,
public endpoint access, and allowed public-endpoint sources. Sections are never
nested. Allowlists appear only in restricted mode, before monitoring where the
step has monitoring controls. Existing resources are not presented as editable ACLs.

IP rules remain configured in Disabled mode and do not turn public access back on.
The Portal shows IP-rule entry only for **Enabled with restrictions**, with a short
explanation for the selected mode. Switching to Disabled or Enabled hides the grid
without explicitly clearing entered rules; the rule outputs are not gated on the
access mode. Parameter files can still supply rules in any mode.
Supplied subnet rules are retained as well. Service endpoints use the **public**
PaaS endpoint and do not provide connectivity when public access is Disabled.

Purpose-specific exceptions apply: Storage/Key Vault use
`AzureServices` bypass; restricted Function App and SCM access use the
`AzureCloud` service-tag allowance. Microsoft documents that trusted-service
exceptions can still apply to Storage and Key Vault when public access is
Disabled. Disabled is therefore not a universal private-endpoint-only guarantee.
Authentication and authorization are required in every mode.

Use the service-specific IP inputs above. An empty list deliberately allows no
ordinary IP sources; it does not inherit another service's list.

### Service endpoint subnet allowlists

Use separate allowlists for the services created by advanced entries such as Shared Services and
FSLogix Storage. Standard and Automated Host Pools do not expose these arrays; predeploy and adopt
resources when source restrictions are required:

| Parameter | Applies to | Required endpoint on each existing subnet |
| --- | --- | --- |
| `storageServiceEndpointSubnetResourceIds` | New FSLogix Azure Files accounts, artifacts/logs storage, or Function runtime storage | `Microsoft.Storage` for compatible regional access, or `Microsoft.Storage.Global` for cross-region access where supported |
| `keyVaultServiceEndpointSubnetResourceIds` | New credential/encryption Key Vaults | `Microsoft.KeyVault` |
| `functionAppServiceEndpointSubnetResourceIds` | Function App inbound access restrictions, including SCM's main-rule setting | `Microsoft.Web` |

The arrays default to empty. Full subnet resource IDs can span subscriptions and
VNets; IDs are trimmed, validated, and deduplicated case-insensitively. A VNet ID
alone is not a valid rule. Portal selectors discover eligible subnets in the
selected subscription; parameter files can supply IDs from other subscriptions.
The deployment identity needs permission to authorize each subnet for the service.
If ARM returns a paginated VNet inventory, the Portal shows a warning: subnets on
later pages must be supplied through parameter files. Inventory also depends on
the operator's network read permissions.

The templates configure service ACLs, not existing subnets. Enable the corresponding
service endpoints first and validate cloud/region support. They do not alter adopted
storage accounts, existing Key Vaults, or NetApp Files networking. For a storage-only
FSLogix deployment, supply existing Key Vault and backup resources separately.

Choose **Enabled with restrictions** to enforce the lists. Private endpoints can
coexist with these public endpoint rules. In unrestricted Enabled mode, stored
allowlists are not an isolation boundary. Trusted-service exceptions remain as
described above. Empty lists in restricted mode deny ordinary unmatched public
traffic; there is no topology-based fallback to unrestricted access.

Function **inbound** subnet rules are independent of outbound VNet integration.
To let an integrated Function reach storage, include its outbound integration subnet
in the storage allowlist. Select outbound VNet
integration independently of the Function's inbound public mode and private
endpoints. Selecting integration does not implicitly authorize its subnet in the
runtime Storage allowlist.

FSLogix Profile Management is a legacy-interface exception: its `service` mode
explicitly passes both selected subnets to the shared runtime Storage and inbound
Function App allowlists. This does not authorize access to existing profile shares;
their owner must allow the outbound integration subnet on each target account.

The disposable Host Pool PoC owns its new host subnet. When restricted storage is
selected, it enables `Microsoft.Storage` on that new subnet, includes it in the
storage ACL, and creates networking before storage ACLs. Additional selected
existing subnets are never changed.

For example, authorize service endpoints without public IP rules:

```json
"storagePublicNetworkAccess": { "value": "EnabledWithRestrictions" },
"storagePrivateEndpoint": { "value": false },
"storagePermittedIPs": { "value": [] },
"storageServiceEndpointSubnetResourceIds": {
  "value": [
    "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-avd/subnets/hosts",
    "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-operations/subnets/functions"
  ]
}
```

Before production use, render each affected Portal step, deploy to an isolated
target-cloud environment, test access from allowed and unlisted subnets, and verify
that Disabled still blocks service-endpoint access. Offline tests do not prove
Portal rendering, endpoint availability, or network reachability.
The multi-VNet inventory uses schema-supported `ArmApiControl.request.transforms`
with a JMESPath flatten projection and named `loaded`, `vnets`, `subnets`, and
`nextLink` results. Readiness uses `.transformed.loaded`, not the bare transformed
container. Service-endpoint subnet labels use `VNETName | SubnetName`, with
`Resource Group: ResourceGroupName` on the description line. The four forms described below also
display the parent VNet region and sort the inventory by VNet name before flattening.
Region checks do not capture an outer subnet
variable inside a nested VNet lambda. The Microsoft Learn ArmApiControl page does
not document the `.transformed` runtime binding; explicitly confirm inventory
population and cold-load reactivity during that Portal smoke test.

#### Secure-first Portal connectivity

Image Management, Shared Services (new Key Vaults), FSLogix Storage (new Azure Files accounts),
and Session Host Replacer use the same ordered choices:

| Choice | Private endpoints | Public access |
| --- | --- | --- |
| Private connectivity (default) | Enabled | Disabled |
| Public endpoint - restricted access | Disabled | Enabled with restrictions |
| Public endpoint - unrestricted access | Disabled | Enabled |
| Advanced configuration | Independently configurable; initially enabled | Independently configurable; initially restricted |

Restricted public access requires at least one IP/CIDR or eligible subnet per service, even
when a private endpoint is also enabled. An IP-only configuration does not require a subnet.
The restriction checks ignore blank rows and empty selections. Unrestricted public access
shows a warning. Hidden Advanced selections do not override a preset, and inactive allowlists
export empty arrays. These are Portal choices; existing backend contracts and CLI defaults
remain unchanged, including explicit deny-unmatched configurations with empty CLI allowlists.
Backup, AVD connectivity, and adopted resources retain their independent settings.

Image Management and FSLogix Storage put the connectivity selector first in one **Storage Network
Access** section, with conditional private placement, DNS, public mode, and IP/subnet rules beneath
it. Shared Services separates **Key Vault Network Access**, **Backup Vault Network Access**, and
**Shared Private Endpoint Placement**. Its Recovery Services vault offers Private, Public, and
Advanced choices, not Storage-style IP/subnet allowlists. Replacer keeps one common connectivity
selector, separate **Runtime Storage Network Access** and **Function App Network Access** sections,
and shared private-endpoint placement/DNS; outbound integration remains independent.

The searchable subnet list covers the selected workload subscription and only lists already
enabled, service-compatible endpoints. Storage accepts `Microsoft.Storage` in the storage region
or `Microsoft.Storage.Global` across regions; Key Vault accepts `Microsoft.KeyVault` across
regions. Function App inbound access accepts `Microsoft.Web` only when its private endpoint
is disabled. With a Function App private endpoint, restricted public access requires an IP/CIDR
row and exports no service-endpoint subnet rules. See
[App Service limitations](https://learn.microsoft.com/azure/app-service/overview-access-restrictions#access-restriction-rules-based-on-service-endpoints).
Outbound VNet integration and runtime Storage access remain separate from inbound app/SCM rules.
Selected integration subnets are never silently added to an allowlist.

The ARM API transform sorts VNets before flattening their subnets. A named `vnetRegions`
transform also supplies `VNetId=Region` pairs separated by `|`; these delimiters cannot occur
in the VNet resource ID components or Azure region names. An exact, delimiter-anchored lookup
adds region descriptions without capturing an outer subnet variable in a nested lambda.
Missing metadata is displayed as `Region unavailable`, not a guessed region.
Loading, empty eligible inventories, and pagination are explicit; the selector never represents
only the first API page as a complete subscription inventory. Validate cold loads, ordering,
descriptions, mandatory restrictions, and exported parameters in the target-cloud Portal.

Run the offline networking/form checks from the repository root:

```powershell
Invoke-Pester -Path tests\Deployments.Connectivity.Tests.ps1,tests\Deployments.ServiceEndpointForms.Tests.ps1,tests\Deployments.PublicNetworkAccess.Tests.ps1,tests\Deployments.Networking.Tests.ps1,tests\ImageManagement.Tests.ps1,tests\Deployments.ServiceEndpointContracts.Tests.ps1,tests\TemplateSpecs.Tests.ps1
```

For example, deploy private endpoints while permitting approved public addresses:

```json
"storagePrivateEndpoint": { "value": true },
"storagePublicNetworkAccess": { "value": "EnabledWithRestrictions" },
"storagePermittedIPs": { "value": ["203.0.113.10", "198.51.100.0/24"] },
"keyVaultPrivateEndpoint": { "value": true },
"keyVaultPublicNetworkAccess": { "value": "Disabled" },
"keyVaultPermittedIPs": { "value": [] }
```

Select `Disabled` with the same IP list to retain the rules without enabling the
public endpoint. Before disabling access, provide and validate the private
connectivity/DNS path for session hosts, image builders, deployment workstations,
and Function App runtime storage as applicable.

Authoritative service behavior:
[Storage default access](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-set-default-access),
[Storage exceptions and limitations](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations),
[Key Vault networking](https://learn.microsoft.com/en-us/azure/key-vault/general/network-security),
and [App Service access restrictions](https://learn.microsoft.com/en-us/azure/app-service/overview-access-restrictions).

---

## Add-Ons

SHR's `functionAppResourceGroupName` defaults to the session-host VM resource group name.
The Portal exposes it as **Infrastructure > Session Host Replacer Resource Group**, selecting an
existing RG in the deployment subscription. It scopes pool-specific replacer resources, not the
session-host VMs or shared dependencies. App Service Plan placement remains independently
configurable; in direct deployments an omitted plan RG defaults to the replacer RG.
See [resource placement and rebuild cautions](../deployments/add-ons/sessionHostReplacer/docs/deployment-guide.md#dedicated-replacer-resource-group).

For Session Host Replacer gallery-image pilots, `includeExcludedImageVersions` defaults to `false`.
Enable it only on pilot pools to test excluded candidates before promotion. See
[pilot selection and promotion](../deployments/add-ons/sessionHostReplacer/README.md#pilot-image-selection-and-promotion)
for numeric version ordering, safeguards, and the upgrade requirement.

SHR always uses an initiation timer and a mode-specific reconciliation timer. `initiationEnabled`
(default `true`) gates new batches and `continuationTimeoutHours` (default `168`, range `1-720`)
sets the no-progress window for new operations, excluding schedule-only waits. A timeout blocks
expansion but permits guarded completion of checkpointed recovery. Legacy operations retain their
fixed deadline until completion or checked deadline recovery. There is no execution-mode selector
or SHR queue DNS parameter.
See [two-timer execution](../deployments/add-ons/sessionHostReplacer/README.md#two-timer-execution).

SHR's existing `timerSchedule` parameter populates the `TimerSchedule` app setting referenced by
the initiation binding. Deployment derives `ContinuationTimerSchedule`: five-minute SideBySide
reconciliation staggered one minute after the initiation minute offset, or every-minute DeleteFirst
reconciliation. New authorization lasts 15 minutes for SideBySide or five minutes for DeleteFirst;
the separate 30-minute ownership lease is unchanged. Redeploy after schedule or mode changes so
both bindings and app settings stay consistent. See
[deployment updates](../deployments/add-ons/sessionHostReplacer/docs/deployment-guide.md).

| Add-On | Parameters |
| --- | --- |
| 🔄 **Session Host Replacer** | [sessionHostReplacer/README.md](../deployments/add-ons/sessionHostReplacer/README.md) |
| 🖥️ **Session Hosts** | [sessionHosts/README.md](../deployments/add-ons/sessionHosts/README.md#parameters) |
| 📊 **Storage Quota Manager** | [storageQuotaManager/README.md](../deployments/add-ons/storageQuotaManager/README.md) |
| 🔑 **Update Storage Keys** | [updateStorageAccountKeyOnSessionHosts/README.md](../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md) |
| 📝 **Run Commands on VMs** | [runCommandsOnVms/README.md](../deployments/add-ons/runCommandsOnVms/README.md) |

---

## Cross-Solution Output Passing

When chaining deployments, use this mapping to pass outputs from one step to the next. See the **[End-to-End Automation Guide](automation-guide.md)** for the full pipeline diagram and scripted examples.

The standard and automated host-pool entry templates are orchestrators that call Shared Services
and then directly compose their pool-specific modules. New workspaces use shared, region-level
naming by default.
A PoC uses host-pool-specific workspace naming and places its persistent host-pool, workspace,
session-host, FSLogix, monitoring, and standalone network resources in one resource group.
Production host-pool deployments retain the separate resource-group layout and create or adopt
shared resources.

When multiple host pools use one AVD workspace, serialize their deployments. Each orchestrator appends its
application-group reference while preserving the other workspace properties, and concurrent
read-modify-write updates can lose a reference. Workspace public access and feed/global Private
Link are managed only when explicitly selected; otherwise existing workspace settings are
preserved.

| Source | Output | Destination | Parameter |
| --- | --- | --- | --- |
| **sharedServices** | `secretsKeyVaultResourceId` | **hostpool** | `existingCredentialsKeyVaultResourceId` |
| **sharedServices** | `secretsKeyVaultResourceId` | **automatedHostPool** | `credentialsKeyVaultResourceId` (required) |
| **sharedServices** | `encryptionKeyVaultResourceId` | **imageManagement** | `encryptionKeyVaultResourceId` |
| **sharedServices** | `encryptionKeyVaultResourceId` | **hostpool** | `existingEncryptionKeyVaultResourceId` |
| **sharedServices** | `logAnalyticsWorkspaceResourceId` | **imageManagement** | `logAnalyticsWorkspaceResourceId` |
| **sharedServices** | `logAnalyticsWorkspaceResourceId` | **hostpool** | `existingLogAnalyticsWorkspaceResourceId` |
| **sharedServices** | `avdInsightsDataCollectionRuleResourceId` | **hostpool** | `existingAVDInsightsDataCollectionRuleResourceId` |
| **sharedServices** | `dataCollectionEndpointResourceId` | **hostpool** | `existingDataCollectionEndpointResourceId` |
| **sharedServices** | `azureMonitorPrivateLinkScopeResourceId` | **hostpool** | `azureMonitorPrivateLinkScopeResourceId` |
| **sharedServices** | `avdWorkspaceResourceId` | **hostpool / automatedHostPool** | `existingFeedWorkspaceResourceId` |
| **sharedServices** | `fslogixBackupVaultResourceId` | **hostpool** | `existingFilesBackupVaultResourceId` |
| **sharedServices** | `fslogixBackupPolicyName` | **hostpool** | `existingFilesBackupPolicyName` |
| **sharedServices** | `fslogixBackupVaultResourceId` | **fslogixStorage** | `recoveryServicesVaultResourceId` |
| **sharedServices** | `fslogixBackupPolicyName` | **fslogixStorage** | `fileSharePolicyName` |
| **fslogixStorage** | `fslogixBackupVaultResourceId` | **hostpool / automatedHostPool** | `existingFilesBackupVaultResourceId` |
| **fslogixStorage** | `fslogixBackupPolicyName` | **hostpool / automatedHostPool** | `existingFilesBackupPolicyName` |
| **fslogixStorage** | `fslogixBackupVaultResourceId` | **fslogixStorage** (later expansion) | `recoveryServicesVaultResourceId` |
| **fslogixStorage** | `fslogixBackupPolicyName` | **fslogixStorage** (later expansion) | `fileSharePolicyName` |
| **imageManagement** | `computeGalleryResourceId` | **imageBuild** | `computeGalleryResourceId` |
| **imageManagement** | `artifactsBlobContainerUrl` | **imageBuild** | `artifactsContainerUri` |
| **imageManagement** | `managedIdentityResourceId` | **imageBuild** | `userAssignedIdentityResourceId` |
| **imageManagement** | `buildLogsStorageAccountResourceId` | **imageBuild** | `logStorageAccountResourceId` |
| **imageManagement** | `imageBuildResourceGroupResourceId` | **imageBuild** | `imageBuildResourceGroupId` |
| **imageManagement** | `diskEncryptionSetResourceId` | **imageBuild** | `diskEncryptionSetResourceId` for the source/build region; use `imageVersionTargetRegions[].diskEncryptionSetResourceId` for additional regions |
| **imageBuild** | image definition resource ID | **hostpool** | `customImageResourceId` |

---

## Compliance Configuration Reference

> **For the full ISSO/AO-facing compliance reference** — including control-by-control mappings to NIST SP 800-53 Rev 5 / FedRAMP High, DoD SRG IL4, and IL5, plus always-on controls and a shared-responsibility summary — see **[Compliance Control Mapping](compliance.md)**.

The tables below are a quick developer reference for which parameters to set. All compliance-relevant settings are optional — the solution defaults to functional minimums for maximum compatibility.

### NIST SP 800-53 Rev 5 / FedRAMP High

**Reference:** [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final)

| Control | Template | Parameter | Default | Compliant Value |
| --- | --- | --- | --- | --- |
| **SC-28** Protection of Information at Rest — VM disks | `hostpool.bicep` | `keyManagementDisks` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — FSLogix storage | `hostpool.bicep` | `keyManagementStorage` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — Recovery Services Vault | `hostpool.bicep` | `keyManagementRecoveryServicesVault` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — artifacts/build-log storage | `imageManagement.bicep` | `keyManagementStorageAccounts` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — gallery image versions | `imageManagement.bicep` | `keyManagementGalleryImageVersions` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28(1)** Encryption At Host *(supplemental)* | `hostpool.bicep` | `encryptionAtHost` | `true` | `true` ✅ *(already default — encrypts temp disk and host cache; not the primary IL5 disk encryption mechanism — see note below)* |
| **SC-7 / SC-5** Boundary Protection / DoS Protection | `hostpool.bicep` | `deployBackupAndDiskPrivateEndpoints` | `false` | `true` |
| **CP-9** Information System Backup — FSLogix zone resilience | `hostpool.bicep` | `fslogixProfileStorageRedundancy` | `LocallyRedundant` | `ZoneRedundant` *(zone-enabled regions)* |
| **CP-6** Alternate Storage Site — personal VM backup | `hostpool.bicep` | `recoveryServicesVaultStorageRedundancy` | `LocallyRedundant` | `GeoRedundant` |
| **SI-3 / IA-3** Trusted Launch / integrity | `hostpool.bicep` | `securityType` | `TrustedLaunch` | `TrustedLaunch` ✅ *(already default)* |

> **RSV CMK with private endpoints:** CMK on the personal host pool VM backup vault is fully compatible with `deployBackupAndDiskPrivateEndpoints = true`. Azure Backup is a [trusted Microsoft service](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints#trusted-services) and accesses the encryption Key Vault via the firewall bypass even when `publicNetworkAccess` is `Disabled`. Set `keyManagementRecoveryServicesVault = CustomerManaged` (or `CustomerManagedHSM`) — SC-28 and SC-7 are satisfied simultaneously with no trade-off. For pooled host pools, the shared FSLogix RSV holds only snapshot scheduling metadata (actual profile data stays in the storage account, protected by `keyManagementStorage`), so CMK on that vault has low security value. See [BCDR Guide — Personal Host Pool VM Backup](bcdr.md#personal-host-pool-vm-backup) for full details.

> **Encryption At Host vs. CMK disk encryption:** `encryptionAtHost = true` encrypts the VM's temp disk and OS/data disk caches at the physical host before data reaches Azure Storage. It is a valuable supplemental control but is **not** listed as a compliant path for IL5 storage isolation in the [Azure Government IL5 guidance](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5#disk-encryption-for-virtual-machines). The IL5-compliant approach is **Server-Side Encryption with Customer-Managed Keys via a Disk Encryption Set**, which is exactly what `keyManagementDisks = 'CustomerManagedHSM'` applies. EAH and SSE+CMK are complementary — use both.

> **Storage double encryption:** `requireInfrastructureEncryption` is always `true` for all storage accounts in this solution. Enabling CMK (`CustomerManaged` or `CustomerManagedHSM`) on any storage parameter automatically produces double encryption — no additional configuration is required.

> **Private endpoints:** Supply pre-provisioned DNS zone IDs through the [consumer-specific DNS inputs](#private-dns-parameter-names). `deployBackupAndDiskPrivateEndpoints` controls standard Backup/disk endpoints only; Storage and Key Vault have independent switches. See [Host Pool Deployment Guide — DNS Requirements](hostpool-deployment.md#c-dns-requirements).

---

### IL5 Isolation Requirements on IL4 (Dedicated Hosts + HSM)

**Reference:** [Azure Government isolation guidelines for Impact Level 5](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5)

IL5 data hosted in Azure Government IL4 regions (Arizona, Texas, Virginia) requires **both** compute isolation **and** HSM-backed storage encryption. Both are mandatory per the [DoD Cloud Computing SRG](https://public.cyber.mil/dccs/dccs-documents/); compute isolation alone or encryption alone is not sufficient.

> **Dedicated Hosts are mandatory in US Gov regions.** The IL5 guidance states explicitly: *"When you deploy VMs in Azure Government regions US Gov Arizona, US Gov Texas, and US Gov Virginia, you must use Azure Dedicated Host."* This applies to all VMs including AVD session hosts. In the dedicated DoD regions (US DoD Central, US DoD East) no extra isolation configuration is required — physical separation is provided by design.
>
> **Exemptions:** If Dedicated Hosts are operationally or financially infeasible for your workload, you may request a technical exception through your Authorizing Official (AO). Exceptions must be formally documented in your System Security Plan (SSP) with compensating controls and a written risk acceptance signed by the AO.

> **Encryption At Host is not the IL5 disk encryption mechanism.** The IL5 guidance requires either Azure Disk Encryption (ADE/BitLocker) or SSE with customer-managed keys on the storage holding the disks. `keyManagementDisks = 'CustomerManagedHSM'` implements SSE+CMK via a Disk Encryption Set — this is the correct path. `encryptionAtHost = true` is an additional complementary control but does not satisfy the IL5 storage isolation requirement on its own.

Set the following parameters in addition to the NIST 800-53 values above:

| Requirement | Template | Parameter | Required Value |
| --- | --- | --- | --- |
| Compute isolation (dedicated physical hosts) | `hostpool.bicep` | `deployToDedicatedHosts` | `true` |
| Dedicated host group | `hostpool.bicep` | `dedicatedHostGroupResourceId` | Resource ID of pre-provisioned dedicated host group |
| HSM key protection — VM disks | `hostpool.bicep` | `keyManagementDisks` | `CustomerManagedHSM` |
| HSM key protection — FSLogix storage | `hostpool.bicep` | `keyManagementStorage` | `CustomerManagedHSM` |
| HSM key protection — Recovery Services Vault | `hostpool.bicep` | `keyManagementRecoveryServicesVault` | `CustomerManagedHSM` |
| HSM key protection — artifacts/build-log storage | `imageManagement.bicep` | `keyManagementStorageAccounts` | `CustomerManagedHSM` |
| HSM key protection — gallery image versions | `imageManagement.bicep` | `keyManagementGalleryImageVersions` | `CustomerManagedHSM` |

> **Pre-requisite:** At least one dedicated host must be deployed in a dedicated host group in the target Azure Government region before deploying the host pool. See [Azure Dedicated Hosts documentation](https://learn.microsoft.com/en-us/azure/virtual-machines/dedicated-hosts).

> **Key Vault:** Using `CustomerManagedHSM` deploys Azure Key Vault Premium (FIPS 140 Level 3 validated HSM). To use a pre-existing Key Vault from the security deployment, set `existingEncryptionKeyVaultResourceId` accordingly.
