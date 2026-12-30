$ErrorActionPreference = 'Stop'
$failed = $false

try {
    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'deployments\imageBuild\scripts\Get-ImageManifest.ps1'
    $parseErrors = $null
    $syntax = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors.Count -ne 0) { throw ($parseErrors | Out-String) }
    foreach ($name in @('ConvertTo-ManifestCsv', 'ConvertTo-LocalPolicyCsv')) {
        $definition = $syntax.Find({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        }, $true)
        if ($null -eq $definition) { throw "Missing function: $name" }
        . ([scriptblock]::Create($definition.Extent.Text))
    }

    $cases = @(
        @{ Name = 'OperatingSystem.csv'; Columns = @('ProductName', 'EditionID', 'DisplayVersion', 'Build', 'InstallDateUtc', 'CollectedUtc'); Header = '"ProductName","EditionID","DisplayVersion","Build","InstallDateUtc","CollectedUtc"' },
        @{ Name = 'InstalledApplications.csv'; Columns = @('DisplayName', 'DisplayVersion', 'Publisher'); Header = '"DisplayName","DisplayVersion","Publisher"' },
        @{ Name = 'WindowsHotfixes.csv'; Columns = @('HotFixID', 'Description', 'InstalledOn'); Header = '"HotFixID","Description","InstalledOn"' },
        @{ Name = 'LocalPolicy/Machine-RegistryPolicy.csv'; Columns = @('Path', 'ValueName', 'Value', 'Type'); Header = '"Path","ValueName","Value","Type"' },
        @{ Name = 'LocalPolicy/User-RegistryPolicy.csv'; Columns = @('Path', 'ValueName', 'Value', 'Type'); Header = '"Path","ValueName","Value","Type"' }
    )
    foreach ($case in $cases) {
        try {
            $first = [ordered]@{}
            $second = [ordered]@{}
            foreach ($column in $case.Columns) {
                $first[$column] = 'first'
                $second[$column] = 'second'
            }
            $populated = ConvertTo-ManifestCsv -Columns $case.Columns -Rows @([pscustomobject]$first, [pscustomobject]$second)
            $empty = ConvertTo-ManifestCsv -Columns $case.Columns -Rows @()
            foreach ($content in @($populated, $empty)) {
                if (($content -split "`r`n")[0] -cne $case.Header) { throw 'Incorrect header.' }
                if ($content.Length -eq 0 -or $content[0] -eq '#' -or $content[0] -eq [char]0xFEFF) { throw 'Unexpected prefix.' }
            }
            if ($empty -cne ($case.Header + "`r`n")) { throw 'Incorrect empty output.' }
            if (@($populated | ConvertFrom-Csv).Count -ne 2) { throw 'Expected two data rows.' }
            Write-Output "PASS $($case.Name): two rows and zero rows"
        }
        catch {
            $failed = $true
            Write-Output "FAIL $($case.Name): $($_.Exception.Message)"
        }
    }

    try {
        $local = ConvertTo-LocalPolicyCsv -Entries @()
        if ($local -cne ('"Path","ValueName","Value","Type"' + "`r`n")) { throw 'Incorrect empty local policy output.' }
        Write-Output 'PASS ConvertTo-LocalPolicyCsv: zero rows'
    }
    catch {
        $failed = $true
        Write-Output "FAIL ConvertTo-LocalPolicyCsv: $($_.Exception.Message)"
    }

    $tempPath = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tempPath, $local, [Text.UTF8Encoding]::new($false))
        $bytes = [IO.File]::ReadAllBytes($tempPath)
        if ($bytes.Length -lt 3 -or $bytes[0] -ne 0x22 -or
            ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)) {
            throw 'CSV is not BOM-free or does not start with a quote.'
        }
        Write-Output 'PASS UTF-8 bytes: no BOM; first byte is 0x22'
    }
    catch {
        $failed = $true
        Write-Output "FAIL UTF-8 bytes: $($_.Exception.Message)"
    }
    finally {
        Remove-Item -LiteralPath $tempPath -Force
    }
}
catch {
    $failed = $true
    Write-Output "FAIL setup: $($_.Exception.Message)"
}

Write-Output "PowerShell version: $($PSVersionTable.PSVersion)"
if ($failed) { exit 1 }
