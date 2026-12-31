param(
  [string]$APIVersion,
  [string]$Arguments = '',
  [string]$BlobStorageSuffix,
  [string]$BuildDir = '',
  [string]$Name,
  [string]$SuccessExitCodes = '0,3010',
  [string]$Uri,
  [string]$UserAssignedIdentityClientId
)

$ErrorActionPreference = 'Stop'
$LogFile = "$env:SystemRoot\Logs\$Name.log"

function Write-Log {
  param([string]$Message)
  $Entry = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')] $Message"
  Add-Content -Path $LogFile -Value $Entry -ErrorAction SilentlyContinue
  Write-Output $Entry
}

function Get-WebException {
  param([System.Management.Automation.ErrorRecord]$ErrorRecord)

  $exception = $ErrorRecord.Exception
  while ($exception.InnerException -and -not ($exception -is [System.Net.WebException])) {
    $exception = $exception.InnerException
  }
  return $exception
}

function Get-WebFailureDetail {
  param(
    [System.Management.Automation.ErrorRecord]$ErrorRecord,
    [ValidateSet('ManagedIdentity', 'Download')]
    [string]$Operation
  )

  $exception = Get-WebException -ErrorRecord $ErrorRecord
  $response = $exception.Response
  $statusCode = if ($response -and $null -ne $response.StatusCode) { [int]$response.StatusCode } else { $null }
  $webStatus = if ($exception -is [System.Net.WebException]) { $exception.Status } else { $null }
  $category = if ($Operation -eq 'ManagedIdentity' -and $statusCode -eq 400) {
    'IdentityUnavailable'
  }
  elseif ($webStatus -in @('ConnectFailure', 'ConnectionClosed', 'NameResolutionFailure', 'ProxyNameResolutionFailure', 'ReceiveFailure', 'SendFailure', 'Timeout')) {
    if ($Operation -eq 'ManagedIdentity') { 'ImdsConnectivity' } else { 'StorageConnectivity' }
  }
  elseif ($null -ne $statusCode) {
    "Http$statusCode"
  }
  else {
    'UnexpectedError'
  }

  $parts = @("Category=$category")
  if ($null -ne $statusCode) { $parts += "HTTP=$statusCode" }
  if ($null -ne $webStatus) { $parts += "WebStatus=$webStatus" }
  $parts += "Message=$($exception.Message)"
  if ($response) {
    try {
      $responseStream = $response.GetResponseStream()
      if ($responseStream) {
        $reader = New-Object System.IO.StreamReader($responseStream)
        $responseBody = ($reader.ReadToEnd() -replace '\s+', ' ').Trim()
        $reader.Dispose()
        if (-not [string]::IsNullOrWhiteSpace($responseBody)) {
          if ($responseBody.Length -gt 1000) { $responseBody = $responseBody.Substring(0, 1000) }
          $parts += "Response=$responseBody"
        }
      }
    }
    catch {
      # Preserve the original failure when the response stream cannot be read.
    }
  }
  return $parts -join '; '
}

function Test-TransientManagedIdentityFailure {
  param(
    [System.Management.Automation.ErrorRecord]$ErrorRecord,
    [string]$FailureDetail
  )

  $exception = Get-WebException -ErrorRecord $ErrorRecord
  $response = $exception.Response
  $statusCode = if ($response -and $null -ne $response.StatusCode) { [int]$response.StatusCode } else { $null }
  if ($statusCode -eq 400 -and $FailureDetail -match '"error_description"\s*:\s*"Identity not found"') { return $true }
  if ($statusCode -in @(404, 408, 410, 429, 500, 502, 503, 504)) { return $true }
  if ($exception -is [System.Net.WebException]) {
    return $exception.Status -in @(
      'ConnectFailure',
      'ConnectionClosed',
      'KeepAliveFailure',
      'NameResolutionFailure',
      'PipelineFailure',
      'ProxyNameResolutionFailure',
      'ReceiveFailure',
      'RequestCanceled',
      'SendFailure',
      'Timeout'
    )
  }
  return $false
}

function Get-ManagedIdentityRetryDelaySeconds {
  param([int]$Attempt)

  return [int]([math]::Pow(2, $Attempt + 1) - 2)
}

