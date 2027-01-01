[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Host pools: Troubleshoot

Use the matching symptom below to troubleshoot session-host deployment and connections.

## Session host and connection troubleshooting

If hosts do not join the domain or register, verify the domain-join credentials, VNet DNS,
connectivity to domain controllers and AVD endpoints, and the VM extension logs. For profile
failures, check FSLogix settings and event logs, storage permissions, and the selected storage
authentication method. If users cannot connect, check application-group assignments, the Desktop
Virtualization User role, host registration, and firewall rules.

For private-endpoint resolution failures, check the private DNS zone and VNet links, VNet DNS
settings, and name resolution from the session host.

```powershell
# Inspect VM extensions and custom script status
Get-AzVMExtension -ResourceGroupName $resourceGroup -VMName $vmName
Invoke-AzVMRunCommand -ResourceGroupName $resourceGroup -VMName $vmName `
    -CommandId 'RunPowerShellScript' `
    -ScriptString 'Get-Content C:\Packages\Plugins\Microsoft.Compute.CustomScriptExtension\*\Status\*.status'

# Inspect host registration and user sessions
Get-AzWvdSessionHost -ResourceGroupName $resourceGroup -HostPoolName $hostPoolName
Get-AzWvdUserSession -ResourceGroupName $resourceGroup -HostPoolName $hostPoolName
```

---

## vCPU Quota Exhaustion

### Symptom

Deployment fails with an error similar to:

```text
Operation could not be completed as it results in exceeding approved Total Regional Cores quota.
Location: usgovvirginia, Current Limit: 10, Current Usage: 8, Additional Required: 4.
```

### Problem

Azure subscriptions, particularly in government cloud environments, have per-region vCPU quotas that may be lower than commercial defaults. Deploying multiple session hosts, a deployment VM, or a high-vCPU image build VM can exhaust the available quota.

### Quick check before deploying

Run `tools/Test-AvdVmSize.ps1` to check availability, zone restrictions, and vCPU quota in about 30 seconds — before committing to a full deployment run:

```powershell
# From the repo root, with an active Azure session
.\tools\Test-AvdVmSize.ps1 -Location '<your-region>'

# Override defaults to match your parameter file
.\tools\Test-AvdVmSize.ps1 -VmSize Standard_D8ads_v5 -Location usgovvirginia -SessionHostCount 5
```

The script checks the VM family quota and the total regional vCPU quota and prints `[PASS]` / `[FAIL]` / `[WARN]` for each check. If any check fails it prints the exact remediation options.

### Solution

Check current usage and submit a quota increase request:

```powershell
# Check current vCPU usage and limits for a region
Get-AzVMUsage -Location 'usgovvirginia' |
    Where-Object { $_.Name.Value -like '*cores*' -or $_.Name.Value -like '*vCPUs*' } |
    Select-Object @{n='Name';e={$_.Name.LocalizedValue}}, CurrentValue, Limit |
    Format-Table -AutoSize
```

To request a quota increase, go to **Azure Portal → Subscriptions → [your subscription] → Usage + quotas**, filter by the region and VM family, and select **Request Increase**. In government cloud, quota increase requests may require coordination with your cloud broker or sponsor.

As a short-term workaround, reduce `sessionHostCount` or switch to a smaller `virtualMachineSize` that uses fewer vCPUs per VM. Run `tools/Get-AvailableVMSkus.ps1 -Region <location>` to see all VM sizes available in the region.

### Automated scaling plan is absent after a failed deployment

An automated host-pool deployment can have `deployDynamicScalingPlan: true` while the overall
deployment fails on another parallel branch. Inspect deployment operations before diagnosing the
scaling configuration itself. `SkuNotAvailable` on the temporary FSLogix deployment helper, for
example, is a VM capacity failure rather than a scaling-plan failure.

Current automated templates deploy scaling as a control-plane branch after the host pool and AVD
service-principal RBAC. It does not depend on FSLogix, policy, or session-host provisioning. For
older Template Spec versions that serialized scaling after provisioning, publish the current
template and redeploy. Select an available deployment-helper size when the failed operation reports
`SkuNotAvailable`.

## Host Pool Registration Token Expired

### Symptom

Session hosts deploy successfully but never appear as **Available** in the host pool — they remain in an **Unavailable** or **Needs Assistance** state. The AVD agent on the VM may log errors indicating the registration token is invalid or expired. For a deployment failure during initialization, see [Session host deployment fails at Initialize-SessionHost](../../add-ons/session-hosts/troubleshoot.md#session-host-deployment-fails-at-initialize-sessionhost-registration-token).

### Problem

The host pool registration token embedded in the deployment has a maximum validity of 27 days. If the token was generated well before deployment started, or if the deployment ran slowly and the token expired mid-deployment, session hosts will fail to register with the host pool broker.

### Solution

For session hosts already deployed but not registered, follow Microsoft's
[agent registration troubleshooting](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-desktop/troubleshoot-agent#error-invalid_registration_token-or-expired_machine_token).
For the Session Hosts add-on, generate a fresh token and redeploy as described below; do not put
the token value in a parameter file.

**Next:** [Reference](reference.md).
