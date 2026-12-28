BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $scriptPath = Join-Path $repoRoot 'deployments\Update-ImageArtifacts.ps1'
    $source = Get-Content -LiteralPath $scriptPath -Raw
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors.Count) { throw ($parseErrors.Message -join '; ') }
    $registration = $ast.Find({
        param($node)
        $node -is [Management.Automation.Language.IfStatementAst] -and
            $node.Clauses[0].Item1.Extent.Text.StartsWith('$RequiresWinget -and $RunningOnWindows')
    }, $true)
    $cleanup = $ast.Find({
        param($node)
        $node -is [Management.Automation.Language.IfStatementAst] -and
            $node.Clauses[0].Item1.Extent.Text -eq '$RunningOnWindows -and $RequiresWinget'
    }, $true)
    if (-not $registration -or -not $cleanup) {
        throw 'Windows-only WinGet setup blocks were not found.'
    }
    $registrationBlock = [scriptblock]::Create($registration.Extent.Text)
    $cleanupBlock = [scriptblock]::Create($cleanup.Extent.Text)
}

Describe 'Artifact updater portable path initialization' {
    BeforeEach {
        $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $deployments = Join-Path $fixtureRoot 'deployments'
        foreach ($relative in @('deployments\shared\artifacts', 'deployments\shared\data',
            'customer\artifacts\Sample', 'temp')) {
            New-Item -Path (Join-Path $fixtureRoot $relative) -ItemType Directory -Force | Out-Null
        }
        $fixtureScript = Join-Path $deployments 'Update-ImageArtifacts.ps1'
        Copy-Item -LiteralPath $scriptPath -Destination $fixtureScript
        '{}' | Set-Content -LiteralPath (Join-Path $deployments 'shared\data\public.downloads.parameters.json') -Encoding ascii
        'fixture payload' | Set-Content -LiteralPath (Join-Path $fixtureRoot 'customer\artifacts\Sample\payload.txt') -Encoding ascii
        $output = Join-Path $fixtureRoot 'export'
        $fixtureTemp = Join-Path $fixtureRoot 'temp'
        $savedEnvironment = @{}
        foreach ($name in @('TEMP', 'TMP', 'TMPDIR')) {
            $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $env:TMP = $fixtureTemp
        $env:TMPDIR = $fixtureTemp
        Remove-Item Env:TEMP -ErrorAction SilentlyContinue
        Mock Start-Job {}
    }

    AfterEach {
        foreach ($name in $savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
        }
    }

    It 'packages with TEMP absent and the platform default temp directory' {
        & $fixtureScript -PackageOnly -OutputPath $output | Out-Null

        Test-Path -LiteralPath (Join-Path $output 'Sample.zip') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $fixtureTemp 'Artifacts\sources') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $output 'uploadedFileVersionInfo.txt') | Should -BeTrue
        $archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $output 'Sample.zip'))
        try {
            $archive.Entries.FullName | Should -Contain 'payload.txt'
        }
        finally {
            $archive.Dispose()
        }
    }

    It 'honors explicit TempDir throughout download initialization even when TEMP is absent' {
        $customTemp = Join-Path $fixtureRoot 'custom-temp'
        & $fixtureScript -PackageOnly -OutputPath $output -TempDir $customTemp | Out-Null

        Test-Path -LiteralPath (Join-Path $customTemp 'Artifacts\sources') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $output 'Sample.zip') | Should -BeTrue
    }

    It 'packages pre-staged artifacts without downloading when TEMP is absent' {
        & $fixtureScript -PackageOnly -OutputPath $output -SkipDownloadingNewSources | Out-Null

        Test-Path -LiteralPath (Join-Path $output 'Sample.zip') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $fixtureTemp 'Artifacts\sources') | Should -BeFalse
    }

    It 'packages the native policy files unchanged for disconnected transfer' {
        foreach ($name in @('MicrosoftEdgePolicyTemplates.cab', 'MicrosoftOfficeAdminTemplates_x64.exe')) {
            Copy-Item (Join-Path $repoRoot "deployments\shared\artifacts\$name") (Join-Path $deployments "shared\artifacts\$name")
        }
        & $fixtureScript -PackageOnly -OutputPath $output -SkipDownloadingNewSources | Out-Null
        foreach ($name in @('MicrosoftEdgePolicyTemplates.cab', 'MicrosoftOfficeAdminTemplates_x64.exe')) {
            (Get-FileHash (Join-Path $output $name)).Hash | Should -Be (Get-FileHash (Join-Path $repoRoot "deployments\shared\artifacts\$name")).Hash
        }
    }

    It 'rejects an empty or whitespace TempDir: [<Value>]' -TestCases @(
        @{ Value = '' }, @{ Value = '   ' }
    ) {
        param($Value)
        { & $fixtureScript -PackageOnly -OutputPath $output -TempDir $Value } | Should -Throw '*TempDir*'
        Test-Path -LiteralPath $output | Should -BeFalse
    }

    It 'reports missing script context explicitly instead of failing in Join-Path' {
        $guard = $ast.Find({
            param($node)
            $node -is [Management.Automation.Language.IfStatementAst] -and
                $node.Clauses[0].Item1.Extent.Text -eq '[string]::IsNullOrWhiteSpace($PSScriptRoot)'
        }, $true)
        $guard | Should -Not -BeNullOrEmpty
        $block = [scriptblock]::Create($guard.Extent.Text)
        { & { $PSScriptRoot = ''; & $block } } | Should -Throw '*saved file*'
    }

    It 'keeps the script ASCII-only' {
        $source | Should -Not -Match '[^\x00-\x7E]'
    }
}

