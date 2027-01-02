Describe 'Office Outlook managed add-in policies' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $officePath = Join-Path $repoRoot 'customer-examples\artifacts\Configure-Office365Policy\Configure-Office365.ps1'
        $ast = [Management.Automation.Language.Parser]::ParseFile($officePath, [ref]$null, [ref]$null)
        foreach ($definition in $ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false) |
            Where-Object Name -In @('Read-PRegFile', 'Write-PRegFile', 'Set-PRegEntry')) {
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $addinKey = 'Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency\AddinList'
        $resiliencyKey = 'Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency'
        function Invoke-OfficeFixture {
            param([hashtable]$Options = @{})
            & $officePath -AutomaticUpdates Unchanged -EmailCacheTime Unchanged -CalendarWindowScope Unchanged @Options
        }
    }

    BeforeEach {
        $savedEnvironment = @{}
        foreach ($name in @('SystemRoot', 'WINDIR', 'TEMP')) {
            $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $env:SystemRoot = Join-Path $fixtureRoot 'Windows'
        $env:WINDIR = $env:SystemRoot
        $env:TEMP = Join-Path $fixtureRoot 'Temp'
        $null = New-Item -Path (Join-Path $env:SystemRoot 'Logs'), $env:TEMP -ItemType Directory -Force
        $userPolicy = Join-Path $env:SystemRoot 'System32\GroupPolicy\User\Registry.pol'
        $entries = [Collections.Generic.List[hashtable]]::new()
        Set-PRegEntry $entries $addinKey '**DelVals.' 1 ([Text.Encoding]::Unicode.GetBytes(" `0"))
        Set-PRegEntry $entries $addinKey 'Vendor.Stale' 1 ([Text.Encoding]::Unicode.GetBytes("2`0"))
        Set-PRegEntry $entries $addinKey 'policyon' 4 ([BitConverter]::GetBytes([uint32]1))
        Set-PRegEntry $entries $resiliencyKey 'restricttolist' 4 ([BitConverter]::GetBytes([uint32]1))
        Set-PRegEntry $entries 'Software\Other' 'Preserve' 4 ([BitConverter]::GetBytes([uint32]42))
        Write-PRegFile $userPolicy $entries
    }

    AfterEach {
        foreach ($name in $savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name])
        }
    }

    It 'parses and contains only ASCII' {
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($officePath, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        (Get-Content -LiteralPath $officePath) | Where-Object { $_ -match '[^\x00-\x7E]' } | Should -BeNullOrEmpty
    }

    It 'matches bundled ADMX and ADML for both User policies and records the policyon conflict' {
        $templateRoot = Join-Path (Split-Path $officePath) 'AdminTemplates'
        [xml]$admx = Get-Content (Join-Path $templateRoot 'outlk16.admx') -Raw
        [xml]$adml = Get-Content (Join-Path $templateRoot 'en-us\outlk16.adml') -Raw
        $managed = $admx.policyDefinitions.policies.policy | Where-Object name -eq 'L_ListOfManagedAddins'
        $managed.class | Should -Be 'User'
        $managed.key | Should -Be $addinKey
        $managed.enabledList.item.valueName | Should -Be 'policyon'
        $managed.enabledList.item.value.decimal.value | Should -Be '1'
        $managed.elements.list.explicitValue | Should -Be 'true'
        $block = $admx.policyDefinitions.policies.policy | Where-Object name -eq 'L_BlockAllUnmanagedAddins'
        $block.class | Should -Be 'User'
        $block.key | Should -Be $resiliencyKey
        $block.valueName | Should -Be 'restricttolist'
        $block.enabledValue.decimal.value | Should -Be '1'
        $block.disabledValue.decimal.value | Should -Be '0'
        $adml.policyDefinitionResources.resources.stringTable.string.id | Should -Contain 'L_ListOfManagedAddinsExplainText'
        $adml.policyDefinitionResources.resources.stringTable.string.id | Should -Contain 'L_BlockAllUnmanagedAddinsExplainText'
    }

    It 'preserves both policies when omitted, empty or explicitly Unchanged' -TestCases @(
        @{ Options = @{} }
        @{ Options = @{ OutlookManagedAddins = @(); OutlookAlwaysEnabledAddins = @() } }
        @{ Options = @{ OutlookManagedAddinsState = 'Unchanged'; OutlookBlockUnmanagedAddins = 'Unchanged' } }
    ) {
        param($Options)
        $before = Read-PRegFile $userPolicy
        Invoke-OfficeFixture $Options
        $actual = Read-PRegFile $userPolicy
        foreach ($key in @($addinKey, $resiliencyKey)) {
            $expectedBytes = @($before | Where-Object Key -EQ $key | ForEach-Object { "$($_.Name):$($_.Type):$([Convert]::ToBase64String($_.Data))" })
            $actualBytes = @($actual | Where-Object Key -EQ $key | ForEach-Object { "$($_.Name):$($_.Type):$([Convert]::ToBase64String($_.Data))" })
            $actualBytes | Should -Be $expectedBytes
        }
    }

    It 'replaces the list with ordered delete-all and strings 0, 1, 2, without policyon' {
        Invoke-OfficeFixture @{ OutlookManagedAddins = @(@{'Vendor.Required'=1}, @{'Vendor.Blocked'='0'}, @{'Vendor.Optional'=2}) }
        $actual = Read-PRegFile $userPolicy
        $list = @($actual | Where-Object Key -EQ $addinKey)
        $list.Count | Should -Be 4
        $list[0].Name | Should -Be '**DelVals.'
        $list[0].Type | Should -Be 1
        [Text.Encoding]::Unicode.GetString($list[0].Data) | Should -BeExactly " `0"
        foreach ($pair in @(@{Name='Vendor.Required';Value='1'}, @{Name='Vendor.Blocked';Value='0'}, @{Name='Vendor.Optional';Value='2'})) {
            $entry = $list | Where-Object Name -EQ $pair.Name
            $entry.Type | Should -Be 1
            [Text.Encoding]::Unicode.GetString($entry.Data) | Should -BeExactly "$($pair.Value)`0"
        }
        @($actual | Where-Object { $_.Key -eq $resiliencyKey -and $_.Name -eq 'restricttolist' }).Count | Should -Be 1
        @($actual | Where-Object Name -EQ 'Preserve').Count | Should -Be 1
        Invoke-OfficeFixture @{ OutlookManagedAddins = @(@{'Vendor.Replacement'=2}) }
        $actual = Read-PRegFile $userPolicy
        @($actual | Where-Object Key -EQ $addinKey).Name | Should -Be @('**DelVals.', 'Vendor.Replacement')
    }

    It 'retains the legacy all-enabled input as a replacement shortcut' {
        Invoke-OfficeFixture @{ OutlookAlwaysEnabledAddins = @('Vendor.Required') }
        $actual = Read-PRegFile $userPolicy
        $list = @($actual | Where-Object Key -EQ $addinKey)
        $list.Name | Should -Be @('**DelVals.', 'Vendor.Required')
        [Text.Encoding]::Unicode.GetString($list[1].Data) | Should -BeExactly "1`0"
    }

    It 'distinguishes Disabled from NotConfigured and can re-enable after either' -TestCases @(
        @{ State = 'Disabled'; ExpectedNames = @('**DelVals.') }
        @{ State = 'NotConfigured'; ExpectedNames = @() }
    ) {
        param($State, $ExpectedNames)
        Invoke-OfficeFixture @{ OutlookManagedAddinsState = $State }
        $actual = Read-PRegFile $userPolicy
        $list = @($actual | Where-Object Key -EQ $addinKey)
        $list.Count | Should -Be $ExpectedNames.Count
        if ($ExpectedNames.Count) { $list[0].Name | Should -Be $ExpectedNames[0] }
        @($actual | Where-Object Name -EQ 'restricttolist').Count | Should -Be 1
        @($actual | Where-Object Name -EQ 'Preserve').Count | Should -Be 1
        Invoke-OfficeFixture @{ OutlookManagedAddins = @(@{'Vendor.Required'=1}) }
        $actual = Read-PRegFile $userPolicy
        @($actual | Where-Object Key -EQ $addinKey).Name | Should -Be @('**DelVals.', 'Vendor.Required')
    }

    It 'writes only the independent User block policy for <State>' -TestCases @(
        @{ State = 'Enabled'; ExpectedName = 'restricttolist'; Value = 1 }
        @{ State = 'Disabled'; ExpectedName = 'restricttolist'; Value = 0 }
        @{ State = 'NotConfigured'; ExpectedName = '**Del.restricttolist'; Value = $null }
    ) {
        param($State, $ExpectedName, $Value)
        Invoke-OfficeFixture @{ OutlookBlockUnmanagedAddins = $State }
        $actual = Read-PRegFile $userPolicy
        $block = @($actual | Where-Object Key -EQ $resiliencyKey)
        $block.Count | Should -Be 1
        $block[0].Name | Should -Be $ExpectedName
        if ($null -ne $Value) {
            $block[0].Type | Should -Be 4
            [BitConverter]::ToUInt32($block[0].Data, 0) | Should -Be $Value
        }
        @($actual | Where-Object Key -EQ $addinKey).Count | Should -Be 3
        $machine = Read-PRegFile (Join-Path $env:SystemRoot 'System32\GroupPolicy\Machine\Registry.pol')
        @($machine | Where-Object { $_.Key -match 'Outlook\\Resiliency' }).Count | Should -Be 0
    }

    It 'rejects malformed entries and conflicting inputs before any writes' -TestCases @(
        @{ Options = @{ OutlookManagedAddins = @(@{}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=1;'B'=2}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{' A'=1}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A\B'=1}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'policyon'=1}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'**Del.A'=1}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=3}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=$true}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'='01'}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=$null}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=1}, @{'a'=2}) } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=1}); OutlookAlwaysEnabledAddins = @('B') } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=1}); OutlookManagedAddinsState = 'Disabled' } }
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=1}); OutlookManagedAddinsState = 'NotConfigured' } }
        @{ Options = @{ OutlookAlwaysEnabledAddins = @('A'); OutlookManagedAddinsState = 'Unchanged' } }
    ) {
        param($Options)
        $before = [IO.File]::ReadAllBytes($userPolicy)
        { Invoke-OfficeFixture $Options } | Should -Throw '*Outlook*'
        [IO.File]::ReadAllBytes($userPolicy) | Should -Be $before
        Test-Path (Join-Path $env:WINDIR 'PolicyDefinitions') | Should -BeFalse
    }

    It 'makes WhatIf write-free for configured lists and resets' -TestCases @(
        @{ Options = @{ OutlookManagedAddins = @(@{'A'=1}); OutlookBlockUnmanagedAddins = 'Enabled' } }
        @{ Options = @{ OutlookManagedAddinsState = 'Disabled' } }
        @{ Options = @{ OutlookManagedAddinsState = 'NotConfigured'; OutlookBlockUnmanagedAddins = 'NotConfigured' } }
    ) {
        param($Options)
        $before = [IO.File]::ReadAllBytes($userPolicy)
        $Options.WhatIf = $true
        Invoke-OfficeFixture $Options
        [IO.File]::ReadAllBytes($userPolicy) | Should -Be $before
        Test-Path (Join-Path $env:WINDIR 'PolicyDefinitions') | Should -BeFalse
        Test-Path (Join-Path $env:SystemRoot 'System32\GroupPolicy\gpt.ini') | Should -BeFalse
    }
}

Describe 'Bundled policy template packages' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $artifactsRoot = Join-Path $repoRoot 'customer-examples\artifacts'
        $inventory = Get-Content -LiteralPath (Join-Path $artifactsRoot 'policy-packages.json') -Raw | ConvertFrom-Json
    }

    It 'records an explicit archive allowlist and upstream provenance' {
        $inventory.schemaVersion | Should -Be 1
        $inventory.maximumArchiveBytes | Should -Be 25MB
        @($inventory.packages).Count | Should -BeGreaterThan 0
        @($inventory.packages.path | Sort-Object -Unique).Count | Should -Be @($inventory.packages).Count
        foreach ($package in $inventory.packages) {
            $package.publisher | Should -BeIn @('Microsoft Corporation', 'Google LLC')
            if ($package.path -like '*/AdminTemplates') {
                $package.repackaged | Should -BeTrue
                $package.sourceSha256 | Should -Match '^[A-Fa-f0-9]{64}$'
                if ($package.path -ne 'Configure-ChromePolicy/AdminTemplates') { $package.sourceLength | Should -BeLessOrEqual $inventory.maximumArchiveBytes }
                @($package.files).Count | Should -BeGreaterThan 0
            }
            else { $package.path | Should -Match '^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+\.(cab|zip)$' }
            $package.sourceUrl | Should -Match '^https://'
            $package.upstreamRevision | Should -Not -BeNullOrEmpty
            $package.acquiredOn | Should -Match '^\d{4}-\d{2}-\d{2}$'
            $package.sha256 | Should -Match '^[A-Fa-f0-9]{64}$'
            $package.repackaged | Should -BeOfType bool
        }
    }

    It 'keeps every approved archive within budget and matches its reviewed bytes' {
        foreach ($package in $inventory.packages) {
            $path = Join-Path $artifactsRoot $package.path
            if ($package.path -like '*/AdminTemplates') {
                $package.length | Should -BeLessOrEqual $inventory.maximumArchiveBytes
                ($package.files | Measure-Object length -Sum).Sum | Should -Be $package.length
                $actualPaths = @(Get-ChildItem -LiteralPath $path -File -Recurse -Force | ForEach-Object { [IO.Path]::GetRelativePath($path, $_.FullName).Replace('\', '/') })
                Compare-Object @($package.files.path) $actualPaths | Should -BeNullOrEmpty
                foreach ($entry in $package.files) {
                    $entry.path | Should -Not -Match '(^/|\\|(^|/)\.\.(/|$)|:)'
                    $entry.path | Should -Match '(?i)(^[^/]+\.admx$|^en-us/[^/]+\.adml$|^Notices/.*(licen[cs]e|eula|notice|copyright|copying).*\.(txt|rtf|htm|html|pdf)$)'
                    $file = Get-Item -LiteralPath (Join-Path $path $entry.path)
                    $file.Length | Should -Be $entry.length
                    (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash | Should -Be $entry.sha256
                }
                $manifestJson = ConvertTo-Json -InputObject @($package.files) -Depth 4 -Compress
                [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($manifestJson))) | Should -Be $package.sha256
                continue
            }
            $file = Get-Item -LiteralPath $path
            $file.Length | Should -BeGreaterThan 0
            $file.Length | Should -BeLessOrEqual $inventory.maximumArchiveBytes
            $file.Length | Should -Be $package.length
            (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash | Should -Be $package.sha256
        }
    }

    It 'preserves a redistribution notice with every approved package' {
        foreach ($package in $inventory.packages) {
            $package.license | Should -Not -BeNullOrEmpty
            $package.licenseUrl | Should -Match '^https://'
            $package.noticePath | Should -Match '^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+\.txt$'
            $notice = Get-Content -LiteralPath (Join-Path $artifactsRoot $package.noticePath) -Raw
            $notice | Should -Not -BeNullOrEmpty
            if ($package.license -eq 'MIT') {
                $notice | Should -Match 'Permission is hereby granted'
                $notice | Should -Match 'Copyright'
            }
            else {
                $package.redistributionApproval | Should -Not -BeNullOrEmpty
            }
        }
    }

    It 'records Chrome source and output hashes and retains the required English template dependencies' {
        $chrome = @($inventory.packages | Where-Object path -eq 'Configure-ChromePolicy/AdminTemplates')
        $chrome.Count | Should -Be 1
        $chrome[0].repackaged | Should -BeTrue
        $chrome[0].sourceSha256 | Should -Match '^[A-Fa-f0-9]{64}$'
        $chrome[0].sourceLength | Should -BeGreaterThan 0
        foreach ($required in @('chrome.admx', 'google.admx', 'en-us/chrome.adml', 'en-us/google.adml')) {
            Test-Path -LiteralPath (Join-Path $artifactsRoot "$($chrome[0].path)/$required") | Should -BeTrue
        }
    }

    It 'rejects tracked archives and installer binaries outside the approved allowlist' {
        $trackedFiles = @(git -C $repoRoot ls-files -- customer-examples/artifacts)
        $LASTEXITCODE | Should -Be 0
        $allowedPaths = @($inventory.packages | ForEach-Object { "customer-examples/artifacts/$($_.path)" })
        foreach ($path in $trackedFiles | Where-Object { [IO.Path]::GetExtension($_) -in @('.cab', '.zip', '.exe', '.dll', '.msi', '.msix', '.msixbundle', '.appx', '.appxbundle', '.7z') -and (Test-Path -LiteralPath (Join-Path $repoRoot $_)) }) {
            $path | Should -BeIn $allowedPaths
        }
    }
}

Describe 'Bundled artifact refresh automation' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $workflow = Get-Content (Join-Path $repoRoot '.github/workflows/refresh-bundled-artifacts.yml') -Raw
        $match = [regex]::Match($workflow, '(?ms)^      - name: Require redistribution approval\r?\n        run: \|\r?\n(?<body>.*?)(?=^      - name:)')
        if (-not $match.Success) { throw 'Cannot find the workflow approval step.' }
        $approvalStep = [scriptblock]::Create(($match.Groups['body'].Value -replace '(?m)^          ', ''))
    }

    BeforeEach {
        $savedEnvironment = @{}
        foreach ($name in @('EVENT_NAME', 'GITHUB_ENV', 'REDISTRIBUTION_APPROVED', 'APPROVAL_REFERENCE', 'APPROVER', 'STANDING_APPROVAL')) {
            $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $env:GITHUB_ENV = Join-Path $TestDrive "$([guid]::NewGuid()).env"
        $env:EVENT_NAME = 'schedule'
        $env:REDISTRIBUTION_APPROVED = 'false'
        $env:APPROVAL_REFERENCE = ''
        $env:APPROVER = 'reviewer'
        $env:STANDING_APPROVAL = ''
        Push-Location $repoRoot
    }

    AfterEach {
        Pop-Location
        foreach ($name in $savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name])
        }
    }

    It 'refreshes every template family through one shared script call' {
        [regex]::Matches($workflow, '& tools/Update-RepositoryArtifactSnapshots\.ps1').Count | Should -Be 1
        $workflow | Should -Not -Match 'New-ChromePolicyPackage\.ps1|Build English Chrome'
        $scriptAst = [Management.Automation.Language.Parser]::ParseFile(
            (Join-Path $repoRoot 'tools/Update-RepositoryArtifactSnapshots.ps1'), [ref]$null, [ref]$null)
        $defaults = ($scriptAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'PackageNames' }).DefaultValue.SafeGetValue()
        foreach ($name in @('AVD', 'Edge', 'Chrome', 'Office')) { $defaults | Should -Contain $name }
        $stagedPaths = [regex]::Match($workflow, '(?m)^\s+git add --[^\r\n]+').Value
        $stagedPaths | Should -Match 'customer-examples/artifacts/policy-packages\.json'
        $stagedPaths | Should -Match 'deployments/shared/data/prerequisite-packages\.json'
    }

    It 'checks weekly on Monday and retains manual dispatch' {
        $workflow | Should -Match "cron: '23 6 \* \* 1'"
        $workflow | Should -Match 'workflow_dispatch:'
    }

    It 'routes scheduled emulation through the standing-approval path without requiring manual approval inputs' {
        $workflow | Should -Match '(?ms)emulate_schedule:\r?\n\s+description: [^\r\n]+\r?\n\s+type: boolean\r?\n\s+default: false'
        $workflow | Should -Match ([regex]::Escape("EVENT_NAME: " + '${{ inputs.emulate_schedule && ''schedule'' || github.event_name }}'))
        foreach ($inputName in @('redistribution_approved', 'approval_reference')) {
            $workflow | Should -Match "(?ms)${inputName}:\r?\n\s+description: [^\r\n]+\r?\n\s+type: [^\r\n]+\r?\n\s+required: false"
        }
    }

    It 'omits the full template download but keeps the Chrome application installer' {
        $downloads = Get-Content 'customer-examples/parameters/imageManagement/downloads.json' -Raw | ConvertFrom-Json
        $downloads.PSObject.Properties.Name | Should -Not -Contain 'ChromeEnterpriseAdministrativeTemplates'
        $downloads.GoogleChromeEnterprise.DestinationFileName | Should -Be 'GoogleChromeEnterprise.msi'
        @($downloads.PSObject.Properties.Value.DownloadUrl) | Should -Not -Contain 'https://dl.google.com/dl/edgedl/chrome/policy/policy_templates.zip'
    }

    It 'uses the explicit standing approval for unattended refreshes' {
        $expected = 'Legal approval record 123 covering all bundled packages'
        $env:STANDING_APPROVAL = $expected
        & $approvalStep
        (Get-Content $env:GITHUB_ENV -Raw).Trim() | Should -Be "PACKAGE_APPROVAL=$expected"
    }

    It 'rejects scheduled refreshes without an explicit standing approval' {
        { & $approvalStep } | Should -Throw '*ARTIFACT_REDISTRIBUTION_APPROVAL standing approval*'
    }

    It 'still requires explicit approval for manual refreshes' {
        $env:EVENT_NAME = 'workflow_dispatch'
        { & $approvalStep } | Should -Throw '*approval with a reference is required*'
        $env:REDISTRIBUTION_APPROVED = 'true'
        $env:APPROVAL_REFERENCE = 'Approved in issue 123'
        & $approvalStep
        (Get-Content $env:GITHUB_ENV -Raw).Trim() | Should -Be 'PACKAGE_APPROVAL=reviewer: Approved in issue 123'
    }

    It 'rejects multiline approval references before exporting environment variables' {
        $env:EVENT_NAME = 'workflow_dispatch'
        $env:REDISTRIBUTION_APPROVED = 'true'
        $env:APPROVAL_REFERENCE = "approval`nOTHER=value"
        { & $approvalStep } | Should -Throw '*single line*'
        Test-Path $env:GITHUB_ENV | Should -BeFalse
    }
}

