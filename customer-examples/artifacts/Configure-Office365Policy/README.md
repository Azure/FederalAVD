[FederalAVD](../../../README.md) › [Artifacts](../README.md) › Office policy
[How artifacts work](../../../docs/solutions/image-management/artifacts.md)

# Office policy

Stage Microsoft 365 local policy and classic Outlook calendar preferences on the VM.
Use image-build `customizations` or `vdiCustomizations` after Office installation, or `sessionHostCustomizations`
for host-specific settings; either image-build phase is valid. This is not a VM Application. Copy this folder into
`customer/artifacts/Configure-Office365Policy` before customization. Complete bundled
`AdminTemplates` are required; configuration needs no internet or LGPO.exe.

The defaults adopt Microsoft's [WVD custom-image sample](https://learn.microsoft.com/azure/virtual-desktop/install-office-on-wvd-master-image):
disabled automatic updates, enabled Cached Exchange Mode, one-month mail and primary-calendar
windows, suppressed Insider prompts, and hidden update notifications/Enable-Disable Updates UI.
The sample disables updates in installation XML; this artifact uses the corresponding policy.
Keep images patched through replacement or approved maintenance. Add-in management and Skype
password storage are optional admin choices, **not** that image baseline.

## Parameters

| Parameter | Default | Accepted values | Example value | Notes |
| --- | --- | --- | --- | --- |
| `AutomaticUpdates` | `Disabled` | `Enabled`, `Disabled`, `Unchanged`, `NotConfigured` | `Disabled` | Click-to-Run only; removal does not explicitly enable updates. Fixed update-UI policies still apply. |
| `EmailCacheTime` | `1 month` | `Unchanged`, `NotConfigured`, `3 days`, `1 week`, `2 weeks`, `1 month`, `3 months`, `6 months`, `12 months`, `24 months`, `36 months`, `60 months`, `All` | `'1 month'` | Every configured window writes both month/day values, including zeros. |
| `CalendarWindowScope` | `PrimaryCalendar` | `Disabled`, `PrimaryCalendar`, `AllCalendars`, `Unchanged`, `NotConfigured` | `AllCalendars` | Disabled stops date-window filtering, not calendar synchronization. Default User only. |
| `CalendarWindowMonths` | `1` | `1`, `3`, `6`, `12` | `3` | Explicit months require PrimaryCalendar or AllCalendars; other scopes reject them before writes. |
| `OutlookManagedAddins` | Empty | Array of single-ProgID objects with integer/string `0`, `1`, `2` | `@(@{'TeamsAddin.FastConnect'=1})` | Nonempty Enabled list replaces the complete local list. Empty/omitted preserves it. |
| `OutlookManagedAddinsState` | `Enabled` | `Enabled`, `Disabled`, `Unchanged`, `NotConfigured` | `NotConfigured` | Disabled keeps an instruction to clear the existing list; NotConfigured removes this key's policy records. Entries require Enabled. |
| `OutlookBlockUnmanagedAddins` | `Unchanged` | `Enabled`, `Disabled`, `Unchanged`, `NotConfigured` | `Enabled` | Independent; default performs no write/removal. Enabled with no permitted entries blocks every COM add-in. |
| `SkypePasswordStorage` | `Unchanged` | `Enabled`, `Disabled`, `Unchanged`, `NotConfigured` | `Disabled` | Skype for Business only, not Teams/Windows credential storage. Server provisioning can override it. |

`Unchanged` means no write. `NotConfigured` removes the local setting, not other management or application/profile state.
For managed add-ins, Disabled keeps an instruction that clears the existing list when policy is processed. NotConfigured removes the list's local policy records, including that clearing instruction.
Mail or active calendar windows enable Cached Mode. Removing mail settings also removes managed
Cached Mode Enable unless an active calendar window still requires it; it does not force Online
mode or erase an OST. Disabled calendar scope leaves an existing months value dormant.

Configured mail-window encodings (both DWORDs are always written):

| EmailCacheTime | SyncWindowSetting | SyncWindowSettingDays |
| --- | --- | --- |
| `3 days` | 0 | 3 |
| `1 week` | 0 | 7 |
| `2 weeks` | 0 | 14 |
| `1 month` | 1 | 0 |
| `3 months` | 3 | 0 |
| `6 months` | 6 | 0 |
| `12 months` | 12 | 0 |
| `24 months` | 24 | 0 |
| `36 months` | 36 | 0 |
| `60 months` | 60 | 0 |
| `All` | 0 | 0 |

