# Configure-Office365.ps1

## Overview

This PowerShell script configures Microsoft Office 365 (Microsoft 365) policies for Azure Virtual Desktop environments using a built-in Registry.pol (PReg format) direct writer — no LGPO.exe required. It optimizes Outlook performance and behavior for AVD session hosts.

## Purpose

- Configure Office 365/Microsoft 365 policies via Local Group Policy
- Disable automatic Office updates (for controlled image management)
- Optimize Outlook email cache duration
- Configure Outlook calendar synchronization settings
- Improve Outlook performance in AVD environments

## Where to get the Office Administrative Templates

This example includes Office templates 5568.1000 in [AdminTemplates](AdminTemplates/):
12 ADMX files and their 12 matching English ADML files, totaling 7.9 MiB. Other languages,
Office Customization Tool files, DLLs, and spreadsheets are not included. Copy the complete folder,
including [AdminTemplates.NOTICE.txt](AdminTemplates.NOTICE.txt), into
`customer/artifacts/Configure-Office365Policy/` before customization. No download or EXE extraction
runs on the image VM. The [package inventory](../policy-packages.json) records the source EXE
version, length and hash, plus every retained file's length and hash. Publisher terms apply;
these templates must suit your licensed Office version.

Microsoft publishes the Office ADMX/ADML templates as a self-extracting EXE:

