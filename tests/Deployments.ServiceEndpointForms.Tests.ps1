BeforeDiscovery {
    $formCases = @(
        @{ Folder = 'add-ons\fslogixStorage'; Step = 'zeroTrust'; Services = @('storage') }
        @{ Folder = 'add-ons\sessionHostReplacer'; Step = 'infrastructure'; Services = @('storage', 'functionApp') }
        @{ Folder = 'add-ons\imageValidation'; Step = 'functionApp'; Services = @('storage', 'keyVault', 'functionApp') }
        @{ Folder = 'add-ons\fslogixProfileManagement'; Step = 'functionApp'; Services = @('storage', 'keyVault', 'functionApp') }
        @{ Folder = 'hostpoolPoc'; Step = 'options'; Services = @('storage') }
    )
    $sharedEndpointCases = @(
        foreach ($mask in 0..31) {
            @{
                Mask = $mask
                Secrets = [bool]($mask -band 1)
                Encryption = [bool]($mask -band 2)
                Backup = [bool]($mask -band 4)
                Feed = [bool]($mask -band 8)
                Global = [bool]($mask -band 16)
            }
        }
    )
    $paasScenarioCases = @($formCases | Where-Object {
        $_.Folder -in @('hostpools', 'automatedHostPools', 'sharedServices', 'imageManagement', 'add-ons\sessionHostReplacer', 'add-ons\fslogixStorage')
    })
    function Get-DnsPresentationCases($Elements, $Reference, $Folder) {
        foreach ($element in $Elements) {
            $path = "$Reference.$($element.name)"
            if ($element.type -eq 'Microsoft.Common.DropDown' -and $element.name -match 'PrivateDnsZone$') {
                $namespaces = @{
                    file = 'privatelink.file.'
                    blob = 'privatelink.blob.'
                    queue = 'privatelink.queue.'
                    table = 'privatelink.table.'
                    vault = 'privatelink.vaultcore.'
                    websites = 'privatelink.azurewebsites.'
                    backup = '.backup.'
                    avd = 'privatelink.wvd.'
                    feed = 'privatelink.wvd.'
                    global = 'privatelink-global.wvd.'
                    globalFeed = 'privatelink-global.wvd.'
                }
                $namespace = $namespaces[$element.name -replace 'PrivateDnsZone$', '']
                $api = [regex]::Match($element.constraints.allowedValues, "steps\('[^']+'\)(?:\.[A-Za-z_][A-Za-z0-9_]*)+\.value").Value
                @{
                    Folder = $Folder
                    Reference = $path
                    Control = $element
                    Namespace = $namespace
                    ApiReference = $api -replace '\.value$', ''
                }
            }
            if ($element.elements) {
                Get-DnsPresentationCases $element.elements $path $Folder
            }
        }
    }
    $root = Split-Path -Parent $PSScriptRoot
    $portalFormCases = @(Get-ChildItem -LiteralPath (Join-Path $root 'deployments') -Filter 'uiFormDefinition.json' -Recurse -File |
        ForEach-Object { @{ FormPath = $_.FullName; Folder = $_.DirectoryName.Substring($root.Length + 1) } })
    $dnsPresentationCases = @(
        Get-ChildItem -LiteralPath (Join-Path $root 'deployments') -Filter 'uiFormDefinition.json' -Recurse -File |
            ForEach-Object {
                $folder = $_.DirectoryName.Substring($root.Length + 1)
                if ($folder -in @('deployments\sharedServices', 'deployments\imageManagement')) { return }
                $form = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json -AsHashtable
                foreach ($step in $form.view.properties.steps) {
                    Get-DnsPresentationCases $step.elements "steps('$($step.name)')" $folder
                }
            }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    # This bounded evaluator executes the documented functions used by these selectors.
    # It is not a Portal emulator; live rendering and API response transforms still require smoke tests.
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')

    function Get-GroupedNetworkingBindings($Parameters) {
        $result = $Parameters.Clone()
        if ($Parameters.ContainsKey('storageNetworkAccess')) {
            $result.storagePublicNetworkAccess = $Parameters.paasPublicNetworkAccess
            $topology = $Parameters.storageNetworkAccess
            $result.storagePrivateEndpoint = "[equals($($topology.Substring(1, $topology.Length - 2)), 'PrivateEndpoint')]"
            $result.storagePrivateEndpointSubnetResourceId = $Parameters.privateEndpointSubnetResourceId
            $result.blobPrivateDnsZoneResourceId = $Parameters.azureBlobPrivateDnsZoneResourceId
            return $result
        }
        $networkingExpression = if ($Parameters.ContainsKey('functionAppNetworkingConfig')) {
            $Parameters.functionAppNetworkingConfig
        } else { $Parameters.paasNetworking }
        $paasProperties = Get-CuiObjectProperties $networkingExpression
        foreach ($family in @('storage', 'keyVault', 'functionApp')) {
            if (-not $paasProperties.ContainsKey($family)) { continue }
            $outer = ConvertTo-CuiAst (Get-CuiObjectBinding $networkingExpression $family)
            $owner = ConvertFrom-CuiAst $outer.Arguments[0]
            $native = "[$(ConvertFrom-CuiAst $outer.Arguments[1])]"
            foreach ($pair in @(
                @{ Key = 'publicNetworkAccess'; Suffix = 'PublicNetworkAccess'; Fallback = "'Disabled'" }
                @{ Key = 'privateEndpoint'; Suffix = 'PrivateEndpoint'; Fallback = 'false' }
                @{ Key = 'permittedIPs'; Suffix = 'PermittedIPs'; Fallback = "parse('[]')" }
                @{ Key = 'serviceEndpointSubnetResourceIds'; Suffix = 'ServiceEndpointSubnetResourceIds'; Fallback = "parse('[]')" }
            )) {
                $inner = Get-CuiObjectBinding $native $pair.Key
                $result["$family$($pair.Suffix)"] = "[if($owner, $($inner.Substring(1, $inner.Length - 2)), $($pair.Fallback))]"
            }
        }
        $placementProperties = Get-CuiObjectProperties $Parameters.privateEndpointSubnetResourceIds
        foreach ($pair in @(
            @{ Key = 'sharedResources'; Old = 'sharedResourcesPrivateEndpointSubnetResourceId' }
            @{ Key = 'hostPoolResources'; Old = 'hostPoolResourcesPrivateEndpointSubnetResourceId' }
        )) {
            if ($placementProperties.ContainsKey($pair.Key)) {
                $result[$pair.Old] = Get-CuiObjectBinding $Parameters.privateEndpointSubnetResourceIds $pair.Key
            }
        }
        if ($paasProperties.ContainsKey('storage') -and $placementProperties.ContainsKey('sharedResources') -and -not $placementProperties.ContainsKey('hostPoolResources')) {
            $result.storagePrivateEndpointSubnetResourceId = Get-CuiObjectBinding $Parameters.privateEndpointSubnetResourceIds 'sharedResources'
        }
        foreach ($family in @('storage', 'keyVault', 'backup', 'disk')) {
            if ($placementProperties.ContainsKey($family)) {
                $result["${family}PrivateEndpointSubnetResourceId"] = Get-CuiObjectBinding $Parameters.privateEndpointSubnetResourceIds $family
            }
        }
        if ($paasProperties.ContainsKey('functionApp')) {
            $placement = Get-CuiObjectBinding $Parameters.privateEndpointSubnetResourceIds 'sharedResources'
            foreach ($family in @('storage', 'functionApp')) {
                $endpoint = $result["${family}PrivateEndpoint"]
                $result["${family}PrivateEndpointSubnetResourceId"] = "[if($($endpoint.Substring(1, $endpoint.Length - 2)), $($placement.Substring(1, $placement.Length - 2)), '')]"
            }
        }
        $dnsProperties = Get-CuiObjectProperties $Parameters.privateDnsZoneResourceIds
        foreach ($pair in @(
            @{ Key = 'backup'; Old = 'backup' }; @{ Key = 'blob'; Old = 'blob' }
            @{ Key = 'file'; Old = 'file' }; @{ Key = 'vault'; Old = 'vault' }
            @{ Key = 'queue'; Old = 'queue' }; @{ Key = 'avdFeed'; Old = 'avd' }
            @{ Key = 'avdGlobalFeed'; Old = 'globalFeed' }
            @{ Key = 'table'; Old = 'table' }; @{ Key = 'websites'; Old = 'websites' }
        )) {
            if ($dnsProperties.ContainsKey($pair.Key)) {
                $result["$($pair.Old)PrivateDnsZoneResourceId"] = Get-CuiObjectBinding $Parameters.privateDnsZoneResourceIds $pair.Key
            }
        }
        return $result
    }

    function New-SubnetFixture([string] $Vnet, [string] $Group, [string] $Name, [string[]] $Endpoints) {
        return @{
            name = $Name
            id = "/subscriptions/test/resourceGroups/$Group/providers/Microsoft.Network/virtualNetworks/$Vnet/subnets/$Name"
            properties = @{ serviceEndpoints = @($Endpoints | ForEach-Object { @{ service = $_ } }) }
        }
    }

    function New-FormFixture($Step) {
        $same1 = New-SubnetFixture 'east-one' 'rg-one' 'all-services' @('Microsoft.Storage', 'Microsoft.KeyVault', 'Microsoft.Web')
        $same2 = New-SubnetFixture 'east-two' 'rg-two' 'regional-storage' @('Microsoft.Storage')
        $other = New-SubnetFixture 'west-one' 'rg-three' 'wrong-region' @('Microsoft.Storage')
        $global = New-SubnetFixture 'west-one' 'rg-three' 'global-storage' @('Microsoft.Storage.Global')
        $none = New-SubnetFixture 'east-one' 'rg-one' 'unconfigured' @()
        $none.properties.Remove('serviceEndpoints')
        $subnets = @($same1, $same2, $other, $global, $none)
        $vnets = @(
            @{ name = 'east-one'; id = ($same1.id -replace '/subnets/.*$', ''); location = 'eastus'; properties = @{ subnets = @($same1, $none) } }
            @{ name = 'east-two'; id = ($same2.id -replace '/subnets/.*$', ''); location = 'eastus'; properties = @{ subnets = @($same2) } }
            @{ name = 'west-one'; id = ($other.id -replace '/subnets/.*$', ''); location = 'westus'; properties = @{ subnets = @($other, $global) } }
        )
        $state = @{}
        $subscription = @{ id = '/subscriptions/test'; subscriptionId = 'test' }
        foreach ($reference in @(
            "steps('hosts').scope.subscription", "steps('basics').subscription",
            "steps('basics').scope.subscription", "steps('scope').resourceScope.subscription"
        )) { Set-CuiValue $state $reference $subscription }
        foreach ($reference in @(
            "steps('hosts').scope.location.name", "steps('hosts').location.name",
            "steps('basics').location.name", "steps('basics').scope.location.name",
            "steps('scope').resourceScope.location.name"
        )) { Set-CuiValue $state $reference 'eastus' }
        foreach ($reference in @(
            "steps('zeroTrust').permittedIPsSection.paasPublicNetworkAccess",
            "steps('operations').permittedIPsSection.paasPublicNetworkAccess",
            "steps('zeroTrust').privateNetworking.paasPublicNetworkAccess",
            "steps('zeroTrust').publicNetworking.paasPublicNetworkAccess",
            "steps('infrastructure').paasPublicNetworkAccess",
            "steps('functionApp').serviceEndpointAccess.paasPublicNetworkAccess",
            "steps('options').serviceEndpointAccess.paasPublicNetworkAccess",
            "steps('storageAccounts').paasConnectivity.paasPublicNetworkAccess"
        )) { Set-CuiValue $state $reference 'EnabledWithRestrictions' }
        Set-CuiValue $state "steps('controlPlane').hostPool.type" 'Pooled'
        Set-CuiValue $state "steps('zeroTrust').paasConnectivity.scenario" 'Custom'
        Set-CuiValue $state "steps('zeroTrust').storageServiceEndpointAccess.scenario" 'Custom'
        Set-CuiValue $state "steps('operations').permittedIPsSection.scenario" 'Custom'
        Set-CuiValue $state "steps('storageAccounts').paasConnectivity.scenario" 'Custom'
        Set-CuiValue $state "steps('infrastructure').paasConnectivity.scenario" 'Custom'
        Set-CuiValue $state "steps('zeroTrust').backupNetworking.backupPrivateEndpoint" $false
        Set-CuiValue $state "steps('zeroTrust').diskNetworking.diskPrivateEndpoint" $false
        Set-CuiValue $state "steps('zeroTrust').backupNetworking.backupPublicNetworkAccess" 'Disabled'
        Set-CuiValue $state "steps('userProfiles').profileSolution" 'FSLogix'
        Set-CuiValue $state "steps('userProfiles').deployStorage" $true
        Set-CuiValue $state "steps('userProfiles').storageService" 'AzureFiles'
        Set-CuiValue $state "steps('profiles').profileSolution" 'FSLogix'
        Set-CuiValue $state "steps('profiles').deployStorage" $true
        Set-CuiValue $state "steps('profiles').storage.service" 'AzureFiles'
        Set-CuiValue $state "steps('storage').storageService" 'AzureFilesPremium'
        Set-CuiValue $state "steps('hosts').identity.source" 'manual'
        Set-CuiValue $state "steps('hosts').identity.deploySecretsKeyVault" $true
        Set-CuiValue $state "steps('hosts').credentials.source" 'create'
        Set-CuiValue $state "steps('hosts').credentials.keyVault.id" '/subscriptions/test/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/credentials'
        Set-CuiValue $state "steps('hosts').diskEncryption.confidentialVMOSDiskEncryption" $false
        Set-CuiValue $state "steps('operationsAndMonitoring').backup.recoveryServices" $false
        Set-CuiValue $state "steps('operationsAndMonitoring').backup.useExistingRecoveryServicesVault" $false
        Set-CuiValue $state "steps('zeroTrust').keyManagement.useExistingEncryptionKv" $false
        Set-CuiValue $state "steps('zeroTrust').keyManagement.existingEncryptionKeyVault.id" '/subscriptions/test/resourceGroups/shared/providers/Microsoft.KeyVault/vaults/encryption'
        foreach ($name in @('Disks', 'Storage', 'RecoveryServicesVault')) {
            Set-CuiValue $state "steps('zeroTrust').keyManagement.keyManagement$name" @('PlatformManaged')
        }
        Set-CuiValue $state "steps('basics').resources.deploySecretsKeyVault" $true
        Set-CuiValue $state "steps('basics').resources.deployEncryptionKeyVault" $true
        Set-CuiValue $state "steps('options').deployFSLogixStorage" $true
        Set-CuiValue $state "steps('storageAccounts').deployArtifactsStorageAccount" $true
        Set-CuiValue $state "steps('storageAccounts').deployBuildLogsStorageAccount" $true
        Set-CuiValue $state "steps('basics').deploymentPattern" 'Custom'
        foreach ($service in @('storage', 'keyVault', 'functionApp')) {
            Set-CuiValue $state "steps('$Step').${service}PublicNetworking.${service}PublicNetworkAccess" 'EnabledWithRestrictions'
            Set-CuiValue $state "steps('$Step').${service}PrivateNetworking.${service}PrivateEndpoint" $true
            Set-CuiValue $state "steps('$Step').${service}Networking.${service}PublicNetworkAccess" 'EnabledWithRestrictions'
            Set-CuiValue $state "steps('$Step').${service}Networking.${service}PrivateEndpoint" $true
            if ($Step -in @('infrastructure', 'zeroTrust')) {
                Set-CuiValue $state "steps('$Step').${service}ServiceEndpointAccess.${service}PublicNetworkAccess" 'EnabledWithRestrictions'
                Set-CuiValue $state "steps('$Step').${service}ServiceEndpointAccess.${service}PrivateEndpoint" $true
            }
        }
        $state.zeroTrust.avdPrivateLink = @{
            enablePrivateLink = $false
            avdPrivateLinkConfig = 'HostPool'
        }
        Set-CuiValue $state "steps('$Step').serviceEndpointVirtualNetworksApi" @{
            transformed = @{ loaded = $true; vnets = $vnets; subnets = $subnets; vnetRegions = ($vnets | ForEach-Object { "$($_.id)=$($_.location)" }) -join '|'; nextLink = $null }
        }
        return $state
    }
}

Describe 'Portal-compatible object construction' {
    It 'does not use object-literal lambda bodies in <Folder>' -TestCases $portalFormCases {
        param($FormPath, $Folder)
        Get-Content -LiteralPath $FormPath -Raw | Should -Not -Match '=>\s*\{'
    }

    It 'rejects the object-literal lambda reported by the live sandbox' {
        { Invoke-CuiExpression "[first(map(parse('[0]'), (_) => {`"privateEndpoint`": true}))]" @{} } |
            Should -Throw '*Object-literal lambda bodies are not supported by the Portal parser*'
    }
}

Describe 'Session Host Replacer grouped networking outputs' {
    BeforeAll {
        $replacerForm = Get-Content (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\uiFormDefinition.json') -Raw |
            ConvertFrom-Json -AsHashtable
        $outputs = $replacerForm.view.outputs.parameters
        $infrastructure = $replacerForm.view.properties.steps | Where-Object name -eq infrastructure
        $dnsSection = $infrastructure.elements | Where-Object name -eq privateEndpointSubnets
    }

    It 'uses one VNet, one DNS block, and Boolean checkboxes without prerequisite fields' {
        $controls = @($infrastructure.elements) + @($infrastructure.elements.elements)
        @($controls | Where-Object name -eq virtualNetwork).Count | Should -Be 1
        $controls.name | Should -Not -Contain 'privateEndpointVirtualNetwork'
        $controls.name | Should -Not -Contain 'privateEndpointSubnetsApi'
        @($controls | Where-Object { $_.name -match 'Prerequisite$' }).Count | Should -Be 0
        @($controls | Where-Object name -eq enablePrivateDNSIntegration).Count | Should -Be 1
        @($dnsSection.elements | Where-Object type -eq 'Microsoft.Common.SubscriptionSelector').Count | Should -Be 1
        foreach ($name in @('enableVnetIntegration', 'storagePrivateEndpoint', 'functionAppPrivateEndpoint', 'enablePrivateDNSIntegration')) {
            $control = $controls | Where-Object name -eq $name
            $control.type | Should -BeExactly 'Microsoft.Common.CheckBox'
            $control.defaultValue | Should -BeTrue
            $control.constraints.required | Should -Not -BeTrue
        }
        $names = @($infrastructure.elements.name)
        [array]::IndexOf($names, 'paasConnectivity') | Should -BeLessThan ([array]::IndexOf($names, 'virtualNetwork'))
        @($controls | Where-Object { $_.name -match 'PrivateDnsZone$' }).Count | Should -Be 3
    }

    It 'shows the external DNS warning only after integration is explicitly unchecked' {
        $fixture = New-FormFixture 'infrastructure'
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Private'
        $warning = $dnsSection.elements | Where-Object name -eq externalDnsInfo
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        foreach ($enabled in @($true, $false)) {
            Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.enablePrivateDNSIntegration" $enabled
            Invoke-CuiExpression $warning.visible $fixture | Should -Be (-not $enabled)
        }
    }

    It 'groups each service allowlist below its owning Custom controls without duplicate section headings' {
        $names = @($infrastructure.elements.name)
        foreach ($family in @('storage', 'functionApp')) {
            $names | Should -Not -Contain "${family}PublicNetworking"
            $names | Should -Not -Contain "${family}PrivateNetworking"
            $section = $infrastructure.elements | Where-Object name -eq "${family}ServiceEndpointAccess"
            $controlNames = @($section.elements.name)
            [array]::IndexOf($controlNames, "${family}PermittedIPs") |
                Should -BeGreaterThan ([array]::IndexOf($controlNames, "${family}PublicNetworkAccess"))
            foreach ($mode in @('Disabled', 'Enabled', 'EnabledWithRestrictions')) {
                $fixture = New-FormFixture 'infrastructure'
                Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Custom'
                Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PublicNetworkAccess" $mode
                $expected = $mode -eq 'EnabledWithRestrictions'
                Invoke-CuiExpression $section.visible $fixture | Should -BeTrue
                foreach ($name in @("${family}PermittedIPs", "${family}ServiceEndpointSubnets")) {
                    $control = $section.elements | Where-Object name -eq $name
                    Invoke-CuiExpression $control.visible $fixture | Should -Be $(if ($family -eq 'functionApp') { $false } else { $expected })
                }
            }
        }
    }

    It 'flags missing explicit outbound authorization only for the restricted public Storage path' {
        $section = $infrastructure.elements | Where-Object name -eq storageServiceEndpointAccess
        $warning = $section.elements | Where-Object name -eq outboundSubnetWarning
        $warning.options.style | Should -BeExactly 'Error'
        $fixture = New-FormFixture 'infrastructure'
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Restricted'
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $true
        Set-CuiValue $fixture "steps('infrastructure').functionAppOutboundSubnet" '/OUTBOUND'
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storageServiceEndpointSubnets" @('/other')
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storageServiceEndpointSubnets" @('/other', '/outbound')
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storageServiceEndpointSubnets" @()
        Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $false
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $true
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Custom'
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storagePrivateEndpoint" $true
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storagePrivateEndpoint" $false
        Invoke-CuiExpression $warning.visible $fixture | Should -BeTrue
    }

    It 'requires outbound selection for private runtime storage independently of the optional switch' {
        $fixture = New-FormFixture 'infrastructure'
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" 'Private'
        Set-CuiValue $fixture "steps('infrastructure').enableVnetIntegration" $false
        Set-CuiValue $fixture "steps('infrastructure').functionAppOutboundSubnet" '/delegated-subnet'
        $control = $infrastructure.elements | Where-Object name -eq functionAppOutboundSubnet
        Invoke-CuiExpression $control.visible $fixture | Should -BeTrue
        Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId $fixture | Should -BeExactly '/delegated-subnet'
    }

    It 'shares one subnet inventory and accepts any matching outbound delegation' {
        $fixture = New-FormFixture 'infrastructure'
        Set-CuiValue $fixture "steps('infrastructure').subnetsApi.value" @(
            @{ name = 'outbound'; id = '/outbound'; properties = @{ delegations = @(
                @{ properties = @{ serviceName = 'Other.Service' } }
                @{ properties = @{ serviceName = 'Microsoft.Web/serverFarms' } }
            ) } }
            @{ name = 'private'; id = '/private'; properties = @{} }
        )
        Set-CuiValue $fixture "steps('infrastructure').functionAppOutboundSubnet" '/outbound'
        $outbound = $infrastructure.elements | Where-Object name -eq functionAppOutboundSubnet
        $placement = $infrastructure.elements | Where-Object name -eq privateEndpointSubnets
        $private = $placement.elements | Where-Object name -eq privateEndpointSubnet
        (Invoke-CuiExpression $outbound.constraints.allowedValues $fixture -PortalLambdaScope).value | Should -BeExactly '/outbound'
        (Invoke-CuiExpression $private.constraints.allowedValues $fixture -PortalLambdaScope).value.id | Should -BeExactly '/private'
        Set-CuiValue $fixture "steps('infrastructure').subnetsApi.value" $null
        (Invoke-CuiExpression $outbound.constraints.allowedValues $fixture -PortalLambdaScope).Count | Should -Be 0
        (Invoke-CuiExpression $private.constraints.allowedValues $fixture -PortalLambdaScope).Count | Should -Be 0
    }

    It 'preserves complete typed objects for <Scenario>' -TestCases @(
        @{ Scenario = 'Private'; Mode = 'Disabled'; StoragePrivate = $true; AppPrivate = $true }
        @{ Scenario = 'Restricted'; Mode = 'EnabledWithRestrictions'; StoragePrivate = $false; AppPrivate = $false }
        @{ Scenario = 'Public'; Mode = 'Enabled'; StoragePrivate = $false; AppPrivate = $false }
        @{ Scenario = 'Custom'; Mode = 'EnabledWithRestrictions'; StoragePrivate = $false; AppPrivate = $true }
    ) {
        param($Scenario, $Mode, $StoragePrivate, $AppPrivate)
        $fixture = New-FormFixture 'infrastructure'
        Set-CuiValue $fixture "steps('infrastructure').paasConnectivity.scenario" $Scenario
        Set-CuiValue $fixture "steps('infrastructure').storageServiceEndpointAccess.storagePrivateEndpoint" $false
        Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPrivateEndpoint" $true
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.privateEndpointSubnet.id" '/selected-subnet'
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.enablePrivateDNSIntegration" $true
        foreach ($family in @('storage', 'functionApp')) {
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}PermittedIPs" @(
                @{ ipAddress = '203.0.113.1' }, @{ ipAddress = '' }
            )
            Set-CuiValue $fixture "steps('infrastructure').${family}ServiceEndpointAccess.${family}ServiceEndpointSubnets" @('/allowed-subnet', '')
        }
        $zone = '/zone\with"quotes'
        Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPrivateEndpointPermittedIPs" @(@{ ipAddress = '203.0.113.1' })
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.blobPrivateDnsZone" $zone
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.tablePrivateDnsZone" '/table-zone'
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.websitesPrivateDnsZone" '/websites-zone'

        $network = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture -PortalLambdaScope
        @($network.Keys | Sort-Object) | Should -Be @('functionApp', 'privateEndpoint', 'publicNetworkAccess', 'storage')
        $network.privateEndpoint | Should -Be ($Scenario -in @('Private', 'Custom'))
        foreach ($family in @('storage', 'functionApp')) {
            @($network[$family].Keys | Sort-Object) | Should -Be @('permittedIPs', 'privateEndpoint', 'publicNetworkAccess', 'serviceEndpointSubnetResourceIds')
            $network[$family].publicNetworkAccess | Should -BeExactly $Mode
            $network[$family].privateEndpoint | Should -BeOfType ([bool])
            if ($Mode -eq 'EnabledWithRestrictions') {
                $network[$family].permittedIPs | Should -Be @('203.0.113.1')
                if ($family -eq 'functionApp' -and $AppPrivate) {
                    $network[$family].serviceEndpointSubnetResourceIds.Count | Should -Be 0
                } else {
                    $network[$family].serviceEndpointSubnetResourceIds | Should -Be @('/allowed-subnet')
                }
            } else {
                $network[$family].permittedIPs.Count | Should -Be 0
                $network[$family].serviceEndpointSubnetResourceIds.Count | Should -Be 0
            }
        }
        $network.storage.privateEndpoint | Should -Be $StoragePrivate
        $network.functionApp.privateEndpoint | Should -Be $AppPrivate
        $subnets = Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture -PortalLambdaScope
        $subnets.sharedResources | Should -BeExactly $(if ($StoragePrivate -or $AppPrivate) { '/selected-subnet' } else { '' })
        $dns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture -PortalLambdaScope
        $dns.blob | Should -BeExactly $(if ($StoragePrivate) { $zone } else { '' })
        $dns.table | Should -BeExactly $(if ($StoragePrivate) { '/table-zone' } else { '' })
        $dns.websites | Should -BeExactly $(if ($AppPrivate) { '/websites-zone' } else { '' })
    }

    It 'emits booleans, arrays, and empty IDs before optional controls initialize in <Scenario>' -TestCases @(
        @{ Scenario = 'Private'; ExpectedPrivate = $true }
        @{ Scenario = 'Custom'; ExpectedPrivate = $false }
    ) {
        param($Scenario, $ExpectedPrivate)
        $fixture = @{ infrastructure = @{ paasConnectivity = @{ scenario = $Scenario } } }
        $network = Invoke-CuiExpression $outputs.functionAppNetworkingConfig $fixture -PortalLambdaScope
        foreach ($family in @('storage', 'functionApp')) {
            $network[$family].publicNetworkAccess | Should -BeExactly 'Disabled'
            $network[$family].privateEndpoint | Should -Be $ExpectedPrivate
            $network[$family].permittedIPs.Count | Should -Be 0
            $network[$family].serviceEndpointSubnetResourceIds.Count | Should -Be 0
        }
        $subnets = Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture -PortalLambdaScope
        $subnets.sharedResources | Should -BeExactly ''
        $dns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture -PortalLambdaScope
        foreach ($name in @('blob', 'table', 'websites')) { $dns[$name] | Should -BeExactly '' }
    }
}

Describe 'PaaS connectivity scenario presentation: <Folder>' -ForEach $paasScenarioCases {
    BeforeAll {
        $form = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw | ConvertFrom-Json
        $stepControl = $form.view.properties.steps | Where-Object name -eq $Step
        $scenarioSection = if ($Folder -eq 'add-ons\fslogixStorage') { 'storageServiceEndpointAccess' } else { 'paasConnectivity' }
        $section = $stepControl.elements | Where-Object name -eq $scenarioSection
        $scenario = $section.elements | Where-Object name -eq 'scenario'
    }

    It 'provides multiline descriptions without changing scenario choices or the default' {
        $scenario.multiLine | Should -BeTrue
        $scenario.defaultValue | Should -Be 'Private connectivity'
        $scenario.constraints.required | Should -BeTrue
        $expectedValues = 'Private,Restricted,Public,Custom'
        $expectedLabels = if ($Folder -in @('hostpools', 'automatedHostPools')) {
            'Private connectivity,Restricted public connectivity,Unrestricted public connectivity,Custom configuration (advanced)'
        } else {
            'Private connectivity,Public endpoint - restricted access,Public endpoint - unrestricted access,Advanced configuration'
        }
        ($scenario.constraints.allowedValues.value -join ',') | Should -Be $expectedValues
        ($scenario.constraints.allowedValues.label -join ',') | Should -Be $expectedLabels
        foreach ($option in $scenario.constraints.allowedValues) {
            $option.description | Should -Not -BeNullOrEmpty
            $option.description | Should -Not -Match '^\['
        }
    }
}

Describe 'Focused infrastructure form copy' -ForEach @(
    @{ Folder = 'imageManagement'; Maximum = 6500 }
    @{ Folder = 'add-ons\fslogixStorage'; Maximum = 8500 }
) {
    BeforeAll {
        $focusedForm = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw |
            ConvertFrom-Json -AsHashtable
        function Get-ExplanatoryLength($Elements) {
            $length = 0
            foreach ($element in $Elements) {
                if ($element.type -in @('Microsoft.Common.TextBlock', 'Microsoft.Common.InfoBox')) {
                    $length += ([string]$element.options.text).Length
                }
                if ($element.elements) { $length += Get-ExplanatoryLength $element.elements }
            }
            return $length
        }
    }

    It 'keeps explanations concise while preserving the existing step structure' {
        Get-ExplanatoryLength $focusedForm.view.properties.steps.elements | Should -BeLessOrEqual $Maximum
        foreach ($step in $focusedForm.view.properties.steps) {
            $step.ContainsKey('visible') | Should -BeFalse
        }
    }
}

Describe 'Private DNS zone dropdown presentation and defaults' {
    It 'offers searchable matching zones and label-based defaults in <Folder>: <Reference>' -TestCases $dnsPresentationCases {
        param($Folder, $Reference, $Control, $Namespace, $ApiReference)
        $Control.filter | Should -BeTrue
        $Namespace | Should -Not -BeNullOrEmpty
        $ApiReference | Should -Not -BeNullOrEmpty
        $fixture = New-FormFixture 'zeroTrust'
        foreach ($response in @(@{}, @{ value = @() }, @{ value = @(@{ name = 'unrelated.example'; id = '/dns/unrelated' }) })) {
            Set-CuiValue $fixture $ApiReference $response
            $options = Invoke-CuiExpression $Control.constraints.allowedValues $fixture -PortalLambdaScope
            $options.Count | Should -Be 1
            $options[0].value | Should -Be ''
            (Invoke-CuiExpression $Control.defaultValue $fixture -PortalLambdaScope) | Should -Be $options[0].label
        }
        $zoneName = if ($Namespace -eq '.backup.') { 'privatelink.eastus.backup.example' } else { "${Namespace}example" }
        $firstId = "/subscriptions/test/resourceGroups/dns-one/providers/Microsoft.Network/privateDnsZones/$zoneName"
        $secondName = if ($Namespace -eq '.backup.') { 'privatelink.westus.backup.example' } else { "${Namespace}other.example" }
        $secondId = "/subscriptions/test/resourceGroups/dns-two/providers/Microsoft.Network/privateDnsZones/$secondName"
        Set-CuiValue $fixture $ApiReference @{
            value = @(
                @{ name = 'unrelated.example'; id = '/dns/unrelated' }
                @{ name = $zoneName; id = $firstId }
                @{ name = $secondName; id = $secondId }
            )
        }
        $options = Invoke-CuiExpression $Control.constraints.allowedValues $fixture -PortalLambdaScope
        $options.Count | Should -Be 2
        $options[0].label | Should -Be $zoneName
        $default = Invoke-CuiExpression $Control.defaultValue $fixture -PortalLambdaScope
        $default | Should -Be $zoneName
        $default | Should -Not -Be $firstId
        $firstValue = if ($options[0].value -is [string]) { $options[0].value } else { $options[0].value.id }
        $secondValue = if ($options[1].value -is [string]) { $options[1].value } else { $options[1].value.id }
        $firstValue | Should -Be $firstId
        $secondValue | Should -Be $secondId
    }
}

Describe 'Service endpoint Portal contract: <Folder>' -ForEach $formCases {
    BeforeAll {
        $hostPoolForm = $Folder -in @('hostpools', 'automatedHostPools')
        $privateSectionSuffix = if ($Folder -in @('add-ons\sessionHostReplacer', 'add-ons\fslogixStorage')) { 'ServiceEndpointAccess' } elseif ($hostPoolForm) { 'Networking' } else { 'PrivateNetworking' }
        $publicSectionSuffix = if ($Folder -in @('add-ons\sessionHostReplacer', 'add-ons\fslogixStorage')) { 'ServiceEndpointAccess' } elseif ($hostPoolForm) { 'Networking' } else { 'PublicNetworking' }
        $sourcesSectionSuffix = if ($hostPoolForm) { 'Networking' } else { 'ServiceEndpointAccess' }
        $formPath = Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json"
        $form = Get-Content -LiteralPath $formPath -Raw | ConvertFrom-Json -AsHashtable
        $submittedParameters = $form.view.outputs.parameters
        if ($Folder -in @('hostpools', 'automatedHostPools', 'imageManagement', 'sharedServices', 'add-ons\sessionHostReplacer')) {
            # Project actual submitted expressions to family names for shared regressions.
            $form.view.outputs.parameters = Get-GroupedNetworkingBindings $submittedParameters
        }
        $formStep = $form.view.properties.steps | Where-Object name -eq $Step
        $api = $formStep.elements | Where-Object name -eq serviceEndpointVirtualNetworksApi
        $sections = @{}
        foreach ($section in $formStep.elements) { $sections[$section.name] = $section }
        $entryNames = @{
            hostpools = 'hostpool.bicep'
            automatedHostPools = 'automatedHostPool.bicep'
            sharedServices = 'sharedServices.bicep'
            hostpoolPoc = 'hostpoolPoc.bicep'
            imageManagement = 'imageManagement.bicep'
        }
        $entryName = if ($entryNames.ContainsKey($Folder)) { $entryNames[$Folder] } else { 'main.bicep' }
        $entrySource = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Folder\$entryName") -Raw
        $entryParameters = @([regex]::Matches($entrySource, '(?m)^param\s+([A-Za-z_][A-Za-z0-9_]*)') |
            ForEach-Object { $_.Groups[1].Value })
    }

    BeforeEach {
        $fixture = New-FormFixture $Step
        if ($Folder -eq 'add-ons\sessionHostReplacer') { Set-CuiValue $fixture "steps('infrastructure').functionAppServiceEndpointAccess.functionAppPrivateEndpoint" $false }
    }

    It 'maps only applicable service-family contracts and has no shared-policy outputs' {
        $submittedParameters.ContainsKey('paasPublicNetworkAccess') | Should -Be ($Folder -eq 'imageManagement')
        $submittedParameters.ContainsKey('permittedIPs') | Should -BeFalse
        foreach ($service in @('storage', 'keyVault', 'functionApp')) {
            foreach ($suffix in @('PublicNetworkAccess', 'PermittedIPs', 'ServiceEndpointSubnetResourceIds')) {
                $expected = $Folder -notin @('hostpools', 'automatedHostPools', 'imageManagement', 'sharedServices', 'add-ons\sessionHostReplacer') -and $service -in $Services
                if ($Folder -eq 'imageManagement') { $expected = $service -eq 'storage' -and $suffix -ne 'PublicNetworkAccess' }
                $submittedParameters.ContainsKey("$service$suffix") | Should -Be $expected
            }
        }
        if ($Folder -in @('hostpools', 'automatedHostPools', 'imageManagement', 'sharedServices', 'add-ons\sessionHostReplacer')) {
            $networkingName = if ($Folder -eq 'add-ons\sessionHostReplacer') { 'functionAppNetworkingConfig' } else { 'paasNetworking' }
            foreach ($name in @($networkingName, 'privateEndpointSubnetResourceIds', 'privateDnsZoneResourceIds')) {
                $submittedParameters.ContainsKey($name) | Should -Be ($Folder -ne 'imageManagement')
            }
        }
        if ($Folder -eq 'imageManagement') {
            foreach ($name in @('storageNetworkAccess', 'privateEndpointSubnetResourceId', 'azureBlobPrivateDnsZoneResourceId')) {
                $submittedParameters.ContainsKey($name) | Should -BeTrue
            }
            $submittedParameters.ContainsKey('storagePrivateEndpoint') | Should -BeFalse
        }
        foreach ($section in ($form.view.properties.steps.elements | Where-Object type -eq 'Microsoft.Common.Section')) {
            $section.elements.type | Should -Not -Contain 'Microsoft.Common.Section'
        }
    }

    It 'references existing controls in the new sections and does not retain removed topology bindings' {
        $raw = Get-Content -LiteralPath $formPath -Raw
        $raw | Should -Not -Match "steps\('zeroTrust'\)\.(privateNetworking|publicNetworking)\.|networkSettings\.networkAccess\b"
        $bindings = @($api | ConvertTo-Json -Depth 40)
        if ($Folder -eq 'sharedServices') {
            $bindings += ($form.view.properties.steps | Where-Object name -eq 'privateNetworking') | ConvertTo-Json -Depth 40
            $bindings += $form.view.outputs.parameters.sharedResourcesPrivateEndpointSubnetResourceId
        }
        foreach ($service in $Services) {
            foreach ($name in @("${service}${privateSectionSuffix}", "${service}${publicSectionSuffix}", "${service}${sourcesSectionSuffix}")) {
                if ($sections.ContainsKey($name)) { $bindings += $sections[$name] | ConvertTo-Json -Depth 40 }
            }
            foreach ($parameter in $form.view.outputs.parameters.Keys | Where-Object { $_.StartsWith($service) }) {
                $bindings += $form.view.outputs.parameters[$parameter]
            }
        }
        foreach ($reference in [regex]::Matches(($bindings -join "`n"), "steps\('([^']+)'\)((?:\.[A-Za-z_][A-Za-z0-9_]*)+)")) {
            $owner = @($form.view.properties.steps | Where-Object name -eq $reference.Groups[1].Value)
            foreach ($part in $reference.Groups[2].Value.TrimStart('.').Split('.')) {
                $owner.Count | Should -Be 1 -Because "the step in $($reference.Value) must exist"
                $control = @($owner[0].elements | Where-Object name -eq $part)
                $control.Count | Should -Be 1 -Because "the control in $($reference.Value) must exist"
                if ($control[0].type -ne 'Microsoft.Common.Section') { break }
                $owner = $control
            }
        }
    }

    It 'maps every output to an entry parameter and removes redundant coupled-topology parameters' {
        foreach ($name in $submittedParameters.Keys) {
            $entryParameters | Should -Contain $name -Because "the form output must match the current $Folder entry contract"
        }
        foreach ($removed in @('storageNetworkAccess', 'endpointType', 'fslogixPrivateEndpoint', 'fslogixPrivateEndpointSubnetResourceId')) {
            $form.view.outputs.parameters.ContainsKey($removed) | Should -Be ($Folder -eq 'imageManagement' -and $removed -eq 'storageNetworkAccess')
        }
        if ($Folder -in @('add-ons\imageValidation', 'add-ons\fslogixProfileManagement')) {
            $form.view.outputs.parameters.ContainsKey('subnetResourceId') | Should -BeFalse
        }
        if ($Folder -eq 'add-ons\imageValidation') {
            $form.view.outputs.parameters.virtualMachineSubnetResourceId | Should -Be "[steps('virtualMachine').network.subnet]"
        }
    }

    It 'selects independent family subnets without coupling Standard AVD-only deployments' {
    if (-not $hostPoolForm) { return }
    foreach ($family in @('storage', 'keyVault')) {
        Set-CuiValue $fixture "steps('zeroTrust').${family}Networking.subnet.id" "/private/$family"
        Set-CuiValue $fixture "steps('zeroTrust').${family}Networking.${family}PrivateEndpoint" $true
    }
    Set-CuiValue $fixture "steps('zeroTrust').avdPrivateLink.enablePrivateLink" $true
    Set-CuiValue $fixture "steps('zeroTrust').avdPrivateLink.avdPrivateLinkConfig" 'All'
    Set-CuiValue $fixture "steps('zeroTrust').avdPrivateLink.privateRoutes" 'All'
    foreach ($family in @('storage', 'keyVault')) {
        (Invoke-CuiExpression $submittedParameters.privateEndpointSubnetResourceIds $fixture)[$family] | Should -Be "/private/$family"
        Set-CuiValue $fixture "steps('zeroTrust').${family}Networking.${family}PrivateEndpoint" $false
        (Invoke-CuiExpression $submittedParameters.privateEndpointSubnetResourceIds $fixture)[$family] | Should -Be ''
    }
}

    It 'uses Backup-specific subnets without changing adopted vaults' {
    if (-not $hostPoolForm) { return }
    Set-CuiValue $fixture "steps('operationsAndMonitoring').backup.recoveryServices" $true
    Set-CuiValue $fixture "steps('profiles').storage.registerBackup" $true
    Set-CuiValue $fixture "steps('zeroTrust').backupNetworking.backupPrivateEndpoint" $true
    Set-CuiValue $fixture "steps('zeroTrust').backupNetworking.subnet.id" '/private/backup'
    (Invoke-CuiExpression $submittedParameters.privateEndpointSubnetResourceIds $fixture).backup | Should -Be '/private/backup'
    Set-CuiValue $fixture "steps('operationsAndMonitoring').backup.useExistingRecoveryServicesVault" $true
    Set-CuiValue $fixture "steps('profiles').storage.useExistingRecoveryServicesVault" $true
    (Invoke-CuiExpression $submittedParameters.privateEndpointSubnetResourceIds $fixture).backup | Should -Be ''
}

    It 'keeps family private endpoints independent from public modes and other endpoint families' {
        foreach ($service in $Services) {
            $publicMode = $sections["${service}${publicSectionSuffix}"].elements | Where-Object name -eq "${service}PublicNetworkAccess"
            $publicMode.defaultValue | Should -Be $(if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer')) { 'Enabled with restrictions' } else { 'Disabled' })
            ($publicMode.constraints.allowedValues.value -join ',') | Should -Be 'Disabled,EnabledWithRestrictions,Enabled'
            if ($Folder -eq 'hostpoolPoc') {
                $form.view.outputs.parameters.ContainsKey("${service}PrivateEndpoint") | Should -BeFalse
                $form.view.outputs.parameters.ContainsKey("${service}PrivateEndpointSubnetResourceId") | Should -BeFalse
                continue
            }
            $choiceSection = if ($Folder -in @('hostpools', 'automatedHostPools')) { $sections["${service}Networking"] } else { $sections["${service}${privateSectionSuffix}"] }
            $privateToggle = $choiceSection.elements | Where-Object name -eq "${service}PrivateEndpoint"
            if ($Folder -eq 'add-ons\sessionHostReplacer') {
                $privateToggle.type | Should -BeExactly 'Microsoft.Common.CheckBox'
                $privateToggle.defaultValue | Should -BeTrue
            } else {
                $privateToggle.constraints.allowedValues.value | Should -Contain $true
                $privateToggle.constraints.allowedValues.value | Should -Contain $false
            }
            $privatePrefix = if ($Folder -in @('hostpools', 'automatedHostPools')) { "steps('$Step').${service}Networking" } else { "steps('$Step').${service}${privateSectionSuffix}" }
            Set-CuiValue $fixture "$privatePrefix.privateEndpointSubnet.id" "/private/$service/subnet"
            Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.privateEndpointSubnet.id" "/private/$service/subnet"
            foreach ($enabled in @($true, $false)) {
                Set-CuiValue $fixture "$privatePrefix.${service}PrivateEndpoint" $enabled
                foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                    Set-CuiValue $fixture "steps('$Step').${service}${publicSectionSuffix}.${service}PublicNetworkAccess" $mode
                    (Invoke-CuiExpression $form.view.outputs.parameters["${service}PrivateEndpoint"] $fixture) | Should -Be $enabled
                    if ($Folder -eq 'sharedServices') {
                        $form.view.outputs.parameters.ContainsKey("${service}PrivateEndpointSubnetResourceId") | Should -BeFalse
                    } elseif ($hostPoolForm) {
                        Set-CuiValue $fixture "$privatePrefix.subnet.id" "/private/$service/subnet"
                        (Invoke-CuiExpression $form.view.outputs.parameters["${service}PrivateEndpointSubnetResourceId"] $fixture) |
                            Should -Be $(if ($enabled) { "/private/$service/subnet" } else { '' })
                    } else {
                        (Invoke-CuiExpression $form.view.outputs.parameters["${service}PrivateEndpointSubnetResourceId"] $fixture) |
                            Should -Be $(if ($enabled) { "/private/$service/subnet" } else { '' })
                    }
                    (Invoke-CuiExpression $form.view.outputs.parameters["${service}PublicNetworkAccess"] $fixture) | Should -Be $mode
                }
            }
        }
    }

    It 'waits for family DNS inventory and populates choices after cold API completion' -Tag 'FamilyDnsCold' {
        foreach ($service in $Services) {
            if ($Folder -eq 'hostpoolPoc') { continue }
            $privateSection = $sections["${service}${privateSectionSuffix}"]
            $prefix = "steps('$Step').${service}${privateSectionSuffix}"
            if ($Folder -in @('hostpools', 'automatedHostPools')) {
                $dnsApi = $privateSection.elements | Where-Object name -eq privateDNSZonesApi
                $dnsPrefix = $prefix
            } else {
                $dnsApi = $privateSection.elements | Where-Object name -eq privateDnsZonesApi
                $dnsPrefix = $prefix
            }
            if ($Folder -eq 'add-ons\sessionHostReplacer') {
                $privateSection = $sections.privateEndpointSubnets
                $dnsApi = $privateSection.elements | Where-Object name -eq privateDnsZonesApi
                $dnsPrefix = "steps('$Step').privateEndpointSubnets"
            }
            Set-CuiValue $fixture "$prefix.${service}PrivateEndpoint" $true
            Set-CuiValue $fixture "$dnsPrefix.enablePrivateDNSIntegration" $true
            $dnsControls = @($privateSection.elements | Where-Object {
                $_.type -eq 'Microsoft.Common.DropDown' -and
                $_.constraints.allowedValues -match ([regex]::Escape("$dnsPrefix.$($dnsApi.name).value"))
            })
            $dnsControls.Count | Should -BeGreaterThan 0
            Set-CuiValue $fixture "$dnsPrefix.$($dnsApi.name)" @{}
            foreach ($control in $dnsControls) {
                $coldOptions = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
                $coldOptions.Count | Should -Be 1
                $coldOptions[0].value | Should -Be ''
            }
            $zones = @('file', 'blob', 'table', 'vaultcore', 'azurewebsites') | ForEach-Object {
                @{
                    name = "privatelink.$_.example"
                    id = "/subscriptions/test/resourceGroups/dns/providers/Microsoft.Network/privateDnsZones/privatelink.$_.example"
                }
            }
            Set-CuiValue $fixture "$dnsPrefix.$($dnsApi.name)" @{ value = @($zones) }
            foreach ($control in $dnsControls) {
                $readyOptions = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
                $readyOptions.Count | Should -Be 1
                $readyOptions[0].value | Should -Not -BeNullOrEmpty
            }
        }
    }

    It 'uses a shared read-only cloud-relative inventory and explicit transformed completion' {
        $api.request.method | Should -Be 'GET'
        $api.request.path | Should -Not -Match 'https?://|ResourceGraph'
        (Invoke-CuiExpression $api.request.path $fixture) | Should -Be '/subscriptions/test/providers/Microsoft.Network/virtualNetworks?api-version=2022-11-01'
        $api.request.transforms.loaded | Should -Be '`true`'
        $api.request.transforms.vnets | Should -Be $(if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer') -or $null -eq $Folder) { 'sort_by(value, &name)' } else { 'value' })
        $api.request.transforms.subnets | Should -Be $(if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer') -or $null -eq $Folder) { 'sort_by(value, &name)[].properties.subnets[]' } else { 'value[].properties.subnets[]' })
        $api.request.transforms.nextLink | Should -Be 'nextLink'
        (Invoke-CuiExpression $api.condition $fixture) | Should -BeTrue
        foreach ($service in $Services) {
            $section = $sections["${service}${sourcesSectionSuffix}"]
            ($section | ConvertTo-Json -Depth 40) | Should -Not -Match 'serviceEndpointVirtualNetworksApi\.(value|nextLink)\b|serviceEndpointVirtualNetworksApi\.transformed\b(?!\.)'
            $control = $section.elements | Where-Object name -eq "${service}ServiceEndpointSubnets"
            $fixture[$Step].serviceEndpointVirtualNetworksApi = @{}
            (Invoke-CuiExpression $control.visible $fixture) | Should -BeTrue
            $coldOptions = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
            if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer')) {
                $coldOptions.Count | Should -Be 0
            } else { $coldOptions[0].label | Should -Be 'Loading subnet inventory' }
            $fixture[$Step].serviceEndpointVirtualNetworksApi = (New-FormFixture $Step)[$Step].serviceEndpointVirtualNetworksApi
            $fixture[$Step].serviceEndpointVirtualNetworksApi.transformed.subnets = @()
            $emptyOptions = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
            if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer')) {
                $emptyOptions.Count | Should -Be 0
            } else { $emptyOptions[0].label | Should -Be 'No eligible subnets found' }
            $fixture[$Step].serviceEndpointVirtualNetworksApi = (New-FormFixture $Step)[$Step].serviceEndpointVirtualNetworksApi
        }
    }

    It 'offers VNet-first multiline options with distinct IDs and endpoint eligibility without nested lambda capture' {
        foreach ($service in $Services) {
            $control = $sections["${service}${sourcesSectionSuffix}"].elements | Where-Object name -eq "${service}ServiceEndpointSubnets"
            $control.multiselect | Should -BeTrue
            $control.multiLine | Should -BeTrue
            $control.filter | Should -BeTrue
            $control.selectAll | Should -BeFalse
            $control.defaultValue | Should -Be "[parse('[]')]"
            $options = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
            foreach ($option in $options) {
                $option.label | Should -Be "$($option.value.Split('/')[8]) | $($option.value.Split('/')[10])"
                $expectedDescription = "Resource Group: $($option.value.Split('/')[4])"
                if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer')) { $expectedDescription += " | Region: $(if ($option.value -match '/west-one/') { 'westus' } else { 'eastus' })" }
                $option.description | Should -Be $expectedDescription
            }
            $options.Count | Should -Be $(if ($service -eq 'storage') { 3 } else { 1 })
            if ($service -eq 'storage') {
                ($options.value -join ',') | Should -Match 'east-one/.+east-two/.+west-one/'
                ($options.value -join ',') | Should -Not -Match 'wrong-region|unconfigured'
            } else {
                $control.toolTip | Should -Match $(if ($service -eq 'keyVault') { 'Microsoft.KeyVault' } else { 'Microsoft.Web' })
            }
        }
    }

    It 'retains IP and subnet allowlists while public access changes independently by service' {
        foreach ($service in $Services) {
            $section = $sections["${service}${sourcesSectionSuffix}"]
            $selector = $section.elements | Where-Object name -eq "${service}ServiceEndpointSubnets"
            $grid = $section.elements | Where-Object name -eq "${service}PermittedIPs"
            $prefix = "steps('$Step').${service}${sourcesSectionSuffix}"
            Set-CuiValue $fixture "$prefix.${service}ServiceEndpointSubnets" @('/selected/subnet', '')
            $row = @{ $grid.constraints.columns[0].id = '203.0.113.10' }
            Set-CuiValue $fixture "$prefix.${service}PermittedIPs" @($row)
            foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                Set-CuiValue $fixture "steps('$Step').${service}${publicSectionSuffix}.${service}PublicNetworkAccess" $mode
                (Invoke-CuiExpression $selector.visible $fixture) | Should -Be ($mode -eq 'EnabledWithRestrictions')
                (Invoke-CuiExpression $form.view.outputs.parameters["${service}PublicNetworkAccess"] $fixture) | Should -Be $mode
                $active = $Folder -notin @('hostpools', 'automatedHostPools', 'imageManagement', 'sharedServices', 'add-ons\sessionHostReplacer', 'add-ons\fslogixStorage') -or $mode -eq 'EnabledWithRestrictions'
                (Invoke-CuiExpression $form.view.outputs.parameters["${service}PermittedIPs"] $fixture) -join ',' | Should -Be $(if ($active) { '203.0.113.10' } else { '' })
                (Invoke-CuiExpression $form.view.outputs.parameters["${service}ServiceEndpointSubnetResourceIds"] $fixture) -join ',' | Should -Be $(if ($active) { '/selected/subnet' } else { '' })
                foreach ($other in ($Services | Where-Object { $_ -ne $service })) {
                    (Invoke-CuiExpression $form.view.outputs.parameters["${other}PublicNetworkAccess"] $fixture) | Should -Be 'EnabledWithRestrictions'
                }
            }
            Set-CuiValue $fixture "steps('$Step').${service}${publicSectionSuffix}.${service}PublicNetworkAccess" 'EnabledWithRestrictions'
        }
    }

    It 'keeps private endpoint deployment independent for all six public-private combinations' {
        if ($Folder -eq 'hostpoolPoc') { return }
        Set-CuiValue $fixture "steps('infrastructure').privateEndpointSubnets.privateEndpointSubnet.id" '/private/subnet'
        foreach ($service in $Services) {
            $private = if ($Folder -in @('hostpools', 'automatedHostPools')) { "steps('$Step').${service}Networking" } else { "steps('$Step').${service}${privateSectionSuffix}" }
            $public = "steps('$Step').${service}${publicSectionSuffix}"
            Set-CuiValue $fixture "$private.privateEndpointSubnet.id" '/private/subnet'
            foreach ($enabled in @($true, $false)) {
                Set-CuiValue $fixture "$private.${service}PrivateEndpoint" $enabled
                foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                    Set-CuiValue $fixture "$public.${service}PublicNetworkAccess" $mode
                    (Invoke-CuiExpression $form.view.outputs.parameters["${service}PrivateEndpoint"] $fixture) | Should -Be $enabled
                    if ($Folder -notin @('hostpools', 'automatedHostPools', 'sharedServices')) {
                        (Invoke-CuiExpression $form.view.outputs.parameters["${service}PrivateEndpointSubnetResourceId"] $fixture) | Should -Be $(if ($enabled) { '/private/subnet' } else { '' })
                    }
                    (Invoke-CuiExpression $form.view.outputs.parameters["${service}PublicNetworkAccess"] $fixture) | Should -Be $mode
                }
            }
        }
    }

    It 'routes private DNS selections through the owning service rather than shared backup flags' {
        if ($Folder -eq 'hostpoolPoc') { return }
        if ($Folder -in @('hostpools', 'automatedHostPools')) {
            Set-CuiValue $fixture "steps('zeroTrust').backupNetworking.backupPrivateEndpoint" $false
        }
        foreach ($service in $Services) {
            $private = "steps('$Step').${service}${privateSectionSuffix}"
            $endpointReference = if ($Folder -in @('hostpools', 'automatedHostPools')) { "steps('$Step').${service}Networking.${service}PrivateEndpoint" } else { "$private.${service}PrivateEndpoint" }
            Set-CuiValue $fixture $endpointReference $true
            $zoneSection = $sections["${service}${privateSectionSuffix}"]
            if ($Folder -eq 'add-ons\sessionHostReplacer') {
                $private = "steps('$Step').privateDns"
                $zoneSection = $sections.privateDns
            }
            Set-CuiValue $fixture "$private.enablePrivateDNSIntegration" $true
            $zones = @($zoneSection.elements | Where-Object {
                $_.name -match 'PrivateDnsZone$' -and
                ($Folder -ne 'add-ons\sessionHostReplacer' -or
                    ($service -eq 'storage' -and $_.name -in @('blobPrivateDnsZone', 'tablePrivateDnsZone')) -or
                    ($service -eq 'functionApp' -and $_.name -eq 'websitesPrivateDnsZone'))
            })
            foreach ($zone in $zones) {
                $parameter = "$($zone.name)ResourceId"
                $form.view.outputs.parameters[$parameter] | Should -Match ([regex]::Escape("$private.$($zone.name)"))
                Set-CuiValue $fixture "$private.$($zone.name)" '/private/dns-zone'
                (Invoke-CuiExpression $form.view.outputs.parameters[$parameter] $fixture) | Should -Be '/private/dns-zone'
                Set-CuiValue $fixture $endpointReference $false
                (Invoke-CuiExpression $form.view.outputs.parameters[$parameter] $fixture) | Should -Be ''
                Set-CuiValue $fixture $endpointReference $true
                Set-CuiValue $fixture "$private.enablePrivateDNSIntegration" $false
                (Invoke-CuiExpression $form.view.outputs.parameters[$parameter] $fixture) | Should -Be ''
                Set-CuiValue $fixture "$private.enablePrivateDNSIntegration" $true
            }
        }
        if ($Folder -eq 'hostpools') {
            $sections.storageNetworking.elements.name | Should -Contain 'filePrivateDnsZone'
            $sections.backupNetworking.elements.name | Should -Not -Contain 'filePrivateDnsZone'
        }
    }

    It 'hides and suppresses ACL controls for services not created by the deployment' {
        switch ($Folder) {
            hostpools {
                Set-CuiValue $fixture "steps('userProfiles').deployStorage" $false
                Set-CuiValue $fixture "steps('hosts').identity.source" 'keyVault'
                Set-CuiValue $fixture "steps('zeroTrust').keyManagement.useExistingEncryptionKv" $true
            }
            automatedHostPools {
                Set-CuiValue $fixture "steps('profiles').deployStorage" $false
                Set-CuiValue $fixture "steps('hosts').credentials.source" 'existing'
                Set-CuiValue $fixture "steps('zeroTrust').keyManagement.useExistingEncryptionKv" $true
            }
            sharedServices {
                Set-CuiValue $fixture "steps('basics').resources.deploySecretsKeyVault" $false
                Set-CuiValue $fixture "steps('basics').resources.deployEncryptionKeyVault" $false
            }
            'add-ons\fslogixStorage' { Set-CuiValue $fixture "steps('storage').storageService" 'AzureNetAppFiles' }
            hostpoolPoc { Set-CuiValue $fixture "steps('options').deployFSLogixStorage" $false }
            imageManagement {
                Set-CuiValue $fixture "steps('storageAccounts').deployArtifactsStorageAccount" $false
                Set-CuiValue $fixture "steps('storageAccounts').deployBuildLogsStorageAccount" $false
            }
            default { return }
        }
        foreach ($service in $Services) {
            Set-CuiValue $fixture "steps('$Step').${service}${sourcesSectionSuffix}.${service}ServiceEndpointSubnets" @('/selected/subnet')
            (Invoke-CuiExpression $sections["${service}${sourcesSectionSuffix}"].visible $fixture) | Should -BeFalse
            (Invoke-CuiExpression $form.view.outputs.parameters["${service}ServiceEndpointSubnetResourceIds"] $fixture).Count | Should -Be 0
            (Invoke-CuiExpression $form.view.outputs.parameters["${service}PermittedIPs"] $fixture).Count | Should -Be 0
            (Invoke-CuiExpression $form.view.outputs.parameters["${service}PublicNetworkAccess"] $fixture) | Should -Be 'Disabled'
        }
    }

    It 'does not infer vault creation from stale hidden profile-encryption selections' {
        if ($Folder -notin @('hostpools', 'automatedHostPools')) { return }
        Set-CuiValue $fixture "steps('zeroTrust').keyManagement.keyManagementStorage" 'CustomerManaged'
        Set-CuiValue $fixture "steps('zeroTrust').keyManagement.keyManagementRecoveryServicesVault" 'CustomerManaged'
        if ($Folder -eq 'hostpools') {
            Set-CuiValue $fixture "steps('userProfiles').deployStorage" $false
            Set-CuiValue $fixture "steps('hosts').identity.source" 'keyVault'
        } else {
            Set-CuiValue $fixture "steps('profiles').deployStorage" $false
            Set-CuiValue $fixture "steps('hosts').credentials.source" 'existing'
        }
        (Invoke-CuiExpression $sections["keyVault${publicSectionSuffix}"].visible $fixture) | Should -BeFalse
        (Invoke-CuiExpression $form.view.outputs.parameters.keyVaultServiceEndpointSubnetResourceIds $fixture).Count | Should -Be 0
    }

    It 'keeps Function inbound restrictions independent of outbound integration and runtime Storage' {
        if ('functionApp' -notin $Services) { return }
        $control = $sections.functionAppServiceEndpointAccess.elements | Where-Object name -eq functionAppServiceEndpointSubnets
        $control.toolTip | Should -Match 'inbound.*not outbound'
        $form.view.outputs.parameters.functionAppDelegatedSubnetResourceId | Should -Not -Match 'PublicNetworkAccess|PermittedIPs|ServiceEndpointSubnets|functionAppPrivateEndpoint'
        if ($Folder -eq 'add-ons\sessionHostReplacer') {
            Set-CuiValue $fixture "steps('$Step').storageServiceEndpointAccess.storagePrivateEndpoint" $false
        }
        $integration = if ($Folder -eq 'add-ons\sessionHostReplacer') {
            "steps('$Step').enableVnetIntegration"
        } else {
            "steps('$Step').networkSettings.enableVnetIntegration"
        }
        $subnet = if ($Folder -eq 'add-ons\sessionHostReplacer') {
            "steps('$Step').functionAppOutboundSubnet"
        } else {
            "steps('$Step').networkSettings.delegatedSubnet"
        }
        Set-CuiValue $fixture $subnet '/outbound/delegated-subnet'
        foreach ($enabled in @($true, $false)) {
            Set-CuiValue $fixture $integration $enabled
            (Invoke-CuiExpression $form.view.outputs.parameters.functionAppDelegatedSubnetResourceId $fixture) |
                Should -Be $(if ($enabled) { '/outbound/delegated-subnet' } else { '' })
        }
    }
}