Start pooled desktops at the image sample's **1 month**; for personal desktops, pilot **12 months**
only if users need more offline mail. This is deployment guidance, not a separate Microsoft
personal-desktop recommendation. Shorter windows reduce offline history/OST growth but do not
guarantee smaller existing FSLogix containers or faster sign-in; All can greatly increase storage.
Every supported mail-window choice is listed above. Calendar defaults intentionally differ from
Outlook's absent-preference defaults (inactive windowing and six months); existing downloaded
calendar content is not cleaned up. Existing profiles/FSLogix are not reseeded by Default User.

## Examples

### Test the image baseline and a combined configuration

Use when Office is already installed on a disposable test VM; run from the artifact folder:

```powershell
.\Configure-Office365.ps1 -WhatIf
.\Configure-Office365.ps1
.\Configure-Office365.ps1 -AutomaticUpdates Disabled -EmailCacheTime '3 months' -CalendarWindowScope AllCalendars -CalendarWindowMonths 3 -SkypePasswordStorage Disabled
```

WhatIf/declined confirmation returns before logging, copying templates, writing policy or mounting
hives. Configuration defaults still apply unless their explicit Unchanged options are selected.

### Mail and calendar choices

Use when adjusting offline availability without changing server retention:

```powershell
.\Configure-Office365.ps1 -EmailCacheTime '3 days'
.\Configure-Office365.ps1 -EmailCacheTime '1 week'
.\Configure-Office365.ps1 -EmailCacheTime '2 weeks'
.\Configure-Office365.ps1 -EmailCacheTime '1 month'
.\Configure-Office365.ps1 -EmailCacheTime '3 months'
.\Configure-Office365.ps1 -EmailCacheTime '6 months'
.\Configure-Office365.ps1 -EmailCacheTime '12 months'
.\Configure-Office365.ps1 -EmailCacheTime '24 months'
.\Configure-Office365.ps1 -EmailCacheTime '36 months'
.\Configure-Office365.ps1 -EmailCacheTime '60 months'
.\Configure-Office365.ps1 -EmailCacheTime All
.\Configure-Office365.ps1 -EmailCacheTime Unchanged
.\Configure-Office365.ps1 -EmailCacheTime NotConfigured -CalendarWindowScope Unchanged
.\Configure-Office365.ps1 -CalendarWindowScope PrimaryCalendar -CalendarWindowMonths 1
.\Configure-Office365.ps1 -CalendarWindowScope PrimaryCalendar -CalendarWindowMonths 6
.\Configure-Office365.ps1 -CalendarWindowScope AllCalendars -CalendarWindowMonths 12
.\Configure-Office365.ps1 -CalendarWindowScope Disabled
.\Configure-Office365.ps1 -CalendarWindowScope Unchanged
.\Configure-Office365.ps1 -CalendarWindowScope NotConfigured
```

### Update and Skype policy states

Use when choosing an approved image-maintenance policy or Skype password-storage requirement:

```powershell
.\Configure-Office365.ps1 -AutomaticUpdates Enabled
.\Configure-Office365.ps1 -AutomaticUpdates Unchanged
.\Configure-Office365.ps1 -AutomaticUpdates NotConfigured
.\Configure-Office365.ps1 -SkypePasswordStorage Enabled
.\Configure-Office365.ps1 -SkypePasswordStorage Unchanged
.\Configure-Office365.ps1 -SkypePasswordStorage NotConfigured
```

### Image-build JSON

Use after Office installation; this example selects the later phase. Use `customizations` instead to apply policy before Windows Update:

```json
{
  "vdiCustomizations": {
    "value": [
      {
        "name": "OfficePolicy",
        "blobNameOrUri": "Configure-Office365Policy.zip",
        "arguments": "-EmailCacheTime '1 month' -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1})"
      }
    ]
  }
}
```

