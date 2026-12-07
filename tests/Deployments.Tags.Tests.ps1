BeforeDiscovery {
    $root = Split-Path -Parent $PSScriptRoot
    $tagForms = @(Get-ChildItem -LiteralPath (Join-Path $root 'deployments') -Filter 'uiFormDefinition.json' -Recurse |
        ForEach-Object {
            $form = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
            if ($form.view.outputs.parameters.tags) {
                @{ Solution = $_.Directory.Name; FormPath = $_.FullName }
            }
        })
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')

    function Get-TagControl {
        param($Elements, [string]$Reference)
        foreach ($element in $Elements) {
            $path = "$Reference.$($element.name)"
            if ($element.type -eq 'Microsoft.Common.TagsByResource') {
                [pscustomobject]@{ Path = $path; Resources = $element.resources }
            }
            if ($element.elements) { Get-TagControl $element.elements $path }
        }
    }

    $storageForm = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\uiFormDefinition.json') -Raw | ConvertFrom-Json
    $storage = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.json') -Raw | ConvertFrom-Json
    $profileManagement = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixProfileManagement\main.json') -Raw | ConvertFrom-Json
    $fslogix = $storage.resources.fslogix.properties.template
    $files = $fslogix.resources.azureFiles.properties.template
    $steps = @{}
    $inputTags = @{
        'Microsoft.Storage/storageAccounts' = @{ Workload = 'FSLogix'; Notes = 'Quotes: " and path C:\Temp'; Empty = '' }
        'Microsoft.Resources/resourceGroups' = @{ Scope = 'Group only' }
        'Microsoft.Network/privateEndpoints' = @{ Scope = 'Endpoint only' }
    }
    Set-CuiValue $steps "steps('tagsAndNaming').tagsSection.tags" $inputTags
    $portalTags = Invoke-CuiExpression $storageForm.view.outputs.parameters.tags $steps
    [IO.File]::WriteAllText((Join-Path $TestDrive 'portal-tags.json'), ($portalTags | ConvertTo-Json -Depth 10))

    $fileSource = Get-Content (Join-Path $repoRoot 'deployments\shared\modules\orchestration\fslogix\modules\azureFiles.bicep') -Raw
    $storageExpression = [regex]::Match($fileSource, "(?m)^\s+tags: (union\(parentResourceTags, tags\[\?'Microsoft.Storage/storageAccounts'\].*)\r?$").Groups[1].Value.Trim()
    if (-not $storageExpression) { throw 'FSLogix storage-account tag expression was not found.' }
    $automation = @{}
    $functions = foreach ($name in @('avdAlerts', 'updateRouteTableWithM365Routes')) {
        $source = Get-Content (Join-Path $repoRoot "deployments\add-ons\$name\main.bicep") -Raw
        $expression = [regex]::Match($source, '(?m)^var automationTags = ([^\r\n]+)').Groups[1].Value
        if (-not $expression) { throw "Automation tag normalization was not found: $name" }
        $automation[$name] = Get-Content (Join-Path $repoRoot "deployments\add-ons\$name\main.json") -Raw | ConvertFrom-Json
        "func ${name}Tags(tags object) object => $expression"
    }
    $quota = Get-Content (Join-Path $repoRoot 'deployments\add-ons\storageQuotaManager\main.json') -Raw | ConvertFrom-Json
    $quotaSource = Get-Content (Join-Path $repoRoot 'deployments\shared\modules\orchestration\functionApp\functionApp.bicep') -Raw
    $quotaExpression = [regex]::Match($quotaSource, "(?m)^\s+tags: (union\(parentTag, tags\[\?'Microsoft.Web/sites'\].*)\r?$").Groups[1].Value.Trim()
    if (-not $quotaExpression) { throw 'Storage Quota Manager ownership tag expression was not found.' }
    $quotaExpression = $quotaExpression.Replace('parentTag', "(empty(hostPoolResourceId) ? {} : { 'cm-resource-parent': hostPoolResourceId })")
    $fixture = @"
targetScope = 'local'
var portalTags object = loadJsonContent('./portal-tags.json')
func storageTags(tags object, parentResourceTags object) object => $storageExpression
$($functions -join [Environment]::NewLine)
func ownedQuotaTags(tags object, hostPoolResourceId string) object => $quotaExpression
var inputs = [
  { name: 'Empty', tags: {} }
  { name: 'EmptyBag', tags: { 'Microsoft.Automation/automationAccounts': {} } }
  { name: 'Flat', tags: portalTags['Microsoft.Storage/storageAccounts'] }
  { name: 'Portal', tags: { 'Microsoft.Automation/automationAccounts': portalTags['Microsoft.Storage/storageAccounts'] } }
]
output encodedResults string = base64(string({
  storagePlain: storageTags(portalTags, {})
  storageOwned: storageTags(portalTags, { 'cm-resource-parent': 'test-host-pool' })
  storageEmpty: storageTags({}, {})
  automation: map(inputs, item => {
    name: item.name
    avdAlerts: avdAlertsTags(item.tags)
    updateRouteTableWithM365Routes: updateRouteTableWithM365RoutesTags(item.tags)
  })
    quotaOwned: ownedQuotaTags({ 'Microsoft.Web/sites': portalTags['Microsoft.Storage/storageAccounts'] }, 'test-host-pool')
    quotaUnowned: ownedQuotaTags({ 'Microsoft.Web/sites': portalTags['Microsoft.Storage/storageAccounts'] }, '')
}))
"@
    $fixturePath = Join-Path $TestDrive 'tags.bicep'
    [IO.File]::WriteAllText($fixturePath, $fixture)
    $vectors = Invoke-TestNamingVectors -TemplateFile $fixturePath
}

