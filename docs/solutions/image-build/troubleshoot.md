[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Image Build

Use deployment errors and build logs to isolate image build failures.

## Troubleshooting

- **Artifact execution or storage 403:** check Run Command output and blob data roles; see [Storage Blob Data Access Fails with 403](../../troubleshoot/README.md#storage-blob-data-access-fails-with-403) and [image-build logs](../../troubleshoot/README.md#image-build-logs).
- **Windows Update failure:** confirm `updateService`/WSUS reachability and inspect build logs; see [Image Build troubleshooting](../../troubleshoot/README.md#image-build-troubleshooting).
- **Image not visible in a host region:** inspect gallery version replication and `imageVersionTargetRegions` status; see [Image Build troubleshooting](../../troubleshoot/README.md#image-build-troubleshooting).
- **Stale version or CMK failure:** see [timestamp troubleshooting](../../troubleshoot/README.md#timestamp-in-parameter-file-causes-stale-image-versions) and [CMK troubleshooting](../../troubleshoot/README.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services).

See [central troubleshooting](../../troubleshoot/README.md) for additional deployment issues.

**Next:** [Reference](reference.md).