Describe 'English-only policy template folder builder' {
    BeforeAll {
        $folderBuilder = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools/New-PolicyTemplateSnapshot.ps1'
    }
    BeforeEach {
        $source = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path "$source/en-us","$source/fr-fr" -ItemType Directory -Force
        foreach ($name in @('chrome', 'google')) {
            Set-Content "$source/$name.admx" '<policyDefinitions />'
            Set-Content "$source/en-us/$name.adml" '<policyDefinitionResources />'
            Set-Content "$source/fr-fr/$name.adml" 'Other language'
        }
        Set-Content "$source/LICENSE.txt" 'Vendor license fixture'
        Set-Content "$source/LICENSE.exe" 'Not a notice document'
        Set-Content "$source/setup.dll" 'Not a policy template'
    }
    It 'keeps templates, English resources and vendor notices with deterministic file hashes' {
        $first = & $folderBuilder -TemplateDirectory $source -OutputPath $destination -RequiredTemplates chrome.admx,google.admx
        $first.FileCount | Should -Be 5
        Test-Path "$destination/en-us/chrome.adml" | Should -BeTrue
        Test-Path "$destination/fr-fr" | Should -BeFalse
        Test-Path "$destination/setup.dll" | Should -BeFalse
        Test-Path "$destination/Notices/LICENSE.exe" | Should -BeFalse
        (Get-Content "$destination/Notices/LICENSE.txt" -Raw) | Should -Match 'Vendor license fixture'
        $second = & $folderBuilder -TemplateDirectory $source -OutputPath $destination -RequiredTemplates chrome.admx,google.admx
        $second.Sha256 | Should -Be $first.Sha256
    }
    It 'rejects missing English dependencies without replacing an approved folder' {
        $null = New-Item $destination -ItemType Directory
        Set-Content "$destination/approved.txt" 'Previous snapshot'
        Remove-Item "$source/en-us/google.adml"
        { & $folderBuilder -TemplateDirectory $source -OutputPath $destination } | Should -Throw '*Missing matching English ADML*'
        (Get-Content "$destination/approved.txt" -Raw) | Should -Match 'Previous snapshot'
    }
    It 'rejects malformed template XML' {
        Set-Content "$source/chrome.admx" '<broken'
        { & $folderBuilder -TemplateDirectory $source -OutputPath $destination } | Should -Throw
        Test-Path $destination | Should -BeFalse
    }
    It 'reads ZIP sources without retaining other languages or binaries' {
        $archive = Join-Path $TestDrive "$([guid]::NewGuid()).zip"
        [IO.Compression.ZipFile]::CreateFromDirectory($source, $archive)
        $result = & $folderBuilder -SourceArchivePath $archive -OutputPath $destination -RequiredTemplates chrome.admx,google.admx
        $result.FileCount | Should -Be 5
        Test-Path "$destination/en-us/google.adml" | Should -BeTrue
        Test-Path "$destination/fr-fr" | Should -BeFalse
    }
    It 'enforces the selected file size budget' {
        { & $folderBuilder -TemplateDirectory $source -OutputPath $destination -MaximumBytes 1 } | Should -Throw '*package limit*'
        Test-Path $destination | Should -BeFalse
    }
}

Describe 'Chrome layout in the shared policy snapshot builder' {
    BeforeAll {
        $builder = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\New-PolicyTemplateSnapshot.ps1'
        function New-ChromeSourceArchive {
            param([switch]$OmitGoogle, [switch]$MalformedXml, [switch]$UnsafePath)
            $source = Join-Path $TestDrive "$([guid]::NewGuid()).zip"
            $files = [ordered]@{
                'VERSION' = "MAJOR=159`nMINOR=0`nBUILD=8154`nPATCH=59"
                'windows/admx/chrome.admx' = '<policyDefinitions />'
                'windows/admx/google.admx' = '<policyDefinitions />'
                'windows/admx/en-US/chrome.adml' = '<policyDefinitionResources />'
                'windows/admx/en-US/google.adml' = '<policyDefinitionResources />'
                'windows/admx/fr-FR/chrome.adml' = '<policyDefinitionResources />'
                'LICENSE.txt' = 'Upstream license fixture'
                'mac/policy.plist' = 'Not a Windows template'
                'windows/browser.exe' = 'Not a template'
                'LICENSE.exe' = 'Not a license document'
            }
            if ($OmitGoogle) { $files.Remove('windows/admx/google.admx') }
            if ($MalformedXml) { $files['windows/admx/chrome.admx'] = '<broken' }
            if ($UnsafePath) { $files['windows/admx/../bad.admx'] = '<policyDefinitions />' }
            $archive = [IO.Compression.ZipFile]::Open($source, [IO.Compression.ZipArchiveMode]::Create)
            try {
                foreach ($file in $files.GetEnumerator()) {
                    $writer = [IO.StreamWriter]::new($archive.CreateEntry($file.Key).Open())
                    try { $writer.Write($file.Value) } finally { $writer.Dispose() }
                }
            }
            finally { $archive.Dispose() }
            return $source
        }
    }

    It 'retains English Windows templates and vendor notices without VERSION or executables' {
        $source = New-ChromeSourceArchive
        $output = Join-Path $TestDrive 'windows-only.zip'
        $result = & $builder -SourceArchivePath $source -OutputPath $output -RequiredTemplates chrome.admx,google.admx
        $result.FileCount | Should -Be 5
        $result.Files.path | Should -Not -Contain 'VERSION'
        $result.Files.path | Should -Contain 'google.admx'
        $result.Files.path | Should -Contain 'en-us/google.adml'
        $result.Files.path | Should -Not -Contain 'windows/admx/fr-FR/chrome.adml'
        $result.Files.path | Should -Contain 'Notices/LICENSE.txt'
        $result.Files.path | Should -Not -Contain 'mac/policy.plist'
        $result.Files.path | Should -Not -Contain 'windows/browser.exe'
        $result.Files.path | Should -Not -Contain 'LICENSE.exe'
        foreach ($entry in $result.Files) { (Get-FileHash (Join-Path $output $entry.path)).Hash | Should -Be $entry.sha256 }
    }

    It 'produces deterministic packages from the same upstream archive' {
        $source = New-ChromeSourceArchive
        $first = & $builder -SourceArchivePath $source -OutputPath (Join-Path $TestDrive 'first.zip') -RequiredTemplates chrome.admx,google.admx
        $second = & $builder -SourceArchivePath $source -OutputPath (Join-Path $TestDrive 'second.zip') -RequiredTemplates chrome.admx,google.admx
        $first.Sha256 | Should -Be $second.Sha256
    }

    It 'rejects missing dependencies without overwriting an approved output' {
        $source = New-ChromeSourceArchive -OmitGoogle
        $output = Join-Path $TestDrive 'approved.zip'
        $null = New-Item -Path $output -ItemType Directory
        Set-Content -LiteralPath (Join-Path $output 'approved.txt') -Value 'approved package'
        { & $builder -SourceArchivePath $source -OutputPath $output -RequiredTemplates chrome.admx,google.admx } | Should -Throw '*dependency is missing*'
        (Get-Content (Join-Path $output 'approved.txt') -Raw).Trim() | Should -Be 'approved package'
    }

    It 'rejects oversized output without overwriting an approved package' {
        $source = New-ChromeSourceArchive
        $output = Join-Path $TestDrive 'size-approved.zip'
        $null = New-Item -Path $output -ItemType Directory
        Set-Content -LiteralPath (Join-Path $output 'approved.txt') -Value 'approved package'
        Mock Get-Item { [pscustomobject]@{ Length = 26MB } } -ParameterFilter {
            $LiteralPath -like '*FederalAVD-PolicySource-*chrome.admx'
        }
        { & $builder -SourceArchivePath $source -OutputPath $output -RequiredTemplates chrome.admx,google.admx } | Should -Throw '*25 MiB*'
        (Get-Content (Join-Path $output 'approved.txt') -Raw).Trim() | Should -Be 'approved package'
    }

    It 'rejects malformed template XML' {
        $source = New-ChromeSourceArchive -MalformedXml
        { & $builder -SourceArchivePath $source -OutputPath (Join-Path $TestDrive 'bad-xml.zip') -RequiredTemplates chrome.admx,google.admx } | Should -Throw
    }

    It 'rejects traversal paths in the upstream archive' {
        $source = New-ChromeSourceArchive -UnsafePath
        { & $builder -SourceArchivePath $source -OutputPath (Join-Path $TestDrive 'unsafe.zip') -RequiredTemplates chrome.admx,google.admx } | Should -Throw '*Unsafe upstream archive path*'
    }
}

Describe 'Office pre-extracted templates' {
    BeforeAll {
        $artifactPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples/artifacts/Configure-Office365Policy/Configure-Office365.ps1'
        $artifactText = Get-Content -LiteralPath $artifactPath -Raw
        $parseErrors = $null
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($artifactPath, [ref]$null, [ref]$parseErrors)
        if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
        $definition = $artifactAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Copy-AdministrativeTemplates' }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        function Write-Log { param($Category, $Message) }
    }

    It 'embeds the identical template copy function in all four standalone scripts' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        foreach ($relativePath in @(
            'Configure-Office365Policy/Configure-Office365.ps1',
            'Configure-EdgePolicy/Configure-EdgePolicy.ps1',
            'Configure-ChromePolicy/Configure-ChromePolicy.ps1',
            'Configure-AVDSessionHostPolicy/Configure-AVDSessionHostPolicy.ps1'
        )) {
            $path = Join-Path $repoRoot "customer-examples/artifacts/$relativePath"
            $parseErrors = $null
            $ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$parseErrors)
            $parseErrors | Should -BeNullOrEmpty
            $copyFunction = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Copy-AdministrativeTemplates' }, $true)
            $copyFunction | Should -Not -BeNullOrEmpty
            $copyFunction.Extent.Text | Should -BeExactly $definition.Extent.Text
        }
    }

    It 'copies ADMX and English ADML from the staged tree without copying other content' {
        $source = Join-Path $TestDrive 'AdminTemplates'
        $destination = Join-Path $TestDrive 'PolicyDefinitions'
        $null = New-Item -Path "$source/en-us","$source/fr-fr" -ItemType Directory -Force
        Set-Content "$source/office16.admx" '<policyDefinitions />'
        Set-Content "$source/outlk16.admx" '<policyDefinitions />'
        Set-Content "$source/en-us/office16.adml" '<policyDefinitionResources />'
        Set-Content "$source/en-us/outlk16.adml" '<policyDefinitionResources />'
        Set-Content "$source/fr-fr/office16.adml" 'French fixture'
        Set-Content "$source/vendor-notice.txt" 'Microsoft fixture'
        Copy-AdministrativeTemplates -TemplateRoot $source -PolicyDefinitionsRoot $destination
        (Get-Content "$destination/office16.admx" -Raw).Trim() | Should -Be '<policyDefinitions />'
        Test-Path "$destination/outlk16.admx" | Should -BeTrue
        Test-Path "$destination/en-us/office16.adml" | Should -BeTrue
        Test-Path "$destination/fr-fr" | Should -BeFalse
        Test-Path "$destination/vendor-notice.txt" | Should -BeFalse
    }

    It 'fails before copying when the staged tree is absent' {
        $destination = Join-Path $TestDrive 'no-staged-templates'
        { Copy-AdministrativeTemplates -TemplateRoot (Join-Path $TestDrive 'missing') -PolicyDefinitionsRoot $destination } | Should -Throw
        Test-Path $destination | Should -BeFalse
    }

    It 'does not download or self-extract templates at image-build runtime' {
        $initialization = $artifactText.Substring($artifactText.IndexOf('#region Initialization'))
        $initialization | Should -Match "Join-Path \`$PSScriptRoot 'AdminTemplates'"
        $initialization | Should -Not -Match 'Start-Process|Get-InternetUrl|Get-InternetFile|/extract:'
    }
}

Describe 'Browser staged template copying' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        foreach ($browser in @('Edge', 'Chrome')) {
            $path = Join-Path $repoRoot "customer-examples/artifacts/Configure-${browser}Policy/Configure-${browser}Policy.ps1"
            $errors = $null
            $ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errors)
            if ($errors.Count) { throw ($errors | Out-String) }
            $functionName = 'Copy-AdministrativeTemplates'
            $definition = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName }, $true)
            . ([scriptblock]::Create($definition.Extent.Text))
        }
    }
    It 'copies the actual staged <Browser> templates and English resources' -TestCases @(@{ Browser = 'Edge'; Template = 'msedge' }, @{ Browser = 'Chrome'; Template = 'chrome' }) {
        param($Browser, $Template)
        $source = Join-Path $repoRoot "customer-examples/artifacts/Configure-${Browser}Policy/AdminTemplates"
        $destination = Join-Path $TestDrive "$Browser-installed"
        Copy-AdministrativeTemplates -TemplateRoot $source -PolicyDefinitionsRoot $destination
        Test-Path "$destination/$Template.admx" | Should -BeTrue
        Test-Path "$destination/en-us/$Template.adml" | Should -BeTrue
        @(Get-ChildItem $destination -Directory).Name | Should -Be 'en-us'
        Test-Path "$destination/Notices" | Should -BeFalse
    }
    It 'fails before copying when the <Browser> template folder is absent' -TestCases @(@{ Browser = 'Edge' }, @{ Browser = 'Chrome' }) {
        param($Browser)
        $destination = Join-Path $TestDrive "$Browser-incomplete"
        { Copy-AdministrativeTemplates -TemplateRoot (Join-Path $TestDrive 'missing') -PolicyDefinitionsRoot $destination } | Should -Throw
        Test-Path $destination | Should -BeFalse
    }
}

