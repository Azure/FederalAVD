[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › M365 Route Table Updater
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# M365 Route Table Updater

This add-on schedules an Azure Automation runbook to keep Microsoft 365 IP routes current in
an existing route table. Use it for force-tunneled networks that need direct egress or Azure
Firewall inspection. Other routes remain except an exact prefix conflict.

The add-on does not work in Azure Government Secret or Top Secret. The publisher skips it in
those clouds; it requires access to the Microsoft 365 endpoint service and Azure Resource Manager.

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

**Next:** [Plan](plan.md)
