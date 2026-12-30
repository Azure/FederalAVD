[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Shared Services

Use the Template Spec form for a first deployment and retain its exported parameters for repeat
deployments. The template is subscription-scoped.

## Publish and deploy the form

The Shared Services form is not published by default. From the repository root, preview and publish:

```powershell
.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createSharedServices $true -WhatIf
.\tools\New-TemplateSpecs.ps1 -Location '<region>' -createSharedServices $true
```

In **Template Specs**, select **AVD Shared Services** and choose **Deploy**. Download the template
and parameters after submission; save customer parameters under `customer\parameters\sharedServices\`.
Publishing does not deploy Shared Services. Republish after template or form changes.

For Azure Government Secret and Top Secret, publish in the target cloud or use an approved
parameter-file deployment; see [air-gapped clouds](../../plan/air-gapped-clouds.md). Blue Button
is available for Azure Commercial and Government:
[Commercial](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FsharedServices.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FuiFormDefinition.json)
and [Government](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FsharedServices.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FuiFormDefinition.json).

## Form choices

**Operations Resources** groups the new Key Vault, credentials, Backup, and their networking;
**Monitoring** groups workspace and AMPLS settings; **AVD Control Plane** owns shared/global
workspaces and independent endpoint subnets and DNS. One Premium vault is selected by default;
Backup, monitoring, and workspace management are opt-in. Select existing credentials or encryption
vaults directly in consumers, not this form.

The Key Vault defaults to Private connectivity. Restricted public connectivity accepts IP/CIDR
rules, eligible existing Key Vault service-endpoint subnets, or both; without an IP rule the
form requires a subnet. Unrestricted public connectivity is a last resort. Advanced configuration
independently selects the endpoint and public-access mode. The searchable multi-select lists
eligible subnets in the workload subscription across regions, sorted by VNet name. Options show
VNet, subnet, resource group, and parent VNet region; no subnet is selected automatically. Loading
and partial inventories are reported. Use parameter files for subnets outside the workload
subscription or beyond the inventory pages. The form never enables service endpoints, modifies
subnets, or implicitly authorizes the endpoint subnet in the Key Vault firewall.

Backup offers independent Private or Public connectivity and Advanced configuration. Shared
endpoint placement contains one VNet/subnet selection, one DNS subscription selector, and the
applicable Key Vault and Backup DNS zones. It appears when either vault needs an endpoint,
including Backup-only deployments.
The Backup DNS selectors are required when its endpoint and Backup DNS integration are enabled,
even if Key Vault DNS integration is off. DNS selectors dynamically choose available matching
zones; review the target-cloud selection. Feed/global-feed placement is independent.

New monitoring defaults to AMPLS attachment; select an existing AMPLS ID when attachment is on,
or clear the choice for public monitoring. New AVD workspaces default to managed private feed
endpoints and public access Disabled; update mode keeps feed management opt-in. Form outputs
normalize unset optional credentials and selectors to `''`, and empty allowlists to `[]`;
placeholder labels are never submitted. Required inputs still block submission or fail deployment
validation, and subnet-only restrictions do not require an IP-grid row. Direct-template defaults
are in the [reference](reference.md); see also the
[common Portal connectivity model](../../reference/parameters.md#secure-first-portal-connectivity).

## Parameter files

Export the form parameters, or copy the
[automated-host-pool prerequisite example](../../../customer-examples/parameters/sharedServices/automatedHostPoolPrerequisites.sharedServices.parameters.json)
into `customer\parameters\sharedServices\` before customizing it. Supply credentials securely,
not in committed parameter files or shell history:

```powershell
$vmAdminUserName = Read-Host 'VM administrator username' -AsSecureString
$vmAdminPassword = Read-Host 'VM administrator password' -AsSecureString
New-AzSubscriptionDeployment `
  -Name '<deployment-name>' -Location '<region>' `
  -TemplateFile '.\deployments\sharedServices\sharedServices.json' `
  -TemplateParameterFile '.\customer\parameters\sharedServices\<parameters>.json' `
  -virtualMachineAdminUserName $vmAdminUserName -virtualMachineAdminPassword $vmAdminPassword
```

Azure CLI can deploy the same parameter file; supply any secrets from an approved secure source:

```powershell
az deployment sub create --name '<deployment-name>' --location '<region>' `
  --template-file '.\deployments\sharedServices\sharedServices.json' `
  --parameters '@customer/parameters/sharedServices/<parameters>.json'
```

**Next:** [Operate Shared Services](operate.md).
