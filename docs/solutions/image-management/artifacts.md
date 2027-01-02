[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · **Artifacts** · [VM Applications](vm-applications.md)

# Artifacts

Create and use Image Management artifacts for image builds and session-host customizations. For runner details and offline transfer, see the [artifact contract](reference-artifact-contract.md).

## Overview

An artifact is either a ZIP containing exactly one root-level PowerShell entry script and its required payloads, or a single EXE, MSI, BAT, or PS1 file. Image-build and session-host customizations run an artifact during provisioning; a VM Application publishes an independently versioned package with install and remove commands. Uploading a ZIP does not publish or assign a VM Application. See the [VM Applications guide](vm-applications.md) for publication and assignment.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/artifact-flow-dark.png">
  <img alt="Update-ImageArtifacts.ps1 packages and uploads artifacts, the customization parameters declare them, and Bicep runs Invoke-Customization.ps1 for each one in order on the image build VM or session host." src="../../images/artifact-flow.png">
</picture>

The optimizer's Edge and Office policy packages are uploaded in step 1 but used directly by the optimizer, not declared as customizations.

`Invoke-Customization.ps1` requests a managed identity token when the artifact URI matches the
supplied Blob storage suffix and a user-assigned identity client ID is supplied; otherwise it
downloads without a managed identity token.

## Choose a delivery model

| Content type or requirement | Image build | Session-host customization | VM Application |
| --- | --- | --- | --- |
| Software must be ready before first logon | Preferred | Possible, but increases provisioning time | Available before first logon when included in the VM's creation-time `applicationProfile`; FederalAVD defaults `treatFailureAsDeploymentFailure` to `true`. |
| Independently versioned application with meaningful removal | Supported | Supported | Preferred |
| Registry, policy, STIG, security onboarding, or bootstrap configuration | Preferred | Supported | Do not publish |
| Environment-specific configuration | Avoid when possible | Preferred | Only when it is part of the application's lifecycle |
| Automated host pool application delivery | Bake into image | Reserve private customizations for exceptions | Preferred for independently manageable software |

Creation-time VM Application assignments install during provisioning; assignments to existing
VMs and policy remediation converge asynchronously. See the [VM Applications guide](vm-applications.md)
for lifecycle, readiness, and assignment details.

Publish only software that installs and removes silently, synchronously, and independently. Keep
`Configure-*`, `Set-*`, policy, security-baseline, and shared host-prerequisite packages as image or
provisioning customizations unless they have a real, tested removal lifecycle.

Choose one delivery model for each application on a given host. Do not both bake an application
into the image and assign it as a VM Application unless its upgrade and removal logic explicitly
supports that starting state. Otherwise, VM Application removal can remove software the image is
expected to provide.

## Before you start

- [ ] Deploy Image Management or have an existing artifacts container and its URI available.
- [ ] For uploads, have `Storage Blob Data Contributor` on the artifacts storage account for the identity running the updater.
- [ ] Copy examples from `customer-examples/artifacts/` into `customer/artifacts/`; never customize the tracked examples in place.
- [ ] Have a representative target VM available to test installers and configuration scripts before image build or host-pool deployment.

## Create an artifact

Document each package using the [artifact README template](../../contribute/artifact-readme-template.md).

Create a customer-owned folder from the repository root:

```powershell
New-Item -Path '.\customer\artifacts\<ArtifactName>' -ItemType Directory
```

A folder package contains one root-level PowerShell entry script and its payloads. Put helper scripts in subfolders and call them from the root entry script. A single EXE, MSI, BAT, or PS1 can also be referenced directly without a ZIP.

Use descriptive PascalCase folder names without spaces. Keep installers beside the entry script, resolve them through `$PSScriptRoot`, and add a README for complex packages. Use one package per unrelated task.

```text
<ArtifactName>/
|-- Deploy-<ArtifactName>.ps1
|-- installer.msi
`-- configuration.json
```

Use `Deploy-<Name>.ps1` with `DeploymentType = 'Install'` by default when the package may also be published as a VM Application. Implement `Uninstall` only when removal is silent, synchronous, and tested. Image-build and session-host customizations omit `DeploymentType`; VM Application lifecycle commands pass `Install` or `Uninstall` explicitly. Use `Configure-[Name].ps1` for configuration-only packages.

Do not add a second root-level uninstall script to the ZIP: the customization runner selects the
first root-level PowerShell script if it finds more than one, rather than validating uniqueness or
using a declared entry point. Do not hard-code tenant-specific configuration or credentials; use
named parameters for nonsecret configuration and retrieve secrets with an authorized identity.

**Dual-use application script template:**

```powershell
param(
    [ValidateSet('Install', 'Uninstall')]
    [string]$DeploymentType = 'Install',
    [int[]]$SuccessExitCodes = @(0, 3010)
)

$SoftwareName = 'MyApplication'
$Script:Name = 'Deploy-MyApplication'
$LogPath = Join-Path -Path $env:SystemRoot -ChildPath 'Logs\Software'

function New-Log {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -ItemType Directory -Force | Out-Null
    }
    $script:Log = Join-Path -Path $Path -ChildPath "$Script:Name-$(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss').log"
}