Both phases run after built-in Microsoft apps; `customizations` runs before Windows Update, while `vdiCustomizations` runs after it. Both run **before optimization**. NonPersistent full
optimization later writes the same three Office update values, forcing automatic updates off
and hiding update UI; it can override `AutomaticUpdates Enabled` or removal. It does not write
this artifact's mail/calendar/AddinList settings. Full optimization can also overwrite Office
templates. Choose the profile deliberately; no promise is made that VDI customizations run last.

### Session-host JSON and Portal

Use for an already provisioned image with Office installed:

```json
{
  "sessionHostCustomizations": {
    "value": [
      {
        "name": "OfficePolicy",
        "blobNameOrUri": "Configure-Office365Policy.zip",
        "arguments": "-EmailCacheTime '1 month' -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1})"
      }
    ]
  }
}
```

Image Build: enable **Add Custom Software** for `customizations`, or **Add VDI Custom Software** for the later-phase example, then **Custom Scripts and Software** →
**Name** `OfficePolicy`, **Blob Name (or URI)** `Configure-Office365Policy.zip`.
Host Pool / Session Hosts: **Customizations** → **Name** `OfficePolicy`,
**Blob Name or URI** `Configure-Office365Policy.zip`. In either **Arguments**, enter:

```text
-EmailCacheTime '1 month' -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1})
```

These are parameter excerpts, not full deployments. Supply the approved artifact container and
identity. Follow [quoting arguments](../../../docs/contribute/artifact-readme-template.md#quoting-arguments);
Portal accepts literals directly, JSON escapes double quotes/backslashes, and neither accepts secrets.

## Outlook add-ins (admin-managed)

### Which kind of add-in do you have?

| Kind | Admin action |
| --- | --- |
| COM/VSTO in classic Outlook | Install separately, discover the exact ProgID under Verify, then use `OutlookManagedAddins`. |
| Web add-in (Office Add-in) | Deploy centrally rather than bake into the image. Integrated apps is recommended when available; government/sovereign clouds may require the alternative centralized-deployment path. Check cloud, mailbox and add-in/client compatibility in [Microsoft's guidance](https://learn.microsoft.com/microsoft-365/admin/manage/centralized-deployment-of-add-ins). |
| New Outlook for Windows | COM/VSTO is not supported; use compatible web add-ins, also usable by supported classic/web clients. See [new Outlook extensibility](https://learn.microsoft.com/office/dev/add-ins/outlook/one-outlook). |

### One, several, and blocked or user-configurable entries

Confirm `TeamsAddin.FastConnect` under Verify; [Microsoft's Teams troubleshooting guide](https://learn.microsoft.com/troubleshoot/microsoftteams/meetings/resolve-teams-meeting-add-in-issues) covers the matching classic Outlook add-in.
Replace `<Vendor.AddinProgID>` with the ProgID found under Verify.

Use when you want to keep the Teams Meeting add-in always on:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1})
```

Use when you want to keep Teams plus your line-of-business add-in always on:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1}, @{'<Vendor.AddinProgID>'=1}) -EmailCacheTime '1 month'
```

Use when you want to block one named add-in and block everything not on the list:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1}, @{'<Vendor.AddinProgID>'=0}) -OutlookBlockUnmanagedAddins Enabled
```

Use when you want to let users choose for one add-in, and block everything not on the list:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1}, @{'<Vendor.AddinProgID>'=2}) -OutlookBlockUnmanagedAddins Enabled
```

`0` always blocks, `1` always enables, `2` lets the user choose and exempts it from the unmanaged block. A nonempty list replaces **all** locally managed entries: include everything to retain.
It clears the existing list first when policy is processed, then applies the supplied ProgIDs, with **no policyon** under the approved exception.
This clears effective HKCU AddinList values, not just policy-file records; it does not edit domain GPOs.
Domain/MDM precedence and combined list behavior must be verified; do not assume local/domain lists merge or that clearing cannot interact with them.
This setting does not install an add-in or prevent crash/load-failure disabling.

### Reset or preserve management

Use when releasing local management; the independent block policy must be considered separately:

```powershell
.\Configure-Office365.ps1 -OutlookManagedAddinsState Disabled
.\Configure-Office365.ps1 -OutlookManagedAddinsState NotConfigured -OutlookBlockUnmanagedAddins NotConfigured
.\Configure-Office365.ps1 -OutlookManagedAddinsState Unchanged -OutlookBlockUnmanagedAddins Unchanged
.\Configure-Office365.ps1 -OutlookBlockUnmanagedAddins Disabled
```

