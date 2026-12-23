# Deploy Adobe Acrobat Reader DC

The lifecycle script installs the only root-level `.exe` file in the package. The filename in
`downloads.json` is a stable staging name, not a script dependency; zero or multiple EXE files
stop installation.

This artifact installs or removes the 64-bit Adobe Acrobat Reader DC package. Copy this folder to
`customer/artifacts/Adobe-Acrobat-Reader-DC` before packaging it with
`Update-ImageArtifacts.ps1`.

## Lifecycle Commands

Install is the default so existing image-build and session-host customizations remain compatible:

```powershell
.\customer\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1
.\customer\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1 -DeploymentType Install
```

Both update modes install silently and suppress installer-initiated reboots. Automatic updates
are disabled by default:

```powershell
.\customer\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1 -DeploymentType Install -DisableUpdates $true
.\customer\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1 -DeploymentType Install -DisableUpdates $false
```

With `-DisableUpdates $true`, the installer receives `UPDATE_MODE=0` (manual updates) and
`DISABLE_ARM_SERVICE_INSTALL=1` (do not install the updater service). After successful installation,
the script also disables an existing Adobe ARM service and removes matching updater tasks.
With `-DisableUpdates $false`, the installer receives `UPDATE_MODE=3` (automatic updates), and
the script does not perform that cleanup. This mode is intended for fresh installations; it does
not explicitly restore services or tasks disabled by a previous deployment.

Neither update mode passes the legacy `DISABLE_BROWSER_INTEGRATION` property.

The installer arguments omit disk optimization to avoid adding defragmentation work and omit the
unverified thumbnail-preview value. The existing ten-minute timeout and success exit codes
`0` and `3010` are unchanged. Verify both modes with the exact staged EXE on a representative VM;
these command-line changes do not establish the cause of a previous timeout.

Official Adobe references:

- [Bootstrapper and MSI command-line switches](https://www.adobe.com/devnet-docs/acrobatetk/tools/AdminGuide/cmdline.html#msi-switches)
- [Adobe MSI properties](https://www.adobe.com/devnet-docs/acrobatetk/tools/DesktopDeployment/properties.html)
- [Reader EXE wrapper example](https://www.adobe.com/devnet-docs/acrobatetk/tools/Wizard/basics.html#expand-exe-packages)

Remove the application with the same artifact entry script:

```powershell
.\customer\artifacts\Adobe-Acrobat-Reader-DC\Deploy-AdobeReaderDC.ps1 -DeploymentType Uninstall
```

Installation runs the packaged EXE bootstrapper. Adobe's bootstrapper installs
an MSI-backed product, so removal discovers the native HKLM uninstall registration whose publisher
is Adobe and whose ProductCode belongs to Adobe's `AC76BA86` Acrobat family. It then runs
`msiexec.exe /x <ProductCode> /qn /norestart`.

Removal fails when multiple matching registrations exist rather than choosing one arbitrarily. It
treats an application that is not installed as success.

> **Unified application:** Adobe's 64-bit application can provide Reader or paid Acrobat features
> from the same installation based on licensing. Removing this VM Application removes that shared
> installation. Do not use its remove operation on machines where a separately managed Acrobat
> installation must remain.

## Connected Packaging

The `AdobeAcrobatReaderDC` entry in
`customer-examples/parameters/imageManagement/downloads.json` downloads the full x64 installer
using `WingetId: Adobe.Acrobat.Reader.64-bit` and `WingetSource: winget`, then stages it in this
folder as `AcrobatRdrDCx64.exe`. The
[WinGet installer manifest](https://github.com/microsoft/winget-pkgs/tree/master/manifests/a/Adobe/Acrobat/Reader/64-bit)
identifies the versioned Adobe CDN payload and publishes `-sfx_nu /sAll /rs /msi` as its silent
switches.

Do not substitute Microsoft Store product `XPDP273C0XHQH2`. Its manifest currently resolves to
the small `readerdc64_mui_install.exe` download bootstrapper and specifies a different silent
command, including `/msstore headless=true`. Renaming that file does not turn it into the full
installer expected by this artifact.

For an existing customer manifest, update the Adobe entry's `WingetId` and `WingetSource`
without replacing unrelated entries. Redownload and repackage the artifact to replace any
previously staged Store bootstrapper; updating the manifest alone does not update an existing ZIP.

After copying this folder and the downloads manifest into `customer/`, run:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
  -StorageAccountResourceId '<artifactsStorageAccountResourceId>'
```

## Offline Packaging

On a connected system, download the configured package with winget:

```powershell
winget download `
  --id Adobe.Acrobat.Reader.64-bit `
  --source winget `
  --exact `
  --architecture x64 `
  --download-directory .\ReaderDownload `
  --skip-license `
  --accept-package-agreements `
  --accept-source-agreements `
  --disable-interactivity
```

Alternatively, download an approved full-installer version directly from Adobe. This is a pinned
example; obtain the URL and SHA256 for your approved version from its WinGet installer manifest:

```powershell
Invoke-WebRequest `
  -Uri 'https://ardownload2.adobe.com/pub/adobe/acrobat/win/AcrobatDC/2600322075/AcroRdrDCx642600322075_MUI.exe' `
  -OutFile '.\customer\artifacts\Adobe-Acrobat-Reader-DC\AcrobatRdrDCx64.exe'
```

Verify a directly downloaded file's SHA256 against the manifest before transferring it. Transfer
the full installer through the approved process and place it in
`customer/artifacts/Adobe-Acrobat-Reader-DC` as `AcrobatRdrDCx64.exe`, replacing the previous payload.
Keep exactly one root-level EXE. WinGet runs only on the connected preparation system; do not
transfer the low-side downloads manifest into an air-gapped environment. Package the pre-staged
file without downloading a replacement after all required base files are also staged:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
  -StorageAccountResourceId '<artifactsStorageAccountResourceId>' `
  -SkipDownloadingNewSources
```

Validate installation under SYSTEM on a representative image-build VM, including with installer
download endpoints unavailable. Source and command-line checks do not prove that the earlier
ten-minute timeout is resolved.
