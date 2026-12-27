function Get-OptimizerProfileOperations {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Profile,
        $AirGapped = $false
    )

    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw "Optimizer parse errors: $errors" }
    $main = $ast.EndBlock.Statements |
        Where-Object { $_ -is [System.Management.Automation.Language.TryStatementAst] } |
        Select-Object -Last 1
    if (-not $main) { throw 'Optimizer main block not found.' }

    $allowed = @(
        'cmd', 'ConvertFrom-Json', 'Copy-Item', 'Disable-ScheduledTask', 'Disable-VdiAutologger',
        'Disable-VdiService', 'Disable-VdiTask', 'Disable-WindowsOptionalFeature', 'Expand-Archive',
        'ForEach-Object', 'Get-ChildItem', 'Get-Content', 'Get-Date', 'Get-ItemProperty',
        'Get-ScheduledTask', 'Get-WindowsOptionalFeature', 'Install-ProductPolicyTemplates', 'Invoke-ApplyPolicyQueue',
        'Invoke-WebRequest', 'Join-Path', 'New-Item', 'New-Object', 'Out-Null', 'powercfg.exe',
        'reg.exe', 'Remove-Item', 'Select-Object', 'Set-ItemProperty', 'Set-PolicyValue',
        'Set-Service', 'Sort-Object', 'Split-Path', 'Start-Process', 'Start-Sleep', 'Test-Path',
        'Where-Object', 'Write-Log'
    )
    $commands = $main.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst]
        }, $true)
    foreach ($command in $commands) {
        if ($command.GetCommandName() -notin $allowed) {
            throw "Unexpected optimizer command: $($command.Extent.Text)"
        }
    }

    $operations = [System.Collections.Generic.List[string]]::new()
    function Write-Log { param($Message) }
    function Disable-VdiService { param($Name, $DisplayName) $operations.Add("service|$Name") }
    function Disable-VdiTask { param($TaskPath, $TaskName) $operations.Add("task|$TaskPath$TaskName") }
    function Disable-VdiAutologger { param($Name) $operations.Add("autologger|$Name") }
    function Set-PolicyValue {
        param($Path, $Name, $Value, $Type)
        $operations.Add("policy|$Path|$Name|$($Value -join ',')|$Type")
    }
    function Set-ItemProperty {
        param($Path, $Name, $Value, $Type, [switch] $Force, $ErrorAction)
        $operations.Add("registry|$Path|$Name|$($Value -join ',')|$Type")
    }
    function Set-Service { param($Name, $StartupType, $ErrorAction) $operations.Add("service|$Name|$StartupType") }
    function Get-ScheduledTask {
        param($TaskPath, $TaskName, $ErrorAction)
        if (-not $TaskPath) { $TaskPath = '\' }
        [pscustomobject]@{ TaskPath = $TaskPath; TaskName = $TaskName }
    }
    function Disable-ScheduledTask {
        param($TaskPath, $TaskName, $ErrorAction)
        $operations.Add("task|$TaskPath$TaskName")
    }
    function Get-WindowsOptionalFeature {
        param([switch] $Online, $FeatureName, $ErrorAction)
        [pscustomobject]@{ State = 'Enabled' }
    }
    function Disable-WindowsOptionalFeature {
        param([switch] $Online, $FeatureName, [switch] $NoRestart, $ErrorAction)
        $operations.Add("feature|$FeatureName")
    }
    function powercfg.exe { $operations.Add('power|HighPerformance') }
    function reg.exe { $global:LASTEXITCODE = 0 }
    function Invoke-ApplyPolicyQueue {}
    function Install-ProductPolicyTemplates { param($Product, $Uri, $BlobSuffix, $IdentityClientId, $IdentityApiVersion, $PolicyDefinitionsPath, $RestrictedNetwork) }
    function Test-Path { param($Path) $true }
    function Get-Content { param($Path, [switch] $Raw) 'GPOSetUpdateRing' }
    function Start-Sleep { param($Seconds) }
    function Invoke-WebRequest { throw 'Network access is forbidden in optimizer profile tests.' }
    function New-Object { throw 'Unexpected object creation in optimizer profile tests.' }
    function New-Item { throw 'Unexpected filesystem change in optimizer profile tests.' }
    function Copy-Item { throw 'Unexpected filesystem change in optimizer profile tests.' }
    function Remove-Item { throw 'Unexpected filesystem change in optimizer profile tests.' }
    function Expand-Archive { throw 'Unexpected filesystem change in optimizer profile tests.' }
    function Start-Process { throw 'Unexpected process start in optimizer profile tests.' }
    function cmd { throw 'Unexpected process start in optimizer profile tests.' }
    function Get-ChildItem { throw 'Unexpected filesystem enumeration in optimizer profile tests.' }
    function Get-ItemProperty { throw 'Unexpected registry read in optimizer profile tests.' }

    $OptimizationProfile = $Profile
    $AirGapped = if ($AirGapped) { 'true' } else { 'false' }
    foreach ($name in @('AirGappedBool', 'RunFullOptimization', 'RunNonPersistentSections')) {
        $assignment = @($ast.EndBlock.Statements | Where-Object {
                $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $_.Left.Extent.Text -eq "`$$name"
            })
        if ($assignment.Count -ne 1) { throw "Expected one assignment to $name." }
        . ([scriptblock]::Create($assignment[0].Extent.Text))
    }
    $LogFile = 'test'
    & ([scriptblock]::Create($main.Extent.Text)) | Out-Null
    return ,$operations.ToArray()
}

function Get-OptimizerOperationsHash {
    param([string[]] $Operations)
    $text = ($Operations | Sort-Object) -join "`n"
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToHexString($sha.ComputeHash($bytes)) }
    finally { $sha.Dispose() }
}
