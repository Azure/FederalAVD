BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $formPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $formPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json'
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $bicepPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.bicep'
    $templatePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.json'
    $formPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json'
    $namingPath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\naming\internal.bicep'
    $workbookModulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\modules\workBook\workbook.bicep'
    $workbookTemplatePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\modules\workBook\workbookTemplate.json'
    $configurationScriptPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\tools\Set-SessionHostReplacerConfiguration.ps1'
    $rollbackScriptPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\tools\Invoke-SessionHostRollback.ps1'
    $functionAppModulePath = Join-Path $repoRoot 'deployments\shared\modules\orchestration\functionApp\functionApp.bicep'
}

Describe 'Session host add-on host pool selection' {
    It 'scopes the host pool selector and preserves the selected ID in <Form>' -TestCases @(
        @{ Form = 'sessionHosts' }
        @{ Form = 'sessionHostReplacer' }
    ) {
        param($Form)
        $form = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\add-ons\$Form\uiFormDefinition.json") -Raw | ConvertFrom-Json
        $basics = $form.view.properties.steps | Where-Object name -eq 'basics'
        $selector = $basics.elements | Where-Object name -eq 'hostPool'
        $notice = $basics.elements | Where-Object name -eq 'hostPoolManagementError'
        $state = @{ basics = @{
            subscription = @{ subscriptionId = 'test-subscription' }
            hostPool = @{ id = '/subscriptions/test-subscription/resourceGroups/rg/providers/Microsoft.DesktopVirtualization/hostPools/pool' }
        } }
        $selector.type | Should -Be 'Microsoft.Solutions.ResourceSelector'
        $selector.resourceType | Should -Be 'Microsoft.DesktopVirtualization/hostPools'
        $selector.constraints.required | Should -BeTrue
        $basics.elements.name | Should -Not -Contain 'hostPoolsApi'
        Invoke-CuiExpression $selector.visible @{ basics = @{ subscription = @{ subscriptionId = '' } } } | Should -BeFalse
        Invoke-CuiExpression $selector.visible $state | Should -BeTrue
        Invoke-CuiExpression $selector.scope.subscriptionId $state | Should -Be 'test-subscription'
        Invoke-CuiExpression $form.view.outputs.parameters.hostPoolResourceId $state | Should -Be $state.basics.hostPool.id
        $properties = $basics.elements | Where-Object name -eq 'hostPoolProps'
        Invoke-CuiExpression $properties.request.path $state | Should -Be "$($state.basics.hostPool.id)?api-version=2024-04-03"
        $notice.type | Should -Be 'Microsoft.Common.InfoBox'
        $notice.options.style | Should -Be 'Error'
        $notice.options.text | Should -Match 'standard'
        $notice.options.text | Should -Match 'automated'
        foreach ($case in @(
            @{ tag = 'Automated'; expected = $true }
            @{ tag = 'automated'; expected = $true }
            @{ tag = 'Standard'; expected = $false }
            @{ tag = ''; expected = $false }
        )) {
            $state.basics.hostPoolProps = @{ tags = @{ hostPoolManagementType = $case.tag } }
            Invoke-CuiExpression $notice.visible $state | Should -Be $case.expected
        }
        $state.basics.hostPoolProps = @{ tags = @{} }
        Invoke-CuiExpression $notice.visible $state | Should -BeFalse
        $state.basics.hostPoolProps = @{}
        Invoke-CuiExpression $notice.visible $state | Should -BeFalse
        $state.basics.hostPool = @{}
        $state.basics.hostPoolProps = @{ tags = @{ hostPoolManagementType = 'Automated' } }
        Invoke-CuiExpression $notice.visible $state | Should -BeFalse
    }
}

Describe 'Session Host Replacer Portal initialization' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.json') -Raw | ConvertFrom-Json
        $policy = Get-TestNamingPolicy
    }

    It 'preserves tagged naming without dereferencing an uninitialized policy control in the output' {
        $form.view.outputs.parameters.namingConvention |
            Should -Be "[parse(if(empty(steps('basics').hostPoolProps.tags.hpNamingConvention), '{}', steps('basics').hostPoolProps.tags.hpNamingConvention))]"
        $form.view.outputs.parameters.namingConvention | Should -Not -Match 'federalAvdNamingPolicy'
        ($template.parameters.namingConvention.defaultValue | ConvertTo-Json -Compress) |
            Should -Be ($policy.defaults | ConvertTo-Json -Compress)
    }

    It 'uses top-level app access and integration choices with connected Storage controls' {
        $networking = $form.view.properties.steps | Where-Object name -eq 'networking'
        $networking.elements.name | Should -Not -Contain 'paasConnectivity'
        $networking.elements.name | Should -Not -Contain 'functionAppAccess'
        $networking.elements.name | Should -Contain 'enablePublicAccess'
        $networking.elements.name | Should -Contain 'enableVnetIntegration'
        $networking.elements.name | Should -Contain 'virtualNetworkSelection'
        $networking.elements.name | Should -Contain 'inboundAccess'
        $networking.elements.name | Should -Contain 'outboundAccess'
        $form.view.outputs.parameters.PSObject.Properties.Name | Should -Not -Contain 'paasPublicNetworkAccess'
        $form.view.outputs.parameters.infrastructureNetworkingConfig | Should -Match '\.enablePublicAccess'
        $form.view.outputs.parameters.infrastructureNetworkingConfig | Should -Match 'storageServiceEndpointAccess\.scenario'
        foreach ($family in @('storage', 'functionApp')) {
            $sectionName = if ($family -eq 'functionApp') { 'inboundAccess' } else { 'storageServiceEndpointAccess' }
            $section = $networking.elements | Where-Object name -eq $sectionName
            ($section.elements | Where-Object name -eq "${family}PublicNetworkAccess") | Should -BeNullOrEmpty
            $subnets = $section.elements | Where-Object name -eq "${family}ServiceEndpointSubnets"
            if ($family -eq 'storage') {
                $subnets.constraints.required | Should -Match 'storageServiceEndpointAccess\.scenario'
            } else {
                $subnets.constraints.required | Should -Match '\.restrictPublicAccess'
            }
            $form.view.outputs.parameters.infrastructureNetworkingConfig | Should -Match "$sectionName\.${family}ServiceEndpointSubnets"
        }
    }
}

Describe 'Session Host Replacer outbound Storage authorization' {
    BeforeAll {
        $source = Get-Content -LiteralPath $bicepPath -Raw
        $expression = [regex]::Match($source, '(?ms)^var storageServiceEndpointSubnetResourceIds = (.*?)\r?\nvar storagePrivateEndpoint').Groups[1].Value.Trim()
        if (-not $expression) { throw 'Replacer outbound Storage validation expression was not found.' }
        $command = Get-Command bicep -ErrorAction SilentlyContinue
        $configRoot = if ($env:AZURE_CONFIG_DIR) { $env:AZURE_CONFIG_DIR } else { Join-Path $HOME '.azure' }
        $binaryName = if ($env:OS -eq 'Windows_NT') { 'bicep.exe' } else { 'bicep' }
        $bicep = if ($command) { $command.Source } else { Join-Path $configRoot "bin\$binaryName" }
        if (-not (Test-Path -LiteralPath $bicep)) { throw 'Bicep CLI is required for outbound Storage authorization tests.' }
        [IO.File]::WriteAllText((Join-Path $TestDrive 'bicepconfig.json'), '{"experimentalFeaturesEnabled":{"localDeploy":true}}')
        $fixture = @"
targetScope = 'local'
param storagePublicNetworkAccess string = 'EnabledWithRestrictions'
param storagePrivateEndpoint bool = false
param functionAppDelegatedSubnetResourceId string = '/outbound'
param allowedSubnets string[] = []
var resolvedNetworking = {
  storage: {
    serviceEndpointSubnetResourceIds: allowedSubnets
  }
}
var validatedSubnets = $expression
output encodedResults string = base64(string(validatedSubnets))
"@
        [IO.File]::WriteAllText((Join-Path $TestDrive 'outbound.bicep'), $fixture)
        function Invoke-ReplacerOutboundParameters($Mode, $PrivateEndpoint, $Outbound, $Allowed) {
            $subnets = ($Allowed | ForEach-Object { "'$_'" }) -join ', '
            $parameters = @"
using './outbound.bicep'
param storagePublicNetworkAccess = '$Mode'
param storagePrivateEndpoint = $($PrivateEndpoint.ToString().ToLowerInvariant())
param functionAppDelegatedSubnetResourceId = '$Outbound'
param allowedSubnets = [$subnets]
"@
            $path = Join-Path $TestDrive "outbound-$([guid]::NewGuid().ToString('N')).bicepparam"
            [IO.File]::WriteAllText($path, $parameters)
            $raw = @(& $bicep local-deploy $path --format Json 2>&1)
            [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $raw -join [Environment]::NewLine }
        }
    }

    It 'preserves explicit subnet rules for <Name>' -TestCases @(
        @{ Name = 'authorized outbound'; Mode = 'EnabledWithRestrictions'; PrivateEndpoint = $false; Outbound = '/outbound'; Allowed = @('/other', '/outbound') }
        @{ Name = 'case and whitespace differences'; Mode = 'EnabledWithRestrictions'; PrivateEndpoint = $false; Outbound = ' /OUTBOUND '; Allowed = @(' /outbound ') }
        @{ Name = 'private Storage path'; Mode = 'EnabledWithRestrictions'; PrivateEndpoint = $true; Outbound = '/outbound'; Allowed = @('/other') }
        @{ Name = 'disabled public access'; Mode = 'Disabled'; PrivateEndpoint = $false; Outbound = '/outbound'; Allowed = @() }
        @{ Name = 'unrestricted public access'; Mode = 'Enabled'; PrivateEndpoint = $false; Outbound = '/outbound'; Allowed = @() }
        @{ Name = 'no outbound integration'; Mode = 'EnabledWithRestrictions'; PrivateEndpoint = $false; Outbound = ''; Allowed = @('/other') }
    ) {
        param($Name, $Mode, $PrivateEndpoint, $Outbound, $Allowed)
        $result = Invoke-ReplacerOutboundParameters $Mode $PrivateEndpoint $Outbound $Allowed
        $result.ExitCode | Should -Be 0 -Because $result.Output
        $encoded = ($result.Output | ConvertFrom-Json).outputs.encodedResults
        $actual = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded)) | ConvertFrom-Json -NoEnumerate
        ($actual | ConvertTo-Json -Compress -AsArray) | Should -Be ($Allowed | ConvertTo-Json -Compress -AsArray)
    }

    It 'rejects <Name> without silently adding the outbound subnet' -TestCases @(
        @{ Name = 'empty subnet rules'; Allowed = @() }
        @{ Name = 'unrelated subnet rules'; Allowed = @('/other') }
        @{ Name = 'similarly prefixed subnet'; Allowed = @('/outbound-other') }
    ) {
        param($Name, $Allowed)
        $result = Invoke-ReplacerOutboundParameters 'EnabledWithRestrictions' $false '/outbound' $Allowed
        $result.ExitCode | Should -Not -Be 0
        ($result.Output -replace '\s+', ' ') | Should -Match 'infrastructureNetworkingConfig\.storage\.serviceEndpointSubnetResourceIds must include functionAppDelegatedSubnetResourceId'
    }

    It 'passes validated Storage rules while leaving Function App inbound rules independent' {
        $arm = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
        $arm.resources.functionApp.properties.parameters.storageServiceEndpointSubnetResourceIds.value |
            Should -BeExactly "[variables('storageServiceEndpointSubnetResourceIds')]"
        $arm.variables.storageServiceEndpointSubnetResourceIds | Should -Match 'must include functionAppDelegatedSubnetResourceId'
        $arm.variables.functionAppServiceEndpointSubnetResourceIds | Should -Match 'Microsoft.Web service-endpoint access restrictions cannot be combined'
        $arm.variables.functionAppServiceEndpointSubnetResourceIds |
            Should -Match "variables\('resolvedNetworking'\)\.functionApp\.serviceEndpointSubnetResourceIds\)\]$"
    }
}

Describe 'Session Host Replacer PowerShell runtime alignment' {
    BeforeAll {
        $entryPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.bicep'
        $entrySource = Get-Content -LiteralPath $entryPath -Raw
        $arm = Get-Content -LiteralPath ([IO.Path]::ChangeExtension($entryPath, '.json')) -Raw | ConvertFrom-Json
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $infrastructure = $form.view.properties.steps | Where-Object name -eq 'infrastructure'
        $versionControl = $infrastructure.elements | Where-Object name -eq 'powerShellVersion'
        $functionApp = $arm.resources.functionApp.properties.template
    }

    It 'aligns entry and shared runtime defaults to PowerShell 7.6' {
        $entrySource | Should -Match "param powerShellVersion string = '7\.6'"
        $arm.parameters.powerShellVersion.defaultValue | Should -Be '7.6'
        $functionApp.parameters.powerShellVersion.defaultValue | Should -Be '7.6'
        $arm.resources.functionApp.properties.parameters.powerShellVersion.value |
            Should -Be "[parameters('powerShellVersion')]"
    }

    It 'pairs the configured PowerShell worker with .NET 10' {
        $functionApp.resources.functionApp.properties.siteConfig.netFrameworkVersion | Should -Be 'v10.0'
        $functionApp.resources.functionApp.properties.siteConfig.powerShellVersion |
            Should -Be "[parameters('powerShellVersion')]"
    }

    It 'defaults the Portal to PowerShell 7.6 while retaining regional discovery and explicit version selection' {
        $versionControl.defaultValue | Should -Be 'PowerShell 7.6'
        $versionControl.constraints.allowedValues | Should -Match 'functionAppStacksApi'
        $versionControl.constraints.allowedValues | Should -Match 'supportedFunctionsExtensionVersions'
        $versionControl.constraints.required | Should -Be $true
        $form.view.outputs.parameters.powerShellVersion | Should -Be "[steps('infrastructure').powerShellVersion]"
    }
}

Describe 'Session Host Replacer App Service Plan resource-group selection' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $infrastructure = $form.view.properties.steps | Where-Object { $_.name -eq 'infrastructure' }
        $resourceGroupsApi = $infrastructure.elements | Where-Object { $_.name -eq 'resourceGroupsApi' }
        $resourceGroup = $infrastructure.elements | Where-Object { $_.name -eq 'resourceGroup' }
        $serverFarmsApi = $infrastructure.elements | Where-Object { $_.name -eq 'serverFarmsApi' }
    }

    It 'uses the subscription selected in Basics without another subscription picker' {
        ($infrastructure.elements | Where-Object { $_.name -eq 'appServicePlanSubscription' }) | Should -BeNullOrEmpty
        $resourceGroupsApi.condition | Should -Be "[not(empty(steps('basics').subscription.id))]"
        $resourceGroupsApi.request.path | Should -Be "[concat(steps('basics').subscription.id, '/resourcegroups?api-version=2021-04-01')]"
        $serverFarmsApi.request.path | Should -Be "[concat(steps('basics').subscription.id, '/providers/Microsoft.Web/serverfarms?api-version=2024-11-01')]"
    }

    It 'lists only resource groups in the selected Function App region' {
        $resourceGroup.constraints.allowedValues | Should -Match "filter\(steps\('infrastructure'\)\.resourceGroupsApi\.value"
        $resourceGroup.constraints.allowedValues | Should -Match "equals\(toLower\(rg\.location\), toLower\(steps\('basics'\)\.location\.name\)\)"
    }

    It 'defaults to the first operations resource group in that region' {
        $resourceGroup.defaultValue | Should -Match "contains\(toLower\(rg\.name\), 'operations'\)"
        $resourceGroup.defaultValue | Should -Match "equals\(toLower\(rg\.location\), toLower\(steps\('basics'\)\.location\.name\)\)"
        $resourceGroup.defaultValue | Should -Match "first\(map\(filter\("
        $resourceGroup.defaultValue | Should -Match "\(rg\) => rg\.name"
    }
}