function Write-Log {
    param(
        [ValidateSet('Info', 'Warning', 'Error')]
        $Category = 'Info',
        [Parameter(Mandatory = $true)][string]$Message
    )

    $Content = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')]`t$Category`t$Message"
    Add-Content -LiteralPath $script:Log -Value $Content -ErrorAction Stop
    Write-Host $Content
}

function Invoke-MsiProcess {
    param(
        [Parameter(Mandatory = $true)][string]$ArgumentList,
        [Parameter(Mandatory = $true)][string]$Action,
        [int]$TimeoutMilliseconds = 600000
    )

    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $ArgumentList -PassThru
    $null = $process.Handle
    if (-not $process.WaitForExit($TimeoutMilliseconds)) {
        $process.Kill()
        throw "$Action timed out after $($TimeoutMilliseconds / 60000) minutes."
    }
    if ($null -eq $process.ExitCode -or $process.ExitCode -notin $SuccessExitCodes) {
        throw "$Action failed with exit code $($process.ExitCode)."
    }

    Write-Log -Message "$Action completed with exit code $($process.ExitCode)."
}

function Get-InstalledProductCode {
    param([Parameter(Mandatory = $true)][string]$DisplayName)

    $uninstallPaths = @(
        'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
        'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )

    foreach ($path in $uninstallPaths) {
        if (-not (Test-Path -LiteralPath $path)) {
            continue
        }
        foreach ($key in Get-ChildItem -LiteralPath $path -ErrorAction SilentlyContinue) {
            $application = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            if ($application.DisplayName -eq $DisplayName -and
                $key.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$') {
                $key.PSChildName
            }
        }
    }
}

New-Log -Path $LogPath
try {
    Write-Log -Message "Starting $DeploymentType for $SoftwareName."

    if ($DeploymentType -eq 'Install') {
        $installerFiles = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.msi' -File)
        if ($installerFiles.Count -ne 1) {
            throw "Expected exactly one MSI in '$PSScriptRoot'; found $($installerFiles.Count)."
        }

        $arguments = "/i `"$($installerFiles[0].FullName)`" /qn /norestart"
        Invoke-MsiProcess -ArgumentList $arguments -Action "$SoftwareName installation"
    }
    else {
        $productCodes = @(Get-InstalledProductCode -DisplayName $SoftwareName)
        if ($productCodes.Count -eq 0) {
            Write-Log -Message "$SoftwareName is not installed; removal is already complete."
        }
        foreach ($productCode in $productCodes) {
            Invoke-MsiProcess -ArgumentList "/x $productCode /qn /norestart" `
                -Action "$SoftwareName removal"
        }
    }

    Write-Log -Message "$DeploymentType completed successfully for $SoftwareName."
    exit 0
}
catch {
    Write-Log -Category Error -Message $_.Exception.Message
    exit 1
}
```

This example waits for MSI completion, accepts `0` and `3010`, fails on timeout or an unavailable
or unexpected exit code, and treats removal of an absent application as success. Verify repeated
installation behavior for the selected MSI. Match `$SoftwareName` to the installed application's exact display name,
or adapt discovery to a stable MSI ProductCode. The
[`Microsoft-AzCLI`](../../../customer-examples/artifacts/Microsoft-AzCLI/) example contains a complete,
tested implementation with Windows Installer serialization handling.

Keep required installers and configuration with the entry script. Resolve payload paths relative to `$PSScriptRoot`, and make installation idempotent, quiet, synchronous, and bounded by a timeout. Do not fetch mutable public content at runtime for an immutable VM Application package.

Test on a representative target VM from the artifact folder:

```powershell
.\Deploy-<ArtifactName>.ps1
.\Deploy-<ArtifactName>.ps1 -DeploymentType Install
.\Deploy-<ArtifactName>.ps1 -DeploymentType Uninstall
```

## Package and upload

From the repository root, upload packages to Image Management storage:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId '<artifacts-storage-account-resource-id>'
```

