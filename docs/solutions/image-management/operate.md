[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Artifacts](artifacts.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md)

# Operate Image Management

Use the Image Management outputs to refresh artifacts and provide resources to Image Build.
Redeploy changes with your exported or reviewed parameter file at subscription scope.

## Refresh artifacts

When artifacts storage is enabled, use the `artifactsStorageAccountResourceId` deployment output
with the updater. The uploading identity needs Storage Blob Data Contributor.

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
  -StorageAccountResourceId '<artifacts-storage-account-resource-id>'
```

See the [artifacts guide](artifacts.md) for package construction and usage, and the
[updater guide](../../update-image-artifacts.md) for download, packaging, customer content,
and air-gapped options. Do not run this upload against an empty storage-account output.

## Hand off to Image Build

Save `computeGalleryResourceId` and, when created, `artifactsBlobContainerUrl`,
`managedIdentityResourceId`, `buildLogsStorageAccountResourceId`, and
`imageBuildResourceGroupResourceId`. Pass the artifact URL as `artifactsContainerUri`, the log
account ID as `logStorageAccountResourceId`, and the build resource group ID as
`imageBuildResourceGroupId`. Pass the gallery ID as `computeGalleryResourceId` and the identity ID
as `userAssignedIdentityResourceId`. Pass the standard or Confidential VM disk encryption set
output to the corresponding Image Build parameter when applicable.

See the [Image Build guide](../../image-build.md) and [output reference](reference.md#outputs).
Image Management does not create a remote gallery; configure image distribution in Image Build.
For a repeat deployment, use the [subscription-scope parameter-file workflow](deploy.md#parameter-file-deployment).

**Next:** [Monitor](monitor.md).