Describe 'Shared Services Key Vault service-endpoint subnet selector' {
    BeforeAll {
        $sharedForm = Get-Content (Join-Path $repoRoot 'deployments\sharedServices\uiFormDefinition.json') -Raw |
            ConvertFrom-Json -AsHashtable
        $sharedStep = $sharedForm.view.properties.steps | Where-Object name -eq 'operations'
        $sharedSection = $sharedStep.elements | Where-Object name -eq 'permittedIPsSection'
        $sharedApi = $sharedStep.elements | Where-Object name -eq 'serviceEndpointVirtualNetworksApi'
        $sharedControl = $sharedSection.elements | Where-Object name -eq 'keyVaultServiceEndpointSubnets'
        $sharedStatus = $sharedSection.elements | Where-Object name -eq 'serviceEndpointInventoryStatus'
        $sharedPageWarning = $sharedSection.elements | Where-Object name -eq 'serviceEndpointInventoryPageWarning'
    }

    BeforeEach {
        $fixture = New-FormFixture 'operations'
        Set-CuiValue $fixture "steps('operations').resources.deploySecretsKeyVault" $true
        Set-CuiValue $fixture "steps('operations').resources.deployEncryptionKeyVault" $true
        $sharedInventory = $fixture.operations.serviceEndpointVirtualNetworksApi
    }

    It 'uses an optional searchable multi-select without authorizing all subnets by default' {
        $sharedControl.type | Should -Be 'Microsoft.Common.DropDown'
        $sharedControl.multiselect | Should -BeTrue
        $sharedControl.selectAll | Should -BeFalse
        $sharedControl.filter | Should -BeTrue
        $sharedControl.multiLine | Should -BeTrue
        Invoke-CuiExpression $sharedControl.constraints.required $fixture | Should -BeTrue
        (Invoke-CuiExpression $sharedControl.defaultValue $fixture).Count | Should -Be 0
        $sharedControl.ContainsKey('ariaLabel') | Should -BeFalse
    }

    It 'lists only Microsoft.KeyVault subnets across regions and distinguishes sibling subnets' {
        $west = New-SubnetFixture 'west-one' 'rg-three' 'key-vault-west' @('Microsoft.KeyVault')
        $sibling = New-SubnetFixture 'east-one' 'rg-one' 'key-vault-east' @('Microsoft.KeyVault')
        $sharedInventory.transformed.subnets += @($west, $sibling)
        $options = Invoke-CuiExpression $sharedControl.constraints.allowedValues $fixture -PortalLambdaScope
        $options.Count | Should -Be 3
        $options.value | Should -Contain $west.id
        $options.value | Should -Contain $sibling.id
        ($options.value -join ',') | Should -Not -Match 'regional-storage|wrong-region|global-storage|unconfigured'
        $east = @($options | Where-Object label -like 'east-one | *')
        $east.Count | Should -Be 2
        $east[0].description | Should -Be 'Resource Group: rg-one | Region: eastus'
        $east[0].value | Should -Not -Be $east[1].value
    }

    It 'exports multiple selected IDs directly, without grid rows or empty placeholder values' {
        $ids = @('/selected/subnet-one', '', '/selected/subnet-two')
        Set-CuiValue $fixture "steps('operations').permittedIPsSection.keyVaultServiceEndpointSubnets" $ids
        $output = Invoke-CuiExpression $sharedForm.view.outputs.parameters.keyVaultServiceEndpointSubnetResourceIds $fixture
        $output | Should -Be @('/selected/subnet-one', '/selected/subnet-two')
        Set-CuiValue $fixture "steps('operations').permittedIPsSection.keyVaultServiceEndpointSubnets" $null
        (Invoke-CuiExpression $sharedForm.view.outputs.parameters.keyVaultServiceEndpointSubnetResourceIds $fixture).Count |
            Should -Be 0
    }

    It 'gates inventory and outputs on restricted access and actual Key Vault creation' {
        Set-CuiValue $fixture "steps('operations').permittedIPsSection.keyVaultServiceEndpointSubnets" @('/selected/subnet')
        foreach ($mode in @('EnabledWithRestrictions', 'Enabled', 'Disabled')) {
            Set-CuiValue $fixture "steps('operations').permittedIPsSection.paasPublicNetworkAccess" $mode
            $restricted = $mode -eq 'EnabledWithRestrictions'
            Invoke-CuiExpression $sharedApi.condition $fixture | Should -Be $restricted
            Invoke-CuiExpression $sharedControl.visible $fixture | Should -Be $restricted
            (Invoke-CuiExpression $sharedForm.view.outputs.parameters.keyVaultServiceEndpointSubnetResourceIds $fixture).Count |
                Should -Be ([int]$restricted)
        }
        Set-CuiValue $fixture "steps('operations').permittedIPsSection.paasPublicNetworkAccess" 'EnabledWithRestrictions'
        foreach ($enabled in @($false, $null)) {
            Set-CuiValue $fixture "steps('operations').resources.deploySecretsKeyVault" $enabled
            Set-CuiValue $fixture "steps('operations').resources.deployEncryptionKeyVault" $enabled
            Invoke-CuiExpression $sharedApi.condition $fixture | Should -BeFalse
            Invoke-CuiExpression $sharedSection.visible $fixture | Should -BeFalse
            (Invoke-CuiExpression $sharedForm.view.outputs.parameters.keyVaultServiceEndpointSubnetResourceIds $fixture).Count |
                Should -Be 0
        }
        Invoke-CuiExpression $sharedApi.condition @{} | Should -BeFalse
        (Invoke-CuiExpression $sharedApi.request.path @{}).Length | Should -BeGreaterThan 0
        $sharedApi.request.method | Should -Be 'GET'
        Invoke-CuiExpression $sharedApi.request.path $fixture |
            Should -Be '/subscriptions/test/providers/Microsoft.Network/virtualNetworks?api-version=2022-11-01'
    }

    It 'distinguishes missing inventory, no eligible endpoints, and a partial inventory' {
        $ready = $sharedInventory.transformed
        foreach ($response in @($null, @{}, @{ loaded = $true; subnets = @() })) {
            $sharedInventory.transformed = $response
            $options = Invoke-CuiExpression $sharedControl.constraints.allowedValues $fixture -PortalLambdaScope
            $options.Count | Should -Be 0
            $loading = $null -eq $response -or -not $response.ContainsKey('loaded')
            Invoke-CuiExpression $sharedStatus.visible $fixture | Should -Be $loading
        }
        $sharedInventory.transformed = @{ loaded = $true; subnets = @(New-SubnetFixture 'east' 'rg' 'storage-only' @('Microsoft.Storage')) }
        (Invoke-CuiExpression $sharedControl.constraints.allowedValues $fixture).Count | Should -Be 0
        $emptyStatus = $sharedSection.elements | Where-Object name -eq noEligibleSubnetsInfo
        Invoke-CuiExpression $emptyStatus.visible $fixture | Should -BeTrue
        $sharedInventory.transformed = $ready
        $sharedInventory.transformed.nextLink = '/next-page'
        Invoke-CuiExpression $sharedPageWarning.visible $fixture | Should -BeTrue
        $sharedApi.request.transforms.loaded | Should -Be '`true`'
        $sharedApi.request.transforms.subnets | Should -Be 'sort_by(value, &name)[].properties.subnets[]'
        $sharedApi.request.transforms.nextLink | Should -Be 'nextLink'
    }
}

