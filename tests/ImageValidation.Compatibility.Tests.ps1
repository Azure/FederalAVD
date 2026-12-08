BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $addonPath = Join-Path $repoRoot 'deployments\add-ons\imageValidation'
    $source = Get-Content -LiteralPath (Join-Path $addonPath 'main.bicep') -Raw
    $template = Get-Content -LiteralPath (Join-Path $addonPath 'main.json') -Raw | ConvertFrom-Json
    $form = Get-Content -LiteralPath (Join-Path $addonPath 'uiFormDefinition.json') -Raw | ConvertFrom-Json
    $vmSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/validation'
    $integrationSubnet = '/subscriptions/a/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/integration'
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')

    function New-ImageValidationFixture([string]$Mode) {
        @{
            basics = @{ scope = @{ resourceGroup = 'rg-imgv'; subscription = @{ subscriptionId = 'test-subscription' } } }
            virtualMachine = @{
                general = @{ virtualMachine = 'vm-imgv'; size = 'Standard_D4s_v5'; bootDiagnostics = $true }
                image = @{ licenseType = 'Windows_Client'; versionsApi = @{ transformed = @{ list = @(@{ value = '/gallery/images/image/versions/1.0.0' }) } } }
                credentials = @{ keyVault = @{ id = '/credentials/vault' } }
                network = @{ subnet = $vmSubnet; privateIPAddress = '10.0.0.4'; acceleratedNetworking = $true }
                security = @{ securityType = 'TrustedLaunch'; secureBoot = $true; vTpm = $true; integrityMonitoring = $true }
                disk = @{ controllerType = 'SCSI'; encryptionAtHost = $true; encryptionType = 'EncryptionAtRestWithPlatformKey'; diskEncryptionSet = 'des-imgv' }
                customizations = @{ addCustomScripts = $false }
            }
            functionApp = @{
                general = @{ existingAppServicePlan = $false; appServicePlanSku = 'P0v3'; schedule = '0 0 21 * * *'; timeZone = 'UTC' }
                networkSettings = @{ networkAccess = $Mode; delegatedSubnet = $integrationSubnet }
                privateDnsZones = @{ azureBlobs = '/dns/blob'; azureFunctions = '/dns/websites'; keyVault = '/dns/vault' }
                monitoring = @{ enableMonitoring = 'enabled'; workspace = @{ id = '/workspace' }; privateLinkScope = @{ id = '/scope' } }
            }
            advanced = @{
                infrastructureNaming = @{
                    identifier = ''; enableCustomNames = $true; enableCustomAbbreviations = $false
                    applicationInsightsNameOverride = 'appi-imgv'; appServicePlanNameOverride = 'asp-imgv'; functionAppNameOverride = 'fa-imgv'
                    keyVaultNameOverride = 'kv-imgv'; storageAccountNameOverride = 'stimgv'; userAssignedIdentityNameOverride = 'id-imgv'
                    diskNameOverride = 'disk-imgv'; networkInterfaceNameOverride = 'nic-imgv'; templateSpecNameOverride = 'ts-imgv'
                }
                tagsSection = @{ tags = @{ 'Microsoft.Compute/virtualMachines' = @{ Purpose = 'Validation' } } }
            }
        }
    }

    function Invoke-ImageValidationNetworking([string]$Mode, [hashtable]$Overrides = @{}) {
        $local = ($source -split '(?m)^resource rg ')[0].Replace("targetScope = 'subscription'", "targetScope = 'local'")
        $local = [regex]::Replace($local, '(?m)^import [^\r\n]*\r?\n', '')
        $local = $local.Replace('param virtualMachineCustomizations artifactCustomizationType[]', 'param virtualMachineCustomizations array')
        $local = $local.Replace('param namingConvention namingConventionConfig', 'param namingConvention object')
        $local = [regex]::Replace($local, '(?s)var applicationIdentifier = .*?(?=var integrationSubnetId)', '')
        $local = [regex]::Replace($local, '(?m)^param (\w+) string\r?$', 'param $1 string = ''test''')
        $values = @{
            endpointType = $Mode; location = 'usgovvirginia'; subnetResourceId = $vmSubnet; privateIPAddress = '10.0.0.4'
            functionAppDelegatedSubnetResourceId = $integrationSubnet; azureBlobPrivateDnsZoneResourceId = '/dns/blob'
            azureFunctionAppPrivateDnsZoneResourceId = '/dns/websites'; azureKeyVaultPrivateDnsZoneResourceId = '/dns/vault'
        }
        foreach ($name in $Overrides.Keys) { $values[$name] = $Overrides[$name] }
        foreach ($name in $values.Keys) {
            $local = [regex]::Replace($local, "(?m)^param $name string[^\r\n]*", "param $name string = '$($values[$name])'")
        }
        $local = [regex]::Replace($local, '(?m)^param ', "#disable-next-line no-unused-params`nparam ")
        $fixture = Join-Path $TestDrive 'image-validation-networking.bicep'
        [IO.File]::WriteAllText($fixture, $local + @"

output encodedResults string = base64(string({
  publicAccess: publicNetworkAccess
  subnetIds: permittedSubnetIds
  vmSubnet: subnetResourceId
  integrationSubnet: integrationSubnetId
  dns: [blobDnsZoneId, appDnsZoneId, vaultDnsZoneId]
  integrityMonitoring: integrityMonitoringValidation
}))
"@)
        Invoke-TestNamingVectors -TemplateFile $fixture
    }
}

