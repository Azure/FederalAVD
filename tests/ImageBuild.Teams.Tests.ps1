BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $teamsScriptPath = Join-Path $repoRoot 'deployments/imageBuild/scripts/Install-Teams.ps1'
    $parseErrors = $null
    $teamsAst = [System.Management.Automation.Language.Parser]::ParseFile($teamsScriptPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors) { throw ($parseErrors | Out-String) }
    foreach ($definition in $teamsAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
    }, $false)) {
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    $mainStatements = @(($teamsAst.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.TryStatementAst] }).Body.Statements)
    $downloadStatements = @()
    foreach ($statement in $mainStatements) {
        $downloadStatements += $statement.Extent.Text
        if ($statement.Extent.Text -like 'Install-TeamsPrerequisites *') { break }
    }
    $downloadStage = [scriptblock]::Create($downloadStatements -join "`n")
}

Describe 'Teams prerequisite detection' {
    BeforeEach {
        Mock Get-ItemProperty { $null }
    }

    It 'requires valid ASCII PowerShell source' {
        @(Get-Content $teamsScriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }).Count | Should -Be 0
    }

    It 'detects machine-wide WebView2' {
        Mock Get-ItemProperty { [pscustomobject]@{ pv = '159.0.4402.55' } } -ParameterFilter { $LiteralPath -like '*EdgeUpdate*' }
        Get-TeamsPrerequisiteVersion -Name WebView2 | Should -Be ([version]'159.0.4402.55')
        Should -Invoke Get-ItemProperty -Times 0 -ParameterFilter { $LiteralPath -like 'HKCU:*' }
    }

    It 'rejects invalid WebView2 version <Value>' -TestCases @(
        @{ Value = '' }, @{ Value = '0.0.0.0' }, @{ Value = 'invalid' }
    ) {
        param($Value)
        Mock Get-ItemProperty { [pscustomobject]@{ pv = $Value } }
        Get-TeamsPrerequisiteVersion -Name WebView2 | Should -BeNullOrEmpty
    }

    It 'detects the installed x64 VC runtime in either registry view' -TestCases @(
        @{ RegistryPath = 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' },
        @{ RegistryPath = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' }
    ) {
        param($RegistryPath)
        Mock Get-ItemProperty { [pscustomobject]@{ Installed = 1; Version = 'v14.44.35211.0' } } -ParameterFilter { $LiteralPath -eq $RegistryPath }
        Get-TeamsPrerequisiteVersion -Name 'VC++' | Should -Be ([version]'14.44.35211.0')
    }

    It 'rejects an uninstalled or invalid VC runtime' -TestCases @(
        @{ Installed = 0; RuntimeVersion = 'v14.44.35211.0' },
        @{ Installed = 1; RuntimeVersion = 'invalid' },
        @{ Installed = 1; RuntimeVersion = 'v12.0.0.0' }
    ) {
        param($Installed, $RuntimeVersion)
        Mock Get-ItemProperty { [pscustomobject]@{ Installed = $Installed; Version = $RuntimeVersion } }
        Get-TeamsPrerequisiteVersion -Name 'VC++' | Should -BeNullOrEmpty
    }

    It 'detects only a supported machine-wide WebRTC registration' -TestCases @(
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = '1.56.2603.20001'; Accepted = $true },
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = '1.54.2408.19001'; Accepted = $true },
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = '1.31.2211.15001'; Accepted = $false },
        @{ ProductName = 'Unrelated application'; ProductVersion = '1.56.2603.20001'; Accepted = $false }
    ) {
        param($ProductName, $ProductVersion, $Accepted)
        Mock Get-ItemProperty { [pscustomobject]@{ DisplayName = $ProductName; DisplayVersion = $ProductVersion } }
        [bool](Get-TeamsPrerequisiteVersion -Name WebRTC) | Should -Be $Accepted
    }
}

