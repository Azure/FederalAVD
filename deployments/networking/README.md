# AVD Networking

Networking optionally deploys a VNet, subnets, routing and private DNS zones for FederalAVD.
It can also create or link private DNS zones without creating a VNet.

## First deployment

The Networking form is not published by default. From the repository root, run
`.\tools\New-TemplateSpecs.ps1` with `-createNetwork $true` (preview with `-WhatIf`
first), then deploy it from Template Specs. See [publishing deployment forms](../../docs/get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms).

For Azure Government Secret and Top Secret, follow the [air-gapped cloud guidance](../../docs/plan/air-gapped-clouds.md).

## Repeat deployment

Reuse the exported parameter file with PowerShell or Azure CLI. Review subnet and routing changes
before redeployment; see [operating guidance](../../docs/solutions/networking/operate.md).

## Networking documentation

- [Overview](../../docs/solutions/networking/README.md)
- [Plan](../../docs/solutions/networking/plan.md)
- [Deploy](../../docs/solutions/networking/deploy.md)
- [Operate](../../docs/solutions/networking/operate.md)
- [Monitor](../../docs/solutions/networking/monitor.md)
- [Troubleshoot](../../docs/solutions/networking/troubleshoot.md)
- [Reference](../../docs/solutions/networking/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../LICENSE).

**Next:** [Networking overview](../../docs/solutions/networking/README.md).
