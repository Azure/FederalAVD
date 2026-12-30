[FederalAVD](../../README.md) | [Customer content](../README.md)

# customer/parameters

Place your environment-specific deployment parameter files here. Each subfolder corresponds to
one deployment template.

> **Git note:** Only `README.md` and `.gitkeep` files in this tree are tracked by git.
> Parameter files are intentionally excluded to avoid committing environment-specific values
> (subscription IDs, resource group names, storage account names, etc.). See `customer/README.md`
> for details.

## Subfolder map

| Subfolder | Deployment template | Sample parameters location |
| --- | --- | --- |
| `hostpools/` | `deployments/hostpools/hostpool.bicep` | `deployments/hostpools/parameters/` |
| `imageBuild/` | `deployments/imageBuild/imageBuild.bicep` | `deployments/imageBuild/parameters/` |
| `imageManagement/` | `deployments/imageManagement/imageManagement.bicep` | `deployments/imageManagement/parameters/` |
| `sharedServices/` | `deployments/sharedServices/sharedServices.bicep` | `customer-examples/parameters/sharedServices/` |
| `automatedHostPools/` | `deployments/automatedHostPools/automatedHostPool.bicep` | `customer-examples/parameters/automatedHostPools/` |
| `networking/` | `deployments/networking/networking.bicep` | `deployments/networking/parameters/` |

## Getting started

For the first deployment, use the Template Spec portal form for each required component. The form's
dynamic fields, supported-value lookups, and validation make the parameter relationships easier to
understand than hand-editing JSON.

At **Review + create**, select **Create**. After the deployment is submitted, select **Download
template and parameters**, then rename and save the generated parameter file in the matching folder:

| Template Spec | Save the generated parameters under |
| --- | --- |
| AVD Network Spoke | `networking/<environment>.networking.parameters.json` |
| AVD Shared Services | `sharedServices/<environment>.sharedServices.parameters.json` |
| AVD Image Management | `imageManagement/<environment>.imageManagement.parameters.json` |
| AVD Custom Image | `imageBuild/<image>.imageBuild.parameters.json` |
| AVD Host Pool | `hostpools/<hostpool>.hostpool.parameters.json` |
| AVD Automated Host Pool | `automatedHostPools/<hostpool>.automatedHostPool.parameters.json` |

Remove `timeStamp` from generated Image Build files so every build receives fresh resource and
image-version identities. Other deployment templates no longer expose this parameter. Do not add
passwords, secrets, tokens, or other credentials to these files. After the
first successful UI deployment, use the saved files for repeat PowerShell, Azure CLI, or CI/CD
deployments.

See the [Quick Start first-deployment workflow](../../docs/get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms)
for Template Spec publishing and deployment order.

### Alternative: Start From a Sample Parameter File

When the Template Spec UI is unavailable, copy a sample into the matching customer folder and edit
it for the environment:

```powershell
# Image management (storage account, compute gallery, managed identity)
Copy-Item -Path "deployments\imageManagement\parameters\sample.imageManagement.parameters.json" `
          -Destination "customer\parameters\imageManagement\prod.imageManagement.parameters.json"

# Image build
Copy-Item -Path "deployments\imageBuild\parameters\sample.imageBuild.parameters.json" `
          -Destination "customer\parameters\imageBuild\win11-25h2.imageBuild.parameters.json"

# Host pool
Copy-Item -Path "deployments\hostpools\parameters\sample.hostpool.parameters.json" `
          -Destination "customer\parameters\hostpools\prod-pooled.hostpool.parameters.json"

# Networking
Copy-Item -Path "deployments\networking\parameters\sample.networking.parameters.json" `
          -Destination "customer\parameters\networking\prod.networking.parameters.json"
```

## Optional downloads file

`imageManagement/downloads.json` merges additional software downloads on top of the
auto-detected base downloads file when you run `Update-ImageArtifacts.ps1`. A ready-to-use
example covering common packages (Chrome, FSLogix, LGPO, built-in UWP apps, codec extensions,
and more) is at `customer-examples/parameters/imageManagement/downloads.json`:

```powershell
Copy-Item -Path "customer-examples\parameters\imageManagement\downloads.json" `
          -Destination "customer\parameters\imageManagement\" -Force
```

Remove or comment out entries you do not need before running the script.

## Optional VM Applications manifest

To publish selected artifact ZIPs as Azure Compute Gallery VM Applications, copy and customize the
example manifest:

```powershell
Copy-Item -Path "customer-examples\parameters\imageManagement\vmApplications.json" `
          -Destination "customer\parameters\imageManagement\" -Force
```

Validate and publish it with `deployments/Publish-VMApplications.ps1`. See the
[VM Application publishing guide](../../docs/solutions/image-management/vm-applications.md) for lifecycle command,
versioning, managed identity, and air-gapped guidance.

## Further reading

- [Parameters Reference](../../docs/reference/parameters.md)
- [Quick Start](../../docs/get-started/README.md)
- [Update-ImageArtifacts.ps1 Script Guide](../../docs/solutions/image-management/reference-artifact-script.md)