Describe 'Session Host Replacer Infrastructure identity controls' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $infrastructure = $form.view.properties.steps | Where-Object name -eq infrastructure
        $configuration = $form.view.properties.steps | Where-Object name -eq replacerConfig
        $identityType = $infrastructure.elements | Where-Object name -eq identityType
        $selector = $infrastructure.elements | Where-Object name -eq sessionHostReplacerUserAssignedIdentity
        $api = $infrastructure.elements | Where-Object name -eq sessionHostReplacerUserAssignedIdentitiesApi
    }

    It 'places the controller identity controls only on Infrastructure with the same submitted choices' {
        foreach ($name in @('identityTypeHeader', 'identityTypeInfoBox', 'identityType', 'sessionHostReplacerUserAssignedIdentitiesApi', 'sessionHostReplacerUserAssignedIdentity')) {
            @($infrastructure.elements | Where-Object name -eq $name).Count | Should -Be 1
            $configuration.elements.name | Should -Not -Contain $name
        }
        $identityType.constraints.allowedValues.value | Should -Be @('SystemAssigned', 'UserAssigned')
        $identityType.defaultValue | Should -Be 'System-Assigned (Automatic)'
        $identityType.defaultValue | Should -BeIn $identityType.constraints.allowedValues.label
        ($form | ConvertTo-Json -Depth 100) | Should -Not -Match "steps\('replacerConfig'\)\.(identityType|sessionHostReplacerUserAssigned)"
    }

    It 'retains cleanup gating and suppresses a hidden user-assigned identity' {
        foreach ($scenario in @(
            @{ machineIdentity = 'ActiveDirectoryDomainServices'; entra = $false; intune = $false; required = $false }
            @{ machineIdentity = 'ActiveDirectoryDomainServices'; entra = $true; intune = $false; required = $true }
            @{ machineIdentity = 'ActiveDirectoryDomainServices'; entra = $false; intune = $true; required = $true }
            @{ machineIdentity = 'EntraID'; entra = $false; intune = $false; required = $true }
        )) {
            foreach ($mode in @('SystemAssigned', 'UserAssigned')) {
                $state = @{
                    basics = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } }
                    hosts = @{ identity = @{ machineIdentity = $scenario.machineIdentity } }
                    replacerConfig = @{ removeEntraDevice = $scenario.entra; removeIntuneDevice = $scenario.intune }
                    infrastructure = @{ identityType = $mode; sessionHostReplacerUserAssignedIdentity = '/identity/chosen' }
                }
                $requiresSelection = $scenario.required -and $mode -eq 'UserAssigned'
                Invoke-CuiExpression $identityType.visible $state | Should -Be $scenario.required
                Invoke-CuiExpression $selector.visible $state | Should -Be $requiresSelection
                Invoke-CuiExpression $selector.constraints.required $state | Should -Be $requiresSelection
                Invoke-CuiExpression $api.condition $state | Should -Be $requiresSelection
                $expected = if ($requiresSelection) { '/identity/chosen' } else { '' }
                Invoke-CuiExpression $form.view.outputs.parameters.sessionHostReplacerUserAssignedIdentityResourceId $state | Should -Be $expected
            }
        }
    }

    It 'reads identity inventory from Infrastructure and retains same-region eligibility' {
        $state = @{
            basics = @{ subscription = @{ id = '/subscriptions/test' }; location = @{ name = 'eastus' } }
            infrastructure = @{ sessionHostReplacerUserAssignedIdentitiesApi = @{ value = @(
                @{ name = 'local'; id = '/subscriptions/test/resourceGroups/security/providers/Microsoft.ManagedIdentity/userAssignedIdentities/local'; location = 'EastUS' }
                @{ name = 'remote'; id = '/subscriptions/test/resourceGroups/security/providers/Microsoft.ManagedIdentity/userAssignedIdentities/remote'; location = 'westus' }
            ) } }
        }
        $choices = Invoke-CuiExpression $selector.constraints.allowedValues $state -PortalLambdaScope
        $choices.Count | Should -Be 1
        $choices[0].label | Should -Be 'local'
        $choices[0].value | Should -Be $state.infrastructure.sessionHostReplacerUserAssignedIdentitiesApi.value[0].id
        Invoke-CuiExpression $api.request.path $state | Should -Be '/subscriptions/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities?api-version=2023-01-31'
    }
}

Describe 'Session Host Replacer dedicated resource-group selection' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.json') -Raw | ConvertFrom-Json
        $infrastructure = $form.view.properties.steps | Where-Object name -eq 'infrastructure'
        $advanced = $form.view.properties.steps | Where-Object name -eq 'advanced'
        $selector = $infrastructure.elements | Where-Object name -eq 'functionAppResourceGroup'
        $lookup = $advanced.elements | Where-Object name -eq 'functionAppName_rePUT'
        $naming = $advanced.elements | Where-Object name -eq 'infrastructureNaming'
        $nameOverride = $naming.elements | Where-Object name -eq 'functionAppNameOverride'
    }

    It 'defaults the independent replacer selector to the hosts RG display label' {
        $selector.type | Should -Be 'Microsoft.Common.DropDown'
        $selector.label | Should -Be 'Session Host Replacer Resource Group'
        $selector.defaultValue | Should -Be "[if(empty(steps('hosts').scope.resourceGroup), '', steps('hosts').scope.resourceGroup.name)]"
        $infrastructure.elements.name | Should -Not -Contain 'customizeFunctionAppResourceGroup'
        $selector.visible | Should -BeNullOrEmpty
        $selector.constraints.required | Should -BeTrue
        Invoke-CuiExpression $selector.defaultValue @{} | Should -Be ''
        $state = @{ hosts = @{ scope = @{ resourceGroup = @{ name = 'hosts' } } } }
        Invoke-CuiExpression $selector.defaultValue $state | Should -Be 'hosts'
    }

    It 'keeps RG lookup before its selector and places VNet integration with networking' {
        $infrastructure.elements[0].name | Should -Be 'resourceGroupsApi'
        $visibleControls = @($infrastructure.elements | Where-Object {
            $_.type -ne 'Microsoft.Solutions.ArmApiControl' -and $_.visible -ne $false
        })
        $visibleControls[0].name | Should -Be 'functionAppResourceGroup'
        $visibleControls[1].name | Should -Be 'functionAppResourceGroupInfo'
        $visibleControls[2].name | Should -Be 'identityTypeHeader'
        $infrastructure.elements.name | Should -Not -Contain 'enableVnetIntegration'
        $networking = $form.view.properties.steps | Where-Object name -eq networking
        $names = @($networking.elements.name)
        $names | Should -Contain 'enableVnetIntegration'
        $names | Should -Contain 'virtualNetworkSelection'
        [array]::IndexOf($names, 'outboundAccess') | Should -BeGreaterThan ([array]::IndexOf($names, 'enableVnetIntegration'))
        $outbound = $networking.elements | Where-Object name -eq outboundAccess
        $outbound.elements.name | Should -Not -Contain 'enableVnetIntegration'
        $outbound.elements.name | Should -Not -Contain 'virtualNetwork'
        $outbound.elements[0].name | Should -Be 'functionAppOutboundSubnet'
    }

    It 'offers existing deployment-subscription groups without constraining their metadata location' {
        $api = $infrastructure.elements | Where-Object name -eq 'resourceGroupsApi'
        $api.condition | Should -Be "[not(empty(steps('basics').subscription.id))]"
        $api.request.path | Should -Be "[concat(steps('basics').subscription.id, '/resourcegroups?api-version=2021-04-01')]"
        $selector.constraints.allowedValues | Should -Match "^.map\(steps\('infrastructure'\)\.resourceGroupsApi\.value"
        $selector.constraints.allowedValues | Should -Not -Match 'filter\('
        $selector.constraints.allowedValues | Should -Match 'rg\.name'
        $selector.constraints.allowedValues | Should -Match 'rg\.id'
    }

    It 'exports the selected group directly without changing the hosts scope' {
        $state = @{
            hosts = @{ scope = @{ resourceGroup = @{ name = 'hosts' } } }
            infrastructure = @{ functionAppResourceGroup = @{ name = 'custom' } }
        }
        foreach ($selectedGroup in @('hosts', 'custom')) {
            $state.infrastructure.functionAppResourceGroup.name = $selectedGroup
            Invoke-CuiExpression $form.view.outputs.parameters.functionAppResourceGroupName $state | Should -Be $selectedGroup
        }
        $form.view.outputs.parameters.functionAppResourceGroupName | Should -Be "[steps('infrastructure').functionAppResourceGroup.name]"
        $template.parameters.functionAppResourceGroupName.type | Should -Be 'string'
        $template.parameters.functionAppResourceGroupName.defaultValue | Should -Be "[last(split(parameters('virtualMachinesResourceGroupId'), '/'))]"
        $form.view.outputs.parameters.virtualMachinesResourceGroupId | Should -Be "[steps('hosts').scope.resourceGroup.id]"
    }

    It 'keeps the existing hosting plan placement independent of the replacer RG' {
        $form.view.outputs.parameters.appServicePlanResourceGroupName |
            Should -Be "[if(steps('infrastructure').useExistingHostingPlan, '', coalesce(steps('infrastructure').resourceGroup.name, ''))]"
        $form.view.outputs.parameters.existingAppServicePlanResourceId |
            Should -Be "[if(steps('infrastructure').useExistingHostingPlan, steps('infrastructure').appServicePlan, '')]"
        $template.resources.hostingPlan.resourceGroup | Should -Be "[variables('aspResourceGroupName')]"
        $template.variables.aspResourceGroupName |
            Should -Be "[if(empty(parameters('appServicePlanResourceGroupName')), parameters('functionAppResourceGroupName'), parameters('appServicePlanResourceGroupName'))]"
    }

    It 'scopes dedicated infrastructure to the selected group but leaves the workbook with its workspace' {
        foreach ($moduleName in @('functionApp', 'templateSpec', 'storageCmk')) {
            $template.resources.$moduleName.resourceGroup | Should -Be "[parameters('functionAppResourceGroupName')]"
        }
        $template.resources.workbook.resourceGroup | Should -Be "[variables('workbookResourceGroupName')]"
        $template.variables.workbookResourceGroupName | Should -Match "parameters\('logAnalyticsWorkspaceResourceId'\)"
    }

    It 'waits for the selected group before reading an existing custom-named Function App' {
        $state = @{
            basics = @{ subscription = @{ id = '/subscriptions/deployment' } }
            hosts = @{ scope = @{ resourceGroup = @{ name = 'hosts'; id = '/subscriptions/other/resourceGroups/hosts' } } }
            infrastructure = @{ functionAppResourceGroup = @{ name = 'custom'; id = '/subscriptions/deployment/resourceGroups/custom' } }
            advanced = @{ infrastructureNaming = @{ enableCustomNames = $true; functionAppNameOverride = 'test-shr' } }
        }
        foreach ($selectedGroup in @('hosts', 'custom')) {
            $state.infrastructure.functionAppResourceGroup = @{ name = $selectedGroup; id = "/subscriptions/deployment/resourceGroups/$selectedGroup" }
            Invoke-CuiExpression $lookup.condition $state | Should -BeTrue
            Invoke-CuiExpression $lookup.request.path $state | Should -Be "/subscriptions/deployment/resourceGroups/$selectedGroup/providers/Microsoft.Web/sites/test-shr?api-version=2022-03-01"
        }
        [void]$state.infrastructure.Remove('functionAppResourceGroup')
        Invoke-CuiExpression $lookup.condition $state | Should -BeFalse
    }

    It 'accepts an existing custom name only at the selected replacer scope' {
        $existingNameValidation = @($nameOverride.constraints.validations | Where-Object { $_.isValid -match 'functionAppName_rePUT' })
        $existingNameValidation.Count | Should -Be 1
        $state = @{
            basics = @{ subscription = @{ id = '/subscriptions/deployment' } }
            hosts = @{ scope = @{ resourceGroup = @{ name = 'hosts' } } }
            infrastructure = @{ functionAppResourceGroup = @{ id = '/subscriptions/deployment/resourceGroups/custom' } }
            advanced = @{
                infrastructureNaming = @{ functionAppNameOverride = 'test-shr' }
                functionApp_checkNameAvailability = @{ nameAvailable = $false; reason = 'AlreadyExists' }
            }
        }
        foreach ($selectedGroup in @('hosts', 'custom')) {
            $state.infrastructure.functionAppResourceGroup.id = "/subscriptions/deployment/resourceGroups/$selectedGroup"
            $state.advanced.functionAppName_rePUT = @{ id = "/subscriptions/deployment/resourceGroups/$selectedGroup/providers/Microsoft.Web/sites/test-shr" }
            Invoke-CuiExpression $existingNameValidation[0].isValid $state | Should -BeTrue
            $state.advanced.functionAppName_rePUT = @{ id = '/subscriptions/other/resourceGroups/hosts/providers/Microsoft.Web/sites/test-shr' }
            Invoke-CuiExpression $existingNameValidation[0].isValid $state | Should -BeFalse
        }
    }

    It 'warns about the state-loss and migration boundary using literal text' {
        $notice = $infrastructure.elements | Where-Object name -eq 'functionAppResourceGroupInfo'
        $notice.type | Should -Be 'Microsoft.Common.InfoBox'
        $notice.visible | Should -BeNullOrEmpty
        $notice.options.style | Should -Be 'Warning'
        $notice.options.text | Should -Not -Match '^\['
        $notice.options.text | Should -Match 'does not move an existing deployment'
        $notice.options.text | Should -Match 'deletes SHR operation and recovery state'
        $notice.options.text | Should -Match 'Do not delete'
    }

    It 'keeps every Portal parameter mapped to the entry-template contract' {
        foreach ($parameter in $form.view.outputs.parameters.PSObject.Properties.Name) {
            ($parameter -in $template.parameters.PSObject.Properties.Name) | Should -Be $true
        }
        $form.view.outputs.kind | Should -Be 'Subscription'
        $form.view.outputs.subscriptionId | Should -Be "[steps('basics').subscription.id]"
    }
}

