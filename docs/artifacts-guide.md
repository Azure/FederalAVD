[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

# Artifacts, image builds, and VM applications guide

## Overview

An artifact is either a ZIP containing exactly one root-level PowerShell entry script and its required payloads, or a single EXE, MSI, BAT, or PS1 file. Image-build and session-host customizations run an artifact during provisioning; a VM Application publishes an independently versioned package with install and remove commands. Uploading a ZIP does not publish or assign a VM Application. See the [VM Applications guide](vm-applications.md) for publication and assignment.

![Update-ImageArtifacts.ps1 packages and uploads artifacts, the customization parameters declare them, and Bicep runs Invoke-Customization.ps1 for each one in order on the image build VM or session host.](images/artifact-flow.png)

The optimizer's Edge and Office policy packages are uploaded in step 1 but used directly by the optimizer, not declared as customizations.

`Invoke-Customization.ps1` downloads with a managed identity token only when the artifact URL is in Azure Blob Storage and a user-assigned identity client ID is supplied; other URLs are downloaded without a token.

## Choose a delivery model

| Content type or requirement | Image build | Session-host customization | VM Application |
| --- | --- | --- | --- |
| Software must be ready before first logon | Preferred | Possible, but increases provisioning time | Available before first logon when included in the VM's creation-time `applicationProfile`; FederalAVD defaults `treatFailureAsDeploymentFailure` to `true`. |
| Independently versioned application with meaningful removal | Supported | Supported | Preferred |
| Registry, policy, STIG, security onboarding, or bootstrap configuration | Preferred | Supported | Do not publish |
| Environment-specific configuration | Avoid when possible | Preferred | Only when it is part of the application's lifecycle |
| Automated host pool application delivery | Bake into image | Reserve private customizations for exceptions | Preferred for independently manageable software |

A Gallery application in a VM's creation-time `applicationProfile` installs during VM
provisioning, before dependent VM extensions and custom scripts. In standard host pools,
`InitializeSessionHost` runs afterward to join the VM to AVD; automated pools continue
through AVD-owned session-host configuration. This is provisioning-time installation,
not post-processing. Assignments to existing VMs and policy remediation converge
asynchronously; monitor readiness and gate admission when needed.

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

Do not add a second root-level uninstall script to the ZIP: the customization runner selects a root-level PowerShell script and does not use a declared entry point. Do not hard-code tenant-specific configuration or credentials; use named parameters for nonsecret configuration and retrieve secrets with an authorized identity.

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
[`Microsoft-AzCLI`](../customer-examples/artifacts/Microsoft-AzCLI/) example contains a complete,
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

`downloads.json` is an object of named entries. The updater chooses the base manifest for the connected cloud (or the public manifest for `-PackageOnly`) and, by default, overlays customer entries by name. Entries select a source and destination; full method fields, merge behavior, and updater parameters are in the [Update-ImageArtifacts guide](update-image-artifacts.md).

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

For first deployments, use the Template Spec portal form; these parameter-file examples are for repeatable deployments. See [Image Build](image-build.md) and [Host Pool Deployment](solutions/host-pools/README.md) for deployment workflows.

### VM applications

Use the same root script only when it has a real, tested install/remove lifecycle. Creation-time VM Application assignment is part of VM provisioning; assignments or policy remediation on existing VMs complete asynchronously and need readiness monitoring. Follow the [VM Applications guide](vm-applications.md) for manifest validation, versioning, publication, assignment, and remediation.

## Arguments and exit codes

Arguments for ZIP and PS1 artifacts are parsed as PowerShell named parameters. EXE, MSI, and BAT arguments use native installer or process syntax.

### PowerShell argument syntax

| Type | Script declaration | Arguments string syntax |
| --- | --- | --- |
| String | `[string]$Mode = 'Full'` | `-Mode Minimal` or `-Mode "my value"` |
| Boolean | `[bool]$Enable = $true` | `-Enable true` or `-Enable $true` (`false` or `$false`) |
| Switch | `[switch]$SkipShortcuts` | `-SkipShortcuts` (no value means `$true`) |
| String array | `[string[]]$Domains` | `-Domains @('a.com', 'b.com')` |

Use single-quoted `@()` values in JSON argument strings. Spaces after commas are fine, and items containing spaces must be quoted. Comma-separated quoted values also work, but JSON requires escaping their double quotes. The runner converts the arguments string to a named-parameter hashtable and splats it to the entry script.

```json
{
    "name": "MyApp",
    "blobNameOrUri": "MyApp.zip",
    "arguments": "-InstallMode Full -SkipShortcuts -LogPath C:\\Logs"
}
```

### Artifact type behavior

| Extension | Execution behavior | Arguments handling |
| --- | --- | --- |
| `.ps1` | Executed directly with PowerShell | Parsed into named parameters and splatted |
| `.zip` | Extracted, then a root-level `.ps1` is invoked | Parsed into named parameters and splatted; package exactly one root-level script |
| `.exe` | Executed with `Start-Process` | Split into tokens and passed to the executable |
| `.msi` | Installed with `msiexec.exe /i` | Tokenized; `/quiet` and `/norestart` added when absent; package-operation and forced/prompted restart switches rejected |
| `.bat` | Executed with `cmd.exe` | Split into tokens and passed to the batch file |

### Success exit codes and restart

`successExitCodes` is an optional comma-separated string. The default is `0,3010`; any code outside the configured list fails the customization.

| Exit code | Default | Meaning |
| --- | --- | --- |
| `0` | Accepted | Completed successfully |
| `3010` | Accepted | Completed successfully; reboot is required |
| `1641` | Not accepted | Installer initiated a restart; opt in only when intentional |
| Other | Not accepted | Customization fails unless explicitly configured |

The runner logs reboot-required codes but does not restart automatically based on the exit code. Only Image Build `customizations` accepts optional `restart: true`; the restart runs after successful customization. `vdiCustomizations` and `sessionHostCustomizations` do not expose `restart`.

Never pass secrets in customization arguments or artifact URIs: the runner logs supplied parameters, including `Arguments` and `Uri`. Retrieve secrets inside the script using an authorized identity.

## Advanced

### Key concepts

| Concept | Description |
| --- | --- |
| Artifact | A folder containing a PowerShell entry script and supporting files, or a single executable script or installer file |
| Artifact package | A ZIP of an artifact folder, uploaded to artifact storage or referenced by a VM Application |
| Customization | A deployment parameter that references one artifact and optional arguments |
| Run Command | Azure VM Run Command that runs `Invoke-Customization.ps1` for a customization |
| VM Application manifest | Customer-owned `vmApplications.json` defining package versions and lifecycle commands |
| Package reference ID | Gallery application-version resource ID assigned to VMs |

### The Invoke-Customization.ps1 orchestrator

`deployments/shared/scripts/Invoke-Customization.ps1` handles one customization per VM Run Command. Bicep supplies the resolved URI, name, cloud-specific common parameters, and nonblank optional arguments and success codes.

### Invoke-Customization.ps1 parameters

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| `APIVersion` | string | No | IMDS API version; the deployment modules supply a cloud-appropriate value |
| `Arguments` | string | No | Arguments string passed to the artifact (default: empty) |
| `BlobStorageSuffix` | string | No | Blob storage endpoint suffix supplied by the deployment modules for managed identity detection |
| `BuildDir` | string | No | Build directory for temporary files; defaults to an empty string, which uses `$env:TEMP` |
| `Name` | string | No | Customization name used for logging and the temporary directory; supplied by deployment modules |
| `SuccessExitCodes` | string | No | Comma-separated accepted exit codes; defaults to `0,3010` |
| `Uri` | string | No | Full HTTP or HTTPS artifact URI; supplied by deployment modules |
| `UserAssignedIdentityClientId` | string | No | Client ID for managed identity authentication |

### Execution flow

```text
1. START: Invoke-Customization.ps1 receives parameters from Run Command
   ↓
2. Log wrapper messages and supplied parameters to C:\Windows\Logs\[Name].log
   ↓
3. Create temp directory ($env:TEMP\[Name] or BuildDir\[Name])
   ↓
4. Authentication check:
   - If Uri is in blob storage AND UserAssignedIdentityClientId provided:
     → Get OAuth token from Azure Instance Metadata Service (IMDS)
     → Add Bearer token to download headers
   - Else:
     → Download without a managed identity authorization header
   ↓
5. Download artifact from Uri to temp directory
   ↓
6. Determine file extension and handle accordingly:
   ├─ .EXE:
   │  └─ Split Arguments into tokens and execute with Start-Process
   ├─ .MSI:
   │  └─ Tokenize Arguments and execute msiexec.exe /i [file] with quiet/no-restart defaults
   ├─ .BAT:
   │  └─ Split Arguments into tokens and execute with cmd.exe
   ├─ .PS1:
   │  ├─ If Arguments provided:
   │  │  ├─ Parse Arguments string into parameter hashtable
   │  │  └─ Call script with splatted parameters: & $Script @params
   │  └─ Else: & $Script
   └─ .ZIP:
      ├─ Extract to subfolder in temp directory
      ├─ Find first .ps1 file in root of extracted content
      ├─ If Arguments provided:
      │  ├─ Parse Arguments into parameter hashtable
      │  └─ Call script with splatted parameters: & $Script @params
      └─ Else: & $Script
   ↓
7. On success, clean up the temp directory if its parent is $env:TEMP
   ↓
8. END: Report success or failure to Run Command
```

### Logging

| Item | Behavior |
| --- | --- |
| Log location | `$env:SystemRoot\Logs\<Name>.log` |
| Captured | Wrapper messages and PowerShell artifact output, forwarded to the log and Run Command output |
| Not guaranteed | Native EXE/MSI/BAT output is not redirected into this file |

The runner does not start a transcript. It logs supplied parameter values, so do not pass secrets in arguments or URIs.

### Bicep integration

**Image builds:**

File: `deployments/imageBuild/modules/applyCustomization.bicep`. The module loads the shared
script and supplies common parameters, the customization name and URI, and nonempty optional
arguments and success codes. The excerpt below shows the actual script-loading expression:

```bicep
var customizationScript = loadTextContent('../../shared/scripts/Invoke-Customization.ps1')
```

**Session hosts:**

File: `deployments/shared/modules/orchestration/sessionHosts/invokeCustomizations.bicep`. This
module omits blank optional arguments and success codes, and loads the script in its Run Command:

```bicep
source: {
    script: loadTextContent('../../../scripts/Invoke-Customization.ps1')
}
```

Key points:

- `loadTextContent()` embeds the entire script inline
- `@batchSize(1)` ensures sequential execution
- Bicep loops through customizations array
- Each customization gets its own Run Command resource
- Run Commands execute independently

### Customization Bicep contract

| Contract field | Bicep type | Required/default |
| --- | --- | --- |
| `name` | `string` | Required |
| `blobNameOrUri` | `string` | Required; relative blob name or full HTTP/HTTPS URI |
| `arguments` | `string?` | Optional |
| `successExitCodes` | `string?` | Optional comma-separated exit codes; runner default is `0,3010` |
| `restart` | `bool?` | Optional only on the restartable Image Build customization type |

Image Build declares `customizations` as restartable and `vdiCustomizations` as non-restartable arrays. Host pools and the Session Hosts add-on use `sessionHostCustomizations` with the non-restartable type. Customizations run sequentially in `@batchSize(1)` loops.

### Air-gapped low-to-high handoff

Use `downloads.json` on **low** to collect selected customer software and build complete artifacts.
The standard high-side workflow does **not** need a customer `downloads.json`: the repository's
Secret or Top Secret base manifest supplies the target-cloud Microsoft sources, while approved
customer packages arrive with their payloads already included.

Use `-PackageOnly -AirGapped` to skip public base downloads available in both target clouds.
Customer downloads and artifacts are unaffected and may still include public installers.
**Do not transfer the whole output directory or select `*.zip`.** Explicitly select approved
customer artifacts and manual prerequisites into a separate transfer bundle; leave public base
Microsoft outputs on low. Also inspect customer ZIPs for unsuitable embedded public installers.
Obtain target-cloud Microsoft packages within high through approved distribution.

| Selected content | Place on high | Result |
| --- | --- | --- |
| Complete prebuilt artifact ZIP | `customer/artifacts/` root | Uploaded unchanged |
| Complete source artifact folder, including script and payloads | `customer/artifacts/<ArtifactName>/` | Compressed to `<ArtifactName>.zip` with folder contents at the ZIP root |
| Built-in Teams prerequisites: `WebView2.exe`, `vc_redist.x64.exe`, `MsRdcWebRTCSvc.msi` | `customer/artifacts/` root | Uploaded as individual files |

Choose a prebuilt ZIP or its source folder for a given artifact, not both: a root-level ZIP
overwrites the generated ZIP of the same name during staging. Do not nest a ZIP in another artifact
folder. The ZIP must contain the script and all required installers, policy templates, and
dependencies; scripts alone do not make an offline application package. In this recommended
workflow, run WinGet and public API lookups on low and use complete packages on high; custom
download entries and artifact scripts can otherwise initiate network requests.

From the repository root on high, after connecting to the target cloud:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId '<artifactsStorageAccountResourceId>' `
    -CustomerDownloadsMode None
```

This ignores customer download overlays but still includes customer artifacts and downloads the
cloud-selected base Microsoft sources. Add `-SkipDownloadingNewSources` only after every required
target-cloud file is staged through approved internal sources; it skips all downloads and does not
check package completeness.

Follow [Prepare the Low-to-High Transfer Bundle](plan/air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle)
for the explicit file allowlist, excluded public outputs, management tools, transfer hashes,
high-side staging, and required network checks. A customer manifest authored specifically for
approved internal source overrides is optional, not part of this standard handoff.

### Version inventory

#### uploadedFileVersionInfo.txt

When the download phase runs and the selected base manifest exists, `Update-ImageArtifacts.ps1`
creates this file to track downloaded software versions. `-SkipDownloadingNewSources` does not
generate a fresh inventory:

```text
SoftwareName = Visual Studio Code
DownloadUrl = https://code.visualstudio.com/sha/download?build=stable&os=win32-x64
Download File = VSCodeUserSetup-x64-1.85.1.exe
ProductVersion = 1.85.1
FileVersion = 1.85.1.23348
Downloaded on = 12/15/2024 10:30:45 AM
--------------------------------------------------
SoftwareName = FSLogix
DownloadUrl = https://aka.ms/fslogix_download
Download File = FSLogix_Apps_2.9.8884.27471.zip
ProductVersion = 2.9.8884.27471
FileVersion = 2.9.8884.27471
Downloaded on = 12/15/2024 10:31:12 AM
--------------------------------------------------
```

> For the full packaging and staging details (rules, directory layout, `-CustomerRootPath` usage, air-gapped file placement), see [Update-ImageArtifacts.ps1 Script Guide — Artifacts Directory Structure](update-image-artifacts.md#artifacts-directory-structure).

### Maintainer reference

Detailed repository-maintenance, policy-template, helper-framework, and advanced authoring guidance is preserved in the [artifact authoring and maintenance reference](artifact-authoring-reference.md):

- [Repository-managed templates and snapshots](artifact-authoring-reference.md#repository-managed-templates-and-snapshots)
- [Bundled Teams prerequisites](artifact-authoring-reference.md#bundled-teams-prerequisites)
- [Policy artifact help standard](artifact-authoring-reference.md#policy-artifact-help-standard)
- [Policy parameter values](artifact-authoring-reference.md#policy-parameter-values)
- [Bundled policy templates](artifact-authoring-reference.md#bundled-policy-templates)
- [Bundled template layout](artifact-authoring-reference.md#bundled-template-layout)
- [Refresh administrative templates](artifact-authoring-reference.md#refresh-administrative-templates)
- [Scheduled artifact refresh](artifact-authoring-reference.md#scheduled-artifact-refresh)
- [Activate and operate](artifact-authoring-reference.md#activate-and-operate)
- [Customer application refresh](artifact-authoring-reference.md#customer-application-refresh)
- [Reusable application helpers](artifact-authoring-reference.md#reusable-application-helpers)
- [Advanced script patterns](artifact-authoring-reference.md#advanced-script-patterns)

## Troubleshooting

- ZIP entry script is missing, nested, or duplicated: verify the archive root and leave exactly one root `.ps1`.
- The script cannot find a payload: resolve it relative to `$PSScriptRoot` and confirm it was packaged.
- Parameters are missing or an installer fails: check the argument format and accepted exit-code list.
- Upload returns 403: verify `Storage Blob Data Contributor` on artifact storage.
- Review runner and Run Command logs using [artifact troubleshooting](troubleshoot/README.md#artifacts).

For Image Build and host-pool deployment procedures, see the [Image Build guide](image-build.md) and [Host Pool Deployment guide](solutions/host-pools/README.md). For downloads, packaging modes, and updater parameters, see the [Update-ImageArtifacts guide](update-image-artifacts.md).
