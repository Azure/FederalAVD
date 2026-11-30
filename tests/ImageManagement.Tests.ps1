BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $formPath = Join-Path $repoRoot 'deployments\imageManagement\uiFormDefinition.json'
    $bicepPath = Join-Path $repoRoot 'deployments\imageManagement\imageManagement.bicep'
    $armPath = Join-Path $repoRoot 'deployments\imageManagement\imageManagement.json'
    $locationsPath = Join-Path $repoRoot 'deployments\shared\data\locations.json'
}

Describe 'Image Management main-style Portal resource selection' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json -AsHashtable
        $parameters = $form.view.outputs.parameters
        $basics = $form.view.properties.steps | Where-Object name -eq 'basics'
        $storage = $form.view.properties.steps | Where-Object name -eq 'storageAccounts'
        $build = $form.view.properties.steps | Where-Object name -eq 'imageBuildRg'
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json -AsHashtable
    }

    It 'restores main steps and independent component defaults without changing ARM parameters' {
        ($form.view.properties.steps.name -join ',') | Should -Be 'basics,storageAccounts,encryption,imageBuildRg,tagsAndNaming'
        ($basics.elements.name -join ',') | Should -Be 'infoBox,subscriptionsApi,scope'
        ($storage.elements.name -join ',') | Should -Be 'infoBox,deployArtifactsStorageAccount,deployBuildLogsStorageAccount,paasConnectivity,serviceEndpointVirtualNetworksApi'
        $parameters.Count | Should -Be 18
        foreach ($name in $parameters.Keys) {
            $arm.parameters.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in @('deployArtifactsStorageAccount', 'deployBuildLogsStorageAccount', 'deployImageBuildResourceGroup')) {
            $arm.parameters[$name].defaultValue | Should -BeTrue
            $control = @($storage.elements + $build.elements) | Where-Object name -eq $name
            $control.type | Should -Be 'Microsoft.Common.CheckBox'
            $control.defaultValue | Should -BeTrue
            $control.ContainsKey('visible') | Should -BeFalse
        }
    }

    It 'groups public access sources without a separate subnet section and hides inactive inventory controls' {
        $settings = $storage.elements | Where-Object name -eq paasConnectivity
        $settings.label | Should -Be 'Storage Network Access'
        @($storage.elements | Where-Object type -eq Microsoft.Common.Section).Count | Should -Be 1
        $settings.elements[0].name | Should -Be 'scenario'
        @($settings.elements | Where-Object type -eq Microsoft.Common.Section).Count | Should -Be 0
        $names = @($settings.elements.name)
        $names | Should -Contain 'storagePermittedIPs'
        $names | Should -Contain 'serviceEndpointSubnets'
        [array]::IndexOf($names, 'serviceEndpointSubnets') | Should -BeGreaterThan ([array]::IndexOf($names, 'storagePermittedIPs'))
        $storage.elements.name | Should -Not -Contain 'serviceEndpointSection'
        foreach ($scenario in @('Private', 'Restricted', 'Public', 'Custom')) {
            foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                $state = @{
                    basics = @{ scope = @{ location = @{ name = 'eastus' } } }
                    storageAccounts = @{
                        deployArtifactsStorageAccount = $true
                        deployBuildLogsStorageAccount = $true
                        paasConnectivity = @{ scenario = $scenario; paasPublicNetworkAccess = $mode }
                        serviceEndpointVirtualNetworksApi = @{
                            transformed = @{ loaded = $true; subnets = @(); vnets = @(); nextLink = 'next-page' }
                        }
                    }
                }
                $restricted = $scenario -eq 'Restricted' -or ($scenario -eq 'Custom' -and $mode -eq 'EnabledWithRestrictions')
                foreach ($name in @('storagePermittedIPs', 'serviceEndpointSubnets', 'inventoryPageWarning', 'noEligibleSubnetsInfo', 'emptyAllowlistWarning')) {
                    $control = $settings.elements | Where-Object name -eq $name
                    (Invoke-CuiExpression $control.visible $state) | Should -Be $restricted
                }
                $state.storageAccounts.serviceEndpointVirtualNetworksApi.transformed.loaded = $false
                $status = $settings.elements | Where-Object name -eq inventoryStatus
                (Invoke-CuiExpression $status.visible $state) | Should -Be $restricted
            }
        }
    }

    It 'preserves private placement and DNS visibility and outputs after consolidating sections' {
        $network = $storage.elements | Where-Object name -eq paasConnectivity
        foreach ($scenario in @('Private', 'Restricted', 'Public', 'Custom')) {
            foreach ($private in @($false, $true)) {
                foreach ($dns in @($false, $true)) {
                    $state = @{
                        basics = @{ scope = @{ subscription = @{ id = '/subscriptions/test' } } }
                        storageAccounts = @{
                            deployArtifactsStorageAccount = $true
                            deployBuildLogsStorageAccount = $false
                            paasConnectivity = @{
                                scenario = $scenario
                                storagePrivateEndpoint = $private
                                enablePrivateDNSIntegration = $dns
                                virtualNetwork = @{ id = '/vnets/private' }
                                privateEndpointSubnet = '/vnets/private/subnets/endpoint'
                                privateDNSZonesSubscription = @{ id = '/subscriptions/dns' }
                                blobPrivateDnsZone = '/zones/blob'
                            }
                        }
                    }
                    $effectivePrivate = $scenario -eq 'Private' -or ($scenario -eq 'Custom' -and $private)
                    foreach ($name in @('virtualNetwork', 'privateEndpointSubnet', 'enablePrivateDNSIntegration')) {
                        $control = $network.elements | Where-Object name -eq $name
                        (Invoke-CuiExpression $control.visible $state) | Should -Be $effectivePrivate
                    }
                    foreach ($name in @('privateDNSZonesSubscription', 'blobPrivateDnsZone')) {
                        $control = $network.elements | Where-Object name -eq $name
                        (Invoke-CuiExpression $control.visible $state) | Should -Be ($effectivePrivate -and $dns)
                    }
                    foreach ($name in @('virtualNetworksApi', 'subnetsApi', 'privateDNSZonesApi')) {
                        $control = $network.elements | Where-Object name -eq $name
                        $expected = $effectivePrivate -and ($name -ne 'privateDNSZonesApi' -or $dns)
                        (Invoke-CuiExpression $control.condition $state) | Should -Be $expected
                    }
                    (Invoke-CuiExpression $parameters.privateEndpointSubnetResourceId $state) |
                        Should -Be $(if ($effectivePrivate) { '/vnets/private/subnets/endpoint' } else { '' })
                    (Invoke-CuiExpression $parameters.azureBlobPrivateDnsZoneResourceId $state) |
                        Should -Be $(if ($effectivePrivate -and $dns) { '/zones/blob' } else { '' })
                    $state.storageAccounts.deployArtifactsStorageAccount = $false
                    foreach ($name in @('virtualNetwork', 'privateEndpointSubnet', 'enablePrivateDNSIntegration', 'privateDNSZonesSubscription', 'blobPrivateDnsZone')) {
                        $control = $network.elements | Where-Object name -eq $name
                        (Invoke-CuiExpression $control.visible $state) | Should -BeFalse
                    }
                }
            }
        }
    }

    It 'selects all three components independently without a form-only deployment pattern' {
        foreach ($artifacts in @($false, $true)) {
            foreach ($logs in @($false, $true)) {
                foreach ($buildRg in @($false, $true)) {
                    $steps = @{
                        storageAccounts = @{ deployArtifactsStorageAccount = $artifacts; deployBuildLogsStorageAccount = $logs }
                        imageBuildRg = @{ deployImageBuildResourceGroup = $buildRg }
                    }
                    foreach ($expected in @(
                        @{ Name = 'deployArtifactsStorageAccount'; Value = $artifacts }
                        @{ Name = 'deployBuildLogsStorageAccount'; Value = $logs }
                        @{ Name = 'deployImageBuildResourceGroup'; Value = $buildRg }
                    )) {
                        $actual = Invoke-CuiExpression $parameters[$expected.Name] $steps
                        $actual | Should -BeOfType ([bool])
                        $actual | Should -Be $expected.Value
                    }
                    $settings = $storage.elements | Where-Object name -eq paasConnectivity
                    (Invoke-CuiExpression $settings.visible $steps) | Should -Be ($artifacts -or $logs)
                }
            }
        }
    }

}

