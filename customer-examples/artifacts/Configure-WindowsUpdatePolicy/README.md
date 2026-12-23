# Configure-WindowsUpdatePolicy.ps1

## Policy Reference and Operational Limits

Evidence: inbox `WindowsUpdate.admx` and matching `en-US/WindowsUpdate.adml`, including
`AutoUpdateCfg`, quality deferral, `ComplianceDeadlineForFU`, `ComplianceDeadline` and
`UpdateNotificationLevel` explanations/presentations, corroborated by the Microsoft references
below. Computer DWORDs use `HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate`
and its `AU` subkey. No runtime templates or binaries are downloaded.

The enabled-update branch fixes feature deadlines at 7 days/grace 2 days and quality deadlines
at 3 days/grace 2 days, with `SetComplianceDeadlineForFU/QU=1`. It removes
`ConfigureDeadlineNoAutoReboot` and `ConfigureDeadlineNoAutoRebootForQualityUpdates`.
These are not parameters or a guarantee against automatic restarts. Deadline enforcement
can override scheduling and active hours after expiration. Split deadline behavior requires
a supporting release; Microsoft documents Windows 11 22H2+ behavior separately. ADMX support
labels do not prove identical semantics on older builds.

Fixed notifications: `SetUpdateNotificationLevel=1`, `UpdateNotificationLevel=1` (suppress
notifications except restart warnings), `NoUpdateNotificationsDuringActiveHours=1` and
`AU\AllowMUUpdateService=1`; `IncludeRecommendedUpdates` is removed. Values not explicitly
managed are preserved. Domain/MDM or update-source policies can override/conflict with local policy.

Requires elevation/SYSTEM. Stages policy/gpt.ini without `gpupdate`; validate resultant policy
and actual installation/restart behavior on the intended supported build after startup/refresh.
Restarts can interrupt sessions. `WhatIf` does not guard all direct file writes. Passing offline
checks does not prove deployment success or live behavior.

## Overview

This PowerShell script configures Windows Update policies for Azure Virtual Desktop environments using a built-in Registry.pol (PReg format) direct writer — no LGPO.exe required. It manages update behavior, defer periods, and installation schedules to optimize patching in AVD host pools.

## Purpose

- Configure Windows Update policies via Local Group Policy
- Control automatic update installation
- Defer quality updates for testing
- Schedule update installation times
- Optimize update management for AVD environments

## Parameters

### `DisableUpdates`

- **Type:** Switch
- **Description:** Writes `NoAutoUpdate=1` for the Windows Update automatic-update policy. It does not stop, disable or remove the Windows Update service and does not block manual scans or centrally managed deployment tools. Earlier values staged by this artifact are preserved in this branch.
- **Recommendation:** Use for image-based AVD deployments where OS servicing is intentionally performed through rebuilt images. Also validate that domain/MDM update policy does not conflict with the local value.

### `DeferQualityUpdatesPeriodInDays`

- **Type:** String
- **Default:** `"0"`
- **Range:** `"0"` to `"30"` days
- **Description:** Number of days to defer quality updates (security and bug fixes) after release
- **Recommendation:** `"7"` to `"14"` days for testing before deployment

### `ScheduledInstallDay`

- **Type:** String
- **Default:** `"EveryDay"`
- **Options:** 
  - `"EveryDay"`
  - `"Sunday"`, `"Monday"`, `"Tuesday"`, `"Wednesday"`, `"Thursday"`, `"Friday"`, `"Saturday"`
- **Description:** Day of the week to install updates
- **Recommendation:** Choose a day with lower user activity

### `ScheduledInstallTime`

- **Type:** String
- **Default:** `"Automatic"`
- **Options:** `"Automatic"`, `"0"` through `"23"` (hours in 24-hour format)
- **Description:** Hour of the day to install updates
- **Recommendation:** Schedule during maintenance windows or off-peak hours

With updates enabled, Automatic writes `AU\AutomaticMaintenanceEnabled=1`.
Selecting an explicit hour removes that value before writing the schedule, so rerunning
the artifact does not retain its earlier maintenance selection. Removal is not an explicit
disabled encoding; deadlines, other policy and Windows defaults can still affect timing.

## Usage Examples

### Basic Usage (Default Settings)

```powershell
.\customer\artifacts\Configure-WindowsUpdatePolicy\Configure-WindowsUpdatePolicy.ps1
```

### Disable Automatic Updates Through Policy

