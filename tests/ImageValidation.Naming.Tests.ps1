BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $source = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\imageValidation\main.bicep') -Raw
    $fixture = Join-Path $TestDrive 'deployments\add-ons\imageValidation\naming.bicep'
    New-Item -ItemType Directory -Path (Split-Path -Parent $fixture) -Force | Out-Null
    foreach ($relative in @(
        'deployments\shared\data\resourceAbbreviations.json'
        'deployments\shared\data\locations.json'
        'deployments\shared\modules\orchestration\naming\naming.bicep'
        'deployments\shared\modules\orchestration\naming\internal.bicep'
        'deployments\shared\modules\orchestration\networking\scenarios.bicep'
        'deployments\shared\modules\orchestration\networking\functions.bicep'
    )) {
        $destination = Join-Path $TestDrive $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot $relative) -Destination $destination
    }

    function Invoke-ImageValidationNaming([hashtable]$Overrides = @{}, [string]$Cloud = 'AzureCloud') {
        $local = ($source -split '(?m)^var resolvedNetworking = ')[0]
        $local = $local.Replace("targetScope = 'subscription'", "targetScope = 'local'")
        $local = [regex]::Replace($local, "(?m)^import .*artifactCustomizationType.*\r?\n", '')
        $local = [regex]::Replace($local, "(?m)^import .*resolveNetworkAccess.*\r?\n", '')
        $local = $local.Replace(', resolveFunctionAppNetworking, resolvePaasNetworking, requirePrivateEndpointSubnet', '')
        $local = $local.Replace('param virtualMachineCustomizations artifactCustomizationType[]', 'param virtualMachineCustomizations array')
        $local = [regex]::Replace($local, '(?m)^param (\w+) string\r?$', 'param $1 string = ''test''')
        $local = $local.Replace('deployment().location', "'eastus'")
        $local = $local.Replace('subscription().subscriptionId', "'11111111-1111-1111-1111-111111111111'")
        $local = $local.Replace('environment().name', "'$Cloud'")
        $values = @{
            resourceGroupName = 'rg-image-validation'; virtualMachineName = 'vm-imgv'
            privateIPAddress = '10.0.0.4'
        }
        foreach ($name in $Overrides.Keys) { $values[$name] = $Overrides[$name] }
        foreach ($name in $values.Keys) {
            $value = if ($values[$name] -is [string]) {
                "'$($values[$name].Replace("'", "''"))'"
            } else {
                "json('$(($values[$name] | ConvertTo-Json -Depth 20 -Compress).Replace("'", "''"))')"
            }
            if ($name -eq 'namingConvention') {
                $local = [regex]::Replace($local, '(?ms)^param namingConvention namingConventionConfig = \{.*?^\}', "param namingConvention namingConventionConfig = $value")
            } else {
                $local = [regex]::Replace($local, "(?m)^param $name \w+[^\r\n]*", "param $name $(if ($values[$name] -is [string]) { 'string' } else { 'object' }) = $value")
            }
        }
        $local = [regex]::Replace($local, '(?m)^param ', "#disable-next-line no-unused-params`nparam ")
        [IO.File]::WriteAllText($fixture, $local + @"

output encodedResults string = base64(string({
  names: resolvedNames
  identifier: applicationIdentifier
  endpointPattern: privateEndpointNaming.endpoint
  endpointNicPattern: privateEndpointNaming.nic
}))
"@)
        Invoke-TestNamingVectors -TemplateFile $fixture
    }
}