- Download page: [Administrative Template files (ADMX/ADML) for Microsoft 365 Apps](https://www.microsoft.com/en-us/download/details.aspx?id=49030)
- The exact version-specific x64 source URL is recorded in the package inventory.
- The [scheduled refresh](../../../docs/artifacts-guide.md#scheduled-artifact-refresh) prepares reviewed updates.

Maintainers can refresh only Office from a connected Windows system, from the repository root,
after establishing redistribution/repackaging rights:

```powershell
& ./tools/Update-RepositoryArtifactSnapshots.ps1 -PackageNames Office `
  -ApprovalReference 'Your actual redistribution/repackaging approval record'
```

The refresh resolves Microsoft's current Download Center metadata, downloads `AdminTemplates_x64.exe`
into temporary storage, validates Microsoft's signature, and runs its `/extract:<directory> /quiet`
switch there. The shared builder retains only ADMX, matching English ADML, and supplied vendor
notices, validates XML and the 25 MiB limit, then replaces the folder and updates provenance.
No separately named license file or 7-Zip installation is assumed.

After reviewing a refresh, replace the customer artifact's `AdminTemplates` folder and provenance
notice. Remove obsolete `Office365AdministrativeTemplates` entries from customer download manifests
and legacy `AdminTemplates_x64.exe` files from the customer artifact; the script no longer consumes EXEs.

## Parameters

### `DisableUpdates`

- **Type:** Boolean
- **Default:** Not set (optional parameter)
- **Description:** When `$true`, disables automatic Office 365 updates
- **Recommendation:** Set to `$true` in AVD environments for controlled update management

### `EmailCacheTime`

- **Type:** String
- **Default:** `"1 month"`
- **Options:**
  - `"Not Configured"`
  - `"3 days"`
  - `"1 week"`
  - `"2 weeks"`
  - `"1 month"` *(Recommended)*
  - `"3 months"`
  - `"6 months"`
  - `"12 months"`
  - `"24 months"`
  - `"36 months"`
  - `"60 months"`
  - `"All"`
- **Description:** Amount of email to cache locally in Outlook
- **Recommendation:** `"1 month"` for AVD (balances performance and cache size)

### `CalendarSync`

- **Type:** String
- **Default:** `"Primary Calendar Only"`
- **Options:**
  - `"Not Configured"`
  - `"Inactive"` - Disable calendar sync
  - `"Primary Calendar Only"` *(Recommended)*
  - `"All Calendar Folders"`
- **Description:** Controls which calendars are synchronized in Cached Exchange Mode
- **Recommendation:** `"Primary Calendar Only"` for optimal performance ([Microsoft Support Article](https://support.microsoft.com/en-us/help/2768656))

### `CalendarSyncMonths`

- **Type:** String
- **Default:** `"1"`
- **Options:** `"Not Configured"`, `"1"`, `"3"`, `"6"`, `"12"`
- **Description:** Number of months of calendar data to synchronize
- **Recommendation:** `"1"` month for optimal performance ([Microsoft Support Article](https://support.microsoft.com/en-us/help/2768656))

## Usage Examples

### Basic Usage (Recommended Settings)

```powershell
.\Configure-Office365.ps1
```

### Disable Office Updates

```powershell
.\Configure-Office365.ps1 -DisableUpdates $true
```

### Custom Email Cache (3 Months)

```powershell
.\Configure-Office365.ps1 -EmailCacheTime "3 months"
```

### All Calendar Folders with 3 Months Sync

```powershell
.\Configure-Office365.ps1 -CalendarSync "All Calendar Folders" -CalendarSyncMonths "3"
```

### Complete Custom Configuration

```powershell
.\Configure-Office365.ps1 `
    -DisableUpdates $true `
    -EmailCacheTime "2 weeks" `
    -CalendarSync "Primary Calendar Only" `
    -CalendarSyncMonths "1"
```

## What the Script Does

### 1. Office Administrative Templates

Copies local `AdminTemplates/*.admx` into `C:\Windows\PolicyDefinitions` and matching
`AdminTemplates/en-us/*.adml` into its `en-us` subdirectory. Missing required templates or English
resources fail the artifact before policy configuration; no download or extraction runs on the VM.

### 2. Policy Configuration

#### Update Management

- Disables automatic Office updates (if specified)
- Allows controlled update management through image versioning

#### Email Cache Optimization

- Configures Outlook to cache specified duration of email
- Reduces OST file size
- Improves login times in AVD

#### Calendar Synchronization

- Limits calendar sync to primary calendar only
- Reduces sync time and cache size
- Prevents performance issues with large calendars

### 3. Registry Configuration

- Calendar sync settings (`CalendarSyncWindowSetting`, `CalendarSyncWindowSettingMonths`) are written directly to the Default User hive because they are **not ADMX-backed** — Outlook reads them from a non-policy registry path
- All other policy values are written via Registry.pol (PReg) when ADMX templates are available

### 4. Policy Application

- Writes settings directly to `Registry.pol` in MS-GPREG (PReg) binary format — no LGPO.exe or internet access required for the policy write step
- Updates `gpt.ini` so the Group Policy client on deployed session hosts knows to process the Registry CSE
- `gpupdate` is intentionally not called during image build; the GP client processes `Registry.pol` automatically at startup/logon on deployed machines

## Policy Settings Applied

```text
Computer Configuration
└── Administrative Templates
    └── Microsoft Office 2016 (Machine)
        └── Updates
            ├── Hide Update Notifications: [Enabled]          (always)
            ├── Hide Enable/Disable Updates: [Enabled]        (always)
            └── Enable Automatic Updates: [Disabled]          (if -DisableUpdates $true)

User Configuration
└── Administrative Templates
    └── Microsoft Office 2016
        ├── Miscellaneous
        │   └── Insider Slab Behavior: [2 = do not show insider prompts]  (always)
        └── Microsoft Outlook 2016
            └── Account Settings > Exchange > Cached Exchange Mode
                ├── Use Cached Exchange Mode: [Enabled]
                └── Download email for the past: [Per -EmailCacheTime]

Default User hive  (not ADMX-backed; written directly to Default\NTUSER.dat)
└── Software\Microsoft\Office\16.0\Outlook\Cached Mode
    ├── CalendarSyncWindowSetting: [Per -CalendarSync]
    └── CalendarSyncWindowSettingMonths: [Per -CalendarSyncMonths]
```

## Registry Locations

### Office Updates (Computer — policy path)

```text
HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate
  HideUpdateNotifications:  1  (always)
  HideEnableDisableUpdates: 1  (always)
  EnableAutomaticUpdates:   0  (only when -DisableUpdates $true)
```

### Insider prompts (User — policy path, written to User Registry.pol)

```text
HKCU:\Software\Policies\Microsoft\Office\16.0\Common
  InsiderSlabBehavior: 2  (always)
```

### Outlook email cache (User — policy path, written to User Registry.pol)

```text
HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode
  Enable:                1  (when any cache setting is configured)
  SyncWindowSetting:     [Value based on -EmailCacheTime]
  SyncWindowSettingDays: [3, 7, or 14 for sub-month windows; otherwise 0]
```

### Outlook calendar sync (NOT policy path — written to Default User hive)

```text
HKCU:\Software\Microsoft\Office\16.0\Outlook\Cached Mode
  CalendarSyncWindowSetting:       [Value based on -CalendarSync]
  CalendarSyncWindowSettingMonths: [Value based on -CalendarSyncMonths]
```

> **Note:** CalendarSyncWindowSetting and CalendarSyncWindowSettingMonths are read by
> Outlook from the non-policy registry path (`Microsoft\Office`, not `Policies\Microsoft\Office`).
> The script writes them to the Default User hive (`C:\Users\Default\NTUSER.dat`) during
> image build so every new user profile inherits the values at first logon.

## Email Cache Time Values

| Setting | SyncWindowSetting | SyncWindowSettingDays | Description |
| --- | :---: | :---: | --- |
| 3 days | 0 | 3 | Cache last 3 days |
| 1 week | 0 | 7 | Cache last week |
| 2 weeks | 0 | 14 | Cache last 2 weeks |
| 1 month | 1 | 0 | Cache last month |
| 3 months | 3 | 0 | Cache last 3 months |
| 6 months | 6 | 0 | Cache last 6 months |
| 12 months | 12 | 0 | Cache last year |
| 24 months | 24 | 0 | Cache last 2 years |
| 36 months | 36 | 0 | Cache last 3 years |
| 60 months | 60 | 0 | Cache last 5 years |
| All | 0 | 0 | Cache all email |

Both DWORD values are written for every configured email window, including zeros. Changing
from a day-based window to months or **All** resets the day override to zero. **Not Configured**
leaves both existing values untouched. This applies to User Registry.pol and to the direct
Default User policy-hive fallback; the fallback remains limited to new profiles.

The pairs match `outlk16.admx` policy `L_CachedExchangeModeSyncSlider` and the matching
English ADML, corroborated by [Microsoft KB3115009](https://support.microsoft.com/help/3115009).
This is the classic Outlook 16.0 Cached Exchange Mode policy, not a new Outlook setting.
Validate the effective window after restarting classic Outlook; changing to **All** can
substantially increase OST and FSLogix profile-container size.

## Performance Recommendations

### AVD Session Host Optimization

**Email Cache:**

- **Small profiles (< 5GB):** `"1 month"` or `"2 weeks"`
- **Medium profiles (5-10GB):** `"2 weeks"` or `"1 week"`
- **Large profiles (> 10GB):** `"1 week"` or `"3 days"`

**Calendar Sync:**

- **Always use:** `"Primary Calendar Only"` with `"1"` month
- Syncing all calendar folders can cause performance issues

### Why These Settings Matter

**Cached Exchange Mode:**

- Stores a copy of mailbox data locally
- Improves Outlook responsiveness
- But increases profile size and login times in AVD

**Reduced Cache Duration:**

- Smaller OST files
- Faster profile loads with FSLogix
- Better user experience in non-persistent desktops

## Logging

Logs are created in:

```text
C:\Windows\Logs\Configuration\Configure-Office365-<timestamp>.log
```

Log entries include:

- ADMX/ADML file deployment
- Policy application details
- Registry value creation

## Functions

| Function | Description |
| --- | --- |
| `Get-InternetFile` | Downloads files from URLs |
| `Get-InternetUrl` | Extracts download URLs from web pages |
| `New-Log` | Initializes logging infrastructure |
| `Set-PolicyRegistryValue` | Queues a registry value for writing to Registry.pol |
| `Remove-PolicyRegistryValue` | Queues a registry value deletion in Registry.pol |
| `Clear-PolicyRegistryKeyValues` | Queues removal of all values under a registry key in Registry.pol |
| `Invoke-PolicyUpdate` | Flushes the queue to Registry.pol and updates gpt.ini |
| `Set-RegistryValue` | Creates or updates registry values outside Group Policy |
| `Write-Log` | Writes formatted log entries |

## Requirements

- **OS:** Windows 10 or Windows 11
- **Permissions:** Administrator / SYSTEM
- **PowerShell:** 5.1 or higher
- **Microsoft 365:** Office 2016, 2019, 2021, or Microsoft 365 Apps
- **Network Access:** Not required; the complete staged artifact is required

## Offline Usage

Transfer the complete artifact folder, including `AdminTemplates` and its provenance notice,
into `customer/artifacts/Configure-Office365Policy/`, then run
`Update-ImageArtifacts.ps1 -SkipDownloadingNewSources`. The script only copies local templates;
it never downloads or extracts an EXE. Missing required files fail rather than silently switching
to a registry-only path. Already-installed templates do not replace the required artifact folder.

## Troubleshooting

### Common Issues

**Issue:** Outlook still downloads all email

- **Solution:** Verify registry values; delete and recreate Outlook profile

**Issue:** Calendar sync settings not applied

- **Solution:** Check User Configuration policies with `gpresult /h report.html`

**Issue:** Office still updates automatically

- **Solution:** Verify Computer Configuration policy; check Task Scheduler for Office Update tasks

**Issue:** ADMX files not found

- **Solution:** Ensure Office Administrative Templates are in `C:\Windows\PolicyDefinitions`

### Verification

Check if policies were applied:

```powershell
# Check Office Update setting (Computer)
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate" -Name EnableAutomaticUpdates

# Check Outlook cache settings (User - run as user)
Get-ItemProperty "HKCU:\SOFTWARE\Policies\Microsoft\Office\16.0\Outlook\Cached Mode"

# Generate Group Policy report
gpresult /h C:\Temp\gpresult.html
```

## Best Practices

1. **Test First:** Test settings with pilot users before broad deployment
2. **Profile Size:** Monitor FSLogix profile sizes after changing cache settings
3. **Update Control:** Use DisableUpdates in image-based deployments
4. **Documentation:** Document cache settings for troubleshooting
5. **Regular Review:** Review settings quarterly based on user feedback

## References

- [Microsoft Outlook Performance Best Practices](https://support.microsoft.com/en-us/help/2768656)
- [Office Administrative Template Files](https://www.microsoft.com/en-us/download/details.aspx?id=49030)
- [Configure Outlook Cached Exchange Mode](https://learn.microsoft.com/en-us/outlook/troubleshoot/performance/performance-issues-if-too-many-items-or-folders)

## Support

For issues or questions related to this script, refer to the main repository documentation or contact your IT support team.