Describe 'Session Host Replacer maintenance request contract' {
    BeforeAll {
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force
    }

    It 'parses a guarded one-time request and computes its UTC window' {
            $request = ConvertFrom-MaintenanceRequest -RequestJson (@{
                requestId = '11111111-1111-1111-1111-111111111111'
                approvedImageVersion = '2.0.0'
                scheduledDateTimeUtc = '2026-09-20T01:00:00Z'
                windowDurationMinutes = 240
                maxVmsRemoved = 2
                logOffDelayMinutes = 15
                logOffMessage = 'Save your work.'
                forceSignOut = $true
                allowFullPoolOutage = $false
            } | ConvertTo-Json -Compress)

            $request.RequestId | Should -Be '11111111-1111-1111-1111-111111111111'
            $request.WindowEndUtc.ToUniversalTime().ToString('o') | Should -Be '2026-09-20T05:00:00.0000000Z'
            $request.ForceSignOut | Should -Be $true
        }

    It 'rejects requests without explicit forced sign-out authorization' {
            $json = @{
                requestId = '11111111-1111-1111-1111-111111111111'
                approvedImageVersion = '2.0.0'
                scheduledDateTimeUtc = '2026-09-20T01:00:00Z'
                windowDurationMinutes = 240
                maxVmsRemoved = 2
                logOffDelayMinutes = 15
                logOffMessage = 'Save your work.'
                forceSignOut = $false
                allowFullPoolOutage = $false
            } | ConvertTo-Json -Compress

            { ConvertFrom-MaintenanceRequest -RequestJson $json } |
                Should -Throw -ExpectedMessage '*MaintenanceRequest forceSignOut must be true.*'
        }

    It 'does not replay a completed request' {
            $request = [PSCustomObject]@{
                RequestId = '11111111-1111-1111-1111-111111111111'
                ScheduledDateTimeUtc = [datetime]'2026-09-20T01:00:00Z'
                WindowEndUtc = [datetime]'2026-09-20T05:00:00Z'
                ApprovedImageVersion = '2.0.0'
            }
            $state = [PSCustomObject]@{
                ActiveMaintenanceRequestId = ''
                CompletedMaintenanceRequestId = $request.RequestId
            }

            $decision = Get-MaintenanceExecutionDecision `
                -Request $request `
                -DeploymentState $state `
                -CurrentDateTime ([datetime]'2026-09-20T02:00:00Z')

            $decision.Status | Should -Be 'Completed'
            $decision.CanStartNewBatch | Should -Be $false
        }

    It 'continues recovery after the window but starts no new batch' {
            $request = [PSCustomObject]@{
                RequestId = '11111111-1111-1111-1111-111111111111'
                ScheduledDateTimeUtc = [datetime]'2026-09-20T01:00:00Z'
                WindowEndUtc = [datetime]'2026-09-20T05:00:00Z'
                ApprovedImageVersion = '2.0.0'
            }
            $state = [PSCustomObject]@{
                ActiveMaintenanceRequestId = $request.RequestId
                CompletedMaintenanceRequestId = ''
            }

            $decision = Get-MaintenanceExecutionDecision `
                -Request $request `
                -DeploymentState $state `
                -CurrentDateTime ([datetime]'2026-09-20T05:30:00Z') `
                -LatestImageVersion '2.0.0'

            $decision.Status | Should -Be 'RecoveryOnly'
            $decision.CanStartNewBatch | Should -Be $false
            $decision.MustContinueRecovery | Should -Be $true
        }

    It 'pins gallery and marketplace image references to the approved version' {
            $gallery = Set-MaintenanceApprovedImageVersion `
                -SessionHostParameters @{ ImageReference = @{ id = '/subscriptions/test/resourceGroups/images/providers/Microsoft.Compute/galleries/gallery/images/avd' } } `
                -ApprovedImageVersion '2.0.0'
            $marketplace = Set-MaintenanceApprovedImageVersion `
                -SessionHostParameters @{ ImageReference = @{ publisher = 'publisher'; offer = 'offer'; sku = 'sku'; version = 'latest' } } `
                -ApprovedImageVersion '3.0.0'

            $gallery.ImageReference.id | Should -BeLike '*/versions/2.0.0'
            $marketplace.ImageReference.version | Should -Be '3.0.0'
    }

    It 'requires explicit outage authorization before a one-host maintenance deletion' {
            Mock Get-VMPowerStates -ModuleName SessionHostReplacer.Planning { @{} }
            Mock Write-LogEntry -ModuleName SessionHostReplacer.Planning {}
            $sessionHost = [PSCustomObject]@{
                SessionHostName = 'avd-01'
                ResourceId = '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-01'
                Status = 'Available'
                AllowNewSession = $true
                IsUnavailable = $false
                SessionHostHealthCheckResults = @(
                    [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
                )
            }

            $blocked = Get-SessionHostDeletionSafety `
                -ARMToken 'test-token' `
                -SessionHosts @($sessionHost) `
                -DeletionCandidates @($sessionHost) `
                -TargetSessionHostCount 1 `
                -MinimumCapacityPercentage 80 `
                -ReplacementMode MaintenanceWindow
            $authorized = Get-SessionHostDeletionSafety `
                -ARMToken 'test-token' `
                -SessionHosts @($sessionHost) `
                -DeletionCandidates @($sessionHost) `
                -TargetSessionHostCount 1 `
                -MinimumCapacityPercentage 80 `
                -ReplacementMode MaintenanceWindow `
                -MaintenanceAllowFullPoolOutage $true

            $blocked.SafeCandidates.Count | Should -Be 0
            $authorized.SafeCandidates.Count | Should -Be 1
    }

    It 'calls the AVD logoff operation and verifies sessions are gone' {
            $script:sessionQueryCount = 0
            Mock Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle {
                param ($Method, $Uri)
                if ($Method -eq 'Get') {
                    $script:sessionQueryCount++
                    if ($script:sessionQueryCount -eq 1) {
                        return @(
                            [PSCustomObject]@{
                                name = 'hostPools/hp/sessionHosts/avd-01/userSessions/7'
                            }
                        )
                    }
                    return @()
                }

            }

            $result = Remove-SessionHostUserSessions `
                -ARMToken 'test-token' `
                -SessionHostName 'avd-01.contoso.test' `
                -HostPoolSubscriptionId 'test' `
                -HostPoolName 'hp-test' `
                -ResourceGroupName 'hosts' `
                -ResourceManagerUri 'https://management.azure.com'

            $result.RequestedLogoffCount | Should -Be 1
            $result.RemainingSessionCount | Should -Be 0
            Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 1 -ParameterFilter {
                $Method -eq 'Post' -and $Uri -like '*/userSessions/7/logoff?api-version=2024-04-03'
            }
    }

    It 'provides a guarded scheduling command that preserves unrelated app settings' {
        $scriptPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\tools\Start-SessionHostMaintenanceReplacement.ps1'
        $tokens = $null
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $scriptPath,
            [ref]$tokens,
            [ref]$errors
        ) | Out-Null
        $script = Get-Content -LiteralPath $scriptPath -Raw

        $errors.Count | Should -Be 0
        $script | Should -Match 'SupportsShouldProcess'
        $script | Should -Match 'if \(-not \$ForceSignOut\)'
        $script | Should -Match "ReplacementMode must be DeleteFirst"
        $script | Should -Match 'temporarily overrides its configured DeleteFirst behavior'
        $script | Should -Match 'shutdown-retention VMs exist'
        $script | Should -Match 'properties = \$settings'
        $script | Should -Match 'ReplaceExistingRequest'
    }
}

Describe 'Session Host Replacer shutdown retention form behavior' {
        BeforeAll {
            $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
            $configStep = $form.view.properties.steps | Where-Object { $_.name -eq 'replacerConfig' }
            $replacementMode = $configStep.elements | Where-Object { $_.name -eq 'replacementMode' }
            $shutdownRetentionHeader = $configStep.elements | Where-Object { $_.name -eq 'shutdownRetentionHeader' }
            $shutdownRetentionInfoBox = $configStep.elements | Where-Object { $_.name -eq 'shutdownRetentionInfoBox' }
            $enableShutdownRetention = $configStep.elements | Where-Object { $_.name -eq 'enableShutdownRetention' }
            $shutdownRetentionDays = $configStep.elements | Where-Object { $_.name -eq 'shutdownRetentionDays' }
            $tagShutdownTimestamp = $configStep.elements | Where-Object { $_.name -eq 'tagShutdownTimestamp' }
            $outputs = $form.view.outputs.parameters
    }

    It 'uses the Side-by-Side display label as the dropdown default' {
        $replacementMode.defaultValue | Should -Be 'Side-by-Side (Add then Delete)'
        ($replacementMode.constraints.allowedValues | Where-Object { $_.label -eq $replacementMode.defaultValue }).value | Should -Be 'SideBySide'
    }

    It 'shows shutdown retention controls only in Side-by-Side mode' {
        $sideBySideVisibility = "[equals(steps('replacerConfig').replacementMode, 'SideBySide')]"
        $shutdownRetentionHeader.visible | Should -Be $sideBySideVisibility
        $shutdownRetentionInfoBox.visible | Should -Be $sideBySideVisibility
        $enableShutdownRetention.visible | Should -Be $sideBySideVisibility
        $shutdownRetentionDays.visible | Should -Be "[and(equals(steps('replacerConfig').replacementMode, 'SideBySide'), steps('replacerConfig').enableShutdownRetention)]"
        $tagShutdownTimestamp.visible | Should -Be "[and(equals(steps('replacerConfig').replacementMode, 'SideBySide'), steps('replacerConfig').enableShutdownRetention)]"
    }

    It 'disables shutdown retention in outputs for Delete-First mode' {
        $outputs.enableShutdownRetention | Should -Be "[if(equals(steps('replacerConfig').replacementMode, 'SideBySide'), steps('replacerConfig').enableShutdownRetention, false)]"
        $outputs.shutdownRetentionDays | Should -Be "[if(and(equals(steps('replacerConfig').replacementMode, 'SideBySide'), steps('replacerConfig').enableShutdownRetention), steps('replacerConfig').shutdownRetentionDays, 3)]"
        $outputs.tagShutdownTimestamp | Should -Be "[if(and(equals(steps('replacerConfig').replacementMode, 'SideBySide'), steps('replacerConfig').enableShutdownRetention), steps('replacerConfig').tagShutdownTimestamp, 'AutoReplaceShutdownTimestamp')]"
    }
}

Describe 'Session Host Maintenance script-only operation' {
    BeforeAll {
        $publisher = Get-Content -LiteralPath (Join-Path $repoRoot 'tools\New-TemplateSpecs.ps1') -Raw
        $workbook = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\modules\workBook\workbookTemplate.json') -Raw | ConvertFrom-Json
    }

    It 'keeps all operator scripts under tools and out of the runtime folder' {
        $root = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer'
        $names = @('Invoke-SessionHostRollback.ps1', 'Repair-SessionHostReplacerOperation.ps1',
            'Set-GraphPermissions.ps1', 'Set-SessionHostReplacerConfiguration.ps1',
            'Start-SessionHostMaintenanceReplacement.ps1')
        foreach ($name in $names) {
            Test-Path -LiteralPath (Join-Path $root "tools\$name") | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $root $name) | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $root "functions\$name") | Should -BeFalse
        }
        $guidance = ($workbook.items | Where-Object name -EQ 'configuration-page').content.items |
            Where-Object name -EQ 'config-management-guidance'
        $guidance.content.json | Should -Match 'tools/Set-SessionHostReplacerConfiguration\.ps1'
        $guidance.content.json | Should -Match 'tools/Start-SessionHostMaintenanceReplacement\.ps1'
    }

    It 'does not publish the retired maintenance add-on' {
        foreach ($file in @('main.bicep', 'main.json', 'uiFormDefinition.json')) {
            Test-Path -LiteralPath (Join-Path $repoRoot "deployments\add-ons\sessionHostMaintenance\$file") | Should -BeFalse
        }
        $publisher | Should -Not -Match "Purpose = 'session-host-maintenance'"
        $publisher | Should -Not -Match "FolderName = 'sessionHostMaintenance'"
    }

    It 'retains the existing manual drain and restore script' {
        $scriptPath = Join-Path $repoRoot 'deployments\Set-SessionHostMaintenanceMode.ps1'
        $tokens = $null
        $errors = $null
        [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors) | Out-Null
        $errors.Count | Should -Be 0
        $script = Get-Content -LiteralPath $scriptPath -Raw
        $script | Should -Match "ValidateSet\('Drain', 'Restore'\)"
        $script | Should -Match 'Update-AzWvdSessionHost'
        $script | Should -Match 'Update-AzTag'
        $script | Should -Not -Match 'MaintenanceRequest|Remove-AzVM|Remove-AzWvdSessionHost'
    }

    It 'documents script scheduling without a retired Template Spec link' {
        $configurationPage = $workbook.items | Where-Object name -EQ 'configuration-page'
        $configurationPage.content.items.name | Should -Not -Contain 'maintenance-scheduler-parameters'
        $configurationPage.content.items.name | Should -Not -Contain 'maintenance-scheduler-link'
        $guidance = ($configurationPage.content.items | Where-Object name -EQ 'config-management-guidance').content.json
        $guidance | Should -Match 'Start-SessionHostMaintenanceReplacement\.ps1'
        $guidance | Should -Match 'Set-SessionHostMaintenanceMode\.ps1'
        $guidance | Should -Match 'No separate maintenance Template Spec is required'
    }

}

