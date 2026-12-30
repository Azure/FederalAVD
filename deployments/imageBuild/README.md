# AVD Custom Image Build

Image Build creates a temporary Windows build VM, applies selected software and settings, and
publishes a version to Azure Compute Gallery. Image Management can supply the gallery, artifact
storage, identity, and build workspace. The workflow uses VM Run Commands, not Azure VM Image Builder.

## First deployment

Publish the Template Spec and deploy **AVD Custom Image** through its Portal form. Blue Button is
available in Azure Commercial and Government. For Azure Government Secret and Top Secret, use a
Template Spec or parameter-file deployment; see the [deployment guide](../../docs/solutions/image-build/deploy.md).

## Repeat deployment

Reuse an exported parameter file after removing its generated `timeStamp`, or copy a sample from
`deployments\imageBuild\parameters\`. Use [`Invoke-ImageBuilds.ps1`](../Invoke-ImageBuilds.ps1)
for repeat builds; see [operating guidance](../../docs/solutions/image-build/operate.md).

## Image Build documentation

- [Overview](../../docs/solutions/image-build/README.md)
- [Plan](../../docs/solutions/image-build/plan.md)
- [Deploy](../../docs/solutions/image-build/deploy.md)
- [Operate](../../docs/solutions/image-build/operate.md)
- [Monitor](../../docs/solutions/image-build/monitor.md)
- [Troubleshoot](../../docs/solutions/image-build/troubleshoot.md)
- [Reference](../../docs/solutions/image-build/reference.md)
- [VDI optimization](../../docs/solutions/image-build/reference-vdi-optimization.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../LICENSE).

**For maintainers:** See the [Image Build scripts](scripts/README.md).

**Next:** [Image Build overview](../../docs/solutions/image-build/README.md).
