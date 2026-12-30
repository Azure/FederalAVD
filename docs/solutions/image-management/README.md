[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)

# Image Management

Deploy Image Management to provide a Compute Gallery and optional storage and identity resources
for custom images and artifacts. Use it before Image Build when those resources do not already
exist, or deploy the gallery without the optional storage accounts.

The subscription-scoped deployment creates a gallery and its resource group. By default it also
creates an artifacts storage account and container, a build-log storage account and container, a
user-assigned identity, and a persistent Image Build resource group. You can independently disable
the storage accounts and build resource group. Private endpoints, storage diagnostics, and
customer-managed encryption are optional.

Run [Update-ImageArtifacts.ps1](reference-artifact-script.md) to package and upload artifacts,
then provide the relevant outputs to [Image Build](../image-build/README.md). The gallery stores image
definitions and versions created by image builds; this deployment does not create a remote gallery.
For Azure Compute Gallery concepts, see [Microsoft Learn](https://learn.microsoft.com/azure/virtual-machines/azure-compute-gallery).

## In this guide

- Overview - Image Management resources and deployment sequence.
- [Plan](plan.md) - Permissions, networking, encryption, and costs.
- [Deploy](deploy.md) - Portal and parameter-file deployment.
- [Operate](operate.md) - Refresh artifacts and hand off outputs.
- [Monitor](monitor.md) - Build logs and storage diagnostics.
- [Troubleshoot](troubleshoot.md) - Storage and gallery checks.
- [Reference](reference.md) - Parameters and outputs.
- [Artifacts](artifacts.md) - Package, upload, and use customizations.
- [VM Applications](vm-applications.md) - Publish and assign independently versioned applications.
- [Artifact script](reference-artifact-script.md) - Run the updater and select its parameters.
- [Artifact downloads](reference-artifact-downloads.md) - Configure software download sources.
- [Artifact staging](reference-artifact-staging.md) - Place and package pre-staged artifacts.
- [Artifact contract](reference-artifact-contract.md) - Runner arguments, execution, and offline handoff.
- [Artifact authoring](reference-artifact-authoring.md) - Maintainer guidance for bundled snapshots.
- [Artifact helpers](reference-artifact-helpers.md) - Maintainer guidance for reusable application scripts.

**Next:** [Plan](plan.md).
