BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $modulePath = Join-Path $repoRoot 'deployments/shared/modules/resourceModules/desktopVirtualization/hostPools/deployManagedIdentity.bicep'
    $standardModulePath = Join-Path $repoRoot 'deployments/shared/modules/resourceModules/desktopVirtualization/hostPools/deploy.bicep'
    $hostPoolTemplatePath = Join-Path $repoRoot 'deployments/hostpools/hostpool.json'
    $hostPoolPocTemplatePath = Join-Path $repoRoot 'deployments/hostpoolPoc/hostpoolPoc.json'

    $bicepCommand = Get-Command 'bicep' -ErrorAction SilentlyContinue
    if (-not $bicepCommand) {
        $standaloneBicep = Join-Path $env:USERPROFILE '.azure\bin\bicep.exe'
        if (Test-Path -LiteralPath $standaloneBicep) {
            $bicepExe = $standaloneBicep
        }
        else {
            throw 'bicep CLI executable was not found on PATH or at ~/.azure/bin/bicep.exe.'
        }
    }
    else {
        $bicepExe = $bicepCommand.Source
    }

    $compiledJson = & $bicepExe build $modulePath --stdout
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to compile $modulePath with $bicepExe."
    }
    $compiled = ($compiledJson -join "`n") | ConvertFrom-Json

    $standardCompiledJson = & $bicepExe build $standardModulePath --stdout
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to compile $standardModulePath with $bicepExe."
    }
    $standardCompiled = ($standardCompiledJson -join "`n") | ConvertFrom-Json

    $hostPoolTemplate = Get-Content -LiteralPath $hostPoolTemplatePath -Raw | ConvertFrom-Json
    $hostPoolPocTemplate = Get-Content -LiteralPath $hostPoolPocTemplatePath -Raw | ConvertFrom-Json
}

Describe 'Shared hostPools/deployManagedIdentity.bicep managed identity and token lifecycle' {
    It 'pins deployManagedIdentity.bicep to GA Microsoft.DesktopVirtualization/hostPools@2025-10-10' {
        $compiled.resources.hostPool.type | Should -Be 'Microsoft.DesktopVirtualization/hostPools'
        $compiled.resources.hostPool.apiVersion | Should -Be '2025-10-10'
    }

    It 'keeps existing deploy.bicep untouched on apiVersion 2023-09-05' {
        $standardCompiled.resources.hostPool.type | Should -Be 'Microsoft.DesktopVirtualization/hostPools'
        $standardCompiled.resources.hostPool.apiVersion | Should -Be '2023-09-05'
        @($standardCompiled.parameters.PSObject.Properties.Name) | Should -Not -Contain 'enableSystemAssignedIdentity'
        @($standardCompiled.parameters.PSObject.Properties.Name) | Should -Not -Contain 'registrationTokenOperation'
    }

    It 'defines enableSystemAssignedIdentity defaulting to true with non-removal guidance' {
        $param = $compiled.parameters.enableSystemAssignedIdentity
        $param | Should -Not -BeNullOrEmpty
        $param.type | Should -Be 'bool'
        $param.defaultValue | Should -Be $true
        $param.metadata.description | Should -Match 'does not remove an existing identity'
    }

    It 'defines registrationTokenOperation allowing Update, None, and Delete with default Update' {
        $param = $compiled.parameters.registrationTokenOperation
        $param | Should -Not -BeNullOrEmpty
        $param.type | Should -Be 'string'
        $param.defaultValue | Should -Be 'Update'
        @($param.allowedValues) | Should -Be @('Update', 'None', 'Delete')
        $param.metadata.description | Should -Not -BeNullOrEmpty
    }

    It 'bounds registrationTokenExpirationHours to 1..648 with default 24' {
        $param = $compiled.parameters.registrationTokenExpirationHours
        $param | Should -Not -BeNullOrEmpty
        $param.type | Should -Be 'int'
        $param.minValue | Should -Be 1
        $param.maxValue | Should -Be 648
        $param.defaultValue | Should -Be 24
    }

    It 'conditionally emits SystemAssigned identity or null based on enableSystemAssignedIdentity' {
        $compiled.resources.hostPool.identity | Should -Be "[if(parameters('enableSystemAssignedIdentity'), createObject('type', 'SystemAssigned'), null())]"
    }

    It 'handles Update (with expirationTime), Delete (without expirationTime), and None (null) in registrationInfo' {
        $expr = $compiled.resources.hostPool.properties.registrationInfo
        $expr | Should -Match "equals\(parameters\('registrationTokenOperation'\), 'Update'\)"
        $expr | Should -Match "createObject\('expirationTime', dateTimeAdd\(parameters\('utcValue'\), format\('PT\{0\}H', parameters\('registrationTokenExpirationHours'\)\)\), 'registrationTokenOperation', 'Update'\)"
        $expr | Should -Match "equals\(parameters\('registrationTokenOperation'\), 'Delete'\)"
        $expr | Should -Match "createObject\('registrationTokenOperation', 'Delete'\)"
        $expr | Should -Match 'null\(\)\)\)\]$'
    }

    It 'outputs principalId as string on 2025-10-10 returning empty string when disabled' {
        $output = $compiled.outputs.principalId
        $output | Should -Not -BeNullOrEmpty
        $output.type | Should -Be 'string'
        $output.metadata.description | Should -Not -BeNullOrEmpty
        $output.value | Should -Be "[if(parameters('enableSystemAssignedIdentity'), coalesce(tryGet(tryGet(reference('hostPool', '2025-10-10', 'full'), 'identity'), 'principalId'), ''), '')]"
    }

    It 'constrains preferredAppGroupType to Desktop and RemoteApp with default Desktop' {
        $param = $compiled.parameters.preferredAppGroupType
        $param | Should -Not -BeNullOrEmpty
        $param.type | Should -Be 'string'
        $param.defaultValue | Should -Be 'Desktop'
        @($param.allowedValues) | Should -Be @('Desktop', 'RemoteApp')
    }

    It 'does not expose registration tokens as outputs' {
        $outputNames = @($compiled.outputs.PSObject.Properties.Name)
        @($outputNames | Where-Object { $_ -match 'token|registration' }) | Should -BeNullOrEmpty
    }

    It 'does not expose enableSystemAssignedIdentity or registrationTokenOperation as public entry parameters in hostpool or hostpoolPoc' {
        foreach ($entry in @(
            @{ Name = 'hostpool.json'; Template = $hostPoolTemplate }
            @{ Name = 'hostpoolPoc.json'; Template = $hostPoolPocTemplate }
        )) {
            $paramNames = @($entry.Template.parameters.PSObject.Properties.Name)
            $paramNames | Should -Not -Contain 'enableSystemAssignedIdentity' -Because "$($entry.Name) keeps existing caller contract"
            $paramNames | Should -Not -Contain 'registrationTokenOperation' -Because "$($entry.Name) keeps existing caller contract"
        }
    }
}
