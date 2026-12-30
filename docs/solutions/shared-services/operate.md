[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Shared Services

Record outputs required by each downstream deployment and retain the validated parameter file.
Conditional outputs can be empty, while adopted monitoring and Backup values can be returned.

## Wire outputs to consumers

| Output | Consumer input |
| --- | --- |
| `keyVaultResourceId` | Standard host pool `existingCredentialsKeyVaultResourceId` or `existingEncryptionKeyVaultResourceId`; automated host pool `credentialsKeyVaultResourceId` or `encryptionKeyVaultResourceId`; Session Hosts or Session Host Replacer `credentialsKeyVaultResourceId`; Image Management `encryptionKeyVaultResourceId`; FSLogix Storage `existingEncryptionKeyVaultResourceId` |
| `logAnalyticsWorkspaceResourceId` | Standard host pool `existingLogAnalyticsWorkspaceResourceId`; automated host pool, Image Management, or FSLogix Storage `logAnalyticsWorkspaceResourceId` |
| `avdInsightsDataCollectionRuleResourceId` | Standard host pool `existingAVDInsightsDataCollectionRuleResourceId`; automated host pool `dataCollectionRuleResourceId` |
| `dataCollectionEndpointResourceId` | Standard host pool `existingDataCollectionEndpointResourceId`; automated host pool `dataCollectionEndpointResourceId` |
| `azureMonitorPrivateLinkScopeResourceId` | Standard or automated host pool `azureMonitorPrivateLinkScopeResourceId` |
| `avdWorkspaceResourceId` | Standard or automated host pool `existingFeedWorkspaceResourceId` |
| `fslogixBackupVaultResourceId` | Pooled host pool `existingFilesBackupVaultResourceId`; FSLogix Storage `recoveryServicesVaultResourceId` |
| `fslogixBackupPolicyName` | Pooled host pool `existingFilesBackupPolicyName`; FSLogix Storage `fileSharePolicyName` |

Use the other workspace, endpoint, policy, and resource-group outputs for inventory, Private Link
operations, and control-plane ownership or RBAC scope. The global workspace output can be supplied
to Shared Services `existingGlobalAvdWorkspaceResourceId` for update. See the
[complete output reference](reference.md#outputs).

The only Key Vault output is the newly created `keyVaultResourceId`; existing vault IDs are selected
in consumers and are not returned or modified.

### Existing deployments

Update output-consuming automation to use `keyVaultResourceId` instead of
`secretsKeyVaultResourceId`, `encryptionKeyVaultResourceId`, the two vault-name outputs, and
`encryptionKeyVaultUri`.

## Redeployment and secrets

Review network selections and approved sources before redeployment. Credentials are written only
to a newly created vault; omitted values create no empty secrets. Use secure deployment inputs or
an approved secret-management process, and keep secret values out of parameter files in source
control. Downstream CMK deployments create encryption keys; see
[Key Vault roles](../../reference/custom-roles.md#key-vault-roles).

Keep Shared Services ownership when host pools attach application groups to a managed workspace.
Shared Services owns workspace-level settings and its deterministically named feed endpoints;
host-pool deployments own host pools, application groups, and connection endpoints. Retaining
Shared Services ownership ensures later network and endpoint updates preserve the reference list.
Serialize registrations to prevent concurrent read-modify-write operations from losing references.
Upload artifacts after Image Management and before an Image Build consumes them. Deploy a host pool
only after its required credential, monitoring, encryption, and backup inputs resolve to resources
in the intended subscriptions and region.

**Next:** [Monitor Shared Services](monitor.md).
