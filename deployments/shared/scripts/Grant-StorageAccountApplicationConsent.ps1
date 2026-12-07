[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [string]$AppDisplayNamePrefix,

    [Parameter(Mandatory = $true)]
    [ValidateRange(1, 2147483647)]
    [int]$StorageCount,

    [Parameter(Mandatory = $true)]
    [ValidateRange(0, 2147483647)]
    [int]$StorageIndex,

    [Parameter(Mandatory = $true)]
    [string]$ClientId,

    [Parameter(Mandatory = $true)]
    [string]$GraphEndpoint
)

$ErrorActionPreference = "Stop"

$logPath = "C:\Windows\Logs"
$logFile = Join-Path -Path $logPath -ChildPath "Grant-StorageAccountApplicationConsent-$(Get-Date -Format 'yyyyMMdd-HHmm').log"
Start-Transcript -Path $logFile -Force

function Get-GraphAccessToken {
    param (
        [Parameter(Mandatory = $true)]
        [string] $Resource,

        [Parameter(Mandatory = $true)]
        [string] $ClientId
    )

    $tokenUri = "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=$Resource&client_id=$ClientId"
    $response = Invoke-RestMethod -Headers @{ Metadata = "true" } -Uri $tokenUri
    if (-not $response -or -not $response.access_token) {
        throw "Failed to obtain access token for $Resource from IMDS."
    }
    return $response.access_token
}

function Invoke-GraphApiWithRetry {
    param (
        [Parameter(Mandatory = $true)]
        [string] $GraphEndpoint,

        [Parameter(Mandatory = $true)]
        [string] $AccessToken,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Get', 'Post', 'Patch', 'Delete')]
        [string] $Method,

        [Parameter(Mandatory = $true)]
        [string] $Uri,

        [Parameter()]
        [string] $Body,

        [Parameter()]
        [hashtable] $Headers = @{},

        [Parameter()]
        [string] $ClientId = $script:ClientId
    )

    $graphBase = if ($GraphEndpoint[-1] -eq '/') {
        $GraphEndpoint.Substring(0, $GraphEndpoint.Length - 1)
    } else {
        $GraphEndpoint
    }

    $requestHeaders = $Headers.Clone()
    $requestHeaders['Authorization'] = "Bearer $AccessToken"
    if (-not $requestHeaders.ContainsKey('Content-Type')) {
        $requestHeaders['Content-Type'] = 'application/json'
    }

    # List of endpoints to try. Tokens are audience-specific, so the DoD endpoint gets its own token.
    $endpointsToTry = @(
        @{ Endpoint = $graphBase; Token = $AccessToken }
    )

    if ($graphBase -eq 'https://graph.microsoft.us') {
        $endpointsToTry += @{ Endpoint = 'https://dod-graph.microsoft.us'; Token = $null }
    }

    foreach ($endpointConfig in $endpointsToTry) {
        $endpoint = $endpointConfig.Endpoint
        try {
            if (-not $endpointConfig.Token) {
                $endpointConfig.Token = Get-GraphAccessToken -Resource $endpoint -ClientId $ClientId
            }
            $requestHeaders['Authorization'] = "Bearer $($endpointConfig.Token)"
            $attemptUri = "$endpoint$Uri"

            $params = @{
                Uri     = $attemptUri
                Method  = $Method
                Headers = $requestHeaders
            }

            if ($Body -and $Method -in @('Post', 'Patch')) {
                $params['Body'] = $Body
            }

            $result = Invoke-RestMethod @params

            if ($endpoint -ne $graphBase) {
                Write-Warning "Graph API call succeeded with alternate endpoint: $endpoint"
                Write-Warning "Consider updating GraphEndpoint parameter to: $endpoint"
            }

            return $result
        }
        catch {
            $statusCode = $null

            if ($_.Exception.Response) {
                $statusCode = [int]$_.Exception.Response.StatusCode
            }

            $errorDetails = ""
            try {
                if ($_.Exception.Response) {
                    $responseStream = $_.Exception.Response.GetResponseStream()
                    $reader = New-Object System.IO.StreamReader($responseStream)
                    $responseBody = $reader.ReadToEnd()
                    $reader.Close()
                    $responseStream.Close()

                    $errorObj = $responseBody | ConvertFrom-Json
                    if ($errorObj.error) {
                        $errorDetails = "`n  Error Code: $($errorObj.error.code)`n  Error Message: $($errorObj.error.message)"
                        if ($errorObj.error.details) {
                            $errorDetails += "`n  Details: $($errorObj.error.details | ConvertTo-Json -Compress)"
                        }
                    }
                }
            }
            catch {
                # If we can't parse error details, just continue
            }

            if ($statusCode -in @(401, 403) -and $endpoint -ne $endpointsToTry[-1].Endpoint) {
                Write-Warning "Graph API call to $endpoint failed with status $statusCode$errorDetails. Trying alternate endpoint..."
                continue
            }
            else {
                Write-Error "Graph API call failed with status $statusCode : $($_.Exception.Message)$errorDetails"
                throw
            }
        }
    }

}

