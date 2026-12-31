Describe 'Storage Quota Manager SHR connectivity parity' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    }

    It 'places optional binary controls before clearly separated networking sections in both forms' {
        $root = Split-Path -Parent $PSScriptRoot
        foreach ($component in @('sessionHostReplacer', 'storageQuotaManager')) {
            $source = Get-Content (Join-Path $root "deployments/add-ons/$component/uiFormDefinition.json") -Raw
            $form = $source | ConvertFrom-Json
            $names = @($form.view.properties.steps.name)
            $index = [array]::IndexOf($names, 'networking')
            $names[$index - 1] | Should -Be 'infrastructure'
            $names[$index + 1] | Should -Be 'monitoring'
            $page = $form.view.properties.steps | Where-Object name -eq networking
            $page.label | Should -Be 'Networking'
            @($page.elements.name)[0..1] | Should -Be @('enablePublicAccess', 'enableVnetIntegration')
            $page.elements[0].defaultValue | Should -BeFalse
            $page.elements[1].defaultValue | Should -BeTrue
            $controls = @($page.elements) + @($page.elements.elements)
            $controls.type | Should -Not -Contain 'Microsoft.Common.OptionsGroup'
            foreach ($checkbox in $controls | Where-Object type -eq 'Microsoft.Common.CheckBox') {
                $checkbox.defaultValue | Should -BeOfType [bool]
                $checkbox.constraints.required | Should -Not -Be $true
            }
            @($page.elements | Where-Object type -eq 'Microsoft.Common.Section').name |
                Should -Be @('virtualNetworkSelection', 'inboundAccess', 'outboundAccess', 'storageServiceEndpointAccess')
            $page.elements.elements.type | Should -Not -Contain 'Microsoft.Common.Section'
            $source | Should -Not -Match "steps\('infrastructure'\)\.(enablePublicAccess|enableVnetIntegration|virtualNetwork|inboundAccess|outboundAccess|storageServiceEndpointAccess|restrictPublicAccess|functionAppServiceEndpointSubnets|subnetsApi|serviceEndpointVirtualNetworksApi)\b"
        }
    }

    It 'uses independent Function App inbound, outbound and runtime Storage controls' {
        $root = Split-Path -Parent $PSScriptRoot
        $form = Get-Content (Join-Path $root 'deployments/add-ons/storageQuotaManager/uiFormDefinition.json') -Raw | ConvertFrom-Json
        $infrastructure = $form.view.properties.steps | Where-Object name -eq networking
        $infrastructure.elements.name | Should -Not -Contain 'paasConnectivity'
        $infrastructure.elements.name | Should -Not -Contain 'functionAppAccess'
        foreach ($name in @('enablePublicAccess', 'enableVnetIntegration', 'virtualNetworkSelection', 'inboundAccess', 'outboundAccess', 'storageServiceEndpointAccess')) {
            $infrastructure.elements.name | Should -Contain $name
        }
    }

    It 'suppresses stale Storage endpoint and DNS choices when outbound integration is Off' {
        $root = Split-Path -Parent $PSScriptRoot
        $form = Get-Content (Join-Path $root 'deployments/add-ons/storageQuotaManager/uiFormDefinition.json') -Raw | ConvertFrom-Json
        $outputs = $form.view.outputs.parameters
        foreach ($scenario in @('Private', 'Restricted', 'Public')) {
            $fixture = @{}
            Set-CuiValue $fixture "steps('networking').enableVnetIntegration" $false
            Set-CuiValue $fixture "steps('networking').outboundAccess.functionAppOutboundSubnet" '/subnets/outbound'
            Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.scenario" $scenario
            Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.privateEndpointSubnet.id" '/subnets/storage'
            Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.storageServiceEndpointSubnets" @('/subnets/outbound')
            Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.integrateWithPrivateDns" $true
            foreach ($zone in @('blob', 'table')) {
                Set-CuiValue $fixture "steps('networking').storageServiceEndpointAccess.${zone}PrivateDnsZone" "/dns/$zone"
            }
            Set-CuiValue $fixture "steps('networking').enablePublicAccess" $true
            Set-CuiValue $fixture "steps('networking').inboundAccess.restrictPublicAccess" $false
            $network = Invoke-CuiExpression $outputs.infrastructureNetworkingConfig $fixture
            $network.storage.publicNetworkAccess | Should -Be 'Enabled'
            $network.storage.privateEndpoint | Should -BeFalse
            $network.storage.serviceEndpointSubnetResourceIds.Count | Should -Be 0
            (Invoke-CuiExpression $outputs.privateEndpointSubnetResourceIds $fixture).storage | Should -Be ''
            $dns = Invoke-CuiExpression $outputs.privateDnsZoneResourceIds $fixture
            $dns.blob | Should -Be ''
            $dns.Keys | Should -Not -Contain 'table'
            Invoke-CuiExpression $outputs.functionAppDelegatedSubnetResourceId $fixture | Should -Be ''
        }
    }
}

