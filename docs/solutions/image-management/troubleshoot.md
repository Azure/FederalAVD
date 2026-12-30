[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md) · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)

# Troubleshoot Image Management

Use these checks for Image Management storage and gallery failures before retrying a deployment or
artifact upload. See [central troubleshooting](../../troubleshoot/README.md) for related deployment
and Image Build failures.

## Storage access

- **403 on upload:** Verify the uploading identity has Storage Blob Data Contributor on the
  artifacts account, then check the selected network rules and source network.
- **Private endpoint does not resolve:** Verify the Blob private DNS zone is linked to the client
  VNet and resolve the account's cloud-appropriate Blob hostname from the client.
- **Service endpoint does not work:** Verify the existing subnet has an eligible Storage service
  endpoint, is listed in `storageServiceEndpointSubnetResourceIds`, and has outbound connectivity.
  The Image Management deployment does not enable the subnet endpoint.

## Gallery and encryption

Image definitions are created by Image Build, not by Image Management. Verify the gallery output,
region access, quota, and image-build deployment errors when a definition or version fails.
Image Management does not create a remote gallery; verify the target gallery and replication
settings in Image Build.

For a customer-managed-key failure, confirm the existing vault, permissions, and required key
settings. The Confidential VM key release policy is immutable; creating an already-existing
Confidential VM key with this option enabled can fail. See
[CMK deployment troubleshooting](../../troubleshoot/README.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services).

## Artifacts

- ZIP entry script is missing, nested, or duplicated: verify the archive root and leave exactly one root `.ps1`.
- The script cannot find a payload: resolve it relative to `$PSScriptRoot` and confirm it was packaged.
- Parameters are missing or an installer fails: check the argument format and accepted exit-code list.
- Upload returns 403: verify `Storage Blob Data Contributor` on artifact storage.
- Review runner and Run Command logs using [artifact troubleshooting](../../troubleshoot/README.md#artifacts).

## Artifact updater

### Storage access denied (403)

- Verify **Storage Blob Data Contributor** is assigned to your Entra identity on the storage account (not just at subscription/RG level)
- Confirm the storage account has not disabled public network access without a private endpoint or service endpoint configured for your client

### Download failures

- Check internet connectivity from the machine running the script
- Verify URLs in the downloads parameter file are still valid
- On high, use `-CustomerDownloadsMode None` to keep public customer entries out of the download phase. If base endpoints are unreachable, obtain the required target-cloud files through approved internal distribution before using `-SkipDownloadingNewSources`. Do not replace them with public low-side outputs. See the [Air-Gapped Cloud Guide](../../plan/air-gapped-clouds.md).

### Parameter file not found

- The base downloads files are in `deployments/shared/data/` and are included with the repository — they should always be present
- If you expect optional downloads to be merged, verify `customer/parameters/imageManagement/downloads.json` exists and contains valid JSON

**Next:** [Reference](reference.md).