Describe 'Portal tag output contracts' {
    It 'passes the complete TagsByResource object to the object parameter in <Solution>' -TestCases $tagForms {
        param($Solution, $FormPath)
        $form = Get-Content -LiteralPath $FormPath -Raw | ConvertFrom-Json
        $controls = @(foreach ($step in $form.view.properties.steps) {
            Get-TagControl $step.elements "steps('$($step.name)')"
        })
        $controls.Count | Should -Be 1
        $binding = $form.view.outputs.parameters.tags
        $binding | Should -Be "[$($controls[0].Path)]"
        $state = @{}
        $sample = @{ $controls[0].Resources[0] = @{ Workload = 'Test'; Empty = '' } }
        Set-CuiValue $state $controls[0].Path $sample
        $actual = Invoke-CuiExpression $binding $state
        ($actual | ConvertTo-Json -Depth 10 -Compress) | Should -Be ($sample | ConvertTo-Json -Depth 10 -Compress)
        $entries = @(Get-ChildItem -LiteralPath (Split-Path -Parent $FormPath) -Filter '*.bicep' |
            Where-Object { Test-Path -LiteralPath ([IO.Path]::ChangeExtension($_.FullName, '.json')) })
        $entries.Count | Should -BeGreaterThan 0
        foreach ($entry in $entries) {
            $compiled = Get-Content -LiteralPath ([IO.Path]::ChangeExtension($entry.FullName, '.json')) -Raw | ConvertFrom-Json
            $compiled.parameters.tags.type | Should -Be 'object'
        }
    }
}

