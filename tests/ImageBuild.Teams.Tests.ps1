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

    It 'detects a valid machine-wide WebRTC registration without a minimum version' -TestCases @(
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = '1.56.2603.20001'; Accepted = $true },
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = '1.54.2408.19001'; Accepted = $true },
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = '1.31.2211.15001'; Accepted = $true },
        @{ ProductName = 'Remote Desktop WebRTC Redirector Service'; ProductVersion = 'invalid'; Accepted = $false },
        @{ ProductName = 'Unrelated application'; ProductVersion = '1.56.2603.20001'; Accepted = $false }
    ) {
        param($ProductName, $ProductVersion, $Accepted)
        Mock Get-ItemProperty { [pscustomobject]@{ DisplayName = $ProductName; DisplayVersion = $ProductVersion } }
        [bool](Get-TeamsPrerequisiteVersion -Name WebRTC) | Should -Be $Accepted
    }
}

Describe 'WebRTC MSI metadata' {
    It 'reads the product version from the bundled MSI' {
        $path = Join-Path $repoRoot 'deployments/shared/artifacts/MsRdcWebRTCSvc.msi'
        $inventory = Get-Content (Join-Path $repoRoot 'deployments/shared/data/prerequisite-packages.json') -Raw | ConvertFrom-Json
        $expected = ($inventory.packages | Where-Object name -EQ 'RemoteDesktopWebRTCRedirectorService').version
        Get-WebRtcInstallerVersion -Path $path | Should -Be ([version]$expected)
    }

    It 'reports an invalid MSI rather than returning a version' {
        $invalid = Join-Path $TestDrive 'invalid.msi'
        Set-Content -LiteralPath $invalid -Value 'not an MSI'
        { Get-WebRtcInstallerVersion -Path $invalid } | Should -Throw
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
        Mock Get-WebRtcInstallerVersion { [version]'1.56.2603.20001' }
        Mock Test-Path { $true }
        Mock Get-Item {
            $version = if ($LiteralPath -like '*vc_redist.x64.exe') { '14.44.35211.0' } else { '1.3.329.19' }
            [pscustomobject]@{ VersionInfo = [pscustomobject]@{ FileVersion = $version } }
        }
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

    It 'attempts to update an installed WebView2 runtime and logs both versions' {
        $script:prerequisiteVersions.WebView2 = [version]'158.0.1.1'
        $prerequisites[0].Path = 'C:\WebView2.exe'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\WebView2.exe' }
        ($script:teamsMessages -join "`n") | Should -Match 'before update: 158\.0\.1\.1'
        ($script:teamsMessages -join "`n") | Should -Match 'installer file version: 1\.3\.329\.19'
        ($script:teamsMessages -join "`n") | Should -Match 'Installed WebView2 version 159\.0\.4402\.55'
    }

    It 'reports an unchanged runtime without claiming it is current' {
        $prerequisites[0].Path = 'C:\WebView2.exe'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        ($script:teamsMessages -join "`n") | Should -Match 'version is unchanged.*currency is not verified'
    }

    It 'warns if the detected runtime version decreases' {
        $script:prerequisiteVersions.WebView2 = [version]'160.0.1.1'
        $prerequisites[0].Path = 'C:\WebView2.exe'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Detected WebView2 version decreased from 160\.0\.1\.1 to 159\.0\.4402\.55'
    }

    It 'continues with the detected runtime when its update fails' {
        $prerequisites[0].Path = 'C:\WebView2.exe'
        $script:installerExitCode = 1603
        $script:registerAfterInstall = $false
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebView2 update failed.*1603.*Continuing with detected version'
    }

    It 'fails if an update failure leaves no detected runtime' {
        $prerequisites[0].Path = 'C:\WebView2.exe'
        Mock Start-Process {
            $null = $script:prerequisiteVersions.Remove('WebView2')
            [pscustomobject]@{ ExitCode = 1603 }
        }
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*no machine-wide runtime is detected*'
    }

    It 'fails if a successful update leaves no detected runtime' {
        $prerequisites[0].Path = 'C:\WebView2.exe'
        Mock Start-Process {
            $null = $script:prerequisiteVersions.Remove('WebView2')
            [pscustomobject]@{ ExitCode = 0 }
        }
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*not detected*after installation*'
    }

    It 'attempts installation even if installer metadata cannot be read' {
        $prerequisites[0].Path = 'C:\WebView2.exe'
        Mock Get-Item { throw 'Metadata unavailable' }
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
        Should -Invoke Start-Process -Times 1 -Exactly
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Could not read WebView2 installer file version'
    }

    It 'updates VC++ when the staged installer is newer' {
        $script:prerequisiteVersions['VC++'] = [version]'14.40.33810.0'
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\vc_redist.x64.exe' }
        ($script:teamsMessages -join "`n") | Should -Match 'VC\+\+ installer file version: 14\.44\.35211\.0'
        ($script:teamsMessages -join "`n") | Should -Match 'Installed VC\+\+ version 14\.44\.35211\.0'
    }

    It 'skips VC++ when installed version <Installed> is equal to or newer than the payload' -TestCases @(
        @{ Installed = '14.44.35211.0' }, @{ Installed = '14.50.1.0' }
    ) {
        param($Installed)
        $script:prerequisiteVersions['VC++'] = [version]$Installed
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'Skipping VC\+\+ installation: installed version'
    }

    It 'skips an uncomparable VC++ installer when a runtime is present: <FileVersion>' -TestCases @(
        @{ FileVersion = '' }, @{ FileVersion = 'invalid' }, @{ FileVersion = '12.0.1.0' }
    ) {
        param($FileVersion)
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        Mock Get-Item { [pscustomobject]@{ VersionInfo = [pscustomobject]@{ FileVersion = $FileVersion } } }
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Cannot compare VC\+\+ installer version.*avoid a downgrade'
    }

    It 'installs missing VC++ even when installer metadata is unreadable' {
        $null = $script:prerequisiteVersions.Remove('VC++')
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        Mock Get-Item { throw 'Metadata unavailable' }
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\vc_redist.x64.exe' }
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Cannot determine VC\+\+ installer version'
    }

    It 'warns and continues if a VC++ update fails but the runtime remains' {
        $script:prerequisiteVersions['VC++'] = [version]'14.40.33810.0'
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        $script:installerExitCode = 1603
        $script:registerAfterInstall = $false
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: VC\+\+ update failed.*1603.*Continuing with detected version'
    }

    It 'fails if a VC++ update removes the existing runtime' {
        $script:prerequisiteVersions['VC++'] = [version]'14.40.33810.0'
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        Mock Start-Process {
            $null = $script:prerequisiteVersions.Remove('VC++')
            [pscustomobject]@{ ExitCode = 1603 }
        }
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*VC++ update failed and no machine-wide runtime is detected*'
    }

    It 'fails if missing VC++ cannot be installed or registered' -TestCases @(
        @{ ExitCode = 1603; Expected = '*exit code 1603*' },
        @{ ExitCode = 0; Expected = '*not detected*after installation*' }
    ) {
        param($ExitCode, $Expected)
        $null = $script:prerequisiteVersions.Remove('VC++')
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        $script:installerExitCode = $ExitCode
        $script:registerAfterInstall = $false
        { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw $Expected
    }

    It 'warns if VC++ remains older than the installer after a successful exit' {
        $script:prerequisiteVersions['VC++'] = [version]'14.40.33810.0'
        $prerequisites[1].Path = 'C:\vc_redist.x64.exe'
        $script:registerAfterInstall = $false
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Detected VC\+\+ version .* is older than installer version'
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

    It 'updates installed WebRTC when the MSI is newer' {
        $script:prerequisiteVersions.WebRTC = [version]'1.54.2408.19001'
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'msiexec.exe' }
        ($script:teamsMessages -join "`n") | Should -Match 'Installed WebRTC version 1\.56\.2603\.20001'
    }

    It 'skips WebRTC when installed version <Installed> is equal or newer' -TestCases @(
        @{ Installed = '1.56.2603.20001' }, @{ Installed = '1.57.1.1' }
    ) {
        param($Installed)
        $script:prerequisiteVersions.WebRTC = [version]$Installed
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'Skipping WebRTC installation'
    }

    It 'warns when a WebRTC update differs only in the fourth field' {
        $script:prerequisiteVersions.WebRTC = [version]'1.56.2603.10000'
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        $script:registerAfterInstall = $false
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly
        ($script:teamsMessages -join "`n") | Should -Match 'fourth field.*Windows Installer ignores'
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Detected WebRTC version .* older than MSI version'
    }

    It 'does not guess when an installed WebRTC revision is unavailable' {
        $script:prerequisiteVersions.WebRTC = [version]'1.56.2603'
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Cannot compare WebRTC revisions'
    }

    It 'skips unreadable MSI metadata when WebRTC exists' {
        $script:prerequisiteVersions.WebRTC = [version]'1.54.2408.19001'
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        Mock Get-WebRtcInstallerVersion { throw 'unreadable MSI' }
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Cannot compare WebRTC installer version'
    }

    It 'attempts installation for missing WebRTC with unreadable metadata' {
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        $prerequisites[2].Required = $true
        Mock Get-WebRtcInstallerVersion { throw 'unreadable MSI' }
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        Should -Invoke Start-Process -Times 1 -Exactly
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Cannot determine WebRTC installer version'
    }

    It 'handles a WebRTC install failure according to Required=<Required>' -TestCases @(
        @{ Required = $true }, @{ Required = $false }
    ) {
        param($Required)
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        $prerequisites[2].Required = $Required
        $script:installerExitCode = 1603
        $script:registerAfterInstall = $false
        if ($Required) { { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*exit code 1603*' }
        else {
            { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
            ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Optional WebRTC installation failed'
        }
    }

    It 'continues if an update fails and required WebRTC remains installed' {
        $script:prerequisiteVersions.WebRTC = [version]'1.54.2408.19001'
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        $prerequisites[2].Required = $true
        $script:installerExitCode = 1603
        $script:registerAfterInstall = $false
        Install-TeamsPrerequisites -Prerequisites $prerequisites
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebRTC update failed.*Continuing with detected version'
    }

    It 'handles a successful installer without WebRTC registration according to Required=<Required>' -TestCases @(
        @{ Required = $true }, @{ Required = $false }
    ) {
        param($Required)
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        $prerequisites[2].Required = $Required
        $script:registerAfterInstall = $false
        if ($Required) { { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*WebRTC*not detected*after installation*' }
        else {
            { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw
            ($script:teamsMessages -join "`n") | Should -Match 'WARNING: Optional WebRTC installation failed'
        }
    }

    It 'handles a lost WebRTC registration according to Required=<Required>' -TestCases @(
        @{ Required = $true }, @{ Required = $false }
    ) {
        param($Required)
        $script:prerequisiteVersions.WebRTC = [version]'1.54.2408.19001'
        $prerequisites[2].Path = 'C:\MsRdcWebRTCSvc.msi'
        $prerequisites[2].Required = $Required
        Mock Start-Process {
            $null = $script:prerequisiteVersions.Remove('WebRTC')
            [pscustomobject]@{ ExitCode = 1603 }
        }
        if ($Required) { { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Throw '*no machine-wide service is detected*' }
        else { { Install-TeamsPrerequisites -Prerequisites $prerequisites } | Should -Not -Throw }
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
            WebRtcSource = ''
        }
        $script:teamsDownloadClient | Add-Member -MemberType ScriptMethod -Name DownloadFile -Value {
            param($SourceUri, $Destination)
            $fileName = Split-Path $Destination -Leaf
            $this.Requests.Add($fileName)
            if ($fileName -in $this.FailedFiles) {
                Set-Content -LiteralPath $Destination -Value 'partial payload' -Encoding ASCII
                throw "Simulated missing blob: $fileName"
            }
            if ($fileName -eq 'MsRdcWebRTCSvc.msi' -and $this.WebRtcSource) {
                Copy-Item -LiteralPath $this.WebRtcSource -Destination $Destination
                return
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
        $script:teamsDownloadClient.Requests | Should -Contain 'WebView2.exe'
        $script:teamsDownloadClient.Requests | Should -Contain 'vc_redist.x64.exe'
        Test-Path (Join-Path $TestDrive 'Teams/MsRdcWebRTCSvc.msi') | Should -BeFalse
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebRTC'
    }

    It 'attempts the WebView2 download even when all runtimes are installed' {
        $script:prerequisiteVersions.WebRTC = [version]'1.56.2603.20001'
        . $downloadStage
        $script:teamsDownloadClient.Requests.Count | Should -Be 5
        $script:teamsDownloadClient.Requests | Should -Contain 'WebView2.exe'
        $script:teamsDownloadClient.Requests | Should -Contain 'vc_redist.x64.exe'
        $script:teamsDownloadClient.Requests | Should -Contain 'MsRdcWebRTCSvc.msi'
        ($script:teamsMessages -join "`n") | Should -Match 'Detected machine-wide WebView2 version 159\.0\.4402\.55 before attempting the installer download'
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'installs a successfully downloaded WebView2 payload when already present' {
        $script:teamsDownloadClient.FailedFiles = @('MsRdcWebRTCSvc.msi')
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        { . $downloadStage } | Should -Not -Throw
        $script:teamsDownloadClient.Requests | Should -Contain 'WebView2.exe'
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -like '*WebView2.exe' }
    }

    It 'updates installed VC++ using a successfully downloaded newer payload' {
        $script:prerequisiteVersions['VC++'] = [version]'14.40.33810.0'
        $script:teamsDownloadClient.FailedFiles = @('WebView2.exe', 'MsRdcWebRTCSvc.msi')
        Mock Get-Item {
            [pscustomobject]@{ Length = 42; VersionInfo = [pscustomobject]@{ FileVersion = '14.44.35211.0' } }
        } -ParameterFilter { $LiteralPath -like '*vc_redist.x64.exe' }
        Mock Start-Process {
            $script:prerequisiteVersions['VC++'] = [version]'14.44.35211.0'
            [pscustomobject]@{ ExitCode = 0 }
        }
        { . $downloadStage } | Should -Not -Throw
        $script:teamsDownloadClient.Requests | Should -Contain 'vc_redist.x64.exe'
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -like '*vc_redist.x64.exe' }
        ($script:teamsMessages -join "`n") | Should -Match 'Installed VC\+\+ version 14\.44\.35211\.0'
    }

    It 'updates installed WebRTC using a downloaded MSI and real MSI version metadata' {
        $script:prerequisiteVersions.WebRTC = [version]'1.54.2408.19001'
        $script:teamsDownloadClient.FailedFiles = @('WebView2.exe', 'vc_redist.x64.exe')
        $script:teamsDownloadClient.WebRtcSource = Join-Path $repoRoot 'deployments/shared/artifacts/MsRdcWebRTCSvc.msi'
        Mock Start-Process {
            $script:prerequisiteVersions.WebRTC = [version]'1.56.2603.20001'
            [pscustomobject]@{ ExitCode = 0 }
        }
        { . $downloadStage } | Should -Not -Throw
        $script:teamsDownloadClient.Requests | Should -Contain 'MsRdcWebRTCSvc.msi'
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'msiexec.exe' }
        ($script:teamsMessages -join "`n") | Should -Match 'WebRTC MSI product version: 1\.56\.2603\.20001'
    }

    It 'does not use a stale WebView2 payload after download fails' {
        $directory = Join-Path $TestDrive 'Teams'
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $directory 'WebView2.exe') -Value 'stale' -Encoding ASCII
        { . $downloadStage } | Should -Not -Throw
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebView2 installer is unavailable'
    }

    It 'does not use a stale VC++ payload after download fails' {
        $directory = Join-Path $TestDrive 'Teams'
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $directory 'vc_redist.x64.exe') -Value 'stale' -Encoding ASCII
        { . $downloadStage } | Should -Not -Throw
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: VC\+\+ installer is unavailable'
    }

    It 'does not use a stale WebRTC payload after download fails' {
        $directory = Join-Path $TestDrive 'Teams'
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $directory 'MsRdcWebRTCSvc.msi') -Value 'stale' -Encoding ASCII
        { . $downloadStage } | Should -Not -Throw
        Should -Invoke Start-Process -Times 0
        ($script:teamsMessages -join "`n") | Should -Match 'WARNING: WebRTC.*no installer payload'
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
        Should -Invoke Invoke-WebRequest -Times 2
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