Describe 'StorageQuotaManager' {
BeforeAll {
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
    $runbookPath = Join-Path $PSScriptRoot '..\deployments\add-ons\storageQuotaManager\functions\run.ps1'
    $environmentNames = @('StorageResourceGroupIds', 'EnableDetailedLogging', 'ResourceManagerUri', 'IDENTITY_ENDPOINT', 'IDENTITY_HEADER', 'UserAssignedIdentityClientId')
    $savedEnvironment = @{}
    foreach ($environmentName in $environmentNames) {
        $savedEnvironment[$environmentName] = [Environment]::GetEnvironmentVariable($environmentName)
    }

    function Initialize-QuotaScenario {
        param([string]$Sku = 'StandardV2_LRS', [string]$Kind = 'FileStorage')
        $script:account = @{ name = 'files'; kind = $Kind; sku = @{ name = $Sku }; properties = @{} }
        $script:shareProperties = @{
            shareQuota = 300; shareUsageBytes = 280GB; enabledProtocols = 'SMB'
            provisionedIops = 4321; provisionedBandwidthMibps = 123
            metadata = @{ owner = 'keep-me' }
        }
        $script:usage = @{
            fileShareLimits = @{ minProvisionedStorageGiB = 32; maxProvisionedStorageGiB = 262144 }
            storageAccountLimits = @{ maxProvisionedStorageGiB = 4194304 }
            storageAccountUsage = @{ liveShares = @{ provisionedStorageGiB = 300 } }
        }
        $script:patches = [Collections.Generic.List[object]]::new()
        $script:requests = [Collections.Generic.List[string]]::new()
        $script:patchError = $null
        $script:getError = $null
        $script:failedResourceGroup = $null
        $script:badPatchQuota = $false
        $script:badPatchPerformance = $false
        $script:badPatchBandwidth = $false
        $script:emptyPatchResponse = $false
        $script:emptyAccountPage = $false
        $script:paginate = $false
        $script:badNextLink = $false
        $script:additionalShares = @()
    }

    function Invoke-QuotaScenario {
        & ([scriptblock]::Create([IO.File]::ReadAllText($runbookPath))) *>&1 | ForEach-Object { "$_" }
    }
}

BeforeEach {
    $env:StorageResourceGroupIds = '["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/storage-rg"]'
    $env:EnableDetailedLogging = 'true'
    $env:ResourceManagerUri = 'https://management.example.test/'
    $env:IDENTITY_ENDPOINT = 'http://localhost/identity/token'
    $env:IDENTITY_HEADER = 'offline-identity-header'
    $env:UserAssignedIdentityClientId = ''
    Mock Invoke-RestMethod {
        if ($Uri -like 'http://localhost/identity/token?*') { return @{ access_token = 'offline-test-token' } }
        $script:requests.Add("$Method $Uri")
        if ($script:failedResourceGroup -and $Uri -like "*/resourceGroups/$script:failedResourceGroup/*") { throw 'Target access denied.' }
        if ($script:getError -and $Method -eq 'GET') { throw $script:getError }
        $response = if ($Method -eq 'PATCH') {
            if ($script:patchError) { throw $script:patchError }
            $update = $Body | ConvertFrom-Json -AsHashtable
            $script:patches.Add($update)
            if ($script:emptyPatchResponse) { return $null }
            $resultProperties = $script:shareProperties.Clone()
            $resultProperties.shareQuota = if ($script:badPatchQuota) { 999 } else { $update.properties.shareQuota }
            if ($script:badPatchPerformance) { $resultProperties.provisionedIops++ }
            if ($script:badPatchBandwidth) { $resultProperties.provisionedBandwidthMibps++ }
            @{ properties = $resultProperties }
        }
        elseif ($Uri -match '/storageAccounts\?') {
            if ($script:badNextLink) { @{ value = @(); nextLink = 'https://other.example.test/page2' } }
            elseif ($script:paginate -and $Uri -notmatch 'page=2') { @{ value = @(); nextLink = "$Uri&page=2" } }
            elseif ($script:emptyAccountPage) { @{ value = @() } }
            else { @{ value = @($script:account) } }
        }
        elseif ($Uri -match '/usages/default\?') { @{ properties = $script:usage } }
        elseif ($Uri -match '/shares\?') {
            if ($script:paginate -and $Uri -notmatch 'page=2') { @{ value = @(); nextLink = "$Uri&page=2" } }
            else { @{ value = @(@{ name = 'profile'; properties = $script:shareProperties }) + $script:additionalShares } }
        }
        elseif ($Uri -match '/shares/profile\?') { @{ properties = $script:shareProperties } }
        elseif ($Uri -match '/shares/other\?') { @{ properties = @{ enabledProtocols = 'NFS' } } }
        else { throw "Unexpected REST call: $Method $Uri" }
        $response | ConvertTo-Json -Depth 12 | ConvertFrom-Json
    }
}

Describe 'Provisioned v2 capacity scaling: <Sku>' -ForEach @(
    @{ Sku = 'StandardV2_LRS' }, @{ Sku = 'StandardV2_ZRS' },
    @{ Sku = 'PremiumV2_LRS' }, @{ Sku = 'PremiumV2_ZRS' }
) {
    BeforeEach { Initialize-QuotaScenario -Sku $Sku }

    It 'grows small shares without sending or changing performance' {
        $output = Invoke-QuotaScenario
        $script:patches.Count | Should -Be 1
        $script:patches[0].properties.shareQuota | Should -Be 400
        @($script:patches[0].properties.Keys) | Should -Be @('shareQuota')
        $output -join "`n" | Should -Match 'Storage quota check complete'
    }

    It 'grows large shares by 500 GiB even during a service decrease cooldown' {
        $script:shareProperties.shareQuota = 2000
        $script:shareProperties.shareUsageBytes = 1800GB
        $script:shareProperties.nextAllowedQuotaDowngradeTime = [DateTime]::UtcNow.AddHours(20).ToString('r')
        $script:usage.storageAccountUsage.liveShares.provisionedStorageGiB = 2000
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 2500
    }

    It 'shrinks small shares and preserves existing metadata without performance fields' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.nextAllowedQuotaDowngradeTime = [DateTime]::UtcNow.AddHours(-1).ToString('r')
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 200
        $script:patches[0].properties.metadata.owner | Should -Be 'keep-me'
        $script:patches[0].properties.metadata.sqmLastDecreased | Should -Not -BeNullOrEmpty
        $script:patches[0].properties.ContainsKey('provisionedIops') | Should -BeFalse
        $script:patches[0].properties.ContainsKey('provisionedBandwidthMibps') | Should -BeFalse
    }

    It 'shrinks large shares by 500 GiB' {
        $script:shareProperties.shareQuota = 2000
        $script:shareProperties.shareUsageBytes = 500GB
        $script:usage.storageAccountUsage.liveShares.provisionedStorageGiB = 2000
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 1500
    }

    It 'honors the service cooldown after an increase with no local decrease metadata' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.nextAllowedQuotaDowngradeTime = [DateTime]::UtcNow.AddHours(20).ToString('r')
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'Service quota decrease cooldown'
        $script:patches.Count | Should -Be 0
    }

    It 'retains the independent local 24-hour decrease cooldown' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.metadata.sqmLastDecreased = [DateTime]::UtcNow.AddHours(-2).ToString('o')
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'Local decrease cooldown'
        $script:patches.Count | Should -Be 0
    }

    It 'allows another decrease after both cooldowns expire' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.metadata.sqmLastDecreased = [DateTime]::UtcNow.AddHours(-25).ToString('o')
        $script:shareProperties.nextAllowedQuotaDowngradeTime = [DateTime]::UtcNow.AddHours(-1).ToString('r')
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 1
    }

    It 'clamps a decrease at the cloud service minimum' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:usage.fileShareLimits.minProvisionedStorageGiB = 256
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'Decrease limited by minimum'
        $script:patches[0].properties.shareQuota | Should -Be 256
    }

    It 'accepts the v2 32 GiB minimum and retains the existing growth step' {
        $script:shareProperties.shareQuota = 32
        $script:shareProperties.shareUsageBytes = 1GB
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 132
    }

    It 'clamps growth to the service share maximum' {
        $script:usage.fileShareLimits.maxProvisionedStorageGiB = 350
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'Growth limited'
        $script:patches[0].properties.shareQuota | Should -Be 350
    }

    It 'logs the maximum and does not PATCH a share already at 256 TiB' {
        $script:shareProperties.shareQuota = 262144
        $script:shareProperties.shareUsageBytes = 262140GB
        $script:usage.storageAccountUsage.liveShares.provisionedStorageGiB = 262144
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'At capacity limit'
        $script:patches.Count | Should -Be 0
    }

    It 'respects shared account provisioned-capacity headroom' {
        $script:usage.storageAccountLimits.maxProvisionedStorageGiB = 2000
        $script:usage.storageAccountUsage.liveShares.provisionedStorageGiB = 1950
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'headroom: 50GiB'
        $script:patches[0].properties.shareQuota | Should -Be 350
    }

    It 'keeps unused shares unchanged' {
        $script:shareProperties.shareUsageBytes = 0
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 0
    }

    It 'keeps exact thresholds unchanged' {
        $script:shareProperties.shareUsageBytes = 250GB
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 0
    }

    It 'fails on invalid stats instead of treating absent usage as zero' {
        $script:shareProperties.Remove('shareUsageBytes')
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*shareUsageBytes*'
        $script:patches.Count | Should -Be 0
    }

    It 'fails on invalid quota instead of PATCHing' {
        $script:shareProperties.shareQuota = -1
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*shareQuota*'
    }

    It 'rejects quota below the provisioned v2 minimum' {
        $script:shareProperties.shareQuota = 31
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response/limits*'
        $script:patches.Count | Should -Be 0
    }

    It 'requires independent performance in the v2 GET response' {
        $script:shareProperties.Remove('provisionedIops')
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*provisionedIops*'
        $script:patches.Count | Should -Be 0
    }

    It 'fails closed on a malformed service downgrade time' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.nextAllowedQuotaDowngradeTime = 'not-a-date'
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*nextAllowedQuotaDowngradeTime*'
        $script:patches.Count | Should -Be 0
    }

    It 'fails closed on malformed local decrease metadata' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.metadata.sqmLastDecreased = 'not-a-date'
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*sqmLastDecreased*'
    }

    It 'fails on missing service limits without an API downgrade or fallback' {
        $script:usage.Remove('fileShareLimits')
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*service minimum*'
        $script:patches.Count | Should -Be 0
    }

    It 'propagates service capacity/performance constraint failures without retrying as success' {
        $script:patchError = '409 AccountCapacityExceeded: provisioned account limit'
        { Invoke-QuotaScenario } | Should -Throw '*Storage API PATCH failed*AccountCapacityExceeded*'
        @($script:requests | Where-Object { $_ -like 'PATCH *' }).Count | Should -Be 1
    }

    It 'propagates unsupported-cloud API failures without automatic downgrade' {
        $script:getError = 'InvalidApiVersionParameter'
        { Invoke-QuotaScenario } | Should -Throw '*No fallback or API downgrade*InvalidApiVersionParameter*'
        $script:requests.Count | Should -Be 1
    }

    It 'propagates service shrink failures without reporting success or retrying' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:patchError = '409 ShareQuotaDowngradeNotAllowed'
        { Invoke-QuotaScenario } | Should -Throw '*ShareQuotaDowngradeNotAllowed*'
        @($script:requests | Where-Object { $_ -like 'PATCH *' }).Count | Should -Be 1
    }

    It 'fails when PATCH does not confirm the requested quota' {
        $script:badPatchQuota = $true
        { Invoke-QuotaScenario } | Should -Throw '*Invalid PATCH response*'
    }

    It 'fails when PATCH unexpectedly changes independently provisioned performance' {
        $script:badPatchPerformance = $true
        { Invoke-QuotaScenario } | Should -Throw '*Unexpected performance change*'
    }

    It 'fails when PATCH unexpectedly changes independently provisioned bandwidth' {
        $script:badPatchBandwidth = $true
        { Invoke-QuotaScenario } | Should -Throw '*Unexpected performance change*'
    }

    It 'fails on an empty PATCH response instead of reporting success' {
        $script:emptyPatchResponse = $true
        { Invoke-QuotaScenario } | Should -Throw '*Invalid response*PATCH shareQuota*'
    }
}

