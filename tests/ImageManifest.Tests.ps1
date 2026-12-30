BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    $scriptPath = Join-Path $root 'deployments\imageBuild\scripts\Get-ImageManifest.ps1'
    $bicepPath = Join-Path $root 'deployments\imageBuild\modules\customizeImage.bicep'
    $armPath = Join-Path $root 'deployments\imageBuild\imageBuild.json'
    $scriptText = Get-Content -LiteralPath $scriptPath -Raw
    $bicepText = Get-Content -LiteralPath $bicepPath -Raw
    $armText = Get-Content -LiteralPath $armPath -Raw
}

Describe 'Image manifest script' {
    It 'parses and contains the corrected secedit export' {
        $parseErrors = $null
        $tokens = $null
        [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0
        $scriptText | Should -Match '/areas SECURITYPOLICY USER_RIGHTS GROUP_MGMT REGKEYS FILESTORE SERVICES'
        $scriptText | Should -Not -Match ('/' + 'merged' + 'policy')
    }

    It 'references every image manifest ZIP entry' {
        foreach ($entryName in @(
            'CollectionStatus.txt',
            'OperatingSystem.csv',
            'InstalledApplications.csv',
            'ProvisionedUWPApps.csv',
            'WindowsHotfixes.csv',
            'LocalPolicy/Machine-RegistryPolicy.csv',
            'LocalPolicy/User-RegistryPolicy.csv',
            'LocalPolicy/SecurityPolicy.inf',
            'LocalPolicy/AuditPolicy.csv'
        )) {
            $scriptText | Should -Match ([regex]::Escape($entryName))
        }
    }

    It 'uses BOM-free UTF-8 CSV generation and validates the audit header' {
        $scriptText | Should -Not -Match 'UTF8Encoding\]::new\(\$true\)'
        $scriptText | Should -Match 'ConvertTo-Csv -NoTypeInformation'
        $scriptText | Should -Match 'Machine Name,'
    }

    It 'constructs the bearer value in the script and compiled template without a masked placeholder' {
        $bearerExpression = "'Bearer ' + " + '$token.access_token'
        $maskedPlaceholder = [string]::new([char]42, 6)
        $scriptText.Contains($bearerExpression) | Should -BeTrue
        $scriptText.Contains($maskedPlaceholder) | Should -BeFalse
        $armText.Contains($bearerExpression) | Should -BeTrue
        $armText.Contains($maskedPlaceholder) | Should -BeFalse
    }

    It 'preserves original hotfix date formatting for DateTime and null' {
        $errors = $null
        $syntax = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$errors)
        $assignment = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.AssignmentStatementAst] -and
                $node.Left.Extent.Text -eq '$hotfixes' -and $node.Right.Extent.Text -match 'InstalledOnDisplay'
        }, $true)
        $assignment | Should -Not -BeNullOrEmpty
        $oldCulture = [System.Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::GetCultureInfo('en-US')
            foreach ($date in @([datetime]::new(2026, 12, 1), $null)) {
                $original = [pscustomobject]@{ HotFixID = 'KB1'; Description = 'Update'; InstalledOn = $date }
                $hotfixes = @($original)
                . ([scriptblock]::Create($assignment.Extent.Text))
                $hf = $hotfixes[0]
                $actual = '{0,-15} {1,-40} {2}' -f $hf.HotFixID, $hf.Description, $hf.InstalledOnDisplay
                $expected = '{0,-15} {1,-40} {2}' -f $original.HotFixID, $original.Description, $original.InstalledOn
                $actual | Should -BeExactly $expected
            }
        }
        finally {
            [System.Threading.Thread]::CurrentThread.CurrentCulture = $oldCulture
        }
    }

    It 'contains the image manifest blob name in Bicep and compiled ARM' {
        $bicepText | Should -Match 'Image-Manifest-.*\.zip'
        $bicepText | Should -Not -Match ('GroupPolicy' + '-')
        $armText | Should -Match 'Image-Manifest-'
        $armText | Should -Not -Match ('GroupPolicy' + '-')
        $armText | Should -Match '/areas SECURITYPOLICY USER_RIGHTS GROUP_MGMT REGKEYS FILESTORE SERVICES'
    }
}