function Test-TransientDownloadFailure {
  param([System.Management.Automation.ErrorRecord]$ErrorRecord)

  $exception = Get-WebException -ErrorRecord $ErrorRecord
  $response = $exception.Response
  $statusCode = if ($response -and $null -ne $response.StatusCode) { [int]$response.StatusCode } else { $null }
  if ($statusCode -in @(400, 403, 408, 429, 500, 502, 503, 504)) { return $true }
  if ($exception -is [System.Net.WebException]) {
    return $exception.Status -in @(
      'ConnectFailure',
      'ConnectionClosed',
      'KeepAliveFailure',
      'NameResolutionFailure',
      'PipelineFailure',
      'ProxyNameResolutionFailure',
      'ReceiveFailure',
      'RequestCanceled',
      'SendFailure',
      'Timeout'
    )
  }
  return $false
}

function Get-ManagedIdentityTokenResponse {
  param(
    [string]$TokenUri,
    [int]$MaxAttempts = 5
  )

  for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    $responseReceived = $false
    $imdsClient = New-Object System.Net.WebClient
    try {
      $imdsClient.Proxy = $null
      $imdsClient.Headers.Add('Metadata', 'true')
      $responseContent = $imdsClient.DownloadString($TokenUri)
      $responseReceived = $true
      $tokenResponse = $responseContent | ConvertFrom-Json
      if ([string]::IsNullOrWhiteSpace($tokenResponse.access_token)) {
        throw 'Managed identity endpoint returned an empty access token.'
      }
      return $tokenResponse
    }
    catch {
      $failureDetail = Get-WebFailureDetail -ErrorRecord $_ -Operation ManagedIdentity
      $isTransient = $responseReceived -or (Test-TransientManagedIdentityFailure -ErrorRecord $_ -FailureDetail $failureDetail)
      if (-not $isTransient) {
        throw "Managed identity token request failed without retry. $failureDetail"
      }
      if ($attempt -eq $MaxAttempts) {
        throw "Managed identity token request failed after $MaxAttempts attempts. $failureDetail"
      }
      $retryDelaySeconds = Get-ManagedIdentityRetryDelaySeconds -Attempt $attempt
      Write-Log "Managed identity token request attempt $attempt of $MaxAttempts failed. $failureDetail Retrying in $retryDelaySeconds seconds."
      Start-Sleep -Seconds $retryDelaySeconds
    }
    finally {
      $imdsClient.Dispose()
    }
  }
}

function Invoke-ArtifactDownload {
  param(
    [string]$Uri,
    [string]$DestinationPath,
    [string]$TokenUri = '',
    [int]$MaxAttempts = 6,
    [int]$RetryDelaySeconds = 10
  )

  for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    $webClient = New-Object System.Net.WebClient
    try {
      if (-not [string]::IsNullOrWhiteSpace($TokenUri)) {
        Write-Log "Getting access token for artifact download attempt $attempt of $MaxAttempts."
        $tokenResponse = Get-ManagedIdentityTokenResponse -TokenUri $TokenUri
        Write-Log "Managed identity token acquired. Resource=$($tokenResponse.resource); NotBefore=$($tokenResponse.not_before); ExpiresOn=$($tokenResponse.expires_on)"
        $webClient.Headers.Add('x-ms-version', '2017-11-09')
        $webClient.Headers.Add('Authorization', "Bearer $($tokenResponse.access_token)")
      }

      try {
        $webClient.DownloadFile($Uri, $DestinationPath)
        return
      }
      catch {
        $failureDetail = Get-WebFailureDetail -ErrorRecord $_ -Operation Download
        $isTransient = Test-TransientDownloadFailure -ErrorRecord $_
        Remove-Item -Path $DestinationPath -Force -ErrorAction SilentlyContinue
        if (-not $isTransient) {
          throw "Artifact download failed without retry. $failureDetail"
        }
        if ($attempt -eq $MaxAttempts) {
          throw "Artifact download failed after $MaxAttempts attempts. $failureDetail"
        }
        Write-Log "Artifact download attempt $attempt of $MaxAttempts failed. $failureDetail Retrying with a newly requested token in $RetryDelaySeconds seconds."
        Start-Sleep -Seconds $RetryDelaySeconds
      }
    }
    finally {
      $webClient.Dispose()
    }
  }
}