Describe 'Teams deployment parameter contract' {
    It 'maps the WebRTC checkbox through the template and Run Command' {
        $template = Get-Content (Join-Path $repoRoot 'deployments/imageBuild/imageBuild.json') -Raw | ConvertFrom-Json
        $form = Get-Content (Join-Path $repoRoot 'deployments/imageBuild/uiFormDefinition.json') -Raw | ConvertFrom-Json
        $template.parameters.requireTeamsWebRtc.type | Should -Be 'bool'
        $template.parameters.requireTeamsWebRtc.defaultValue | Should -BeFalse
        $form.view.outputs.parameters.requireTeamsWebRtc | Should -Be "[and(steps('imageCustomizations').office.installTeams, steps('imageCustomizations').office.requireTeamsWebRtc)]"
        $step = $form.view.properties.steps | Where-Object name -EQ imageCustomizations
        $section = $step.elements | Where-Object name -EQ office
        $checkbox = $section.elements | Where-Object name -EQ requireTeamsWebRtc
        $checkbox.type | Should -Be 'Microsoft.Common.CheckBox'
        $checkbox.defaultValue | Should -BeFalse
        $checkbox.visible | Should -Be "[steps('imageCustomizations').office.installTeams]"
        $moduleText = Get-Content (Join-Path $repoRoot 'deployments/imageBuild/modules/customizeImage.bicep') -Raw
        $moduleText | Should -Match "name: 'RequireWebRtc'\s+value: string\(requireTeamsWebRtc\)"
        $entryText = Get-Content (Join-Path $repoRoot 'deployments/imageBuild/imageBuild.bicep') -Raw
        $entryText | Should -Match '(?m)^\s+requireTeamsWebRtc: requireTeamsWebRtc\s*$'
        (Get-Content $teamsScriptPath -Raw) | Should -Match '\[bool\]::Parse\(\$RequireWebRtc\)'
        foreach ($outputName in $form.view.outputs.parameters.PSObject.Properties.Name) {
            $template.parameters.PSObject.Properties.Name | Should -Contain $outputName
        }
    }
}

Describe 'Teams prerequisite installation' {
    BeforeEach {
        $prerequisites = @(
            @{ Name = 'WebView2'; Required = $true; Arguments = '/silent /install'; Path = '' },
            @{ Name = 'VC++'; Required = $true; Arguments = '/install /quiet /norestart'; Path = '' },
            @{ Name = 'WebRTC'; Required = $false; Arguments = ''; Path = '' }
        )
        $script:prerequisiteVersions = @{ WebView2 = [version]'159.0.4402.55'; 'VC++' = [version]'14.44.35211.0' }
        $script:teamsMessages = [System.Collections.Generic.List[string]]::new()
        $script:installerExitCode = 0
        $script:registerAfterInstall = $true
        Mock Write-Log { $script:teamsMessages.Add($Message) }
        Mock Get-TeamsPrerequisiteVersion { $script:prerequisiteVersions[$Name] }
        Mock Test-Path { $true }
        Mock Start-Process {
            if ($script:registerAfterInstall) {
                if ($FilePath -eq 'msiexec.exe') { $script:prerequisiteVersions.WebRTC = [version]'1.56.2603.20001' }
                elseif ($FilePath -like '*WebView2.exe') { $script:prerequisiteVersions.WebView2 = [version]'159.0.4402.55' }
                elseif ($FilePath -like '*vc_redist.x64.exe') { $script:prerequisiteVersions['VC++'] = [version]'14.44.35211.0' }
            }
            [pscustomobject]@{ ExitCode = $script:installerExitCode }
        }
    }

    It 'reuses installed runtimes without requiring payloads or WebRTC' {
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebRTC'
    }

    It 'fails when required <Component> has neither runtime nor payload' -TestCases @(
        @{ Component = 'WebView2' }, @{ Component = 'VC++' }
    ) {
        param($Component)
        $script:prerequisiteVersions.Remove($Component)
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw "*$Component*no installer payload*"
        Should -Invoke Start-Process -Times 0
    }

    It 'requires WebRTC when explicitly selected' {
        $prerequisites[2].Required = $true
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*WebRTC*no installer payload*'
    }

    It 'accepts installed WebRTC even when its payload is missing' {
        $script:prerequisiteVersions.WebRTC = [version]'1.56.2603.20001'
        $prerequisites[2].Required = $true
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
        Should -Invoke Start-Process -Times 0
    }

    It 'installs missing prerequisites and verifies registration for exit code <ExitCode>' -TestCases @(
        @{ ExitCode = 0 }, @{ ExitCode = 3010 }
    ) {
        param($ExitCode)
        $script:installerExitCode = $ExitCode
        $script:prerequisiteVersions.Clear()
        $prerequisites[0].Path = 'C:\staged files\WebView2.exe'
        $prerequisites[1].Path = 'C:\staged files\vc_redist.x64.exe'
        $prerequisites[2].Path = 'C:\staged files\MsRdcWebRTCSvc.msi'
        $prerequisites[2].Required = $true
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 3 -Exactly
        Should -Invoke Start-Process -Times 1 -ParameterFilter { $FilePath -eq 'msiexec.exe' -and $ArgumentList -eq '/i "C:\staged files\MsRdcWebRTCSvc.msi" /quiet /norestart' }
    }

    It 'fails a required installer error' {
        $script:prerequisiteVersions.Remove('WebView2')
        $script:installerExitCode = 1603
        $prerequisites[0].Path = 'C:\WebView2.exe'
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*exit code 1603*'
    }

    It 'fails when a successful installer does not register the required runtime' {
        $script:prerequisiteVersions.Remove('WebView2')
        $script:registerAfterInstall = $false
        $prerequisites[0].Path = 'C:\WebView2.exe'
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*not detected*after installation*'
    }

    It 'warns and continues when optional WebRTC installation fails' {
        $script:installerExitCode = 1603
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Optional WebRTC installation failed'
    }

    It 'installs an available WebRTC payload even when it is not required' {
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'msiexec.exe' }
        $script:prerequisiteVersions.WebRTC | Should -Not -BeNullOrEmpty
    }
}

