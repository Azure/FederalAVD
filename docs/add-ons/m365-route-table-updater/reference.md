[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › M365 Route Table Updater
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# M365 Route Table Updater reference

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | Resource group location | None specified | The location for all resources. |
| `tags` | object | Empty | None specified | Flat tags for the Automation Account and runbook, or the Portal Automation Account tag bag. |
| `automationAccountNameOverride` | string | Empty: generated from naming convention | Maximum 128 characters | Explicit name for the Automation Account. If not provided, derived from naming convention. |
| `logAnalyticsWorkspaceResourceId` | string | Empty | None specified | Log Analytics Workspace resource ID for diagnostic settings. |
| `routeTableResourceId` | string | None (required) | None specified | Resource ID of the Azure Route Table to manage. The Automation Account managed identity receives Network Contributor on its resource group. |
| `m365EndpointInstance` | string | worldwide | worldwide, china, usgovdod, usgovgcchigh | Microsoft 365 endpoint instance to download IP ranges from. |
| `scheduleFrequencyHours` | int | 8 | 1–24 hours | How often the runbook runs, in hours. |
| `runbookContentUri` | string | Public GitHub raw runbook URI | None specified | URI of the runbook PS1 file. Override for private deployments. |
| `deploymentTime` | string | Generated at deployment | None specified | UTC timestamp used to compute the first schedule start time. Defaults to deployment time. |
| `createJobSchedule` | bool | true | None specified | Create the schedule link; see redeployment guidance for conflict handling. |

## Outputs

| Output | Type | Description |
| --- | --- | --- |
| `automationAccountName` | string | Name of the deployed Automation Account. |
| `automationAccountPrincipalId` | string | Principal ID of the Automation Account managed identity. |

**Next:** [Overview](README.md)
