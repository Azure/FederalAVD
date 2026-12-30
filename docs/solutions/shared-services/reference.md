[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Shared Services reference

Defaults apply to direct template deployments. The Portal form can select different values.

## Parameters

### Core

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | `string` | `deployment().location` | - | Region for foundation resources. |
| `consolidatedResourceGroupName` | `string` | `''` | - | Existing caller-created resource group for operations, monitoring, and a new regional workspace; global-feed resources stay separate. |

### Key Vault and credentials

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `deployKeyVault` | `bool` | `true` | - | Create a combined Premium AVD vault for missing credentials or encryption roles. |
| `keyVaultSupportsCustomerManagedKeys` | `bool` | `true` | - | Enforce soft delete and purge protection for current or planned customer-managed keys. |
| `existingSecretsKeyVaultResourceId` | `string` | `''` | - | Existing vault ID used for creation gating; not exposed in the form, modified, or returned. |
| `keyVaultEnableSoftDelete` | `bool` | `true` | - | Enable soft delete; customer-managed keys enforce it. |
| `keyVaultEnablePurgeProtection` | `bool` | `true` | - | Enable purge protection; customer-managed keys enforce it. |
| `keyVaultRetentionInDays` | `int` | `90` | 7-90 | Retention for soft-deleted objects; use 7 for tests and 90 for production. |
| `virtualMachineAdminPassword` | `string` (secure) | `''` | - | Store as `VirtualMachineAdminPassword` only in the new vault. |
| `virtualMachineAdminUserName` | `string` (secure) | `''` | - | Store as `VirtualMachineAdminUserName` only in the new vault. |
| `domainJoinUserPassword` | `string` (secure) | `''` | - | Store as `DomainJoinUserPassword` only in the new vault. |
| `domainJoinUserPrincipalName` | `string` (secure) | `''` | - | Store as `DomainJoinUserPrincipalName` only in the new vault. |
| `existingEncryptionKeyVaultResourceId` | `string` | `''` | - | Existing vault ID used for creation gating; not exposed in the form, modified, or returned. |

### Key Vault networking

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `privateEndpoint` | `bool` | `true` | - | Create a private endpoint for the new vault, independently of public access. |
| `privateEndpointSubnetResourceId` | `string` | `''` | - | Existing subnet required for selected new Key Vault or Backup private endpoints. |
| `azureKeyVaultPrivateDnsZoneResourceId` | `string` | `''` | - | Optional Key Vault private DNS zone group; private clients still require working DNS. |
| `permittedIPs` | `array` | `[]` | - | Allowed public IP addresses or CIDR ranges for the new vault. |
| `keyVaultPublicNetworkAccess` | `publicNetworkAccessMode` | `'Disabled'` | `Auto`, `Disabled`, `EnabledWithRestrictions`, `Enabled` | Select public access and firewall behavior for the new vault. |
| `keyVaultServiceEndpointSubnetResourceIds` | `string[]` | `[]` | - | Allow existing subnets with Microsoft.KeyVault service endpoints; subnets are not modified. |

### Monitoring

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `deployMonitoring` | `bool` | `false` | - | Create a shared Log Analytics workspace, AVD Insights DCR, and DCE. |
| `logAnalyticsWorkspaceSubscriptionId` | `string` | `''` | - | Monitoring subscription; empty uses the operations subscription. |
| `logAnalyticsWorkspaceSku` | `string` | `'PerGB2018'` | - | Pricing tier of the new workspace. |
| `logAnalyticsWorkspaceRetentionInDays` | `int` | `30` | 30-730 | Retention in days for the new workspace. |
| `existingLogAnalyticsWorkspaceResourceId` | `string` | `''` | - | Existing diagnostics workspace and output when new monitoring is not deployed. |
| `existingAVDInsightsDataCollectionRuleResourceId` | `string` | `''` | - | Existing AVD Insights DCR returned when monitoring is adopted. |
| `existingDataCollectionEndpointResourceId` | `string` | `''` | - | Existing DCE returned when monitoring is adopted. |
| `azureMonitorPrivateLinkScopeResourceId` | `string` | `''` | - | Existing platform-managed AMPLS for new monitoring; ignored when monitoring is not deployed. |

### AVD workspaces and feeds

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `manageAvdWorkspace` | `bool` | `false` | - | Create or update a shared AVD workspace. |
| `avdWorkspaceMode` | `string` | `'Create'` | `Create`, `Update` | Create or update a workspace, preserving application group references on update. |
| `existingAvdWorkspaceResourceId` | `string` | `''` | - | Workspace ID required for `Update` and empty for `Create`. |
| `avdWorkspaceFriendlyName` | `string` | `''` | - | Friendly name for a new workspace. |
| `avdControlPlaneResourceGroupNameOverride` | `string` | `''` | - | Complete resource-group name override for a new workspace. |
| `avdWorkspaceNameOverride` | `string` | `''` | - | Complete new workspace name override. |
| `avdWorkspacePublicNetworkAccess` | `'Disabled' &#124; 'Enabled'` | `empty(workspaceFeedPrivateEndpointSubnetResourceId) ? 'Enabled' : 'Disabled'` | `Enabled`, `Disabled` | Defaults to `Enabled` when the feed subnet ID is empty, otherwise `Disabled`. |
| `workspaceFeedPrivateEndpointSubnetResourceId` | `string` | `''` | - | Feed endpoint subnet; empty disables endpoint management. |
| `avdPrivateDnsZoneResourceId` | `string` | `''` | - | Optional AVD feed private DNS zone ID. |
| `manageGlobalAvdWorkspace` | `bool` | `false` | - | Manage a global-feed workspace and deterministic private endpoint. |
| `globalAvdWorkspaceMode` | `string` | `'Create'` | `Create`, `Update` | Create or update a global workspace, preserving application group references. |
| `existingGlobalAvdWorkspaceResourceId` | `string` | `''` | - | Global workspace ID required for `Update` and empty for `Create`. |
| `globalFeedResourceGroupNameOverride` | `string` | `''` | - | Complete resource-group name override for a new global-feed workspace. |
| `globalFeedWorkspaceNameOverride` | `string` | `''` | - | Complete new global-feed workspace name override. |
| `globalFeedPrivateEndpointSubnetResourceId` | `string` | `''` | - | Global-feed endpoint subnet, required when global management is selected. |
| `globalFeedPrivateDnsZoneResourceId` | `string` | `''` | - | Optional global-feed private DNS zone ID. |

### FSLogix backup

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `deployFSLogixBackupVault` | `bool` | `false` | - | Deploy a shared Recovery Services vault and Azure Files snapshot policy. |
| `existingFSLogixBackupVaultResourceId` | `string` | `''` | - | Existing backup vault ID; supplying it prevents vault and policy creation. |
| `existingFSLogixBackupPolicyName` | `string` | `'filesharepolicy'` | - | Existing Azure Files backup policy name in the supplied vault. |
| `fslogixBackupPolicyName` | `string` | `'filesharepolicy'` | - | Name of the new shared snapshot policy. |
| `fslogixBackupRetentionDays` | `int` | `30` | 1-200 | Number of daily snapshots to retain. |
| `fslogixBackupTimeZone` | `string` | `'UTC'` | - | Windows time zone for the daily backup schedule. |
| `backupPrivateEndpoint` | `bool` | `true` | - | Enable the new backup vault endpoint; this default is independent of `privateEndpoint`. |
| `backupPublicNetworkAccess` | `'Enabled' &#124; 'Disabled'` | `backupPrivateEndpoint ? 'Disabled' : 'Enabled'` | `Enabled`, `Disabled` | Defaults to `Disabled` when `backupPrivateEndpoint` is true, otherwise `Enabled`. |
| `backupPrivateDnsZoneIntegration` | `bool` | `true` | - | Integrate Backup endpoint DNS zones; false requires externally managed DNS. |
| `azureBackupPrivateDnsZoneResourceId` | `string` | `''` | - | Backup private DNS zone ID for Backup endpoint integration. |
| `azureBlobPrivateDnsZoneResourceId` | `string` | `''` | - | Blob private DNS zone ID for Backup endpoint integration. |
| `azureQueuePrivateDnsZoneResourceId` | `string` | `''` | - | Queue private DNS zone ID for Backup endpoint integration. |

### Tags and naming

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `tags` | `object` | `{}` | - | Tags keyed by Azure resource type. |
| `namingConvention` | `namingConventionConfig` | `{ components: ['resourceType', 'workload', 'purpose', 'location'] delimiter: '-' workload: 'avd' }` | - | Shared naming overrides; include `purpose` for vault uniqueness. |
| `keyVaultNameOverride` | `string` | `''` | Maximum 24 characters | Complete name override for the new combined vault. |

### Notes

The two existing-vault ID parameters can suppress creation and are not returned or modified;
select existing vaults in consuming deployments. Secure credentials are written only to a new vault.
See the [unified Key Vault contract](../../plan/architecture.md#existing-and-newly-created-key-vaults).

Backup, Blob, and Queue zone IDs are required when creating a Backup vault with its private
endpoint and DNS integration enabled. When integration is disabled, configure DNS externally.

## Outputs

Monitoring and Backup outputs can return supplied existing IDs and policy names when those
resources are adopted; consult each consumer's input requirements.

| Output | Type | Feeds |
| --- | --- | --- |
| `resourceGroupName` | `string` | Operations resource-group inventory. |
| `keyVaultResourceId` | `string` | Credentials or encryption vault inputs in Host Pool, Image Management, and FSLogix Storage. |
| `monitoringResourceGroupName` | `string` | Monitoring resource-group inventory. |
| `logAnalyticsWorkspaceName` | `string` | Workspace inventory. |
| `logAnalyticsWorkspaceResourceId` | `string` | Host Pool, Image Management, and FSLogix Storage monitoring workspace inputs. |
| `avdInsightsDataCollectionRuleResourceId` | `string` | Standard and automated Host Pool DCR inputs. |
| `dataCollectionEndpointResourceId` | `string` | Standard and automated Host Pool DCE inputs. |
| `azureMonitorPrivateLinkScopeResourceId` | `string` | Host Pool AMPLS input. |
| `avdWorkspaceResourceId` | `string` | Standard or automated Host Pool `existingFeedWorkspaceResourceId`. |
| `workspaceFeedPrivateEndpointResourceId` | `string` | Feed private-endpoint inventory. |
| `globalFeedWorkspaceResourceId` | `string` | Shared Services `existingGlobalAvdWorkspaceResourceId` for update. |
| `globalFeedPrivateEndpointResourceId` | `string` | Global-feed private-endpoint inventory. |
| `avdControlPlaneResourceGroupName` | `string` | Control-plane ownership inventory. |
| `avdControlPlaneResourceGroupResourceId` | `string` | Control-plane ownership and RBAC scope. |
| `fslogixBackupVaultResourceId` | `string` | Host Pool `existingFilesBackupVaultResourceId` or FSLogix Storage `recoveryServicesVaultResourceId`. |
| `fslogixBackupPolicyName` | `string` | Host Pool `existingFilesBackupPolicyName` or FSLogix Storage `fileSharePolicyName`. |
| `fslogixBackupPolicyResourceId` | `string` | Backup policy inventory. |

**Next:** [Shared Services overview](README.md).