Describe 'Teams prerequisite download stage' {
    BeforeEach {
        $BuildDir = $TestDrive
        $TeamsCloudType = 'Commercial'
        $RequireWebRtc = 'false'
        $BlobStorageSuffix = ''
        $DestFileNames = @('teamsbootstrapper.exe', 'MSTeams-x64.msix', 'WebView2.exe', 'vc_redist.x64.exe', 'MsRdcWebRTCSvc.msi') | ConvertTo-Json -Compress
        $Uris = @('https://example.invalid/bootstrapper', 'https://example.invalid/teams', 'https://example.invalid/webview', 'https://example.invalid/vcredist', 'https://example.invalid/webrtc') | ConvertTo-Json -Compress
        $script:prerequisiteVersions = @{ WebView2 = [version]'159.0.4402.55'; 'VC++' = [version]'14.44.35211.0' }
        $script:teamsMessages = [System.Collections.Generic.List[string]]::new()
        $script:teamsDownloadClient = [pscustomobject]@{
            FailedFiles = @('WebView2.exe', 'vc_redist.x64.exe', 'MsRdcWebRTCSvc.msi')
            Requests = [System.Collections.Generic.List[string]]::new()
        }
        $script:teamsDownloadClient | Add-Member -MemberType ScriptMethod -Name DownloadFile -Value {
            param($SourceUri, $Destination)
            $fileName = Split-Path $Destination -Leaf
            $this.Requests.Add($fileName)
            if ($fileName -in $this.FailedFiles) {
                Set-Content -LiteralPath $Destination -Value 'partial payload' -Encoding ASCII
                throw "Simulated missing blob: $fileName"
            }
            Set-Content -LiteralPath $Destination -Value 'test payload' -Encoding ASCII
        }
        $script:teamsDownloadClient | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
        Mock New-Object { $script:teamsDownloadClient } -ParameterFilter { $TypeName -eq 'System.Net.WebClient' }
        Mock Write-Log { $script:teamsMessages.Add($Message) }
        Mock Get-TeamsPrerequisiteVersion { $script:prerequisiteVersions[$Name] }
        Mock Invoke-WebRequest { throw 'Simulated storage token failure' }
        Mock Start-Process { throw 'No installer should run in download-stage tests' }
    }

    It 'succeeds with installed runtimes and an absent optional WebRTC blob' {
        { . $downloadStage } | Should -Not -Throw
        $script:teamsDownloadClient.Requests | Should -Not -Contain 'WebView2.exe'
        $script:teamsDownloadClient.Requests | Should -Not -Contain 'vc_redist.x64.exe'
        Test-Path (Join-Path $TestDrive 'Teams/MsRdcWebRTCSvc.msi') | Should -BeFalse
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebRTC'
    }

    It 'does not contact prerequisite sources when all runtimes are installed' {
        $script:prerequisiteVersions.WebRTC = [version]'1.56.2603.20001'
        . $downloadStage
        $script:teamsDownloadClient.Requests.Count | Should -Be 2
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'accepts arrays containing only bootstrapper and MSIX when required runtimes exist' {
        $Uris = @('https://example.invalid/bootstrapper', 'https://example.invalid/teams') | ConvertTo-Json -Compress
        $DestFileNames = @('teamsbootstrapper.exe', 'MSTeams-x64.msix') | ConvertTo-Json -Compress
        { . $downloadStage } | Should -Not -Throw
        $script:teamsDownloadClient.Requests.Count | Should -Be 2
    }

    It 'fails when missing <Component> cannot be downloaded' -TestCases @(
        @{ Component = 'WebView2' }, @{ Component = 'VC++' }
    ) {
        param($Component)
        $script:prerequisiteVersions.Remove($Component)
        { . $downloadStage } | Should -Throw "*$Component*no installer payload*"
    }

    It 'parses the true Run Command string and requires WebRTC' {
        $RequireWebRtc = 'true'
        { . $downloadStage } | Should -Throw '*WebRTC*no installer payload*'
    }

    It 'does not require WebRTC solely for <Cloud>' -TestCases @(
        @{ Cloud = 'GovSecret' }, @{ Cloud = 'GovTopSecret' }
    ) {
        param($Cloud)
        $TeamsCloudType = $Cloud
        { . $downloadStage } | Should -Not -Throw
        $RequireWebRtc = 'true'
        { . $downloadStage } | Should -Throw '*WebRTC*no installer payload*'
    }

    It 'does not treat preinstalled Teams as proof of runtime availability' {
        Mock Get-AppxPackage { [pscustomobject]@{ Name = 'MSTeams'; Version = '26288.1.1.1' } }
        $script:prerequisiteVersions.Clear()
        { . $downloadStage } | Should -Throw '*WebView2*no installer payload*'
        Should -Invoke Get-AppxPackage -Times 0
    }

    It 'fails when required Teams payload <FileName> cannot be downloaded' -TestCases @(
        @{ FileName = 'teamsbootstrapper.exe' }, @{ FileName = 'MSTeams-x64.msix' }
    ) {
        param($FileName)
        $script:teamsDownloadClient.FailedFiles = @($FileName)
        { . $downloadStage } | Should -Throw "*Simulated missing blob: $FileName*"
    }

    It 'tolerates optional storage authentication failure without public fallback' {
        $BlobStorageSuffix = 'blob.core.windows.net'
        $Uris = @('https://example.invalid/bootstrapper', 'https://example.invalid/teams', 'https://storage.blob.core.windows.net/artifacts/WebView2.exe', 'https://storage.blob.core.windows.net/artifacts/vc_redist.x64.exe', 'https://storage.blob.core.windows.net/artifacts/MsRdcWebRTCSvc.msi') | ConvertTo-Json -Compress
        { . $downloadStage } | Should -Not -Throw
        Should -Invoke Invoke-WebRequest -Times 1
        $script:teamsDownloadClient.Requests.Count | Should -Be 2
        ($script:teamsMessages -join "`n") | Should -Match 'Simulated storage token failure'
    }
}

Describe 'Mirrorable Teams prerequisite snapshots' {
    It 'stages both snapshots unchanged with downloads and customer overlays disabled' {
        $outputPath = Join-Path $TestDrive 'package-output'
        $temporaryRoot = Join-Path $TestDrive 'package-temp'
        $null = & (Join-Path $repoRoot 'deployments/Update-ImageArtifacts.ps1') -PackageOnly `
            -OutputPath $outputPath -TempDir $temporaryRoot -SkipDownloadingNewSources `
            -CustomerArtifactsMode None -CustomerDownloadsMode None
        foreach ($fileName in @('vc_redist.x64.exe', 'MsRdcWebRTCSvc.msi')) {
            (Get-FileHash -LiteralPath (Join-Path $outputPath $fileName)).Hash |
                Should -Be (Get-FileHash -LiteralPath (Join-Path $repoRoot "deployments/shared/artifacts/$fileName")).Hash
        }
    }

    It 'keeps exactly the two approved unchanged installers within the recorded inventory and budget' {
        $inventory = Get-Content (Join-Path $repoRoot 'deployments/shared/data/prerequisite-packages.json') -Raw | ConvertFrom-Json
        $inventory.schemaVersion | Should -Be 1
        $inventory.maximumPackageBytes | Should -Be 26214400
        $inventory.packages.Count | Should -Be 2
        @($inventory.packages.name | Sort-Object) -join ',' | Should -Be 'RemoteDesktopWebRTCRedirectorService,VisualStudioRedistributables'
        $files = @(Get-ChildItem (Join-Path $repoRoot 'deployments/shared/artifacts') -File | Where-Object Name -In @('vc_redist.x64.exe', 'MsRdcWebRTCSvc.msi'))
        $files.Count | Should -Be 2
        foreach ($package in $inventory.packages) {
            $path = Join-Path $repoRoot $package.path
            $file = Get-Item -LiteralPath $path
            $package.path | Should -BeLike 'deployments/shared/artifacts/*'
            $file.Length | Should -Be $package.lengthBytes
            $file.Length | Should -BeLessOrEqual $inventory.maximumPackageBytes
            (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash | Should -Be $package.sha256
            $package.sourceUrl | Should -Match '^https://'
            $package.resolvedSourceUrl | Should -Match '^https://'
            $package.version | Should -Not -BeNullOrEmpty
            $package.acquiredDate | Should -Match '^\d{4}-\d{2}-\d{2}$'
            $package.licenseUrl | Should -Match '^https://'
            $package.redistributionReview | Should -Match 'before public publication'
            $package.signatureStatusAtAcquisition | Should -Be 'Valid'
            $package.signerSubject | Should -Match 'O=Microsoft Corporation'
            $package.repackaged | Should -BeFalse
        }
    }
}