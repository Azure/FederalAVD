[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](image-build.md) | [**Artifacts**](solutions/image-management/artifacts.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

# VDI optimization

`Optimize-AVDImage.ps1` applies selected Windows settings during an Image Build. The profile is meant to match how the resulting session hosts are serviced. It configures services, scheduled tasks, registry and local Group Policy, the default user profile, networking, and optional Windows features; it does not install OneDrive or FSLogix.

The settings below describe what the script attempts to write. They are not proof that every setting is supported or behaves as expected on a particular Windows image. Check the build log and verify the resulting image before production use.

## How Image Build runs it

In the Image Build Portal form, open **Image Customizations > VDI Optimizations**. Select the **VDI Optimization Profile** and, independently, the **Air-gapped / restricted network** checkbox. The corresponding template parameters and script arguments are:

| Portal option | Template parameter | Script argument | Default |
| --- | --- | --- | --- |
| VDI Optimization Profile | `vdiOptimizationProfile` | `OptimizationProfile` | `None` |
| Air-gapped / restricted network | `vdiOptimizationAirGapped` | `AirGapped` | `false` |

Image Build embeds the repository copy of the script in its Run Command; it does not download the script. The Run Command runs after image customizations and their required restarts, before image cleanup and capture. It runs when the profile is not `None` or the Air-gapped checkbox is enabled.

The script writes policy-path values to the machine or default-user `Registry.pol` files itself; it does not require LGPO.exe or ADMX files to create those entries. If writing a `Registry.pol` file fails, it logs a warning and falls back to direct registry writes. Non-policy tuning values are written directly to registry keys.

Both `NonPersistent` and `Persistent` can download the native Microsoft Edge CAB and Office EXE,
validate their Microsoft signatures, and copy their ADMX and matching English ADML to the local
policy definitions folder. This helps policy tools describe settings; it does not install either
application or prove policy behavior. `None` skips these downloads. The `NonPersistent` profile
also copies the installed OneDrive template when available.

With `artifactsContainerUri` configured, the optimizer downloads the staged
`MicrosoftEdgePolicyTemplates.cab` and `MicrosoftOfficeAdminTemplates_x64.exe` using the attached user-assigned
identity (Storage Blob Data Reader). Without artifact storage it uses the pinned public Microsoft
URLs, unless the air-gapped option is on; then it skips the download. The configured package
overwrites existing templates without comparing versions. Use approved packages appropriate for
the installed products and any other template languages. A storage failure does not retry the public source.
Run [`Update-ImageArtifacts.ps1`](solutions/image-management/reference-artifact-script.md) before the build. The pinned URLs change
after a refreshed repository update is reviewed and adopted, not automatically on each build.
After updating from a version that used `AdminTemplates_x64.exe`, upload the newly named Office
package before running an Image Build with the updated template.
Download, signature, extraction, and copy failures are logged as warnings and do not fail
optimization; a copy failure can leave a partial update. Check
`C:\Windows\Logs\Optimize-AVDImage.log` and validate the captured image.
For disconnected builds, stage the files and configure reachable artifact storage before building.

## Profiles and switch

| Selection | What it adds | What it skips or preserves |
| --- | --- | --- |
| `NonPersistent` | Common full-profile settings plus nonpersistent service, task, update-channel, and registry settings. Intended for image-managed pooled hosts. | Disables Windows Update and selected application update channels. Do not use for hosts that must be serviced in place. |
| `Persistent` | Common full-profile settings for hosts managed and serviced in place. | Skips the nonpersistent-only service, task, and update-channel lockdown. Some shared settings still affect update behavior, including Delivery Optimization mode `99` and the Store OS-upgrade policy. |
| `None` | No profile-specific optimization. | Skips full and nonpersistent sections. Image Build also skips the Run Command unless `vdiOptimizationAirGapped` is true. |
| `-AirGapped` / `vdiOptimizationAirGapped = true` | Adds selected restricted-network settings independently of profile, including with `None`. | Does not set the High Performance power plan and is not an outbound firewall. |

## Settings changed

| Setting family | `NonPersistent` | `Persistent` | Air-gapped add-on when enabled |
| --- | --- | --- | --- |
| Policy templates | Edge and Office ADMX/ADML from artifact storage or the pinned public URL (signature checked), overwriting existing templates; OneDrive template copied from the installed client. | Edge and Office, same as NonPersistent. | Never uses public URLs; uses artifact storage when configured, otherwise skips. |
| Services | Common VDI service changes plus Windows Update, VSS, diagnostic, SysMain, telemetry, and Edge update services; sets Optimize Drives to Manual. | Common VDI service changes. | Disables DiagTrack; disables CDP by policy when no full profile is selected. |
| Scheduled tasks | Common telemetry, experience, diagnostics, and maintenance tasks plus OS, defrag, cleanup, and application update tasks. | Common tasks; leaves nonpersistent update and maintenance tasks alone. | No separate scheduled-task group. |
| Machine registry and policy | Common privacy, app-access, Search, shell, diagnostics, Storage Sense, and system settings plus Windows and application update-channel settings. | Common settings; skips the nonpersistent update-channel policies. | Restricts selected cloud content, web Search, SmartScreen and Defender cloud lookups, synchronization, diagnostic uploads, metadata, maps, messaging, model updates, and online tips. Required diagnostic-data level remains `1`. |
| Windows Ink Workspace | Left unchanged to avoid disabling the feature for AVD users; security baselines manage lock-screen policy. Existing values are not cleared. | Same as `NonPersistent`. | No separate change. |
| Default user profile | Applies performance-oriented visual settings and user policies for new profiles. | Same as `NonPersistent`. | With `None`, applies selected user Cloud Content policies. Full profiles already apply the shared user-profile settings. |
| Network and SMB | Applies common BITS peer-cache, BranchCache, network, hotspot, offline-file, and SMB client settings. | Same common settings. | Disables Teredo and online font providers; selected cloud-dependent features are restricted. NCSI passive polling is left unchanged. |
| Storage cleanup | Enables Storage Sense; daily cadence. Temporary-file cleanup is enabled, Recycle Bin threshold is 30 days, Downloads threshold is `0` (never), and cloud-content dehydration threshold is 30 days. Disables scheduled defrag and sets `defragsvc` to Manual for FSLogix compaction. | Enables the same Storage Sense settings with a monthly cadence; does not apply the nonpersistent defrag changes. | No Storage Sense or disk-cleanup settings. |
| Power and tracing | Sets High Performance power plan and disables the selected startup autologgers. | Same as `NonPersistent`. | Does not set the power plan or disable the autologger set. |
| Optional Windows features | Attempts to disable Windows Media Player, Work Folders Client, and XPS Viewer/Services. | Same as `NonPersistent`. | No optional-feature changes. Missing or already-disabled features are logged and skipped. |

The optimizer does not remove AppX packages. AppX removal is a separate Image Build option. It also does not install or configure FSLogix, OneDrive, or Microsoft 365 applications.

## CDP and cross-device settings

The full profiles disable the `CDPSvc` and `CDPUserSvc` services and set the machine `EnableCdp` policy to `0`. Air-gapped mode also sets `EnableCdp` to `0` when used with `None`.

Air-gapped mode sets `AllowCrossDeviceClipboard` to `0` and `UploadUserActivities` to `0`. The script comment says this stops activity-feed uploads while keeping the local feed. The script does not set the Connectivity/DisableCrossDeviceResume policy, which turns off cross-device Resume notifications on Windows 11, version 24H2 and later. That policy is user-scoped and set through MDM (for example, the Intune settings catalog); check its availability for your Windows build. It also does not set Connectivity/AllowPhonePCLinking. Whether disabling CDP alone suppresses Resume has not been validated.

## Run or skip the optimizer

The script requires an elevated PowerShell session and PowerShell 5.1 or later. From the repository root, the help examples include:

```powershell
.\deployments\imageBuild\scripts\Optimize-AVDImage.ps1 -OptimizationProfile NonPersistent
```

For an air-gapped-only run, use the `None` profile and enable the independent switch:

```powershell
.\deployments\imageBuild\scripts\Optimize-AVDImage.ps1 -OptimizationProfile None -AirGapped $true
```

To skip profile and air-gapped settings in Image Build, leave `vdiOptimizationProfile` as `None` and `vdiOptimizationAirGapped` as `false`. Selecting `None` alone does not skip the Run Command if the Air-gapped option is enabled.

## Logging and verification

The script writes `C:\Windows\Logs\Optimize-AVDImage.log` and streams the same entries to Run Command output. Entries use `[OK]`, `[SKIP]`, `[WARN]`, or `ERROR`; a warning or skipped item means that individual change may not have been applied. If Image Build log storage is configured, Run Command output is also sent to a blob named `<image-vm-name>-Optimize-AVDImage-<build-timestamp>.log`.

On a built test VM:

1. Review `C:\Windows\Logs\Optimize-AVDImage.log` for the selected profile and every `[WARN]`, `[SKIP]`, or `ERROR` entry.
2. Run `gpresult /h C:\Windows\Temp\vdi-optimization.html` from an elevated prompt and inspect the resulting policy report. `rsop.msc` is another way to inspect applied Group Policy.
3. Check the services, tasks, and optional features relevant to the selected profile; a successful Run Command alone does not prove their user-visible effect.

## Considerations and limits

- `NonPersistent` disables Windows Update, VSS, and selected Office, Teams, OneDrive, Edge/WebView2, and Store update mechanisms. Use an image-refresh and security-update process for these hosts; do not use this profile for hosts that rely on in-place servicing. Disabling VSS also changes application-consistent Azure VM Backup behavior.
- Both full profiles enable Storage Sense, although Microsoft's VDI article recommends disabling it for Windows Enterprise multi-session. The configured policy can delete unused temporary files, Recycle Bin items older than 30 days, and cloud-backed files unopened for 30 days; the `Downloads` threshold is `0`, which does not delete Downloads files. Validate the retention impact for your users and profile-storage design.
- Air-gapped mode reduces selected operating-system calls but does not block network traffic. It disables SmartScreen and Defender cloud lookups and retains Required diagnostic data. Use network controls for actual egress enforcement.
- Both full profiles overwrite Edge and Office policy templates with the configured packages. For disconnected builds, stage both files and configure artifact storage; with the air-gapped option and no storage, the templates are skipped, not downloaded.
- Full-profile settings include Search policies that block web results and search highlights; local app and file Search are intended to remain available. The script leaves Windows Search itself enabled.
- The script leaves NCSI passive polling, the `OneSyncSvc` service, the `InstallService` service, and the Registry backup and SilentCleanup tasks unchanged. It does not set the OneDrive `PreventNetworkTrafficPreUserSignIn` policy.
- Static Image Build tests check profile selection and expected script operations. The optimization has not been confirmed by running a live Image Build or validating user experience on a resulting Windows image as part of this documentation change.

## Microsoft Learn references

- [Optimizing Windows configuration for VDI desktops](https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/remote-desktop-services-vdi-optimize-configuration)
- [Windows App input redirection support](https://learn.microsoft.com/en-us/windows-app/compare-platforms-features#input-redirection)
- [Windows Ink Workspace policy](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-windowsinkworkspace#allowwindowsinkworkspace)
- [Manage connections from Windows operating system components to Microsoft services](https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services)
- [Storage Policy CSP](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-storage)
- [Connectivity Policy CSP](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-connectivity)
- [gpresult](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/gpresult)

These are upstream context for the implemented settings, restricted-network scope, and policy verification. The settings and profile behavior described above are based on the script code; the references do not establish that every Windows behavior has been validated.

For the Image Build lifecycle and update process, see the [Image Build guide](image-build.md). The implementation is in [Optimize-AVDImage.ps1](../deployments/imageBuild/scripts/Optimize-AVDImage.ps1); its local script reference is in [Image Build PowerShell Scripts](../deployments/imageBuild/scripts/README.md#optimize-avdimageps1).