Describe 'AVD administrative template routing' {
    BeforeAll {
        $artifactPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples\artifacts\Configure-AVDSessionHostPolicy\Configure-AVDSessionHostPolicy.ps1'
        $tokens = $null
        $parseErrors = $null
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($artifactPath, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
        foreach ($definition in $artifactAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] }) {
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $PolicyKey = 'Software\Policies\Microsoft\Windows NT\Terminal Services'
        $Utf16 = [Text.Encoding]::Unicode
        $TemplateCabName = 'AVDGPTemplate.cab'
    }

    BeforeEach {
        $PolicyDefinitionsRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $PolicyDefinitionsRoot -ItemType Directory
        $script:SupportedPolicyValues = @{}
        $script:PolicyEntriesChanged = $false
        $entries = [Collections.Generic.List[hashtable]]::new()
        Mock Write-Log {}
        Mock New-Item {} -ParameterFilter { $Path -like 'HKLM:*' }
        Mock New-ItemProperty {}
        Mock Remove-ItemProperty {}
        Mock Get-ItemProperty { [pscustomobject]@{} }
        Mock Test-Path { $false } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
        Mock Invoke-WebRequest { throw 'Unexpected network request' }
    }

    It 'leaves policy and firewall settings untouched when no policy parameters are specified' {
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            Mock Get-NetFirewallRule { throw 'Unexpected firewall access' }
            $groupPolicyPath = Join-Path $TestDrive 'UnspecifiedGroupPolicy'
            & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot $groupPolicyPath
            Test-Path -LiteralPath (Join-Path $groupPolicyPath 'Machine/Registry.pol') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $groupPolicyPath 'gpt.ini') | Should -BeFalse
            Should -Invoke New-ItemProperty -Exactly -Times 0
            Should -Invoke Remove-ItemProperty -Exactly -Times 0
            Should -Invoke Get-NetFirewallRule -Exactly -Times 0
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'sets and explicitly removes <Parameter> without changing omitted policies' -TestCases @(
        @{ Parameter = 'MaxIdleTime'; Setting = '1 Hour'; Name = 'MaxIdleTime'; Data = 3600000 },
        @{ Parameter = 'MaxConnectionTime'; Setting = '2 Hours'; Name = 'MaxConnectionTime'; Data = 7200000 },
        @{ Parameter = 'MaxDisconnectionTime'; Setting = '3 Hours'; Name = 'MaxDisconnectionTime'; Data = 10800000 },
        @{ Parameter = 'EndSessionOnLimit'; Setting = 'Enabled'; Name = 'fResetBroken'; Data = 1 },
        @{ Parameter = 'DisconnectOnLockMsIdentity'; Setting = 'Disabled'; Name = 'fDisconnectOnLockMicrosoftIdentity'; Data = 0 },
        @{ Parameter = 'DisconnectOnLockLegacy'; Setting = 'Enabled'; Name = 'fDisconnectOnLockLegacy'; Data = 1 },
        @{ Parameter = 'TimeZoneRedirection'; Setting = 'Enabled'; Name = 'fEnableTimeZoneRedirection'; Data = 1 },
        @{ Parameter = 'RemoteAppShell'; Setting = 'Enabled'; Name = 'UseShellAppRuntimeRemoteApp'; Data = 1 },
        @{ Parameter = 'NetworkLevelAuthentication'; Setting = 'Enabled'; Name = 'UserAuthentication'; Data = 1 },
        @{ Parameter = 'H264HardwareEncoding'; Setting = 'Enabled'; Name = 'AVCHardwareEncodePreferred'; Data = 1 },
        @{ Parameter = 'Avc444Mode'; Setting = 'Enabled'; Name = 'AVC444ModePreferred'; Data = 1 },
        @{ Parameter = 'HardwareGraphicsAdapter'; Setting = 'Enabled'; Name = 'bEnumerateHWBeforeSW'; Data = 1 }
    ) {
        param($Parameter, $Setting, $Name, $Data)
        $template = '<policyDefinitions><policies><policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services"><elements><enum valueName="{0}"><item><value><decimal value="{1}" /></value></item></enum></elements></policy></policies></policyDefinitions>' -f $Name, $Data
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'TerminalServer.admx') -Value $template
        $groupPolicyPath = Join-Path $TestDrive "$Parameter-GroupPolicy"
        $policyPath = Join-Path $groupPolicyPath 'Machine/Registry.pol'
        $entries.Add(@{ Key = $PolicyKey; Name = 'directUDP'; Type = [uint32]4; Data = [BitConverter]::GetBytes([uint32]2) })
        Write-PolicyEntries -Entries $entries -Path $policyPath
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            $arguments = @{ PolicyDefinitionsRoot = $PolicyDefinitionsRoot; GroupPolicyRoot = $groupPolicyPath }
            $arguments[$Parameter] = $Setting
            & $artifactPath @arguments
            $writtenEntries = Read-PolicyEntries -Path $policyPath
            $writtenEntries.Count | Should -Be 2
            $configured = @($writtenEntries | Where-Object Name -eq $Name)
            $configured.Count | Should -Be 1
            $configured[0].Type | Should -Be 4
            [BitConverter]::ToUInt32($configured[0].Data, 0) | Should -Be $Data
            $arguments[$Parameter] = 'NotConfigured'
            & $artifactPath @arguments
            $writtenEntries = Read-PolicyEntries -Path $policyPath
            $writtenEntries.Count | Should -Be 2
            @($writtenEntries | Where-Object Name -eq $Name).Count | Should -Be 0
            @($writtenEntries | Where-Object Name -eq "**Del.$Name").Count | Should -Be 1
            [BitConverter]::ToUInt32(@($writtenEntries | Where-Object Name -eq 'directUDP')[0].Data, 0) | Should -Be 2
            Should -Invoke New-ItemProperty -Exactly -Times 0
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'distinguishes an explicit unlimited timeout from removing the policy' {
        Get-SessionTimeoutValue -State 'Never' | Should -Be 0
        Get-SessionTimeoutValue -State 'NotConfigured' | Should -BeNullOrEmpty
        Get-SessionTimeoutValue -State '5 Days' | Should -Be 432000000
    }

    It 'writes and removes RemoteAppLogoffTimeLimit as a non-ADMX direct registry value' {
        $groupPolicyPath = Join-Path $TestDrive 'RemoteAppLogoffGroupPolicy'
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot $groupPolicyPath -RemoteAppLogoffTimeLimit '1 Hour'
            Should -Invoke New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $LiteralPath -eq 'HKLM:\Software\Policies\Microsoft\Windows NT\Terminal Services' -and
                $Name -eq 'RemoteAppLogoffTimeLimit' -and $Value -eq 3600000 -and $PropertyType -eq 'DWord'
            }
            Test-Path -LiteralPath (Join-Path $groupPolicyPath 'Machine/Registry.pol') | Should -BeFalse
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
            Mock Get-ItemProperty { [pscustomobject]@{ RemoteAppLogoffTimeLimit = 3600000 } }
            & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot $groupPolicyPath -RemoteAppLogoffTimeLimit NotConfigured
            Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $LiteralPath -eq 'HKLM:\Software\Policies\Microsoft\Windows NT\Terminal Services' -and
                $Name -eq 'RemoteAppLogoffTimeLimit'
            }
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'requires RemoteAppLogoffTimeLimit to be shorter than an explicit disconnected timeout' {
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            {
                & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot (Join-Path $TestDrive 'InvalidRemoteAppTimeout') `
                    -MaxDisconnectionTime '3 Hours' -RemoteAppLogoffTimeLimit '3 Hours'
            } | Should -Throw '*must be shorter*'
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'configures machine inactivity through secedit in seconds' {
        $temporaryRoot = Join-Path $TestDrive 'SecurityPolicy'
        $script:SecurityInfContent = $null
        Mock Start-Process {
            $argumentText = $ArgumentList -join ' '
            $match = [regex]::Match($argumentText, '/cfg\s+"([^"]+\.inf)"')
            if (-not $match.Success) { throw 'Missing secedit INF path.' }
            $script:SecurityInfContent = Get-Content -LiteralPath $match.Groups[1].Value -Raw
            [pscustomobject]@{ ExitCode = 0 }
        }
        Set-MachineInactivityLimitPolicy -State '15 Minutes' -TemporaryRoot $temporaryRoot
        $script:SecurityInfContent | Should -Match 'InactivityTimeoutSecs=4,900'
        Should -Invoke Start-Process -Exactly -Times 1 -ParameterFilter {
            $FilePath -eq 'secedit.exe' -and $ArgumentList -like '* /areas SECURITYPOLICY *'
        }
    }

    It 'maps <Parameter> redirection to the installed ADMX encoding' -TestCases @(
        @{ Parameter = 'DriveRedirection'; Name = 'fDisableCdm'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'PrinterRedirection'; Name = 'fDisableCpm'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'CameraRedirection'; Name = 'fDisableCameraRedir'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'AudioPlaybackRedirection'; Name = 'fDisableCam'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'AudioCaptureRedirection'; Name = 'fDisableAudioCapture'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'PnpDeviceRedirection'; Name = 'fDisablePNPRedir'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'ComPortRedirection'; Name = 'fDisableCcm'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'LptPortRedirection'; Name = 'fDisableLPT'; State = 'Blocked'; Data = 1 },
        @{ Parameter = 'SmartCardRedirection'; Name = 'fEnableSmartCard'; State = 'Blocked'; Data = 0 }
    ) {
        param($Parameter, $Name, $State, $Data)
        $template = '<policyDefinitions><policies><policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services" valueName="{0}"><enabledValue><decimal value="1" /></enabledValue><disabledValue><decimal value="0" /></disabledValue></policy></policies></policyDefinitions>' -f $Name
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'TerminalServer.admx') -Value $template
        (Get-Command -Name $artifactPath).Parameters.ContainsKey($Parameter) | Should -BeTrue
        $script:SupportedPolicyValues = Get-SupportedPolicyValues
        $script:SupportedPolicyValues.ContainsKey($Name) | Should -BeTrue
        Set-PolicyDwordEntry -Entries $entries -Name $Name -Value ([uint32]$Data)
        $entries.Count | Should -Be 1
        $entries[0].Name | Should -Be $Name
        [BitConverter]::ToUInt32($entries[0].Data, 0) | Should -Be $Data
    }

    It 'requires an explicit monitor count when enabling the monitor limit' {
        { & $artifactPath -MonitorLimit Enabled } | Should -Throw '*MaxMonitorCount is required*'
    }

    It 'requires width and height when enabling the display resolution limit' {
        { & $artifactPath -DisplayResolutionLimit Enabled -MaxDisplayWidth 5120 } | Should -Throw '*MaxDisplayWidth and MaxDisplayHeight are both required*'
    }

    It 'writes and removes the ADMX monitor limit policy' {
        $template = @'
<policyDefinitions><policies><policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services"><elements><decimal valueName="MaxMonitors" minValue="1" maxValue="16" /></elements></policy></policies></policyDefinitions>
'@
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'TerminalServer.admx') -Value $template
        $script:SupportedPolicyValues = Get-SupportedPolicyValues
        $script:SupportedPolicyValues.ContainsKey('MaxMonitors') | Should -BeTrue
        Set-PolicyDwordEntry -Entries $entries -Name MaxMonitors -Value 6
        $entries.Count | Should -Be 1
        [BitConverter]::ToUInt32($entries[0].Data, 0) | Should -Be 6
        Set-PolicyDwordEntry -Entries $entries -Name MaxMonitors -Value $null
        @($entries | Where-Object Name -eq 'MaxMonitors').Count | Should -Be 0
        @($entries | Where-Object Name -eq '**Del.MaxMonitors').Count | Should -Be 1
    }

    It 'writes and removes maximum display width and height together' {
        $template = @'
<policyDefinitions><policies><policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services"><elements><decimal valueName="MaxXResolution" minValue="640" maxValue="8192" /><decimal valueName="MaxYResolution" minValue="480" maxValue="8192" /></elements></policy></policies></policyDefinitions>
'@
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'TerminalServer.admx') -Value $template
        $script:SupportedPolicyValues = Get-SupportedPolicyValues
        $script:SupportedPolicyValues.ContainsKey('MaxXResolution') | Should -BeTrue
        $script:SupportedPolicyValues.ContainsKey('MaxYResolution') | Should -BeTrue
        Set-PolicyDwordEntry -Entries $entries -Name MaxXResolution -Value 5120
        Set-PolicyDwordEntry -Entries $entries -Name MaxYResolution -Value 2880
        [BitConverter]::ToUInt32((@($entries | Where-Object Name -eq 'MaxXResolution')[0]).Data, 0) | Should -Be 5120
        [BitConverter]::ToUInt32((@($entries | Where-Object Name -eq 'MaxYResolution')[0]).Data, 0) | Should -Be 2880
        Set-PolicyDwordEntry -Entries $entries -Name MaxXResolution -Value $null
        Set-PolicyDwordEntry -Entries $entries -Name MaxYResolution -Value $null
        @($entries | Where-Object Name -eq '**Del.MaxXResolution').Count | Should -Be 1
        @($entries | Where-Object Name -eq '**Del.MaxYResolution').Count | Should -Be 1
    }

    It 'uses the default Shortpath port and Any source only when the listener is enabled' {
        Mock Get-NetFirewallRule { $null }
        Mock New-NetFirewallRule {}
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot (Join-Path $TestDrive 'DefaultFirewall') -ManagedShortpathListener Enabled
            Should -Invoke New-NetFirewallRule -Exactly -Times 1 -ParameterFilter {
                $Name -eq 'AVD-DS-Shortpath-Managed-Networks-In-UDP' -and $LocalPort -eq 3390 -and ($RemoteAddress -join ',') -eq 'Any'
            }
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'exposes only compact clipboard choices for <Parameter>' -TestCases @(
        @{ Parameter = 'ServerToClientClipboard' },
        @{ Parameter = 'ClientToServerClipboard' }
    ) {
        param($Parameter)
        $attributes = (Get-Command -Name $artifactPath).Parameters[$Parameter].Attributes
        $choices = ($attributes | Where-Object { $_ -is [Management.Automation.ValidateSetAttribute] }).ValidValues
        ($choices -join ',') | Should -Be 'NotConfigured,Blocked,Text,TextImages,TextImagesRtf,TextImagesRtfHtml'
    }

    It 'derives clipboard policy for <Scenario> from only the two directional parameters' -TestCases @(
        @{ Scenario = 'plain text both ways'; Server = 'Text'; Client = 'Text'; Base = 0; ExpectedServer = 1; ExpectedClient = 1 },
        @{ Scenario = 'plain text and images both ways'; Server = 'TextImages'; Client = 'TextImages'; Base = 0; ExpectedServer = 2; ExpectedClient = 2 },
        @{ Scenario = 'plain text images and RTF both ways'; Server = 'TextImagesRtf'; Client = 'TextImagesRtf'; Base = 0; ExpectedServer = 3; ExpectedClient = 3 },
        @{ Scenario = 'plain text images RTF and HTML both ways'; Server = 'TextImagesRtfHtml'; Client = 'TextImagesRtfHtml'; Base = 0; ExpectedServer = 4; ExpectedClient = 4 },
        @{ Scenario = 'block both ways'; Server = 'Blocked'; Client = 'Blocked'; Base = 1; ExpectedServer = 0; ExpectedClient = 0 },
        @{ Scenario = 'reset outbound and block inbound'; Server = 'NotConfigured'; Client = 'Blocked'; Base = 0; ExpectedServer = $null; ExpectedClient = 0 },
        @{ Scenario = 'block outbound and reset inbound'; Server = 'Blocked'; Client = 'NotConfigured'; Base = 0; ExpectedServer = 0; ExpectedClient = $null },
        @{ Scenario = 'change only outbound'; Server = 'TextImages'; Client = $null; Base = 0; ExpectedServer = 2; ExpectedClient = 3 },
        @{ Scenario = 'reset only outbound'; Server = 'NotConfigured'; Client = $null; Base = 1; ExpectedServer = $null; ExpectedClient = 3 },
        @{ Scenario = 'reset all clipboard policies'; Server = 'NotConfigured'; Client = 'NotConfigured'; Base = $null; ExpectedServer = $null; ExpectedClient = $null }
    ) {
        param($Scenario, $Server, $Client, $Base, $ExpectedServer, $ExpectedClient)
        $policies = foreach ($name in @('fDisableClip', 'SCClipLevel', 'CSClipLevel')) {
            '<policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services" valueName="{0}"><enabledValue><decimal value="1" /></enabledValue></policy>' -f $name
        }
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'TerminalServer.admx') -Value ("<policyDefinitions><policies>$($policies -join '')</policies></policyDefinitions>")
        $groupPolicyPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $policyPath = Join-Path $groupPolicyPath 'Machine/Registry.pol'
        foreach ($seed in @(@{ Name = 'fDisableClip'; Data = 1 }, @{ Name = 'SCClipLevel'; Data = 2 }, @{ Name = 'CSClipLevel'; Data = 3 })) {
            $entries.Add(@{ Key = $PolicyKey; Name = $seed.Name; Type = [uint32]4; Data = [BitConverter]::GetBytes([uint32]$seed.Data) })
        }
        Write-PolicyEntries -Entries $entries -Path $policyPath
        $arguments = @{ PolicyDefinitionsRoot = $PolicyDefinitionsRoot; GroupPolicyRoot = $groupPolicyPath; ServerToClientClipboard = $Server }
        if ($Client) { $arguments.ClientToServerClipboard = $Client }
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            & $artifactPath @arguments
            $writtenEntries = Read-PolicyEntries -Path $policyPath
            $writtenEntries.Count | Should -Be 3
            $expectedValues = @{ fDisableClip = $Base; SCClipLevel = $ExpectedServer; CSClipLevel = $ExpectedClient }
            foreach ($name in $expectedValues.Keys) {
                if ($null -eq $expectedValues[$name]) {
                    @($writtenEntries | Where-Object Name -eq $name).Count | Should -Be 0
                    @($writtenEntries | Where-Object Name -eq "**Del.$name").Count | Should -Be 1
                }
                else {
                    $configured = @($writtenEntries | Where-Object Name -eq $name)
                    $configured.Count | Should -Be 1
                    [BitConverter]::ToUInt32($configured[0].Data, 0) | Should -Be $expectedValues[$name]
                }
            }
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'uses direct registry edits without creating GPO entries when no ADMX is installed' {
        $script:SupportedPolicyValues = Get-SupportedPolicyValues
        Set-PolicyDwordEntry -Entries $entries -Name 'directUDP' -Value 2
        $entries.Count | Should -Be 0
        $script:PolicyEntriesChanged | Should -BeFalse
        Should -Invoke New-ItemProperty -Exactly -Times 1 -ParameterFilter {
            $LiteralPath -eq 'HKLM:\Software\Policies\Microsoft\Windows NT\Terminal Services' -and
            $Name -eq 'directUDP' -and $Value -eq 2 -and $PropertyType -eq 'DWord' -and $Force
        }
    }

    It 'detects actual machine policy and option coverage rather than accepting a filename' {
        $template = @'
<policyDefinitions xmlns="http://schemas.microsoft.com/GroupPolicy/2006/07/PolicyDefinitions">
  <policies>
    <policy class="Machine" key="SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services" valueName="fUseUdpPortRedirector">
      <enabledValue><decimal value="1" /></enabledValue>
      <elements><decimal valueName="UdpRedirectorPort" /></elements>
    </policy>
    <policy class="User" key="Software\Policies\Microsoft\Windows NT\Terminal Services" valueName="directUDP"><enabledValue><decimal value="1" /></enabledValue></policy>
    <policy class="Machine" key="Software\Unrelated" valueName="relayUDP"><enabledValue><decimal value="1" /></enabledValue></policy>
    <policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services"><elements><text valueName="publicUDP" /></elements></policy>
    <policy class="Both" key="Software\Policies\Microsoft\Windows NT\Terminal Services"><elements><enum valueName="fEnableScreenCaptureProtect"><item><value><decimal value="1" /></value></item></enum></elements></policy>
  </policies>
</policyDefinitions>
'@
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'terminalserver-avd.admx') -Value $template
        $script:SupportedPolicyValues = Get-SupportedPolicyValues
        $script:SupportedPolicyValues.Count | Should -Be 3
        Set-PolicyDwordEntry -Entries $entries -Name 'fUseUdpPortRedirector' -Value 1
        Set-PolicyDwordEntry -Entries $entries -Name 'UdpRedirectorPort' -Value 3391
        Set-PolicyDwordEntry -Entries $entries -Name 'directUDP' -Value 2
        $entries.Count | Should -Be 2
        $entries[0].Key | Should -Be $PolicyKey
        $entries[0].Type | Should -Be 4
        [BitConverter]::ToUInt32($entries[1].Data, 0) | Should -Be 3391
        Should -Invoke New-ItemProperty -Exactly -Times 1 -ParameterFilter { $Name -eq 'directUDP' -and $Value -eq 2 }
    }

    It 'reads inbox clipboard definitions independently of the AVD template' {
        $template = '<policyDefinitions><policies><policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services" valueName="fDisableClip"><enabledValue><decimal value="1" /></enabledValue></policy></policies></policyDefinitions>'
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'TerminalServer.admx') -Value $template
        $script:SupportedPolicyValues = Get-SupportedPolicyValues
        $script:SupportedPolicyValues.ContainsKey('fDisableClip') | Should -BeTrue
        $script:SupportedPolicyValues.ContainsKey('SCClipLevel') | Should -BeFalse
        Set-PolicyDwordEntry -Entries $entries -Name 'fDisableClip' -Value $null
        $entries.Count | Should -Be 1
        $entries[0].Name | Should -Be '**Del.fDisableClip'
        Should -Invoke New-ItemProperty -Exactly -Times 0
    }

    It 'uses registry fallback for malformed templates and logs a warning' {
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'terminalserver-avd.admx') -Value '<broken'
        (Get-SupportedPolicyValues).Count | Should -Be 0
        Should -Invoke Write-Log -Times 1 -ParameterFilter { $Category -eq 'Warning' }
    }

    It 'removes stale managed policy values and deletion markers when switching to registry edits' {
        $entries.Add(@{ Key = $PolicyKey; Name = 'directUDP'; Type = 4; Data = [BitConverter]::GetBytes([uint32]1) })
        $entries.Add(@{ Key = $PolicyKey; Name = '**Del.directUDP'; Type = 1; Data = $Utf16.GetBytes(' ') })
        $entries.Add(@{ Key = $PolicyKey; Name = 'Unrelated'; Type = 4; Data = [BitConverter]::GetBytes([uint32]1) })
        Set-PolicyDwordEntry -Entries $entries -Name 'directUDP' -Value 2
        $entries.Count | Should -Be 1
        $entries[0].Name | Should -Be 'Unrelated'
        $script:PolicyEntriesChanged | Should -BeTrue
        Should -Invoke New-ItemProperty -Exactly -Times 1 -ParameterFilter { $Name -eq 'directUDP' -and $Value -eq 2 }
    }

    It 'removes only the selected live registry value for NotConfigured in fallback mode' {
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
        Mock Get-ItemProperty { [pscustomobject]@{ directUDP = 1; Unrelated = 42 } }
        Set-PolicyDwordEntry -Entries $entries -Name 'directUDP' -Value $null
        $entries.Count | Should -Be 0
        Should -Invoke Remove-ItemProperty -Exactly -Times 1 -ParameterFilter {
            $LiteralPath -eq 'HKLM:\Software\Policies\Microsoft\Windows NT\Terminal Services' -and $Name -eq 'directUDP'
        }
    }

    It 'fails without configuring policies when the staged AVD templates are absent' {
        Mock Get-ChildItem { throw 'Missing staged administrative templates.' } -ParameterFilter { $LiteralPath -like '*AdminTemplates*' }
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            { & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot (Join-Path $TestDrive 'MissingCabGroupPolicy') -ShortpathDirect Disabled } | Should -Throw '*Missing staged administrative templates*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
            Should -Invoke New-ItemProperty -Exactly -Times 0
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'runs the complete missing-template path without writing Registry.pol or changing the firewall by default' {
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            Mock Get-NetFirewallRule { throw 'Unexpected firewall access' }
            Mock Get-ChildItem { throw 'Missing staged administrative templates.' } -ParameterFilter { $LiteralPath -like '*AdminTemplates*' }
            $groupPolicyPath = Join-Path $TestDrive 'NoTemplateGroupPolicy'
            { & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot $groupPolicyPath -ShortpathDirect Disabled } | Should -Throw '*Missing staged administrative templates*'
            Test-Path -LiteralPath (Join-Path $groupPolicyPath 'Machine\Registry.pol') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $groupPolicyPath 'gpt.ini') | Should -BeFalse
            Should -Invoke New-ItemProperty -Exactly -Times 0
            Should -Invoke Get-NetFirewallRule -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'replaces installed AVD templates with the bundled files without downloading' {
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'terminalserver-avd.admx') -Value '<policyDefinitions />'
        $null = New-Item -Path (Join-Path $PolicyDefinitionsRoot 'en-us') -ItemType Directory -Force
        Set-Content (Join-Path $PolicyDefinitionsRoot 'en-us/terminalserver-avd.adml') '<policyDefinitionResources />'
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            $groupPolicyPath = Join-Path $TestDrive 'SupportedGroupPolicy'
            & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot $groupPolicyPath -ShortpathDirect Disabled
            $source = Join-Path (Split-Path $artifactPath) 'AdminTemplates'
            foreach ($relativePath in @('terminalserver-avd.admx','windowsapp.admx','en-us/terminalserver-avd.adml','en-us/windowsapp.adml')) {
                (Get-FileHash (Join-Path $PolicyDefinitionsRoot $relativePath)).Hash | Should -Be (Get-FileHash (Join-Path $source $relativePath)).Hash
            }
            $writtenEntries = Read-PolicyEntries -Path (Join-Path $groupPolicyPath 'Machine\Registry.pol')
            $entry = @($writtenEntries | Where-Object Name -eq 'directUDP')
            $entry.Count | Should -Be 1
            [BitConverter]::ToUInt32($entry[0].Data, 0) | Should -Be 2
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
            Should -Invoke New-ItemProperty -Exactly -Times 0
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'copies the staged AVD templates and writes supported GPO settings without downloading' {
        $previousSuppressFileLog = $env:SUPPRESS_FILELOG
        try {
            $env:SUPPRESS_FILELOG = '1'
            $groupPolicyPath = Join-Path $TestDrive 'BundledTemplateGroupPolicy'
            & $artifactPath -PolicyDefinitionsRoot $PolicyDefinitionsRoot -GroupPolicyRoot $groupPolicyPath -ShortpathDirect Disabled
            [xml]$admx = Get-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'terminalserver-avd.admx') -Raw
            [xml]$adml = Get-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'en-US\terminalserver-avd.adml') -Raw
            @($admx.policyDefinitions.policies.policy).Count | Should -BeGreaterThan 0
            @($adml.policyDefinitionResources.resources.stringTable.string).Count | Should -BeGreaterThan 0
            $writtenEntries = Read-PolicyEntries -Path (Join-Path $groupPolicyPath 'Machine\Registry.pol')
            $entry = @($writtenEntries | Where-Object Name -eq 'directUDP')
            $entry.Count | Should -Be 1
            [BitConverter]::ToUInt32($entry[0].Data, 0) | Should -Be 2
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
            Should -Invoke New-ItemProperty -Exactly -Times 0
        }
        finally {
            $env:SUPPRESS_FILELOG = $previousSuppressFileLog
        }
    }

    It 'does not accept an unrelated ADMX filename as the expected AVD template' {
        $template = '<policyDefinitions><policies><policy class="Machine" key="Software\Policies\Microsoft\Windows NT\Terminal Services" valueName="directUDP"><enabledValue><decimal value="1" /></enabledValue></policy></policies></policyDefinitions>'
        Set-Content -LiteralPath (Join-Path $PolicyDefinitionsRoot 'Unrelated.admx') -Value $template
        (Get-SupportedPolicyValues).Count | Should -Be 0
    }
}

Describe 'AVD managed Shortpath firewall' {
    BeforeAll {
        $artifactPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples\artifacts\Configure-AVDSessionHostPolicy\Configure-AVDSessionHostPolicy.ps1'
        $tokens = $null
        $parseErrors = $null
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($artifactPath, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
        $firewallFunction = $artifactAst.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Set-ManagedShortpathFirewallRule'
        }, $true)
        . ([scriptblock]::Create($firewallFunction.Extent.Text))
        function Write-Log { param($Message) }
    }

    BeforeEach {
        $ManagedShortpathListener = 'Enabled'
        $ManagedShortpathPort = 3390
        $ManagedShortpathRemoteAddress = @('192.0.2.0/24', '198.51.100.0/24')
        Mock Get-NetFirewallRule { [pscustomobject]@{ Name = 'Unrelated-Rule' } }
        Mock New-NetFirewallRule {}
        Mock Set-NetFirewallRule {}
        Mock Remove-NetFirewallRule {}
    }

    It 'defaults to leaving firewall rules untouched and invokes the firewall configuration' {
        $parameter = $artifactAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'ManagedShortpathListener' }
        $parameter.DefaultValue | Should -BeNullOrEmpty
        @($artifactAst.EndBlock.Statements | Where-Object { $_.Extent.Text -eq 'Set-ManagedShortpathFirewallRule' }).Count | Should -Be 1
        $ManagedShortpathListener = ''
        Set-ManagedShortpathFirewallRule
        Should -Invoke Get-NetFirewallRule -Times 0 -Exactly
        Should -Invoke New-NetFirewallRule -Times 0 -Exactly
        Should -Invoke Set-NetFirewallRule -Times 0 -Exactly
        Should -Invoke Remove-NetFirewallRule -Times 0 -Exactly
    }

    It 'creates a persistent source-scoped UDP rule restricted to the listener service' {
        Set-ManagedShortpathFirewallRule
        Should -Invoke New-NetFirewallRule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'AVD-DS-Shortpath-Managed-Networks-In-UDP' -and
            $PolicyStore -eq 'PersistentStore' -and $Direction -eq 'Inbound' -and
            $Action -eq 'Allow' -and "$Enabled" -eq 'True' -and "$Profile" -eq 'Any' -and
            $Protocol -eq 'UDP' -and $LocalPort -eq 3390 -and
            ($RemoteAddress -join ',') -eq '192.0.2.0/24,198.51.100.0/24' -and
            $Service -eq 'TermService' -and $Program -eq "$env:SystemRoot\System32\svchost.exe" -and
            "$EdgeTraversalPolicy" -eq 'Block'
        }
        Should -Invoke Set-NetFirewallRule -Times 0 -Exactly
        Should -Invoke Remove-NetFirewallRule -Times 0 -Exactly
    }

    It 'updates the same rule with a changed port and source rather than duplicating it' {
        Mock Get-NetFirewallRule { [pscustomobject]@{ Name = 'AVD-DS-Shortpath-Managed-Networks-In-UDP' } }
        $ManagedShortpathPort = 3391
        $ManagedShortpathRemoteAddress = @('203.0.113.0/24')
        Set-ManagedShortpathFirewallRule
        Should -Invoke Set-NetFirewallRule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'AVD-DS-Shortpath-Managed-Networks-In-UDP' -and $PolicyStore -eq 'PersistentStore' -and
            $LocalPort -eq 3391 -and ($RemoteAddress -join ',') -eq '203.0.113.0/24' -and
            $Protocol -eq 'UDP' -and $Service -eq 'TermService'
        }
        Should -Invoke New-NetFirewallRule -Times 0 -Exactly
    }

    It 'removes only its own persistent rule when explicitly disabled' {
        Mock Get-NetFirewallRule {
            [pscustomobject]@{ Name = 'Unrelated-Rule' }
            [pscustomobject]@{ Name = 'AVD-DS-Shortpath-Managed-Networks-In-UDP' }
        }
        $ManagedShortpathListener = 'Disabled'
        Set-ManagedShortpathFirewallRule
        Should -Invoke Remove-NetFirewallRule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'AVD-DS-Shortpath-Managed-Networks-In-UDP' -and $PolicyStore -eq 'PersistentStore'
        }
        Should -Invoke New-NetFirewallRule -Times 0 -Exactly
        Should -Invoke Set-NetFirewallRule -Times 0 -Exactly
    }

    It 'does not remove unrelated rules when its rule is already absent' {
        $ManagedShortpathListener = 'Disabled'
        Set-ManagedShortpathFirewallRule
        Should -Invoke Remove-NetFirewallRule -Times 0 -Exactly
    }

    It 'defaults source addresses to Any when the listener is explicitly enabled' {
        $parameter = $artifactAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'ManagedShortpathRemoteAddress' }
        $ManagedShortpathRemoteAddress = $parameter.DefaultValue.SafeGetValue()
        ($ManagedShortpathRemoteAddress -join ',') | Should -Be 'Any'
        Set-ManagedShortpathFirewallRule
        Should -Invoke New-NetFirewallRule -Times 1 -Exactly -ParameterFilter {
            ($RemoteAddress -join ',') -eq 'Any' -and $LocalPort -eq 3390
        }
    }

    It 'removes its owned firewall exception when explicitly set to NotConfigured' {
        Mock Get-NetFirewallRule { [pscustomobject]@{ Name = 'AVD-DS-Shortpath-Managed-Networks-In-UDP' } }
        $ManagedShortpathListener = 'NotConfigured'
        Set-ManagedShortpathFirewallRule
        Should -Invoke Remove-NetFirewallRule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'AVD-DS-Shortpath-Managed-Networks-In-UDP' -and $PolicyStore -eq 'PersistentStore'
        }
        Should -Invoke New-NetFirewallRule -Times 0 -Exactly
    }

    It 'rejects missing or blank source addresses' {
        foreach ($addresses in @(@(), @(' '))) {
            $ManagedShortpathRemoteAddress = $addresses
            { Set-ManagedShortpathFirewallRule } | Should -Throw '*cannot be empty or blank*'
        }
        Should -Invoke Get-NetFirewallRule -Times 0 -Exactly
    }

    It 'propagates firewall errors rather than reporting success' {
        Mock New-NetFirewallRule { throw 'Firewall write failed' }
        { Set-ManagedShortpathFirewallRule } | Should -Throw '*Firewall write failed*'
    }

    It 'keeps the script ASCII-only' {
        (Get-Content -LiteralPath $artifactPath -Raw) | Should -Not -Match '[^\x00-\x7E]'
    }
}

Describe 'Policy artifact input guards' {
    It 'rejects conflicting inputs before initialization: <Artifact> <Case>' -TestCases @(
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'search modes'; Inputs = @{ ManagedSearchEngines = '[]'; DefaultSearchProviderSearchURL = 'https://example.com/?q={searchTerms}' }; Message = '*mutually exclusive*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'list reset'; Inputs = @{ ResetPolicy = 'PopupsAllowedForUrls'; PopupsAllowedForUrls = @() }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'search reset'; Inputs = @{ ResetPolicy = 'SearchProvider'; DefaultSearchProviderEnabled = $false }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'SSL origins without global block'; Inputs = @{ SSLErrorOverrideAllowedForOrigins = @('https://internal.example.gov') }; Message = '*must be explicitly set to Blocked*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'SSL reset'; Inputs = @{ ResetPolicy = 'SSLErrorOverrides'; SSLErrorOverrideAllowed = 'Blocked' }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'certificate list reset'; Inputs = @{ ResetPolicy = 'AutoSelectCertificateForUrls'; AutoSelectCertificateForUrls = @() }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'certificate filter'; Inputs = @{ AutoSelectCertificateForUrls = @('{"pattern":"https://example.com","filter":null}') }; Message = '*filter object*' }
        @{ Artifact = 'Configure-EdgePolicy'; Case = 'certificate JSON array instead of rule'; Inputs = @{ AutoSelectCertificateForUrls = @('[{"pattern":"https://example.com","filter":{}}]') }; Message = '*JSON object*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'list reset'; Inputs = @{ ResetPolicy = 'SafeBrowsingAllowlistDomains'; SafeBrowsingAllowlistDomains = @() }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'search reset'; Inputs = @{ ResetPolicy = 'SearchProvider'; DefaultSearchProviderEnabled = $false }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'SSL origins without global block'; Inputs = @{ SSLErrorOverrideAllowedForOrigins = @('https://internal.example.gov') }; Message = '*must be explicitly set to Blocked*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'SSL reset'; Inputs = @{ ResetPolicy = 'SSLErrorOverrides'; SSLErrorOverrideAllowed = 'Blocked' }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'certificate list reset'; Inputs = @{ ResetPolicy = 'AutoSelectCertificateForUrls'; AutoSelectCertificateForUrls = @() }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'certificate filter'; Inputs = @{ AutoSelectCertificateForUrls = @('{"pattern":"https://example.com","filter":null}') }; Message = '*filter object*' }
        @{ Artifact = 'Configure-ChromePolicy'; Case = 'certificate missing pattern'; Inputs = @{ AutoSelectCertificateForUrls = @('{"filter":{}}') }; Message = '*pattern string*' }
        @{ Artifact = 'Configure-OneDrivePolicy'; Case = 'threshold reset'; Inputs = @{ TenantId = '11111111-2222-3333-4444-555555555555'; ResetPolicy = 'MinDiskSpaceLimitInMB'; MinDiskSpaceLimitInMB = 0 }; Message = '*cannot be combined*' }
        @{ Artifact = 'Configure-OneDrivePolicy'; Case = 'tenant reset'; Inputs = @{ TenantId = '11111111-2222-3333-4444-555555555555'; ResetPolicy = 'AllowTenantList'; AdditionalAllowedTenantIds = @() }; Message = '*cannot be combined*' }
    ) {
        param($Artifact, $Case, $Inputs, $Message)
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) "customer-examples/artifacts/$Artifact/$Artifact.ps1"
        $tokens = $null
        $parseErrors = $null
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        $firstFunction = $artifactAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] } | Select-Object -First 1
        $guards = @($artifactAst.EndBlock.Statements | Where-Object { $_.Extent.EndOffset -le $firstFunction.Extent.StartOffset })
        $guards.Count | Should -BeGreaterThan 0
        $validation = [scriptblock]::Create($artifactAst.ParamBlock.Extent.Text + "`n" + ($guards.Extent.Text -join "`n"))
        { & $validation @Inputs } | Should -Throw $Message
    }

    It 'accepts valid client certificate rules before initialization: <Artifact>' -TestCases @(
        @{ Artifact = 'Configure-EdgePolicy' }
        @{ Artifact = 'Configure-ChromePolicy' }
    ) {
        param($Artifact)
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) "customer-examples/artifacts/$Artifact/$Artifact.ps1"
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $firstFunction = $artifactAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] } | Select-Object -First 1
        $guards = @($artifactAst.EndBlock.Statements | Where-Object { $_.Extent.EndOffset -le $firstFunction.Extent.StartOffset })
        $validation = [scriptblock]::Create($artifactAst.ParamBlock.Extent.Text + "`n" + ($guards.Extent.Text -join "`n"))
        $rules = @(
            '{"pattern":"https://app.example.gov","filter":{"ISSUER":{"CN":"Example CA"}}}'
            '{"pattern":"https://portal.example.gov","filter":{}}'
        )
        { & $validation -AutoSelectCertificateForUrls $rules } | Should -Not -Throw
    }

    Context 'Native argument values: <Artifact>' -ForEach @(
        @{ Artifact = 'Configure-EdgePolicy' }
        @{ Artifact = 'Configure-ChromePolicy' }
    ) {
        BeforeAll {
            $root = Split-Path -Parent $PSScriptRoot
            $runnerAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'deployments/shared/scripts/Invoke-Customization.ps1'), [ref]$null, [ref]$null)
            $definition = $runnerAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'ConvertTo-ArtifactInvocation' }, $false)
            . ([scriptblock]::Create($definition.Extent.Text))

            $artifactAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root "customer-examples/artifacts/$Artifact/$Artifact.ps1"), [ref]$null, [ref]$null)
            $firstFunction = $artifactAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] } | Select-Object -First 1
            $guards = @($artifactAst.EndBlock.Statements | Where-Object { $_.Extent.EndOffset -le $firstFunction.Extent.StartOffset })
            $conversion = [scriptblock]::Create($artifactAst.ParamBlock.Extent.Text + "`n" + ($guards.Extent.Text -join "`n") + "`n" +
                '[pscustomobject]@{ Extensions = $ExtensionSettings; Video = $MultimediaRedirectionAllowedVideoSites; Calls = $MultimediaRedirectionAllowedCallSites }')
        }

        It 'converts hashtables and string arrays to policy text' {
            $arguments = "-ExtensionSettings @{ '*' = @{ installation_mode = 'blocked'; runtime_blocked_hosts = @('a.example') } } -MultimediaRedirectionAllowedVideoSites 'one.example','two.example' -MultimediaRedirectionAllowedCallSites 'calls.example'"
            $result = & (ConvertTo-ArtifactInvocation -ArgumentString $arguments) $conversion @{}

            $settings = $result.Extensions | ConvertFrom-Json
            $settings.'*'.installation_mode | Should -BeExactly 'blocked'
            $result.Extensions | Should -Match '"runtime_blocked_hosts":\["a\.example"\]'
            $result.Video | Should -BeExactly 'one.example;two.example'
            $result.Calls | Should -BeExactly 'calls.example'
        }

        It 'passes existing JSON and semicolon-delimited strings through unchanged' {
            $json = '{"*":{"installation_mode":"blocked"}}'
            $result = & $conversion -ExtensionSettings $json -MultimediaRedirectionAllowedVideoSites 'one.example;two.example'

            $result.Extensions | Should -BeExactly $json
            $result.Video | Should -BeExactly 'one.example;two.example'
            $result.Calls | Should -BeExactly ''
        }

        It 'rejects ExtensionSettings that are not an object' {
            { & $conversion -ExtensionSettings 5 } | Should -Throw '*hashtable or a JSON string*'
        }
    }

    It 'converts Edge search engine hashtables to a JSON array, including a single engine' {
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples/artifacts/Configure-EdgePolicy/Configure-EdgePolicy.ps1'
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $firstFunction = $artifactAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] } | Select-Object -First 1
        $guards = @($artifactAst.EndBlock.Statements | Where-Object { $_.Extent.EndOffset -le $firstFunction.Extent.StartOffset })
        $conversion = [scriptblock]::Create($artifactAst.ParamBlock.Extent.Text + "`n" + ($guards.Extent.Text -join "`n") + "`n" + '$ManagedSearchEngines')

        $engines = & $conversion -ManagedSearchEngines @{ keyword = 'go'; is_default = $true }

        $engines | Should -Match '^\[\{.*\}\]$'
        ($engines | ConvertFrom-Json)[0].is_default | Should -BeTrue
        & $conversion -ManagedSearchEngines @() | Should -BeExactly ''
    }

    It 'binds the Windows Update deferral as a bounded integer' {
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples/artifacts/Configure-WindowsUpdatePolicy/Configure-WindowsUpdatePolicy.ps1'
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $binding = [scriptblock]::Create($artifactAst.ParamBlock.Extent.Text + "`n" + '$DeferQualityUpdatesPeriodInDays')

        & $binding -DeferQualityUpdatesPeriodInDays '7' | Should -BeOfType ([int])
        { & $binding -DeferQualityUpdatesPeriodInDays 31 } | Should -Throw
    }

    It 'passes Image Build JSON arguments through the customization parser: <Artifact>' -TestCases @(
        @{ Artifact = 'Configure-EdgePolicy' }
        @{ Artifact = 'Configure-ChromePolicy' }
    ) {
        param($Artifact)
        $root = Split-Path -Parent $PSScriptRoot
        $runnerAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'deployments/shared/scripts/Invoke-Customization.ps1'), [ref]$null, [ref]$null)
        foreach ($definition in $runnerAst.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false) | Where-Object Name -EQ 'ConvertTo-ArtifactInvocation') {
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $path = Join-Path $root "customer-examples/artifacts/$Artifact/$Artifact.ps1"
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $firstFunction = $artifactAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] } | Select-Object -First 1
        $guards = @($artifactAst.EndBlock.Statements | Where-Object { $_.Extent.EndOffset -le $firstFunction.Extent.StartOffset })
        $validation = [scriptblock]::Create($artifactAst.ParamBlock.Extent.Text + "`n" + ($guards.Extent.Text -join "`n") + "`n" + '$AutoSelectCertificateForUrls')
        $readme = Get-Content -LiteralPath (Join-Path $root "customer-examples/artifacts/$Artifact/README.md") -Raw
        $portalExample = [regex]::Match($readme, '(?s)```text\s*\r?\n(-AutoSelectCertificateForUrls [^\r\n]+)\r?\n```')
        $parameterExample = [regex]::Match($readme, '(?s)```json\s*\r?\n("vdiCustomizations":\s*\{.*?\})\r?\n```')
        $portalExample.Success | Should -BeTrue
        $parameterExample.Success | Should -BeTrue
        $parameterFile = ('{' + $parameterExample.Groups[1].Value + '}') | ConvertFrom-Json
        $examples = @($portalExample.Groups[1].Value, $parameterFile.vdiCustomizations.value[0].arguments)
        foreach ($arguments in $examples) {
            $rules = @(& (ConvertTo-ArtifactInvocation -ArgumentString $arguments) $validation @{})
            $rules.Count | Should -Be 2
            $first = $rules[0] | ConvertFrom-Json
            $second = $rules[1] | ConvertFrom-Json
            $first.pattern | Should -Be 'https://app.example.gov'
            $first.filter.ISSUER.CN | Should -Be 'Example Issuing CA'
            $second.pattern | Should -Be 'https://portal.example.gov'
            @($second.filter.PSObject.Properties).Count | Should -Be 0
        }
    }
}

