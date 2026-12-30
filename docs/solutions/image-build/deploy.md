[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Image Build

Use the guided Template Spec to deploy an image build and save its parameters.

## Build with the portal form

For a first deployment, [publish the guided Template Spec forms](../../get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms).

In Azure Portal, open **Template Specs**, select **AVD Custom Image**, and choose **Deploy**. After deployment, select **Download template and parameters**. Save the exported parameter file under `customer/parameters/imageBuild/`; remove the generated `timeStamp` parameter before reuse or later builds will reuse the same version timestamp.

If Template Specs are unavailable, copy a sample from `deployments/imageBuild/parameters/` into the customer folder before editing; repository updates overwrite shared samples. The Blue Button is an alternative for connected clouds but is unavailable in air-gapped clouds; use Template Specs or PowerShell there. For connected clouds, use [Deploy to Azure](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FimageBuild.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FuiFormDefinition.json) or [Deploy to Azure Government](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FimageBuild.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FuiFormDefinition.json).

## Usage examples

Copy and customize the [minimal](../../../deployments/imageBuild/parameters/sample-minimal.imageBuild.parameters.json), [Microsoft 365 Government](../../../deployments/imageBuild/parameters/sample-m365-govcloud.imageBuild.parameters.json), or [Microsoft 365 Commercial](../../../deployments/imageBuild/parameters/sample-m365-commercial.imageBuild.parameters.json) parameter file. See [Operate](operate.md#rebuild-with-powershell-or-azure-cli) for subscription-scope PowerShell and Azure CLI deployments.

**Next:** [Operate](operate.md).
