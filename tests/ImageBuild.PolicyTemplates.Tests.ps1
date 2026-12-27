BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $scriptPath = Join-Path $repoRoot 'deployments\imageBuild\scripts\Optimize-AVDImage.ps1'
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$errors)
    if ($errors) { throw ($errors | Out-String) }
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq 'Install-ProductPolicyTemplates'
    }, $true)
    . ([scriptblock]::Create($definition.Extent.Text))
    function Write-Log { param([string]$Message) }
}

Describe 'Image Build policy template installation' {
    BeforeEach {
        $BuildDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $destination = Join-Path $BuildDir 'PolicyDefinitions'
        $script:messages = [Collections.Generic.List[string]]::new()
        $script:missingAdml = $false
        $script:exitCode = 0
        Mock Write-Log { $script:messages.Add($Message) }
        Mock Invoke-RestMethod { [pscustomobject]@{ access_token = 'test-token' } }
        Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile -Value 'fixture' }
        Mock Get-AuthenticodeSignature {
            [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'O=Microsoft Corporation' } }
        }
        Mock Start-Process {
            if ($FilePath -like '*expand.exe') {
                $zip = [regex]::Match($ArgumentList, '^"[^"]+" "([^"]+)"$').Groups[1].Value
                Set-Content -LiteralPath $zip -Value 'fixture'
            }
            else {
                $root = [regex]::Match($ArgumentList, '^/extract:"([^"]+)" /quiet$').Groups[1].Value
                $dir = Join-Path $root 'admx'
                New-Item -ItemType Directory -Path (Join-Path $dir 'en-us') -Force | Out-Null
                foreach ($name in @('office16', 'outlk16')) {
                    Set-Content (Join-Path $dir "$name.admx") 'fixture'
                    if (-not $script:missingAdml) { Set-Content (Join-Path $dir "en-us\$name.adml") 'fixture' }
                }
            }
            [pscustomobject]@{ ExitCode = $script:exitCode }
        }
        Mock Expand-Archive {
            $dir = Join-Path $DestinationPath 'windows\admx'
            New-Item -ItemType Directory -Path (Join-Path $dir 'en-us') -Force | Out-Null
            Set-Content (Join-Path $dir 'msedge.admx') 'fixture'
            if (-not $script:missingAdml) { Set-Content (Join-Path $dir 'en-us\msedge.adml') 'fixture' }
        }
    }

    It 'installs matching <Product> templates from a public source without requesting a token' -TestCases @(
        @{ Product = 'Edge'; Name = 'msedge' }
        @{ Product = 'Office'; Name = 'office16' }
    ) {
        param($Product, $Name)
        Install-ProductPolicyTemplates -Product $Product -Uri 'https://download.microsoft.com/file' -BlobSuffix 'blob.core.windows.net' -PolicyDefinitionsPath $destination
        Test-Path (Join-Path $destination "$Name.admx") | Should -BeTrue
        Test-Path (Join-Path $destination "en-us\$Name.adml") | Should -BeTrue
        ($script:messages -join "`n") | Should -Match '\[OK\]'
        Should -Invoke Invoke-RestMethod -Times 0
        Should -Invoke Invoke-WebRequest -Times 1 -ParameterFilter { $TimeoutSec -eq 120 }
    }

    It 'authenticates storage downloads using the supplied identity' {
        Install-ProductPolicyTemplates -Product Edge -Uri 'https://example.blob.core.windows.net/artifacts/file' -BlobSuffix 'blob.core.windows.net' -IdentityClientId 'client-id' -IdentityApiVersion '2018-02-01' -PolicyDefinitionsPath $destination
        Should -Invoke Invoke-RestMethod -Times 1 -ParameterFilter { $Uri -match 'client_id=client-id' -and $TimeoutSec -eq 30 }
        Should -Invoke Invoke-WebRequest -Times 1 -ParameterFilter { $Headers.Authorization -eq 'Bearer test-token' }
        Test-Path (Join-Path $destination 'msedge.admx') | Should -BeTrue
    }

    It 'redacts query credentials and tokens from failure messages' {
        Mock Invoke-WebRequest { throw "failure at $Uri using $($Headers.Authorization)" }
        Install-ProductPolicyTemplates -Product Edge -Uri 'https://example.blob.core.windows.net/artifacts/file?sig=secret' -BlobSuffix 'blob.core.windows.net' -IdentityClientId 'client-id' -IdentityApiVersion '2018-02-01' -PolicyDefinitionsPath $destination
        $messages = $script:messages -join "`n"
        $messages | Should -Match '\[WARN\].*non-fatal'
        $messages | Should -Not -Match 'sig=secret|test-token'
        Should -Invoke Invoke-WebRequest -Times 1
    }

    It 'logs and continues without copying when <Failure> occurs' -TestCases @(
        @{ Failure = 'matching ADML is missing' }
        @{ Failure = 'download fails' }
        @{ Failure = 'identity fails' }
        @{ Failure = 'signature is invalid' }
        @{ Failure = 'extraction fails' }
    ) {
        param($Failure)
        switch ($Failure) {
            'matching ADML is missing' { $script:missingAdml = $true }
            'download fails' { Mock Invoke-WebRequest { throw 'download failed' } }
            'identity fails' { Mock Invoke-RestMethod { throw 'identity failed' } }
            'signature is invalid' { Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned' } } }
            'extraction fails' { $script:exitCode = 5 }
        }
        { Install-ProductPolicyTemplates -Product Office -Uri 'https://example.blob.core.windows.net/artifacts/file' -BlobSuffix 'blob.core.windows.net' -IdentityClientId 'client-id' -IdentityApiVersion '2018-02-01' -PolicyDefinitionsPath $destination } | Should -Not -Throw
        ($script:messages -join "`n") | Should -Match '\[WARN\].*non-fatal'
        Test-Path (Join-Path $destination 'office16.admx') | Should -BeFalse
        if ($Failure -eq 'download fails') { Should -Invoke Invoke-WebRequest -Times 1 }
    }
}

