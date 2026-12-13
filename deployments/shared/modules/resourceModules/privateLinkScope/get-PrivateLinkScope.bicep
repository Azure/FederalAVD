metadata name = 'Cross-scope Azure Monitor resource links'
metadata description = 'Routes Azure Monitor Private Link resource links to the scope owner.'

// Uses subscription scope to route deployment to the subscription and resource group
// parsed from an existing Azure Monitor Private Link Scope ID.

targetScope = 'subscription'

@description('Required. Resource ID of the Azure Monitor Private Link Scope (AMPLS) to update.')
param privateLinkScopeResourceId string

@description('Required. Array of resource IDs to associate as scoped resources on the AMPLS.')
param scopedResourceIds array

module addScopedResources 'addScopedResources-PrivateLinkScope.bicep' = {
  scope: resourceGroup(split(privateLinkScopeResourceId, '/')[2], split(privateLinkScopeResourceId, '/')[4])
  params: {
    privateLinkScopeResourceId: privateLinkScopeResourceId
    scopedResourceIds: scopedResourceIds
  }
}
