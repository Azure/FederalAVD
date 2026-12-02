BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $directory = Join-Path $repoRoot 'deployments\imageManagement'
    $template = Get-Content (Join-Path $directory 'imageManagement.json') -Raw | ConvertFrom-Json -AsHashtable
    $form = Get-Content (Join-Path $directory 'uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
    function Get-SolutionSchema($Schema) {
        if ($Schema.'$ref') { return $template.definitions[$Schema.'$ref'.Replace('#/definitions/', '')] }
        return $Schema
    }
}

Describe 'Image Management flat networking compatibility' {
    It 'keeps all shipped parameter examples aligned with the renamed Storage input' {
        foreach ($file in Get-ChildItem (Join-Path $directory 'parameters') -Filter '*.imageManagement.parameters.json') {
            $example = Get-Content $file.FullName -Raw | ConvertFrom-Json -AsHashtable
            $example.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
            $example.parameters.ContainsKey('storagePublicNetworkAccess') | Should -BeTrue
            foreach ($name in $example.parameters.Keys) {
                $template.parameters.ContainsKey($name) | Should -BeTrue -Because $file.Name
            }
        }
    }

    It 'uses the Storage-specific public-access parameter without an alias and preserves types and CLI defaults' {
        $template.parameters.Count | Should -Be 20
        $topology = Get-SolutionSchema $template.parameters.storageNetworkAccess
        $topology.type | Should -Be 'string'
        @($topology.allowedValues | Sort-Object) | Should -Be @('PrivateEndpoint', 'PublicEndpoint', 'ServiceEndpoint')
        $template.parameters.storageNetworkAccess.defaultValue | Should -Be 'PublicEndpoint'
        $template.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
        $form.view.outputs.parameters.ContainsKey('paasPublicNetworkAccess') | Should -BeFalse
        $mode = Get-SolutionSchema $template.parameters.storagePublicNetworkAccess
        @($mode.allowedValues | Sort-Object) | Should -Be @('Auto', 'Disabled', 'Enabled', 'EnabledWithRestrictions')
        $template.parameters.storagePublicNetworkAccess.defaultValue | Should -Be 'Auto'
        foreach ($name in @('storagePermittedIPs', 'storageServiceEndpointSubnetResourceIds')) {
            $schema = Get-SolutionSchema $template.parameters[$name]
            $schema.type | Should -Be 'array'
            $schema.items.type | Should -Be 'string'
            $template.parameters[$name].defaultValue.Count | Should -Be 0
        }
        foreach ($name in $form.view.outputs.parameters.Keys) {
            $template.parameters.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in @('paasNetworking', 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds', 'storagePrivateEndpoint')) {
            $form.view.outputs.parameters.ContainsKey($name) | Should -BeFalse
        }
    }
}
