# Configure-Office365.ps1

## Overview

Stages Microsoft 365 local policy in Registry.pol and classic Outlook calendar preferences
in Default User during AVD image build. No LGPO.exe or runtime downloads are required.

Defaults follow Microsoft's [Install Office on a custom VHD image](https://learn.microsoft.com/en-us/azure/virtual-desktop/install-office-on-wvd-master-image):
automatic updates disabled, Cached Exchange Mode enabled, and one-month mail and
primary-calendar windows. Maintain and redeploy patched images regularly, or use approved
maintenance outside active user sessions. Office installation, shared computer activation,
architecture/channel selection and FSLogix configuration remain separate prerequisites.

### Where the defaults come from

The baseline follows the sample in Microsoft's **Install Office on a custom VHD image**
documentation for Windows Virtual Desktop (now Azure Virtual Desktop), linked above.
These are image recommendations adopted by this artifact, not Outlook's native defaults:

| Baseline setting | WVD image documentation and artifact behavior |
| --- | --- |
| Automatic Office updates disabled | The article's Office installation XML uses `<Updates Enabled="FALSE"/>`. This artifact applies the same update intent through `AutomaticUpdates Disabled` (`EnableAutomaticUpdates=0`), not by installing Office. |
| Cached Exchange Mode enabled, one month of mail | The article sets `Enable=1` and `SyncWindowSetting=1`. The artifact defaults `EmailCacheTime` to `1 month` and also writes `SyncWindowSettingDays=0` to clear a previous day-based override. |
| Primary-calendar window, one month | The article sets `CalendarSyncWindowSetting=1` and `CalendarSyncWindowSettingMonths=1`. These correspond to `CalendarWindowScope PrimaryCalendar` and `CalendarWindowMonths 1`. |
| Insider option suppressed | The article and artifact set `InsiderSlabBehavior=2`. |
| Office update UI hidden | The article and artifact set `HideUpdateNotifications=1` and `HideEnableDisableUpdates=1`. |

