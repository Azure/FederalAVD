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
        $deploymentExpression = [regex]::Match($source, '(?m)^var keyVaultDeployment = (.+)$').Groups[1].Value.Trim()
        $credentialsExpression = [regex]::Match($source, '(?m)^var effectiveCredentialsKeyVaultResourceId = (.+)$').Groups[1].Value.Trim()
        $encryptionExpression = [regex]::Match($source, '(?m)^var effectiveEncryptionKeyVaultResourceId = (.+)$').Groups[1].Value.Trim()
        $uriExpression = [regex]::Match($source, '(?ms)^var effectiveEncryptionKeyVaultUri = (.*?)\r?\n\r?\n').Groups[1].Value.Trim().Replace('environment().suffixes.keyvaultDns', 'keyvaultDns')
        foreach ($expression in @($deploymentExpression, $credentialsExpression, $encryptionExpression, $uriExpression)) {
            if (!$expression) { throw 'Missing host-pool vault selection expression.' }
        }
        $vault = '/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/operations/providers/Microsoft.KeyVault/vaults/kv-shared'
        $otherVault = $vault.Replace('kv-shared', 'kv-encryption')
        $otherScope = $otherVault.Replace('/operations/', '/other-operations/').Replace('000000000001', '000000000002')
                $modulePath = [IO.Path]::GetRelativePath($TestDrive, (Join-Path $repoRoot 'deployments/shared/modules/orchestration/keyVaults/keyVaults.bicep')).Replace('\', '/')
        $fixture = @"
targetScope = 'local'
import { resolveKeyVaultDeployment, selectKeyVaultResourceId } from '$modulePath'
func deployment(deployKeyVault bool, existingCredentialsKeyVaultResourceId string, existingEncryptionKeyVaultResourceId string, cmkIsRequested bool) object => $deploymentExpression
func credentialsId(existingCredentialsKeyVaultResourceId string, createdKeyVaultResourceId string) string => $credentialsExpression
func encryptionId(existingEncryptionKeyVaultResourceId string, createdKeyVaultResourceId string) string => $encryptionExpression
func encryptionUri(effectiveEncryptionKeyVaultResourceId string, keyvaultDns string) string => $uriExpression
func selectedRoles(credentials string, encryption string, configuration object) object => {
    credentials: credentialsId(credentials, configuration.createKeyVault ? 'new-combined' : '')
    encryption: encryptionId(encryption, configuration.createKeyVault ? 'new-combined' : '')
}
func selection(credentials string, encryption string, createVault bool, cmk bool) object => selectedRoles(credentials, encryption, deployment(createVault, credentials, encryption, cmk))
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
    explicitExistingCredentials: selection('$vault', '', true, true)
    pmkDeployment: deployment(true, '', '', false)
    cmkDeployment: deployment(false, '', '', true)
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
        @{ Case = 'newCredentials'; Credentials = 'new-combined'; Encryption = 'shared' }
        @{ Case = 'newEncryption'; Credentials = 'shared'; Encryption = 'new-combined' }
        @{ Case = 'bothNew'; Credentials = 'new-combined'; Encryption = 'new-combined' }
        @{ Case = 'newCredentialsOnly'; Credentials = 'new-combined'; Encryption = 'new-combined' }
        @{ Case = 'newEncryptionOnly'; Credentials = 'new-combined'; Encryption = 'new-combined' }
        @{ Case = 'explicitExistingCredentials'; Credentials = 'shared'; Encryption = 'new-combined' }
    ) {
        param($Case, $Credentials, $Encryption)
        $expectedIds = @{ shared = $vault; distinct = $otherVault; crossSubscription = $otherScope }
        $expectedCredentials = if ($expectedIds.ContainsKey($Credentials)) { $expectedIds[$Credentials] } else { $Credentials }
        $expectedEncryption = if ($expectedIds.ContainsKey($Encryption)) { $expectedIds[$Encryption] } else { $Encryption }
        $results.$Case.value.credentials | Should -BeExactly $expectedCredentials
        $results.$Case.value.encryption | Should -BeExactly $expectedEncryption
    }

    It 'distinguishes optional PMK creation from mandatory CMK protection' {
        $results.pmkDeployment.value.createKeyVault | Should -BeTrue
        $results.pmkDeployment.value.requireCmkProtection | Should -BeFalse
        $results.cmkDeployment.value.createKeyVault | Should -BeTrue
        $results.cmkDeployment.value.requireCmkProtection | Should -BeTrue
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
        $existingVaults = [regex]::Matches($source, "(?m)^resource\s+\w+\s+'Microsoft\.KeyVault/vaults@[^']+'\s+existing\s*=")
        $existingVaults.Count | Should -Be 1
        $source | Should -Match "(?m)^resource existingCredentialsKeyVault 'Microsoft\.KeyVault/vaults@[^']+' existing = if \(!empty\(existingCredentialsKeyVaultResourceId\)\) \{"
        $secretCalls = [regex]::Matches($source, "(?<![\w.])([\w!]+)\.getSecret\s*\(\s*'([^']+)'\s*\)")
        $allSecretCalls = [regex]::Matches($source, '\.getSecret\s*\(')
        $allSecretCalls.Count | Should -BeGreaterThan 0
        $secretCalls.Count | Should -Be $allSecretCalls.Count
        foreach ($call in $secretCalls) {
            $call.Groups[1].Value | Should -BeExactly 'existingCredentialsKeyVault!'
            @('DomainJoinUserPassword', 'DomainJoinUserPrincipalName', 'VirtualMachineAdminUserName', 'VirtualMachineAdminPassword') |
                Should -Contain $call.Groups[2].Value
        }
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

Describe 'Combined AVD vault naming' {
    BeforeAll {
        foreach ($relativePath in @(
            'deployments/shared/data/resourceAbbreviations.json'
            'deployments/shared/data/locations.json'
            'deployments/shared/modules/orchestration/naming/naming.bicep'
            'deployments/shared/modules/orchestration/naming/internal.bicep'
        )) {
            $destination = Join-Path $TestDrive $relativePath
            New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
            Copy-Item -LiteralPath (Join-Path $repoRoot $relativePath) -Destination $destination
        }
        $fixture = @"
targetScope = 'local'
import { avdKeyVaultName, resourceNameForType } from './deployments/shared/modules/orchestration/naming/naming.bicep'
var context = {
  subscriptionId: '00000000-0000-0000-0000-000000000001'
  resourceGroupName: 'operations'
  location: 'eastus2'
  cloud: 'AzureCloud'
}
output encodedResults string = base64(string({
  defaultName: avdKeyVaultName({}, context)
  previousName: resourceNameForType({}, 'Microsoft.KeyVault/vaults', 'core', context)
  otherScope: avdKeyVaultName({}, union(context, { resourceGroupName: 'other-operations' }))
  custom: avdKeyVaultName({ components: ['workload', 'purpose', 'location', 'resourceType'], delimiter: '_' }, context)
  emptyDelimiter: avdKeyVaultName({ delimiter: '' }, context)
  longerWorkload: avdKeyVaultName({ workload: 'desktop' }, context)
    customType: avdKeyVaultName({ resourceTypeCodes: { keyVaults: 'vault' } }, context)
    override: avdKeyVaultName({ workload: 'overlength-workload', keyVaultNameOverride: 'kv-avd-explicit' }, context)
}))
"@
        $fixturePath = Join-Path $TestDrive 'CombinedVaultNaming.bicep'
        [IO.File]::WriteAllText($fixturePath, $fixture, [Text.Encoding]::ASCII)
        $results = Invoke-TestNamingVectors -TemplateFile $fixturePath
    }

    It 'omits the role token and its separator while retaining the same hash' {
        $results.defaultName.value | Should -BeExactly $results.previousName.value.Replace('-core-', '-')
        $results.defaultName.value.Length | Should -Be ($results.previousName.value.Length - 5)
        $results.defaultName.value | Should -Match '^kv-avd-[a-z0-9]{6}-[a-z0-9]+$'
        $results.otherScope.value | Should -Not -BeExactly $results.defaultName.value
        $results.override.value | Should -BeExactly 'kv-avd-explicit'
        $results.customType.value | Should -BeExactly $results.defaultName.value.Replace('kv-', 'vault-')
    }

    It 'respects custom order and delimiters without stray separators' {
        $results.custom.value | Should -Match '^avd-[a-z0-9]{6}-[a-z0-9]+-kv$'
        $results.emptyDelimiter.value | Should -BeExactly $results.defaultName.value.Replace('-', '')
        foreach ($case in @('defaultName', 'custom', 'emptyDelimiter', 'longerWorkload')) {
            $results.$case.value | Should -Not -Match '--|core|sec-|enc-'
            $results.$case.value.Length | Should -BeLessOrEqual 24
        }
    }
}

Describe 'Combined new AVD vault' {
    BeforeAll {
        $path = Join-Path $repoRoot 'deployments/shared/modules/orchestration/keyVaults/keyVaults.bicep'
        $source = Get-Content $path -Raw
        $compiledPath = Join-Path $TestDrive 'CombinedVault.json'
        az bicep build --file $path --outfile $compiledPath
        if ($LASTEXITCODE) { throw 'Combined vault compilation failed.' }
        $template = Get-Content $compiledPath -Raw | ConvertFrom-Json
    }

    It 'creates only one vault module and one vault endpoint module' {
        [regex]::Matches($source, "module \w+ '../../resourceModules/keyVault/vaults/deploy.bicep'").Count | Should -Be 1
        [regex]::Matches($source, "module \w+ '../../resourceModules/network/privateEndpoints/deploy.bicep'").Count | Should -Be 1
        $template.resources.keyVault.condition | Should -Be "[parameters('createKeyVault')]"
        $template.resources.secrets.condition | Should -Be "[parameters('createKeyVault')]"
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'deploySecretsKeyVault'
        $template.parameters.PSObject.Properties.Name | Should -Not -Contain 'deployEncryptionKeyVault'
    }

    It 'defaults to Premium with both protection settings enabled' {
        $template.resources.keyVault.properties.parameters.sku.value | Should -Be 'premium'
        $template.parameters.keyVaultEnableSoftDelete.defaultValue | Should -BeTrue
        $template.parameters.keyVaultEnablePurgeProtection.defaultValue | Should -BeTrue
        $template.resources.keyVault.properties.parameters.enabledForTemplateDeployment.value | Should -BeTrue
        $template.resources.keyVault.properties.parameters.enabledForDiskEncryption.value | Should -BeTrue
        $template.resources.keyVault.properties.parameters.enablePurgeProtection.value | Should -Be "[or(parameters('requireCmkProtection'), parameters('keyVaultEnablePurgeProtection'))]"
        $template.resources.keyVault.properties.parameters.softDeleteRetentionInDays.value | Should -Be "[parameters('keyVaultRetentionInDays')]"
    }

    It 'returns one resource ID and URI independent of the selected consumer roles' {
        @($template.outputs.PSObject.Properties).Count | Should -Be 2
        $template.outputs.keyVaultResourceId.value | Should -Match "parameters\('createKeyVault'\)"
        $template.outputs.keyVaultUri.value | Should -Match "parameters\('createKeyVault'\)"
    }

    It 'wires combined names and solution-specific vault outputs' -ForEach @(
        @{ Entry = 'hostpools/hostpool'; CredentialsId = 'existingCredentialsKeyVaultResourceId'; EncryptionId = 'existingEncryptionKeyVaultResourceId' }
        @{ Entry = 'automatedHostPools/automatedHostPool'; CredentialsId = 'credentialsKeyVaultResourceId'; EncryptionId = 'existingSharedEncryptionKeyVaultResourceId' }
        @{ Entry = 'sharedServices/sharedServices'; CredentialsId = 'existingSecretsKeyVaultResourceId'; EncryptionId = 'existingEncryptionKeyVaultResourceId' }
    ) {
        $entrySource = Get-Content (Join-Path $repoRoot "deployments/$Entry.bicep") -Raw
        $entrySource | Should -Match 'keyVaultName: naming\.(sharedKeyVaultName|keyVaultName)'
        $entrySource | Should -Match 'param keyVaultNameOverride string'
        $entrySource | Should -Not -Match 'secretsKeyVaultNameOverride|encryptionKeyVaultNameOverride'
        $entrySource | Should -Match 'var keyVaultDeployment = resolveKeyVaultDeployment\('
        if ($Entry -eq 'sharedServices/sharedServices') {
            $entrySource | Should -Match 'output keyVaultResourceId string = createdKeyVaultResourceId'
            $entrySource | Should -Not -Match 'selectKeyVaultResourceId\('
            $entryTemplate = Get-Content (Join-Path $repoRoot "deployments/$Entry.json") -Raw | ConvertFrom-Json
            $entryTemplate.outputs.keyVaultResourceId.value | Should -BeExactly "[if(variables('createKeyVault'), reference('keyVault').outputs.keyVaultResourceId.value, '')]"
            foreach ($outputName in @('secretsKeyVaultName', 'secretsKeyVaultResourceId', 'encryptionKeyVaultName', 'encryptionKeyVaultResourceId', 'encryptionKeyVaultUri')) {
                $entryTemplate.outputs.PSObject.Properties.Name | Should -Not -Contain $outputName
            }
        } else {
            $entrySource | Should -Match ([regex]::Escape("selectKeyVaultResourceId($CredentialsId, createdKeyVaultResourceId)"))
            $entrySource | Should -Match ([regex]::Escape("selectKeyVaultResourceId($EncryptionId, createdKeyVaultResourceId)"))
        }
        $entrySource | Should -Not -Match 'createSecretsKeyVault|createEncryptionKeyVault|deploySharedSecretsKeyVault|deploySharedEncryptionKeyVault|deploySharedKeyVaults|secretsKeyVaultRetentionInDays|encryptionKeyVaultRetentionInDays'
        $entrySource | Should -Not -Match 'sharedKeyVaultNameSecrets|sharedKeyVaultNameEncryption|var newKeyVaultName'
    }
}
