[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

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

## Secure deployment credential boundaries

Credentials must remain secure across every nested deployment, not just at the entry parameter or
final VM resource. The shared Run Command module accepts protected parameters as a secure object
with an `items` array. The shared VM module uses the same envelope for extensions, and the NetApp
account module accepts Active Directory settings as a secure object. ARM emits these contracts as
`secureObject`; arrays containing passwords must not be passed through ordinary deployment
parameters, even when their eventual resource field is named `protectedParameters` or
`protectedSettings`.

Callers unwrap these envelopes only at the final resource boundary. Public deployment parameters,
secret names, script arguments, and resource protected-field formats remain unchanged. Scripts and
customizations must still avoid printing credentials into stdout, stderr, or diagnostic logs.
Template updates protect future deployments; previously exposed values require credential rotation
and deployment-history remediation through the approved operator process.

## Existing and newly created Key Vaults

The standard host-pool entry declares one conditional existing credentials vault for secure
`getSecret()` parameter references. Encryption vault IDs are passed to separately scoped CMK
modules; the encryption URI is constructed from the effective vault name and
`environment().suffixes.keyvaultDns`, matching the automated host-pool approach. The same existing
vault can serve both roles without duplicate vault declarations in the entry template.

No deduplicated vault collection or indexed dependency is needed. The former collection caused
Bicep to emit `existingKeyVaults[-1]` dependencies when no existing vault IDs were supplied.
References to shared-module outputs still establish implicit dependencies for newly created vaults.

Shared Services and both host-pool entries create at most one new Premium AVD vault and one
vault private endpoint. Existing credentials and encryption vault IDs remain independent and
take precedence for their roles; they may identify the same vault or different vaults. Any role
without an explicit existing ID uses the new combined vault when one is created.

Existing vault roles can be selected from separate accessible subscriptions. Disk CMKs require
the encryption vault to be in the session-host/Disk Encryption Set region; storage-only CMKs
can use a vault in another region. Shared Services does not impose a region restriction because
the consuming workload determines that requirement. Existing Standard vaults remain selectable
for software-backed keys; RSA-HSM keys require Premium. Selection does not grant vault access,
remove CMK prerequisites, or add Managed HSM support.

Standard host pools request creation with `deployKeyVault`; automated host pools create the
vault when `credentialsKeyVaultResourceId` is empty. Requested customer-managed encryption also
triggers creation when no applicable existing encryption vault is supplied. New CMK vaults
require soft delete and purge protection. There is one retention setting, `keyVaultRetentionInDays`,
and one complete-name override, `keyVaultNameOverride`. The generated name is hash-qualified,
for example `kv-avd-a1b2c3-use2`, without a secrets, encryption, or core token.
Existing vaults are not renamed, upgraded, merged, or populated with submitted credentials.
Neither host-pool entry
requires a standalone Shared Services deployment unless an upstream consumer needs its resources
first or shared resources have a separately owned lifecycle.

Parameter files using the former `deploySecretsKeyVault`, `deployEncryptionKeyVault`,
`secretsKeyVaultEnableSoftDelete`, `secretsKeyVaultEnablePurgeProtection`, or separate role retention
settings must migrate to the unified creation and settings inputs. The separate creation flags
and settings are removed, not compatibility aliases.

## FSLogix storage-key credentials

Existing storage-key profile shares have a separate, operator-driven
[hybrid-identity ACL repair workflow](entra-kerberos-hybrid.md#repair-an-existing-storage-key-profile-share).
It resolves cloud-SID folder identities through read-only Graph REST lookups using
the active Az.Accounts tenant/environment, assigns AD SID ownership, and replaces
filesystem permissions only after explicit apply.
It is not part of deployment-time root ACL provisioning and does not rename
containers or configure Kerberos, share RBAC, or container-internal permissions.

<details>
<summary><b>Implementation details: separate Profile and Office Azure Files accounts</b></summary>

### Separate Profile and Office Azure Files accounts

When Office containers are enabled, each Profile shard has a separate Office account
at the same index. New defaults use `fslpc{unique}` and `fsloc{unique}` prefixes. The shared
Azure Files module deploys both roles without duplicating its embedded scripts, with
independent Office tier, redundancy and quota (inherited from Profile settings unless
overridden). Authentication, private endpoints, CMK keys, share permissions and session-host
locations are configured for both roles. Backup registration receives only Profile accounts
and shares; `office-containers` remains excluded centrally.

Storage configuration Run Commands execute once per role and process its full indexed shard range.
Graph manifest and consent commands must discover every expected account application before
processing that role; discovering only the first shard is not success. Missing applications and
service principals are retried for propagation, then fail explicitly. Manifest updates precede
NTFS configuration, which precedes consent. Private Link identifiers mirror every existing file
endpoint identifier, including both `api://` and bare `HOST/`, `CIFS/`, and `HTTP/` forms.

FSLogix Azure Files nested deployment names deliberately override Bicep's automatic names for
account resources and configuration stages. Per-account names include the role, actual account
name and stage, such as `fslogix-profile-myprofiles01-storage-<hash>`. Role-wide command deployments
include the inclusive shard range, such as `fslogix-office-shards01-02-manifest-<hash>`.
The suffix hashes the parent deployment name and storage resource-group ID, preserving uniqueness
across parent deployments and storage scopes that share a helper VM resource group. The resource
stages are `storage`, `files`, `share`, and `endpoint`; configuration stages are `domain`, `hybrid`,
`manifest`, `ntfs`, and `consent`. Existing `Profile-...` / `Office-...` Run Command resource names,
batching and dependencies are unchanged. Other modules retain automatic naming.
The internal `storageRoles` collection uses a single `roleName` (`Profile` or `Office`);
Run Command prefixes derive directly from it, while deployment names use its lowercase form.
Each role stores its single share as a `shareName` string, used directly by NTFS configuration
and the canonical Azure Files share resource module. There is no intermediate share-array wrapper;
the account loop preserves the named `share` deployment stage, dependencies, quota and performance.
The [FSLogix parent](../deployments/shared/modules/orchestration/fslogix/fslogix.bicep) exports
`fslogixShareNames()` and passes the ordered names to both storage backends; children do not import
their parent. Generic Azure Files sizing and SKU calculations are exported by the
[storage account deployment module](../deployments/shared/modules/resourceModules/storage/storageAccounts/deploy.bicep),
which also owns the exported `filesConfigurationType` and `networkAclsType`.
The resolver is explicitly invoked by Azure Files orchestration; generic resource-module defaults
are unchanged. Importing the function does not deploy an account. The function is also emitted
in account deployment templates even when unused; its definition adds approximately 3.6 KiB
of compact ARM JSON per embedded account module template, not per loop iteration.

Existing-account arrays must be distinct and explicitly ordered to match the shard-group
array. Local and remote Office arrays pair with the corresponding Profile arrays.

The shared NetApp endpoint lookup retains each volume's subscription, resource group and full
`account/pool/volume` name when reading its first mount-target SMB FQDN. Nonempty local and remote
arrays must each have one volume per enabled container in Profile-then-Office order. Empty arrays
return no endpoints. Offline name/scope checks do not prove the volume exists or has an accessible
SMB mount target; validate the returned endpoints against the target volumes before session-host use.

Neither account names nor user data are migrated automatically. Before upgrading a deployment using
the former generated Profile prefix, retain that exact prefix or adopt its existing account IDs.
Before enabling the new Office mapping, prepare the separate accounts and plan the supported
ODFC data transition, drain/sign-out and representative mount validation. Re-running deployment
is not a data migration. Automated policies retain their successful Run Command compliance
contract and do not forcibly reconfigure already-compliant hosts.

Azure Files media (`Standard` HDD or `Premium` SSD) and billing are independent choices.
Legacy billing maps HDD to pay-as-you-go `StorageV2` / `Standard_*`, and SSD to
provisioned-v1 `FileStorage` / `Premium_*`. Provisioned-v2 billing uses `FileStorage` for
both tiers, with `StandardV2_*` or `PremiumV2_*` SKUs. The supported redundancy selections
remain LRS and ZRS; no geo-redundancy or account-less NFS resources are introduced.
`StorageV2` is an account kind, not provisioned-v2 billing. Microsoft recommends SSD for
[FSLogix Cloud Cache](https://learn.microsoft.com/azure/storage/files/virtual-desktop-workloads).
Azure NetApp Files keeps its separate-volume model.

</details>

### Azure Files security and client compatibility

Every created Profile and Office shard explicitly requires secure transfer, minimum TLS 1.2
for HTTPS, infrastructure encryption, and SMB encryption in transit. The File service uses
stable API `2025-01-01`, the earliest version exposing the separate SMB encryption requirement.
That requirement takes precedence over the account-level secure-transfer setting for SMB.
Validate this API's availability in the target cloud before deployment; no weaker fallback is used.

SMB is restricted to 3.1.1, with AES-256 Kerberos tickets and AES-128-GCM/AES-256-GCM channel
encryption. RC4 and AES-128-CCM are not allowed for Azure Files. Identity-based paths allow
only Kerberos; the existing `EntraId` storage-key path is an explicit NTLMv2-only exception.
There is no deployment-level Kerberos encryption selector. Azure Files AD configuration
passes literal `AES256` to the reusable script. Azure NetApp Files separately enables
`aesEncryption` for created AD connections and never consumed this selector.
Apply AES-256-capable AD storage-account configuration before updating an existing RC4 deployment.

AES-128-GCM remains enabled for lifecycle-supported Windows Server 2016/2019 and eligible
Windows 10 ESU clients. Supported Windows 11 releases and Windows Server 2022/2025 also support
AES-256-GCM; allowing it does not force every client to negotiate it. Select client versions,
editions and servicing eligibility using the current
[AVD prerequisites](https://learn.microsoft.com/azure/virtual-desktop/prerequisites#operating-systems-and-licenses)
and [Windows 10 ESU guidance](https://learn.microsoft.com/azure/virtual-desktop/understanding-extended-security-updates).
SMB capability alone does not establish Microsoft lifecycle support. This storage path does not
validate image eligibility or change session-host SMB client settings.

SMB Multichannel remains enabled for SSD and omitted for HDD. Capacity, billing, IOPS and
throughput are unchanged; strongest encryption is not a guarantee of maximum throughput.
Use Microsoft's [SMB support and security guidance](https://learn.microsoft.com/azure/storage/files/files-smb-protocol)
and [SMB performance prerequisites](https://learn.microsoft.com/azure/storage/files/smb-performance)
for client preparation, including older Server requirements. Before calling a deployment validated,
check every shard's [SMB encryption requirement](https://learn.microsoft.com/azure/storage/files/files-encryption-in-transit),
protocol settings and HTTPS settings, then test mounts, FSLogix sign-in and representative
throughput from supported clients. Existing/adopted accounts are not hardened by this create-storage path.

### Provisioned-v2 sizing and compatible interfaces

New Portal deployments select SSD provisioned v2 and include the selected values in the exported
parameter file. Direct Bicep/ARM deployments keep the minimal legacy media and billing defaults
when those inputs are omitted, so an existing parameter file does not silently request a different
SKU. Existing-account inputs only configure
consumers; they never modify the supplied account's SKU or shares. An explicit billing change on
an already-deployed account is not a migration mechanism. Create new accounts and plan a supported
data transition; never assume a legacy account can be converted by redeployment.

Profile and Office have independent capacity, billing, IOPS and throughput settings. Office
inherits Profile media, billing, redundancy and capacity unless overridden. Zero IOPS or
throughput means calculate the Microsoft recommendation for that role's resolved capacity,
not copy the other role's performance. The shared resolver validates global v2 sizing bounds
and emits one role-aware resource graph, without duplicating authentication scripts. V2
shares omit legacy access-tier and large-file-share switches. SMB paths, AD DS/Entra
authentication, shard order, Cloud Cache and native session-host credential writing are unchanged.
Only Profile shares are enrolled for backup.

The classic SMB storage account/share resources use stable API `2024-01-01`, the earliest
stable schema supporting the v2 fields and SKUs. Validate API,
SKU, redundancy, backup and capacity availability in the actual target cloud/region before
deployment, including disconnected clouds; public-cloud availability is not evidence of
identical sovereign-cloud limits. Unsupported service combinations must fail explicitly,
not downgrade to a different SKU. Offline compilation cannot establish live availability.
Microsoft documents v2 availability in Commercial and US Government; Top Secret availability
has been reported by an operator, while Secret and per-region combinations still need target
environment validation. See [Azure Files billing and sizing](https://learn.microsoft.com/azure/storage/files/understanding-billing).

Preferred public parameters explicitly identify `Profile`. The legacy names remain accepted
with their original defaults. Nullable aliases resolve once at the entry boundary; an explicitly
supplied preferred value wins (including an empty existing-account array), while omission uses
the legacy value. Portal exports and new examples use the preferred names. Shared authentication,
shard index/count and group settings remain role-neutral. Lifecycle resource tags and SHR's
serialized legacy parameter keys remain stable so older deployed session-host Template Specs
continue to accept their inputs.

Measure generated ARM and full serialized Template Spec packages after changes. Keep basic
storage provisioning and existing-resource consumption in host pools. If payload growth becomes
material, move advanced storage provisioning/tuning to the standalone add-on rather than
duplicating orchestration or merely hiding form controls; no such feature removal is made here.
The host-pool deduplicated-package regression ceiling is 1,650,000 bytes including the
16 KiB reserve, leaving at least 350,000 bytes against the conservative publication budget.
This intentionally accommodates v2 and canonical Profile controls without weakening the separate
2,000,000-byte publication limit or the publisher's 200,000-byte remaining-headroom warning.

### Container type is the FSLogix configuration source of truth

`fslogixContainerType` determines the fixed `profile-containers` share and optional
`office-containers` share, including NetApp volumes, and whether Cloud Cache is enabled.
Shared storage orchestration derives the names centrally. Both session-host initializers receive
the container type rather than separate share-name JSON and Cloud Cache arguments. Account and key
arrays remain separate inputs and must be normalized even when empty.

Azure Files NTFS commands receive one scalar `ShareName` for their Profile or Office batch.
The NetApp permission command derives its two possible share targets from the container type.
Generic storage-resource modules still accept explicit resource names.

#### Cloud Cache and sharding

Use `ShardOSS` to shard Azure Files when configuring Cloud Cache on supported domain-joined hosts.
Permission-based `ShardPerms` uses an ordered `VHDLocations` list of alternative shards, whereas
Cloud Cache uses `CCDLocations` as replicas of the same container and writes to every provider.
FederalAVD rejects `ShardPerms` with Cloud Cache when it configures session hosts. Entra-only
hosts cannot use OSS, so choose unsharded Cloud Cache or permission sharding without Cloud Cache.
Storage-only deployments can still provision shards for independently managed hosts.

Put each user in exactly one shard group. Microsoft states that with multiple locations a user should have access to only one, and does not document which Object Specific Settings group applies when a user is in several.

In each region, the initializer builds local Profile paths before appending remote Profile paths: [shared initializer](../deployments/shared/scripts/Initialize-SessionHost.ps1) and [automated-host-pool initializer](../deployments/automatedHostPools/scripts/Initialize-SessionHost.ps1). This produces the local-first `CCDLocations` order used for Cloud Cache failover.

Cloud Cache supports at most four providers per user's container, not four groups across the
deployment. With OSS, each group is mapped to its own local and optional remote replica; two
regions therefore use two providers per group. These rules follow Microsoft's descriptions of
[multiple VHD locations](https://learn.microsoft.com/en-us/fslogix/concepts-configuration-examples#example-4-advanced)
and [Cloud Cache locations](https://learn.microsoft.com/en-us/fslogix/reference-configuration-settings?tabs=ccd#ccdlocations).
Expected logging or sign-out effects when access to a provider is denied need a lab test.

The Cloud Cache guard is derived, not based on `fslogixShardOptions` alone. Shared orchestration verifies that FSLogix host configuration is enabled, Azure Files is selected, the container contains Cloud Cache, OSS groups are present, and the local Profile account count is no more than one. For existing additional-host and Replacer deployments, the caller supplies `fslogixOSSGroups` and the actual count of local Profile storage account IDs. The existing `fslogixShardOptions` check still rejects explicit `ShardPerms` with Cloud Cache. Older parameter files default `fslogixShardOptions` to `None`; that compatibility value does not identify existing permission-sharded storage, so operators must supply the actual mode and account arrays.

Additional-host and Session Host Replacer deployments don't rely on `fslogixShardOptions` alone. With Cloud Cache on Azure Files, more than one local Profile account and no Object Specific Settings groups is rejected, so older parameter files that omit the parameter still fail safely. Set `fslogixShardOptions` to the existing mode anyway.

#### Object Specific Settings and session-host identity

Object Specific Settings require traditional AD group SIDs on a domain-joined or hybrid-Entra joined host. SID lookup and successful Kerberos authentication do not make an Entra-only host a hybrid-joined host. FederalAVD's `EntraKerberos-Hybrid` mode describes hybrid users on Entra-only joined session hosts, so it does not enable OSS. Host-pool, additional-host, Replacer, and automated-host-pool policy deployments reject OSS for Entra Kerberos and Entra ID instead of silently switching to permission sharding. AD DS and Entra Domain Services remain the domain-backed caller paths. Entra Domain Services has not been validated in a live deployment for SID resolution and OSS routing.

Standalone storage provisioning does not configure consumer hosts and therefore does not impose the OSS host-identity guard. It can provision OSS storage for separately managed hybrid-Entra joined Citrix or VDI hosts; the external operator must translate ordered group names to traditional AD SIDs and configure matching host-side paths.

SHR, additional-host templates, and initialization scripts use the same four canonical container
values: `ProfileContainer`, `ProfileOfficeContainer`, `CloudCacheProfileContainer`, and
`CloudCacheProfileOfficeContainer`. Legacy space-separated and Office-only values are not accepted.
Consumers use `fslogixLocalProfileStorageAccountResourceIds` and
`fslogixRemoteProfileStorageAccountResourceIds`, alongside their separate Office arrays.
Generic local/remote account input aliases have been removed from SHR and additional-host templates.
SHR forwards one conditional FSLogix parameter object without alias resolution or normalization.
Existing Profile and Office shard ordering is unchanged; public entry points validate selections.
Profile-only PoC metadata and backup targets use literal names; NetApp volume counts are calculated
directly instead of constructing a share array solely to count it.
The storage add-on's `fileShareNames` output is derived data, not a naming override. The canonical
policy/remediation contract removes obsolete share-name inputs and uses explicit Profile account
parameters at every boundary. This changes neither the named Run Command compliance check nor the
remediation lifecycle for already-compliant automated hosts.

Both initialization scripts and their Run Command callers use
`LocalProfileStorageAccountNames`, `RemoteProfileStorageAccountNames`,
`LocalProfileStorageAccountKeys`, and `RemoteProfileStorageAccountKeys`, alongside the separate
Office arguments. Keys remain protected Run Command parameters. Custom script invocations must
use these explicit Profile names; the generic script argument names are not aliases.
Shared initialization builds separate credential-only collections instead of appending Office
accounts to the Profile collections. Profile lifecycle tags are
`fslLocalProfileStorageAccountNames` and `fslRemoteProfileStorageAccountNames`; separate Office
tags retain their names. Writers merge metadata without a legacy-tag cleanup pass.
Portal discovery reads only the canonical tags; obsolete keys that remain are ignored.

#### Consumer contract migration and consistency

Before updating SHR, stop new initiations and follow its active-cycle configuration precautions.
Republish the additional-host Template Spec and update SHR together, including any externally supplied
`sessionHostTemplateSpecResourceId`. Rename generic local/remote storage account inputs to their
explicit Profile names in saved consumer parameter files and choose a canonical container value.
Regenerate the Portal export and review all account arrays before resuming replacements.
This changes deployment/configuration contracts, not storage resources or existing profile data.

Host-pool producer inputs retain `Existing` because that entry point can create or adopt storage;
consumers omit it because storage must already exist. Producer aliases have been removed: use
`fslogixExistingLocalProfileStorageAccountResourceIds` and
`fslogixExistingRemoteProfileStorageAccountResourceIds`, each defaulting to an empty array.
Both host-pool entry points expose local/remote Profile and Office ID outputs; automated local
outputs now also report adopted accounts, matching the standard host pool. The storage add-on
exposes `profileStorageAccountResourceIds` alongside `officeStorageAccountResourceIds`, and its
configuration output uses `localProfileStorageAccountResourceIds` and
`remoteProfileStorageAccountResourceIds`. Storage creation, billing, quota and backup controls
remain producer-owned.

This is a breaking account/discovery and storage-tuning contract. Update saved customer files and output-consuming
automation before redeployment:

| Old contract | Canonical replacement |
| --- | --- |
| `fslogixExistingLocalStorageAccountResourceIds` / `fslogixExistingRemoteStorageAccountResourceIds` | Insert `Profile` before `StorageAccountResourceIds` |
| `fslogixLocalStorageAccountResourceIds` / `fslogixRemoteStorageAccountResourceIds` | Insert `Profile` before `StorageAccountResourceIds` |
| Automated `fslogixStorageAccountResourceIds` / `fslogixOfficeStorageAccountResourceIds` outputs | `fslogixLocalProfileStorageAccountResourceIds` / `fslogixLocalOfficeStorageAccountResourceIds` |
| Storage add-on `storageAccountResourceIds` / `remoteStorageAccountResourceIds` | `profileStorageAccountResourceIds` / `remoteProfileStorageAccountResourceIds` |
| Storage add-on `storageAccountNamePrefix` | `fslogixProfileStorageAccountNamePrefix` |
| `fslogixStorageRedundancy` | `fslogixProfileStorageRedundancy` |
| Host-pool `fslogixShareSizeInGB` / storage add-on `shareSizeInGB` | `fslogixProfileShareSizeInGB` |
| `fslogixStorageService: 'AzureFiles Standard'` / `'AzureFiles Premium'` | `fslogixStorageService: 'AzureFiles'` plus `fslogixProfileStorageTier: 'Standard'` / `'Premium'` |
| `fslogixStorageService: 'AzureNetAppFiles Standard'` / `'AzureNetAppFiles Premium'` | `fslogixStorageService: 'AzureNetAppFiles'` plus `fslogixNetAppServiceLevel: 'Standard'` / `'Premium'` |
| Explicit null Profile tier/redundancy/quota/prefix | Omit for defaults, or supply a concrete value; blank prefix selects generated naming |
| `namingConvention.fslogixStoragePrefix` | `namingConvention.fslogixProfileStoragePrefix` |
| `fslLocalStorageAccountNames` / `fslRemoteStorageAccountNames` tags | `fslLocalProfileStorageAccountNames` / `fslRemoteProfileStorageAccountNames` |

Preserve each value and array order when renaming; default generated resource names are unchanged.
If both an old alias and a canonical Profile value were saved, retain the effective canonical value
and remove the alias. The backend/media/service-level split has identical names and semantics across
standard host pools, automated host pools and the storage add-on. Standard/add-on direct deployments
retain Standard Azure Files media defaults; automated retains Premium. All three Portal forms retain
Premium SSD/provisioned-v2 defaults. Profile media is ignored with NetApp; NetApp service level is
ignored with Azure Files. Nondefault Azure Files billing, performance, redundancy and Office tuning
is rejected with NetApp; the Profile quota still sizes both NetApp volumes.
Redeploy the owning host-pool producer to refresh canonical resource-group tags before using the
updated additional-host or SHR form. Until then, select accounts explicitly rather than expecting
old tags to populate the form. Customer files are not rewritten automatically.

For automated host pools, the policy uses a new definition identity
`avdSessionHostConfiguration-ProfileAccounts-DeployIfNotExists` and a new resource-group assignment
`avd-sh-config-profile`. Microsoft [does not support removing existing policy-definition
parameters in place](https://learn.microsoft.com/en-us/azure/governance/policy/concepts/definition-structure-parameters#adding-or-removing-parameters).
Pause host provisioning/replacements before migration.
After confirming ownership and resource-group scope, retire the legacy `avd-sh-config` assignment
through the approved operator process, then redeploy the automated host pool to create the new
assignment and refresh tags. Do not leave both assignments active. Remove the old subscription
definition only after all assignments referencing it have migrated. The existing successful
`ConfigureSessionHost` commands remain compliant; no forced guest rerun or storage data migration
is introduced. Validate assignment, RBAC, tag discovery, and a new-host deployment live.

Consumer default and validation decisions:

| Item | Current distinction | Consideration |
| --- | --- | --- |
| Default container size | All host-pool and consumer parameter/Portal defaults: 30,000 MB | Matches the [documented FSLogix default](https://learn.microsoft.com/en-us/fslogix/how-to-configure-profile-containers); saved tags and explicit settings are preserved. |
| Integrity monitoring | Host pool, SHR and additional hosts default on | Explicit opt-outs remain supported; Portal outputs disable attestation for Standard security type. |
| OS disk size validation | Standard host pool, SHR and additional hosts use `0`, `32`, `64`, `128`, `256`, `512`, `1024`, `2048` | Zero inherits the image size; explicit sizes must accommodate the selected image. Portal choices remain a supported subset; automated host pools retain their API-specific disk contract. |
| Group input shape | Producers accept group objects; consumers receive ordered group names for ObjectSpecific settings | Keep conversion at the producer boundary; these are not interchangeable with account-sharding group IDs used for NTFS setup. |
| Availability defaults | Host pool defaults to zones; standalone consumers default to None | Different entry-point responsibilities; preserve explicit settings during replacement rather than changing defaults here. |

### Credential storage and rotation

Standard and automated storage-key configurations using Azure Files store their FSLogix credentials
through a native `Set-StorageAccountCredential` function defined directly in each initializer.
The storage-key update script contains its own identical function, with regression tests keeping
all three implementations aligned. The scripts are self-contained and embedded unchanged into Run
Command with `loadTextContent()`: no sibling helper file, ARM string replacement, download,
external module, or password-bearing child-process command line is required.

The writer uses [CredWriteW](https://learn.microsoft.com/en-us/windows/win32/api/wincred/nf-wincred-credwritew)
with a domain-password credential, the existing storage FQDN and `localhost\<account>` identity,
and local-machine persistence for the executing identity. Run Command retains its default SYSTEM
context; this does not create credentials in every user's credential set. Password bytes are
Unicode without a trailing terminator, and the unmanaged password buffer is cleared and freed
even when the API fails. Native failures stop initialization/rotation with a Win32 error code
without including the key.

Initialization writes credentials after the existing credential-storage policy setup. This
preserves the policy value, not a guarantee of effective domain/MDM policy or immediate activation:
an enforced policy or a required restart can still prevent credential storage. Native credential
writing requires PowerShell FullLanguage with `Add-Type` permitted; it does not bypass application
control or credential-storage policy. Keys remain protected Run Command parameters and sensitive
in process memory and PowerShell telemetry; removing child-process arguments is not a guarantee
that every logging configuration is secret-safe.

See the [key-update add-on](../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md)
for rotation precautions and live validation. Shared account keys are unchanged for existing
deployments until an operator deliberately rotates them.

## Image build approach

Reference samples for HashiCorp Packer and Azure VM Image Builder are provided under
`customer-examples/packer/` and `customer-examples/azure-image-builder/` for teams that have an
independent reason to use one of those tools. For everyone else, `imageBuild.bicep` is the
recommended default — not because Packer or AIB are poorly implemented, but because of
**documented, unconfigurable characteristics of those tools** that conflict with a Zero
Trust/policy-governed posture:

| Concern | `imageBuild.bicep` | Packer (`azure-arm` builder) | Azure VM Image Builder (AIB) |
| --- | --- | --- | --- |
| How customization is executed | `Microsoft.Compute/virtualMachines/runCommands` — an outbound-only ARM API call, no inbound network path to the build VM ever required | WinRM (port 5986) from wherever `packer build` runs, to the build VM | WinRM (Windows) / SSH (Linux) between an AIB-managed process and the build VM — documented as **not optional**: "Don't disable these settings as part of the build" |
| Extra service-managed resource group | None — deploys directly into the image build resource group you already control | None (Packer deploys into the resource group you specify, or a temporary one it manages itself) | A separate **staging resource group** (ephemeral `IT_*` by default) that AIB creates per build |
| Storage account network security inside that extra resource group | N/A | N/A | AIB's own staging storage account is created **without a firewall** — a documented prerequisite, not a bug ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-troubleshoot#prerequisites)) |
| Key Vault public network access | Never required | Not required by the build tool itself | **Required everywhere in AIB's build path** — a Key Vault with public network access disabled causes a documented `RequestDisallowedByPolicy` failure, and Microsoft's own fix is "you must create the key vault with public access enabled" ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-troubleshoot#template-deployment-failed-because-of-a-policy-violation)) — a direct conflict with a FedRAMP High/IL4/IL5 policy requiring Key Vaults to disable public network access |
| Live network path from the operator/control-plane during a build | None — the deployment is fire-and-forget via ARM | Required — `packer build` needs live WinRM reachability to the build VM for the whole build duration (a bastion/tunnel/agent with network line-of-sight) | None from the operator, but the AIB service itself needs the WinRM/SSH path above |
| Air-gapped cloud (Azure Government Secret / Top Secret) support | This repo's documented, supported path — see [air-gapped-clouds.md](air-gapped-clouds.md) | Not documented or validated in this repo for air-gapped clouds | Not listed among AIB's published supported regions as of this writing ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-json#location)) |
| Extra RBAC scopes needed | Only the roles already documented in [Before you start](image-build.md#before-you-start) | An extra `Microsoft.Network/virtualNetworks/subnets/join/action` grant scoped to the VNet's own resource group when it differs from the build resource group | The same VNet-resource-group join permission, **plus** a separate Contributor/Owner grant on the staging resource group if you supply your own (to avoid the ephemeral, unfirewalled default) |

See `customer-examples/azure-image-builder/README.md` ("Zero Trust Considerations" and "Policy
Considerations") and `customer-examples/packer/README.md` ("Required RBAC") for the full detail
and citations behind this table.

## PowerShell 7 artifact packaging

The [PowerShell 7 artifact](../customer-examples/artifacts/Microsoft-PowerShell-7/README.md) uses
the official stable x64 ZIP for both image customization and VM Application delivery. PowerShell
7.7 no longer provides an official MSI, while MSIX system-context/remoting gaps remain tracked
upstream. ZIP installation preserves a machine-wide executable path usable by SYSTEM without
per-user package activation; it does not reproduce MSIX servicing or MSI registration automatically.

The artifact owns PATH, the all-users Start Menu shortcut, event-manifest registration, and its
Installed Apps uninstall entry. Both install and uninstall intentionally remove stable and preview
PowerShell 7 EXE bundles, MSI/AppX installations, and recognized Program Files ZIP locations.
EXE bundles are removed natively before rediscovering MSIs; only registrations with
`WindowsInstaller=1` and a matching ProductCode subkey are treated as MSI packages. Customer content in
recognized ZIP installation folders must be backed up; user-profile directories and Windows
PowerShell 5.1 are outside the removal scope. This is explicit replacement, not an atomic update.
Run with Windows PowerShell 5.1 after draining hosts/closing `pwsh`, and validate the target image
and VM Application lifecycle before production use.

## Self-contained application helper contracts

Application artifacts embed reusable, explicitly parameterized helpers in their single root
script. Main owns product selectors and lifecycle sequencing; helper code does not depend on
product-specific script state or an external shared module. This keeps packaged image builds,
VM Applications, and offline delivery independent of sibling artifacts. The 23 software installer
examples embed identical implementations from the authoring-only
[`ArtifactFramework.ps1`](../tools/ArtifactFramework.ps1). The
[`AST synchronization tool`](../tools/Sync-ArtifactFramework.ps1) updates these copies while
preserving product configuration; parity and idempotence tests prevent helper drift.
No shared runtime module is packaged or downloaded. See the
[artifact authoring contract](artifact-authoring-reference.md#reusable-application-helpers) for matching,
ambiguity, success-code, and error-handling requirements.

## Air-gapped release staging

Code-only GitLab mirrors carry committed repository files, not GitHub release assets. Approved
unchanged VC++ and WebRTC snapshots are staged automatically from shared artifacts, with a
[separate inventory and 25 MiB per-file budget](artifact-authoring-reference.md#bundled-teams-prerequisites).
Customer files override snapshots; connected downloads may refresh the staging copy. The optional
[prerequisite release publisher](air-gapped-release-reference.md#air-gapped-prerequisite-release-publisher)
collects complete offline WebView2, VC++, WebRTC, and WinGet installers into an inventoried transfer
envelope attached to an existing release; separately download and transfer it through the approved
low-to-high process when needed. The
[release mirror staging guide](air-gapped-clouds.md#release-mirror-staging) distinguishes included
repository payloads from prerequisites that must still be obtained separately. Mirroring source
does not download missing vendor packages or establish redistribution rights or target-cloud support.
The publisher reuses the standalone WinGet builder and requires its App Installer bundle, matching
dependency archive and metadata, and offline license with verified inventory hashes. UWP application
payloads remain separate. Teams prerequisites retain the loose filenames consumed by existing
deployments. Existing-release publication is manually triggered and approval-gated; large ZIPs are split for release
transport and verified by the matching joiner. A separately configured release-asset mirror must
synchronize after publication completes; it is not implied by a Git repository mirror.
The linked guide owns offline staging and target-cloud validation requirements.
Teams accepts missing prerequisite blobs when required machine-wide runtimes are already installed.
WebRTC is optional unless explicitly required for supported Linux thin clients or other approved
WebRTC endpoints, independently of cloud. Missing WebView2 or VC++ runtimes still fail rather than capturing an
unusable Teams installation. See the [runtime contract](../deployments/imageBuild/README.md#requireteamswebrtc).
The UWP runtime defaults to upgrading existing image-provisioned apps; adding missing apps
requires an explicit `-InstallMissing` opt-in. This does not implement per-user update selection.
Package availability does not prove classified-cloud service support or offline application UX.

### Scheduled Refresh Ownership

[Artifact refresh operations](artifact-authoring-reference.md#scheduled-artifact-refresh) separates three paths:
reviewed weekly PRs for the six bundled vendor snapshots; weekly changed-payload/monthly checkpoint
offline candidates with protected publication; and privately scheduled customer artifact staging.
The manual existing-release publisher remains available. A shared default-branch source revision,
stable payload identity and immutable dated offline tags make provenance explicit without adopting
vendor updates or deploying images automatically. Explicit standing redistribution approval is
required for unattended preparation; historical inclusion requests are not standing approval.
Daily freshness checks alert on failed/missing runs, publication and review backlogs. An independent
external heartbeat is still required because GitHub cannot reliably monitor its own scheduling loss.

## Monitoring table prerequisites

The shared monitoring orchestration provisions the Log Analytics workspace and its built-in
`Perf` and `Event` tables before creating the AVD Insights DCR. The DCR's workspace-module output
reference waits for the entire nested deployment, including the table resources, rather than only
the workspace resource. This addresses first-deployment failures where DCR validation cannot yet
find the destination tables.

The generic workspace module accepts optional `builtInTableNames` (empty by default). Monitoring
supplies `Perf` and `Event`; table declarations provide only `schema.name`, leaving Microsoft's
standard columns to the service and omitting table plan and retention overrides. This is native
ARM resource sequencing, not a deployment script, polling loop, legacy monitoring solution or
fixed sleep. Shared Services, standard and automated host pools, and the PoC share this path.
Adopting existing monitoring IDs does not deploy or modify that workspace's tables.

See the [workspace table resource contract](https://learn.microsoft.com/en-us/azure/templates/microsoft.operationalinsights/2022-10-01/workspaces/tables)
and [Microsoft-defined versus custom tables](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/create-custom-table).
Offline compilation proves the resource graph, not service-side propagation or cloud support.
Validate a first deployment into a genuinely fresh workspace in each target cloud, then redeploy
and check that existing table schemas, custom columns and retention remain as intended. Capture
any remaining DCR validation error rather than masking it with a fixed delay.

## Shared module contracts

### Service-family PaaS networking

Standard and Automated Host Pools offer Private (default), Restricted using explicit
service-endpoint subnets, and unrestricted Public as a discouraged last resort. Both entries use
established flat parameter names. Private selects one PaaS subnet
and one DNS subscription with namespace-specific zones. AVD routing, public access, subnet
placement and DNS remain independent. Existing/adopted resource networking stays owner-managed.

**Architectural decision:** host pools forward independent Storage/Key Vault service-endpoint
subnet arrays to existing shared composers, rather than duplicating firewall implementation.
Selectors and outputs are gated by actual resource ownership; adopted resources are not changed.
Each form requires Azure Files client subnet selection and defaults to the session-host
subnet when eligible; additional clients may be selected. An empty selection is invalid, but the
host-omission infobox is advisory when another subnet is selected. The Standard form automatically includes
the session-host subnet for a new vault used by confidential VM disk encryption. Error infoboxes
identify missing service endpoints but do not block deployment. The deployment VM
needs an authorized Key Vault path; existing vaults are unchanged.
The standalone Shared Services
form accepts IP/CIDR rules, eligible Key Vault client subnets, or both in Restricted; it requires a
subnet when no IP rule supplies a client path. Its Custom mode also permits independent endpoint
and public-access policies. The Host Pool entry
templates pass explicit policies and IP/subnet arrays through without preset inference.
Shared Services' entry adapter honors nonblank parameter-file IP rules and maps Restricted
with no client allowances to Disabled. Explicit Private/Public and legacy Auto semantics
are unchanged. Storage still requires explicitly allowed sources. Trusted-service access is not
a substitute for a direct key/secret management network path.
Shared Services names its public-access input `keyVaultPublicNetworkAccess` because it applies
only to newly created Key Vaults, not Backup, monitoring or AVD resources. Its effective-mode
adapter retains the same fail-closed handling; no generic PaaS input or compatibility alias is exposed.
Both Host Pool entry templates expose independent policies and endpoint placement directly
and reuse existing shared module contracts; the generic `paasPublicNetworkAccess` input is removed.
Both forms derive Backup connectivity from the PaaS preset. Existing common
endpoint/subnet inputs remain defaults, while per-service overrides take precedence.
Operators can export, edit and redeploy the same Host Pool template without predeploying owners.
Use standalone [Shared Services](../deployments/sharedServices/README.md) or
[FSLogix Storage](../deployments/add-ons/fslogixStorage/README.md) only when a separate/shared
resource lifecycle is wanted. Adoption preserves the owner's networking.
Conditional adoption alone does not reduce embedded ARM module size; publication budgets must
still be measured.

Host-pool Portal forms keep purpose and selection guidance concise. Detailed explanations belong
in the linked deployment guides; permissions, prerequisites, unsupported combinations, and
operational consequences remain visible beside the affected settings.

Focused infrastructure-owner forms use progressive disclosure without removing advanced
contracts. Shared Services keeps capability choices beside their settings in Operations,
Monitoring, and AVD Control Plane, with one shared Key Vault for credentials and encryption.
Image Management derives component flags from its deployment pattern rather than relying on
hidden checkbox defaults to refresh. Shared Services Key Vaults, Image Management, and FSLogix Storage
offer Private (default), Restricted with IP/CIDR and/or existing service-endpoint subnet rules,
and unrestricted Public as a last resort. Advanced configuration (`Custom`) restores independent
private-endpoint and public-access controls in these infrastructure-owner forms. Shared Services
also offers Custom for its Recovery Services vault, without IP/subnet firewall controls.
Image Management Custom requires an IP/CIDR or eligible subnet for restricted public access,
independently of private endpoints, and exposes only explicit public-access modes. Its parameter-file
`Auto` behavior remains for compatibility; it is not offered in the form.
The forms retain service-specific entry parameters and DNS/ownership guards. Export configured
parameters for repeatable deployments; use parameter files for advanced inputs not exposed in a form.
Do not deploy permissively first and tighten access afterward.
Recovery Services has no service-endpoint subnet firewall. All new vault forms default to
private endpoints with public access disabled, retaining deliberate Public and Advanced choices.
Azure Files snapshots remain in Storage; the vault endpoint is a security boundary, not their
data path. This default does not claim every workload requires an endpoint. Validate registration,
scheduled backup, and individual file/share restore in the target cloud. See the
[networking reference](parameters.md#standard-host-pool-networking).
Shared Services and standalone FSLogix Storage now also permit external Backup DNS through an
explicit integration flag; their Backup endpoint defaults are independent of Key Vault/Storage.
The Host Pool PaaS DNS checkbox controls all zone selectors, including Backup, independently
of AVD DNS integration. Unchecking clears zone outputs but retains endpoints and requires external
DNS. An explicit `backupPrivateDnsZoneIntegration` flag defaults true throughout the adapters,
preserving existing standalone and PoC behavior. Opt-out does not remove existing zone groups
on incremental redeployment; see the [external DNS requirements](parameters.md#standard-host-pool-networking).

New monitoring in Shared Services and both full host-pool forms defaults to an existing AMPLS.
Attachment disables workspace ingestion/query and DCE public access; clearing the choice selects
public monitoring. Adopted monitoring remains owner-managed. The platform owns AMPLS endpoints,
DNS, access modes and reachability. PoC monitoring retains its explicit public path.
New AVD host pools default to private connections and feeds; adopted feed workspaces are not
managed unless selected. Global discovery retains Microsoft's public-access exception.

#### Private-first parity validation

Offline validation covered 573 tests in the affected suites below. The combined run passed
572; its remaining old Shared Services feed-default assertion was corrected and that entire
20-test suite passed on rerun. The 27-test owner-form suite also passed after aligning Image
Management Advanced defaults. Bicep compilation and ARM synchronization passed for all five
affected entries. Inline Template Spec headroom, including the 16 KiB envelope allowance, was
1,341 bytes for Standard Host Pools and 7,881 bytes for Automated Host Pools: both are tight.

```powershell
$suites = @(
  'HostPool.ScenarioForms', 'Monitoring', 'FSLogix.Backup', 'SharedServices.Networking',
  'Deployments.AdvancedNetworkingForms', 'SharedServices', 'Backup.Orchestration',
  'HostPool.Networking', 'AutomatedHostPool.Networking', 'FSLogix.Networking',
  'HostPool', 'AutomatedHostPool', 'KeyVault.Reuse', 'TemplateSpecs', 'HostPool.OrchestratorSize'
)
Invoke-Pester -Path @($suites | ForEach-Object { "tests/$_.Tests.ps1" }) -Output Normal
Invoke-Pester -Path tests/SharedServices.Networking.Tests.ps1 -Output Normal
Invoke-Pester -Path tests/Deployments.AdvancedNetworkingForms.Tests.ps1 -Output Normal
$entries = @(
  'deployments/hostpools/hostpool', 'deployments/automatedHostPools/automatedHostPool',
  'deployments/sharedServices/sharedServices', 'deployments/add-ons/fslogixStorage/main',
  'deployments/hostpoolPoc/hostpoolPoc'
)
foreach ($entry in $entries) {
  az bicep build --file "$entry.bicep" --outfile "$entry.json"
  & .github/skills/federalavd-bicep-maintenance/scripts/Test-BicepArmSync.ps1 -BicepPath "$entry.bicep"
}
git diff --check
```

The separate `Deployments.ServiceEndpointForms.Tests.ps1` run retains an unchanged FSLogix
inventory assertion failure (`uses only explicit transformed inventory, including pagination`);
its changed copy-budget and Backup-warning cases passed in a focused rerun.
JSON parsing and output contracts passed. Strict `Test-Json` against the published Form View
schema rejects existing form conventions, including checkbox defaults and other established
controls; it is not a clean verification gate. Shared Services' editor also refuses the schema
URL as untrusted. These limitations were not bypassed by changing source behavior or editor trust.

No live Portal or Azure writes were performed. Required live checks remain: publish/render the
affected forms in each target cloud, switch all scenarios and resource-ownership choices,
verify private DNS/reachability and public denial, register Backup before protection, run
scheduled snapshots and individual file/share restores, and validate Personal VM recovery,
AVD feed/session access, and AMPLS ingestion/query. Offline checks do not prove these workflows.
FSLogix Storage retains opt-in Office/performance overrides. Hidden overrides must not affect
emitted values or effective SKU/quota validation. These form-only selectors do not change ARM defaults.
Detail settings stay within the existing tabs; the Form View schema does not support step visibility.

FSLogix Profile Management preserves its pre-networking-refactor Portal layout and
24-parameter interface for existing operators. Its entry template translates the
single `endpointType`, common subnet and `azure*` DNS inputs into the current shared
Function App modules; shared/backend contracts remain unchanged. Service mode
explicitly preserves the original two-subnet runtime Storage/app allowlists at
this compatibility boundary, rather than adding topology inference back to shared
modules. See the [add-on compatibility reference](../deployments/add-ons/fslogixProfileManagement/readme.md#configuration-and-permissions).

Image Validation follows the same compatibility boundary: its original Portal form
and 43 parent parameters are restored, including `endpointType`, `subnetResourceId`
and the three `azure*` DNS inputs. The VM subnet also hosts private endpoints in
private mode. Service mode explicitly passes the VM and integration subnets to
runtime Storage/app rules, while the encryption vault retains only the VM subnet.
Only the entry point adapts these inputs; shared modules and timer behavior remain
unchanged. See its [networking and migration reference](../deployments/add-ons/imageValidation/README.md#parameter-file-compatibility).

Image Management uses resource-specific flat networking names and retains CLI defaults, while its
Portal form keeps Private as the default and emits explicit public-access policy.
Both created Storage accounts share independent IP/subnet allowlists, one private endpoint subnet,
and one optional Blob DNS zone. The [contract and migration](parameters.md#image-management-networking)
document the restored PublicEndpoint/Auto CLI defaults and migration from experimental nested inputs.
Shared network-access and subnet-validation helpers remain reused; resource modules are unchanged.
Its `storagePublicNetworkAccess` input applies to both new artifacts and build-log accounts,
not the gallery or existing encryption Key Vault. No generic PaaS alias is exposed.

Session Host Replacer uses sealed `infrastructureNetworkingConfig`,
`privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds` contracts. Its form separates
app public access, an optional inbound private endpoint, outbound VNet integration, and runtime
Storage connectivity rather than imposing a global preset. App public access defaults Off;
its private endpoint, outbound integration and Private Storage default On. With integration Off,
the form limits Storage to unrestricted Public. Restricted Storage requires eligible sources
including the outbound subnet; the form defaults to that subnet only after confirming eligibility.
Operator inbound sources remain independent, and additional Storage operator/recovery sources
can be selected from other VNets. Scheduled timers do not require inbound requests; direct
app/SCM operations do require an approved operator path. Advanced files retain supported
independent policies and allowlists, subject to the entry-template dependency checks. The
[contract and migration](parameters.md#typed-networking-solution-rollout) describe its subset.
The [scenario library](../deployments/shared/modules/orchestration/networking/scenarios.bicep)
owns normalization; native resource modules retain Azure-shaped interfaces.

The networking input is now `infrastructureNetworkingConfig`, replacing
`functionAppNetworkingConfig` or the earlier `paasNetworking`. Preserve its grouped value,
but migrate former shared endpoint placement to separate `storage` and `functionApp` subnet
members; use the same ID in both to retain shared placement. Other deployment-input renames
are listed in the [migration reference](parameters.md#typed-networking-solution-rollout).
This object does not configure consumed FSLogix accounts. DNS and outbound integration remain
separate inputs.

Replacer keeps runtime Storage and app/SCM access independent. Private Storage requires separate
outbound integration; backend resolution does not implicitly authorize the subnet in runtime Storage. Other
add-ons and Host Pool PoC retain their service-specific flat networking capabilities.
Infrastructure presets do not configure monitoring privacy. Without AMPLS the new Application
Insights component uses public ingestion/query; selecting AMPLS associates it and disables
public access but relies on platform-owned endpoints, DNS and routing. Runtime Storage recovery
also requires a separate operator Storage network/data-permission path, not just app/SCM access.
See [SHR network prerequisites](../deployments/add-ons/sessionHostReplacer/README.md#4-network-requirements-for-zero-trust-networking).

#### Deployment intent and Azure-shaped inputs

"Azure-shaped" is descriptive shorthand used here, not an official Microsoft term.
It means resource-level inputs whose names, accepted values, and object structures
reflect the Azure resource API rather than deployment-level intent. Resource modules
can still provide convenience inputs and validation; not every input is a literal
ARM property.

The shared FSLogix composer and Azure Files adapter keep separate Storage-prefixed inputs: `storagePublicNetworkAccess`,
`storagePermittedIPs`, `storageServiceEndpointSubnetResourceIds`,
`storagePrivateEndpoint`, and `storagePrivateEndpointSubnetResourceId`.
These settings govern Azure Files, not NetApp Files or Recovery Services vaults. No networking
object parameter is required.

The Key Vault composer similarly keeps `keyVaultPublicNetworkAccess`,
`keyVaultPermittedIPs`, `keyVaultServiceEndpointSubnetResourceIds`,
`keyVaultPrivateEndpoint`, and `keyVaultPrivateEndpointSubnetResourceId` aligned
for both newly created vaults. Host Pool and Shared Services callers map their ownership
subnet inputs into the composers' service-specific subnet inputs; other deployments retain
service-specific subnet contracts. Its resource modules retain
`publicNetworkAccess`, `networkAcls`, and `subnetResourceId` inputs.

The Azure Files adapter translates that intent into the Storage resource module's
`publicNetworkAccess` and `networkAcls` inputs. For example,
`EnabledWithRestrictions` is a deployment mode, not an Azure Storage
`publicNetworkAccess` value: it becomes `publicNetworkAccess: 'Enabled'` plus
`networkAcls.defaultAction: 'Deny'`, with explicit IP and virtual-network rules.
The resource module writes these into the account's corresponding ARM properties.
Similarly, the private endpoint module accepts `subnetResourceId` and writes it to
`properties.subnet.id`; its resource-level interface does not need a Storage prefix.
See the [Storage account API](https://learn.microsoft.com/azure/templates/microsoft.storage/2024-01-01/storageaccounts)
and the [parameter map](parameters.md#fslogix-module-parameter-alignment).

#### Private DNS namespaces

DNS parameter prefixes identify namespaces, independently of service-family
networking policies: `file`, `blob`, `queue`, `table`, `vault`, `websites`, and
`backup`, each ending in `PrivateDnsZoneResourceId`. File is singular; Vault
identifies Key Vault DNS, and Websites identifies the App Service namespace used
by Function Apps. Blob and Queue can also serve Recovery Services, and Blob can
serve managed-disk access. Each deployment accepts one zone ID per applicable
namespace, reused by its consumers. Selecting that zone does not couple their
public-access policies or private endpoint switches.

Networking uses the same namespace-based existing-zone inputs and returns matching
keys in `privateDnsZoneResourceIds`. These are explicit resource IDs, not derived
zone names, cloud suffixes, regions, or subscriptions; actual Azure zone names
are unchanged. If future requirements need multiple zones for one namespace in
one deployment, add purpose/region-qualified inputs then. Different namespaces,
such as managed HSM or Storage DFS, require their own inputs rather than overloading
Vault or Blob.
See Microsoft's [Private Endpoint DNS zone values](https://learn.microsoft.com/azure/private-link/private-endpoint-dns).

The standard host pool uses `deployPrivateEndpoints` for new PaaS endpoints, including eligible
Backup and Disk Access. Automated uses it for Key Vault/Backup and `fslogixPrivateEndpoint` for
new Azure Files. Shared Services uses independent flat Backup controls. Automated has no
Disk Access endpoint workflow; its managed-disk deny-export policy remains separate.
Disk Access still requires a Personal pool with backup enabled, including adopted Recovery Services vaults.

Host-pool forms keep the connectivity preset and its conditional private subnet/DNS controls
in one **PaaS connectivity** section, without a separate placement section. They populate their
established operations and Storage/Disk subnet inputs from one common PaaS selection.
Backup and Disk Access reuse the Blob zone input. Advanced independent
PaaS placement is supported by service-specific subnet overrides in the same entry template.
Common subnet inputs remain defaults, not mandatory shared placement. AVD retains
independent connection, feed and global-feed subnet inputs, and a separately overridable DNS
subscription defaulting to the active PaaS selection. Global-feed placement is not region-filtered.
See [host-pool placement](parameters.md#host-pool-subnet-placement).

Shared Services retains main's flat, resource-oriented contract. Operations shares
`privateEndpointSubnetResourceId` between selected Key Vault and Backup endpoints; AVD keeps
independent workspace-feed and global-feed subnet inputs beside its workspace settings.
Key Vault IP and service-endpoint subnet allowlists do not authorize private endpoint placement.
Backup public access and endpoint enablement are independent; omitted controls default private:
Key Vault and Backup endpoints are enabled independently, with public access Disabled. The Portal uses the same
defaults; explicit public deployments must opt in. Existing/adopted resources are unchanged.
See [migration guidance](parameters.md#shared-services-subnet-placement-by-ownership).
Monitoring's existing AMPLS endpoint remains owned by the networking platform.
Image Management uses one flat `privateEndpointSubnetResourceId` for both created Storage accounts.
See [Shared Services subnet placement](parameters.md#shared-services-subnet-placement-by-ownership).

Image Management and FSLogix Storage use one Storage Network Access section with connectivity
first and conditional private placement, DNS, public access and allowlists below it. Shared
Services uses separate Key Vault and Backup network-access sections with shared private-endpoint
placement/DNS. Replacer follows independent inbound and outbound decisions before connected
Storage, with independent app/Storage endpoint placement and DNS. Its Storage DNS subscription
dropdown reuses the Basics subscription inventory and defaults to the earlier Host Pool subscription.
These forms avoid redundant private/public/allowlist section headers. The
[Portal connectivity model](parameters.md#secure-first-portal-connectivity) defines the UI/advanced
parameter-file boundary, owner-resource adoption workflow, and redeployment precautions.
Subnet inventory is shared within a step, uses named transformed completion,
and filters the correct preconfigured service endpoint. Multiline service-endpoint
options use `VNETName | SubnetName` labels and descriptions identifying resource group and parent
VNet region. Private DNS dropdowns support search and label-based first-match defaults,
with namespace filtering and no-matching-zone guidance. API request conditions gate
prerequisites; dropdown lists map or filter API collections directly rather than adding
empty-array loading wrappers. Keep eligibility rules, no-results messages, and valid-default
checks. Offline list tests use completed responses, including loaded-empty inventories;
loading and failure notifications are checked separately without assuming that the bounded
evaluator reproduces Portal initialization. Submitted resource IDs and
endpoint/public-access choices remain independent. Offline schema
and expression checks are not a Portal emulator; each adapted form needs a live
render, populated inventory, and isolated target-cloud connectivity validation.
See the [networking parameter contract](parameters.md#paas-public-network-access)
for applicable inputs, breaking changes, exceptions, and operator checks.

### SHR workbook telemetry boundary

SHR retains Application Insights instrumentation but queries its primary workload workspace
directly through `AppTraces`, `AppRequests` and `AppExceptions`. The workspace ID is injected
at workbook deployment; component selection filters records within that workspace, not the
resource-scoped Application Insights query path. This prevents a policy-exported copy in a
central workspace from being aggregated into the workload dashboard. Central retention/export
policy and the Portal invocation blade are unchanged. Operators need query access to the
workload workspace, not the central workspace. Native-schema adapters preserve existing
dashboard parsers, including millisecond request duration and component resource identity.
The standalone invocation page correlates by component and native invocation identity with
guarded operation-ID fallback; it does not depend on newer cycle events.
Ordinary SHR messages use a short `[pool] message` format. Cycle/batch/trigger metadata
remains in the existing structured stream records, not repeated text prefixes or a second
telemetry pipeline. Normal workbook log views hide routine snapshots and show readable messages;
explicit technical views retain the raw records. Cycle views resolve native invocation identity
from structured records with a small fallback for historical prefixes, always scoped by component.
See the [logging contract](../deployments/add-ons/sessionHostReplacer/docs/logging-guide.md#cycle-correlation)
for collection limits and correlation behavior.
See the [workbook-only test procedure](../deployments/add-ons/sessionHostReplacer/README.md#test-the-workspace-scoped-workbook)
for deployment and live Azure Government checks.

Session Host Replacer uses one mandatory two-timer design in the same Function App: the configurable
initiation schedule authorizes batches, and a mode-specific timer reconciles authorized work.
SideBySide uses a derived five-minute schedule staggered one minute after the initiation minute
offset, with 15-minute batch authorization. DeleteFirst retains one-minute reconciliation and
five-minute authorization to minimize gaps after deletion. Both run outside initiation hours;
neither changes the 30-minute worker ownership lease. See
[timer schedule guidance](../deployments/add-ons/sessionHostReplacer/docs/deployment-guide.md#timer-schedule-guidance)
for offset derivation, custom-schedule limits and upgrade behavior.
The [canonical coordination design](../deployments/add-ons/sessionHostReplacer/docs/replacement-flow.md#two-timer-execution)
defines initiation authorization, immutable deployment requests, timer-authorized batch scope, conditional state ownership,
idempotent deployment intent, deadlines and operator recovery. This is separate from application
or image acceptance testing. SideBySide separates deployment readiness from old-host retirement:
later scheduled batches can extend the same operation without waiting for prior drains, while
retirement scope remains explicitly checkpointed and capacity-bounded. DeleteFirst keeps its
retirement-before-redeployment gates. The canonical design owns the detailed coordination contract.
Transient transport failures defer reconciliation without latching an otherwise valid operation.
New operations use a seven-day no-progress window, excluding schedule-only waits; expiry blocks
expansion while permitting guarded checkpointed recovery. A preview-first operator script can
request an exact same-definition gallery image for future batches. The leased worker revalidates
current deployment health/handoff before switching, retains per-image retirement readiness, and
requires fresh scheduled authority without waiting for older SideBySide hosts to finish draining.
See [image transitions](../deployments/add-ons/sessionHostReplacer/docs/replacement-flow.md#change-the-rollout-image).
Autoscale coordination is a fail-closed configuration contract: enabled scaling plans must honor
SHR's configured exclusion tag before replacement begins. Only the leased worker repairs an
unshared plan's exclusion name, preserving existing VM exclusions first; shared mismatches fail.
The initiator remains read-only. Plan writes are property-only, rechecked and verified, with
conditional ETag protection when available; without ETags, operators must avoid concurrent edits.
The scheduled function is `session-host-replacer-initiator`; upgrades explicitly disable its legacy name.
SHR does not edit shared plans;
it protects selected retirement hosts before drain, repairs missing protection during retirement,
and preserves administrator exclusion ownership and the original drain deadline. See the
[scaling plan exclusion contract](../deployments/add-ons/sessionHostReplacer/README.md#scaling-plan-exclusion-contract).
Observability uses the durable operation ID as the cycle correlation key, distinct from native
Application Insights invocation/operation IDs. Both timers emit compact start/outcome events;
cycle events expose only allowlisted status, pinned image, batch, deployment resource identity,
deadline, ownership and safe wait/stop reasons, never saved deployment bodies or raw saved errors.
Existing engine messages retain their host-pool-first prefix and action suffix, with cycle/batch/
trigger context inserted between them. The workbook joins native invocation telemetry for
drill-down and separates timer health, cycle state and inventory freshness. Telemetry is
last-reported evidence, not an authoritative live Table read; idle reconciliation must not
reassociate completed cycles or make stale inventory look fresh. See the
[correlation contract](../deployments/add-ons/sessionHostReplacer/docs/logging-guide.md#cycle-correlation)
and [operator tracing flow](../deployments/add-ons/sessionHostReplacer/README.md#trace-one-replacement-cycle).
Normal logging keeps timer health, meaningful actions and one final active-pass cycle snapshot;
internal checkpoints/progress, repeated setup and unchanged per-host observations are Trace.
Existing dashboard snapshot records stay at Information. This avoids persistent deduplication
state or blanket sampling, while stopped-state polling does not replay a saved failure as a new
error. The logging guide owns the [severity and volume contract](../deployments/add-ons/sessionHostReplacer/docs/logging-guide.md#normal-output-versus-diagnostics).
For a pool without an active operation, a read-only timer preflight reuses the planner and readiness
checks to avoid new operation writes when idle. The reconciler returns after an operation lookup
when no work is active. Recovery, housekeeping
and validation work still reach the worker, whose persisted lease, intent and fresh safety checks
remain authoritative; the preflight never replaces an active operation's continuation path.
For a rejected first SideBySide submission, the timer can
[automatically supersede the failed attempt](../deployments/add-ons/sessionHostReplacer/README.md#automatic-recovery-of-a-rejected-template-submission)
after a template-only correction and authoritative no-started-work checks. It archives the full
failed state before an ETag-conditional terminal transition, preserves matching name reservations,
and lets normal initiation create a fresh operation. Partial/ambiguous work remains stopped;
the reconciliation timer cannot grant this recovery authority.
The [operator recovery command](../deployments/add-ons/sessionHostReplacer/README.md#recover-a-stopped-operation)
previews by default and requires confirmation for a backed-up, ETag-conditional recovery of the same
operation. Correcting a rejected first SideBySide deployment's template reference is a narrowly
checked migration of its saved link and fingerprint, not permission to rebase image, capacity,
cleanup or identity configuration during an operation.
Timer triggers are native to Functions; SHR needs no queue binding, extension bundle or prebuilt
extension package. Blob host storage, Table state, managed identity and private connectivity remain
required. The [upgrade procedure](../deployments/add-ons/sessionHostReplacer/docs/deployment-guide.md#upgrading-an-existing-deployment)
reuses the existing worker function name and durable state without resetting active operations.
Incremental deployments can leave historical queue resources; cleanup is explicit and separate.
Enclave runtime support must still be verified.

Shared Bicep files under `deployments/shared/modules/` describe their purpose with
`metadata name` and `metadata description`. Parameter and output descriptions
document their input requirements, resource ownership, collection shapes, and
returned values. These descriptions are also emitted into compiled ARM templates.
A parameter without a default remains a required Bicep input even when its
associated feature is optional; pass an empty value only when its description
allows it. Descriptions do not replace type constraints or deployment validation.

- **Resource modules** deploy or update a resource and its closely related children.
  Their descriptions identify existing parent resources and other caller-owned
  dependencies. A resource-group-scoped module does not create its deployment
  resource group unless explicitly documented.
- **Orchestration modules** compose resources, cross-scope deployments, role
  assignments, and sequencing for a capability. Read their input contracts before
  invoking lower-level resource modules directly.
- **Type and function libraries** provide shared contracts or helpers rather than
  independently deploying a capability.

Types follow the module or capability that owns their meaning, rather than sharing one
repository-wide catalog. Resource-specific types are exported from their resource module:
VM extensions from [Windows VM deployment](../deployments/shared/modules/resourceModules/compute/virtualMachines/deploy.bicep),
gallery replication from [gallery image versions](../deployments/shared/modules/resourceModules/compute/galleries/images/versions/deploy.bicep),
script parameters from [Run Command deployment](../deployments/shared/modules/resourceModules/compute/virtualMachines/runCommands/deploy.bicep),
account provisioning and network ACLs from [storage accounts](../deployments/shared/modules/resourceModules/storage/storageAccounts/deploy.bicep),
and SMB settings from [File service deployment](../deployments/shared/modules/resourceModules/storage/storageAccounts/fileServices/deploy.bicep).
Importing an exported type or function does not deploy that module's resources.

Resource-family contracts stay beside the family: [scaling types](../deployments/shared/modules/resourceModules/desktopVirtualization/scalingPlans/types.bicep)
are shared by scaling plans and schedules, while [RBAC types](../deployments/shared/modules/resourceModules/authorization/roleAssignments/types.bicep)
serve resource-scoped assignment modules across namespaces. FederalAVD artifact inputs and
resolved execution settings belong to [customization orchestration](../deployments/shared/modules/orchestration/customizations/types.bicep),
not the generic Run Command resource. Only genuinely cross-resource contracts remain in
the shared resource type folder: [diagnostic destinations](../deployments/shared/modules/resourceModules/types/diagnosticSettings.bicep)
and [existing Entra group references](../deployments/shared/modules/resourceModules/types/identityTypes.bicep).
This organization preserves existing type names, validation, secure-value envelopes and resource defaults.

For capability-level composition, start with the orchestration entry points:

| Capability | Shared entry point |
| --- | --- |
| Workspace and application-group composition | [AVD workspace](../deployments/shared/modules/orchestration/avdWorkspace/avdWorkspace.bicep) |
| Customer-managed encryption dependencies | [Customer-managed keys](../deployments/shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep) |
| Profile storage | [FSLogix](../deployments/shared/modules/orchestration/fslogix/fslogix.bicep) |
| Shared Azure Files Recovery Services vault and policy | [FSLogix Backup](../deployments/shared/modules/orchestration/recoveryServices/fslogixBackupVault.bicep) |
| Credentials and encryption vaults | [Key Vaults](../deployments/shared/modules/orchestration/keyVaults/keyVaults.bicep) |
| Host monitoring resources | [Monitoring](../deployments/shared/modules/orchestration/monitoring/monitoring.bicep) |
| Session host deployment | [Session hosts](../deployments/shared/modules/orchestration/sessionHosts/sessionHosts.bicep) |
| Session host policy internals | [Policy authoring contract](../deployments/shared/modules/orchestration/sessionHostPolicy/docs/AUTHORING.md) |

Use the [shared naming contract](../deployments/shared/modules/orchestration/naming/README.md)
for generated names and the
[Function App composition contract](../deployments/shared/modules/orchestration/functionApp/README.md)
for plan ownership, app infrastructure, and function-code deployment.

Backup composition follows the same layering: the shared FSLogix Backup composer coordinates
vault, policy, and private-endpoint resource modules, while the personal VM Backup composer remains
solution-local for its VM policy and CMK sequencing. Both accept independent public-access and
private-endpoint inputs; the underlying vault resource module retains its Azure-shaped interface.
Recovery Services public access supports `Enabled` and `Disabled`, not Storage/Key Vault-style
IP or service-endpoint ACLs. Existing entry-point behavior is explicitly preserved at the callers.
See the [Backup orchestration contract](../deployments/shared/modules/README.md#backup-orchestration)
for the relocated module path and direct-consumer migration.

Function App infrastructure lives in orchestration because it coordinates runtime storage,
the app, RBAC, monitoring, and private connectivity. Its
[hosting plan](../deployments/shared/modules/resourceModules/web/serverfarms/deploy.bicep) and
[timer function](../deployments/shared/modules/resourceModules/web/sites/functions/deploy.bicep)
remain independent resource modules: callers can share or separately scope a plan and serialize
multiple code deployments that write app-level files. VM extension variants live beside the
[generic extension module](../deployments/shared/modules/resourceModules/compute/virtualMachines/extensions/deploy.bicep)
under the VM resource family, not in a namespace-independent extensions folder.

When adding a shared module, include its purpose, deployment scope, important
prerequisites, and descriptions for every parameter and output. Preserve these
contracts when changing a module. Prefer detailed explanations, examples, and
sequencing guidance in Bicep source comments, which are not transpiled into ARM.
Keep emitted module metadata and parameter/output descriptions concise while
retaining the information needed to use the interface correctly.
Keep summaries for modules embedded by automated host pools within 80 characters where
practical, preserving prerequisites, ownership, examples, and limitations in source comments.
This reduces repeated emitted content without removing module names, altering resource
properties, or changing the publisher's annotation-filtering contract.

Run
`Invoke-Pester -Script tests\SharedModules.Metadata.Tests.ps1` to compile all shared modules
and check their emitted metadata; Azure CLI and Bicep must already be installed.
No Azure sign-in or deployment is required. Rebuild affected tracked ARM templates
after changing descriptions, including nested templates embedded by policy modules.

### Generated-template size budgets

Check size after changing shared modules: their content can appear in multiple
nested deployments in the transpiled ARM. Microsoft documents an
[ARM template limit of 4 MB](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/best-practices#template-limits)
and a separate [Template Spec content limit of approximately 2 MB](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/template-specs).
The Template Spec budget must include the main template, attached Portal form,
any packaged linked templates, and publishing metadata/envelope.

Conditional nested templates still occupy serialized package space when their deployment
condition is false. Keep deployment-time task creation out of consumers that never request
it. For example, automated pools and the standalone add-on share session-host compute policies
without embedding `creationSettingsRemediation.bicep`. Callers grant VM Contributor before the
shared compute-policy stage, avoiding a second unused conditional role template.

`tools/New-TemplateSpecs.ps1` keeps the full documentation in Bicep source and
tracked ARM files. Only the temporary publication copy omits nested-template
parameter/output/type descriptions and Bicep compiler provenance. It retains
top-level interface descriptions (including linked-template entry points),
module names and summaries, other interface metadata and validation constraints,
resource/policy metadata, and the entire Portal form. Developers and Copilot
should use the repository sources to understand and reuse module contracts, not
reconstruct them from a published Template Spec.

Compiler provenance removal includes `__bicep_imported_from!` on ARM function
definitions. Function namespaces (such as `__bicep`), member names, parameters,
bodies, descriptions, and call expressions remain intact: they are not disposable
provenance. Filtering is limited to recognized template/schema locations, not
similarly named properties in literal application data, and runs before hashing
and deduplication.

The publisher prefers a self-contained, annotation-filtered template with inline
nested templates. It selects linked-artifact deduplication only when the filtered
inline package exceeds the size budget or Azure rejects inline publication as too
large. It publishes the complete package with the Template Spec REST API.
It does not depend on input minification or change SDK serialization settings.
Before any resource creation or publication, every selected package is measured
using the installed Az.Resources SDK's normal version-request serializer, including
the main template, linked artifacts, Portal form, and location envelope. A
16,384-byte (16 KiB) safety margin reserves room for additional publishing metadata;
it is not data appended to the template. Each publication result reports the
Template Spec name/version, actual packaging, total checked size (including the
reserve), and remaining headroom together on one line. Sizes use decimal kilobytes
(KB; 1 KB = 1,000 bytes), rounded for display only; all budget checks remain byte-exact.
An opening message appears before Azure module loading and package preparation.
Preview results use the same
format with `-WhatIf`; full resource IDs and repeated reserve explanations are
omitted. Use `-Verbose` for inline/deduplicated candidate sizes and potential savings.
Packages with 200,000 bytes (10%) or less remaining after the safety reserve
produce a verbose notice when inline and a warning when deduplicated.
If inline content exceeds the budget, the
publisher selects the deduplicated candidate; if that also exceeds the budget,
publication stops before any Azure writes. Publication packaging is performed in memory.

Run `Invoke-Pester -Path tests\TemplateSpecs.Tests.ps1,tests\TemplateSpecs.Deduplication.Tests.ps1,tests\HostPool.OrchestratorSize.Tests.ps1`
after changes affecting publication. These offline checks require Az.Resources,
cover all current template/form pairs, enforce the publication budget and a
4,000,000-byte tracked ARM file budget, and verify annotation filtering preserves
deployment content. They do not require Azure sign-in and do not prove service
acceptance. ARM also applies expanded-template and per-resource limits that raw
file measurements cannot prove.

### Deduplicated Template Spec publisher

#### Why packaging happens after Bicep compilation

Bicep remains the source of truth for deployment resources, module contracts and
dependencies. Its normal compiler output embeds modules as nested ARM templates;
there is no documented build option that emits those modules as separate files
with `templateLink.relativePath` references for a single Template Spec package.
Referencing separately published Template Specs from Bicep is a different model:
it introduces independently published resources and version dependencies rather
than bundling child templates into one version.

For this approach, keep the existing Bicep module structure and compiler-generated
ARM files. Treat extraction and deduplication as a publication-only transformation
of an in-memory copy, not as a second hand-maintained ARM implementation. Do not
hand-edit tracked ARM output or duplicate Bicep deployment logic to reduce package
size. The generated package must preserve deployment behavior, including parameter
passing, outputs, dependencies, conditions, loops, scope and relative-link origin.

Microsoft documents the linked-template packaging mechanism, but the automatic
extraction, SHA-256 naming and deduplication algorithm are FederalAVD-specific.
The authoritative references are:

- [Bicep modules](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/modules):
  normal compilation produces a single ARM template with nested templates.
- [Create a template spec with linked templates](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/template-specs-create-linked):
  `templateLink.relativePath` is relative to the template declaring the link.
  A root template references `artifacts/<hash>.json`; a linked artifact in that
  directory references its sibling as `<hash>.json`.
- [Template Spec version resource schema](https://learn.microsoft.com/en-us/azure/templates/microsoft.resources/2021-05-01/templatespecs/versions):
  a version contains `mainTemplate`, `linkedTemplates` entries with `path` and
  `template`, and an optional `uiFormDefinition`.

#### Implementation and validation

`tools/New-TemplateSpecs.ps1` uses inline-first REST publication and supports
`-TemplateSpecNameSuffix` for isolated test names and `-WhatIf` for preflight without
Azure writes. Without a suffix it targets the existing standard names.
Only `-Location` is mandatory. The resource-group name defaults to the naming convention
with purpose `operations`; `-ResourceGroupName` remains an optional override. After package
preflight, the publisher reuses the resolved group or creates it if missing, subject to
`ShouldProcess`. The redundant `-createResourceGroup` parameter has been removed; callers
that supplied it must omit it.
Before any writes, it prepares both the filtered inline payload and the
deduplicated candidate for each selected entry. A complete inline request plus
the 16,384-byte reserve at or below 2,000,000 bytes is selected without linked
artifacts. Otherwise, the deduplicated candidate must fit the same budget.
Selection is per template and size-based, not a hard-coded list of solutions.

An inline publication can still exceed Azure's service-side accounting. When the
version PUT returns `TemplateSpecTooLarge` or HTTP 413, or throws an exception
carrying that code/status, the publisher warns and retries the same version once
with the preflighted deduplicated payload. This retry is available only when the
candidate contains linked artifacts, is smaller, and fits the offline budget.
Parent Template Spec failures, unrelated version errors, and a failed deduplicated
retry stop publication; they do not trigger another attempt. The retry remains
inside the original `ShouldProcess` approval, and `-WhatIf` sends no PUT requests.
See Microsoft's [Template Spec size limitation](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/template-specs-known-issues).

Linked-artifact versions can fail when replayed through deployment history's
Portal **Redeploy** action because the extracted template can lose its artifact
context. Deploy again from the original Template Spec version in that case.
Inline-first selection avoids introducing that dependency when unnecessary; it
does not repair deployment records created from older linked versions.
Offline checks do not establish live publication, Portal Redeploy, or deployment compatibility.
Version incrementing remains enabled by default;
disabling it overwrites the highest existing numeric version, not the most recently
modified version. New specs, or specs without versions, start at `1.0.0`.
Reset and overwrite modes emit one upfront mode warning per run, not per spec.
Linked-artifact warnings remain separate because they describe deployment limitations.
Use `-ResetVersions` only for an intentional catalog reset: it deletes each selected
existing spec and all its versions in one removal call, then recreates the spec at
`1.0.0`. New specs are published without a deletion attempt. The default `Publish` parameter
set accepts `-incrementVersion`; the separate `Reset` set requires `-ResetVersions`
and rejects `-incrementVersion`. All selection and naming parameters work in both sets.
Captured tags are reapplied, and unselected specs are untouched. The parent resource
is recreated; resource-scoped access assignments are not restored by the publisher.
Inherited resource-group and subscription access still applies.
References to old versions can break; references to
`1.0.0` resolve to the replacement content once publication succeeds. Export needed
versions first. Reset is not transactional: deletion or publication failures stop
the command without restoring versions already removed. Package size checks still
finish before any writes. Preview with
`./tools/New-TemplateSpecs.ps1 -Location <region> -ResetVersions -WhatIf`;
the preview does not delete or publish anything. Removing `-WhatIf` performs the reset.
The publisher retrieves existing versions by omitting `-Version`
from `Get-AzTemplateSpec`, reads each version's `Name` from the returned
`.Versions` collection, and increments the largest numeric major version.
Resource-group listing results are enumerated into individual Template Specs
before matching names, checking locations, or preserving tags; Az.Resources can
return a collection as a single pipeline object.
`-Version '*'` is not a supported version-listing operation. Non-numeric version
names and version-read failures stop publication rather than silently selecting
`1.0.0`.

For the deduplicated candidate, the publisher filters the same publication-only
annotations, identifies byte-identical JSON bodies with SHA-256, and extracts only static deployment
templates with explicitly declared inner expression scope. It traverses both
symbolic resource objects and resource arrays, including nested deployments, but
does not rewrite templates carried as variable/default/output data for later
runtime use. Unique inner-scope ancestors of extracted duplicates are also linked
artifacts: a relative link must be declared directly in the main template or a
linked artifact, never beneath an inline deployment boundary. Otherwise ARM loses
the template origin and deployment fails with `InvalidTemplateSpec`, even when
started from the Portal using the Template Spec version.

Outer/default-scope templates and their complete descendant subtrees remain
inline, because extracting those ancestors would change expression scope.
Pre-existing relative
template links are rejected explicitly; the current tracked inputs are
self-contained. URI/Template Spec ID links are passed through as supplied.

Generated linked artifacts are stored once inside the same Template Spec version,
not on a public URL. The complete request includes the main template, every linked
artifact and the unmodified Portal form. It is serialized with the normal SDK
settings, checked against the same budget and reserve, then submitted using the
documented Template Spec REST API through `Invoke-AzRestMethod -Path`. This avoids
the native packager's failure to discover links in symbolic resource objects.
The active Azure context selects the management endpoint; no Commercial endpoint,
public artifact download or separate template-storage account is introduced.

For an isolated standard host-pool test, sign in to the intended cloud and run:

```powershell
$test = @{
    ResourceGroupName = '<template-spec-resource-group>'
    Location = '<region>'
    TemplateSpecNameSuffix = 'dedup-test'
    createHostPool = $true
    createCustomImage = $false
    createImageManagement = $false
    CreateAddOns = $false
}
.\tools\New-TemplateSpecs.ps1 @test -WhatIf
# After reviewing the context, names and complete-request size:
.\tools\New-TemplateSpecs.ps1 @test
```

Run `Invoke-Pester -Script tests\TemplateSpecs.Deduplication.Tests.ps1` for offline
artifact-resolution (including link-origin boundaries), restoration-equivalence
and request-budget tests. These do
not prove Azure service acceptance. Test publication, Portal rendering and actual
deployments (including cross-scope, optional-feature and CMK paths) before adopting
the publisher in production. These tests target the standard entry point.
Confirm API and linked-artifact availability in the
target Secret/Top Secret enclave; do not substitute public hosting if unavailable.

After updating the publisher, publish a new version and deploy that version by
Template Spec ID (or its Portal Deploy action). Existing published versions are
not repaired by updating the local script. Do not deploy the packaged main
template as local JSON; its relative links require the complete Template Spec.
See Microsoft's [linked Template Spec guidance](https://learn.microsoft.com/azure/azure-resource-manager/templates/template-specs-create-linked)
for relative-path resolution.

## Naming and resource topology

The deployment utilizes the Cloud Adoption Framework naming conventions and organizes resources and resource groups in accordance with several available parameters:

- Persona Identifier (***identifier***): This parameter is used to uniquely identify the persona of the host pool(s). Each persona, or each group of users with distinct business functions and technical requirements, would require a specific host-pool configuration and thus we use the persona term to identify the host pool. For more information about personas see [User Personas | AVD Cloud Adoption Framework](https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/scenarios/azure-virtual-desktop/migrate-assess#user-personas).

- Host Pool Index (***index***): This *optional* parameter is used when we must shard the unique persona across multiple host pools. For more information, see [Sharding Pattern](https://docs.microsoft.com/en-us/azure/architecture/patterns/sharding).

- Naming Convention (`namingConvention`): An optional object parameter that controls how every resource in the deployment is named. The default value produces CAF-aligned names (`resourceType-avd-purpose-location`). The `purpose` component is a FederalAVD addition with no direct CAF equivalent — it disambiguates resources of the same type within a deployment. When customized, the engine assembles names from an ordered array of components (resourceType, purpose, location, workload, environment, freeform1, freeform2). See the **[Naming Convention guide](naming-convention.md)** for the full parameter schema, examples, and cross-solution alignment.

The authoritative naming policy and executable deployment naming logic are native
Bicep behind the single
[naming.bicep entry point](../deployments/shared/modules/orchestration/naming/naming.bicep).
The public interface has six functions: `resourceNameForType`, `functionAppNames`,
`hostPoolNames`, `fslogixNames`, `sharedServicesNames` and `imageManagementNames`.
`resourceNameForType` accepts official Azure resource types without API versions,
not internal catalog keys. Ambiguous types require `context.namingVariant`:
`functionapp` for `Microsoft.Web/sites`, or `Desktop`/`RemoteApp` for
`Microsoft.DesktopVirtualization/applicationGroups`. The reverse lookup is derived
from the central type rules. Unsupported or missing selectors fail; bundles supply
their known variants internally. Names, hashes and abbreviation override keys are
unchanged. See the [resource naming interface](naming-convention.md#resource-naming-interface).
The shared sealed `namingConventionConfig` type defines optional settings and
supported component names. `customToken1`/`customToken2` are position-neutral
names for the existing freeform slots; old property and component spellings remain
aliases. Supplying conflicting alias values fails. No named preset selector is
provided until distinct layouts are agreed.
Networking accepts this same typed object. Its former resource-type-at-end boolean
and translation helper have been removed; component order selects the layout.
Equivalent first/last component orders retain its generated names, while explicit
resource group, VNet and subnet names remain caller-owned.
Host pools, standalone FSLogix, Shared Services and Image Management call their
bundles directly; the library owns their location lookup and uniqueness seeds.
Policy data, role composition and resource-module helpers live in
[internal.bicep](../deployments/shared/modules/orchestration/naming/internal.bicep);
its Bicep exports support repository-internal composition, not a public extension
contract. Internal roles are thin adapters to the same composer, formatter and
convention/type validators used by `resourceNameForType`. They retain explicit
role-specific purposes, casing/delimiters and workload exceptions; adapters do not
implement another naming engine. A new add-on can call the public generic API or
Function App bundle directly, without adding a role or adapter file. See the
[copyable quick start](naming-convention.md#add-on-developer-quick-start).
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
[migration guidance](naming-convention.md#one-scope-one-hash) before redeployment.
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
[shared naming contract and review](../deployments/shared/modules/orchestration/naming/README.md#portal-and-deployment-boundary)
for ownership, naming constraints and the identifier-based API for new
add-ons. The generic API covers all 36 convention-named abbreviation types and
uses six-character hashes for globally named types and no hash for scope-local
types. VM resource names are distinct from Windows computer names.

The diagram below highlights how the resource groups are created based on the parameters.

```mermaid
graph TB
    subgraph Tenant["Azure Tenant"]
        
        subgraph Region1["USGovVirginia<br/>"]
            direction TB
            MON1[Monitoring<br/>rg-avd-monitoring-va<br/>Log Analytics, DCR, DCE]
            OPS1[Operations<br/>rg-avd-operations-va<br/>Secrets KV, Encryption KV, Recovery Services Vault]
            CP1[Control Plane<br/>rg-avd-control-plane-va<br/>Workspace, App Groups, Host Pools]
            
            subgraph HP1["Host Pool 1 (Identifier: hr, Index: 01)"]
                direction LR
                HOSTS1[Hosts<br/>rg-hr-01-hosts-va<br/>VMs, Disk Encryption Set]
                STORAGE1[Storage<br/>rg-hr-01-storage-va<br/>Storage Accounts, NetApp, Encryption UAI]
            end
            
            subgraph HP2["Host Pool 2 (Identifier: hr, Index: 02)"]
                direction LR
                HOSTS2[Hosts<br/>rg-hr-02-hosts-va<br/>VMs, Disk Encryption Set]
                STORAGE2[Storage<br/>rg-hr-02-storage-va<br/>Storage Accounts, NetApp, Encryption UAI]
            end
            
            HP1 -.located in.-> CP1
            HP2 -.located in.-> CP1
            CP1 -.diagnostics.-> MON1
            HOSTS1 -.logs and performance data.-> MON1
            HOSTS2 -.logs and performance data.-> MON1
            OPS1 -.encryption keys.-> HOSTS1
            OPS1 -.encryption keys.-> HOSTS2
            OPS1 -.encryption keys.-> STORAGE1
            OPS1 -.encryption keys.-> STORAGE2
            STORAGE1 -.diagnostics.-> MON1
            STORAGE2 -.diagnostics.-> MON1
        end
        
        subgraph Region2["USGovTexas<br/>"]
            direction TB
            MON2[Monitoring<br/>rg-avd-monitoring-tx<br/>Log Analytics, DCR, DCE]
            OPS2[Operations<br/>rg-avd-operations-tx<br/>Secrets KV, Encryption KV, Recovery Services Vault]
            CP2[Control Plane<br/>rg-avd-control-plane-tx<br/>Workspace, App Groups, Host Pools]
            
            subgraph HP3["Host Pool 3 (Identifier: finance, Index: 01)"]
                direction LR
                HOSTS3[Hosts<br/>rg-finance-01-hosts-tx<br/>VMs, Disk Encryption Set]
                STORAGE3[Storage<br/>rg-finance-01-storage-tx<br/>Storage Accounts, NetApp, Encryption UAI]
            end
            
            HP3 -.located in.-> CP2
            CP2 -.diagnostics.-> MON2
            HOSTS3 -.logs and performance data.-> MON2
            OPS2 -.encryption keys.-> HOSTS3
            OPS2 -.encryption keys.-> STORAGE3
            STORAGE3 -.diagnostics.-> MON2
        end
    end
    
    %% Define styles for different resource group types
    classDef globalFeed fill:#4fc3f7,stroke:#0288d1,stroke-width:3px,color:#000
    classDef monitoring fill:#ffb74d,stroke:#f57c00,stroke-width:3px,color:#000
    classDef operations fill:#ba68c8,stroke:#7b1fa2,stroke-width:3px,color:#fff
    classDef controlPlane fill:#81c784,stroke:#388e3c,stroke-width:3px,color:#000
    classDef hosts fill:#e57373,stroke:#c62828,stroke-width:3px,color:#000
    classDef storage fill:#aed581,stroke:#689f38,stroke-width:3px,color:#000
    classDef hostPool fill:#64b5f6,stroke:#1976d2,stroke-width:3px,color:#000
    classDef region fill:#e0e0e0,stroke:#616161,stroke-width:3px,color:#000
    classDef tenant fill:#f5f5f5,stroke:#424242,stroke-width:4px,color:#000
    
    %% Apply styles to nodes
    class GF globalFeed
    class MON1,MON2 monitoring
    class OPS1,OPS2 operations
    class CP1,CP2 controlPlane
    class HOSTS1,HOSTS2,HOSTS3 hosts
    class STORAGE1,STORAGE2,STORAGE3 storage
    class HP1,HP2,HP3 hostPool
    class Region1,Region2 region
    class Tenant tenant
    
    %% Style connectors - make them darker and more visible
    linkStyle default stroke:#333,stroke-width:2px,color:#000
```

The diagram illustrates the following resource group distribution. In the table below, the example names are utilizing the following parameter values:

- **identifier**: 'hr'
- **index**: '01', '02'
- locationVirtualMachines (determined by **virtualMachineSubnetResourceId** location): 'USGovVirginia'
- **locationControlPlane**: 'USGovVirginia'
- **namingConvention**: *(default — CAF convention)*

| Purpose | Resources | Example Name | Notes |
| ------- | :-------: | ------------ | ----- |
| Global Feed | global feed workspace | rg-avd-global-feed | One per Tenant |
| Monitoring | Log Analytics Workspace<br>AVD Insights Data Collection Rule<br>Data Collection Endpoint | rg-avd-monitoring-va | One per region |
| Operations | Combined Premium Key Vault for credentials and encryption<br>Recovery Services Vault (Azure Files backup, pooled host pools) | rg-avd-operations-va | One per region. AVD Shared Services and standard or automated host pools create or reuse the shared vault through common orchestration. The FSLogix Storage add-on can adopt it for CMK. Consuming deployments register profile shares with the shared backup policy; Office shares are excluded. VM Recovery Services vaults for personal host pools remain per-host-pool resources in the Hosts resource group. |
| Control Plane | feed workspace<br>application groups<br>hostpools<br>scaling plans | rg-avd-control-plane-va | One per region |
| Hosts | virtual machines<br>disk encryption set<br>Recovery Services Vault (VM backup, personal host pools only) | rg-hr-01-hosts-va<br>rg-hr-02-hosts-va | One per identifier or per index (if specified). Disk Encryption Set is created here when CMK is used for VM disks. Recovery Services Vault for VM backup is deployed here when `recoveryServices = true` on a personal host pool — one vault per host pool, not shared. |
| Storage | NetApp Storage Accounts<br>Storage Account(s)<br>function app<br>storage encryption UAI | rg-hr-01-storage-va<br>rg-hr-02-storage-va | One per identifier or per index (if specified). Storage encryption User-Assigned Identity is created here when CMK is used for FSLogix storage. |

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

Because the Monitoring and Operations resource groups are shared across all host pools in a region, costs for Log Analytics, Recovery Services Vaults, and Key Vaults cannot be attributed per host pool through Azure Cost Management alone. See [Chargeback for Shared Resources](chargeback-shared-resources.md) for query-based approaches that use the `cm-resource-parent` tags stamped on keys, protected items, and VMs.

The code is idempotent, allowing you to scale storage and sessions hosts, but the core management resources will persist and update for any subsequent deployments. Some of those resources are the host pool, application group, and log analytics workspace.

Both a personal or pooled host pool can be deployed with this solution. Either option will deploy a desktop application group with a role assignment. You can also deploy the required resources and configurations to fully enable FSLogix. This solution also automates many of the [features](features.md) that are usually enabled manually after deploying an AVD host pool.

## Naming Convention Internals

> **Audience:** contributors extending or debugging the naming logic. Operators deploying the template only need the parameter descriptions and the table above. For the full naming reference, see [Naming Convention](naming-convention.md).

All resource names are assembled from an ordered array of **components** — named slots that the engine fills with resource-type abbreviations, location abbreviations, static labels, and per-resource differentiators. The active convention is controlled by the `namingConvention` parameter object.

### Key concepts

| Concept | Description |
| --- | --- |
| components array | Ordered list of component names (esourceType\, `purpose`, \location\, \workload\, \nvironment\, \reeform1\, \reeform2\, one\) |
| purpose | Per-resource differentiator (e.g., \vd-01\, \sec\, \control-plane\) — set automatically by the engine for each resource; no direct CAF equivalent |
| RT-first | esourceType\ is the first non-one\ component — produces \dpool-avd-use\ style names |
| RT-last | esourceType\ is the last non-one\ component — produces \vd-use-vdpool\ style names |

### CAF-aligned default

The default `namingConvention` value produces names following `{resourceType}-avd-{purpose}-{location}` via the same `cnv()` user-defined function used for all resources. This is CAF-aligned but not a strict CAF implementation: CAF does not define a `purpose` component.

### Custom naming path

The `cnv()` user-defined function maps each component name to its value, filters out empty values, and joins with the configured delimiter. The same function is called for every resource, with only the `purpose` argument varying per resource.

### Add-on convention inference

Session Host Replacer and Session Hosts consume the shared naming convention. Their forms read
the existing host pool's `hpNamingConvention` and `hpIdentifier` tags rather than inferring
component order from the resource name. Storage Quota Manager is independent of host pools:
its form uses shared CAF-aligned defaults and explicit naming controls. Its identifier defaults
to the Function App resource group name, and it adds no automatic host-pool parent tags.

### Implementation location

The public naming interface lives in [naming.bicep](../deployments/shared/modules/orchestration/naming/naming.bicep);
its implementation lives in [internal.bicep](../deployments/shared/modules/orchestration/naming/internal.bicep).
Standard and automated host pools and the dedicated PoC import `hostPoolNames`;
standalone FSLogix storage imports the focused `fslogixNames` bundle.
AVD Shared Services, Image Management and other deployment families consume the
same canonical library and convention. See the
[location and bundle contract](../deployments/shared/modules/orchestration/naming/README.md#explicit-locations-and-naming-bundles).

## Storage Quota Manager Function App

SQM uses the same subscription-scoped shared Function App composition as Session Host Replacer:
shared naming and networking resolution, independently scoped new/existing App Service Plan,
caller-owned storage CMK provisioning, runtime storage and app identity, optional Application
Insights/AMPLS, and embedded native timer-function code. This keeps infrastructure options and
security defaults aligned without duplicating orchestration under the add-on.

Only quota operations use ARM; the Functions host still needs runtime Blob storage connectivity
and Blob Data Owner. Networking applies to runtime storage, not the monitored Azure Files shares.
The app identity may be system-assigned or an existing same-region UAI. A default custom role
grants only storage account read, share read/write and file-service usage read. Operators can
instead select Storage Account Contributor or an existing custom role. The selected role is
assigned separately to each target storage RG; runtime Blob rights are unchanged. Azure share
write permits share creation/other property updates, so capacity-only behavior is enforced by
the runtime, not by field-level RBAC. It needs no Graph permissions or SHR operation-state
Table role. The entry enables Blob/Table endpoints without Queue, matching SHR.
SHR's session-host lifecycle configuration and replacement workbook are intentionally not reused.

`storageResourceGroupIds` is a required explicit allowlist of equal targets (1-20 RG IDs), not a
primary-plus-additional model. One deduplicated array drives runtime discovery, RG assignments
and the new custom role's assignable scopes. The hosting RG is independent. Targets may span
subscriptions in one tenant/cloud; separate tenants/clouds or scaling policies require separate,
nonoverlapping controllers. Group failures are isolated, then the invocation reports failure
after checking remaining groups. Large inventories should be partitioned to respect the
ten-minute host timeout; process termination/timeouts can prevent later groups from running.

Versioned `SQM:` JSON records use the existing Functions Information/worker trace path to
Application Insights. Optional per-share observations plus always-on confirmed changes and
group/run status support workbook aggregation by full resource ID. Trace telemetry is excluded
from host sampling, but ingestion limits/caps/network failures still apply. Show observation age
and partial coverage; approximate share statistics are not live account/billing usage. No SDK,
custom table or extra runtime telemetry endpoint is introduced.

The optional quota/usage workbook defaults on when a workspace is selected. It is owned by the
Function App resource group, uses a deterministic GUID per app, and exposes resource ID and
cloud-specific Portal URL outputs. Its display name includes the app name for discovery in
Azure Monitor. The configured target allowlist populates the RG selector even before ingestion;
an observation-based account selector provides further drill-down. All queries use only the
selected workspace's AppTraces, restricted to this controller's component ID and target allowlist.
Repeated event deliveries are collapsed before quota-change counts or share aggregation; no
Application Insights resource queries or telemetry unions are used. Usage totals select the latest
observation per share, and hourly trends select the latest per share per hour. Missing observations
are not zero-filled. This avoids inflated totals without claiming complete inventory or preventing
duplicate ingestion costs. Workbook readers require workspace query access separately from the
runtime's storage-management role.

Code is embedded during compilation; deployment does not fetch external function code or download
Az modules at runtime. Functions, PowerShell worker, plan SKU, ARM API and DNS support still require
target-cloud validation. Existing share cooldown metadata remains authoritative.
See the [SQM deployment guide](../deployments/add-ons/storageQuotaManager/README.md).