Describe 'Session Host Replacer device cleanup requirements' {
    BeforeAll {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $configStep = $form.view.properties.steps | Where-Object { $_.name -eq 'replacerConfig' }
        $removeEntraDevice = $configStep.elements | Where-Object { $_.name -eq 'removeEntraDevice' }
        $entraCleanupInfo = $configStep.elements | Where-Object { $_.name -eq 'entraDeleteFirstCleanupInfoBox' }
        $entraIntuneWarning = $configStep.elements | Where-Object { $_.name -eq 'entraIntuneCleanupRecommendationInfoBox' }
        $hybridIntuneWarning = $configStep.elements | Where-Object { $_.name -eq 'hybridIntuneCleanupRecommendationInfoBox' }
        $outputs = $form.view.outputs.parameters
        $bicepPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.bicep'
        $runPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\run.ps1'
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $runScript = Get-Content -LiteralPath $runPath -Raw
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force
    }

    It 'requires native Entra cleanup in every mode including SideBySide vacant slots' {
        $removeEntraDevice.constraints.required | Should -Be "[equals(steps('hosts').identity.machineIdentity, 'EntraID')]"
        $entraCleanupInfo.visible | Should -Be "[equals(steps('hosts').identity.machineIdentity, 'EntraID')]"
        $outputs.removeEntraDevice | Should -Not -Match 'DeleteFirst|MaintenanceWindow'
    }

    It 'requires native Intune cleanup when enrolled but keeps hybrid cleanup optional' {
        $entraIntuneWarning.visible | Should -Match "steps\('hosts'\)\.management\.intune"
        $entraIntuneWarning.visible | Should -Match "not\(steps\('replacerConfig'\)\.removeIntuneDevice\)"
        $hybridIntuneWarning.visible | Should -Match "ActiveDirectoryDomainServices"
        $hybridIntuneWarning.visible | Should -Match "not\(steps\('replacerConfig'\)\.removeIntuneDevice\)"
        $intuneControl = $configStep.elements | Where-Object { $_.name -eq 'removeIntuneDevice' }
        $intuneControl.constraints.required | Should -Be "[and(equals(steps('hosts').identity.machineIdentity, 'EntraID'), steps('hosts').management.intune)]"
        $outputs.removeIntuneDevice | Should -Match "steps\('hosts'\)\.management\.intune"
    }

    It 'forces the effective Entra cleanup setting in Bicep for exact-name Entra join' {
        $bicep | Should -Match "var effectiveRemoveEntraDevice = removeEntraDevice \|\| isEntraJoined"
        $bicep | Should -Match "var effectiveRemoveIntuneDevice = removeIntuneDevice \|\| isEntraJoined && intuneEnrollment"
        $bicep | Should -Match "name: 'RemoveEntraDevice'\s+value: string\(effectiveRemoveEntraDevice\)"
        $bicep | Should -Match "name: 'RemoveIntuneDevice'\s+value: string\(effectiveRemoveIntuneDevice\)"
    }

    It 'fails closed at runtime if the required setting is manually disabled' {
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Core {}
        foreach ($identitySolution in @('EntraId', 'EntraKerberos-Hybrid', 'EntraKerberos-CloudOnly')) {
            $thrownMessage = $null
            try {
                Assert-DeviceCleanupConfiguration `
                    -ReplacementMode DeleteFirst `
                    -IdentitySolution $identitySolution `
                    -RemoveEntraDevice $false `
                    -RemoveIntuneDevice $false
            }
            catch {
                $thrownMessage = $_.Exception.Message
            }

            $thrownMessage | Should -Match 'RemoveEntraDevice must be enabled'
        }

        Assert-MockCalled Write-LogEntry -ModuleName SessionHostReplacer.Core -Times 3 -Exactly -ParameterFilter {
            $Level -eq 'Error'
        }
        $runScript | Should -Match 'Assert-DeviceCleanupConfiguration'
    }

    It 'does not require Intune cleanup or Entra cleanup for hybrid join' {
        {
            Assert-DeviceCleanupConfiguration `
                -ReplacementMode DeleteFirst `
                -IdentitySolution ActiveDirectoryDomainServices `
                -RemoveEntraDevice $false `
                -RemoveIntuneDevice $false
        } | Should -Not -Throw

        {
            Assert-DeviceCleanupConfiguration `
                -ReplacementMode DeleteFirst `
                -IdentitySolution EntraId `
                -RemoveEntraDevice $true `
                -RemoveIntuneDevice $false `
                -IntuneEnrollment $true
        } | Should -Not -Throw
    }
}

Describe 'Session Host Replacer shutdown retention scaling protection' {
    BeforeAll {
        $bicepPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.bicep'
        $runPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\run.ps1'
        $lifecyclePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.Lifecycle.psm1'
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $runScript = Get-Content -LiteralPath $runPath -Raw
        $lifecycleScript = Get-Content -LiteralPath $lifecyclePath -Raw
    }

    It 'enables shutdown retention only for Side-by-Side mode at deployment and runtime' {
        $bicep | Should -Match "var effectiveEnableShutdownRetention = replacementMode == 'SideBySide' && enableShutdownRetention"
        $bicep | Should -Match "name: 'EnableShutdownRetention'\s+value: string\(effectiveEnableShutdownRetention\)"
        $runScript | Should -Match ([regex]::Escape('$enableShutdownRetention = $replacementMode -eq ''SideBySide'' -and (Read-FunctionAppSetting EnableShutdownRetention -AsBoolean)'))
        $lifecycleScript | Should -Match ([regex]::Escape('$EnableShutdownRetention = $ReplacementMode -eq ''SideBySide'' -and $EnableShutdownRetention'))
    }

    It 'accepts an empty retention VM list without querying Azure' {
        $powerStates = Get-VMPowerStates -ARMToken 'test-token' -VMResourceIds @()

        $powerStates.GetType().Name | Should -Be 'Hashtable'
        $powerStates.Count | Should -Be 0
    }

    It 'excludes only retention-tagged hosts confirmed stopped or deallocated' {
        $powerStatePosition = $runScript.IndexOf('$shutdownRetentionPowerStates = Get-VMPowerStates')
        $retentionFilterPosition = $runScript.IndexOf('$hostsInShutdownRetention += $sessionHost')

        $powerStatePosition | Should -BeGreaterThan -1
        $retentionFilterPosition | Should -BeGreaterThan $powerStatePosition
        $runScript | Should -Match 'if \(-not \$shutdownRetentionPowerStates\[\$sessionHost\.ResourceId\]\)[\s\S]+Removed stale shutdown retention tag from active VM'
    }

    It 'deletes expired retained VMs only after confirming they are powered off' {
        $powerStatePosition = $lifecycleScript.IndexOf('$shutdownVMPowerStates = Get-VMPowerStates')
        $deletePosition = $lifecycleScript.IndexOf('has exceeded retention period - deleting')

        $powerStatePosition | Should -BeGreaterThan -1
        $deletePosition | Should -BeGreaterThan $powerStatePosition
        $lifecycleScript | Should -Match 'if \(-not \$shutdownVMPowerStates\[\$vmId\]\)[\s\S]+skipping retention cleanup'
    }

    It 'restores the scaling exclusion tag before retained hosts are filtered out' {
        $retentionFilterPosition = $runScript.IndexOf('$sessionHostsFiltered = $sessionHostsFiltered | Where-Object')
        $restorePosition = $runScript.IndexOf('Restoring scaling plan exclusion tag on shutdown retention VM')

        $restorePosition | Should -BeGreaterThan -1
        $retentionFilterPosition | Should -BeGreaterThan $restorePosition
        $runScript | Should -Match 'PSObject\.Properties\.Name -notcontains \$tagScalingPlanExclusionTag[\s\S]+operation\s+= ''Merge'''
    }

    It 'protects hosts newly placed into retention from same-run tag cleanup' {
        $runScript | Should -Match '\$retainedSessionHostNames = @\(@\(\$hostsInShutdownRetention\.SessionHostName\) \+ @\(\$deletionResults\.SuccessfulShutdowns\) \| Select-Object -Unique\)'
        $runScript | Should -Match '\$shutdownRetentionVMs = @\(\$shutdownRetentionVMs \+ @\(\$deletionResults\.SuccessfulShutdowns\) \| Select-Object -Unique\)'
    }
}

Describe 'Session Host Replacer scaling-aware readiness' {
    BeforeAll {
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force

        $latestImage = [PSCustomObject]@{
            Definition = '/subscriptions/test/resourceGroups/images/providers/Microsoft.Compute/galleries/gallery/images/avd'
            Version = '1.2.3'
        }
        $imageIdentity = "$($latestImage.Definition)|$($latestImage.Version)".ToLowerInvariant()
        $hashAlgorithm = [System.Security.Cryptography.SHA256]::Create()
        try {
            $validatedImageToken = [System.BitConverter]::ToString(
                $hashAlgorithm.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($imageIdentity))
            ).Replace('-', '').ToLowerInvariant()
        }
        finally {
            $hashAlgorithm.Dispose()
        }

        function New-ReadinessHost {
            param (
                [int] $Index,
                [string] $Status = 'Available',
                [bool] $AllowNewSession = $true,
                [hashtable] $Tags = @{},
                [string] $HealthCheckResult = 'HealthCheckSucceeded'
            )

            [PSCustomObject]@{
                SessionHostName = "avd-$Index"
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-$Index"
                ImageDefinition = $latestImage.Definition
                ImageVersion = $latestImage.Version
                Status = $Status
                AllowNewSession = $AllowNewSession
                Tags = $Tags
                SessionHostHealthCheckResults = @(
                    [PSCustomObject]@{ healthCheckResult = $HealthCheckResult }
                )
            }
        }

        function Invoke-ReadinessCheck {
            param (
                [array] $SessionHosts,
                $ScalingPlanTarget,
                [switch] $ReadOnly,
                [string[]] $RequiredHostNames
            )

            $scope = @{}
            if ($PSBoundParameters.ContainsKey('RequiredHostNames')) { $scope.RequiredHostNames = $RequiredHostNames }
            Test-NewSessionHostsAvailable `
                -ARMToken 'test-token' `
                -SessionHosts $SessionHosts `
                -LatestImageVersion $latestImage `
                -ScalingPlanTarget $ScalingPlanTarget `
                -TagScalingPlanExclusionTag 'ScalingPlanExclusion' `
                -TagValidatedImage 'AutoReplaceValidatedImage' `
                -ReadOnly:$ReadOnly `
                -ResourceManagerUri 'https://management.azure.com' @scope
        }
    }

    BeforeEach {
        $global:sessionHostReplacerTestPowerStates = @{}
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Lifecycle {}
        Mock Get-VMPowerStates -ModuleName SessionHostReplacer.Lifecycle { $global:sessionHostReplacerTestPowerStates }
        Mock Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle {}
    }

    AfterAll {
        Remove-Variable sessionHostReplacerTestPowerStates -Scope Global -ErrorAction SilentlyContinue
        Remove-Module SessionHostReplacer -Force
    }

    It 'fails closed when no latest-image hosts exist' {
        $result = Invoke-ReadinessCheck -SessionHosts @() -ScalingPlanTarget $null

        $result.SafeToProceed | Should -Be $false
        $result.TotalNewHosts | Should -Be 0
        $result.AvailablePercentage | Should -Be 0
        $result.Message | Should -Be 'No latest-image hosts are available to verify'
    }

    It 'validates the actual replacement cohort without requiring same-image original hosts online' {
        $original = New-ReadinessHost -Index 1 -Status Shutdown
        $replacement = New-ReadinessHost -Index 2
        $result = Invoke-ReadinessCheck -SessionHosts @($original, $replacement) -RequiredHostNames @('avd-2') `
            -ScalingPlanTarget ([PSCustomObject]@{ Source = 'ScalingPlan'; CapacityPercentage = 100 })
        $result.SafeToProceed | Should -BeTrue
        $result.TotalNewHosts | Should -Be 1
        $result.RequiredOnlineCount | Should -Be 1
        $original.Tags.Count | Should -Be 0
        $replacement.Tags.AutoReplaceValidatedImage | Should -Be $validatedImageToken
    }

    It 'blocks a <Mismatch> replacement even when an original host is healthy' -TestCases @(
        @{ Mismatch = 'missing' }
        @{ Mismatch = 'wrong-image' }
        @{ Mismatch = 'duplicate' }
    ) {
        param($Mismatch)
        $hosts = @(New-ReadinessHost -Index 1)
        if ($Mismatch -ne 'missing') {
            $replacement = New-ReadinessHost -Index 2
            if ($Mismatch -eq 'wrong-image') { $replacement.ImageVersion = '0.0.1' }
            $hosts += $replacement
            if ($Mismatch -eq 'duplicate') { $hosts += $replacement }
        }
        $result = Invoke-ReadinessCheck -SessionHosts $hosts -RequiredHostNames @('avd-2')
        $result.SafeToProceed | Should -BeFalse
        $result.TotalNewHosts | Should -Be 1
        $result.AvailablePercentage | Should -BeLessOrEqual 100
        Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 0 -Exactly -Scope It
    }

    It 'reports partial replacement registration without treating missing hosts as ready' {
        $result = Invoke-ReadinessCheck -SessionHosts @(
            (New-ReadinessHost -Index 1), (New-ReadinessHost -Index 2)
        ) -RequiredHostNames @('avd-2', 'avd-3')
        $result.TotalNewHosts | Should -Be 2
        $result.AvailableCount | Should -Be 1
        $result.AvailablePercentage | Should -Be 50
        $result.SafeToProceed | Should -BeFalse
        $result.UnavailableHosts[0].SessionHostName | Should -Be 'avd-3'
    }

    It 'reports missing validation evidence without writing tags during read-only assessment' {
        $hostEntry = New-ReadinessHost -Index 1
        $result = Invoke-ReadinessCheck -SessionHosts @($hostEntry) -ReadOnly
        $result.SafeToProceed | Should -Be $true
        $result.ValidationUpdatesRequired | Should -Be $true
        $hostEntry.Tags.Count | Should -Be 0
        Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 0 -Exactly -Scope It
    }

    It 'does not release scaling exclusions during read-only assessment' {
        $hostEntry = New-ReadinessHost -Index 1 -Tags @{
            AutoReplaceValidatedImage = $validatedImageToken
            ScalingPlanExclusion = 'SessionHostReplacer'
        }
        $result = Invoke-ReadinessCheck -SessionHosts @($hostEntry) -ReadOnly `
            -ScalingPlanTarget ([PSCustomObject]@{ Source = 'ScalingPlan'; CapacityPercentage = 100 })
        $result.SafeToProceed | Should -Be $false
        $hostEntry.Tags.ScalingPlanExclusion | Should -Be 'SessionHostReplacer'
        Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 0 -Exactly -Scope It
    }

    It 'counts validated stopped hosts as scalable standby for the shared mode-independent check' {
        $hosts = @(
            1..4 | ForEach-Object { New-ReadinessHost -Index $_ }
            5..10 | ForEach-Object {
                $sessionHost = New-ReadinessHost -Index $_ -Status 'Shutdown' -AllowNewSession $false -Tags @{
                    AutoReplaceValidatedImage = $validatedImageToken
                }

                $global:sessionHostReplacerTestPowerStates[$sessionHost.ResourceId] = $true
                $sessionHost
            }
        )

        $result = Invoke-ReadinessCheck -SessionHosts $hosts -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 40
        })

        $result.SafeToProceed | Should -Be $true
        $result.AvailableCount | Should -Be 4
        $result.ScalableStandbyCount | Should -Be 6
        $result.ReadyCount | Should -Be 10
        $result.RequiredOnlineCount | Should -Be 4
    }

    It 'does not wait for same-image shutdown retention to expire before finishing active-host readiness' {
        $retainedHost = New-ReadinessHost -Index 2 -Status Shutdown -Tags @{
            ScalingPlanExclusion = 'SessionHostReplacer'
        }
        $retainedHost | Add-Member -NotePropertyName ShutdownTimestamp -NotePropertyValue '2026-01-01T00:00:00Z'
        $result = Invoke-ReadinessCheck -SessionHosts @(
            (New-ReadinessHost -Index 1), $retainedHost
        ) -ScalingPlanTarget $null
        $result.SafeToProceed | Should -Be $true
        $result.TotalNewHosts | Should -Be 1
        $retainedHost.Tags.ScalingPlanExclusion | Should -Be 'SessionHostReplacer'
    }

    It 'counts a validated powered-off host as scalable standby when AVD reports Unavailable' {
        $onlineHost = New-ReadinessHost -Index 1
        $standbyHost = New-ReadinessHost -Index 2 -Status 'Unavailable' -Tags @{
            AutoReplaceValidatedImage = $validatedImageToken
        }
        $global:sessionHostReplacerTestPowerStates[$standbyHost.ResourceId] = $true

        $result = Invoke-ReadinessCheck -SessionHosts @($onlineHost, $standbyHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 10
            Phase = 'RampDown'
        })

        $result.SafeToProceed | Should -Be $true
        $result.AvailableCount | Should -Be 1
        $result.ScalableStandbyCount | Should -Be 1
        $result.ReadyCount | Should -Be 2
        $result.UnavailableHosts.Count | Should -Be 0
    }

    It 'requires all latest-image hosts online during a 100-percent Peak target' {
        $hosts = @(
            1..4 | ForEach-Object { New-ReadinessHost -Index $_ }
            5..10 | ForEach-Object {
                $sessionHost = New-ReadinessHost -Index $_ -Status 'Shutdown' -AllowNewSession $false -Tags @{
                    AutoReplaceValidatedImage = $validatedImageToken
                }
                $global:sessionHostReplacerTestPowerStates[$sessionHost.ResourceId] = $true
                $sessionHost
            }
        )

        $result = Invoke-ReadinessCheck -SessionHosts $hosts -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 100
            Phase = 'Peak'
        })

        $result.SafeToProceed | Should -Be $false
        $result.RequiredOnlineCount | Should -Be 10
        $result.AvailableCount | Should -Be 4
        $result.ScalableStandbyCount | Should -Be 6
    }

    It 'allows validated standby at a zero-percent OffPeak target while retaining one online host' {
        $hosts = @(
            New-ReadinessHost -Index 1
            2..4 | ForEach-Object {
                $sessionHost = New-ReadinessHost -Index $_ -Status 'Shutdown' -AllowNewSession $false -Tags @{
                    AutoReplaceValidatedImage = $validatedImageToken
                }
                $global:sessionHostReplacerTestPowerStates[$sessionHost.ResourceId] = $true
                $sessionHost
            }
        )

        $result = Invoke-ReadinessCheck -SessionHosts $hosts -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 0
            Phase = 'OffPeak'
        })

        $result.SafeToProceed | Should -Be $true
        $result.RequiredOnlineCount | Should -Be 1
        $result.AvailableCount | Should -Be 1
        $result.ScalableStandbyCount | Should -Be 3
    }

    It 'keeps the original all-online requirement when no scaling plan is evaluable' {
        $hosts = @(
            1..4 | ForEach-Object { New-ReadinessHost -Index $_ }
            5..10 | ForEach-Object { New-ReadinessHost -Index $_ -Status 'Shutdown' -AllowNewSession $false }
        )

        $result = Invoke-ReadinessCheck -SessionHosts $hosts -ScalingPlanTarget $null

        $result.SafeToProceed | Should -Be $false
        $result.AvailableCount | Should -Be 4
        $result.AvailablePercentage | Should -Be 40
    }

    It 'records validation evidence when no scaling plan is evaluable' {
        $sessionHost = New-ReadinessHost -Index 1

        $result = Invoke-ReadinessCheck -SessionHosts @($sessionHost) -ScalingPlanTarget $null

        $result.SafeToProceed | Should -Be $true
        $sessionHost.Tags.AutoReplaceValidatedImage | Should -Be $validatedImageToken
        Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 1 -ParameterFilter {
            $Method -eq 'PATCH' -and $Body -match '"operation":\s*"Merge"'
        }
    }

    It 'does not count stopped hosts without exact-image validation evidence' {
        $onlineHost = New-ReadinessHost -Index 1
        $standbyHost = New-ReadinessHost -Index 2 -Status 'Shutdown' -AllowNewSession $false
        $global:sessionHostReplacerTestPowerStates[$standbyHost.ResourceId] = $true

        $result = Invoke-ReadinessCheck -SessionHosts @($onlineHost, $standbyHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 50
        })

        $result.SafeToProceed | Should -Be $false
        $result.ScalableStandbyCount | Should -Be 0
        $result.UnavailableHosts[0].ValidatedForImage | Should -Be $false
    }

    It 'records evidence for an Available drained host without counting it as online ready' {
        $onlineHost = New-ReadinessHost -Index 1
        $drainedHost = New-ReadinessHost -Index 2 -AllowNewSession $false

        $result = Invoke-ReadinessCheck -SessionHosts @($onlineHost, $drainedHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 50
        })

        $drainedHost.Tags.AutoReplaceValidatedImage | Should -Be $validatedImageToken
        $result.SafeToProceed | Should -Be $false
        $result.AvailableCount | Should -Be 1
        $result.UnavailableHosts[0].AllowNewSession | Should -Be $false
        Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 2 -ParameterFilter {
            $Method -eq 'PATCH' -and $Body -match '"operation":\s*"Merge"'
        }
    }

    It 'preserves administrator scaling exclusions and does not count the host as standby' {
        $onlineHost = New-ReadinessHost -Index 1
        $standbyHost = New-ReadinessHost -Index 2 -Status 'Shutdown' -AllowNewSession $false -Tags @{
            AutoReplaceValidatedImage = $validatedImageToken
            ScalingPlanExclusion = 'Administrator'
        }
        $global:sessionHostReplacerTestPowerStates[$standbyHost.ResourceId] = $true

        $result = Invoke-ReadinessCheck -SessionHosts @($onlineHost, $standbyHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 50
        })

        $result.SafeToProceed | Should -Be $false
        $standbyHost.Tags.ScalingPlanExclusion | Should -Be 'Administrator'
    }

    It 'rejects failed health checks and non-Available online states: <Status>/<Health>' -TestCases @(
        @{ Status = 'Available'; Health = 'HealthCheckFailed' }
        @{ Status = 'NeedsAssistance'; Health = 'HealthCheckSucceeded' }
        @{ Status = 'Upgrading'; Health = 'HealthCheckSucceeded' }
        @{ Status = 'UpgradeFailed'; Health = 'HealthCheckSucceeded' }
    ) {
        param ($Status, $Health)

        $goodHost = New-ReadinessHost -Index 1
        $unhealthyHost = New-ReadinessHost -Index 2 -Status $Status -HealthCheckResult $Health

        $result = Invoke-ReadinessCheck -SessionHosts @($goodHost, $unhealthyHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 100
        })

        $result.SafeToProceed | Should -Be $false
        $result.AvailableCount | Should -Be 1
    }

    It 'requires one online host when the active scaling plan target is zero percent' {
        $hosts = 1..3 | ForEach-Object {
            $sessionHost = New-ReadinessHost -Index $_ -Status 'Shutdown' -AllowNewSession $false -Tags @{
                AutoReplaceValidatedImage = $validatedImageToken
            }
            $global:sessionHostReplacerTestPowerStates[$sessionHost.ResourceId] = $true
            $sessionHost
        }

        $result = Invoke-ReadinessCheck -SessionHosts $hosts -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 0
        })

        $result.SafeToProceed | Should -Be $false
        $result.ScalableStandbyCount | Should -Be 3
        $result.RequiredOnlineCount | Should -Be 1
    }

    It 'fails closed when validation evidence cannot be persisted' {
        $sessionHost = New-ReadinessHost -Index 1 -Tags @{ ScalingPlanExclusion = 'SessionHostReplacer' }
        Mock Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle { throw 'tag update failed' }

        $result = Invoke-ReadinessCheck -SessionHosts @($sessionHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 100
        })

        $result.SafeToProceed | Should -Be $false
        $sessionHost.Tags.ContainsKey('AutoReplaceValidatedImage') | Should -Be $false
        $sessionHost.Tags.ScalingPlanExclusion | Should -Be 'SessionHostReplacer'
    }

    It 'removes only a replacer-owned exclusion after exact-image validation' {
        $sessionHost = New-ReadinessHost -Index 1 -Tags @{
            AutoReplaceValidatedImage = $validatedImageToken
            ScalingPlanExclusion = 'SessionHostReplacer'
        }

        $result = Invoke-ReadinessCheck -SessionHosts @($sessionHost) -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 100
        })

        $result.SafeToProceed | Should -Be $true
        $sessionHost.Tags.ContainsKey('ScalingPlanExclusion') | Should -Be $false
        Assert-MockCalled Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Lifecycle -Times 1 -ParameterFilter {
            $Method -eq 'PATCH' -and $Body -match '"operation":\s*"Delete"'
        }
    }
}

Describe 'Session Host Replacer scaling-aware readiness contracts' {
    BeforeAll {
        $bicepPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\main.bicep'
        $runPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\run.ps1'
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $runScript = Get-Content -LiteralPath $runPath -Raw
        $configStep = $form.view.properties.steps | Where-Object { $_.name -eq 'replacerConfig' }
        $validatedImageControl = $configStep.elements | Where-Object { $_.name -eq 'tagValidatedImage' }
    }

    It 'queries a scaling plan and applies readiness in every replacement mode' {
        $queryPosition = $runScript.IndexOf('$scalingPlanTarget = Get-ScalingPlanCurrentTarget')
        $inventoryPosition = $runScript.IndexOf('# Fetch ALL VMs')
        $queryPosition | Should -BeGreaterThan -1
        $queryPosition | Should -BeLessThan $inventoryPosition
        $runScript | Should -Match 'InvalidExclusionTag.*Error'
        $runScript | Should -Match 'Test-NewSessionHostsAvailable[\s\S]+-ScalingPlanTarget \$scalingPlanTarget'
    }

    It 'validates healthy latest-image hosts before the up-to-date early return' {
        $upToDatePlanPosition = $runScript.IndexOf('if ($isUpToDate)')
        $scalingPlanQueryPosition = $runScript.IndexOf('$scalingPlanTarget = Get-ScalingPlanCurrentTarget')
        $earlyExitPosition = $runScript.IndexOf('# EARLY EXIT: Check if host pool is up to date')
        $upToDateValidationPosition = $runScript.IndexOf('$upToDateHostReadiness = Test-NewSessionHostsAvailable')

        $scalingPlanQueryPosition | Should -BeLessThan $upToDatePlanPosition
        $upToDateValidationPosition | Should -BeGreaterThan $earlyExitPosition
        $runScript | Should -Match '\$upToDateHostReadiness = Test-NewSessionHostsAvailable[\s\S]+-ScalingPlanTarget \$scalingPlanTarget'
    }

    It 'bypasses the lightweight image-only exit when an explicit target differs from the managed host count' {
        $runScript | Should -Match '\$targetSessionHostCount -gt 0 -and \$sessionHostsFiltered\.Count -ne \$targetSessionHostCount'
        $runScript | Should -Match 'differs from explicit target \$targetSessionHostCount - proceeding with full processing'
    }

    It 'wires the exact-image validation tag through Bicep and Form View' {
        $bicep | Should -Match "param tagValidatedImage string = 'AutoReplaceValidatedImage'"
        $bicep | Should -Match "name: 'Tag_ValidatedImage'\s+value: tagValidatedImage"
        $validatedImageControl.defaultValue | Should -Be 'AutoReplaceValidatedImage'
        $form.view.outputs.parameters.tagValidatedImage | Should -Be "[steps('replacerConfig').tagValidatedImage]"
    }
}

Describe 'Session Host Replacer ten-host replacement scenarios' {
    BeforeAll {
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force

        $latestImage = [PSCustomObject]@{
            Definition = '/subscriptions/test/resourceGroups/images/providers/Microsoft.Compute/galleries/gallery/images/avd'
            Version = '2.0.0'
            Date = (Get-Date).AddDays(-1)
        }
        $oldHosts = 1..10 | ForEach-Object {
            [PSCustomObject]@{
                SessionHostName = "avd-$($_.ToString('00'))"
                VMName = "avd-$($_.ToString('00'))"
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-$($_.ToString('00'))"
                ImageDefinition = $latestImage.Definition
                ImageVersion = '1.0.0'
                Status = 'Available'
                AllowNewSession = $true
                Sessions = 0
                ShutdownTimestamp = $null
                PendingDrainTimeStamp = $null
                IsUnavailable = $false
            }
        }

        function Invoke-TenHostReplacementPlan {
            param (
                [string] $ReplacementMode,
                $ScalingPlanTarget,
                [array] $SessionHosts = $oldHosts,
                [int] $MaxDeploymentBatchSize = 100,
                [int] $ImageReplicaDeploymentLimit = [int]::MaxValue,
                [int] $TargetSessionHostCount = 10,
                [bool] $EnableProgressiveScaleUp = $false,
                [int] $InitialDeploymentPercentage = 20
            )

            Get-SessionHostReplacementPlan `
                -ARMToken 'test-token' `
                -SessionHosts $SessionHosts `
                -RunningDeployments @() `
                -HostPoolName 'hp-test' `
                -TargetSessionHostCount $TargetSessionHostCount `
                -LatestImageVersion $latestImage `
                -ReplaceSessionHostOnNewImageVersionDelayDays 0 `
                -ReplacementMode $ReplacementMode `
                -DrainGracePeriodHours 24 `
                -MinimumCapacityPercentage 80 `
                -MaxDeletionsPerCycle 50 `
                -EnableProgressiveScaleUp $EnableProgressiveScaleUp `
                -MaxDeploymentBatchSize $MaxDeploymentBatchSize `
                -ImageReplicaDeploymentLimit $ImageReplicaDeploymentLimit `
                -InitialDeploymentPercentage $InitialDeploymentPercentage `
                -SuccessfulRunsBeforeScaleUp 1 `
                -ScalingPlanTarget $ScalingPlanTarget `
                -RemoveEntraDevice $false `
                -RemoveIntuneDevice $false `
                -HostPoolSubscriptionId 'test' `
                -HostPoolResourceGroupName 'hosts' `
                -ResourceManagerUri 'https://management.azure.com'
        }
    }

    BeforeEach {
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Planning {}
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning { $null }
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Planning { 10 }
        Mock Get-VMPowerStates -ModuleName SessionHostReplacer.Planning {
            $states = @{}
            foreach ($resourceId in $VMResourceIds) {
                $states[$resourceId] = $false
            }
            $states
        }
    }

    AfterAll {
        Remove-Module SessionHostReplacer -Force
    }

    It 'caps <Mode> planning at twenty VMs for one regional replica before destructive selection' -TestCases @(
        @{ Mode = 'SideBySide' }
        @{ Mode = 'DeleteFirst' }
        @{ Mode = 'MaintenanceWindow' }
    ) {
        param($Mode)
        $hosts = @(1..60 | ForEach-Object {
            $copy = $oldHosts[0] | Select-Object *
            $copy.SessionHostName = "avd-$_"
            $copy.VMName = "avd-$_"
            $copy.ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-$_"
            $copy
        })
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode $Mode -SessionHosts $hosts `
            -TargetSessionHostCount 60 -ImageReplicaDeploymentLimit 20
        $plan.PossibleDeploymentsCount | Should -Be 20
        ($plan.PossibleSessionHostDeleteCount -le 20) | Should -Be $true
        (@($plan.SessionHostsPendingDelete).Count -le 20) | Should -Be $true
    }

    It 'preserves a smaller configured or progressive batch allowance' -TestCases @(
        @{ Progressive = $false; Expected = 3 }
        @{ Progressive = $true; Expected = 1 }
    ) {
        param($Progressive, $Expected)
        Mock Get-DeploymentState -ModuleName SessionHostReplacer.Planning { [PSCustomObject]@{ ConsecutiveSuccesses = 0 } }
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide `
            -MaxDeploymentBatchSize 3 -ImageReplicaDeploymentLimit 20 `
            -EnableProgressiveScaleUp $Progressive -InitialDeploymentPercentage 10
        $plan.PossibleDeploymentsCount | Should -Be $Expected
    }

    It 'SideBySide plans ten deployments and no deletion with a scaling plan' {
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 20
            Phase = 'RampUp'
            ScalingPlanName = 'weekday'
            ScheduleName = 'weekday'
        })

        $plan.PossibleDeploymentsCount | Should -Be 10
        $plan.PossibleSessionHostDeleteCount | Should -Be 0
        $plan.TotalSessionHostsToReplace | Should -Be 10
    }

    It 'SideBySide plans ten deployments and no deletion without a scaling plan' {
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -ScalingPlanTarget $null

        $plan.PossibleDeploymentsCount | Should -Be 10
        $plan.PossibleSessionHostDeleteCount | Should -Be 0
        $plan.TotalSessionHostsToReplace | Should -Be 10
    }

    It 'continues only the approved queued batch without treating the whole fleet as current' {
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning {
            @{ BatchHostNames = @('avd-02', 'avd-03'); TargetCount = 10 }
        }
        $initial = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide
        $initial.PossibleDeploymentsCount | Should -Be 2
        $initial.TotalSessionHostsToReplace | Should -Be 2
        $initial.TotalFleetSessionHostsToReplace | Should -Be 10

        $newHosts = 1..2 | ForEach-Object {
            [PSCustomObject]@{
                SessionHostName = "new-$_"; VMName = "new-$_"
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/new-$_"
                ImageDefinition = $latestImage.Definition; ImageVersion = '2.0.0'
                Status = 'Available'; AllowNewSession = $true; Sessions = 0
                ShutdownTimestamp = $null; PendingDrainTimeStamp = $null; IsUnavailable = $false
            }
        }
        $ready = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -SessionHosts @($oldHosts + $newHosts)
        $ready.PossibleDeploymentsCount | Should -Be 0
        $ready.SessionHostsPendingDelete.Count | Should -Be 2
        @($ready.SessionHostsPendingDelete | Where-Object SessionHostName -notin @('avd-02', 'avd-03')).Count | Should -Be 0

        $remaining = @($oldHosts | Where-Object SessionHostName -notin @('avd-02', 'avd-03')) + $newHosts
        $finished = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -SessionHosts $remaining
        $finished.TotalSessionHostsToReplace | Should -Be 0
        $finished.TotalFleetSessionHostsToReplace | Should -Be 8
        $finished.PossibleDeploymentsCount | Should -Be 0
        $finished.PossibleSessionHostDeleteCount | Should -Be 0
    }

    It 'honors the SideBySide deployment ceiling with progressive batching <Progressive>' -TestCases @(
        @{ Progressive = $false }
        @{ Progressive = $true }
    ) {
        param($Progressive)
        Mock Get-DeploymentState -ModuleName SessionHostReplacer.Planning { [PSCustomObject]@{ ConsecutiveSuccesses = 0 } }
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide `
            -MaxDeploymentBatchSize 3 -EnableProgressiveScaleUp $Progressive -InitialDeploymentPercentage 50
        $plan.PossibleDeploymentsCount | Should -Be 3
    }

    It 'preserves the original target between authorized batches while unselected old hosts remain' {
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Planning { 0 }
        Mock Get-DeploymentState -ModuleName SessionHostReplacer.Planning {
            [PSCustomObject]@{ TargetSessionHostCount = 10 }
        }
        Mock Save-DeploymentState -ModuleName SessionHostReplacer.Planning {}
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning {
            @{ BatchHostNames = @('already-retired'); TargetCount = 10 }
        }
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide
        $plan.TotalFleetSessionHostsToReplace | Should -Be 10
        $plan.TotalSessionHostsToReplace | Should -Be 0
        Assert-MockCalled Save-DeploymentState -ModuleName SessionHostReplacer.Planning -Times 0 -Exactly -Scope It
    }

    It 'does not exceed the twice-target SideBySide capacity ceiling when a later batch is authorized' {
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning {
            @{ BatchHostNames = @('avd-01'); TargetCount = 10; NextBatchAuthorized = $true }
        }
        $moreOldHosts = 11..20 | ForEach-Object {
            [PSCustomObject]@{
                SessionHostName = "avd-$_"; VMName = "avd-$_"
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-$_"
                ImageDefinition = $latestImage.Definition; ImageVersion = '1.0.0'
                Status = 'Available'; AllowNewSession = $true; Sessions = 0
                ShutdownTimestamp = $null; PendingDrainTimeStamp = $null; IsUnavailable = $false
            }
        }
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -SessionHosts @($oldHosts + $moreOldHosts)
        $plan.PossibleDeploymentsCount | Should -Be 0
        $plan.TargetSessionHostCount | Should -Be 10
    }

    It 'uses target <Expected> for requested <Requested> at an authorized boundary <Authorized> in <Mode>' -ForEach @(
        @{ Requested = 20; Authorized = $false; Mode = 'SideBySide'; Expected = 10 }
        @{ Requested = 5; Authorized = $false; Mode = 'SideBySide'; Expected = 10 }
        @{ Requested = 20; Authorized = $true; Mode = 'SideBySide'; Expected = 20 }
        @{ Requested = 5; Authorized = $true; Mode = 'SideBySide'; Expected = 5 }
        @{ Requested = 0; Authorized = $true; Mode = 'SideBySide'; Expected = 10 }
        @{ Requested = 20; Authorized = $true; Mode = 'DeleteFirst'; Expected = 10 }
        @{ Requested = 5; Authorized = $true; Mode = 'DeleteFirst'; Expected = 10 }
    ) {
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning {
            @{ BatchHostNames = @('avd-01'); TargetCount = 10; NextBatchAuthorized = $Authorized }
        }
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode $Mode -TargetSessionHostCount $Requested
        $plan.TargetSessionHostCount | Should -Be $Expected
        if (-not $Authorized -or $Mode -eq 'DeleteFirst') {
            $plan.TotalSessionHostsToReplace | Should -Be 1
        }
    }

    It 'preserves the initiating explicit target when switched to auto before the first batch' {
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning {
            @{ BatchHostNames = $null; ConfigurationTargetCount = '10' }
        }
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -TargetSessionHostCount 0
        $plan.TargetSessionHostCount | Should -Be 10
    }

    It 'captures fresh inventory on the next auto-detect operation rather than the previous cycle target' {
        Mock Get-ShrWorkerState -ModuleName SessionHostReplacer.Planning {
            @{ BatchHostNames = $null; ConfigurationTargetCount = '0' }
        }
        Mock Get-DeploymentState -ModuleName SessionHostReplacer.Planning {
            [PSCustomObject]@{ TargetSessionHostCount = 42; PendingHostMappings = '{}' }
        }
        Mock Save-DeploymentState -ModuleName SessionHostReplacer.Planning {}
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode SideBySide -TargetSessionHostCount 0
        $plan.TargetSessionHostCount | Should -Be 10
        Assert-MockCalled Save-DeploymentState -ModuleName SessionHostReplacer.Planning -Times 1 -Exactly -Scope It -ParameterFilter {
            $DeploymentState.TargetSessionHostCount -eq 10 -and $RequireSuccess
        }
    }

    It 'SideBySide grows an up-to-date pool to an explicit target without an image update' {
        $currentHosts = 1..3 | ForEach-Object {
            [PSCustomObject]@{
                SessionHostName = "avd-$($_.ToString('00'))"
                VMName = "avd-$($_.ToString('00'))"
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-$($_.ToString('00'))"
                ImageDefinition = $latestImage.Definition
                ImageVersion = $latestImage.Version
                Status = 'Available'
                AllowNewSession = $true
                Sessions = 0
                ShutdownTimestamp = $null
                PendingDrainTimeStamp = $null
                IsUnavailable = $false
            }
        }

        $plan = Get-SessionHostReplacementPlan `
            -ARMToken 'test-token' `
            -SessionHosts $currentHosts `
            -RunningDeployments @() `
            -HostPoolName 'hp-test' `
            -TargetSessionHostCount 5 `
            -LatestImageVersion $latestImage `
            -ReplaceSessionHostOnNewImageVersionDelayDays 0 `
            -ReplacementMode SideBySide `
            -DrainGracePeriodHours 24 `
            -MinimumCapacityPercentage 80 `
            -MaxDeletionsPerCycle 50 `
            -EnableProgressiveScaleUp $false `
            -ScalingPlanTarget $null `
            -RemoveEntraDevice $false `
            -RemoveIntuneDevice $false `
            -HostPoolSubscriptionId 'test' `
            -HostPoolResourceGroupName 'hosts' `
            -ResourceManagerUri 'https://management.azure.com'

        $plan.TargetSessionHostCount | Should -Be 5
        $plan.PossibleDeploymentsCount | Should -Be 2
        $plan.PossibleSessionHostDeleteCount | Should -Be 0
        $plan.TotalSessionHostsToReplace | Should -Be 0
    }

    It 'SideBySide retires stale hosts when validated replacements are scaled to zero' {
        $newHosts = 11..20 | ForEach-Object {
            [PSCustomObject]@{
                SessionHostName = "avd-$($_.ToString('00'))"
                VMName = "avd-$($_.ToString('00'))"
                ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-$($_.ToString('00'))"
                ImageDefinition = $latestImage.Definition
                ImageVersion = $latestImage.Version
                Status = 'Shutdown'
                AllowNewSession = $false
                Sessions = 0
                ShutdownTimestamp = $null
                PendingDrainTimeStamp = $null
                IsUnavailable = $false
            }
        }

        $plan = Get-SessionHostReplacementPlan `
            -ARMToken 'test-token' `
            -SessionHosts @($oldHosts + $newHosts) `
            -RunningDeployments @() `
            -HostPoolName 'hp-test' `
            -TargetSessionHostCount 10 `
            -LatestImageVersion $latestImage `
            -ReplaceSessionHostOnNewImageVersionDelayDays 0 `
            -ReplacementMode SideBySide `
            -DrainGracePeriodHours 24 `
            -MinimumCapacityPercentage 80 `
            -MaxDeletionsPerCycle 50 `
            -EnableProgressiveScaleUp $false `
            -ScalingPlanTarget ([PSCustomObject]@{
                Source = 'ScalingPlan'
                CapacityPercentage = 0
                Phase = 'OffPeak'
                ScalingPlanName = 'weekend'
                ScheduleName = 'weekend'
            }) `
            -RemoveEntraDevice $false `
            -RemoveIntuneDevice $false `
            -HostPoolSubscriptionId 'test' `
            -HostPoolResourceGroupName 'hosts' `
            -ResourceManagerUri 'https://management.azure.com'

        $plan.PossibleDeploymentsCount | Should -Be 0
        $plan.PossibleSessionHostDeleteCount | Should -Be 10
        $plan.SessionHostsPendingDelete.Count | Should -Be 10
        @($plan.SessionHostsPendingDelete | Where-Object { $_.ImageVersion -eq $latestImage.Version }).Count | Should -Be 0
    }

    It 'DeleteFirst keeps the configured 80 percent floor during RampUp and Peak' -TestCases @(
        @{ Phase = 'RampUp' }
        @{ Phase = 'Peak' }
        @{ Phase = 'OffPeak->RampUp (look-ahead)' }
    ) {
        param ($Phase)

        $plan = Invoke-TenHostReplacementPlan -ReplacementMode DeleteFirst -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 20
            Phase = $Phase
            ScalingPlanName = 'weekday'
            ScheduleName = 'weekday'
        })

        $plan.PossibleDeploymentsCount | Should -Be 10
        $plan.PossibleSessionHostDeleteCount | Should -Be 2
        $plan.SessionHostsPendingDelete.Count | Should -Be 2
    }

    It 'DeleteFirst uses the 10 percent scaling floor during OffPeak' {
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode DeleteFirst -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 10
            Phase = 'OffPeak'
            ScalingPlanName = 'weekday'
            ScheduleName = 'weekday'
        })

        $plan.PossibleDeploymentsCount | Should -Be 10
        $plan.PossibleSessionHostDeleteCount | Should -Be 9
        $plan.SessionHostsPendingDelete.Count | Should -Be 9
    }

    It 'DeleteFirst retains one online healthy host during zero-percent OffPeak' {
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode DeleteFirst -ScalingPlanTarget ([PSCustomObject]@{
            Source = 'ScalingPlan'
            CapacityPercentage = 0
            Phase = 'OffPeak'
            ScalingPlanName = 'weekend'
            ScheduleName = 'weekend'
        })

        $plan.PossibleDeploymentsCount | Should -Be 10
        $plan.PossibleSessionHostDeleteCount | Should -Be 9
        $plan.SessionHostsPendingDelete.Count | Should -Be 9
    }

    It 'DeleteFirst uses the configured 80 percent floor without a scaling plan' {
        $plan = Invoke-TenHostReplacementPlan -ReplacementMode DeleteFirst -ScalingPlanTarget $null

        $plan.PossibleDeploymentsCount | Should -Be 10
        $plan.PossibleSessionHostDeleteCount | Should -Be 2
        $plan.SessionHostsPendingDelete.Count | Should -Be 2
    }

    It 'DeleteFirst replaces only non-serving hosts when online capacity is already at its floor' {
        $degradedHosts = @($oldHosts | ForEach-Object { $_.PSObject.Copy() })
        $degradedHosts[8].Status = 'NeedsAssistance'
        $degradedHosts[9].Status = 'Unavailable'

        $plan = Get-SessionHostReplacementPlan `
            -ARMToken 'test-token' `
            -SessionHosts $degradedHosts `
            -RunningDeployments @() `
            -HostPoolName 'hp-test' `
            -TargetSessionHostCount 10 `
            -LatestImageVersion $latestImage `
            -ReplaceSessionHostOnNewImageVersionDelayDays 0 `
            -ReplacementMode DeleteFirst `
            -DrainGracePeriodHours 24 `
            -MinimumCapacityPercentage 80 `
            -MaxDeletionsPerCycle 50 `
            -EnableProgressiveScaleUp $false `
            -ScalingPlanTarget $null `
            -RemoveEntraDevice $false `
            -RemoveIntuneDevice $false `
            -HostPoolSubscriptionId 'test' `
            -HostPoolResourceGroupName 'hosts' `
            -ResourceManagerUri 'https://management.azure.com'

        $plan.PossibleSessionHostDeleteCount | Should -Be 2
        $plan.SessionHostsPendingDelete.Count | Should -Be 2
        @($plan.SessionHostsPendingDelete | Where-Object {
            $_.Status -eq 'Available' -and $_.AllowNewSession
        }).Count | Should -Be 0
    }

    It 'DeleteFirst can replace scaled-down hosts without consuming the online floor' {
        $scaledDownHosts = @($oldHosts | ForEach-Object { $_.PSObject.Copy() })
        foreach ($sessionHost in $scaledDownHosts[1..9]) {
            $sessionHost.Status = 'Shutdown'
            $sessionHost.AllowNewSession = $false
        }

        $plan = Get-SessionHostReplacementPlan `
            -ARMToken 'test-token' `
            -SessionHosts $scaledDownHosts `
            -RunningDeployments @() `
            -HostPoolName 'hp-test' `
            -TargetSessionHostCount 10 `
            -LatestImageVersion $latestImage `
            -ReplaceSessionHostOnNewImageVersionDelayDays 0 `
            -ReplacementMode DeleteFirst `
            -DrainGracePeriodHours 24 `
            -MinimumCapacityPercentage 80 `
            -MaxDeletionsPerCycle 50 `
            -EnableProgressiveScaleUp $false `
            -ScalingPlanTarget ([PSCustomObject]@{
                Source = 'ScalingPlan'
                CapacityPercentage = 10
                Phase = 'OffPeak'
                ScalingPlanName = 'weekday'
                ScheduleName = 'weekday'
            }) `
            -RemoveEntraDevice $false `
            -RemoveIntuneDevice $false `
            -HostPoolSubscriptionId 'test' `
            -HostPoolResourceGroupName 'hosts' `
            -ResourceManagerUri 'https://management.azure.com'

        $plan.PossibleSessionHostDeleteCount | Should -Be 9
        $plan.SessionHostsPendingDelete.Count | Should -Be 9
        @($plan.SessionHostsPendingDelete | Where-Object { $_.Status -eq 'Available' }).Count | Should -Be 0
    }
}

Describe 'Session Host Replacer zero-percent scaling schedule discovery' {
    BeforeAll {
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force
    }

    BeforeEach {
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Planning {}
        Mock Read-FunctionAppSetting -ModuleName SessionHostReplacer.Planning { 'ScalingPlanExclusion' }
        Mock Invoke-AzureRestMethod -ModuleName SessionHostReplacer.Planning {
            @(
                [PSCustomObject]@{
                    name = 'weekend-plan'
                    properties = [PSCustomObject]@{
                        exclusionTag = 'ScalingPlanExclusion'
                        timeZone = 'UTC'
                        hostPoolReferences = @(
                            [PSCustomObject]@{
                                hostPoolArmPath = '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.DesktopVirtualization/hostPools/hp-test'
                                scalingPlanEnabled = $true
                            }
                        )
                        schedules = @(
                            [PSCustomObject]@{
                                name = 'weekend'
                                daysOfWeek = @('Saturday', 'Sunday')
                                rampUpStartTime = [PSCustomObject]@{ hour = 6; minute = 0 }
                                peakStartTime = [PSCustomObject]@{ hour = 8; minute = 0 }
                                rampDownStartTime = [PSCustomObject]@{ hour = 18; minute = 0 }
                                offPeakStartTime = [PSCustomObject]@{ hour = 20; minute = 0 }
                                rampUpMinimumHostsPct = 20
                                rampDownMinimumHostsPct = 0
                            },
                            [PSCustomObject]@{
                                name = 'weekday'
                                daysOfWeek = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday')
                                rampUpStartTime = [PSCustomObject]@{ hour = 6; minute = 0 }
                                peakStartTime = [PSCustomObject]@{ hour = 8; minute = 0 }
                                rampDownStartTime = [PSCustomObject]@{ hour = 18; minute = 0 }
                                offPeakStartTime = [PSCustomObject]@{ hour = 20; minute = 0 }
                                rampUpMinimumHostsPct = 50
                                rampDownMinimumHostsPct = 25
                            }
                        )
                    }
                }
            )
        }
    }

    AfterAll {
        Remove-Module SessionHostReplacer -Force
    }

    It 'returns an active zero-percent OffPeak target as a usable scaling plan' {
        $currentDateTime = [datetime]::SpecifyKind([datetime]'2026-09-19T23:00:00', [System.DateTimeKind]::Utc)

        $target = Get-ScalingPlanCurrentTarget `
            -ARMToken 'test-token' `
            -HostPoolResourceId '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.DesktopVirtualization/hostPools/hp-test' `
            -CurrentDateTime $currentDateTime `
            -ResourceManagerUri 'https://management.azure.com'

        $target.Source | Should -Be 'ScalingPlan'
        $target.Phase | Should -Be 'OffPeak'
        $target.CapacityPercentage | Should -Be 0
    }

    It 'carries the previous zero-percent OffPeak target across midnight until the next RampUp' {
        $currentDateTime = [datetime]::SpecifyKind([datetime]'2026-09-21T01:00:00', [System.DateTimeKind]::Utc)

        $target = Get-ScalingPlanCurrentTarget `
            -ARMToken 'test-token' `
            -HostPoolResourceId '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.DesktopVirtualization/hostPools/hp-test' `
            -CurrentDateTime $currentDateTime `
            -ResourceManagerUri 'https://management.azure.com'

        $target.Source | Should -Be 'ScalingPlan'
        $target.ScheduleName | Should -Be 'weekend (fallback)'
        $target.Phase | Should -Be 'OffPeak (no schedule)'
        $target.CapacityPercentage | Should -Be 0
    }

    It 'raises the carried zero-percent target within 60 minutes of the next RampUp' {
        $currentDateTime = [datetime]::SpecifyKind([datetime]'2026-09-21T05:15:00', [System.DateTimeKind]::Utc)

        $target = Get-ScalingPlanCurrentTarget `
            -ARMToken 'test-token' `
            -HostPoolResourceId '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.DesktopVirtualization/hostPools/hp-test' `
            -CurrentDateTime $currentDateTime `
            -ResourceManagerUri 'https://management.azure.com'

        $target.Source | Should -Be 'ScalingPlan'
        $target.Phase | Should -Be 'OffPeak->RampUp (look-ahead)'
        $target.CapacityPercentage | Should -Be 50
    }

    It 'keeps the carried OffPeak target outside the 60-minute RampUp freeze' {
        $currentDateTime = [datetime]::SpecifyKind([datetime]'2026-09-21T04:59:00', [System.DateTimeKind]::Utc)

        $target = Get-ScalingPlanCurrentTarget `
            -ARMToken 'test-token' `
            -HostPoolResourceId '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.DesktopVirtualization/hostPools/hp-test' `
            -CurrentDateTime $currentDateTime `
            -ResourceManagerUri 'https://management.azure.com'

        $target.Phase | Should -Be 'OffPeak (no schedule)'
        $target.CapacityPercentage | Should -Be 0
    }
}

Describe 'Session Host Replacer final deletion safety' {
    BeforeAll {
        $modulePath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.psd1'
        Import-Module $modulePath -Force
    }

    BeforeEach {
        Mock Write-LogEntry -ModuleName SessionHostReplacer.Planning {}
        Mock Get-VMPowerStates -ModuleName SessionHostReplacer.Planning {
            $states = @{}
            foreach ($resourceId in $VMResourceIds) {
                $states[$resourceId] = $false
            }
            $states
        }
    }

    AfterAll {
        Remove-Module SessionHostReplacer -Force
    }

    It 'shrinks a two-host DeleteFirst batch to preserve one usable host' {
        $hosts = @(
            1..2 | ForEach-Object {
                [PSCustomObject]@{
                    SessionHostName = "avd-0$_"
                    ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-0$_"
                    Status = 'Available'
                    AllowNewSession = $true
                    IsUnavailable = $false
                    SessionHostHealthCheckResults = @(
                        [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
                    )
                }
            }
        )

        $result = Get-SessionHostDeletionSafety `
            -ARMToken 'test-token' `
            -SessionHosts $hosts `
            -DeletionCandidates $hosts `
            -TargetSessionHostCount 2 `
            -MinimumCapacityPercentage 80 `
            -ReplacementMode DeleteFirst

        $result.SafeCandidates.Count | Should -Be 1
        $result.MinimumOnlineHealthyHosts | Should -Be 1
    }

    It 'blocks exact-name DeleteFirst replacement for a single-host target' {
        $sessionHost = [PSCustomObject]@{
            SessionHostName = 'avd-01'
            ResourceId = '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-01'
            Status = 'Available'
            AllowNewSession = $true
            IsUnavailable = $false
            SessionHostHealthCheckResults = @(
                [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
            )
        }

        $result = Get-SessionHostDeletionSafety `
            -ARMToken 'test-token' `
            -SessionHosts @($sessionHost) `
            -DeletionCandidates @($sessionHost) `
            -TargetSessionHostCount 1 `
            -MinimumCapacityPercentage 80 `
            -ReplacementMode DeleteFirst

        $result.SafeCandidates.Count | Should -Be 0
        $result.Reason | Should -Match 'single-host'
    }

    It 'freezes destructive work during the pre-RampUp window' {
        $sessionHost = [PSCustomObject]@{
            SessionHostName = 'avd-01'
            ResourceId = '/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-01'
            Status = 'Available'
            AllowNewSession = $true
            IsUnavailable = $false
            SessionHostHealthCheckResults = @(
                [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
            )
        }

        $result = Get-SessionHostDeletionSafety `
            -ARMToken 'test-token' `
            -SessionHosts @($sessionHost) `
            -DeletionCandidates @($sessionHost) `
            -TargetSessionHostCount 2 `
            -MinimumCapacityPercentage 80 `
            -ReplacementMode DeleteFirst `
            -ScalingPlanTarget ([PSCustomObject]@{
                Source = 'ScalingPlan'
                CapacityPercentage = 50
                Phase = 'OffPeak->RampUp (look-ahead)'
                ScalingPlanName = 'weekday'
            })

        $result.DestructiveOperationsFrozen | Should -Be $true
        $result.SafeCandidates.Count | Should -Be 0
    }

    It 'allows SideBySide removal before RampUp while preserving the raised online target' {
        $hosts = @(
            1..6 | ForEach-Object {
                [PSCustomObject]@{
                    SessionHostName = "avd-0$_"
                    ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-0$_"
                    Status = 'Available'
                    AllowNewSession = $true
                    IsUnavailable = $false
                    SessionHostHealthCheckResults = @(
                        [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
                    )
                }
            }
        )

        $result = Get-SessionHostDeletionSafety `
            -ARMToken 'test-token' `
            -SessionHosts $hosts `
            -DeletionCandidates @($hosts | Select-Object -First 4) `
            -TargetSessionHostCount 4 `
            -MinimumCapacityPercentage 80 `
            -ReplacementMode SideBySide `
            -ScalingPlanTarget ([PSCustomObject]@{
                Source = 'ScalingPlan'
                CapacityPercentage = 50
                Phase = 'OffPeak->RampUp (look-ahead)'
                ScalingPlanName = 'weekday'
            })

        $result.DestructiveOperationsFrozen | Should -Be $false
        $result.MinimumOnlineHealthyHosts | Should -Be 2
        $result.SafeCandidates.Count | Should -Be 4
    }

    It 'reduces SideBySide Peak removal when replacement capacity is not yet online' {
        $hosts = @(
            1..6 | ForEach-Object {
                [PSCustomObject]@{
                    SessionHostName = "avd-0$_"
                    ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-0$_"
                    Status = 'Available'
                    AllowNewSession = $true
                    IsUnavailable = $false
                    SessionHostHealthCheckResults = @(
                        [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
                    )
                }
            }
        )

        $result = Get-SessionHostDeletionSafety `
            -ARMToken 'test-token' `
            -SessionHosts $hosts `
            -DeletionCandidates @($hosts | Select-Object -First 4) `
            -TargetSessionHostCount 4 `
            -MinimumCapacityPercentage 80 `
            -ReplacementMode SideBySide `
            -ScalingPlanTarget ([PSCustomObject]@{
                Source = 'ScalingPlan'
                CapacityPercentage = 100
                Phase = 'Peak'
                ScalingPlanName = 'weekday'
            })

        $result.DestructiveOperationsFrozen | Should -Be $false
        $result.MinimumOnlineHealthyHosts | Should -Be 4
        $result.SafeCandidates.Count | Should -Be 2
    }

    It 'allows SideBySide OffPeak removal down to one online host at a zero-percent target' {
        $hosts = @(
            1..5 | ForEach-Object {
                [PSCustomObject]@{
                    SessionHostName = "avd-0$_"
                    ResourceId = "/subscriptions/test/resourceGroups/hosts/providers/Microsoft.Compute/virtualMachines/avd-0$_"
                    Status = 'Available'
                    AllowNewSession = $true
                    IsUnavailable = $false
                    SessionHostHealthCheckResults = @(
                        [PSCustomObject]@{ healthCheckResult = 'HealthCheckSucceeded' }
                    )
                }
            }
        )

        $result = Get-SessionHostDeletionSafety `
            -ARMToken 'test-token' `
            -SessionHosts $hosts `
            -DeletionCandidates @($hosts | Select-Object -First 4) `
            -TargetSessionHostCount 4 `
            -MinimumCapacityPercentage 80 `
            -ReplacementMode SideBySide `
            -ScalingPlanTarget ([PSCustomObject]@{
                Source = 'ScalingPlan'
                CapacityPercentage = 0
                Phase = 'OffPeak'
                ScalingPlanName = 'weekday'
            })

        $result.DestructiveOperationsFrozen | Should -Be $false
        $result.MinimumOnlineHealthyHosts | Should -Be 1
        $result.SafeCandidates.Count | Should -Be 4
    }
}

Describe 'Session Host Replacer currently deploying metric' {
    BeforeAll {
        $runPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\run.ps1'
        $workbookPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\modules\workBook\workbookTemplate.json'
        $runScript = Get-Content -LiteralPath $runPath -Raw
        $workbook = Get-Content -LiteralPath $workbookPath -Raw | ConvertFrom-Json
        $operationsPage = $workbook.items | Where-Object { $_.name -eq 'operations-page' }
        $currentStatusQuery = ($operationsPage.content.items |
            Where-Object { $_.name -eq 'kpi-tiles' }).content.query
    }

    It 'counts session hosts in running ARM deployments without treating null as a deployment' {
        $runScript | Should -Match '\$currentlyDeploying = if \(\$runningDeployments\)'
        $runScript | Should -Match '\[int\]\(\(\$runningDeployments \| ForEach-Object \{ @\(\$_.SessionHostNames\)\.Count \} \| Measure-Object -Sum\)\.Sum\)'
        $runScript | Should -Match 'else \{\s+0\s+\}'

        $runningDeployments = $null
        $currentlyDeploying = if ($runningDeployments) {
            [int](($runningDeployments | ForEach-Object { @($_.SessionHostNames).Count } | Measure-Object -Sum).Sum)
        }
        else {
            0
        }
        $currentlyDeploying += 2

        $currentlyDeploying | Should -Be 2
    }

    It 'uses RunningDeployments from the latest metrics event' {
        $currentStatusQuery | Should -Match 'extend RunningDeployments = toint'
        $currentStatusQuery | Should -Match 'RunningDeployments:'
        $currentStatusQuery | Should -Match 'Deploying = coalesce\(RunningDeployments, 0\)'
        $currentStatusQuery | Should -Not -Match 'deployingFromSubmitted|Deployment submitted:'
    }
}

Describe 'Session Host Replacer DeleteFirst recovery contracts' {
    BeforeAll {
        $runPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\run.ps1'
        $deploymentPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.Deployment.psm1'
        $deviceCleanupPath = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.DeviceCleanup.psm1'
        $runScript = Get-Content -LiteralPath $runPath -Raw
        $deploymentScript = Get-Content -LiteralPath $deploymentPath -Raw
        $deviceCleanupScript = Get-Content -LiteralPath $deviceCleanupPath -Raw
    }

    It 'retries only unresolved pending host names after partial registration' {
        $retryNamePosition = $runScript.IndexOf('$deletedSessionHostNames = @($unresolvedHosts)')
        $deploymentPosition = $runScript.IndexOf('Deploy-SessionHosts -ARMToken $ARMToken', $retryNamePosition)

        $retryNamePosition | Should -BeGreaterThan -1
        $deploymentPosition | Should -BeGreaterThan $retryNamePosition
        $runScript | Should -Match ([regex]::Escape('-PreferredSessionHostNames $deletedSessionHostNames'))
    }

    It 'fails closed when recovery state cannot be read' {
        $runScript | Should -Match ([regex]::Escape("if (`$deploymentState.LastStatus -eq 'Error')"))
        $runScript | Should -Match 'Replacement cannot continue because deployment recovery state could not be read'
    }

    It 'requires the pending-host checkpoint to persist before deletion' {
        $savePosition = $runScript.IndexOf('Save-DeploymentState -DeploymentState $deploymentState -RequireSuccess')
        $deletePosition = $runScript.IndexOf('$deletionResults = Remove-SessionHosts', $savePosition)

        $savePosition | Should -BeGreaterThan -1
        $deletePosition | Should -BeGreaterThan $savePosition
        $deploymentScript | Should -Match '\[switch\] \$RequireSuccess'
        $deploymentScript | Should -Match 'if \(\$RequireSuccess\) \{\s+throw'
    }

    It 'confirms VM deletion only for ResourceNotFound or HTTP 404' {
        $deviceCleanupScript | Should -Match "error\.code -eq 'ResourceNotFound'"
        $deviceCleanupScript | Should -Match '\$statusCode -eq 404'
        $deviceCleanupScript | Should -Match 'Unable to verify VM deletion'
    }
}

