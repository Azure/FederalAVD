BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $source = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.bicep') -Raw
    $template = Get-Content (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\main.json') -Raw | ConvertFrom-Json
    $defaultExpression = [regex]::Match($source, '(?m)^param storagePrivateEndpoint bool = ([^\r\n]+)').Groups[1].Value
    $subnetExpression = [regex]::Match($source, '(?ms)^var effectiveStoragePrivateEndpointSubnetResourceId = (.*?)\r?\nvar effectiveProfileStorageTier').Groups[1].Value.Trim()
    if (-not $defaultExpression -or -not $subnetExpression) { throw 'FSLogix networking expressions were not found.' }
    $subnetError = 'storagePrivateEndpointSubnetResourceId is required when storagePrivateEndpoint is true for Azure Files.'

    $command = Get-Command bicep -ErrorAction SilentlyContinue
    $configRoot = if ($env:AZURE_CONFIG_DIR) { $env:AZURE_CONFIG_DIR } else { Join-Path $HOME '.azure' }
    $binaryName = if ($env:OS -eq 'Windows_NT') { 'bicep.exe' } else { 'bicep' }
    $bicep = if ($command) { $command.Source } else { Join-Path $configRoot "bin\$binaryName" }
    if (-not (Test-Path -LiteralPath $bicep)) { throw 'Bicep CLI is required for networking parameter tests.' }
    [IO.File]::WriteAllText((Join-Path $TestDrive 'bicepconfig.json'), '{"experimentalFeaturesEnabled":{"localDeploy":true}}')

    # Evaluate the actual entry default and module argument without its Azure resources.
    $fixture = @"
targetScope = 'local'
param storagePublicNetworkAccess string = '$($template.parameters.storagePublicNetworkAccess.defaultValue)'
param storagePrivateEndpoint bool = $defaultExpression
param storagePrivateEndpointSubnetResourceId string = ''
param fslogixStorageService string = 'AzureFiles'
var storageSolution = fslogixStorageService
var subnet = $subnetExpression
output encodedResults string = base64(string({
  privateEndpoint: storagePrivateEndpoint
  subnet: subnet
}))
"@
    [IO.File]::WriteAllText((Join-Path $TestDrive 'networking.bicep'), $fixture)

    function Invoke-FSLogixNetworkingParameters([hashtable]$InputParameters) {
        $assignments = foreach ($entry in $InputParameters.GetEnumerator()) {
            $value = if ($entry.Value -is [bool]) { $entry.Value.ToString().ToLowerInvariant() } else { "'" + $entry.Value.Replace("'", "''") + "'" }
            "param $($entry.Key) = $value"
        }
        $parameterPath = Join-Path $TestDrive ("networking-$([guid]::NewGuid().ToString('N')).bicepparam")
        [IO.File]::WriteAllText($parameterPath, "using './networking.bicep'`n$($assignments -join "`n")")
        $raw = @(& $bicep local-deploy $parameterPath --format Json 2>&1)
        [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $raw -join [Environment]::NewLine }
    }
}

Describe 'FSLogix Storage networking parameter defaults and validation' {
    It 'emits the dependent boolean default and validated subnet in generated ARM' {
        $template.parameters.storagePrivateEndpoint.type | Should -BeExactly 'bool'
        $template.parameters.storagePrivateEndpoint.defaultValue | Should -BeExactly "[equals(parameters('storagePublicNetworkAccess'), 'Disabled')]"
        $template.resources.fslogix.properties.parameters.storagePrivateEndpoint.value | Should -BeExactly "[parameters('storagePrivateEndpoint')]"
        $template.resources.fslogix.properties.parameters.storagePrivateEndpointSubnetResourceId.value | Should -BeExactly "[variables('effectiveStoragePrivateEndpointSubnetResourceId')]"
        $template.variables.effectiveStoragePrivateEndpointSubnetResourceId | Should -Match ([regex]::Escape("fail('$subnetError')"))
    }

    It 'preserves <Name> with real parameter omission and overrides' -TestCases @(
        @{ Name = 'private defaults'; InputParameters = @{ storagePrivateEndpointSubnetResourceId = '/selected-subnet' }; ExpectedPrivate = $true; ExpectedSubnet = '/selected-subnet' }
        @{ Name = 'restricted public without a private flag'; InputParameters = @{ storagePublicNetworkAccess = 'EnabledWithRestrictions' }; ExpectedPrivate = $false; ExpectedSubnet = '' }
        @{ Name = 'public without a private flag'; InputParameters = @{ storagePublicNetworkAccess = 'Enabled' }; ExpectedPrivate = $false; ExpectedSubnet = '' }
        @{ Name = 'explicit false with private public-access policy'; InputParameters = @{ storagePrivateEndpoint = $false }; ExpectedPrivate = $false; ExpectedSubnet = '' }
        @{ Name = 'explicit false with restricted public access'; InputParameters = @{ storagePublicNetworkAccess = 'EnabledWithRestrictions'; storagePrivateEndpoint = $false }; ExpectedPrivate = $false; ExpectedSubnet = '' }
        @{ Name = 'explicit true with restricted public access'; InputParameters = @{ storagePublicNetworkAccess = 'EnabledWithRestrictions'; storagePrivateEndpoint = $true; storagePrivateEndpointSubnetResourceId = '/selected-subnet' }; ExpectedPrivate = $true; ExpectedSubnet = '/selected-subnet' }
        @{ Name = 'explicit true with public access'; InputParameters = @{ storagePublicNetworkAccess = 'Enabled'; storagePrivateEndpoint = $true; storagePrivateEndpointSubnetResourceId = '/selected-subnet' }; ExpectedPrivate = $true; ExpectedSubnet = '/selected-subnet' }
        @{ Name = 'NetApp without an Azure Files subnet'; InputParameters = @{ fslogixStorageService = 'AzureNetAppFiles' }; ExpectedPrivate = $true; ExpectedSubnet = '' }
    ) {
        param($Name, $InputParameters, $ExpectedPrivate, $ExpectedSubnet)
        $result = Invoke-FSLogixNetworkingParameters $InputParameters
        $result.ExitCode | Should -Be 0 -Because $result.Output
        $encoded = ($result.Output | ConvertFrom-Json).outputs.encodedResults
        $values = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded)) | ConvertFrom-Json
        $values.privateEndpoint | Should -Be $ExpectedPrivate
        $values.subnet | Should -BeExactly $ExpectedSubnet
    }

    It 'rejects <Name> with the missing-subnet error' -TestCases @(
        @{ Name = 'private defaults with no subnet'; InputParameters = @{} }
        @{ Name = 'explicit private endpoints with restricted public access and no subnet'; InputParameters = @{ storagePublicNetworkAccess = 'EnabledWithRestrictions'; storagePrivateEndpoint = $true } }
        @{ Name = 'explicit private endpoints with public access and no subnet'; InputParameters = @{ storagePublicNetworkAccess = 'Enabled'; storagePrivateEndpoint = $true } }
    ) {
        param($Name, $InputParameters)
        $result = Invoke-FSLogixNetworkingParameters $InputParameters
        $result.ExitCode | Should -Not -Be 0
        ($result.Output -replace '\s+', ' ') | Should -Match ([regex]::Escape($subnetError))
    }
}