Describe 'Legacy quota compatibility and discovery' {
    BeforeEach { Initialize-QuotaScenario -Sku 'Premium_LRS' }

    It 'preserves provisioned v1 growth without requiring v2 usage endpoints' {
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 400
        @($script:requests | Where-Object { $_ -match '/usages/' }).Count | Should -Be 0
    }

    It 'honors provisioned v1 service downgrade cooldowns' {
        $script:shareProperties.shareUsageBytes = 50GB
        $script:shareProperties.nextAllowedQuotaDowngradeTime = [DateTime]::UtcNow.AddHours(20).ToString('r')
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 0
    }

    It 'accounts for other provisioned v1 shares before growing' {
        $script:additionalShares = @(@{ name = 'other'; properties = @{ shareQuota = 102100 } })
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'At capacity limit'
    }

    It 'supports StorageV2 pay-as-you-go SMB shares with legacy 5 TiB limits' {
        $script:account.kind = 'StorageV2'
        $script:account.sku.name = 'Standard_LRS'
        $script:shareProperties.shareQuota = 5100
        $script:shareProperties.shareUsageBytes = 5000GB
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 5120
    }

    It 'supports large-file-share StorageV2 limits' {
        $script:account.kind = 'StorageV2'
        $script:account.sku.name = 'Standard_ZRS'
        $script:account.properties.largeFileSharesState = 'Enabled'
        $script:shareProperties.shareQuota = 5100
        $script:shareProperties.shareUsageBytes = 5000GB
        Invoke-QuotaScenario | Out-Null
        $script:patches[0].properties.shareQuota | Should -Be 5600
    }

    It 'explicitly skips unsupported kinds/SKUs' {
        $script:account.kind = 'BlobStorage'
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'Unsupported account kind/SKU'
        $script:patches.Count | Should -Be 0
        $script:requests.Count | Should -Be 1
    }

    It 'explicitly skips NFS shares' {
        $script:shareProperties.enabledProtocols = 'NFS'
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'Unsupported protocol'
        $script:patches.Count | Should -Be 0
    }

    It 'uses the default SMB protocol when the legacy response omits it' {
        $script:shareProperties.Remove('enabledProtocols')
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 1
    }

    It 'handles an empty account list without Azure writes' {
        $script:emptyAccountPage = $true
        (Invoke-QuotaScenario) -join "`n" | Should -Match 'No storage accounts found'
        $script:patches.Count | Should -Be 0
    }

    It 'follows pagination for both accounts and shares' {
        $script:paginate = $true
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 1
        @($script:requests | Where-Object { $_ -match 'page=2' }).Count | Should -Be 2
    }

    It 'rejects pagination outside the configured ARM endpoint' {
        $script:badNextLink = $true
        { Invoke-QuotaScenario } | Should -Throw '*outside the configured ARM endpoint*'
        $script:requests.Count | Should -Be 1
    }

    It 'does not treat an invalid account response as an unsupported account' {
        $script:account.Remove('sku')
        { Invoke-QuotaScenario } | Should -Throw '*Invalid account response*'
    }
}

Describe 'Function authentication and source validation' {
    BeforeEach { Initialize-QuotaScenario }

    It 'requests an ARM token using the system-assigned identity' {
        Invoke-QuotaScenario | Out-Null
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'http://localhost/identity/token?resource=https%3A%2F%2Fmanagement.example.test&api-version=2019-08-01' -and
            $Headers['X-IDENTITY-HEADER'] -eq 'offline-identity-header'
        }
    }

    It 'selects the configured user-assigned identity' {
        $env:UserAssignedIdentityClientId = 'test-client-id'
        Invoke-QuotaScenario | Out-Null
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like '*&client_id=test-client-id' }
    }

    It 'fails before storage access when managed identity is unavailable' {
        $env:IDENTITY_ENDPOINT = ''
        { Invoke-QuotaScenario } | Should -Throw '*Managed identity endpoint is not available*'
        $script:requests.Count | Should -Be 0
    }

    It 'fails before storage access when required app settings are missing' {
        $env:StorageResourceGroupIds = ''
        { Invoke-QuotaScenario } | Should -Throw '*StorageResourceGroupIds app setting is not set*'
        $script:requests.Count | Should -Be 0
    }

    It 'uses ASCII-only PowerShell and parses without errors' {
        foreach ($path in @($runbookPath, $PSCommandPath)) {
            [IO.File]::ReadAllText($path) | Should -Not -Match '[^\x00-\x7F]'
            $parseTokens = $null
            $parseErrors = $null
            [Management.Automation.Language.Parser]::ParseFile($path, [ref]$parseTokens, [ref]$parseErrors) | Out-Null
            $parseErrors.Count | Should -Be 0
        }
    }
    }

Describe 'Multiple resource groups and structured quota telemetry' {
    BeforeEach { Initialize-QuotaScenario }

    It 'checks all target groups, including groups in another subscription' {
        $env:StorageResourceGroupIds = '["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/storage-rg","/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/another-rg"]'
        $output = Invoke-QuotaScenario
        $script:patches.Count | Should -Be 2
        @($script:requests | Where-Object { $_ -like '*000000000002/resourceGroups/another-rg/*' }).Count | Should -BeGreaterThan 0
        $events = @($output | Where-Object { $_ -like 'SQM:*' } | ForEach-Object { $_.Substring(4) | ConvertFrom-Json })
        @($events | Where-Object EventType -eq 'ShareSnapshot').Count | Should -Be 2
        @($events | Where-Object EventType -eq 'ShareSnapshot' | Select-Object -ExpandProperty ShareResourceId -Unique).Count | Should -Be 2
        @($events.RunId | Select-Object -Unique).Count | Should -Be 1
    }

    It 'deduplicates targets case-insensitively before any quota writes' {
        $env:StorageResourceGroupIds = '["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/storage-rg"," /SUBSCRIPTIONS/00000000-0000-0000-0000-000000000001/RESOURCEGROUPS/STORAGE-RG "]'
        Invoke-QuotaScenario | Out-Null
        $script:patches.Count | Should -Be 1
    }

    It 'continues to another group after an access failure and fails the invocation afterward' {
        $env:StorageResourceGroupIds = '["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/storage-rg","/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/another-rg"]'
        $script:failedResourceGroup = 'storage-rg'
        { Invoke-QuotaScenario } | Should -Throw '*1 resource group(s)*Target access denied*'
        $script:patches.Count | Should -Be 1
    }

    It 'rejects invalid target configurations before storage access' {
        foreach ($configuration in @('[]', '{}', '"/subscriptions/not-a-guid/resourceGroups/storage-rg"', '["/subscriptions/not-a-guid/resourceGroups/storage-rg"]', '[null]', '["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/storage-rg?x=1"]')) {
            $env:StorageResourceGroupIds = $configuration
            { Invoke-QuotaScenario } | Should -Throw '*StorageResourceGroupIds*'
        }
        $script:requests.Count | Should -Be 0
    }

    It 'emits numeric usage snapshots and confirmed quota changes with full resource IDs' {
        $output = Invoke-QuotaScenario
        $events = @($output | Where-Object { $_ -like 'SQM:*' } | ForEach-Object { $_.Substring(4) | ConvertFrom-Json })
        $snapshot = $events | Where-Object EventType -eq 'ShareSnapshot'
        $snapshot.SchemaVersion | Should -Be 1
        $snapshot.QuotaGiB | Should -Be 300
        $snapshot.UsedBytes | Should -Be 280GB
        $snapshot.UsedGiB | Should -Be 280
        $snapshot.FreeGiB | Should -Be 20
        $snapshot.ProvisionedIops | Should -Be 4321
        $snapshot.ShareResourceId | Should -Be '/subscriptions/00000000-0000-0000-0000-000000000001/resourcegroups/storage-rg/providers/microsoft.storage/storageaccounts/files/fileservices/default/shares/profile'
        $change = $events | Where-Object EventType -eq 'QuotaChange'
        $change.BeforeQuotaGiB | Should -Be 300
        $change.QuotaGiB | Should -Be 400
        $change.ChangeGiB | Should -Be 100
        $change.Action | Should -Be 'Increased'
        $change.FreeGiB | Should -Be 120
    }

    It 'keeps snapshots for empty and unchanged shares' {
        $script:shareProperties.shareUsageBytes = 0
        $output = Invoke-QuotaScenario
        @($output | Where-Object { $_ -like 'SQM:*' -and $_ -match '"EventType":"ShareSnapshot"' }).Count | Should -Be 1
        $script:patches.Count | Should -Be 0
    }

    It 'omits detailed snapshots when disabled but retains confirmed change events' {
        $env:EnableDetailedLogging = 'false'
        $output = Invoke-QuotaScenario
        @($output | Where-Object { $_ -like 'SQM:*' -and $_ -match '"EventType":"ShareSnapshot"' }).Count | Should -Be 0
        @($output | Where-Object { $_ -like 'SQM:*' -and $_ -match '"EventType":"QuotaChange"' }).Count | Should -Be 1
    }

    It 'never reports an unconfirmed PATCH as a quota change' {
        $script:badPatchQuota = $true
        $output = [Collections.Generic.List[string]]::new()
        try { Invoke-QuotaScenario | ForEach-Object { $output.Add($_) } } catch { }
        @($output | Where-Object { $_ -like 'SQM:*' -and $_ -match '"EventType":"QuotaChange"' }).Count | Should -Be 0
        @($output | Where-Object { $_ -like 'SQM:*' -and $_ -match '"EventType":"ResourceGroupError"' }).Count | Should -Be 1
    }
}

