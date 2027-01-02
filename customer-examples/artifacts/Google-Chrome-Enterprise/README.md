[FederalAVD](../../../README.md) › [Artifacts](../README.md) › Google Chrome Enterprise
[How artifacts work](../../../docs/solutions/image-management/artifacts.md)

# Google Chrome Enterprise

Install or remove the x64 Google Chrome Enterprise MSI on the VM.
Use image-build `customizations` to bake Chrome into an image, `sessionHostCustomizations` for
host provisioning, or a VM Application for independent install/remove lifecycle ownership.
Copy to `customer/artifacts/Google-Chrome-Enterprise`. Installation needs exactly one staged
root-level MSI and no public runtime download; browser use requires the intended network access.

## Parameters

| Parameter | Default | Accepted values | Example value | Notes |
| --- | --- | --- | --- | --- |
| `DeploymentType` | `Install` | `Install`, `Uninstall` | `Uninstall` | Uninstall finds the Google Chrome MSI registration; absent is success, multiple matches fail. |
| `DisableUpdates` | `$true` | Boolean `$true`, `$false` | `$false` | Install with true writes update settings; false skips them, **does not remove prior settings**. Uninstall leaves settings intact. |
| `SuccessExitCodes` | `@(0,3010)` | Integer array | `@(0,3010)` | Accepted MSI results; `3010` means reboot required, not an automatic script restart. |

Keep a patched image/update lifecycle when disabling automatic updates. Use one delivery model
per application: do not both bake Chrome and assign it as a VM Application without a tested
upgrade/remove contract. The package's staging filename is not a script dependency.

## Examples

### Test on a VM

Use when the approved MSI is staged beside the entry script; run from the artifact folder:

```powershell
.\Deploy-GoogleChromeEnterprise.ps1
.\Deploy-GoogleChromeEnterprise.ps1 -DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)
.\Deploy-GoogleChromeEnterprise.ps1 -DeploymentType Install -DisableUpdates $true
```

Use when deliberately removing Chrome from a test VM:

```powershell
.\Deploy-GoogleChromeEnterprise.ps1 -DeploymentType Uninstall -SuccessExitCodes @(0,3010)
```

### Image-build JSON

Use to install before Windows Update/optimization; merge this excerpt into the ARM parameter file:

```json
{
  "customizations": {
    "value": [
      {
        "name": "Chrome",
        "blobNameOrUri": "Google-Chrome-Enterprise.zip",
        "arguments": "-DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)",
        "restart": false
      }
    ]
  }
}
```

### Session-host JSON and Portal

Use when installing during host provisioning instead of baking into the image:

```json
{
  "sessionHostCustomizations": {
    "value": [
      {
        "name": "Chrome",
        "blobNameOrUri": "Google-Chrome-Enterprise.zip",
        "arguments": "-DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)"
      }
    ]
  }
}
```

Image Build: **Add Custom Software** → **Custom Scripts and Software** →
**Name** `Chrome`, **Blob Name (or URI)** `Google-Chrome-Enterprise.zip`.
Host Pool / Session Hosts: **Customizations** → **Name** `Chrome`,
**Blob Name or URI** `Google-Chrome-Enterprise.zip`. In **Arguments**, enter:

```text
-DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)
```

Supply the approved artifact container/identity. Follow
[quoting arguments](../../../docs/contribute/artifact-readme-template.md#quoting-arguments);
use literal Booleans/arrays, not variables. VM Applications use the same lifecycle commands
but require separate publication/version assignment, not just a ZIP upload.

## Verify

Run elevated to inspect installed MSI registration and emitted update settings:

```powershell
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' |
    Where-Object { $_.DisplayName -eq 'Google Chrome' -and $_.Publisher -like 'Google*' } |
    Select-Object DisplayName,DisplayVersion,Publisher,PSChildName
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Update'
Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Google\Update'
```

With DisableUpdates true, the script emits DWORD `UpdateDefault=0`,
`DisableAutoUpdateChecksCheckboxValue=1`, and `AutoUpdateCheckPeriodMinutes=0` at both update
paths above. These are implementation facts, not proof that a particular Google updater honors
them. False and Uninstall retain existing values. Confirm effective updater behavior on the target
Chrome version under approved policy. Uninstall verifies MSI registration is removed.
Logs: `C:\Windows\Logs\Deploy-GoogleChromeEnterprise-<timestamp>.log`; wrapper:
`C:\Windows\Logs\<customizationName>.log`. Launch Chrome as the user, inspect version and required
sites; install/remove/update behavior is **untested in a live deployment**.

## Troubleshoot

| Symptom | Cause and action |
| --- | --- |
| No MSI / several MSIs | Stage exactly one approved root-level MSI; zero/multiple files stop installation. |
| Uninstall finds several registrations | Inventory conflicting installs before operator cleanup; do not guess a ProductCode. |
| MSI busy or timed out | Script retries 1618 up to 11 attempts, with 30-second waits; each process has a 10-minute timeout. Review competing installs/logs. |
| Updates still disabled with false | False skips writes; it is not a policy reset. Resolve existing settings through their owning policy process. |
| Installation says reboot required | 3010 is accepted; schedule restart through the image/host workflow. |

## Air-gapped and offline

The `GoogleChromeEnterprise` download entry stages Google's official x64 MSI as
`GoogleChromeEnterprise.msi`. On a connected preparation machine, run this from the repository root:

```powershell
Invoke-WebRequest -Uri 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' -OutFile '.\customer\artifacts\Google-Chrome-Enterprise\GoogleChromeEnterprise.msi'
```

Review licensing/signature/version under the approved process, transfer the complete selected
artifact folder, then run `deployments/Update-ImageArtifacts.ps1 -SkipDownloadingNewSources`
with the approved artifact storage ID. Do not transfer an unreviewed bulk download directory.
The script consumes the only MSI, independent of filename; it does not download during install.

## Reference

- [Windows Installer command-line options](https://learn.microsoft.com/windows/win32/msi/command-line-options)
- [Windows Installer error codes](https://learn.microsoft.com/windows/win32/msi/error-codes)

**Next:** [VM Application publication and ownership](../../../docs/solutions/image-management/vm-applications.md).
