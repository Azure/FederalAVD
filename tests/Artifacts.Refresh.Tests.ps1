BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $refreshScript = Join-Path $repoRoot 'tools/Update-RepositoryArtifactSnapshots.ps1'

    function Assert-RefreshedPolicyInventory {
        param($Record, $Root, $Revision, $Approval, $SourceHash, $SourceLength)

        $Record.upstreamRevision | Should -Be $Revision
        $Record.publisher | Should -BeIn @('Microsoft Corporation', 'Google LLC')
        $Record.sourceSha256 | Should -Be $SourceHash
        $Record.sourceLength | Should -Be $SourceLength
        $Record.sourceUrl | Should -Match '^https://'
        $Record.acquiredOn | Should -Be ([DateTime]::UtcNow.ToString('yyyy-MM-dd'))
        $Record.redistributionApproval | Should -Be $Approval
        $Record.layout | Should -Be 'EnglishAdmxV1'
        $Record.repackaged | Should -BeTrue
        $destination = Join-Path $Root "customer-examples/artifacts/$($Record.path)"
        $files = @(Get-ChildItem -LiteralPath $destination -File -Recurse | ForEach-Object {
            [pscustomobject][ordered]@{
                path = [IO.Path]::GetRelativePath($destination, $_.FullName).Replace('\', '/')
                length = $_.Length
                sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
            }
        } | Sort-Object path -CaseSensitive)
        $json = ConvertTo-Json -InputObject $files -Depth 4 -Compress
        (ConvertTo-Json -InputObject @($Record.files) -Depth 4 -Compress) | Should -Be $json
        $Record.sha256 | Should -Be ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($json))))
        $Record.length | Should -Be ($files | Measure-Object length -Sum).Sum
        (ConvertTo-Json -InputObject @($Record.vendorNoticePaths) -Compress) |
            Should -Be (ConvertTo-Json -InputObject @($files.path | Where-Object { $_ -like 'Notices/*' }) -Compress)
        Test-Path -LiteralPath (Join-Path $Root "customer-examples/artifacts/$($Record.noticePath)") | Should -BeTrue
    }
}

