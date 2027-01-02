[FederalAVD](../../../README.md) › [Artifacts](../README.md) › OneDrive policy
[How artifacts work](../../../docs/solutions/image-management/artifacts.md)

# OneDrive policy

Configure Known Folder Move (Desktop, Documents, Pictures), silent business-account sign-in,
Files On-Demand, tenant restrictions and optional disk-space thresholds on the VM.
Use image-build `vdiCustomizations` **after per-machine OneDrive installation**, or
`sessionHostCustomizations` for host-specific settings; not a VM Application.
Copy to `customer/artifacts/Configure-OneDrivePolicy` before customization.
Configuration reads installed templates without downloads; OneDrive still needs approved
Microsoft 365 connectivity at runtime.

## Parameters

| Parameter | Default | Accepted values | Example value | Notes |
| --- | --- | --- | --- | --- |
| `TenantId` | Required | Nonzero Microsoft Entra tenant GUID | `'11111111-1111-1111-1111-111111111111'` (synthetic; replace) | KFM target and always included in allowlist. Not a subscription ID, domain or token. |
| `AdditionalAllowedTenantIds` | Empty | Array of nonzero tenant GUIDs | `@('22222222-2222-2222-2222-222222222222')` (synthetic; replace) | Each run replaces allowlist with TenantId plus normalized/deduplicated extras. Omission drops previous extras. |
| `RemoteAppShell` | `Unchanged` | `Enabled`, `Disabled`, `Unchanged`, `NotConfigured` | `Enabled` | Independent enhanced-shell policy; machine OneDrive startup entry is also required and not created here. |
| `ResetPolicy` | Empty | `WarningMinDiskSpaceLimitInMB`, `MinDiskSpaceLimitInMB`, `AllowTenantList`, `KnownFolderMove`, `SilentAccountConfig`, `FilesOnDemandEnabled`, `DisablePersonalSync` | `@('KnownFolderMove')` | Removes selected local settings **after** other defaults. TenantId remains required. |
| `WarningMinDiskSpaceLimitInMB` | Omitted | Integer `0`–`10240000` MB | `2048` | Warn before a download leaves less free space; omission preserves existing policy. |
| `MinDiskSpaceLimitInMB` | Omitted | Integer `0`–`10240000` MB | `1024` | Block downloads below threshold; must not exceed warning when both supplied. |

`Unchanged` performs no write. `NotConfigured` removes the local RemoteApp shell value, not
domain/MDM settings; the documented unconfigured client behavior can still be enhanced.
Zero thresholds are real values, not resets. Do not supply a threshold and its reset together,
or extra allowed tenants with an AllowTenantList reset.

