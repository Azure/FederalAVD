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
        @{ Parameter = 'MaxDisconnectionTime'; Setting = '3 Hours'; Name = 'MaxDisconnectionTime'; Data = 10800000 },
        @{ Parameter = 'EndSessionOnLimit'; Setting = 'Enabled'; Name = 'fResetBroken'; Data = 1 },
        @{ Parameter = 'DisconnectOnLockMsIdentity'; Setting = 'Disabled'; Name = 'fDisconnectOnLockMicrosoftIdentity'; Data = 0 },
        @{ Parameter = 'TimeZoneRedirection'; Setting = 'Enabled'; Name = 'fEnableTimeZoneRedirection'; Data = 1 },
        @{ Parameter = 'RemoteAppShell'; Setting = 'Enabled'; Name = 'UseShellAppRuntimeRemoteApp'; Data = 1 }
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

    It 'derives clipboard policy for <Scenario> from only the two directional parameters' -TestCases @(
        @{ Scenario = 'plain text both ways'; Server = 'Allow plain text'; Client = 'Allow plain text'; Base = 0; ExpectedServer = 1; ExpectedClient = 1 },
        @{ Scenario = 'plain text and images both ways'; Server = 'Allow plain text and images'; Client = 'Allow plain text and images'; Base = 0; ExpectedServer = 2; ExpectedClient = 2 },
        @{ Scenario = 'plain text images and RTF both ways'; Server = 'Allow plain text, images and Rich Text Format'; Client = 'Allow plain text, images and Rich Text Format'; Base = 0; ExpectedServer = 3; ExpectedClient = 3 },
        @{ Scenario = 'plain text images RTF and HTML both ways'; Server = 'Allow plain text, images, Rich Text Format and HTML'; Client = 'Allow plain text, images, Rich Text Format and HTML'; Base = 0; ExpectedServer = 4; ExpectedClient = 4 },
        @{ Scenario = 'block both ways'; Server = 'Disable clipboard transfers from server to client'; Client = 'Disable clipboard transfers from client to server'; Base = 1; ExpectedServer = 0; ExpectedClient = 0 },
        @{ Scenario = 'disable restrictions both ways'; Server = 'Disabled'; Client = 'Disabled'; Base = 0; ExpectedServer = $null; ExpectedClient = $null },
        @{ Scenario = 'block outbound and disable inbound restriction'; Server = 'Disable clipboard transfers from server to client'; Client = 'Disabled'; Base = 0; ExpectedServer = 0; ExpectedClient = $null },
        @{ Scenario = 'change only outbound'; Server = 'Allow plain text and images'; Client = $null; Base = 0; ExpectedServer = 2; ExpectedClient = 3 },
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
            $AllowDeveloperTools = $true
            $DefaultSearchProviderEnabled = $false
            $DefaultSearchProviderSearchURL = $null
            $ManagedSearchEngines = $null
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

    Context 'Outlook cache policy (<Mode>)' -ForEach @(
        @{ Mode = 'Registry.pol'; AdmxImported = $true }
        @{ Mode = 'registry fallback'; AdmxImported = $false }
    ) {
        BeforeAll {
            $officeBlock = Get-ArtifactPolicyBlock `
                'Configure-Office365Policy\Configure-Office365.ps1' '$EnableCachedMode ='
        }
        BeforeEach {
            $script:AdmxImported = $AdmxImported
            $CalendarSync = 'Not Configured'
            $CalendarSyncMonths = 'Not Configured'
            $CalendarSyncWindowSetting = $null
            $DisableUpdates = $false
            $cacheKey = if ($AdmxImported) {
                'Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode'
            } else {
                'HKLM:\DefaultUser\Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode'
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
            Assert-PolicyDword 'SyncWindowSetting' $Months $cacheKey -Scope User -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'SyncWindowSettingDays' $Days $cacheKey -Scope User -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'Enable' 1 $cacheKey -Scope User -Direct:(-not $AdmxImported)
        }

        It 'leaves email values untouched for Not Configured, including on reruns' {
            $EmailCacheTime = 'Not Configured'
            $SyncWindowSetting = 6
            $SyncWindowSettingDays = 7
            . $officeBlock
            @(@($script:PolicyWrites) + @($script:DirectWrites) |
                Where-Object RegistryValue -In @('SyncWindowSetting', 'SyncWindowSettingDays', 'Enable')).Count |
                Should -Be 0
        }

        It 'overwrites stale paired values when changing from days to months to All' {
            $effectiveValues = @{}
            foreach ($window in @('1 week', '1 month', 'All')) {
                $EmailCacheTime = $window
                $script:PolicyWrites.Clear()
                $script:DirectWrites.Clear()
                . $officeBlock
                $writes = if ($AdmxImported) { $script:PolicyWrites } else { $script:DirectWrites }
                foreach ($write in $writes) { $effectiveValues[$write.RegistryValue] = $write.RegistryData }
                $expectedMonths = if ($window -eq '1 month') { 1 } else { 0 }
                $expectedDays = if ($window -eq '1 week') { 7 } else { 0 }
                Assert-PolicyDword 'SyncWindowSetting' $expectedMonths $cacheKey -Scope User -Direct:(-not $AdmxImported)
                Assert-PolicyDword 'SyncWindowSettingDays' $expectedDays $cacheKey -Scope User -Direct:(-not $AdmxImported)
                $effectiveValues.SyncWindowSetting | Should -Be $expectedMonths
                $effectiveValues.SyncWindowSettingDays | Should -Be $expectedDays
            }
        }

        It 'preserves independent non-policy calendar settings and Office update controls' {
            $EmailCacheTime = 'Not Configured'
            $CalendarSync = 'Primary Calendar Only'
            $CalendarSyncMonths = '1'
            $DisableUpdates = $true
            . $officeBlock
            $calendarKey = 'HKLM:\DefaultUser\Software\Microsoft\Office\16.0\Outlook\Cached Mode'
            Assert-PolicyDword 'CalendarSyncWindowSetting' 1 $calendarKey -Direct
            Assert-PolicyDword 'CalendarSyncWindowSettingMonths' 1 $calendarKey -Direct
            $updateKey = if ($AdmxImported) {
                'SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate'
            } else {
                'HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate'
            }
            Assert-PolicyDword 'HideUpdateNotifications' 1 $updateKey -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'HideEnableDisableUpdates' 1 $updateKey -Direct:(-not $AdmxImported)
            Assert-PolicyDword 'EnableAutomaticUpdates' 0 $updateKey -Direct:(-not $AdmxImported)
        }
    }
}