Describe 'Function App deployment and form parity' {
    BeforeAll {
        $addonRoot = Join-Path $PSScriptRoot '..\deployments\add-ons'
        $quotaTemplate = Get-Content "$addonRoot\storageQuotaManager\main.json" -Raw | ConvertFrom-Json
        $replacerTemplate = Get-Content "$addonRoot\sessionHostReplacer\main.json" -Raw | ConvertFrom-Json
        $quotaForm = Get-Content "$addonRoot\storageQuotaManager\uiFormDefinition.json" -Raw | ConvertFrom-Json
        $replacerForm = Get-Content "$addonRoot\sessionHostReplacer\uiFormDefinition.json" -Raw | ConvertFrom-Json
        $quotaSource = Get-Content "$addonRoot\storageQuotaManager\main.bicep" -Raw
        $quotaReadme = Get-Content (Join-Path $PSScriptRoot '..\docs\add-ons\storage-quota-manager\monitor.md') -Raw
        $workbookQueries = @([regex]::Matches($quotaReadme, '(?ms)^```kusto\r?\n(.*?)^```') | ForEach-Object { $_.Groups[1].Value.Trim() })
        . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
        $workbookSource = Get-Content "$addonRoot\storageQuotaManager\modules\workBook\workbook.bicep" -Raw
        $workbookDefinitions = [regex]::Match($workbookSource, '(?s)(var eventsQuery =.*?)\r?\nresource workbook ').Groups[1].Value
        if (-not $workbookDefinitions) { throw 'Workbook composition definitions were not found.' }
        Copy-Item "$addonRoot\storageQuotaManager\modules\workBook\workbookTemplate.json" (Join-Path $TestDrive 'workbookTemplate.json')
                $fixture = @(
                        "targetScope = 'local'"
                        "var applicationInsightsResourceId = '/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/hosting/providers/Microsoft.Insights/components/sqm'"
                        "var logAnalyticsWorkspaceResourceId = '/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/monitoring/providers/Microsoft.OperationalInsights/workspaces/logs'"
                        "var storageResourceGroupIds = ['/subscriptions/00000000-0000-0000-0000-000000000001/resourcegroups/files', '/subscriptions/00000000-0000-0000-0000-000000000002/resourcegroups/files']"
                        $workbookDefinitions
                        'output encodedResults string = base64(string({ workbook: json(serializedTemplate) }))'
                ) -join [Environment]::NewLine
        $fixturePath = Join-Path $TestDrive 'workbook.bicep'
        [IO.File]::WriteAllText($fixturePath, $fixture)
        $renderedWorkbook = (Invoke-TestNamingVectors -TemplateFile $fixturePath).workbook.value
        $dashboardQueries = @($renderedWorkbook.items | Where-Object type -eq 3)
        $infrastructureParameters = @(
            'namingConvention', 'namingResourceTypeCodes', 'functionAppNameOverride', 'storageAccountNameOverride',
            'storageEncryptionIdentityNameOverride', 'appServicePlanNameOverride', 'existingAppServicePlanResourceId',
            'appServicePlanResourceGroupName', 'appServicePlanSku', 'powerShellVersion',
            'functionAppDelegatedSubnetResourceId', 'infrastructureNetworkingConfig', 'privateEndpointSubnetResourceIds',
            'privateDnsZoneResourceIds', 'encryptionKeyVaultResourceId', 'keyManagementStorageAccounts',
            'logAnalyticsWorkspaceResourceId'
        )
    }

    It 'uses subscription scope and the shared SHR infrastructure modules' {
        $quotaTemplate.'$schema' | Should -Match 'subscriptionDeploymentTemplate'
        $quotaForm.view.outputs.kind | Should -Be 'Subscription'
        $quotaSource | Should -Match 'orchestration/functionApp/functionApp.bicep'
        $quotaSource | Should -Match 'orchestration/customerManagedKeys/customerManagedKeys.bicep'
        $quotaSource | Should -Not -Match 'Microsoft.Automation|runbookContentUri|createJobSchedule|automationAccount'
        $quotaTemplate.resources.functionApp.properties.template.resources.functionApp.type | Should -Be 'Microsoft.Web/sites'
        $quotaTemplate.resources.roleAssignment.properties.parameters.principalId.value | Should -Match 'functionAppPrincipalId'
        $quotaTemplate.resources.roleAssignment.properties.parameters.roleDefinitionId | Should -Match 'existingStorageQuotaManagerRoleDefinitionId'
        $quotaTemplate.resources.roleAssignment.properties.parameters.roleDefinitionId | Should -Match 'Microsoft.Authorization/roleDefinitions'
    }

    It 'creates only the four required storage management actions, with no keys or data access' {
        $role = $quotaTemplate.resources.quotaRole
        $role.type | Should -Be 'Microsoft.Authorization/roleDefinitions'
        $role.properties.type | Should -Be 'CustomRole'
        $role.properties.permissions[0].actions | Should -Be @(
            'Microsoft.Storage/storageAccounts/read'
            'Microsoft.Storage/storageAccounts/fileServices/shares/read'
            'Microsoft.Storage/storageAccounts/fileServices/shares/write'
            'Microsoft.Storage/storageAccounts/fileServices/usages/read'
        )
        $role.properties.permissions[0].dataActions.Count | Should -Be 0
        $quotaTemplate.parameters.existingStorageQuotaManagerRoleDefinitionId.defaultValue | Should -Be ''
        $role.condition | Should -Match 'empty.*existingStorageQuotaManagerRoleDefinitionId'
        $role.properties.assignableScopes | Should -Be "[variables('targetStorageResourceGroupIds')]"
    }

    It 'uses the same explicit targets for RG-scoped RBAC and runtime discovery' {
        $quotaTemplate.resources.roleAssignment.copy.count | Should -Match 'targetStorageResourceGroupIds'
        $quotaTemplate.resources.roleAssignment.resourceGroup | Should -Match 'targetStorageResourceGroupIds'
        $quotaTemplate.resources.roleAssignment.subscriptionId | Should -Match 'targetStorageResourceGroupIds'
        $appSettings = $quotaTemplate.resources.functionApp.properties.parameters.functionAppAppSettings.value
        ($appSettings | Where-Object name -eq 'StorageResourceGroupIds').value | Should -Be "[string(variables('targetStorageResourceGroupIds'))]"
        $quotaTemplate.parameters.storageResourceGroupIds.minLength | Should -Be 1
        $quotaTemplate.parameters.storageResourceGroupIds.maxLength | Should -Be 20
        $quotaTemplate.parameters.PSObject.Properties.Name | Should -Not -Contain 'storageResourceGroupId'
        $quotaTemplate.parameters.PSObject.Properties.Name | Should -Not -Contain 'additionalStorageResourceGroupIds'
        $quotaTemplate.outputs.managedStorageResourceGroupIds.value | Should -Be "[variables('targetStorageResourceGroupIds')]"
    }

    It 'preserves SHR parameter types, defaults and form output bindings for infrastructure' {
        foreach ($parameterName in $infrastructureParameters) {
            $quotaTemplate.parameters.$parameterName.type | Should -Be $replacerTemplate.parameters.$parameterName.type
            ($quotaTemplate.parameters.$parameterName.defaultValue | ConvertTo-Json -Depth 30 -Compress) |
                Should -Be ($replacerTemplate.parameters.$parameterName.defaultValue | ConvertTo-Json -Depth 30 -Compress)
            if ($parameterName -notin @('namingConvention', 'namingResourceTypeCodes', 'privateDnsZoneResourceIds', 'functionAppResourceGroupName')) {
                $quotaForm.view.outputs.parameters.$parameterName | Should -Be $replacerForm.view.outputs.parameters.$parameterName
            }
        }
    }

    It 'keeps shared infrastructure controls and Networking parity with approved text exceptions' {
        foreach ($stepName in @('infrastructure', 'networking')) {
            $quotaInfrastructure = $quotaForm.view.properties.steps | Where-Object name -eq $stepName
            $replacerInfrastructure = $replacerForm.view.properties.steps | Where-Object name -eq $stepName
            if ($stepName -eq 'networking') {
                $expectedStep = $replacerInfrastructure | ConvertTo-Json -Depth 60 | ConvertFrom-Json
                $storage = $expectedStep.elements | Where-Object name -eq storageServiceEndpointAccess
                $storage.elements = @($storage.elements | Where-Object name -ne 'tablePrivateDnsZone')
                $scenario = $storage.elements | Where-Object name -eq scenario
                $scenario.toolTip = $scenario.toolTip.Replace('creates Blob/Table private endpoints', 'creates a Blob private endpoint')
                $subscription = $storage.elements | Where-Object name -eq privateDnsSubscription
                $subscription.toolTip = $subscription.toolTip.Replace('Blob and Table private DNS zones', 'Blob private DNS zone')
                $publicAccess = $expectedStep.elements | Where-Object name -eq enablePublicAccess
                $publicAccess.toolTip = $publicAccess.toolTip.Replace('Session Host Replacer runs on timers', 'Storage Quota Manager runs on timers')
                $integration = $expectedStep.elements | Where-Object name -eq enableVnetIntegration
                $integration.toolTip = $integration.toolTip.Replace(', Microsoft Graph when device cleanup is enabled', '')
                $inbound = $expectedStep.elements | Where-Object name -eq inboundAccess
                $privateEndpoint = $inbound.elements | Where-Object name -eq enablePrivateEndpoint
                $privateEndpoint.toolTip = $privateEndpoint.toolTip.Replace('Timer-driven replacement', 'Timer-driven quota management')
                $outbound = $expectedStep.elements | Where-Object name -eq outboundAccess
                $outboundInfo = $outbound.elements | Where-Object name -eq outboundConnectivityInfo
                $outboundInfo.options.text = $outboundInfo.options.text.Replace(', Microsoft Graph when device cleanup is enabled', '')
                ($quotaInfrastructure | ConvertTo-Json -Depth 60 -Compress) | Should -Be ($expectedStep | ConvertTo-Json -Depth 60 -Compress)
                continue
            }
            foreach ($control in $replacerInfrastructure.elements | Where-Object name -notin @(
                'resourceGroupsApi', 'functionAppResourceGroup', 'functionAppResourceGroupInfo',
                'identityTypeHeader', 'identityTypeInfoBox', 'identityType', 'sessionHostReplacerUserAssignedIdentitiesApi',
                'sessionHostReplacerUserAssignedIdentity'
            )) {
                $actualControl = $quotaInfrastructure.elements | Where-Object name -eq $control.name
                $expectedControl = ($control | ConvertTo-Json -Depth 60).Replace("steps('infrastructure').resourceGroupsApi", "steps('basics').resourceGroupsApi") | ConvertFrom-Json
                ($actualControl | ConvertTo-Json -Depth 60 -Compress) | Should -Be ($expectedControl | ConvertTo-Json -Depth 60 -Compress)
            }
        }
    }

    It 'uses descriptive key-management dropdowns in both forms without changing encryption choices or outputs' {
        foreach ($form in @($quotaForm, $replacerForm)) {
            $infrastructure = $form.view.properties.steps | Where-Object name -eq infrastructure
            $selector = $infrastructure.elements | Where-Object name -eq keyManagementStorageAccounts
            $selector.type | Should -Be 'Microsoft.Common.DropDown'
            $selector.multiLine | Should -BeTrue
            $selector.defaultValue | Should -Be 'Platform-Managed Keys'
            $selector.constraints.allowedValues.label | Should -Be @('Platform-Managed Keys', 'Customer-Managed Keys', 'Customer-Managed Keys backed by HSM')
            $selector.constraints.allowedValues.value | Should -Be @('PlatformManaged', 'CustomerManaged', 'CustomerManagedHSM')
            $vault = $infrastructure.elements | Where-Object name -eq encryptionKeyVault
            foreach ($choice in $selector.constraints.allowedValues) {
                $choice.description | Should -Not -BeNullOrEmpty
                $state = @{}
                Set-CuiValue $state "steps('infrastructure').keyManagementStorageAccounts" $choice.value
                Invoke-CuiExpression $form.view.outputs.parameters.keyManagementStorageAccounts $state | Should -Be $choice.value
                Invoke-CuiExpression $vault.visible $state | Should -Be ($choice.value -ne 'PlatformManaged')
            }
        }
    }

    It 'allows cross-region encryption vaults in both forms and restricts Premium only for HSM keys' {
        $vaults = @(
            foreach ($region in @('eastus', 'westus')) {
                foreach ($sku in @('standard', 'Premium')) {
                    @{
                        name = "$region-$sku"
                        id = "/subscriptions/security/resourceGroups/vaults/providers/Microsoft.KeyVault/vaults/$region-$sku"
                        location = $region
                        properties = @{ sku = @{ name = $sku } }
                    }
                }
            }
        )
        foreach ($form in @($quotaForm, $replacerForm)) {
            $infrastructure = $form.view.properties.steps | Where-Object name -eq infrastructure
            $selector = $infrastructure.elements | Where-Object name -eq encryptionKeyVault
            $api = $infrastructure.elements | Where-Object name -eq keyVaultsApi
            $unselectedSubscription = @{ infrastructure = @{ keyManagementStorageAccounts = 'CustomerManaged' } }
            Invoke-CuiExpression $api.condition $unselectedSubscription | Should -BeFalse
            $emptyInventory = @{ infrastructure = @{ keyManagementStorageAccounts = 'CustomerManaged'; keyVaultsApi = @{ value = @() } } }
            (Invoke-CuiExpression $selector.constraints.allowedValues $emptyInventory -PortalLambdaScope).Count | Should -Be 0
            foreach ($mode in @('CustomerManaged', 'CustomerManagedHSM')) {
                $state = @{}
                Set-CuiValue $state "steps('basics').location.name" 'eastus'
                Set-CuiValue $state "steps('infrastructure').keyManagementStorageAccounts" $mode
                Set-CuiValue $state "steps('infrastructure').keyVaultSubscription.id" '/subscriptions/security'
                Set-CuiValue $state "steps('infrastructure').keyVaultsApi.value" $vaults
                Invoke-CuiExpression $api.condition $state | Should -BeTrue
                Invoke-CuiExpression $api.request.path $state | Should -Be '/subscriptions/security/providers/Microsoft.KeyVault/vaults?api-version=2023-07-01'
                $choices = Invoke-CuiExpression $selector.constraints.allowedValues $state -PortalLambdaScope
                $expectedVaults = @($vaults | Where-Object { $mode -ne 'CustomerManagedHSM' -or $_.properties.sku.name -eq 'Premium' })
                $choices.value | Should -Be $expectedVaults.id
                $choices.label | Should -Contain 'westus-Premium'
                if ($mode -eq 'CustomerManaged') { $choices.label | Should -Contain 'westus-standard' }
                foreach ($choice in $choices) {
                    $choice.description | Should -Match 'Location: .+ \| Resource Group: vaults'
                    Set-CuiValue $state "steps('infrastructure').encryptionKeyVault" $choice.value
                    Invoke-CuiExpression $form.view.outputs.parameters.encryptionKeyVaultResourceId $state | Should -Be $choice.value
                }
            }
        }
    }

    It 'omits Table DNS controls and bindings while retaining Blob and app DNS' {
        $infrastructure = $quotaForm.view.properties.steps | Where-Object name -eq networking
        $storage = $infrastructure.elements | Where-Object name -eq storageServiceEndpointAccess
        $storage.elements.name | Should -Not -Contain 'tablePrivateDnsZone'
        $state = @{}
        Set-CuiValue $state "steps('networking').storageServiceEndpointAccess.blobPrivateDnsZone" '/dns/blob'
        Set-CuiValue $state "steps('networking').storageServiceEndpointAccess.tablePrivateDnsZone" '/dns/stale-table'
        Set-CuiValue $state "steps('networking').inboundAccess.websitesPrivateDnsZone" '/dns/websites'
        $dns = Invoke-CuiExpression $quotaForm.view.outputs.parameters.privateDnsZoneResourceIds $state
        $dns.blob | Should -Be '/dns/blob'
        $dns.websites | Should -Be '/dns/websites'
        $dns.Keys | Should -Not -Contain 'table'
        $quotaTemplate.resources.functionApp.properties.parameters.PSObject.Properties.Name | Should -Not -Contain 'tablePrivateDnsZoneResourceId'
    }

    It 'maps every form output to an entry parameter and has no retired step references' {
        foreach ($binding in $quotaForm.view.outputs.parameters.PSObject.Properties) {
            $binding.Name | Should -BeIn $quotaTemplate.parameters.PSObject.Properties.Name
            ConvertTo-CuiAst $binding.Value | Should -Not -BeNullOrEmpty
        }
        $formSource = $quotaForm | ConvertTo-Json -Depth 100
        $formSource | Should -Not -Match "steps\('(hosts|replacerConfig|storage|userProfiles)'\)|runbookContentUri|createJobSchedule"
        $formSource | Should -Not -Match 'storageRGProps|storageResourceGroup\)|cm-resource-parent tag'
        $formSource | Should -Not -Match "steps\('infrastructure'\)\.(resourceGroupsApi|functionAppResourceGroup)\b|steps\('basics'\)\.storageResourceGroups\b"
    }

    It 'places the controller group below the deployment subscription and preserves its hosting and naming bindings' {
        $basics = $quotaForm.view.properties.steps | Where-Object name -eq basics
        $infrastructure = $quotaForm.view.properties.steps | Where-Object name -eq infrastructure
        $advanced = $quotaForm.view.properties.steps | Where-Object name -eq advanced
        $visibleControls = @($basics.elements | Where-Object type -ne 'Microsoft.Solutions.ArmApiControl')
        $subscriptionIndex = [array]::IndexOf(@($visibleControls.name), 'subscription')
        $visibleControls[$subscriptionIndex + 1].name | Should -Be 'functionAppResourceGroup'
        $basics.elements.name | Should -Not -Contain 'storageResourceGroups'
        $infrastructure.elements.name | Should -Not -Contain 'functionAppResourceGroup'
        $selector = $basics.elements | Where-Object name -eq functionAppResourceGroup
        $selector.constraints.required | Should -BeTrue
        $api = $basics.elements | Where-Object name -eq resourceGroupsApi
        $replacerInfrastructure = $replacerForm.view.properties.steps | Where-Object name -eq infrastructure
        ($api | ConvertTo-Json -Depth 20 -Compress) | Should -Be (($replacerInfrastructure.elements | Where-Object name -eq resourceGroupsApi) | ConvertTo-Json -Depth 20 -Compress)
        Invoke-CuiExpression $api.condition @{} | Should -BeFalse
        $state = @{}
        $groups = @(
            @{ name = 'controller'; id = '/subscriptions/test/resourceGroups/controller'; location = 'eastus' }
            @{ name = 'operations'; id = '/subscriptions/test/resourceGroups/operations'; location = 'westus' }
        )
        Set-CuiValue $state "steps('basics').subscription.id" '/subscriptions/test'
        Set-CuiValue $state "steps('basics').location.name" 'westus'
        Set-CuiValue $state "steps('basics').resourceGroupsApi.value" $groups
        Set-CuiValue $state "steps('basics').functionAppResourceGroup" $groups[0]
        Invoke-CuiExpression $api.request.path $state | Should -Be '/subscriptions/test/resourcegroups?api-version=2021-04-01'
        $choices = Invoke-CuiExpression $selector.constraints.allowedValues $state
        $choices.value.name | Should -Be @('controller', 'operations')
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.functionAppResourceGroupName $state | Should -Be 'controller'
        $planGroup = $infrastructure.elements | Where-Object name -eq resourceGroup
        Invoke-CuiExpression $planGroup.defaultValue $state | Should -Be 'operations'
        (Invoke-CuiExpression $planGroup.constraints.allowedValues $state).value.name | Should -Be 'operations'
        Set-CuiValue $state "steps('advanced').infrastructureNaming.enableCustomNames" $true
        Set-CuiValue $state "steps('advanced').infrastructureNaming.functionAppNameOverride" 'test-sqm'
        $lookup = $advanced.elements | Where-Object name -eq functionAppName_rePUT
        Invoke-CuiExpression $lookup.condition $state | Should -BeTrue
        Invoke-CuiExpression $lookup.request.path $state | Should -Be '/subscriptions/test/resourceGroups/controller/providers/Microsoft.Web/sites/test-sqm?api-version=2022-03-01'
    }

    It 'returns selected RG IDs from a multiline multiselect dropdown below explanatory text' {
        $state = @{}
        $ids = @('/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/first-rg', '/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/second-rg')
        Set-CuiValue $state "steps('quotaConfig').storageResourceGroups" $ids
        $actualIds = Invoke-CuiExpression $quotaForm.view.outputs.parameters.storageResourceGroupIds $state
        (ConvertTo-Json -InputObject $actualIds -Compress) | Should -Be (ConvertTo-Json -InputObject $ids -Compress)
        $quotaForm.view.outputs.parameters.PSObject.Properties.Name | Should -Not -Contain 'hostPoolResourceId'
        $quotaConfig = $quotaForm.view.properties.steps | Where-Object name -eq 'quotaConfig'
        $quotaConfig.label | Should -Be 'Storage Quotas'
        $selector = $quotaConfig.elements | Where-Object name -eq 'storageResourceGroups'
        $selector.type | Should -Be 'Microsoft.Common.DropDown'
        $selector.multiselect | Should -BeTrue
        $selector.multiLine | Should -BeTrue
        $selector.filter | Should -BeTrue
        $selector.constraints.required | Should -BeTrue
        $selectorIndex = [array]::IndexOf(@($quotaConfig.elements.name), 'storageResourceGroups')
        $quotaConfig.elements[$selectorIndex - 1].type | Should -Be 'Microsoft.Common.TextBlock'
        @($quotaConfig.elements | Where-Object type -ne 'Microsoft.Solutions.ArmApiControl')[1].name | Should -Be 'storageResourceGroups'
        $api = $quotaConfig.elements | Where-Object name -eq 'storageResourceGroupsApi'
        Invoke-CuiExpression $api.condition @{} | Should -BeFalse
        Set-CuiValue $state "steps('basics').subscription.id" '/subscriptions/selected'
        Invoke-CuiExpression $api.request.path $state | Should -Be '/subscriptions/selected/resourcegroups?api-version=2021-04-01'
        Set-CuiValue $state "steps('quotaConfig').storageResourceGroupsApi.value" @(
            @{ name = 'first-rg'; id = $ids[0]; location = 'eastus' }
            @{ name = 'second-rg'; id = $ids[1]; location = 'westus' }
        )
        $choices = Invoke-CuiExpression $selector.constraints.allowedValues $state
        $choices.Count | Should -Be 2
        $choices[0].label | Should -Be 'first-rg'
        $choices[0].value | Should -Be $ids[0]
        $emptySelection = Invoke-CuiExpression $quotaForm.view.outputs.parameters.storageResourceGroupIds @{}
        $emptySelection.Count | Should -Be 0
    }

    It 'has no host-pool association or naming inheritance and passes no shared parent tags' {
        $quotaTemplate.parameters.PSObject.Properties.Name | Should -Not -Contain 'hostPoolResourceId'
        ($quotaForm | ConvertTo-Json -Depth 100) | Should -Not -Match 'hostPool|hpNamingConvention|hpIdentifier'
        $quotaTemplate.resources.functionApp.properties.parameters.hostPoolResourceId.value | Should -Be ''
        $quotaTemplate.resources.storageCmk.properties.parameters.PSObject.Properties.Name | Should -Not -Contain 'parentResourceId'
        $quotaTemplate.variables.effectiveIdentifier | Should -Be "[if(not(empty(parameters('identifier'))), parameters('identifier'), parameters('functionAppResourceGroupName'))]"
    }

    It 'uses explicit naming controls without host-pool tags' {
        $state = @{}
        $actualConvention = Invoke-CuiExpression $quotaForm.view.outputs.parameters.namingConvention $state
        $actualConvention.components | Should -Be @('resourceType', 'workload', 'purpose', 'location')
        $actualConvention.workload | Should -Be 'avd'
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.identifier $state | Should -Be ''
        Set-CuiValue $state "steps('advanced').infrastructureNaming.identifier" 'operations'
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.identifier $state | Should -Be 'operations'
        Set-CuiValue $state "steps('advanced').infrastructureNaming.enableCustomAbbreviations" $false
        $codes = Invoke-CuiExpression $quotaForm.view.outputs.parameters.namingResourceTypeCodes $state
        $codes.Count | Should -Be 0
        Set-CuiValue $state "steps('advanced').infrastructureNaming.enableCustomAbbreviations" $true
        foreach ($field in @('functionApps', 'appServicePlans', 'applicationInsights', 'templateSpecs', 'userAssignedIdentities', 'privateEndpoints', 'networkInterfaces')) {
            Set-CuiValue $state "steps('advanced').infrastructureNaming.$field" 'custom'
        }
        $codes = Invoke-CuiExpression $quotaForm.view.outputs.parameters.namingResourceTypeCodes $state
        $codes.functionApps | Should -Be 'custom'
        $codes.Count | Should -Be 7
    }

    It 'selects a new custom role, built-in contributor, discovered role or explicit custom role ID' {
        foreach ($case in @(
            @{ Mode = 'CreateCustom'; Selection = 'CustomId'; Explicit = 'ignored'; Expected = '' }
            @{ Mode = 'StorageAccountContributor'; Selection = 'CustomId'; Explicit = 'ignored'; Expected = '17d1049b-9a84-46fb-8f53-869881c3d3ab' }
            @{ Mode = 'ExistingCustom'; Selection = '/subscriptions/sub/providers/Microsoft.Authorization/roleDefinitions/role'; Explicit = ''; Expected = '/subscriptions/sub/providers/Microsoft.Authorization/roleDefinitions/role' }
            @{ Mode = 'ExistingCustom'; Selection = 'CustomId'; Explicit = '/subscriptions/other/providers/Microsoft.Authorization/roleDefinitions/role'; Expected = '/subscriptions/other/providers/Microsoft.Authorization/roleDefinitions/role' }
        )) {
            $state = @{}
            Set-CuiValue $state "steps('quotaConfig').quotaRoleMode" $case.Mode
            Set-CuiValue $state "steps('quotaConfig').existingQuotaRole" $case.Selection
            Set-CuiValue $state "steps('quotaConfig').existingQuotaRoleId" $case.Explicit
            Invoke-CuiExpression $quotaForm.view.outputs.parameters.existingStorageQuotaManagerRoleDefinitionId $state | Should -Be $case.Expected
        }
    }

    It 'gates custom-role ID requiredness and discards stale name overrides when reusing roles' {
        $quotaConfig = $quotaForm.view.properties.steps | Where-Object name -eq 'quotaConfig'
        $idControl = $quotaConfig.elements | Where-Object name -eq 'existingQuotaRoleId'
        $state = @{}
        Set-CuiValue $state "steps('quotaConfig').quotaRoleMode" 'ExistingCustom'
        Set-CuiValue $state "steps('quotaConfig').existingQuotaRole" 'CustomId'
        Set-CuiValue $state "steps('quotaConfig').storageQuotaManagerRoleNameOverride" 'stale-role-name'
        Invoke-CuiExpression $idControl.constraints.required $state | Should -BeTrue
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.storageQuotaManagerRoleNameOverride $state | Should -Be ''
        Set-CuiValue $state "steps('quotaConfig').quotaRoleMode" 'CreateCustom'
        Invoke-CuiExpression $idControl.constraints.required $state | Should -BeFalse
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.storageQuotaManagerRoleNameOverride $state | Should -Be 'stale-role-name'
    }

    It 'offers explicit IDs when role inventory is absent and includes discovered custom roles when available' {
        $quotaConfig = $quotaForm.view.properties.steps | Where-Object name -eq 'quotaConfig'
        $selector = $quotaConfig.elements | Where-Object name -eq 'existingQuotaRole'
        $selector.constraints.allowedValues | Should -Not -Match 'concat\(parse\('
        $state = @{}
        $choices = Invoke-CuiExpression $selector.constraints.allowedValues $state
        $choices.Count | Should -Be 1
        $choices[0].value | Should -Be 'CustomId'
        foreach ($roles in @(
            @{ Items = @() }
            @{ Items = @(@{ label = 'My Role'; value = 'role-id' }) }
            @{ Items = @(@{ label = 'Quoted "role"\name'; value = 'role-id' }, @{ label = 'Other role'; value = 'other-id' }) }
        )) {
            Set-CuiValue $state "steps('quotaConfig').quotaRolesApi.transformed.roles" $roles.Items
            $choices = Invoke-CuiExpression $selector.constraints.allowedValues $state
            $choices.Count | Should -Be (1 + $roles.Items.Count)
            $choices[0].label | Should -Be $selector.defaultValue
            for ($roleIndex = 0; $roleIndex -lt $roles.Items.Count; $roleIndex++) {
                $choices[$roleIndex + 1].label | Should -Be $roles.Items[$roleIndex].label
                $choices[$roleIndex + 1].value | Should -Be $roles.Items[$roleIndex].value
            }
        }
    }

    It 'preserves numeric workbook snapshots using Information traces excluded from sampling' {
        $appSettings = $quotaTemplate.resources.functionApp.properties.parameters.functionAppAppSettings.value
        ($appSettings | Where-Object name -eq 'AzureFunctionsJobHost__logging__applicationInsights__samplingSettings__excludedTypes').value | Should -Be 'Trace;Request;Exception'
        foreach ($category in @('Function', 'Worker')) {
            ($appSettings | Where-Object name -eq "AzureFunctionsJobHost__logging__logLevel__$category").value | Should -Be 'Information'
        }
        $quotaTemplate.parameters.enableDetailedLogging.defaultValue | Should -BeTrue
        $state = @{}
        Set-CuiValue $state "steps('monitoring').functionAppMonitoringSection.enableDetailedLogging" $false
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.enableDetailedLogging $state | Should -BeFalse
    }

    It 'queries workspace AppTraces only, without direct Application Insights or duplicate source unions' {
        $workbookQueries.Count | Should -Be 2
        foreach ($query in $workbookQueries) {
            $query | Should -Match '^AppTraces\r?\n\| where TimeGenerated'
            $query | Should -Not -Match '(?i)\bapp\s*\(|\btraces\b|\bunion\b'
        }
    }

    It 'deduplicates usage by share and change deliveries by emitted event identity' {
        $workbookQueries[0] | Should -Match '\| summarize arg_max\(ObservedAt, \*\) by ShareId'
        $workbookQueries[1] | Should -Match 'ObservedAt = todatetime\(Sqm.TimestampUtc\), RunId = tostring\(Sqm.RunId\)'
        $workbookQueries[1] | Should -Match 'ShareId = tostring\(Sqm.ShareResourceId\)'
        $workbookQueries[1] | Should -Match '\| summarize arg_max\(TimeGenerated, \*\) by RunId, ShareId, ObservedAt\r?\n\| project'
    }

    It 'deploys the workbook in the hosting RG only with a workspace and exposes discovery outputs' {
        $quotaTemplate.parameters.deployWorkbook.defaultValue | Should -BeTrue
        $quotaTemplate.resources.workbook.resourceGroup | Should -Be "[parameters('functionAppResourceGroupName')]"
        $quotaTemplate.resources.workbook.condition | Should -Match 'deployWorkbook.*logAnalyticsWorkspaceResourceId'
        $quotaTemplate.resources.workbook.properties.parameters.tags.value | Should -Match 'Microsoft.Insights/workbooks'
        $quotaTemplate.outputs.workbookId.value | Should -Match 'deployWorkbook.*logAnalyticsWorkspaceResourceId'
        $quotaTemplate.outputs.workbookUrl.value | Should -Match 'environment\(\).portal'
        $workbookSource | Should -Match "sourceId: logAnalyticsWorkspaceResourceId"
        $workbookSource | Should -Match 'displayName:.*Storage Quota Manager - Quota and Usage.*\$\{functionAppName\}'
        $state = @{}
        foreach ($case in @(@{ Monitoring = $true; Workbook = $true; Expected = $true }, @{ Monitoring = $true; Workbook = $false; Expected = $false }, @{ Monitoring = $false; Workbook = $true; Expected = $false })) {
            Set-CuiValue $state "steps('monitoring').functionAppMonitoringSection.enableFunctionAppMonitoring" $case.Monitoring
            Set-CuiValue $state "steps('monitoring').functionAppMonitoringSection.deployWorkbook" $case.Workbook
            Invoke-CuiExpression $quotaForm.view.outputs.parameters.deployWorkbook $state | Should -Be $case.Expected
        }
    }

    It 'renders workspace-only deduplicated queries with no unresolved deployment placeholders' {
        ($renderedWorkbook | ConvertTo-Json -Depth 100) | Should -Not -Match '__SQM_'
        $renderedWorkbook.fallbackResourceIds[0] | Should -Match '/providers/Microsoft.OperationalInsights/workspaces/logs$'
        $dashboardQueries.Count | Should -Be 6
        foreach ($item in $dashboardQueries) {
            $item.content.queryType | Should -Be 0
            $item.content.resourceType | Should -Be 'microsoft.operationalinsights/workspaces'
            $item.content.crossComponentResources | Should -Be @('{WorkloadWorkspace}')
            $item.content.query | Should -Match '^AppTraces'
            $item.content.query | Should -Match "_ResourceId =~ '/subscriptions/.*/providers/Microsoft.Insights/components/sqm'"
            $item.content.query | Should -Match 'summarize arg_max\(TimeGenerated, \*\) by RunId, EventType, ShareId, ResourceGroupId, ObservedAt'
            $item.content.query | Should -Not -Match '(?i)\bapp\s*\(|\bworkspace\s*\(|\btraces\b|\bunion\b'
        }
    }

    It 'lists all configured RGs before ingestion and supports account drill-down with full IDs' {
        $parameters = ($renderedWorkbook.items | Where-Object name -eq 'filters').content.parameters
        $groups = ($parameters | Where-Object name -eq 'ResourceGroup').jsonData | ConvertFrom-Json
        $groups.Count | Should -Be 3
        $groups[0].value | Should -Be '*'
        $groups[1].value | Should -Not -Be $groups[2].value
        $groups[1].label | Should -Not -Be $groups[2].label
        $accountParameter = $parameters | Where-Object name -eq 'Account'
        $accountParameter.query | Should -Match "ResourceGroupId =~ '\{ResourceGroup\}'"
        $accountParameter.resourceType | Should -Be 'microsoft.operationalinsights/workspaces'
        foreach ($item in $dashboardQueries) {
            $item.content.query | Should -Match "ResourceGroupId =~ '\{ResourceGroup\}'"
            if ($item.name -ne 'scan-health') {
                $item.content.query | Should -Match "AccountId =~ '\{Account\}'"
            }
        }
    }

    It 'aggregates graphical capacity after latest-share selection and retains freshness and scan failures' {
        $chart = $dashboardQueries | Where-Object name -eq 'capacity-chart'
        $chart.content.visualization | Should -Be 'barchart'
        $chart.content.query | Should -Match 'arg_max\(ObservedAt, \*\) by ShareId\r?\n\| summarize QuotaGiB = sum'
        $trend = $dashboardQueries | Where-Object name -eq 'usage-trend'
        $trend.content.visualization | Should -Be 'timechart'
        $trend.content.query | Should -Match 'arg_max\(ObservedAt, \*\) by ShareId, Bucket'
        $shares = $dashboardQueries | Where-Object name -eq 'share-details'
        $shares.content.query | Should -Match 'Sqm.Sku'
        $shares.content.query | Should -Match 'IsStale = ObservedAt < ago\(1h\)'
        ($dashboardQueries | Where-Object name -eq 'scan-health').content.query | Should -Match 'ResourceGroupError.*RunStarted.*RunCompleted'
    }

    It 'generates frequency, hour, day and offset timer schedules' {
        $quotaForm.view.outputs.parameters.timerSchedule | Should -Not -Match '\bjoin\s*\('
        foreach ($case in @(
            @{ Frequency = 15; Offset = 0; Hours = @(); Days = @(); Expected = '0 0,15,30,45 * * * *' }
            @{ Frequency = 15; Offset = 0; Hours = @(0..23 | ForEach-Object { "$_" }); Days = @(0..6 | ForEach-Object { "$_" }); Expected = '0 0,15,30,45 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23 * * 0,1,2,3,4,5,6' }
            @{ Frequency = 15; Offset = 29; Hours = @('8', '9'); Days = @('1', '2'); Expected = '0 29,44,59,14 8,9 * * 1,2' }
            @{ Frequency = 30; Offset = 15; Hours = @(); Days = @(); Expected = '0 15,45 * * * *' }
            @{ Frequency = 60; Offset = 10; Hours = @('8'); Days = @('1'); Expected = '0 10 8 * * 1' }
        )) {
            $state = @{}
            Set-CuiValue $state "steps('quotaConfig').scheduleFrequencyMinutes" $case.Frequency
            Set-CuiValue $state "steps('quotaConfig').scheduleMinuteOffset" $case.Offset
            Set-CuiValue $state "steps('quotaConfig').scheduleHours" $case.Hours
            Set-CuiValue $state "steps('quotaConfig').scheduleDaysOfWeek" $case.Days
            Invoke-CuiExpression $quotaForm.view.outputs.parameters.timerSchedule $state | Should -Be $case.Expected
        }
    }

    It 'selects system or user-assigned identities without Graph dependencies' {
        $state = @{}
        Set-CuiValue $state "steps('quotaConfig').identityType" 'SystemAssigned'
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.storageQuotaManagerUserAssignedIdentityResourceId $state | Should -Be ''
        Set-CuiValue $state "steps('quotaConfig').identityType" 'UserAssigned'
        Set-CuiValue $state "steps('quotaConfig').storageQuotaManagerUserAssignedIdentity" 'identity-id'
        Invoke-CuiExpression $quotaForm.view.outputs.parameters.storageQuotaManagerUserAssignedIdentityResourceId $state | Should -Be 'identity-id'
    }

    It 'embeds code and host configuration with the native timer trigger' {
        $codeTemplate = $quotaTemplate.resources.functionCode.properties.template
        $codeTemplate.variables.triggerBinding.type | Should -Be 'timerTrigger'
        $codeTemplate.resources[0].properties.config.bindings[0] | Should -Be "[variables('triggerBinding')]"
        $quotaTemplate.resources.functionCode.properties.parameters.schedule.value | Should -Be '%TimerSchedule%'
        $scriptBinding = $quotaTemplate.resources.functionCode.properties.parameters.files.value.'run.ps1'
        $scriptVariable = [regex]::Match($scriptBinding, "variables\('([^']+)'\)").Groups[1].Value
        $quotaTemplate.variables.$scriptVariable | Should -Be ([IO.File]::ReadAllText($runbookPath))
        $quotaTemplate.resources.functionApp.properties.parameters.enableQueueStorage.value | Should -BeFalse
        $quotaTemplate.resources.functionApp.properties.parameters.enableTableStorage.value | Should -BeFalse
        $quotaTemplate.resources.functionApp.properties.parameters.enableFunctionAppDiagnosticSettings.value | Should -BeFalse
    }
}

AfterAll {
    foreach ($environmentName in $environmentNames) {
        [Environment]::SetEnvironmentVariable($environmentName, $savedEnvironment[$environmentName])
    }
}
}