Find your tenant ID in your cloud's Microsoft Entra/Azure portal: **Microsoft Entra ID >
Properties > Tenant ID**, or the Entra admin center's **Entra ID > Overview > Properties**.
See [Microsoft's instructions](https://learn.microsoft.com/entra/fundamentals/how-to-find-tenant).
For GCC High/DoD use the tenant ID from your authorized cloud, not a commercial tenant.
`00000000-0000-0000-0000-000000000000` is a **non-runnable format illustration**: the script
rejects an all-zero GUID. Executable examples use synthetic nonzero GUIDs for binding;
replace them with authorized tenant IDs before deployment. No example selects a cloud or endpoint.

Defaults block personal-account sync and KFM opt-out, suppress the successful-move notification,
and preserve a wizard fallback when silent KFM fails. These do not guarantee sign-in or folder
migration. Accounts outside the effective allowlist stop syncing; review existing accounts first.
Use supported Windows/OneDrive and current supported FSLogix for non-persistent VDI. Persist
profiles so account setup, placeholders and hydrated content roam; unsynchronized local changes
can be lost when disposable profiles are discarded.

## Examples

### Test on a VM

Use when per-machine OneDrive and matching templates are installed. Run from the artifact folder;
replace the synthetic tenant ID even in the basic call:

```powershell
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111'
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -WarningMinDiskSpaceLimitInMB 2048 -MinDiskSpaceLimitInMB 1024
```

Do not use WhatIf as a complete no-write preview; it does not guard all writes in this script.
Test on a disposable VM. Thresholds manage free-space decisions, not FSLogix quota/container size.

### Additional business tenant and RemoteApp

Use when an approved second organization may sync, and the RemoteApp startup prerequisite is ready:

```powershell
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -AdditionalAllowedTenantIds @('22222222-2222-2222-2222-222222222222') -RemoteAppShell Enabled
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -RemoteAppShell Disabled
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -RemoteAppShell Unchanged
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -RemoteAppShell NotConfigured
```

### Reset owned settings

Use when removing selected local policy, not reverting existing folders/account/profile state:

```powershell
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -ResetPolicy @('KnownFolderMove')
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -ResetPolicy @('WarningMinDiskSpaceLimitInMB','MinDiskSpaceLimitInMB')
.\Configure-OneDrivePolicy.ps1 -TenantId '11111111-1111-1111-1111-111111111111' -ResetPolicy @('AllowTenantList','SilentAccountConfig','FilesOnDemandEnabled','DisablePersonalSync')
```

KnownFolderMove removes four managed values; it does not move folders back or unlink accounts.
DisablePersonalSync reset also removes the namespace-pinning customization, but does not force
the icon visible, restore a previous custom value or remove files. Resetting tenant restrictions
can permit other organizations; inspect effective policy before rollout. Other defaults still apply.

### Image-build JSON

Use after installing per-machine OneDrive; merge into the ARM parameter file and replace the tenant:

```json
{
  "vdiCustomizations": {
    "value": [
      {
        "name": "OneDrivePolicy",
        "blobNameOrUri": "Configure-OneDrivePolicy.zip",
        "arguments": "-TenantId '11111111-1111-1111-1111-111111111111' -WarningMinDiskSpaceLimitInMB 2048 -MinDiskSpaceLimitInMB 1024"
      }
    ]
  }
}
```

### Session-host JSON and Portal

Use when the source image already contains per-machine OneDrive:

```json
{
  "sessionHostCustomizations": {
    "value": [
      {
        "name": "OneDrivePolicy",
        "blobNameOrUri": "Configure-OneDrivePolicy.zip",
        "arguments": "-TenantId '11111111-1111-1111-1111-111111111111' -RemoteAppShell Enabled"
      }
    ]
  }
}
```

Image Build: **Add VDI Custom Software** → **Custom Scripts and Software** →
**Name** `OneDrivePolicy`, **Blob Name (or URI)** `Configure-OneDrivePolicy.zip`.
Host Pool / Session Hosts: **Customizations** → **Name** `OneDrivePolicy`,
**Blob Name or URI** `Configure-OneDrivePolicy.zip`. In **Arguments**, enter:

```text
-TenantId '11111111-1111-1111-1111-111111111111' -RemoteAppShell Enabled
```

Supply the approved artifact container and identity. Follow
[quoting arguments](../../../docs/contribute/artifact-readme-template.md#quoting-arguments).
Use literal arrays/GUIDs in Portal/JSON, not variables, and do not pass secrets.

## Verify

Evidence comes from the installed per-machine build's OneDrive ADMX and English ADML.
Both Program Files locations are checked for a matching pair; inbox TerminalServer ADMX/ADML
supplies the RemoteApp policy. Historical support labels are not current support guarantees.
These mappings follow the [OneDrive policy reference](https://learn.microsoft.com/sharepoint/use-group-policy):

| Scope/path | Expected local values |
| --- | --- |
| Computer `HKLM:\SOFTWARE\Policies\Microsoft\OneDrive` | DWORD `SilentAccountConfig=1`, `FilesOnDemandEnabled=1`, `KFMBlockOptOut=1`, `KFMSilentOptInWithNotification=0`; REG_SZ `KFMSilentOptIn` and `KFMOptInWithWizard` contain TenantId. Supplied disk thresholds are DWORD MB. |
| Computer `HKLM:\SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList` | Each tenant GUID is both REG_SZ name and data; complete local list is replaced. |
| User `HKCU:\SOFTWARE\Policies\Microsoft\OneDrive` | DWORD `DisablePersonalSync=1` unless reset. Stops personal sync without deleting downloaded files. |
| Computer `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services` | `UseShellAppRuntimeRemoteApp` DWORD `1` Enabled / `0` Disabled, removed for NotConfigured. Full desktops are unaffected by the RemoteApp policy. |

Run elevated to inspect Computer policy; inspect HKCU as the affected user after startup/sign-in:

```powershell
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive'
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive\AllowTenantList'
Get-ItemProperty 'HKCU:\SOFTWARE\Policies\Microsoft\OneDrive'
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' -Name UseShellAppRuntimeRemoteApp
gpresult /h "$env:TEMP\onedrive-policy.html"
```

The experimental non-ADMX Explorer customization sets DWORD
`HKLM:\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}\System.IsPinnedToNameSpaceTree=0`.
It is not a security policy or file deletion. Per-user class registrations, Show all folders,
Quick Access pins and OneDrive updates can affect the icon. Existing legacy namespace policy
records are removed while unrelated entries are retained.

Logs: `C:\Windows\Logs\Configuration\Configure-OneDrivePolicy-<timestamp>.log`; wrapper:
`C:\Windows\Logs\<customizationName>.log`. The script does not run gpupdate; after policy refresh
and a fresh sign-in/restart, confirm business sign-in, Desktop/Documents/Pictures locations,
sync status and Files On-Demand in the **user's** session. Domain/MDM and account/folder
redirection affect results. Effective sync/KFM/Explorer behavior is **untested in a live deployment**;
offline policy tests do not prove it.

## Troubleshoot

| Symptom | Cause and action |
| --- | --- |
| Missing ADMX/ADML | Install per-machine OneDrive; ensure that build has its matching English templates. No download/fallback occurs. |
| Silent KFM or sign-in fails | Check tenant/account eligibility, existing redirection, domain/MDM policy and runtime connectivity; use wizard remediation. |
| Unexpected business account stops syncing | Replaced allowlist excludes it; review approved tenant IDs before adding it. Do not combine AllowTenantList with BlockTenantList. |
| Personal icon remains | Sync block and shell visibility are distinct; check user registrations/pins and sign in again. Do not delete user files. |
| Old cleanup task remains | On affected hosts, remove `PersonalOneDriveFolderCleanup` through the approved operator process; current configuration does not remove that task. |

## Air-gapped and offline

Stage the per-machine installer before image build. This configuration copies installed templates
and needs no runtime download; OneDrive synchronization still requires authorized Microsoft 365
endpoints. Do not deploy it in a disconnected environment unless service availability and every
required route/authentication path are approved. Do not assume commercial URLs work in GCC High,
DoD, Secret or Top Secret. No Intune dependency is required by this artifact.

## Reference

- [OneDrive policy mappings and requirements](https://learn.microsoft.com/sharepoint/use-group-policy)
- [Known Folder Move](https://learn.microsoft.com/sharepoint/redirect-known-folders)
- [Find your tenant ID](https://learn.microsoft.com/entra/fundamentals/how-to-find-tenant)
- [OneDrive in RemoteApp](https://learn.microsoft.com/azure/virtual-desktop/onedrive-remoteapp)
- [Cloud-storage shell integration](https://learn.microsoft.com/windows/win32/shell/integrate-cloud-storage)

**Next:** [Package and deploy the artifact](../../../docs/solutions/image-management/artifacts.md).
