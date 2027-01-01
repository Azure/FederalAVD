# Example Artifact Packages

Ready-to-use reference packages for common software and configuration tasks.
**These are not used automatically.** Copy the folders you want into `customer/artifacts/`
before running `Update-ImageArtifacts.ps1`.

## Workflow

### 1. Copy artifact folders

Copy each package folder you want into `customer/artifacts/`:

```powershell
# Copy a single package
Copy-Item -Recurse -Path "customer-examples\artifacts\Google-Chrome-Enterprise" `
          -Destination "customer\artifacts\"

# Or copy all packages at once
Copy-Item -Recurse -Path "customer-examples\artifacts\*" -Destination "customer\artifacts\"
```

### 2. Copy and edit downloads.json

Many packages require `Update-ImageArtifacts.ps1` to download their installer automatically.
Copy the example file to your customer parameters folder:

```powershell
Copy-Item -Path "customer-examples\parameters\imageManagement\downloads.json" `
          -Destination "customer\parameters\imageManagement\" -Force
```

Then open `customer\parameters\imageManagement\downloads.json` and **remove every entry
for packages you are not using**. Each entry downloads one or more files at artifact update
time — leaving entries for packages that don't exist in `customer/artifacts/` wastes
download bandwidth and upload time. The `DestinationFolders` field on each entry identifies
which artifact folder(s) receive the downloaded file.

Packages that have no `downloads.json` entry are either fully self-contained (scripts and
configuration only) or require manually staged files (such as patch files for
`Windows-Catalog-Updates`).