Omitted/empty lists preserve management. Disabled keeps only the instruction to clear the list; NotConfigured removes the key's records, including that instruction. Neither guarantees add-ins load.
The block default does nothing, including during list reset; enabling it without `1`/`2` entries blocks all COM add-ins.

## Verify

### Discover the exact ProgID

Run as the affected user on a reference session host after sign-in and launching the installed
applications; per-user installers may register at first launch. The **key name** is the ProgID,
not FriendlyName or LoadBehavior. Preserve spelling/capitalization. Inspect unversioned and
versioned registration paths; both were found on a maintainer test machine:

```powershell
$roots = @(
    'HKCU:\SOFTWARE\Microsoft\Office\Outlook\Addins',
    'HKCU:\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins',
    'HKLM:\SOFTWARE\Microsoft\Office\Outlook\Addins',
    'HKLM:\SOFTWARE\Microsoft\Office\16.0\Outlook\Addins',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Office\Outlook\Addins',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Office\16.0\Outlook\Addins'
)
foreach ($root in $roots) {
    if (Test-Path -LiteralPath $root) {
        Get-ChildItem -LiteralPath $root | ForEach-Object {
            $item = Get-ItemProperty -LiteralPath $_.PSPath
            [pscustomobject]@{ ProgID = $_.PSChildName; FriendlyName = $item.FriendlyName; LoadBehavior = $item.LoadBehavior; Source = $root }
        }
    }
}
```

Use 64-bit PowerShell on 64-bit Windows to inspect native and WOW6432Node machine registrations.
HKCU belongs to the account running the command. A missing key is not an installation failure
by itself. HKLM registration is machine-wide availability; the User policy controls the ProgID
for users receiving policy and does not rewrite HKLM installation data. Microsoft lists both
HKLM/HKCU as ProgID sources. Neither machine path existed in either view on the test machine;
machine-registered enforcement is untested here.

### Effective policy and application

After User policy refresh/startup/sign-in, restart classic Outlook and run as the user:

```powershell
Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency\AddinList'
Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency'
Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Cached Mode'
Get-ItemProperty 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Cached Mode'
gpresult /h "$env:TEMP\office-policy.html"
```

Expect supplied ProgIDs as REG_SZ `0`/`1`/`2`, no policyon, and `restricttolist` DWORD `1`/`0`
only when explicitly selected. Verify **File > Options > Add-ins**, then **Manage > COM Add-ins > Go**:
`1` should be active/non-user-changeable, `0` blocked, `2` user-configurable. Test failures/crashes
separately; an emitted registry value does not prove successful loading.
Computer Office updates are under `HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\OfficeUpdate`.
Logs: `C:\Windows\Logs\Configure-Office365Policy-<timestamp>.log`; wrapper:
`C:\Windows\Logs\<customizationName>.log`.

| Setting | Scope/path and encoding |
| --- | --- |
| Insider prompts | User `HKCU:\Software\Policies\Microsoft\Office\16.0\Common`, `InsiderSlabBehavior` DWORD `2`. |
| Update UI and automatic updates | Computer OfficeUpdate path above: fixed `HideUpdateNotifications=1`, `HideEnableDisableUpdates=1`; `EnableAutomaticUpdates` DWORD Disabled `0` / Enabled `1`. |
| Cached Mode | User policy Cached Mode path above: `Enable` DWORD `1` when required; month/day DWORD pairs in the parameter table. |
| Calendar preferences | User non-policy Cached Mode path above, seeded in Default User only: `CalendarSyncWindowSetting` DWORD Disabled `0` / PrimaryCalendar `1` / AllCalendars `2`; `CalendarSyncWindowSettingMonths` DWORD `1`, `3`, `6`, or `12`. |

## Troubleshoot

| Symptom | Cause and action |
| --- | --- |
| Add-in missing or still disabled | Confirm installation/ProgID/architecture, effective policy and load/crash cause; refresh policy and restart classic Outlook. |
| All add-ins blocked after reset | Independent block remains enabled; explicitly disable/remove it or supply permitted `1`/`2` entries. |
| Office updates remain disabled | NonPersistent optimizer runs later; review profile, domain policy and image-maintenance ownership. |
| Calendar change absent | Existing profile was not reseeded; inspect user non-policy values and test a new profile. |
| Missing templates or invalid input | Stage complete ADMX/English ADML; correct array/choice/companion constraints. No fallback or runtime extraction is performed. |

