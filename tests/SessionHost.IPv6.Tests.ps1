BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $scriptPath = Join-Path $repoRoot 'deployments\shared\scripts\Initialize-SessionHost.ps1'
    $source = Get-Content -LiteralPath $scriptPath -Raw
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$parseErrors)
    $preferenceBlocks = @($ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.IfStatementAst] -and
            $node.Clauses[0].Item1.Extent.Text -eq "`$EnableIPv6 -eq 'true'"
    }, $true))
    $preferenceScript = [scriptblock]::Create($preferenceBlocks[0].Extent.Text)
    $binder = [scriptblock]::Create($ast.ParamBlock.Extent.Text + "`nreturn `$EnableIPv6")
    function Write-Log { param($Message, $Category) }
}

Describe 'Session-host IPv4 preference with IPv6 enabled' {
    BeforeEach {
        Mock New-Item {}
        Mock New-ItemProperty {}
        Mock Write-Log {}
    }

    It 'parses as ASCII and declares an optional validated Run Command string' {
        $parseErrors.Count | Should -Be 0
        $source | Should -Not -Match '[^\x00-\x7F]'
        $parameter = $ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'EnableIPv6' }
        $parameter.StaticType | Should -Be ([string])
        & $binder -TimeZone UTC | Should -BeExactly 'false'
        & $binder -TimeZone UTC -EnableIPv6 true | Should -BeExactly 'true'
        & $binder -TimeZone UTC -EnableIPv6 false | Should -BeExactly 'false'
        { & $binder -TimeZone UTC -EnableIPv6 invalid } | Should -Throw
    }

    It 'writes exactly DWORD 0x20 and reports the restart requirement on each invocation' {
        $EnableIPv6 = 'true'
        1..2 | ForEach-Object { & $preferenceScript }
        Should -Invoke New-Item -Times 2 -Exactly -ParameterFilter {
            $Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' -and $Force -and $ErrorAction -eq 'Stop'
        }
        Should -Invoke New-ItemProperty -Times 2 -Exactly -ParameterFilter {
            $Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' -and
                $Name -eq 'DisabledComponents' -and $PropertyType -eq 'DWord' -and
                $Value -eq 32 -and $Force -and $ErrorAction -eq 'Stop'
        }
        Should -Invoke Write-Log -Times 2 -Exactly -ParameterFilter {
            $Message -match 'IPv6 enabled' -and $Message -match 'Restart' -and $Message -match 'does not restart'
        }
        $preferenceScript.ToString() | Should -Not -Match 'Restart-Computer|Disable-NetAdapterBinding'
        $preferenceBlocks.Count | Should -Be 1
        ([regex]::Matches($source, "-Name 'DisabledComponents'")).Count | Should -Be 1
    }

    It 'does not touch existing preferences when IPv6 is disabled' {
        $EnableIPv6 = 'false'
        & $preferenceScript
        Should -Invoke New-Item -Times 0 -Exactly
        Should -Invoke New-ItemProperty -Times 0 -Exactly
    }

    It 'propagates registry failures for the initialization error handler' {
        $EnableIPv6 = 'true'
        Mock New-ItemProperty { throw 'Registry write denied' }
        { & $preferenceScript } | Should -Throw '*Registry write denied*'
        Should -Invoke Write-Log -Times 0 -Exactly
    }
}

Describe 'Compiled session-host IPv6 initialization contract' {
    It 'forwards the NIC flag and embeds the current initializer in <Template>' -TestCases @(
        @{ Template = 'deployments\hostpools\hostpool.json' }
        @{ Template = 'deployments\hostpoolPoc\hostpoolPoc.json' }
        @{ Template = 'deployments\add-ons\sessionHosts\main.json' }
        @{ Template = 'deployments\add-ons\sessionHostReplacer\main.json' }
    ) {
        param($Template)
        function Get-InitializationCommands($Node, $Variables = @{}) {
            if ($Node -is [System.Collections.IDictionary]) {
                if ($Node.Contains('resources') -and $Node.Contains('variables')) {
                    $Variables = $Node.variables
                }
                if ($Node.type -eq 'Microsoft.Compute/virtualMachines/runCommands') {
                    $embeddedScript = [string]$Node.properties.source.script
                    if ($embeddedScript -match "^\[{1,2}variables\('([^']+)'\)\]$") {
                        $embeddedScript = $Variables[$Matches[1]]
                    }
                    if ($embeddedScript.StartsWith('[[')) {
                        $embeddedScript = $embeddedScript.Substring(1)
                    }
                    if ($embeddedScript -like "*`$Script:Name = 'Initialize-SessionHost'*") {
                        @{ Command = $Node; Script = $embeddedScript }
                    }
                }
                foreach ($value in $Node.Values) { Get-InitializationCommands $value $Variables }
            }
            elseif ($Node -is [array]) {
                foreach ($value in $Node) { Get-InitializationCommands $value $Variables }
            }
        }
        $templateObject = Get-Content (Join-Path $repoRoot $Template) -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $commands = @(Get-InitializationCommands $templateObject)
        $commands.Count | Should -Be 1
        $argument = @($commands[0].Command.properties.parameters | Where-Object name -eq EnableIPv6)
        $argument.Count | Should -Be 1
        ($argument[0].value -replace '^\[\[', '[') | Should -BeExactly "[if(parameters('enableIPv6'), 'true', 'false')]"
        $commands[0].Script | Should -BeExactly $source
        $commands[0].Command.properties.treatFailureAsDeploymentFailure | Should -BeTrue
    }
}