Describe 'Configure artifact policy regressions' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot

        function Get-ArtifactPolicyBlock {
            param([string]$RelativePath, [string]$Marker)

            $path = Join-Path $repoRoot "customer-examples\artifacts\$RelativePath"
            $tokens = $null
            $parseErrors = $null
            $ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
            $start = $ast.Extent.Text.IndexOf($Marker, [StringComparison]::Ordinal)
            if ($start -lt 0) { throw "Policy configuration marker not found in '$path'." }

            # Execute only configuration, not downloads, hive mounting, logging setup or cleanup.
            $statements = $ast.EndBlock.Statements | Where-Object {
                $_.Extent.StartOffset -ge $start -and $_.Extent.Text -notmatch '^Remove-Item\b'
            }
            [scriptblock]::Create(($statements.Extent.Text -join "`n"))
        }

        function Set-PolicyRegistryValue {
            param($Scope, $RegistryKeyPath, $RegistryValue, $RegistryType, $RegistryData)
            throw 'Policy writes must be mocked.'
        }
        function Remove-PolicyRegistryValue {
            param($Scope, $RegistryKeyPath, $RegistryValue)
            throw 'Policy removals must be mocked.'
        }
        function Invoke-PolicyUpdate { throw 'Policy application must be mocked.' }
        function Clear-PolicyRegistryKeyValues { param($Scope, $RegistryKeyPath) throw 'Policy clearing must be mocked.' }
        function Write-Log { param($Category, $Message) }
        function Set-ItemProperty {
            param($Path, $Name, $Value, $Type, [switch]$Force)
            throw 'Registry writes must be mocked.'
        }
        function Invoke-WithDefaultUserHive {
            param($HivePath, [scriptblock]$ScriptBlock)
            & $ScriptBlock
        }

        function Assert-PolicyDword {
            param(
                [string]$Name,
                [int]$Value,
                [string]$Key,
                [string]$Scope = 'Computer',
                [switch]$Direct
            )
            $writes = if ($Direct) { $script:DirectWrites } else { $script:PolicyWrites }
            $entries = @($writes | Where-Object RegistryValue -EQ $Name)
            $entries.Count | Should -Be 1
            $entries[0].RegistryKeyPath | Should -Be $Key
            $entries[0].RegistryType | Should -Be 'DWORD'
            $entries[0].RegistryData | Should -Be $Value
            if (-not $Direct) { $entries[0].Scope | Should -Be $Scope }
        }
    }

    BeforeEach {
        $script:PolicyWrites = [Collections.Generic.List[hashtable]]::new()
        $script:DirectWrites = [Collections.Generic.List[hashtable]]::new()
        Mock Set-PolicyRegistryValue {
            param($Scope, $RegistryKeyPath, $RegistryValue, $RegistryType, $RegistryData)
            $script:PolicyWrites.Add(@{
                Scope = $Scope; RegistryKeyPath = $RegistryKeyPath
                RegistryValue = $RegistryValue; RegistryType = $RegistryType; RegistryData = $RegistryData
            })
        }
        Mock Set-ItemProperty {
            param($Path, $Name, $Value, $Type)
            $script:DirectWrites.Add(@{
                RegistryKeyPath = $Path; RegistryValue = $Name; RegistryType = $Type; RegistryData = $Value
            })
        }
        Mock Remove-PolicyRegistryValue {}
        Mock Clear-PolicyRegistryKeyValues {}
        Mock Remove-ItemProperty {}
        Mock Remove-Item {}
        Mock Invoke-PolicyUpdate {}
        Mock Test-Path { $true }
        Mock New-Item { throw 'Unexpected registry key creation.' }
    }

    Context 'Windows Update deadlines and notifications' {
        BeforeAll {
            $updateBlock = Get-ArtifactPolicyBlock `
                'Configure-WindowsUpdatePolicy\Configure-WindowsUpdatePolicy.ps1' '$wuKey ='
        }
        BeforeEach {
            $DeferQualityUpdatesPeriodInDays = 0
            $ScheduledInstallDay = 0
            $ScheduledInstallTime = 24
        }

        It 'activates only modern deadlines with the exact notification option' {
            $DisableUpdates = $false
            . $updateBlock
            $key = 'Software\Policies\Microsoft\Windows\WindowsUpdate'
            $expected = @{
                SetComplianceDeadlineForFU = 1; SetComplianceDeadlineForQU = 1
                ConfigureDeadlineForFeatureUpdates = 7; ConfigureDeadlineForQualityUpdates = 3
                ConfigureDeadlineGracePeriodForFeatureUpdates = 2; ConfigureDeadlineGracePeriod = 2
                SetUpdateNotificationLevel = 1; UpdateNotificationLevel = 1
                NoUpdateNotificationsDuringActiveHours = 1
            }
            foreach ($name in $expected.Keys) {
                Assert-PolicyDword $name $expected[$name] $key
            }
            Assert-PolicyDword 'NoAutoUpdate' 0 "$key\AU"
            Assert-PolicyDword 'ScheduledInstallDay' 0 "$key\AU"
            Assert-PolicyDword 'ScheduledInstallTime' 24 "$key\AU"
            @($script:PolicyWrites | Where-Object RegistryValue -EQ 'SetComplianceDeadline').Count |
                Should -Be 0
            @($script:PolicyWrites | Where-Object RegistryValue -EQ 'NoUpdateNotificationDuringActiveHours').Count |
                Should -Be 0
            Should -Invoke Invoke-PolicyUpdate -Exactly -Times 1
        }

        It 'removes automatic maintenance when selecting an explicit hour' {
            $DisableUpdates = $false
            $ScheduledInstallTime = 3
            . $updateBlock
            Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'AutomaticMaintenanceEnabled' }
            @($script:PolicyWrites | Where-Object RegistryValue -eq AutomaticMaintenanceEnabled).Count | Should -Be 0
        }

        It 'preserves the disable-updates path without adding deadline policies' {
            $DisableUpdates = $true
            . $updateBlock
            $script:PolicyWrites.Count | Should -Be 1
            Assert-PolicyDword 'NoAutoUpdate' 1 'Software\Policies\Microsoft\Windows\WindowsUpdate\AU'
        }
    }

    Context 'Edge policy (<Mode>)' -ForEach @(
        @{ Mode = 'Registry.pol'; AdmxImported = $true }
        @{ Mode = 'registry fallback'; AdmxImported = $false }
    ) {
        BeforeAll {
            $edgeBlock = Get-ArtifactPolicyBlock `
                'Configure-EdgePolicy\Configure-EdgePolicy.ps1' 'If ($Script:AdmxImported)'
        }
        BeforeEach {
            $script:AdmxImported = $AdmxImported
            $SmartScreenAllowListDomains = @()
            $PopupsAllowedForUrls = @()
            $AutoSelectCertificateForUrls = @()
            $SSLErrorOverrideAllowed = 'Unchanged'
            $SSLErrorOverrideAllowedForOrigins = @()
            $DeveloperTools = 'Allowed'
            $ResetPolicy = @()
            $DefaultSearchProviderEnabled = $false
            $DefaultSearchProviderSearchURL = $null
            $ManagedSearchEngines = $null
        }

        It 'preserves developer tools when requested' {
            $DeveloperTools = 'Unchanged'
            . $edgeBlock
            @(@($script:PolicyWrites) + @($script:DirectWrites) | Where-Object RegistryValue -eq DeveloperToolsAvailability).Count | Should -Be 0
            Should -Invoke Remove-PolicyRegistryValue -Times 0
            Should -Invoke Remove-ItemProperty -Times 0
        }

        It 'removes developer tools policy when requested' {
            $DeveloperTools = 'NotConfigured'
            . $edgeBlock
            if ($AdmxImported) {
                Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'DeveloperToolsAvailability' }
            } else {
                Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter { $Name -eq 'DeveloperToolsAvailability' }
            }
        }

        It 'clears legacy search values when selecting managed engines' {
            $ManagedSearchEngines = '[{"name":"Example","keyword":"example.com","search_url":"https://example.com/?q={searchTerms}","is_default":true}]'
            . $edgeBlock
            if ($AdmxImported) {
                Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'DefaultSearchProviderSearchURL' }
            } else {
                Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter { $Name -eq 'DefaultSearchProviderSearchURL' }
            }
        }

        It 'clears managed engines when selecting a single provider' {
            $DefaultSearchProviderSearchURL = 'https://example.com/?q={searchTerms}'
            . $edgeBlock
            if ($AdmxImported) {
                Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'ManagedSearchEngines' }
            } else {
                Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter { $Name -eq 'ManagedSearchEngines' }
            }
        }

        It 'resets the selected list without clearing unrelated policies' {
            $ResetPolicy = @('SmartScreenAllowListDomains')
            . $edgeBlock
            if ($AdmxImported) {
                Should -Invoke Clear-PolicyRegistryKeyValues -Times 1 -Exactly -ParameterFilter { $RegistryKeyPath -eq 'Software\Policies\Microsoft\Edge\SmartScreenAllowListDomains' }
                Should -Invoke Remove-PolicyRegistryValue -Times 0
            } else {
                Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'HKLM:\Software\Policies\Microsoft\Edge\SmartScreenAllowListDomains' }
                Should -Invoke Remove-ItemProperty -Times 0
            }
        }

        It 'globally blocks SSL click-through while allowing selected origins' {
            $SSLErrorOverrideAllowed = 'Blocked'
            $SSLErrorOverrideAllowedForOrigins = @('https://management.example.gov', '[*.]internal.example.gov')
            if (-not $AdmxImported) { Mock New-Item {} }
            . $edgeBlock
            $key = if ($AdmxImported) { 'Software\Policies\Microsoft\Edge' } else { 'HKLM:\Software\Policies\Microsoft\Edge' }
            Assert-PolicyDword 'SSLErrorOverrideAllowed' 0 $key -Direct:(-not $AdmxImported)
            $originWrites = @(@($script:PolicyWrites) + @($script:DirectWrites) | Where-Object {
                $_.RegistryKeyPath -eq "$key\SSLErrorOverrideAllowedForOrigins"
            })
            $originWrites.Count | Should -Be 2
            @($originWrites.RegistryData) | Should -Contain 'https://management.example.gov'
            @($originWrites.RegistryData) | Should -Contain '[*.]internal.example.gov'
        }

        It 'blocks developer tools explicitly' {
            $DeveloperTools = 'Blocked'
            . $edgeBlock
            $key = if ($AdmxImported) { 'Software\Policies\Microsoft\Edge' } else { 'HKLM:\Software\Policies\Microsoft\Edge' }
            Assert-PolicyDword 'DeveloperToolsAvailability' 2 $key -Direct:(-not $AdmxImported)
        }

        It 'writes optional MMR extension policy without changing it by default' {
            $ExtensionSettings = '{"*":{"installation_mode":"blocked"}}'
            $MultimediaRedirectionAllowedVideoSites = 'learn.microsoft.com;video.example.mil'
            $MultimediaRedirectionAllowedCallSites = 'calls.example.mil'
            $MultimediaRedirectionHideAdvancedSettings = $true
            if (-not $AdmxImported) { Mock New-Item {} }
            . $edgeBlock
            $key = if ($AdmxImported) { 'Software\Policies\Microsoft\Edge' } else { 'HKLM:\Software\Policies\Microsoft\Edge' }
            $mmrKey = if ($AdmxImported) { "$key\3rdparty\extensions\joeclbldhdmoijbaagobkhlpfjglcihd\policy" } else { "$key\3rdparty\extensions\joeclbldhdmoijbaagobkhlpfjglcihd\policy" }
            $writes = @(@($script:PolicyWrites) + @($script:DirectWrites))
            @($writes | Where-Object { $_.RegistryKeyPath -eq $key -and $_.RegistryValue -eq 'ExtensionSettings' -and $_.RegistryData -eq $ExtensionSettings }).Count | Should -Be 1
            @($writes | Where-Object { $_.RegistryKeyPath -eq $mmrKey -and $_.RegistryValue -eq 'AllowedVideoRedirectionSites' }).Count | Should -Be 1
            @($writes | Where-Object { $_.RegistryKeyPath -eq $mmrKey -and $_.RegistryValue -eq 'HideAdvancedSettings' -and $_.RegistryData -eq 1 }).Count | Should -Be 1
        }

        It 'disables HTTPS upgrades using the supported policy and preserves adjacent settings' {
            . $edgeBlock
            $key = if ($AdmxImported) { 'Software\Policies\Microsoft\Edge' } else { 'HKLM:\Software\Policies\Microsoft\Edge' }
            Assert-PolicyDword 'HttpsUpgradesEnabled' 0 $key -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'HideFirstRunExperience' 1 $key -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'NonRemovableProfileEnabled' 1 $key -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'DownloadRestrictions' 4 $key -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'DeveloperToolsAvailability' 1 $key -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'DefaultSearchProviderEnabled' 0 $key -Direct:(-not $AdmxImported)
            @(@($script:PolicyWrites) + @($script:DirectWrites) |
                Where-Object RegistryValue -EQ 'AutomaticHttpsDefault').Count | Should -Be 0
            if ($AdmxImported) {
                $script:DirectWrites.Count | Should -Be 0
                Should -Invoke Invoke-PolicyUpdate -Exactly -Times 1
            } else {
                $script:PolicyWrites.Count | Should -Be 0
                Should -Invoke Invoke-PolicyUpdate -Exactly -Times 0
            }
        }
    }

    Context 'Chrome policy (<Mode>)' -ForEach @(
        @{ Mode = 'Registry.pol'; AdmxImported = $true }
        @{ Mode = 'registry fallback'; AdmxImported = $false }
    ) {
        BeforeAll {
            $chromeBlock = Get-ArtifactPolicyBlock 'Configure-ChromePolicy/Configure-ChromePolicy.ps1' 'If ($Script:AdmxImported)'
        }
        BeforeEach {
            $script:AdmxImported = $AdmxImported
            $chromeKeyPath = 'Software\Policies\Google\Chrome'
            $SafeBrowsingAllowlistDomains = @()
            $PopupsAllowedForUrls = @()
            $AutoSelectCertificateForUrls = @()
            $SSLErrorOverrideAllowed = 'Unchanged'
            $SSLErrorOverrideAllowedForOrigins = @()
            $DefaultSearchProviderEnabled = $null
            $DefaultSearchProviderSearchURL = ''
            $ResetPolicy = @()
        }
        It 'writes developer tools state <State>' -TestCases @(
            @{ State = 'Allowed'; Value = 1 }, @{ State = 'Blocked'; Value = 2 }
        ) {
            param($State, $Value)
            $DeveloperTools = $State
            . $chromeBlock
            $key = if ($AdmxImported) { $chromeKeyPath } else { "HKLM:\$chromeKeyPath" }
            Assert-PolicyDword DeveloperToolsAvailability $Value $key -Direct:(-not $AdmxImported)
        }
        It 'removes developer tools policy without treating removal as blocking' {
            $DeveloperTools = 'NotConfigured'
            . $chromeBlock
            if ($AdmxImported) {
                Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'DeveloperToolsAvailability' }
            } else {
                Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter { $Name -eq 'DeveloperToolsAvailability' }
            }
        }
        It 'globally blocks SSL click-through while allowing selected origins' {
            $SSLErrorOverrideAllowed = 'Blocked'
            $SSLErrorOverrideAllowedForOrigins = @('https://management.example.gov', '[*.]internal.example.gov')
            if (-not $AdmxImported) { Mock New-Item {} }
            . $chromeBlock
            $key = if ($AdmxImported) { $chromeKeyPath } else { "HKLM:\$chromeKeyPath" }
            Assert-PolicyDword 'SSLErrorOverrideAllowed' 0 $key -Direct:(-not $AdmxImported)
            $originWrites = @(@($script:PolicyWrites) + @($script:DirectWrites) | Where-Object {
                $_.RegistryKeyPath -eq "$key\SSLErrorOverrideAllowedForOrigins"
            })
            $originWrites.Count | Should -Be 2
            @($originWrites.RegistryData) | Should -Contain 'https://management.example.gov'
            @($originWrites.RegistryData) | Should -Contain '[*.]internal.example.gov'
        }
        It 'writes optional MMR extension policy without changing it by default' {
            $ExtensionSettings = '{"*":{"installation_mode":"blocked"}}'
            $MultimediaRedirectionAllowedVideoSites = 'learn.microsoft.com;video.example.mil'
            $MultimediaRedirectionAllowedCallSites = 'calls.example.mil'
            $MultimediaRedirectionHideAdvancedSettings = $true
            if (-not $AdmxImported) { Mock New-Item {} }
            . $chromeBlock
            $key = if ($AdmxImported) { $chromeKeyPath } else { "HKLM:\$chromeKeyPath" }
            $mmrKey = "$key\3rdparty\extensions\lfmemoeeciijgkjkgbgikoonlkabmlno\policy"
            $writes = @(@($script:PolicyWrites) + @($script:DirectWrites))
            @($writes | Where-Object { $_.RegistryKeyPath -eq $key -and $_.RegistryValue -eq 'ExtensionSettings' -and $_.RegistryData -eq $ExtensionSettings }).Count | Should -Be 1
            @($writes | Where-Object { $_.RegistryKeyPath -eq $mmrKey -and $_.RegistryValue -eq 'AllowedVideoRedirectionSites' }).Count | Should -Be 1
            @($writes | Where-Object { $_.RegistryKeyPath -eq $mmrKey -and $_.RegistryValue -eq 'HideAdvancedSettings' -and $_.RegistryData -eq 1 }).Count | Should -Be 1
        }
        It 'resets the requested list' {
            $DeveloperTools = 'Unchanged'
            $ResetPolicy = @('SafeBrowsingAllowlistDomains')
            . $chromeBlock
            if ($AdmxImported) {
                Should -Invoke Clear-PolicyRegistryKeyValues -Times 1 -Exactly -ParameterFilter { $RegistryKeyPath -eq "$chromeKeyPath\SafeBrowsingAllowlistDomains" }
            } else {
                Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq "HKLM:\$chromeKeyPath\SafeBrowsingAllowlistDomains" }
            }
        }
    }

    Context 'Client certificate selection: <Browser> (<Mode>)' -ForEach @(
        @{ Browser = 'Edge'; Mode = 'Registry.pol'; AdmxImported = $true; Key = 'Software\Policies\Microsoft\Edge' }
        @{ Browser = 'Edge'; Mode = 'registry fallback'; AdmxImported = $false; Key = 'Software\Policies\Microsoft\Edge' }
        @{ Browser = 'Chrome'; Mode = 'Registry.pol'; AdmxImported = $true; Key = 'Software\Policies\Google\Chrome' }
        @{ Browser = 'Chrome'; Mode = 'registry fallback'; AdmxImported = $false; Key = 'Software\Policies\Google\Chrome' }
    ) {
        BeforeAll {
            $browserBlock = Get-ArtifactPolicyBlock "Configure-${Browser}Policy\Configure-${Browser}Policy.ps1" 'If ($Script:AdmxImported)'
        }
        BeforeEach {
            $script:AdmxImported = $AdmxImported
            $chromeKeyPath = 'Software\Policies\Google\Chrome'
            $SmartScreenAllowListDomains = @()
            $SafeBrowsingAllowlistDomains = @()
            $PopupsAllowedForUrls = @()
            $AutoSelectCertificateForUrls = @()
            $SSLErrorOverrideAllowed = 'Unchanged'
            $SSLErrorOverrideAllowedForOrigins = @()
            $DeveloperTools = 'Unchanged'
            $ResetPolicy = @()
        }

        It 'preserves existing certificate rules when omitted' {
            . $browserBlock
            $listKey = if ($AdmxImported) { "$Key\AutoSelectCertificateForUrls" } else { "HKLM:\$Key\AutoSelectCertificateForUrls" }
            @(@($script:PolicyWrites) + @($script:DirectWrites) | Where-Object RegistryKeyPath -eq $listKey).Count | Should -Be 0
            Should -Invoke Clear-PolicyRegistryKeyValues -Times 0 -ParameterFilter { $RegistryKeyPath -eq $listKey }
            Should -Invoke Remove-Item -Times 0 -ParameterFilter { $LiteralPath -eq $listKey }
        }

        It 'replaces the list with numbered machine string values' {
            $AutoSelectCertificateForUrls = @(
                '{"pattern":"https://app.example.gov","filter":{"ISSUER":{"CN":"Example CA"}}}'
                '{"pattern":"https://portal.example.gov","filter":{}}'
            )
            if (-not $AdmxImported) { Mock New-Item {} }
            . $browserBlock
            $listKey = if ($AdmxImported) { "$Key\AutoSelectCertificateForUrls" } else { "HKLM:\$Key\AutoSelectCertificateForUrls" }
            $writes = @(@($script:PolicyWrites) + @($script:DirectWrites) | Where-Object RegistryKeyPath -eq $listKey)
            $writes.Count | Should -Be 2
            for ($index = 0; $index -lt 2; $index++) {
                $writes[$index].RegistryValue | Should -Be ($index + 1)
                $writes[$index].RegistryType | Should -Be 'String'
                $writes[$index].RegistryData | Should -Be $AutoSelectCertificateForUrls[$index]
                if ($AdmxImported) { $writes[$index].Scope | Should -Be 'Computer' }
            }
            if ($AdmxImported) {
                Should -Invoke Clear-PolicyRegistryKeyValues -Times 1 -Exactly -ParameterFilter { $RegistryKeyPath -eq $listKey }
            } else {
                Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq $listKey }
            }
        }

        It 'resets only the selected certificate list' {
            $ResetPolicy = @('AutoSelectCertificateForUrls')
            . $browserBlock
            $listKey = if ($AdmxImported) { "$Key\AutoSelectCertificateForUrls" } else { "HKLM:\$Key\AutoSelectCertificateForUrls" }
            if ($AdmxImported) {
                Should -Invoke Clear-PolicyRegistryKeyValues -Times 1 -Exactly -ParameterFilter { $RegistryKeyPath -eq $listKey }
                Should -Invoke Remove-PolicyRegistryValue -Times 0
            } else {
                Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq $listKey }
                Should -Invoke Remove-ItemProperty -Times 0
            }
        }
    }

    Context 'Outlook cache policy' {
        BeforeAll {
            $officeBlock = Get-ArtifactPolicyBlock `
                'Configure-Office365Policy\Configure-Office365.ps1' '$EnableCachedMode ='
            $officePath = Join-Path $repoRoot 'customer-examples/artifacts/Configure-Office365Policy/Configure-Office365.ps1'
            $officeAst = [Management.Automation.Language.Parser]::ParseFile($officePath, [ref]$null, [ref]$null)
            $engineNames = @('Set-PRegEntry', 'Read-PRegFile', 'Write-PRegFile')
            foreach ($definition in $officeAst.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false) | Where-Object Name -In $engineNames) {
                . ([scriptblock]::Create($definition.Extent.Text))
            }
            $script:_PRegEnc = [Text.Encoding]::Unicode
        }
        BeforeEach {
            $CalendarWindowScope = 'Unchanged'
            $CalendarWindowMonths = 1
            $AutomaticUpdates = 'Unchanged'
            $OutlookAlwaysEnabledAddins = @()
            $managedAddinEntries = [Collections.Generic.List[hashtable]]::new()
            $OutlookManagedAddinsState = 'Enabled'
            $OutlookBlockUnmanagedAddins = 'Unchanged'
            $SkypePasswordStorage = 'Unchanged'
            $cacheKey = 'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode'
            Mock Get-ItemProperty { [pscustomobject]@{ Present = $true } }
            Mock Remove-ItemProperty {}
        }

        It 'leaves optional Outlook add-ins and Skype password policy unchanged by default' {
            $EmailCacheTime = 'Unchanged'
            . $officeBlock
            @($script:PolicyWrites | Where-Object RegistryKeyPath -Match 'Outlook\\Resiliency').Count | Should -Be 0
            @($script:PolicyWrites | Where-Object RegistryValue -EQ 'savepassword').Count | Should -Be 0
            Should -Invoke Clear-PolicyRegistryKeyValues -Times 0
            Should -Invoke Remove-PolicyRegistryValue -Times 0
        }

        It 'can enable or remove the Skype password policy' {
            $EmailCacheTime = 'Unchanged'
            $SkypePasswordStorage = 'Enabled'
            . $officeBlock
            Assert-PolicyDword 'savepassword' 1 'SOFTWARE\Policies\Microsoft\Office\16.0\Lync' -Scope Computer
            $SkypePasswordStorage = 'NotConfigured'
            . $officeBlock
            Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'Computer' -and
                $RegistryKeyPath -eq 'SOFTWARE\Policies\Microsoft\Office\16.0\Lync' -and
                $RegistryValue -eq 'savepassword'
            }
        }

        It 'rejects invalid and duplicate ProgIDs before preview or writes' {
            foreach ($invalid in @(@(''), @(' bad'), @('Vendor\Addin'), @('policyon'), @('**Del.Test'), @('Vendor.Addin', 'vendor.addin'))) {
                { & $officePath -WhatIf -OutlookAlwaysEnabledAddins $invalid } | Should -Throw '*OutlookAlwaysEnabledAddins*'
            }
        }

        It 'writes both DWORDs for <EmailCacheTime>, including required zeros' -TestCases @(
            @{ EmailCacheTime = '3 days'; Months = 0; Days = 3 }
            @{ EmailCacheTime = '1 week'; Months = 0; Days = 7 }
            @{ EmailCacheTime = '2 weeks'; Months = 0; Days = 14 }
            @{ EmailCacheTime = '1 month'; Months = 1; Days = 0 }
            @{ EmailCacheTime = '3 months'; Months = 3; Days = 0 }
            @{ EmailCacheTime = '6 months'; Months = 6; Days = 0 }
            @{ EmailCacheTime = '12 months'; Months = 12; Days = 0 }
            @{ EmailCacheTime = '24 months'; Months = 24; Days = 0 }
            @{ EmailCacheTime = '36 months'; Months = 36; Days = 0 }
            @{ EmailCacheTime = '60 months'; Months = 60; Days = 0 }
            @{ EmailCacheTime = 'All'; Months = 0; Days = 0 }
        ) {
            param($EmailCacheTime, $Months, $Days)
            . $officeBlock
            Assert-PolicyDword 'SyncWindowSetting' $Months $cacheKey -Scope User
            Assert-PolicyDword 'SyncWindowSettingDays' $Days $cacheKey -Scope User
            Assert-PolicyDword 'Enable' 1 $cacheKey -Scope User
        }

        It 'leaves email and calendar values untouched for Unchanged, including on reruns' {
            $EmailCacheTime = 'Unchanged'
            $SyncWindowSetting = 6
            $SyncWindowSettingDays = 7
            . $officeBlock
            @(@($script:PolicyWrites) + @($script:DirectWrites) |
                Where-Object RegistryValue -In @('SyncWindowSetting', 'SyncWindowSettingDays', 'Enable')).Count |
                Should -Be 0
            $script:DirectWrites.Count | Should -Be 0
            Should -Invoke Remove-PolicyRegistryValue -Times 0
            Should -Invoke Remove-ItemProperty -Times 0
        }

        It 'overwrites stale paired values when changing from days to months to All' {
            $effectiveValues = @{}
            foreach ($window in @('1 week', '1 month', 'All')) {
                $EmailCacheTime = $window
                $script:PolicyWrites.Clear()
                $script:DirectWrites.Clear()
                . $officeBlock
                $writes = $script:PolicyWrites
                foreach ($write in $writes) { $effectiveValues[$write.RegistryValue] = $write.RegistryData }
                $expectedMonths = if ($window -eq '1 month') { 1 } else { 0 }
                $expectedDays = if ($window -eq '1 week') { 7 } else { 0 }
                Assert-PolicyDword 'SyncWindowSetting' $expectedMonths $cacheKey -Scope User
                Assert-PolicyDword 'SyncWindowSettingDays' $expectedDays $cacheKey -Scope User
                $effectiveValues.SyncWindowSetting | Should -Be $expectedMonths
                $effectiveValues.SyncWindowSettingDays | Should -Be $expectedDays
            }
        }

        It 'preserves independent non-policy calendar settings and Office update controls' {
            $EmailCacheTime = 'Unchanged'
            $CalendarWindowScope = 'PrimaryCalendar'
            $AutomaticUpdates = 'Disabled'
            . $officeBlock
            $calendarKey = 'HKLM:\DefaultUser\Software\Microsoft\Office\16.0\Outlook\Cached Mode'
            Assert-PolicyDword 'CalendarSyncWindowSetting' 1 $calendarKey -Direct
            Assert-PolicyDword 'CalendarSyncWindowSettingMonths' 1 $calendarKey -Direct
            $updateKey = 'SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate'
            Assert-PolicyDword 'HideUpdateNotifications' 1 $updateKey
            Assert-PolicyDword 'HideEnableDisableUpdates' 1 $updateKey
            Assert-PolicyDword 'EnableAutomaticUpdates' 0 $updateKey
            Assert-PolicyDword 'Enable' 1 $cacheKey -Scope User
        }

        It 'uses the AVD image article defaults' {
            $defaults = @{}
            foreach ($parameter in $officeAst.ParamBlock.Parameters) {
                $defaults[$parameter.Name.VariablePath.UserPath] = $parameter.DefaultValue.SafeGetValue()
            }
            $defaults.AutomaticUpdates | Should -Be 'Disabled'
            $defaults.EmailCacheTime | Should -Be '1 month'
            $defaults.CalendarWindowScope | Should -Be 'PrimaryCalendar'
            $defaults.CalendarWindowMonths | Should -Be 1
            $AutomaticUpdates = $defaults.AutomaticUpdates
            $EmailCacheTime = $defaults.EmailCacheTime
            $CalendarWindowScope = $defaults.CalendarWindowScope
            $CalendarWindowMonths = $defaults.CalendarWindowMonths
            . $officeBlock
            Assert-PolicyDword 'SyncWindowSetting' 1 $cacheKey -Scope User
            Assert-PolicyDword 'SyncWindowSettingDays' 0 $cacheKey -Scope User
            Assert-PolicyDword 'Enable' 1 $cacheKey -Scope User
        }

        It 'enables automatic updates explicitly' {
            $EmailCacheTime = 'Unchanged'
            $AutomaticUpdates = 'Enabled'
            . $officeBlock
            Assert-PolicyDword 'EnableAutomaticUpdates' 1 'SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate'
        }

        It 'removes managed values for NotConfigured' {
            $EmailCacheTime = 'NotConfigured'
            $CalendarWindowScope = 'NotConfigured'
            $AutomaticUpdates = 'NotConfigured'
            . $officeBlock
            foreach ($valueName in @('Enable', 'SyncWindowSetting', 'SyncWindowSettingDays')) {
                Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
                    $Scope -eq 'User' -and $RegistryKeyPath -eq $cacheKey -and $RegistryValue -eq $valueName
                }
            }
            Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'Computer' -and $RegistryValue -eq 'EnableAutomaticUpdates'
            }
            foreach ($valueName in @('CalendarSyncWindowSetting', 'CalendarSyncWindowSettingMonths')) {
                Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter {
                    $Path -eq 'HKLM:\DefaultUser\Software\Microsoft\Office\16.0\Outlook\Cached Mode' -and $Name -eq $valueName
                }
            }
            $script:DirectWrites.Count | Should -Be 0
        }

        It 'retains Cached Mode when removing the mail window but actively configuring calendars' {
            $EmailCacheTime = 'NotConfigured'
            $CalendarWindowScope = 'AllCalendars'
            . $officeBlock
            Assert-PolicyDword 'Enable' 1 $cacheKey -Scope User
            Should -Invoke Remove-PolicyRegistryValue -Times 0 -ParameterFilter { $RegistryValue -eq 'Enable' }
        }

        It 'disables calendar windowing without enabling Cached Mode or writing dormant months' {
            $EmailCacheTime = 'Unchanged'
            $CalendarWindowScope = 'Disabled'
            . $officeBlock
            Assert-PolicyDword 'CalendarSyncWindowSetting' 0 'HKLM:\DefaultUser\Software\Microsoft\Office\16.0\Outlook\Cached Mode' -Direct
            @($script:DirectWrites | Where-Object RegistryValue -eq CalendarSyncWindowSettingMonths).Count | Should -Be 0
            @($script:PolicyWrites | Where-Object RegistryValue -eq Enable).Count | Should -Be 0
        }

        It 'reconciles persisted set and deletion entries while preserving unrelated values' {
            $entries = [Collections.Generic.List[hashtable]]::new()
            Set-PRegEntry -Entries $entries -Key Unrelated -Name Preserve -Type 4 -Data ([BitConverter]::GetBytes([uint32]42))
            $policyPath = Join-Path $TestDrive 'OfficeRegistry.pol'
            foreach ($name in @('SearchValue', '**Del.SearchValue', 'SearchValue')) {
                Set-PRegEntry -Entries $entries -Key $cacheKey -Name $name -Type 4 -Data ([BitConverter]::GetBytes([uint32]1))
                Write-PRegFile -Path $policyPath -Entries $entries
                $entries = Read-PRegFile $policyPath
                @($entries | Where-Object Key -eq $cacheKey).Count | Should -Be 1
                @($entries | Where-Object Name -eq $name).Count | Should -Be 1
                @($entries | Where-Object { $_.Key -eq 'Unrelated' -and $_.Name -eq 'Preserve' }).Count | Should -Be 1
            }
        }

        It 'previews without creating files or requiring staged templates' {
            $previewRoot = Join-Path $TestDrive 'Preview'
            $null = [IO.Directory]::CreateDirectory($previewRoot)
            $previewPath = Join-Path $previewRoot 'OfficePreview.ps1'
            [IO.File]::WriteAllText($previewPath, [IO.File]::ReadAllText($officePath))
            $savedEnvironment = @{}
            foreach ($name in @('SystemRoot', 'WINDIR', 'TEMP', 'SystemDrive')) {
                $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
                [Environment]::SetEnvironmentVariable($name, $previewRoot)
            }
            try {
                & $previewPath -WhatIf
                @(Get-ChildItem $previewRoot -Recurse -Force | Where-Object Name -ne 'OfficePreview.ps1').Count | Should -Be 0
                { & $previewPath -WhatIf -CalendarWindowScope Unchanged -CalendarWindowMonths 3 } | Should -Throw '*CalendarWindowMonths requires*'
            }
            finally {
                foreach ($name in $savedEnvironment.Keys) {
                    [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name])
                }
            }
        }
    }
}

Describe 'Image Build browser policy customization pipeline' {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\imageBuild\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $runnerPath = Join-Path $repoRoot 'deployments\shared\scripts\Invoke-Customization.ps1'
        $runnerAst = [Management.Automation.Language.Parser]::ParseFile($runnerPath, [ref]$null, [ref]$null)
        foreach ($definition in $runnerAst.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            if ($definition.Name -ne 'Invoke-ArtifactDownload') {
                . ([scriptblock]::Create($definition.Extent.Text))
            }
        }
        function Invoke-ArtifactDownload {
            param($Uri, $DestinationPath, $TokenUri)
            Copy-Item -LiteralPath $script:fixtureArchive -Destination $DestinationPath -ErrorAction Stop
        }
        function Start-Sleep { param($Seconds) }
        $mainTry = $runnerAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.TryStatementAst] } | Select-Object -Last 1
        $bodyText = $mainTry.Body.Extent.Text
        $runnerBody = [scriptblock]::Create($bodyText.Substring(1, $bodyText.Length - 2))
        function Find-EmbeddedCustomizationRunner {
            param($Node)
            if ($Node -is [string]) {
                if ($Node.Contains('function ConvertTo-ArtifactInvocation')) { $Node }
            }
            elseif ($Node -is [System.Collections.IDictionary]) {
                foreach ($value in $Node.Values) { Find-EmbeddedCustomizationRunner $value }
            }
            elseif ($Node -is [System.Collections.IEnumerable]) {
                foreach ($value in $Node) { Find-EmbeddedCustomizationRunner $value }
            }
        }
    }

    It 'embeds the same runner in Image Build and forwards customization arguments' {
        $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\imageBuild\imageBuild.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 256
        $embedded = @(Find-EmbeddedCustomizationRunner $template)
        $embedded.Count | Should -BeGreaterThan 0
        $source = (Get-Content -LiteralPath $runnerPath -Raw).Replace("`r`n", "`n")
        foreach ($scriptText in $embedded) { $scriptText.Replace("`r`n", "`n") | Should -BeExactly $source }
        $module = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\imageBuild\modules\applyCustomization.bicep') -Raw
        $module | Should -Match "(?s)name: 'Arguments'\s+value: customization\.arguments!"
    }

    It 'passes Office managed objects and Skype settings through the ZIP runner while replacing only the add-in list' {
        $artifact = 'Configure-Office365Policy'
        $artifactRoot = Join-Path $repoRoot "customer-examples\artifacts\$artifact"
        $artifactPath = Join-Path $artifactRoot 'Configure-Office365.ps1'
        $artifactAst = [Management.Automation.Language.Parser]::ParseFile($artifactPath, [ref]$null, [ref]$null)
        foreach ($definition in $artifactAst.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false) |
            Where-Object Name -In @('Set-PRegEntry', 'Read-PRegFile', 'Write-PRegFile')) {
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $script:_PRegEnc = [Text.Encoding]::Unicode

        $fixture = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $packageRoot = Join-Path $fixture 'package'
        $null = New-Item -Path $packageRoot -ItemType Directory -Force
        Copy-Item -LiteralPath $artifactPath -Destination $packageRoot
        Copy-Item -LiteralPath (Join-Path $artifactRoot 'AdminTemplates') -Destination $packageRoot -Recurse
        $script:fixtureArchive = Join-Path $fixture "$artifact.zip"
        Compress-Archive -Path (Join-Path $packageRoot '*') -DestinationPath $script:fixtureArchive
        $savedEnvironment = @{}
        foreach ($key in @('SystemRoot', 'WINDIR', 'TEMP', 'SUPPRESS_FILELOG')) {
            $savedEnvironment[$key] = [Environment]::GetEnvironmentVariable($key)
        }
        $originalLocation = Get-Location
        try {
            $env:SystemRoot = Join-Path $fixture 'Windows'
            $env:WINDIR = $env:SystemRoot
            $env:TEMP = Join-Path $fixture 'Temp'
            $null = New-Item -Path (Join-Path $env:SystemRoot 'Logs'), $env:TEMP -ItemType Directory -Force
            $addinKey = 'Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency\AddinList'
            $userPolicy = Join-Path $env:SystemRoot 'System32\GroupPolicy\User\Registry.pol'
            $entries = [Collections.Generic.List[hashtable]]::new()
            Set-PRegEntry -Entries $entries -Key $addinKey -Name '**DelVals.' -Type 1 -Data ([byte[]](0, 0))
            Set-PRegEntry -Entries $entries -Key $addinKey -Name 'Vendor.Existing' -Type 1 -Data ([Text.Encoding]::Unicode.GetBytes("2`0"))
            Set-PRegEntry -Entries $entries -Key $addinKey -Name '**Del.Vendor.Required' -Type 1 -Data ([byte[]](0, 0))
            Set-PRegEntry -Entries $entries -Key 'Software\Other' -Name 'Preserve' -Type 4 -Data ([BitConverter]::GetBytes([uint32]42))
            Write-PRegFile -Path $userPolicy -Entries $entries

            $Name = $artifact
            $Arguments = "-AutomaticUpdates Unchanged -EmailCacheTime Unchanged -CalendarWindowScope Unchanged -OutlookManagedAddins @(@{'Vendor.Required'=1},@{'Vendor.Blocked'=0},@{'Vendor.Optional'=2}) -OutlookBlockUnmanagedAddins Enabled -SkypePasswordStorage Disabled"
            $Uri = 'https://artifacts.example.invalid/office.zip'
            $BlobStorageSuffix = 'storage.example.invalid'
            $UserAssignedIdentityClientId = ''
            $APIVersion = '2018-02-01'
            $BuildDir = Join-Path $fixture 'Build'
            $SuccessExitCodes = '0,3010'
            $LogFile = Join-Path $env:SystemRoot "Logs\$Name.log"
            & $runnerBody | Out-Null

            $actual = Read-PRegFile -Path $userPolicy
            $list = @($actual | Where-Object Key -EQ $addinKey)
            @($list | Where-Object Name -EQ '**DelVals.').Count | Should -Be 1
            $list[0].Name | Should -Be '**DelVals.'
            @($list | Where-Object Name -EQ '**Del.Vendor.Required').Count | Should -Be 0
            @($list | Where-Object Name -EQ 'Vendor.Existing').Count | Should -Be 0
            foreach ($pair in @(
                @{ Name = 'Vendor.Required'; Value = '1' }
                @{ Name = 'Vendor.Blocked'; Value = '0' }
                @{ Name = 'Vendor.Optional'; Value = '2' }
            )) {
                $entry = @($list | Where-Object Name -EQ $pair.Name)
                $entry.Count | Should -Be 1
                $entry[0].Type | Should -Be 1
                [Text.Encoding]::Unicode.GetString($entry[0].Data).TrimEnd([char]0) | Should -BeExactly $pair.Value
            }
            @($list | Where-Object Name -EQ 'policyon').Count | Should -Be 0
            $block = @($actual | Where-Object { $_.Key -eq 'Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency' -and $_.Name -eq 'restricttolist' })
            $block.Count | Should -Be 1
            $block[0].Type | Should -Be 4
            [BitConverter]::ToUInt32($block[0].Data, 0) | Should -Be 1
            @($actual | Where-Object { $_.Key -eq 'Software\Other' -and $_.Name -eq 'Preserve' }).Count | Should -Be 1
            $machine = Read-PRegFile -Path (Join-Path $env:SystemRoot 'System32\GroupPolicy\Machine\Registry.pol')
            $skype = @($machine | Where-Object { $_.Key -eq 'SOFTWARE\Policies\Microsoft\Office\16.0\Lync' -and $_.Name -eq 'savepassword' })
            $skype.Count | Should -Be 1
            $skype[0].Type | Should -Be 4
            [BitConverter]::ToUInt32($skype[0].Data, 0) | Should -Be 0
        }
        finally {
            Set-Location -LiteralPath $originalLocation
            foreach ($key in $savedEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($key, $savedEnvironment[$key])
            }
        }
    }

    It 'passes a simulated Portal or parameter-file list through the ZIP runner to <Browser> Registry.pol' -TestCases @(
        @{ Browser = 'Edge'; BrowserKey = 'Software\Policies\Microsoft\Edge' }
        @{ Browser = 'Chrome'; BrowserKey = 'Software\Policies\Google\Chrome' }
    ) {
        param($Browser, $BrowserKey)
        $artifact = "Configure-${Browser}Policy"
        $artifactRoot = Join-Path $repoRoot "customer-examples\artifacts\$artifact"
        $readme = Get-Content -LiteralPath (Join-Path $artifactRoot 'README.md') -Raw
        $portalExample = [regex]::Match($readme, '(?s)```text\s*\r?\n(-AutoSelectCertificateForUrls [^\r\n]+)\r?\n```')
        $parameterExample = [regex]::Match($readme, '(?s)```json\s*\r?\n("vdiCustomizations":\s*\{.*?\})\r?\n```')
        $portalExample.Success | Should -BeTrue
        $parameterExample.Success | Should -BeTrue
        $parameterFile = ('{' + $parameterExample.Groups[1].Value + '}') | ConvertFrom-Json

        $fixture = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $packageRoot = Join-Path $fixture 'package'
        $null = New-Item -Path $packageRoot -ItemType Directory -Force
        Copy-Item -LiteralPath (Join-Path $artifactRoot "$artifact.ps1") -Destination $packageRoot
        Copy-Item -LiteralPath (Join-Path $artifactRoot 'AdminTemplates') -Destination $packageRoot -Recurse
        $script:fixtureArchive = Join-Path $fixture "$artifact.zip"
        Compress-Archive -Path (Join-Path $packageRoot '*') -DestinationPath $script:fixtureArchive

        $imageStep = $form.view.properties.steps | Where-Object name -eq 'imageCustomizations'
        $grid = @($imageStep.elements | Where-Object name -eq 'customSoftware' | ForEach-Object { $_.elements } | Where-Object name -eq 'vdiCustomizations')
        $grid.Count | Should -Be 1
        @($grid[0].constraints.columns | Where-Object { $_.id -eq 'arguments' -and $_.element.type -eq 'Microsoft.Common.TextBox' }).Count | Should -Be 1
        $row = @{ name = $artifact; blobNameOrUri = "$artifact.zip"; arguments = $portalExample.Groups[1].Value }
        $steps = @{ imageCustomizations = @{ customSoftware = @{ addVDICustomSoftware = $true; vdiCustomizations = @($row) } } }
        $portalRows = Invoke-CuiExpression $form.view.outputs.parameters.vdiCustomizations $steps
        $portalRows.Count | Should -Be 1
        $parameterFile.vdiCustomizations.value[0].arguments | Should -BeExactly $portalRows[0].arguments

        $originalEnvironment = @{}
        foreach ($key in @('SystemRoot', 'WINDIR', 'TEMP', 'SUPPRESS_FILELOG')) {
            $originalEnvironment[$key] = [Environment]::GetEnvironmentVariable($key)
        }
        $originalLocation = Get-Location
        try {
            $env:SystemRoot = Join-Path $fixture 'Windows'
            $env:WINDIR = $env:SystemRoot
            $env:TEMP = Join-Path $fixture 'Temp'
            $null = New-Item -Path (Join-Path $env:SystemRoot 'Logs'), $env:TEMP -ItemType Directory -Force
            $Name = $artifact
            $Arguments = $portalRows[0].arguments
            $Uri = "https://artifacts.example.invalid/$artifact.zip"
            $BlobStorageSuffix = 'storage.example.invalid'
            $UserAssignedIdentityClientId = ''
            $APIVersion = '2018-02-01'
            $BuildDir = Join-Path $fixture 'Build'
            $SuccessExitCodes = '0,3010'
            $LogFile = Join-Path $env:SystemRoot "Logs\$Name.log"
            & $runnerBody | Out-Null

            $artifactAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $artifactRoot "$artifact.ps1"), [ref]$null, [ref]$null)
            $readDefinition = $artifactAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Read-PRegFile' }, $false)
            . ([scriptblock]::Create($readDefinition.Extent.Text))
            $script:_PRegEnc = [Text.Encoding]::Unicode
            $policyFile = Join-Path $env:SystemRoot 'System32\GroupPolicy\Machine\Registry.pol'
            $allEntries = Read-PRegFile -Path $policyFile
            $entries = @($allEntries | Where-Object { $_.Key -eq "$BrowserKey\AutoSelectCertificateForUrls" -and $_.Name -in @('1', '2') })
            $entries.Count | Should -Be 2
            $first = [Text.Encoding]::Unicode.GetString(($entries | Where-Object Name -eq '1').Data).TrimEnd([char]0) | ConvertFrom-Json
            $second = [Text.Encoding]::Unicode.GetString(($entries | Where-Object Name -eq '2').Data).TrimEnd([char]0) | ConvertFrom-Json
            $first.pattern | Should -Be 'https://app.example.gov'
            $first.filter.ISSUER.CN | Should -Be 'Example Issuing CA'
            $second.pattern | Should -Be 'https://portal.example.gov'
        }
        finally {
            Set-Location -LiteralPath $originalLocation
            foreach ($key in $originalEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($key, $originalEnvironment[$key])
            }
        }
    }
}