Describe 'Repository artifact snapshot refresh' {
    BeforeEach {
        $fixture = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path (Join-Path $fixture 'deployments/shared/data') -ItemType Directory -Force
        $null = New-Item -Path (Join-Path $fixture 'deployments/shared/artifacts') -ItemType Directory -Force
        foreach ($name in @('prerequisite-packages.json', 'public.downloads.parameters.json')) {
            Copy-Item -LiteralPath (Join-Path $repoRoot "deployments/shared/data/$name") -Destination (Join-Path $fixture 'deployments/shared/data')
        }
        $prerequisiteInventoryPath = Join-Path $fixture 'deployments/shared/data/prerequisite-packages.json'
        $prerequisiteInventory = Get-Content $prerequisiteInventoryPath -Raw | ConvertFrom-Json
        foreach ($baseline in @(
            @{ Name = 'VisualStudioRedistributables'; Version = '14.44.35211.0' },
            @{ Name = 'RemoteDesktopWebRTCRedirectorService'; Version = '1.56.2603.20001' }
        )) {
            $entry = $prerequisiteInventory.packages | Where-Object name -EQ $baseline.Name
            $entry.version = $baseline.Version
            $entry.sha256 = '0' * 64
        }
        $prerequisiteInventory | ConvertTo-Json -Depth 10 | Set-Content $prerequisiteInventoryPath
        foreach ($folder in @('Configure-AVDSessionHostPolicy', 'Configure-EdgePolicy', 'Configure-ChromePolicy', 'Configure-Office365Policy')) {
            $null = New-Item -Path (Join-Path $fixture "customer-examples/artifacts/$folder") -ItemType Directory -Force
        }
        Copy-Item (Join-Path $repoRoot 'customer-examples/artifacts/policy-packages.json') -Destination (Join-Path $fixture 'customer-examples/artifacts')
        $policyInventoryPath = Join-Path $fixture 'customer-examples/artifacts/policy-packages.json'
        $policyInventory = Get-Content $policyInventoryPath -Raw | ConvertFrom-Json
        foreach ($baseline in @(
            @{ PathLike = 'Configure-EdgePolicy/*'; Revision = '158.0.0.0' },
            @{ PathLike = 'Configure-ChromePolicy/*'; Revision = '159.0.0.0' },
            @{ PathLike = 'Configure-Office365Policy/*'; Revision = '5486.1000' }
        )) {
            $entry = $policyInventory.packages | Where-Object path -Like $baseline.PathLike
            $entry.upstreamRevision = $baseline.Revision
            $entry | Add-Member -NotePropertyName sourceSha256 -NotePropertyValue ('0' * 64) -Force
        }
        $policyInventory | ConvertTo-Json -Depth 20 | Set-Content $policyInventoryPath
        $sourceBytes = [Text.Encoding]::ASCII.GetBytes("test payload$([Environment]::NewLine)")
        $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($sourceBytes))
        Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile -Value 'test payload' -Encoding ascii }
        Mock Get-AuthenticodeSignature {
            [pscustomobject]@{ Status = 'NotSigned'; SignerCertificate = $null }
        }
        Mock Start-Process {
            $arguments = [regex]::Match([string]$ArgumentList, '^"(?<source>[^"]+)" "(?<zip>[^"]+)"$')
            if (-not $arguments.Success) { throw 'Unexpected extraction arguments.' }
            $name = if ($arguments.Groups['source'].Value -like '*Edge*') { 'msedge' } else { 'terminalserver-avd' }
            $archive = [IO.Compression.ZipFile]::Open($arguments.Groups['zip'].Value, [IO.Compression.ZipArchiveMode]::Create)
            try {
                foreach ($entry in @(@{ Path = "$name.admx"; Xml = '<policyDefinitions />' },@{ Path = "en-us/$name.adml"; Xml = '<policyDefinitionResources />' })) {
                    $writer = [IO.StreamWriter]::new($archive.CreateEntry($entry.Path).Open())
                    try { $writer.Write($entry.Xml) } finally { $writer.Dispose() }
                }
            }
            finally { $archive.Dispose() }
            [pscustomobject]@{ ExitCode = 0 }
        }
    }

    It 'rejects unsigned payloads before changing the inventory or creating destination files' {
        $inventory = Join-Path $fixture 'deployments/shared/data/prerequisite-packages.json'
        $before = (Get-FileHash $inventory).Hash
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' } | Should -Throw '*not validly signed by Microsoft*'
        (Get-FileHash $inventory).Hash | Should -Be $before
        @(Get-ChildItem (Join-Path $fixture 'deployments/shared/artifacts')).Count | Should -Be 0
    }

    It 'rejects approval references containing line breaks' {
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference "first`nsecond" } | Should -Throw '*single line*'
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'rejects inventory paths outside the explicit binary allowlist' {
        $inventory = Join-Path $fixture 'deployments/shared/data/prerequisite-packages.json'
        $data = Get-Content $inventory -Raw | ConvertFrom-Json
        $data.packages[0].path = '../../outside.exe'
        $data | ConvertTo-Json -Depth 10 | Set-Content $inventory
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' } | Should -Throw '*Unexpected prerequisite destination*'
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'leaves identical approved installer bytes and inventory unchanged' {
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } } }
        $inventory = Join-Path $fixture 'deployments/shared/data/prerequisite-packages.json'
        $payload = Join-Path $TestDrive 'payload.txt'
        Set-Content $payload -Value 'test payload' -Encoding ascii
        $data = Get-Content $inventory -Raw | ConvertFrom-Json
        foreach ($record in $data.packages) { $record.sha256 = (Get-FileHash $payload).Hash }
        $data | ConvertTo-Json -Depth 10 | Set-Content $inventory
        $before = (Get-FileHash $inventory).Hash
        $result = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames VisualStudioRedistributables,RemoteDesktopWebRTCRedirectorService
        $result.ChangedPackages | Should -Be 0
        (Get-FileHash $inventory).Hash | Should -Be $before
    }

    It 'rejects a publisher other than Microsoft even with a valid signature' {
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Other Company' } } }
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' } | Should -Throw '*not validly signed by Microsoft*'
    }

    It 'updates <PackageName> installer bytes and inventory together' -TestCases @(
        @{ PackageName = 'VisualStudioRedistributables'; Version = '14.44.35212.0' },
        @{ PackageName = 'RemoteDesktopWebRTCRedirectorService'; Version = '1.56.2603.20002' }
    ) {
        param($PackageName, $Version)

        Mock Invoke-WebRequest {
            Set-Content -LiteralPath $OutFile -Value 'test payload' -Encoding ascii
            [pscustomobject]@{ BaseResponse = @{ RequestMessage = @{ RequestUri = [uri]'https://example.invalid/resolved-installer' } } }
        }
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } } }
        Mock Get-Item {
            $file = [IO.FileInfo]::new($LiteralPath)
            [pscustomobject]@{ Length = $file.Length; VersionInfo = @{ FileVersion = $Version } }
        } -ParameterFilter { $LiteralPath -like '*.exe' }
        Mock New-Object {
            $row = [pscustomobject]@{ Version = $Version }
            $row | Add-Member -MemberType ScriptMethod -Name StringData -Value { param($Index) $this.Version }
            $view = [pscustomobject]@{ Row = $row }
            $view | Add-Member -MemberType ScriptMethod -Name Execute -Value { }
            $view | Add-Member -MemberType ScriptMethod -Name Fetch -Value { $this.Row }
            $view | Add-Member -MemberType ScriptMethod -Name Close -Value { }
            $database = [pscustomobject]@{ View = $view }
            $database | Add-Member -MemberType ScriptMethod -Name OpenView -Value { param($Query) $this.View }
            $installer = [pscustomobject]@{ Database = $database }
            $installer | Add-Member -MemberType ScriptMethod -Name OpenDatabase -Value { param($Path, $Mode) $this.Database }
            $installer
        } -ParameterFilter { $ComObject -eq 'WindowsInstaller.Installer' }
        $result = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'review record 123' -PackageNames $PackageName
        $result.ChangedPackages | Should -Be 1
        $data = Get-Content (Join-Path $fixture 'deployments/shared/data/prerequisite-packages.json') -Raw | ConvertFrom-Json
        $record = $data.packages | Where-Object name -EQ $PackageName
        $record.version | Should -Be $Version
        $record.publisher | Should -Be 'Microsoft Corporation'
        $record.redistributionReview | Should -Be 'review record 123'
        $record.acquiredDate | Should -Be ([DateTime]::UtcNow.ToString('yyyy-MM-dd'))
        $record.sourceUrl | Should -Match '^https://'
        $record.resolvedSourceUrl | Should -Be 'https://example.invalid/resolved-installer'
        $record.lengthBytes | Should -Be $sourceBytes.Length
        $record.sha256 | Should -Be $sourceHash
        $record.signerSubject | Should -Be 'O=Microsoft Corporation'
        $record.signatureStatusAtAcquisition | Should -Be 'Valid'
        (Get-FileHash (Join-Path $fixture $record.path)).Hash | Should -Be $record.sha256
    }

    It 'does not replace the first package when a later download fails validation' {
        Mock Get-AuthenticodeSignature {
            [pscustomobject]@{ Status = if ($LiteralPath -like '*.msi') { 'NotSigned' } else { 'Valid' }; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } }
        }
        Mock Get-Item {
            $file = [IO.FileInfo]::new($LiteralPath)
            [pscustomobject]@{ Length = $file.Length; VersionInfo = @{ FileVersion = '14.44.35212.0' } }
        } -ParameterFilter { $LiteralPath -like '*.exe' }
        $destination = Join-Path $fixture 'deployments/shared/artifacts/vc_redist.x64.exe'
        Set-Content $destination -Value 'previous approved bytes'
        $before = (Get-FileHash $destination).Hash
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' } | Should -Throw '*not validly signed by Microsoft*'
        (Get-FileHash $destination).Hash | Should -Be $before
    }

    It 'rejects packages exceeding the Git budget before accepting a signature' {
        Mock Get-Item { [pscustomobject]@{ Length = 25MB + 1 } } -ParameterFilter { $LiteralPath -like '*.exe' }
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' } | Should -Throw '*Git snapshot budget*'
        Should -Invoke Get-AuthenticodeSignature -Times 0
    }

    It 'refreshes the stable Edge policy package using the vendor payload hash' {
        $global:Issue169EdgeSourceUrl = 'https://example.invalid/MicrosoftEdgePolicyTemplates.cab'
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } } }
        Mock Invoke-RestMethod {
            $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes("test payload$([Environment]::NewLine)")))
            @(
                @{ Product = 'Stable'; Releases = @(@{ Platform = 'Windows'; Architecture = 'x64'; ProductVersion = '159.0.4402.56' }) },
                @{ Product = 'Policy'; Releases = @(@{ Platform = 'Any'; Architecture = 'any'; ProductVersion = '159.0.4402.56'; Artifacts = @(@{ ArtifactName = 'cab'; HashAlgorithm = 'SHA256'; Hash = $hash; Location = $global:Issue169EdgeSourceUrl }) }) }
            )
        }
        $result = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Edge
        $result.ChangedPackages | Should -Be 1
        $data = Get-Content (Join-Path $fixture 'customer-examples/artifacts/policy-packages.json') -Raw | ConvertFrom-Json
        $record = $data.packages | Where-Object path -Like 'Configure-EdgePolicy/*'
        Assert-RefreshedPolicyInventory -Record $record -Root $fixture -Revision '159.0.4402.56' -Approval 'test approval' -SourceHash $sourceHash -SourceLength $sourceBytes.Length
        $native = Join-Path $fixture 'deployments/shared/artifacts/MicrosoftEdgePolicyTemplates.cab'
        (Get-FileHash $native).Hash | Should -Be $sourceHash
        $manifestPath = Join-Path $fixture 'deployments/shared/data/public.downloads.parameters.json'
        (Get-Content $manifestPath -Raw | ConvertFrom-Json).EdgePolicyTemplates.DownloadUrl | Should -Be 'https://example.invalid/MicrosoftEdgePolicyTemplates.cab'
        Set-Content $native 'stale'
        $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
        $manifest.EdgePolicyTemplates.DownloadUrl = 'https://example.invalid/stale.cab'
        $manifest | ConvertTo-Json -Depth 20 | Set-Content $manifestPath
        $repair = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Edge
        $repair.ChangedPackages | Should -Be 1
        (Get-FileHash $native).Hash | Should -Be $sourceHash
        (Get-Content $manifestPath -Raw | ConvertFrom-Json).EdgePolicyTemplates.DownloadUrl | Should -Be 'https://example.invalid/MicrosoftEdgePolicyTemplates.cab'
        $global:Issue169EdgeSourceUrl = 'https://example.invalid/new/MicrosoftEdgePolicyTemplates.cab'
        $relocated = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Edge
        $relocated.ChangedPackages | Should -Be 1
        $record = (Get-Content $policyInventoryPath -Raw | ConvertFrom-Json).packages | Where-Object path -Like 'Configure-EdgePolicy/*'
        $record.sourceUrl | Should -Be $global:Issue169EdgeSourceUrl
        (Get-Content $manifestPath -Raw | ConvertFrom-Json).EdgePolicyTemplates.DownloadUrl | Should -Be $global:Issue169EdgeSourceUrl
        (Get-Content (Join-Path $fixture "customer-examples/artifacts/$($record.noticePath)") -Raw) | Should -Match ([regex]::Escape($global:Issue169EdgeSourceUrl))
        Remove-Variable -Name Issue169EdgeSourceUrl -Scope Global
    }

    It 'rejects Edge policy metadata with <Problem> before downloading' -TestCases @(
        @{ Problem = 'the wrong artifact type'; ArtifactName = 'Policy'; HashAlgorithm = 'SHA256'; Hash = ('A' * 64); Copies = 1 },
        @{ Problem = 'a missing hash'; ArtifactName = 'cab'; HashAlgorithm = 'SHA256'; Hash = ''; Copies = 1 },
        @{ Problem = 'a malformed hash'; ArtifactName = 'cab'; HashAlgorithm = 'SHA256'; Hash = 'invalid'; Copies = 1 },
        @{ Problem = 'the wrong hash algorithm'; ArtifactName = 'cab'; HashAlgorithm = 'SHA1'; Hash = ('A' * 64); Copies = 1 },
        @{ Problem = 'duplicate CAB artifacts'; ArtifactName = 'cab'; HashAlgorithm = 'SHA256'; Hash = ('A' * 64); Copies = 2 }
    ) {
        param($Problem, $ArtifactName, $HashAlgorithm, $Hash, $Copies)
        Mock Invoke-RestMethod {
            @(
                @{ Product = 'Stable'; Releases = @(@{ Platform = 'Windows'; Architecture = 'x64'; ProductVersion = '159.0.4402.56' }) },
                @{ Product = 'Policy'; Releases = @(@{ ProductVersion = '159.0.4402.56'; Artifacts = @(1..$Copies | ForEach-Object {
                    @{ ArtifactName = $ArtifactName; HashAlgorithm = $HashAlgorithm; Hash = $Hash; Location = 'https://example.invalid/MicrosoftEdgePolicyTemplates.cab' }
                }) }) }
            )
        }
        $inventory = Join-Path $fixture 'customer-examples/artifacts/policy-packages.json'
        $before = (Get-FileHash $inventory).Hash
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Edge } | Should -Throw '*Missing unique Edge policy CAB artifact and valid SHA256 metadata*'
        Should -Invoke Invoke-WebRequest -Times 0
        (Get-FileHash $inventory).Hash | Should -Be $before
    }

    It 'rejects an Edge CAB whose bytes do not match the vendor hash' {
        Mock Invoke-RestMethod {
            @(
                @{ Product = 'Stable'; Releases = @(@{ Platform = 'Windows'; Architecture = 'x64'; ProductVersion = '159.0.4402.56' }) },
                @{ Product = 'Policy'; Releases = @(@{ ProductVersion = '159.0.4402.56'; Artifacts = @(@{ ArtifactName = 'cab'; HashAlgorithm = 'SHA256'; Hash = ('A' * 64); Location = 'https://example.invalid/MicrosoftEdgePolicyTemplates.cab' }) }) }
            )
        }
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Edge } | Should -Throw '*SHA256 does not match the vendor metadata*'
        Should -Invoke Get-AuthenticodeSignature -Times 0
    }

    It 'handles Chrome <Scenario> through the shared refresh entry point' -TestCases @(
        @{ Scenario = 'refresh and unchanged inventory'; Problem = ''; Expected = '' },
        @{ Scenario = 'version downgrade'; Problem = 'Downgrade'; Expected = '*version downgrade*' },
        @{ Scenario = 'missing VERSION'; Problem = 'MissingVersion'; Expected = '*Missing or invalid upstream VERSION*' },
        @{ Scenario = 'invalid VERSION'; Problem = 'InvalidVersion'; Expected = '*Invalid upstream VERSION component*' },
        @{ Scenario = 'missing English resources'; Problem = 'MissingEnglish'; Expected = '*Missing matching English ADML*' },
        @{ Scenario = 'missing parent template'; Problem = 'MissingDependency'; Expected = '*Required template dependency is missing*' },
        @{ Scenario = 'selected file size budget'; Problem = 'Budget'; Expected = '*package limit*' },
        @{ Scenario = 'unexpected notice destination'; Problem = 'NoticePath'; Expected = '*Unexpected notice path*' },
        @{ Scenario = 'unsafe archive path'; Problem = 'UnsafePath'; Expected = '*Unsafe upstream archive path*' },
        @{ Scenario = 'later package acquisition failure'; Problem = 'LaterOffice'; Expected = '*Office acquisition failed*' }
    ) {
        param($Scenario, $Problem, $Expected)
        Mock Invoke-WebRequest {
            if ($Problem -eq 'LaterOffice' -and $Uri -ne 'https://dl.google.com/dl/edgedl/chrome/policy/policy_templates.zip') {
                throw 'Office acquisition failed'
            }
            $archive = [IO.Compression.ZipFile]::Open($OutFile, [IO.Compression.ZipArchiveMode]::Create)
            try {
                $entries = [ordered]@{
                    'VERSION' = "MAJOR=160`nMINOR=0`nBUILD=1`nPATCH=0"
                    'windows/admx/chrome.admx' = '<policyDefinitions />'
                    'windows/admx/google.admx' = '<policyDefinitions />'
                    'windows/admx/en-us/chrome.adml' = '<policyDefinitionResources />'
                    'windows/admx/en-us/google.adml' = '<policyDefinitionResources />'
                    'windows/admx/fr-fr/chrome.adml' = 'Excluded French fixture'
                    'NOTICE.txt' = 'Google vendor notice fixture'
                }
                switch ($Problem) {
                    'Downgrade' { $entries['VERSION'] = "MAJOR=158`nMINOR=0`nBUILD=1`nPATCH=0" }
                    'MissingVersion' { $entries.Remove('VERSION') }
                    'InvalidVersion' { $entries['VERSION'] = 'MAJOR=invalid' }
                    'MissingEnglish' { $entries.Remove('windows/admx/en-us/chrome.adml') }
                    'MissingDependency' { $entries.Remove('windows/admx/google.admx') }
                    'UnsafePath' { $entries['windows/admx/../bad.admx'] = '<policyDefinitions />' }
                }
                foreach ($entry in $entries.GetEnumerator()) {
                    $zipEntry = $archive.CreateEntry($entry.Key)
                    $zipEntry.LastWriteTime = [DateTimeOffset]'2026-01-01T00:00:00Z'
                    $writer = [IO.StreamWriter]::new($zipEntry.Open())
                    try { $writer.Write($entry.Value) } finally { $writer.Dispose() }
                }
            }
            finally { $archive.Dispose() }
            Copy-Item -LiteralPath $OutFile -Destination (Join-Path $fixture 'chrome-source.zip')
        }
        $inventoryPath = Join-Path $fixture 'customer-examples/artifacts/policy-packages.json'
        if ($Problem -in @('Budget', 'NoticePath')) {
            $inventory = Get-Content $inventoryPath -Raw | ConvertFrom-Json
            if ($Problem -eq 'Budget') { $inventory.maximumArchiveBytes = 1 }
            else { ($inventory.packages | Where-Object path -EQ 'Configure-ChromePolicy/AdminTemplates').noticePath = '../../outside.txt' }
            $inventory | ConvertTo-Json -Depth 20 | Set-Content $inventoryPath
        }
        $destination = Join-Path $fixture 'customer-examples/artifacts/Configure-ChromePolicy/AdminTemplates'
        $null = New-Item -Path $destination -ItemType Directory
        Set-Content (Join-Path $destination 'previous.txt') 'Previously approved snapshot'
        $before = (Get-FileHash $inventoryPath).Hash
        if ($Expected) {
            $selectedPackages = if ($Problem -eq 'LaterOffice') { @('Chrome', 'Office') } else { @('Chrome') }
            { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'Chrome review record' -PackageNames $selectedPackages } | Should -Throw $Expected
            (Get-FileHash $inventoryPath).Hash | Should -Be $before
            (Get-Content (Join-Path $destination 'previous.txt') -Raw).Trim() | Should -Be 'Previously approved snapshot'
            @(Get-ChildItem $destination).Count | Should -Be 1
            Test-Path (Join-Path $fixture 'customer-examples/artifacts/Configure-ChromePolicy/ChromePolicyTemplates.NOTICE.txt') | Should -BeFalse
            return
        }
        $result = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'Chrome review record' -PackageNames Chrome
        $result.ChangedPackages | Should -Be 1
        $inventory = Get-Content $inventoryPath -Raw | ConvertFrom-Json
        $record = $inventory.packages | Where-Object path -EQ 'Configure-ChromePolicy/AdminTemplates'
        $source = Get-Item (Join-Path $fixture 'chrome-source.zip')
        Assert-RefreshedPolicyInventory -Record $record -Root $fixture -Revision '160.0.1.0' -Approval 'Chrome review record' -SourceHash (Get-FileHash $source.FullName).Hash -SourceLength $source.Length
        $record.sourceUrl | Should -Be 'https://dl.google.com/dl/edgedl/chrome/policy/policy_templates.zip'
        $record.files.Count | Should -Be 5
        Test-Path (Join-Path $fixture "customer-examples/artifacts/$($record.path)/fr-fr") | Should -BeFalse
        $notice = Get-Content (Join-Path $fixture "customer-examples/artifacts/$($record.noticePath)") -Raw
        $notice | Should -Match 'Google Chrome'
        $notice | Should -Match 'Chrome review record'
        $before = (Get-FileHash $inventoryPath).Hash
        $unchanged = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'Chrome review record' -PackageNames Chrome
        $unchanged.ChangedPackages | Should -Be 0
        (Get-FileHash $inventoryPath).Hash | Should -Be $before
        Should -Invoke Get-AuthenticodeSignature -Times 0
        Should -Invoke Start-Process -Times 0
    }

    It 'pins the AVD CAB and license to the same resolved upstream commit' {
        Mock Invoke-RestMethod { @(@{ sha = 'a' * 40 }) }
        Mock Invoke-WebRequest {
            if ($OutFile -like '*.LICENSE.txt') { Set-Content $OutFile -Value 'MIT License' }
            else { Set-Content $OutFile -Value 'test payload' -Encoding ascii }
        }
        $result = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames AVD
        $result.ChangedPackages | Should -Be 1
        $data = Get-Content (Join-Path $fixture 'customer-examples/artifacts/policy-packages.json') -Raw | ConvertFrom-Json
        $record = $data.packages | Where-Object path -Like 'Configure-AVDSessionHostPolicy/*'
        Assert-RefreshedPolicyInventory -Record $record -Root $fixture -Revision ('a' * 40) -Approval 'test approval' -SourceHash $sourceHash -SourceLength $sourceBytes.Length
        $record.sourceUrl | Should -Match ('/' + ('a' * 40) + '/')
        $record.licenseUrl | Should -Match ('/' + ('a' * 40) + '/')
        Should -Invoke Get-AuthenticodeSignature -Times 0
    }

    It 'stages only Office ADMX, English ADML and supplied notices with the <Separator> filename separator' -TestCases @(
        @{ Separator = '_' }, @{ Separator = '-' }
    ) {
        param($Separator)
        Mock Invoke-WebRequest {
            if (-not $OutFile) {
                $name = "admintemplates_x64_5487${Separator}1000_en-us.exe"
                $metadata = @{ dlcDetailsView = @{ downloadFile = @(
                    @{ name = 'admintemplates_x86_5487_1000_en-us.exe'; url = 'https://download.microsoft.com/test/admintemplates_x86_5487_1000_en-us.exe'; version = '5487.1000' },
                    @{ name = $name; url = "https://download.microsoft.com/test/$name"; version = '5487.1000' }
                ) } } | ConvertTo-Json -Depth 8 -Compress
                return [pscustomobject]@{ Content = "<script>window.__DLCDetails__=$metadata</script>" }
            }
            Set-Content $OutFile -Value 'test payload' -Encoding ascii
        }
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } } }
        Mock Start-Process {
            $ArgumentList | Should -Match '^/extract:"(?<destination>[^"]+)" /quiet$'
            $destination = [regex]::Match($ArgumentList, '^/extract:"(?<destination>[^"]+)" /quiet$').Groups['destination'].Value
            $null = New-Item -Path (Join-Path $destination 'admx/en-us'),(Join-Path $destination 'admx/fr-fr'),(Join-Path $destination 'admin') -ItemType Directory -Force
            foreach ($name in @('office16', 'outlk16')) {
                Set-Content (Join-Path $destination "admx/$name.admx") '<policyDefinitions />'
                Set-Content (Join-Path $destination "admx/en-us/$name.adml") '<policyDefinitionResources />'
            }
            Set-Content (Join-Path $destination 'admin/setup.opax') 'Microsoft OCT fixture'
            Set-Content (Join-Path $destination 'admx/fr-fr/office16.adml') 'Excluded French fixture'
            Set-Content (Join-Path $destination 'admin/setup.dll') 'Excluded DLL fixture'
            Set-Content (Join-Path $destination 'settings.xlsx') 'Excluded spreadsheet fixture'
            Set-Content (Join-Path $destination 'vendor-notice.txt') 'Vendor notice fixture'
            [pscustomobject]@{ ExitCode = 0 }
        }
        $destination = Join-Path $fixture 'customer-examples/artifacts/Configure-Office365Policy/AdminTemplates'
        $null = New-Item -Path $destination -ItemType Directory
        Set-Content (Join-Path $destination 'obsolete.admx') 'Old file'
        $result = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office
        $result.ChangedPackages | Should -Be 1
        Test-Path (Join-Path $destination 'obsolete.admx') | Should -BeFalse
        Test-Path (Join-Path $destination 'admin') | Should -BeFalse
        Test-Path (Join-Path $destination 'admx/fr-fr') | Should -BeFalse
        Test-Path (Join-Path $destination 'settings.xlsx') | Should -BeFalse
        (Get-Content (Join-Path $destination 'Notices/vendor-notice.txt') -Raw) | Should -Match 'Vendor notice fixture'
        $inventory = Get-Content (Join-Path $fixture 'customer-examples/artifacts/policy-packages.json') -Raw | ConvertFrom-Json
        $office = $inventory.packages | Where-Object path -EQ 'Configure-Office365Policy/AdminTemplates'
        Assert-RefreshedPolicyInventory -Record $office -Root $fixture -Revision '5487.1000' -Approval 'test approval' -SourceHash $sourceHash -SourceLength $sourceBytes.Length
        (Get-FileHash (Join-Path $fixture 'deployments/shared/artifacts/MicrosoftOfficeAdminTemplates_x64.exe')).Hash | Should -Be $sourceHash
        $manifest = Get-Content (Join-Path $fixture 'deployments/shared/data/public.downloads.parameters.json') -Raw | ConvertFrom-Json
        $manifest.OfficePolicyTemplates.DownloadUrl | Should -Be "https://download.microsoft.com/test/admintemplates_x64_5487${Separator}1000_en-us.exe"
        $office.files.Count | Should -Be 5
        (Get-Content (Join-Path $fixture 'customer-examples/artifacts/Configure-Office365Policy/AdminTemplates.NOTICE.txt') -Raw) | Should -Match 'does not grant additional license rights'
        $unchanged = & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office
        $unchanged.ChangedPackages | Should -Be 0
        Should -Invoke Start-Process -Exactly -Times 1 -ParameterFilter { $FilePath -like '*AdminTemplates_x64.exe' -and $Wait -and $PassThru }
        Should -Invoke Invoke-WebRequest -Exactly -Times 2 -ParameterFilter { $Uri -eq 'https://www.microsoft.com/en-us/download/details.aspx?id=49030' }
    }

    It 'rejects untrusted Office payloads before self-extraction' {
        Mock Invoke-WebRequest {
            if (-not $OutFile) {
                return [pscustomobject]@{ Content = '<script>window.__DLCDetails__={"dlcDetailsView":{"downloadFile":[{"name":"admintemplates_x64_5487_1000_en-us.exe","url":"https://download.microsoft.com/test/admintemplates_x64_5487_1000_en-us.exe","version":"5487.1000"}]}}</script>' }
            }
            Set-Content $OutFile -Value 'test payload' -Encoding ascii
        }
        Mock Start-Process { throw 'Untrusted packages must never execute.' }
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office } | Should -Throw '*not validly signed by Microsoft*'
        Should -Invoke Start-Process -Times 0
    }

    It 'preserves the Office inventory when Microsoft self-extraction fails' {
        Mock Invoke-WebRequest {
            if (-not $OutFile) {
                return [pscustomobject]@{ Content = '<script>window.__DLCDetails__={"dlcDetailsView":{"downloadFile":[{"name":"admintemplates_x64_5487_1000_en-us.exe","url":"https://download.microsoft.com/test/admintemplates_x64_5487_1000_en-us.exe","version":"5487.1000"}]}}</script>' }
            }
            Set-Content $OutFile -Value 'test payload' -Encoding ascii
        }
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } } }
        Mock Start-Process { [pscustomobject]@{ ExitCode = 5 } }
        $inventory = Join-Path $fixture 'customer-examples/artifacts/policy-packages.json'
        $before = (Get-FileHash $inventory).Hash
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office } | Should -Throw '*self-extraction failed with exit code 5*'
        (Get-FileHash $inventory).Hash | Should -Be $before
        @(Get-ChildItem (Join-Path $fixture 'customer-examples/artifacts/Configure-Office365Policy')).Count | Should -Be 0
    }

    It 'fails visibly instead of reusing a stale Office URL when its current link cannot be resolved' {
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = '<html>No download metadata</html>' } }
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office } | Should -Throw '*Cannot resolve Office download metadata*'
        Should -Invoke Get-AuthenticodeSignature -Times 0
    }

    It 'rejects malformed Office metadata without evaluating page JavaScript' {
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = '<script>window.__DLCDetails__={invalid}</script>' } }
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office } | Should -Throw '*Cannot parse Office download metadata*'
        Should -Invoke Get-AuthenticodeSignature -Times 0
    }

    It 'rejects Office download metadata with <Problem>' -TestCases @(
        @{ Problem = 'an untrusted host'; HostName = 'example.invalid'; MetadataVersion = '5487.1000'; Copies = 1; Expected = '*Cannot resolve one current Office*' },
        @{ Problem = 'duplicate x64 installers'; HostName = 'download.microsoft.com'; MetadataVersion = '5487.1000'; Copies = 2; Expected = '*Cannot resolve one current Office*' },
        @{ Problem = 'a mismatched version'; HostName = 'download.microsoft.com'; MetadataVersion = '5488.1000'; Copies = 1; Expected = '*version does not match*' }
    ) {
        param($Problem, $HostName, $MetadataVersion, $Copies, $Expected)
        Mock Invoke-WebRequest {
            $metadata = @{ dlcDetailsView = @{ downloadFile = @(1..$Copies | ForEach-Object {
                @{ name = 'admintemplates_x64_5487_1000_en-us.exe'; url = "https://$HostName/test/admintemplates_x64_5487_1000_en-us.exe"; version = $MetadataVersion }
            }) } } | ConvertTo-Json -Depth 8 -Compress
            [pscustomobject]@{ Content = "<script>window.__DLCDetails__=$metadata;</script>" }
        }
        $inventory = Join-Path $fixture 'customer-examples/artifacts/policy-packages.json'
        $before = (Get-FileHash $inventory).Hash
        { & $refreshScript -RepositoryRoot $fixture -ApprovalReference 'test approval' -PackageNames Office } | Should -Throw $Expected
        Should -Invoke Invoke-WebRequest -Times 0 -ParameterFilter { -not [string]::IsNullOrWhiteSpace($OutFile) }
        (Get-FileHash $inventory).Hash | Should -Be $before
    }
}