Describe 'Session Host Replacer storage CMK propagation sequencing' {
    It 'starts CMK provisioning at the entry point before Function App deployment' {
        $bicep = Get-Content -LiteralPath $bicepPath -Raw
        $cmkPosition = $bicep.IndexOf("module storageCmk '../../shared/modules/orchestration/customerManagedKeys/customerManagedKeys.bicep'")
        $functionAppPosition = $bicep.IndexOf("module functionApp '../../shared/modules/orchestration/functionApp/functionApp.bicep'")

        $cmkPosition | Should -BeGreaterThan -1
        $functionAppPosition | Should -BeGreaterThan $cmkPosition
        $bicep | Should -Match 'module functionApp[\s\S]+dependsOn:\s*\[storageCmk\]'
    }

    It 'keeps CMK resource ownership out of the Function App module' {
        Get-Content -LiteralPath $functionAppModulePath -Raw |
            Should -Not -Match "module cmk '../customerManagedKeys/customerManagedKeys.bicep'"
    }

    It 'keeps the generated Function App deployment behind the top-level CMK deployment' {
        $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json

        $template.resources.storageCmk.type | Should -Be 'Microsoft.Resources/deployments'
        ($template.resources.functionApp.dependsOn -contains 'storageCmk') | Should -Be $true
        ($template.resources.functionApp.properties.template.resources.PSObject.Properties.Name -contains 'cmk') |
            Should -Be $false
    }
}