Describe 'FSLogix resource-type tag wiring' {
    It 'forwards Portal tags through the entry and storage orchestration modules' {
        $storage.resources.fslogix.properties.parameters.tags.value | Should -Be "[parameters('tags')]"
        $fslogix.resources.azureFiles.properties.parameters.tags.value | Should -Be "[parameters('tags')]"
        $files.resources.storageAccounts.properties.parameters.tags.value |
            Should -Be "[union(variables('parentResourceTags'), coalesce(tryGet(parameters('tags'), 'Microsoft.Storage/storageAccounts'), createObject()))]"
        $files.resources.storageAccounts.properties.template.resources.storageAccount.tags | Should -Be "[parameters('tags')]"
        $files.resources.storageAccounts.copy.count | Should -Be "[length(variables('accountConfigurations'))]"
    }

    It 'keeps account tags isolated from group and endpoint tags while retaining exact string values' {
        $actual = $vectors.storagePlain.value
        $actual.Workload | Should -Be 'FSLogix'
        $actual.Notes | Should -Be 'Quotes: " and path C:\Temp'
        $actual.Empty | Should -Be ''
        @($actual.PSObject.Properties).Count | Should -Be 3
        $actual.Scope | Should -BeNullOrEmpty
    }

    It 'preserves host-pool ownership and emits an empty object when no account tags are supplied' {
        $vectors.storageOwned.value.'cm-resource-parent' | Should -Be 'test-host-pool'
        $vectors.storageOwned.value.Workload | Should -Be 'FSLogix'
        @($vectors.storageEmpty.value.PSObject.Properties).Count | Should -Be 0
    }

    It 'selects the independent private-endpoint and NetApp tag bags' {
        $files.resources.privateEndpoints.properties.parameters.tags.value |
            Should -Be "[union(variables('parentResourceTags'), coalesce(tryGet(parameters('tags'), 'Microsoft.Network/privateEndpoints'), createObject()))]"
        foreach ($entry in @{
            tagsNetAppAccount = 'Microsoft.NetApp/netAppAccounts'
            tagsNetAppCapacityPool = 'Microsoft.NetApp/netAppAccounts/capacityPools'
            tagsNetAppVolume = 'Microsoft.NetApp/netAppAccounts/capacityPools/volumes'
        }.GetEnumerator()) {
            $fslogix.resources.azureNetAppFiles.properties.parameters.($entry.Key).value |
                Should -Match ([regex]::Escape("tryGet(parameters('tags'), '$($entry.Value)')"))
        }
    }

    It 'selects only the resource-group bag in FSLogix Profile Management' {
        $profileManagement.resources.rg.tags |
            Should -Be "[coalesce(tryGet(parameters('tags'), 'Microsoft.Resources/resourceGroups'), createObject())]"
        $profileManagement.resources.functionApp.properties.parameters.tags.value | Should -Be "[parameters('tags')]"
    }
}

Describe 'Automation tag normalization and flat-input compatibility' {
    It 'unwraps the Portal tag bag at the <Name> entry before passing flat tags to its module' -TestCases @(
        @{ Name = 'avdAlerts'; Module = 'automationAccountDeploy'; Variable = 'automationTags' }
        @{ Name = 'updateRouteTableWithM365Routes'; Module = 'automation'; Variable = 'automationTags' }
    ) {
        param($Name, $Module, $Variable)
        $automation[$Name].variables.automationTags |
            Should -Be "[coalesce(tryGet(parameters('tags'), 'Microsoft.Automation/automationAccounts'), parameters('tags'))]"
        $automation[$Name].resources.$Module.properties.parameters.tags.value | Should -Be "[variables('$Variable')]"
        if ($Name -eq 'avdAlerts') {
            $automation[$Name].resources.newResourceGroup.tags | Should -Be "[variables('automationTags')]"
        }
        foreach ($case in $vectors.automation.value) {
            $actual = $case.$Name
            if ($case.name -in @('Empty', 'EmptyBag')) {
                @($actual.PSObject.Properties).Count | Should -Be 0
            } else {
                $actual.Workload | Should -Be 'FSLogix'
                $actual.Notes | Should -Be 'Quotes: " and path C:\Temp'
                $actual.Empty | Should -Be ''
                @($actual.PSObject.Properties).Count | Should -Be 3
            }
        }
    }

    It 'leaves Storage Quota Manager unassociated while preserving shared Function App tag support' {
        $quota.resources.functionApp.properties.parameters.tags.value | Should -Be "[parameters('tags')]"
        $quota.resources.functionApp.properties.parameters.hostPoolResourceId.value | Should -Be ''
        $vectors.quotaOwned.value.'cm-resource-parent' | Should -Be 'test-host-pool'
        $vectors.quotaOwned.value.Workload | Should -Be 'FSLogix'
        $vectors.quotaUnowned.value.'cm-resource-parent' | Should -BeNullOrEmpty
        $vectors.quotaUnowned.value.Workload | Should -Be 'FSLogix'
    }
}
