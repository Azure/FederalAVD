BeforeDiscovery {
    $msiArtifactScripts = @(
        'customer-examples\artifacts\7-Zip\Deploy-7-Zip.ps1'
        'customer-examples\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1'
        'customer-examples\artifacts\DoD-InstallRoot\Deploy-InstallRoot.ps1'
        'customer-examples\artifacts\Google-Chrome-Enterprise\Deploy-GoogleChromeEnterprise.ps1'
        'customer-examples\artifacts\Microsoft-AVD-Multimedia-Redirection\Install-MicrosoftAVDMultimediaRedirection.ps1'
        'customer-examples\artifacts\Microsoft-AzCLI\Deploy-AzCLI.ps1'
        'customer-examples\artifacts\Microsoft-Edge-Enterprise\Deploy-MicrosoftEdgeEnterprise.ps1'
        'customer-examples\artifacts\PuTTY\Deploy-PuTTY.ps1'
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $msiArtifactScripts = @(
        'customer-examples\artifacts\7-Zip\Deploy-7-Zip.ps1'
        'customer-examples\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1'
        'customer-examples\artifacts\DoD-InstallRoot\Deploy-InstallRoot.ps1'
        'customer-examples\artifacts\Google-Chrome-Enterprise\Deploy-GoogleChromeEnterprise.ps1'
        'customer-examples\artifacts\Microsoft-AVD-Multimedia-Redirection\Install-MicrosoftAVDMultimediaRedirection.ps1'
        'customer-examples\artifacts\Microsoft-AzCLI\Deploy-AzCLI.ps1'
        'customer-examples\artifacts\Microsoft-Edge-Enterprise\Deploy-MicrosoftEdgeEnterprise.ps1'
        'customer-examples\artifacts\PuTTY\Deploy-PuTTY.ps1'
    )
}

Describe 'ArtifactDeployment script regression checks' {
    It 'validates Deploy-7-Zip' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $sourceScriptPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\artifacts\7-Zip\Deploy-7-Zip.ps1'

        $tokens = $null
        $parseErrors = $null
        $scriptAst = [Management.Automation.Language.Parser]::ParseFile(
            $sourceScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
        if ($parseErrors.Count -gt 0) {
            throw "Deploy-7-Zip.ps1 has $($parseErrors.Count) PowerShell parse error(s)."
        }
        if (Get-Content -LiteralPath $sourceScriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
            throw 'Deploy-7-Zip.ps1 contains non-ASCII content.'
        }

        $deploymentType = $scriptAst.ParamBlock.Parameters | Where-Object {
            $_.Name.VariablePath.UserPath -eq 'DeploymentType'
        }
        $allowedDeploymentTypes = @(
            $deploymentType.Attributes |
                Where-Object { $_.TypeName.FullName -eq 'ValidateSet' } |
                ForEach-Object { $_.PositionalArguments.SafeGetValue() }
        )
        if (($allowedDeploymentTypes -join ',') -ne 'Install,Uninstall') {
            throw "Unexpected DeploymentType values: $($allowedDeploymentTypes -join ',')"
        }

        $scriptText = Get-Content -LiteralPath $sourceScriptPath -Raw
        if (-not $scriptText.Contains('$_.PSChildName -match $ProductCodePattern') -or
            -not $scriptText.Contains("-ProductCodePattern '^\{[0-9A-Fa-f-]{36}\}$'") -or
            -not $scriptText.Contains('-WindowsInstaller')) {
            throw 'MSI uninstall does not require a GUID ProductCode registry subkey.'
        }
        if (-not $scriptText.Contains("-FilePath 'msiexec.exe'") -or
            -not $scriptText.Contains("-ArgumentListFormat = '/x {0} /qn /norestart'") -and
            -not $scriptText.Contains("`$ArgumentListFormat = '/x {0} /qn /norestart'")) {
            throw 'MSI uninstall does not invoke msiexec.exe with /x.'
        }

        $tempRoot = Join-Path -Path $env:TEMP -ChildPath "FederalAVD-7zip-test-$([guid]::NewGuid())"
        $originalSystemRoot = $env:SystemRoot

        try {
            $packagePath = Join-Path -Path $tempRoot -ChildPath 'package'
            New-Item -Path $packagePath -ItemType Directory -Force | Out-Null
            Copy-Item -LiteralPath $sourceScriptPath -Destination (Join-Path $packagePath 'Deploy-7-Zip.ps1')
            Set-Content -LiteralPath (Join-Path $packagePath '7z-installer.msi') -Value '' -Encoding ASCII

            $env:SystemRoot = $tempRoot
            $env:SUPPRESS_FILELOG = '1'
            $global:sevenZipProcessCalls = @()
            $global:sevenZipProductCode = '{00000000-0000-0000-0000-000000000001}'
            $global:sevenZipInstalled = $true

            function global:Start-Process {
                param (
                    [string]$FilePath,
                    [string]$ArgumentList,
                    [switch]$PassThru
                )

                $global:sevenZipProcessCalls += [pscustomobject]@{
                    FilePath = $FilePath
                    ArgumentList = $ArgumentList
                }
                $process = [pscustomobject]@{ ExitCode = 0 }
                $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($TimeoutMs) return $true }
                $process | Add-Member -MemberType ScriptMethod -Name Kill -Value { }
                return $process
            }

            function global:Test-Path {
                param (
                    [string]$LiteralPath,
                    [string]$Path,
                    [string]$PathType
                )

                $candidatePath = if ($LiteralPath) { $LiteralPath } else { $Path }
                if ($candidatePath -like 'Registry::*') { return $global:sevenZipInstalled }
                return Microsoft.PowerShell.Management\Test-Path -LiteralPath $candidatePath
            }

            function global:Get-ChildItem {
                param (
                    [string]$LiteralPath,
                    [string]$Path,
                    [string]$Filter,
                    [switch]$File,
                    [string]$ErrorAction
                )

                if ($LiteralPath -like 'Registry::*') {
                    return [pscustomobject]@{
                        PSPath = 'Registry::7-Zip-Test'
                        PSChildName = $global:sevenZipProductCode
                    }
                }

                $candidatePath = if ($LiteralPath) { $LiteralPath } else { $Path }
                Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $candidatePath -Filter $Filter -File:$File
            }

            function global:Get-ItemProperty {
                param (
                    [string]$LiteralPath,
                    [string]$ErrorAction
                )

                return [pscustomobject]@{ DisplayName = '7-Zip 26.00 (x64 edition)'; WindowsInstaller = 1 }
            }

            function global:Get-Process {
                return $null
            }

            $deployScriptPath = Join-Path $packagePath 'Deploy-7-Zip.ps1'
            & $deployScriptPath -DeploymentType Install
            if ($global:sevenZipProcessCalls.Count -ne 1 -or
                $global:sevenZipProcessCalls[0].ArgumentList -notlike "*/i *7z-installer.msi*") {
                throw 'A single renamed MSI was not selected for installation.'
            }

            Set-Content -LiteralPath (Join-Path $packagePath 'second-installer.msi') -Value '' -Encoding ASCII
            $global:sevenZipProcessCalls = @()
            $ambiguityError = $null
            try { & $deployScriptPath -DeploymentType Install } catch { $ambiguityError = $_ }
            if (-not $ambiguityError -or $ambiguityError.Exception.Message -notlike 'Expected one MSI installer*') {
                throw 'Multiple MSI installers did not stop installation with an ambiguity error.'
            }
            if ($global:sevenZipProcessCalls.Count -ne 0) { throw 'Installation started despite multiple MSI files.' }
            Remove-Item -LiteralPath (Join-Path $packagePath 'second-installer.msi')

            $global:sevenZipProcessCalls = @()
            & $deployScriptPath -DeploymentType Uninstall

            if ($global:sevenZipProcessCalls.Count -ne 1) {
                throw "Expected one MSI uninstall process, received $($global:sevenZipProcessCalls.Count)."
            }
            $msiUninstallCall = $global:sevenZipProcessCalls[0]
            if ($msiUninstallCall.FilePath -ne 'msiexec.exe' -or
                $msiUninstallCall.ArgumentList -ne "/x $global:sevenZipProductCode /qn /norestart") {
                throw "Unexpected MSI uninstall invocation: $($msiUninstallCall | ConvertTo-Json -Compress)"
            }

            $global:sevenZipInstalled = $false
            $global:sevenZipProcessCalls = @()
            & $deployScriptPath -DeploymentType Uninstall
            if ($global:sevenZipProcessCalls.Count -ne 0) {
                throw 'Missing MSI installation was not treated as an idempotent removal.'
            }
        }
        finally {
            Remove-Item function:\Start-Process -ErrorAction SilentlyContinue
            Remove-Item function:\Test-Path -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ChildItem -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ItemProperty -ErrorAction SilentlyContinue
            Remove-Item function:\Get-Process -ErrorAction SilentlyContinue
            Remove-Variable sevenZipProcessCalls -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable sevenZipProductCode -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable sevenZipInstalled -Scope Global -ErrorAction SilentlyContinue
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'validates Deploy-AdobeReaderDC' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $sourceScriptPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1'

        $tokens = $null
        $parseErrors = $null
        [Management.Automation.Language.Parser]::ParseFile(
            $sourceScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        ) | Out-Null
        if ($parseErrors.Count -gt 0) {
            throw "Deploy-AdobeReaderDC.ps1 has $($parseErrors.Count) PowerShell parse error(s)."
        }
        if (Get-Content -LiteralPath $sourceScriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
            throw 'Deploy-AdobeReaderDC.ps1 contains non-ASCII content.'
        }

        $tempRoot = Join-Path -Path $env:TEMP -ChildPath "FederalAVD-adobe-test-$([guid]::NewGuid())"
        $originalSystemRoot = $env:SystemRoot

        try {
            $packagePath = Join-Path -Path $tempRoot -ChildPath 'package'
            New-Item -Path $packagePath -ItemType Directory -Force | Out-Null
            Copy-Item -LiteralPath $sourceScriptPath -Destination (Join-Path $packagePath 'Deploy-AdobeReaderDC.ps1')
            Set-Content -LiteralPath (Join-Path $packagePath 'reader-current.exe') -Value '' -Encoding ASCII

            $env:SystemRoot = $tempRoot
            $env:SUPPRESS_FILELOG = '1'
            $global:adobeProcessCalls = @()
            $global:adobeUpdaterLookups = @()
            $global:adobeInstalledApplicationCount = 1

            function global:Test-Path {
                param (
                    [string]$LiteralPath,
                    [string]$Path,
                    [string]$PathType
                )

                $candidatePath = if ($LiteralPath) { $LiteralPath } else { $Path }
                if ($candidatePath -like 'Registry::*') {
                    return $global:adobeInstalledApplicationCount -gt 0
                }
                return Microsoft.PowerShell.Management\Test-Path -LiteralPath $candidatePath
            }

            function global:Get-ChildItem {
                param (
                    [string]$LiteralPath,
                    [string]$Filter,
                    [switch]$File,
                    [string]$ErrorAction
                )

                if ($LiteralPath -notlike 'Registry::*') {
                    return Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $LiteralPath -Filter $Filter -File
                }
                for ($index = 1; $index -le $global:adobeInstalledApplicationCount; $index++) {
                    [pscustomobject]@{
                        PSPath = "Registry::Adobe-Acrobat-Test-$index"
                        PSChildName = "{AC76BA86-7AD7-1033-7B44-AC0F074E410$($index - 1)}"
                    }
                }
            }

            function global:Get-ItemProperty {
                param (
                    [string]$LiteralPath,
                    [string]$ErrorAction
                )

                return [pscustomobject]@{
                    DisplayName = 'Adobe Acrobat (64-bit)'
                    Publisher = 'Adobe'
                    WindowsInstaller = 1
                }
            }

            function global:Get-Process {
                return $null
            }

            function global:Get-Service {
                param([string]$Name, [string]$ErrorAction)
                $global:adobeUpdaterLookups += $Name
                return $null
            }

            function global:Get-ScheduledTask {
                param([string]$TaskName, [string]$ErrorAction)
                $global:adobeUpdaterLookups += $TaskName
                return $null
            }

            function global:Start-Process {
                param (
                    [string]$FilePath,
                    [string]$ArgumentList,
                    [switch]$PassThru
                )

                $global:adobeProcessCalls += [pscustomobject]@{
                    FilePath = $FilePath
                    ArgumentList = $ArgumentList
                }
                $process = [pscustomobject]@{ ExitCode = 0 }
                $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($TimeoutMs) return $true }
                $process | Add-Member -MemberType ScriptMethod -Name Kill -Value { }
                return $process
            }

            $deployScriptPath = Join-Path $packagePath 'Deploy-AdobeReaderDC.ps1'
            & $deployScriptPath -DeploymentType Install

            if ($global:adobeProcessCalls.Count -ne 1) {
                throw "Expected one Adobe install process, received $($global:adobeProcessCalls.Count)."
            }
            $installCall = $global:adobeProcessCalls[0]
            if ($installCall.FilePath -ne (Join-Path $packagePath 'reader-current.exe') -or
                $installCall.ArgumentList -ne '-sfx_nu /sAll /rs /msi EULA_ACCEPT=YES ENABLE_CHROMEEXT=0 DISABLEDESKTOPSHORTCUT=1 UPDATE_MODE=0 DISABLE_ARM_SERVICE_INSTALL=1') {
                throw "Unexpected Adobe install invocation: $($installCall | ConvertTo-Json -Compress)"
            }
            if (($global:adobeUpdaterLookups -join ',') -ne 'AdobeARMservice,Adobe Acrobat Update Task*') {
                throw 'Default Adobe install did not check the updater service and tasks for cleanup.'
            }

            $global:adobeProcessCalls = @()
            $global:adobeUpdaterLookups = @()
            & $deployScriptPath -DeploymentType Install -DisableUpdates $false
            if ($global:adobeProcessCalls.Count -ne 1) {
                throw "Expected one update-enabled Adobe install process, received $($global:adobeProcessCalls.Count)."
            }
            $installCall = $global:adobeProcessCalls[0]
            if ($installCall.FilePath -ne (Join-Path $packagePath 'reader-current.exe') -or
                $installCall.ArgumentList -ne '-sfx_nu /sAll /rs /msi EULA_ACCEPT=YES ENABLE_CHROMEEXT=0 DISABLEDESKTOPSHORTCUT=1 UPDATE_MODE=3') {
                throw "Unexpected update-enabled Adobe install invocation: $($installCall | ConvertTo-Json -Compress)"
            }
            if ($global:adobeUpdaterLookups.Count -ne 0) {
                throw 'Update-enabled Adobe install attempted updater cleanup.'
            }

            Set-Content -LiteralPath (Join-Path $packagePath 'second-installer.exe') -Value '' -Encoding ASCII
            $global:adobeProcessCalls = @()
            $installerAmbiguityError = $null
            try { & $deployScriptPath -DeploymentType Install } catch { $installerAmbiguityError = $_ }
            if (-not $installerAmbiguityError -or $installerAmbiguityError.Exception.Message -notlike 'Expected one EXE installer*') {
                throw 'Multiple EXE installers did not stop installation with an ambiguity error.'
            }
            if ($global:adobeProcessCalls.Count -ne 0) { throw 'Installation started despite multiple EXE files.' }
            Remove-Item -LiteralPath (Join-Path $packagePath 'second-installer.exe')

            $global:adobeProcessCalls = @()
            & $deployScriptPath -DeploymentType Uninstall
            if ($global:adobeProcessCalls.Count -ne 1) {
                throw "Expected one Adobe uninstall process, received $($global:adobeProcessCalls.Count)."
            }
            $uninstallCall = $global:adobeProcessCalls[0]
            if ($uninstallCall.FilePath -ne 'msiexec.exe' -or
                $uninstallCall.ArgumentList -ne '/x {AC76BA86-7AD7-1033-7B44-AC0F074E4100} /qn /norestart') {
                throw "Unexpected Adobe uninstall invocation: $($uninstallCall | ConvertTo-Json -Compress)"
            }

            $global:adobeInstalledApplicationCount = 0
            $global:adobeProcessCalls = @()
            & $deployScriptPath -DeploymentType Uninstall
            if ($global:adobeProcessCalls.Count -ne 0) {
                throw 'Missing Adobe installation was not treated as an idempotent removal.'
            }

            $global:adobeInstalledApplicationCount = 2
            $ambiguityError = $null
            try {
                & $deployScriptPath -DeploymentType Uninstall
            }
            catch {
                $ambiguityError = $_
            }
            if (-not $ambiguityError -or $ambiguityError.Exception.Message -notlike 'Multiple MSI installations matched:*') {
                throw 'Multiple Adobe MSI registrations did not stop removal with an ambiguity error.'
            }
        }
        finally {
            Remove-Item function:\Test-Path -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ChildItem -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ItemProperty -ErrorAction SilentlyContinue
            Remove-Item function:\Get-Process -ErrorAction SilentlyContinue
            Remove-Item function:\Get-Service -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ScheduledTask -ErrorAction SilentlyContinue
            Remove-Item function:\Start-Process -ErrorAction SilentlyContinue
            Remove-Variable adobeProcessCalls -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable adobeUpdaterLookups -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable adobeInstalledApplicationCount -Scope Global -ErrorAction SilentlyContinue
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'validates Deploy-AzCLI' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $sourceScriptPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\artifacts\Microsoft-AzCLI\Deploy-AzCLI.ps1'

        $tokens = $null
        $parseErrors = $null
        [Management.Automation.Language.Parser]::ParseFile(
            $sourceScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        ) | Out-Null
        if ($parseErrors.Count -gt 0) {
            throw "Deploy-AzCLI.ps1 has $($parseErrors.Count) PowerShell parse error(s)."
        }
        if (Get-Content -LiteralPath $sourceScriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
            throw 'Deploy-AzCLI.ps1 contains non-ASCII content.'
        }

        $originalSystemRoot = $env:SystemRoot
        $env:SystemRoot = $env:TEMP
        $env:SUPPRESS_FILELOG = '1'
        $global:azCliProcessCalls = @()
        $global:azCliProductCode = '{00000000-0000-0000-0000-000000000002}'
        $nativeUninstallPath = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'

        try {
            function global:Test-Path {
                param (
                    [string]$LiteralPath,
                    [string]$Path,
                    [string]$ErrorAction,
                    [string]$ErrorVariable
                )

                $candidatePath = if ($LiteralPath) { $LiteralPath } else { $Path }
                return $candidatePath -eq $nativeUninstallPath
            }

            function global:Get-ChildItem {
                param (
                    [string]$LiteralPath,
                    [string]$ErrorAction,
                    [string]$ErrorVariable
                )

                return [pscustomobject]@{
                    PSPath = 'Registry::Azure-CLI-Test'
                    PSChildName = $global:azCliProductCode
                }
            }

            function global:Get-ItemProperty {
                param (
                    [string]$LiteralPath,
                    [string]$ErrorAction
                )

                return [pscustomobject]@{
                    DisplayName = 'Microsoft Azure CLI'
                    WindowsInstaller = 1
                    DisplayVersion = '2.77.0'
                    Publisher = 'Microsoft Corporation'
                    PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Test'
                    PSChildName = $global:azCliProductCode
                    UninstallString = "MsiExec.exe /X$global:azCliProductCode"
                    InstallSource = $null
                    InstallLocation = $null
                    InstallDate = $null
                }
            }

            function global:Start-Process {
                param (
                    [string]$FilePath,
                    [string]$ArgumentList,
                    [switch]$PassThru
                )

                $global:azCliProcessCalls += [pscustomobject]@{
                    FilePath = $FilePath
                    ArgumentList = $ArgumentList
                }
                $process = [pscustomobject]@{ ExitCode = 0 }
                $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($TimeoutMs) return $true }
                $process | Add-Member -MemberType ScriptMethod -Name Kill -Value { }
                return $process
            }

            . $sourceScriptPath -DeploymentType Uninstall

            if ($global:azCliProcessCalls.Count -ne 1) {
                $detectedApplication = Get-InstalledApplications -Name 'Microsoft Azure CLI'
                throw "Expected one Azure CLI uninstall process, received $($global:azCliProcessCalls.Count). Detected application: $($detectedApplication | ConvertTo-Json -Compress)"
            }
            $uninstallCall = $global:azCliProcessCalls[0]
            if ($uninstallCall.FilePath -ne 'msiexec.exe' -or
                $uninstallCall.ArgumentList -ne "/X $global:azCliProductCode /qn") {
                throw "Unexpected Azure CLI uninstall invocation: $($uninstallCall | ConvertTo-Json -Compress)"
            }
        }
        finally {
            Remove-Item function:\Test-Path -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ChildItem -ErrorAction SilentlyContinue
            Remove-Item function:\Get-ItemProperty -ErrorAction SilentlyContinue
            Remove-Item function:\Start-Process -ErrorAction SilentlyContinue
            Remove-Variable azCliProcessCalls -Scope Global -ErrorAction SilentlyContinue
            Remove-Variable azCliProductCode -Scope Global -ErrorAction SilentlyContinue
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
        }
    }

    It 'validates EXE application lifecycle' {
        $ErrorActionPreference = 'Stop'
        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $originalProgramFiles = $env:ProgramFiles
        $originalSystemRoot = $env:SystemRoot
        $tempRoot = Join-Path $env:TEMP "FederalAVD-exe-test-$([guid]::NewGuid())"

        function Test-ExeApplicationRemoval {
            param ([string]$ScriptPath, [string]$UninstallerRelativePath, [string]$Arguments)
            $uninstallerPath = Join-Path $env:ProgramFiles $UninstallerRelativePath
            New-Item -Path (Split-Path $uninstallerPath -Parent) -ItemType Directory -Force | Out-Null
            Set-Content -Path $uninstallerPath -Value '' -Encoding ASCII
            $global:exeTestCalls = @()
            try {
                function global:Start-Process {
                    param ([string]$FilePath, [string]$ArgumentList, [switch]$PassThru, [string]$ErrorAction)
                    $global:exeTestCalls += [pscustomobject]@{ FilePath = $FilePath; ArgumentList = $ArgumentList }
                    $process = [pscustomobject]@{ ExitCode = 0 }
                    $process | Add-Member ScriptMethod WaitForExit { param($TimeoutMs) return $true }
                    $process | Add-Member ScriptMethod Kill { }
                    return $process
                }
                & $ScriptPath -DeploymentType Uninstall
                if ($global:exeTestCalls.Count -ne 1) { throw "Expected one uninstall process for $ScriptPath." }
                if ($global:exeTestCalls[0].FilePath -ne $uninstallerPath -or $global:exeTestCalls[0].ArgumentList -ne $Arguments) {
                    throw "Unexpected uninstall invocation: $($global:exeTestCalls[0] | ConvertTo-Json -Compress)"
                }
                Remove-Item -LiteralPath $uninstallerPath -Force
                $global:exeTestCalls = @()
                & $ScriptPath -DeploymentType Uninstall
                if ($global:exeTestCalls.Count) { throw "$ScriptPath removal was not idempotent." }
            }
            finally {
                Remove-Item function:\Start-Process -ErrorAction SilentlyContinue
                Remove-Variable exeTestCalls -Scope Global -ErrorAction SilentlyContinue
            }
        }

        try {
            $env:ProgramFiles = Join-Path $tempRoot 'ProgramFiles'
            $env:SystemRoot = $tempRoot
            $env:SUPPRESS_FILELOG = '1'
            Test-ExeApplicationRemoval `
                -ScriptPath (Join-Path $repoRoot 'customer-examples\artifacts\Notepad-PlusPlus\Deploy-NotepadPlusPlus.ps1') `
                -UninstallerRelativePath 'Notepad++\uninstall.exe' `
                -Arguments '/S'
            Test-ExeApplicationRemoval `
                -ScriptPath (Join-Path $repoRoot 'customer-examples\artifacts\Microsoft-VSCode\Deploy-VSCode.ps1') `
                -UninstallerRelativePath 'Microsoft VS Code\unins000.exe' `
                -Arguments '/VERYSILENT /NORESTART'
            Test-ExeApplicationRemoval `
                -ScriptPath (Join-Path $repoRoot 'customer-examples\artifacts\Git-for-Windows\Deploy-GitforWindows.ps1') `
                -UninstallerRelativePath 'Git\unins000.exe' `
                -Arguments '/VERYSILENT /NORESTART'
        }
        finally {
            $env:ProgramFiles = $originalProgramFiles
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'validates Deploy-GoogleChromeEnterprise' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $sourceScriptPath = Join-Path $repoRoot 'customer-examples\artifacts\Google-Chrome-Enterprise\Deploy-GoogleChromeEnterprise.ps1'
        $tokens = $null
        $parseErrors = $null
        [Management.Automation.Language.Parser]::ParseFile($sourceScriptPath, [ref]$tokens, [ref]$parseErrors) | Out-Null
        if ($parseErrors.Count) { throw "Deploy-GoogleChromeEnterprise.ps1 has $($parseErrors.Count) parse error(s)." }
        if (Get-Content -LiteralPath $sourceScriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) { throw 'Chrome script contains non-ASCII content.' }

        $originalSystemRoot = $env:SystemRoot
        $env:SystemRoot = $env:TEMP
        $env:SUPPRESS_FILELOG = '1'
        $global:chromeInstalled = $true
        $global:chromeProcessCalls = @()
        $global:chromeProductCode = '{00000000-0000-0000-0000-000000000003}'

        try {
            function global:Test-Path {
                param ([string]$LiteralPath, [string]$Path, [string]$PathType)
                $candidatePath = if ($LiteralPath) { $LiteralPath } else { $Path }
                if ($candidatePath -like 'Registry::*') { return $global:chromeInstalled }
                return Microsoft.PowerShell.Management\Test-Path -LiteralPath $candidatePath
            }
            function global:Get-ChildItem {
                param ([string]$LiteralPath, [string]$ErrorAction)
                if ($LiteralPath -like '*Wow6432Node*') { return }
                [pscustomobject]@{ PSPath = 'Registry::Chrome-Test'; PSChildName = $global:chromeProductCode }
            }
            function global:Get-ItemProperty {
                param ([string]$LiteralPath, [string]$ErrorAction)
                [pscustomobject]@{ DisplayName = 'Google Chrome'; Publisher = 'Google LLC'; WindowsInstaller = 1 }
            }
            function global:Get-Process { return $null }
            function global:Start-Process {
                param ([string]$FilePath, [string]$ArgumentList, [switch]$PassThru)
                $global:chromeProcessCalls += [pscustomobject]@{ FilePath = $FilePath; ArgumentList = $ArgumentList }
                $process = [pscustomobject]@{ ExitCode = 0 }
                $process | Add-Member ScriptMethod WaitForExit { param($TimeoutMs) return $true }
                $process | Add-Member ScriptMethod Kill { }
                return $process
            }

            & $sourceScriptPath -DeploymentType Uninstall
            if ($global:chromeProcessCalls.Count -ne 1) { throw "Expected one Chrome uninstall, received $($global:chromeProcessCalls.Count)." }
            $call = $global:chromeProcessCalls[0]
            if ($call.FilePath -ne 'msiexec.exe' -or $call.ArgumentList -ne "/x $global:chromeProductCode /qn /norestart") {
                throw "Unexpected Chrome uninstall invocation: $($call | ConvertTo-Json -Compress)"
            }

            $global:chromeInstalled = $false
            $global:chromeProcessCalls = @()
            & $sourceScriptPath -DeploymentType Uninstall
            if ($global:chromeProcessCalls.Count) { throw 'Missing Chrome installation was not treated as an idempotent removal.' }
        }
        finally {
            Remove-Item function:\Test-Path, function:\Get-ChildItem, function:\Get-ItemProperty, function:\Get-Process, function:\Start-Process -ErrorAction SilentlyContinue
            Remove-Variable chromeInstalled, chromeProcessCalls, chromeProductCode -Scope Global -ErrorAction SilentlyContinue
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
        }
    }

    It 'validates MSI application lifecycle' {
        $ErrorActionPreference = 'Stop'
        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $originalSystemRoot = $env:SystemRoot
        $env:SystemRoot = $env:TEMP
        $env:SUPPRESS_FILELOG = '1'

        function Test-MsiApplicationRemoval {
            param (
                [string]$ScriptPath,
                [string]$DisplayName,
                [string]$Publisher,
                [string]$ProductCode
            )

            $global:msiTestInstalled = $true
            $global:msiTestDisplayName = $DisplayName
            $global:msiTestPublisher = $Publisher
            $global:msiTestProductCode = $ProductCode
            $global:msiTestProcessCalls = @()
            $global:msiTestExitCodes = @(1618, 0)
            $global:msiTestSleepCalls = @()
            try {
                function global:Test-Path {
                    param ([string]$LiteralPath, [string]$Path, [string]$PathType)
                    $candidatePath = if ($LiteralPath) { $LiteralPath } else { $Path }
                    if ($candidatePath -like 'Registry::*') { return $global:msiTestInstalled }
                    return Microsoft.PowerShell.Management\Test-Path -LiteralPath $candidatePath
                }
                function global:Get-ChildItem {
                    param ([string]$LiteralPath, [string]$ErrorAction)
                    if ($LiteralPath -like '*Wow6432Node*') { return }
                    [pscustomobject]@{ PSPath = 'Registry::Msi-App-Test'; PSChildName = $global:msiTestProductCode }
                }
                function global:Get-ItemProperty {
                    param ([string]$LiteralPath, [string]$ErrorAction)
                    [pscustomobject]@{ DisplayName = $global:msiTestDisplayName; Publisher = $global:msiTestPublisher; WindowsInstaller = 1 }
                }
                function global:Start-Process {
                    param ([string]$FilePath, [string]$ArgumentList, [switch]$PassThru)
                    $global:msiTestProcessCalls += [pscustomobject]@{ FilePath = $FilePath; ArgumentList = $ArgumentList }
                    $exitCode = $global:msiTestExitCodes[[math]::Min($global:msiTestProcessCalls.Count - 1, $global:msiTestExitCodes.Count - 1)]
                    $process = [pscustomobject]@{ ExitCode = $exitCode }
                    $process | Add-Member ScriptMethod WaitForExit { param($TimeoutMs) return $true }
                    $process | Add-Member ScriptMethod Kill { }
                    return $process
                }
                function global:Start-Sleep {
                    param ([int]$Seconds, [int]$Milliseconds)
                    $global:msiTestSleepCalls += if ($Seconds) { $Seconds } else { $Milliseconds / 1000 }
                }

                & $ScriptPath -DeploymentType Uninstall
                if ($global:msiTestProcessCalls.Count -ne 2) { throw "Expected $DisplayName to retry once after exit code 1618." }
                foreach ($call in $global:msiTestProcessCalls) {
                    if ($call.FilePath -ne 'msiexec.exe' -or $call.ArgumentList -ne "/x $ProductCode /qn /norestart") {
                        throw "Unexpected uninstall for $DisplayName`: $($call | ConvertTo-Json -Compress)"
                    }
                }
                if ($global:msiTestSleepCalls.Count -ne 1 -or $global:msiTestSleepCalls[0] -ne 30) {
                    throw "Expected one 30-second retry delay for $DisplayName."
                }

                $global:msiTestProcessCalls = @()
                $global:msiTestExitCodes = @(1618)
                $global:msiTestSleepCalls = @()
                $retryFailure = $null
                try {
                    & $ScriptPath -DeploymentType Uninstall
                }
                catch {
                    $retryFailure = $_
                }
                if (-not $retryFailure -or $retryFailure.Exception.Message -notmatch 'failed after 11 attempts with exit code 1618') {
                    throw "Expected bounded exit code 1618 retry failure for $DisplayName."
                }
                if ($global:msiTestProcessCalls.Count -ne 11 -or $global:msiTestSleepCalls.Count -ne 10) {
                    throw "Expected 11 attempts and 10 delays before failing $DisplayName."
                }

                $global:msiTestProcessCalls = @()
                $global:msiTestExitCodes = @(1639)
                $global:msiTestSleepCalls = @()
                $nonRetryableFailure = $null
                try {
                    & $ScriptPath -DeploymentType Uninstall
                }
                catch {
                    $nonRetryableFailure = $_
                }
                if (-not $nonRetryableFailure -or $nonRetryableFailure.Exception.Message -notmatch 'failed with exit code 1639') {
                    throw "Expected immediate non-retryable MSI failure for $DisplayName."
                }
                if ($global:msiTestProcessCalls.Count -ne 1 -or $global:msiTestSleepCalls.Count -ne 0) {
                    throw "Expected no retry or delay for non-1618 failure from $DisplayName."
                }

                $global:msiTestInstalled = $false
                $global:msiTestProcessCalls = @()
                & $ScriptPath -DeploymentType Uninstall
                if ($global:msiTestProcessCalls.Count) { throw "$DisplayName removal was not idempotent." }
            }
            finally {
                Remove-Item function:\Test-Path, function:\Get-ChildItem, function:\Get-ItemProperty, function:\Start-Process, function:\Start-Sleep -ErrorAction SilentlyContinue
                Remove-Variable msiTestInstalled, msiTestDisplayName, msiTestPublisher, msiTestProductCode, msiTestProcessCalls, msiTestExitCodes, msiTestSleepCalls -Scope Global -ErrorAction SilentlyContinue
            }
        }

        try {
            Test-MsiApplicationRemoval `
                -ScriptPath (Join-Path $repoRoot 'customer-examples\artifacts\PuTTY\Deploy-PuTTY.ps1') `
                -DisplayName 'PuTTY release 0.83 (64-bit)' `
                -Publisher 'Simon Tatham' `
                -ProductCode '{00000000-0000-0000-0000-000000000004}'
            Test-MsiApplicationRemoval `
                -ScriptPath (Join-Path $repoRoot 'customer-examples\artifacts\Microsoft-Edge-Enterprise\Deploy-MicrosoftEdgeEnterprise.ps1') `
                -DisplayName 'Microsoft Edge' `
                -Publisher 'Microsoft Corporation' `
                -ProductCode '{00000000-0000-0000-0000-000000000007}'
        }
        finally {
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
        }
    }

    It 'validates Deploy-PowerBIDesktop' {
        $ErrorActionPreference = 'Stop'
        $repoRoot = Split-Path $PSScriptRoot -Parent
        $scriptPath = Join-Path $repoRoot 'customer-examples\artifacts\Microsoft-Power-BI-Desktop\Deploy-PowerBIDesktop.ps1'
        $originalSystemRoot = $env:SystemRoot
        $env:SystemRoot = $env:TEMP
        $env:SUPPRESS_FILELOG = '1'
        $global:powerBiInstalled = $true
        $global:powerBiCalls = @()
        $global:powerBiUninstaller = Join-Path $env:TEMP 'Power BI Cache\setup.exe'
        try {
            function global:Test-Path {
                param ([string]$LiteralPath, [string]$Path, [string]$PathType)
                $candidate = if ($LiteralPath) { $LiteralPath } else { $Path }
                if ($candidate -like 'Registry::*') { return $global:powerBiInstalled }
                if ($candidate -eq $global:powerBiUninstaller) { return $true }
                return Microsoft.PowerShell.Management\Test-Path -LiteralPath $candidate
            }
            function global:Get-ChildItem {
                param ([string]$LiteralPath, [string]$ErrorAction)
                if ($LiteralPath -like '*Wow6432Node*') { return }
                [pscustomobject]@{ PSPath = 'Registry::Power-BI-Test' }
            }
            function global:Get-ItemProperty {
                param ([string]$LiteralPath, [string]$ErrorAction)
                [pscustomobject]@{
                    DisplayName = 'Microsoft Power BI Desktop (x64)'
                    Publisher = 'Microsoft Corporation'
                    QuietUninstallString = "`"$global:powerBiUninstaller`" -uninstall -quiet -norestart"
                }
            }
            function global:Start-Process {
                param ([string]$FilePath, [string]$ArgumentList, [switch]$PassThru)
                $global:powerBiCalls += [pscustomobject]@{ FilePath = $FilePath; ArgumentList = $ArgumentList }
                $process = [pscustomobject]@{ ExitCode = 0 }
                $process | Add-Member ScriptMethod WaitForExit { param($TimeoutMs) return $true }
                $process | Add-Member ScriptMethod Kill { }
                return $process
            }
            & $scriptPath -DeploymentType Uninstall
            if ($global:powerBiCalls.Count -ne 1 -or $global:powerBiCalls[0].FilePath -ne $global:powerBiUninstaller -or
                $global:powerBiCalls[0].ArgumentList -ne '-uninstall -quiet -norestart') {
                throw "Unexpected Power BI uninstall invocation: $($global:powerBiCalls | ConvertTo-Json -Compress)"
            }
            $global:powerBiInstalled = $false
            $global:powerBiCalls = @()
            & $scriptPath -DeploymentType Uninstall
            if ($global:powerBiCalls.Count) { throw 'Missing Power BI installation was not treated as success.' }
        }
        finally {
            Remove-Item function:\Test-Path, function:\Get-ChildItem, function:\Get-ItemProperty, function:\Start-Process -ErrorAction SilentlyContinue
            Remove-Variable powerBiInstalled, powerBiCalls, powerBiUninstaller -Scope Global -ErrorAction SilentlyContinue
            $env:SystemRoot = $originalSystemRoot
            $env:SUPPRESS_FILELOG = $null
        }
    }

    It 'validates Install-MicrosoftWSL2' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $artifactPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\artifacts\Microsoft-WSL2'
        $sourceScriptPath = Join-Path -Path $artifactPath -ChildPath 'Install-MicrosoftWSL2.ps1'
        $readmePath = Join-Path -Path $artifactPath -ChildPath 'README.md'
        $downloadsPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\parameters\imageManagement\downloads.json'

        $rootScripts = @(Get-ChildItem -LiteralPath $artifactPath -Filter '*.ps1' -File)
        if ($rootScripts.Count -ne 1) {
            throw "Microsoft-WSL2 must contain exactly one root PowerShell script; found $($rootScripts.Count)."
        }

        $tokens = $null
        $parseErrors = $null
        $scriptAst = [Management.Automation.Language.Parser]::ParseFile(
            $sourceScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
        if ($parseErrors.Count -gt 0) {
            throw "Install-MicrosoftWSL2.ps1 has $($parseErrors.Count) PowerShell parse error(s)."
        }
        if (Get-Content -LiteralPath $sourceScriptPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
            throw 'Install-MicrosoftWSL2.ps1 contains non-ASCII content.'
        }

        function Get-ValidateSetValues {
            param([Parameter(Mandatory = $true)][string]$ParameterName)

            $parameter = $scriptAst.ParamBlock.Parameters | Where-Object {
                $_.Name.VariablePath.UserPath -eq $ParameterName
            }
            if (-not $parameter) {
                throw "Parameter '$ParameterName' was not found."
            }

            return @(
                $parameter.Attributes |
                    Where-Object { $_.TypeName.FullName -eq 'ValidateSet' } |
                    ForEach-Object { $_.PositionalArguments.SafeGetValue() }
            )
        }

        $phases = Get-ValidateSetValues -ParameterName 'Phase'
        if (($phases -join ',') -ne 'EnablePlatform,ProvisionDistribution') {
            throw "Unexpected Phase values: $($phases -join ',')"
        }

        $distributions = Get-ValidateSetValues -ParameterName 'Distribution'
        $expectedDistributions = @('Ubuntu-24.04', 'Ubuntu-22.04', 'Debian', 'Kali-Linux', 'Rocky-Linux-9')
        if (($distributions -join ',') -ne ($expectedDistributions -join ',')) {
            throw "Unexpected Distribution values: $($distributions -join ',')"
        }

        $scriptText = Get-Content -LiteralPath $sourceScriptPath -Raw
        $requiredScriptText = @(
            "'Microsoft-Windows-Subsystem-Linux'",
            "'VirtualMachinePlatform'",
            "-Regions 'all'",
            "'WSL-x64.msi'",
            'DefaultVersion',
            'reg.exe ADD "HKCU\Software\Microsoft\Windows\CurrentVersion\Lxss"',
            'Get-AppxIdentityName',
            "Get-Command -Name 'wsl.exe'",
            "-SuccessExitCodes @(0, 1638, 3010)",
            'Install-WSLFileDistribution',
            '--install --from-file $imagePath --name $distributionName --no-launch',
            "-Filter '*.wsl'",
            'WSL\$Name',
            "-ChildPath 'Distribution.wsl'",
            "{882E5A8C-CC7D-43B5-AB9D-2EF10E6859D2}",
            "{CB23A9AC-6072-4DA4-96CF-91100CF5A176}",
            ".Replace('__DISTRIBUTION_NAME__', `$Name)",
            'Set-Content -LiteralPath $bootstrapPath -Value $bootstrap -Encoding ASCII',
            '-ArgumentList "`"$stagingDirectory`" /inheritance:r'
        )
        foreach ($requiredText in $requiredScriptText) {
            if (-not $scriptText.Contains($requiredText)) {
                throw "Install-MicrosoftWSL2.ps1 is missing required text: $requiredText"
            }
        }

        $bootstrapMatch = [regex]::Match($scriptText, '(?s)\$bootstrap\s*=\s*@''\r?\n(?<Content>.*?)\r?\n''@')
        if (-not $bootstrapMatch.Success) {
            throw 'The embedded Rocky Linux registration bootstrap was not found.'
        }
        $bootstrapTokens = $null
        $bootstrapParseErrors = $null
        [Management.Automation.Language.Parser]::ParseInput(
            $bootstrapMatch.Groups['Content'].Value,
            [ref]$bootstrapTokens,
            [ref]$bootstrapParseErrors
        ) | Out-Null
        if ($bootstrapParseErrors.Count -gt 0) {
            throw "The embedded Rocky Linux registration bootstrap has $($bootstrapParseErrors.Count) PowerShell parse error(s)."
        }

        $identityFunctionAst = $scriptAst.Find({
            param($ast)
            $ast -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $ast.Name -eq 'Get-AppxIdentityName'
        }, $true)
        if (-not $identityFunctionAst) {
            throw 'Get-AppxIdentityName function AST was not found.'
        }

        $identityTestRoot = Join-Path -Path $env:TEMP -ChildPath "FederalAVD-WSL2-identity-$([guid]::NewGuid())"
        try {
            $metadataPath = Join-Path -Path $identityTestRoot -ChildPath 'content\AppxMetadata'
            New-Item -Path $metadataPath -ItemType Directory -Force | Out-Null
            $manifestPath = Join-Path -Path $metadataPath -ChildPath 'AppxBundleManifest.xml'
            @'
<?xml version="1.0" encoding="utf-8"?>
<Bundle xmlns="http://schemas.microsoft.com/appx/2013/bundle">
  <Identity Name="FederalAVD.WSL2.TestDistribution" Publisher="CN=FederalAVD" Version="1.0.0.0" />
</Bundle>
'@ | Set-Content -LiteralPath $manifestPath -Encoding UTF8
            $testPackagePath = Join-Path -Path $identityTestRoot -ChildPath 'TestDistribution.AppxBundle'
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::CreateFromDirectory(
                (Join-Path -Path $identityTestRoot -ChildPath 'content'),
                $testPackagePath
            )

            Invoke-Expression $identityFunctionAst.Extent.Text
            $actualIdentity = Get-AppxIdentityName -PackagePath $testPackagePath
            if ($actualIdentity -ne 'FederalAVD.WSL2.TestDistribution') {
                throw "Unexpected AppX identity '$actualIdentity'."
            }
        }
        finally {
            Remove-Item function:\Get-AppxIdentityName -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $identityTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }

        $downloads = Get-Content -LiteralPath $downloadsPath -Raw | ConvertFrom-Json
        $downloadExpectations = @{
            MicrosoftWSL2 = @('WSL-x64.msi', 'Microsoft-WSL2')
            WSLUbuntu2404 = @('Ubuntu-24.04.AppxBundle', 'Microsoft-WSL2\DistributionPackages\Ubuntu-24.04')
            WSLUbuntu2204 = @('Ubuntu-22.04.AppxBundle', 'Microsoft-WSL2\DistributionPackages\Ubuntu-22.04')
            WSLDebian = @('Debian.AppxBundle', 'Microsoft-WSL2\DistributionPackages\Debian')
            WSLKaliLinux = @('Kali-Linux.AppxBundle', 'Microsoft-WSL2\DistributionPackages\Kali-Linux')
            WSLRockyLinux9 = @('Rocky-9-WSL-Base.latest.x86_64.wsl', 'Microsoft-WSL2\DistributionPackages\Rocky-Linux-9')
        }
        foreach ($entryName in $downloadExpectations.Keys) {
            $entry = $downloads.$entryName
            if (-not $entry) {
                throw "downloads.json is missing '$entryName'."
            }

            $expectedFileName = $downloadExpectations[$entryName][0]
            $expectedFolder = $downloadExpectations[$entryName][1]
            if ($entry.DestinationFileName -ne $expectedFileName) {
                throw "'$entryName' has unexpected DestinationFileName '$($entry.DestinationFileName)'."
            }
            if (@($entry.DestinationFolders) -notcontains $expectedFolder) {
                throw "'$entryName' does not target '$expectedFolder'."
            }
        }

        $readmeText = Get-Content -LiteralPath $readmePath -Raw
        foreach ($requiredText in @('"restart": true', 'FSLogix Profile Container', 'Windows 11 Enterprise multi-session', 'Per-user boundary', 'WSLRockyLinux9', 'wsl.exe --install --from-file', '.CHECKSUM')) {
            if (-not $readmeText.Contains($requiredText)) {
                throw "Microsoft-WSL2 README is missing required guidance: $requiredText"
            }
        }
    }
}




