[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Add-Ons**](add-ons/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](solutions/image-build/README.md) | [**Artifacts**](solutions/image-management/artifacts.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

# Storage Quota Manager Add-On

> **Note:** For complete deployment instructions, parameter reference, architecture details, and troubleshooting, see the **[Storage Quota Manager Add-On Documentation](../deployments/add-ons/storageQuotaManager/README.md)**.

## Overview

The FSLogix Storage Quota Manager is a timer-triggered PowerShell Function App that monitors supported Azure Files SMB shares and adjusts capacity quotas. It uses the same shared infrastructure framework as Session Host Replacer (SHR), including hosting, naming, identity, networking, encryption, and monitoring options.

**Key Features:**

- **Tiered auto-scaling**: Small shares (< 500 GB) grow by 100 GB; large shares grow by 500 GB — triggered when remaining free space crosses the threshold
- **Multiple resource groups**: Explicit array of equal target RG IDs, including other subscriptions in the same tenant/cloud; discovers supported SMB shares in each group
- **Shared Function App framework**: New or existing App Service Plan, zone redundancy, region-supported PowerShell worker, private endpoints, runtime storage CMK and Application Insights
- **Managed identity and role choice**: Default least-privilege custom role, Storage Account Contributor, or an existing custom role, assigned per target RG; no Graph permissions needed
- **Deployed quota/usage workbook**: Account capacity charts, hourly trends, resource-group/account selectors, share details and scan health; queries only the selected Log Analytics workspace
- **Configurable schedule**: Default every 15 minutes; the form provides frequency, hours, days and minute offset, and Bicep accepts custom six-field NCRONTAB
- **Cloud-aware**: Embedded code and the cloud's ARM endpoint; verify Functions, worker, SKU and API availability in each cloud before deployment

## Prerequisites

- Existing Function App resource group in the deployment subscription and a compatible Windows App Service Plan, or permission to create a plan
- One or more resource groups containing supported Azure Files SMB shares
- For default private networking: delegated outbound integration subnet, separate private endpoint subnet, and Blob/websites DNS resolution; Table Storage is not used
- Permission to perform subscription-scoped deployment and resource-group-scoped resource/RBAC writes

## Deployment

### Template Spec Portal Form (First Deployment)

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -ResourceGroupName '<operations-resource-group>' `
  -Location 'eastus2' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $true
```

In the Azure portal, open **Template Specs**, select **Azure Files Premium Quota Manager**, and
choose **Deploy**. On **Review + create**, select **Create**. After the deployment is submitted,
select **Download template and parameters** and retain the working parameter file for subsequent
PowerShell or CI/CD deployments.

### Blue Button (Azure Commercial / Government Alternative)

[![Deploy to Azure](images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json) [![Deploy to Azure Gov](images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json)

### PowerShell (Subsequent Deployments)

```powershell
New-AzSubscriptionDeployment `
  -Location 'eastus2' `
  -TemplateFile '.\deployments\add-ons\storageQuotaManager\main.json' `
  -TemplateParameterFile '.\customer\parameters\storageQuotaManager.parameters.json'
```

Use the working parameter file exported from the Template Spec form. Create selected resource
groups before deployment. See the add-on guide for the full parameter reference.

## Workbook

When a Log Analytics workspace is selected, the workbook is deployed by default in the **Function
App resource group**. Open the deployment's `workbookUrl` output or find **Storage Quota Manager -
Quota and Usage (Function App name)** under **Azure Monitor > Workbooks**. Select a configured
resource group, then an observed account to drill into share capacity and quota changes.
The workspace is the sole telemetry query scope; Application Insights is used only as a row filter.

Operators need Reader access to the workbook and Log Analytics Reader access to the workspace.
Observations are approximate and can be stale or incomplete; absent telemetry is not zero usage.
See the [workbook guide](../deployments/add-ons/storageQuotaManager/README.md#deployed-workbook).

## Key Parameters

| Parameter | Default | Description |
| --- | --- | --- |
| `storageResourceGroupIds` | _(required)_ | Array of 1-20 target RG IDs; no primary group |
| `functionAppResourceGroupName` | _(required)_ | Independent existing hosting RG in the deployment subscription |
| `existingStorageQuotaManagerRoleDefinitionId` | `''` | Empty creates the minimal custom role; otherwise reuse a built-in GUID or full custom-role ID |
| `timerSchedule` | `0 */15 * * * *` | Six-field NCRONTAB schedule in UTC |
| `existingAppServicePlanResourceId` | `''` | Adopt a compatible Windows plan in the Function App region |
| `infrastructureNetworkingConfig` | `{}` | SHR's runtime-storage and inbound app networking; private by default |
| `functionAppDelegatedSubnetResourceId` | `''` | Outbound integration subnet required for private or subnet-restricted runtime storage |
| `privateEndpointSubnetResourceIds` | `{}` | Independent `storage` and `functionApp` subnet IDs, separate from outbound integration |
| `storageQuotaManagerUserAssignedIdentityResourceId` | `''` | Optional same-region app identity; empty uses system-assigned identity |
| `logAnalyticsWorkspaceResourceId` | `''` | Application Insights workspace |
| `deployWorkbook` | `true` | Deploy the workbook in the hosting RG when a workspace is selected |
| `enableDetailedLogging` | `true` | Per-share quota/usage snapshots; requires a workspace for workbook retention |

## Zero Trust Alignment

The form matches [SHR connectivity](../deployments/add-ons/storageQuotaManager/README.md#connectivity-form):
independent app public inbound access, app private endpoints, outbound integration, and runtime
Storage connectivity. Turning outbound integration Off limits Storage to Public and suppresses
stale Storage endpoint and DNS selections. Export a new parameter file for the updated contract;
the previous networking parameter and `sharedResources` endpoint key are not supported.

| Control | Implementation |
| --- | --- |
| Private connectivity by default | Independent runtime-storage and app private endpoints; public access disabled |
| No stored credentials | System-assigned or user-assigned managed identity; identity-based runtime storage |
| Least-privilege RBAC | Four explicit management actions, assigned separately on each target RG; runtime Blob rights are separate |
| Execution telemetry | Optional workspace-based Application Insights and AMPLS |

Quota operations use ARM only, but the Function App host uses separate runtime storage. Private
runtime storage requires outbound integration and DNS even though quota updates do not access
share contents. The shared module grants runtime Blob Data Owner separately from target-storage
permissions. See the [architecture rationale](plan/architecture.md#storage-quota-manager-function-app).

Use explicit targets rather than subscription-wide discovery/access. Create separate, nonoverlapping
deployments for different tenants/clouds, operational boundaries or scaling policies. RG failures
are isolated, but the invocation reports failure after checking remaining groups. Large inventories
should be partitioned to stay within the ten-minute timeout. See
[multi-RG guidance](../deployments/add-ons/storageQuotaManager/README.md#multiple-resource-groups).

The custom role does not allow account keys or file-data access. Azure `shares/write` can still
create shares or change other share properties; the script enforces capacity-only PATCH behavior.
See [role permissions and caveats](../deployments/add-ons/storageQuotaManager/README.md#quota-management-role).

For workbook queries and the versioned event contract, see
[structured telemetry](../deployments/add-ons/storageQuotaManager/README.md#structured-telemetry).
Use full resource IDs and show observation age: reported usage is approximate and not live account
capacity, and missing/partial inventory is not zero usage. No workbook resource is deployed yet.

## Redeployment

Redeploy the Function App using the exported parameter file. Changes to roles or targets do not
automatically remove existing role assignments; manage those separately through your approved
operator process.

For full details see the [add-on README](../deployments/add-ons/storageQuotaManager/README.md).