function Split-ArgumentString {
  param([string]$ArgumentString)

  if ([string]::IsNullOrWhiteSpace($ArgumentString)) { return @() }

  $arguments = @()
  $currentArg = ''
  $inQuotes = $false
  $quoteChar = $null
  $parenDepth = 0  # tracks @(...) nesting; spaces inside are not token separators

  for ($i = 0; $i -lt $ArgumentString.Length; $i++) {
    $char = $ArgumentString[$i]
    if (!$inQuotes -and (($char -eq '"' -and ($i -eq 0 -or $ArgumentString[$i - 1] -ne '\')) -or $char -eq "'")) {
      $inQuotes = $true
      $quoteChar = $char
      $currentArg += $char
    }
    elseif ($inQuotes -and $char -eq $quoteChar) {
      $inQuotes = $false
      $quoteChar = $null
      $currentArg += $char
    }
    elseif (!$inQuotes -and $char -eq '(' -and $currentArg -match '@$') {
      $parenDepth++
      $currentArg += $char
    }
    elseif (!$inQuotes -and $char -eq ')' -and $parenDepth -gt 0) {
      $parenDepth--
      $currentArg += $char
    }
    elseif ($char -eq ' ' -and !$inQuotes -and $parenDepth -eq 0) {
      if ($currentArg.Length -gt 0) {
        $value = $currentArg.Trim('"').Trim("'")
        if ($value -eq 'true') { $arguments += '$true' }
        elseif ($value -eq 'false') { $arguments += '$false' }
        else { $arguments += $value }
        $currentArg = ''
      }
    }
    else {
      $currentArg += $char
    }
  }
  if ($currentArg.Length -gt 0) {
    $value = $currentArg.Trim('"').Trim("'")
    if ($value -eq 'true') { $arguments += '$true' }
    elseif ($value -eq 'false') { $arguments += '$false' }
    else { $arguments += $value }
  }
  return $arguments
}

function Split-MsiArgumentString {
  param([string]$ArgumentString)

  if ([string]::IsNullOrWhiteSpace($ArgumentString)) { return @() }

  $arguments = @()
  $currentArgument = [System.Text.StringBuilder]::new()
  $inQuotes = $false

  for ($index = 0; $index -lt $ArgumentString.Length; $index++) {
    $character = $ArgumentString[$index]
    if ($character -eq '"') {
      $inQuotes = -not $inQuotes
    }
    elseif ([char]::IsWhiteSpace($character) -and -not $inQuotes) {
      if ($currentArgument.Length -gt 0) {
        $arguments += $currentArgument.ToString()
        $null = $currentArgument.Clear()
      }
    }
    else {
      $null = $currentArgument.Append($character)
    }
  }

  if ($inQuotes) { throw 'MSI arguments contain an unterminated double quote.' }
  if ($currentArgument.Length -gt 0) { $arguments += $currentArgument.ToString() }
  return $arguments
}

function ConvertTo-WindowsCommandLineArgument {
  param([AllowEmptyString()][string]$Argument)

  if ($Argument.Length -gt 0 -and $Argument -notmatch '[\s"]') { return $Argument }

  $quotedArgument = [System.Text.StringBuilder]::new()
  $null = $quotedArgument.Append('"')
  $backslashCount = 0
  foreach ($character in $Argument.ToCharArray()) {
    if ($character -eq '\') {
      $backslashCount++
    }
    elseif ($character -eq '"') {
      $null = $quotedArgument.Append(('\' * (($backslashCount * 2) + 1)))
      $null = $quotedArgument.Append('"')
      $backslashCount = 0
    }
    else {
      $null = $quotedArgument.Append(('\' * $backslashCount))
      $null = $quotedArgument.Append($character)
      $backslashCount = 0
    }
  }
  $null = $quotedArgument.Append(('\' * ($backslashCount * 2)))
  $null = $quotedArgument.Append('"')
  return $quotedArgument.ToString()
}

function Get-MsiArgumentList {
  param(
    [string]$InstallerPath,
    [string]$ArgumentString
  )

  [string[]]$msiArguments = @(
    Split-MsiArgumentString -ArgumentString $ArgumentString |
      Where-Object { -not [string]::IsNullOrEmpty($_) }
  )
  if ($msiArguments | Where-Object { $_ -match '^/(i|package|x|uninstall)$' }) {
    throw 'Do not specify an MSI package operation or path. The downloaded MSI is installed automatically.'
  }
  if ($msiArguments | Where-Object { $_ -match '^/(forcerestart|promptrestart)$' }) {
    throw 'MSI arguments cannot request or prompt for a restart.'
  }

  $msiArguments = @('/i', $InstallerPath) + $msiArguments
  if (-not ($msiArguments | Where-Object { $_ -match '^/(qn|quiet)$' })) {
    $msiArguments += '/quiet'
  }
  if (-not ($msiArguments | Where-Object { $_ -ieq '/norestart' })) {
    $msiArguments += '/norestart'
  }
  return $msiArguments
}

function ConvertTo-ArtifactInvocation {
  param([string]$ArgumentString)

  # Arguments use native PowerShell syntax so that PowerShell binds every parameter type itself.
  # The text becomes part of a script block, so only literal values are accepted.
  $commandText = "x $("$ArgumentString".Trim())"
  $tokens = $null
  $parseErrors = $null
  $syntaxTree = [System.Management.Automation.Language.Parser]::ParseInput($commandText, [ref]$tokens, [ref]$parseErrors)
  $hint = 'Enclose text values in single quotes.'
  if ($parseErrors) { throw "Invalid artifact arguments: $($parseErrors[0].Message) $hint" }
  if ($syntaxTree.EndBlock.Statements.Count -ne 1 -or ($tokens | Where-Object { $_.Kind -eq 'Comment' })) {
    throw "Invalid artifact arguments: ';', '#', and line breaks are not allowed outside quotes. $hint"
  }

  $command = $syntaxTree.EndBlock.Statements[0].PipelineElements[0]
  $literalNodeTypes = @(
    'ScriptBlockAst', 'NamedBlockAst', 'PipelineAst', 'StatementBlockAst', 'CommandExpressionAst',
    'CommandParameterAst', 'StringConstantExpressionAst', 'ConstantExpressionAst', 'ArrayLiteralAst',
    'ArrayExpressionAst', 'ParenExpressionAst', 'HashtableAst'
  )
  foreach ($node in $syntaxTree.FindAll({ $true }, $true)) {
    $isLiteral = $node.GetType().Name -in $literalNodeTypes -or [object]::ReferenceEquals($node, $command)
    if ($node -is [System.Management.Automation.Language.VariableExpressionAst]) {
      $isLiteral = -not $node.Splatted -and $node.VariablePath.UserPath -in @('true', 'false', 'null')
    }
    if (-not $isLiteral) {
      throw "Invalid artifact arguments: '$($node.Extent.Text)' is not a literal value. $hint"
    }
  }

  # Unquoted true and false are accepted as Booleans, the same as $true and $false.
  $booleanWords = @($command.CommandElements | Where-Object {
      $_ -is [System.Management.Automation.Language.StringConstantExpressionAst] -and
      $_.StringConstantType -eq 'BareWord' -and $_.Value -in @('true', 'false')
    })
  for ($index = $booleanWords.Count - 1; $index -ge 0; $index--) {
    $commandText = $commandText.Insert($booleanWords[$index].Extent.StartOffset, '$')
  }

  # The status must be read here because $? is lost when this script block returns.
  return [scriptblock]::Create("param(`$__ArtifactPath, `$__Status)`n& `$__ArtifactPath $($commandText.Substring(2))`n`$__Status.Succeeded = `$?")
}

function ConvertTo-SuccessExitCodes {
  param([string]$Value)

  if ([string]::IsNullOrWhiteSpace($Value)) {
    throw 'SuccessExitCodes cannot be empty.'
  }

  $exitCodes = [System.Collections.Generic.List[int]]::new()
  foreach ($item in $Value.Split(',')) {
    $exitCode = 0
    if (-not [int]::TryParse($item.Trim(), [ref]$exitCode)) {
      throw "SuccessExitCodes contains invalid integer '$($item.Trim())'."
    }
    if (-not $exitCodes.Contains($exitCode)) {
      $exitCodes.Add($exitCode)
    }
  }
  return [int[]]$exitCodes
}

function Test-ArtifactExecutionSuccess {
  param(
    [int]$ExitCode,
    [int[]]$AcceptedExitCodes,
    [bool]$InvocationSucceeded,
    [bool]$IsPowerShellScript = $false
  )

  # A PowerShell invocation can fail without setting LASTEXITCODE. Do not allow the initialized
  # value of 0 to mask that failure. An explicit nonzero exit sets $? to false but remains valid
  # when the exit code is accepted.
  if ($IsPowerShellScript -and -not $InvocationSucceeded -and $ExitCode -eq 0) {
    return $false
  }
  return $ExitCode -in $AcceptedExitCodes
}

try {
  Write-Log "Starting '$Name' customization."
  Write-Log ($PSBoundParameters | Format-Table -AutoSize | Out-String)

  $AcceptedExitCodes = ConvertTo-SuccessExitCodes -Value $SuccessExitCodes
  Write-Log "Accepted success exit codes: $($AcceptedExitCodes -join ', ')."

  If ($Arguments -eq '') { $Arguments = $null }

  If ($BuildDir -ne '') {
    $TempDir = Join-Path $BuildDir -ChildPath $Name
  }
  Else {
    $TempDir = Join-Path $Env:TEMP -ChildPath $Name
  }
  New-Item -Path $TempDir -ItemType Directory -Force | Out-Null

  # Force TLS 1.2  -  fresh marketplace images default to TLS 1.0/1.1 which Azure Storage rejects.
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

  $TokenUri = ''
  If ($Uri -match $BlobStorageSuffix -and $UserAssignedIdentityClientId -ne '') {
    $StorageEndpoint = ($Uri -split '://')[0] + '://' + ($Uri -split '/')[2] + '/'
    $TokenUri = "http://169.254.169.254/metadata/identity/oauth2/token?api-version=$APIVersion&resource=$StorageEndpoint&client_id=$UserAssignedIdentityClientId"
  }

  $SourceFileName = ($Uri -split '/')[-1]
  Write-Log "Downloading '$Uri' to '$TempDir'."
  $DestFile = Join-Path -Path $TempDir -ChildPath $SourceFileName
  Invoke-ArtifactDownload -Uri $Uri -DestinationPath $DestFile -TokenUri $TokenUri
  Start-Sleep -Seconds 10

  If (!(Test-Path -Path $DestFile)) {
    Write-Log "Download completed but '$DestFile' not found on disk."
    Exit 1
  }
  Write-Log 'Download complete.'

  Set-Location -Path $TempDir
  $Ext = [System.IO.Path]::GetExtension($DestFile).ToLower().Replace('.', '')
  $env:SUPPRESS_FILELOG = '1'
  try {
    switch ($Ext) {
      'exe' {
        If ($Arguments) {
          Write-Log "Executing '`"$DestFile`" $Arguments'"
          $Install = Start-Process -FilePath "$DestFile" -ArgumentList (Split-ArgumentString -ArgumentString $Arguments) -NoNewWindow -Wait -PassThru
          Write-Log "Installation ended with exit code $($Install.ExitCode)."
        }
        Else {
          Write-Log "Executing '$DestFile'"
          $Install = Start-Process -FilePath "$DestFile" -NoNewWindow -Wait -PassThru
          Write-Log "Installation ended with exit code $($Install.ExitCode)."
        }
        if (-not (Test-ArtifactExecutionSuccess -ExitCode $Install.ExitCode -AcceptedExitCodes $AcceptedExitCodes -InvocationSucceeded $true)) {
          throw "EXE installation failed with exit code $($Install.ExitCode)."
        }
        if ($Install.ExitCode -in @(1641, 3010)) {
          Write-Log "EXE installation completed successfully with exit code $($Install.ExitCode). A reboot is required."
        }
      }
      'msi' {
        $MsiArguments = Get-MsiArgumentList -InstallerPath $DestFile -ArgumentString $Arguments
        $MsiCommandLine = ($MsiArguments | ForEach-Object { ConvertTo-WindowsCommandLineArgument -Argument $_ }) -join ' '
        Write-Log "Executing 'msiexec.exe $MsiCommandLine'"
        $MsiExec = Start-Process -FilePath msiexec.exe -ArgumentList $MsiCommandLine -Wait -PassThru
        Write-Log "Installation ended with exit code $($MsiExec.ExitCode)."
        if (-not (Test-ArtifactExecutionSuccess -ExitCode $MsiExec.ExitCode -AcceptedExitCodes $AcceptedExitCodes -InvocationSucceeded $true)) {
          throw "MSI installation failed with exit code $($MsiExec.ExitCode)."
        }
        if ($MsiExec.ExitCode -in @(1641, 3010)) {
          Write-Log "MSI installation completed successfully with exit code $($MsiExec.ExitCode). A reboot is required."
        }
      }
      'bat' {
        If ($Arguments) {
          Write-Log "Executing 'cmd.exe `"$DestFile`" $Arguments'"
          $BatArgs = Split-ArgumentString -ArgumentString $Arguments
          If ($BatArgs -notcontains $DestFile) { $BatArgs = @("$DestFile") + $BatArgs }
          $BatProcess = Start-Process -FilePath cmd.exe -ArgumentList $BatArgs -Wait -PassThru
        }
        Else {
          Write-Log "Executing 'cmd.exe `"$DestFile`"'"
          $BatProcess = Start-Process -FilePath cmd.exe -ArgumentList "`"$DestFile`"" -Wait -PassThru
        }
        Write-Log "Batch script ended with exit code $($BatProcess.ExitCode)."
        if (-not (Test-ArtifactExecutionSuccess -ExitCode $BatProcess.ExitCode -AcceptedExitCodes $AcceptedExitCodes -InvocationSucceeded $true)) {
          throw "Batch script failed with exit code $($BatProcess.ExitCode)."
        }
        if ($BatProcess.ExitCode -in @(1641, 3010)) {
          Write-Log "Batch script completed successfully with exit code $($BatProcess.ExitCode). A reboot is required."
        }
      }
      'ps1' {
        Write-Log "Calling '$DestFile' with arguments '$Arguments'"
        $invocation = ConvertTo-ArtifactInvocation -ArgumentString $Arguments
        $status = @{ Succeeded = $false }
        # A local $LASTEXITCODE would hide the value set by the script's 'exit' statement.
        $global:LASTEXITCODE = 0
        & $invocation $DestFile $status *>&1 | ForEach-Object { $line = "$_"; Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue; $line }
        $ScriptSucceeded = $status.Succeeded
        # A successful script can leave a nonzero code behind from a native command; ignore it.
        $ScriptExitCode = if ($ScriptSucceeded) { 0 } else { $global:LASTEXITCODE }
        if (-not (Test-ArtifactExecutionSuccess -ExitCode $ScriptExitCode -AcceptedExitCodes $AcceptedExitCodes -InvocationSucceeded $ScriptSucceeded -IsPowerShellScript $true)) {
          throw "Script '$DestFile' failed with exit code $ScriptExitCode."
        }
        if ($ScriptExitCode -in @(1641, 3010)) {
          Write-Log "Script '$DestFile' completed successfully with exit code $ScriptExitCode. A reboot is required."
        }
      }
      'zip' {
        $DestinationPath = Join-Path -Path $TempDir -ChildPath ([System.IO.Path]::GetFileNameWithoutExtension($SourceFileName))
        Write-Log "Extracting '$DestFile' to '$DestinationPath'."
        Expand-Archive -Path $DestFile -DestinationPath $DestinationPath -Force
        Write-Log "Finding PowerShell script in '$DestinationPath'."
        $PSScript = (Get-ChildItem -Path $DestinationPath -Filter '*.ps1').FullName
        If ($PSScript.Count -gt 1) { $PSScript = $PSScript[0] }
        Write-Log "Calling '$PSScript' with arguments '$Arguments'"
        $invocation = ConvertTo-ArtifactInvocation -ArgumentString $Arguments
        $status = @{ Succeeded = $false }
        $global:LASTEXITCODE = 0
        & $invocation $PSScript $status *>&1 | ForEach-Object { $line = "$_"; Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue; $line }
        $ScriptSucceeded = $status.Succeeded
        $ScriptExitCode = if ($ScriptSucceeded) { 0 } else { $global:LASTEXITCODE }
        if (-not (Test-ArtifactExecutionSuccess -ExitCode $ScriptExitCode -AcceptedExitCodes $AcceptedExitCodes -InvocationSucceeded $ScriptSucceeded -IsPowerShellScript $true)) {
          throw "Script '$PSScript' failed with exit code $ScriptExitCode."
        }
        if ($ScriptExitCode -in @(1641, 3010)) {
          Write-Log "Script '$PSScript' completed successfully with exit code $ScriptExitCode. A reboot is required."
        }
      }
    }
  }
  finally {
    $env:SUPPRESS_FILELOG = $null
  }

  If ((Split-Path $TempDir -Parent) -eq $Env:TEMP) {
    Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue
  }
  Write-Log "'$Name' customization complete."
}
catch {
  Write-Log "FATAL: $($_.Exception.GetType().FullName): $($_.Exception.Message)"
  If ($_.Exception.InnerException) {
    Write-Log "Inner exception: $($_.Exception.InnerException.Message)"
  }
  Write-Log $_.ScriptStackTrace
  Exit 1
}