Describe 'Session Host Replacer centralized workbook placement' {
    It 'disables resource-log forwarding without disabling Application Insights invocation telemetry' {
        $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
        $appModule = $template.resources.functionApp
        $appModule.properties.parameters.enableFunctionAppDiagnosticSettings.value | Should -Be $false
        $appModule.properties.parameters.enableApplicationInsights.value |
            Should -Be "[not(empty(parameters('logAnalyticsWorkspaceResourceId')))]"
        $app = $appModule.properties.template
        $app.parameters.enableFunctionAppDiagnosticSettings.defaultValue | Should -Be $true
        $app.resources.functionAppDiagnosticSettings.condition |
            Should -Be "[and(parameters('enableFunctionAppDiagnosticSettings'), not(empty(parameters('logAnalyticsWorkspaceResourceId'))))]"
        ($app.resources.functionApp.properties.siteConfig.appSettings | ConvertTo-Json -Depth 30) |
            Should -Match 'APPLICATIONINSIGHTS_CONNECTION_STRING'
        $app.resources.applicationInsights.properties.WorkspaceResourceId |
            Should -Be "[parameters('logAnalyticsWorkspaceResourceId')]"
    }

    It 'derives workbook scope from the selected Log Analytics workspace' {
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "var workbookSubscriptionId = !empty\(logAnalyticsWorkspaceResourceId\)"
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "split\(logAnalyticsWorkspaceResourceId, '/'\)\[2\]"
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "var workbookResourceGroupName = !empty\(logAnalyticsWorkspaceResourceId\)"
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "split\(logAnalyticsWorkspaceResourceId, '/'\)\[4\]"
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match 'scope: resourceGroup\(workbookSubscriptionId, workbookResourceGroupName\)'
    }

    It 'uses one deterministic workbook name per Log Analytics workspace' {
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "guid\(toLower\(logAnalyticsWorkspaceResourceId\), 'session-host-replacer-workbook'\)"
    }

    It 'keeps the generated ARM workbook deployment in the monitoring scope' {
        $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
        $template.resources.workbook.subscriptionId | Should -Be "[variables('workbookSubscriptionId')]"
        $template.resources.workbook.resourceGroup | Should -Be "[variables('workbookResourceGroupName')]"
        $template.variables.workbookName |
            Should -Be "[guid(toLower(parameters('logAnalyticsWorkspaceResourceId')), 'session-host-replacer-workbook')]"
    }

    It 'associates the workbook with the shared monitoring resource' {
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "'cm-resource-parent': logAnalyticsWorkspaceResourceId"
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Not -Match "'cm-resource-parent': hostPoolResourceId"
        Get-Content -LiteralPath $workbookModulePath -Raw |
            Should -Match 'sourceId: logAnalyticsWorkspaceResourceId'
        Get-Content -LiteralPath $workbookModulePath -Raw |
            Should -Match 'fallbackResourceIds:\s*\[\s*logAnalyticsWorkspaceResourceId'
    }

    It 'explains shared workspace placement in the portal form' {
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        $monitoringStep = $form.view.properties.steps | Where-Object { $_.name -eq 'monitoring' }
        $functionMonitoring = $monitoringStep.elements |
            Where-Object { $_.name -eq 'functionAppMonitoringSection' }
        ($functionMonitoring.elements | Where-Object { $_.name -eq 'workbookInfoBox' }).options.text |
            Should -Match 'selected Log Analytics workspace subscription and resource group'
        ($functionMonitoring.elements | Where-Object { $_.name -eq 'workbookInfoBox' }).options.text |
            Should -Match 'same workspace reuse and update the same workbook'
    }
}