Describe 'FSLogix Storage subnet inventory regression' {
    BeforeAll {
        $form = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\fslogixStorage\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $step = $form.view.properties.steps | Where-Object name -eq zeroTrust
        $section = $step.elements | Where-Object name -eq storageServiceEndpointAccess
        $api = $step.elements | Where-Object name -eq serviceEndpointVirtualNetworksApi
        $control = $section.elements | Where-Object name -eq storageServiceEndpointSubnets
        $status = $section.elements | Where-Object name -eq inventoryStatus
        $warning = $section.elements | Where-Object name -eq inventoryPageWarning
    }

    BeforeEach {
        $fixture = New-FormFixture zeroTrust
        $inventory = $fixture.zeroTrust.serviceEndpointVirtualNetworksApi
        $inventory.Remove('value')
    }

    It 'emits empty strings for missing active Storage private endpoint and DNS selections' {
        Set-CuiValue $fixture "steps('storage').storageService" 'AzureFiles'
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.scenario" 'Private'
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.enablePrivateDNSIntegration" $true
        foreach ($value in @($null, '')) {
            Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.privateEndpointSubnet.id" $value
            Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.filePrivateDnsZone" $value
            foreach ($name in @('storagePrivateEndpointSubnetResourceId', 'filePrivateDnsZoneResourceId')) {
                $output = Invoke-CuiExpression $form.view.outputs.parameters[$name] $fixture -PortalLambdaScope
                $output | Should -BeOfType [string]
                $output | Should -BeExactly ''
            }
        }
    }

    It 'groups storage connectivity and all conditional controls in one section before monitoring' {
        $names = @($step.elements.name)
        foreach ($old in @('paasConnectivity', 'storagePrivateNetworking', 'storagePublicNetworking')) {
            $names | Should -Not -Contain $old
        }
        $section.label | Should -Be 'Storage Network Access'
        $section.elements[0].name | Should -Be 'scenario'
        [array]::IndexOf($names, 'storageServiceEndpointAccess') | Should -BeLessThan ([array]::IndexOf($names, 'operations'))
        $section.elements.name | Should -Contain 'storagePermittedIPs'
        [array]::IndexOf(@($section.elements.name), 'storagePermittedIPs') | Should -BeLessThan ([array]::IndexOf(@($section.elements.name), 'storageServiceEndpointSubnets'))
        $section.elements.name | Should -Contain 'storagePrivateEndpoint'
        $section.elements.name | Should -Contain 'storagePublicNetworkAccess'
        $section.elements.name | Should -Contain 'privateEndpointSubnet'
        $section.elements.name | Should -Contain 'filePrivateDnsZone'
        foreach ($rootSection in ($form.view.properties.steps.elements | Where-Object type -eq 'Microsoft.Common.Section')) {
            $rootSection.elements.type | Should -Not -Contain 'Microsoft.Common.Section'
        }
    }

    It 'keeps public access explicit and independent for all six connectivity combinations' {
        $publicSection = $section
        $modeControl = $publicSection.elements | Where-Object name -eq storagePublicNetworkAccess
        $warningControl = $publicSection.elements | Where-Object name -eq noPrivateConnectivityWarning
        $modeControl.defaultValue | Should -Be 'Enabled with restrictions'
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePermittedIPs" @(@{ value = '203.0.113.10' })
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storageServiceEndpointSubnets" @('/selected/subnet')
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.privateEndpointSubnet.id" '/private/subnet'
        foreach ($privateEndpoint in @($true, $false)) {
            Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePrivateEndpoint" $privateEndpoint
            foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePublicNetworkAccess" $mode
                (Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture) | Should -Be $mode
                (Invoke-CuiExpression $form.view.outputs.parameters.storagePrivateEndpoint $fixture) | Should -Be $privateEndpoint
                (Invoke-CuiExpression $section.visible $fixture) | Should -BeTrue
                (Invoke-CuiExpression $warningControl.visible $fixture) | Should -Be ($mode -eq 'Disabled' -and -not $privateEndpoint)
                (Invoke-CuiExpression $form.view.outputs.parameters.storagePermittedIPs $fixture) -join ',' | Should -Be $(if ($mode -eq 'EnabledWithRestrictions') { '203.0.113.10' } else { '' })
                (Invoke-CuiExpression $form.view.outputs.parameters.storageServiceEndpointSubnetResourceIds $fixture) -join ',' | Should -Be $(if ($mode -eq 'EnabledWithRestrictions') { '/selected/subnet' } else { '' })
            }
        }
    }

    It 'shows only applicable Azure Files controls and loads inventory for private placement as well as public restrictions' {
        foreach ($service in @('AzureFilesPremium', 'AzureFilesStandard', 'AzureNetAppFiles', $null)) {
            Set-CuiValue $fixture "steps('storage').storageService" $service
            $files = $service -like 'AzureFiles*'
            (Invoke-CuiExpression $section.visible $fixture) | Should -Be $files
            foreach ($scenario in @('Private', 'Restricted', 'Public', 'Custom')) {
                Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.scenario" $scenario
                foreach ($private in @($false, $true)) {
                    Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePrivateEndpoint" $private
                    foreach ($mode in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePublicNetworkAccess" $mode
                        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.enablePrivateDNSIntegration" $true
                        $effectivePrivate = $files -and ($scenario -eq 'Private' -or ($scenario -eq 'Custom' -and $private))
                        $restricted = $files -and ($scenario -eq 'Restricted' -or ($scenario -eq 'Custom' -and $mode -eq 'EnabledWithRestrictions'))
                        foreach ($name in @('privateEndpointVirtualNetwork', 'privateEndpointSubnet', 'enablePrivateDNSIntegration', 'privateDnsSubscription', 'filePrivateDnsZone')) {
                            (Invoke-CuiExpression ($section.elements | Where-Object name -eq $name).visible $fixture) | Should -Be $effectivePrivate
                        }
                        foreach ($name in @('storagePermittedIPs', 'storageServiceEndpointSubnets')) {
                            (Invoke-CuiExpression ($section.elements | Where-Object name -eq $name).visible $fixture) | Should -Be $restricted
                        }
                        (Invoke-CuiExpression $api.condition $fixture) | Should -Be ($effectivePrivate -or $restricted)
                        (Invoke-CuiExpression $form.view.outputs.parameters.storagePrivateEndpoint $fixture) | Should -Be $effectivePrivate
                        if (-not $files) {
                            (Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture) | Should -Be 'Disabled'
                            foreach ($name in @('storagePermittedIPs', 'storageServiceEndpointSubnetResourceIds')) {
                                (Invoke-CuiExpression $form.view.outputs.parameters[$name] $fixture).Count | Should -Be 0
                            }
                            foreach ($name in @('storagePrivateEndpointSubnetResourceId', 'filePrivateDnsZoneResourceId')) {
                                (Invoke-CuiExpression $form.view.outputs.parameters[$name] $fixture) | Should -Be ''
                            }
                        }
                    }
                }
            }
        }
    }

    It 'derives Private and Restricted presets without leaking stale Custom networking choices' {
        $privateSection = $section
        $publicSection = $section
        $endpointChoice = $privateSection.elements | Where-Object name -eq storagePrivateEndpoint
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.privateEndpointSubnet.id" '/private/subnet'
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.enablePrivateDNSIntegration" $true
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.filePrivateDnsZone" '/dns/file'
        foreach ($scenario in @('Private', 'Restricted')) {
            Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.scenario" $scenario
            foreach ($staleEndpoint in @($false, $true)) {
                Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePrivateEndpoint" $staleEndpoint
                foreach ($stalePublic in @('Disabled', 'EnabledWithRestrictions', 'Enabled')) {
                    Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePublicNetworkAccess" $stalePublic
                    Invoke-CuiExpression $form.view.outputs.parameters.storagePrivateEndpoint $fixture |
                        Should -Be ($scenario -eq 'Private')
                    Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture |
                        Should -Be $(if ($scenario -eq 'Private') { 'Disabled' } else { 'EnabledWithRestrictions' })
                    Invoke-CuiExpression $form.view.outputs.parameters.storagePrivateEndpointSubnetResourceId $fixture |
                        Should -Be $(if ($scenario -eq 'Private') { '/private/subnet' } else { '' })
                    Invoke-CuiExpression $form.view.outputs.parameters.filePrivateDnsZoneResourceId $fixture |
                        Should -Be $(if ($scenario -eq 'Private') { '/dns/file' } else { '' })
                    Invoke-CuiExpression ($publicSection.elements | Where-Object name -eq storagePublicNetworkAccess).visible $fixture | Should -BeFalse
                    Invoke-CuiExpression $endpointChoice.visible $fixture | Should -BeFalse
                    Invoke-CuiExpression $section.visible $fixture | Should -BeTrue
                }
            }
        }
        $fixture.zeroTrust.storageServiceEndpointAccess.Remove('storagePrivateEndpoint')
        $fixture.zeroTrust.storageServiceEndpointAccess.Remove('storagePublicNetworkAccess')
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.scenario" 'Private'
        Invoke-CuiExpression $form.view.outputs.parameters.storagePrivateEndpoint $fixture | Should -BeTrue
        Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture | Should -Be 'Disabled'
    }

    It 'warns that new backup vault networking is independent without changing existing-vault behavior' {
        $operations = $step.elements | Where-Object name -eq operations
        $warning = $operations.elements | Where-Object name -eq newBackupVaultNetworkingInfo
        $warning.options.style | Should -Be 'Warning'
        $warning.options.text | Should -Match 'Public backup access is enabled'
        $warning.options.text | Should -Match 'Existing vaults and policies are unchanged'
        foreach ($mode in @('None', 'Existing', 'Shared', 'Dedicated')) {
            Set-CuiValue $fixture "steps('zeroTrust').operations.backupMode" $mode
            Invoke-CuiExpression $warning.visible $fixture | Should -Be ($mode -in @('Shared', 'Dedicated'))
        }
        Set-CuiValue $fixture "steps('zeroTrust').operations.backupConnectivity" 'Private'
        Invoke-CuiExpression $warning.visible $fixture | Should -BeFalse
    }

    It 'supports IP-only, subnet-only, combined and empty restricted allowlists without requiring both rule types' {
        $emptyWarning = $section.elements | Where-Object name -eq emptyAllowlistWarning
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePrivateEndpoint" $false
        foreach ($hasIPs in @($false, $true)) {
            foreach ($hasSubnets in @($false, $true)) {
                $ips = @()
                if ($hasIPs) { $ips = @(@{ value = '203.0.113.10' }) }
                $subnets = @('')
                if ($hasSubnets) { $subnets = @('/selected/subnet') }
                Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storagePermittedIPs" $ips
                Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storageServiceEndpointSubnets" $subnets
                (Invoke-CuiExpression $section.visible $fixture) | Should -BeTrue
                (Invoke-CuiExpression $emptyWarning.visible $fixture) | Should -Be (-not $hasIPs -and -not $hasSubnets)
                (Invoke-CuiExpression $form.view.outputs.parameters.storagePermittedIPs $fixture).Count | Should -Be ([int]$hasIPs)
                (Invoke-CuiExpression $form.view.outputs.parameters.storageServiceEndpointSubnetResourceIds $fixture).Count | Should -Be ([int]$hasSubnets)
            }
        }
        Set-CuiValue $fixture "steps('storage').storageService" 'AzureNetAppFiles'
        (Invoke-CuiExpression $section.visible $fixture) | Should -BeFalse
        (Invoke-CuiExpression $form.view.outputs.parameters.storagePermittedIPs $fixture).Count | Should -Be 0
        (Invoke-CuiExpression $form.view.outputs.parameters.storageServiceEndpointSubnetResourceIds $fixture).Count | Should -Be 0
        (Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture) | Should -Be 'Disabled'
    }

    It 'uses only explicit transformed inventory, including pagination' {
        $api.request.transforms.vnets | Should -Be $(if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer') -or $null -eq $Folder) { 'sort_by(value, &name)' } else { 'value' })
        $api.request.transforms.subnets | Should -Be $(if ($Folder -in @('add-ons\fslogixStorage', 'add-ons\sessionHostReplacer') -or $null -eq $Folder) { 'sort_by(value, &name)[].properties.subnets[]' } else { 'value[].properties.subnets[]' })
        $api.request.transforms.nextLink | Should -Be 'nextLink'
        $api.request.transforms.loaded | Should -Be '`true`'
        ($section | ConvertTo-Json -Depth 40) | Should -Not -Match 'serviceEndpointVirtualNetworksApi\.(value|nextLink)\b'
        ($section | ConvertTo-Json -Depth 40) | Should -Not -Match 'serviceEndpointVirtualNetworksApi\.transformed\b(?!\.)'
        (Invoke-CuiExpression $control.constraints.allowedValues $fixture).Count | Should -Be 3
        (Invoke-CuiExpression $control.visible $fixture) | Should -BeTrue
        (Invoke-CuiExpression $status.visible $fixture) | Should -BeFalse
        $inventory.transformed.nextLink = '/subscriptions/test/providers/Microsoft.Network/virtualNetworks?nextPage=2'
        (Invoke-CuiExpression $warning.visible $fixture) | Should -BeTrue
    }

    It 'rejects the cross-lambda capture reported by the live Portal runtime' {
        $expression = "[filter(steps('zeroTrust').serviceEndpointVirtualNetworksApi.transformed.subnets, (snet) => not(empty(filter(steps('zeroTrust').serviceEndpointVirtualNetworksApi.transformed.vnets, (vnet) => startsWith(snet.id, concat(vnet.id, '/subnets/'))))))]"
        { Invoke-CuiExpression $expression $fixture -PortalLambdaScope } |
            Should -Throw '*Unresolved lambda variable: snet*'
    }

    It 'filters by endpoint and parent VNet region without capturing outer lambda variables' {
        $control.type | Should -Be 'Microsoft.Common.DropDown'
        $control.multiselect | Should -BeTrue
        $control.selectAll | Should -BeFalse
        $control.filter | Should -BeTrue
        Invoke-CuiExpression $control.constraints.required $fixture | Should -BeTrue
        (Invoke-CuiExpression $control.defaultValue $fixture).Count | Should -Be 0
        $options = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
        $options.Count | Should -Be 3
        ($options.value -join ',') | Should -Match 'east-one/.+east-two/.+west-one/'
        ($options.value -join ',') | Should -Not -Match 'wrong-region|unconfigured'
        $control.constraints.allowedValues | Should -Not -Match 'startsWith\(snet\.id'
    }

    It 'excludes Key Vault-only and Web-only subnets and keeps its inactive API path nonempty' {
        $inventory.transformed.subnets += @(
            New-SubnetFixture 'east-one' 'rg-one' 'key-vault-only' @('Microsoft.KeyVault')
            New-SubnetFixture 'east-one' 'rg-one' 'web-only' @('Microsoft.Web')
        )
        $options = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
        $options.Count | Should -Be 3
        ($options.value -join ',') | Should -Not -Match 'key-vault-only|web-only'
        Invoke-CuiExpression $api.condition @{} | Should -BeFalse
        (Invoke-CuiExpression $api.request.path @{}).Length | Should -BeGreaterThan 0
    }

    It 'shows VNet and subnet names in the label with a resource group description and preserves distinct subnet IDs' {
        $additional = New-SubnetFixture 'east-one' 'rg-one' 'another-storage-subnet' @('Microsoft.Storage')
        $inventory.transformed.subnets += @($additional)
        $inventory.transformed.vnets[0].properties.subnets += @($additional)
        $options = Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope
        $sameVnet = @($options | Where-Object label -like 'east-one | *')
        $control.multiLine | Should -BeTrue
        $sameVnet.Count | Should -Be 2
        $sameVnet[0].label | Should -Be 'east-one | all-services'
        $sameVnet[1].label | Should -Be 'east-one | another-storage-subnet'
        $sameVnet[0].description | Should -Be 'Resource Group: rg-one | Region: eastus'
        $sameVnet[1].description | Should -Be 'Resource Group: rg-one | Region: eastus'
        $sameVnet[0].value | Should -Not -Be $sameVnet[1].value
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storageServiceEndpointSubnets" @($sameVnet.value)
        $submitted = Invoke-CuiExpression $form.view.outputs.parameters.storageServiceEndpointSubnetResourceIds $fixture
        ($submitted -join ',') | Should -Be ($sameVnet.value -join ',')
    }

    It 'keeps the selector visible while loading and populates it after a transformed-only response' {
        $ready = $inventory.transformed
        $inventory.Remove('transformed')
        (Invoke-CuiExpression $control.visible $fixture) | Should -BeTrue
        (Invoke-CuiExpression $status.visible $fixture) | Should -BeTrue
        $options = Invoke-CuiExpression $control.constraints.allowedValues $fixture
        $options.Count | Should -Be 0
        Set-CuiValue $fixture "steps('zeroTrust').storageServiceEndpointAccess.storageServiceEndpointSubnets" @('')
        (Invoke-CuiExpression $form.view.outputs.parameters.storageServiceEndpointSubnetResourceIds $fixture).Count | Should -Be 0
        $inventory.transformed = $ready
        (Invoke-CuiExpression $control.constraints.allowedValues $fixture).Count | Should -Be 3
        (Invoke-CuiExpression $status.visible $fixture) | Should -BeFalse
    }

    It 'distinguishes a loaded empty inventory from an inventory that has not loaded' {
        $inventory.transformed = @{ loaded = $true; vnets = @(); subnets = @(); nextLink = $null }
        (Invoke-CuiExpression $control.visible $fixture) | Should -BeTrue
        (Invoke-CuiExpression $status.visible $fixture) | Should -BeFalse
        (Invoke-CuiExpression $control.constraints.allowedValues $fixture).Count | Should -Be 0
        $emptyStatus = $section.elements | Where-Object name -eq noEligibleSubnetsInfo
        (Invoke-CuiExpression $emptyStatus.visible $fixture) | Should -BeTrue
    }

    It 'waits for the explicit completion marker rather than treating the transformed container as an output property' {
        $inventory.transformed.Remove('loaded')
        (Invoke-CuiExpression $status.visible $fixture) | Should -BeTrue
        (Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope).Count | Should -Be 0
        $inventory.transformed.loaded = $true
        (Invoke-CuiExpression $status.visible $fixture) | Should -BeFalse
        (Invoke-CuiExpression $control.constraints.allowedValues $fixture -PortalLambdaScope).Count | Should -Be 3
    }
}