```powershell
.\customer\artifacts\Configure-WindowsUpdatePolicy\Configure-WindowsUpdatePolicy.ps1 -DisableUpdates
```

### Defer Updates 7 Days, Install on Sunday at 3 AM

```powershell
.\customer\artifacts\Configure-WindowsUpdatePolicy\Configure-WindowsUpdatePolicy.ps1 `
    -DeferQualityUpdatesPeriodInDays "7" `
    -ScheduledInstallDay "Sunday" `
    -ScheduledInstallTime "3"
```

### Maintenance Window Configuration

```powershell
.\customer\artifacts\Configure-WindowsUpdatePolicy\Configure-WindowsUpdatePolicy.ps1 `
    -DeferQualityUpdatesPeriodInDays "14" `
    -ScheduledInstallDay "Saturday" `
    -ScheduledInstallTime "2"
```

### Image-Based Deployment

```powershell
.\customer\artifacts\Configure-WindowsUpdatePolicy\Configure-WindowsUpdatePolicy.ps1 -DisableUpdates
```

## What the Script Does

### 1. Windows Update Configuration

#### Disable Automatic Updates (if DisableUpdates = "True")

- Writes the ADMX `Configure Automatic Updates` disabled-state value `NoAutoUpdate=1`
- Leaves the Windows Update service and its manual/central-management capabilities available
- Does not prove that domain GPO, Intune, WSUS or another servicing system cannot start updates

#### Update Deferral

- Defers quality updates by specified number of days
- Allows time for testing before deployment
- Does not affect feature updates

#### Installation Schedule

- Configures automatic installation day
- Sets installation time
- Schedules system restarts if required

### 2. Policy Application

- Writes settings directly to `Registry.pol` in MS-GPREG (PReg) binary format — no LGPO.exe or internet access required
- Updates `gpt.ini` so the Group Policy client on deployed session hosts knows to process the Registry CSE
- `gpupdate` is intentionally not called during image build; the GP client processes `Registry.pol` automatically at startup/logon on deployed machines

### Deadline and Notification Policies

The script enables the separate feature and quality deadline policies used by Windows 11
22H2 and later: `SetComplianceDeadlineForFU=1` and `SetComplianceDeadlineForQU=1`.
The legacy combined `SetComplianceDeadline` policy is not configured. Durations remain
seven days for feature updates, three days for quality updates, and a two-day grace period.

`NoUpdateNotificationsDuringActiveHours=1` is the exact `WindowsUpdate.admx` value for
the **Apply only during active hours** option in **Display options for update notifications**.
The previous singular `NoUpdateNotificationDuringActiveHours` was not that policy value.
All these settings are Computer-scope DWORD values under
`SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate`.