Describe 'MSI exit code 1618 handling' {
    It 'retries only after MSI reports contention in <_>' -ForEach $msiArtifactScripts {
        $relativePath = $_
        $content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw

        $content | Should -Not -Match 'Wait-MsiexecIdle'
        $content | Should -Match 'function Invoke-MsiProcess'
        $content | Should -Match '\$process\.ExitCode -ne 1618'
        $content | Should -Match '\[int\]\$MaxAttempts = 11'
        $content | Should -Match '\[int\]\$RetryDelaySeconds = 30'
        $content | Should -Match 'Start-Sleep -Seconds \$RetryDelaySeconds'
    }
    It 'does not wait for MSI before running the VS Code EXE installer' {
        $vscodeScript = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\artifacts\Microsoft-VSCode\Deploy-VSCode.ps1') -Raw
        $vscodeScript | Should -Not -Match 'Wait-MsiexecIdle|Invoke-MsiProcess'
    }

    It 'does not combine the equivalent quiet and qn options' {
        $artifactScripts = Get-ChildItem -LiteralPath (Join-Path $repoRoot 'customer-examples\artifacts') -Filter '*.ps1' -File -Recurse
        foreach ($artifactScript in $artifactScripts) {
            $content = Get-Content -LiteralPath $artifactScript.FullName -Raw
            $content | Should -Not -Match '(?i)/quiet\s+/qn|/qn\s+/quiet'
        }
    }
}

