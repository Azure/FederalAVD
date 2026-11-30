// FSLogix Storage Quota Manager Add-On
// Automated quota management for FSLogix Azure Files Premium file shares
//
// Deployment model: Azure Automation Account with a PowerShell 7.2 runbook on a recurring
// schedule. The Automation Account uses a system-assigned managed identity that is granted
// Storage Account Contributor on the storage resource group.
//
// Deploy this template into the same resource group where you want the Automation Account.

// ========== //
// Parameters //
// ========== //

// ================================================================================================
// Common Parameters
// ================================================================================================

@description('Required. The location for all resources.')
param location string = resourceGroup().location

@description('Optional. Flat tags for the Automation Account and runbook, or the Portal Automation Account tag bag.')
param tags object = {}

// ================================================================================================
// Naming Parameters
// ================================================================================================

// Optional. Short identifier embedded in the Automation Account name, typically the host pool
// identifier (e.g. pooled-03 or personal-01). Produces aa-sqm-{identifier}-{region}. Leave empty if
// only one SQM instance will be deployed in this resource group, which produces aa-sqm-{region}.
@description('Optional. Host-pool identifier included in the Automation Account name. Empty omits this segment for a single instance.')
param identifier string = ''

@description('Optional. Explicit name for the Automation Account. Overrides the auto-generated name entirely. Must be 6-128 characters, alphanumeric and hyphens.')
@maxLength(128)
param automationAccountNameOverride string = ''

// ================================================================================================
// Host Pool Tagging
// ================================================================================================

@description('Optional. Resource ID of the host pool associated with this storage deployment. When provided, the Automation Account is tagged with cm-resource-parent to enable per-host-pool cost allocation and resource governance.')
param hostPoolResourceId string = ''

// ================================================================================================
// Automation Infrastructure Parameters
// ================================================================================================

@description('Optional. Log Analytics Workspace resource ID for diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''

// ================================================================================================
// Execution Parameters
// ================================================================================================

@description('Required. The resource ID of the resource group containing the FSLogix storage accounts. The Automation Account managed identity receives Storage Account Contributor on this resource group.')
param storageResourceGroupId string

@description('Optional. How often the runbook runs, in minutes. Minimum 15.')
@minValue(15)
param scheduleFrequencyMinutes int = 15

// Optional. URI of the runbook PS1 file to download and publish at deployment time.
// Defaults to the public FederalAVD GitHub repository.
//
// For air-gapped or internet-restricted environments, set this to empty (\'\') to skip
// automatic publishing. The runbook will be created in an unpublished (New) state and must
// be published manually via the Portal or PowerShell before the first scheduled run.
// See the add-on README for step-by-step instructions.
@description('Optional. Runbook PS1 URI. Empty skips publishing for restricted environments; manually publish the resulting New-state runbook before scheduled execution.')
param runbookContentUri string = 'https://raw.githubusercontent.com/Azure/FederalAVD/main/deployments/add-ons/storageQuotaManager/runbook/run.ps1'

@description('Optional. UTC timestamp used to compute the first schedule start time. Defaults to deployment time.')
param deploymentTime string = utcNow()

// Optional. Set to true on first deployment, false on all redeployments.
//
// Azure Automation caches the runbook/schedule association by account name. This cache persists
// even after deleting the automation account and recreating it with the same name. ARM cannot
// create a job schedule resource that already exists (Conflict error). Setting this to false on
// redeployment skips creation entirely - the existing link stays active and the runbook keeps
// running on its schedule.
@description('Optional. Create the runbook/schedule link on first deployment. Set false on redeployment to preserve the existing link and avoid conflicts.')
param createJobSchedule bool = true

// ========== //
// Variables  //
// ========== //

var storageSubscriptionId    = split(storageResourceGroupId, '/')[2]
var storageResourceGroupName = split(storageResourceGroupId, '/')[4]

import { namingPolicy, regionAbbreviation, resourceName } from '../../shared/modules/orchestration/naming/internal.bicep'
var regionAbbr = regionAbbreviation(location, environment().name)

var automationAccountName = !empty(automationAccountNameOverride)
  ? automationAccountNameOverride
  : resourceName(namingPolicy.defaults, 'quotaAutomation', regionAbbr, identifier, '')

var automationTags = tags[?'Microsoft.Automation/automationAccounts'] ?? tags
var resolvedTags = !empty(hostPoolResourceId)
  ? union(automationTags, { 'cm-resource-parent': hostPoolResourceId })
  : automationTags


// ========== //
// Resources  //
// ========== //

// Automation Account and all supporting resources
module automation 'modules/automationAccount.bicep' = {
  params: {
    automationAccountName: automationAccountName
    createJobSchedule: createJobSchedule
    deploymentTime: deploymentTime
    location: location
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    resourceManagerUri: environment().resourceManager
    runbookContentUri: runbookContentUri
    scheduleFrequencyMinutes: scheduleFrequencyMinutes
    storageResourceGroupName: storageResourceGroupName
    storageSubscriptionId: storageSubscriptionId
    tags: resolvedTags
  }
}

// Grant the Automation Account managed identity Storage Account Contributor on the storage
// resource group so the runbook can read share stats and update quotas via the ARM API.
module roleAssignment '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = {
  scope: resourceGroup(storageSubscriptionId, storageResourceGroupName)
  params: {
    principalId: automation.outputs.principalId
    roleDefinitionId: '17d1049b-9a84-46fb-8f53-869881c3d3ab' // Storage Account Contributor
    principalType: 'ServicePrincipal'
  }
}

// ======= //
// Outputs //
// ======= //

@description('Name of the deployed Automation Account.')
output automationAccountName string = automation.outputs.automationAccountName

@description('Principal ID of the Automation Account managed identity.')
output automationAccountPrincipalId string = automation.outputs.principalId
