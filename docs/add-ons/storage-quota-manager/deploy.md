[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Storage Quota Manager

Publish with `New-TemplateSpecs.ps1`: `-CreateAddOns $true` is the default and
`-AddOns 'storage-quota-manager'` narrows the add-on selection. For restricted
environments, see [air-gapped deployment](plan.md#air-gapped-deployment).

## Deployment methods

### Template Spec Portal Form (First Deployment)

From the repository root, publish the add-on Template Specs:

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
deployments.

### Blue Button (Azure Commercial / Government Alternative)

Click the button for your target cloud to open the deployment UI in Azure Portal:

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json) [![Deploy to Azure Gov](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FstorageQuotaManager%2FuiFormDefinition.json)

> Blue Button is unavailable in air-gapped clouds. Use the Template Spec form above and see
> [Air-Gapped Deployment](plan.md#air-gapped-deployment) for artifact staging requirements.

### Azure CLI (Subsequent Deployments)

```bash
az deployment sub create \
  --location usgovvirginia \
  --template-file deployments/add-ons/storageQuotaManager/main.json \
  --parameters @customer/parameters/storageQuotaManager.parameters.json
```

### Azure PowerShell (Subsequent Deployments)

```powershell
New-AzSubscriptionDeployment `
  -Location 'usgovvirginia' `
  -TemplateFile '.\deployments\add-ons\storageQuotaManager\main.json' `
  -TemplateParameterFile '.\customer\parameters\storageQuotaManager.parameters.json'
```

Both commands use the working parameter file exported from the Template Spec form. Create the
selected Function App and new-plan resource groups before deployment. The Function App resource
group is in the deployment subscription; target storage resource groups may be in other
subscriptions in the same tenant and cloud.

## Complete the form

### Deployment Form

**Deployment Basics** selects the deployment subscription, then the **Storage Quota Manager
Resource Group** for the Function App and its supporting resources, followed by its region.
**Storage Quotas** starts with the monitored **Storage Resource Groups**, then configures
quota-management permissions, schedule, and identity. The deployment group and monitored
groups remain independent.

### Connectivity Form

SQM uses the same connectivity flow and output contract as SHR, except SQM omits Table DNS.
The dedicated **Networking** page follows **Infrastructure**, separating network access from
Storage encryption. It starts with **Enable public access** (unchecked) and **Enable virtual
network integration** (checked), followed by **Virtual Network**, **Inbound Access**,
**Outbound Access**, and **Connected Storage Network Access** sections. Binary settings use
checkboxes; scope and Storage access choices use descriptive dropdowns.
Function App public inbound access defaults to Off. When On, select operator subnets under
**Inbound Access** with existing Microsoft.Web
service endpoints or all networks; app private endpoints are disabled without changing outbound
integration or runtime Storage. Storage and app private endpoints have independent subnet and
DNS selections within one shared placement VNet.

One top-level virtual network integration checkbox controls outbound integration. There is no
second outbound toggle. The Virtual Network and Outbound Access sections appear when it is On.
Select one same-region VNet for the delegated outbound subnet
and all app and runtime Storage private endpoints. Service-endpoint allowlists remain
subscription-wide and can include approved sources from other VNets; response transforms do
not eliminate API paging, so incomplete-inventory warnings remain.
When On, runtime Storage offers Public,
Public restricted (service endpoints), or Private (private endpoints). Restricted Storage must
include the outbound subnet with a compatible Storage service endpoint. When Off, Storage is
Public and stale Storage endpoint, DNS, and subnet selections are suppressed. App private
endpoint placement and DNS are also suppressed while integration is Off. Routine app access
guidance is in tooltips and required dropdown validation replaces duplicate empty-selection
messages. IP/CIDR and mixed
advanced policies are configured through parameter files, as in SHR.

Parameter files must use `infrastructureNetworkingConfig` and the `storage`/`functionApp`
private endpoint subnet keys. The previous networking parameter and `sharedResources` key are
not supported; export a new parameter file from the updated Template Spec form.

The form preserves SHR's multi-select label defaults and user-confirmed checkbox defaults.
The published Form View schema rejects these documented/runtime-supported shapes. Schema checks
of an in-memory copy normalized only for those limitations pass; the deployment form retains
its defaults. Static checks do not prove live Portal rendering or deployment acceptance.

**Next:** [Operate](operate.md)
