BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $formPath = Join-Path $repoRoot 'deployments\imageManagement\uiFormDefinition.json'
    $bicepPath = Join-Path $repoRoot 'deployments\imageManagement\imageManagement.bicep'
    $armPath = Join-Path $repoRoot 'deployments\imageManagement\imageManagement.json'
    $locationsPath = Join-Path $repoRoot 'deployments\shared\data\locations.json'
}

Describe 'Image Management Portal deployment patterns' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json -AsHashtable
        $parameters = $form.view.outputs.parameters
        $pattern = (($form.view.properties.steps | Where-Object name -eq 'basics').elements |
            Where-Object name -eq 'deploymentPattern')
        $arm = Get-Content -LiteralPath $armPath -Raw | ConvertFrom-Json -AsHashtable
    }

    It 'keeps custom image builds as the default without changing ARM defaults or parameter names' {
        $pattern.defaultValue | Should -Be 'Custom image builds'
        $pattern.defaultValue | Should -BeIn $pattern.constraints.allowedValues.label
        ($pattern.constraints.allowedValues.value -join ',') | Should -Be 'ImageBuild,Artifacts,GalleryOnly,Custom'
        $parameters.Count | Should -Be 18
        foreach ($name in $parameters.Keys) {
            $arm.parameters.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in @('deployArtifactsStorageAccount', 'deployBuildLogsStorageAccount', 'deployImageBuildResourceGroup')) {
            $arm.parameters[$name].defaultValue | Should -BeTrue
        }
    }

    It 'ignores stale Custom component choices for the <Pattern> preset' -TestCases @(
        @{ Pattern = 'ImageBuild'; Artifacts = $true; Logs = $true; Build = $true }
        @{ Pattern = 'Artifacts'; Artifacts = $true; Logs = $false; Build = $false }
        @{ Pattern = 'GalleryOnly'; Artifacts = $false; Logs = $false; Build = $false }
    ) {
        param($Pattern, $Artifacts, $Logs, $Build)
        foreach ($stale in @($null, $false, $true)) {
            $steps = @{
                basics = @{ deploymentPattern = $Pattern }
                storageAccounts = @{ deployArtifactsStorageAccount = $stale; deployBuildLogsStorageAccount = $stale }
                imageBuildRg = @{ deployImageBuildResourceGroup = $stale }
            }
            foreach ($expected in @(
                @{ Name = 'deployArtifactsStorageAccount'; Value = $Artifacts }
                @{ Name = 'deployBuildLogsStorageAccount'; Value = $Logs }
                @{ Name = 'deployImageBuildResourceGroup'; Value = $Build }
            )) {
                $actual = Invoke-CuiExpression $parameters[$expected.Name] $steps
                $actual | Should -BeOfType ([bool])
                $actual | Should -Be $expected.Value
            }
            foreach ($step in $form.view.properties.steps) {
                foreach ($control in $step.elements | Where-Object name -in 'deployArtifactsStorageAccount', 'deployBuildLogsStorageAccount', 'deployImageBuildResourceGroup') {
                    Invoke-CuiExpression $control.visible $steps | Should -BeFalse
                }
            }
        }
    }

    It 'selects Custom components independently and treats uninitialized optional checkboxes as unchecked' {
        $steps = @{ basics = @{ deploymentPattern = 'Custom' } }
        foreach ($name in @('deployArtifactsStorageAccount', 'deployBuildLogsStorageAccount', 'deployImageBuildResourceGroup')) {
            Invoke-CuiExpression $parameters[$name] $steps | Should -BeFalse
        }
        foreach ($artifacts in @($false, $true)) {
            foreach ($logs in @($false, $true)) {
                foreach ($build in @($false, $true)) {
                    $steps.storageAccounts = @{ deployArtifactsStorageAccount = $artifacts; deployBuildLogsStorageAccount = $logs }
                    $steps.imageBuildRg = @{ deployImageBuildResourceGroup = $build }
                    Invoke-CuiExpression $parameters.deployArtifactsStorageAccount $steps | Should -Be $artifacts
                    Invoke-CuiExpression $parameters.deployBuildLogsStorageAccount $steps | Should -Be $logs
                    Invoke-CuiExpression $parameters.deployImageBuildResourceGroup $steps | Should -Be $build
                }
            }
        }
    }

    It 'uses display labels for both encryption defaults' {
        $encryption = $form.view.properties.steps | Where-Object name -eq 'encryption'
        foreach ($section in $encryption.elements | Where-Object name -in 'storage', 'gallery') {
            $control = $section.elements | Where-Object name -eq 'keyManagement'
            $control.defaultValue | Should -Be 'Platform-Managed Keys'
            $control.defaultValue | Should -BeIn $control.constraints.allowedValues.label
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
