# Configure-OneDrivePolicy.ps1

## Policy Reference and Operational Limits

Evidence: the installed per-machine OneDrive build's `OneDrive.admx` and matching English
`OneDrive.adml`, including `KFMOptInNoWizard` and policy presentations; inbox
`TerminalServer.admx`/English ADML supplies the RemoteApp shell policy. See the
[OneDrive policy reference](https://learn.microsoft.com/en-us/sharepoint/use-group-policy).
Templates follow the installed build, not a fixed download version. Historical Windows
support labels are not a current support guarantee.

Computer values use `HKLM\SOFTWARE\Policies\Microsoft\OneDrive`. Fixed DWORDs are
`SilentAccountConfig=1`, `FilesOnDemandEnabled=1`, `KFMBlockOptOut=1` and
`KFMSilentOptInWithNotification=0`, with the tenant string values documented below.
These configure silent sign-in, Files On-Demand and KFM with opt-out blocked; the wizard
policy prompts if silent move fails. User policy always writes `DisablePersonalSync=1`
under the corresponding HKCU root. Personal sync stops, but downloaded files remain.
`ResetPolicy` can remove selected settings after applying defaults. Tenant restrictions can interrupt sync.

Run elevated/SYSTEM during image build after per-machine OneDrive installation. A matching
installed ADMX/English ADML pair is required; there is no download or registry-policy fallback.
No `gpupdate` is run. Validate Computer/User policy after startup/sign-in, restart OneDrive
as required, and test actual silent sign-in/KFM. Account state, folder redirection and domain/MDM
policy affect results. `WhatIf` does not guard all file writes; offline tests do not prove sync.

Use a supported current FSLogix release for OneDrive in non-persistent VDI. Profile Containers
persist account configuration, placeholders, cache and hydrated content across hosts. Without
profile persistence, setup repeats and unsynchronized local changes can be lost when profiles
are discarded. Successfully synchronized content remains in OneDrive.

## Overview

This PowerShell script configures OneDrive Known Folder Move (KFM) policies for Azure Virtual
Desktop environments using a built-in Registry.pol (PReg format) direct writer - no LGPO.exe
required. It enables silent OneDrive account configuration, Files On-Demand, and automatic
redirection of Desktop, Documents, and Pictures to OneDrive for Business.

> This is a customer example. Copy the folder to `customer/artifacts/` before customizing or
> packaging it. Run it during image build after OneDrive has been installed per-machine.

## Purpose

- Enable OneDrive Known Folder Move (KFM) via Local Group Policy
- Silently configure OneDrive for Microsoft Entra joined session hosts
- Enable Files On-Demand to limit initial hydration of cloud content
- Automatically redirect Desktop, Documents, and Pictures folders to OneDrive
- Prevent users from redirecting protected folders back to the local profile
- Suppress the successful-KFM notification while retaining a wizard fallback for failed moves
- Restrict business-account sync to explicitly allowed Microsoft Entra tenants
- Block personal OneDrive account sync through User policy
- Stage experimental personal OneDrive navigation-pane unpinning
- Optionally clean unused empty or desktop.ini-only personal OneDrive folders 90 seconds after logon
- Optionally enable OneDrive integration for RemoteApp sessions

## Parameters

### `TenantId`

- **Type:** String
- **Required:** Yes
- **Description:** The Microsoft Entra tenant ID for your organization
- **Format:** GUID (e.g., `12345678-1234-1234-1234-123456789012`)
- **Purpose:** Associates OneDrive KFM with your specific Microsoft 365 tenant

### `AdditionalAllowedTenantIds`

- **Type:** String array
- **Required:** No
- **Default:** No additional tenants
- **Description:** Additional Microsoft Entra tenant GUIDs allowed to sync business accounts.
    `TenantId` is always included; IDs are normalized and deduplicated. Additional tenants do
    not change the tenant targeted by KFM.
- **Ownership:** Each run replaces the local `AllowTenantList` with this combined list, removing
    stale local entries. Accounts outside the effective allowlist stop syncing. Review existing
    business accounts before rolling out this restriction.

### `RemoteAppShell`

- **Type:** String: `Enabled`, `Disabled`, `Unchanged`, `NotConfigured`
- **Required:** No
- **Default:** `Unchanged`
- **Mapping:** `UseShellAppRuntimeRemoteApp` DWORD 1 for Enabled, 0 for Disabled;
    Unchanged preserves it and NotConfigured removes it. Current ADML describes enhanced
    behavior when unconfigured, so removal is not a request for legacy shell behavior.
    Use `-RemoteAppShell Enabled` for supported RemoteApp deployments. The machine
    OneDrive Run entry remains a separate prerequisite.

### `EnablePersonalOneDriveFolderCleanup`

- **Type:** Switch
- **Default:** Off; existing tasks are not changed when omitted.
- **Description:** Registers the optional personal-folder cleanup logon task. Resetting
    `DisablePersonalSync` removes the task even when this switch is supplied.

### `ResetPolicy`

Optional array: `WarningMinDiskSpaceLimitInMB`, `MinDiskSpaceLimitInMB`, `AllowTenantList`,
`KnownFolderMove`, `SilentAccountConfig`, `FilesOnDemandEnabled`, `DisablePersonalSync`.
Removes selected local policy after applying the other image defaults. `TenantId` is still
required. Numeric zero remains a real threshold, not a reset. Do not combine explicit
threshold data with its reset, or additional allowed tenants with an allowlist reset.

`KnownFolderMove` removes `KFMSilentOptIn`, `KFMBlockOptOut`,
`KFMSilentOptInWithNotification` and `KFMOptInWithWizard`. It does not move folders back,
delete downloaded files, unlink accounts or undo profile state. Resetting tenant restrictions
can permit other organizations; review the resulting effective policy before deployment.

Resetting `DisablePersonalSync` also removes the `PersonalOneDriveFolderCleanup` task and
the namespace pinning customization. It does not restore deleted folders or a previous
custom pinning value, unlink accounts, or override domain/MDM policy.

### `WarningMinDiskSpaceLimitInMB`

- **Type:** Integer
- **Required:** No
- **Default:** Omitted (preserve existing policy)
- **Range:** `0` through `10240000` MB
- **Description:** Warns users when downloading a OneDrive file would leave less than this amount
    of available space. Omission preserves existing policy; use ResetPolicy for removal.

### `MinDiskSpaceLimitInMB`

- **Type:** Integer
- **Required:** No
- **Default:** Omitted (preserve existing policy)
- **Range:** `0` through `10240000` MB
- **Description:** Blocks OneDrive file downloads when available space is below this amount. It
    must not exceed `WarningMinDiskSpaceLimitInMB` when both parameters are supplied. Omit the
    parameter to preserve existing policy; use ResetPolicy for removal.

## Personal Folder Cleanup

`-EnablePersonalOneDriveFolderCleanup` registers `\PersonalOneDriveFolderCleanup` for interactive
user logons. Omitting the switch leaves any existing task unchanged.
It launches Windows PowerShell with `-WindowStyle Hidden` after a 90-second delay, under the
signing-in user's limited permissions. Parallel instances support concurrent AVD users.
The action is embedded in the task; no separate script file or runtime download is needed.

The main script runs elevated/SYSTEM and only configures the task; it never cleans profile
folders. The cleanup function exists only inside the task payload and writes no logs.
The task checks only `%USERPROFILE%\OneDrive`; leftover personal-account registry data does
not prevent cleanup, and the task does not modify account registry data. Only ordinary directories that
are empty or contain just a regular `desktop.ini` file qualify. Hidden/system/read-only
`desktop.ini` files can be removed; all other contents and reparse points are skipped.
Deletion is non-recursive. It does not unlink accounts or delete other files.
A folder recreated later is not continuously monitored. Validate task execution
and profile behavior on representative session hosts before broad rollout.

Navigation-pane hiding separately stages the non-ADMX shell value
`HKLM\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}\System.IsPinnedToNameSpaceTree`
as DWORD `0` through Machine Registry.pol. This is experimental Explorer customization,
not a OneDrive security policy. Existing per-user registrations, Show all folders, Quick
Access pins, and OneDrive updates can affect the result. It does not remove the physical
folder. See [Microsoft's cloud-storage shell integration reference](https://learn.microsoft.com/en-us/windows/win32/shell/integrate-cloud-storage).

## Usage Examples

### Basic Usage

```powershell
.\Configure-OneDrivePolicy.ps1 -TenantId "12345678-1234-1234-1234-123456789012"
```

### With Variable

```powershell
$tenantId = "12345678-1234-1234-1234-123456789012"
.\Configure-OneDrivePolicy.ps1 -TenantId $tenantId
```

### Optional Personal Folder Cleanup

```powershell
.\Configure-OneDrivePolicy.ps1 -TenantId "12345678-1234-1234-1234-123456789012" -EnablePersonalOneDriveFolderCleanup
```

### Custom Free-Space Thresholds

```powershell
.\Configure-OneDrivePolicy.ps1 `
    -TenantId "12345678-1234-1234-1234-123456789012" `
    -WarningMinDiskSpaceLimitInMB 15360 `
    -MinDiskSpaceLimitInMB 10240
```

### Allow an Additional Business Tenant

```powershell
.\Configure-OneDrivePolicy.ps1 `
    -TenantId "12345678-1234-1234-1234-123456789012" `
    -AdditionalAllowedTenantIds "87654321-4321-4321-4321-210987654321"
```

### Finding Your Tenant ID

```powershell
# Method 1: Microsoft Entra admin center
# Navigate to: Identity > Overview > Tenant ID

# Method 2: PowerShell (Az module)
Connect-AzAccount
(Get-AzContext).Tenant.Id
```

## What the Script Does

### 1. OneDrive ADMX Templates

- Checks both per-machine install locations: `%ProgramFiles%\Microsoft OneDrive` and
  `%ProgramFiles(x86)%\Microsoft OneDrive`. `%ProgramW6432%` also covers native Program Files
  when the script runs in 32-bit PowerShell.
- Finds immediate version folders matching `^\d+\.\d+\.\d+\.\d+$` in both locations,
  validates their names as versions, and sorts numerically newest first. Discovery does not
  depend on `OneDrive.exe` or its product-version metadata.
- Selects the newest folder containing both `<version>\adm\OneDrive.admx` and matching
  English `<version>\adm\OneDrive.adml`. English has no source language subfolder in current
  builds; `en-us` and `en` are checked only as alternate layouts.
- Skips incomplete version folders and tries the next candidate, without mixing files
  from different versions or install locations.
- Creates the destination directories and copies `OneDrive.admx` to
  `%WINDIR%\PolicyDefinitions\` and the matching ADML to its `en-us` subfolder.
- Stops before configuring policies if no installed build contains both files or copying fails.
  Existing destination templates do not bypass this prerequisite.

### 2. OneDrive and KFM Configuration

The script configures these computer policies under `SOFTWARE\Policies\Microsoft\OneDrive`:

| Registry value | Value | Effect |
| --- | --- | --- |
| `SilentAccountConfig` | `1` | Silently configures OneDrive using an available Microsoft Entra credential. |
| `FilesOnDemandEnabled` | `1` | Makes new synchronized content online-only by default and downloads content when opened. |
| `KFMSilentOptIn` | Tenant ID | Silently moves Desktop, Documents, and Pictures into the organization's OneDrive. |
| `KFMSilentOptInWithNotification` | DWORD `0` | Suppresses the notification after a successful silent move; does not suppress errors or fallback prompts. |
| `KFMBlockOptOut` | `1` | Prevents users from redirecting protected folders back to the local profile. |
| `KFMOptInWithWizard` | Tenant ID, REG_SZ | Enables the known-folder-move prompt as a fallback when silent KFM cannot complete. |
| `AllowTenantList` subkey | Tenant GUID names and REG_SZ tenant GUID data | Allows business-account sync for `TenantId` and optional additional tenant IDs. |
| `WarningMinDiskSpaceLimitInMB` | Supplied parameter value | Warns before a download would reduce available space below the configured MB threshold; omitted when the parameter is not supplied. |
| `MinDiskSpaceLimitInMB` | Supplied parameter value | Blocks OneDrive downloads below the configured available-space threshold; omitted when the parameter is not supplied. |

It also configures **User Configuration > Administrative Templates > OneDrive > Prevent users
from syncing personal OneDrive accounts**: `DisablePersonalSync`, DWORD `1`, under
`HKCU\SOFTWARE\Policies\Microsoft\OneDrive`. This is emitted into **User Registry.pol**, not
the image-build account's live HKCU hive. Existing personal accounts stop syncing, but files
already downloaded to the computer are not removed.

All policies use Registry.pol after the installed ADMX/ADML pair is copied successfully.
There is no direct-registry fallback. OneDrive policy scopes and values are unchanged.

When `-RemoteAppShell Enabled` is selected, the script also enables **Enable enhanced shell experience
for RemoteApp** from `TerminalServer.admx`: Computer policy,
`HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services`,
`UseShellAppRuntimeRemoteApp`, DWORD `1` (disabled is `0`). This affects RemoteApp sessions,
not full desktop sessions. The previous `EnableEnhancedShellExperienceForRemoteApp` value
was not the ADMX policy value; this corrects that mapping.

The mapping was verified against Windows 11 `TerminalServer.admx` and its matching English
ADML, together with [Microsoft's OneDrive RemoteApp guidance](https://learn.microsoft.com/en-us/azure/virtual-desktop/onedrive-remoteapp).
That guidance requires Windows 11 Enterprise 24H2, or 22H2/23H2 with KB5040442 or later,
a supported Windows client, and a suitable AVD side-by-side stack. Restart session hosts after
configuration. OneDrive also needs a machine `Run` startup entry pointing to its installed
executable with `/background`; this artifact does not create that separate non-policy entry.

### Policy Sources and Validation

Mappings were checked against the matching `OneDrive.admx` and English `OneDrive.adml` from
OneDrive **26.218.1108.0004**, together with Microsoft's
[OneDrive policy reference](https://learn.microsoft.com/en-us/sharepoint/use-group-policy).
The artifact copies templates from the installed OneDrive build; revalidate policy compatibility
if your approved installer uses different templates.

All six requested settings are Computer policies except `DisablePersonalSync`, which is a User
policy. Files On-Demand requires Windows 10 version 1709 or later; use supported Windows and
OneDrive versions for your AVD architecture. The other settings retain legacy Windows 7
supported-on declarations in this ADMX; that is not a statement of current Windows 7 or OneDrive
runtime support.

Do not combine `AllowTenantList` with `BlockTenantList`. The allowlist takes precedence, and this
artifact does not remove a separately managed blocklist. Domain Group Policy or MDM can override
or alter the effective local policies; keep those management sources aligned.

#### Silent Known Folder Move

- **Policy:** `KFMSilentOptIn`
- **Value:** Your Tenant ID
- **Effect:** Automatically moves known folders to OneDrive without user prompts
- **Folders Affected:** Desktop, Documents, Pictures

The artifact sets the successful-move notification option to **No** (`0`) and enables
**Prompt users to move Windows known folders to OneDrive** for the same tenant. Microsoft
recommends this combination so users can remediate a failed silent move. It is not a guarantee
of a completely prompt-free session.

#### Block Opt-Out

- **Policy:** `KFMBlockOptOut`
- **Value:** `1` (Enabled)
- **Effect:** Prevents users from stopping known folder redirection
- **Purpose:** Ensures data is backed up to OneDrive

### 3. Policy Application

- Writes settings directly to `Registry.pol` in MS-GPREG (PReg) binary format - no LGPO.exe required
- Updates `gpt.ini` so the Group Policy client on deployed session hosts knows to process the Registry CSE
- `gpupdate` is intentionally not called during image build; the GP client processes `Registry.pol` automatically at startup/logon on deployed machines

### 4. Registry Configuration

- Sets registry values for OneDrive KFM
- Applies machine settings through Computer Configuration and personal-sync restrictions through
    User Configuration

## Policy Settings Applied

```text
Computer Configuration
+-- Administrative Templates
    +-- OneDrive
        +-- Silently sign in users to the OneDrive sync app: [Enabled]
        +-- Use OneDrive Files On-Demand: [Enabled]
        +-- Silently move Windows known folders to OneDrive: [Enabled]
        |   +-- Tenant ID: [Your Tenant ID]
        |   +-- Show notification after redirection: [No]
        +-- Prompt users to move Windows known folders to OneDrive: [Enabled, same Tenant ID]
        +-- Prevent users from redirecting their Windows known folders to their PC: [Enabled]
        +-- Allow syncing OneDrive accounts for only specific organizations: [Enabled]
        +-- Warn users who are low on disk space: [Configured only when supplied]
        +-- Block file downloads when users are low on disk space: [Configured only when supplied]

User Configuration
+-- Administrative Templates
    +-- OneDrive
        +-- Prevent users from syncing personal OneDrive accounts: [Enabled]
```

## Registry Locations

```text
HKLM:\SOFTWARE\Policies\Microsoft\OneDrive
    SilentAccountConfig: 1
    FilesOnDemandEnabled: 1
        KFMSilentOptIn: [Your Tenant ID]
        KFMSilentOptInWithNotification: 0 (DWORD)
        KFMOptInWithWizard: [Your Tenant ID] (REG_SZ)
        KFMBlockOptOut: 1
        WarningMinDiskSpaceLimitInMB: [Supplied value, when configured]
        MinDiskSpaceLimitInMB: [Supplied value, when configured]

HKLM:\SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList
    [Allowed tenant GUID]: [Allowed tenant GUID] (REG_SZ, one entry per allowed tenant)

HKCU:\SOFTWARE\Policies\Microsoft\OneDrive
    DisablePersonalSync: 1 (DWORD, User policy)
```

These are configuration outputs, not a live validation of OneDrive behavior. After deploying
the image, allow startup/sign-in policy processing and test with a new or representative user
profile and the approved OneDrive build. Check resulting HKLM/HKCU policy values and `gpresult`,
then verify allowed and disallowed business accounts, blocked personal sync, normal Files
On-Demand behavior, and KFM success versus failure prompts. Policy changes do not reverse a
completed folder move or delete previously downloaded account data.

## Known Folders

The following Windows known folders are automatically redirected to OneDrive:

| Folder | Default Path | OneDrive Path |
| --- | --- | --- |
| **Desktop** | `C:\Users\<username>\Desktop` | `C:\Users\<username>\OneDrive - <Organization>\Desktop` |
| **Documents** | `C:\Users\<username>\Documents` | `C:\Users\<username>\OneDrive - <Organization>\Documents` |
| **Pictures** | `C:\Users\<username>\Pictures` | `C:\Users\<username>\OneDrive - <Organization>\Pictures` |

## How KFM Works

### Initial Sync Process

1. **Account configuration:** On a Microsoft Entra joined host, OneDrive uses the available user
    credential to configure the work account silently.
2. **Folder check:** OneDrive checks whether Desktop, Documents, and Pictures are eligible for KFM.
3. **Silent move:** OneDrive changes the known-folder locations and begins moving eligible content
    into the organization's OneDrive sync root.
4. **Synchronization:** OneDrive uploads local content and maintains synchronization with the
    service. Files On-Demand keeps new synchronized content online-only until it is opened.

### User Experience

- **Transparent:** Users continue accessing folders normally
- **Normally silent:** Eligible users do not need to complete OneDrive account setup or KFM dialogs.
    Configuration errors can still require user or administrator remediation.
- **Automatic:** Happens on next OneDrive client startup
- **Familiar paths:** Users continue to access Desktop, Documents, and Pictures through their normal
    Windows locations after KFM succeeds.

## Benefits for AVD

### Data Protection

- **Cloud copy:** Files that finish synchronizing are stored in OneDrive
- **Host replacement:** Synchronized content remains available if a session host is replaced
- **Version History:** OneDrive maintains file version history

### User Roaming

- **Multi-Device:** Files accessible from any device
- **Session Portability:** Users get same files on any AVD host
- **Personal/Pooled:** Supported when the host and profile architecture meets OneDrive VDI
    requirements

### Profile Optimization

- **Reduced initial hydration:** Files On-Demand downloads file content when it is opened rather
    than downloading the entire OneDrive during account setup.
- **Profile-aware storage:** The default OneDrive sync root is under `%UserProfile%`. OneDrive
    placeholders, metadata, cache, and hydrated file content therefore occupy space in an FSLogix
    Profile Container.
- **Space reclamation:** The FederalAVD full optimization profiles configure Storage Sense to
    return eligible cloud-backed files not opened for 30 days to online-only state. FSLogix VHD disk
    compaction can reclaim resulting free space from a dynamically expanding container at sign-out.
- **Low-space protection:** When configured, OneDrive warns or blocks additional file downloads at
    the supplied thresholds. These policies protect space but do not dehydrate existing content or
    shrink the FSLogix container.
- **Capacity planning:** Files On-Demand reduces local consumption but does not guarantee a small
    profile. Size and monitor containers for actual hydrated content and application data.

## Requirements

### Prerequisites

- **OS:** A OneDrive-supported Windows client or Windows Server operating system
- **OneDrive Client:** Current OneDrive sync client installed per-machine before this artifact runs
- **Permissions:** Administrator / SYSTEM
- **PowerShell:** 5.1 or higher
- **Licensing:** Microsoft 365 subscription with OneDrive for Business
- **Network:** Runtime connectivity to the required OneDrive and Microsoft 365 endpoints
- **Device identity:** Microsoft Entra joined for `SilentAccountConfig`; disable silent account
    configuration when that requirement is not met
- **Profile persistence:** Use the latest FSLogix release for supported OneDrive operation in
    nonpersistent VDI and ensure a user's container is not attached concurrently to multiple sessions

### Tenant Configuration

- **Microsoft Entra ID:** Users must have Microsoft Entra identities and an eligible credential in
    the Windows session
- **OneDrive:** OneDrive for Business enabled for users
- **Licenses:** Users must have OneDrive licenses assigned
- **Existing redirection:** Resolve Windows Folder Redirection and KFM mappings to other Microsoft
    365 tenants before enabling this policy

## Logging

Logs are created in:

```text
C:\Windows\Logs\Configuration\Configure-OneDrive-<timestamp>.log
```

Log entries include:

- ADMX/ADML copy status
- Policy application details
- Registry value creation

## Functions

| Function | Description |
| --- | --- |
| `New-Log` | Initializes logging infrastructure |
| `Set-PolicyRegistryValue` | Queues a registry value for writing to Registry.pol |
| `Remove-PolicyRegistryValue` | Queues a registry value deletion in Registry.pol |
| `Invoke-PolicyUpdate` | Flushes the queue to Registry.pol and updates gpt.ini |
| `Copy-OneDrivePolicyTemplates` | Copies the installed build's matching ADMX and English ADML, or fails configuration |
| `Write-Log` | Writes formatted log entries |

## Offline Image Build and Runtime Connectivity

This script has no external tool dependencies. It writes Registry.pol directly using an
embedded PReg-format writer - LGPO.exe is not required and does not need to be present. The image
build can therefore run without internet access after the per-machine OneDrive installer is staged.

This does not make OneDrive, KFM, or Files On-Demand an air-gapped runtime solution. KFM needs
OneDrive service connectivity to upload content, and opening an online-only file needs connectivity
to download it. Do not apply this configuration in a disconnected environment unless all required
service endpoints are reachable through an approved network path.

To use this script in air-gapped environments:

1. **Ensure OneDrive Client Installed:**
    - Include the approved OneDrive per-machine installer in image-build content.
    - Do not rely on the inbox client being present or current.

2. **Run Script:**

   ```powershell
    .\Configure-OneDrivePolicy.ps1 -TenantId "your-tenant-id"
   ```

## Troubleshooting

### Common Issues

**Issue:** Known folders not moving to OneDrive

- **Solution:** Confirm the host is Microsoft Entra joined, OneDrive is silently signed in, the
    tenant ID is correct, no conflicting Folder Redirection policy is enabled, and the files meet
    OneDrive sync requirements

**Issue:** Users see prompts to move folders

- **Solution:** Verify `KFMSilentOptIn` registry value; restart OneDrive client

**Issue:** Some files not syncing

- **Solution:** Check OneDrive sync health and activity, endpoint connectivity, storage quota, and
    current OneDrive restrictions and limitations

**Issue:** Folders redirected to wrong tenant

- **Solution:** Verify Tenant ID; check user is signed into correct OneDrive account

### Verification

Check if policies were applied:

```powershell
# Check KFM registry values
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\OneDrive"

# Check OneDrive status (run as user)
$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe /status

# Generate Group Policy report
gpresult /h C:\Temp\gpresult.html

# Check folder redirection
Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
```

## Best Practices

1. **Pilot testing:** Test with representative users, existing data, profile sizes, host types, and
    network conditions before broad deployment.
2. **Staged rollout:** Limit rollout waves to control initial KFM upload traffic. Microsoft currently
    recommends no more than 1,000 existing devices per day and 4,000 per week for silent KFM.
3. **Failure recovery:** Consider deploying the KFM prompt policy through organizational management
    so users can correct errors when silent KFM does not succeed.
4. **Storage planning:** Size OneDrive quotas, FSLogix containers, and the backing file share for
    expected hydrated data rather than total cloud capacity alone.
5. **Bandwidth management:** Consider temporary percentage-based OneDrive upload management during
    KFM rollout; remove temporary throttling after initial uploads complete.
6. **Files On-Demand:** Keep Files On-Demand enabled. If specific files or folders must not upload,
    use supported OneDrive exclusion policies and document that excluded local content is not
    protected by OneDrive.
7. **Monitoring:** Monitor OneDrive sync health, FSLogix attach and compact events, VHDX growth,
    session sign-out duration, and KFM errors.
8. **User communication:** Explain folder redirection, online-only file behavior, required network
    access, and the effect of deleting synchronized content.

## Known Limitations

### File/Folder Restrictions

OneDrive file-size, path-length, file-name, item-count, and file-type restrictions change over time.
Validate the current [OneDrive and SharePoint restrictions and limitations](https://support.microsoft.com/office/restrictions-and-limitations-in-onedrive-and-sharepoint-64883a5d-228e-48f5-b3d2-eb39e07630fa)
before rollout. KFM does not support extending its scope through Windows Folder Redirection, and
existing Folder Redirection can prevent KFM from moving a folder.

Files that are excluded by OneDrive policy remain local and are not uploaded. Unsynchronized local
changes can be lost when a nonpersistent profile or session host is discarded; content that has
successfully synchronized remains in OneDrive.

### Performance Considerations

- **Initial Sync:** Large folders take time to upload
- **Network Usage:** OneDrive uses bandwidth for syncing
- **CPU Usage:** Sync process uses CPU resources
- **Profile Storage:** Hydrated files and OneDrive state consume FSLogix container space
- **Sign-out:** FSLogix compaction can extend sign-out while reclaiming VHDX space
- **Rehydration:** Storage Sense dehydration can require a later cloud download when a user opens
    an infrequently used file

## Advanced Configuration

### Additional OneDrive Policies

Files On-Demand is already enabled by this artifact. Evaluate additional policies through domain
Group Policy, Intune, or a customer-owned copy of this artifact. Common examples include:

- Allow only approved Microsoft 365 tenant IDs.
- Prevent personal OneDrive synchronization.
- Enable OneDrive sync health reporting.
- Use automatic upload bandwidth management.
- Require confirmation for large synchronized-content deletion operations.
- Configure selected SharePoint libraries as online-only, subject to Microsoft's library size and
    device-count guidance.

Do not configure `PreventNetworkTrafficPreUserSignIn` with this artifact. That setting prevents
OneDrive from starting automatically until a user explicitly starts synchronization and conflicts
with the intended silent account and KFM experience.

## References

- [Use the OneDrive sync app on virtual desktops](https://learn.microsoft.com/en-us/sharepoint/sync-vdi-support)
- [Redirect and move Windows known folders to OneDrive](https://learn.microsoft.com/en-us/sharepoint/redirect-known-folders)
- [Use OneDrive policies to control sync settings](https://learn.microsoft.com/en-us/sharepoint/use-group-policy)
- [OneDrive and SharePoint restrictions and limitations](https://support.microsoft.com/office/restrictions-and-limitations-in-onedrive-and-sharepoint-64883a5d-228e-48f5-b3d2-eb39e07630fa)
- [Configure Storage Sense](https://learn.microsoft.com/en-us/windows/configuration/storage/storage-sense)
- [FSLogix profile and ODFC containers](https://learn.microsoft.com/en-us/fslogix/concepts-container-types)
- [FSLogix VHD disk compaction](https://learn.microsoft.com/en-us/fslogix/concepts-vhd-disk-compaction)
- [FederalAVD image-build guidance](../../../docs/image-build.md#onedrive-fslogix-and-storage-sense)

## Support

For issues or questions related to this script, refer to the main repository documentation or contact your IT support team.
