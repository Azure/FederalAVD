BeforeDiscovery {
    $formCases = @(
        @{ Folder = 'hostpools'; Standard = $true }
        @{ Folder = 'automatedHostPools'; Standard = $false }
    )
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'UiFormTestHelpers.ps1')
}

Describe 'Host-pool Profile backup form: <Folder>' -ForEach $formCases {
    BeforeAll {
        $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw |
            ConvertFrom-Json -AsHashtable
        $stepsInForm = $form.view.properties.steps
        $operations = $stepsInForm | Where-Object name -eq 'operationsAndMonitoring'
        $backup = $operations.elements | Where-Object name -eq 'backup'
        $outputs = $form.view.outputs.parameters
        $toggleName = if ($Standard) { 'recoveryServices' } else { 'registerBackup' }
        $outputName = if ($Standard) { 'recoveryServices' } else { 'enableFSLogixBackup' }
    }

    Context 'Profile storage outputs' {
        BeforeAll {
            $form = Get-Content (Join-Path $repoRoot "deployments\$Folder\uiFormDefinition.json") -Raw |
                ConvertFrom-Json -AsHashtable
            $outputs = $form.view.outputs.parameters
            $bindings = if ($Standard) {
                @(
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingLocalProfileStorageAccountResourceIds'; Control = 'existingLocalStorageAccounts' }
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingRemoteProfileStorageAccountResourceIds'; Control = 'existingRemoteStorageAccounts' }
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingLocalOfficeStorageAccountResourceIds'; Control = 'existingLocalOfficeStorageAccounts' }
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingRemoteOfficeStorageAccountResourceIds'; Control = 'existingRemoteOfficeStorageAccounts' }
                    @{ Service = 'AzureNetAppFiles'; Output = 'fslogixExistingLocalNetAppVolumeResourceIds'; Control = 'localVolumes' }
                    @{ Service = 'AzureNetAppFiles'; Output = 'fslogixExistingRemoteNetAppVolumeResourceIds'; Control = 'remoteVolumes' }
                )
            } else {
                @(
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingLocalProfileStorageAccountResourceIds'; Control = 'localStorageAccounts' }
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingRemoteProfileStorageAccountResourceIds'; Control = 'remoteStorageAccounts' }
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingLocalOfficeStorageAccountResourceIds'; Control = 'localOfficeStorageAccounts' }
                    @{ Service = 'AzureFiles'; Output = 'fslogixExistingRemoteOfficeStorageAccountResourceIds'; Control = 'remoteOfficeStorageAccounts' }
                    @{ Service = 'AzureNetAppFiles'; Output = 'fslogixExistingLocalNetAppVolumeResourceIds'; Control = 'localNetAppVolumes' }
                    @{ Service = 'AzureNetAppFiles'; Output = 'fslogixExistingRemoteNetAppVolumeResourceIds'; Control = 'remoteNetAppVolumes' }
                )
            }
        }

        BeforeEach {
            $selections = @{}
            $state = if ($Standard) {
                @{ userProfiles = @{
                    configureSessionHosts = $true; deployStorage = $false
                    fslogixContainerType = 'CloudCacheProfileOfficeContainer'
                    storageService = 'AzureFiles'; azureFiles = $selections; azureNetAppFiles = $selections
                } }
            } else {
                @{ profiles = @{
                    configureSessionHosts = $true; deployStorage = $false
                    storage = @{ containerType = 'CloudCacheProfileOfficeContainer'; service = 'AzureFiles' }
                    existingStorage = $selections
                } }
            }
        }

        It 'emits arrays for uninitialized, empty, and populated selections in their original order' {
            foreach ($binding in $bindings) {
                if ($Standard) { $state.userProfiles.storageService = $binding.Service }
                else { $state.profiles.storage.service = $binding.Service }
                foreach ($emptyValue in @($null, '', @())) {
                    $selections[$binding.Control] = $emptyValue
                    $result = Invoke-CuiExpression $outputs[$binding.Output] $state
                    ($result -is [array]) | Should -BeTrue -Because $binding.Output
                    $result.Count | Should -Be 0 -Because $binding.Output
                }
                $selections[$binding.Control] = @('/resource/first', '/resource/second')
                $result = Invoke-CuiExpression $outputs[$binding.Output] $state
                ($result -is [array]) | Should -BeTrue -Because $binding.Output
                ($result -join ',') | Should -Be '/resource/first,/resource/second' -Because $binding.Output
            }
        }

        It 'clears storage selections when session-host configuration is disabled' {
            foreach ($binding in $bindings) {
                $selections[$binding.Control] = @('/resource/first')
                if ($Standard) {
                    $state.userProfiles.storageService = $binding.Service
                    $state.userProfiles.configureSessionHosts = $false
                } else {
                    $state.profiles.storage.service = $binding.Service
                    $state.profiles.configureSessionHosts = $false
                }
                $result = Invoke-CuiExpression $outputs[$binding.Output] $state
                ($result -is [array]) | Should -BeTrue -Because $binding.Output
                $result.Count | Should -Be 0 -Because $binding.Output
            }
        }

        It 'excludes stale selections after storage, layout, and deployment transitions' {
            foreach ($binding in $bindings) {
                $selections[$binding.Control] = @('/resource/first')
                $local = $binding.Output -like '*Local*'
                $office = $binding.Output -like '*Office*'
                $transitions = @('other-service')
                if ($local) { $transitions += 'new-storage' }
                else { $transitions += 'no-cloud-cache' }
                if ($office) { $transitions += 'no-office' }
                foreach ($transition in $transitions) {
                    $service = if ($transition -eq 'other-service') {
                        if ($binding.Service -eq 'AzureFiles') { 'AzureNetAppFiles' } else { 'AzureFiles' }
                    } else { $binding.Service }
                    $container = if ($transition -eq 'no-cloud-cache') { 'ProfileOfficeContainer' }
                    elseif ($transition -eq 'no-office') { 'CloudCacheProfileContainer' }
                    else { 'CloudCacheProfileOfficeContainer' }
                    if ($Standard) {
                        $state.userProfiles.storageService = $service
                        $state.userProfiles.fslogixContainerType = $container
                        $state.userProfiles.deployStorage = $transition -eq 'new-storage'
                    } else {
                        $state.profiles.storage.service = $service
                        $state.profiles.storage.containerType = $container
                        $state.profiles.deployStorage = $transition -eq 'new-storage'
                    }
                    $result = Invoke-CuiExpression $outputs[$binding.Output] $state
                    ($result -is [array]) | Should -BeTrue -Because "$($binding.Output), $transition"
                    $result.Count | Should -Be 0 -Because "$($binding.Output), $transition"
                }
            }
        }

        It 'wraps standard Profile-only NetApp selections as one-element arrays' {
            if (-not $Standard) { return }
            $state.userProfiles.storageService = 'AzureNetAppFiles'
            $state.userProfiles.fslogixContainerType = 'CloudCacheProfileContainer'
            foreach ($binding in $bindings | Where-Object Service -eq 'AzureNetAppFiles') {
                $selections[$binding.Control] = '/resource/profile'
                $result = Invoke-CuiExpression $outputs[$binding.Output] $state
                ($result -is [array]) | Should -BeTrue -Because $binding.Output
                $result.Count | Should -Be 1 -Because $binding.Output
                $result[0] | Should -Be '/resource/profile' -Because $binding.Output
            }
        }
    }

    BeforeEach {
        $state = @{
            controlPlane = @{ hostPool = @{ type = 'Pooled' } }
            userProfiles = @{ profileSolution = 'FSLogix'; deployStorage = $true; storageService = 'AzureFiles' }
            profiles = @{ profileSolution = 'FSLogix'; deployStorage = $true; storage = @{ service = 'AzureFiles' } }
            operationsAndMonitoring = @{ backup = @{
                recoveryServices = $true; registerBackup = $true; useExistingRecoveryServicesVault = $false
                recoveryServicesVault = if ($Standard) { '/vault/existing' } else { @{ id = '/vault/existing' } }
                filesBackupPolicyName = 'custompolicy'; backupRetentionDays = 45
            } }
        }
    }

    It 'places the enabled-by-default backup on Operations before Zero Trust' {
        ($backup.elements | Where-Object name -eq $toggleName).defaultValue | Should -BeTrue
        $names = @($stepsInForm.name)
        [array]::IndexOf($names, 'operationsAndMonitoring') | Should -BeLessThan ([array]::IndexOf($names, 'zeroTrust'))
        Invoke-CuiExpression $backup.visible $state | Should -BeTrue
        Invoke-CuiExpression $outputs[$outputName] $state | Should -BeTrue
        Invoke-CuiExpression $outputs.existingFilesBackupPolicyName $state | Should -Be 'custompolicy'
        Invoke-CuiExpression $outputs.existingFilesBackupVaultResourceId $state | Should -Be ''
        Invoke-CuiExpression $outputs.backupRetentionDays $state | Should -Be 45
    }

    It 'supports opting out and adopting an existing vault and policy' {
        $state.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        Invoke-CuiExpression $outputs.existingFilesBackupVaultResourceId $state | Should -Be '/vault/existing'
        Invoke-CuiExpression $outputs.existingFilesBackupPolicyName $state | Should -Be 'custompolicy'
        Invoke-CuiExpression $outputs.backupRetentionDays $state | Should -Be 30
        $state.operationsAndMonitoring.backup[$toggleName] = $false
        Invoke-CuiExpression $outputs[$outputName] $state | Should -BeFalse
        Invoke-CuiExpression $outputs.existingFilesBackupVaultResourceId $state | Should -Be ''
        Invoke-CuiExpression $outputs.existingFilesBackupPolicyName $state | Should -Be 'filesharepolicy'
    }

    It 'ignores stale selections when Profile storage is ineligible' {
        $state.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        foreach ($transition in @('other', 'existing', 'netapp')) {
            $state.userProfiles.profileSolution = if ($transition -eq 'other') { 'Other' } else { 'FSLogix' }
            $state.profiles.profileSolution = $state.userProfiles.profileSolution
            $state.userProfiles.deployStorage = $transition -ne 'existing'
            $state.profiles.deployStorage = $state.userProfiles.deployStorage
            $state.userProfiles.storageService = if ($transition -eq 'netapp') { 'AzureNetAppFiles' } else { 'AzureFiles' }
            $state.profiles.storage.service = $state.userProfiles.storageService
            Invoke-CuiExpression $backup.visible $state | Should -BeFalse
            Invoke-CuiExpression $outputs[$outputName] $state | Should -BeFalse
            Invoke-CuiExpression $outputs.existingFilesBackupVaultResourceId $state | Should -Be ''
            Invoke-CuiExpression $outputs.existingFilesBackupPolicyName $state | Should -Be 'filesharepolicy'
        }
    }

    It 'keeps personal VM backup independent from Profile storage in the standard form' {
        if (-not $Standard) { return }
        $state.controlPlane.hostPool.type = 'Personal'
        $state.userProfiles.profileSolution = 'Other'
        $state.userProfiles.deployStorage = $false
        Invoke-CuiExpression $backup.visible $state | Should -BeTrue
        Invoke-CuiExpression $outputs.recoveryServices $state | Should -BeTrue
        Invoke-CuiExpression $outputs.existingFilesBackupVaultResourceId $state | Should -Be ''
        $state.operationsAndMonitoring.backup.recoveryServices = $false
        Invoke-CuiExpression $outputs.recoveryServices $state | Should -BeFalse
    }

    It 'only requests the standard vault list when the backup choice is active' {
        if (-not $Standard) { return }
        $api = $backup.elements | Where-Object name -eq 'recoveryServicesVaultApi'
        Invoke-CuiExpression $api.condition @{} | Should -BeFalse
        $state.hosts = @{ scope = @{ subscription = @{ subscriptionId = 'subscription' } } }
        $state.operationsAndMonitoring.backup.useExistingRecoveryServicesVault = $true
        Invoke-CuiExpression $api.condition $state | Should -BeTrue
        $state.userProfiles.profileSolution = 'Other'
        Invoke-CuiExpression $api.condition $state | Should -BeFalse
        $state.controlPlane.hostPool.type = 'Personal'
        Invoke-CuiExpression $api.condition $state | Should -BeTrue
        $state.operationsAndMonitoring.backup.recoveryServices = $false
        Invoke-CuiExpression $api.condition $state | Should -BeFalse
    }
}