Describe 'Session Host Replacer configuration management experience' {
    BeforeAll {
        $workbookTemplate = Get-Content -LiteralPath $workbookTemplatePath -Raw | ConvertFrom-Json
        $workbookText = Get-Content -LiteralPath $workbookTemplatePath -Raw
        $configurationScript = Get-Content -LiteralPath $configurationScriptPath -Raw
        $runScript = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\run.ps1') -Raw
        $tokens = $null
        $parseErrors = $null
        $configurationAst = [System.Management.Automation.Language.Parser]::ParseFile(
            $configurationScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
    }

    It 'shows effective scaling behavior and a Function App management link in the workbook' {
        $workbookTemplate.version | Should -Be 'Notebook/1.0'
        $workbookText | Should -Match 'Configuration and Effective Behavior'
        $workbookText | Should -Match 'New delete/deploy batches frozen; recovery continues'
        $workbookText | Should -Match 'Capacity-safe SideBySide removal permitted; active scaling target applies'
        $workbookText | Should -Match '"linkTarget": "ResourceOverview"'
        $workbookText | Should -Match 'Set-SessionHostReplacerConfiguration.ps1'
    }

    It 'separates configuration from operations and uses compact primary visualizations' {
        $pageNavigation = $workbookTemplate.items | Where-Object { $_.name -eq 'page-navigation' }
        $pageParameter = $pageNavigation.content.parameters |
            Where-Object { $_.name -eq 'DashboardPage' }
        $pageParameter.query | Should -Match '"operations", "Operations", true'
        $pageParameter.query | Should -Match '"configuration", "Configuration", false'
        $pageParameter.value | Should -Be 'operations'

        $configurationPage = $workbookTemplate.items |
            Where-Object { $_.name -eq 'configuration-page' }
        $operationsPage = $workbookTemplate.items |
            Where-Object { $_.name -eq 'operations-page' }
        $configurationPage.conditionalVisibility.value | Should -Be 'configuration'
        $operationsPage.conditionalVisibility.value | Should -Be 'operations'
        (@($configurationPage.content.items.name) -contains 'config-table') | Should -Be $true
        $configurationPage.content.items.name | Should -Not -Contain 'maintenance-scheduler-parameters'
        $configurationPage.content.items.name | Should -Contain 'config-management-guidance'
        (@($operationsPage.content.items.name) -contains 'kpi-tiles') | Should -Be $true

        ($configurationPage.content.items |
            Where-Object { $_.name -eq 'config-table' }).content.size | Should -Be 1
        ($operationsPage.content.items |
            Where-Object { $_.name -eq 'kpi-tiles' }).content.size | Should -Be 1
    }

    It 'populates the host-pool dropdown from actual AVD host-pool resources' {
        $globalParameters = $workbookTemplate.items |
            Where-Object { $_.name -eq 'parameters' }
        $hostPoolParameter = $globalParameters.content.parameters |
            Where-Object { $_.name -eq 'HostPool' }

        $hostPoolParameter.queryType | Should -Be 1
        $hostPoolParameter.resourceType | Should -Be 'microsoft.resourcegraph/resources'
        $hostPoolParameter.query | Should -Match "type =~ 'microsoft\.desktopvirtualization/hostpools'"
        $hostPoolParameter.query | Should -Not -Match 'traces|extract'
    }

    It 'logs the Function App resource ID used by the workbook link' {
        $runScript | Should -Match 'Write-ShrSettingsSnapshot'
        $coreScript = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\functions\Modules\SessionHostReplacer\SessionHostReplacer.Core.psm1') -Raw
        $coreScript | Should -Match 'WEBSITE_OWNER_NAME'
        $coreScript | Should -Match 'WEBSITE_RESOURCE_GROUP'
        $coreScript | Should -Match 'FunctionAppResourceId: \{15\}'
    }

    It 'provides a syntactically valid guarded configuration script' {
        $parseErrors.Count | Should -Be 0
        $configurationScript | Should -Match 'SupportsShouldProcess'
        $configurationScript | Should -Match '/config/appsettings/list\?api-version='
        $configurationScript | Should -Match '/config/appsettings\?api-version='
        $configurationScript | Should -Match 'A future Template Spec redeployment can overwrite these values'
        $configurationScript | Should -Match "'DeleteFirst', 'SideBySide'"
        $configurationScript | Should -Match 'MaintenanceRequest'
    }

    It 'does not allow infrastructure or replacement mode changes through the update script' {
        $parameterNames = @($configurationAst.ParamBlock.Parameters | ForEach-Object {
            $_.Name.VariablePath.UserPath
        })

        ($parameterNames -contains 'ReplacementMode') | Should -Be $false
        ($parameterNames -contains 'TimerSchedule') | Should -Be $false
        ($parameterNames -contains 'RemoveEntraDevice') | Should -Be $false
        ($parameterNames -contains 'RemoveIntuneDevice') | Should -Be $false
        $configurationScript | Should -Match 'must be changed through\s+the Session Host Replacer Template Spec or Bicep deployment'
    }

    It 'blocks a one-host DeleteFirst target and preserves unrelated settings' {
        $configurationScript | Should -Match "DeleteFirst cannot replace a one-host target"
        $configurationScript | Should -Match '\$settings\.PSObject\.Properties\[\$change\.Setting\]'
        $configurationScript | Should -Match 'Add-Member -NotePropertyName \$change\.Setting'
        $configurationScript | Should -Match 'Body @\{ properties = \$settings \}'
    }
}

Describe 'Session Host Replacer rollback operator experience' {
    BeforeAll {
        $rollbackScript = Get-Content -LiteralPath $rollbackScriptPath -Raw
        $tokens = $null
        $parseErrors = $null
        $rollbackAst = [System.Management.Automation.Language.Parser]::ParseFile(
            $rollbackScriptPath,
            [ref]$tokens,
            [ref]$parseErrors
        )
    }

    It 'provides a syntactically valid fail-closed rollback script' {
        $parseErrors.Count | Should -Be 0
        $rollbackScript | Should -Match 'SupportsShouldProcess'
        $rollbackScript | Should -Match 'Assert-UnchangedSettings'
        $rollbackScript | Should -Match "ReplacementMode"
        $rollbackScript | Should -Match "EnableShutdownRetention"
    }

    It 'provides one top-level confirmation for the complete rollback plan' {
        $confirmations = @($rollbackAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                $node.Member.Value -eq 'ShouldProcess'
        }, $true))
        $confirmations.Count | Should -Be 1
    }

    It 'exposes guided rollback, an explicit emergency restore, and a way to resume latest selection' {
        $parameterNames = @($rollbackAst.ParamBlock.Parameters | ForEach-Object {
            $_.Name.VariablePath.UserPath
        })

        ($parameterNames -contains 'RestoreOnly') | Should -Be $true
        ($parameterNames -contains 'ResumeLatest') | Should -Be $true
        ($parameterNames -contains 'ImageVersion') | Should -Be $true
        ($parameterNames -contains 'StartBatchSize') | Should -Be $true
    }
}