### 3. Upload to blob storage

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId "<artifactsStorageAccountResourceId>"
```

> See [customer/README.md](../../customer/README.md) for full copy commands,
> `-CustomerRootPath` usage for external customer repos, and source control options.

### Passing arguments to PowerShell artifacts

Image-build and session-host customizations pass one `arguments` string through the shared
`Invoke-Customization.ps1` orchestrator. For every `.ps1` artifact, including a `.ps1` inside a
ZIP package, write the string as you would after the script name at a Windows PowerShell prompt.
PowerShell binds the values to the types in the script's `param()` block, so declare the types you
need instead of converting strings inside the script.

- Strings: `-Mode Full` or `-Mode 'Value with spaces'`
- Numbers: `-Days 30`
- Booleans: `-Enabled $true` or `-Enabled $false`
- Switches: `-Force` with no value, or `-Force:$false`
- Arrays: `-Domains @('a.com','b.com')` or `-Codes 0,3010`
- Hashtables: `-Settings @{ Name = 'value'; Count = 2 }`

Single quotes require no JSON escaping. Only literal values are accepted: variables, subexpressions,
and commands fail the customization before the script runs. If an artifact accepts structured data
as a string, such as the JSON accepted by Edge `ManagedSearchEngines`, pass it in single quotes.
EXE, MSI, and BAT artifacts use their executable's own command-line syntax instead.

See [Artifact argument guidance](../../docs/solutions/image-management/reference-artifact-contract.md#the-invoke-customizationps1-orchestrator) for
the complete shared argument contract.

---

## Application script structure

All 23 software installer examples keep canonical discovery/removal/process/logging helpers embedded
in their root script, authored in [`ArtifactFramework.ps1`](../../tools/ArtifactFramework.ps1).
The main script passes product matching rules, arguments, timeouts, and success codes explicitly;
no external module is required. See the
[reusable application helper contract](../../docs/solutions/image-management/reference-artifact-helpers.md#reusable-application-helpers).

Update embedded definitions with
`& .\tools\Sync-ArtifactFramework.ps1 -ArtifactPath <package directories>` from the repository root.
[`Artifacts.Framework.Tests.ps1`](../../tests/Artifacts.Framework.Tests.ps1) enforces identical helper
implementations. Use framework-only synchronization for customized customer scripts, preserving
product configuration, READMEs, and staged installers.

## Available packages

| Package | Description | downloads.json key(s) |
| --- | --- | --- |
| [7-Zip](7-Zip/) | 7-Zip archiver | `7Zip` |
| [Adobe-Acrobat-Reader-DC](Adobe-Acrobat-Reader-DC/) | Adobe Acrobat Reader DC | `AdobeAcrobatReaderDC` |
| [BuiltIn-UWP-Apps](BuiltIn-UWP-Apps/) | Provision built-in Windows UWP apps for all users | `WindowsCalculator`, `MicrosoftPaint`, `SnippingTool`, `Notepad`, `MicrosoftClipchamp`, `MicrosoftPhotos` |
| [Configure-AVDSessionHostPolicy](Configure-AVDSessionHostPolicy/) | Configure session limits, lock behavior, time-zone redirection, RemoteApp shell, AVD security, graphics, Shortpath, and clipboard policies | None; bundled `AdminTemplates` and MIT notice |
| [Configure-ChromePolicy](Configure-ChromePolicy/) | Apply Google Chrome Group Policy settings, including search provider enforcement | None; bundled `AdminTemplates` and provenance notice |
| [Configure-DesktopBackground](Configure-DesktopBackground/) | Set a custom desktop wallpaper; nine MissionReady images with Federal Generic as the default | — |
| [EdgeFavoritesBackupRestore](EdgeFavoritesBackupRestore/) | Schedule per-user Edge favorites HTML backups with backup/restore shortcuts and selective HTML recovery | None |
| [Configure-EdgePolicy](Configure-EdgePolicy/) | Apply Edge Group Policy settings, including search provider enforcement | None; bundled `AdminTemplates` and provenance notice |
| [Configure-LocalServiceAccount](Configure-LocalServiceAccount/) | Create or update a local service account using a Key Vault password | — |
| [Configure-Office365Policy](Configure-Office365Policy/) | Apply Microsoft 365 Group Policy settings | None; bundled `AdminTemplates` and provenance notice |
| [Configure-OneDrivePolicy](Configure-OneDrivePolicy/) | Configure OneDrive Known Folder Move and free-space thresholds | — |
| [Configure-OneDrivePinnedFolders](Configure-OneDrivePinnedFolders/) | Stage a per-user OneDrive folder-pinning script with a delayed sign-in task and failure retries | — |
| [Configure-SecureNetworkProtocols](Configure-SecureNetworkProtocols/) | Disable legacy TLS/SSL and weak cipher suites | — |
| [Configure-WindowsUpdatePolicy](Configure-WindowsUpdatePolicy/) | Configure Windows Update / WSUS policy settings | — |
| [DoD-InstallRoot](DoD-InstallRoot/) | Install DoD Root CA certificates | `DoDInstallRoot` |
| [DoD-STIGs](DoD-STIGs/) | Apply DoD STIGs via LGPO | `DoDSTIGGPOPackage`, `LGPO` |
| [DoD-Windows11-STIG-Intune-Delta](DoD-Windows11-STIG-Intune-Delta/) | Windows 11 STIG delta settings for Intune-managed devices | — |
| [Enable-CertPaddingCheck](Enable-CertPaddingCheck/) | Enable certificate padding check registry key | — |
| [Git-for-Windows](Git-for-Windows/) | Git for Windows | `GitForWindows` |
| [Google-Chrome-Enterprise](Google-Chrome-Enterprise/) | Google Chrome Enterprise MSI | `GoogleChromeEnterprise` |
| [Microsoft-AVD-Multimedia-Redirection](Microsoft-AVD-Multimedia-Redirection/) | AVD multimedia redirection service and browser extensions (Azure Commercial only) | `AVDMultimediaRedirection` |
| [Microsoft-AzCLI](Microsoft-AzCLI/) | Azure CLI | `AzCli` |
| [Microsoft-Defender-VDI-Onboarding](Microsoft-Defender-VDI-Onboarding/) | Stage one-time Microsoft Defender for Endpoint non-persistent VDI onboarding | - (tenant package is manually staged) |
| [Microsoft-Edge-Enterprise](Microsoft-Edge-Enterprise/) | Microsoft Edge Enterprise MSI | `MicrosoftEdgeEnterprise` |
| [Microsoft-FSLogix](Microsoft-FSLogix/) | FSLogix Apps | `FSLogix` |
| [Microsoft-Power-BI-Desktop](Microsoft-Power-BI-Desktop/) | Power BI Desktop | `PowerBIDesktop` |
| [Microsoft-PowerShell-7](Microsoft-PowerShell-7/) | PowerShell 7 | `PowerShell7` |
| [Microsoft-VSCode](Microsoft-VSCode/) | Visual Studio Code | `VSCode` |
| [Microsoft-WSL2](Microsoft-WSL2/) | Install WSL 2 and prepare one selected Linux distribution in two image-build phases | `MicrosoftWSL2` and one of `WSLUbuntu2404`, `WSLUbuntu2204`, `WSLDebian`, `WSLKaliLinux`, `WSLRockyLinux9` |
| [Notepad-PlusPlus](Notepad-PlusPlus/) | Notepad++ | `NotepadPlusPlus` |
| [PuTTY](PuTTY/) | PuTTY SSH client | `PuTTY` |
| [Use-KeyVault-Secret](Use-KeyVault-Secret/) | Retrieve an Azure Key Vault secret from a Run Command using a user-assigned managed identity | — |
| [Windows-11-RSAT](Windows-11-RSAT/) | Install selected Windows 11 RSAT capabilities from preferred offline media with online fallback | — (optional manually staged payload) |
| [Windows-Catalog-Updates](Windows-Catalog-Updates/) | Windows patches from Microsoft Update Catalog (air-gapped) | — (manually staged) |
