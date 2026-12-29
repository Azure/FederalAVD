[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Automated Host Pools
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Automated host pools: Deploy

## FSLogix SKU availability in the Portal

Both the standard and automated host-pool Portal forms use the same Azure Files SKU availability
checks for newly deployed FSLogix storage. The checks use the session-host subscription and region,
not the AVD control-plane region. Available SKUs must match the account kind, tier, billing model,
and redundancy. Location restrictions covering the host region, or restrictions without location
values, block the SKU. Office checks resolve inherited Profile tier, billing, and redundancy first.

Redundancy selectors show only available choices. Zonal hosts default to ZRS when available;
otherwise an available SKU is selected. Invalid Office inheritance requires an explicit choice.
Loading, empty, or failed inventory cannot silently switch billing to Legacy; required selectors
and existing quota-field validation block submission.

Existing storage and Azure NetApp Files bypass these Azure Files SKU checks. Personal host pools,
available only in the standard solution, also bypass these checks.

This is a Portal preflight check, not a capacity reservation or deployment guarantee. Scripted
deployments must verify availability separately.

See also: [Standard host-pool SKU availability](../host-pools/plan.md#fslogix-sku-availability-in-the-portal).

The shared Azure Files Recovery Services vault retains the flat host-pool networking contract:
`backupPublicNetworkAccess` independently accepts Disabled (default) or Enabled. The form emits
Disabled for its separate Private choice, Enabled for Public, with independent Advanced controls.
Backup remains private by default even when Storage/Key Vault are public or restricted.
`backupPrivateEndpoint` defaults to
`deployPrivateEndpoints` and independently controls new vault endpoints. Existing vault networking remains unchanged.

The recommended first-deployment workflow is:

1. Publish the **AVD Automated Host Pool** Template Spec with `tools\New-TemplateSpecs.ps1`.
   For enterprise shared resources, also publish and deploy **AVD Shared Services** first.
2. Open **AVD Automated Host Pool** under **Template Specs** in the Azure portal and select the
  credentials Key Vault, workspace, subnet, image, availability model, storage, monitoring, and
  other optional capabilities.
3. On **Review + create**, select **Create**. After the deployment is submitted, select **Download
  template and parameters** and store the generated parameter file under
  `customer\parameters\automatedHostPools\`, which is intentionally excluded from git.
4. Use that validated parameter file for subsequent deployments. Avoid hand-authoring the first
  parameter file unless the Template Spec UI is unavailable.

Publishing a Template Spec makes its guided form available but does not deploy resources. See
[Detailed Deployment Instructions](#detailed-deployment-instructions) for the publication command,
prerequisite deployment, Blue Button fallback, and repeatable PowerShell workflow.

## Detailed Deployment Instructions

An automated host pool requires a credentials Key Vault, but the entry orchestrator can create a
shared vault through Shared Services or adopt an existing enterprise vault. The preferred path for
every first deployment is the Template Spec portal UI. Its resource pickers, conditional fields,
and validation guide the administrator to a working deployment and produce the parameter file used
for subsequent PowerShell or CI/CD deployments. Do not start a first deployment by hand-authoring
a parameter file unless the Template Spec UI is unavailable.

> **Application delivery:** Prefer Compute Gallery VM Applications for software that has meaningful
> install and remove behavior. Use Session Host Customizations for provisioning-time configuration,
> bootstrap actions, or a documented exception that cannot use the VM Application lifecycle. Bake
> software into the image when it must be ready before user logon.

## First Deployment: Template Spec Portal Forms

In the target Azure Commercial subscription, [publish the deployment forms](../../get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms), including the optional automated host-pool form and Shared Services form if needed.

Publishing makes the guided form available; it does not deploy the workload. In the Azure portal:

1. For enterprise reuse, deploy **AVD Shared Services** first and retain its output resource IDs.
   Skip this standalone deployment when no resource must preexist and no separate shared-resource
   ownership boundary is required.
2. Deploy the full **AVD Automated Host Pool** form. Enter credentials so the orchestrator can
   create the Shared Services vault, or select the existing credentials vault and other Shared
   Services resources. Automated management has no separate PoC path.
3. Select the existing subnet, image, and any optional monitoring, encryption, backup, or private
   endpoint resources.
4. On **Review + create**, select **Create**. After the deployment is submitted, select **Download
  template and parameters** and save the generated automated-host-pool parameter file under
  `customer\parameters\automatedHostPools\`; this folder is intentionally excluded from git.

**Session Desktop Friendly Name** is optional. Leave it blank in the form, omit
`desktopFriendlyName` from deployment parameters, or supply an empty string to skip the
SessionDesktop rename. A supplied name retains the 20-character limit.

The automated Template Spec is opt-in because the preview resource API is available only in Azure
Commercial. The form uses the default secret names listed in Prerequisites unless **Customize
credential secret names** is selected. Optional picker overrides submit the selected versionless
secret URI and never retrieve secret values. The deploying user needs Key Vault Reader on the
credentials vault and browser-side data-plane network access to list secret metadata. Users who
cannot reach the vault can leave the overrides disabled and use the default names.
The temporary deployment helper uses the same VM administrator credentials as
the automated session hosts. Administrator secret URI overrides must be
versionless and identify secrets in `credentialsKeyVaultResourceId`, so the
deployment can retrieve the same values for the helper.

## Blue Button (Azure Commercial Alternative)

Use this only when publishing a Template Spec is not practical. The Template Spec portal form
remains the preferred path for every first deployment because it provides a durable, versioned form
and a working parameter file for later automation.

[![Deploy to Azure](../../images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FautomatedHostPools%2FautomatedHostPool.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FautomatedHostPools%2FuiFormDefinition.json)

The button targets files on the repository's `main` branch and becomes usable after this automated
host-pool feature is merged. There is no Azure Government button because the required preview API
is available only in Azure Commercial.

## Subsequent Deployments: PowerShell or CI/CD

Use the working parameter files exported from the Template Spec forms as the inputs for repeatable
deployments. Supply credentials at deployment time; do not add them to the parameter file. The
following commands also document the direct deployment sequence for environments where the
Template Spec UI is unavailable:

```powershell
New-Item -ItemType Directory -Force customer\parameters\sharedServices | Out-Null
Copy-Item customer-examples\parameters\sharedServices\automatedHostPoolPrerequisites.sharedServices.parameters.json `
  customer\parameters\sharedServices\automated-host-pool-prerequisites.sharedServices.parameters.json

$vmAdminUserName = Read-Host 'VM administrator username' -AsSecureString
$vmAdminPassword = Read-Host 'VM administrator password' -AsSecureString
$sharedServicesDeployment = New-AzSubscriptionDeployment `
  -Name 'automated-host-pool-prerequisites' `
  -Location 'eastus' `
  -TemplateFile .\deployments\sharedServices\sharedServices.bicep `
  -TemplateParameterFile .\customer\parameters\sharedServices\automated-host-pool-prerequisites.sharedServices.parameters.json `
  -virtualMachineAdminUserName $vmAdminUserName `
  -virtualMachineAdminPassword $vmAdminPassword

$credentialsKeyVaultResourceId = $sharedServicesDeployment.Outputs.keyVaultResourceId.Value
```

To register newly deployed FSLogix Azure Files shares for snapshot backup, set
`deployFSLogixBackupVault` to `true` in the Shared Services parameters and capture its additional
outputs:

```powershell
$fslogixBackupVaultResourceId = $sharedServicesDeployment.Outputs.fslogixBackupVaultResourceId.Value
$fslogixBackupPolicyName = $sharedServicesDeployment.Outputs.fslogixBackupPolicyName.Value
```

Copy the automated host-pool starter into the ignored `customer` folder and replace all placeholder
values. Set `credentialsKeyVaultResourceId` to `$credentialsKeyVaultResourceId` in your deployment
automation, or paste that output into the customer parameter file:

```powershell
New-Item -ItemType Directory -Force customer\parameters\automatedHostPools | Out-Null
Copy-Item customer-examples\parameters\automatedHostPools\example.automatedHostPool.parameters.json `
  customer\parameters\automatedHostPools\myPool.parameters.json

New-AzSubscriptionDeployment `
  -Location eastus `
  -TemplateFile .\deployments\automatedHostPools\automatedHostPool.json `
  -TemplateParameterFile .\customer\parameters\automatedHostPools\myPool.parameters.json `
  -credentialsKeyVaultResourceId $credentialsKeyVaultResourceId `
  -existingFilesBackupVaultResourceId $fslogixBackupVaultResourceId `
  -existingFilesBackupPolicyName $fslogixBackupPolicyName `
  -Verbose
```

Omit the two backup parameters when the Shared Services Recovery Services vault is not deployed. Backup
registration applies only to newly deployed Azure Files storage; existing storage selected for
FSLogix configuration is not modified by this deployment.

On **Operations and Monitoring**, the Portal defaults backup on for newly deployed FSLogix Azure
Files Profile shares. Clear the checkbox to opt out. Office shares are excluded; existing storage
and Azure NetApp Files need separate backup. Backup enables storage account key access and can
incur costs. Choose a new vault and policy or select an existing vault and policy. The existing
vault configuration and policy are not changed. Direct template deployments still default backup off.

The Template Spec form and direct deployment expose the same resource selections. Network
selection is limited to the virtual network and subnet so subnet-level NSG configuration remains
authoritative. Both methods can create or select a shared Recovery Services vault and identify its
Azure Files snapshot backup policy.

Azure Files share soft delete and Azure Backup retention are separate. Soft delete retains an
accidentally deleted share for 14 days by default. The shared snapshot policy retains scheduled
recovery points according to `fslogixBackupRetentionDays`, which defaults to 30 days. Because the
current policy uses snapshot-tier backup, recovery-point data remains in the source storage account;
backup retention does not extend the period in which a deleted share can be undeleted.

The Template Spec form and entry template default newly deployed FSLogix storage to **Azure Files
Premium**. Direct deployments can select another supported service and SKU with the
`fslogixStorageService` parameter.

**Next:** [Operate](operate.md).
