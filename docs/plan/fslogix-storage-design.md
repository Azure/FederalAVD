[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › FSLogix storage design
[Plan overview](README.md) · **FSLogix storage design**

# FSLogix storage design

## FSLogix storage-key credentials

Existing storage-key profile shares have a separate, operator-driven
[hybrid-identity ACL repair workflow](../operate/repair-fslogix-profile-acl.md).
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
The [FSLogix parent](../../deployments/shared/modules/orchestration/fslogix/fslogix.bicep) exports
`fslogixShareNames()` and passes the ordered names to both storage backends; children do not import
their parent. Generic Azure Files sizing and SKU calculations are exported by the
[storage account deployment module](../../deployments/shared/modules/resourceModules/storage/storageAccounts/deploy.bicep),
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
For newly deployed NetApp volumes, Portal forms default to selected-group NTFS
restrictions, with a standard Authenticated Users/Creator Owner opt-out.
Existing volumes are not changed. The helper resolves selected group names in
AD DS, not their Entra object IDs; verify that synchronized user and
administrator groups resolve to the intended domain security principals.
Generic storage-resource modules still accept explicit resource names.

#### Cloud Cache and sharding

See [sharding options](fslogix-architecture.md#sharding-options) for supported combinations.
Permission-based `ShardPerms` uses an ordered `VHDLocations` list of alternative shards, whereas
Cloud Cache uses `CCDLocations` for replicas of the same container.

Microsoft states that with multiple locations a user should have access to only one, and does not document which Object Specific Settings group applies when a user is in several.

In each region, the initializer builds local Profile paths before appending remote Profile paths: [shared initializer](../../deployments/shared/scripts/Initialize-SessionHost.ps1) and [automated-host-pool initializer](../../deployments/automatedHostPools/scripts/Initialize-SessionHost.ps1). This produces the local-first `CCDLocations` order used for Cloud Cache failover.

Cloud Cache supports at most four providers per user's container, not four groups across the
deployment. With OSS, each group is mapped to its own local and optional remote replica; two
regions therefore use two providers per group. These rules follow Microsoft's descriptions of
[multiple VHD locations](https://learn.microsoft.com/en-us/fslogix/concepts-configuration-examples#example-4-advanced)
and [Cloud Cache locations](https://learn.microsoft.com/en-us/fslogix/reference-configuration-settings?tabs=ccd#ccdlocations).
Expected logging or sign-out effects when access to a provider is denied need a lab test.

Additional-host and Session Host Replacer deployments don't rely on `fslogixShardOptions` alone. With Cloud Cache on Azure Files, more than one local Profile account and no Object Specific Settings groups is rejected, so older parameter files that omit the parameter still fail safely. Set `fslogixShardOptions` to the existing mode anyway.

Initialization sets `HealthyProvidersRequiredForRegister = 1` for Profile and Office containers when Cloud Cache is selected. Hosts receive it when the initializer runs (new or replacement hosts, or a configuration rerun); existing hosts keep their current behavior until then.

#### Object Specific Settings and session-host identity

See [Object Specific Settings and Session-Host Identity](fslogix-architecture.md#object-specific-settings-and-session-host-identity) for host and identity requirements. SID lookup and successful Kerberos authentication do not make an Entra-only host a hybrid-joined host. AD DS and Entra Domain Services remain the domain-backed caller paths; Entra Domain Services has not been validated in a live deployment for SID resolution and OSS routing.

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
The storage add-on's `fslogixConfiguration` output does not expose a share-name property. The
canonical policy/remediation contract uses explicit Profile account parameters at every boundary.
The named Run Command compliance check and remediation lifecycle apply to automated hosts.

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

#### Consumer contract and consistency

Before updating SHR, stop new initiations and follow its active-cycle configuration precautions.
Republish the additional-host Template Spec and update SHR together, including any externally supplied
`sessionHostTemplateSpecResourceId`. Review all account arrays before resuming replacements.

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

The backend/media/service-level split has identical names and semantics across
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

See the [key-update add-on](../../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md)
for rotation precautions and live validation. Shared account keys are unchanged for existing
deployments until an operator deliberately rotates them.

For storage selection and sharding, see [FSLogix architecture](fslogix-architecture.md).

**Next:** [Plan overview](README.md).
