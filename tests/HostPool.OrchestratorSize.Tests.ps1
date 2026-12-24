BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $orchestratorCases = @(
        @{
            Name = 'standard host-pool orchestrator'
            TemplatePath = Join-Path $repoRoot 'deployments\hostpools\hostpool.json'
            FormPath = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'
        }
        @{
            Name = 'dedicated host-pool PoC orchestrator'
            TemplatePath = Join-Path $repoRoot 'deployments\hostpoolPoc\hostpoolPoc.json'
            FormPath = Join-Path $repoRoot 'deployments\hostpoolPoc\uiFormDefinition.json'
        }
        @{
            Name = 'automated host-pool orchestrator'
            TemplatePath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json'
            FormPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
        }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module Az.Resources -ErrorAction Stop
    $publisherPath = Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'
    $parseErrors = $null
    $publisherAst = [System.Management.Automation.Language.Parser]::ParseFile($publisherPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        throw "New-TemplateSpecs.ps1 has $($parseErrors.Count) PowerShell parse error(s)."
    }
    foreach ($function in $publisherAst.FindAll(
        { param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true
    )) {
        Invoke-Expression $function.Extent.Text
    }
    $orchestratorCases = @(
        @{
            Name = 'standard host-pool orchestrator'
            TemplatePath = Join-Path $repoRoot 'deployments\hostpools\hostpool.json'
            FormPath = Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json'
        }
        @{
            Name = 'dedicated host-pool PoC orchestrator'
            TemplatePath = Join-Path $repoRoot 'deployments\hostpoolPoc\hostpoolPoc.json'
            FormPath = Join-Path $repoRoot 'deployments\hostpoolPoc\uiFormDefinition.json'
        }
        @{
            Name = 'automated host-pool orchestrator'
            TemplatePath = Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json'
            FormPath = Join-Path $repoRoot 'deployments\automatedHostPools\uiFormDefinition.json'
        }
    )
    function Get-DeploymentDepth {
        param(
            [Parameter(Mandatory = $false)]
            $Node,

            [int]
            $Depth = 0
        )

        if ($null -eq $Node) {
            return $Depth
        }

        $maximum = $Depth
        if ($Node -is [System.Collections.IEnumerable] -and
            $Node -isnot [string] -and
            $Node -isnot [pscustomobject]) {
            foreach ($item in $Node) {
                $maximum = [Math]::Max($maximum, (Get-DeploymentDepth -Node $item -Depth $Depth))
            }
            return $maximum
        }

        if ($Node -is [pscustomobject]) {
            $nextDepth = if ($Node.PSObject.Properties['type'] -and
                $Node.type -eq 'Microsoft.Resources/deployments') {
                $Depth + 1
            }
            else {
                $Depth
            }

            $maximum = [Math]::Max($maximum, $nextDepth)
            foreach ($property in $Node.PSObject.Properties) {
                $maximum = [Math]::Max(
                    $maximum,
                    (Get-DeploymentDepth -Node $property.Value -Depth $nextDepth)
                )
            }
        }

        return $maximum
    }
}

Describe 'Published host-pool orchestrator payload sizes' {
    It 'keeps the <Name> and form within the native SDK publication budget' -ForEach $orchestratorCases {
        $orchestratorCase = $_
        $package = New-DeduplicatedTemplateSpecPackage -TemplateFile $orchestratorCase.TemplatePath -FormFile $orchestratorCase.FormPath -Location 'usgovvirginia'
        $payloadSize = $package.PayloadBytes

        ($payloadSize + 16384) | Should -BeLessThan 2000000
        if ($orchestratorCase.Name -eq 'standard host-pool orchestrator') {
            $payloadSize | Should -BeLessThan 1820000
        }
    }

    It 'publishes complete requests with a preflighted fallback using the cloud-aware REST API' {
        $publisherPath = Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'
        $publisher = Get-Content -LiteralPath $publisherPath -Raw

        $publisher | Should -Match 'Publish-TemplateSpec -ResourceId'
        $publisher | Should -Match '-VersionPayload \$publication\.Payload'
        $publisher | Should -Match '-DeduplicatedRetryPayload \$publication\.DeduplicatedRetryPayload'
        $publisher | Should -Match 'Invoke-AzRestMethod -Path'
        $publisher | Should -Not -Match 'ConvertTo-MinifiedJson'
        $publisher | Should -Not -Match 'SerializationSettings\.Formatting\s*='
    }

    It 'keeps the <Name> within the ARM nested deployment limit' -ForEach @($orchestratorCases | Where-Object { $_.Name -match 'host-pool' }) {
        $orchestratorCase = $_
        $template = Get-Content -LiteralPath $orchestratorCase.TemplatePath -Raw | ConvertFrom-Json

        (Get-DeploymentDepth -Node $template) | Should -BeLessThan 6
    }
}

Describe 'Template Spec publication size messages' {
    BeforeAll {
        $preflight = $publisherAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.ForEachStatementAst] -and
            $node.Body.Extent.Text.Contains('$budgetedBytes = $publication.PayloadBytes + 16384')
        }, $true)
        $body = $preflight.Body.Extent.Text
        $start = $body.IndexOf('$budgetedBytes =')
        $end = $body.IndexOf('$templateSpecWorkload =')
        $sizeCheck = [scriptblock]::Create($body.Substring($start, $end - $start))
        $publicationLoop = $publisherAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.ForEachStatementAst] -and
            $node.Body.Extent.Text.Contains('$packaging = $publication.Packaging')
        }, $true)
        $body = $publicationLoop.Body.Extent.Text
        $start = $body.LastIndexOf('$budgetedBytes =')
        $sizeSummary = [scriptblock]::Create($body.Substring($start, $body.LastIndexOf('}') - $start))
    }

    It 'combines confirmation and KB sizes while counting the reserve for <Bytes> bytes' -TestCases @(
        @{ Bytes = 0 }
        @{ Bytes = 1895575 }
        @{ Bytes = 1983616 }
    ) {
        param($Bytes)

        $publication = @{ PayloadBytes = $Bytes; Packaging = 'Inline'; ArtifactCount = 0 }
        $templateSpec = @{ Name = 'ts-test' }
        $version = '1.0.0'
        $status = 'Published'
        $messages = @(& $sizeSummary)
        $messages.Count | Should -Be 1
        $messages[0] | Should -BeExactly ("Published ts-test/1.0.0 | Inline | {0:N1}/2,000 KB checked; {1:N1} KB free." -f (($Bytes + 16384) / 1000), ((2000000 - $Bytes - 16384) / 1000))
    }

    It 'reports verbose candidate sizes and savings in KB' {
        $package = @{ OriginalPayloadBytes = 1500000; PayloadBytes = 1000000 }
        $publication = @{ PayloadBytes = 1500000 }
        $templateSpec = @{ DisplayName = 'Test template' }
        $VerbosePreference = 'Continue'
        $records = @(& $sizeCheck 4>&1)
        $records.Count | Should -Be 1
        $records[0].Message | Should -BeExactly 'Test template: filtered inline 1,500.0 KB; deduplicated candidate 1,000.0 KB; savings 500.0 KB.'
    }

    It 'does not claim publication for <Status> results' -TestCases @(
        @{ Status = 'Preview' }
        @{ Status = 'Skipped' }
    ) {
        param($Status)

        $publication = @{ PayloadBytes = 0; Packaging = 'Deduplicated'; ArtifactCount = 4 }
        $templateSpec = @{ Name = 'ts-test' }
        $version = '2.0.0'
        $messages = @(& $sizeSummary)
        $messages.Count | Should -Be 1
        $messages[0] | Should -BeExactly "$Status ts-test/2.0.0 | Deduplicated (4 linked) | 16.4/2,000 KB checked; 1,983.6 KB free."
    }

    It 'reports <Packaging> headroom at the appropriate severity for <Headroom> bytes remaining' -TestCases @(
        @{ Packaging = 'Inline'; Headroom = 200001; ExpectedWarnings = 0; ExpectedVerbose = 0 }
        @{ Packaging = 'Inline'; Headroom = 200000; ExpectedWarnings = 0; ExpectedVerbose = 1 }
        @{ Packaging = 'Inline'; Headroom = 199999; ExpectedWarnings = 0; ExpectedVerbose = 1 }
        @{ Packaging = 'Inline'; Headroom = 0; ExpectedWarnings = 0; ExpectedVerbose = 1 }
        @{ Packaging = 'Deduplicated'; Headroom = 200001; ExpectedWarnings = 0; ExpectedVerbose = 0 }
        @{ Packaging = 'Deduplicated'; Headroom = 200000; ExpectedWarnings = 1; ExpectedVerbose = 0 }
        @{ Packaging = 'Deduplicated'; Headroom = 199999; ExpectedWarnings = 1; ExpectedVerbose = 0 }
        @{ Packaging = 'Deduplicated'; Headroom = 0; ExpectedWarnings = 1; ExpectedVerbose = 0 }
    ) {
        param($Packaging, $Headroom, $ExpectedWarnings, $ExpectedVerbose)

        $bytes = 2000000 - 16384 - $Headroom
        $publication = @{ PayloadBytes = $bytes; Packaging = $Packaging; ArtifactCount = 0 }
        $templateSpec = @{ Name = 'ts-test' }
        $version = '1.0.0'
        $status = 'Published'
        $VerbosePreference = 'Continue'
        $records = @(& $sizeSummary 3>&1 4>&1)
        $warnings = @($records | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        $verbose = @($records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] })
        $warnings.Count | Should -Be $ExpectedWarnings
        $verbose.Count | Should -Be $ExpectedVerbose
        if ($ExpectedWarnings + $ExpectedVerbose -gt 0) {
            (@($warnings) + @($verbose))[0].Message | Should -BeExactly 'ts-test/1.0.0 is approaching the Template Spec size limit (10% headroom or less).'
        }
    }

    It 'rejects content one byte over budget and explains the excess' {
        $package = @{ PayloadBytes = 1983617; OriginalPayloadBytes = 1983617; Artifacts = @() }
        $publication = @{ PayloadBytes = 1983617; Packaging = 'Deduplicated'; ArtifactCount = 0 }
        $templateSpec = @{ DisplayName = 'Test template' }
        { & $sizeCheck } | Should -Throw -ExpectedMessage '*exceeding*'
        { & $sizeCheck } | Should -Throw -ExpectedMessage '*2,000.001 KB*'
        { & $sizeCheck } | Should -Throw -ExpectedMessage '*Nothing has been published*'
    }
}