Describe 'Scheduled artifact release workflow contracts' {
    It 'rebuilds and includes the Image Build ARM template when public policy URLs refresh' {
        $workflow = Get-Content (Join-Path $repoRoot '.github/workflows/refresh-bundled-artifacts.yml') -Raw
        $workflow | Should -Match 'tools/bicep-version.txt'
        $workflow | Should -Match 'az bicep build --file deployments/imageBuild/imageBuild.bicep --outfile deployments/imageBuild/imageBuild.json'
        $workflow | Should -Match '(?m)^\s+git add -- .*deployments/imageBuild/imageBuild.json'
        $workflow | Should -Match 'Image Build, Image Validation and Session Host Replacer Template Spec size budgets'
    }

    It 'skips publication only for unchanged payloads in the same month without a forced candidate' -TestCases @(
        @{ SameMonth = $true; Fingerprint = 'same'; Force = 'false'; ExpectedSkip = $true },
        @{ SameMonth = $false; Fingerprint = 'same'; Force = 'false'; ExpectedSkip = $false },
        @{ SameMonth = $true; Fingerprint = 'changed'; Force = 'false'; ExpectedSkip = $false },
        @{ SameMonth = $true; Fingerprint = 'same'; Force = 'true'; ExpectedSkip = $false }
    ) {
        param($SameMonth, $Fingerprint, $Force, $ExpectedSkip)
        $workflow = Get-Content (Join-Path $repoRoot '.github/workflows/refresh-offline-artifacts.yml') -Raw
        $condition = [regex]::Match($workflow, 'if \((\$env:FORCE_CANDIDATE[^\r\n]+)\) \{')
        $condition.Success | Should -BeTrue
        $state = @{ Fingerprint = $Fingerprint }
        $previousState = @{ Fingerprint = 'same' }
        $savedForce = $env:FORCE_CANDIDATE
        try {
            $env:FORCE_CANDIDATE = $Force
            (& ([scriptblock]::Create($condition.Groups[1].Value))) | Should -Be $ExpectedSkip
        }
        finally { $env:FORCE_CANDIDATE = $savedForce }
    }

    It 'keeps draft preparation separate from protected public publication' {
        $workflow = Get-Content (Join-Path $repoRoot '.github/workflows/refresh-offline-artifacts.yml') -Raw
        $workflow | Should -Match "cron: '41 7 \* \* 3'"
        $workflow | Should -Match 'ARTIFACT_REDISTRIBUTION_APPROVAL'
        $workflow | Should -Match 'gh release create .*--draft --latest=false'
        $workflow | Should -Match 'environment: airgap-artifact-publication'
        $workflow | Should -Match 'gh release edit .*--draft=false --latest=false'
        $workflow | Should -Match 'sameMonth'
        $workflow | Should -Not -Match '--clobber|pull_request_target'
    }

    It 'has parseable PowerShell and no expression interpolation in executable workflow bodies' {
        foreach ($name in @('refresh-bundled-artifacts.yml', 'refresh-offline-artifacts.yml', 'monitor-artifact-freshness.yml')) {
            $workflow = Get-Content (Join-Path $repoRoot ".github/workflows/$name") -Raw
            $blocks = [regex]::Matches($workflow, '(?m)^        run: \|\r?\n((?:          .*(?:\r?\n|$))+)')
            $blocks.Count | Should -BeGreaterThan 0
            foreach ($block in $blocks) {
                $text = $block.Groups[1].Value -replace '(?m)^          ', ''
                $text | Should -Not -Match '\$\{\{'
                $parseErrors = $null
                $null = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$parseErrors)
                $parseErrors | Should -BeNullOrEmpty
            }
        }
    }
}

