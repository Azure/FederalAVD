# M365 Route Table Updater Add-On

> **Part of the [Federal AVD Solution](../../../README.md)** | See also: [Features Overview](../../../docs/reference/features.md) | [Quick Start Guide](../../../docs/get-started/README.md)

An Azure Automation runbook that keeps Microsoft 365 routes current in an existing Azure route table.

For usage and placement, see [Keep Microsoft 365 off the forced tunnel](../../../docs/m365-route-table-updater.md).

## Table of Contents

- [At a glance](#at-a-glance)
- [Prerequisites](#prerequisites)
- [Deployment](#deployment)
- [Redeployment](#redeployment)
- [Parameters](#parameters)
- [Architecture](#architecture)
- [Troubleshooting](#troubleshooting)

---

## At a glance

This add-on refreshes Microsoft 365 routes in an Azure route table on a schedule.

It gives Microsoft 365 prefixes an Internet next hop; other traffic follows your existing routes.

Attach the table to a host pool subnet for direct egress, or to `AzureFirewallSubnet` to keep firewall inspection.

![Two ways to use the M365 route table](../../../docs/images/m365-routes-two-patterns.png)

_Attach the managed route table to the host pool subnet (A) or to the Azure Firewall subnet (B)._

Your other routes stay, except one with exactly the same prefix as a Microsoft 365 route; see [Plan for](../../../docs/m365-route-table-updater.md#plan-for).

---

## Prerequisites

Decide where to attach the route table first (host pool subnet or Azure Firewall subnet). See [the guide](../../../docs/m365-route-table-updater.md#choose-where-to-attach-it).

- An Azure Route Table in the same subscription as this deployment.
- Permissions to deploy resources and create role assignments (Owner or User Access Administrator + Contributor on the target resource group and on the route table's resource group).

No subnet or private endpoint is required. `publicNetworkAccess: false` only blocks inbound management access to the Automation Account from the public internet — it does not affect outbound connectivity from the runbook sandbox. The runbook runs inside Azure's cloud infrastructure and reaches the Microsoft 365 IP/URL service (`endpoints.office.com`) and the ARM endpoint directly over Azure's internal network.

---

## Deployment

### Template Spec Portal Form (First Deployment)

Publish the template spec using the `New-TemplateSpecs.ps1` tool or publish manually, then deploy from the Azure Portal. The guided form covers all required and optional parameters.

```powershell
New-AzTemplateSpec `
    -Name '<template-spec-name>' `
    -ResourceGroupName '<operations-resource-group>' `
    -Version '1.0' `
    -Location 'eastus2' `
    -TemplateFile '.\deployments\add-ons\updateRouteTableWithM365Routes\main.json' `
    -UIFormDefinitionFile '.\deployments\add-ons\updateRouteTableWithM365Routes\uiFormDefinition.json'
```

On **Review + create**, select **Create**. After the deployment is submitted, select **Download
template and parameters** and retain the working parameter file for subsequent PowerShell or CI/CD
deployments.

> Supported in Azure Commercial and Azure Government (GCC High and DoD endpoint instances).

### Azure PowerShell (Subsequent Deployments)

```powershell
New-AzResourceGroupDeployment `
    -ResourceGroupName '<operations-resource-group>' `
    -TemplateFile '.\deployments\add-ons\updateRouteTableWithM365Routes\main.json' `
    -routeTableResourceId '<route-table-resource-id>' `
    -m365EndpointInstance 'worldwide'
```

### Azure CLI (Subsequent Deployments)

```bash
az deployment group create \
    --resource-group '<operations-resource-group>' \
    --template-file ./deployments/add-ons/updateRouteTableWithM365Routes/main.json \
  --parameters \
    routeTableResourceId='<route-table-resource-id>' \
      m365EndpointInstance='worldwide'
```

---

## Redeployment

> **Critical — read before redeploying.**

Azure Automation caches the runbook-to-schedule association internally, keyed on the **automation account name**. This cache persists even after deleting the job schedule resource, all child resources, or the automation account itself and recreating it with the same name. If ARM tries to create the `jobSchedule` resource when that cached link already exists, the deployment fails with:

```text
A jobSchedule with same id already exists. (Code: Conflict)
```

The template includes a `createJobSchedule` parameter (default `true`) to control this behavior.

| Scenario | `createJobSchedule` |
| --- | --- |
| First deployment to a new automation account name | `true` (default) |
| Redeployment to an existing automation account | `false` |

**In the Template Spec form:** Advanced tab → **Job Schedule** section → uncheck **"Create Job Schedule Link"** before redeploying.

**Via PowerShell:**

```powershell
New-AzResourceGroupDeployment ... -createJobSchedule $false
```

The existing link is not affected when `createJobSchedule` is `false` — the runbook continues to run on its schedule.

### Managing the Job Schedule from Cloud Shell

Because `publicNetworkAccess` is `false` on the Automation Account, all job schedule management must be performed from **Azure Cloud Shell** (which runs inside Azure's network). Local PowerShell, the Azure CLI, and the Azure Portal browser-side calls cannot reach the Automation Account's child resources.

**List and delete the job schedule link (Cloud Shell only):**

```powershell
$aaName = 'your-automation-account-name'
$rgName  = 'your-resource-group-name'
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

## Parameters

| Parameter | Required | Default | Description |
| --- | --- | --- | --- |
| `location` | No | Resource group location | Azure region for all resources. |
| `tags` | No | `{}` | Flat tags, or Portal tags under `Microsoft.Automation/automationAccounts`. Applied to the Automation Account and its runbook; the existing route table is not retagged. |
| `automationAccountNameOverride` | No | Auto-generated | Explicit Automation Account name. Leave blank to use the derived name. |
| `logAnalyticsWorkspaceResourceId` | No | `''` | Resource ID of a Log Analytics Workspace for diagnostic settings. |
| `routeTableResourceId` | **Yes** | — | Resource ID of the Azure Route Table to manage. The Automation Account managed identity receives Network Contributor on the route table's resource group. |
| `m365EndpointInstance` | No | `worldwide` | M365 endpoint instance: `worldwide`, `usgovgcchigh`, `usgovdod`, or `china`. |
| `scheduleFrequencyHours` | No | `8` | How often the runbook checks for updated M365 IP ranges (1–24 hours). |
| `runbookContentUri` | No | GitHub raw URL | URI of the runbook `.ps1` file. Override for private deployments. |
| `createJobSchedule` | No | `true` | Set `true` on first deployment, `false` on every redeployment. See [Redeployment](#redeployment). |

---

## Architecture

```text
Azure Automation Account (System-Assigned MI)
├── Automation Variables
│   ├── RouteTableResourceId
│   ├── M365EndpointInstance
│   └── ResourceManagerUri
├── Runbook: Update-M365RouteTable (PowerShell 7.2)
├── Schedule: M365RouteUpdater-Schedule (recurring, configurable interval)
└── Job Schedule: links Runbook to Schedule (controlled by createJobSchedule param)

Role Assignment
└── Automation Account MI → Network Contributor → Route Table Resource Group

Route Table (existing, managed by this add-on)
└── Routes: M365-* (added and removed by the runbook; a route with the same prefix is replaced)
```

**Security defaults:**

- `publicNetworkAccess: false` on the Automation Account — no inbound exposure.
- `disableLocalAuth: true` — all authentication uses Azure AD / managed identity only; shared key auth is disabled.
- System-assigned managed identity — no stored credentials.
- Network Contributor scoped to the route table's resource group only.

---

## Troubleshooting

### Route table PUT fails with a route-count error

Azure limits the number of routes in a route table. The runbook does not check the limit before the PUT. See [Azure networking limits](https://learn.microsoft.com/azure/azure-resource-manager/management/azure-subscription-service-limits#networking-limits); use a dedicated route table or [open an issue](https://github.com/Azure/FederalAVD/issues).

### Deployment fails with "A jobSchedule with same id already exists"

This error does **not** occur on a normal incremental redeployment to an existing account. It occurs specifically when the Automation Account was **deleted from ARM** and is being recreated with the same name — Azure Automation's backend cache persists through ARM deletion and conflicts the moment an account with the same name is recreated.

To resolve: set `createJobSchedule` to `false` (uncheck in the Advanced tab) and redeploy. After the deployment succeeds, you can set it back to `true` on the next deployment.

Alternatively, use a different account name via `automationAccountNameOverride`.

### Runbook is not running / job history is empty

1. Confirm the job schedule link exists. From Cloud Shell, list job schedules as shown in the [Cloud Shell section](#managing-the-job-schedule-from-cloud-shell) above.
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

This is expected. `publicNetworkAccess: false` hides all child resources from tools running outside Azure's network. Use **Azure Cloud Shell** for all Automation Account management operations. The Azure Portal browser also cannot display child resources for this reason.
