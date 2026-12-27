BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $sizeCases = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'deployments') -Filter uiFormDefinition.json -Recurse -File | ForEach-Object {
        $form = $_.FullName
        Get-ChildItem -LiteralPath $_.DirectoryName -Filter *.json -File |
            Where-Object { Test-Path -LiteralPath ([IO.Path]::ChangeExtension($_.FullName, '.bicep')) } |
            ForEach-Object { @{ Name = $_.FullName.Substring($repoRoot.Length + 1); TemplateFile = $_.FullName; FormFile = $form } }
    })
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module Az.Resources -ErrorAction Stop
    $publisherPath = Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1'
    $parseErrors = $null
    $publisherAst = [System.Management.Automation.Language.Parser]::ParseFile($publisherPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
    foreach ($function in $publisherAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
        Invoke-Expression $function.Extent.Text
    }
    $sizeCases = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'deployments') -Filter uiFormDefinition.json -Recurse -File | ForEach-Object {
        $form = $_.FullName
        Get-ChildItem -LiteralPath $_.DirectoryName -Filter *.json -File |
            Where-Object { Test-Path -LiteralPath ([IO.Path]::ChangeExtension($_.FullName, '.bicep')) } |
            ForEach-Object { @{ Name = $_.FullName.Substring($repoRoot.Length + 1); TemplateFile = $_.FullName; FormFile = $form } }
    })
    function Expand-TestTemplateArtifacts {
        param(
            [Newtonsoft.Json.Linq.JObject]$Template,
            [hashtable]$Artifacts,
            [string]$Directory = '',
            [bool]$HasLinkContext = $true
        )

        $resources = $Template['resources']
        $values = [System.Collections.Generic.List[Newtonsoft.Json.Linq.JObject]]::new()
        if ($resources -is [Newtonsoft.Json.Linq.JObject]) {
            foreach ($property in $resources.Properties()) { $values.Add($property.Value) }
        }
        elseif ($resources -is [Newtonsoft.Json.Linq.JArray]) {
            foreach ($resource in $resources) { $values.Add($resource) }
        }
        foreach ($resource in $values) {
            if ([string]$resource['type'] -ine 'Microsoft.Resources/deployments') { continue }
            $properties = $resource['properties']
            $childDirectory = $Directory
            $childHasLinkContext = $false
            $link = $properties['templateLink']
            if ($null -ne $link -and $null -ne $link['relativePath']) {
                if (-not $HasLinkContext) { throw 'Inline deployment cannot resolve relative artifact links.' }
                $path = $Directory + [string]$link['relativePath']
                if (-not $Artifacts.ContainsKey($path)) { throw "Missing artifact '$path'." }
                $properties['template'] = $Artifacts[$path].DeepClone()
                $properties['expressionEvaluationOptions'] = [Newtonsoft.Json.Linq.JObject]::Parse('{"scope":"inner"}')
                $properties.Remove('templateLink') | Out-Null
                $childDirectory = $path.Substring(0, $path.LastIndexOf('/') + 1)
                $childHasLinkContext = $true
            }
            if ($properties['template'] -is [Newtonsoft.Json.Linq.JObject]) {
                Expand-TestTemplateArtifacts -Template $properties['template'] -Artifacts $Artifacts -Directory $childDirectory -HasLinkContext $childHasLinkContext
            }
        }
    }
    function New-TestDeduplicationPackage {
        param([Newtonsoft.Json.Linq.JObject]$Template, [string]$Directory)

        $file = Join-Path $Directory 'main.json'
        $form = Join-Path $Directory 'form.json'
        [IO.File]::WriteAllText($file, $Template.ToString())
        [IO.File]::WriteAllText($form, '{}')
        return New-DeduplicatedTemplateSpecPackage -TemplateFile $file -FormFile $form -Location usgovvirginia
    }
    function New-TestInlineDeployment {
        param([Newtonsoft.Json.Linq.JObject]$Template, [string]$Scope = 'inner')

        $resource = [Newtonsoft.Json.Linq.JObject]::Parse(@'
{
  "type":"Microsoft.Resources/deployments",
  "apiVersion":"2024-03-01",
  "name":"[parameters('name')]",
  "subscriptionId":"[subscription().subscriptionId]",
  "resourceGroup":"[parameters('resourceGroup')]",
  "condition":"[parameters('enabled')]",
  "dependsOn":["otherDeployment"],
  "copy":{"name":"batch","count":2},
  "properties":{
    "mode":"Incremental",
    "parameters":{"password":{"reference":{"keyVault":{"id":"/subscriptions/test/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv"},"secretName":"password"}}}
  }
}
'@)
        $resource['properties']['template'] = $Template.DeepClone()
        if ($Scope -ne 'default') {
            $resource['properties']['expressionEvaluationOptions'] = [Newtonsoft.Json.Linq.JObject]::FromObject(@{ scope = $Scope })
        }
        return ,$resource
    }
}

