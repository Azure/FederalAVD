[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Image Build

Validate image versions and rebuild them as software and security requirements change.

## After the build

### Gallery version and replication

1. Confirm the subscription deployment succeeded and the new image version appears under the expected Compute Gallery image definition.
2. Check publishing and regional replication status. Wait for replication to complete in every host-pool region before selecting the image.
3. Keep the image-version number with the build record. Builds targeting one definition must use distinct version numbers.

### Use the image in a host pool

Set host-pool `customImageResourceId` to a Compute Gallery image definition ID to use its latest version, or to an image-version ID such as `.../versions/1.0.0` to pin that version:

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "customImageResourceId": {
      "value": "/subscriptions/<subscription-id>/resourceGroups/<gallery-resource-group>/providers/Microsoft.Compute/galleries/<gallery-name>/images/win11-25h2-avd"
    }
  }
}
```

A definition ID uses the newest version that is not marked **Exclude from latest**. Prefer the definition ID over `/versions/latest`: Session Host Replacer normalizes `/versions/latest` to the image definition and applies the same exclusion, replication, and rollout checks.

## Rebuild with PowerShell or Azure CLI

### Invoke-ImageBuilds.ps1

The [`deployments/Invoke-ImageBuilds.ps1`](../../../deployments/Invoke-ImageBuilds.ps1) helper resolves its template and customer paths relative to the script and can run from any working directory. Examples are from the repository root:

```powershell
Connect-AzAccount -Environment AzureUSGovernment
Set-AzContext -Subscription '<subscription-id>'
.\deployments\Invoke-ImageBuilds.ps1 -Location 'usgovvirginia' -ParameterFilePrefixes @('demo.imageBuild')
.\deployments\Invoke-ImageBuilds.ps1 -Location 'usgovvirginia' -ParameterFilePrefixes @('dev.imageBuild', 'test.imageBuild')
```

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| **Location** | String | Yes | Subscription deployment location; build compute uses the subnet's region. |
| **ParameterFilePrefixes** | Array | No | Names before `.parameters.json`; defaults to empty, so provide at least one prefix. |
| **CustomerRootPath** | String | No | Customer root path; defaults to the repository's `customer` directory. |

The helper checks the customer directory, then `deployments/imageBuild/parameters/`. Set the Azure subscription in the current context before running it. Distinct prefixes are recommended for concurrent launches.

### Direct Azure PowerShell or Azure CLI deployment

Run from the repository root with an exported parameter file:

```powershell
New-AzSubscriptionDeployment `
  -Location 'usgovvirginia' `
  -TemplateFile '.\deployments\imageBuild\imageBuild.json' `
  -TemplateParameterFile '.\customer\parameters\imageBuild\<prefix>.imageBuild.parameters.json' `
  -Name "<deployment-name>"
```

```bash
az deployment sub create \
  --location usgovvirginia \
  --template-file ./deployments/imageBuild/imageBuild.json \
  --parameters @./customer/parameters/imageBuild/'<prefix>'.imageBuild.parameters.json \
  --name '<deployment-name>'
```

Follow the [monthly image release process](../../operate/monthly-image-release.md) and validate new images with the [Image Validation add-on](../../../deployments/add-ons/imageValidation/README.md).

Use distinct image-version numbers for concurrent builds. For automated releases, run the same
subscription deployment with an approved parameter file and identity; see
[automation pipelines](../../operate/automation-pipelines.md). Set `imageVersionEOLinDays` when
the image version needs an end-of-life date, and manage retirement through your release process.

**Next:** [Monitor](monitor.md).