Describe 'Image Build policy template source contracts' {
    It 'uses the image VM shared parameters and selects storage or public sources' {
        $module = Get-Content (Join-Path $repoRoot 'deployments\imageBuild\modules\customizeImage.bicep') -Raw
        $optimizer = $module.Substring($module.IndexOf("resource optimizeImage"))
        $optimizer = $optimizer.Substring(0, $optimizer.IndexOf("resource cleanupImage"))
        $optimizer | Should -Match 'parameters: union\(commonScriptParams,'
        $optimizer | Should -Not -Match "name: 'UserAssignedIdentityClientId'"
        $module | Should -Match "(?s)var commonScriptParams = \[.*?name: 'UserAssignedIdentityClientId'\s+value: imageVmIdentityClientId"
        foreach ($product in @('Edge', 'Office')) {
            $module | Should -Match "(?s)name: '${product}PolicyUri'.*?empty\(artifactsContainerUri\).*?publicPolicyDownloads\.${product}PolicyTemplates\.DownloadUrl.*?artifactsContainerUri.*?publicPolicyDownloads\.${product}PolicyTemplates\.DestinationFileName"
        }
        $source = Get-Content $scriptPath -Raw
        $source | Should -Match '(?s)if \(\$RunFullOptimization\).*?Install-ProductPolicyTemplates'
    }

    It 'stages signed native packages matching policy inventory in every cloud manifest' {
        $inventory = Get-Content (Join-Path $repoRoot 'customer-examples\artifacts\policy-packages.json') -Raw | ConvertFrom-Json
        $public = Get-Content (Join-Path $repoRoot 'deployments\shared\data\public.downloads.parameters.json') -Raw | ConvertFrom-Json
        $arm = Get-Content (Join-Path $repoRoot 'deployments\imageBuild\imageBuild.json') -Raw
        foreach ($product in @('Edge', 'Office')) {
            $item = $public."${product}PolicyTemplates"
            $record = $inventory.packages | Where-Object path -Like "Configure-$($product -replace 'Office','Office365')Policy/*"
            $file = Join-Path $repoRoot "deployments\shared\artifacts\$($item.DestinationFileName)"
            (Get-FileHash $file -Algorithm SHA256).Hash | Should -Be $record.sourceSha256
            (Get-Item $file).Length | Should -Be $record.sourceLength
            (Get-AuthenticodeSignature $file).Status | Should -Be 'Valid'
            $item.DownloadUrl | Should -Be $record.sourceUrl
            $arm | Should -Match ([regex]::Escape($item.DownloadUrl))
            foreach ($cloud in @('secret', 'topsecret')) {
                $manifest = Get-Content (Join-Path $repoRoot "deployments\shared\data\$cloud.downloads.parameters.json") -Raw | ConvertFrom-Json
                $manifest."${product}PolicyTemplates".DestinationFileName | Should -Be $item.DestinationFileName
                $manifest."${product}PolicyTemplates".DownloadUrl | Should -BeNullOrEmpty
            }
        }
    }
}