The values follow the image sample, but the application mechanism is not byte-for-byte
identical: ADMX-backed User settings use local User Registry.pol rather than only seeding
Default User. Calendar preferences seed Default User at the product-documented **non-policy**
path; the image article places them under `Policies`. See
[the calendar mapping](#outlook-calendar-sync-not-policy-path--written-to-default-user-hive)
for this intentional difference and the product reference.

Managed add-ins, blocking unmanaged add-ins, and Skype password storage are **optional
administrator choices**, not part of that WVD image baseline. A default invocation does not
configure or remove those settings. Select them only for your installed applications and
approved policy requirements.

## Parameters

| Parameter | Default | Choices and behavior |
| --- | --- | --- |
| `AutomaticUpdates` | `Disabled` | `Disabled` writes Computer policy DWORD 0; `Enabled` writes 1; `Unchanged` preserves it; `NotConfigured` removes it. Click-to-Run only, not MSI Office. |
| `EmailCacheTime` | `1 month` | `3 days`, `1 week`, `2 weeks`, `1 month`, `3 months`, `6 months`, `12 months`, `24 months`, `36 months`, `60 months`, `All`, `Unchanged`, `NotConfigured`. |
| `CalendarWindowScope` | `PrimaryCalendar` | `Disabled` writes 0, `PrimaryCalendar` writes 1, `AllCalendars` writes 2; `Unchanged` preserves both calendar preferences; `NotConfigured` removes both from Default User. |
| `CalendarWindowMonths` | `1` | Integer: `1`, `3`, `6`, `12`. Written only for active `PrimaryCalendar` or `AllCalendars` scope. |
| `OutlookManagedAddins` | Empty | Array of single-ProgID objects with values `0` (blocked), `1` (always enabled), or `2` (user configurable). A nonempty enabled list replaces the entire local list. |
| `OutlookManagedAddinsState` | `Enabled` | `Enabled` applies a nonempty list; empty preserves it. `Unchanged` preserves it. `Disabled` stages delete-all only. `NotConfigured` removes the list's records from User Registry.pol. |
| `OutlookBlockUnmanagedAddins` | `Unchanged` | Independent User policy: `Enabled` writes DWORD `1`, `Disabled` writes `0`, `NotConfigured` stages removal. Default performs **no write or removal**. |
| `SkypePasswordStorage` | `Unchanged` | Skype for Business Computer policy: `Enabled` permits password storage, `Disabled` prevents it, and `NotConfigured` removes the local value. |

`Unchanged` means no write, not removal. `NotConfigured` removes managed values, not other
management or installation configuration. Removing the update policy is not an explicit enable.

A configured mail window or active calendar window enables Cached Mode. `EmailCacheTime
NotConfigured` removes both mail-window policy values and removes managed Cached Mode Enable
unless active calendar windowing requires it. This does not force Online mode or erase the OST.

`CalendarWindowScope Disabled` disables date-window filtering, **not calendar synchronization**;
an existing months value remains dormant. Explicitly supplying `CalendarWindowMonths` with
Disabled, Unchanged or NotConfigured is rejected before any writes. Its unused default does not
enable Cached Mode. Outlook's native defaults when absent are inactive windowing and 6 months;
the artifact deliberately selects the AVD example's active one-month primary-calendar window.

Calendar preferences seed new Windows profiles only. Existing users and FSLogix profiles are
not updated by these Default User writes or removals. Email policy targets classic Outlook,
not new Outlook for Windows.

### Manage Outlook COM add-ins

Use `OutlookManagedAddins` for installed COM add-ins in classic Outlook. Each object contains
one exact ProgID and a value: `0` always blocked, `1` always enabled, or `2` user configurable.
Value `2` exempts the entry from **Block all unmanaged add-ins** without forcing it on.
Duplicate ProgIDs, reserved directive names, invalid values, and entries
combined with a state other than `Enabled` fail before any writes, including `-WhatIf`.

A nonempty enabled list **replaces**, rather than merges, the entire local AddinList:
delete-all first, then the supplied REG_SZ entries. Previously listed entries and any
`policyon` value are removed. Include every entry you intend to retain. Omitted/empty lists
preserve existing configuration; they are not resets.

`Disabled` leaves only a delete-all directive for this key. `NotConfigured` removes all of
this key's records from User Registry.pol, including prior deletion directives, without
staging a new directive. Both require policy refresh before evaluating effective user
values. Neither changes **Block all unmanaged add-ins**, nor forces add-ins to load.
These operations do not alter other local policy keys. Other Office defaults still apply;
use their existing `Unchanged` options when appropriate.

`OutlookBlockUnmanagedAddins` is independent and does nothing by default, even during a list
reset. Enabling it blocks every COM add-in except list entries set to `1` or `2`. With no
permitted entries, **all COM add-ins are blocked**, including when the list is Disabled or
Not Configured. Explicitly disable or remove the block policy if that is your intent.

#### Find the add-in names for your policy

On a representative machine where the add-ins are installed, open Registry Editor and inspect
the following locations for the affected user and machine registrations:

| Registration location | Registry path |
| --- | --- |
| Current user, unversioned | `HKEY_CURRENT_USER\SOFTWARE\Microsoft\Office\Outlook\Addins` |
| Current user, Office 16.0 | `HKEY_CURRENT_USER\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins` |
| Machine, unversioned | `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Office\Outlook\Addins` |
| Machine, Office 16.0 | `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins` |

Use each add-in's **subkey name (ProgID)**, not its `FriendlyName` or Outlook display name.
Preserve its spelling and capitalization. Registration locations vary by add-in and installer;
both versioned and unversioned current-user paths were observed on the owner's test machine.
Microsoft's [managed add-in reference](https://learn.microsoft.com/office/vba/outlook/concepts/getting-started/support-for-keeping-add-ins-enabled)
lists the unversioned discovery paths; do not treat them as an exhaustive inventory.
The managed-policy destination remains `Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency\AddinList`.

Registration scope and policy scope are different: an HKLM registration makes an add-in
available machine-wide, while this **User** policy controls that ProgID for the users receiving
the policy. Microsoft's managed-add-in documentation explicitly lists both HKLM and HKCU as
ProgID sources; it does not limit management to per-user installations. The script does not
rewrite the installation's HKLM registration. No add-ins were found at either HKLM location
in either registry view on the owner's test machine, so enforcement against a machine-registered
add-in remains untested here.

Alternatively, run these read-only commands on that machine as the affected user. On
64-bit Windows, inspect both views, especially for 32-bit Office:

```powershell
reg query "HKCU\SOFTWARE\Microsoft\Office\Outlook\Addins" /reg:64
reg query "HKCU\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins" /reg:64
reg query "HKLM\SOFTWARE\Microsoft\Office\Outlook\Addins" /reg:64
reg query "HKLM\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins" /reg:64
reg query "HKCU\SOFTWARE\Microsoft\Office\Outlook\Addins" /reg:32
reg query "HKCU\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins" /reg:32
reg query "HKLM\SOFTWARE\Microsoft\Office\Outlook\Addins" /reg:32
reg query "HKLM\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins" /reg:32
```

A missing key means no registration at that location/view; check the other location and
the add-in installation. On 32-bit Windows use `/reg:32` only. `HKCU` belongs to the account
running the command, so a different administrator account may not show the user's add-ins.
Do not use `LoadBehavior` or the registration's default value as the managed-policy value.

For example, if the subkey is `Vendor.Required`, put `@{'Vendor.Required'=1}` in
`OutlookManagedAddins`; choose `0` to block it or `2` to leave it user configurable.
Copy the example artifact to `customer\artifacts\Configure-Office365Policy` before
customizing it, and include the complete desired list on every replacement. Verify the
installed add-in and resulting policy on the target Office architecture before rollout.

The policy applies to users through local User Registry.pol, not a machine-scoped Office
policy or Default User preference. Domain or MDM policy can override local policy. This
managed-list setting does not install an add-in, guarantee
successful loading, or suppress every warning. Microsoft notes that Outlook may still
disable an add-in that crashes or fails to load. A slow add-in can continue to degrade
performance. Test with the target Outlook and add-in versions after policy refresh and
Outlook restart. Script-generated behavior is untested in a live deployment; the editor
evidence below is not an image-build or deployed-session-host test.

See Microsoft's [support for keeping add-ins enabled](https://learn.microsoft.com/office/vba/outlook/concepts/getting-started/support-for-keeping-add-ins-enabled)
and [classic Outlook add-in warnings](https://support.microsoft.com/outlook/outlook-add-in-warnings).
New Outlook does not support COM add-ins.

#### Policy evidence and approved exception

Both the locally installed and bundled `outlk16.admx` / English `outlk16.adml` identify
**User Configuration > Administrative Templates > Microsoft Outlook 2016 > Miscellaneous**:

| Policy | Mapping and source behavior |
| --- | --- |
| `L_ListOfManagedAddins` | `software\policies\microsoft\office\16.0\outlook\resiliency\addinlist`; explicit-value list of REG_SZ ProgIDs. ADMX also declares enabled `policyon` DWORD `1` and deletion of `policyon` on Disabled. ADML says Disabled/unconfigured deletes the list. |
| `L_BlockAllUnmanagedAddins` | `software\policies\microsoft\office\16.0\outlook\resiliency`, `restricttolist` DWORD: enabled `1`, disabled `0`. |

[Microsoft's administrator control reference](https://learn.microsoft.com/office/vba/outlook/concepts/getting-started/support-for-keeping-add-ins-enabled)
corroborates the ProgID strings, `0`/`1`/`2` meanings, deletion when disabled/unconfigured,
and crash/load-failure limits.
[Microsoft's troubleshooting reference](https://learn.microsoft.com/office/troubleshoot/office-suite-issues/office-add-in-not-loaded)
corroborates `RestrictToList=1` and blocking all add-ins when no permitted list entries exist.
Neither reference requires `policyon`. Both ADMX policies declare historical
`SUPPORTED_Windows7`; this is not a current supported-edition/build guarantee.

On 2027-01-02 the owner explicitly approved following the observed Local Group Policy Editor
encoding within the tested scope, despite the ADMX `policyon=1` declaration. Read-only
Registry.pol and effective-current-user registry captures established:

| Editor state | User Registry.pol evidence | Effective registry and owner-reported classic Outlook result |
| --- | --- | --- |
| Enabled | REG_SZ `**delvals.` with space + NUL, followed by `TeamsAddin.FastConnect="1"` and `Microsoft.VbaAddinForOutlook.1="0"`; **no `policyon`**. | The same two values were present; Outlook reflected the owner's configured test. |
| Disabled | Only REG_SZ `**delvals.` with space + NUL (192-byte file). | AddinList key absent; owner reported all add-ins enabled after relaunching classic Outlook. |
| Not Configured, after re-enabling the list | Header-only Registry.pol (8 bytes, zero records). | AddinList key absent; owner reported all add-ins available after relaunch. |

The test system reported Windows Enterprise, display version `26H2`, build `26300.10191`,
and Microsoft 365 Apps x64 `16.0.20827.20002`. Its registry ProductName reported
`Windows 10 Enterprise`; the build/version are recorded rather than inferring a marketing
release from that label. Local and bundled template files have different hashes, but these
two policy declarations and explanation texts match.

The script intentionally follows the observed list encoding, not the ADMX enabledList.
Disabled and Not Configured are distinct persisted states despite the same observed client
outcome. The mechanism that cleaned effective values on Not Configured was not traced;
do not assume simply deleting arbitrary policy files or registry values is equivalent.
The approved exception does not establish behavior on other Windows/Office versions,
domain/MDM combinations, or existing FSLogix profiles. Value `2`, unmanaged blocking, and
script-generated transitions still require live validation. No local policy was changed
by the read-only capture commands.

Before rollout, test script-generated Enabled -> Disabled -> Enabled -> NotConfigured
transitions on the target Windows/Office build with an installed add-in. Refresh User policy,
inspect effective HKCU values, restart classic Outlook, and verify blocked, always-enabled
and user-configurable entries. Separately test the unmanaged block enabled, disabled and
removed, including the empty-list case, and verify unrelated policies are retained.

### Skype for Business password storage

`SkypePasswordStorage` configures **Allow storage of user passwords** in the bundled
`lync16.admx` and English ADML. `Disabled` writes Computer policy `savepassword` DWORD `0`
under `SOFTWARE\Policies\Microsoft\Office\16.0\Lync`; `Enabled` writes `1`.
`NotConfigured` removes the local managed value and does not force either behavior.
When unconfigured, the template describes different defaults for domain and workgroup users.

This applies to Skype for Business, not Teams or general Windows credential storage.
[Skype for Business Server in-band provisioning](https://learn.microsoft.com/skypeforbusiness/deploy/deploy-clients/configure-client-bootstrapping-policies)
can override Computer policy, which otherwise takes precedence over User policy.
Test the target client and server after sign-in; live behavior is untested.

## Usage Examples

### AVD Image Defaults

Run on the target VM from the artifact folder; image builds and session-host customizations run it automatically.

```powershell
.\Configure-Office365.ps1
```

### Custom Windows

```powershell
.\Configure-Office365.ps1 -EmailCacheTime '3 months' -CalendarWindowScope AllCalendars -CalendarWindowMonths 3
```

### Enable Automatic Updates

```powershell
.\Configure-Office365.ps1 -AutomaticUpdates Enabled
```

### Keep a required Outlook add-in enabled

Replace the placeholder with the installed add-in's exact ProgID:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddins @(@{'<Vendor.AddinProgID>'=1})
```

For an image-build customization, pass PowerShell array syntax in the `arguments` string:

```json
"arguments": "-OutlookManagedAddins @(@{'<Vendor.AddinProgID>'=1})"
```

### Prevent Skype for Business password storage

```powershell
.\Configure-Office365.ps1 -SkypePasswordStorage Disabled
```

### Configure a managed list and block unlisted add-ins

Run from the artifact folder on the target VM:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddins @(@{'<Required.ProgID>'=1}, @{'<Blocked.ProgID>'=0}, @{'<Optional.ProgID>'=2}) -OutlookBlockUnmanagedAddins Enabled
```

For a Portal customization `arguments` field, use the same array of single-entry objects:

```text
-OutlookManagedAddins @(@{'<Required.ProgID>'=1},@{'<Blocked.ProgID>'=0},@{'<Optional.ProgID>'=2}) -OutlookBlockUnmanagedAddins Enabled
```

For an image-build parameter file:

```json
"arguments": "-OutlookManagedAddins @(@{'<Required.ProgID>'=1},@{'<Blocked.ProgID>'=0},@{'<Optional.ProgID>'=2}) -OutlookBlockUnmanagedAddins Enabled"
```

To release both local policies without changing configurable cache/update settings:

```powershell
.\Configure-Office365.ps1 -AutomaticUpdates Unchanged -EmailCacheTime Unchanged -CalendarWindowScope Unchanged -OutlookManagedAddinsState NotConfigured -OutlookBlockUnmanagedAddins NotConfigured
```

For a Disabled-style list reset, use `-OutlookManagedAddinsState Disabled`. Omit the block
parameter to preserve its existing setting. Fixed Office policies are still staged.

### Preserve Configurable Values

```powershell
.\Configure-Office365.ps1 -AutomaticUpdates Unchanged -EmailCacheTime Unchanged -CalendarWindowScope Unchanged
```

The fixed Insider and update-UI policies are still staged; this is not a no-op invocation.

### Remove Managed Values

```powershell
.\Configure-Office365.ps1 -AutomaticUpdates NotConfigured -EmailCacheTime NotConfigured -CalendarWindowScope NotConfigured
```

### Preview

```powershell
.\Configure-Office365.ps1 -WhatIf
```

`-WhatIf` and declined confirmation return before logging, template copying, policy writes or
hive loading. The previous parameter names and the old `Not Configured` spelling are not supported.

## What the Script Does

### 1. Office Administrative Templates

Copies local `AdminTemplates/*.admx` into `C:\Windows\PolicyDefinitions` and matching
`AdminTemplates/en-us/*.adml` into its `en-us` subdirectory. Missing required templates or English
resources fail the artifact before policy configuration; no download or extraction runs on the VM.

### 2. Policy Configuration

#### Update Management

- Disables automatic Office updates by default, with explicit enable, preserve and removal options
- Allows controlled update management through image versioning

#### Email Cache Optimization

- Configures Outlook to cache specified duration of email
- Limits local history and future cache growth without changing server retention
- Does not guarantee smaller existing OSTs, FSLogix containers or faster sign-in

#### Calendar Synchronization

- Applies a one-month window to the primary calendar by default
- Does not disable synchronization of other calendars
- Does not clean up existing downloaded calendar content

### 3. Registry Configuration

- Calendar sync settings (`CalendarSyncWindowSetting`, `CalendarSyncWindowSettingMonths`) are written directly to the Default User hive because they are **not ADMX-backed** — Outlook reads them from a non-policy registry path
- All other policy values are written via Registry.pol (PReg); bundled templates are required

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
            └── Enable Automatic Updates: [Per -AutomaticUpdates; default Disabled]

User Configuration
└── Administrative Templates
    └── Microsoft Office 2016
        ├── Miscellaneous
        │   └── Insider Slab Behavior: [2 = do not show insider prompts]  (always)
        └── Microsoft Outlook 2016
            └── Account Settings > Exchange > Cached Exchange Mode
                ├── Use Cached Exchange Mode: [Enabled when mail/active calendar window configured]
                └── Download email for the past: [Per -EmailCacheTime]

Default User hive  (not ADMX-backed; written directly to Default\NTUSER.dat)
└── Software\Microsoft\Office\16.0\Outlook\Cached Mode
    ├── CalendarSyncWindowSetting: [Per -CalendarWindowScope]
    └── CalendarSyncWindowSettingMonths: [Per -CalendarWindowMonths; active scope only]
```

## Registry Locations

### Office Updates (Computer — policy path)

```text
HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate
  HideUpdateNotifications:  1  (always)
  HideEnableDisableUpdates: 1  (always)
  EnableAutomaticUpdates:   0  (default; controlled by -AutomaticUpdates)
```

### Insider prompts (User — policy path, written to User Registry.pol)

```text
HKCU:\Software\Policies\Microsoft\Office\16.0\Common
  InsiderSlabBehavior: 2  (always)
```

### Outlook email cache (User — policy path, written to User Registry.pol)

```text
HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode
  Enable:                1  (configured mail or active calendar window)
  SyncWindowSetting:     [Value based on -EmailCacheTime]
  SyncWindowSettingDays: [3, 7, or 14 for sub-month windows; otherwise 0]
```

### Outlook managed add-ins (User — policy path, written to User Registry.pol)

```text
HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency\AddinList
  <addin ProgID>: REG_SZ "0", "1", or "2"
  (no policyon; approved editor-behavior exception)

HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency
  restricttolist: REG_DWORD 1 or 0 (only when explicitly Enabled or Disabled)
```

### Outlook calendar sync (NOT policy path — written to Default User hive)

```text
HKCU:\Software\Microsoft\Office\16.0\Outlook\Cached Mode
  CalendarSyncWindowSetting:       [Value based on -CalendarWindowScope]
  CalendarSyncWindowSettingMonths: [Value based on -CalendarWindowMonths]
```

> **Note:** CalendarSyncWindowSetting and CalendarSyncWindowSettingMonths are read by
> Outlook from the non-policy registry path (`Microsoft\Office`, not `Policies\Microsoft\Office`).
> The script writes them to the Default User hive (`C:\Users\Default\NTUSER.dat`) during
> image build so every new user profile inherits the values at first logon.

The AVD image article's sample places the calendar values under `Policies`. This artifact
deliberately uses the non-policy path documented in the product-specific
[Outlook performance reference](https://learn.microsoft.com/en-us/troubleshoot/outlook/performance/performance-issues-if-too-many-items-or-folders).
These are preferences, not ADMX-backed policies; `gpresult` does not report them.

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
from a day-based window to months or **All** resets the day override to zero. **Unchanged**
leaves both existing values untouched. **NotConfigured** removes both from User Registry.pol
through deletion directives. There is no direct-registry policy fallback.

The pairs match `outlk16.admx` policy `L_CachedExchangeModeSyncSlider` and the matching
English ADML, corroborated by [Microsoft KB3115009](https://support.microsoft.com/help/3115009).
This is the classic Outlook 16.0 Cached Exchange Mode policy, not a new Outlook setting.
Validate the effective window after restarting classic Outlook; changing to **All** can
substantially increase OST and FSLogix profile-container size.

## Performance Recommendations

Use the AVD image defaults as a starting point, then pilot offline-history requirements,
calendar behavior and storage growth. Smaller windows reduce available offline history;
they do not guarantee smaller existing containers or faster sign-in. Calendar-window
changes do not remove existing downloaded calendar content. Follow Microsoft's supported
clear-offline-items and resynchronization procedure when required; do not delete user profiles
as a routine troubleshooting step.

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

- **OS:** A currently supported Windows release for the selected AVD/Microsoft 365 deployment
- **Permissions:** Administrator / SYSTEM
- **PowerShell:** 5.1 or higher
- **Microsoft 365:** A supported Microsoft 365 Apps release installed before this artifact;
  calendar preferences were introduced in Click-to-Run 1810 (historical minimum, not a support claim)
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

- **Solution:** Verify effective User policy, both mail-window values, management precedence
  and classic Outlook version; restart Outlook before assessing behavior

**Issue:** Calendar sync settings not applied

- **Solution:** Check the non-policy values in the affected user's registry. Test a new profile
  separately from an existing FSLogix profile; `gpresult` does not show calendar preferences

**Issue:** Office still updates automatically

- **Solution:** Verify Computer Configuration policy; check Task Scheduler for Office Update tasks

**Issue:** ADMX files not found

- **Solution:** Stage the complete bundled `AdminTemplates` beside the script; already-installed
  templates do not substitute for the artifact payload

### Verification

Check if policies were applied:

```powershell
# Check Office Update setting (Computer)
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate" -Name EnableAutomaticUpdates

# Check Outlook cache settings (User - run as user)
Get-ItemProperty "HKCU:\SOFTWARE\Policies\Microsoft\Office\16.0\Outlook\Cached Mode"

# Check calendar preferences (User - run as user; new profiles inherit from Default User)
Get-ItemProperty 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Cached Mode'

# Generate Group Policy report
gpresult /h C:\Temp\gpresult.html
```

## Best Practices

1. **Test First:** Test settings with pilot users before broad deployment
2. **Profile Size:** Monitor FSLogix profile sizes after changing cache settings
3. **Update Control:** Keep `AutomaticUpdates Disabled` only with a maintained image/patch lifecycle
4. **Documentation:** Document cache settings for troubleshooting
5. **Regular Review:** Review settings quarterly based on user feedback

## References

Policy evidence is the bundled `office16.admx` / `outlk16.admx` and matching English ADML:
`L_EnableAutomaticUpdates`, `L_HideUpdateNotifications`, `L_HideEnableDisableUpdates`,
`L_OfficeInsiderUserExperience`, `L_ConfigureCachedExchangeMode` and
`L_CachedExchangeModeSyncSlider`, `L_ListOfManagedAddins`, and `L_BlockAllUnmanagedAddins`.
Managed add-in entries are strings; the other ADMX-backed values managed here are DWORDs. Historical template
support labels are not a current Office/Windows support guarantee. Domain/MDM policy can
override local settings. Validate policy after startup/sign-in and an Office restart, including
new and existing FSLogix profiles. Hidden update notifications do not hide deadline warnings
or provide patching. Offline checks do not prove effective policy or application behavior.

- [Install Office on an AVD custom VHD image](https://learn.microsoft.com/en-us/azure/virtual-desktop/install-office-on-wvd-master-image)
- [Microsoft Outlook Performance Best Practices](https://support.microsoft.com/en-us/help/2768656)
- [Office Administrative Template Files](https://www.microsoft.com/en-us/download/details.aspx?id=49030)
- [Configure Outlook Cached Exchange Mode](https://learn.microsoft.com/en-us/outlook/troubleshoot/performance/performance-issues-if-too-many-items-or-folders)

## Support

For issues or questions related to this script, refer to the main repository documentation or contact your IT support team.

## Updating Administrative Templates

The ADMX and English ADML files are already included in [AdminTemplates](AdminTemplates/).
To refresh them, run the [Prepare bundled artifact refresh PR workflow](../../../.github/workflows/refresh-bundled-artifacts.yml),
or run this command from the repository root on a connected Windows system after establishing
redistribution/repackaging rights:

```powershell
& ./tools/Update-RepositoryArtifactSnapshots.ps1 -PackageNames Office `
  -ApprovalReference 'Your actual redistribution/repackaging approval record'
```

Review the changes, then copy the updated `AdminTemplates` folder and
[AdminTemplates.NOTICE.txt](AdminTemplates.NOTICE.txt) into
`customer/artifacts/Configure-Office365Policy/` and rerun `Update-ImageArtifacts.ps1`.
For disconnected environments, transfer the complete updated artifact through the approved process.
See [scheduled artifact refresh](../../../docs/solutions/image-management/reference-artifact-authoring.md#scheduled-artifact-refresh) for workflow setup.
