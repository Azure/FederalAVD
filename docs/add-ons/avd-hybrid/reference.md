[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Hybrid (Azure Arc)
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# AVD Hybrid (Azure Arc) reference

Verified against `deployments/add-ons/avdHybrid/main.bicep`,
`deployments/add-ons/avdHybrid/modules/controlPlane.bicep`, and
`deployments/add-ons/avdHybrid/uiFormDefinition.json`.

## Parameters

Where the Portal form default differs from `main.bicep`, both values are noted explicitly.

| Parameter | Type | Default (Bicep / Portal) | Allowed / constraints | Description |
| --- | --- | --- | --- | --- |
| `hostPoolMode` | `string` | `'Create'` | `'Create'`, `'Existing'` | Create a new AVD Hybrid control plane or onboard Arc hosts onto an existing host pool |
| `location` | `string` | `deployment().location` | Azure region | Region for newly created control-plane resources |
| `identifier` | `string` | `'hybrid'` | Form regex `2–22` chars | Workload identifier used by shared FederalAVD naming in `Create` mode |
| `namingConvention` | `object` | `{}` | `namingConventionConfig` | Shared FederalAVD naming convention configuration |
| `tags` | `object` | `{}` | Keyed by resource type | Resource tags applied across created resources and extensions |
| `controlPlaneResourceGroupName` | `string` | `''` | Required if `Create` and `createControlPlaneResourceGroup = false` | Control-plane resource group name or override |
| `createControlPlaneResourceGroup` | `bool` | `true` | `true`, `false` | Create the control-plane resource group in `Create` mode |
| `hostPoolNameOverride` | `string` | `''` | Optional | Explicit name override for the new host pool |
| `hostPoolType` | `string` | `'Pooled BreadthFirst'` | `'Pooled BreadthFirst'`, `'Pooled DepthFirst'`, `'Personal Automatic'`, `'Personal Direct'` | Host pool allocation and load-balancing model |
| `maxSessionLimit` | `int` | `10` | `>= 1` (form `1–9999`) | Maximum concurrent sessions per host for pooled pools |
| `validationEnvironment` | `bool` | `false` | `true`, `false` | Configures the new host pool as a validation environment |
| `customRdpProperty` | `string` | `''` | Optional semicolon-delimited string | Custom RDP properties applied to the new host pool |
| `preferredAppGroupType` | `string` | `'Desktop'` | `'Desktop'`, `'RemoteApp'` | Preferred and created application group type |
| `applicationGroupNameOverride` | `string` | `''` | Optional | Explicit name override for the new application group |
| `applicationGroupFriendlyName` | `string` | `''` | Optional | Friendly name shown in the client for the application group |
| `appGroupSecurityGroups` | `string[]` | `[]` | Form max `25` GUID rows | Microsoft Entra group object IDs granted `Desktop Virtualization User` (`principalType: 'Group'`); blank entries are filtered out |
| `workspaceMode` | `string` | `'Create'` | `'Create'`, `'Update'` | Create a new feed workspace or link to an existing one |
| `existingFeedWorkspaceResourceId` | `string` | `''` | Valid `workspaces` ARM ID | Required when `hostPoolMode = 'Create'` and `workspaceMode = 'Update'` |
| `workspaceNameOverride` | `string` | `''` | Optional | Explicit name override for a newly created feed workspace |
| `workspaceFriendlyName` | `string` | `''` | Optional (ignored in `Update` mode) | Friendly name shown in the client for a newly created feed workspace |
| `workspaceResourceGroupName` | `string` | `''` | Optional | Feed workspace RG override (defaults to control-plane RG) |
| `registrationTokenOperation` | `string` | `'None'` (Bicep) / `'Update'` (Portal `Create`) | `'Update'`, `'None'`, `'Delete'` | Token action in `Create` mode; Portal outputs `'None'` in `Existing` mode |
| `registrationTokenExpirationHours` | `int` | `24` (Bicep) / `4` (Portal `Update`) | `1–648` | Hours until token expires when `registrationTokenOperation = 'Update'`; Portal outputs `24` otherwise |
| `hostPoolPublicNetworkAccess` | `string` | `'Enabled'` (Bicep) / `'EnabledForClientsOnly'` (Portal with PE) | `'Disabled'`, `'Enabled'`, `'EnabledForClientsOnly'`, `'EnabledForSessionHostsOnly'` | Public network access for the host pool; Portal outputs `'Enabled'` when PE is off or in `Existing` mode |
| `deployHostPoolPrivateEndpoint` | `bool` | `false` | `true`, `false` | Deploy a host-pool Private Endpoint (`groupId: 'connection'`) |
| `hostPoolPrivateEndpointSubnetResourceId` | `string` | `''` | Valid subnet ARM ID | Required when `deployHostPoolPrivateEndpoint = true` |
| `avdPrivateDnsZoneResourceId` | `string` | `''` | Optional | Existing AVD private DNS zone resource ID linked to the Private Endpoint |
| `existingLogAnalyticsWorkspaceResourceId` | `string` | `''` | Optional | Existing Log Analytics workspace ARM ID for `WVDInsights` diagnostics |
| `existingHostPoolResourceId` | `string` | `''` | Valid `hostPools` ARM ID | Required when `hostPoolMode = 'Existing'` |
| `assignArcResourceGroupReaderRole` | `bool` | `true` | `true`, `false` | Assign `Reader` to the host-pool MI on the dedicated Arc RG |
| `arcSubscriptionId` | `string` | `subscription().subscriptionId` | Valid GUID | Subscription containing the dedicated Arc RG |
| `allowCrossSubscriptionArcResourceGroup` | `bool` | `false` | `true`, `false` | Required opt-in when `arcSubscriptionId` differs from the deployment subscription |
| `arcResourceGroupName` | `string` | `''` | Required if `Reader` or `arcMachineNames` set | Dedicated RG containing only Arc-enabled AVD session hosts |
| `arcMachineNames` | `string[]` | `[]` | Max `100` machines (`@maxLength(100)`); non-blank, case-insensitive unique | Existing Arc machine names in `arcResourceGroupName` to onboard with `CloudDeviceExtension` |
| `forceUpdateTag` | `string` | `''` | Optional | Value to force re-execution of `CloudDeviceExtension` on retry |

## Outputs

No registration token is accepted as a parameter or emitted as an output.
`arcMachineExtension.bicep` reads `last(hostPool.listRegistrationTokens().value)!.token` directly
into `protectedSettings`; the host pool must have a valid non-expired token at deployment time.

| Output | Type | Description |
| --- | --- | --- |
| `hostPoolResourceId` | `string` | Resource ID of the created or target AVD host pool |
| `hostPoolPrincipalId` | `string` | Microsoft Entra principal ID of the host pool system-assigned managed identity, or `''` if absent |
| `applicationGroupResourceId` | `string` | Resource ID of the created application group, or `''` in `Existing` mode |
| `workspaceResourceId` | `string` | Resource ID of the created or updated feed workspace, or `''` in `Existing` mode |
| `hostPoolPrivateEndpointResourceId` | `string` | Resource ID of the host-pool Private Endpoint, or `''` when not deployed |
| `arcReaderRoleAssignmentResourceId` | `string` | Resource ID of the `Reader` role assignment on the dedicated Arc RG, or `''` when skipped |
| `enrolledMachineCount` | `int` | Number of Azure Arc session hosts targeted by `CloudDeviceExtension` |
| `extensionResourceIds` | `string[]` | Resource IDs of the deployed `CloudDeviceExtension` resources |

## Related files

- Orchestrator: `deployments/add-ons/avdHybrid/main.bicep` (compiled `main.json`)
- Portal form: `deployments/add-ons/avdHybrid/uiFormDefinition.json`
- Modules: `deployments/add-ons/avdHybrid/modules/controlPlane.bicep`,
  `deployments/add-ons/avdHybrid/modules/arcSessionHostExtensions.bicep`,
  `deployments/add-ons/avdHybrid/modules/arcMachineExtension.bicep`
- Shared managed-identity host-pool module:
  `deployments/shared/modules/resourceModules/desktopVirtualization/hostPools/deployManagedIdentity.bicep`
- Example parameters: `customer-examples/parameters/add-ons/avdHybrid.parameters.json`
- Automated tests: `tests/AvdHybrid.Tests.ps1`

**Next:** [Add-ons overview](../README.md)
