[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: [Parameters](reference.md) · **Artifact contract** · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md) · [Artifact script](reference-artifact-script.md) · [Artifact downloads](reference-artifact-downloads.md) · [Artifact staging](reference-artifact-staging.md)

# Artifact execution contract

Use this Image Management reference for customization arguments, execution, logging, and the low-to-high artifact handoff.

## Arguments and exit codes

Arguments for ZIP and PS1 artifacts use native PowerShell syntax: write them as you would after the script name at a Windows PowerShell prompt. PowerShell binds them to the types in the script's `param()` block. EXE, MSI, and BAT arguments use native installer or process syntax.

### PowerShell argument syntax

| Type | Script declaration | Arguments string syntax |
| --- | --- | --- |
| String | `[string]$Mode = 'Full'` | `-Mode Minimal` or `-Mode 'my value'` |
| Number | `[int]$Days` | `-Days 30` |
| Boolean | `[bool]$Enable = $true` | `-Enable $true` or `-Enable $false` (unquoted `true` and `false` also work) |
| Switch | `[switch]$SkipShortcuts` | `-SkipShortcuts`, or `-SkipShortcuts:$false` |
| Array | `[string[]]$Domains`, `[int[]]$Codes` | `-Domains 'a.com','b.com'` or `-Domains @('a.com','b.com')`; `-Codes 0,3010` |
| Hashtable | `[hashtable]$Settings` | `-Settings @{ Name = 'value'; Count = 2 }` |

Only literal values are accepted. Variables other than `$true`, `$false`, and `$null`, subexpressions, commands, pipelines, redirections, and `;` or `#` outside quotes fail the customization before the script runs.

Enclose text in single quotes when it contains spaces or characters such as `$ & ; | ( ) { } < > # ,`. Single quotes need no JSON escaping. In a JSON file, write each backslash as `\\`.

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
| `.ps1` | Executed directly with PowerShell | Bound natively by PowerShell (literal values only) |
| `.zip` | Extracted, then the first root-level `.ps1` is invoked | Bound natively by PowerShell (literal values only); package exactly one root-level script because the runner does not reject duplicates |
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
   - If Uri matches BlobStorageSuffix AND UserAssignedIdentityClientId provided:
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
   │  ├─ Reject any argument that is not a literal value
   │  └─ Call script and let PowerShell bind the arguments: & $Script <Arguments>
   └─ .ZIP:
      ├─ Extract to subfolder in temp directory
      ├─ Find first .ps1 file in root of extracted content
      ├─ Reject any argument that is not a literal value
      └─ Call script and let PowerShell bind the arguments: & $Script <Arguments>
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

Follow [Prepare the Low-to-High Transfer Bundle](../../plan/air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle)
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

> For the full packaging and staging details (rules, directory layout, `-CustomerRootPath` usage, air-gapped file placement), see [Update-ImageArtifacts.ps1 Script Guide — Artifacts Directory Structure](reference-artifact-staging.md#artifacts-directory-structure).

### Maintainer reference

Find repository-maintenance, policy-template, helper-framework, and advanced authoring guidance in the [artifact authoring and maintenance reference](reference-artifact-authoring.md):

- [Repository-managed templates and snapshots](reference-artifact-authoring.md#repository-managed-templates-and-snapshots)
- [Bundled Teams prerequisites](reference-artifact-authoring.md#bundled-teams-prerequisites)
- [Policy artifact help standard](reference-artifact-authoring.md#policy-artifact-help-standard)
- [Policy parameter values](reference-artifact-authoring.md#policy-parameter-values)
- [Bundled policy templates](reference-artifact-authoring.md#bundled-policy-templates)
- [Bundled template layout](reference-artifact-authoring.md#bundled-template-layout)
- [Refresh administrative templates](reference-artifact-authoring.md#refresh-administrative-templates)
- [Scheduled artifact refresh](reference-artifact-authoring.md#scheduled-artifact-refresh)
- [Activate and operate](reference-artifact-authoring.md#activate-and-operate)
- [Customer application refresh](reference-artifact-authoring.md#customer-application-refresh)
- [Reusable application helpers](reference-artifact-helpers.md#reusable-application-helpers)
- [Advanced script patterns](reference-artifact-helpers.md#advanced-script-patterns)

**Next:** [Artifact authoring](reference-artifact-authoring.md).
