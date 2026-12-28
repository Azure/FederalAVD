BeforeAll {
    . (Join-Path $PSScriptRoot 'ImageBuild.ProfileTestHelpers.ps1')
    $root = Split-Path -Parent $PSScriptRoot
    $optimizerPath = Join-Path $root 'deployments\imageBuild\scripts\Optimize-AVDImage.ps1'
    $form = Get-Content (Join-Path $root 'deployments\imageBuild\uiFormDefinition.json') -Raw | ConvertFrom-Json -Depth 100
    $template = Get-Content (Join-Path $root 'deployments\imageBuild\imageBuild.json') -Raw | ConvertFrom-Json -Depth 100
    $inkBaseline = 'policy|HKLM:\SOFTWARE\Policies\Microsoft\WindowsInkWorkspace|AllowWindowsInkWorkspace|0|'
}

Describe 'Image Build optimizer profile selection' {
    It 'preserves the pre-change Full operation snapshot' {
        $connected = Get-OptimizerProfileOperations -Path $optimizerPath -Profile 'NonPersistent'
        $restricted = Get-OptimizerProfileOperations -Path $optimizerPath -Profile 'NonPersistent' -AirGapped $true
        # Baseline: main commit 4b34ff9a489771627c79508b307c5b9ddd7a9e8c, NonPersistent-Full.
        $connected.Count | Should -Be 309
        Get-OptimizerOperationsHash ($connected + @($inkBaseline)) | Should -Be 'B01B1B2E41DEF6278B67E70E83CAD0826D1A3BC48D397EFCAFCDC9602F35AEE8'
        $restricted.Count | Should -Be 324
        Get-OptimizerOperationsHash ($restricted + @($inkBaseline)) | Should -Be 'C8C7F4162419CBDD6ED0B52D6E411C1AD9728F650019686F1DAA238E8D378355'
    }

    It 'leaves Windows Ink policy unchanged for all profiles' {
        foreach ($profile in @('NonPersistent', 'Persistent', 'None')) {
            foreach ($air in @($true, $false)) {
                $operations = Get-OptimizerProfileOperations -Path $optimizerPath -Profile $profile -AirGapped $air
                $ink = @($operations | Where-Object { $_ -match '\|AllowWindowsInkWorkspace\|' })
                $ink.Count | Should -Be 0
            }
        }
    }

    It 'leaves update-specific tasks and policies untouched for Persistent without air-gapped settings' {
        $operations = Get-OptimizerProfileOperations -Path $optimizerPath -Profile 'Persistent'
        $operations | Should -Not -Contain 'task|\Microsoft\Windows\WindowsUpdate\Scheduled Start'
        $operations | Should -Contain 'policy|HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization|DODownloadMode|99|'
        $operations | Should -Contain 'policy|HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore|DisableOSUpgrade|1|'
        @($operations | Where-Object { $_ -match '\|(NoAutoUpdate|AutoDownload)\|' }).Count | Should -Be 0
    }

    It 'sets the power plan only for full profiles even in restricted networks' {
        foreach ($profile in @('NonPersistent', 'Persistent', 'None')) {
            foreach ($air in @($true, $false)) {
                $operations = Get-OptimizerProfileOperations -Path $optimizerPath -Profile $profile -AirGapped $air
                @($operations | Where-Object { $_ -eq 'power|HighPerformance' }).Count |
                    Should -Be ([int]($profile -ne 'None'))
            }
        }
    }

    It 'keeps restricted-network settings independent of the selected profile' {
        foreach ($profile in @('NonPersistent', 'Persistent', 'None')) {
            $operations = Get-OptimizerProfileOperations -Path $optimizerPath -Profile $profile -AirGapped $true
            @($operations | Where-Object { $_ -match '\|DODownloadMode\|99\|' }).Count | Should -BeGreaterOrEqual 1
            @($operations | Where-Object { $_ -match 'Windows Error Reporting\|Disabled\|1\|' }).Count | Should -Be 1
            $operations | Should -Contain 'service|DiagTrack'
        }
    }

    It 'offers the canonical value in the form while accepting the legacy alias in ARM' {
        $elements = (($form.view.properties.steps | Where-Object name -eq 'imageCustomizations').elements |
            Where-Object name -eq 'vdiOptimizations').elements
        $values = ($elements | Where-Object name -eq 'vdiOptimizationProfile').constraints.allowedValues.value
        $values | Should -Contain 'NonPersistent'
        $values | Should -Not -Contain 'NonPersistent-Full'
        $values | Should -Not -Contain 'NonPersistent-UpdatesOnly'
        $template.parameters.vdiOptimizationProfile.allowedValues | Should -Contain 'NonPersistent'
        $template.parameters.vdiOptimizationProfile.allowedValues | Should -Contain 'NonPersistent-Full'
        $template.parameters.vdiOptimizationProfile.allowedValues | Should -Not -Contain 'NonPersistent-UpdatesOnly'
        $parameters = $template.resources.customizeImage.properties.template.resources.optimizeImage.properties.parameters
        $parameters | Should -Match "if\(equals\(parameters\('vdiOptimizationProfile'\), 'NonPersistent-Full'\), 'NonPersistent', parameters\('vdiOptimizationProfile'\)\)"
        $source = Get-Content (Join-Path $root 'deployments\imageBuild\modules\customizeImage.bicep') -Raw
        $source | Should -Match "value: vdiOptimizationProfile == 'NonPersistent-Full' \? 'NonPersistent' : vdiOptimizationProfile"
        $optimizer = Get-Content $optimizerPath -Raw
        $optimizer | Should -Not -Match 'NonPersistent-Full'
        $optimizer | Should -Not -Match 'NonPersistent-UpdatesOnly'
        $optimizer | Should -Match "\[ValidateSet\('None', 'NonPersistent', 'Persistent'\)\]"
    }
}