Describe 'Deduplicated publication packages' {
    It 'restores all deployment content and stays within the complete request budget for <Name>' -TestCases $sizeCases {
        param($Name, $TemplateFile, $FormFile)

        $sourceHash = (Get-FileHash -LiteralPath $TemplateFile).Hash
        $formHash = (Get-FileHash -LiteralPath $FormFile).Hash
        $package = New-DeduplicatedTemplateSpecPackage -TemplateFile $TemplateFile -FormFile $FormFile -Location usgovvirginia
        $package.PayloadBytes | Should -Not -BeGreaterThan $package.OriginalPayloadBytes
        ($package.PayloadBytes + 16384) | Should -BeLessThan 2000000
        $payload = [Newtonsoft.Json.Linq.JObject]::Parse((Get-DeduplicatedTemplateSpecPayload -Package $package -Location usgovvirginia))
        $payload['properties']['linkedTemplates'].Count | Should -Be $package.Artifacts.Count
        $artifacts = @{}
        foreach ($artifact in $package.Artifacts) { $artifacts[$artifact.Path] = $artifact.Template }
        $restored = $package.RootTemplate.DeepClone()
        Expand-TestTemplateArtifacts -Template $restored -Artifacts $artifacts
        $expected = [Newtonsoft.Json.Linq.JObject]::Parse((Get-Content -LiteralPath $TemplateFile -Raw))
        Remove-TemplateSpecInternalAnnotations -Node $expected
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($expected, $restored) | Should -Be $true
        $expectedForm = [Newtonsoft.Json.Linq.JObject]::Parse((Get-Content -LiteralPath $FormFile -Raw))
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($expectedForm, $package.UIFormDefinition) | Should -Be $true
        (Get-FileHash -LiteralPath $TemplateFile).Hash | Should -Be $sourceHash
        (Get-FileHash -LiteralPath $FormFile).Hash | Should -Be $formHash
        if ($Name -eq 'deployments\hostpools\hostpool.json') {
            ($package.OriginalPayloadBytes - $package.PayloadBytes) | Should -BeGreaterThan 240000
            # Deduplicated fallback must keep at least 300 KB free (#147). The publisher uses Inline while it fits and falls back to this package.
            ($package.PayloadBytes + 16384) | Should -BeLessThan 1700000
            # 27 since de911357 consolidated the secrets and encryption Key Vaults (their shared child no longer repeats).
            $package.Artifacts.Count | Should -Be 27
        }
    }

    It 'deduplicates overlapping parent and child groups with correct artifact-relative paths for <Shape>' -TestCases @(
        @{ Shape = 'symbolic' }
        @{ Shape = 'array' }
    ) {
        param($Shape)

        $leaf = [Newtonsoft.Json.Linq.JObject]::Parse('{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[],"outputs":{"value":{"type":"string","value":"same"}}}')
        $parent = $leaf.DeepClone()
        $children = [Newtonsoft.Json.Linq.JObject]::new()
        $children['first'] = New-TestInlineDeployment $leaf
        $children['second'] = New-TestInlineDeployment $leaf
        $parent['resources'] = $children
        $root = $leaf.DeepClone()
        if ($Shape -eq 'symbolic') {
            $resources = [Newtonsoft.Json.Linq.JObject]::new()
            $resources['one'] = New-TestInlineDeployment $parent
            $resources['two'] = New-TestInlineDeployment $parent
            $root['resources'] = $resources
        }
        else {
            $resources = [Newtonsoft.Json.Linq.JArray]::new()
            $resources.Add((New-TestInlineDeployment $parent))
            $resources.Add((New-TestInlineDeployment $parent))
            $root['resources'] = $resources
        }
        $package = New-TestDeduplicationPackage -Template $root -Directory $TestDrive
        $package.Artifacts.Count | Should -Be 2
        $artifacts = @{}
        foreach ($artifact in $package.Artifacts) { $artifacts[$artifact.Path] = $artifact.Template }
        $restored = $package.RootTemplate.DeepClone()
        Expand-TestTemplateArtifacts $restored $artifacts
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($root, $restored) | Should -Be $true
        $second = New-TestDeduplicationPackage -Template $root -Directory $TestDrive
        (Get-DeduplicatedTemplateSpecPayload $package usgovvirginia) | Should -Be (Get-DeduplicatedTemplateSpecPayload $second usgovvirginia)
    }

    It 'links unique ancestors of duplicate leaves without crossing inline boundaries for <Shape>' -TestCases @(
        @{ Shape = 'symbolic' }
        @{ Shape = 'array' }
    ) {
        param($Shape)

        $leaf = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
        $root = $leaf.DeepClone()
        if ($Shape -eq 'symbolic') {
            $resources = [Newtonsoft.Json.Linq.JObject]::new()
        }
        else {
            $resources = [Newtonsoft.Json.Linq.JArray]::new()
        }
        foreach ($name in @('one', 'two')) {
            $parent = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
            $parent['variables'] = [Newtonsoft.Json.Linq.JObject]::FromObject(@{ unique = $name })
            $parent['resources'].Add((New-TestInlineDeployment $leaf))
            $grandparent = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
            $grandparent['resources'].Add((New-TestInlineDeployment $parent))
            $deployment = New-TestInlineDeployment $grandparent
            if ($Shape -eq 'symbolic') { $resources[$name] = $deployment } else { $resources.Add($deployment) }
        }
        $root['resources'] = $resources
        $package = New-TestDeduplicationPackage $root $TestDrive
        $package.Artifacts.Count | Should -Be 5
        $artifacts = @{}
        foreach ($artifact in $package.Artifacts) { $artifacts[$artifact.Path] = $artifact.Template }
        $restored = $package.RootTemplate.DeepClone()
        Expand-TestTemplateArtifacts $restored $artifacts
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($root, $restored) | Should -Be $true
        foreach ($deployment in (Get-DeduplicatedTemplateResources $package.RootTemplate)) {
            $deployment['properties']['template'] | Should -BeNullOrEmpty
            [string]$deployment['properties']['templateLink']['relativePath'] | Should -Match '^artifacts/'
        }
    }

    It 'rejects relative artifact links below an inline deployment in the test resolver' {
        $root = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
        $parent = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[{"type":"Microsoft.Resources/deployments","properties":{"templateLink":{"relativePath":"artifacts/leaf.json"}}}]}')
        $root['resources'].Add((New-TestInlineDeployment $parent))
        { Expand-TestTemplateArtifacts $root @{ 'artifacts/leaf.json' = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}') } } |
            Should -Throw -ExpectedMessage '*Inline deployment cannot resolve relative artifact links.*'
    }

    It 'keeps duplicate descendants below <Scope>-scope boundaries inline' -TestCases @(
        @{ Scope = 'outer' }
        @{ Scope = 'default' }
    ) {
        param($Scope)

        $leaf = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
        $parent = $leaf.DeepClone()
        $parent['resources'].Add((New-TestInlineDeployment $leaf))
        $parent['resources'].Add((New-TestInlineDeployment $leaf))
        $root = $leaf.DeepClone()
        $root['resources'].Add((New-TestInlineDeployment $parent $Scope))
        $package = New-TestDeduplicationPackage $root $TestDrive
        $package.Artifacts.Count | Should -Be 0
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($root, $package.RootTemplate) | Should -Be $true
    }

    It 'leaves <Scope>-scope templates inline' -TestCases @(
        @{ Scope = 'outer' }
        @{ Scope = 'default' }
    ) {
        param($Scope)

        $leaf = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
        $root = [Newtonsoft.Json.Linq.JObject]::new()
        $root['resources'] = [Newtonsoft.Json.Linq.JArray]::new()
        $root['resources'].Add((New-TestInlineDeployment $leaf $Scope))
        $root['resources'].Add((New-TestInlineDeployment $leaf $Scope))
        $package = New-TestDeduplicationPackage $root $TestDrive
        $package.Artifacts.Count | Should -Be 0
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($root, $package.RootTemplate) | Should -Be $true
    }

    It 'does not transform ARM-shaped data in variables, defaults, outputs or runtime payloads' {
        $template = [Newtonsoft.Json.Linq.JObject]::Parse(@'
{
  "resources":[],
  "variables":{"runtime":{"resources":[{"type":"Microsoft.Resources/deployments","properties":{"templateLink":{"relativePath":"runtime-only.json"}}}]}},
  "parameters":{"data":{"type":"object","defaultValue":{"resources":[]}}},
  "outputs":{"data":{"type":"object","value":{"resources":[]}}}
}
'@)
        $package = New-TestDeduplicationPackage $template $TestDrive
        $package.Artifacts.Count | Should -Be 0
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($template, $package.RootTemplate) | Should -Be $true
    }

    It 'does not coalesce different template bodies' {
        $root = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[]}')
        foreach ($value in @('one', 'two')) {
            $leaf = [Newtonsoft.Json.Linq.JObject]::FromObject(@{ resources = @(); variables = @{ value = $value } })
            $root['resources'].Add((New-TestInlineDeployment $leaf))
        }
        $package = New-TestDeduplicationPackage $root $TestDrive
        $package.Artifacts.Count | Should -Be 0
    }

    It 'rejects pre-existing relative links instead of silently losing artifacts' {
        $root = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":{"linked":{"type":"Microsoft.Resources/deployments","properties":{"templateLink":{"relativePath":"existing.json"}}}}}')
        { New-TestDeduplicationPackage $root $TestDrive } | Should -Throw -ExpectedMessage '*self-contained ARM input*'
    }

    It 'preserves remote and Template Spec ID links without downloading them' {
        $root = [Newtonsoft.Json.Linq.JObject]::Parse('{"resources":[{"type":"Microsoft.Resources/deployments","properties":{"templateLink":{"id":"/subscriptions/test/spec/version"}}},{"type":"Microsoft.Resources/deployments","properties":{"templateLink":{"uri":"https://example.invalid/template.json"}}}]}')
        $package = New-TestDeduplicationPackage $root $TestDrive
        [Newtonsoft.Json.Linq.JToken]::DeepEquals($root, $package.RootTemplate) | Should -Be $true
    }
}

