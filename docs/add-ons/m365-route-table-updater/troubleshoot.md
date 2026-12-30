[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › M365 Route Table Updater
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot M365 Route Table Updater

## Troubleshooting

### Route table PUT fails with a route-count error

Azure limits the number of routes in a route table. The runbook does not check the limit before the PUT. See [Azure networking limits](https://learn.microsoft.com/azure/azure-resource-manager/management/azure-subscription-service-limits#networking-limits); use a dedicated route table or [open an issue](https://github.com/Azure/FederalAVD/issues).

### Deployment fails with "A jobSchedule with same id already exists"

This error can occur when an Automation Account is deleted and recreated with the same name while Azure retains a cached schedule link.

The entry template also warns of a conflict on redeployments that leave `createJobSchedule` set to `true`.

To address the conflict, set `createJobSchedule` to `false` (uncheck it in the Advanced tab) and redeploy. This skips creation of the link; verify that a working link exists and create one if needed. Follow the [redeployment guidance](operate.md#redeployment) for later deployments.

Alternatively, use a different account name via `automationAccountNameOverride`.

### Runbook is not running / job history is empty

1. Confirm the job schedule link exists. From Cloud Shell, list job schedules as shown in the [Cloud Shell section](operate.md#managing-the-job-schedule-from-cloud-shell).
2. If no job schedule exists (first deployment with `createJobSchedule = true` failed silently), redeploy with `createJobSchedule = true` using a different automation account name, or create the link manually from Cloud Shell:

```powershell
$jsGuid = [System.Guid]::NewGuid().ToString()
$body   = '{"properties":{"runbook":{"name":"Update-M365RouteTable"},"schedule":{"name":"M365RouteUpdater-Schedule"}}}'
Invoke-AzRestMethod -Method PUT -Path ($base + '/jobSchedules/' + $jsGuid + '?api-version=2023-11-01') -Payload $body
```

### Runbook fails with authentication errors

Ensure the Automation Account system-assigned managed identity has been granted **Network Contributor** on the route table's resource group. This role assignment is created by the template as a separate module scoped to that resource group. If deploying with limited permissions, the role assignment step may have been skipped.

### Routes are not updating

Check the runbook job output in the Automation Account (via Portal → Automation Account → Jobs). Common causes:

- The M365 endpoint API version has not changed since the last run — this is expected behavior. The runbook exits without changes when the version is current.
- The route table resource ID stored in the `RouteTableResourceId` automation variable does not match the actual route table. Verify in the Automation Account → Variables blade.
- Network connectivity from the Automation Account sandbox to `endpoints.office.com` (M365 API) and the ARM endpoint is blocked. Verify the Automation Account can reach these endpoints.

### Cannot see child resources (runbook, schedule, variables) in local tools

Check your permissions and network access to the Automation Account, which has public network
access disabled. Consult [Azure Automation private networking](https://learn.microsoft.com/azure/automation/how-to/private-link-security)
and use the [Azure Resource Manager examples](operate.md#managing-the-job-schedule-from-cloud-shell)
to investigate the schedule link.

**Next:** [Reference](reference.md)