Describe 'Image Validation original interface compatibility' {
    It 'retains the original parameter names and topology defaults while adding optional naming inputs' {
        $expected = @(
            'acceleratedNetworking', 'applicationInsightsName', 'appServicePlanName', 'appServicePlanSku', 'appServicePlanResourceId'
            'artifactsContainerUri', 'artifactsUserAssignedIdentityResourceId', 'azureBlobPrivateDnsZoneResourceId'
            'azureFunctionAppPrivateDnsZoneResourceId', 'azureKeyVaultPrivateDnsZoneResourceId', 'bootDiagnostics'
            'diskControllerType', 'diskEncryptionSetName', 'diskEncryptionType', 'diskName', 'encryptionAtHost', 'endpointType'
            'functionAppDelegatedSubnetResourceId', 'functionAppName', 'imageLicenseType', 'imageVersionResourceId'
            'integrityMonitoring', 'keyVaultName', 'keyVaultResourceId', 'location', 'logAnalyticsWorkspaceResourceId'
            'networkInterfaceName', 'privateLinkScopeResourceId', 'privateIPAddress', 'resourceGroupName', 'schedule'
            'secureBoot', 'securityType', 'storageAccountName', 'subnetResourceId', 'tags', 'templateSpecName', 'timeZone'
            'userAssignedIdentityName', 'virtualMachineCustomizations', 'virtualMachineName', 'virtualMachineSize', 'vTpm'
            'identifier', 'namingConvention', 'namingResourceTypeCodes'
        )
        @($template.parameters.PSObject.Properties.Name | Sort-Object) | Should -Be @($expected | Sort-Object)
        $template.parameters.endpointType.defaultValue | Should -Be 'private'
        @($template.parameters.endpointType.allowedValues | Sort-Object) | Should -Be @('private', 'public', 'service')
        $template.parameters.subnetResourceId.minLength | Should -Be 1
        $template.parameters.subnetResourceId.PSObject.Properties.Name | Should -Not -Contain 'defaultValue'
        $appStep = $form.view.properties.steps | Where-Object name -eq functionApp
        @($appStep.elements.name) | Should -Be @('general', 'networkSettings', 'privateDnsZones', 'monitoring')
    }

    It 'clears hidden overrides with <Case> toggles without changing the explicit VM and group' -ForEach @(
        @{ Case = 'unchecked'; Toggle = $false }
        @{ Case = 'uninitialized'; Toggle = $null }
    ) {
        $fixture = New-ImageValidationFixture private
        $fixture.advanced.infrastructureNaming.enableCustomNames = $Toggle
        $fixture.advanced.infrastructureNaming.enableCustomAbbreviations = $Toggle
        foreach ($name in @(
            'applicationInsightsName', 'appServicePlanName', 'functionAppName', 'keyVaultName',
            'storageAccountName', 'userAssignedIdentityName', 'diskName', 'networkInterfaceName', 'templateSpecName'
        )) {
            Invoke-CuiExpression $form.view.outputs.parameters.$name $fixture | Should -Be ''
            $template.parameters.$name.defaultValue | Should -Be ''
        }
        $codes = Invoke-CuiExpression $form.view.outputs.parameters.namingResourceTypeCodes $fixture
        $codes.Count | Should -Be 0
        Invoke-CuiExpression $form.view.outputs.parameters.virtualMachineName $fixture | Should -Be 'vm-imgv'
        Invoke-CuiExpression $form.view.outputs.parameters.resourceGroupName $fixture | Should -Be 'rg-imgv'
    }

    It 'serializes custom abbreviations only when enabled and clears a hidden new-plan override' {
        $fixture = New-ImageValidationFixture private
        $fixture.advanced.infrastructureNaming.enableCustomAbbreviations = $true
        $naming = ($form.view.properties.steps | Where-Object name -eq advanced).elements | Where-Object name -eq infrastructureNaming
        foreach ($control in $naming.elements | Where-Object { $_.type -eq 'Microsoft.Common.TextBox' -and $_.name -notmatch 'Override$|^identifier$' }) {
            $fixture.advanced.infrastructureNaming[$control.name] = $control.defaultValue
        }
        $fixture.advanced.infrastructureNaming.functionApps = 'func'
        $codes = Invoke-CuiExpression $form.view.outputs.parameters.namingResourceTypeCodes $fixture
        $codes.functionApps | Should -Be 'func'
        $codes.keyVaults | Should -Be 'kv'
        $codes.Count | Should -Be 8
        $fixture.functionApp.general.existingAppServicePlan = $true
        $fixture.functionApp.general.appServicePlan = @{ id = '/existing/plan' }
        Invoke-CuiExpression $form.view.outputs.parameters.appServicePlanName $fixture | Should -Be ''
        Invoke-CuiExpression $form.view.outputs.parameters.appServicePlanResourceId $fixture | Should -Be '/existing/plan'
    }

    It 'validates explicit <Control> availability without treating a different existing resource as reusable' -ForEach @(
        @{ Control = 'functionApp'; Parameter = 'functionAppName'; ResourceType = 'Microsoft.Web/sites' }
        @{ Control = 'storage'; Parameter = 'storageAccountName'; ResourceType = 'Microsoft.Storage/storageAccounts' }
        @{ Control = 'keyVault'; Parameter = 'keyVaultName'; ResourceType = 'Microsoft.KeyVault/vaults' }
    ) {
        $fixture = New-ImageValidationFixture private
        $naming = ($form.view.properties.steps | Where-Object name -eq advanced).elements | Where-Object name -eq infrastructureNaming
        $controlDefinition = $naming.elements | Where-Object name -eq "${Parameter}Override"
        $validation = $controlDefinition.constraints.validations[-1].isValid
        $apiName = "${Control}CheckNameAvailabilityApi"
        $lookupName = "${Control}ExistingResourceApi"
        $fixture.advanced[$apiName] = $null
        $fixture.advanced[$lookupName] = $null
        Invoke-CuiExpression $validation $fixture | Should -BeFalse
        $fixture.advanced[$apiName] = @{ nameAvailable = $true }
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
        $fixture.advanced[$apiName] = @{ nameAvailable = $false }
        $name = $fixture.advanced.infrastructureNaming["${Parameter}Override"]
        $fixture.advanced[$lookupName] = @{ id = "/subscriptions/test-subscription/resourceGroups/rg-imgv/providers/$ResourceType/$name".ToUpperInvariant() }
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
        $fixture.advanced[$lookupName] = @{ id = "/subscriptions/other/resourceGroups/rg-imgv/providers/$ResourceType/$name" }
        Invoke-CuiExpression $validation $fixture | Should -BeFalse
        $fixture.advanced.infrastructureNaming["${Parameter}Override"] = ''
        Invoke-CuiExpression $validation $fixture | Should -BeTrue
    }

    It 'emits compatible parameter types and selected topology for <Mode>' -ForEach @(
        @{ Mode = 'private' }; @{ Mode = 'service' }; @{ Mode = 'public' }
    ) {
        $fixture = New-ImageValidationFixture $Mode
        $outputs = @{}
        foreach ($output in $form.view.outputs.parameters.PSObject.Properties) {
            $value = Invoke-CuiExpression $output.Value $fixture
            $outputs[$output.Name] = $value
            $parameter = $template.parameters.($output.Name)
            while ($parameter.'$ref') { $parameter = $template.definitions.(($parameter.'$ref' -split '/')[-1]) }
            $type = $parameter.type
            switch ($type) {
                string { $value | Should -BeOfType ([string]) }
                bool { $value | Should -BeOfType ([bool]) }
                array { ($value -is [array]) | Should -BeTrue }
                object { ($value -is [System.Collections.IDictionary]) | Should -BeTrue }
                default { throw "Unexpected parameter: $($output.Name)" }
            }
        }
        $outputs.endpointType | Should -Be $Mode
        $outputs.subnetResourceId | Should -Be $vmSubnet
        $outputs.functionAppDelegatedSubnetResourceId | Should -Be $(if ($Mode -eq 'public') { '' } else { $integrationSubnet })
        foreach ($entry in @{ azureBlobPrivateDnsZoneResourceId = '/dns/blob'; azureFunctionAppPrivateDnsZoneResourceId = '/dns/websites'; azureKeyVaultPrivateDnsZoneResourceId = '/dns/vault' }.GetEnumerator()) {
            $outputs[$entry.Key] | Should -Be $(if ($Mode -eq 'private') { $entry.Value } else { '' })
        }
        $outputs.privateLinkScopeResourceId | Should -Be $(if ($Mode -eq 'private') { '/scope' } else { '' })
        $outputs.diskEncryptionSetName | Should -Be ''
        @($outputs.virtualMachineCustomizations).Count | Should -Be 0
        $outputs.tags['Microsoft.Compute/virtualMachines'].Purpose | Should -Be 'Validation'
    }

    It 'maps <Mode> into the current shared-module policy and original subnet rules' -ForEach @(
        @{ Mode = 'private'; Policy = 'Disabled'; Subnets = 0 }
        @{ Mode = 'service'; Policy = 'EnabledWithRestrictions'; Subnets = 2 }
        @{ Mode = 'public'; Policy = 'Enabled'; Subnets = 0 }
    ) {
        $result = Invoke-ImageValidationNetworking $Mode
        $result.publicAccess.value | Should -Be $Policy
        $result.vmSubnet.value | Should -Be $vmSubnet
        @($result.subnetIds.value).Count | Should -Be $Subnets
        if ($Mode -eq 'service') { @($result.subnetIds.value) | Should -Be @($vmSubnet, $integrationSubnet) }
    }

    It 'rejects incomplete <Mode> topology: <Name>' -ForEach @(
        @{ Mode = 'private'; Name = 'functionAppDelegatedSubnetResourceId' }
        @{ Mode = 'service'; Name = 'functionAppDelegatedSubnetResourceId' }
        @{ Mode = 'private'; Name = 'azureBlobPrivateDnsZoneResourceId' }
        @{ Mode = 'private'; Name = 'azureFunctionAppPrivateDnsZoneResourceId' }
        @{ Mode = 'private'; Name = 'azureKeyVaultPrivateDnsZoneResourceId' }
    ) {
        { Invoke-ImageValidationNetworking $Mode @{ $Name = '' } } | Should -Throw "*$Name*"
    }

    It 'allows public deployments without Function integration or private DNS, retaining the VM subnet' {
        $result = Invoke-ImageValidationNetworking public @{
            functionAppDelegatedSubnetResourceId = ''; azureBlobPrivateDnsZoneResourceId = ''
            azureFunctionAppPrivateDnsZoneResourceId = ''; azureKeyVaultPrivateDnsZoneResourceId = ''
        }
        $result.vmSubnet.value | Should -Be $vmSubnet
        $result.integrationSubnet.value | Should -Be ''
        @($result.subnetIds.value).Count | Should -Be 0
    }

    It 'adapts private endpoints, vault access, runtime subnet and RBAC without changing backend contracts' {
        $call = $template.resources.functionApp.properties
        foreach ($family in @('storage', 'functionApp')) {
            $call.parameters.("${family}PrivateEndpoint").value | Should -Be "[equals(parameters('endpointType'), 'private')]"
            $call.parameters.("${family}PrivateEndpointSubnetResourceId").value | Should -Be "[parameters('subnetResourceId')]"
        }
        $vault = $template.resources.keyVault
        $vault.properties.parameters.publicNetworkAccess | Should -Be "[if(equals(parameters('endpointType'), 'private'), createObject('value', 'Disabled'), createObject('value', 'Enabled'))]"
        $vault.properties.parameters.networkAcls | Should -Match "if\(equals\(parameters\('endpointType'\), 'service'\)"
        $vault.properties.parameters.networkAcls | Should -Match "'id', parameters\('subnetResourceId'\)"
        $template.resources.keyVaultPrivateEndpoint.condition | Should -Be "[equals(parameters('endpointType'), 'private')]"
        $template.resources.keyVaultPrivateEndpoint.properties.parameters.privateDNSZoneIds.value | Should -Be @("[variables('vaultDnsZoneId')]")
        $call.parameters.functionAppAppSettings.value | Should -Match "'name', 'subnetResourceId', 'value', parameters\('subnetResourceId'\)"
        $template.resources.virtualNetworkRoleAssignment.subscriptionId | Should -Be "[split(parameters('subnetResourceId'), '/')[2]]"
        $template.resources.virtualNetworkRoleAssignment.resourceGroup | Should -Be "[split(parameters('subnetResourceId'), '/')[4]]"
        $template.resources.virtualNetworkRoleAssignment.properties.parameters.virtualNetworkName.value | Should -Be "[split(parameters('subnetResourceId'), '/')[8]]"
        $template.resources.functionApp.dependsOn | Should -Contain 'keys'
        foreach ($name in $call.parameters.PSObject.Properties.Name) {
            $call.template.parameters.PSObject.Properties.Name | Should -Contain $name
        }
    }
}