Describe 'New public-mode Portal controls' {
    It 'uses an explicit public default independent of outbound integration and outputs filtered IP arrays' -ForEach @(
        @{ Folder = 'add-ons\imageValidation' }
        @{ Folder = 'add-ons\fslogixProfileManagement' }
    ) {
        $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw | ConvertFrom-Json -AsHashtable
        $section = ($form.view.properties.steps | Where-Object name -eq functionApp).elements | Where-Object name -eq storageServiceEndpointAccess
        $publicSection = ($form.view.properties.steps | Where-Object name -eq functionApp).elements | Where-Object name -eq storagePublicNetworking
        $mode = $publicSection.elements | Where-Object name -eq storagePublicNetworkAccess
        $grid = $section.elements | Where-Object name -eq storagePermittedIPs
        $fixture = New-FormFixture functionApp
        foreach ($enabled in @($true, $false)) {
            Set-CuiValue $fixture "steps('functionApp').networkSettings.enableVnetIntegration" $enabled
            $mode.defaultValue | Should -Be 'Disabled'
        }

        ($mode.constraints.allowedValues.value -join ',') | Should -Be 'Disabled,EnabledWithRestrictions,Enabled'
        $grid.constraints.columns.id | Should -Be 'ipAddress'
        $grid.ariaLabel | Should -Not -BeNullOrEmpty
        $grid.constraints.rows.count.min | Should -Be 0
        $validation = $grid.constraints.columns[0].element.constraints.regex
        '203.0.113.10' | Should -Match $validation
        '203.0.113.0/24' | Should -Match $validation
        '999.0.0.1' | Should -Not -Match $validation
        '203.0.113.0/33' | Should -Not -Match $validation
        (Invoke-CuiExpression $form.view.outputs.parameters.storagePermittedIPs $fixture).Count | Should -Be 0
        Set-CuiValue $fixture "steps('functionApp').storageServiceEndpointAccess.storagePermittedIPs" @(
            @{ ipAddress = '203.0.113.10' }, @{ ipAddress = '' }, @{ ipAddress = '203.0.113.0/24' }
        )
        (Invoke-CuiExpression $form.view.outputs.parameters.storagePermittedIPs $fixture) -join ',' |
            Should -Be '203.0.113.10,203.0.113.0/24'
        (Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture) | Should -Be 'EnabledWithRestrictions'
        foreach ($publicMode in @('Disabled', 'Enabled')) {
            Set-CuiValue $fixture "steps('functionApp').storagePublicNetworking.storagePublicNetworkAccess" $publicMode
            (Invoke-CuiExpression $form.view.outputs.parameters.storagePermittedIPs $fixture) -join ',' |
                Should -Be '203.0.113.10,203.0.113.0/24'
            (Invoke-CuiExpression $grid.visible $fixture) | Should -BeFalse
        }
    }

    It 'uses an explicit PoC public mode and gates controls and outputs on newly created storage' {
        $form = Get-Content (Join-Path $repoRoot 'deployments\hostpoolPoc\uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable
        $section = ($form.view.properties.steps | Where-Object name -eq options).elements | Where-Object name -eq storageServiceEndpointAccess
        $publicSection = ($form.view.properties.steps | Where-Object name -eq options).elements | Where-Object name -eq storagePublicNetworking
        ($publicSection.elements | Where-Object name -eq storagePublicNetworkAccess).defaultValue | Should -Be 'Disabled'
        $fixture = New-FormFixture options
        Set-CuiValue $fixture "steps('options').deployFSLogixStorage" $false
        (Invoke-CuiExpression $section.visible $fixture) | Should -BeFalse
        (Invoke-CuiExpression $form.view.outputs.parameters.storagePublicNetworkAccess $fixture) | Should -Be 'Disabled'
    }
}
