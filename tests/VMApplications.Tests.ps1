Describe 'VMApplications script regression checks' {
    It 'validates Publish-VMApplications' {
        $ErrorActionPreference = 'Stop'

        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        $publisherPath = Join-Path -Path $repoRoot -ChildPath 'deployments\Publish-VMApplications.ps1'
        $manifestPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\parameters\imageManagement\vmApplications.json'
        $downloadsPath = Join-Path -Path $repoRoot -ChildPath 'customer-examples\parameters\imageManagement\downloads.json'

        $tokens = $null
        $parseErrors = $null
        [Management.Automation.Language.Parser]::ParseFile($publisherPath, [ref]$tokens, [ref]$parseErrors) | Out-Null
        if ($parseErrors.Count -gt 0) {
            throw "Publisher has $($parseErrors.Count) PowerShell parse error(s)."
        }
        if (Get-Content -LiteralPath $publisherPath | Where-Object { $_ -match '[^\x00-\x7E]' }) {
            throw 'Publisher contains non-ASCII content.'
        }

        $validationOutput = @(& $publisherPath -ManifestPath $manifestPath -ValidateOnly)
        if ($validationOutput.Count -ne 0) {
            throw 'ValidateOnly wrote unexpected objects to the success stream.'
        }

        $sampleManifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -Depth 20
        $sampleApplication = @($sampleManifest.applications)[0]
        $sampleArtifactPath = Join-Path -Path $repoRoot -ChildPath "customer-examples\artifacts\$($sampleApplication.name)"
        $sampleLifecycleScript = Join-Path -Path $sampleArtifactPath -ChildPath 'Deploy-AzCLI.ps1'
        if (-not (Test-Path -LiteralPath $sampleLifecycleScript -PathType Leaf)) {
            throw "VM Application sample lifecycle script not found: $sampleLifecycleScript"
        }
        if ($sampleApplication.install -notmatch "Deploy-AzCLI\.ps1.*DeploymentType 'Install'" -or
            $sampleApplication.remove -notmatch "Deploy-AzCLI\.ps1.*DeploymentType 'Uninstall'") {
            throw 'VM Application sample does not invoke the Azure CLI artifact install and uninstall lifecycle modes.'
        }

        $sampleDownloads = Get-Content -LiteralPath $downloadsPath -Raw | ConvertFrom-Json -Depth 20
        $matchingDownloads = @($sampleDownloads.PSObject.Properties.Value | Where-Object {
                @($_.DestinationFolders) -contains $sampleApplication.name
            })
        if ($matchingDownloads.Count -eq 0) {
            throw "No download entry stages content into the '$($sampleApplication.name)' sample artifact."
        }

        $invalidManifestPath = Join-Path -Path $env:TEMP -ChildPath 'FederalAVD-invalid-vmApplications.json'
        [IO.File]::WriteAllText(
            $invalidManifestPath,
            '{"applications":[{"name":"Bad","version":"1.0.0","packageBlob":"Bad.exe","supportedOSType":"Windows","install":"install","remove":"remove","targetRegions":[{"name":"eastus2"}]}]}',
            [Text.Encoding]::ASCII
        )
        try {
            $invalidRejected = $false
            try {
                & $publisherPath -ManifestPath $invalidManifestPath -ValidateOnly
            }
            catch {
                $invalidRejected = $_.Exception.Message -match 'must reference a \.zip'
            }
            if (-not $invalidRejected) {
                throw 'ValidateOnly did not reject a non-ZIP package.'
            }
        }
        finally {
            Remove-Item -LiteralPath $invalidManifestPath -Force -ErrorAction SilentlyContinue
        }

        $global:vmApplicationTestState = @{
            Applications = @{}
            Versions = @{}
            VersionPutCount = 0
        }

        function global:Get-AzContext {
            return [pscustomobject]@{
                Environment = [pscustomobject]@{
                    Name = 'AzureUSGovernment'
                    StorageEndpointSuffix = 'core.usgovcloudapi.net'
                }
            }
        }

        function global:Invoke-AzRestMethod {
            param (
                [string]$Method,
                [string]$Path,
                [string]$Payload
            )

            $state = $global:vmApplicationTestState
            $response = @{ StatusCode = 200; Content = '{}' }

            if ($Path -match '/galleries/gallery-test\?') {
                $response.Content = '{"location":"usgovvirginia","identity":{"type":"UserAssigned","userAssignedIdentities":{"/subscriptions/test/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai":{}}}}'
            }
            elseif ($Path -match '/applications/([^/?]+)/versions/([^/?]+)\?') {
                $versionKey = "$($Matches[1])/$($Matches[2])"
                if ($Method -eq 'PUT') {
                    $state.Versions[$versionKey] = $Payload
                    $state.VersionPutCount++
                    $response.StatusCode = 201
                }
                elseif (-not $state.Versions.ContainsKey($versionKey)) {
                    $response.StatusCode = 404
                    $response.Content = ''
                }
                else {
                    $version = $state.Versions[$versionKey] | ConvertFrom-Json -Depth 20
                    $response.Content = [ordered]@{
                        properties = [ordered]@{
                            provisioningState = 'Succeeded'
                            replicationStatus = [ordered]@{
                                aggregatedState = 'Completed'
                                summary = @([ordered]@{ region = 'eastus2'; state = 'Completed'; progress = 100 })
                            }
                        }
                        tags = $version.tags
                    } | ConvertTo-Json -Depth 20 -Compress
                }
            }
            elseif ($Path -match '/applications/([^/?]+)\?') {
                $applicationName = $Matches[1]
                if ($Method -eq 'PUT') {
                    $state.Applications[$applicationName] = $true
                    $response.StatusCode = 201
                }
                elseif (-not $state.Applications.ContainsKey($applicationName)) {
                    $response.StatusCode = 404
                    $response.Content = ''
                }
                else {
                    $response.Content = '{"properties":{"supportedOSType":"Windows"}}'
                }
            }
            else {
                throw "Unexpected mocked ARM request: $Method $Path"
            }

            return [pscustomobject]$response
        }

        try {
            $galleryId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/galleries/gallery-test'
            $storageId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/sttest'
            $result = @(& $publisherPath `
                -ManifestPath $manifestPath `
                -GalleryResourceId $galleryId `
                -StorageAccountResourceId $storageId `
                -PollingIntervalSeconds 5 `
                -TimeoutMinutes 1)

            if ($result.Count -ne $sampleManifest.applications.Count) {
                throw "Expected $($sampleManifest.applications.Count) publisher output objects, received $($result.Count)."
            }
            foreach ($application in $sampleManifest.applications) {
                $published = @($result | Where-Object name -eq $application.name)
                $expectedId = "$galleryId/applications/$($application.name)/versions/$($application.version)"
                if ($published.Count -ne 1 -or $published[0].packageReferenceId -ne $expectedId) {
                    throw "Publisher returned an incorrect packageReferenceId for '$($application.name)'."
                }
                $versionKey = "$($application.name)/$($application.version)"
                $payload = $global:vmApplicationTestState.Versions[$versionKey] | ConvertFrom-Json -Depth 20
                $mediaLink = $payload.properties.publishingProfile.source.mediaLink
                $expectedMediaLink = "https://sttest.blob.core.usgovcloudapi.net/artifacts/$($application.packageBlob)"
                if ($mediaLink -ne $expectedMediaLink) {
                    throw "Publisher returned an incorrect mediaLink: $mediaLink"
                }
                if ($mediaLink.Contains('?')) {
                    throw 'Publisher added a query string or SAS token to the package URL.'
                }
                if ($payload.properties.publishingProfile.settings.packageFileName -ne $application.packageFileName) {
                    throw "Publisher did not preserve the ZIP package filename for '$($application.name)'."
                }
            }

            $rerunResult = @(& $publisherPath `
                -ManifestPath $manifestPath `
                -GalleryResourceId $galleryId `
                -StorageAccountResourceId $storageId `
                -PollingIntervalSeconds 5 `
                -TimeoutMinutes 1)
            if ($rerunResult.Count -ne $sampleManifest.applications.Count -or
                $global:vmApplicationTestState.VersionPutCount -ne $sampleManifest.applications.Count) {
                throw 'An identical manifest rerun was not idempotent.'
            }

            $conflictManifestPath = Join-Path -Path $env:TEMP -ChildPath 'FederalAVD-conflicting-vmApplications.json'
            $conflictingManifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -Depth 20
            $conflictingManifest.applications[0].install = 'different install command'
            [IO.File]::WriteAllText(
                $conflictManifestPath,
                ($conflictingManifest | ConvertTo-Json -Depth 20),
                [Text.Encoding]::ASCII
            )
            try {
                $conflictRejected = $false
                try {
                    & $publisherPath `
                        -ManifestPath $conflictManifestPath `
                        -GalleryResourceId $galleryId `
                        -StorageAccountResourceId $storageId `
                        -PollingIntervalSeconds 5 `
                        -TimeoutMinutes 1
                }
                catch {
                    $conflictRejected = $_.Exception.Message -match 'already exists with different publication settings'
                }
                if (-not $conflictRejected) {
                    throw 'A changed manifest reused an existing semantic version without a conflict.'
                }
            }
            finally {
                Remove-Item -LiteralPath $conflictManifestPath -Force -ErrorAction SilentlyContinue
            }
        }
        finally {
            Remove-Item function:\Get-AzContext -ErrorAction SilentlyContinue
            Remove-Item function:\Invoke-AzRestMethod -ErrorAction SilentlyContinue
            Remove-Variable vmApplicationTestState -Scope Global -ErrorAction SilentlyContinue
        }
    }
}