Describe 'InstallRoot MSI application lifecycle' {
    BeforeAll {
        $artifactPath = Join-Path $repoRoot 'customer-examples\artifacts\DoD-InstallRoot'
        $scriptPath = Join-Path $artifactPath 'Deploy-InstallRoot.ps1'
        $content = Get-Content -LiteralPath $scriptPath -Raw
    }

    It 'uses one Deploy entry point' {
        @(Get-ChildItem -LiteralPath $artifactPath -Filter '*.ps1' -File).Count | Should -Be 1
        Test-Path -LiteralPath $scriptPath | Should -Be $true
    }

    It 'exposes install and uninstall deployment types' {
        $content | Should -Match "\[ValidateSet\('Install', 'Uninstall'\)\]"
        $content | Should -Match "\[string\]\`$DeploymentType = 'Install'"
        $content | Should -Match "\`$DeploymentType -eq 'Uninstall'"
    }

    It 'uses configurable success codes for install and uninstall' {
        $content | Should -Match '\[int\[\]\]\$SuccessExitCodes = @\(0, 3010\)'
        $content | Should -Match 'Remove-MsiApplications -Applications \$applications -SuccessExitCodes \$SuccessExitCodes'
        $content | Should -Match '\$installer\.ExitCode -in \$SuccessExitCodes'
    }
}

