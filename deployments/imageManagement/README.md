# AVD Image Management

Image Management deploys an Azure Compute Gallery and optional artifacts storage, build-log
storage, managed identity, and a persistent Image Build resource group. Use it when preparing
shared infrastructure for custom image builds and artifact management.

## First deployment

Publish the Template Spec and deploy **AVD Image Management** from its Portal form. Blue Button
is available in Azure Commercial and Government. In Azure Government Secret and Top Secret,
publish a Template Spec in the target cloud or use a parameter-file deployment. See the
[deployment guide](../../docs/solutions/image-management/deploy.md).

## Repeat deployment

Use the exported parameter file or copy and customize a sample in
`deployments\imageManagement\parameters\`; see
[parameter files](../../docs/solutions/image-management/reference.md#parameter-files).

## Image Management documentation

- [Overview](../../docs/solutions/image-management/README.md)
- [Plan](../../docs/solutions/image-management/plan.md)
- [Deploy](../../docs/solutions/image-management/deploy.md)
- [Operate](../../docs/solutions/image-management/operate.md)
- [Monitor](../../docs/solutions/image-management/monitor.md)
- [Troubleshoot](../../docs/solutions/image-management/troubleshoot.md)
- [Reference](../../docs/solutions/image-management/reference.md)

For issues, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../LICENSE).

**Next:** [Image Management overview](../../docs/solutions/image-management/README.md).