Describe 'Image Validation shared infrastructure naming' {
    It 'reports the reused vault name instead of generating or applying a new-vault name' {
        $names = (Invoke-ImageValidationNaming @{
            encryptionKeyVaultResourceId = ' /subscriptions/security/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/central-enc '
            keyVaultName = 'ignored-new-name'
        }).names.value
        $names.keyVaultName | Should -Be 'central-enc'
    }

    It 'generates valid names using the owning scope in <Cloud>' -ForEach @(
        @{ Cloud = 'AzureCloud'; Region = 'eastus' }
        @{ Cloud = 'AzureUSGovernment'; Region = 'usgovvirginia' }
        @{ Cloud = 'USSec'; Region = 'usseceast' }
        @{ Cloud = 'USNat'; Region = 'usnatnorth' }
    ) {
        $result = Invoke-ImageValidationNaming @{ location = $Region } $Cloud
        $names = $result.names.value
        $result.identifier.value | Should -Be 'rg-image-validation-imgv'
        $names.functionAppName | Should -Match '^fa-avd-'
        $names.functionAppName.Length | Should -BeLessOrEqual 60
        $names.storageAccountName | Should -Match '^[a-z0-9]{3,24}$'
        $names.keyVaultName | Should -Match '^kv-avd-imgv-'
        $names.keyVaultName.Length | Should -BeLessOrEqual 24
        $names.appServicePlanName | Should -Match '^asp-avd-imgv-'
        $names.templateSpecName | Should -Match '^ts-avd-rg-image-validation-imgv-'
        $names.storageEncryptionIdentityName | Should -Match 'rg-image-validation-imgv-storage-cmk'
        $names.diskName | Should -Be 'vm-imgv-osdisk'
        $names.networkInterfaceName | Should -Be 'vm-imgv-nic'
        $suffix = ($names.functionAppName -split '-')[-2..-1] -join ''
        $names.storageAccountName.EndsWith($suffix) | Should -BeTrue
    }

    It 'preserves all caller-supplied names and uses the existing plan name when selected' {
        $overrides = @{
            functionAppName = 'fa-existing'; storageAccountName = 'stexisting'
            applicationInsightsName = 'appi-existing'; userAssignedIdentityName = 'id-existing'
            keyVaultName = 'kv-existing'; templateSpecName = 'ts-existing'
            diskName = 'disk-existing'; networkInterfaceName = 'nic-existing'
            appServicePlanName = 'ignored'; appServicePlanResourceId = '/subscriptions/test/resourceGroups/plans/providers/Microsoft.Web/serverfarms/asp-existing'
        }
        $result = Invoke-ImageValidationNaming $overrides
        $names = $result.names.value
        foreach ($name in @('functionAppName', 'storageAccountName', 'applicationInsightsName', 'keyVaultName', 'templateSpecName', 'diskName', 'networkInterfaceName')) {
            $names.$name | Should -Be $overrides[$name]
        }
        $names.storageEncryptionIdentityName | Should -Be 'id-existing'
        $names.appServicePlanName | Should -Be 'asp-existing'
        $result.endpointPattern.value | Should -Be 'pe-RESOURCE-SUBRESOURCE'
        $result.endpointNicPattern.value | Should -Be 'nic-pe-RESOURCE-SUBRESOURCE'
        $names = (Invoke-ImageValidationNaming @{ appServicePlanName = 'asp-explicit' }).names.value
        $names.appServicePlanName | Should -Be 'asp-explicit'
    }

    It 'honors partial abbreviation overrides and custom shared convention components' {
        $result = Invoke-ImageValidationNaming @{
            identifier = 'test'
            namingResourceTypeCodes = @{ functionApps = 'func'; keyVaults = 'vault'; privateEndpoints = 'pep' }
            namingConvention = @{ components = @('resourceType', 'purpose', 'location'); delimiter = '-' }
        }
        $names = $result.names.value
        $names.functionAppName | Should -Match '^func-test-imgv-'
        $names.keyVaultName | Should -Match '^vault-imgv-'
        $names.templateSpecName | Should -Match '^ts-test-imgv-'
        $result.endpointPattern.value | Should -Be 'pep-RESOURCE-SUBRESOURCE-VNETID'
        $result.endpointNicPattern.value | Should -Be 'nic-pep-RESOURCE-SUBRESOURCE-VNETID'
    }

    It 'compacts runtime Storage without truncating the VM identity and remains stable across repeat deployments' {
        $overrides = @{ identifier = 'validation-team'; virtualMachineName = 'scanner001' }
        $first = (Invoke-ImageValidationNaming $overrides).names.value
        $second = (Invoke-ImageValidationNaming $overrides).names.value
        $first | ConvertTo-Json -Compress | Should -Be ($second | ConvertTo-Json -Compress)
        $first.storageAccountName.Length | Should -BeLessOrEqual 24
        $first.diskName | Should -Be 'scanner001-osdisk'
        $first.networkInterfaceName | Should -Be 'scanner001-nic'
        $other = (Invoke-ImageValidationNaming ($overrides + @{ resourceGroupName = 'rg-other' })).names.value
        $first.storageAccountName | Should -Not -Be $other.storageAccountName
        $first.keyVaultName | Should -Not -Be $other.keyVaultName
    }
}
