[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › M365 Route Table Updater
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate M365 Route Table Updater

## How it works

1. A schedule starts the runbook at the configured interval.
2. The runbook checks the selected Microsoft 365 endpoint version against its per-instance route-table tag. If the version is unchanged, it exits.
3. It downloads the selected endpoint list from Microsoft's IP/URL web service.
4. It builds routes from endpoint entries with IP addresses and skips duplicate CIDRs.
5. It replaces that instance's Microsoft 365 routes in one route-table update. Your other routes stay except for the exact-prefix conflict described in [Plan](plan.md#plan-for).
6. It stores the endpoint version in a per-instance tag.

## Security defaults

- The Automation Account has `publicNetworkAccess: false` and `disableLocalAuth: true`.
- A system-assigned managed identity authenticates to Azure; no credentials are stored.
- The identity receives Network Contributor on the route table's resource group.

## Redeployment

> **Warning:** Read before redeploying.

| Scenario | `createJobSchedule` |
| --- | --- |
| First deployment to a new Automation account name | `true` (default) |
| Every redeployment to the same Automation account | `false` |

Azure Automation caches the runbook-to-schedule link by account name, even after the account
is deleted and recreated. ARM cannot create a job schedule that already exists and can return
a Conflict error. With `false`, the deployment skips link creation; an existing link stays
active and the runbook keeps running. Confirm the link exists and runs, and restore or create it
through the approved process if missing.

In the Portal form, open **Advanced** > **Job Schedule** and clear **Create Job Schedule Link**.
In PowerShell, pass `-createJobSchedule $false`. For conflict handling, see
[troubleshooting](troubleshoot.md#deployment-fails-with-a-jobschedule-with-same-id-already-exists).

### Managing the Job Schedule from Cloud Shell

The Automation Account has public network access disabled. If management operations fail, check
the account's network access and your permissions; see
[Azure Automation private networking](https://learn.microsoft.com/azure/automation/how-to/private-link-security).
The following Azure Resource Manager calls can also be run from Azure Cloud Shell.

**List and delete the job schedule link:**

```powershell
$aaName = '<automation-account-name>'
$rgName  = '<resource-group-name>'
$subId   = (Get-AzContext).Subscription.Id
$base    = "/subscriptions/$subId/resourceGroups/$rgName/providers/Microsoft.Automation/automationAccounts/$aaName"

# List existing job schedules
$jsResponse = Invoke-AzRestMethod -Method GET -Path ($base + '/jobSchedules?api-version=2023-11-01')
$jsResponse.Content | ConvertFrom-Json | Select-Object -ExpandProperty value

# Delete a specific job schedule (replace the GUID with the jobScheduleId from the list above)
$jsId = '<job-schedule-id>'
Invoke-AzRestMethod -Method DELETE -Path ($base + '/jobSchedules/' + $jsId + '?api-version=2023-11-01')
```

---

**Next:** [Monitor](monitor.md)