Describe 'DoD STIG local user logon rights' {
    BeforeAll {
        $stigScriptPath = Join-Path $repoRoot 'customer-examples\artifacts\DoD-STIGs\Apply-STIGsAVD.ps1'
        $tokens = $null
        $parseErrors = $null
        $syntaxTree = [System.Management.Automation.Language.Parser]::ParseFile(
            $stigScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
        if ($parseErrors.Count -gt 0) {
            throw "Apply-STIGsAVD.ps1 has parser errors: $($parseErrors.Message -join '; ')"
        }
        foreach ($functionName in @(
            'Set-ExistingPrivilegeRight'
            'Remove-PrivilegeRightPrincipals'
            'Update-PrivilegeRightPlaceholders'
            'Get-StigVersionMap'
            'Get-OperatingSystemContext'
            'Get-GpoBackupDisplayName'
            'Get-ApplicableGpoFolders'
        )) {
            $functionDefinition = $syntaxTree.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                    $node.Name -eq $functionName
            }, $true)
            if (-not $functionDefinition) {
                throw "STIG helper function '$functionName' was not found."
            }
            Invoke-Expression $functionDefinition.Extent.Text
        }
        $stigScriptContent = Get-Content -LiteralPath $stigScriptPath -Raw
    }

    AfterAll {
        Remove-Item function:\Set-ExistingPrivilegeRight -ErrorAction SilentlyContinue
        Remove-Item function:\Remove-PrivilegeRightPrincipals -ErrorAction SilentlyContinue
        Remove-Item function:\Update-PrivilegeRightPlaceholders -ErrorAction SilentlyContinue
        Remove-Item function:\Get-StigVersionMap -ErrorAction SilentlyContinue
        Remove-Item function:\Get-OperatingSystemContext -ErrorAction SilentlyContinue
        Remove-Item function:\Get-GpoBackupDisplayName -ErrorAction SilentlyContinue
        Remove-Item function:\Get-ApplicableGpoFolders -ErrorAction SilentlyContinue
    }

    It 'leaves the RDS allow right unchanged when the Windows 11 v2r8 STIG omits it' {
        $content = @(
            '[Unicode]'
            'Unicode=yes'
            '[Privilege Rights]'
            'SeInteractiveLogonRight = *S-1-5-32-545,*S-1-5-32-544'
            'SeDenyRemoteInteractiveLogonRight = *S-1-5-32-546,*S-1-5-113'
        )

        $updated = @(Set-ExistingPrivilegeRight -Content $content -Name 'SeRemoteInteractiveLogonRight' -Principals @('*S-1-5-32-555', '*S-1-5-32-544'))

        @($updated | Where-Object { $_ -like 'SeRemoteInteractiveLogonRight*' }).Count | Should -Be 0
        ($updated -join "`n") | Should -Be ($content -join "`n")
    }

    It 'updates an RDS allow right when the STIG defines it' {
        $content = @(
            '[Privilege Rights]'
            'SeRemoteInteractiveLogonRight = *S-1-5-32-544'
        )

        $updated = @(Set-ExistingPrivilegeRight -Content $content -Name 'SeRemoteInteractiveLogonRight' -Principals @('*S-1-5-32-555', '*S-1-5-32-544'))

        ($updated -contains 'SeRemoteInteractiveLogonRight = *S-1-5-32-555,*S-1-5-32-544') | Should -Be $true
    }

    It 'does not create any allow or deny right omitted by the STIG' {
        $content = @(
            '[Unicode]'
            'Unicode=yes'
            '[Privilege Rights]'
            'SeBackupPrivilege = *S-1-5-32-544'
        )

        $updated = @(Set-ExistingPrivilegeRight -Content $content -Name 'SeInteractiveLogonRight' -Principals @('*S-1-5-32-545', '*S-1-5-32-544'))
        $updated = @(Remove-PrivilegeRightPrincipals -Content $updated -Name 'SeDenyInteractiveLogonRight' -Principals @('*S-1-5-113', '*S-1-5-114'))

        ($updated -join "`n") | Should -Be ($content -join "`n")
    }

    It 'removes both local-account deny SIDs while preserving other deny principals' {
        $content = @(
            '[Privilege Rights]'
            'SeDenyInteractiveLogonRight = *S-1-5-113,*S-1-5-32-546,*S-1-5-114'
            'SeDenyRemoteInteractiveLogonRight = Domain Admins,*S-1-5-32-546,*S-1-5-113,*S-1-5-114'
        )

        foreach ($denyRight in @('SeDenyInteractiveLogonRight', 'SeDenyRemoteInteractiveLogonRight')) {
            $content = @(Remove-PrivilegeRightPrincipals -Content $content -Name $denyRight -Principals @('*S-1-5-113', '*S-1-5-114'))
        }

        ($content -join "`n") | Should -Not -Match 'S-1-5-11(3|4)'
        ($content -contains 'SeDenyInteractiveLogonRight = *S-1-5-32-546') | Should -Be $true
        ($content -contains 'SeDenyRemoteInteractiveLogonRight = Domain Admins,*S-1-5-32-546') | Should -Be $true
    }

    It 'replaces domain administrator placeholders as exact principals on domain-joined hosts' {
        $content = @(
            '[Privilege Rights]'
            'SeDenyNetworkLogonRight = ADD YOUR DOMAIN ADMINS,ADD YOUR ENTERPRISE ADMINS,*S-1-5-32-546,*S-1-5-113'
        )

        $updated = @(Update-PrivilegeRightPlaceholders -Content $content -DomainJoined $true)

        ($updated -contains 'SeDenyNetworkLogonRight = Domain Admins,Enterprise Admins,*S-1-5-32-546,*S-1-5-113') | Should -Be $true
        ($updated -join "`n") | Should -Not -Match 'ADD YOUR'
    }

    It 'removes only domain administrator placeholder principals on workgroup hosts' {
        $content = @(
            '[Privilege Rights]'
            'SeDenyNetworkLogonRight = ADD YOUR DOMAIN ADMINS,ADD YOUR ENTERPRISE ADMINS,*S-1-5-32-546,*S-1-5-113'
            'SeDenyBatchLogonRight = ADD YOUR DOMAIN ADMINS,ADD YOUR ENTERPRISE ADMINS'
        )

        $updated = @(Update-PrivilegeRightPlaceholders -Content $content -DomainJoined $false)

        ($updated -contains 'SeDenyNetworkLogonRight = *S-1-5-32-546,*S-1-5-113') | Should -Be $true
        ($updated -contains 'SeDenyBatchLogonRight = ') | Should -Be $true
        ($updated -join "`n") | Should -Not -Match 'ADD YOUR'
    }

    It 'derives an individual registry value and release from each STIG folder name' {
        $versions = Get-StigVersionMap -FolderName @(
            'DoD Windows 11 v2r8'
            'DoD Microsoft Edge v2r5'
            'DoD Google Chrome V2R11'
            'DoD WinSvr 2022 MS and DC v2r9'
        )

        $versions.Count | Should -Be 4
        $versions['DoD Windows 11'] | Should -Be 'v2r8'
        $versions['DoD Microsoft Edge'] | Should -Be 'v2r5'
        $versions['DoD Google Chrome'] | Should -Be 'v2r11'
        $versions['DoD WinSvr 2022 MS'] | Should -Be 'v2r9'
    }

    It 'rejects an applicable STIG folder without a release suffix' {
        $versionError = $null
        Try { Get-StigVersionMap -FolderName 'DoD Windows 11' } Catch { $versionError = $_ }

        ($null -ne $versionError) | Should -Be $true
        $versionError.Exception.Message | Should -Match 'Unable to determine the STIG name and version'
    }

    It 'permits local users through RDS without changing console interactive logon rights' {
        $stigScriptContent | Should -Match "\[Alias\('AllowLocalUserLogon'\)\]"
        $stigScriptContent | Should -Match '(?m)^\s*\[switch\]\$AllowLocalUserRemoteInteractiveLogon\s*$'
        $stigScriptContent | Should -Match "Remove-PrivilegeRightPrincipals -Content \`$Content -Name 'SeDenyRemoteInteractiveLogonRight'"
        $stigScriptContent | Should -Not -Match "Set-ExistingPrivilegeRight -Content \`$Content -Name 'SeInteractiveLogonRight'"
        $stigScriptContent | Should -Not -Match "Remove-PrivilegeRightPrincipals -Content \`$Content -Name 'SeDenyInteractiveLogonRight'"
        $stigScriptContent | Should -Match 'Local console interactive logon rights remain unchanged'
    }

    It 'keeps local interactive logon separate from execution-profile compatibility' {
        $stigScriptContent | Should -Match "\[ValidateSet\('ZeroTrustImageBuild', 'Packer', 'AzureVMImageBuilder', 'SessionHost'\)\]"
        $stigScriptContent | Should -Match "\[string\]\`$ExecutionProfile = 'ZeroTrustImageBuild'"
        $stigScriptContent | Should -Match '(?m)^\s*\[switch\]\$AllowLocalUserRemoteInteractiveLogon\s*$'
        $stigScriptContent | Should -Match "If \(\`$ExecutionProfile -in @\('Packer', 'AzureVMImageBuilder'\)\) \{[\s\S]*?SeDenyNetworkLogonRight"
    }

    It 'supports domain-oriented final policy without pretending unresolved domain principals exist' {
        $stigScriptContent | Should -Match '(?m)^\s*\[switch\]\$OverrideDomainJoin'
        $stigScriptContent | Should -Match '\$EffectiveDomainJoined = \$DetectedDomainJoined -or \$OverrideDomainJoin'
        $stigScriptContent | Should -Match 'Update-PrivilegeRightPlaceholders -Content \$Content -DomainJoined \$DetectedDomainJoined'
        $stigScriptContent | Should -Match 'domain principals cannot be resolved until the system joins a domain'
    }

    It 'preserves Packer WinRM network logon and its administrative token' {
        $stigScriptContent | Should -Match "Remove-PrivilegeRightPrincipals -Content \`$Content -Name 'SeDenyNetworkLogonRight'"
        $stigScriptContent | Should -Match "RegistryValue 'LocalAccountTokenFilterPolicy'[\s\S]*?-RegistryData '1'"
        $stigScriptContent | Should -Not -Match "RegistryValue 'AllowBasic' -Delete"
    }

    It 'preserves AIB WinRM transport and installs its deprovisioning override' {
        $stigScriptContent | Should -Match "If \(\`$ExecutionProfile -eq 'AzureVMImageBuilder'\) \{[\s\S]*?RegistryValue 'AllowBasic'[\s\S]*?-RegistryData '1'"
        $stigScriptContent | Should -Match "Copy-Item -LiteralPath \`$aibDeprovisioningSource -Destination 'C:\\DeprovisioningScript\.ps1' -Force"
        $stigScriptContent | Should -Match 'AzureVMImageBuilder\.state'
    }

    It 'provides a final Packer provisioner that restores policy and runs Sysprep' {
        $packerFinalizerPath = Join-Path (Split-Path -Path $stigScriptPath -Parent) 'packer\Finalize-STIGsForPacker.ps1'
        Test-Path -LiteralPath $packerFinalizerPath -PathType Leaf | Should -Be $true

        $packerFinalizerContent = Get-Content -LiteralPath $packerFinalizerPath -Raw
        $packerFinalizerContent | Should -Match "RegistryValue 'LocalAccountTokenFilterPolicy'[\s\S]*?-RegistryData '0'"
        $packerFinalizerContent | Should -Match "RegistryValue 'AllowBasic'[\s\S]*?-RegistryData '0'"
        $packerFinalizerContent | Should -Match "'\*S-1-5-113' \+ '\*S-1-5-114'"
        $packerFinalizerContent | Should -Match '/oobe /generalize /quiet /quit /mode:vm'
        $packerFinalizerContent | Should -Match 'IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE'
    }

    It 'provides an AIB deprovisioning override that restores policy before Sysprep' {
        $aibDeprovisioningPath = Join-Path (Split-Path -Path $stigScriptPath -Parent) 'azure-vm-image-builder\DeprovisioningScript.ps1'
        Test-Path -LiteralPath $aibDeprovisioningPath -PathType Leaf | Should -Be $true

        $aibDeprovisioningContent = Get-Content -LiteralPath $aibDeprovisioningPath -Raw
        $aibDeprovisioningContent | Should -Match "RegistryValue 'LocalAccountTokenFilterPolicy'[\s\S]*?-RegistryData '0'"
        $aibDeprovisioningContent | Should -Match "RegistryValue 'AllowBasic'[\s\S]*?-RegistryData '0'"
        $aibDeprovisioningContent | Should -Match "'\*S-1-5-113' \+ '\*S-1-5-114'"
        $aibDeprovisioningContent | Should -Match '/oobe /generalize /quiet /quit /mode:vm'
        $aibDeprovisioningContent | Should -Match 'IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE'
    }

    It 'preserves local firewall rules for workgroup systems and WinRM-based builders' {
        $stigScriptContent | Should -Match "If \(\`$ExecutionProfile -in @\('Packer', 'AzureVMImageBuilder'\) -or -not \`$EffectiveDomainJoined\)"
        ([regex]::Matches($stigScriptContent, "RegistryValue 'AllowLocalPolicyMerge' -Delete")).Count | Should -Be 3
    }

    It 'classifies SKU 175 as Windows client even when ProductType is 3' {
        $context = Get-OperatingSystemContext -OperatingSystem ([pscustomobject]@{
            Caption = 'Microsoft Windows 11 Enterprise multi-session'
            ProductType = 3
            OperatingSystemSKU = 175
        })

        $context.Family | Should -Be 'Client'
        $context.Release | Should -Be '11'
        $context.StigFolderPattern | Should -Be '^DoD Windows 11 v\d+r\d+$'
    }

    It 'classifies supported ProductType 3 server releases as Windows Server' {
        foreach ($release in '2022', '2025') {
            $context = Get-OperatingSystemContext -OperatingSystem ([pscustomobject]@{
                Caption = "Microsoft Windows Server $release Datacenter"
                ProductType = 3
                OperatingSystemSKU = 8
            })

            $context.Family | Should -Be 'Server'
            $context.Release | Should -Be $release
            $context.StigFolderPattern | Should -Be "^DoD WinSvr $release MS and DC v\d+r\d+$"
        }
    }

    It 'rejects domain controllers and sunsetting or unsupported server releases' {
        $domainControllerError = $null
        Try {
            Get-OperatingSystemContext -OperatingSystem ([pscustomobject]@{
                Caption = 'Microsoft Windows Server 2022 Datacenter'
                ProductType = 2
                OperatingSystemSKU = 8
            })
        }
        Catch { $domainControllerError = $_ }

        $domainControllerError.Exception.Message | Should -Match 'Domain controllers must not be used'
        foreach ($release in '2012 R2', '2016', '2019') {
            $unsupportedServerError = $null
            Try {
                Get-OperatingSystemContext -OperatingSystem ([pscustomobject]@{
                    Caption = "Microsoft Windows Server $release Datacenter"
                    ProductType = 3
                    OperatingSystemSKU = 8
                })
            }
            Catch { $unsupportedServerError = $_ }

            $unsupportedServerError.Exception.Message | Should -Match 'Supported releases are 2022 and 2025'
        }
    }

    It 'selects only Member Server GPO backups from a mixed server package' {
        $tempRoot = Join-Path $env:TEMP "FederalAVD-stig-gpo-test-$([guid]::NewGuid())"
        Try {
            $stigFolderPath = Join-Path $tempRoot 'DoD WinSvr 2022 MS and DC v2r9'
            $gpoRoot = Join-Path $stigFolderPath 'GPOs'
            foreach ($gpo in @(
                @{ Folder = 'ms-comp'; Name = 'DoD WinSvr 2022 MS STIG Comp v2r9' }
                @{ Folder = 'ms-user'; Name = 'DoD WinSvr 2022 MS STIG User v2r9' }
                @{ Folder = 'dc-comp'; Name = 'DoD WinSvr 2022 DC STIG Comp v2r9' }
            )) {
                $path = Join-Path $gpoRoot $gpo.Folder
                New-Item -Path $path -ItemType Directory -Force | Out-Null
                $backup = "<GroupPolicyBackupScheme><GroupPolicyObject><GroupPolicyCoreSettings><DisplayName>$($gpo.Name)</DisplayName></GroupPolicyCoreSettings></GroupPolicyObject></GroupPolicyBackupScheme>"
                Set-Content -LiteralPath (Join-Path $path 'Backup.xml') -Value $backup -Encoding ASCII
            }

            $selected = @(Get-ApplicableGpoFolders `
                -StigFolder (Get-Item $stigFolderPath) `
                -OperatingSystemFamily Server `
                -OperatingSystemRelease '2022')

            $selected.Count | Should -Be 2
            ($selected -join "`n") | Should -Match 'ms-comp'
            ($selected -join "`n") | Should -Match 'ms-user'
            ($selected -join "`n") | Should -Not -Match 'dc-comp'
        }
        Finally {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'DoD STIG image build safety' {
    BeforeAll {
        $stigScriptPath = Join-Path $repoRoot 'customer-examples\artifacts\DoD-STIGs\Apply-STIGsAVD.ps1'
        $stigScriptContent = Get-Content -LiteralPath $stigScriptPath -Raw
    }

    It 'uses SKU-aware OS classification and supports current AVD Windows Server releases' {
        $stigScriptContent | Should -Match '\$enterpriseMultiSessionSku = 175'
        $stigScriptContent | Should -Match '\$operatingSystemSku -eq \$enterpriseMultiSessionSku -or \$productType -eq 1'
        $stigScriptContent | Should -Match "Windows Server \(2022\|2025\)"
        $stigScriptContent | Should -Not -Match "Windows Server \(2016\|2019"
        $stigScriptContent | Should -Match 'Domain controllers must not be used as Azure Virtual Desktop session hosts'
    }

    It 'cleans stale temporary content and always removes the workspace' {
        $stigScriptContent | Should -Match "Try \{[\s\S]*?Removing stale temporary content"
        $stigScriptContent | Should -Match "Finally \{[\s\S]*?Remove-Item -LiteralPath \`$Script:TempDir -Recurse -Force -ErrorAction Stop"
        ([regex]::Matches($stigScriptContent, 'Expand-Archive -Path')).Count | Should -Be 2
    }

    It 'fails when required compliance remediations fail' {
        $stigScriptContent | Should -Match "Disable-WindowsOptionalFeature[\s\S]*?-ErrorAction Stop"
        $stigScriptContent | Should -Match "Remove-WindowsCapability[\s\S]*?-ErrorAction Stop"
        $stigScriptContent | Should -Match "Uninstall-WindowsFeature -Name \`$FeatureName -Restart:\`$false -ErrorAction Stop"
        $stigScriptContent | Should -Match "If \(-not \`$result.Success\)"
        $stigScriptContent | Should -Match "Stop-Service \`$Service -Force -ErrorAction Stop"
        $stigScriptContent | Should -Match "Remove-AppxProvisionedPackage[\s\S]*?-ErrorAction Stop"
        $stigScriptContent | Should -Match "Remove-AppxPackage[\s\S]*?-ErrorAction Stop"
        $stigScriptContent | Should -Match 'throw "gpupdate\.exe failed with exit code'
    }

    It 'resets all PortProxy rules and validates the native exit code' {
        $stigScriptContent | Should -Match "-ArgumentList 'interface portproxy reset'"
        $stigScriptContent | Should -Match 'if \(\$netsh.ExitCode -ne 0\)'
        $stigScriptContent | Should -Not -Match 'cmd /c netsh interface portproxy show all'
    }

    It 'uses individual folder-derived STIG versions for registry evidence' {
        $stigScriptContent | Should -Match 'Get-StigVersionMap -FolderName @\(\$ApplicableFolders\.Name\)'
        $stigScriptContent | Should -Match 'New-ItemProperty -Path \$registryPath -Name \$stigName -PropertyType String -Value \$appliedVersion'
        $stigScriptContent | Should -Match 'Remove-ItemProperty -Path \$registryPath -Name ''Version'''
        $stigScriptContent | Should -Not -Match '\$registryValueName'
    }

    It 'does not expose obsolete version or destructive policy-reset interfaces' {
        $stigScriptContent | Should -Not -Match '(?m)^\s*\[string\]\$Version\b'
        $stigScriptContent | Should -Not -Match '(?m)^\.PARAMETER Version\s*$'
        $stigScriptContent | Should -Not -Match '(?m)^Function Reset-LocalPolicy\s*\{'
    }

    It 'selects server GPOs by Backup.xml display name and separates client remediations' {
        $stigScriptContent | Should -Match 'Get-GpoBackupDisplayName -GpoFolder \$gpoFolder\.FullName'
        $stigScriptContent | Should -Match "DC STIG "
        $stigScriptContent | Should -Match "MS STIG \(Comp\|User\)"
        $stigScriptContent | Should -Match 'If \(\$isWindowsClient\) \{[\s\S]*?V-253289[\s\S]*?V-253340'
        $stigScriptContent | Should -Match 'Applying Windows Server \$osVersion supplemental STIG remediations'
    }

    It 'removes prohibited Server features with release-specific V-IDs' {
        foreach ($feature in 'Simple-TCPIP', 'Telnet-Client', 'TFTP-Client', 'FS-SMB1', 'PowerShell-v2') {
            $stigScriptContent | Should -Match ([regex]::Escape("'$feature'"))
        }
        foreach ($stigId in 'V-254272', 'V-254273', 'V-254274', 'V-254275', 'V-254278',
            'V-278020', 'V-278021', 'V-278022', 'V-278023', 'V-278026') {
            $stigScriptContent | Should -Match $stigId
        }
        $stigScriptContent | Should -Match 'Uninstall-WindowsServerFeatureIfInstalled[\s\S]*?-StigId \$serverFeatureStigIds\[\$featureName\]'
    }

    It 'disables physical Wi-Fi and Bluetooth only on Server 2025' {
        $stigScriptContent | Should -Match "If \(\`$osVersion -eq '2025'\) \{[\s\S]*?V-278017[\s\S]*?PhysicalMediaType -eq 'Native 802\.11'"
        $stigScriptContent | Should -Match "V-278018[\s\S]*?Get-Service -Name 'bthserv'"
        $stigScriptContent | Should -Match "Set-Service -Name 'bthserv' -StartupType Disabled -ErrorAction Stop"
        $stigScriptContent | Should -Match "Stop-Service -Name 'bthserv' -Force -ErrorAction Stop"
    }

    It 'disables both Windows PowerShell 2.0 optional features for V-253285' {
        $stigScriptContent | Should -Match "Disable-OptionalFeatureIfEnabled -FeatureName 'MicrosoftWindowsPowerShellV2Root' -StigId 'V-253285'"
        $stigScriptContent | Should -Match "Disable-OptionalFeatureIfEnabled -FeatureName 'MicrosoftWindowsPowerShellV2'\s+-StigId 'V-253285'"
    }

    It 'disables all Wi-Fi Direct adapters for V-288475' {
        $stigScriptContent | Should -Match "Get-NetAdapter -InterfaceDescription 'Microsoft Wi-Fi Direct\*' -IncludeHidden"
        $stigScriptContent | Should -Match '\$wifiDirectAdapters \| Disable-NetAdapter -Confirm:\$false -ErrorAction Stop'
    }
}

Describe 'Customization PowerShell argument parsing' {
    BeforeAll {
        $invokeCustomizationPath = Join-Path $repoRoot 'deployments\shared\scripts\Invoke-Customization.ps1'
        $tokens = $null
        $parseErrors = $null
        $syntaxTree = [System.Management.Automation.Language.Parser]::ParseFile(
            $invokeCustomizationPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
        if ($parseErrors.Count -gt 0) {
            throw "Invoke-Customization.ps1 has parser errors: $($parseErrors.Message -join '; ')"
        }
        $functionDefinition = $syntaxTree.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'ConvertTo-ArtifactInvocation'
        }, $true)
        if (-not $functionDefinition) {
            throw "Customization argument function AST was not found."
        }
        Invoke-Expression $functionDefinition.Extent.Text

        function Get-ArtifactBinding {
            param([string]$ArgumentString, [scriptblock]$Artifact)
            & (ConvertTo-ArtifactInvocation -ArgumentString $ArgumentString) $Artifact @{}
        }
    }

    AfterAll {
        Remove-Item function:\ConvertTo-ArtifactInvocation -ErrorAction SilentlyContinue
    }

    It 'binds native PowerShell types from the arguments string' {
        $argumentString = '-Text 007 -Number 5 -Codes 0,3010 -Map @{ Name = ''a''; Items = @(1, 2) } -Enabled $false -Legacy true -Force -Skip:$false'
        $result = Get-ArtifactBinding -ArgumentString $argumentString -Artifact {
            param([string]$Text, $Number, [int[]]$Codes, [hashtable]$Map, [bool]$Enabled, [bool]$Legacy, [switch]$Force, [switch]$Skip)
            $PSBoundParameters
        }

        $result.Text | Should -BeExactly '007'
        $result.Number | Should -BeOfType ([int])
        ($result.Codes -is [int[]]) | Should -BeTrue
        $result.Codes[1] | Should -Be 3010
        $result.Map.Name | Should -BeExactly 'a'
        $result.Map.Items.Count | Should -Be 2
        $result.Enabled | Should -BeFalse
        $result.Legacy | Should -BeTrue
        $result.Force.IsPresent | Should -BeTrue
        $result.Skip.IsPresent | Should -BeFalse
    }

    It 'rejects arguments that are not literal values: <ArgumentString>' -TestCases @(
        @{ ArgumentString = '-Value (Get-Date)' }
        @{ ArgumentString = '-Value $(Get-Date)' }
        @{ ArgumentString = '-Value $env:TEMP' }
        @{ ArgumentString = '-Value "$env:TEMP"' }
        @{ ArgumentString = '-Value @{ Key = Get-Date }' }
        @{ ArgumentString = '-Value { Get-Date }' }
        @{ ArgumentString = '-Value 1; Get-Date' }
        @{ ArgumentString = "-Value 1`nGet-Date" }
        @{ ArgumentString = '-Value 1 | Get-Date' }
        @{ ArgumentString = '-Value 1 > out.txt' }
        @{ ArgumentString = '-Value #1' }
        @{ ArgumentString = '-Value 1 `' }
    ) {
        param($ArgumentString)

        { ConvertTo-ArtifactInvocation -ArgumentString $ArgumentString } | Should -Throw 'Invalid artifact arguments*'
    }

    It 'preserves commas inside quoted string-array items' {
        $argumentString = '-Rules @(''{"pattern":"https://app.example.gov","filter":{"ISSUER":{"CN":"Example, Inc."}}}'',''{"pattern":"https://portal.example.gov","filter":{}}'') -Folders @(''one,two'',''three'')'
        $parameters = Get-ArtifactBinding -ArgumentString $argumentString -Artifact {
            param([string[]]$Rules, [string[]]$Folders)
            $PSBoundParameters
        }
        $parameters.Rules.Count | Should -Be 2
        ($parameters.Rules[0] | ConvertFrom-Json).filter.ISSUER.CN | Should -Be 'Example, Inc.'
        ($parameters.Rules[1] | ConvertFrom-Json).pattern | Should -Be 'https://portal.example.gov'
        $parameters.Folders.Count | Should -Be 2
        $parameters.Folders[0] | Should -Be 'one,two'
        $parameters.Folders[1] | Should -Be 'three'
    }

    It 'preserves doubled single quotes inside quoted array items' {
        $parameters = Get-ArtifactBinding -ArgumentString '-Names @(''O''''Brien, Inc.'',''Second'')' -Artifact {
            param([string[]]$Names)
            $PSBoundParameters
        }
        $parameters.Names.Count | Should -Be 2
        $parameters.Names[0] | Should -Be "O'Brien, Inc."
    }

    It 'rejects unterminated quoted array items' {
        { ConvertTo-ArtifactInvocation -ArgumentString "-Names @('unclosed)" } | Should -Throw 'Invalid artifact arguments*'
    }
}

Describe 'Customization PowerShell script execution' {
    BeforeAll {
        $runnerPath = Join-Path $repoRoot 'deployments\shared\scripts\Invoke-Customization.ps1'
        $runnerAst = [System.Management.Automation.Language.Parser]::ParseFile($runnerPath, [ref]$null, [ref]$null)
        foreach ($definition in $runnerAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            if ($definition.Name -ne 'Invoke-ArtifactDownload') {
                . ([scriptblock]::Create($definition.Extent.Text))
            }
        }
        function Invoke-ArtifactDownload {
            param($Uri, $DestinationPath, $TokenUri)
            Set-Content -LiteralPath $DestinationPath -Value $script:artifactBody
        }
        function Start-Sleep { param($Seconds) }
        $mainTry = $runnerAst.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.TryStatementAst] } | Select-Object -Last 1
        $bodyText = $mainTry.Body.Extent.Text
        $runnerBody = [scriptblock]::Create($bodyText.Substring(1, $bodyText.Length - 2))

        function Invoke-RunnerWithArtifact {
            param([string]$Body, [string]$Arguments)
            $script:artifactBody = $Body
            $Name = 'Probe'
            $Uri = 'https://artifacts.example.invalid/Probe.ps1'
            $BlobStorageSuffix = 'storage.example.invalid'
            $UserAssignedIdentityClientId = ''
            $BuildDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $SuccessExitCodes = '0,3010'
            $LogFile = Join-Path $TestDrive 'Probe.log'
            Push-Location
            try { & $runnerBody }
            finally { Pop-Location }
        }
    }

    It 'accepts <Case>' -TestCases @(
        @{ Case = 'an explicit accepted exit code'; Body = 'exit 3010' }
        @{ Case = 'a successful script with a leftover native exit code'; Body = '$global:LASTEXITCODE = 1' }
    ) {
        param($Body)

        { Invoke-RunnerWithArtifact -Body $Body } | Should -Not -Throw
    }

    It 'reports the exit code of a failed script' {
        { Invoke-RunnerWithArtifact -Body 'exit 1603' } | Should -Throw '*failed with exit code 1603.'
    }

    It 'passes typed arguments to the artifact script' {
        $output = Invoke-RunnerWithArtifact -Body 'param([int]$Count, [switch]$Force) "Count=$Count Force=$Force"' -Arguments '-Count 5 -Force'

        $output | Should -Contain 'Count=5 Force=True'
    }
}

Describe 'Customization success exit codes' {
    BeforeAll {
        $invokeCustomizationPath = Join-Path $repoRoot 'deployments\shared\scripts\Invoke-Customization.ps1'
        $tokens = $null
        $parseErrors = $null
        $syntaxTree = [System.Management.Automation.Language.Parser]::ParseFile(
            $invokeCustomizationPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
        if ($parseErrors.Count -gt 0) {
            throw "Invoke-Customization.ps1 has parser errors: $($parseErrors.Message -join '; ')"
        }
        $conversionFunction = $syntaxTree.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'ConvertTo-SuccessExitCodes'
        }, $true)
        $successFunction = $syntaxTree.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Test-ArtifactExecutionSuccess'
        }, $true)
        if (-not $conversionFunction -or -not $successFunction) {
            throw 'Customization exit-code function AST was not found.'
        }
        Invoke-Expression $conversionFunction.Extent.Text
        Invoke-Expression $successFunction.Extent.Text
        $invokeCustomizationContent = Get-Content -LiteralPath $invokeCustomizationPath -Raw
    }

    AfterAll {
        Remove-Item function:\ConvertTo-SuccessExitCodes -ErrorAction SilentlyContinue
        Remove-Item function:\Test-ArtifactExecutionSuccess -ErrorAction SilentlyContinue
    }

    It 'parses defaults and custom comma-separated integer lists' {
        (@(ConvertTo-SuccessExitCodes -Value '0,3010') -join ',') | Should -Be '0,3010'
        (@(ConvertTo-SuccessExitCodes -Value '0, 1641, 3010, 3010') -join ',') | Should -Be '0,1641,3010'
    }

    It 'rejects empty and invalid success exit-code lists' {
        $emptyFailure = $null
        $invalidFailure = $null
        try { ConvertTo-SuccessExitCodes -Value '' } catch { $emptyFailure = $_ }
        try { ConvertTo-SuccessExitCodes -Value '0,success' } catch { $invalidFailure = $_ }

        $emptyFailure.Exception.Message | Should -Match 'cannot be empty'
        $invalidFailure.Exception.Message | Should -Match "invalid integer 'success'"
    }

    It 'accepts configured codes and rejects codes outside the list' {
        $accepted = @(0, 1641, 3010)
        Test-ArtifactExecutionSuccess -ExitCode 0 -AcceptedExitCodes $accepted -InvocationSucceeded $true | Should -Be $true
        Test-ArtifactExecutionSuccess -ExitCode 1641 -AcceptedExitCodes $accepted -InvocationSucceeded $true | Should -Be $true
        Test-ArtifactExecutionSuccess -ExitCode 3010 -AcceptedExitCodes $accepted -InvocationSucceeded $false -IsPowerShellScript $true | Should -Be $true
        Test-ArtifactExecutionSuccess -ExitCode 1603 -AcceptedExitCodes $accepted -InvocationSucceeded $true | Should -Be $false
    }

    It 'does not let a failed PowerShell invocation inherit the initialized zero code' {
        Test-ArtifactExecutionSuccess -ExitCode 0 -AcceptedExitCodes @(0, 3010) -InvocationSucceeded $false -IsPowerShellScript $true | Should -Be $false
    }

    It 'captures and validates all supported artifact execution types' {
        $invokeCustomizationContent | Should -Match "\[string\]\`$SuccessExitCodes = '0,3010'"
        $invokeCustomizationContent | Should -Match '\$Install\.ExitCode -AcceptedExitCodes'
        $invokeCustomizationContent | Should -Match '\$MsiExec\.ExitCode -AcceptedExitCodes'
        $invokeCustomizationContent | Should -Match 'cmd\.exe[\s\S]*?-Wait -PassThru'
        $invokeCustomizationContent | Should -Match '\$BatProcess\.ExitCode -AcceptedExitCodes'
        ([regex]::Matches($invokeCustomizationContent, '-IsPowerShellScript \$true')).Count | Should -Be 2
    }

    It 'conditionally passes supplied success exit codes through every customization Bicep path' {
        $runCommandPaths = @(
            'deployments\imageBuild\modules\applyCustomization.bicep'
            'deployments\shared\modules\orchestration\sessionHosts\invokeCustomizations.bicep'
            'deployments\shared\modules\orchestration\sessionHostPolicy\modules\templates\RunCommand\PrivateCustomizationRunCommand.bicep'
        )
        foreach ($bicepPath in $runCommandPaths) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $bicepPath) -Raw
            $content | Should -Match "name: 'SuccessExitCodes'"
            $content | Should -Match "\? \[\]"
        }

        $types = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\shared\modules\orchestration\customizations\types.bicep') -Raw
        ([regex]::Matches($types, 'successExitCodes: string\??')).Count | Should -Be 3

        $bicepPaths = $runCommandPaths + @(
            'deployments\imageBuild\modules\customizeImage.bicep'
            'deployments\automatedHostPools\policy\main.bicep'
            'deployments\shared\modules\orchestration\sessionHostPolicy\modules\templates\RunCommand\PrivateCustomization.bicep'
        )
        $bicepContent = $bicepPaths | ForEach-Object {
            Get-Content -LiteralPath (Join-Path $repoRoot $_) -Raw
        }
        ($bicepContent -join "`n") | Should -Not -Match "'0,3010'"
    }

    It 'conditionally passes nonblank arguments through every customization Run Command path' {
        $runCommandPaths = @(
            'deployments\imageBuild\modules\applyCustomization.bicep'
            'deployments\shared\modules\orchestration\sessionHosts\invokeCustomizations.bicep'
            'deployments\shared\modules\orchestration\sessionHostPolicy\modules\templates\RunCommand\PrivateCustomizationRunCommand.bicep'
        )
        foreach ($bicepPath in $runCommandPaths) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $bicepPath) -Raw
            $content | Should -Match "name: 'Arguments'"
            $content | Should -Match 'empty\([^\r\n]*arguments'
        }

        $invokeCustomizationContent | Should -Match "\[string\]\`$Arguments = ''"
    }

    It 'exposes success exit codes in every customization portal grid' {
        $formExpectations = @{
            'deployments\imageBuild\uiFormDefinition.json' = 2
            'deployments\hostpools\uiFormDefinition.json' = 1
            'deployments\automatedHostPools\uiFormDefinition.json' = 1
            'deployments\add-ons\sessionHosts\uiFormDefinition.json' = 1
            'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json' = 1
        }
        foreach ($relativePath in $formExpectations.Keys) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
            ([regex]::Matches($content, '"id":\s*"successExitCodes"')).Count | Should -Be $formExpectations[$relativePath]
        }
    }
}

Describe 'Adobe Reader download definition' {
    BeforeAll {
        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $downloads = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\parameters\imageManagement\downloads.json') -Raw | ConvertFrom-Json
    }

    It 'selects the full installer instead of the Store download bootstrapper' {
        if ($downloads.AdobeAcrobatReaderDC.WingetId -ne 'Adobe.Acrobat.Reader.64-bit' -or
            $downloads.AdobeAcrobatReaderDC.WingetSource -ne 'winget') {
            throw 'Adobe Reader must download the full Adobe.Acrobat.Reader.64-bit installer from the winget source.'
        }
    }

    It 'preserves the Adobe artifact destination and staging filename' {
        if ($downloads.AdobeAcrobatReaderDC.DestinationFileName -ne 'AcrobatRdrDCx64.exe' -or
            @($downloads.AdobeAcrobatReaderDC.DestinationFolders).Count -ne 1 -or
            $downloads.AdobeAcrobatReaderDC.DestinationFolders[0] -ne 'Adobe-Acrobat-Reader-DC') {
            throw 'Adobe Reader must stage AcrobatRdrDCx64.exe in the Adobe-Acrobat-Reader-DC artifact folder.'
        }
    }
}

Describe 'Built-in UWP app download definitions' {
    BeforeAll {
        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $downloads = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\parameters\imageManagement\downloads.json') -Raw | ConvertFrom-Json
        $builderContent = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\artifacts\BuiltIn-UWP-Apps\_build\Build-BuiltinUwpApps.ps1') -Raw
        $installerContent = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\artifacts\BuiltIn-UWP-Apps\Install-BuiltinUwpApps.ps1') -Raw
        $readmeContent = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\artifacts\BuiltIn-UWP-Apps\README.md') -Raw
    }

    It 'keeps Microsoft App Installer out of the generic UWP artifact' {
        ($downloads.PSObject.Properties.Name -notcontains 'MicrosoftAppInstaller') | Should -Be $true
        $builderContent | Should -Not -Match 'Microsoft\.AppInstaller'
        $readmeContent | Should -Match 'separate `Microsoft-WinGet` artifact'
    }

    It 'defaults the standalone builder to documented built-in app IDs except separately licensed HEVC' {
        $tokens = $null
        $parseErrors = $null
        $builderAst = [System.Management.Automation.Language.Parser]::ParseInput(
            $builderContent,
            [ref]$tokens,
            [ref]$parseErrors
        )
        $parseErrors.Count | Should -Be 0
        $appStoreIdsParameter = $builderAst.ParamBlock.Parameters | Where-Object {
            $_.Name.VariablePath.UserPath -eq 'AppStoreIds'
        }
        $appStoreIdsParameter | Should -Not -BeNullOrEmpty
        $defaultIds = @($appStoreIdsParameter.DefaultValue.SafeGetValue())
        $downloadIds = @($downloads.PSObject.Properties |
            Where-Object { @($_.Value.DestinationFolders) -like 'BuiltIn-UWP-Apps\*' -and $_.Name -ne 'HEVCVideoExtension' } |
            ForEach-Object { [string]$_.Value.WingetId })
        ($defaultIds | Sort-Object) -join ',' | Should -Be (($downloadIds | Sort-Object) -join ',')
        $defaultIds.Count | Should -Be 14
        $readmeContent | Should -Match 'By default it includes every Store ID in the table'
    }

    It 'stages separately licensed HEVC through the preserve-layout Store download pipeline' {
        $downloads.HEVCVideoExtension.WingetId | Should -Be '9N4WGH0Z6VHQ'
        $downloads.HEVCVideoExtension.WingetPreserveLayout | Should -Be $true
        $downloads.HEVCVideoExtension.DestinationFolders[0] | Should -Be 'BuiltIn-UWP-Apps\HEVCVideoExtension'
        $downloads.HEVCVideoExtension.Description | Should -Match 'licensing'
        $readmeContent | Should -Match 'standalone builder is WinGet-only'
    }

    It 'supports a winget source override and expands dependency archives' {
        $updateScript = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\Update-ImageArtifacts.ps1') -Raw
        $updateScript | Should -Match '\$Download\.WingetSource'
        $updateScript | Should -Match 'Expanding dependency archive'
    }

    It 'forces the full package instead of a bundled stub for new user registration' {
        $installerContent | Should -Match "StubPackageOption = 'InstallFull'"
    }

    It 'corrects bundle payloads that winget saved with a single-package extension' {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput(
            $installerContent,
            [ref]$tokens,
            [ref]$parseErrors
        )
        $parseErrors.Count | Should -Be 0
        $repairFunction = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Repair-MislabeledBundleExtension'
        }, $true)
        $repairFunction | Should -Not -BeNullOrEmpty

        $testRoot = Join-Path $env:TEMP "FederalAVD-AppInstaller-$([guid]::NewGuid())"
        try {
            $metadataPath = Join-Path $testRoot 'content\AppxMetadata'
            New-Item -Path $metadataPath -ItemType Directory -Force | Out-Null
            '<Bundle><Identity Name="Microsoft.DesktopAppInstaller" /></Bundle>' |
                Set-Content -LiteralPath (Join-Path $metadataPath 'AppxBundleManifest.xml') -Encoding ASCII
            $mislabeledPath = Join-Path $testRoot 'AppInstaller.msix'
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $testRoot 'content'), $mislabeledPath)

            function Write-Log { param([string]$Message) }
            $identityFunction = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                    $node.Name -eq 'Get-AppxPackageIdentityName'
            }, $true)
            $identityFunction | Should -Not -BeNullOrEmpty
            Invoke-Expression $identityFunction.Extent.Text
            Invoke-Expression $repairFunction.Extent.Text
            Repair-MislabeledBundleExtension -PackageFile (Get-Item $mislabeledPath)

            Test-Path -LiteralPath $mislabeledPath | Should -Be $false
            $correctedPackage = Get-Item (Join-Path $testRoot 'AppInstaller.msixbundle')
            $correctedPackage | Should -Not -BeNullOrEmpty
            Get-AppxPackageIdentityName -PackageFile $correctedPackage | Should -Be 'Microsoft.DesktopAppInstaller'
        }
        finally {
            Remove-Item function:\Get-AppxPackageIdentityName -ErrorAction SilentlyContinue
            Remove-Item function:\Repair-MislabeledBundleExtension -ErrorAction SilentlyContinue
            Remove-Item function:\Write-Log -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'does not report passing health when an app failed provisioning' {
        $installerContent | Should -Match '\$HealthIssues\.Add\("\$\(\$Row\.App\): provisioning failed"\)'
        $installerContent | Should -Match 'if \(\$ErrorCount -eq 0 -and \$HealthIssues\.Count -eq 0\)'
    }
}

Describe 'Microsoft WinGet artifact' {
    BeforeAll {
        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $downloads = Get-Content -LiteralPath (Join-Path $repoRoot 'customer-examples\parameters\imageManagement\downloads.json') -Raw | ConvertFrom-Json
        $artifactRoot = Join-Path $repoRoot 'customer-examples\artifacts\Microsoft-WinGet'
        $installerPath = Join-Path $artifactRoot 'Install-MicrosoftWinGet.ps1'
        $installerContent = Get-Content -LiteralPath $installerPath -Raw
        $builderPath = Join-Path $artifactRoot '_build\Build-MicrosoftWinGet.ps1'
        $builderContent = Get-Content -LiteralPath $builderPath -Raw
        $readmeContent = Get-Content -LiteralPath (Join-Path $artifactRoot 'README.md') -Raw
    }

    It 'stages the four official assets from the Microsoft winget-cli release' {
        $entry = $downloads.MicrosoftWinGet
        $entry.GitHubRepo | Should -Be 'microsoft/winget-cli'
        (@($entry.GitHubFileNamePatterns) -join ',') | Should -Be (
            'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle,' +
            'DesktopAppInstaller_Dependencies.zip,' +
            'DesktopAppInstaller_Dependencies.json,' +
            '*_License1.xml'
        )
        (@($entry.DestinationFolders) -join ',') | Should -Be 'Microsoft-WinGet'
        $updateScript = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\Update-ImageArtifacts.ps1') -Raw
        $updateScript | Should -Match 'Get-GitHubAssetRelease .* -ReleaseCache \$GitHubReleaseCache'
        $updateScript | Should -Match '\$MatchingAssets\.Count -ne 1'
        $updateScript | Should -Match '-OutputDirectory \$PrimaryDestinationDir'
        $updateScript | Should -Match '\$DestFolders = @\(if \(@\(\$Download\.DestinationFolders\)\.Count -gt 0\)'
    }

    It 'uses license-aware all-users image provisioning instead of the repair cmdlet' {
        $installerContent | Should -Match 'Add-AppxProvisionedPackage @provisionParameters'
        $installerContent | Should -Match 'LicensePath = \$license\.FullName'
        $installerContent | Should -Match "Regions = 'all'"
        $installerContent | Should -Match "Microsoft\.DesktopAppInstaller"
        $installerContent | Should -Not -Match '(?m)^\s*Repair-WinGetPackageManager\s+-AllUsers'
    }

    It 'forces the full package instead of the bundled stub for new user registration' {
        $installerContent | Should -Match "StubPackageOption = 'InstallFull'"
    }

    It 'relies on in-place supersession instead of an unsupported explicit removal' {
        $installerContent | Should -Not -Match 'Remove-AppxProvisionedPackage'
        $installerContent | Should -Match 'Add-AppxProvisionedPackage supersedes an existing provisioned entry'
    }

    It 'validates the complete release payload and filters dependency architectures' {
        $installerContent | Should -Match 'DesktopAppInstaller_Dependencies\.zip'
        $installerContent | Should -Match 'DesktopAppInstaller_Dependencies\.json'
        $installerContent | Should -Match '\*_License1\.xml'
        $installerContent | Should -Match "Architecture -notin @\('x86', 'x64', 'neutral'\)"
        $installerContent | Should -Match '\$dependencyDefinition\.Dependencies'
        $installerContent | Should -Match 'foreach \(\$requiredArchitecture in @\(''x86'', ''x64''\)\)'
        $readmeContent | Should -Match 'Do not mix assets from\s+different releases'
    }

    It 'returns only file objects when dependency selection writes log messages' {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput(
            $installerContent,
            [ref]$tokens,
            [ref]$parseErrors
        )
        $parseErrors.Count | Should -Be 0
        $selectionFunction = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Select-RequiredDependencies'
        }, $true)
        $selectionFunction | Should -Not -BeNullOrEmpty

        $testRoot = Join-Path $env:TEMP "FederalAVD-WinGetDependencies-$([guid]::NewGuid())"
        try {
            New-Item -Path $testRoot -ItemType Directory -Force | Out-Null
            $requiredFile = New-Item -Path (Join-Path $testRoot 'required.appx') -ItemType File
            $ignoredFile = New-Item -Path (Join-Path $testRoot 'ignored.appx') -ItemType File
            function Write-Log { param([string]$Message) Write-Output "LOG: $Message" }
            function Get-AppxIdentity {
                param([System.IO.FileInfo]$PackageFile)
                [pscustomobject]@{
                    Name = $PackageFile.BaseName
                    Version = [Version]'1.0.0.0'
                    Architecture = if ($PackageFile.BaseName -eq 'ignored') { 'arm64' } else { 'x64' }
                }
            }
            function Get-AppxPackage { @() }
            Invoke-Expression $selectionFunction.Extent.Text

            $result = @(Select-RequiredDependencies -DependencyPackages @($requiredFile, $ignoredFile))
            $result.Count | Should -Be 1
            $result[0] | Should -BeOfType System.IO.FileInfo
            $result[0].FullName | Should -Be $requiredFile.FullName
        }
        finally {
            Remove-Item function:\Select-RequiredDependencies -ErrorAction SilentlyContinue
            Remove-Item function:\Get-AppxIdentity -ErrorAction SilentlyContinue
            Remove-Item function:\Get-AppxPackage -ErrorAction SilentlyContinue
            Remove-Item function:\Write-Log -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'contains one ASCII PowerShell entry script with valid syntax' {
        @(Get-ChildItem -LiteralPath $artifactRoot -File -Filter '*.ps1').Count | Should -Be 1
        (Get-Content -LiteralPath $installerPath | Where-Object { $_ -match '[^\x00-\x7E]' }) | Should -BeNullOrEmpty
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $installerPath,
            [ref]$tokens,
            [ref]$parseErrors
        ) | Out-Null
        $parseErrors.Count | Should -Be 0
    }

    It 'builds a transfer zip from one stable release with digest verification' {
        $builderContent | Should -Match 'releases/latest'
        $builderContent | Should -Match 'releases/tags/\$ReleaseTag'
        $builderContent | Should -Match '\$release\.draft -or \$release\.prerelease'
        $builderContent | Should -Match 'Expected exactly one asset matching'
        $builderContent | Should -Match 'Get-FileHash -LiteralPath \$destinationPath -Algorithm SHA256'
        $builderContent | Should -Match "'transfer-manifest\.json'"
        $builderContent | Should -Match 'Compress-Archive'
        $readmeContent | Should -Match 'Build-MicrosoftWinGet\.ps1'

        (Get-Content -LiteralPath $builderPath | Where-Object { $_ -match '[^\x00-\x7E]' }) | Should -BeNullOrEmpty
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $builderPath,
            [ref]$tokens,
            [ref]$parseErrors
        ) | Out-Null
        $parseErrors.Count | Should -Be 0
    }
}