Describe 'Air-gapped local packaging' {
    BeforeAll {
        $downloadFunction = $ast.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-InternetFile'
        }, $true)
        $downloadStub = @'
function Get-InternetFile {
    param($Url, $OutputDirectory, $OutputFileName)
    if (-not $OutputFileName) { $OutputFileName = 'download.bin' }
    $path = Join-Path $OutputDirectory $OutputFileName
    Set-Content -LiteralPath $path -Value $Url -Encoding ASCII
    $path
}
'@
    }
    BeforeEach {
        $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        foreach ($relative in @('deployments\shared\artifacts', 'deployments\shared\data',
            'customer\artifacts\Sample', 'customer\parameters\imageManagement', 'temp')) {
            New-Item -Path (Join-Path $fixtureRoot $relative) -ItemType Directory -Force | Out-Null
        }
        $fixtureScript = Join-Path $fixtureRoot 'deployments\Update-ImageArtifacts.ps1'
        $source.Replace($downloadFunction.Extent.Text, $downloadStub) |
            Set-Content -LiteralPath $fixtureScript -Encoding ASCII
        $data = Join-Path $fixtureRoot 'deployments\shared\data'
        foreach ($name in @('secret', 'topsecret')) {
            Copy-Item -LiteralPath (Join-Path $repoRoot "deployments\shared\data\$name.downloads.parameters.json") `
                -Destination (Join-Path $data "$name.downloads.parameters.json")
        }
        $secret = Get-Content -LiteralPath (Join-Path $data 'secret.downloads.parameters.json') -Raw | ConvertFrom-Json
        $public = [ordered]@{}
        foreach ($key in $secret.PSObject.Properties.Name) {
            $public[$key] = @{ DownloadUrl = "https://example.invalid/$key"; DestinationFileName = "$key.bin" }
        }
        $public | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $data 'public.downloads.parameters.json') -Encoding ASCII
        'sample' | Set-Content -LiteralPath (Join-Path $fixtureRoot 'customer\artifacts\Sample\payload.txt') -Encoding ASCII
        $output = Join-Path $fixtureRoot 'export'
        $temp = Join-Path $fixtureRoot 'temp'
        Mock Start-Job {}
    }
    It 'rejects AirGapped without PackageOnly before Azure access' {
        { & $fixtureScript -AirGapped -StorageAccountResourceId 'fixture' } | Should -Throw '*only be used with -PackageOnly*'
        { & $fixtureScript -AirGapped } | Should -Throw '*only be used with -PackageOnly*'
        Test-Path -LiteralPath $output | Should -BeFalse
    }
    It 'filters only base entries available in both real cloud manifests' {
        $result = @(& $fixtureScript -PackageOnly -AirGapped -OutputPath $output -TempDir $temp)
        $expectedSkipped = @('AVDAgent', 'AVDAgentBootloader', 'FSLogix', 'Office365DeploymentTool',
            'OneDrive', 'TeamsBootstrapper', 'Teams64BitMSIX')
        $summary = @($result | Where-Object { $_ -like 'Base downloads skipped*' })
        $summary.Count | Should -Be 1
        $summary[0] | Should -Match 'available in the target cloud'
        foreach ($key in $expectedSkipped) {
            $summary[0] | Should -Match "\b$key\b"
            Test-Path -LiteralPath (Join-Path $output "$key.bin") | Should -BeFalse
        }
        foreach ($key in @('WebView2Runtime', 'RemoteDesktopWebRTCRedirectorService', 'VisualStudioRedistributables')) {
            Test-Path -LiteralPath (Join-Path $output "$key.bin") | Should -BeTrue
        }
        Test-Path -LiteralPath (Join-Path $output 'Sample.zip') | Should -BeTrue
    }
    It 'does not filter a customer override sharing a skipped base key' {
        @{ AVDAgent = @{ DownloadUrl = 'https://example.invalid/customer'; DestinationFileName = 'customer.bin' } } |
            ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath (Join-Path $fixtureRoot 'customer\parameters\imageManagement\downloads.json') -Encoding ASCII
        & $fixtureScript -PackageOnly -AirGapped -OutputPath $output -TempDir $temp | Out-Null
        Test-Path -LiteralPath (Join-Path $output 'customer.bin') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $output 'AVDAgent.bin') | Should -BeFalse
    }
    It 'keeps a base download when either cloud has no URL for its key' {
        $path = Join-Path $fixtureRoot 'deployments\shared\data\topsecret.downloads.parameters.json'
        $topSecret = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $topSecret.AVDAgent.DownloadUrl = ''
        $topSecret | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $path -Encoding ASCII
        & $fixtureScript -PackageOnly -AirGapped -OutputPath $output -TempDir $temp | Out-Null
        Test-Path -LiteralPath (Join-Path $output 'AVDAgent.bin') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $output 'AVDAgentBootloader.bin') | Should -BeFalse
    }
    It 'keeps all base downloads without AirGapped' {
        & $fixtureScript -PackageOnly -OutputPath $output -TempDir $temp | Out-Null
        foreach ($key in $secret.PSObject.Properties.Name) {
            Test-Path -LiteralPath (Join-Path $output "$key.bin") | Should -BeTrue
        }
    }
}

Describe 'Artifact updater JSON download resolution' {
    BeforeAll {
        $definition = $ast.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-JsonDownloadUrl'
        }, $true)
        . ([scriptblock]::Create($definition.Extent.Text))
        $jsonClause = @(
            $ast.FindAll({ param($node) $node -is [Management.Automation.Language.IfStatementAst] }, $true) |
                ForEach-Object { $_.Clauses } |
                Where-Object { $_.Item1.Extent.Text -eq '$null -ne $Download.JsonApi' }
        )
        if ($jsonClause.Count -ne 1) { throw 'Expected exactly one JsonApi download branch.' }
        $blockText = $jsonClause[0].Item2.Extent.Text
        $jsonDownloadBlock = [scriptblock]::Create($blockText.Substring(1, $blockText.Length - 2))
    }
    BeforeEach {
        $parameters = @{
            Uri = 'https://catalog.example/api'
            ItemsPath = 'returnValue'
            UrlProperty = 'DownloadLink'
            UrlPattern = 'https://downloads.example/U_STIG_GPO_Package_*.zip'
            DateProperty = 'UploadDate'
        }
        $response = [pscustomobject]@{ returnValue = @(
            [pscustomobject]@{ DownloadLink = 'https://downloads.example/U_STIG_GPO_Package_July_2026.zip'; UploadDate = '2026-07-15' },
            [pscustomobject]@{ DownloadLink = 'https://downloads.example/U_STIG_GPO_Package_October_2026 (2).zip'; UploadDate = '2026-11-06' },
            [pscustomobject]@{ DownloadLink = 'https://downloads.example/U_Intune_Policy_Package_October_2026.zip'; UploadDate = '2026-12-01' }
        ) }
        Mock Invoke-RestMethod { $response }
    }
    It 'selects the newest GPO ZIP, excludes Intune, and escapes spaces' {
        Get-JsonDownloadUrl @parameters | Should -BeExactly 'https://downloads.example/U_STIG_GPO_Package_October_2026%20(2).zip'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'GET' -and $TimeoutSec -eq 60 }
    }
    It 'serializes a structured POST body as JSON' {
        $parameters.Method = 'POST'
        $parameters.Body = [pscustomobject]@{ method = 'getCatalog'; params = [pscustomobject]@{ downloadType = 'Group Policy Objects (GPO)' }; cacheable = $false }
        Get-JsonDownloadUrl @parameters | Should -Not -BeNullOrEmpty
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $ContentType -eq 'application/json' -and
            ($Body | ConvertFrom-Json).params.downloadType -eq 'Group Policy Objects (GPO)' -and
            ($Body | ConvertFrom-Json).cacheable -eq $false
        }
    }
    It 'supports a root array without date selection and deduplicates URLs' {
        $response = @($response.returnValue[1], $response.returnValue[1])
        $parameters.Remove('ItemsPath')
        $parameters.Remove('DateProperty')
        Get-JsonDownloadUrl @parameters | Should -BeExactly 'https://downloads.example/U_STIG_GPO_Package_October_2026%20(2).zip'
    }
    It 'supports a dotted response path' {
        $response = [pscustomobject]@{ data = $response }
        $parameters.ItemsPath = 'data.returnValue'
        Get-JsonDownloadUrl @parameters | Should -Not -BeNullOrEmpty
    }
    It 'rejects multiple matches when no publication date is configured' {
        $parameters.Remove('DateProperty')
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*multiple*'
    }
    It 'rejects different download URLs tied for the latest date' {
        $response.returnValue[0].UploadDate = '2026-11-06'
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*multiple*'
    }
    It 'treats differently cased URL paths as distinct downloads' {
        $response.returnValue[0].DownloadLink = $response.returnValue[1].DownloadLink.Replace('October', 'october')
        $response.returnValue[0].UploadDate = $response.returnValue[1].UploadDate
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*multiple*'
    }
    It 'rejects missing or invalid publication dates: <Date>' -TestCases @(@{ Date = '' }, @{ Date = 'not-a-date' }) {
        param($Date)
        $response.returnValue[1].UploadDate = $Date
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*invalid*date*'
    }
    It 'fails when no GPO URL matches' {
        $response.returnValue = @($response.returnValue[2])
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*no download URLs*'
    }
    It 'fails when the response shape changes' {
        $response = [pscustomobject]@{ unexpected = @() }
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*missing ItemsPath*'
    }
    It 'propagates request and invalid JSON errors' {
        Mock Invoke-RestMethod { throw 'Invalid JSON from catalog' }
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*Invalid JSON*'
    }
    It 'rejects a non-HTTPS catalog before requesting it' {
        $parameters.Uri = 'http://catalog.example/api'
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*HTTPS*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
    It 'rejects non-HTTPS download URLs' {
        $parameters.UrlPattern = '*'
        $response.returnValue = @([pscustomobject]@{ DownloadLink = 'http://downloads.example/package.zip'; UploadDate = '2026-11-06' })
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*HTTPS*'
    }
    It 'rejects a body on GET rather than appending query parameters' {
        $parameters.Body = @{ key = 'value' }
        { Get-JsonDownloadUrl @parameters } | Should -Throw '*Body requires Method POST*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
    It 'routes JsonApi entries into the existing single-file download path' {
        $Download = [pscustomobject]@{ JsonApi = [pscustomobject]$parameters; DownloadUrl = 'https://stale.example/old.zip' }
        $SoftwareName = 'Example'
        $DownloadUrl = $null
        . $jsonDownloadBlock
        $DownloadUrl | Should -BeExactly 'https://downloads.example/U_STIG_GPO_Package_October_2026%20(2).zip'
    }
    It 'does not fall back to a fixed URL when the JSON catalog fails' {
        $Download = [pscustomobject]@{ JsonApi = [pscustomobject]$parameters; DownloadUrl = 'https://stale.example/old.zip' }
        $SoftwareName = 'Example'
        Mock Invoke-RestMethod { throw 'Catalog unavailable' }
        { . $jsonDownloadBlock } | Should -Throw '*Catalog unavailable*'
    }
    It 'rejects missing <Property> configuration without an interactive prompt' -TestCases @(
        @{ Property = 'Uri' }, @{ Property = 'UrlProperty' }, @{ Property = 'UrlPattern' }
    ) {
        param($Property)
        $parameters.Remove($Property)
        $Download = [pscustomobject]@{ JsonApi = [pscustomobject]$parameters }
        $SoftwareName = 'Example'
        { . $jsonDownloadBlock } | Should -Throw "*JsonApi requires '$Property'*"
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
    It 'resolves the maintained STIG definition to the GPO package, not Intune' {
        $manifest = Get-Content (Join-Path $repoRoot 'customer-examples/parameters/imageManagement/downloads.json') -Raw | ConvertFrom-Json
        $Download = $manifest.DoDSTIGGPOPackage
        $SoftwareName = 'DoDSTIGGPOPackage'
        $response.returnValue | ForEach-Object { $_.DownloadLink = $_.DownloadLink.Replace('https://downloads.example/', 'https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip/') }
        . $jsonDownloadBlock
        $DownloadUrl | Should -BeExactly 'https://dl.dod.cyber.mil/wp-content/uploads/stigs/zip/U_STIG_GPO_Package_October_2026%20(2).zip'
        $Download.DestinationFileName | Should -BeExactly 'STIGs.zip'
        $Download.DestinationFolders | Should -Contain 'DoD-STIGs'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and ($Body | ConvertFrom-Json).method -eq 'getCyberDocumentCatalogByDownloadType' -and
            ($Body | ConvertFrom-Json).params.downloadType -eq 'Group Policy Objects (GPO)'
        }
    }
}

Describe 'Artifact updater Windows-only WinGet setup' {
    It 'leaves PATH and Windows tooling untouched on non-Windows systems' {
        $RunningOnWindows = $false
        $RequiresWinget = $true
        $originalPath = $env:PATH
        Mock Get-Command { throw 'WinGet registration must not run on Linux.' } -ParameterFilter { $Name -eq 'winget' }
        Mock Join-Path { throw 'WinGet cleanup must not run on Linux.' } -ParameterFilter { $ChildPath -eq 'WinGet' }

        & $registrationBlock
        & $cleanupBlock

        $env:PATH | Should -BeExactly $originalPath
        Should -Invoke Get-Command -Times 0 -Exactly -ParameterFilter { $Name -eq 'winget' }
        Should -Invoke Join-Path -Times 0 -Exactly -ParameterFilter { $ChildPath -eq 'WinGet' }
    }

    It 'does not clean WinGet cache when no download requires WinGet' {
        $RunningOnWindows = $true
        $RequiresWinget = $false
        Mock Join-Path { throw 'WinGet cache is unrelated to these downloads.' } -ParameterFilter { $ChildPath -eq 'WinGet' }

        & $cleanupBlock

        Should -Invoke Join-Path -Times 0 -Exactly -ParameterFilter { $ChildPath -eq 'WinGet' }
    }

    It 'uses the platform temp directory for Windows WinGet cache even with TEMP absent' {
        $RunningOnWindows = $true
        $RequiresWinget = $true
        $originalTemp = $env:TEMP
        $expectedCache = Join-Path ([IO.Path]::GetTempPath()) 'WinGet'
        Mock Test-Path { $false } -ParameterFilter { $Path -eq $expectedCache }
        try {
            Remove-Item Env:TEMP -ErrorAction SilentlyContinue
            . $cleanupBlock
            $WingetTempDir | Should -BeExactly (Join-Path ([IO.Path]::GetTempPath()) 'WinGet')
        }
        finally {
            $env:TEMP = $originalTemp
        }
    }

    It 'preserves the Windows TEMP cache location independently of explicit artifact staging' {
        $RunningOnWindows = $true
        $RequiresWinget = $true
        $originalTemp = $env:TEMP
        $expectedCache = Join-Path $TestDrive 'windows-temp\WinGet'
        Mock Test-Path { $false } -ParameterFilter { $Path -eq $expectedCache }
        try {
            $env:TEMP = Join-Path $TestDrive 'windows-temp'
            $TempDir = Join-Path $TestDrive 'artifact-staging'
            . $cleanupBlock
            $WingetTempDir | Should -BeExactly $expectedCache
        }
        finally {
            $env:TEMP = $originalTemp
        }
    }
}
