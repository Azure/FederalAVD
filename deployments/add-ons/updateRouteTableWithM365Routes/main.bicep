// M365 Route Table Updater Add-On
// Keeps a route table current with Microsoft 365 IP ranges by downloading
// them periodically from the Microsoft 365 endpoint API and writing routes
// whose names start with 'M365-' into the target route table.
// All other routes in the table are left untouched.
//
// Deployment model: Azure Automation Account with a PowerShell 7.2 runbook on a recurring
// schedule. The Automation Account uses a system-assigned managed identity that is granted
// Network Contributor on the route table resource group.
//
// Deploy this template into the same subscription as the route table it manages.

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
// Brownfield Naming Override Parameters
// ================================================================================================

@description('Optional. Explicit name for the Automation Account. If not provided, derived from naming convention.')
@maxLength(128)
param automationAccountNameOverride string = ''

// ================================================================================================
// Automation Infrastructure Parameters
// ================================================================================================

@description('Optional. Log Analytics Workspace resource ID for diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''

// ================================================================================================
// Execution Parameters
// ================================================================================================

@description('Required. Resource ID of the Azure Route Table to manage. The Automation Account managed identity receives Network Contributor on its resource group.')
param routeTableResourceId string

@description('Optional. Microsoft 365 endpoint instance to download IP ranges from.')
@allowed([
  'worldwide'
  'china'
  'usgovdod'
  'usgovgcchigh'
])
param m365EndpointInstance string = 'worldwide'

@description('Optional. How often the runbook runs, in hours.')
@minValue(1)
@maxValue(24)
param scheduleFrequencyHours int = 8

@description('Optional. URI of the runbook PS1 file. Override for air-gapped or private deployments.')
param runbookContentUri string = 'https://raw.githubusercontent.com/Azure/FederalAVD/main/deployments/add-ons/updateRouteTableWithM365Routes/runbook/run.ps1'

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

var routeTableResourceGroupName = split(routeTableResourceId, '/')[4]
var automationTags = tags[?'Microsoft.Automation/automationAccounts'] ?? tags

import { namingPolicy, regionAbbreviation, resourceName, scopeIdUnique } from '../../shared/modules/orchestration/naming/internal.bicep'
var regionAbbr = regionAbbreviation(location, environment().name)

var uniqueStringUrt = scopeIdUnique(resourceGroup().id, routeTableResourceId)

var automationAccountName = !empty(automationAccountNameOverride)
  ? automationAccountNameOverride
  : resourceName(namingPolicy.defaults, 'routesAutomation', regionAbbr, '', uniqueStringUrt)


// ========== //
// Resources  //
// ========== //

// Automation Account and all supporting resources
module automation 'modules/automationAccount.bicep' = {
  params: {
    automationAccountName: automationAccountName
    deploymentTime: deploymentTime
    createJobSchedule: createJobSchedule
    location: location
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    m365EndpointInstance: m365EndpointInstance
    resourceManagerUri: environment().resourceManager
    routeTableResourceId: routeTableResourceId
    runbookContentUri: runbookContentUri
    scheduleFrequencyHours: scheduleFrequencyHours
    tags: automationTags
  }
}

// Grant the Automation Account managed identity Network Contributor on the route table
// resource group so the runbook can read and update the route table via the ARM API.
module roleAssignment '../../shared/modules/resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = {
  scope: resourceGroup(routeTableResourceGroupName)
  params: {
    principalId: automation.outputs.principalId
    roleDefinitionId: '4d97b98b-1d4f-4787-a291-c67834d212e7' // Network Contributor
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
