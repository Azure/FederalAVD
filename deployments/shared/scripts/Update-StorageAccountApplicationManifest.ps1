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
    [string]$GraphEndpoint,

    [Parameter(Mandatory = $false)]
    [string]$PrivateEndpoint = "false",

    [Parameter(Mandatory = $false)]
    [string]$EnableCloudGroupSids = "false"
)

$ErrorActionPreference = "Stop"

$PrivateLink = [System.Convert]::ToBoolean($PrivateEndpoint)
$UpdateTag = [System.Convert]::ToBoolean($EnableCloudGroupSids)

$logPath = "C:\Windows\Logs"
$logFile = Join-Path -Path $logPath -ChildPath "Update-StorageAccountApplicationManifest-$(Get-Date -Format 'yyyyMMdd-HHmm').log"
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
        $appObjectId = $app.id
        $appName = $app.displayName

        $uri = "/v1.0/applications/$appObjectId"

        If ($UpdateTag) {
            try {
                $currentApp = Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Get -Uri $uri
                $tags = @($currentApp.tags | Where-Object { -not [string]::IsNullOrEmpty($_) })
                if ($tags -notcontains "kdc_enable_cloud_group_sids") {
                    $tags += "kdc_enable_cloud_group_sids"
                    $body = @{ tags = $tags } | ConvertTo-Json -Depth 5
                    Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Patch -Uri $uri -Body $body
                }
            }
            catch {
                Write-Error ("Failed to update tags for $appName : " + $_.Exception.Message)
                throw
            }
        }

        if ($PrivateLink) {
            try {
                $currentApp = Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Get -Uri $uri
                $currentUris = $currentApp.identifierUris
                $newUris = @($currentUris)
                $urisChanged = $false

                foreach ($identifierUri in $currentUris) {
                    # Microsoft requires counterparts for both api:// and bare HOST/, CIFS/, HTTP/ entries.
                    if ($identifierUri -match '\.file\.core\.' -and
                        $identifierUri -notmatch '\.privatelink\.file\.core\.') {
                        $privateLinkUri = $identifierUri -replace '\.file\.core\.', '.privatelink.file.core.'

                        if ($newUris -notcontains $privateLinkUri) {
                            $newUris += $privateLinkUri
                            $urisChanged = $true
                        }
                    }
                }

                if ($urisChanged) {
                    $uriBody = @{ identifierUris = $newUris } | ConvertTo-Json -Depth 5
                    Invoke-GraphApiWithRetry -GraphEndpoint $GraphUri -AccessToken $AccessToken -Method Patch -Uri $uri -Body $uriBody
                }
            }
            catch {
                Write-Error ("Failed to update IdentifierUris for $appName : " + $_.Exception.Message)
                throw
            }
        }
    }

}
catch {
    Write-Error "PHASE 1 FAILED: $($_.Exception.Message)"
    throw $_
}
finally {
    Stop-Transcript
}