## Air-gapped and offline

Transfer this complete folder, including AdminTemplates and provenance notice, through the
approved process. Stage under `customer/artifacts/Configure-Office365Policy`; use
`Update-ImageArtifacts.ps1 -SkipDownloadingNewSources`. Existing installed templates do not
replace the required package. No public runtime download is performed. Refresh templates using
the [shared reviewed process](../../../docs/solutions/image-management/reference-artifact-authoring.md#refresh-administrative-templates).

## Maintainer notes: policy sources and tested behavior

Bundled/local outlk16 ADMX and English ADML declare User `L_ListOfManagedAddins`: explicit-value list (no `additive` attribute), enabled `policyon` DWORD `1`, deletion on Disabled. Policy declarations/explanations match despite different file hashes; the list uses the AddinList path above.
`L_BlockAllUnmanagedAddins` uses Resiliency `restricttolist` DWORD enabled `1`, disabled `0`; category: Microsoft Outlook 2016 > Miscellaneous. Historical `SUPPORTED_Windows7` labels do not certify current editions/builds. ADMX alone does not prove domain/local precedence.
Microsoft's [list schema](https://learn.microsoft.com/previous-versions/windows/desktop/policy/element-list) defaults absent `additive` to false but leaves its behavior unspecified; it does not establish the complete domain/local interaction for this policy.

On 2027-01-02 maintainers approved following the observed editor behavior despite the `policyon=1` declaration. A maintainer test machine ran Windows Enterprise build **26300.10191**, display **26H2**, Microsoft 365 Apps x64 **16.0.20827.20002**. Registry ProductName reported Windows 10 Enterprise; no marketing-version inference is made.

| Editor state | Read-only Registry.pol/effective-user evidence and maintainer observation |
| --- | --- |
| Enabled | REG_SZ `**delvals.` (delete-all, space + NUL), Teams `1`, VBA `0`, no policyon. Effective values matched; maintainers reported Outlook reflected the configured test. |
| Disabled | Only delete-all (192 bytes); effective AddinList absent. Maintainers reported all add-ins enabled after relaunch. |
| Not Configured after re-enabling | Header-only file (8 bytes, zero records); effective AddinList absent. Maintainers reported all add-ins available after relaunch. |

The Not Configured cleanup mechanism was not traced; removing arbitrary files/values is not equivalent. These are distinct persisted states, not proof of all-client behavior. Capture commands did not modify local policy.
Script-generated transitions, value `2`, blocking, domain/MDM combinations and existing FSLogix profiles are **untested in a live deployment**.
Pilot Enabled → Disabled → Enabled → NotConfigured and block enabled/disabled/removed, including empty lists, on the target build. Check unrelated policy is retained and both blocked and preserved behavior work.

Calendar preferences use the non-policy path above, per the product reference; the WVD sample uses Policies. ADMX-backed User settings use Registry.pol instead of only Default User; calendar writes seed new profiles only.
Mail month/day pairs match outlk16 `L_CachedExchangeModeSyncSlider`; update policy follows office16; Skype follows lync16 `L_PolicySavePassword` under `HKLM:\SOFTWARE\Policies\Microsoft\Office\16.0\Lync` (`savepassword` DWORD `1`/`0`).

## Reference

- [WVD Office image recommendations](https://learn.microsoft.com/azure/virtual-desktop/install-office-on-wvd-master-image)
- [Managed add-in behavior and limitations](https://learn.microsoft.com/office/vba/outlook/concepts/getting-started/support-for-keeping-add-ins-enabled)
- [Managed list and unmanaged blocking](https://learn.microsoft.com/office/troubleshoot/office-suite-issues/office-add-in-not-loaded)
- [Calendar performance and preferences](https://learn.microsoft.com/troubleshoot/outlook/performance/performance-issues-if-too-many-items-or-folders)
- [Skype provisioning precedence](https://learn.microsoft.com/skypeforbusiness/deploy/deploy-clients/configure-client-bootstrapping-policies)

**Next:** [Package and deploy the artifact](../../../docs/solutions/image-management/artifacts.md).
