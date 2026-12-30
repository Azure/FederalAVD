[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Run Commands on VMs
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Run Commands on VMs reference

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `vmNames` | array | Empty | None specified | The names of the virtual machines on which to run the scripts. Leave empty when using vmPrefix/vmStartIndex/vmEndIndex. |
| `vmPrefix` | string | Empty | None specified | VM name prefix for generating names from a pattern (e.g. "avd-vm-"). When set, vmStartIndex, vmEndIndex, and vmIndexPadding build the VM names list. |
| `vmStartIndex` | int | 0 | None specified | Start index for VM name pattern generation (inclusive). |
| `vmEndIndex` | int | 0 | None specified | End index for VM name pattern generation (inclusive). |
| `vmIndexPadding` | int | 2 | None specified | Number of digits for index padding (e.g. 2 produces "01", 3 produces "001"). |
| `scripts` | array | Empty | None specified | An array of objects that define the scripts to run. Each object must contain a "name" and "blobNameOrUri" property. |
| `logsStorageAccountName` | string | Empty | None specified | The name of the storage account where the logs will be stored. |
| `logsContainerName` | string | Empty | None specified | The name of the container in the storage account where the logs will be stored. |
| `logsUserAssignedIdentityResourceId` | string | Empty | None specified | The resource ID of the user-assigned identity to use for logging. |
| `scriptsStorageAccountName` | string | Empty | None specified | The name of the storage account where the scripts are stored. |
| `scriptsContainerName` | string | Empty | None specified | The name of the container in the storage account where the scripts are stored. |
| `scriptsUserAssignedIdentityResourceId` | string | Empty | None specified | The resource ID of the user-assigned identity to use for running the scripts. |
| `runCommandName` | string | Empty | None specified | The name of the run command to execute. |
| `scriptContent` | string | Empty | None specified | The content of the script to run. |
| `scriptUri` | string | Empty | None specified | The URI of the script to run. |
| `timeoutInSeconds` | int | 5400 seconds | None specified | The timeout in seconds for the script execution. Default is 5400 (90 minutes). |
| `parameters` | array | Empty | None specified | The parameters to pass to the script. |
| `protectedParameter` | object | Empty | Secure object | The name and value of the protected parameter to pass to the script. |
| `timeStamp` | string | Generated at deployment | None specified | Do Not Update. Used to name deployments and logs. |

## Outputs

The template has no outputs.

**Next:** [Overview](README.md)