Describe 'Policy file lifecycle: <Name>' -ForEach @(
    @{ Name = 'Configure-ChromePolicy'; File = 'Configure-ChromePolicy.ps1' }
    @{ Name = 'Configure-DNSClientPolicy'; File = 'Configure-DNSClientPolicy.ps1' }
    @{ Name = 'Configure-EdgePolicy'; File = 'Configure-EdgePolicy.ps1' }
    @{ Name = 'Configure-Office365Policy'; File = 'Configure-Office365.ps1' }
    @{ Name = 'Configure-OneDrivePolicy'; File = 'Configure-OneDrivePolicy.ps1' }
    @{ Name = 'Configure-PointAndPrintPolicy'; File = 'Configure-PointAndPrintPolicy.ps1' }
    @{ Name = 'Configure-WindowsTimePolicy'; File = 'Configure-WindowsTimePolicy.ps1' }
    @{ Name = 'Configure-WindowsUpdatePolicy'; File = 'Configure-WindowsUpdatePolicy.ps1' }
) {
    BeforeAll {
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) "customer-examples/artifacts/$Name/$File"
        $syntax = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        foreach ($definition in $syntax.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $originalSystemRoot = $env:SystemRoot
    }
    BeforeEach {
        $env:SystemRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $script:_PolQueue = [Collections.Generic.List[hashtable]]::new()
        $policyPath = Join-Path $env:SystemRoot 'System32/GroupPolicy/Machine/Registry.pol'
    }
    AfterEach { $env:SystemRoot = $originalSystemRoot }

    It 'round-trips set/remove/set without stale directives or unrelated-policy loss' {
        Set-PolicyRegistryValue Computer 'Software\Policies\Fixture' Value DWORD 1
        Set-PolicyRegistryValue Computer 'Software\Policies\Unrelated' Preserve DWORD 42
        Invoke-PolicyUpdate
        Remove-PolicyRegistryValue Computer 'Software\Policies\Fixture' Value
        Invoke-PolicyUpdate
        $entries = Read-PRegFile $policyPath
        @($entries | Where-Object Name -eq Value).Count | Should -Be 0
        @($entries | Where-Object Name -eq '**Del.Value').Count | Should -Be 1
        Set-PolicyRegistryValue Computer 'Software\Policies\Fixture' Value DWORD 2
        Invoke-PolicyUpdate
        $entries = Read-PRegFile $policyPath
        @($entries | Where-Object Name -eq '**Del.Value').Count | Should -Be 0
        $value = @($entries | Where-Object Name -eq Value)
        $value.Count | Should -Be 1
        [BitConverter]::ToUInt32($value[0].Data, 0) | Should -Be 2
        @($entries | Where-Object { $_.Key -eq 'Software\Policies\Unrelated' -and $_.Name -eq 'Preserve' }).Count | Should -Be 1
    }
    It 'replaces a named list and preserves unrelated keys' {
        Set-PolicyRegistryValue Computer 'Software\Policies\Fixture\List' old.example.com String old.example.com
        Set-PolicyRegistryValue Computer 'Software\Policies\Fixture\List' other.example.com String other.example.com
        Set-PolicyRegistryValue Computer 'Software\Policies\Unrelated' Preserve DWORD 42
        Invoke-PolicyUpdate
        Clear-PolicyRegistryKeyValues Computer 'Software\Policies\Fixture\List'
        Set-PolicyRegistryValue Computer 'Software\Policies\Fixture\List' new.example.com String new.example.com
        Invoke-PolicyUpdate
        $entries = Read-PRegFile $policyPath
        @($entries | Where-Object Name -in @('old.example.com', 'other.example.com')).Count | Should -Be 0
        @($entries | Where-Object Name -eq new.example.com).Count | Should -Be 1
        @($entries | Where-Object Name -eq Preserve).Count | Should -Be 1
        Clear-PolicyRegistryKeyValues Computer 'Software\Policies\Fixture\List'
        Invoke-PolicyUpdate
        $entries = Read-PRegFile $policyPath
        @($entries | Where-Object Name -eq new.example.com).Count | Should -Be 0
    }
    It 'refuses a malformed header without overwriting existing bytes' -TestCases @(
        @{ Bytes = [byte[]]@(1, 2, 3) }
        @{ Bytes = [Text.Encoding]::ASCII.GetBytes('invalid existing policy') }
        @{ Bytes = [byte[]]@(0x50, 0x52, 0x65, 0x67, 2, 0, 0, 0) }
    ) {
        param($Bytes)
        $null = New-Item (Split-Path $policyPath) -ItemType Directory -Force
        [IO.File]::WriteAllBytes($policyPath, $Bytes)
        Set-PolicyRegistryValue Computer 'Software\Policies\Fixture' Value DWORD 1
        { Invoke-PolicyUpdate } | Should -Throw
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($policyPath)) | Should -Be ([Convert]::ToBase64String($Bytes))
    }

    It 'refuses a damaged record without overwriting existing bytes' -TestCases @(
        @{ Corruption = 'opening bracket' }, @{ Corruption = 'key delimiter' },
        @{ Corruption = 'type delimiter' }, @{ Corruption = 'data size' }, @{ Corruption = 'closing bracket' }
    ) {
        param($Corruption)
        Set-PolicyRegistryValue Computer K V DWORD 1
        Invoke-PolicyUpdate
        $bytes = [IO.File]::ReadAllBytes($policyPath)
        switch ($Corruption) {
            'opening bracket' { $bytes[8] = 0x5C }
            'key delimiter' { $bytes[14] = 0x3A }
            'type delimiter' { $bytes[26] = 0x3A }
            'data size' { $bytes[28] = 0xFF }
            'closing bracket' { $bytes[$bytes.Length - 2] = 0x5C }
        }
        [IO.File]::WriteAllBytes($policyPath, $bytes)
        Set-PolicyRegistryValue Computer K V DWORD 2
        { Invoke-PolicyUpdate } | Should -Throw
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($policyPath)) | Should -Be ([Convert]::ToBase64String($bytes))
    }

    It 'removes legacy OneDrive namespace instructions without disturbing unrelated entries' -Skip:($Name -ne 'Configure-OneDrivePolicy') {
        $namespaceKey = 'SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
        Set-PolicyRegistryValue Computer 'Software\Policies\Unrelated' Preserve DWORD 42
        Invoke-PolicyUpdate
        $entries = Read-PRegFile $policyPath
        $entries.Add(@{ Key = $namespaceKey; Name = 'System.IsPinnedToNameSpaceTree'; Type = 4; Size = 4; Data = [BitConverter]::GetBytes([uint32]0) })
        $deleteData = [Text.Encoding]::Unicode.GetBytes(" `0")
        $entries.Add(@{ Key = $namespaceKey; Name = '**Del.System.IsPinnedToNameSpaceTree'; Type = 1; Size = $deleteData.Length; Data = $deleteData })
        $entries.Add(@{ Key = $namespaceKey; Name = 'Unrelated'; Type = 4; Size = 4; Data = [BitConverter]::GetBytes([uint32]7) })
        Write-PRegFile -Path $policyPath -Entries $entries

        Set-PolicyRegistryValue Computer 'Software\Policies\Another' Value DWORD 1
        Invoke-PolicyUpdate
        $entries = Read-PRegFile $policyPath
        @($entries | Where-Object { $_.Key -ieq $namespaceKey -and $_.Name -iin @('System.IsPinnedToNameSpaceTree', '**Del.System.IsPinnedToNameSpaceTree') }).Count | Should -Be 0
        @($entries | Where-Object { $_.Key -ieq $namespaceKey -and $_.Name -eq 'Unrelated' }).Count | Should -Be 1
        @($entries | Where-Object { $_.Key -eq 'Software\Policies\Unrelated' -and $_.Name -eq 'Preserve' }).Count | Should -Be 1
    }

    It 'writes the personal OneDrive namespace directly without recreating an existing key' -Skip:($Name -ne 'Configure-OneDrivePolicy') {
        Mock Write-Log {}
        Mock Invoke-PolicyUpdate {}
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
        Mock New-Item { throw 'Existing namespace key must not be recreated.' }
        Mock New-ItemProperty {}
        $configuration = $syntax.EndBlock.Statements | Where-Object { $_.Extent.Text.StartsWith('If ($TenantID -and') }
        $TenantID = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        $AllowedTenantIds = @($TenantID)
        $ResetPolicy = @()
        $WarningMinDiskSpaceLimitInMB = $null
        $MinDiskSpaceLimitInMB = $null
        $personalNamespacePath = 'HKLM:\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
        & ([scriptblock]::Create($configuration.Extent.Text))
        Should -Invoke New-ItemProperty -Times 1 -Exactly -ParameterFilter {
            $Path -eq $personalNamespacePath -and $Name -eq 'System.IsPinnedToNameSpaceTree' -and $Value -eq 0 -and $PropertyType -eq 'DWord'
        }
        @($script:_PolQueue | Where-Object { $_.Key -like '*018D5C66*' }).Count | Should -Be 0
        $ResetPolicy = @('DisablePersonalSync')
        & ([scriptblock]::Create($configuration.Extent.Text))
        Should -Invoke New-ItemProperty -Times 1 -Exactly
    }

    It 'removes selected OneDrive values with the correct policy scopes' -Skip:($Name -ne 'Configure-OneDrivePolicy') {
        Mock Write-Log {}
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
        Mock Get-Item {
            $key = [pscustomobject]@{}
            $key | Add-Member -MemberType ScriptMethod -Name GetValueNames -Value { @('System.IsPinnedToNameSpaceTree', 'Unrelated') }
            $key
        } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
        Mock Remove-ItemProperty {}
        $personalNamespacePath = 'HKLM:\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
        $resetStatements = $syntax.EndBlock.Statements | Where-Object {
            $_.Extent.Text.StartsWith('foreach ($policyName in $ResetPolicy)') -and $_.Extent.Text -match 'Clear-PolicyRegistryKeyValues'
        }
        $ResetPolicy = @('KnownFolderMove', 'DisablePersonalSync', 'WarningMinDiskSpaceLimitInMB', 'AllowTenantList')
        & ([scriptblock]::Create($resetStatements.Extent.Text))
        @($script:_PolQueue | Where-Object { $_.Scope -eq 'Computer' -and $_.Name -like '**Del.KFM*' }).Count | Should -Be 4
        @($script:_PolQueue | Where-Object { $_.Scope -eq 'User' -and $_.Name -eq '**Del.DisablePersonalSync' }).Count | Should -Be 1
        @($script:_PolQueue | Where-Object { $_.Key -like '*018D5C66*' }).Count | Should -Be 0
        Should -Invoke Remove-ItemProperty -Times 1 -Exactly -ParameterFilter {
            $LiteralPath -eq $personalNamespacePath -and $Name -eq 'System.IsPinnedToNameSpaceTree'
        }
        @($script:_PolQueue | Where-Object Name -eq '**Del.WarningMinDiskSpaceLimitInMB').Count | Should -Be 1
        @($script:_PolQueue | Where-Object { $_.Key -like '*\AllowTenantList' -and $_.Name -eq '**DelVals.' }).Count | Should -Be 1
    }
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $artifactRoot = Join-Path $repoRoot 'customer-examples/artifacts'
    function Import-ArtifactFunctions {
        param([string]$Path)
        $parseErrors = $null
        $syntax = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$parseErrors)
        if ($parseErrors) { throw $parseErrors }
        foreach ($definition in $syntax.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            . ([scriptblock]::Create("function global:$($definition.Name) $($definition.Body.Extent.Text)"))
        }
    }
}

