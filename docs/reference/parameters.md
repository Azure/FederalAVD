[FederalAVD](../../README.md) › [Docs](../README.md) › [Reference](README.md) › Parameters Reference
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../image-build.md) | [**Artifacts**](../artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](../plan/compliance/README.md) | [**BCDR**](../plan/bcdr.md)

# Parameters Reference

Use this page to find the authoritative parameter reference for a deployment. Core inputs, examples,
and compatibility notes live with the component; this page provides the navigation and cross-solution
contracts.

Parameter documentation lives alongside each deployment template. Find the section for your solution below.

The [Image Build Teams prerequisite reference](../../deployments/imageBuild/README.md#requireteamswebrtc)
covers `requireTeamsWebRtc` (default `false`) and installed-runtime reuse. Enable it for host pools
serving supported Linux thin clients or other approved WebRTC endpoints, independently of cloud.

The [Session Host Policy parameter reference](../../deployments/add-ons/sessionHostPolicy/README.md#compute-and-placement-parameters)
covers opt-in `encryptionAtHost`, `diskEncryptionSetResourceId`, `availabilitySetResourceId`,
`enableAcceleratedNetworking`, `enableOsDiskExpansion`, and optional `diskSizeGB` (zero leaves
capacity unmanaged; 1-4095 GiB enables grow-only VM-request sizing). Partition expansion can run
without a capacity target; positive targets also provide a readiness check and rerun marker.
Assign before adding hosts through the portal or another deployment process. Existing-host
remediation requires operator-managed maintenance; the add-on does not separately resize managed
disks or manage VM power state. Availability Set assignment is creation-time only.

FSLogix `ShardOSS` and nonempty `fslogixOSSGroups` require supported domain-joined session hosts.
Current `EntraKerberos-Hybrid` means hybrid users on Entra-only joined hosts, so use `ShardPerms`
without Cloud Cache, or use unsharded Cloud Cache. Parameter-file and policy guards reject
unsupported OSS requests explicitly. Entra Domain Services OSS is untested in a live deployment. See
[Cloud Cache and sharding](../plan/architecture.md#cloud-cache-and-sharding) for the sharding compatibility check
and how additional-host and replacer deployments derive it. See
[the OSS identity boundary](features.md#object-specific-settings-and-session-host-identity).

The [Image Validation parameter reference](../../deployments/add-ons/imageValidation/README.md#parameters)
covers explicit resource names, existing image-version and credentials inputs,
VM network/security settings, artifact customizations, and resource-type tags.
Image Validation builds its own runtime settings; it does not expose naming
conventions or an additional app-settings parameter.

The [FSLogix Profile Management configuration reference](../../deployments/add-ons/fslogixProfileManagement/readme.md#configuration-and-permissions)
covers `fileShareName` (compatibility default `profilecontainers`; set `profile-containers` explicitly for current host-pool shares). Set it through the Portal's
**Script > Settings** or a deployment parameter to select one existing Azure Files
share name across all configured subscriptions and storage accounts.

---

## Core Deployments

| Solution | Parameters | Examples |
| --- | --- | --- |
| **Networking** | [networking/README.md](../../deployments/networking/README.md) | [parameter files](../../deployments/networking/README.md) |
| **Standard PoC** | [hostpoolPoc/README.md](../../deployments/hostpoolPoc/README.md) | [example parameters](../../customer-examples/parameters/hostpoolPoc/poc.hostpoolPoc.parameters.json) |
| **AVD Shared Services** | [sharedServices/README.md — Parameters](../../deployments/sharedServices/README.md#parameters) | [shared-services examples](../../customer-examples/parameters/sharedServices/) |
| **Image Management** | [imageManagement/README.md — Parameters](../../deployments/imageManagement/README.md#parameters) | [imageManagement/README.md — Examples](../../deployments/imageManagement/README.md#examples) |
| **Image Build** | [imageBuild/README.md — Parameters](../../deployments/imageBuild/README.md#parameters) | [imageBuild/README.md — Examples](../../deployments/imageBuild/README.md#usage-examples) |
| **Host Pool (standard management)** | [hostpools/README.md — Parameters](../../deployments/hostpools/README.md#parameters) | [hostpools/README.md — Examples](../../deployments/hostpools/README.md#usage-examples) |
| **Automated Host Pool (Session Host Configuration)** | [automatedHostPools/README.md](../../deployments/automatedHostPools/README.md) | [starter parameters](../../customer-examples/parameters/automatedHostPools/example.automatedHostPool.parameters.json) |

For automated host pools, `desktopFriendlyName` is optional (default `''`, maximum 20 characters).
Leave **Session Desktop Friendly Name** blank, omit the deployment parameter, or pass an empty
string to skip renaming the session desktop.

Standard and automated host pools and the FSLogix Storage add-on accept
`domainJoinDeploymentVirtualMachine` (default `false`). For AD DS or Entra Domain Services, it
joins an otherwise-required temporary helper using existing domain information and credentials.
Host pools reuse the session-host OU; the add-on uses its deployment VM OU override or storage OU.
The add-on cannot join externally managed helpers. Azure NetApp Files retains its automatic helper
domain join. See the [standard host-pool guidance](../../deployments/hostpools/README.md#deployment-vm-domain-join)
and [FSLogix Storage guidance](../../deployments/add-ons/fslogixStorage/README.md#deployment).

The [FSLogix Storage backup contract](../../deployments/add-ons/fslogixStorage/README.md#azure-files-snapshot-backup)
supports existing vaults or opt-in shared/dedicated vault creation with `deployFSLogixBackupVault`,
`backupVaultScope`, name overrides, `fslogixBackupRetentionDays`, and `fslogixBackupTimeZone`.
New add-on vaults accept `backupConnectivity` (`Private` by default, `Public`, or `Custom`),
`backupPrivateEndpoint`, and `backupPublicNetworkAccess` for independent Advanced choices.
Private connectivity requires `backupPrivateEndpointSubnetResourceId` and the existing
`backupPrivateDnsZoneResourceId`, `blobPrivateDnsZoneResourceId`, and `queuePrivateDnsZoneResourceId`
zones when `backupPrivateDnsZoneIntegration` is true (default). Set it false only with working
external DNS. It is independent of storage networking; existing vaults are never reconfigured.
All shared FSLogix backup registration excludes `office-containers`; previously enrolled Office
shares require explicit operator removal from protection.

Standard host pools and the FSLogix Storage add-on use separate Azure Files accounts whenever
Office containers are enabled. `fslogixOfficeStorageTier` and `fslogixOfficeStorageRedundancy`
default to `Inherit`; `fslogixOfficeShareSizeInGB = 0` inherits the Profile quota. Existing Office
account arrays must be explicitly paired with Profile arrays in shard order and cannot overlap.
Generated accounts use central `fslpc` / `fsloc` prefixes; preserve explicit Profile prefixes when
updating an existing deployment. No data migration, account rename/deletion, or removal of
existing Office backup protection occurs automatically. Azure NetApp Files retains separate volumes.
See [standard host-pool storage](../../deployments/hostpools/README.md#profile-and-office-account-separation)
and the [add-on role-array contract](../../deployments/add-ons/fslogixStorage/README.md#profile-and-office-storage-accounts).
The disposable Standard PoC remains Profile-only.

<details>
<summary><b>Compatibility and migration notes</b></summary>

`fslogixStorageKerberosEncryptionType` has been removed from the standard and automated host-pool
templates. Remove that entry from existing parameter files before deploying the updated templates.
New Azure Files storage always uses AES256 Kerberos tickets; there is no encryption selector in the
shared FSLogix modules. Azure NetApp Files never consumed this parameter and separately enables AES
encryption on created AD connections. Existing/adopted storage is not reconfigured.

See [Azure Files security and client compatibility](../plan/architecture.md#azure-files-security-and-client-compatibility)
for supported-client prerequisites and per-shard live validation.

</details>

Azure Files media is `Standard` (HDD) or `Premium` (SSD). Billing is independently selected
with `fslogixProfileStorageBillingModel` (`Legacy`, the Bicep default, or `ProvisionedV2`)
and `fslogixOfficeStorageBillingModel` (`Inherit`, `Legacy`, or `ProvisionedV2`).
New Portal deployments default to SSD provisioned v2; omitted parameters in old files preserve
legacy behavior. V2 uses `FileStorage` with `StandardV2_LRS/ZRS` or `PremiumV2_LRS/ZRS`.
`StorageV2` does not mean provisioned-v2 billing. Cloud Cache retains existing support;
Microsoft recommends SSD. See the
[tier/billing and Cloud Cache guidance](../../deployments/add-ons/fslogixStorage/README.md#profile-and-office-storage-accounts).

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
<details>
<summary><b>Compatibility aliases and migration</b></summary>

Generic tuning aliases and composite backend/tier values have been removed, as have account-ID
aliases and the storage add-on's generic prefix alias. Use the canonical Profile account inputs
and tags; see [migration requirements](../plan/architecture.md#consumer-contract-migration-and-consistency).

</details>

Shared authentication and group inputs remain neutral; Azure Files uses shard count/index inputs.
Backend selection remains in `fslogixStorageService`. The Portal does not shard NetApp volumes;
selected-group restrictions control access to the existing Profile and Office volumes. Profile media
is ignored with NetApp; NetApp service level is ignored with Azure Files. NetApp rejects nondefault
Azure Files billing, performance, redundancy and Office overrides. Its Profile quota remains the
quota for both NetApp volumes. Explicit null values are not accepted for these tuning inputs; use
blank for generated Profile account naming.

For each role, `fslogixProfileProvisionedIops` / `fslogixOfficeProvisionedIops` and
`fslogixProfileProvisionedThroughputMiBps` / `fslogixOfficeProvisionedThroughputMiBps` default
to zero, selecting the recommendation calculated from that role's capacity. Nonzero performance
inputs require v2. V2 global limits are 32-262144 GiB, SSD 3000-102400 IOPS / 100-10340 MiB/s,
and HDD 500-50000 IOPS / 60-5120 MiB/s. Regional/account limits can be lower; validate the target
environment. Capacity and performance are billed as provisioned, not as consumed.
Existing-resource arrays do not resize, convert or migrate accounts. See the
[design compatibility contract](../plan/architecture.md#provisioned-v2-sizing-and-compatible-interfaces).

---

FSLogix share names are fixed by `fslogixContainerType`, not independently configurable.
Profile modes use `profile-containers`; Profile + Office modes additionally use
`office-containers`. The same selection determines Cloud Cache. SHR and additional-host templates
accept only the four canonical container values and explicit local/remote Profile and Office arrays.
<details>
<summary><b>Legacy input handling</b></summary>

Generic consumer account input aliases and legacy container labels have been removed.
Legacy policy share-name parameters remain accepted for compatibility but do not override the
container type. The storage add-on retains its derived `fileShareNames` output.

</details>
See the [container configuration contract](../plan/architecture.md#container-type-is-the-fslogix-configuration-source-of-truth).

## Naming Convention

Most FederalAVD deployments control resource names through the `namingConvention` parameter. The default value produces CAF-compliant names. When customized, pass the same parameter object to solutions that support it for a consistent enterprise naming strategy. Image Validation instead takes complete resource names. Azure Virtual Desktop owns automated session-host VM, OS disk, and NIC names and exposes only a VM name prefix; see [Solution Limitations](../plan/limitations.md#automated-host-pool-limitations).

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
has been removed; see the [Networking migration example](../../deployments/networking/README.md#namingconvention)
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
[explicit deployment locations](../solutions/host-pools/README.md#explicit-deployment-locations).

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
Other add-ons retain their existing flat contracts. The disposable Host Pool PoC uses a fixed
restricted Storage policy instead of exposing networking parameters.

FSLogix Storage uses independent networking policies per service family. Each policy applies only
to resources created by the deployment, not adopted resources, AVD connection/feed
access, Recovery Services vaults, NetApp Files, or monitoring.

FSLogix Profile Management retains its original `endpointType` (`private`, `service`,
`public`), `subnetResourceId`, `functionAppDelegatedSubnetResourceId`, and
`azureBlobPrivateDnsZoneResourceId` / `azureFunctionAppPrivateDnsZoneResourceId` /
`azureKeyVaultPrivateDnsZoneResourceId` inputs. Its parent translates those inputs
to the current shared modules. See its
[networking and compatibility reference](../../deployments/add-ons/fslogixProfileManagement/readme.md#configuration-and-permissions)
for mode-specific requirements and parameter-file migration.

Image Validation likewise retains its original 43-parameter interface:
`endpointType` (`private`, `service`, `public`), `subnetResourceId`,
`functionAppDelegatedSubnetResourceId`, and the same three `azure*` DNS names.
Its required VM subnet is also the private endpoint subnet in private mode.
The parent translates these inputs without changing shared modules or the timer.
See its [networking and migration reference](../../deployments/add-ons/imageValidation/README.md#parameter-file-compatibility).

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
resources whose networking is managed by their owner. Their Portal forms offer:

- **Private connectivity** (default): private endpoints and disabled public access, with one PaaS
  subnet and one DNS subscription. Namespace-specific DNS zones remain selectable.
- **Public endpoint with service endpoints**: separate
  service-endpoint subnet allowlists for newly created Azure Files and Key Vaults, without private endpoints.
- **Unrestricted public connectivity**: enabled Storage/Key Vault public access without their private endpoints or
  network allowlists. Authentication and authorization are still required. Hidden PaaS subnet
  and DNS selections export empty strings.

Both forms apply the PaaS choice to Backup: Private disables vault public access and
creates an endpoint; Restricted and Public enable vault public access without an endpoint.
Recovery Services does not support IP/subnet allowlists, so Restricted warns that the new vault
has unrestricted public network access. Independent service settings remain available in parameter files.

The host-pool entry templates expose independent public-access policies and optional IP/subnet
allowlists. The Restricted preset uses two independent string arrays:
`storageServiceEndpointSubnetResourceIds` and `keyVaultServiceEndpointSubnetResourceIds`.
For new Azure Files storage, each form requires at least one client subnet and defaults
to the session-host subnet when it is eligible. Keep it selected and add other client subnets as
needed. An omission infobox is advisory if another subnet is selected. For a new encryption
vault used by confidential VM disk encryption, the Standard form automatically includes the
session-host/deployment-VM subnet. The form displays an advisory error when that subnet
lacks a required service endpoint. Enable the
endpoint before deployment and validate connectivity. With no Key Vault subnet rules, ordinary
direct access is denied; the configured trusted-services bypass remains. An existing encryption
vault is unchanged and must already permit the deployment VM's key operations. The templates
never enable service endpoints on existing subnets or silently change the mode.
Hidden/stale allowlists are cleared when the resource is adopted or the preset changes. Storage accepts
regional `Microsoft.Storage` or cross-region `Microsoft.Storage.Global`; Key Vault requires
`Microsoft.KeyVault`.

IP/CIDR rules, independent service policies, combined public/private access and independent endpoint
placement are supported directly by both Host Pool entry templates. Export the simple form's
parameters, edit the service-specific inputs, and deploy the same entry template. No standalone
predeployment is required solely for advanced networking. Subnet rules do not enable service
endpoints on existing subnets. Public policies and private endpoint flags are independent.

Use [Shared Services](../../deployments/sharedServices/README.md) or the
[FSLogix Storage add-on](../../deployments/add-ons/fslogixStorage/README.md) when resources need a
separate/shared ownership lifecycle, not merely to obtain IP rules or independent policies.
For add-on-owned storage, select existing storage and pass its Profile and
applicable Office outputs to the matching `fslogixExistingLocal*StorageAccountResourceIds` inputs.
Keep remote Cloud Cache arrays separate and preserve role/shard ordering. Prepare DNS, authorized
initialization access, and session-host connectivity before consumption; adoption does not
silently authorize a host subnet.

Recovery Services vaults (`Microsoft.RecoveryServices/vaults`) manage backups. Key Vaults
(`Microsoft.KeyVault/vaults`) store credentials and encryption keys; they are separate resource
types. Existing parameter names containing `BackupVault` remain unchanged for compatibility.

Private DNS selectors use the service/subresource names from Microsoft's
[private endpoint DNS reference](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns).
In particular, the Recovery Services vault's DNS service is **Azure Backup (AzureBackup)**, not
Key Vault. **Azure Key Vault (vault)** uses the separate `privatelink.vaultcore.*` zone.
Storage `file`, `blob`, and `queue` zones remain distinct; Azure Backup also uses Blob and Queue.
AVD `connection` and `feed` share one zone, while `global` uses a separate zone. Tooltips show the
documented Azure Commercial and Government names; the submitted value remains the existing zone's
resource ID, not its label or a hard-coded suffix. Other clouds retain their existing selection
and deployment behavior.

| Input | Standard | Automated |
| --- | --- | --- |
| Public access for new Storage | `storagePublicNetworkAccess`: `Disabled` (default), `EnabledWithRestrictions`, or `Enabled` | Same |
| Public access for new Key Vaults | `keyVaultPublicNetworkAccess`: same modes, default `Disabled` | Same |
| Public access for new Recovery Services vaults | `backupPublicNetworkAccess`: `Disabled` (default) or `Enabled`; no IP/subnet firewall | Same |
| Azure Files allowed public IPs/CIDRs | `storagePermittedIPs`: `[]` | Same |
| Key Vault allowed public IPs/CIDRs | `keyVaultPermittedIPs`: `[]` | Same |
| Azure Files allowed source subnets | `storageServiceEndpointSubnetResourceIds`: `[]` | Same |
| Key Vault allowed source subnets | `keyVaultServiceEndpointSubnetResourceIds`: `[]` | Same |
| Common endpoint default | `deployPrivateEndpoints`, default `true`; explicit service flags override it | Same, for Key Vault/Backup only |
| Key Vault/Backup endpoint overrides | `keyVaultPrivateEndpoint`, `backupPrivateEndpoint`, default to `deployPrivateEndpoints` | Same |
| New Azure Files endpoints | `storagePrivateEndpoint`, defaults to `deployPrivateEndpoints` | `fslogixPrivateEndpoint`, default `true` |
| Disk Access endpoint override | `diskPrivateEndpoint`, defaults to `deployPrivateEndpoints`; Personal backup only | Not applicable |
| Common Key Vault/Backup subnet default | `operationsPrivateEndpointSubnetResourceId` | Same |
| Key Vault/Backup subnet overrides | `keyVaultPrivateEndpointSubnetResourceId`, `backupPrivateEndpointSubnetResourceId`, default to the common operations subnet | Same |
| Storage subnet | `storagePrivateEndpointSubnetResourceId`, defaults to `hostPoolResourcesPrivateEndpointSubnetResourceId` | `fslogixPrivateEndpointSubnetResourceId` |
| Disk Access subnet | `diskPrivateEndpointSubnetResourceId`, defaults to `hostPoolResourcesPrivateEndpointSubnetResourceId` | Not applicable |
| File zone | `azureFilesPrivateDnsZoneResourceId` | `azureFilePrivateDnsZoneResourceId` |
| Other PaaS zones | `azureKeyVaultPrivateDnsZoneResourceId`, `azureBackupPrivateDnsZoneResourceId`, `azureBlobPrivateDnsZoneResourceId`, `azureQueuePrivateDnsZoneResourceId` | Same |
| Backup zone integration | `backupPrivateDnsZoneIntegration`: `true` (default); `false` requires external DNS | Same |

The Portal puts connectivity first, followed by conditional private subnet/DNS controls and
Restricted service-endpoint selectors in the same **PaaS connectivity** section; there is no
separate private endpoint placement heading. It populates applicable PaaS subnet inputs from
one selection. CLI private endpoint flags
and public-access modes remain explicit and independent; disabling endpoints does not enable public
access. Each active endpoint requires an explicit service subnet or its common subnet default;
neither falls back to the session-host subnet.
Both forms use an **Integrate private DNS zones** checkbox. Unchecking it hides the DNS
subscription and every zone selector, stops DNS discovery, and exports empty zone IDs.
It also exports `backupPrivateDnsZoneIntegration: false`; Backup private endpoints remain
enabled without a DNS zone group. All required DNS records must then be managed externally.
CLI defaults retain `backupPrivateDnsZoneIntegration: true`, requiring a Backup zone for new
Backup endpoints unless explicitly opted out. Standard Backup and Disk Access use the same Blob zone input.
Disk Access retains the Personal-host-pool plus backup workflow, including adopted Recovery Services vaults.
Automated has no Disk Access endpoint workflow; its managed-disk deny-export policy is separate.

With external DNS, configure and maintain all required records before using the endpoints.
[Azure Backup custom DNS guidance](https://learn.microsoft.com/en-us/azure/backup/private-endpoints)
also requires records for Blob/Queue endpoints that can appear after registration and initial backup.
The checkbox does not configure or validate external DNS. Incremental redeployment with integration
off does not delete existing DNS zone groups or endpoints; review existing registrations separately.
Standalone Shared Services, FSLogix Storage and PoC callers retain DNS integration by default.

The checkboxes retain the sandbox's checked default, matching the existing AVD DNS controls.
The published Form View schema does not declare `CheckBox.defaultValue`; verify the initial
checked state and unchecked visibility/output behavior in the live Portal before publication.

For new pooled Azure Files and Standard Personal VM vaults, both forms derive applicable Backup
connectivity from the PaaS preset.
Microsoft's [workload-specific guidance](https://learn.microsoft.com/en-us/azure/backup/backup-azure-private-endpoints-concept#recommended-and-supported-scenarios)
states that Azure Files snapshot backup/restore and VM backup/disk restore do not require vault
private endpoints; VM file-level recovery needs private connectivity when public access is
disabled. Verify backup and restore for the target workload/cloud. No adopted vault ACLs change.
Incremental deployments do not delete previously created private endpoints when flags are disabled.

AVD routing, public access, three independent subnet selections, and AVD DNS integration remain
separate from PaaS. New monitoring defaults to existing AMPLS attachment in the forms, with
workspace ingestion/query and DCE public access disabled. Opt out for public monitoring.
Both entries accept `azureMonitorPrivateLinkScopeResourceId`; adopted monitoring is unchanged.
The platform must supply working AMPLS endpoints and DNS. See [host-pool placement](#host-pool-subnet-placement).

#### Migrating host-pool parameter files

AVD route defaults are now `FeedAndHostPool` for new feed workspaces and `HostPool` for adopted
feeds. Supply the applicable AVD endpoint subnet/DNS inputs, or explicitly set
`avdPrivateLinkPrivateRoutes: None` to retain public routes. Selected private routes default to
Disabled public access; explicit public-access overrides remain supported. Adopted feeds retain
their owner-controlled networking unless feed management is selected.
New FSLogix add-on Recovery Services vaults now default to private connectivity; supply subnet/DNS inputs
or explicitly select `backupConnectivity: Public` for the previous public behavior.

The established flat subnet and DNS names are retained. Remove experimental `paasNetworking`,
`privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds` root inputs from host-pool
files; they are not accepted. Move PaaS settings into the flat inputs above, and AVD subnet/DNS
IDs into the inputs below. Customer files are not changed automatically.

Replace `paasPublicNetworkAccess` with all three service policies. To preserve the previous presets:
`Disabled` becomes Disabled for all three; `Enabled` becomes Enabled for all three;
`EnabledWithRestrictions` becomes Restricted Storage, Disabled Backup, and Restricted Key Vault
only when its subnet list is nonempty (otherwise Disabled). Use `EnabledWithRestrictions`, not
the UI label Restricted, in parameter files. The generic PaaS input has no compatibility alias.

Move former generic `permittedIPs`/`fslogixPermittedIPs` rules into the appropriate
`storagePermittedIPs` and/or `keyVaultPermittedIPs` arrays. Rules can be IP-only, subnet-only,
or mixed. Keep explicit service endpoint flags/placement overrides when using different topologies;
common endpoint/subnet inputs remain defaults rather than mandatory shared placement.
The former `Auto` public-access mode is not accepted. Review omitted defaults: public access is Disabled,
endpoints default on, and Automated FSLogix placement no longer falls back to the VM subnet.
Regenerate/export parameters from the simplified form or migrate a customer-owned copy.

For example, this **Standard** parameter fragment keeps Key Vault private while allowing only
approved public IPs to reach Storage. Merge it into the exported parameters before deployment:

```json
{
  "storagePublicNetworkAccess": { "value": "EnabledWithRestrictions" },
  "storagePermittedIPs": { "value": ["203.0.113.10"] },
  "storageServiceEndpointSubnetResourceIds": { "value": [] },
  "keyVaultPublicNetworkAccess": { "value": "Disabled" },
  "backupPublicNetworkAccess": { "value": "Disabled" },
  "deployPrivateEndpoints": { "value": false },
  "storagePrivateEndpoint": { "value": false },
  "keyVaultPrivateEndpoint": { "value": true },
  "backupPrivateEndpoint": { "value": false },
  "keyVaultPrivateEndpointSubnetResourceId": {
    "value": "<key-vault-private-endpoint-subnet-resource-id>"
  }
}
```

For **Automated**, replace `storagePrivateEndpoint` with `fslogixPrivateEndpoint`.
Replace illustrative IDs/IPs, supply the existing Vault DNS zone or working external DNS,
and authorize both deployment/helper and session-host access paths. Use individual IPv4 addresses,
not /31 or /32 CIDRs, for single-host Storage rules; see [Storage firewall limits](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations).
IP rules do not authorize
private-address or same-region Storage traffic; use suitable service-endpoint subnets or private
connectivity for those paths. Existing Key Vault trusted-service exceptions are unchanged.
Do not resubmit the simplified form to preserve an advanced configuration; redeploy the edited file.

### Typed networking solution rollout

Session Host Replacer uses sealed
`infrastructureNetworkingConfig`, `privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds` objects.
Its form separates app inbound access, outbound VNet integration, and runtime Storage connectivity.
Storage offers Private, Restricted and Public when outbound integration is enabled; without
integration, the form allows only unrestricted Public Storage. Advanced policies remain available
through parameter files, not a Custom UI mode. Host Pools, Shared Services, and
Image Management use flat networking contracts.

**SHR parameter-name migration:** rename `parameters.functionAppNetworkingConfig` (or the earlier
`parameters.paasNetworking`) to `parameters.infrastructureNetworkingConfig` in ARM parameter files, retaining
the complete `value` object unchanged. For Bicep parameter files or module calls,
rename the parameter/argument to `infrastructureNetworkingConfig`. Old names are not
accepted. The outer subnet and DNS object parameter names remain unchanged, but replace
`privateEndpointSubnetResourceIds.sharedResources` with separate `storage` and `functionApp`
members. To preserve shared placement, copy the former subnet ID into both members.
Only active endpoint families require subnet IDs. DNS namespace keys remain unchanged.
Also rename `privateLinkScopeResourceId` to `azureMonitorPrivateLinkScopeResourceId`,
`zoneRedundant` to `appServicePlanZoneRedundant`, and `tagScalingPlanExclusionTag` to
`tagScalingPlanExclusion`; their types, defaults and runtime behavior are unchanged.
See the [SHR migration reference](../add-ons/session-host-replacer/plan.md#function-app-and-operator-network-access).
Do not modify runtime Function App settings or continuation state for these deployment-input changes.
The object configures this add-on's runtime Storage and Function App inbound access,
not existing FSLogix storage accounts.

| Solution | Families | Endpoint placement | DNS namespaces |
| --- | --- | --- | --- |
| Session Host Replacer | `storage`, `functionApp` | `storage`, `functionApp` | `blob`, `table`, `websites` |

Each object defaults to `{}`; omitted fields normalize to private endpoints and disabled public
access. Family overrides preserve explicit false and independent IP/subnet arrays. Restricted
connectivity without a private endpoint requires usable allowed sources for each newly created
applicable family. Recovery Services has no IP/subnet firewall equivalent.
Existing/adopted resources remain owner-managed. Native resource-module inputs are unchanged.

For this typed entry, move former service public/private settings and allowlists into the
corresponding family object, subnet placement into the matching `privateEndpointSubnetResourceIds` member,
and zone IDs into the supported namespace members. Select only applicable keys from Networking
outputs rather than passing the entire object into a narrower sealed parameter.

Session Host Replacer keeps runtime Storage and operator app/SCM sources independent. Private
or subnet-restricted Storage requires separate `functionAppDelegatedSubnetResourceId` outbound integration.
For Restricted Storage, the form defaults its allowlist to the eligible selected outbound subnet;
the submitted allowlist must include it. Parameter files receive no implicit subnet authorization. See
[Replacer networking](../add-ons/session-host-replacer/plan.md#function-app-and-operator-network-access).
Offline checks do not prove Portal rendering, DNS resolution, or client connectivity.

### Image Management networking

Image Management uses flat resource-specific networking parameters with unchanged CLI defaults:

**Public-access parameter migration:** rename the former `paasPublicNetworkAccess` to
`storagePublicNetworkAccess` in Image Management parameter files and module calls.
The `Auto` default and allowed modes are unchanged; there is no legacy-name alias.

| Parameter | Default | Description |
| --- | --- | --- |
| `storageNetworkAccess` | `PublicEndpoint` | `PublicEndpoint`, `PrivateEndpoint`, or `ServiceEndpoint`; selects whether private endpoints are created |
| `storagePublicNetworkAccess` | `Auto` | Public-access mode for both new artifacts and build-log Storage accounts: `Auto`, `Disabled`, `EnabledWithRestrictions`, or `Enabled` |
| `storagePermittedIPs` | `[]` | Independent IP/CIDR allowlist for both created Storage accounts |
| `storageServiceEndpointSubnetResourceIds` | `[]` | Independent allowlist of existing service-endpoint subnet IDs |
| `privateEndpointSubnetResourceId` | `''` | Existing subnet shared by both private endpoints; required only for created accounts using `PrivateEndpoint` |
| `azureBlobPrivateDnsZoneResourceId` | `''` | Optional existing Blob private DNS zone for both private endpoints |

Auto preserves `main`'s firewall inference: without rules, PrivateEndpoint disables public access
and other topologies allow it; with rules, public access is enabled with a deny-by-default firewall.
For explicit policy, Disabled retains rules but disables public access; Enabled allows the public
endpoint; EnabledWithRestrictions denies sources not in the allowlists, subject to the existing
`AzureServices` bypass. `ServiceEndpoint` does not configure subnets or independently override Auto.

The form keeps its Private default and emits explicit policy, with Restricted and Public options.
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
See the [Image Management networking guide](../../deployments/imageManagement/README.md#networking--security).

### FSLogix module parameter alignment

The shared FSLogix composer and its Azure Files adapter use Storage-prefixed inputs.
Host Pool callers map their flat Storage placement input into the Storage subnet input;
single-service callers keep Storage-prefixed subnet parameters. This breaks the former internal module contract;
shared composer inputs remain separate parameters with unchanged types and defaults.
Standard and Automated Host Pools map their flat inputs into those existing module inputs and
forward independent Storage public-access policies, IP arrays and service-endpoint subnet arrays.

| Former module input | FSLogix Storage entry, composer, and Azure Files adapter input | Resource-level destination |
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
See [deployment intent and Azure-shaped inputs](../plan/architecture.md#deployment-intent-and-azure-shaped-inputs)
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
the host-pool-resource subnet, including when its Recovery Services vault is adopted.

One PaaS DNS subscription serves namespace-specific zone selectors. PaaS DNS integration is
independent of AVD DNS integration. The checkbox controls all PaaS namespaces, including Backup;
unchecked hides DNS selectors and requires external DNS without disabling endpoints.
`backupPrivateDnsZoneIntegration` defaults to true for parameter-file deployments, preserving
the Backup zone requirement unless explicitly false. Missing required placement/DNS fails
explicitly. Public and entirely adopted PaaS paths export no new PaaS placement or zone IDs.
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

The Key Vault Settings form asks whether the newly deployed vault will support current or
planned customer-managed keys, mapped to `keyVaultSupportsCustomerManagedKeys` (default `true`).
CMK use forces soft delete and purge protection to Enabled in the form and deployment.
Non-CMK use permits disabling purge protection; soft delete remains Enabled for new vaults.
See [Shared Services vault parameters](../../deployments/sharedServices/README.md#shared-key-vault-and-credentials).
Operations selects `privateEndpointSubnetResourceId` for Key Vault and Backup endpoints.
AVD Control Plane selects independent `workspaceFeedPrivateEndpointSubnetResourceId` and
`globalFeedPrivateEndpointSubnetResourceId` values; those networks may differ from Operations
and from each other. Monitoring's AMPLS connectivity remains platform-owned.

`privateEndpoint` controls the shared Key Vault endpoint and now defaults to `true` in ARM/CLI and the Portal.
`keyVaultPublicNetworkAccess` controls the new shared Key Vault only and defaults to `Disabled`;
explicit `Auto` remains available for legacy inference. Backup, monitoring and AVD networking
are independent.
Rename the former Shared Services `paasPublicNetworkAccess` input to
`keyVaultPublicNetworkAccess` in parameter files and module calls; the old name is not accepted.
`permittedIPs` retains its empty-array default; `keyVaultServiceEndpointSubnetResourceIds`
adds an independent allowlist of existing Microsoft.KeyVault-enabled subnets. Subnets are never
modified. Restricted (`EnabledWithRestrictions`) with neither subnet allowances nor nonblank IP
rules disables new vault public access. Selected subnet allowances or parameter-file IP rules
enable deny-by-default restricted public access. The Shared Services Portal form requires at least
one eligible Key Vault client subnet in Restricted and emits no IP rules. For disabled public
access without private endpoints or IP-only rules, use a parameter file. Explicit Disabled,
Enabled, and legacy Auto behavior is unchanged.
The existing AzureServices bypass supports documented trusted-service operations even when public
access is disabled; arbitrary VM/helper/administrator access still needs an authorized path.
`backupPrivateEndpoint` defaults to `privateEndpoint`, and
`backupPublicNetworkAccess` defaults to Disabled with a Backup endpoint, otherwise Enabled.
The Portal likewise defaults Backup to Private Endpoint with public access Disabled.
Explicit Backup values allow independent connectivity.
Backup endpoints require Azure Backup, Blob, and Queue DNS IDs even when optional Key Vault
DNS integration is disabled. Adopted resources are not reconfigured.

**Migration from public defaults:** when new Key Vault or Backup endpoints are created,
omitting networking now requires `privateEndpointSubnetResourceId`; private Backup also requires
all three DNS IDs. Monitoring-only and entirely adopted resource paths require no new Operations
subnet. To preserve public Key Vault deployments, explicitly set `privateEndpoint: false` and
`keyVaultPublicNetworkAccess: Enabled` or `EnabledWithRestrictions`. For public Backup, explicitly set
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
See [Shared Services networking](../../deployments/sharedServices/README.md#networking-and-diagnostics).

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
Loaded-empty inventories show an empty-value availability option rather than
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

The following table describes explicit public-access modes. Standard and Automated Host Pools
accept all three through independent `storagePublicNetworkAccess` and
`keyVaultPublicNetworkAccess` inputs, with separate IP and subnet arrays. Their Backup policy
accepts only Disabled/Enabled and is independent of those firewall-capable services.

| Value | Public endpoint | Firewall default action |
| --- | --- | --- |
| `Disabled` | Disabled regardless of IP/subnet rules or private endpoint selection | Deny |
| `EnabledWithRestrictions` | Enabled alongside any private endpoints | Deny unmatched traffic, including with empty rule lists |
| `Enabled` | Enabled alongside any private endpoints | Allow all networks, regardless of stored allow rules |

The simplified forms default to Private connectivity; SHR separately defaults app public
access Off, its app private endpoint On, outbound integration On, and Storage Private.
CLI defaults remain solution-specific: Image Management retains `Auto`, and Shared Services
accepts explicit `Auto` for legacy inference. Consult each entry's contract before omitting inputs.
Existing resources are not presented as editable ACLs.

The simplified Host Pool forms have no IP/CIDR grids and emit empty IP arrays. Image Management,
Shared Services, and FSLogix Storage expose IP/CIDR grids for restricted public access and Custom
mode for independent public/private choices. Inactive service-endpoint
allowlists and private placement/DNS outputs are cleared when the selected preset makes them
inapplicable. Advanced owner-template parameter files can retain independent public/private
settings, IP rules and subnet rules where supported. Stored rules do not enable a Disabled
public endpoint or restrict an unrestricted Enabled endpoint. Service endpoints use the
**public** PaaS endpoint and do not provide connectivity when public access is Disabled.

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
FSLogix Storage. Standard and Automated Host Pools expose the same Storage/Key Vault subnet
and IP arrays directly, with independent public-access and private endpoint settings.
Predeployment/adoption is needed only for a separately owned resource lifecycle:

| Parameter | Applies to | Required endpoint on each existing subnet |
| --- | --- | --- |
| `storageServiceEndpointSubnetResourceIds` | New FSLogix Azure Files accounts or artifacts/logs storage; SHR uses `infrastructureNetworkingConfig.storage.serviceEndpointSubnetResourceIds` for runtime storage | `Microsoft.Storage` for compatible regional access, or `Microsoft.Storage.Global` for cross-region access where supported |
| `keyVaultServiceEndpointSubnetResourceIds` | New credential/encryption Key Vaults, including inline Host Pool resources | `Microsoft.KeyVault` |
| `infrastructureNetworkingConfig.functionApp.serviceEndpointSubnetResourceIds` | SHR Function App inbound access restrictions, including SCM's main-rule setting | `Microsoft.Web` |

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
SHR's form offers the eligible outbound subnet as the Restricted Storage default after inventory
loading; review the resulting selection and add any operator/recovery sources. Those sources
may be in other VNets. Advanced parameter files must explicitly include the outbound subnet
when using subnet-restricted Storage without a private endpoint.

FSLogix Profile Management and Image Validation are legacy-interface exceptions: their `service` mode
explicitly passes both selected subnets to the shared runtime Storage and inbound
Function App allowlists. Image Validation retains only its VM subnet in the
encryption-vault allowlist. This does not authorize access to existing profile shares;
their owner must allow the outbound integration subnet on each target account.

The disposable Host Pool PoC owns its new host subnet. It enables `Microsoft.Storage` on that
subnet, includes it in the restricted storage ACL, and creates networking before storage ACLs.

For example, authorize service endpoints without public IP rules:

```json
{
"storagePublicNetworkAccess": { "value": "EnabledWithRestrictions" },
"storagePrivateEndpoint": { "value": false },
"storagePermittedIPs": { "value": [] },
"storageServiceEndpointSubnetResourceIds": {
  "value": [
    "<hosts-subnet-resource-id>",
    "<function-app-subnet-resource-id>"
  ]
}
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
`Resource Group: ResourceGroupName` on the description line. The affected networking forms also
display the parent VNet region and sort the inventory by VNet name before flattening.
Region checks do not capture an outer subnet
variable inside a nested VNet lambda. The Microsoft Learn ArmApiControl page does
not document the `.transformed` runtime binding; explicitly confirm inventory
population and cold-load reactivity during that Portal smoke test.

#### Secure-first Portal connectivity

Standard and Automated Host Pools, Image Management, Shared Services (new Key Vaults),
and FSLogix Storage (new Azure Files accounts) use the same ordered choices:

| Choice | Private endpoints | Public access |
| --- | --- | --- |
| Private connectivity (default) | Enabled | Disabled |
| Public endpoint with service endpoints / Restricted | Disabled | Enabled with restrictions for selected service-endpoint subnets |
| Public endpoint - unrestricted access | Disabled | Enabled |

For new Azure Files accounts, each Host Pool form requires at least one selection and defaults to the
session-host subnet when eligible. Its required service endpoint must already be enabled; keep the
host subnet selected, because the omission warning does not block another nonempty selection.
Image Management, Shared Services, and FSLogix Storage instead accept IP/CIDR rules, eligible
service-endpoint subnets, or both; a subnet is required when no IP rule supplies an allowance.
Image Management also enforces that allowance requirement in Advanced configuration, independently
of private endpoints. Select Disabled to turn off public access instead of leaving restricted access empty.
The Standard form automatically includes the session-host subnet for a new encryption vault when
confidential VM disk encryption is enabled; other Key Vault client subnets are optional.
Disabled public access without private endpoints remains available through Host Pool parameter files.
Neither Host Pool form has IP/CIDR grids, independent public/private switches, or Custom networking mode.
The three infrastructure-owner forms expose **Advanced configuration** (`Custom`) for independent
private endpoints and public access, retaining `storagePublicNetworkAccess` or
`keyVaultPublicNetworkAccess` as their entry contracts.
Image Management offers only explicit public-access modes in the form; `Auto` remains a
parameter-file compatibility option, not a Portal choice.
Public is available as a last resort, is not recommended, and shows a warning.
Inactive public-access allowlists export empty arrays. Both Host Pool forms always export empty IP
allowlists; the owner forms can export configured nonblank IP rules.
Owner-template parameter files retain independent endpoint/public policies, including IP-only
or mixed rules where supported. Parameter renames and default changes are documented in the
solution-specific migration sections above. Shared Services maps explicit Restricted with no usable
subnet/IP rules to Disabled; explicit Auto retains legacy inference. Other owner entries retain
their explicit deny-unmatched configurations with empty CLI allowlists.
For advanced Host Pool networking, export the Portal parameters, edit the existing advanced inputs, then
deploy using that file before creating resources. Both full Host Pool entries accept the
service-specific inputs documented above; no separate owner deployment is needed merely for
advanced networking. Advanced policies include IP-only or
IP-plus-subnet lists, combined public access/private endpoints where supported, independent service
policies/placement, and source subnet IDs omitted from Portal inventory.
Retain the edited file for subsequent deployments:
resubmitting the simplified form emits its preset again, not the advanced settings. An incremental
deployment with private endpoints disabled does not delete previously created private endpoints.
Backup, AVD connectivity, and adopted resources retain their independent settings.

Image Management and FSLogix Storage put the connectivity selector first in one **Storage Network
Access** section, with conditional private placement, DNS, and service-endpoint subnets beneath
it. Shared Services separates **Key Vault Network Access**, **Recovery Services vault Network Access**, and
**Shared Private Endpoint Placement**. Its Recovery Services vault offers Private, Public, and
Custom choices for independent endpoint/public access, not Storage-style IP/subnet allowlists.

SHR instead starts with **Function App Network Access**: public access Off by default, or On
with selected operator subnets or all networks. Its optional app private endpoint is offered
only while app public access is Off; both may be Off for timer-only operation without direct
app/SCM access. Next, **Outbound VNet Integration** starts with an On/Off switch. On reveals its
regional VNet and delegated subnet. **Connected Storage Network Access** then offers Public,
Restricted, and Private (default); Off limits Storage to Public-all and clears incompatible
Storage outputs. App and Storage private endpoints have independent subnet/DNS choices, and
the app inbound VNet is independent of the outbound VNet. The Storage DNS subscription dropdown
defaults to the earlier Host Pool subscription and allows another listed subscription.

The searchable subnet list covers the selected workload subscription and only lists already
enabled, service-compatible endpoints. Storage accepts `Microsoft.Storage` in the storage region
or `Microsoft.Storage.Global` across regions; Key Vault accepts `Microsoft.KeyVault` across
regions. Function App inbound access accepts `Microsoft.Web` only when its private endpoint
is disabled. The owner-form Custom mode supports private endpoints combined with restricted public
IP rules; Host Pool forms require a parameter file for that combination.
Function App private endpoints cannot be combined with service-endpoint access restrictions. See
[App Service limitations](https://learn.microsoft.com/azure/app-service/overview-access-restrictions#access-restriction-rules-based-on-service-endpoints).
Outbound VNet integration and runtime Storage access remain separate from inbound app/SCM rules.
SHR defaults Restricted Storage to the previously selected outbound subnet only after inventory
confirms eligibility; operators can add other-VNet sources. No backend adds subnet rules implicitly.
SHR's Function inbound rules retain the existing AzureCloud exception when restricted access
is enabled; selected operator subnets are not the sole allowed sources. Selected operator scope
requires a nonempty eligible list; stale or empty output fails closed to Disabled public access.
Scheduled timers need no inbound requests, but direct app/SCM operations require a reachable path.
Private monitoring remains an independent AMPLS choice with platform-owned endpoints/DNS,
and recovery tools require separately authorized Table Storage access. See
[SHR prerequisites](../add-ons/session-host-replacer/plan.md#function-app-and-operator-network-access).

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
Invoke-Pester -Path tests\Deployments.NetworkingPresets.Tests.ps1,tests\Deployments.Connectivity.Tests.ps1,tests\Deployments.ServiceEndpointForms.Tests.ps1,tests\Deployments.PublicNetworkAccess.Tests.ps1,tests\Deployments.Networking.Tests.ps1,tests\ImageManagement.Tests.ps1,tests\Deployments.ServiceEndpointContracts.Tests.ps1,tests\TemplateSpecs.Tests.ps1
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
See [resource placement and rebuild cautions](../add-ons/session-host-replacer/deploy.md#dedicated-replacer-resource-group).

For Session Host Replacer gallery-image pilots, `includeExcludedImageVersions` defaults to `false`.
Enable it only on pilot pools to test excluded candidates before promotion. See
[pilot selection and promotion](../operate/monthly-image-release.md#establish-the-pilot-release-gate-before-publication)
for numeric version ordering, safeguards, and the upgrade requirement.

SHR always uses an initiation timer and a mode-specific reconciliation timer. `initiationEnabled`
(default `true`) gates new batches and `continuationTimeoutHours` (default `168`, range `1-720`)
sets the no-progress window for new operations, excluding schedule-only waits. A timeout blocks
expansion but permits guarded completion of checkpointed recovery. Legacy operations retain their
fixed deadline until completion or checked deadline recovery. There is no execution-mode selector
or SHR queue DNS parameter.
See [two-timer execution](../add-ons/session-host-replacer/how-it-works.md#two-timer-execution).

SHR's existing `timerSchedule` parameter populates the `TimerSchedule` app setting referenced by
the initiation binding. Deployment derives `ContinuationTimerSchedule`: five-minute SideBySide
reconciliation staggered one minute after the initiation minute offset, or every-minute DeleteFirst
reconciliation. New authorization lasts 15 minutes for SideBySide or five minutes for DeleteFirst;
the separate 30-minute ownership lease is unchanged. Redeploy after schedule or mode changes so
both bindings and app settings stay consistent. See
[deployment updates](../add-ons/session-host-replacer/deploy.md).

| Add-On | Parameters |
| --- | --- |
| 🔄 **Session Host Replacer** | [sessionHostReplacer/README.md](../../deployments/add-ons/sessionHostReplacer/README.md) |
| 🖥️ **Session Hosts** | [sessionHosts/README.md](../../deployments/add-ons/sessionHosts/README.md#parameters) |
| 📊 **Storage Quota Manager** | [storageQuotaManager/README.md](../../deployments/add-ons/storageQuotaManager/README.md) |
| 🔑 **Update Storage Keys** | [updateStorageAccountKeyOnSessionHosts/README.md](../../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md) |
| 📝 **Run Commands on VMs** | [runCommandsOnVms/README.md](../../deployments/add-ons/runCommandsOnVms/README.md) |

---

## Cross-Solution Output Passing

When chaining deployments, use this mapping to pass outputs from one step to the next. See the **[End-to-End Automation Guide](../operate/automation-pipelines.md)** for the full pipeline diagram and scripted examples.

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
| **sharedServices** | `keyVaultResourceId` | **hostpool** | `existingCredentialsKeyVaultResourceId` |
| **sharedServices** | `keyVaultResourceId` | **automatedHostPool** | `credentialsKeyVaultResourceId` (required) |
| **sharedServices** | `keyVaultResourceId` | **imageManagement** | `encryptionKeyVaultResourceId` |
| **sharedServices** | `keyVaultResourceId` | **hostpool** | `existingEncryptionKeyVaultResourceId` |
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

> **For the full ISSO/AO-facing compliance reference** — including control-by-control mappings to NIST SP 800-53 Rev 5 / FedRAMP High, DoD SRG IL4, and IL5, plus always-on controls and a shared-responsibility summary — see **[Compliance Control Mapping](../plan/compliance/README.md)**.

The Portal form starts from the most secure baseline and collects the extra inputs that baseline needs. Direct Bicep deployments use minimal defaults so fewer parameters are required. Reuse the Portal-downloaded parameter file when you want to preserve its selected baseline in code. The tables below are a quick developer reference; verify each setting against workload requirements.

### NIST SP 800-53 Rev 5 / FedRAMP High

**Reference:** [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final)

| Control | Template | Parameter | Bicep default | Example stricter setting (validate) |
| --- | --- | --- | --- | --- |
| **SC-28** Protection of Information at Rest — VM disks | `hostpool.bicep` | `keyManagementDisks` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — FSLogix storage | `hostpool.bicep` | `keyManagementStorage` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — Recovery Services Vault | `hostpool.bicep` | `keyManagementRecoveryServicesVault` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — artifacts/build-log storage | `imageManagement.bicep` | `keyManagementStorageAccounts` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28** Protection of Information at Rest — gallery image versions | `imageManagement.bicep` | `keyManagementGalleryImageVersions` | `PlatformManaged` | `CustomerManaged` or `CustomerManagedHSM` |
| **SC-28(1)** Encryption At Host *(supplemental)* | `hostpool.bicep` | `encryptionAtHost` | `true` | `true` ✅ *(already default — encrypts temp disk and host cache; not the primary IL5 disk encryption mechanism — see note below)* |
| **SC-7 / SC-5** Boundary Protection / DoS Protection | `hostpool.bicep` | `deployPrivateEndpoints`, `backupPrivateEndpoint`, `diskPrivateEndpoint` | `true` for new supported endpoints | `true` |
| **CP-9** Information System Backup — FSLogix zone resilience | `hostpool.bicep` | `fslogixProfileStorageRedundancy` | `LocallyRedundant` | `ZoneRedundant` *(zone-enabled regions)* |
| **CP-6** Alternate Storage Site — personal VM backup | `hostpool.bicep` | `recoveryServicesVaultStorageRedundancy` | `LocallyRedundant` | `GeoRedundant` |
| **SI-3 / IA-3** Trusted Launch / integrity | `hostpool.bicep` | `securityType` | `TrustedLaunch` | `TrustedLaunch` ✅ *(already default)* |

> **RSV CMK with private endpoints:** CMK on the personal host pool VM Recovery Services vault can be selected with `backupPrivateEndpoint = true`. Azure Backup is a [trusted Microsoft service](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints#trusted-services) and accesses the encryption Key Vault via the firewall bypass even when `publicNetworkAccess` is `Disabled`. Set `keyManagementRecoveryServicesVault = CustomerManaged` (or `CustomerManagedHSM`) when required by policy. These settings can be selected together; validate boundary behavior and evidence for the applicable controls. For pooled host pools, the shared FSLogix RSV holds only snapshot scheduling metadata (actual profile data stays in the storage account, protected by `keyManagementStorage`), so assess vault CMK against the actual data and metadata scope. See [Personal Host Pool VM Backup](../plan/bcdr.md#personal-host-pool-vm-backup) and [FSLogix Share Backup](../plan/bcdr.md#fslogix-share-backup-pooled-host-pools) for details.
>
> **Encryption At Host vs. CMK disk encryption:** `encryptionAtHost = true` encrypts the VM's temp disk and OS/data disk caches at the physical host before data reaches Azure Storage. It is supplemental and does not replace the Server-Side Encryption with Customer-Managed Keys via a Disk Encryption Set described in [Azure Government IL5 guidance](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5#disk-encryption-for-virtual-machines). `keyManagementDisks = 'CustomerManagedHSM'` selects that CMK/HSM path. EAH and SSE+CMK are distinct settings; validate the required combination against the applicable baseline.
>
> **Storage infrastructure encryption:** `requireInfrastructureEncryption` defaults to `true` in the shared storage-account module for supported account kinds; the property is omitted for legacy `Storage` kind. Infrastructure encryption and CMK are separate settings. See the storage module contract and verify the resource kind used by the selected deployment.
>
> **Private endpoints:** Supply pre-provisioned DNS zone IDs through the [consumer-specific DNS inputs](#private-dns-parameter-names). `deployPrivateEndpoints` defaults the new-resource endpoint switches; `backupPrivateEndpoint` and `diskPrivateEndpoint` can be set independently. See [Host Pool Deployment Guide — DNS Requirements](../solutions/host-pools/README.md#dns-and-required-endpoints).

---

### IL5 Isolation Requirements on IL4 (Dedicated Hosts + HSM)

**Reference:** [Azure Government isolation guidelines for Impact Level 5](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5)

IL5 workloads in US Gov Arizona, Texas, or Virginia require Dedicated Host placement per [Azure Government IL5 guidance](https://learn.microsoft.com/en-us/azure/azure-government/documentation-government-impact-level-5#virtual-machines). Storage encryption and HSM-backed key separation apply to the services and data in the documented scope; do not infer that every resource requires the same HSM setting solely from the IL5 label.

> **Dedicated Hosts are mandatory in US Gov regions.** The IL5 guidance states explicitly: *"When you deploy VMs in Azure Government regions US Gov Arizona, US Gov Texas, and US Gov Virginia, you must use Azure Dedicated Host."* This applies to all VMs including AVD session hosts. In the dedicated DoD regions (US DoD Central, US DoD East) no extra isolation configuration is required — physical separation is provided by design.
>
> **Exemptions:** If Dedicated Hosts are operationally or financially infeasible for your workload, you may request a technical exception through your Authorizing Official (AO). Exceptions must be formally documented in your System Security Plan (SSP) with compensating controls and a written risk acceptance signed by the AO.
>
> **Encryption At Host is not the IL5 disk encryption mechanism.** The IL5 guidance requires either Azure Disk Encryption (ADE/BitLocker) or SSE with customer-managed keys on the storage holding the disks. `keyManagementDisks = 'CustomerManagedHSM'` implements SSE+CMK via a Disk Encryption Set — this is the correct path. `encryptionAtHost = true` is an additional complementary control but does not satisfy the IL5 storage isolation requirement on its own.

Review these parameters in addition to the NIST 800-53 settings. Apply HSM key protection only to resources within the approved IL5 cryptographic-separation scope:

| Requirement | Template | Parameter | Example setting when in scope |
| --- | --- | --- | --- |
| Compute isolation (US Gov AZ/TX/VA) | `hostpool.bicep` | `dedicatedHostResourceId` or `dedicatedHostGroupResourceId` | Existing host or host group resource ID; DoD regions have physical separation by design. |
| HSM key protection — VM disks | `hostpool.bicep` | `keyManagementDisks` | `CustomerManagedHSM` |
| HSM key protection — FSLogix storage | `hostpool.bicep` | `keyManagementStorage` | `CustomerManagedHSM` |
| HSM key protection — Recovery Services Vault | `hostpool.bicep` | `keyManagementRecoveryServicesVault` | `CustomerManagedHSM` |
| HSM key protection — artifacts/build-log storage | `imageManagement.bicep` | `keyManagementStorageAccounts` | `CustomerManagedHSM` |
| HSM key protection — gallery image versions | `imageManagement.bicep` | `keyManagementGalleryImageVersions` | `CustomerManagedHSM` |

> **Pre-requisite:** Pre-provision a dedicated host or host group in the target Azure Government region. A host group requires Automatic Host Assignment. See [Azure Dedicated Hosts documentation](https://learn.microsoft.com/en-us/azure/virtual-machines/dedicated-hosts).
>
> **Key Vault:** `CustomerManagedHSM` uses an HSM-backed Key Vault key. Current Microsoft documentation identifies FIPS 140-3 Level 3 validated HSMs for Key Vault Premium and Managed HSM; verify the selected service and cloud. To use a pre-existing Key Vault from the security deployment, set `existingEncryptionKeyVaultResourceId` accordingly.
