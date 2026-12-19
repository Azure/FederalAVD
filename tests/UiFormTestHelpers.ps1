function ConvertTo-CuiAst {
    param([string] $Expression)
    $text = $Expression.Substring(1, $Expression.Length - 2)
    $matches = [regex]::Matches($text, '\s*(=>|[(),.{}:\[\]]|"(?:[^"\\]|\\.)*"|''(?:[^'']|'''')*''|\$?[A-Za-z_][A-Za-z0-9_]*|\d+)')
    if (($matches.Value -join '') -ne $text) { throw "Unrecognized expression token: $Expression" }
    $state = @{ Tokens = @($matches | ForEach-Object { $_.Groups[1].Value }); Position = 0 }
    function Read-CuiNode($State) {
        $token = $State.Tokens[$State.Position++]
        if ($token -eq '{') {
            $properties = @{}
            while ($State.Tokens[$State.Position] -ne '}') {
                $key = ConvertFrom-Json -InputObject $State.Tokens[$State.Position++]
                if ($State.Tokens[$State.Position++] -ne ':') { throw 'Expected object property separator' }
                $properties[$key] = Read-CuiNode $State
                if ($State.Tokens[$State.Position] -ne ',') { break }
                $State.Position++
            }
            if ($State.Tokens[$State.Position++] -ne '}') { throw 'Expected object closing brace' }
            return @{ Kind = 'object'; Properties = $properties }
        }
        if ($token -eq '(') {
            $parameter = $State.Tokens[$State.Position++]
            if ($State.Tokens[$State.Position++] -ne ')' -or $State.Tokens[$State.Position++] -ne '=>') {
                throw 'Expected lambda'
            }
            return @{ Kind = 'lambda'; Parameter = $parameter; Body = (Read-CuiNode $State) }
        }
        if ($token.StartsWith("'")) {
            $node = @{ Kind = 'literal'; Value = $token.Substring(1, $token.Length - 2).Replace("''", "'") }
        } elseif ($token.StartsWith('"')) {
            $node = @{ Kind = 'literal'; Value = (ConvertFrom-Json -InputObject $token) }
        } elseif ($token -match '^\d+$') {
            $node = @{ Kind = 'literal'; Value = [int] $token }
        } elseif ($token -in @('true', 'false')) {
            $node = @{ Kind = 'literal'; Value = ($token -eq 'true') }
        } elseif ($State.Position -lt $State.Tokens.Count -and $State.Tokens[$State.Position] -eq '(') {
            $State.Position++
            $arguments = [System.Collections.Generic.List[object]]::new()
            if ($State.Tokens[$State.Position] -ne ')') {
                while ($true) {
                    $arguments.Add((Read-CuiNode $State))
                    if ($State.Tokens[$State.Position] -ne ',') { break }
                    $State.Position++
                }
            }
            if ($State.Tokens[$State.Position++] -ne ')') { throw "Expected ')' in $token" }
            $node = @{ Kind = 'call'; Name = $token; Arguments = $arguments.ToArray() }
        } else {
            $node = @{ Kind = 'variable'; Name = $token }
        }
        while ($State.Position -lt $State.Tokens.Count -and $State.Tokens[$State.Position] -in @('.', '[')) {
            $accessor = $State.Tokens[$State.Position++]
            if ($accessor -eq '[') {
                $index = Read-CuiNode $State
                if ($State.Tokens[$State.Position++] -ne ']') { throw 'Expected index closing bracket' }
                $node = @{ Kind = 'index'; Object = $node; Index = $index }
                continue
            }
            $node = @{ Kind = 'member'; Object = $node; Name = $State.Tokens[$State.Position++] }
        }
        return $node
    }
    $result = Read-CuiNode $state
    if ($state.Position -ne $state.Tokens.Count) { throw 'Unexpected trailing expression tokens' }
    return $result
}

function Test-CuiEmpty($Value) {
    return ($null -eq $Value -or ($Value -is [string] -and $Value.Length -eq 0) -or
        ($Value -is [array] -and $Value.Count -eq 0) -or
        ($Value -is [System.Collections.IDictionary] -and $Value.Count -eq 0))
}

function Invoke-CuiAst($Node, $Variables, $Steps, [bool] $PortalLambdaScope = $false) {
    switch ($Node.Kind) {
        literal { return ,$Node.Value }
        object {
            $result = @{}
            foreach ($key in $Node.Properties.Keys) {
                $result[$key] = Invoke-CuiAst $Node.Properties[$key] $Variables $Steps $PortalLambdaScope
            }
            return ,$result
        }
        variable {
            if (-not $Variables.ContainsKey($Node.Name)) { throw "Unresolved lambda variable: $($Node.Name)" }
            return ,$Variables[$Node.Name]
        }
        member {
            $value = Invoke-CuiAst $Node.Object $Variables $Steps $PortalLambdaScope
            if ($null -eq $value) { return $null }
            return ,$value.($Node.Name)
        }
        index {
            $value = Invoke-CuiAst $Node.Object $Variables $Steps $PortalLambdaScope
            $index = Invoke-CuiAst $Node.Index $Variables $Steps $PortalLambdaScope
            return ,$value[$index]
        }
        call {
            if ($Node.Name -eq 'if') {
                $condition = Invoke-CuiAst $Node.Arguments[0] $Variables $Steps $PortalLambdaScope
                $branch = if ($condition) { 1 } else { 2 }
                return ,(Invoke-CuiAst $Node.Arguments[$branch] $Variables $Steps $PortalLambdaScope)
            }
            if ($Node.Name -in @('map', 'filter')) {
                $items = Invoke-CuiAst $Node.Arguments[0] $Variables $Steps $PortalLambdaScope
                if ($null -eq $items) { throw "$($Node.Name) evaluated before its array was ready" }
                $lambda = $Node.Arguments[1]
                if ($lambda.Body.Kind -eq 'object') { throw 'Object-literal lambda bodies are not supported by the Portal parser.' }
                $result = [System.Collections.Generic.List[object]]::new()
                foreach ($item in $items) {
                    $scope = if ($PortalLambdaScope) { @{} } else { $Variables.Clone() }
                    $scope[$lambda.Parameter] = $item
                    $value = Invoke-CuiAst $lambda.Body $scope $Steps $PortalLambdaScope
                    if ($Node.Name -eq 'map') { $result.Add($value) }
                    elseif ($value) { $result.Add($item) }
                }
                return ,$result.ToArray()
            }
            $arguments = [System.Collections.Generic.List[object]]::new()
            foreach ($argument in $Node.Arguments) {
                $arguments.Add((Invoke-CuiAst $argument $Variables $Steps $PortalLambdaScope))
            }
            switch ($Node.Name) {
                steps { return ,$Steps[$arguments[0]] }
                parse { return ,(ConvertFrom-Json -InputObject $arguments[0] -AsHashtable -NoEnumerate) }
                string {
                    return (ConvertTo-Json -InputObject $arguments[0] -Depth 100 -Compress)
                }
                empty { return (Test-CuiEmpty $arguments[0]) }
                length {
                    if ($arguments[0] -is [string]) { return $arguments[0].Length }
                    return $arguments[0].Count
                }
                coalesce {
                    foreach ($argument in $arguments) {
                        if ($null -ne $argument) { return ,$argument }
                    }
                    return $null
                }
                not { return (-not $arguments[0]) }
                and { return (-not (@($arguments | Where-Object { -not $_ }).Count -gt 0)) }
                or { return (@($arguments | Where-Object { $_ }).Count -gt 0) }
                equals { return ($arguments[0] -ceq $arguments[1]) }
                int {
                    if ($null -eq $arguments[0]) { throw 'int evaluated before its value was ready' }
                    return [int] $arguments[0]
                }
                contains {
                    if ($null -eq $arguments[0]) { throw 'contains evaluated before its collection was ready' }
                    if ($arguments[0] -is [string]) { return $arguments[0].Contains([string] $arguments[1]) }
                    if ($arguments[0] -is [System.Collections.IDictionary]) { return $arguments[0].Contains($arguments[1]) }
                    return ($arguments[0] -ccontains $arguments[1])
                }
                startsWith { return $arguments[0].StartsWith($arguments[1], [StringComparison]::Ordinal) }
                toLower {
                    if ($arguments[0] -isnot [string]) { throw 'toLower requires a string value' }
                    return $arguments[0].ToLowerInvariant()
                }
                concat {
                    if ($arguments[0] -is [array]) {
                        $result = [System.Collections.Generic.List[object]]::new()
                        foreach ($argument in $arguments) {
                            foreach ($item in $argument) { $result.Add($item) }
                        }
                        return ,$result.ToArray()
                    }
                    return ($arguments -join '')
                }
                add { return ($arguments[0] + $arguments[1]) }
                sub { return ($arguments[0] - $arguments[1]) }
                range {
                    $result = [System.Collections.Generic.List[object]]::new()
                    for ($index = $arguments[0]; $index -le $arguments[1]; $index++) { $result.Add($index) }
                    return ,$result.ToArray()
                }
                mul { return ($arguments[0] * $arguments[1]) }
                div { return [long][math]::Truncate($arguments[0] / $arguments[1]) }
                join { return ($arguments[0] -join $arguments[1]) }
                replace { return $arguments[0].Replace([string] $arguments[1], [string] $arguments[2]) }
                substring { return $arguments[0].Substring([int] $arguments[1], [int] $arguments[2]) }
                decodeUriComponent { return [System.Uri]::UnescapeDataString([string] $arguments[0]) }
                split { return ,$arguments[0].Split([string] $arguments[1]) }
                skip { return ,@($arguments[0] | Select-Object -Skip $arguments[1]) }
                first { return ,$arguments[0][0] }
                default { throw "Unsupported function: $($Node.Name)" }
            }
        }
        default { throw "Unexpected node kind: $($Node.Kind)" }
    }
}

function Invoke-CuiExpression([string] $Expression, [hashtable] $Steps, [switch] $PortalLambdaScope) {
    if (-not $Expression.StartsWith('[')) { return $Expression }
    return ,(Invoke-CuiAst (ConvertTo-CuiAst $Expression) @{} $Steps $PortalLambdaScope.IsPresent)
}

function Set-CuiValue([hashtable] $Steps, [string] $Reference, $Value) {
    $match = [regex]::Match($Reference, "^steps\('([^']+)'\)\.(.+)$")
    if (-not $match.Success) { throw "Invalid control reference: $Reference" }
    $parts = @($match.Groups[1].Value) + $match.Groups[2].Value.Split('.')
    $current = $Steps
    foreach ($part in $parts[0..($parts.Count - 2)]) {
        if (-not $current.ContainsKey($part)) { $current[$part] = @{} }
        $current = $current[$part]
    }
    $current[$parts[-1]] = $Value
}

function ConvertFrom-CuiAst($Node) {
    switch ($Node.Kind) {
        literal {
            if ($Node.Value -is [string]) { return "'$($Node.Value.Replace("'", "''"))'" }
            return ([string] $Node.Value).ToLowerInvariant()
        }
        member { return "$(ConvertFrom-CuiAst $Node.Object).$($Node.Name)" }
        index { return "$(ConvertFrom-CuiAst $Node.Object)[$(ConvertFrom-CuiAst $Node.Index)]" }
        object {
            $properties = foreach ($key in $Node.Properties.Keys) {
                "$(ConvertTo-Json -InputObject $key -Compress): $(ConvertFrom-CuiAst $Node.Properties[$key])"
            }
            return "{$($properties -join ', ')}"
        }
        variable { return $Node.Name }
        lambda { return "($($Node.Parameter)) => $(ConvertFrom-CuiAst $Node.Body)" }
        call { return "$($Node.Name)($((@($Node.Arguments | ForEach-Object { ConvertFrom-CuiAst $_ })) -join ', '))" }
    }
}

function Get-CuiObjectProperties([string] $Expression) {
    $node = ConvertTo-CuiAst $Expression
    if ($node.Name -eq 'first' -and $node.Arguments[0].Name -eq 'map') {
        $node = $node.Arguments[0].Arguments[1].Body
    }
    if ($node.Kind -eq 'object') { return $node.Properties }
    if ($node.Name -ne 'parse' -or $node.Arguments[0].Name -ne 'concat') {
        throw 'Expected an object literal or parse(concat(...)) expression'
    }
    $properties = @{}
    $arguments = $node.Arguments[0].Arguments
    for ($index = 0; $index -lt $arguments.Count - 1; $index++) {
        $argument = $arguments[$index]
        if ($argument.Kind -ne 'literal' -or $argument.Value -isnot [string]) { continue }
        $key = [regex]::Match($argument.Value, '^[{,]"([^"]+)":("?)$')
        if (-not $key.Success) { continue }
        $value = $arguments[++$index]
        if ($value.Name -eq 'replace' -and $value.Arguments[0].Name -eq 'replace') {
            $value = $value.Arguments[0].Arguments[0]
            if ($value.Name -eq 'if' -and $value.Arguments[0].Name -eq 'empty' -and
                $value.Arguments[1].Kind -eq 'literal' -and $value.Arguments[1].Value -eq '') {
                $properties[$key.Groups[1].Value] = $value.Arguments[2]
                continue
            }
            $properties[$key.Groups[1].Value] = $(if ($value.Name -eq 'string') { $value.Arguments[0] } else { $value })
            continue
        }
        if ($value.Name -ne 'string') { throw 'Expected a serialized object property' }
        $properties[$key.Groups[1].Value] = $value.Arguments[0]
    }
    if ($properties.Count -eq 0) { throw 'No serialized object properties found' }
    return $properties
}

function Get-CuiObjectBinding([string] $Expression, [string] $Property) {
    $properties = Get-CuiObjectProperties $Expression
    if (-not $properties.ContainsKey($Property)) { throw "Missing object property: $Property" }
    return "[$(ConvertFrom-CuiAst $properties[$Property])]"
}
