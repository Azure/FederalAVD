[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Storage Quota Manager reference

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | Conditional: deployment location | None specified | The location for all resources. |
| `functionAppResourceGroupName` | string | Required | None specified | Existing resource group for the Function App and supporting resources; independent of the managed storage targets. |
| `tags` | object | Empty object | None specified | Resource-type tag bags; existing monitored storage accounts are not retagged. |
| `namingConvention` | object | Shared naming convention | None specified | Shared Function App infrastructure naming convention. |
| `identifier` | string | Empty | None specified | Infrastructure identifier. Empty uses the Function App resource group name. Appends sqm. |
| `namingResourceTypeCodes` | object | Empty object | None specified | Partial resource-type abbreviation overrides for Function App infrastructure. |
| `functionAppNameOverride` | string | Empty | maxLength: 60 | Complete Function App name override; otherwise generated. Must be globally unique, 2-60 alphanumeric or hyphen characters. |
| `storageAccountNameOverride` | string | Empty | maxLength: 24 | Complete runtime storage account name override; otherwise generated. Must be globally unique, 3-24 lowercase alphanumeric characters. |
| `storageEncryptionIdentityNameOverride` | string | Empty | maxLength: 128 | Storage encryption identity name override; otherwise generated. |
| `appServicePlanNameOverride` | string | Empty | maxLength: 40 | Complete App Service plan name override for a managed plan; does not select an existing plan by resource ID. |
| `storageQuotaManagerUserAssignedIdentityResourceId` | string | Empty | None specified | Existing same-region user-assigned identity for the Function App. Empty uses system-assigned identity. |
| `existingAppServicePlanResourceId` | string | Empty | None specified | Existing App Service plan resource ID. Empty deploys a new plan. |
| `appServicePlanResourceGroupName` | string | Empty | None specified | Resource group for a new App Service plan. Empty uses the Function App resource group; ignored when an existing plan ID is supplied. |
| `appServicePlanSku` | string | `PremiumV3_P0v3` | `PremiumV3_P0v3`, `PremiumV3_P1v3`, `PremiumV3_P2v3`, `PremiumV3_P3v3` | SKU for a new App Service plan; ignored when an existing plan ID is supplied. |
| `zoneRedundant` | bool | false | None specified | Zone redundancy for a new App Service plan. Verify regional support. |
| `functionAppDelegatedSubnetResourceId` | string | Empty | None specified | Existing delegated subnet for outbound VNet integration. Required for private runtime Storage; independent of inbound private endpoints and firewall allowlists. |
| `infrastructureNetworkingConfig` | object | Empty object | None specified | Runtime Storage and Function App inbound networking. Omitted fields use private endpoints and disabled public access. Each family has independent IP and service-endpoint subnet lists. |
| `privateEndpointSubnetResourceIds` | object | Empty object | None specified | Independent existing storage and functionApp private endpoint subnet IDs. They may share a nondelegated subnet, but must be separate from outbound integration. |
| `privateDnsZoneResourceIds` | object | Empty object | None specified | Blob and websites private DNS zone IDs. Empty values require approved external DNS; Queue and Table are not used by this timer-only add-on. |
| `encryptionKeyVaultResourceId` | string | Empty | None specified | Existing encryption Key Vault resource ID when customer-managed runtime Storage encryption is selected. |
| `keyManagementStorageAccounts` | string | PlatformManaged | PlatformManaged, CustomerManaged, CustomerManagedHSM | Runtime storage key management solution. |
| `logAnalyticsWorkspaceResourceId` | string | Empty | None specified | Log Analytics workspace resource ID for Application Insights. Empty disables monitoring (no Application Insights or workbook). The form enables monitoring by default. |
| `deployWorkbook` | bool | true | None specified | Deploy the quota and usage workbook in the Function App resource group when a Log Analytics workspace is selected. |
| `enableDetailedLogging` | bool | true | None specified | Emit a structured quota/usage snapshot for every supported share on every check. Changes and run/error events are always logged. Select a workspace to persist telemetry for workbooks. |
| `privateLinkScopeResourceId` | string | Empty | None specified | Private Link Scope resource ID for Application Insights. |
| `powerShellVersion` | string | 7.6 | None specified | PowerShell worker version supported by Functions v4 in the deployment region. Redeploy to change an existing app worker version. |
| `storageResourceGroupIds` | array of strings | Required | 1–20 entries | Explicit storage resource-group IDs in the same tenant and cloud. Deduplicated; all targets are equal and each receives an RG-scoped quota-management role assignment. |
| `existingStorageQuotaManagerRoleDefinitionId` | string | Empty | None specified | Existing quota-management role GUID or full resource ID. Empty creates a least-privilege custom role. Storage Account Contributor: 17d1049b-9a84-46fb-8f53-869881c3d3ab. |
| `storageQuotaManagerRoleNameOverride` | string | Empty | maxLength: 256 | Tenant-unique display name for the new custom role. Empty uses the Function App name. Ignored when selecting an existing role. |
| `timerSchedule` | string | `0 */15 * * * *` | None specified | Six-field NCRONTAB timer schedule, including seconds, in UTC. Default checks every 15 minutes. The Portal form builds the schedule from frequency, hours, days and minute offset; Bicep and parameter files accept a custom expression. |

SQM has no host-pool association or inherited naming. Infrastructure tags come from the
explicit resource-type tag bags; SQM does not add host-pool parent tags.

## Outputs

| Output | Description |
| --- | --- |
| `functionAppName` | Function App name. |
| `functionAppPrincipalId` | Function App managed identity principal ID. |
| `identityType` | Managed identity type. |
| `storageQuotaManagerRoleDefinitionId` | Quota-management role definition ID. |
| `managedStorageResourceGroupIds` | Deduplicated target resource-group IDs. |
| `workbookId` | Workbook resource ID, empty if not deployed. |
| `workbookUrl` | Workbook Portal URL, empty if not deployed. |

## Authentication

The function requests an ARM bearer token from App Service's local `IDENTITY_ENDPOINT` with
`IDENTITY_HEADER`, selecting `UserAssignedIdentityClientId` when configured by the shared
infrastructure module. It reads `StorageResourceGroupIds` (a JSON array), `EnableDetailedLogging`,
and `ResourceManagerUri` from app settings. The array is validated before token/storage requests.
No Az modules, credentials or stored secrets are required.

**Next:** [Overview](README.md)
