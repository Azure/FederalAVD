# AVD Shared Services

Shared Services optionally deploys regional Key Vault, monitoring, AVD workspace, and FSLogix
backup resources for reuse by FederalAVD deployments.

Shared Services can manage an AVD workspace in a dedicated AVD control-plane resource group; pass its `avdWorkspaceResourceId` to `existingFeedWorkspaceResourceId` for each host pool sharing it. Serialize deployments that register an application group to that workspace.

## First deployment

The Shared Services form is not published by default. From the repository root, run
`.\tools\New-TemplateSpecs.ps1` with `-createSharedServices $true` (preview with `-WhatIf`
first), then deploy it from Template Specs. See [publishing deployment forms](../../docs/get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms).

For Azure Government Secret and Top Secret, follow the [air-gapped cloud guidance](../../docs/plan/air-gapped-clouds.md).

## Repeat deployment

Reuse an exported parameter file with PowerShell or Azure CLI; review network and resource
selections before redeployment. See [operating guidance](../../docs/solutions/shared-services/operate.md).

## Shared Services documentation

- [Overview](../../docs/solutions/shared-services/README.md)
- [Plan](../../docs/solutions/shared-services/plan.md)
- [Deploy](../../docs/solutions/shared-services/deploy.md)
- [Operate](../../docs/solutions/shared-services/operate.md)
- [Monitor](../../docs/solutions/shared-services/monitor.md)
- [Troubleshoot](../../docs/solutions/shared-services/troubleshoot.md)
- [Reference](../../docs/solutions/shared-services/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../LICENSE).

**Next:** [Shared Services overview](../../docs/solutions/shared-services/README.md).