Describe 'Windows Time NTP policy' {
    BeforeAll {
        $timePath = Join-Path $artifactRoot 'Configure-WindowsTimePolicy\Configure-WindowsTimePolicy.ps1'
        Import-ArtifactFunctions (Join-Path $artifactRoot 'Configure-DNSClientPolicy\Configure-DNSClientPolicy.ps1')
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $originalSystemRoot = $env:SystemRoot
    }
    BeforeEach {
        $sandbox = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $env:SystemRoot = $sandbox
        $machine = Join-Path $sandbox 'System32\GroupPolicy\Machine'
        $null = New-Item -ItemType Directory -Path $machine -Force
        $policyPath = Join-Path $machine 'Registry.pol'
        $gptPath = Join-Path (Split-Path -Parent $machine) 'gpt.ini'
    }
    AfterEach { $env:SystemRoot = $originalSystemRoot }

    It 'stages and resets only its machine settings while preserving unrelated policy' {
        $entries = [Collections.Generic.List[hashtable]]::new()
        $parameters = 'Software\Policies\Microsoft\W32time\Parameters'
        $client = 'Software\Policies\Microsoft\W32time\TimeProviders\NtpClient'
        Set-PRegEntry $entries $parameters '**DelVals.' 1 ([byte[]](0, 0))
        Set-PRegEntry $entries $parameters '**Del.NtpServer' 1 ([byte[]](0, 0))
        Set-PRegEntry $entries $client 'SpecialPollInterval' 4 ([BitConverter]::GetBytes([uint32]2048))
        Set-PRegEntry $entries 'Software\Unrelated' 'Keep' 4 ([BitConverter]::GetBytes([uint32]42))
        Write-PRegFile $policyPath $entries
        [IO.File]::WriteAllText($gptPath, "[General]`r`nVersion=131075`r`ngPCUserExtensionNames=[user]`r`n[Other]`r`nKeep=1`r`n")

        & $timePath -Peers 'ntp1.example.com', '192.0.2.1', 'ntp2.example.com,0x8', 'ntp3.example.com,0x9'
        & $timePath -Peers 'ntp1.example.com', '192.0.2.1', 'ntp2.example.com,0x8', 'ntp3.example.com,0x9'
        $result = Read-PRegFile $policyPath
        $server = @($result | Where-Object { $_.Key -eq $parameters -and $_.Name -eq 'NtpServer' })
        $server.Count | Should -Be 1
        $server[0].Type | Should -Be 1
        [Text.Encoding]::Unicode.GetString($server[0].Data).TrimEnd([char]0) |
            Should -BeExactly 'ntp1.example.com,0x8 192.0.2.1,0x8 ntp2.example.com,0x8 ntp3.example.com,0x9'
        $type = @($result | Where-Object { $_.Key -eq $parameters -and $_.Name -eq 'Type' })
        $type.Count | Should -Be 1
        $type[0].Type | Should -Be 1
        [Text.Encoding]::Unicode.GetString($type[0].Data).TrimEnd([char]0) | Should -BeExactly 'NTP'
        $enabled = @($result | Where-Object { $_.Key -eq $client -and $_.Name -eq 'Enabled' })
        $enabled.Count | Should -Be 1
        $enabled[0].Type | Should -Be 4
        [BitConverter]::ToUInt32($enabled[0].Data, 0) | Should -Be 1
        @($result | Where-Object { $_.Name -eq '**Del.NtpServer' }).Count | Should -Be 0
        @($result | Where-Object { $_.Name -eq '**DelVals.' }).Count | Should -Be 1
        @($result | Where-Object { $_.Name -eq 'SpecialPollInterval' }).Count | Should -Be 1
        @($result | Where-Object { $_.Name -eq 'Keep' }).Count | Should -Be 1
        $result.Count | Should -Be 6
        Test-Path (Join-Path $sandbox 'System32\GroupPolicy\User\Registry.pol') | Should -BeFalse
        $gpt = [IO.File]::ReadAllText($gptPath)
        $gpt | Should -Match '(?m)^Version=131077\r?$'
        $gpt | Should -Match 'gPCUserExtensionNames=\[user\]'
        $gpt | Should -Match '(?s)\[Other\]\r?\nKeep=1'

        & $timePath -Reset
        $result = Read-PRegFile $policyPath
        foreach ($name in @('NtpServer', 'Type', 'Enabled')) {
            @($result | Where-Object { $_.Name -eq $name }).Count | Should -Be 0
            @($result | Where-Object { $_.Name -eq "**Del.$name" }).Count | Should -Be 1
        }
        @($result | Where-Object { $_.Name -eq 'SpecialPollInterval' }).Count | Should -Be 1
        @($result | Where-Object { $_.Name -eq 'Keep' }).Count | Should -Be 1
    }

    It 'rejects invalid input and malformed policy without overwriting existing bytes' {
        foreach ($arguments in @(@{}, @{ Peers = 'ntp.example.com,0x1' }, @{ Peers = '999.999.999.999,0x8' },
            @{ Peers = 'ntp.example.com,0x8,0x9' }, @{ Peers = @('ntp.example.com', '') },
            @{ Peers = 'ntp.example.com,0x8'; Reset = $true })) {
            { & $timePath @arguments } | Should -Throw
            Test-Path $policyPath | Should -BeFalse
        }
        [IO.File]::WriteAllBytes($policyPath, [byte[]](1, 2, 3))
        { & $timePath -Peers 'ntp.example.com,0x8' } | Should -Throw
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($policyPath)) | Should -Be 'AQID'
        Test-Path $gptPath | Should -BeFalse
        [IO.File]::WriteAllBytes($policyPath, [byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0))
        [IO.File]::WriteAllText($gptPath, "[General]`r`nVersion=invalid`r`n")
        { & $timePath -Peers 'ntp.example.com,0x8' } | Should -Throw
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($policyPath)) | Should -Be 'UFJlZwEAAAA='
        [IO.File]::ReadAllText($gptPath) | Should -Be "[General]`r`nVersion=invalid`r`n"
    }
}