Describe 'Image manifest CSV formatting' {
    BeforeAll {
        $parseErrors = $null
        $syntax = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0
        foreach ($functionName in @('ConvertTo-ManifestCsv', 'ConvertTo-LocalPolicyCsv', 'Get-ProvisionedUwpApps')) {
            $definition = $syntax.Find({
                param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
            }, $true)
            . ([scriptblock]::Create($definition.Extent.Text))
        }
    }

    It 'formats <Name> with a header-only zero-row result' -TestCases @(
        @{
            Name = 'OperatingSystem.csv'
            Columns = @('ProductName', 'EditionID', 'DisplayVersion', 'Build', 'InstallDateUtc', 'CollectedUtc')
            Header = '"ProductName","EditionID","DisplayVersion","Build","InstallDateUtc","CollectedUtc"'
            Rows = @(
                [pscustomobject]@{ ProductName = 'Windows'; EditionID = 'Enterprise'; DisplayVersion = '24H2'; Build = '26100.1'; InstallDateUtc = '2026-01-01 00:00:00'; CollectedUtc = '2026-01-02 00:00:00' },
                [pscustomobject]@{ ProductName = 'Windows'; EditionID = 'Professional'; DisplayVersion = '24H2'; Build = '26100.2'; InstallDateUtc = ''; CollectedUtc = '2026-01-02 00:00:00' }
            )
        },
        @{
            Name = 'InstalledApplications.csv'
            Columns = @('DisplayName', 'DisplayVersion', 'Publisher')
            Header = '"DisplayName","DisplayVersion","Publisher"'
            Rows = @(
                [pscustomobject]@{ DisplayName = 'App One'; DisplayVersion = '1.0'; Publisher = 'Publisher One' },
                [pscustomobject]@{ DisplayName = 'App Two'; DisplayVersion = '2.0'; Publisher = '' }
            )
        },
        @{
            Name = 'ProvisionedUWPApps.csv'
            Columns = @('DisplayName', 'PackageName', 'Version', 'Architecture', 'ResourceId', 'PublisherId')
            Header = '"DisplayName","PackageName","Version","Architecture","ResourceId","PublisherId"'
            Rows = @(
                [pscustomobject]@{
                    DisplayName = 'Windows Calculator'
                    PackageName = 'Microsoft.WindowsCalculator_11.2404.0.0_neutral_~_8wekyb3d8bbwe'
                    Version = '11.2404.0.0'
                    Architecture = 'Neutral'
                    ResourceId = ''
                    PublisherId = '8wekyb3d8bbwe'
                }
            )
        },
        @{
            Name = 'WindowsHotfixes.csv'
            Columns = @('HotFixID', 'Description', 'InstalledOn')
            Header = '"HotFixID","Description","InstalledOn"'
            Rows = @(
                [pscustomobject]@{ HotFixID = 'KB1'; Description = 'Update'; InstalledOn = '2026-01-01' },
                [pscustomobject]@{ HotFixID = 'KB2'; Description = 'Update'; InstalledOn = '' }
            )
        },
        @{
            Name = 'RegistryPolicy.csv'
            Columns = @('Path', 'ValueName', 'Value', 'Type')
            Header = '"Path","ValueName","Value","Type"'
            Rows = @(
                [pscustomobject]@{ Path = 'Software\Policy'; ValueName = 'One'; Value = '1'; Type = 'REG_DWORD' },
                [pscustomobject]@{ Path = 'Software\Policy'; ValueName = 'Two'; Value = 'Two'; Type = 'REG_SZ' }
            )
        }
    ) {
        param($Name, $Columns, $Header, $Rows)
        $populated = ConvertTo-ManifestCsv -Columns $Columns -Rows $Rows
        ($populated -split "`r`n")[0] | Should -BeExactly $Header
        $populated.StartsWith('#') | Should -BeFalse
        $populated.StartsWith([char]0xFEFF) | Should -BeFalse

        $empty = ConvertTo-ManifestCsv -Columns $Columns -Rows @()
        $empty | Should -BeExactly ($Header + "`r`n")
        $empty.StartsWith('#') | Should -BeFalse
        $empty.StartsWith([char]0xFEFF) | Should -BeFalse
    }

    It 'returns the local policy zero-row header exactly' {
        $output = ConvertTo-LocalPolicyCsv -Entries @()
        $expected = '"Path","ValueName","Value","Type"' + "`r`n"
        $output | Should -BeExactly $expected
    }

    It 'collects and sorts provisioned UWP packages from the Windows provisioned-app inventory' {
        Mock Get-AppxProvisionedPackage {
            @(
                [pscustomobject]@{ DisplayName = 'Zed'; PackageName = 'Zed_1.0.0.0_x64__publisher'; Version = '1.0.0.0'; Architecture = 'X64'; ResourceId = ''; PublisherId = 'publisher' }
                [pscustomobject]@{ DisplayName = 'Alpha'; PackageName = 'Alpha_2.0.0.0_x64__publisher'; Version = '2.0.0.0'; Architecture = 'X64'; ResourceId = ''; PublisherId = 'publisher' }
            )
        }

        $apps = @(Get-ProvisionedUwpApps)

        Should -Invoke Get-AppxProvisionedPackage -Times 1 -ParameterFilter {
            $Online -and $ErrorAction -eq 'Stop'
        }
        $apps.Count | Should -Be 2
        $apps[0].DisplayName | Should -Be 'Alpha'
        $apps[0].PackageName | Should -Be 'Alpha_2.0.0.0_x64__publisher'
    }

    It 'surfaces failure to read the provisioned UWP package inventory' {
        Mock Get-AppxProvisionedPackage { throw 'Cannot read provisioned inventory' }

        { Get-ProvisionedUwpApps } | Should -Throw -ExpectedMessage '*Cannot read provisioned inventory*'
    }
}