try {

    $GraphUri = if ($GraphEndpoint[-1] -eq '/') { $GraphEndpoint.Substring(0, $GraphEndpoint.Length - 1) } else { $GraphEndpoint }
    $AccessToken = Get-GraphAccessToken -Resource $GraphUri -ClientId $ClientId

    # Storage RP completion does not guarantee that every shard is visible in Graph yet.
    $applications = @(
        for ($index = 0; $index -lt $StorageCount; $index++) {
            $accountPrefix = "$AppDisplayNamePrefix$(($StorageIndex + $index).ToString('00')).file."
            $filter = "startswith(displayName, '$($accountPrefix.Replace("'", "''"))')"
            $searchUri = "/v1.0/applications?" + '$filter=' + [uri]::EscapeDataString($filter)
            for ($attempt = 1; $attempt -le 12; $attempt++) {
                $searchResp = Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Get -Uri $searchUri
                $matches = @($searchResp.value)
                if ($matches.Count -gt 1) {
                    throw "Multiple applications found for '$accountPrefix'; refusing an ambiguous update."
                }
                if ($matches.Count -eq 1) { break }
                if ($attempt -eq 12) {
                    throw "Application for '$accountPrefix' not found after 12 attempts. Expected all $StorageCount shards."
                }
                Write-Host "Waiting for application '$accountPrefix' (attempt $attempt/12)..."
                Start-Sleep -Seconds 10
            }
            $matches[0]
        }
    )

    foreach ($app in $applications) {
        $appName = $app.displayName

        try {
            $spUri = "/v1.0/servicePrincipals?`$filter=appId eq '$($app.appId)'"
            for ($attempt = 1; $attempt -le 12; $attempt++) {
                $spResp = Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Get -Uri $spUri
                if (@($spResp.value).Count -gt 1) {
                    throw "Multiple service principals found for AppId: $($app.appId)."
                }
                if (@($spResp.value).Count -eq 1) { break }
                if ($attempt -eq 12) {
                    throw "Service principal not found for '$appName' after 12 attempts; admin consent was not granted."
                }
                Write-Output "Waiting for service principal for '$appName' (attempt $attempt/12)..."
                Start-Sleep -Seconds 10
            }

            $storageAccountSP = $spResp.value[0]
            $storageAccountServicePrincipalId = $storageAccountSP.id

            $graphSpUri = "/v1.0/servicePrincipals?`$filter=appId eq '00000003-0000-0000-c000-000000000000'"
            $graphSpResp = Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Get -Uri $graphSpUri
            $graphServicePrincipalId = $graphSpResp.value[0].id

            $grantUri = "/v1.0/oauth2PermissionGrants?`$filter=clientId eq '$storageAccountServicePrincipalId'"
            $allGrantsResp = Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Get -Uri $grantUri

            $matchingGrants = @($allGrantsResp.value | Where-Object { $_ -and $_.resourceId -eq $graphServicePrincipalId -and $_.consentType -eq 'AllPrincipals' -and $_.id })

            $scope = @("openid", "profile", "User.Read")
            $scopeString = $scope -join " "

            if ($matchingGrants.Count -gt 0) {
                $existingGrant = $matchingGrants[0]
                $grantId = $existingGrant.id
                $existingScope = if ($existingGrant.scope) { $existingGrant.scope } else { "" }

                if (-not $grantId) {
                    Write-Error "Grant ID is null or empty. Cannot update grant."
                    throw "Invalid grant object returned from Graph API"
                }

                $newScope = if ($existingScope) { $existingScope } else { "" }
                $scopeChanged = $false
                foreach ($s in $scope) {
                    if ($newScope -notmatch "\b$s\b") {
                        if ($newScope) { $newScope += " " }
                        $newScope += $s
                        $scopeChanged = $true
                    }
                }

                if ($scopeChanged) {
                    $updateGrantUri = "/v1.0/oauth2PermissionGrants/$grantId"
                    $grantBody = @{
                        scope = $newScope.Trim()
                    } | ConvertTo-Json
                    Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Patch -Uri $updateGrantUri -Body $grantBody
                }

            } else {

                if (-not $storageAccountServicePrincipalId) {
                    throw "Storage Account Service Principal ID is null or empty"
                }
                if (-not $graphServicePrincipalId) {
                    throw "Microsoft Graph Service Principal ID is null or empty"
                }

                $grantBody = @{
                    clientId = $storageAccountServicePrincipalId
                    consentType = "AllPrincipals"
                    resourceId = $graphServicePrincipalId
                    scope = $scopeString
                } | ConvertTo-Json

                try {
                    Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Post -Uri "/v1.0/oauth2PermissionGrants" -Body $grantBody | Out-Null
                }
                catch {
                    Write-Error "Failed to create oauth2PermissionGrant via Graph API"
                    Write-Error "Error details: $($_.Exception.Message)"
                    throw
                }
            }
        }
        catch {
            Write-Error "Failed to grant delegated permissions for Enterprise Application $appName : $($_.Exception.Message)"
            throw
        }
    }

}
catch {
    Write-Error "PHASE 2 FAILED: $($_.Exception.Message)"
    throw $_
}
finally {
    Stop-Transcript
}
