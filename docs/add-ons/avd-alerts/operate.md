[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# Operate AVD Alerts

## Air-Gapped Deployment

In Secret, Top Secret, and other internet-restricted environments where Azure deployment
infrastructure cannot reach `raw.githubusercontent.com`:

1. Set `runbookContentUriStorage` to `''` (empty string) — or clear the field in the form.
2. Deploy the template. When storage accounts are supplied, the Automation Account is created
   and the runbook is in **New** (unpublished) state — storage space log alerts will not
   fire until the runbook is published and has run at least once.
3. Publish the runbook manually:

**Via Azure Portal:**

Automation Account → Runbooks → `AvdStorageLogData` → Edit → Publish

**Via Azure Cloud Shell:**

```powershell
$aa = '<automation-account-resource-id>'
Invoke-AzRestMethod -Method POST -Path ($aa + '/runbooks/AvdStorageLogData/publish?api-version=2023-11-01')
```

## Redeployment

The entry template directs operators to set `createJobSchedules` to `false` on redeployment
to preserve existing associations and avoid conflicts. Check that the existing link actually
runs; setting this parameter to `false` skips creation. For a cached conflict, inspect the
job schedules and remove a stale association through your approved process:

```powershell
$base = '<automation-account-resource-id>'
$jsId = ((Invoke-AzRestMethod -Method GET -Path ($base + '/jobSchedules?api-version=2023-11-01')).Content | ConvertFrom-Json).value[0].properties.jobScheduleId
Invoke-AzRestMethod -Method DELETE -Path ($base + '/jobSchedules/' + $jsId + '?api-version=2023-11-01')
```

## Alert response

Use [host and profile response](respond-host-and-profile-alerts.md) for capacity, availability,
connections and FSLogix; use [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)
for local disk, VM performance, Azure Files, ANF, and Service Health.

**Next:** [Monitor](monitor.md)
