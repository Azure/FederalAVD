[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · [VM, storage and platform response](respond-vm-storage-and-platform-alerts.md)

# Plan AVD Alerts

## Prerequisites

Use an existing Log Analytics workspace receiving `WVDConnections`, `WVDAgentHealthStatus`,
`WVDErrors`, `Perf`, and `Event` data, and an existing global action group in the same
subscription. The deployer needs subscription deployment and role-assignment permissions.
Shared Services does not create the action group; the central operations team owns its receivers.

## Creating a Global Action Group

Azure Monitor Service Health alerts can only fire against action groups at the `global` location.
A standard action group created in a specific region will not appear in the deployment form and
cannot be selected for Service Health alerts.

**Azure Portal:**

1. Open **Monitor** → **Alerts** → **Action groups** → **+ Create**.
2. Select your **Subscription** and **Resource Group**.
3. Set **Region** to **Global**.
4. Give it a name (e.g., `ag-avd-alerts-global`).
5. Add notification receivers on the **Notifications** tab (Email, SMS, Voice, etc.).
6. Click **Review + create**.

**PowerShell:**

```powershell
New-AzActionGroup `
  -ResourceGroupName '<operations-resource-group>' `
  -Name '<action-group-name>' `
  -Location 'global' `
  -ShortName 'avdalerts' `
  -EmailReceiver @(
    New-AzActionGroupEmailReceiverObject `
      -Name '<receiver-name>' `
      -EmailAddress '<receiver-email>'
  )
```

**Azure CLI:**

```bash
az monitor action-group create \
  --resource-group '<operations-resource-group>' \
  --name '<action-group-name>' \
  --location global \
  --short-name avdalerts \
  --action email '<receiver-name>' '<receiver-email>'
```

> **Tip:** If your deployment form shows no action groups in the dropdown, it is filtering for
> `global`-location groups only. Verify your action group's location with:
>
> ```powershell
> (Get-AzActionGroup -ResourceGroupName '<resource-group>' -Name '<action-group-name>').Location  # expected: global
> ```

## Architecture and scope

The template creates the alert resource group only when requested. Host-pool scheduled queries
target the workspace and filter for the pool; VM metric rules target each unique VM resource
group, storage metrics target individual accounts, ANF metrics target volumes, and Service
Health rules target the subscription. Rules are centralized in the alert resource group.

The Automation Account, storage runbook, diagnostic settings, and workspace/storage resource
group role assignments are deployed only when storage accounts are supplied. Its system-assigned
identity and disabled local authentication avoid stored credentials. Assess outbound connectivity
and your selected cloud's security baseline separately.

The identity receives Log Analytics Contributor on the workspace resource group and Storage
Account Contributor on each selected storage resource group. The account stores `ResourceManagerUri`
and `StorageAccountResourceIDs` variables and schedules the storage runbook every 15 minutes.

Capacity rules apply only to pooled pools; session-host health rules apply to both pool types.
Host-pool and VM alerts receive the `cm-resource-parent` tag; do not assume storage or
Service Health alerts have it. User-provided tags apply to the Automation Account, its runbook,
and a newly created resource group.

For control-mapping context, see [compliance guidance](../../plan/compliance/README.md).
Deploying alerts alone does not establish compliance.

### Module Structure

```text
main.bicep                    ← subscription-scoped entry point
modules/
  automationAccount.bicep     ← Automation Account, runbooks, schedules, RBAC
  hostPoolAlerts.bicep        ← log-based alerts per host pool (19 per pooled, 16 per personal)
  vmAlerts.bicep              ← VM alerts (CPU/disk metrics + disk space/memory SQRs) scoped to each VM resource group
  serviceHealthAlerts.bicep   ← subscription-scoped Service Health activity log alerts
  storageAlerts.bicep         ← Azure Files metric + log-based alerts per storage account
  anfAlerts.bicep             ← ANF volume metric alerts
```

**Next:** [Deploy](deploy.md)
