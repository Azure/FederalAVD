# AVD Shared Services Deployment

> **Related guides:** [Quick Start](../../docs/quick-start.md#path-c--build-and-customize) |
> [Automation](../../docs/automation-guide.md) |
> [Parameters](../../docs/parameters.md) |
> [Naming](../../docs/naming-convention.md)

## Overview

This subscription-scoped Bicep deployment owns regional services that can be shared by Image
Management, host pools, and add-ons. It can be deployed as the standalone **AVD Shared Services**
Template Spec for enterprise reuse. The standard and automated host-pool entry orchestrators call
the same lower-level capability modules directly when a separate Shared Services deployment is not
required; they do not embed this standalone entry template:

- One Premium Key Vault shared by credentials and customer-managed encryption
- Optional centralized Log Analytics workspace, AVD Insights Data Collection Rule (DCR), and Data
  Collection Endpoint (DCE)
- Optional shared AVD workspace and workspace-feed Private Link endpoint in a dedicated AVD
  control-plane resource group
- Optional global-feed workspace and Private Link endpoint
- Optional Recovery Services vault and Azure Files snapshot backup policy for FSLogix storage
- Optional private endpoints for the deployed Key Vault and Recovery Services vault

Shared Services is not a separate prerequisite for every host pool. The standard and automated
entry orchestrators reuse the same lower-level capability modules, not this standalone entry
template. The Standard PoC uses host-pool-specific
naming overrides; the full production forms use shared naming by default. Deploy the standalone
Shared Services Template Spec first when
enterprise resources must exist independently and be reused by one or more consumers, including:

- Image Management using customer-managed keys (CMK)
- Central monitoring required before diagnostic-enabled resources are created
- Shared FSLogix storage that needs a pre-existing Recovery Services vault and policy
- Multiple deployments that should reuse an AVD workspace, regional security, monitoring, or
  backup resources

Shared Services configures advanced Key Vault networking, not FSLogix storage access.
Both full host-pool forms support Restricted and Advanced Azure Files networking inline.
Use the [FSLogix Storage add-on](../add-ons/fslogixStorage/README.md) when storage needs its own
lifecycle, then select existing storage in the host pool. Adoption does not change storage ACLs.

When Shared Services manages an AVD workspace, pass its `avdWorkspaceResourceId` output to
`existingFeedWorkspaceResourceId` on every standard or automated host-pool deployment that shares
the workspace. Those consumers preserve and append application-group references. Workspace public
access and feed/global Private Link are managed only when explicitly selected through Shared
Services. Otherwise, updating preserves the existing workspace settings.

> **Shared workspace deployment concurrency:** Serialize host-pool deployments that register to
> one workspace. Each host-pool orchestrator performs a read-modify-write update to append its application
> group, and concurrent deployments can overwrite one another's references.

## Deployment Scope and Resources

### Portal layout

Resource choices and settings stay together: **Operations Resources** owns Key Vaults, credentials,
Backup, and their networking; **Monitoring** owns workspace and AMPLS settings; **AVD Control Plane**
owns shared/global workspaces and their independent endpoint subnets and DNS. One Premium AVD
Key Vault is selected for creation by default. Select existing credentials or encryption vaults
directly in consuming deployments, not in this form. Backup, monitoring, and AVD workspace management remain opt-in.

Operations networking groups connectivity scenarios, private-endpoint enablement, public access,
eligible client subnets, IP/CIDR rules, and access messages under **Key Vault Network Access**.
The optional **Recovery Services vault Network Access** section follows with its independent
connectivity settings. **Shared Private Endpoint Placement and DNS** comes last, with the shared
endpoint subnet, optional Key Vault DNS integration, and the applicable private DNS zones.

With **Private connectivity** selected for Key Vault, this placement section is shown even
when the Recovery Services vault is not selected. Soft delete is always exported as
Boolean `true`, matching the deployment parameter type and the form's enabled-only
soft-delete choice.

The entry point is `sharedServices.bicep` and its target scope is the subscription.

```text
Operations subscription
├── Operations resource group (when an operations resource is deployed)
│   ├── Premium AVD Key Vault (optional, enabled by default)
│   │   ├── VM administrator secrets (when supplied)
│   │   ├── Domain join secrets (when supplied)
│   │   └── Private endpoint (optional)
│   └── FSLogix Recovery Services vault and backup policy (optional)
│       └── Private endpoint (optional)
└── Monitoring resource group (when monitoring uses this subscription)
    ├── Log Analytics workspace
    ├── AVD Insights DCR
    └── DCE
└── AVD control-plane resource group (when a shared workspace is created)
    ├── Shared AVD workspace
    └── Workspace feed private endpoint (optional)
└── Global-feed resource group (when a global-feed workspace is created)
    ├── Global-feed AVD workspace
    └── Global-feed private endpoint

Optional monitoring subscription
└── Monitoring resource group (when a different subscription is selected)
    ├── Log Analytics workspace
    ├── AVD Insights DCR
    └── DCE
```

Vaults and other regional services use the configured Shared Services region. Private endpoints
use their subnet's parent virtual network region, which can differ from the service region.
The FSLogix Recovery Services vault does not require a private endpoint subnet or virtual network lookup
when private endpoints are disabled.

### Resource Conditions

| Resource | Condition | Notes |
| --- | --- | --- |
| Operations resource group | When an operations resource is deployed | Contains Key Vaults and the optional FSLogix Recovery Services vault |
| AVD Key Vault | `deployKeyVault = true` and at least one role has no existing vault ID | One Premium vault; RBAC authorization; ARM template deployment enabled; CMK protection enforced for a new encryption role |
| Key Vault private endpoint | `privateEndpoint = true` and a new vault is deployed | One endpoint using the supplied subnet; DNS integration is optional in Bicep but normally required operationally |
| Monitoring resource group, workspace, DCR, and DCE | `deployMonitoring = true` | Can be placed in the operations subscription or another selected subscription |
| Shared AVD workspace | `manageAvdWorkspace = true` | Creates a workspace in a dedicated control-plane resource group or updates any selected existing workspace |
| Workspace feed private endpoint | Shared workspace managed and `workspaceFeedPrivateEndpointSubnetResourceId` supplied | Creates or updates the deterministic endpoint name; arbitrary differently named endpoints are not adopted |
| Global-feed workspace and private endpoint | `manageGlobalAvdWorkspace = true` | Creates or updates the workspace and creates or updates its deterministic global endpoint |
| Recovery Services vault and Azure Files policy | `deployFSLogixBackupVault = true` | Snapshot data remains in each storage account; the vault maintains backup policy and metadata |
| Recovery Services private endpoint | Recovery Services vault created, `backupPrivateEndpoint = true`, and private endpoint/DNS inputs supplied | Requires the Azure Backup, Blob, and Queue private DNS zones for complete DNS integration |

## Deployment Order

Use only the steps required by the selected architecture:

```text
Networking (optional)
  -> Shared Services (when shared prerequisites are needed)
    -> Image Management (optional)
      -> Image Build (optional)
        -> Host Pool
```

Important dependencies:

- Deploy the Encryption Key Vault before Image Management when Image Management storage or gallery
  image versions use CMK.
- Deploy the standalone Secrets Key Vault before an automated host pool only when the vault must be
  enterprise-owned and shared. Otherwise, the full automated host-pool orchestrator can create it
  through its Shared Services phase.
- Deploy monitoring before resources subject to `DeployIfNotExists` diagnostic-settings policies
  when those policies require an existing Log Analytics workspace.
- Deploy the FSLogix Recovery Services vault and policy before a host pool or standalone FSLogix Storage
  deployment that registers Azure Files shares for backup.

## Prerequisites

### Permissions

The deployment identity must be able to:

- Create subscription deployments and resource groups in the operations subscription
- Create the selected Key Vault, monitoring, Recovery Services, private endpoint, and
  diagnostic-setting resources
- Deploy monitoring resources into the selected monitoring subscription, when different
- Associate the workspace and DCE with an existing Azure Monitor Private Link Scope (AMPLS), when
  selected
- Use and join the selected private endpoint subnet and private DNS zones
- Read selected virtual networks so endpoint and new global-workspace locations are taken from the
  actual VNet, including when feed and global endpoints share one deduplicated VNet reference

Downstream CMK deployments create keys in the Encryption Key Vault. Before running those consumers,
grant their deployment identity **Key Vault Crypto Officer** on this vault. `Owner` and
`Contributor` control-plane roles do not grant Key Vault data-plane key operations.

### Private Connectivity

When `privateEndpoint` or `backupPrivateEndpoint` is enabled, provide an existing private endpoint subnet without service
delegations. Provide the cloud-appropriate private DNS zones:

- Key Vault: `privatelink.vaultcore.azure.net` or the cloud-specific equivalent
- Azure Backup: `privatelink.<region>.backup.windowsazure.com` or the cloud-specific equivalent
- Blob: `privatelink.blob.<storage-suffix>`
- Queue: `privatelink.queue.<storage-suffix>`

The guided form filters existing networks and zones. The template does not create VNets, subnets,
private DNS zones, AMPLS private endpoints, or DNS links.

### Shared AVD Workspace and Feed Private Link

| Parameter | Default | Purpose |
| --- | --- | --- |
| `manageAvdWorkspace` | `false` | Enable shared AVD workspace ownership |
| `avdWorkspaceMode` | `Create` | Create a workspace or update an existing workspace |
| `existingAvdWorkspaceResourceId` | Empty | Existing workspace selected for update |
| `avdWorkspaceFriendlyName` | Empty | Friendly name for a newly created workspace |
| `avdWorkspacePublicNetworkAccess` | `Enabled` | Managed public-network setting for the shared workspace |
| `workspaceFeedPrivateEndpointSubnetResourceId` | Empty | Existing subnet for the workspace `feed` endpoint; empty disables the endpoint |
| `avdPrivateDnsZoneResourceId` | Empty | Optional private DNS zone associated with the feed endpoint |
| `manageGlobalAvdWorkspace` | `false` | Manage a global-feed workspace and endpoint |
| `globalAvdWorkspaceMode` | `Create` | Create or update the global-feed workspace |
| `existingGlobalAvdWorkspaceResourceId` | Empty | Existing global-feed workspace selected for update |
| `globalFeedPrivateEndpointSubnetResourceId` | Empty | Required subnet for the global endpoint |
| `globalFeedPrivateDnsZoneResourceId` | Empty | Optional private DNS zone associated with the global endpoint |

Update mode modifies an existing workspace only when management is explicitly requested. Shared
Services preserves all existing `applicationGroupReferences`, as well as the workspace name,
location, resource group, tags, friendly name, and description. When a feed endpoint or other
workspace management option is selected, Shared Services manages the selected public-network
setting and deterministic Private Link endpoint. When those options are not selected, it preserves
the existing public-network setting and feed/global configuration.

Azure Virtual Desktop ignores private-only public network access on the workspace that owns the
`global` subresource. FederalAVD therefore always submits `Enabled` for that workspace and does not
expose a global-workspace public-access setting.

Shared Services intentionally does not accept an arbitrary existing private endpoint resource ID:
if another endpoint uses a different name, it remains separately owned. Re-running Shared Services
creates or updates only the endpoint derived from the established workspace/VNet naming
convention.

The feed and global endpoint subnets can be in different subscriptions, resource groups, regions,
or in the same VNet. The deployment reads each selected VNet to obtain its actual location and
deduplicates a VNet used by both endpoints. A newly created global-feed workspace uses the selected
global endpoint VNet location. Global-feed management can be enabled independently when the shared
regional workspace is owned elsewhere.

## Parameters

### Shared Key Vault and Credentials

| Parameter | Default | Purpose |
| --- | --- | --- |
| `deployKeyVault` | `true` | Create one Premium shared vault; false creates no vault |
| `keyVaultSupportsCustomerManagedKeys` | `true` | Current or planned CMK use; enforces soft delete and purge protection on the new vault |
| `existingSecretsKeyVaultResourceId` | Empty | Legacy parameter for creation gating; not exposed in the form or returned |
| `existingEncryptionKeyVaultResourceId` | Empty | Legacy parameter for creation gating; not exposed in the form or returned |
| `keyVaultEnableSoftDelete` | `true` | Enable recoverable deletion; enforced for CMK use; the form always enables it for new vaults |
| `keyVaultEnablePurgeProtection` | `true` | Prevent purge during retention; enforced for CMK use; configurable in the form only for non-CMK use |
| `keyVaultRetentionInDays` | `90` | Retention for the single new vault; allowed range is 7-90 days |
| `virtualMachineAdminUserName` | Empty | Secure value stored as `VirtualMachineAdminUserName` |
| `virtualMachineAdminPassword` | Empty | Secure value stored as `VirtualMachineAdminPassword` |
| `domainJoinUserPrincipalName` | Empty | Secure value stored as `DomainJoinUserPrincipalName` |
| `domainJoinUserPassword` | Empty | Secure value stored as `DomainJoinUserPassword` |

The single `keyVaultResourceId` output identifies the newly created combined vault.
Existing vaults are selected in consuming deployments. The two legacy existing-vault parameters
remain accepted for compatibility and can suppress creation, but are not returned or modified. See the
[unified contract and parameter migration](../../docs/design.md#existing-and-newly-created-key-vaults).

Credential inputs are optional and written only to a newly created vault. Omitted values do not create empty secrets. Supply credentials as
secure deployment parameters or populate the vault through an approved secrets-management process.
Do not commit secret values to parameter files.

The form asks whether the new vault will support current or planned customer-managed keys.
Yes restricts soft delete and purge protection to Enabled and forces both submitted values to true,
including after switching from a non-CMK selection. No allows purge protection to be Enabled or
Disabled. Soft delete remains Enabled for new vaults. Once enabled, neither protection can be disabled.

### Networking and Diagnostics

| Parameter | Default | Purpose |
| --- | --- | --- |
| `privateEndpoint` | `true` | Deploy a private endpoint for the shared Key Vault |
| `privateEndpointSubnetResourceId` | Empty | Existing Operations subnet used by the shared Key Vault and Backup private endpoints |
| `backupPrivateEndpoint` | `true` | Independently enable the new Recovery Services vault private endpoint |
| `backupPrivateDnsZoneIntegration` | `true` | Set false only with externally managed Backup/Blob/Queue DNS |
| `backupPublicNetworkAccess` | `Disabled` with a Backup endpoint, otherwise `Enabled` | Independently select new Recovery Services vault public access |
| `azureKeyVaultPrivateDnsZoneResourceId` | Empty | Key Vault private DNS zone integration |
| `azureBackupPrivateDnsZoneResourceId` | Empty | Azure Backup private DNS zone integration |
| `azureBlobPrivateDnsZoneResourceId` | Empty | Blob private DNS zone integration for Azure Backup |
| `azureQueuePrivateDnsZoneResourceId` | Empty | Queue private DNS zone integration for Azure Backup |
| `permittedIPs` | `[]` | Public IP/CIDR allowlist applied to the shared Key Vault |
| `keyVaultServiceEndpointSubnetResourceIds` | `[]` | Allowed existing subnets with Microsoft.KeyVault service endpoints; does not enable endpoints or modify subnets |
| `keyVaultPublicNetworkAccess` | `Disabled` | Public-access mode for the new shared Key Vault: `Disabled`, `EnabledWithRestrictions`, or `Enabled`; explicit `Auto` opts into legacy endpoint/firewall inference |
| `existingLogAnalyticsWorkspaceResourceId` | Empty | Existing workspace used only for Key Vault and backup-vault diagnostics when new monitoring is not deployed |

Parameter files can select public access independently of private endpoints. Disabled retains supplied IP rules;
Restricted disables public access when both the subnet list and nonblank IP allowances are empty,
or enables deny-by-default restricted access when either has rules. Enabled allows all networks.
Explicit Auto retains legacy inference.
The Portal defaults to **Private connectivity**, followed by **Public endpoint - restricted access**,
and **Public endpoint - unrestricted access** (last resort, not recommended) for the new Key Vault.
Restricted accepts IP/CIDR rules, eligible Key Vault client subnets, or both. Without an IP rule,
the form requires a subnet; selected subnets must have Microsoft.KeyVault service endpoints.
**Advanced configuration** (`Custom`) independently selects Key Vault private endpoints and public
access. The entry adapter retains its fail-closed handling for empty restricted allowances.
Supported trusted-service operations retain access through the existing AzureServices bypass,
including when public access is disabled. This does not authorize arbitrary VM/helper or
administrator access; direct key/secret management still needs an authorized network path.
See [Microsoft's trusted-service guidance](https://learn.microsoft.com/en-us/azure/key-vault/general/overview-vnet-service-endpoints#grant-access-to-trusted-azure-services).
The Recovery Services vault also offers **Advanced configuration** for independent private-endpoint
and public-access settings, but has no IP/subnet firewall. Key Vault and backup choices remain
independent. Export the configured parameters for repeatable deployments; parameter files retain
the other advanced inputs.
**Key Vault Network Access** starts with that connectivity selector and keeps the conditional
service-endpoint subnet and optional Key Vault DNS integration controls together.
The form maps these choices to the existing `privateEndpoint` and public-access parameters;
omitted ARM/CLI parameters remain private with public access Disabled.
Service-endpoint access uses a searchable multi-select dropdown populated
from existing subnets in the workload subscription with `Microsoft.KeyVault` endpoints, in any region.
Options are sorted by VNet name and show `VNet | Subnet`, with the resource group and parent VNet
region in the description; no subnets are selected automatically.
Loading and partial inventories are reported explicitly. Use parameter files for subnets in other
subscriptions or later inventory pages. The form never enables endpoints or modifies subnets;
private endpoint placement does not implicitly authorize its subnet in the Key Vault firewall.
The existing trusted-service bypass remains configured and can still apply when public access is
Disabled. With explicitly selected `Auto`, private endpoints without IPs disable public access; IPs enable restricted
access; subnet rules also enable restricted access; without endpoints or rules, all networks are allowed. See the
[shared access-mode contract](../../docs/parameters.md#paas-public-network-access).
**Recovery Services vault Network Access** starts with **Private connectivity** (private endpoint and public
access Disabled) or **Public connectivity** (no private endpoint and public access Enabled).
Independent endpoint and public-access controls remain parameter-file settings. ARM/CLI Backup endpoint
defaults still inherit `privateEndpoint`.
Recovery Services supports only Enabled/Disabled public access, not IP/subnet allowlists.
**Shared Private Endpoint Placement** contains one VNet/subnet selection and one DNS subscription
selector, followed by the applicable Key Vault and Backup DNS zones. It appears when either
selected service needs private endpoints, including Backup-only deployments.
Backup DNS selectors remain mandatory when its endpoint is enabled, even if Key Vault DNS
integration is off.
AVD feed/global-feed subnets remain independent of the Operations subnet.
See the [common Portal connectivity model](../../docs/parameters.md#secure-first-portal-connectivity).

**Default change from `main`:** parameter files that omit networking now require
`privateEndpointSubnetResourceId` whenever new Key Vault or Backup endpoints are created. For a new
private Recovery Services vault, also supply the Backup, Blob, and Queue DNS IDs. Configure reachable Key Vault
DNS for private clients; its DNS zone group remains optional. Existing/adopted resources and
monitoring-only deployments require no new Operations subnet.
To retain an explicitly public deployment, set `privateEndpoint: false` and
`keyVaultPublicNetworkAccess: Enabled` (or `EnabledWithRestrictions` with approved sources).
Set `backupPrivateEndpoint: false` and `backupPublicNetworkAccess: Enabled` when creating a public
Recovery Services vault. Use explicit `Auto` only when deliberately retaining legacy inference. Review customer
parameter files before redeployment: supplying IP/subnet allowlists alone no longer enables Key Vault
public access under the new Disabled default.

Form outputs normalize unset optional credentials and resource selectors to `''`, and empty
allowlists to `[]`; placeholder labels are never submitted. Required inputs still block submission
or fail deployment validation when missing. Subnet-only restrictions do not require an IP-grid row.

### Central Monitoring

| Parameter | Default | Purpose |
| --- | --- | --- |
| `deployMonitoring` | `false` | Deploy a shared workspace, AVD Insights DCR, and DCE |
| `logAnalyticsWorkspaceSubscriptionId` | Empty | Monitoring subscription; empty uses the operations subscription |
| `logAnalyticsWorkspaceSku` | `PerGB2018` | Workspace pricing tier |
| `logAnalyticsWorkspaceRetentionInDays` | `30` | Workspace retention; allowed range is 30-730 days |
| `azureMonitorPrivateLinkScopeResourceId` | Empty | Existing AMPLS to which the new workspace and DCE are added |

The form defaults new monitoring to AMPLS attachment; clear the choice for public monitoring.
Supplying AMPLS disables workspace ingestion/query and DCE public access and adds both as scoped
resources. The networking platform must manage the AMPLS access modes, private endpoint, private DNS
zones, and name resolution. The general `privateEndpoint` setting does not create Azure Monitor
private endpoints. Shared Services does not deploy an identity for Azure Monitor Agent; each
session host uses its own system-assigned managed identity.
New AVD workspaces default to managed private feed endpoints with public access Disabled in the
form; updating an existing workspace keeps feed management opt-in.

### FSLogix Azure Files Backup

| Parameter | Default | Purpose |
| --- | --- | --- |
| `deployFSLogixBackupVault` | `false` | Deploy the shared regional Recovery Services vault and policy |
| `fslogixBackupPolicyName` | `filesharepolicy` | Azure Files snapshot backup policy name |
| `fslogixBackupRetentionDays` | `30` | Daily snapshot retention; allowed range is 1-200 days |
| `fslogixBackupTimeZone` | `UTC` | Windows time-zone ID used by the daily schedule |

This deployment creates the vault and policy. Each consuming host-pool or FSLogix Storage deployment
registers its own eligible Azure Files storage account and share with that vault and policy. Azure
NetApp Files is not protected by this Azure Files backup policy.
The shared FSLogix registration module never enrolls `office-containers`; only profile shares
are protected for the standard layouts. Existing Office protected items must be stopped through
the approved backup-management process; incremental deployments do not remove them.

### Naming and Tags

| Parameter | Default | Purpose |
| --- | --- | --- |
| `namingConvention` | CAF-aligned object | Controls resource names across the deployment |
| `keyVaultNameOverride` | Empty | Complete combined Premium AVD vault name override, maximum 24 characters |
| `tags` | `{}` | Resource-type-keyed tag object |

Use the same `namingConvention` object across FederalAVD deployments for consistent names. See the
[Naming Convention guide](../../docs/naming-convention.md).

## Deployment

### Template Spec Portal Form (Recommended First Deployment)

Publish only the Shared Services Template Spec from the repository root:

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -Location '<region>' `
  -createSharedServices $true `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $false `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $false
```

Publishing does not deploy Shared Services. In the Azure portal, open **Template Specs**, select
**AVD Shared Services**, and choose **Deploy**. After submitting the deployment, download the
template and parameters and retain the validated parameter file under
`customer\parameters\sharedServices\` for repeatable deployments.

### Azure Portal Blue Button

Blue Button deployment is available in Azure Commercial and Azure Government. Use Template Specs
or PowerShell/CLI in Azure Government Secret and Top Secret.

[![Deploy to Azure](../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FsharedServices.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FuiFormDefinition.json)
[![Deploy to Azure Gov](../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FsharedServices.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FsharedServices%2FuiFormDefinition.json)

### PowerShell or Azure CLI

For repeatable deployment, start with the parameter file exported from the Template Spec form. The
repository also includes a minimal automated-host-pool prerequisite example:

- `customer-examples/parameters/sharedServices/automatedHostPoolPrerequisites.sharedServices.parameters.json`

Copy examples into the git-ignored customer area before editing them:

```powershell
Copy-Item `
  '.\customer-examples\parameters\sharedServices\automatedHostPoolPrerequisites.sharedServices.parameters.json' `
  '.\customer\parameters\sharedServices\automated-host-pool-prerequisites.sharedServices.parameters.json'

$vmAdminUserName = Read-Host 'VM administrator username' -AsSecureString
$vmAdminPassword = Read-Host 'VM administrator password' -AsSecureString

$deployment = New-AzSubscriptionDeployment `
  -Name "shared-services-$(Get-Date -Format 'yyyyMMddHHmmss')" `
  -Location '<region>' `
  -TemplateFile '.\deployments\sharedServices\sharedServices.bicep' `
  -TemplateParameterFile '.\customer\parameters\sharedServices\automated-host-pool-prerequisites.sharedServices.parameters.json' `
  -virtualMachineAdminUserName $vmAdminUserName `
  -virtualMachineAdminPassword $vmAdminPassword
```

For Azure CLI, pass secrets from an approved secure source rather than placing them in shell history
or committed parameter files:

```bash
az deployment sub create \
  --name shared-services \
  --location <region> \
  --template-file deployments/sharedServices/sharedServices.bicep \
  --parameters @customer/parameters/sharedServices/prod.sharedServices.parameters.json
```

## Outputs and Consumers

Outputs for resources that were not selected are empty strings.

| Output | Downstream parameter |
| --- | --- |
| `keyVaultResourceId` | Standard host pool: `existingCredentialsKeyVaultResourceId` |
| `keyVaultResourceId` | Automated host pool, Session Hosts, or Session Host Replacer: `credentialsKeyVaultResourceId` |
| `keyVaultResourceId` | Image Management or FSLogix Storage: `encryptionKeyVaultResourceId` |
| `keyVaultResourceId` | Standard host pool: `existingEncryptionKeyVaultResourceId` |
| `logAnalyticsWorkspaceResourceId` | Image Management: `logAnalyticsWorkspaceResourceId` |
| `logAnalyticsWorkspaceResourceId` | Host pool: `existingLogAnalyticsWorkspaceResourceId` |
| `avdInsightsDataCollectionRuleResourceId` | Host pool: `existingAVDInsightsDataCollectionRuleResourceId` |
| `dataCollectionEndpointResourceId` | Host pool: `existingDataCollectionEndpointResourceId` |
| `azureMonitorPrivateLinkScopeResourceId` | Host pool: `azureMonitorPrivateLinkScopeResourceId` |
| `avdWorkspaceResourceId` | Host pool: existing/shared feed workspace input |
| `workspaceFeedPrivateEndpointResourceId` | Inventory and Private Link operations |
| `globalFeedWorkspaceResourceId` | Host pool: existing global-feed workspace input |
| `globalFeedPrivateEndpointResourceId` | Inventory and Private Link operations |
| `avdControlPlaneResourceGroupName` / `avdControlPlaneResourceGroupResourceId` | Control-plane ownership and RBAC scope |
| `fslogixBackupVaultResourceId` | Pooled host pool: `existingFilesBackupVaultResourceId` |
| `fslogixBackupPolicyName` | Pooled host pool: `existingFilesBackupPolicyName` |
| `fslogixBackupVaultResourceId` | FSLogix Storage: `recoveryServicesVaultResourceId` |
| `fslogixBackupPolicyName` | FSLogix Storage: `fileSharePolicyName` |

`keyVaultResourceId` is the only Key Vault output and is empty when no vault is created.
It replaces `secretsKeyVaultResourceId`, `encryptionKeyVaultResourceId`, the two vault-name
outputs, and `encryptionKeyVaultUri`; update output-consuming automation accordingly.
Additional outputs provide monitoring resource names and resource-group name, and the FSLogix
backup policy resource ID.

## Security and Operational Notes

- The shared Key Vault uses Azure RBAC authorization. Shared Services does not grant administrators
  or downstream deployment identities broad data-plane access.
- The vault permits ARM template deployment so approved downstream templates can resolve credential
  references. Consumers still require their documented identity and RBAC setup.
- The vault is Premium, supports purge protection, and is enabled for disk encryption. CMK use
  enforces purge protection, and encryption keys are created by downstream CMK deployments.
- Key Vault and Recovery Services diagnostics are sent to the newly deployed workspace, or to
  `existingLogAnalyticsWorkspaceResourceId` when supplied without new monitoring.
- The AVD Insights DCR collects the supported performance and event data documented for FederalAVD.
  It does not collect the Windows Security event log; add a supplemental DCR or SIEM agent when
  Security events are required.
- Newly deployed monitoring explicitly provisions the workspace's built-in `Perf` and `Event`
  tables before creating the DCR. No custom table schemas, table plan/retention overrides,
  deployment scripts or fixed sleeps are introduced. A deployment identity with a restricted
  custom role also needs `Microsoft.OperationalInsights/workspaces/tables/write` at the workspace
  scope (or higher). Existing monitoring IDs are consumed without table provisioning.
  See [monitoring table prerequisites](../../docs/design.md#monitoring-table-prerequisites).
- A Recovery Services vault and policy do not protect shares until a consuming deployment registers
  the Azure Files storage account and protected items.
- Shared Services owns workspace-level settings and its deterministically named feed endpoints.
  Host-pool deployments own host pools, application groups, and connection endpoints. When a host
  pool attaches an application group to an updated workspace, retain Shared Services ownership so
  later public-network or endpoint updates continue preserving the complete reference list.
- Serialize host-pool deployments that attach application groups to the same workspace. The core
  must read the current reference list before writing the appended list, so parallel registrations
  can race.
- Validate service and regional availability in the target cloud before deployment. Blue Button
  links are not available in air-gapped clouds, and any required templates or dependencies must be
  transferred through the approved process.

## Next Steps

1. Record the outputs required by each downstream deployment.
2. Upload image artifacts after Image Management is deployed and before any image build consumes
   them.
3. Deploy a host pool only after its required credential, monitoring, encryption, and backup inputs
   resolve to resources in the intended subscriptions and region.
4. Use the [Quick Start](../../docs/quick-start.md) for the complete deployment sequence and the
   [Automation Guide](../../docs/automation-guide.md) for output-to-input wiring.
