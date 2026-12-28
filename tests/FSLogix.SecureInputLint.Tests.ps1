BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $moduleRoot = Join-Path $repoRoot 'deployments\shared\modules\orchestration\fslogix\modules'
    $filesSource = Get-Content -LiteralPath (Join-Path $moduleRoot 'azureFiles.bicep') -Raw
    $netAppSource = Get-Content -LiteralPath (Join-Path $moduleRoot 'azureNetAppFiles.bicep') -Raw
    $runCommandPath = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot 'deployments\shared\modules\resourceModules\compute\virtualMachines\runCommands\deploy.bicep')).Replace('\', '/')
    $netAppPath = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot 'deployments\shared\modules\resourceModules\netApp\netAppAccounts\deploy.bicep')).Replace('\', '/')

    $protectedBlocks = @([regex]::Matches(
        "$filesSource`n$netAppSource",
        '(?s)protectedParameters:\s*\{\s*items:\s*\[.*?\]\s*\}'
    ) | ForEach-Object Value)
    if ($protectedBlocks.Count -ne 4) {
        throw "Expected four FSLogix protected-parameter blocks; found $($protectedBlocks.Count)."
    }

    $activeDirectoryMatch = [regex]::Match(
        $netAppSource,
        '(?s)activeDirectory:\s*activeDirectoryConnection\s*\?\s*\{.*?\}\s*:\s*\{\s*\}'
    )
    if (-not $activeDirectoryMatch.Success) { throw 'NetApp Active Directory settings were not found.' }

    $fixture = @"
@secure()
param domainJoinUserPassword string
@secure()
param domainJoinUserPrincipalName string
param insecureValue string
param activeDirectoryConnection bool
param domainName string
param ouRelativePath string
param smbServerLocation string
resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' existing = {
  name: 'synthetic-vnet'
}
"@
    for ($index = 0; $index -lt $protectedBlocks.Count; $index++) {
        $fixture += @"

module command$index '$runCommandPath' = {
  params: {
    name: 'synthetic-command-$index'
    virtualMachineName: 'synthetic-vm'
    $($protectedBlocks[$index])
  }
}
"@
    }
    $fixture += @"

module netapp '$netAppPath' = {
  params: {
    name: 'synthetic-netapp'
    $($activeDirectoryMatch.Value)
  }
}
"@

    function Get-SecureInputDiagnostics {
        param([string]$Source, [string]$Name)

        $fixturePath = Join-Path $TestDrive "$Name.bicep"
        [IO.File]::WriteAllText($fixturePath, $Source, [Text.Encoding]::ASCII)
        $start = [Diagnostics.ProcessStartInfo]::new()
        $start.FileName = 'bicep'
        $start.ArgumentList.Add('build')
        $start.ArgumentList.Add($fixturePath)
        $start.ArgumentList.Add('--stdout')
        $start.UseShellExecute = $false
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($start)
        $output = $process.StandardOutput.ReadToEndAsync()
        $diagnostics = $process.StandardError.ReadToEnd()
        $process.WaitForExit()
        $null = $output.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) { throw "Bicep fixture compilation failed: $diagnostics" }
        return $diagnostics
    }
}

Describe 'FSLogix secure-object linter suppressions' {
    It 'accepts the production secure inputs without secure-input warnings' {
        Get-SecureInputDiagnostics -Source $fixture -Name 'secure-inputs' |
            Should -Not -Match 'use-secure-value-for-secure-inputs'
    }

    It 'still reports each insecure Run Command <Credential> value' -TestCases @(
        @{ Credential = 'password'; Expression = 'domainJoinUserPassword' }
        @{ Credential = 'user name'; Expression = 'domainJoinUserPrincipalName' }
    ) {
        param($Credential, $Expression)
        $insecure = $fixture.Replace("value: $Expression", 'value: insecureValue')
        $insecure | Should -Not -Be $fixture
        $diagnostics = Get-SecureInputDiagnostics -Source $insecure -Name "insecure-$Expression"
        @([regex]::Matches($diagnostics, 'protectedParameters\.items\[\d+\]\.value(?:\.items)?')).Count |
            Should -Be 8
    }

    It 'still reports an insecure NetApp <Credential>' -TestCases @(
        @{ Credential = 'password'; Expression = 'password: domainJoinUserPassword'; Replacement = 'password: insecureValue' }
        @{ Credential = 'user name'; Expression = "username: split(domainJoinUserPrincipalName, '@')[0]"; Replacement = 'username: insecureValue' }
    ) {
        param($Credential, $Expression, $Replacement)
        $insecure = $fixture.Replace($Expression, $Replacement)
        $insecure | Should -Not -Be $fixture
        $diagnostics = Get-SecureInputDiagnostics -Source $insecure -Name "netapp-$($Credential.Replace(' ', '-'))"
        $diagnostics | Should -Match 'use-secure-value-for-secure-inputs.*activeDirectory\.(password|username)'
    }
}