Describe 'Artifact automation freshness decisions' {
    BeforeAll {
        $previousGhFunction = Get-Item Function:global:gh -ErrorAction SilentlyContinue
        function global:gh { param([Parameter(ValueFromRemainingArguments)]$Arguments) throw 'GitHub CLI must be mocked in this suite.' }
        $monitorScript = Join-Path $repoRoot 'tools/Test-ArtifactAutomationFreshness.ps1'
    }

    AfterAll {
        Remove-Item Function:global:gh -ErrorAction SilentlyContinue
        if ($previousGhFunction) { Set-Item Function:global:gh -Value $previousGhFunction.ScriptBlock }
        Remove-Variable federalAvdMonitorTest -Scope Global -ErrorAction SilentlyContinue
    }

    BeforeEach {
        $global:federalAvdMonitorTest = @{
            State = 'active'
            Runs = @([pscustomobject]@{ created_at = '2026-12-14T06:00:00Z'; updated_at = '2026-12-14T07:00:00Z'; status = 'completed'; conclusion = 'success' })
            PullRequests = @()
            Releases = @([pscustomobject]@{ draft = $false; tag_name = 'offline-test'; published_at = '2026-12-01T07:00:00Z' })
        }
        Mock gh {
            $global:LASTEXITCODE = 0
            $path = $Arguments[-1]
            if ($path -like '*/runs?*') { return (@{ workflow_runs = $global:federalAvdMonitorTest.Runs } | ConvertTo-Json -Depth 10) }
            if ($path -like '*/actions/workflows/*') { return (@{ state = $global:federalAvdMonitorTest.State } | ConvertTo-Json) }
            if ($path -like '*/pulls?*') { return (ConvertTo-Json -InputObject @($global:federalAvdMonitorTest.PullRequests) -Depth 10) }
            if ($path -like '*/releases?*') { return (ConvertTo-Json -InputObject @($global:federalAvdMonitorTest.Releases) -Depth 10) }
            throw "Unexpected API path: $path"
        }
    }

    It 'accepts recent successful checks without using package acquisition dates' {
        $result = & $monitorScript -Repository owner/repo -DefaultBranch main -Now '2026-12-15T00:00:00Z'
        $result.Healthy | Should -BeTrue
        $result.Problems.Count | Should -Be 0
    }

    It 'reports disabled schedules and missing successful runs' {
        $global:federalAvdMonitorTest.State = 'disabled_inactivity'
        $global:federalAvdMonitorTest.Runs = @()
        $result = & $monitorScript -Repository owner/repo -DefaultBranch main -Now '2026-12-15T00:00:00Z'
        $result.Healthy | Should -BeFalse
        ($result.Problems -join "`n") | Should -Match 'not active.*disabled_inactivity'
        ($result.Problems -join "`n") | Should -Match 'No successful default-branch check'
    }

    It 'reports failure immediately even when an earlier successful check is recent' {
        $global:federalAvdMonitorTest.Runs = @([pscustomobject]@{ created_at = '2026-12-15T01:00:00Z'; updated_at = '2026-12-15T02:00:00Z'; status = 'completed'; conclusion = 'failure'; html_url = 'https://example.invalid/run' }) + $global:federalAvdMonitorTest.Runs
        $result = & $monitorScript -Repository owner/repo -DefaultBranch main -Now '2026-12-15T03:00:00Z'
        ($result.Problems -join "`n") | Should -Match 'Latest check did not succeed'
        ($result.Problems -join "`n") | Should -Not -Match 'No successful default-branch check'
    }

    It 'does not treat delayed publication approval as a new upstream acquisition check' {
        $global:federalAvdMonitorTest.Runs = @([pscustomobject]@{
            created_at = '2026-11-01T00:00:00Z'; run_started_at = '2026-11-01T00:00:00Z'
            updated_at = '2026-12-14T00:00:00Z'; status = 'completed'; conclusion = 'success'
        })
        $result = & $monitorScript -Repository owner/repo -DefaultBranch main -Now '2026-12-15T00:00:00Z'
        ($result.Problems -join "`n") | Should -Match 'No successful default-branch check'
    }

    It 'reports overdue reviews and missing published offline snapshots' {
        $global:federalAvdMonitorTest.PullRequests = @([pscustomobject]@{ created_at = '2026-11-01T00:00:00Z'; head = @{ ref = 'automation/artifact-snapshots-test' }; html_url = 'https://example.invalid/pr' })
        $global:federalAvdMonitorTest.Releases = @([pscustomobject]@{ draft = $true; tag_name = 'offline-pending'; created_at = '2026-11-01T00:00:00Z'; html_url = 'https://example.invalid/draft' })
        $result = & $monitorScript -Repository owner/repo -DefaultBranch main -Now '2026-12-15T00:00:00Z'
        ($result.Problems -join "`n") | Should -Match 'PR awaits review'
        ($result.Problems -join "`n") | Should -Match 'No published offline snapshot'
        ($result.Problems -join "`n") | Should -Match 'candidate awaits publication'
    }
}