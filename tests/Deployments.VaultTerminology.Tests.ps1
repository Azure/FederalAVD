BeforeDiscovery {
    $formCases = @(
        @{ Folder = 'hostpools'; Entry = 'hostpool' }
        @{ Folder = 'automatedHostPools'; Entry = 'automatedHostPool' }
        @{ Folder = 'sharedServices'; Entry = 'sharedServices' }
        @{ Folder = 'add-ons\fslogixStorage'; Entry = 'main' }
    )
}

Describe 'Vault and private DNS terminology in <Folder>' -ForEach $formCases {
    BeforeAll {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $directory = Join-Path $repoRoot "deployments\$Folder"
        $form = Get-Content (Join-Path $directory 'uiFormDefinition.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $template = Get-Content (Join-Path $directory "$Entry.json") -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        function Get-TerminologyControls($Elements) {
            foreach ($element in $Elements) {
                $element
                if ($element.elements) { Get-TerminologyControls $element.elements }
            }
        }
        $controls = @(Get-TerminologyControls @($form.view.properties.steps | ForEach-Object { $_.elements }))
        $dnsDefinitions = @(
            @{ Names = @('filePrivateDnsZone'); Label = 'Storage account (file)'; Commercial = 'privatelink.file.core.windows.net'; Government = 'privatelink.file.core.usgovcloudapi.net' }
            @{ Names = @('vaultPrivateDnsZone', 'keyVaultPrivateDnsZone'); Label = 'Azure Key Vault (vault)'; Commercial = 'privatelink.vaultcore.azure.net'; Government = 'privatelink.vaultcore.usgovcloudapi.net' }
            @{ Names = @('backupPrivateDnsZone', 'azureBackupPrivateDnsZone'); Label = 'Azure Backup (AzureBackup)'; Commercial = 'privatelink.{regionCode}.backup.windowsazure.com'; Government = 'privatelink.{regionCode}.backup.windowsazure.us' }
            @{ Names = @('blobPrivateDnsZone', 'azureBlobPrivateDnsZone'); Label = 'Storage account (blob)'; Commercial = 'privatelink.blob.core.windows.net'; Government = 'privatelink.blob.core.usgovcloudapi.net' }
            @{ Names = @('queuePrivateDnsZone', 'azureQueuePrivateDnsZone'); Label = 'Storage account (queue)'; Commercial = 'privatelink.queue.core.windows.net'; Government = 'privatelink.queue.core.usgovcloudapi.net' }
            @{ Names = @('wvdPrivateLinkDnsZone', 'avdPrivateDnsZone'); Label = 'Azure Virtual Desktop (connection / feed)'; Commercial = 'privatelink.wvd.microsoft.com'; Government = 'privatelink.wvd.azure.us' }
            @{ Names = @('feedPrivateDnsZone'); Label = 'Azure Virtual Desktop (feed)'; Commercial = 'privatelink.wvd.microsoft.com'; Government = 'privatelink.wvd.azure.us' }
            @{ Names = @('globalFeedPrivateDnsZone', 'globalPrivateDnsZone'); Label = 'Azure Virtual Desktop (global)'; Commercial = 'privatelink-global.wvd.microsoft.com'; Government = 'privatelink-global.wvd.azure.us' }
        )
    }

    It 'calls backup resources Recovery Services vaults, not generic Backup vaults' {
        ($form | ConvertTo-Json -Depth 100 -Compress) | Should -Not -Match '\bbackup vaults?\b|\brecovery service vaults?\b'
    }

    It 'explicitly distinguishes Recovery Services vaults from Key Vaults' {
        $copy = foreach ($control in $controls) {
            $control.toolTip
            if ($control.options.text) { $control.options.text }
        }
        @($copy | Where-Object { $_ -match 'Recovery Services vault.*(?:not a Key Vault|Key Vaults.*separate|Key Vaults store keys)' }).Count |
            Should -BeGreaterThan 0
    }

    It 'keeps selectors labelled for their actual Azure resource type' {
        foreach ($control in $controls | Where-Object resourceType -eq 'Microsoft.RecoveryServices/vaults') {
            $control.label | Should -Match 'Recovery Services Vault'
        }
        foreach ($control in $controls | Where-Object resourceType -eq 'Microsoft.KeyVault/vaults') {
            $control.label | Should -Match 'Key Vault'
        }
    }

    It 'uses documented DNS service/subresource names and cloud-specific examples' {
        # https://learn.microsoft.com/azure/private-link/private-endpoint-dns
        $checked = 0
        foreach ($definition in $dnsDefinitions) {
            foreach ($control in $controls | Where-Object { $_.name -in $definition.Names }) {
                $control.label | Should -BeExactly $definition.Label
                $control.toolTip | Should -Match ([regex]::Escape($definition.Commercial))
                $control.toolTip | Should -Match ([regex]::Escape($definition.Government))
                $control.constraints.allowedValues | Should -Match '\bzone\.id\b'
                $checked++
            }
        }
        $checked | Should -BeGreaterOrEqual 4
    }

    It 'continues exporting only existing deployment parameters' {
        foreach ($name in $form.view.outputs.parameters.Keys) {
            $template.parameters.ContainsKey($name) | Should -BeTrue -Because "$name must remain a valid entry parameter"
        }
    }
}