Mappings were checked against `WindowsUpdate.admx` and its matching English ADML.
See [Microsoft's compliance deadline guidance](https://learn.microsoft.com/en-us/windows/deployment/update/wufb-compliancedeadlines)
for the Windows-version differences: deadlines can force restarts regardless of active
hours and can override the configured installation schedule. Test effective policy and
restart/notification behavior on the target Windows build; domain or MDM policy can override
local configuration.

## Policy Settings Applied

```text
Computer Configuration
└── Administrative Templates
    └── Windows Components
        └── Windows Update
            └── Manage end user experience
                ├── Configure Automatic Updates: [Configured]
                │   ├── Scheduled install day: [Configured]
                │   └── Scheduled install time: [Configured]
                ├── Specify deadline before auto-restart for update installation
                └── Defer Quality Updates: [Configured]
                    └── Defer period: [0-30 days]
```

## Registry Locations

```text
HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU
  NoAutoUpdate: 1 (Updates disabled) or 0 (Updates enabled)
  AUOptions: 4 (Auto download and schedule install)
  ScheduledInstallDay: [0-7] (0=Every day, 1=Sunday, 2=Monday, etc.)
  ScheduledInstallTime: [0-23] (Hour in 24-hour format)

HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate
  DeferQualityUpdates: 1 (Enabled)
  DeferQualityUpdatesPeriodInDays: [0-30]
```

## Update Types

### Quality Updates

- **Description:** Security updates, bug fixes, monthly cumulative updates
- **Frequency:** Monthly (Patch Tuesday)
- **Deferrable:** Yes (up to 30 days)
- **Impact:** Security and stability improvements

### Feature Updates

- **Description:** Major Windows version updates (e.g., Windows 11 22H2 → 23H2)
- **Frequency:** Annually
- **Deferrable:** Yes (up to 365 days, configured separately)
- **Impact:** New features and significant changes

## Recommendations by Deployment Type

### Image-Based (Non-Persistent) Desktops

**Settings:**

```powershell
-DisableUpdates
```

**Reason:** Updates applied to master image, not individual session hosts

### Persistent Desktops (Personal)

**Settings:**

```powershell
-DisableUpdates "False"
-DeferQualityUpdatesPeriodInDays "7"
-ScheduledInstallDay "Sunday"
-ScheduledInstallTime "3"
```

**Reason:** Regular updates needed; schedule during off-hours

### Production Environment

**Settings:**

```powershell
-DisableUpdates "False"
-DeferQualityUpdatesPeriodInDays "14"
-ScheduledInstallDay "Saturday"
-ScheduledInstallTime "2"
```

**Reason:** 2-week testing period; weekend installation minimizes disruption

### Development/Test Environment

**Settings:**

```powershell
-DisableUpdates "False"
-DeferQualityUpdatesPeriodInDays "0"
-ScheduledInstallDay "EveryDay"
-ScheduledInstallTime "3"
```

**Reason:** Test updates immediately; early warning for issues

## Best Practices

1. **Image Management:** Disable updates in non-persistent desktops; update master image instead
2. **Testing Window:** Defer updates 7-14 days for production environments
3. **Maintenance Windows:** Schedule installations during off-peak hours
4. **User Communication:** Inform users of scheduled maintenance windows
5. **Monitoring:** Track update compliance in Azure Update Management or Microsoft Endpoint Manager
6. **Restart Management:** Configure restart policies to minimize user disruption

## Impact on AVD Session Hosts

### With Updates Disabled

**Pros:**

- Consistent user experience across all hosts
- No unexpected restarts
- Controlled update deployment via image updates
- Simplified host management

**Cons:**

- Security updates delayed until next image refresh
- Manual image update process required
- Potential security exposure between image updates

### With Updates Enabled

**Pros:**

- Hosts receive security updates promptly
- Less dependency on image refresh cycle
- Better security posture

**Cons:**

- Potential host drift (different patch levels)
- Scheduled restarts may impact users
- Bandwidth consumption for updates

## Logging

Logs are created in:

```text
C:\Windows\Logs\Configuration\Configure-WindowsUpdatePolicy-<timestamp>.log
```

Log entries include:

- Policy application details
- Registry value creation
- Windows Update service status changes

## Functions

| Function | Description |
| --- | --- |
| `New-Log` | Initializes logging infrastructure |
| `Set-PolicyRegistryValue` | Queues a registry value for writing to Registry.pol |
| `Remove-PolicyRegistryValue` | Queues a registry value deletion in Registry.pol |
| `Invoke-PolicyUpdate` | Flushes the queue to Registry.pol and updates gpt.ini |
| `Set-RegistryValue` | Creates or updates registry values outside Group Policy |
| `Write-Log` | Writes formatted log entries |

## Requirements

- **OS:** A supported Windows 11 release, version 22H2 or later
- **Permissions:** Administrator / SYSTEM
- **PowerShell:** 5.1 or higher
- **Network Access:** Not required — policies are written directly to Registry.pol

## Troubleshooting

### Common Issues

**Issue:** Updates still installing despite DisableUpdates = "True"

- **Solution:** Verify Windows Update service is stopped; check registry values

**Issue:** Updates not deferring

- **Solution:** Check DeferQualityUpdates registry value; ensure Group Policy applied

**Issue:** Scheduled installation time not working

- **Solution:** Verify ScheduledInstallTime registry value; check Task Scheduler

**Issue:** Hosts restarting unexpectedly

- **Solution:** Review Windows Update logs; adjust restart policies

### Verification

Check if policies were applied:

```powershell
# Check Windows Update registry values
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"

# Check Windows Update service status
Get-Service wuauserv

# View pending updates
Get-WindowsUpdate -List

# Generate Group Policy report
gpresult /h C:\Temp\gpresult.html

# Check Windows Update logs
Get-WindowsUpdateLog
```

## References

- [Windows Update for Business](https://learn.microsoft.com/en-us/windows/deployment/update/waas-manage-updates-wufb)
- [Configure Windows Update Policies](https://learn.microsoft.com/en-us/windows/deployment/update/waas-wu-settings)
- [AVD Update Management](https://learn.microsoft.com/en-us/azure/virtual-desktop/configure-automatic-updates)

## Support

For issues or questions related to this script, refer to the main repository documentation or contact your IT support team.
