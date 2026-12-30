[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · **Backup** · [Key distribution](key-distribution.md)

# FSLogix Storage Azure Files backup

## Azure Files snapshot backup

Azure Files snapshot backup requires storage account key access. Microsoft Learn describes
[Azure Files backup prerequisites](https://learn.microsoft.com/en-us/azure/backup/azure-file-share-support-matrix).
An enforced policy that denies shared-key access needs an approved exception before backup is enabled.
For protected Profile accounts, the shared FSLogix module enables key access regardless of the
identity solution in both standalone and host-pool deployments. Office accounts retain their
identity-based key-access setting and are not enrolled; SMB identity authentication is unchanged.

On **Zero Trust Configuration > Monitoring and Recovery**, choose no backup, an existing vault and
policy, a shared regional vault, or a dedicated vault. No backup is the Portal default.

| Choice | Behavior |
| --- | --- |
| No backup | No vault, policy, or backup enrollment. |
| Existing vault and policy | Reuse the resources without modifying them. |
| Shared regional vault | Create or reuse the operations resource group and deploy a regional vault and policy. |
| Dedicated vault | Create an identifier-based vault and policy in the storage resource group. |

New vaults use a daily policy at 23:00 in the selected Windows time zone. Default retention is
30 days, with an allowed range of 1 to 200 days. Snapshots remain in Azure Files under the storage
account's encryption and networking controls; the vault holds backup metadata. Newly created vaults
use locally redundant metadata storage and Microsoft-managed encryption.

Backup vault connectivity is independent of storage networking. A backup vault private endpoint can
be created, but Azure Files snapshot backup does not require one. The template defaults
`backupConnectivity` to Private and `backupPublicNetworkAccess` to Disabled.
For Shared or Dedicated vaults, Private connectivity deploys an endpoint and disables public
access; Public enables public access without an endpoint. Advanced controls both independently,
initially private. Select the network subscription, VNet, and nondelegated subnet for private access.
Create private endpoints before registering protected items. Do not switch a vault that already
protects items to Private; use Existing or a new vault name. Adopted vaults and policies are never
modified. Hidden private-network choices are ignored for Public, Existing, No backup, or NetApp.

For private backup endpoints, create or select the Azure Backup, Blob, and Queue private DNS zones.
Link them to the endpoint VNet, or configure equivalent forwarding; the add-on creates no VNet links.
The endpoint uses its VNet's region, which may differ from the storage and vault region. Clear DNS
integration only when external DNS works before registration and restore. The vault and storage
accounts must be in a supported configuration in the same subscription and region.

Shared vaults use `rsv-avd-files-<locationAbbreviation>` and dedicated vaults use
`rsv-avd-<identifier>-backup-<locationAbbreviation>`. `backupVaultName` overrides the generated name.

| Parameter | Default | Purpose |
| --- | --- | --- |
| `recoveryServicesVaultResourceId` | Empty | Existing vault ID. |
| `fileSharePolicyName` | `filesharepolicy` | Existing or newly created policy name. |
| `deployFSLogixBackupVault` | `false` | Create a vault and policy. |
| `backupVaultScope` | `Shared` | Shared uses operations resources; Dedicated uses storage resources. |
| `backupPrivateEndpoint` | Conditional | Private by default for Private connectivity; false for Public connectivity. |
| `backupPublicNetworkAccess` | Conditional | Enabled for Public connectivity; Disabled otherwise. |
| `backupVaultName` | Empty | Override the generated vault name. |
| `backupResourceGroupName` | Empty | Override the Shared vault resource group. |
| `fslogixBackupRetentionDays` | `30` | Policy retention from 1 to 200 days. |
| `fslogixBackupTimeZone` | `UTC` | Windows time-zone ID for the schedule. |

The backup enrollment module always excludes `office-containers`, including case variations.
This exclusion does not change Cloud Cache replication or share soft delete.
Existing Office backup protection is not removed by an incremental deployment. Stop protection for
any already enrolled Office shares through the approved backup-management process; review retention
and deletion separately, and ensure external automation does not re-enroll the shares. The deployment
never deletes recovery points or stops Office protection automatically.

When expanding shards, reuse the returned `fslogixBackupVaultResourceId` and
`fslogixBackupPolicyName`, and leave `deployFSLogixBackupVault` false. Pass them from Shared Services
or a prior add-on run as `recoveryServicesVaultResourceId` and `fileSharePolicyName`.

The add-on returns `fslogixBackupVaultResourceId`, `fslogixBackupPolicyName`, and
`fslogixBackupPolicyResourceId`. Shared Services outputs can be passed directly to the existing-vault
inputs.

Smoke-test all backup choices and Azure NetApp Files switching in the portal, and inspect downloaded
parameters for stale hidden vault IDs and creation settings. After a live deployment,
verify Profile protected items, no Office protected items, a scheduled snapshot, and a Profile restore.