Describe 'Image Management storage account prefix' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $arm = Get-Content -LiteralPath $armPath -Raw
        $tagsStep = $form.view.properties.steps | Where-Object { $_.name -eq 'tagsAndNaming' }
        $namingSection = $tagsStep.elements | Where-Object { $_.name -eq 'naming' }
        $prefix = $namingSection.elements | Where-Object { $_.name -eq 'imageManagementStoragePrefix' }
        $locationError = $namingSection.elements | Where-Object { $_.name -eq 'imageManagementStorageLocationError' }
    }

    It 'accepts one optional shared lowercase alphanumeric prefix up to 5 characters' {
        $prefix.constraints.required | Should -Be $false
        $prefix.constraints.regex | Should -Be '^[a-z0-9]{0,5}$'
        $prefix.visible | Should -Match "deployArtifactsStorageAccount"
        $prefix.visible | Should -Match "deployBuildLogsStorageAccount"
        '' | Should -Match $prefix.constraints.regex
        'cont1' | Should -Match $prefix.constraints.regex
        'cont12' | Should -Not -Match $prefix.constraints.regex
        'contoso-avd' | Should -Not -Match $prefix.constraints.regex
        ([regex]::IsMatch('CONTOSO', $prefix.constraints.regex)) | Should -Be $false
        ('cont1' + 'imgassets' + 'abcdef' + 'use2').Length | Should -Be 24
        $locationError.visible | Should -Match 'imageManagementStoragePrefix'
        $locationError.visible | Should -Match 'locationAbbreviationOverride'
        $locationError.visible | Should -Match 'deployArtifactsStorageAccount'
        $locationError.visible | Should -Match 'deployBuildLogsStorageAccount'
        $locationError.options.text | Should -Match 'no more than 4 characters'
    }

    It 'fits every built-in location abbreviation within the custom naming budget' {
        $locations = Get-Content -LiteralPath $locationsPath -Raw | ConvertFrom-Json
        $abbreviationLengths = foreach ($cloud in $locations.PSObject.Properties) {
            foreach ($location in $cloud.Value.PSObject.Properties) {
                ([string]$location.Value.abbreviation).Length
            }
        }

        (($abbreviationLengths | Measure-Object -Maximum).Maximum -le 4) | Should -Be $true
    }

    It 'maps the form value into the naming convention object' {
        $form.view.outputs.parameters.namingConvention | Should -Match 'imageManagementStoragePrefix'
        $form.view.outputs.parameters.namingConvention | Should -Match "steps\('tagsAndNaming'\)\.naming\.imageManagementStoragePrefix"
    }

    It 'uses purpose-adjacent uniqueness for default and custom-prefix names' {
        $functions = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\shared\modules\orchestration\naming\internal.bicep') -Raw
        $policy = Get-TestNamingPolicy
        $bicep | Should -Match 'var naming = imageManagementNames\(namingConvention,'
        $bicep | Should -Match 'var artifactsStorageAccountName = naming.artifactsStorageAccountName'
        $bicep | Should -Match 'var logsStorageName = naming.logsStorageAccountName'
        $functions | Should -Match "validateImageStoragePrefix\(string\(convention\.\?imageManagementStoragePrefix"
        $functions | Should -Match "imageStorageName\(convention, 'artifacts', abbreviation, union\(context, \{ resourceGroupName: groupName \}\), prefix\)"
        $functions | Should -Match "imageStorageName\(convention, 'logs', abbreviation, union\(context, \{ resourceGroupName: groupName \}\), prefix\)"
        $functions | Should -Match "fail\('namingConvention.imageManagementStoragePrefix"
        $functions | Should -Match 'length\(prefix\) > namingPolicy.limits.imageManagementStoragePrefix'
        $functions | Should -Match 'length\(region\) > namingPolicy.limits.imageManagementStorageLocation'
        $functions | Should -Match 'imageStorageNameResolved\(resolveConvention\(convention\), kind, abbreviation, scopeUnique\(validateNamingContext\(context'
        $policy.limits.imageManagementStoragePrefix | Should -Be 5
        $policy.limits.imageManagementStorageLocation | Should -Be 4
        $policy.limits.uniqueSuffix | Should -Be 6
        $policy.patterns.imageStorageFirst | Should -Be '{storageAccounts}{purpose}{unique}{location}'
        $policy.patterns.imageStorageLast | Should -Be '{purpose}{unique}{location}{storageAccounts}'
        $policy.patterns.imageStorageCustomPrefix | Should -Be '{prefix}{purpose}{unique}{location}'
        $arm | Should -Match 'imageManagementStoragePrefix'
        $arm | Should -Match 'imgassets'
        $arm | Should -Match 'imglogs'
    }
}
