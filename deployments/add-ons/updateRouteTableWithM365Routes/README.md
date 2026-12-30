# M365 Route Table Updater

The add-on schedules a runbook to refresh Microsoft 365 routes in an existing Azure route table.
Use it to choose direct egress or inspection through Azure Firewall in force-tunneled networks.
It does not work in Azure Government Secret or Top Secret.

## Deploy

`New-TemplateSpecs.ps1` publishes add-ons by default with `-CreateAddOns $true`;
`-AddOns` can select `m365-route-table-updater`. Use the Template Spec Portal form or an
exported parameter file. There is no Blue Button.

- [Overview](../../../docs/add-ons/m365-route-table-updater/README.md)
- [Plan](../../../docs/add-ons/m365-route-table-updater/plan.md)
- [Deploy](../../../docs/add-ons/m365-route-table-updater/deploy.md)
- [Operate](../../../docs/add-ons/m365-route-table-updater/operate.md)
- [Monitor](../../../docs/add-ons/m365-route-table-updater/monitor.md)
- [Troubleshoot](../../../docs/add-ons/m365-route-table-updater/troubleshoot.md)
- [Reference](../../../docs/add-ons/m365-route-table-updater/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../../LICENSE).

**Next:** [M365 Route Table Updater overview](../../../docs/add-ons/m365-route-table-updater/README.md)
