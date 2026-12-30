# FSLogix Storage Azure Files backup

[FederalAVD](../../../../README.md) › [Docs](../../../README.md) › [Add-ons](../../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · **Backup**

## Azure Files snapshot backup

Azure Files snapshot backup requires storage account key access. It protects deployed Profile
storage accounts for both standalone and host-pool deployments. Office container shares are not
enrolled, and the backup setting does not change SMB identity authentication.

Choose no backup, an existing vault and policy, a shared regional vault, or a dedicated vault on
the Monitoring and Recovery page.

| Choice | Behavior |
| --- | --- |
| No backup | No vault, policy, or backup enrollment. |
| Existing vault and policy | Reuse the resources without modifying them. |
| Shared regional vault | Create or reuse the operations resource group and deploy a regional vault and policy. |
| Dedicated vault | Create an identifier-based vault and policy in the storage resource group. |

New vaults use a daily policy at 23:00 in the selected Windows time zone. Default retention is
30 days, with an allowed range of 1 to 200 days.

The add-on is independent of storage private endpoints. A backup vault private endpoint can be
created, but Azure Files snapshot backup does not require one. Backup private endpoints require the
backup subnet and DNS zones selected by the private-connectivity parameters. The template defaults
`backupConnectivity` to Private and `backupPublicNetworkAccess` to Disabled.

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
Existing Office backup protection is not removed by an incremental deployment. Stop protection for
any already enrolled Office shares through the approved backup-management process before relying on
this deployment as the only backup configuration.

The add-on returns `fslogixBackupVaultResourceId`, `fslogixBackupPolicyName`, and
`fslogixBackupPolicyResourceId`. Shared Services outputs can be passed directly to the existing-vault
inputs.

Smoke-test all backup choices and Azure NetApp Files switching in the portal. After a live deployment,
verify Profile protected items, no Office protected items, a scheduled snapshot, and a Profile restore.
