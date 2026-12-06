BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
}

Describe 'Existing Key Vault reuse in <Entry>' -ForEach @(
    @{
        Entry = 'add-ons\fslogixStorage\main'
        CredentialsParameter = 'credentialsKeyVaultResourceId'
    }
) {
    BeforeAll {
        $source = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.bicep") -Raw
        $template = Get-Content -LiteralPath (Join-Path $repoRoot "deployments\$Entry.json") -Raw | ConvertFrom-Json
        $idsExpression = [regex]::Match($source, '(?ms)^var existingKeyVaultResourceIds = (union\(.*?^\))').Groups[1].Value
        if (!$idsExpression) {
            throw "Missing deduplicated Key Vault resource IDs in $Entry."
        }
        $vault = '/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/operations/providers/Microsoft.KeyVault/vaults/kv-shared'
        $otherVault = $vault.Replace('kv-shared', 'kv-encryption')
        $otherScope = $vault.Replace('/operations/', '/other-operations/')
        $otherSubscription = $vault.Replace('000000000001', '000000000002')
        $fixture = @"
targetScope = 'local'
func references($CredentialsParameter string, existingEncryptionKeyVaultResourceId string, deployStorageCmk bool) array => $idsExpression
output encodedResults string = base64(string({
  neither: references('', '', true)
  credentialsOnly: references('$vault', '', true)
  encryptionOnly: references('', '$vault', true)
  shared: references('$vault', '$vault', true)
  caseInsensitive: references('$vault', '$($vault.ToUpperInvariant())', true)
  distinct: references('$vault', '$otherVault', true)
  differentScope: references('$vault', '$otherScope', true)
  differentSubscription: references('$vault', '$otherSubscription', true)
  cmkDisabled: references('$vault', '$otherVault', false)
}))
"@
        $fixturePath = Join-Path $TestDrive 'KeyVaultReferences.bicep'
        [IO.File]::WriteAllText($fixturePath, $fixture, [Text.Encoding]::ASCII)
        $results = Invoke-TestNamingVectors -TemplateFile $fixturePath
    }

    It 'declares unique vault identities in the correct role order for <Case>' -TestCases @(
        @{ Case = 'neither'; Count = 0 }
        @{ Case = 'credentialsOnly'; Count = 1 }
        @{ Case = 'encryptionOnly'; Count = 1 }
        @{ Case = 'shared'; Count = 1 }
        @{ Case = 'caseInsensitive'; Count = 1 }
        @{ Case = 'distinct'; Count = 2 }
        @{ Case = 'differentScope'; Count = 2 }
        @{ Case = 'differentSubscription'; Count = 2 }
        @{ Case = 'cmkDisabled'; Count = 1 }
    ) {
        param($Case, $Count)
        $ids = $results.$Case.value
        $expectedCount = if ($Case -eq 'cmkDisabled' -and $Entry -eq 'hostpools\hostpool') { 2 } else { $Count }
        $ids.Count | Should -Be $expectedCount
        @($ids | Sort-Object -Unique).Count | Should -Be $expectedCount
        if ($expectedCount -gt 0) {
            $ids[0] | Should -Be $vault.ToLowerInvariant()
            $expectedLast = switch ($Case) {
                'distinct' { $otherVault }
                'differentScope' { $otherScope }
                'differentSubscription' { $otherSubscription }
                'cmkDisabled' { if ($expectedCount -eq 2) { $otherVault } else { $vault } }
                default { $vault }
            }
            $ids[-1] | Should -Be $expectedLast.ToLowerInvariant()
        }
    }

    It 'uses one emitted vault collection with credentials first and encryption last' {
        $source | Should -Match 'existingKeyVaults\[0\]\.getSecret\('
        $source | Should -Match 'existingKeyVaults\[length\(existingKeyVaultResourceIds\) - 1\]\.properties\.vaultUri'
        $vaults = @($template.resources.PSObject.Properties.Value | Where-Object { $_.type -eq 'Microsoft.KeyVault/vaults' -and $_.existing })
        $vaults.Count | Should -Be 1
        $template.resources.existingKeyVaults.copy.count | Should -Be "[length(variables('existingKeyVaultResourceIds'))]"
        $template.resources.existingKeyVaults.name | Should -Match "variables\('existingKeyVaultResourceIds'\)\[copyIndex\(\)\]"
        $template.resources.existingKeyVaults.subscriptionId | Should -Not -Match 'reference\('
        $template.resources.existingKeyVaults.resourceGroup | Should -Not -Match 'reference\('
    }
}