Describe 'Inline-first Template Spec publication plans' {
    It 'selects <Packaging> at the inline budget boundary of <InlineBytes> bytes' -TestCases @(
        @{ InlineBytes = 1983616; Packaging = 'Inline'; ExpectedBytes = 1983616; HasRetry = $true }
        @{ InlineBytes = 1983617; Packaging = 'Deduplicated'; ExpectedBytes = 1000000; HasRetry = $false }
    ) {
        param($InlineBytes, $Packaging, $ExpectedBytes, $HasRetry)

        Mock Get-DeduplicatedTemplateSpecPayload { 'deduplicated' }
        $package = @{
            InlinePayload = 'inline'
            OriginalPayloadBytes = $InlineBytes
            PayloadBytes = 1000000
            Artifacts = @('artifact')
        }
        $plan = Get-TemplateSpecPublicationPlan -Package $package -Location usgovvirginia
        $plan.Packaging | Should -Be $Packaging
        $plan.PayloadBytes | Should -Be $ExpectedBytes
        $plan.Payload | Should -Be $(if ($Packaging -eq 'Inline') { 'inline' } else { 'deduplicated' })
        (-not [string]::IsNullOrEmpty($plan.DeduplicatedRetryPayload)) | Should -Be $HasRetry
        $plan.ArtifactCount | Should -Be $(if ($Packaging -eq 'Inline') { 0 } else { 1 })
    }

    It 'does not prepare a retry when deduplication <Reason>' -TestCases @(
        @{ Reason = 'has no artifacts'; Artifacts = @(); DeduplicatedBytes = 100 }
        @{ Reason = 'does not reduce size'; Artifacts = @('artifact'); DeduplicatedBytes = 200 }
        @{ Reason = 'increases size'; Artifacts = @('artifact'); DeduplicatedBytes = 201 }
    ) {
        param($Reason, $Artifacts, $DeduplicatedBytes)

        Mock Get-DeduplicatedTemplateSpecPayload { 'deduplicated' }
        $package = @{ InlinePayload = 'inline'; OriginalPayloadBytes = 200; PayloadBytes = $DeduplicatedBytes; Artifacts = $Artifacts }
        $plan = Get-TemplateSpecPublicationPlan -Package $package -Location usgovvirginia
        $plan.Packaging | Should -Be 'Inline'
        $plan.DeduplicatedRetryPayload | Should -BeNullOrEmpty
    }

    It 'selects a complete budgeted payload without changing deployment content for <Name>' -TestCases $sizeCases {
        param($Name, $TemplateFile, $FormFile)

        $package = New-DeduplicatedTemplateSpecPackage -TemplateFile $TemplateFile -FormFile $FormFile -Location usgovvirginia
        $plan = Get-TemplateSpecPublicationPlan -Package $package -Location usgovvirginia
        ([Text.Encoding]::UTF8.GetByteCount($plan.Payload)) | Should -Be $plan.PayloadBytes
        ($plan.PayloadBytes + 16384) | Should -Not -BeGreaterThan 2000000
        if ($package.OriginalPayloadBytes + 16384 -le 2000000) {
            $plan.Packaging | Should -Be 'Inline'
            $payload = [Newtonsoft.Json.Linq.JObject]::Parse($plan.Payload)
            $payload['properties']['linkedTemplates'].Count | Should -Be 0
            $expected = [Newtonsoft.Json.Linq.JObject]::Parse((Get-Content -LiteralPath $TemplateFile -Raw))
            Remove-TemplateSpecInternalAnnotations -Node $expected
            [Newtonsoft.Json.Linq.JToken]::DeepEquals($expected, $payload['properties']['mainTemplate']) | Should -Be $true
        }
        else {
            $plan.Packaging | Should -Be 'Deduplicated'
        }
        if ($plan.DeduplicatedRetryPayload) {
            $plan.DeduplicatedRetryPayload | Should -Be (Get-DeduplicatedTemplateSpecPayload -Package $package -Location usgovvirginia)
            ([Text.Encoding]::UTF8.GetByteCount($plan.DeduplicatedRetryPayload) + 16384) | Should -Not -BeGreaterThan 2000000
        }
    }
}

