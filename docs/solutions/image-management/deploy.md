[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Artifacts](artifacts.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md)

# Deploy Image Management

Deploy Image Management at subscription scope using the Template Spec Portal form for the first
deployment. Export its parameters for repeat deployments, or customize a sample parameter file.

## Template Spec Portal form

1. [Publish the deployment forms](../../get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms).
   Image Management is published by default; `-createImageManagement $false` omits it.
2. In Azure Portal, open **Template Specs**, select **AVD Image Management**, and select **Deploy**.
   Choose the optional storage accounts, networking, encryption, build resource group, and tags.
3. On **Review + create**, select **Create**. After submission, select **Download template and
   parameters** and save the working parameter file under `customer\parameters\imageManagement\`.

## Blue Button

Blue Button is an alternative in Azure Commercial and Government:

[![Deploy to Azure](../../images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FimageManagement.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FuiFormDefinition.json)
[![Deploy to Azure Gov](../../images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FimageManagement.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FuiFormDefinition.json)

Blue Button is unavailable in Azure Government Secret and Top Secret. Publish a Template Spec in
the target cloud and use its Portal form or a parameter-file deployment; see the
[air-gapped guide](../../plan/air-gapped-clouds.md).

## Parameter-file deployment

Copy a sample from `deployments\imageManagement\parameters\` into
`customer\parameters\imageManagement\`, or use the exported file. Set resource IDs and networking
for your environment; see [parameter files](reference.md#parameter-files).

```powershell
$deployment = New-AzSubscriptionDeployment `
  -Name "ImageManagement-$(Get-Date -Format 'yyyyMMddHHmmss')" `
  -Location '<region>' `
  -TemplateFile '.\deployments\imageManagement\imageManagement.json' `
  -TemplateParameterFile '.\customer\parameters\imageManagement\<prefix>.imageManagement.parameters.json'
```

```bash
az deployment sub create \
  --location '<region>' \
  --template-file ./deployments/imageManagement/imageManagement.json \
  --parameters @./customer/parameters/imageManagement/'<prefix>'.imageManagement.parameters.json \
  --name "ImageManagement-$(date +%Y%m%d%H%M%S)"
```

## Examples

Choose the private-endpoint sample for private access, or the service-endpoint sample with an
existing eligible subnet and restricted public access. The production sample configures
customer-managed keys and restricted access; review every value and supply an existing Key Vault.
The basic sample uses a public endpoint. A gallery-only deployment requires both storage account
options disabled; the build resource group remains independently selectable.

**Next:** [Operate](operate.md).
