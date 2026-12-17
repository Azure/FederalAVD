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