Describe 'DNS suffix search order policy' {
    BeforeAll {
        $path = Join-Path $artifactRoot 'Configure-DNSClientPolicy/Configure-DNSClientPolicy.ps1'
        Import-ArtifactFunctions $path
    }
    BeforeEach {
        Mock Set-PolicyRegistryValue {}
        Mock Remove-PolicyRegistryValue {}
    }
    It 'writes the ordered suffixes as machine policy, not adapter configuration' {
        Set-DNSSuffixSearchPolicy -State Enabled -Suffixes @('corp.example.com', 'example.com')
        Should -Invoke Set-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
            $Scope -eq 'Computer' -and $RegistryKeyPath -eq 'Software\Policies\Microsoft\Windows NT\DNSClient' -and
            $RegistryValue -eq 'SearchList' -and $RegistryType -eq 'String' -and
            $RegistryData -ceq 'corp.example.com,example.com'
        }
    }
    It 'rejects an enabled policy without suffixes' {
        { Set-DNSSuffixSearchPolicy -State Enabled -Suffixes @() } | Should -Throw
        Should -Invoke Set-PolicyRegistryValue -Times 0
    }
    It 'removes policy for <State>' -TestCases @(@{ State = 'Disabled' }, @{ State = 'NotConfigured' }) {
        param($State)
        Set-DNSSuffixSearchPolicy -State $State
        Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'SearchList' }
    }
}

