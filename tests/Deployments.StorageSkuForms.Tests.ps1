BeforeDiscovery {
    $cases = @(
        @{ Name = 'Standard'; Folder = 'hostpools'; Step = 'userProfiles'; Section = 'azureFiles'; Quota = 'storageShareSize'; InheritLabel = 'Inherit Profile'; Standard = $true }
        @{ Name = 'Automated'; Folder = 'automatedHostPools'; Step = 'profiles'; Section = 'storage'; Quota = 'shareSizeInGB'; InheritLabel = 'Inherit Profile redundancy'; Standard = $false }
    )
}

Describe 'Host-pool Storage SKU availability: <Name>' -ForEach $cases {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw |
            ConvertFrom-Json -AsHashtable
        $profiles = $form.view.properties.steps | Where-Object name -eq $Step
        $api = $profiles.elements | Where-Object name -eq 'storageSkusApi'
        $warning = $profiles.elements | Where-Object name -eq 'storageSkuAvailabilityWarning'
        $controls = ($profiles.elements | Where-Object name -eq $Section).elements
        $profile = $controls | Where-Object name -eq 'storageRedundancy'
        $office = $controls | Where-Object name -eq 'officeStorageRedundancy'
        $profileRule = ($controls | Where-Object name -eq $Quota).constraints.validations[-1]
        $officeRule = ($controls | Where-Object name -eq 'officeShareSizeInGB').constraints.validations[-1]

        function Invoke-SkuExpression {
            param([string]$Expression)
            $evaluationSteps = $steps
            if ($Standard) {
                $files = if ($null -ne $steps.profiles.storage) { $steps.profiles.storage.Clone() } else { @{} }
                $files.storageSku = $steps.profiles.storage.profileStorageTier
                $evaluationSteps = @{
                    controlPlane = @{ hostPool = @{ type = $steps.controlPlane.hostPool.type } }
                    hosts = @{
                        scope = @{ subscription = $steps.basics.subscription; location = $steps.hosts.location }
                        availability = @{ availability = $steps.hosts.availability.option }
                    }
                    userProfiles = @{
                        profileSolution = $steps.profiles.profileSolution
                        deployStorage = $steps.profiles.deployStorage
                        storageService = $steps.profiles.storage.service
                        fslogixContainerType = $steps.profiles.storage.containerType
                        storageSkusApi = $steps.profiles.storageSkusApi
                        azureFiles = $files
                    }
                }
            }
            Invoke-CuiExpression $Expression $evaluationSteps -PortalLambdaScope
        }
    }
    BeforeEach {
        $skus = foreach ($tier in @('Standard', 'Premium')) {
            foreach ($billing in @('Legacy', 'ProvisionedV2')) {
                foreach ($redundancy in @('LRS', 'ZRS')) {
                    $version = if ($billing -eq 'ProvisionedV2') { 'V2' } else { '' }
                    @{
                        name = "${tier}${version}_$redundancy"
                        kind = $(if ($version -or $tier -eq 'Premium') { 'FileStorage' } else { 'StorageV2' })
                        locations = @('eastus')
                        restrictions = @()
                    }
                }
            }
        }
        $steps = @{
            basics = @{ subscription = @{ id = '/subscriptions/test'; subscriptionId = 'test' } }
            controlPlane = @{ controlPlaneLocation = @{ name = 'westus' }; hostPool = @{ type = 'Pooled' } }
            hosts = @{ location = @{ name = 'eastus' }; availability = @{ option = 'AvailabilityZones' } }
            profiles = @{
                profileSolution = 'FSLogix'
                deployStorage = $true
                storageSkusApi = @{ transformed = @{ skus = @($skus) } }
                storage = @{
                    service = 'AzureFiles'
                    profileStorageTier = 'Premium'
                    profileStorageBillingModel = 'ProvisionedV2'
                    storageRedundancy = 'ZoneRedundant'
                    officeStorageTier = 'Inherit'
                    officeStorageBillingModel = 'Inherit'
                    officeStorageRedundancy = 'Inherit'
                    containerType = 'ProfileOfficeContainer'
                }
            }
        }
    }

    It 'gates the read-only inventory request on subscription, host region, FSLogix, and new Azure Files' {
        $api.request.method | Should -Be 'GET'
        $api.request.transforms.skus | Should -Match "resourceType == 'storageAccounts'"
        $api.request.transforms.skus | Should -Match "kind == 'StorageV2'"
        $api.request.transforms.skus | Should -Match "kind == 'FileStorage'"
        Invoke-SkuExpression $api.condition | Should -BeTrue
        Invoke-SkuExpression $api.request.path | Should -Be '/subscriptions/test/providers/Microsoft.Storage/skus?api-version=2021-09-01'
        foreach ($path in @(
            "steps('basics').subscription.id", "steps('hosts').location.name",
            "steps('profiles').profileSolution", "steps('profiles').deployStorage",
            "steps('profiles').storage.service"
        )) {
            $original = Invoke-CuiExpression "[$path]" $steps -PortalLambdaScope
            Set-CuiValue $steps $path $null
            Invoke-SkuExpression $api.condition | Should -BeFalse
            (Invoke-SkuExpression $api.request.path).Length | Should -BeGreaterThan 0
            Set-CuiValue $steps $path $original
        }
        $steps.profiles.storage.service = 'AzureNetAppFiles'
        Invoke-SkuExpression $api.condition | Should -BeFalse
    }

    It 'checks all Legacy/v2 tiers and keeps AZ defaults and supported Office inheritance' {
        foreach ($tier in @('Standard', 'Premium')) {
            foreach ($billing in @('Legacy', 'ProvisionedV2')) {
                $steps.profiles.storage.profileStorageTier = $tier
                $steps.profiles.storage.profileStorageBillingModel = $billing
                $choices = Invoke-SkuExpression $profile.constraints.allowedValues
                $choices.value | Should -Be @('', 'LocallyRedundant', 'ZoneRedundant')
                $default = Invoke-SkuExpression $profile.defaultValue
                $default | Should -Be 'Zone Redundant'
                $default | Should -BeIn $choices.label
                Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
                $choices = Invoke-SkuExpression $office.constraints.allowedValues
                $choices.value | Should -Be @('', 'Inherit', 'LocallyRedundant', 'ZoneRedundant')
                Invoke-SkuExpression $office.defaultValue | Should -Be $InheritLabel
                Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
                $steps.hosts.availability.option = 'AvailabilitySet'
                Invoke-SkuExpression $profile.defaultValue | Should -Be 'Locally Redundant'
                $steps.hosts.availability.option = 'AvailabilityZones'
            }
        }
    }

    It 'filters wrong account kinds and blocks stale selections instead of switching billing' {
        ($skus | Where-Object name -eq 'PremiumV2_ZRS').kind = 'StorageV2'
        $choices = Invoke-SkuExpression $profile.constraints.allowedValues
        $choices.value | Should -Be @('', 'LocallyRedundant')
        Invoke-SkuExpression $profile.defaultValue | Should -Be 'Locally Redundant'
        Invoke-SkuExpression $profileRule.isValid | Should -BeFalse
        Invoke-SkuExpression $officeRule.isValid | Should -BeFalse
        $choices = Invoke-SkuExpression $office.constraints.allowedValues
        $choices.value | Should -Be @('', 'LocallyRedundant')
        Invoke-SkuExpression $office.defaultValue | Should -Be 'Select an available SKU'
        $steps.profiles.storage.profileStorageBillingModel | Should -Be 'ProvisionedV2'
    }

    It 'resolves independent Office tier, billing, and inherited redundancy against the Office SKU' {
        $steps.profiles.storage.officeStorageTier = 'Standard'
        $steps.profiles.storage.officeStorageBillingModel = 'Legacy'
        ($skus | Where-Object name -eq 'Standard_ZRS').locations = @('westus')
        Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
        Invoke-SkuExpression $officeRule.isValid | Should -BeFalse
        $choices = Invoke-SkuExpression $office.constraints.allowedValues
        $choices.value | Should -Be @('', 'LocallyRedundant')
        $steps.profiles.storage.officeStorageRedundancy = 'LocallyRedundant'
        Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
        $steps.profiles.storage.containerType = 'ProfileContainer'
        $steps.profiles.storage.officeStorageRedundancy = 'ZoneRedundant'
        Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
    }

    It 'honors target-region restrictions, including lowercase types and unspecified locations' {
        Invoke-CuiExpression "[toLower('Location')]" @{} | Should -Be 'location'
        { Invoke-CuiExpression "[toLower(steps('missing').value)]" @{} } |
            Should -Throw '*toLower requires a string value*'
        $sku = $skus | Where-Object name -eq 'PremiumV2_ZRS'
        foreach ($type in @('Location', 'location')) {
            foreach ($locations in @(@('eastus'), @('westus'), @())) {
                $sku.restrictions = @(@{ type = $type; values = $locations; reasonCode = 'NotAvailableForSubscription' })
                $blocked = @($locations).Count -eq 0 -or 'eastus' -in $locations
                Invoke-SkuExpression $profileRule.isValid | Should -Be (-not $blocked)
                $choices = Invoke-SkuExpression $profile.constraints.allowedValues
                @($choices | Where-Object value -eq 'ZoneRedundant').Count | Should -Be ([int](-not $blocked))
            }
        }
    }

    It 'uses the host region rather than the AVD control-plane region' {
        Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
        $steps.hosts.location.name = 'westus'
        Invoke-SkuExpression $profileRule.isValid | Should -BeFalse
        $choices = Invoke-SkuExpression $profile.constraints.allowedValues
        $choices.value | Should -Be ''
        Invoke-SkuExpression $profile.defaultValue | Should -Be 'Select an available SKU'
    }

    It 'handles failed, loading, and empty inventory without a Legacy fallback or a validation textbox' {
        foreach ($response in @($null, @{}, @{ transformed = @{} }, @{ transformed = @{ skus = @() } })) {
            $steps.profiles.storageSkusApi = $response
            if ($null -ne $response -and $null -ne $response.transformed -and
                $response.transformed.ContainsKey('skus')) {
                $choices = Invoke-SkuExpression $profile.constraints.allowedValues
                $choices.value | Should -Be ''
            }
            $profile.constraints.required | Should -BeTrue
            Invoke-SkuExpression $profile.defaultValue | Should -Be 'Select an available SKU'
            Invoke-SkuExpression $profileRule.isValid | Should -BeFalse
            Invoke-SkuExpression $officeRule.isValid | Should -BeFalse
            $steps.profiles.storage.storageRedundancy = ''
            $steps.profiles.storage.officeStorageRedundancy = ''
            Invoke-SkuExpression $warning.visible | Should -BeTrue
            $steps.profiles.storage.profileStorageBillingModel | Should -Be 'ProvisionedV2'
        }
        $controls.name | Should -Not -Contain 'provisionedV2SkuValidation'
        $profile.constraints.ContainsKey('validations') | Should -BeFalse
        $office.constraints.ContainsKey('validations') | Should -BeFalse
    }

    It 'bypasses Azure Files inventory for existing storage, ANF, and cold controls' {
        foreach ($deployment in @($false, $null)) {
            $steps.profiles.deployStorage = $deployment
            $steps.profiles.storageSkusApi = $null
            Invoke-SkuExpression $api.condition | Should -BeFalse
            Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
            Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
            Invoke-SkuExpression $warning.visible | Should -BeFalse
        }
        $steps.profiles.deployStorage = $true
        $steps.profiles.storage.service = 'AzureNetAppFiles'
        Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
        Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
        $steps = @{}
        Invoke-SkuExpression $api.condition | Should -BeFalse
        Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
        Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
    }

    It 'bypasses SKU checks for a standard personal host pool with hidden FSLogix selections' {
        $steps.controlPlane.hostPool.type = 'Personal'
        Invoke-SkuExpression $api.condition | Should -Be (-not $Standard)
        if ($Standard) {
            Invoke-SkuExpression $profileRule.isValid | Should -BeTrue
            Invoke-SkuExpression $officeRule.isValid | Should -BeTrue
            Invoke-SkuExpression $warning.visible | Should -BeFalse
        }
    }
}
