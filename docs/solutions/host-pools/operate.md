[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Host pools: Operate

## Scale and update

### Scaling plans

Set `deployScalingPlan` to `true` and configure the Pooled or Personal schedules shown by the form.
Standard-management pools use power-management autoscale. Review capacity, scaling-plan exclusion
tags, and force-logoff settings before enabling a plan; autoscale can alter drain mode and a forced
sign-out can discard unsaved work.

Each pool type supports up to seven named schedules. Schedule names are case-insensitively unique,
and a weekday can belong to only one schedule; unassigned days continue the preceding off-peak
behavior until another schedule enters ramp-up. Each row defines its own phases and settings; the
template does not create a default schedule.

Pooled ramp-down has separate force-logoff, wait, notification, and stop-host settings. When force
logoff is enabled and a direct deployment omits the wait and message, the template uses 30 minutes
and the message "Save your work and sign out. This session host is being removed by autoscale.";
when disabled, it ignores the supplied wait and submits zero wait and no message. When force logoff
is enabled, pooled ramp-down waits must be 0–120 minutes.
Personal schedules instead set disconnect and logoff actions per phase. Use strict `HH:mm` times;
personal waits are 0–360 minutes and actions are `None`, `Deallocate`, or `Hibernate`.
`rampUpAutoStartHosts` accepts `None`, `WithAssignedUser`, or `All`. Hibernate requires a compatible
image and VM size, and is not supported with FSLogix or App Attach.

For scripted deployments, supply a complete `scalingPlanPooledSchedules` or
`scalingPlanPersonalSchedules` array when scaling is enabled. For example:

```json
{
  "deployScalingPlan": { "value": true },
  "scalingPlanExclusionTag": { "value": "ScalingPlanExclusion" },
  "scalingPlanPersonalSchedules": {
    "value": [{
      "name": "Weekdays",
      "daysOfWeek": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"],
      "rampUpStartTime": "08:00",
      "rampUpAutoStartHosts": "WithAssignedUser",
      "rampUpStartVMOnConnect": "Enable",
      "rampUpMinutesToWaitOnDisconnect": "0",
      "rampUpActionOnDisconnect": "None",
      "rampUpMinutesToWaitOnLogoff": "0",
      "rampUpActionOnLogoff": "None",
      "peakStartTime": "09:00",
      "peakStartVMOnConnect": "Enable",
      "peakMinutesToWaitOnDisconnect": "0",
      "peakActionOnDisconnect": "None",
      "peakMinutesToWaitOnLogoff": "0",
      "peakActionOnLogoff": "None",
      "rampDownStartTime": "17:00",
      "rampDownStartVMOnConnect": "Disable",
      "rampDownMinutesToWaitOnDisconnect": "30",
      "rampDownActionOnDisconnect": "Deallocate",
      "rampDownMinutesToWaitOnLogoff": "30",
      "rampDownActionOnLogoff": "Deallocate",
      "offPeakStartTime": "20:00",
      "offPeakStartVMOnConnect": "Disable",
      "offPeakMinutesToWaitOnDisconnect": "30",
      "offPeakActionOnDisconnect": "Deallocate",
      "offPeakMinutesToWaitOnLogoff": "30",
      "offPeakActionOnLogoff": "Deallocate"
    }]
  }
}
```

Session time limits are separate Windows policies; choose a policy owner such as GPO, Intune, or the
[session-host policy artifact](../../../customer-examples/artifacts/Configure-AVDSessionHostPolicy/README.md).
The host pool's maximum session limit and load-balancing algorithm are capacity settings, not timeouts.
See [host-pool management](../../plan/host-pool-types.md) and [autoscale documentation](https://learn.microsoft.com/azure/virtual-desktop/autoscale-scenarios).

### Add and remove hosts

Use the [Session Hosts add-on](../../add-ons/session-hosts/README.md) to add hosts to an
existing standard-management pool. Publish and deploy its Template Spec form first, then export its
own parameter file; do not use the host-pool parameter file. Verify its registration token and other
prerequisites, and select names or indexes that do not overlap existing hosts.

For example, with convention-based names and an empty `sessionHostNames` array:

```powershell
New-AzResourceGroupDeployment `
  -ResourceGroupName '<session-host-resource-group>' `
  -TemplateFile '.\deployments\add-ons\sessionHosts\main.json' `
  -TemplateParameterFile '.\customer\parameters\sessionHosts\my-session-hosts.parameters.json' `
  -sessionHostCount 2 `
  -sessionHostIndex 5
```

To remove hosts, drain their sessions, delete their VMs, and remove their host-pool registrations.
Use [Set-SessionHostMaintenanceMode.ps1](../../../deployments/Set-SessionHostMaintenanceMode.ps1) to drain
a numeric range and follow your approved VM removal process.

### Update images and configuration

Updating a gallery image does not redeploy the host pool or replace its VMs. For pooled standard
hosts, [Session Host Replacer](../../add-ons/session-host-replacer/README.md) supports controlled rolling replacement;
otherwise use your documented drain-and-replace workflow. Validate a candidate image in a pilot
pool before production rollout; see [monthly image operations](../../operate/monthly-image-release.md).

To change host-pool settings, update the exported parameters and redeploy the host-pool template.
Review changes to VM parameters and shared resources before submitting the deployment.
The **Enable Microsoft Entra single sign-on** box is checked by default for Entra ID and AD DS, hidden
for Entra Domain Services, and subject to the [identity guidance](reference.md#identity). On AD DS,
clear it unless hosts are hybrid joined with a Kerberos server object. When redeploying an existing
pool, the checked box turns on SSO unless **Custom RDP properties** contains an `enablerdsaadauth`
value; clear it to avoid adding the property and review custom properties to retain existing settings.
For storage quota management, storage-key updates, and VM Run Commands, see [Add-ons](../../add-ons/README.md).

**Next:** [Monitor](monitor.md).