Describe 'Standard host-pool named Key Vault references' {
    BeforeAll {
        $source = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\hostpool.bicep') -Raw
        $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\hostpools\hostpool.json') -Raw | ConvertFrom-Json
        $createEncryptionExpression = [regex]::Match($source, '(?m)^var deploySharedEncryptionKeyVault = (.+)$').Groups[1].Value.Trim()
        $credentialsExpression = [regex]::Match($source, '(?ms)^var sharedCredentialsKeyVaultResourceId = (.*?)\r?\nvar ').Groups[1].Value.Trim().Replace('sharedKeyVaults!.outputs.secretsKeyVaultResourceId', "'new-credentials'")
        $encryptionExpression = [regex]::Match($source, '(?ms)^var sharedEncryptionKeyVaultResourceId = (.*?)\r?\n\r?\n').Groups[1].Value.Trim().Replace('sharedKeyVaults!.outputs.encryptionKeyVaultResourceId', "'new-encryption'").Replace('deploySharedEncryptionKeyVault', 'createEncryptionVault(cmkIsRequested, existingEncryptionKeyVaultResourceId)')
        $uriExpression = [regex]::Match($source, '(?ms)^var effectiveEncryptionKeyVaultUri = (.*?)\r?\n\r?\n').Groups[1].Value.Trim().Replace('environment().suffixes.keyvaultDns', 'keyvaultDns')
        foreach ($expression in @($createEncryptionExpression, $credentialsExpression, $encryptionExpression, $uriExpression)) {
            if (!$expression) { throw 'Missing host-pool vault selection expression.' }
        }
        $vault = '/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/operations/providers/Microsoft.KeyVault/vaults/kv-shared'
        $otherVault = $vault.Replace('kv-shared', 'kv-encryption')
        $otherScope = $otherVault.Replace('/operations/', '/other-operations/').Replace('000000000001', '000000000002')
        $fixture = @"
targetScope = 'local'
func createEncryptionVault(cmkIsRequested bool, existingEncryptionKeyVaultResourceId string) bool => $createEncryptionExpression
func credentialsId(deploySecretsKeyVault bool, existingCredentialsKeyVaultResourceId string) string => $credentialsExpression
func encryptionId(cmkIsRequested bool, existingEncryptionKeyVaultResourceId string) string => $encryptionExpression
func encryptionUri(effectiveEncryptionKeyVaultResourceId string, keyvaultDns string) string => $uriExpression
func selection(credentials string, encryption string, createCredentials bool, cmk bool) object => {
  credentials: credentialsId(createCredentials, credentials)
  encryption: encryptionId(cmk, encryption)
}
output encodedResults string = base64(string({
  neither: selection('', '', false, false)
  credentialsOnly: selection('$vault', '', false, false)
  encryptionOnly: selection('', '$vault', false, true)
  shared: selection('$vault', '$vault', false, true)
  distinct: selection('$vault', '$otherVault', false, true)
  crossSubscription: selection('$vault', '$otherScope', false, true)
  newCredentials: selection('', '$vault', true, true)
  newEncryption: selection('$vault', '', false, true)
  bothNew: selection('', '', true, true)
  newCredentialsOnly: selection('', '', true, false)
  newEncryptionOnly: selection('', '', false, true)
    #disable-next-line no-hardcoded-env-urls
  commercialUri: encryptionUri('$vault', '.vault.azure.net')
  governmentUri: encryptionUri('$vault', '.vault.usgovcloudapi.net')
    #disable-next-line no-hardcoded-env-urls
  emptyUri: encryptionUri('', '.vault.azure.net')
}))
"@
        $fixturePath = Join-Path $TestDrive 'HostPoolVaultSelection.bicep'
        [IO.File]::WriteAllText($fixturePath, $fixture, [Text.Encoding]::ASCII)
        $results = Invoke-TestNamingVectors -TemplateFile $fixturePath
    }

    It 'preserves credential and encryption vault selection for <Case>' -TestCases @(
        @{ Case = 'neither'; Credentials = ''; Encryption = '' }
        @{ Case = 'credentialsOnly'; Credentials = 'shared'; Encryption = '' }
        @{ Case = 'encryptionOnly'; Credentials = ''; Encryption = 'shared' }
        @{ Case = 'shared'; Credentials = 'shared'; Encryption = 'shared' }
        @{ Case = 'distinct'; Credentials = 'shared'; Encryption = 'distinct' }
        @{ Case = 'crossSubscription'; Credentials = 'shared'; Encryption = 'crossSubscription' }
        @{ Case = 'newCredentials'; Credentials = 'new-credentials'; Encryption = 'shared' }
        @{ Case = 'newEncryption'; Credentials = 'shared'; Encryption = 'new-encryption' }
        @{ Case = 'bothNew'; Credentials = 'new-credentials'; Encryption = 'new-encryption' }
        @{ Case = 'newCredentialsOnly'; Credentials = 'new-credentials'; Encryption = '' }
        @{ Case = 'newEncryptionOnly'; Credentials = ''; Encryption = 'new-encryption' }
    ) {
        param($Case, $Credentials, $Encryption)
        $expectedIds = @{ shared = $vault; distinct = $otherVault; crossSubscription = $otherScope }
        $expectedCredentials = if ($expectedIds.ContainsKey($Credentials)) { $expectedIds[$Credentials] } else { $Credentials }
        $expectedEncryption = if ($expectedIds.ContainsKey($Encryption)) { $expectedIds[$Encryption] } else { $Encryption }
        $results.$Case.value.credentials | Should -BeExactly $expectedCredentials
        $results.$Case.value.encryption | Should -BeExactly $expectedEncryption
    }

    It 'constructs encryption URIs with the supplied cloud suffix and handles no vault' {
        $results.commercialUri.value | Should -BeExactly 'https://kv-shared.vault.azure.net/'
        $results.governmentUri.value | Should -BeExactly 'https://kv-shared.vault.usgovcloudapi.net/'
        $results.emptyUri.value | Should -BeExactly ''
    }

    It 'uses one conditional credentials vault without an encryption vault collection' {
        $vaults = @($template.resources.PSObject.Properties.Value | Where-Object { $_.type -eq 'Microsoft.KeyVault/vaults' -and $_.existing })
        $vaults.Count | Should -Be 1
        $template.resources.existingCredentialsKeyVault.condition | Should -Be "[not(empty(parameters('existingCredentialsKeyVaultResourceId')))]"
        $template.resources.existingCredentialsKeyVault.PSObject.Properties.Name | Should -Not -Contain 'copy'
        $source | Should -Not -Match 'existingKeyVaults|existingKeyVaultResourceIds|\.properties\.vaultUri'
        [regex]::Matches($source, 'existingCredentialsKeyVault!\.getSecret\(').Count | Should -Be 8
        $adminPassword = $template.resources.sessionHosts.properties.parameters.virtualMachineAdminPassword
        $adminPassword | Should -Match "parameters\('existingCredentialsKeyVaultResourceId'\)"
        $adminPassword | Should -Match "createObject\('reference', createObject\('keyVault'"
        $adminPassword | Should -Match "'secretName', 'VirtualMachineAdminPassword'"
        $adminPassword | Should -Match "createObject\('value', parameters\('virtualMachineAdminPassword'\)\)"
    }
}

Describe 'Automated host-pool existing Key Vault reuse' {
    BeforeAll {
        $source = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.bicep') -Raw
        $template = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\automatedHostPools\automatedHostPool.json') -Raw | ConvertFrom-Json
    }

    It 'does not declare duplicate existing vaults in the entry template' {
        [regex]::Matches($source, "resource \w+ 'Microsoft.KeyVault/vaults@[^']+' existing").Count |
            Should -Be 1
        $vaults = @($template.resources.PSObject.Properties.Value | Where-Object { $_.type -eq 'Microsoft.KeyVault/vaults' -and $_.existing })
        $vaults.Count | Should -BeLessOrEqual 1
    }

    It 'passes the encryption vault ID into separately scoped CMK modules' {
        $template.resources.fslogixStorageCmk.properties.parameters.keyVaultResourceId |
            Should -Match "parameters\('fslogixEncryptionKeyVaultResourceId'\)"
        $template.resources.virtualMachinesDiskCmk.properties.parameters.keyVaultResourceId |
            Should -Match "parameters\('encryptionKeyVaultResourceId'\)"
    }
}