Describe 'Explicit cloud-context Template Spec publication' {
    It 'sends the complete version through -Path without calling the native packager' {
        $script:putCalls = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-AzRestMethod {
            param($Path, $Method, $Payload)
            $script:putCalls.Add(@{ Path = $Path; Method = $Method; Payload = $Payload })
            [pscustomobject]@{ StatusCode = 201; Content = '{}' }
        }
        $package = New-DeduplicatedTemplateSpecPackage `
            -TemplateFile (Join-Path $repoRoot 'deployments\hostpools\hostpool.json') `
            -FormFile (Join-Path $repoRoot 'deployments\hostpools\uiFormDefinition.json') -Location usgovvirginia
        $payload = Get-DeduplicatedTemplateSpecPayload $package usgovvirginia
        $retried = Publish-TemplateSpec -ResourceId '/subscriptions/test/resourceGroups/rg/providers/Microsoft.Resources/templateSpecs/spec' `
            -Version '2.0.0' -ParentPayload '{}' -VersionPayload $payload
        $retried | Should -BeFalse
        $script:putCalls.Count | Should -Be 2
        $script:putCalls[1].Payload | Should -Be $payload
        $script:putCalls[1].Path | Should -Be '/subscriptions/test/resourceGroups/rg/providers/Microsoft.Resources/templateSpecs/spec/versions/2.0.0?api-version=2021-05-01'
        $source = Get-Content -LiteralPath $publisherPath -Raw
        $source | Should -Not -Match 'TemplateSpecPackagingEngine|New-AzTemplateSpec\s+`|https://management\.azure\.com'
    }

    It 'stops on HTTP <StatusCode> without sending the version' -TestCases @(
        @{ StatusCode = 400 }
        @{ StatusCode = 403 }
        @{ StatusCode = 413 }
        @{ StatusCode = 500 }
    ) {
        param($StatusCode)

        Mock Invoke-AzRestMethod { [pscustomobject]@{ StatusCode = $StatusCode; Content = 'server failure' } }
        { Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '1.0.0' -ParentPayload '{}' -VersionPayload '{}' -DeduplicatedRetryPayload '{"retry":true}' } |
            Should -Throw -ExpectedMessage ("*" + [WildcardPattern]::Escape("HTTP $StatusCode") + "*")
        Assert-MockCalled Invoke-AzRestMethod -Times 1 -Exactly -Scope It
    }

    It 'retries the same version once for <FailureKind> size failures' -TestCases @(
        @{ FailureKind = 'returned TemplateSpecTooLarge' }
        @{ FailureKind = 'returned HTTP 413' }
        @{ FailureKind = 'thrown TemplateSpecTooLarge' }
        @{ FailureKind = 'thrown size error code' }
        @{ FailureKind = 'thrown HTTP 413 response' }
        @{ FailureKind = 'thrown HTTP 413 status code' }
    ) {
        param($FailureKind)

        $script:putCalls = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-AzRestMethod {
            param($Path, $Method, $Payload)
            $script:putCalls.Add(@{ Path = $Path; Payload = $Payload })
            if ($script:putCalls.Count -eq 2) {
                if ($FailureKind -eq 'thrown TemplateSpecTooLarge') {
                    $errorRecord = [Management.Automation.ErrorRecord]::new(
                        [InvalidOperationException]::new('Azure rejected the request'), 'AzureFailure',
                        [Management.Automation.ErrorCategory]::InvalidOperation, $null
                    )
                    $errorRecord.ErrorDetails = [Management.Automation.ErrorDetails]::new('{"error":{"code":"TemplateSpecTooLarge","message":"Size limit exceeded."}}')
                    throw $errorRecord
                }
                if ($FailureKind -eq 'thrown size error code') {
                    throw 'TemplateSpecTooLarge: Size limit exceeded.'
                }
                if ($FailureKind -eq 'thrown HTTP 413 response') {
                    $exception = [InvalidOperationException]::new('Azure rejected the request')
                    $exception | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = 413 })
                    throw $exception
                }
                if ($FailureKind -eq 'thrown HTTP 413 status code') {
                    throw [Net.Http.HttpRequestException]::new('Request rejected', $null, [Net.HttpStatusCode]::RequestEntityTooLarge)
                }
                if ($FailureKind -eq 'returned HTTP 413') {
                    return [pscustomobject]@{ StatusCode = 413; Content = 'Request entity too large' }
                }
                return [pscustomobject]@{ StatusCode = 400; Content = '{"error":{"code":"TemplateSpecTooLarge"}}' }
            }
            [pscustomobject]@{ StatusCode = 201; Content = '{}' }
        }
        $warnings = @()
        $retried = Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '2.0.0' -ParentPayload '{}' `
            -VersionPayload '{"inline":true}' -DeduplicatedRetryPayload '{"linked":true}' -WarningVariable warnings
        $retried | Should -BeTrue
        $script:putCalls.Count | Should -Be 3
        $script:putCalls[1].Payload | Should -Be '{"inline":true}'
        $script:putCalls[2].Payload | Should -Be '{"linked":true}'
        $script:putCalls[2].Path | Should -Be $script:putCalls[1].Path
        ($warnings -join "`n") | Should -Match 'Retrying once'
        ($warnings -join "`n") | Should -Match 'Portal Redeploy'
    }

    It 'does not retry unrelated version failure HTTP <StatusCode>' -TestCases @(
        @{ StatusCode = 400 }
        @{ StatusCode = 401 }
        @{ StatusCode = 403 }
        @{ StatusCode = 404 }
        @{ StatusCode = 409 }
        @{ StatusCode = 429 }
        @{ StatusCode = 500 }
    ) {
        param($StatusCode)

        $script:putCount = 0
        Mock Invoke-AzRestMethod {
            $script:putCount++
            if ($script:putCount -eq 1) { return [pscustomobject]@{ StatusCode = 201; Content = '{}' } }
            [pscustomobject]@{ StatusCode = $StatusCode; Content = '{"error":{"code":"InvalidTemplateSpec","message":"Invalid content"}}' }
        }
        { Publish-TemplateSpec -ResourceId '/subscriptions/test/TemplateSpecTooLarge' -Version '1.0.0' -ParentPayload '{}' `
            -VersionPayload '{"inline":true}' -DeduplicatedRetryPayload '{"linked":true}' } |
            Should -Throw -ExpectedMessage "*HTTP $StatusCode*"
        Assert-MockCalled Invoke-AzRestMethod -Times 2 -Exactly -Scope It
    }

    It 'preserves unrelated transport exceptions without retrying' {
        $script:putCount = 0
        Mock Invoke-AzRestMethod {
            $script:putCount++
            if ($script:putCount -eq 1) { return [pscustomobject]@{ StatusCode = 201; Content = '{}' } }
            throw 'Fixture transport failure'
        }
        { Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '1.0.0' -ParentPayload '{}' `
            -VersionPayload '{"inline":true}' -DeduplicatedRetryPayload '{"linked":true}' } |
            Should -Throw -ExpectedMessage '*Fixture transport failure*'
        Assert-MockCalled Invoke-AzRestMethod -Times 2 -Exactly -Scope It
    }

    It 'surfaces size errors when no smaller fallback is available' {
        $script:putCount = 0
        Mock Invoke-AzRestMethod {
            $script:putCount++
            if ($script:putCount -eq 1) { return [pscustomobject]@{ StatusCode = 201; Content = '{}' } }
            [pscustomobject]@{ StatusCode = 400; Content = '{"error":{"code":"TemplateSpecTooLarge"}}' }
        }
        { Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '1.0.0' -ParentPayload '{}' -VersionPayload '{}' } |
            Should -Throw -ExpectedMessage '*TemplateSpecTooLarge*'
        Assert-MockCalled Invoke-AzRestMethod -Times 2 -Exactly -Scope It
    }

    It 'surfaces a failed deduplicated retry without retrying again' {
        $script:putCount = 0
        Mock Invoke-AzRestMethod {
            $script:putCount++
            if ($script:putCount -eq 1) { return [pscustomobject]@{ StatusCode = 201; Content = '{}' } }
            [pscustomobject]@{ StatusCode = 400; Content = '{"error":{"code":"TemplateSpecTooLarge"}}' }
        }
        { Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '1.0.0' -ParentPayload '{}' `
            -VersionPayload '{"inline":true}' -DeduplicatedRetryPayload '{"linked":true}' } |
            Should -Throw -ExpectedMessage '*TemplateSpecTooLarge*'
        Assert-MockCalled Invoke-AzRestMethod -Times 3 -Exactly -Scope It
    }
}

Describe 'Publisher version reset' {
    BeforeEach {
        $script:resetEvents = [System.Collections.Generic.List[string]]::new()
        Mock Remove-AzTemplateSpec {
            param($ResourceId)
            $script:resetEvents.Add("DELETE $ResourceId")
        }
        Mock Invoke-AzRestMethod {
            param($Path)
            $script:resetEvents.Add("PUT $Path")
            [pscustomobject]@{ StatusCode = 201; Content = '{}' }
        }
    }

    It 'does not delete versions during normal publication' {
        $null = Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '2.0.0' -ParentPayload '{}' -VersionPayload '{}'
        Assert-MockCalled Remove-AzTemplateSpec -Times 0 -Exactly -Scope It
        Assert-MockCalled Invoke-AzRestMethod -Times 2 -Exactly -Scope It
    }

    It 'deletes the entire spec once before recreating the parent and version' {
        $null = Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '1.0.0' -ParentPayload '{}' -VersionPayload '{}' `
            -RecreateExisting
        $script:resetEvents.Count | Should -Be 3
        $script:resetEvents[0] | Should -Be 'DELETE /subscriptions/test/spec'
        $script:resetEvents[1] | Should -Be 'PUT /subscriptions/test/spec?api-version=2021-05-01'
        $script:resetEvents[2] | Should -Be 'PUT /subscriptions/test/spec/versions/1.0.0?api-version=2021-05-01'
        Assert-MockCalled Remove-AzTemplateSpec -Times 1 -Exactly -Scope It -ParameterFilter {
            $ResourceId -eq '/subscriptions/test/spec' -and -not $PesterBoundParameters.ContainsKey('Version')
        }
    }

    It 'stops before publication if the spec cannot be deleted' {
        Mock Remove-AzTemplateSpec { throw 'Fixture deletion failure' }
        { Publish-TemplateSpec -ResourceId '/subscriptions/test/spec' -Version '1.0.0' -ParentPayload '{}' -VersionPayload '{}' `
            -RecreateExisting } | Should -Throw '*Fixture deletion failure*'
        Assert-MockCalled Invoke-AzRestMethod -Times 0 -Exactly -Scope It
    }
}

Describe 'Publisher reset orchestration' {
    BeforeAll {
        $modeWarning = $publisherAst.EndBlock.Statements | Where-Object {
            $_ -is [System.Management.Automation.Language.IfStatementAst] -and
            $_.Extent.Text.StartsWith('if ($ResetVersions)')
        }
        $publishLoop = @($publisherAst.EndBlock.Statements | Where-Object {
            $_ -is [System.Management.Automation.Language.ForEachStatementAst] -and
            $_.Variable.VariablePath.UserPath -eq 'templateSpec'
        })[-1]
        $script:publishSelectedSpecs = [scriptblock]::Create('[CmdletBinding(SupportsShouldProcess = $true)] param()' + "`n" + $modeWarning.Extent.Text + "`n" + $publishLoop.Extent.Text)
    }

    BeforeEach {
        $templateSpecs = @(@{
            Name = 'selected-spec'
            DisplayName = 'Selected spec'
            Description = 'Test spec'
            Publication = @{
                Packaging = 'Inline'
                Payload = '{}'
                PayloadBytes = 100000
                ArtifactCount = 0
                DeduplicatedRetryPayload = ''
            }
        })
        $existingTemplateSpecs = @(
            [pscustomobject]@{ Name = 'selected-spec'; Location = 'eastus'; Tags = @{ retained = 'yes' } }
            [pscustomobject]@{ Name = 'unselected-spec'; Location = 'eastus'; Tags = @{} }
        )
        $Context = @{ Subscription = @{ Id = 'test-subscription' } }
        $ResourceGroupName = 'test-rg'
        $Location = 'eastus'
        $cloud = 'test-cloud'
        $ResetVersions = $true
        $incrementVersion = $true
        $publishedCount = 0
        Mock Get-AzTemplateSpec {
            [pscustomobject]@{ Versions = @([pscustomobject]@{ Name = '1.0.0' }, [pscustomobject]@{ Name = '2.0.0' }) }
        }
        Mock Publish-TemplateSpec { $false }
    }

    It 'emits <ExpectedWarnings> mode warning(s) for multiple specs with reset=<Reset> and increment=<Increment>' -TestCases @(
        @{ Reset = $true; Increment = $true; ExpectedWarnings = 1 }
        @{ Reset = $false; Increment = $false; ExpectedWarnings = 1 }
        @{ Reset = $false; Increment = $true; ExpectedWarnings = 0 }
    ) {
        param($Reset, $Increment, $ExpectedWarnings)

        $ResetVersions = $Reset
        $incrementVersion = $Increment
        $secondSpec = $templateSpecs[0].Clone()
        $secondSpec.Name = 'unselected-spec'
        $templateSpecs += $secondSpec
        $modeWarnings = @()
        $null = & $script:publishSelectedSpecs -Confirm:$false -WarningVariable modeWarnings -WarningAction SilentlyContinue
        @($modeWarnings).Count | Should -Be $ExpectedWarnings
        Assert-MockCalled Publish-TemplateSpec -Times 2 -Exactly -Scope It
    }

    It 'previews reset without deleting or publishing versions' {
        $null = & $script:publishSelectedSpecs -WhatIf -WarningAction SilentlyContinue
        Assert-MockCalled Publish-TemplateSpec -Times 0 -Exactly -Scope It
        Assert-MockCalled Get-AzTemplateSpec -Times 0 -Exactly -Scope It
    }

    It 'resets only the selected spec and restarts at 1.0.0' {
        $null = & $script:publishSelectedSpecs -Confirm:$false -WarningAction SilentlyContinue
        Assert-MockCalled Publish-TemplateSpec -Times 1 -Exactly -Scope It
        Assert-MockCalled Publish-TemplateSpec -Times 1 -Exactly -Scope It -ParameterFilter {
            $ResourceId -eq '/subscriptions/test-subscription/resourceGroups/test-rg/providers/Microsoft.Resources/templateSpecs/selected-spec' -and
            $Version -eq '1.0.0' -and $RecreateExisting -and
            ($ParentPayload | ConvertFrom-Json).tags.retained -eq 'yes'
        }
        Assert-MockCalled Get-AzTemplateSpec -Times 0 -Exactly -Scope It -ParameterFilter { $Name -eq 'unselected-spec' }
    }

    It 'publishes a new spec without attempting deletion in reset mode' {
        $existingTemplateSpecs = @()
        $null = & $script:publishSelectedSpecs -Confirm:$false
        Assert-MockCalled Get-AzTemplateSpec -Times 0 -Exactly -Scope It
        Assert-MockCalled Publish-TemplateSpec -Times 1 -Exactly -Scope It -ParameterFilter {
            $Version -eq '1.0.0' -and -not $RecreateExisting
        }
    }

    It 'keeps normal version incrementing non-destructive when reset is not selected' {
        $ResetVersions = $false
        $null = & $script:publishSelectedSpecs -Confirm:$false
        Assert-MockCalled Publish-TemplateSpec -Times 1 -Exactly -Scope It -ParameterFilter {
            $Version -eq '3.0.0' -and -not $RecreateExisting
        }
    }

    It 'overwrites the highest numeric version without deleting versions when incrementing is disabled' {
        $ResetVersions = $false
        $incrementVersion = $false
        Mock Get-AzTemplateSpec {
            [pscustomobject]@{ Versions = @('2.9.0', '1.0.0', '2.12.3', '2.10.0') | ForEach-Object { [pscustomobject]@{ Name = $_ } } }
        }
        $null = & $script:publishSelectedSpecs -Confirm:$false -WarningAction SilentlyContinue
        Assert-MockCalled Publish-TemplateSpec -Times 1 -Exactly -Scope It -ParameterFilter {
            $Version -eq '2.12.3' -and -not $RecreateExisting
        }
    }

    It 'starts a new spec at 1.0.0 when incrementing is disabled' {
        $ResetVersions = $false
        $incrementVersion = $false
        $existingTemplateSpecs = @()
        $null = & $script:publishSelectedSpecs -Confirm:$false
        Assert-MockCalled Get-AzTemplateSpec -Times 0 -Exactly -Scope It
        Assert-MockCalled Publish-TemplateSpec -Times 1 -Exactly -Scope It -ParameterFilter {
            $Version -eq '1.0.0' -and -not $RecreateExisting
        }
    }
}

Describe 'Publisher parameter contract' {
    It 'requires only Location in the default Publish parameter set and does not expose a resource-group creation flag' {
        $parameters = $publisherAst.ParamBlock.Parameters
        ($parameters.Name.VariablePath.UserPath -contains 'createResourceGroup') | Should -Be $false
        $publishSet = (Get-Command -Name $publisherPath).ParameterSets | Where-Object Name -EQ 'Publish'
        $publishSet.IsDefault | Should -BeTrue
        $mandatory = @($publishSet.Parameters | Where-Object IsMandatory)
        $mandatory.Count | Should -Be 1
        $mandatory[0].Name | Should -Be 'Location'
        $resourceGroup = $parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'ResourceGroupName' }
        $resourceGroup.DefaultValue.SafeGetValue() | Should -Be ''
    }

    It 'separates destructive reset from normal version incrementing' {
        $parameterSets = (Get-Command -Name $publisherPath).ParameterSets
        $parameterSets.Count | Should -Be 2
        $publishSet = $parameterSets | Where-Object Name -EQ 'Publish'
        $resetSet = $parameterSets | Where-Object Name -EQ 'Reset'
        $publishSet.Parameters.Name | Should -Contain 'incrementVersion'
        $publishSet.Parameters.Name | Should -Not -Contain 'ResetVersions'
        $resetSet.Parameters.Name | Should -Contain 'ResetVersions'
        $resetSet.Parameters.Name | Should -Not -Contain 'incrementVersion'
        ($resetSet.Parameters | Where-Object Name -EQ 'ResetVersions').IsMandatory | Should -BeTrue
    }

    It 'declares the default naming convention in the parameter' {
        $parameter = $publisherAst.ParamBlock.Parameters |
            Where-Object { $_.Name.VariablePath.UserPath -eq 'NamingConvention' }
        $defaults = $parameter.DefaultValue.SafeGetValue()
        ($defaults.components -join ',') | Should -Be 'resourceType,workload,purpose,location'
        $defaults.delimiter | Should -Be '-'
        $defaults.workload | Should -Be 'avd'
    }
}

Describe 'Publisher process lifecycle without Azure requests' {
    BeforeAll {
        $harnessPath = Join-Path $TestDrive 'publisher-harness.ps1'
        $harness = @'
param([string]$PublisherPath, [string]$Mode, [string]$ResultPath)
$ErrorActionPreference = 'Stop'
Import-Module Az.Resources -ErrorAction Stop
$global:FixtureMode = $Mode
$global:RestCalls = [System.Collections.Generic.List[object]]::new()
$global:ResourceGroupCreates = 0
$global:CreatedResourceGroup = $null
$global:SpecReads = 0
$global:OpeningMessageSeen = $false
$root = Split-Path -Parent (Split-Path -Parent $PublisherPath)
$abbreviations = Get-Content -Raw (Join-Path $root 'deployments\shared\data\resourceAbbreviations.json') | ConvertFrom-Json
$global:SpecName = "$($abbreviations.templateSpecs)-avd-hostpool-va-dedup-test"
$global:ExpectedResourceGroup = 'rg-test'
if ($Mode -like '*Convention*') {
    $global:ExpectedResourceGroup = "$($abbreviations.resourceGroups)-avd-operations-va"
}
if ($Mode -eq 'CustomConvention') {
    $global:ExpectedResourceGroup = 'group_ops_operations_prod'
    $global:SpecName = "$($abbreviations.templateSpecs)_ops_hostpool_prod-dedup-test"
}
function global:Get-AzContext {
    [CmdletBinding()]param()
    if (-not $global:OpeningMessageSeen) { throw 'Opening message missing before Azure initialization' }
    [pscustomobject]@{
        Environment = [pscustomobject]@{ Name = 'AzureUSGovernment' }
        Subscription = [pscustomobject]@{ Id = '00000000-0000-0000-0000-000000000000' }
    }
}
function global:Get-AzResourceGroup {
    [CmdletBinding()]param()
    if ($global:FixtureMode -eq 'ResourceGroupReadFailure') { throw 'Fixture resource group access denied' }
    if ($global:FixtureMode -notin @('Create', 'WhatIfMissing', 'ConventionCreate', 'WhatIfConventionMissing', 'ResourceGroupCreateFailure')) {
        [pscustomobject]@{ ResourceGroupName = $global:ExpectedResourceGroup }
    }
}
function global:New-AzResourceGroup {
    [CmdletBinding()]param($Name, $Location)
    $global:ResourceGroupCreates++
    $global:CreatedResourceGroup = [pscustomobject]@{ Name = $Name; Location = $Location }
    if ($global:FixtureMode -eq 'ResourceGroupCreateFailure') { throw 'Fixture resource group creation denied' }
}
function global:Get-AzTemplateSpec {
    [CmdletBinding()]param($ResourceGroupName, $Name, [ValidatePattern('^[-\w\._\(\)]+$')][string]$Version)
    $global:SpecReads++
    if ($ResourceGroupName -ne $global:ExpectedResourceGroup) { throw "Unexpected resource group '$ResourceGroupName'." }
    if (-not $Name -and $global:FixtureMode -like 'Collection*') {
        $specs = [System.Collections.Generic.List[Microsoft.Azure.Commands.ResourceManager.Cmdlets.SdkModels.PSTemplateSpec]]::new()
        $other = [Microsoft.Azure.Commands.ResourceManager.Cmdlets.SdkModels.PSTemplateSpec]::new()
        $other.Name = 'unrelated-spec'
        $other.Location = 'EASTUS2'
        $other.Tags = [System.Collections.Generic.Dictionary[string,string]]::new()
        $other.Tags.Add('owner', 'unrelated')
        $specs.Add($other)
        if ($global:FixtureMode -ne 'CollectionMissing') {
            $target = [Microsoft.Azure.Commands.ResourceManager.Cmdlets.SdkModels.PSTemplateSpec]::new()
            $target.Name = $global:SpecName
            $target.Location = if ($global:FixtureMode -eq 'CollectionWrongLocation') { 'westus2' } else { 'USGOVVIRGINIA' }
            $target.Tags = [System.Collections.Generic.Dictionary[string,string]]::new()
            $target.Tags.Add('owner', 'preserved')
            $specs.Add($target)
        }
        Write-Output -NoEnumerate $specs
        return
    }
    if ($global:FixtureMode -in @('Existing', 'EmptyVersions', 'NonNumericVersion', 'VersionReadFailure', 'CollectionExisting')) {
        if ($Name -and $Name -ne $global:SpecName) { throw "Unexpected Template Spec name '$Name'." }
        $spec = [Microsoft.Azure.Commands.ResourceManager.Cmdlets.SdkModels.PSTemplateSpec]::new()
        $spec.Name = $global:SpecName
        $spec.Location = 'usgovvirginia'
        $spec.Tags = [System.Collections.Generic.Dictionary[string,string]]::new()
        $spec.Tags.Add('owner', 'preserved')
        if ($Name) {
            if ($global:FixtureMode -eq 'VersionReadFailure') { throw 'Fixture version access denied' }
            $versionNames = switch ($global:FixtureMode) {
                'EmptyVersions' { @() }
                'NonNumericVersion' { @('release-preview') }
                default { @('2.5.0', '4.0.0', '3.9.0') }
            }
            $spec.Versions = @(
                foreach ($versionName in $versionNames) {
                    $specVersion = [Microsoft.Azure.Commands.ResourceManager.Cmdlets.SdkModels.PSTemplateSpecVersion]::new()
                    $specVersion.Name = $versionName
                    $specVersion
                }
            )
        }
        $spec
    }
}
function global:Invoke-AzRestMethod {
    [CmdletBinding()]param($Path, $Method, $Payload)
    $global:RestCalls.Add([pscustomobject]@{ Path = $Path; Method = $Method; Payload = $Payload })
    if ($global:FixtureMode -in @('InlineTooLarge', 'RetryTooLarge') -and $global:RestCalls.Count -ge 2) {
        if ($global:RestCalls.Count -eq 2 -or $global:FixtureMode -eq 'RetryTooLarge') {
            return [pscustomobject]@{ StatusCode = 400; Content = '{"error":{"code":"TemplateSpecTooLarge"}}' }
        }
    }
    $status = if ($global:FixtureMode -eq 'Forbidden') { 403 } else { 201 }
    [pscustomobject]@{ StatusCode = $status; Content = 'fixture response' }
}
$failure = $null
$output = [System.Collections.Generic.List[string]]::new()
try {
    $arguments = @{
        ResourceGroupName = 'rg-test'
        Location = 'usgovvirginia'
        TemplateSpecNameSuffix = 'dedup-test'
        createSharedServices = $false
        createNetwork = $false
        createHostPool = $true
        createCustomImage = $false
        createImageManagement = $false
        createHostPoolPoc = $false
        createAutomatedHostPool = $false
        CreateAddOns = $false
    }
    if ($Mode -like '*Convention*') { $arguments.Remove('ResourceGroupName') }
    if ($Mode -eq 'PartialConvention') {
        $arguments.NamingConvention = @{ environment = 'prod' }
    }
    if ($Mode -eq 'WhitespaceConvention') { $arguments.ResourceGroupName = '   ' }
    if ($Mode -in @('CustomConvention', 'ExplicitConvention')) {
        $arguments.NamingConvention = @{
            components = @('resourceType', 'workload', 'purpose', 'environment')
            delimiter = '_'
            workload = 'ops'
            environment = 'prod'
            resourceTypeCodes = @{ resourceGroups = 'group' }
        }
    }
    if ($Mode -eq 'ExplicitConvention') {
        $arguments.ResourceGroupName = 'rg-test'
        $global:ExpectedResourceGroup = 'rg-test'
        $global:SpecName = "$($abbreviations.templateSpecs)_ops_hostpool_prod-dedup-test"
    }
    if ($Mode -like 'WhatIf*') { $arguments.WhatIf = $true }
    if ($Mode -like 'Select*') {
        $arguments.createHostPool = $false
        $arguments.CreateAddOns = $true
        $arguments.AddOns = @('session-host-replacer')
        switch ($Mode) {
            'SelectMultiple' { $arguments.AddOns = @('alerts', 'session-host-replacer') }
            'SelectDuplicate' { $arguments.AddOns = @('session-host-replacer', 'SESSION-HOST-REPLACER') }
            'SelectWhatIf' { $arguments.WhatIf = $true }
            'SelectNone' { $arguments.AddOns = @() }
            'SelectUnknown' { $arguments.AddOns = @('session-host-replacer', 'unknown') }
            'SelectBlank' { $arguments.AddOns = @('') }
            'SelectConflict' { $arguments.CreateAddOns = $false }
            'SelectNull' { $arguments.AddOns = $null }
        }
    }
    & $PublisherPath @arguments | ForEach-Object {
        $output.Add([string]$_)
        if ($_ -eq "Preparing Template Spec packages for 'usgovvirginia'...") {
            $global:OpeningMessageSeen = $true
        }
    }
}
catch {
    $failure = $_.Exception.Message
}
$result = @{
    Failure = $failure
    RestCalls = @($global:RestCalls.ToArray())
    ResourceGroupCreates = $global:ResourceGroupCreates
    CreatedResourceGroup = $global:CreatedResourceGroup
    ExpectedResourceGroup = $global:ExpectedResourceGroup
    SpecReads = $global:SpecReads
    Output = @($output | ForEach-Object { [string]$_ })
}
[IO.File]::WriteAllText($ResultPath, (ConvertTo-Json -InputObject $result -Depth 100 -Compress), [Text.UTF8Encoding]::new($false))
'@
        [IO.File]::WriteAllText($harnessPath, $harness)
    }

    It 'publishes only selected add-ons for <Mode>' -TestCases @(
        @{ Mode = 'SelectReplacer'; ExpectedPurposes = @('session-host-replacer'); ExpectedFailure = $null }
        @{ Mode = 'SelectMultiple'; ExpectedPurposes = @('session-host-replacer', 'alerts'); ExpectedFailure = $null }
        @{ Mode = 'SelectDuplicate'; ExpectedPurposes = @('session-host-replacer'); ExpectedFailure = $null }
        @{ Mode = 'SelectWhatIf'; ExpectedPurposes = @(); ExpectedFailure = $null }
        @{ Mode = 'SelectNone'; ExpectedPurposes = @(); ExpectedFailure = 'No Template Specs selected' }
        @{ Mode = 'SelectUnknown'; ExpectedPurposes = @(); ExpectedFailure = 'Unsupported -AddOns names' }
        @{ Mode = 'SelectBlank'; ExpectedPurposes = @(); ExpectedFailure = 'Unsupported -AddOns names' }
        @{ Mode = 'SelectConflict'; ExpectedPurposes = @(); ExpectedFailure = 'Do not combine -AddOns' }
        @{ Mode = 'SelectNull'; ExpectedPurposes = @(); ExpectedFailure = 'null' }
    ) {
        param($Mode, $ExpectedPurposes, $ExpectedFailure)
        $resultPath = Join-Path $TestDrive "publisher-result-$Mode.json"
        & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File $harnessPath -PublisherPath $publisherPath -Mode $Mode -ResultPath $resultPath | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path -LiteralPath $resultPath | Should -BeTrue
        $result = Get-Content -LiteralPath $resultPath -Raw -Encoding utf8 | ConvertFrom-Json
        if ($ExpectedFailure) {
            $result.Failure | Should -Match ([regex]::Escape($ExpectedFailure))
        }
        else {
            $result.Failure | Should -BeNullOrEmpty
            $result.Output[0] | Should -BeExactly "Preparing Template Spec packages for 'usgovvirginia'..."
        }
        @($result.RestCalls).Count | Should -Be ($ExpectedPurposes.Count * 2)
        $result.ResourceGroupCreates | Should -Be 0
        @($result.Output | Where-Object { $_ -like 'Published * | *' }).Count | Should -Be $ExpectedPurposes.Count
        for ($i = 0; $i -lt $ExpectedPurposes.Count; $i++) {
            $result.RestCalls[$i * 2].Path | Should -Match "-$($ExpectedPurposes[$i])-va-dedup-test\?"
            $result.RestCalls[$i * 2 + 1].Path | Should -Match "-$($ExpectedPurposes[$i])-va-dedup-test/versions/"
            $payload = $result.RestCalls[$i * 2 + 1].Payload | ConvertFrom-Json -Depth 100
            $payload.properties.mainTemplate | Should -Not -BeNullOrEmpty
            $payload.properties.uiFormDefinition | Should -Not -BeNullOrEmpty
            $result.Output[$i + 1] | Should -Match "^Published [^/]+-$($ExpectedPurposes[$i])-va-dedup-test/1\.0\.0 \| .+ \| [\d,]+\.\d/2,000 KB checked; [\d,]+\.\d KB free\.$"
        }
        if ($Mode -eq 'SelectWhatIf') {
            ($result.Output -join "`n") | Should -Match 'WhatIf complete. No resources were created or published.'
            ($result.Output -join "`n") | Should -Match 'Preview [^/]+-session-host-replacer-va-dedup-test/1\.0\.0 \|'
            ($result.Output -join "`n") | Should -Not -Match 'Preview [^/]+-alerts-'
        }
    }

    It 'handles <Mode> with explicit, isolated publication behavior' -TestCases @(
        @{ Mode = 'Publish'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'Existing'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'CollectionExisting'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'CollectionMissing'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'CollectionWrongLocation'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'EmptyVersions'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'NonNumericVersion'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'Create'; ExpectedPuts = 2; ExpectedCreates = 1 }
        @{ Mode = 'ConventionExisting'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'ConventionCreate'; ExpectedPuts = 2; ExpectedCreates = 1 }
        @{ Mode = 'WhitespaceConvention'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'CustomConvention'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'PartialConvention'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'ExplicitConvention'; ExpectedPuts = 2; ExpectedCreates = 0 }
        @{ Mode = 'ResourceGroupReadFailure'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'ResourceGroupCreateFailure'; ExpectedPuts = 0; ExpectedCreates = 1 }
        @{ Mode = 'WhatIf'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'WhatIfMissing'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'WhatIfConventionMissing'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'VersionReadFailure'; ExpectedPuts = 0; ExpectedCreates = 0 }
        @{ Mode = 'Forbidden'; ExpectedPuts = 1; ExpectedCreates = 0 }
        @{ Mode = 'InlineTooLarge'; ExpectedPuts = 3; ExpectedCreates = 0 }
        @{ Mode = 'RetryTooLarge'; ExpectedPuts = 3; ExpectedCreates = 0 }
    ) {
        param($Mode, $ExpectedPuts, $ExpectedCreates)

        $resultPath = Join-Path $TestDrive "publisher-result-$Mode.json"
        & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File $harnessPath -PublisherPath $publisherPath -Mode $Mode -ResultPath $resultPath | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path -LiteralPath $resultPath | Should -BeTrue
        $result = Get-Content -LiteralPath $resultPath -Raw -Encoding utf8 | ConvertFrom-Json
        @($result.RestCalls).Count | Should -Be $ExpectedPuts
        $result.ResourceGroupCreates | Should -Be $ExpectedCreates
        if ($ExpectedCreates -eq 1) {
            $result.CreatedResourceGroup.Name | Should -Be $result.ExpectedResourceGroup
            $result.CreatedResourceGroup.Location | Should -Be 'usgovvirginia'
        }
        if ($Mode -in @('ResourceGroupReadFailure', 'ResourceGroupCreateFailure')) {
            $result.Failure | Should -Match 'Fixture resource group .* denied'
            $result.SpecReads | Should -Be 0
        }
        elseif ($Mode -eq 'CollectionWrongLocation') {
            $result.Failure | Should -Match "is in 'westus2', not 'usgovvirginia'"
            $result.SpecReads | Should -Be 1
        }
        elseif ($Mode -eq 'VersionReadFailure') {
            $result.Failure | Should -Match 'Fixture version access denied'
        }
        elseif ($Mode -eq 'NonNumericVersion') {
            $result.Failure | Should -Match "Cannot select the latest numeric Template Spec version: 'release-preview'"
        }
        elseif ($Mode -eq 'Forbidden') {
            $result.Failure | Should -Match 'HTTP 403'
        }
        elseif ($Mode -eq 'RetryTooLarge') {
            $result.Failure | Should -Match 'TemplateSpecTooLarge'
        }
        else {
            $result.Failure | Should -BeNullOrEmpty
            $result.Output[0] | Should -BeExactly "Preparing Template Spec packages for 'usgovvirginia'..."
        }
        ($result.Output -join "`n") | Should -Not -Match '/subscriptions/|publication size check|Reserved safety margin|Filtered inline:'
        if (-not $result.Failure -and $ExpectedPuts -gt 0) {
            $lastPut = $result.RestCalls[-1]
            $segments = ($lastPut.Path -replace '\?.*$', '') -split '/'
            $checkedBytes = [Text.Encoding]::UTF8.GetByteCount($lastPut.Payload) + 16384
            $artifactCount = ($lastPut.Payload | ConvertFrom-Json -Depth 100).properties.linkedTemplates.Count
            $packaging = if ($artifactCount -gt 0) { "Deduplicated ($artifactCount linked)" } else { 'Inline' }
            $expected = "Published {0}/{1} | {2} | {3:N1}/2,000 KB checked; {4:N1} KB free." -f $segments[-3], $segments[-1], $packaging, ($checkedBytes / 1000), ((2000000 - $checkedBytes) / 1000)
            $summaries = @($result.Output | Where-Object { $_ -like 'Published * | *' })
            $summaries.Count | Should -Be 1
            $summaries[0] | Should -BeExactly $expected
        }
        if ($ExpectedPuts -eq 2) {
            $parent = $result.RestCalls[0].Payload | ConvertFrom-Json
            $version = $result.RestCalls[1].Payload | ConvertFrom-Json
            $version.properties.linkedTemplates.Count | Should -Be 0
            $version.properties.mainTemplate.languageVersion | Should -Be '2.0'
            $result.RestCalls[1].Path | Should -Match '-dedup-test/versions/'
            $result.RestCalls[1].Path | Should -Match '^/subscriptions/'
            $result.RestCalls[1].Path | Should -Match ([regex]::Escape("/resourceGroups/$($result.ExpectedResourceGroup)/"))
            if ($Mode -in @('Existing', 'CollectionExisting')) {
                $parent.tags.owner | Should -Be 'preserved'
                $result.RestCalls[1].Path | Should -Match '/versions/5.0.0\?'
                $result.SpecReads | Should -Be 2
            }
            if ($ExpectedPuts -eq 3) {
                $inline = $result.RestCalls[1].Payload | ConvertFrom-Json
                $linked = $result.RestCalls[2].Payload | ConvertFrom-Json
                $inline.properties.linkedTemplates.Count | Should -Be 0
                $linked.properties.linkedTemplates.Count | Should -Be 28
                $result.RestCalls[2].Path | Should -Be $result.RestCalls[1].Path
                $linked.properties.uiFormDefinition | ConvertTo-Json -Depth 100 -Compress |
                    Should -Be ($inline.properties.uiFormDefinition | ConvertTo-Json -Depth 100 -Compress)
            }
            if ($Mode -eq 'EmptyVersions') {
                $parent.tags.owner | Should -Be 'preserved'
                $result.RestCalls[1].Path | Should -Match '/versions/1.0.0\?'
            }
            if ($Mode -eq 'CollectionMissing') {
                $parent.tags | Should -BeNullOrEmpty
                $result.RestCalls[1].Path | Should -Match '/versions/1.0.0\?'
                $result.SpecReads | Should -Be 1
            }
        }
        if ($Mode -like 'WhatIf*') {
            ($result.Output -join "`n") | Should -Match 'WhatIf complete. No resources were created or published.'
            ($result.Output -join "`n") | Should -Match 'Preview [^/]+/1\.0\.0 \| Inline \| [\d,]+\.\d/2,000 KB checked; [\d,]+\.\d KB free\.'
            ($result.Output -join "`n") | Should -Not -Match '(?m)^Published '
        }
        if ($Mode -eq 'WhatIfMissing') {
            $result.SpecReads | Should -Be 0
        }
    }
}