The updater stages `deployments/shared/artifacts/` and overlays `customer/artifacts/`; customer files override repository files initially, but subsequent downloads can replace files at the same path. For a local package without Azure access, use `-PackageOnly` with `-OutputPath`. Use `-SkipDownloadingNewSources` only when every required source file is already staged; it skips all downloads and does not verify package completeness. The updater zips source folders, copies root-level ZIPs unchanged, and uploads files into the `artifacts` container. Avoid a same-name root ZIP and source folder because the root ZIP overwrites the generated ZIP. Use `-DeleteExistingBlobs` only when intentionally replacing every blob in the container; omit it for incremental uploads.

The repository's `deployments/shared/artifacts` folder includes the VC++ and WebRTC installers and the native Edge (`MicrosoftEdgePolicyTemplates.cab`) and Office (`MicrosoftOfficeAdminTemplates_x64.exe`) policy packages. The updater uploads them as loose blobs. The VDI optimizer downloads the two policy packages directly; they need no customizations entry.

`downloads.json` is an object of named entries. The updater chooses the base manifest for the connected cloud (or the public manifest for `-PackageOnly`) and, by default, overlays customer entries by name. Entries select a source and destination; full method fields, merge behavior, and updater parameters are in the [Update-ImageArtifacts guide](reference-artifact-script.md).

## Use artifacts

Reference uploaded packages by blob name or full URI. The image-build arrays are distinct: `customizations` runs before Windows Update and can request restart, while `vdiCustomizations` runs after Windows Update and before optimization and cleanup, and cannot request restart.

### Image build customizations

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "artifactsContainerUri": {
      "value": "<artifacts-container-uri>"
    },
    "userAssignedIdentityResourceId": {
      "value": "<artifacts-managed-identity-resource-id>"
    },
    "customizations": {
      "value": [
        {
          "name": "Google-Chrome-Enterprise",
          "blobNameOrUri": "Google-Chrome-Enterprise.zip",
          "arguments": "-DeploymentType Install"
        }
      ]
    },
    "vdiCustomizations": {
      "value": [
        {
          "name": "Configure-EdgePolicy",
          "blobNameOrUri": "Configure-EdgePolicy.zip",
          "arguments": "-DeveloperTools Allowed"
        }
      ]
    }
  }
}
```

The example packages are non-built-in customizations. If enabling built-in `installFsLogix` or `installTeams`, do not also install the same software through customizations.

### Host pool and session-host add-on customizations

Both host pools and the Session Hosts add-on accept `sessionHostCustomizations`. Their identity parameter is `artifactsUserAssignedIdentityResourceId` (Image Build uses `userAssignedIdentityResourceId`).

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "artifactsContainerUri": {
      "value": "<artifacts-container-uri>"
    },
    "artifactsUserAssignedIdentityResourceId": {
      "value": "<artifacts-managed-identity-resource-id>"
    },
    "sessionHostCustomizations": {
      "value": [
        {
          "name": "Configure-OneDrivePolicy",
          "blobNameOrUri": "Configure-OneDrivePolicy.zip",
          "arguments": "-TenantId <tenant-id> -WarningMinDiskSpaceLimitInMB 10240 -MinDiskSpaceLimitInMB 5120"
        },
        {
          "name": "Configure-AVDSessionHostPolicy",
          "blobNameOrUri": "Configure-AVDSessionHostPolicy.zip",
          "arguments": "-MaxIdleTime '6 Hours' -MaxDisconnectionTime '6 Hours' -TimeZoneRedirection Enabled"
        },
        {
          "name": "Install-LineOfBusinessApp",
          "blobNameOrUri": "LOBApp.zip",
          "arguments": "-InstallMode Full -SkipShortcuts"
        }
      ]
    }
  }
}
```

Configure-OneDrivePolicy requires `-TenantId`.

For first deployments, use the Template Spec portal form; these parameter-file examples are for repeatable deployments. See [Image Build](../image-build/README.md) and [Host Pool Deployment](../host-pools/README.md) for deployment workflows.

### VM applications

Use the same root script only when it has a real, tested install/remove lifecycle. Creation-time VM Application assignment is part of VM provisioning; assignments or policy remediation on existing VMs complete asynchronously and need readiness monitoring. Follow the [VM Applications guide](vm-applications.md) for manifest validation, versioning, publication, assignment, and remediation.

For common problems, see [artifact troubleshooting](troubleshoot.md#artifacts).

**Next:** [VM Applications](vm-applications.md).
