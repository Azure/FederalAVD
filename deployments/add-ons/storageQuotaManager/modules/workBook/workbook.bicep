@description('Required. Deterministic workbook resource name.')
param workbookName string

@description('Required. Function App name used to distinguish this dashboard in Azure Monitor.')
param functionAppName string

@description('Required. Workbook deployment region.')
param location string

@description('Required. Sole workspace queried by the workbook.')
param logAnalyticsWorkspaceResourceId string

@description('Required. SQM telemetry component ID used only as an AppTraces row filter, never a query resource.')
param applicationInsightsResourceId string

@description('Required. Explicit managed storage resource-group allowlist.')
param storageResourceGroupIds string[]

@description('Optional. Explicit workbook tags.')
param tags object = {}

var eventsQuery = replace(replace('''
AppTraces
| where TimeGenerated {TimeRange}
| where _ResourceId =~ '__SQM_SOURCE__'
| where Message contains_cs 'SQM:'
| extend Sqm = parse_json(substring(Message, indexof(Message, 'SQM:') + 4))
| where toint(Sqm.SchemaVersion) == 1
| extend ObservedAt = todatetime(Sqm.TimestampUtc), RunId = tostring(Sqm.RunId), EventType = tostring(Sqm.EventType),
    ShareId = tolower(tostring(Sqm.ShareResourceId)), AccountId = tolower(tostring(Sqm.StorageAccountResourceId)), ResourceGroupId = tolower(tostring(Sqm.ResourceGroupId))
| extend ResourceGroupId = iff(isempty(ResourceGroupId) and isnotempty(ShareId), substring(ShareId, 0, indexof(ShareId, '/providers/')), ResourceGroupId)
| where isempty(ResourceGroupId) or ResourceGroupId in~ (dynamic(__SQM_TARGETS__))
| summarize arg_max(TimeGenerated, *) by RunId, EventType, ShareId, ResourceGroupId, ObservedAt
''', '__SQM_SOURCE__', applicationInsightsResourceId), '__SQM_TARGETS__', string(storageResourceGroupIds))

var template = loadJsonContent('workbookTemplate.json')
var resourceGroups = concat([{
  value: '*'
  label: 'All managed resource groups'
  selected: true
}], map(storageResourceGroupIds, id => {
  value: id
  label: '${last(split(id, '/'))} (${split(id, '/')[2]})'
  selected: false
}))
var items = map(template.items, item => item.type == 9 ? union(item, {
  content: union(item.content, {
    parameters: map(item.content.parameters, parameter => parameter.name == 'ResourceGroup' ? union(parameter, {
      jsonData: string(resourceGroups)
    }) : contains(parameter, 'query') ? union(parameter, {
      query: replace(parameter.query, '__SQM_EVENTS__', eventsQuery)
    }) : parameter)
  })
}) : item.type == 3 ? union(item, {
  content: union(item.content, {
    query: replace(item.content.query, '__SQM_EVENTS__', eventsQuery)
  })
}) : item)
var serializedTemplate = replace(string(union(template, {
  items: items
  fallbackResourceIds: [logAnalyticsWorkspaceResourceId]
})), '__SQM_WORKSPACE_RESOURCE_ID__', logAnalyticsWorkspaceResourceId)

resource workbook 'Microsoft.Insights/workbooks@2023-06-01' = {
  name: workbookName
  location: location
  tags: tags
  kind: 'shared'
  properties: {
    displayName: 'Storage Quota Manager - Quota and Usage (${functionAppName})'
    description: 'Last-reported SMB share capacity, quota changes and scan health by managed resource group and account.'
    serializedData: serializedTemplate
    version: 'Notebook/1.0'
    sourceId: logAnalyticsWorkspaceResourceId
    category: 'workbook'
  }
}

output workbookId string = workbook.id