Describe 'Session Host Replacer Application Insights isolation' {
    It 'uses the common purpose-based Insights name independently of Function App overrides' {
        Get-Content -LiteralPath $namingPath -Raw |
            Should -Match "applicationInsightsName: resourceNameForType\(convention, 'Microsoft\.Insights/components', identifier, context\)"
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match 'applicationInsightsName: naming\.applicationInsightsName'
        $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
        $template.resources.functionApp.properties.parameters.applicationInsightsName.value |
            Should -BeExactly "[variables('naming').applicationInsightsName]"
        $policy = Get-TestNamingPolicy
        $policy.patterns.functionInsightsOverride | Should -BeNullOrEmpty
    }

    Describe 'Session Host Replacer common infrastructure naming and shared plan ownership' {
        BeforeAll {
            $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
            $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
            $advanced = $form.view.properties.steps | Where-Object name -eq 'advanced'
            $namingControls = ($advanced.elements | Where-Object name -eq 'infrastructureNaming').elements
        }

        It 'derives the common application identifier from the host pool and shr purpose' {
            $template.variables.effectiveIdentifier | Should -Match "parameters\('identifier'\)"
            $template.variables.effectiveIdentifier | Should -Match "variables\('hostPoolName'\)"
            $template.variables.applicationIdentifier | Should -Match "variables\('effectiveIdentifier'\)"
            $template.variables.naming | Should -Match 'functionAppNames'
            $template.variables.naming | Should -Match "parameters\('functionAppResourceGroupName'\)|variables\('namingContext'\)"
            $template.variables.naming | Should -Match "parameters\('storageAccountNameOverride'\)"
            $template.variables.namingContext | ConvertTo-Json -Compress | Should -Match "parameters\('functionAppResourceGroupName'\)"
        }

        It 'keeps the existing-plan branch and creates a separately scoped shared plan only when requested' {
            $template.resources.hostingPlan.condition | Should -Be "[empty(parameters('existingAppServicePlanResourceId'))]"
            $template.resources.hostingPlan.resourceGroup | Should -Be "[variables('aspResourceGroupName')]"
            $template.variables.appServicePlanName | Should -Match "parameters\('appServicePlanNameOverride'\)"
            $template.variables.appServicePlanName | Should -Match 'resourceNameForType'
            $template.variables.appServicePlanName | Should -Not -Match "variables\('effectiveIdentifier'\)|variables\('applicationIdentifier'\)"
            $template.resources.functionApp.properties.parameters.serverFarmId |
                Should -Be "[if(not(empty(parameters('existingAppServicePlanResourceId'))), createObject('value', parameters('existingAppServicePlanResourceId')), createObject('value', reference('hostingPlan').outputs.hostingPlanId.value))]"
        }

        It 'retains the internal deployment prefix independently of the global naming hash' {
            $template.variables.uniqueStringHosts | Should -Match 'scopeIdUnique'
            $template.variables.naming | Should -Not -Match 'uniqueStringHosts'
            Get-Content -LiteralPath $bicepPath -Raw | Should -Match "value: 'shr-`\$\{uniqueStringHosts\}'"
        }

        It 'offers name overrides and availability checks for tagged and untagged pools alike' {
            ($namingControls | Where-Object name -eq 'enableCustomNames').visible | Should -Be $true
            foreach ($name in @('functionAppNameOverride', 'storageAccountNameOverride', 'storageEncryptionIdentityNameOverride', 'appServicePlanNameOverride')) {
                $control = $namingControls | Where-Object name -eq $name
                $control.visible | Should -Match 'enableCustomNames'
                $control.visible | Should -Not -Match 'hpNamingConvention'
                $form.view.outputs.parameters.$name | Should -Match 'enableCustomNames'
                $form.view.outputs.parameters.$name | Should -Not -Match 'hpNamingConvention'
            }
            foreach ($api in $advanced.elements | Where-Object type -eq 'Microsoft.Solutions.ArmApiControl') {
                $api.condition | Should -Match 'enableCustomNames'
                $api.condition | Should -Not -Match 'hpNamingConvention'
            }
            ($namingControls | Where-Object name -eq 'applicationNamingInfo').options.text | Should -Not -Match '^\['
        }
    }

    It 'deploys Application Insights through the Function App resource-group-scoped orchestration' {
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Match "module functionApp '../../shared/modules/orchestration/functionApp/functionApp.bicep' = \{\s*scope: resourceGroup\(functionAppResourceGroupName\)"
    }

    It 'does not expose an Application Insights name override' {
        Get-Content -LiteralPath $bicepPath -Raw |
            Should -Not -Match 'applicationInsightsNameOverride'

        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json
        ($form.view.outputs.parameters.PSObject.Properties.Name -notcontains 'applicationInsightsNameOverride') |
            Should -Be $true
        Get-Content -LiteralPath $formPath -Raw |
            Should -Not -Match 'applicationInsightsNameOverride'
    }
}
