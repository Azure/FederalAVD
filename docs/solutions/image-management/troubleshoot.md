[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md) · [Artifacts](artifacts.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md)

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

**Next:** [Reference](reference.md).
