[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Artifacts](artifacts.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md)

# Monitor Image Management

Check the Image Management storage outputs and diagnostics to find image-build logs and investigate
storage access. Artifact freshness automation is a separate repository-maintainer check, not an
Azure monitor deployed by this solution.

## Build logs

When build-log storage is enabled, Image Management creates the `image-customization-logs` container
and outputs its URI and account resource ID. Its lifecycle rule deletes block and append blobs
more than seven days after modification; collect evidence before it expires. Image Build must also
be configured to collect logs and use this account. See
[Image Build customization logs](../../image-build.md#customization-logs).

## Storage diagnostics

Supply `logAnalyticsWorkspaceResourceId` to configure diagnostics for each storage account this
deployment creates; an empty ID skips those diagnostic settings. See
[Azure Monitor storage insights](https://learn.microsoft.com/azure/azure-monitor/insights/storage-insights-overview)
and the [shared monitoring guide](../host-pools/monitor.md).

## Artifact automation

The repository's [artifact freshness workflow](../../../.github/workflows/monitor-artifact-freshness.yml)
checks automation failures, missing runs, review backlog, and offline publication status. It opens
or updates a tracking issue when its checks report problems; it does not verify a particular
Image Management deployment or its stored artifacts.

**Next:** [Troubleshoot](troubleshoot.md).