Describe 'DNS parameter defaults' {
    BeforeAll {
        $path = Join-Path $artifactRoot 'Configure-DNSClientPolicy/Configure-DNSClientPolicy.ps1'
        Import-ArtifactFunctions $path
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $originalSystemRoot = $env:SystemRoot
    }
    BeforeEach {
        $sandbox = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item "$sandbox/PolicyDefinitions" -ItemType Directory -Force
        Copy-Item "$originalSystemRoot/PolicyDefinitions/DnsClient.admx" "$sandbox/PolicyDefinitions"
        $env:SystemRoot = $sandbox
        $policyPath = Join-Path $sandbox 'System32/GroupPolicy/Machine/Registry.pol'
    }
    AfterEach { $env:SystemRoot = $originalSystemRoot }

    It 'enables the list with <Label>' -TestCases @(
        @{ Label = 'a comma-delimited string alone'; Arguments = @{ Suffixes = 'corp.example.com,example.com' } },
        @{ Label = 'an ordered array alone'; Arguments = @{ Suffixes = @('corp.example.com', 'example.com') } },
        @{ Label = 'explicit Enabled for compatibility'; Arguments = @{ SuffixSearchList = 'Enabled'; Suffixes = 'corp.example.com,example.com' } }
    ) {
        param($Label, $Arguments)
        & $path @Arguments
        $policyEntries = Read-PRegFile $policyPath
        $entries = @($policyEntries | Where-Object Name -eq SearchList)
        $entries.Count | Should -Be 1
        $entries[0].Type | Should -Be 1
        $entries[0].Key | Should -Be 'Software\Policies\Microsoft\Windows NT\DNSClient'
        [Text.Encoding]::Unicode.GetString($entries[0].Data).TrimEnd([char]0) |
            Should -BeExactly 'corp.example.com,example.com'
    }
    It 'preserves existing policy when both parameters are omitted' {
        & $path -Suffixes 'corp.example.com'
        $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($policyPath))
        $gptPath = Join-Path $sandbox 'System32/GroupPolicy/gpt.ini'
        $gptBefore = [IO.File]::ReadAllText($gptPath)
        & $path
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($policyPath)) | Should -BeExactly $before
        [IO.File]::ReadAllText($gptPath) | Should -BeExactly $gptBefore
    }
    It 'rejects <Label> without creating policy' -TestCases @(
        @{ Label = 'explicit Enabled without suffixes'; Arguments = @{ SuffixSearchList = 'Enabled' } },
        @{ Label = 'an empty array'; Arguments = @{ Suffixes = @() } },
        @{ Label = 'a blank suffix'; Arguments = @{ Suffixes = ' ' } },
        @{ Label = 'suffixes with Disabled'; Arguments = @{ SuffixSearchList = 'Disabled'; Suffixes = 'corp.example.com' } },
        @{ Label = 'suffixes with NotConfigured'; Arguments = @{ SuffixSearchList = 'NotConfigured'; Suffixes = 'corp.example.com' } }
    ) {
        param($Label, $Arguments)
        { & $path @Arguments } | Should -Throw
        Test-Path $policyPath | Should -BeFalse
        Test-Path (Join-Path $sandbox 'System32/GroupPolicy/gpt.ini') | Should -BeFalse
    }
}

Describe 'Point and Print machine policy' {
    BeforeAll {
        $path = Join-Path $artifactRoot 'Configure-PointAndPrintPolicy/Configure-PointAndPrintPolicy.ps1'
        Import-ArtifactFunctions $path
    }
    BeforeEach {
        Mock Set-PolicyRegistryValue {}
        Mock Remove-PolicyRegistryValue {}
        Mock Clear-PolicyRegistryKeyValues {}
    }
    It 'writes semicolon-separated approved servers and retains secure prompts' {
        Set-PointAndPrintServerPolicy -State Enabled -Servers @('print01.example.com', 'print02.example.com')
        Should -Invoke Set-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
            $Scope -eq 'Computer' -and $RegistryValue -eq 'ServerList' -and $RegistryType -eq 'String' -and
            $RegistryData -eq 'print01.example.com;print02.example.com'
        }
        foreach ($valueName in @('NoWarningNoElevationOnInstall', 'UpdatePromptSettings', 'InForest')) {
            Should -Invoke Set-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
                $RegistryValue -eq $valueName -and $RegistryData -eq '0' -and $RegistryType -eq 'DWORD'
            }
        }
        Should -Invoke Set-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryValue -eq 'TrustedServers' -and $RegistryData -eq '1' }
    }
    It 'writes package approved servers using server names as both value names and data' {
        Set-PackagePrintServerPolicy -State Enabled -Servers 'print01.example.com;print02.example.com'
        Should -Invoke Clear-PolicyRegistryKeyValues -Times 1 -Exactly -ParameterFilter { $RegistryKeyPath -like '*\ListofServers' }
        foreach ($server in @('print01.example.com', 'print02.example.com')) {
            Should -Invoke Set-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'Computer' -and $RegistryKeyPath -eq 'Software\Policies\Microsoft\Windows NT\Printers\PackagePointAndPrint\ListofServers' -and
                $RegistryValue -eq $server -and $RegistryData -eq $server -and $RegistryType -eq 'String'
            }
        }
    }
    It 'rejects unsafe or empty server lists: <Server>' -TestCases @(
        @{ Server = '' }, @{ Server = '*.example.com' }, @{ Server = '\\print01.example.com\queue' },
        @{ Server = 'print01.example.com:445' }, @{ Server = '192.0.2.1' }
    ) {
        param($Server)
        { Set-PackagePrintServerPolicy -State Enabled -Servers @($Server) } | Should -Throw
        Should -Invoke Set-PolicyRegistryValue -Times 0
        Should -Invoke Clear-PolicyRegistryKeyValues -Times 0
    }
    It 'distinguishes disabled from not configured for binary policies' {
        Set-PrintPolicyValue -Key Example -Name Example -State Disabled
        Should -Invoke Set-PolicyRegistryValue -Times 1 -Exactly -ParameterFilter { $RegistryData -eq '0' }
        Set-PrintPolicyValue -Key Example -Name Example -State NotConfigured
        Should -Invoke Remove-PolicyRegistryValue -Times 1 -Exactly
    }
}

Describe 'Policy package execution: <Name>' -ForEach @(
    @{ Name = 'Configure-DNSClientPolicy'; Arguments = @{ SuffixSearchList = 'Enabled'; Suffixes = 'corp.example.com,example.com' } },
    @{ Name = 'Configure-PointAndPrintPolicy'; Arguments = @{
        PointAndPrintRestrictions = 'Enabled'; ApprovedServers = 'print01.example.com;print02.example.com'
        PackageApprovedServers = 'Enabled'; PackageServers = 'print01.example.com;print02.example.com'
        RestrictDriverInstallationToAdministrators = 'Enabled'; PackagePointAndPrintOnly = 'Enabled'
        PrintDriverIsolation = 'Enabled'; ApplicationDriverIsolation = 'Enabled'
    } }
) {
    BeforeAll {
        $path = Join-Path $artifactRoot "$Name/$Name.ps1"
        Import-ArtifactFunctions $path
        $script:_PRegEnc = [Text.Encoding]::Unicode
        $originalSystemRoot = $env:SystemRoot
    }
    BeforeEach {
        $sandbox = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item "$sandbox/PolicyDefinitions" -ItemType Directory -Force
        Copy-Item "$originalSystemRoot/PolicyDefinitions/DnsClient.admx","$originalSystemRoot/PolicyDefinitions/Printing.admx" "$sandbox/PolicyDefinitions"
        $env:SystemRoot = $sandbox
        $policyPath = Join-Path $sandbox 'System32/GroupPolicy/Machine/Registry.pol'
    }
    AfterEach { $env:SystemRoot = $originalSystemRoot }

    It 'parses and contains only ASCII' {
        $parseErrors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        @(Get-Content $path | Where-Object { $_ -match '[^\x00-\x7E]' }).Count | Should -Be 0
    }
    It 'does not create policy when all settings are omitted' {
        & $path
        Test-Path $policyPath | Should -BeFalse
    }
    It 'stages machine policy and registers the Registry CSE without running gpupdate' {
        & $path @Arguments
        $entries = Read-PRegFile $policyPath
        $entries.Count | Should -BeGreaterThan 0
        Get-Content "$sandbox/System32/GroupPolicy/gpt.ini" -Raw | Should -Match 'gPCMachineExtensionNames=.*35378EAC'
        Test-Path "$sandbox/System32/GroupPolicy/User/Registry.pol" | Should -BeFalse
        $syntax = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        @($syntax.FindAll({ param($node)
            $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -match '(^|[\\/])gpupdate(?:\.exe)?$'
        }, $true)).Count | Should -Be 0
    }
    It 'replaces and removes policy without leaving stale entries or changing unrelated policy' {
        & $path @Arguments
        $entries = Read-PRegFile $policyPath
        Set-PRegEntry -Entries $entries -Key 'Software\Policies\Unrelated' -Name Preserve -Type 4 -Data ([BitConverter]::GetBytes([uint32]42))
        Write-PRegFile -Path $policyPath -Entries $entries
        if ($Name -eq 'Configure-DNSClientPolicy') {
            & $path -SuffixSearchList NotConfigured
            $entries = Read-PRegFile $policyPath
            @($entries | Where-Object Name -eq SearchList).Count | Should -Be 0
            & $path -SuffixSearchList Enabled -Suffixes 'new.example.com'
            $entries = Read-PRegFile $policyPath
            @($entries | Where-Object Name -eq '**Del.SearchList').Count | Should -Be 0
        }
        else {
            & $path -PackageApprovedServers Enabled -PackageServers 'newprint.example.com'
            $entries = Read-PRegFile $policyPath
            @($entries | Where-Object Name -eq 'print01.example.com').Count | Should -Be 0
            & $path -PointAndPrintRestrictions NotConfigured -PackageApprovedServers NotConfigured
            $entries = Read-PRegFile $policyPath
            @($entries | Where-Object Name -in @('Restricted', 'ServerList', 'newprint.example.com')).Count | Should -Be 0
        }
        $entries = Read-PRegFile $policyPath
        @($entries | Where-Object { $_.Key -eq 'Software\Policies\Unrelated' -and $_.Name -eq 'Preserve' }).Count | Should -Be 1
    }
    It 'fails rather than discarding malformed pre-existing policy' {
        $null = New-Item (Split-Path $policyPath) -ItemType Directory -Force
        [IO.File]::WriteAllText($policyPath, 'invalid existing policy')
        { & $path @Arguments } | Should -Throw
        [IO.File]::ReadAllText($policyPath) | Should -BeExactly 'invalid existing policy'
    }
}

BeforeDiscovery {
    $policyScripts = @(Get-ChildItem (Join-Path (Split-Path -Parent $PSScriptRoot) 'customer-examples/artifacts/Configure-*Policy/*.ps1') -File |
        ForEach-Object { @{ Name = $_.Directory.Name; Path = $_.FullName } })
}

Describe 'Policy artifact help: <Name>' -ForEach $policyScripts {
    BeforeAll {
        $parseErrors = $null
        $syntax = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$parseErrors)
        $commentHelp = $syntax.GetHelpContent()
        $publicParameters = @($syntax.ParamBlock.Parameters | Where-Object {
            $_.Attributes.Extent.Text -notmatch 'DontShow\s*=\s*\$true'
        })
    }
    It 'parses and uses ASCII-only PowerShell content' {
        $parseErrors | Should -BeNullOrEmpty
        @(Get-Content -LiteralPath $Path | Where-Object { $_ -match '[^\x00-\x7E]' }).Count | Should -Be 0
    }
    It 'provides an overview, operational notes, examples and official references' {
        $commentHelp.Synopsis | Should -Not -BeNullOrEmpty
        $commentHelp.Description | Should -Not -BeNullOrEmpty
        $commentHelp.Notes | Should -Not -BeNullOrEmpty
        @($commentHelp.Examples).Count | Should -BeGreaterThan 0
        ($commentHelp.Links -join ' ') | Should -Match 'https://(learn\.microsoft\.com|support\.microsoft\.com|chromeenterprise\.google|github\.com/(Azure|microsoft)/)'
    }
    It 'documents every public parameter in comment-based metadata' {
        foreach ($parameter in $publicParameters) {
            $parameterName = $parameter.Name.VariablePath.UserPath
            $commentHelp.Parameters[$parameterName.ToUpperInvariant()] | Should -Not -BeNullOrEmpty -Because "$Name exposes $parameterName"
        }
    }
    It 'keeps notes concise and links the packaged reference documentation' {
        @($commentHelp.Notes -split '\r?\n' | Where-Object { $_.Trim() }).Count | Should -BeLessOrEqual 12
        $commentHelp.Notes | Should -Match 'README\.md'
        $commentHelp.Links | Should -Contain 'README.md'
        Join-Path (Split-Path -Parent $Path) 'README.md' | Should -Exist
    }
    It 'exposes the parameter descriptions through Get-Help without executing the artifact' {
        $rendered = Get-Help -Name $Path -Full
        foreach ($parameter in $publicParameters) {
            $parameterName = $parameter.Name.VariablePath.UserPath
            $description = @($rendered.parameters.parameter | Where-Object name -eq $parameterName).description.Text -join ' '
            $description | Should -Not -BeNullOrEmpty -Because "$Name help must explain $parameterName"
        }
    }
}
