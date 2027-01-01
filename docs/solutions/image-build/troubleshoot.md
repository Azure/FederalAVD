[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Image Build

Use deployment errors and build logs to isolate image build failures.

## Troubleshooting

- **Storage 403:** see [Storage Blob Data Access Fails with 403](../../troubleshoot/deployment-permissions.md#storage-blob-data-access-fails-with-403).
- **CMK failure:** see [CMK troubleshooting](../../troubleshoot/deployment.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services).

See [central troubleshooting](../../troubleshoot/README.md) for additional deployment issues.

## timeStamp in Parameter File Causes Stale Image Versions

### Symptom

A new image build runs but the resulting image gallery version or temporary build resource name reuses a value from a previous run. Subsequent builds may fail with a naming conflict, or image versions are not auto-incremented as expected.

### Problem

The Image Build `timeStamp` parameter is intentionally excluded from example parameter files - it is generated fresh on every build by the calling script or at deploy time. If you export an Image Build parameter file from a Template Spec UI deployment or ARM deployment history, the exported file includes the `timeStamp` value used for that run. Saving and reusing that file causes every subsequent build to supply the same fixed timestamp. Only Image Build exposes this parameter.

### Solution

After generating or exporting an Image Build parameter file, **remove the `timeStamp` entry** before saving it for reuse:

1. Open the parameter file in a text editor.
2. Delete the line that contains `"timeStamp"` (and its associated `"value"` pair).
3. Save the file. On the next deployment the value will be auto-generated.

```json
// Remove this block from your saved parameters file:
"timeStamp": {
    "value": "2026.0210.1435"
}
```

---

## Image Build Troubleshooting

### Build fails during artifact execution

Check the artifact PowerShell script for errors, verify the build identity has Storage Blob Data Reader on artifact storage, and inspect the image VM's Run Command output. Test the artifact on a disposable VM before rebuilding the image. See [Storage Blob Data Access Fails with 403](../../troubleshoot/deployment-permissions.md#storage-blob-data-access-fails-with-403) for data-plane role requirements.

### Windows Update times out or fails

Check that the configured update source is reachable from the build subnet and that `updateService` and, when selected, `wsusServer` are correct. Reduce the selected update scope at the source, start from a more recent marketplace image, or set `installUpdates` to `false` and manage updates separately. Inspect Run Command output and collected logs before retrying.

### Image is not available in a target region

Confirm `imageVersionTargetRegions` includes the intended region, then inspect the Compute Gallery version's replication status and wait for replication to complete. Confirm the region's replica count is sufficient for the deployment.

### Image Build logs

For steps configured with output logging, if `collectCustomizationLogs` is enabled, each build step's Run Command output is written to the configured existing blob container; the error stream is not uploaded. The selected user-assigned identity requires Storage Blob Data Contributor on log storage. Image Management can provision the storage and grant the role when `deployBuildLogsStorageAccount = true`.

```powershell
# Set this to the log storage account resource ID.
$logStorageAccountId = '/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Storage/storageAccounts/<name>'
$parts = $logStorageAccountId.Split('/')
$storageAccount = Get-AzStorageAccount -ResourceGroupName $parts[4] -Name $parts[8]
$ctx = $storageAccount.Context

# List log names in the configured container.
Get-AzStorageBlob -Container 'image-customization-logs' -Context $ctx |
    Select-Object Name, LastModified, Length

# Download a specific log after replacing the VM, artifact, and timestamp values.
Get-AzStorageBlob -Container 'image-customization-logs' `
    -Blob '<build-vm-name>-<artifact-name>-<timestamp>.log' -Context $ctx |
    Get-AzStorageBlobContent -Destination '.'

# View one blob's content directly.
$blob = Get-AzStorageBlob -Container 'image-customization-logs' `
    -Blob '<build-vm-name>-FSLogix-<timestamp>.log' -Context $ctx
$blob.ICloudBlob.DownloadText()
```

To inspect guest Run Commands, select the build VM in Azure Portal and open **Run Commands**, or query it with Az PowerShell:

```powershell
$buildResourceGroup = '<build-resource-group>'
$buildVm = Get-AzVM -ResourceGroupName $buildResourceGroup -Name '<build-vm-name>'
Get-AzVMRunCommand -ResourceGroupName $buildResourceGroup -VMName $buildVm.Name
```

For artifact download activity, enable diagnostic logs on artifact storage and review blob access events alongside the VM Run Command output.

---

**Next:** [Reference](reference.md).
