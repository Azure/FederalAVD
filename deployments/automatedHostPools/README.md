# Automated AVD Host Pool Deployment

FSLogix `ShardOSS` requires supported AD-domain-joined session hosts. Current
`EntraKerberos-Hybrid` describes synchronized users on Entra-only joined hosts; use `ShardPerms`,
not OSS. Entra Domain Services OSS is eligible in the forms and backend but is untested in a live deployment.
Cloud Cache with `ShardPerms` is rejected; use `None` or supported OSS configuration instead.
Entry-template, policy-assignment, and remediation guards reject unsupported requests.
These guards do not force a previously successful configuration Run Command to execute again.

The automated host-pool implementation automatically uses per-share Azure RBAC for Entra Kerberos
group restrictions. For `EntraKerberos-Hybrid`, its deployment VM does not resolve AD group SIDs
and does not require domain-controller line-of-sight or lookup credentials. Domain-backed identities
continue to resolve group names and apply NTFS group ACLs.

See [the OSS identity boundary](../../docs/reference/features.md#object-specific-settings-and-session-host-identity).

This subscription-scoped deployment creates a pooled Azure Virtual Desktop host pool that uses
Session Host Configuration (`managementType: Automated`). Azure Virtual Desktop owns creation,
update, and replacement of the session-host virtual machines.

`automatedHostPool.bicep` is the published entry template. It composes AVD Shared Services and
directly deploys the pool-specific resources in one flattened template. The published ARM
template is `deployments/automatedHostPools/automatedHostPool.json`.

For Entra-joined hosts, **Enable Microsoft Entra Kerberos ticket retrieval** sets the client policy
independently of FSLogix. It supports Entra Kerberos workloads and the partial-TGT exchange for
synchronized users accessing on-premises AD resources. It does not create or publish the Entra
Kerberos server object; the domain must already have that object, supported domain-controller
updates, synchronized identity attributes, and network line-of-sight. `LoadCredKeyFromProfile`
remains separate and is applied only when FSLogix profile roaming is configured, so Entra credential
and software private-key material follows the loaded profile.

This is not a more automated edition of the standard template; it selects a different, immutable
Azure Virtual Desktop management approach. Use the
[host pool management decision guide](../../docs/plan/host-pool-types.md) to compare lifecycle
ownership, supported scenarios, scaling, image updates, and the Session Host Replacer alternative.

Don't use Session Host Replacer, the standalone Session Hosts add-on, or external VM lifecycle
automation with this host pool. Change Session Host Configuration and use native Session Host
Update and autoscale instead.

See [Automated Host Pool PowerShell Scripts](scripts/README.md) for solution-owned scripts and the
distinction between automated and directly managed session-host initialization.

> Automated host pools currently require Azure Commercial and the
> `Microsoft.DesktopVirtualization/hostPools@2025-11-01-preview` API. Use the standard
> `deployments/hostpools` solution for sovereign clouds, personal host pools, and directly managed
> session-host VMs.
>
> **First deployment:** Use the Automated Host Pool Template Spec portal form. The guided form
> explains conditional settings, validates compatible choices, and shows how the deployment inputs
> fit together. On **Review + create**, select **Create**. After the deployment is submitted, select
> **Download template and parameters** and save the generated parameter file for repeatable
> PowerShell or CI/CD deployments.

## Deploy

### FSLogix SKU availability in the Portal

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

See also: [Standard host-pool SKU availability](../../docs/solutions/host-pools/plan.md#fslogix-sku-availability-in-the-portal).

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

## Deployment Flow

`automatedHostPool.bicep` follows the standard host-pool orchestration model:

1. Calls Shared Services to create the AVD workspace or explicitly manage feed/global Private Link
  on an existing workspace, plus monitoring, Key Vaults, and shared FSLogix backup resources. An
  existing workspace selected with `None` or `HostPool` private routes bypasses this workspace PUT
  and is updated only by the later application-group association. New workspaces use shared naming
  so they can be reused across host pools.
2. Resolves the effective Shared Services resource IDs before deploying pool-specific resources.
3. Resolves names and creates or reuses the shared regional control-plane resource group, plus
  the pool-specific session-host, storage, and deployment-helper resource groups.
4. Starts Azure Virtual Desktop service-principal RBAC, the always-deployed temporary deployment
  helper, and FSLogix
  customer-managed-key resources as soon as their scopes exist. Independent preparation continues
  while RBAC completes.
5. After service-principal RBAC completes, creates the pooled automated host pool, application
  group, workspace association, host-pool connection Private Link endpoint, and dynamic scaling
  plan as one control-plane phase.
6. Grants the host-pool managed identity access to the host, network, image, credential-vault, and
  host-pool scopes, waits 90 seconds for Azure RBAC propagation, then creates
  `sessionHostConfigurations/default`.
7. Creates `sessionHostManagements/default` without a provisioning request, which is the API's
  zero-host state. The API does not accept an explicit `instanceCount: 0`.
8. In parallel, deploys optional FSLogix storage, creates or adopts the shared Recovery Services
  vault and Azure Files backup policy when backup is enabled, registers newly created shares, and
  deploys the policy/RBAC
  required for settings the native service does not expose. Policy definitions, assignments, and
  RBAC are deployed before VM creation; policy evaluation and guest remediation remain
  asynchronous.
9. Updates `sessionHostManagements/default` with the requested `instanceCount` only after the
  zero-host resource, storage-dependent policy inputs, and policy assignments are ready.
10. Removes the temporary deployment helper and its resource group after final session-host
  provisioning is submitted.

Shared monitoring (Log Analytics, DCR and DCE), the combined credentials/encryption Key Vault, and the
Azure Files Recovery Services vault follow the FSLogix storage/session-host `location`, not
`controlPlaneLocation`. Their shared Monitoring and Operations groups and generated names
use that same host region, matching Shared Services deployed there. Only AVD control-plane
resources retain `controlPlaneLocation`. Existing selections do not relocate resources or
re-register protected storage.

### Paired Profile and Office Azure Files accounts

The Portal naming step exposes independent **Custom Profile Storage Prefix** and **Custom Office
Storage Prefix** controls, mapped to `fslogixProfileStorageAccountNamePrefix` and
`fslogixOfficeStorageAccountNamePrefix`. Blank uses the corresponding naming-convention prefix.
Office prefixes use 3-13 lowercase alphanumeric characters and must differ from Profile prefixes;
both roles receive the same shard indices. Preserve existing prefixes when updating a deployment.

`ProfileOfficeContainer` and `CloudCacheProfileOfficeContainer` create a distinct Office account
for every Profile shard. New generated names use the `fslpc` (Profile) and `fsloc` (Office) role
prefixes with the same index; explicit naming overrides remain available. Both roles use the same
ordered user-group mapping, private endpoint and identity preparation, and independent CMK keys.
`fslogixLocalProfileStorageAccountResourceIds` contains only local Profile accounts;
`fslogixLocalOfficeStorageAccountResourceIds` contains only local Office accounts. Local outputs
report created or adopted accounts; corresponding remote Profile and Office outputs report the
supplied remote accounts.
The policy stage records local and remote account names in host resource-group lifecycle tags
`fslLocalProfileStorageAccountNames`, `fslRemoteProfileStorageAccountNames`,
`fslLocalOfficeStorageAccountNames`, and `fslRemoteOfficeStorageAccountNames`. Each tag contains
the role's ordered JSON array of names, preserving the configuration shard index for Portal defaults.

| Office setting | Default | Meaning |
| --- | --- | --- |
| `fslogixOfficeStorageTier` | `Inherit` | Profile tier, or explicit `Standard`/`Premium` |
| `fslogixOfficeStorageRedundancy` | `Inherit` | Profile redundancy, or explicit `LocallyRedundant`/`ZoneRedundant` |
| `fslogixOfficeShareSizeInGB` | `0` | Profile quota, or a positive Office quota in GB |

These settings affect newly deployed Azure Files Office storage only, not Azure NetApp Files or
existing accounts. Backup enrollment is **Profile-only**; Office accounts and shares are never
registered by this deployment.

The Portal defaults new Azure Files storage to **Premium (SSD) + Provisioned v2**. Bicep omission
retains backend `AzureFiles`, Profile media `Premium`, `LocallyRedundant`, 100 GiB and `Legacy` billing defaults.
`fslogixProfileStorageBillingModel` accepts `Legacy` or `ProvisionedV2` (default `Legacy`);
`fslogixOfficeStorageBillingModel` accepts those plus `Inherit` (default), which uses Profile billing.
Legacy Standard is HDD pay-as-you-go `StorageV2`; legacy Premium is SSD provisioned-v1 `FileStorage`.
V2 uses `FileStorage` with `StandardV2_LRS/ZRS` (HDD) or `PremiumV2_LRS/ZRS` (SSD).
Only LRS/ZRS are offered; verify target subscription/region SKU availability. There is no separate
Commercial-only gate for storage billing (the automated host-pool service itself still requires Commercial).

The same nonnullable interface is used by standard host pools and the storage add-on:
`fslogixStorageService` selects only `AzureFiles` or `AzureNetAppFiles`;
`fslogixProfileStorageTier` selects Azure Files media, and `fslogixNetAppServiceLevel` independently
selects NetApp `Standard`/`Premium` service level (default Premium). The sole Profile quota and
redundancy inputs are `fslogixProfileShareSizeInGB` and `fslogixProfileStorageRedundancy`.
`fslogixProfileStorageAccountNamePrefix` accepts blank for generated naming, including
`namingConvention.fslogixProfileStoragePrefix`. Old tuning aliases and composite backend/tier values
are removed. Existing account inputs use only the explicit
`fslogixExistingLocalProfileStorageAccountResourceIds` and
`fslogixExistingRemoteProfileStorageAccountResourceIds` arrays; generic account-ID aliases are removed.
The Portal exports canonical spellings only. Shared authentication, groups, count and index are unchanged.
Profile media is ignored with NetApp, NetApp service level is ignored with Azure Files, and nondefault
Azure Files billing, performance, redundancy and Office tuning is rejected with NetApp. NetApp uses
the Profile quota for both volumes. Explicit null tuning values are not accepted.

The canonical account policy uses definition
`avdSessionHostConfiguration-ProfileAccounts-DeployIfNotExists` and assignment
`avd-sh-config-profile`. Existing deployments require retirement of the legacy assignment and
renaming saved inputs/naming keys before redeployment; tags then refresh to the canonical names.
See [contract and policy migration](../../docs/plan/architecture.md#consumer-contract-migration-and-consistency).

`fslogixProfileProvisionedIops`, `fslogixProfileProvisionedThroughputMiBps`,
`fslogixOfficeProvisionedIops`, and `fslogixOfficeProvisionedThroughputMiBps` default to `0`:
each role calculates recommended performance from its own quota, rather than copying Profile
performance into Office. Explicit nonzero performance requires v2. V2 quota is 32–262144 GiB;
legacy maximum is 102400 GiB (Premium minimum 100 GiB). V2 SSD permits 3000–102400 IOPS /
100–10340 MiB/s and HDD permits 500–50000 IOPS / 60–5120 MiB/s. No account SKU conversion or
data migration is performed. Microsoft
[recommends SSD for virtual desktop workloads, including Cloud Cache](https://learn.microsoft.com/azure/storage/files/virtual-desktop-workloads);
existing Standard selections remain supported without silently changing customer billing or tier.

When `deployFSLogixStorage` is false, provide `fslogixExistingLocalOfficeStorageAccountResourceIds`
alongside the existing local Profile IDs. For remote Cloud Cache storage, provide
`fslogixExistingRemoteOfficeStorageAccountResourceIds` alongside the remote Profile IDs. Each Office
array must have the same count and shard order as its corresponding Profile array, and all role
accounts must be distinct. Profile-only layouts require empty Office arrays. Invalid pairs fail
deployment or initialization rather than falling back to Profile accounts.

This is not a data migration: selecting a new account does not move, copy or automatically replace
existing containers. Plan migration and rollback separately, retaining existing resource IDs/names
where appropriate. The policy still checks successful provisioning of the named
`ConfigureSessionHost` Run Command; updating these inputs does not force already-compliant hosts
to rerun initialization. Validate new/replaced hosts and user sign-in, SID-to-shard mapping, local
and remote Cloud Cache failover, and Profile-only backup registration before production rollout.

When creating a workspace, production control-plane resources share one resource group per
control-plane region and naming convention, not one per persona. For example, the default convention places the `admin` and
`finance` host pools in `rg-avd-control-plane-eus` when their control-plane region is East US.
Host pools, application groups, and scaling plans still have persona-specific names; session-host
and storage resource groups remain persona-specific. Only the dedicated standard PoC deployment
uses its persona-specific consolidated resource group.

> **Resource group changes:** Changing the target resource group does not relocate existing
> resources. A different resource group produces different resource IDs and can create a second
> host pool instead of updating the existing one.

The core updates the existing workspace only to append its application-group reference and
preserves the workspace location, tags, friendly name, description, public-network setting, and
other application-group references. Deploy host pools that register to the same workspace
serially: concurrent read-modify-write updates can lose a reference.

Shared naming, AVD resources, FSLogix, Key Vault RBAC, and generic role-assignment modules are reused
rather than copied. Resources created by FederalAVD, including FSLogix storage, private endpoints,
customer-managed keys, and Disk Encryption Sets, use the same naming formulas as a standard host
pool with equivalent naming inputs.

For Microsoft Entra joined hosts, application-group assignments grant users access to the desktop.
The additional resource-group-level `Virtual Machine User Login` assignment used by the standard
host-pool deployment is not required for host pools using Session Host Configuration, so the
automated deployment does not create it.

## Portal VM Template Reference

The Azure portal host-pool template calculates the linked VM template from the
`nestedTemplatesLocation` parameter:

```text
vmTemplateUri = nestedTemplatesLocation + vmTemplateName + '.json'
vmTemplateName = 'managedDisks-' + toLower(vmImageType) + 'vm'
```

For the portal template version observed on 2026-08-25, the base URI is:

```text
https://wvd.hosting.portal.azure.net/wvd/Content/1.0.03511.1407/ArmTemplates/AutomatedHostpool/nestedTemplates/
```

The resulting VM template names are:

```text
managedDisks-galleryvm.json
managedDisks-customimagevm.json
```

The Gallery template was downloaded and inspected. It creates managed-disk session-host VMs,
network interfaces, the AVD DSC extension, and an optional post-deployment
`Microsoft.Compute/virtualMachines/extensions` resource using `CustomScriptExtension`.
The extension downloads the script specified by `customConfigurationScriptUrl` and runs it with
PowerShell. This is the portal's documented Custom Configuration pattern.

The portal template passes a public HTTPS artifact location to the extension. Microsoft's related
`RDS-Templates` sample likewise states that its JSON and PowerShell files must be stored in a
publicly accessible location, such as a public GitHub repository or public Azure Blob container:

<https://github.com/Azure/RDS-Templates/tree/master/wvd-sh/arm-template-customization>

This reference confirms that VM extension resources are supported by the portal's linked ARM
template pattern. It does not by itself prove that every resource type, private blob endpoint,
SAS-only URL, or `Microsoft.Compute/virtualMachines/runCommands` is supported by the newer
Session Host Configuration `customConfigurationScriptUrl` property. Those behaviors require a
controlled automated-host-pool test before being used for production scale-out readiness.

## Resource Group Placement

The portal form does not ask for resource group names. Like the standard host-pool deployment in
this repository, the automated deployment derives them from the selected naming convention:

- A new workspace uses shared, region-level production naming. Select an existing workspace when
  multiple host pools share it.
- For production reuse, set `existingFeedWorkspaceResourceId` to the Shared Services-owned
  workspace. The host pool and application group remain pool-specific resources rather than
  becoming owners of the workspace resource group.
- Session hosts are deployed to a generated, dedicated session-host resource group. That resource
  group is also the scope for session-host policy and RBAC, so unrelated virtual machines must not
  share it.
- Newly deployed FSLogix storage uses a generated storage resource group. Its temporary deployment
  VM and identity use a separate generated deployment resource group that is removed after storage
  configuration completes.
- Existing FSLogix storage remains in its current resource group and is referenced by resource ID.

Customize the generated names with the **Tags and Naming** step. Resource-group selection is not
currently exposed as a separate portal control.

Use `keyVaultNameOverride` for the complete name of a new combined Premium AVD vault. It replaces
the former role-specific name overrides. Existing credentials and encryption vaults remain
independently selectable by resource ID; this change does not rename existing vaults.

## Prerequisites

- An Azure Commercial subscription with the required resource providers registered.
- An existing session-host subnet. Associate any required NSG with the subnet through the
  networking deployment; the automated host-pool deployment does not attach an NSG to session-host
  NICs.
- An RBAC-enabled Key Vault containing `VirtualMachineAdminUserName` and
  `VirtualMachineAdminPassword`, or equivalent secrets selected as portal overrides. The host-pool
  identity receives Key Vault Secrets User on this vault. The deployment uses versionless secret
  URIs so secret rotation does not require a template update. Enable Azure Resource Manager
  template deployment on the vault. Its network settings must either disable public access while
  allowing trusted Azure services (recommended), or allow public access from all networks so Azure
  Virtual Desktop can resolve the secret references.
- For AD DS or Entra Domain Services, the vault must also contain
  `DomainJoinUserPrincipalName` and `DomainJoinUserPassword`.
- When monitoring is enabled, an existing AVD Insights Data Collection Rule and optional Data
  Collection Endpoint.
- When VM Applications are enabled, existing application versions in an Azure Compute Gallery.
  Each selected version must be replicated to the session-host region. Azure supports at most 25
  VM Applications per VM, one version of each application, 2 GB per application package, and 50 GB
  total across all application packages. FederalAVD artifact ZIPs can be published with the
  [VM Application publishing workflow](../../docs/vm-applications.md) before this deployment.
- When PaaS private endpoints are enabled, endpoint subnets for Shared Services operations
  resources and FSLogix storage, plus the applicable Key Vault, Azure Files, Azure Backup, Blob,
  and Queue private DNS zone resource IDs.
- To register newly deployed FSLogix Azure Files shares for backup, either allow the orchestrator
  to create the Shared Services Recovery Services vault and policy or select existing resources in
  the session-host region.
- AVD Private Link requires endpoint subnets for each selected route. Optional automatic DNS
  integration uses `privatelink.wvd.microsoft.com` and, for initial discovery, the cloud's
  `privatelink-global.wvd.microsoft.com` private DNS zone.
- Ephemeral OS disks require a VM size whose selected cache or resource disk can hold the image OS
  disk. Ephemeral OS disks are local to the VM and are recreated when Azure Virtual Desktop
  replaces the session host.
- Start VM on Connect or dynamic autoscaling requires the object ID of the Azure Virtual Desktop
  service principal. Start VM on Connect assigns Desktop Virtualization Power On Contributor.
  Dynamic autoscaling assigns Desktop Virtualization Power On Off Contributor and Desktop
  Virtual Machine Contributor at subscription scope.
- Dynamically created session hosts currently require outbound HTTPS access to
  `wvdhpustgr0prod.blob.core.windows.net` so the service can deploy the AVD Agent.

The deploying principal needs permission to create subscription deployments, resource groups,
policy definitions and assignments, managed identities, and role assignments at every referenced
scope. Backup registration also requires permission to register the storage accounts and create
protected items in the selected Recovery Services vault.

## Identities and RBAC

The deployment uses three identities for different operations:

| Identity | Role and scope | When assigned |
| --- | --- | --- |
| Host-pool managed identity | Desktop Virtualization Virtual Machine Contributor on the session-host resource group, network resource group, selected image resource group, and host pool | Always; the image scope is added only for a Compute Gallery image |
| Host-pool managed identity | Key Vault Secrets User on the credentials Key Vault | Always |
| Azure Virtual Desktop enterprise application | Desktop Virtualization Power On Contributor, or Power On Off Contributor plus Desktop Virtualization Virtual Machine Contributor, at subscription scope | Start VM on Connect or dynamic autoscaling, respectively |
| Azure Virtual Desktop enterprise application | Key Vault Secrets User on the credentials Key Vault | Dynamic autoscaling only, for session hosts created by the scaling plan |
| Host-pool managed identity and Azure Virtual Desktop enterprise application | Reader on the selected Disk Encryption Set | Host-pool identity whenever a DES is selected; enterprise application additionally when dynamic autoscaling is enabled |
| Policy user-assigned identity | VM, network, tag, monitoring, managed-identity, and disk permissions required by the enabled post-provisioning policies | Always created; optional permissions are assigned only when their features are enabled |

The host-pool managed identity is what Azure Virtual Desktop uses for Session Host Management
operations and their credential secrets. It is required even when no scaling plan is deployed.
The tested create/delete autoscale path submitted its Compute VM creation request as this same
host-pool managed identity. The Azure Virtual Desktop enterprise application still requires the
documented scaling-plan orchestration roles, and the deployment grants its dynamic-scaling access
before the plan is enabled.

## Session Host Configuration Script

The automated-host-pool policy uses
`scripts/Initialize-SessionHost.ps1`. This deployment-owned script configures the time zone,
FSLogix, local policy, Defender exclusions, and OS partition expansion. It does not install or
register the AVD Agent because Azure Virtual Desktop performs agent provisioning for automated
session hosts. The directly managed host-pool solutions continue to use the shared initializer,
which includes AVD Agent installation and registration.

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

### First Deployment: Template Spec Portal Forms

In the target Azure Commercial subscription, [publish the deployment forms](../../docs/get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms), including the optional automated host-pool form and Shared Services form if needed.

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

### Blue Button (Azure Commercial Alternative)

Use this only when publishing a Template Spec is not practical. The Template Spec portal form
remains the preferred path for every first deployment because it provides a durable, versioned form
and a working parameter file for later automation.

[![Deploy to Azure](../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FautomatedHostPools%2FautomatedHostPool.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FautomatedHostPools%2FuiFormDefinition.json)

The button targets files on the repository's `main` branch and becomes usable after this automated
host-pool feature is merged. There is no Azure Government button because the required preview API
is available only in Azure Commercial.

### Subsequent Deployments: PowerShell or CI/CD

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

## Extended parameter guidance

The entry template retains concise parameter help to reduce the published payload.
Detailed conditions and examples moved from emitted descriptions are retained below.
Types, defaults and validation remain defined in the Bicep entry template; networking
details and migration examples are in the [parameter guide](../../docs/reference/parameters.md#standard-host-pool-networking).

| Parameter | Detailed guidance |
| --- | --- |
| `availability` | Optional. Infrastructure redundancy for session hosts. AvailabilitySets creates one managed Availability Set and requires update headroom within its 200-VM limit. |
| `avdPrivateLinkPrivateRoutes` | Optional. AVD traffic routed through Private Link. All includes initial feed discovery, feed download, and remote session connections. |
| `avdServicePrincipalObjectId` | Optional. Object ID of the Azure Virtual Desktop service principal. Required when Start VM on Connect or dynamic scaling is enabled. |
| `backupPrivateDnsZoneIntegration` | Optional. Integrate Backup private DNS zones. False requires externally managed DNS; private endpoints remain enabled. |
| `backupRetentionDays` | Optional. Number of daily Azure Files snapshot recovery points retained when Shared Services creates the backup policy. |
| `credentialsKeyVaultResourceId` | Optional. Existing credentials vault ID. When empty, create one Premium AVD vault for credentials and any new CMKs. Existing encryption IDs remain independent. |
| `keyVaultEnablePurgeProtection` | Optional. Protect the new combined vault from purge during retention; defaults to true and is enforced for new CMK vaults. |
| `keyVaultRetentionInDays` | Optional. One retention interval for the new combined vault, from 7 to 90 days; defaults to 90. Existing vault settings are unchanged. |
| `customImageResourceId` | Optional. Compute Gallery image definition ID for the latest version at deployment time, or image version ID to pin a specific version. When supplied, the marketplace image parameters are ignored. |
| `deployDiskEncryptionSet` | Optional. Deploy a Disk Encryption Set for the deployment helper and session-host OS disks, with policy enforcement for session hosts. |
| `deploymentVirtualMachineSize` | Optional. VM size used by the temporary FSLogix deployment virtual machine. Select an available 2-vCPU SKU in the deployment region. |
| `deployPrivateEndpoints` | Optional. Deploy private endpoints for newly created Key Vault and Backup resources. Independent of AVD Private Link. |
| `diskEncryptionSetResourceId` | Optional. Existing Disk Encryption Set resource ID used by the deployment helper and session-host policy. |
| `domainJoinDeploymentVirtualMachine` | Optional. Join the deployment VM using the session-host domain, OU, and credentials. Requires AD DS or Entra Domain Services. Azure NetApp Files retains its automatic domain join. |
| `domainJoinPasswordSecretUri` | Optional. Versionless Key Vault secret URI containing the domain-join password. Defaults to DomainJoinUserPassword in credentialsKeyVaultResourceId. |
| `domainJoinUsernameSecretUri` | Optional. Versionless Key Vault secret URI containing the domain-join username. Defaults to DomainJoinUserPrincipalName in credentialsKeyVaultResourceId. |
| `domainJoinUserPrincipalName` | Conditional. Domain-join user principal name stored in a newly created Shared Services secrets Key Vault. |
| `dynamicScalingSchedules` | Required when deployDynamicScalingPlan is true. Complete named dynamic scaling schedules. Days may be grouped when they share a schedule. |
| `enableFSLogixBackup` | Optional. Register newly deployed FSLogix Azure Files shares for snapshot backup. When no existing vault is supplied, Shared Services creates the vault and policy. |
| `existingFilesBackupVaultResourceId` | Optional. Resource ID of an existing Recovery Services vault used to register newly deployed FSLogix Azure Files shares for snapshot backup. |
| `existingGlobalFeedResourceId` | Optional. Existing global-feed workspace resource ID. When supplied, the deployment does not create another global-feed workspace or endpoint. |
| `existingSharedActiveDirectoryConnection` | Optional. Indicates that the Azure NetApp Files account already has the required shared Active Directory connection. |
| `fslogixAppUpdateUserAssignedIdentityResourceId` | Optional. Existing user-assigned identity that automates Entra Kerberos application updates and consent. |
| `fslogixExistingLocalNetAppVolumeResourceIds` | Optional. Existing local Azure NetApp Files volume resource IDs used to configure FSLogix without deploying storage. Provide one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order. |
| `fslogixExistingLocalOfficeStorageAccountResourceIds` | Optional. Existing local Office Azure Files account IDs paired with Profile accounts in the same shard order. Required for Office when storage is not deployed; accounts must be distinct from all Profile accounts. |
| `fslogixExistingLocalProfileStorageAccountResourceIds` | Optional. Existing local Azure Files storage account resource IDs used to configure FSLogix without deploying storage. |
| `fslogixExistingRemoteNetAppVolumeResourceIds` | Optional. Existing remote Azure NetApp Files volume resource IDs used by FSLogix Cloud Cache. Provide none, one ID for Profile Container, or two IDs for Profile and Office Containers in profile-then-office order. |
| `fslogixExistingRemoteOfficeStorageAccountResourceIds` | Optional. Existing remote Office Azure Files account IDs paired with remote Profile accounts in the same shard order for Cloud Cache. |
| `fslogixOfficeProvisionedThroughputMiBps` | Optional. Office provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Office quota. |
| `fslogixOfficeStorageAccountNamePrefix` | Optional. Office Azure Files account prefix. Blank uses the naming convention; must differ from the Profile prefix. |
| `fslogixPrivateEndpoint` | Optional. Deploy private endpoints for newly created Azure Files resources. The Portal Private scenario enables this and disables public access. |
| `fslogixPrivateEndpointSubnetResourceId` | Conditional. Subnet for newly created Azure Files private endpoints. The Portal uses the common PaaS subnet; no session-host subnet fallback. |
| `fslogixProfileProvisionedThroughputMiBps` | Optional. Profile provisioned v2 throughput in MiB/s. Zero calculates recommended sizing from the Profile quota. |
| `fslogixProfileShareSizeInGB` | Optional. Profile share or NetApp volume quota in GiB. Office inherits this quota unless overridden for Azure Files. |
| `fslogixStorageService` | Optional. FSLogix storage backend. Azure Files media and NetApp service level are selected separately. |
| `imageVersion` | Optional. Exact marketplace image version. Session Host Configuration does not support the latest sentinel. |
| `keyVaultPublicNetworkAccess` | Optional. Public access for new credential/encryption vaults, independent of endpoints and allowlists. |
| `keyVaultServiceEndpointSubnetResourceIds` | Optional. Allowed subnet IDs with existing Microsoft.KeyVault service endpoints for new vaults. Does not modify subnets or adopted vaults. |
| `location` | Required. Azure region for session hosts and supporting resources. Automated host pools are supported only in Azure Commercial. |
| `operationsPrivateEndpointSubnetResourceId` | Conditional. Subnet for newly created Key Vault and Backup private endpoints. The Portal uses the common PaaS subnet. |
| `sessionHostCount` | Optional. Number of session hosts provisioned when dynamic scaling is disabled. Dynamic scaling schedules own initial and ongoing capacity when enabled. |
| `sessionHostVmApplications` | Optional. Authoritative ordered list of Azure Compute Gallery application version references assigned to automated session hosts through Azure Policy. References may select a specific version or use /versions/latest. Azure supports at most 25 VM Applications per VM. |
| `storageServiceEndpointSubnetResourceIds` | Optional. Allowed subnet IDs with existing Storage service endpoints for new Azure Files accounts. Does not modify subnets or adopted storage. |
| `updateLogOffDelayMinutes` | Optional. Minutes users have to sign out before an updated host is removed. Must be between 0 and 60 minutes. |
| `useEphemeralOsDisk` | Optional. Use an ephemeral OS disk. The selected VM size must support the requested placement and have sufficient cache or resource disk capacity for the image. |
| `virtualMachineAdminPassword` | Conditional. Local administrator password stored in a newly created Shared Services secrets Key Vault. |
| `virtualMachineAdminUserName` | Conditional. Local administrator username stored in a newly created Shared Services secrets Key Vault. |
| `vmAdministratorPasswordSecretUri` | Optional. Versionless Key Vault secret URI containing the local VM administrator password. Defaults to VirtualMachineAdminPassword in credentialsKeyVaultResourceId. |
| `vmAdministratorUsernameSecretUri` | Optional. Versionless Key Vault secret URI containing the local VM administrator username. Defaults to VirtualMachineAdminUserName in credentialsKeyVaultResourceId. |

## Session Host Availability

Automated host pools support Availability Zones when the selected VM SKU exposes zones in the
session-host region. The deployment stores the selected zones in ascending order regardless of the
order in the portal selection or parameter file. After session hosts exist,
Azure Virtual Desktop does not allow the zone list in Session Host Configuration to change. Where
Availability Zones are unavailable or unsuitable, select **Availability
Set** to create one managed Availability Set in the dedicated session-host resource group. The
deployment uses one resource-group-scoped Azure Policy `Modify` assignment to add that set before the Compute
resource provider processes each VM creation request.

The `Modify` evaluation does not submit that creation request as the policy assignment's
user-assigned identity. Azure Policy rewrites the in-flight request, and the principal that
submitted the VM request remains the caller. Live validation showed both initial Session Host
Management and create/delete autoscale VM creation using the host-pool managed identity. The policy
identity is used for remediation operations, not creation-time request mutation. The VM-creation
principal therefore needs access to every resource referenced by the resulting VM request.

Availability Zones and managed Availability Sets are mutually exclusive. Azure supports at most 200
VMs in one Availability Set. Session Host Update creates each replacement before deleting its
original VM, so the deployment requires the initial `sessionHostCount`, or the largest ramp-up or
ramp-down maximum from dynamic scaling schedules, plus `updateMaxVmsRemoved` to be no greater than
200. For example, the default update batch of one permits at most 199 active hosts. Availability Sets
also require `deleteOriginalVm: true`; otherwise retained original VMs permanently consume set
capacity. Failed VMs retained by `failedSessionHostCleanupPolicy` consume capacity as well and should
be included in operational headroom. The policy uses a `deny` conflict effect because Availability Set
membership is immutable after VM creation; requests where Azure cannot apply the set fail instead of
silently creating a host outside it. When required capacity exceeds 200 VMs, continue using the
automated host pool and select Availability Zones when supported, or select no infrastructure
redundancy. Availability Set capacity alone does not require switching to a standard host pool.

## Feature Parity with Standard Host Pools

The automated deployment uses Session Host Configuration for native VM creation and Azure Policy
for supported settings that the preview API does not expose. The following standard host-pool
capabilities are therefore available and are not feature gaps:

| Capability | Automated implementation |
| --- | --- |
| Availability Sets | Creates one managed Availability Set and uses a creation-time `Modify` policy assignment to place every host in it. The configured maximum plus update batch must not exceed 200. |
| OS disk size and guest partition expansion | The shared OS disk initiative modifies the VM request and deploys a separate Windows partition-expansion Run Command. |
| Encryption at host and accelerated networking | Policy modifies VM requests for host encryption. Accelerated networking targets NIC requests unless the payload identifies a private endpoint; other NICs are also in scope. Validate new host and private-endpoint NIC requests because Azure Policy evaluates the request payload. The portal form capability-gates the setting against the selected VM size and gallery image. |
| Guest Attestation integrity monitoring | Policy deploys the Guest Attestation extension for Trusted Launch and Confidential VMs. |
| AVD Insights monitoring | Policy deploys Azure Monitor Agent and associates the selected DCR and optional DCE. |
| FSLogix configuration and storage | The deployment composes the shared FSLogix module before host creation, then policy configures the session hosts. |
| FSLogix Azure Files backup registration | Shared Services creates or adopts the Recovery Services vault and Azure Files snapshot backup policy, then newly deployed shares are registered. |
| Disk Encryption Set and managed-disk network isolation | The DES is created before the temporary deployment helper and directly encrypts its OS disk. Policy injects the same DES into service-created session hosts and disables managed-disk public and export access when selected. |
| Ordered private customizations | Policy attaches the artifact identity and runs provisioning-time configuration or bootstrap actions from the private artifact source in input order. This is not the preferred path for independently installable applications. |
| Compute Gallery VM Applications | Preferred runtime delivery for software with an independent lifecycle. Select up to 25 Gallery application version references and their installation order. References can pin a specific version or use `latest`. One resource-group-scoped policy assignment maintains the complete ordered array on every session host. |

The remaining feature parity gaps are explicit boundaries of the automated management model:

| Standard host-pool capability | Automated-host boundary or alternative |
| --- | --- |
| Azure Dedicated Hosts | The preview API does not expose dedicated host or host-group placement. Use the standard host-pool deployment when physical host isolation is required. |
| IPv6 NIC configuration | Azure Virtual Desktop creates the NIC and its IP configurations. Policy cannot safely add the standard template's optional IPv6 configuration. |
| Session-host VM, OS disk, and NIC naming | Native Session Host Management accepts only a VM name prefix. Azure Virtual Desktop owns the resulting VM, OS disk, and NIC names, so the standard deployment's `SHNAME` naming patterns, starting index, and index padding cannot be applied. FederalAVD-created supporting resources still use the shared naming module. |
| Personal host pools and hibernation | Automated Session Host Management is limited to pooled host pools. Use the standard deployment for personal desktops and their hibernation workflow. |
| GPU extension auto-detection | Bake GPU drivers into the image or supply the required driver installation as an ordered private customization. |

Some differences are deployment-workflow boundaries rather than missing session-host features:

| Standard deployment workflow | Automated deployment workflow |
| --- | --- |
| Create or select one shared credentials/encryption Key Vault | The orchestrator uses Shared Services to create one combined vault or adopt existing production vaults. Role-specific inputs can reference the same resource. |
| Create or select the monitoring stack | The orchestrator uses Shared Services to create shared monitoring or adopt an existing AVD Insights DCR, Log Analytics workspace, and DCE. |
| Create or select a Recovery Services vault and configure backup | The orchestrator uses Shared Services to create or adopt the shared FSLogix vault and policy, then the core registers newly deployed shares. Service-managed pooled VMs are replaceable and are not individually backed up by this deployment. |

See the policy module's [capability matrix](policy/README.md#capability-matrix) and
[complete parity boundary](policy/README.md#complete-parity-boundary) for implementation details.

## Encryption and Storage Network Access

The portal form follows the standard host-pool control layout: Encryption at Host is configured on
the Session Hosts page, while disk and FSLogix storage key management are configured on the Zero
Trust Configuration page. Customer-managed disk encryption deploys a Disk Encryption Set and
customer-managed FSLogix encryption configures the new Azure Files storage accounts. The entry
creates at most one Premium AVD vault and one vault private endpoint. New credentials and CMKs
share that vault. Existing credentials and encryption vault IDs remain independently selectable,
and direct deployment parameters can supply separate existing CMK vaults for the consumers.
There is one retention input and one complete-name override. See the
[unified contract and parameter migration](../../docs/plan/architecture.md#existing-and-newly-created-key-vaults).

The automated entry orchestrator routes Key Vault ownership through Shared Services. For
production customer-managed encryption, create the shared encryption Key Vault through the
orchestrator or select an existing Shared Services vault. An existing Disk Encryption Set can
still be supplied with `diskEncryptionSetResourceId` through Bicep or a parameter file.

The form offers **Private connectivity** (default), **Public endpoint with service endpoints**,
and **Unrestricted public connectivity** (not recommended).
Private creates new PaaS endpoints with public access
Disabled, using one common subnet and DNS subscription. Public enables public access without
private endpoints or allowlists; authentication is still required.

Restricted requires at least one Azure Files subnet for new storage and defaults to the eligible
session-host subnet. Keep it selected; the omission warning is advisory if another subnet is
selected. Key Vault client subnets are optional. Restricted and Public permit unrestricted Backup
vault public access without a private endpoint. IP/CIDR rules and independent service controls
remain available in parameter files.

`storagePublicNetworkAccess` and `keyVaultPublicNetworkAccess` independently accept Disabled
(default), EnabledWithRestrictions, or Enabled; `backupPublicNetworkAccess` accepts Disabled/Enabled.
The preset exists only in the form, not the deployment contract. `deployPrivateEndpoints`
defaults true for new Key Vault/Backup endpoints; `fslogixPrivateEndpoint` defaults true for
new Azure Files. The common Portal subnet populates `operationsPrivateEndpointSubnetResourceId`
and `fslogixPrivateEndpointSubnetResourceId` as applicable. Required placement never falls
back to `virtualMachineSubnetResourceId`. Existing resource networking remains owner-managed.

The flat DNS inputs are `azureFilePrivateDnsZoneResourceId`, `azureKeyVaultPrivateDnsZoneResourceId`,
`azureBackupPrivateDnsZoneResourceId`, `azureBlobPrivateDnsZoneResourceId`, and
`azureQueuePrivateDnsZoneResourceId`. The **Integrate private DNS zones** checkbox controls
all namespaces, including Backup. Unchecked hides and clears the subscription/zone selectors
and exports `backupPrivateDnsZoneIntegration: false`; endpoints remain enabled and require
external DNS. The parameter defaults true, retaining the Backup zone requirement unless opted out.
Hidden/inactive PaaS subnet and zone values export empty strings.
AVD defaults to private host/feed routes for new feed workspaces and host-only private routes
for adopted feeds. Set `avdPrivateLinkPrivateRoutes: None` explicitly for public parameter-file
deployments. New monitoring defaults to existing AMPLS attachment in the form; the entry accepts
`azureMonitorPrivateLinkScopeResourceId` and disables workspace ingestion/query and DCE public
access when supplied. Adopted monitoring remains owner-managed.

`storageServiceEndpointSubnetResourceIds` and `keyVaultServiceEndpointSubnetResourceIds` are
optional empty-default string arrays forwarded to existing shared modules. Applicable service
endpoints must already exist, and selected host/helper subnets are never implicitly authorized.
The entry also exposes `storagePermittedIPs`, `keyVaultPermittedIPs`, `keyVaultPrivateEndpoint`,
`backupPrivateEndpoint`, `keyVaultPrivateEndpointSubnetResourceId` and
`backupPrivateEndpointSubnetResourceId`. Public policies and endpoint flags are independent;
service-specific inputs override the common endpoint/subnet defaults. Azure Files retains
`fslogixPrivateEndpoint` and `fslogixPrivateEndpointSubnetResourceId`. Export the form parameters,
edit advanced inputs and deploy/redeploy this same template. See the
[advanced inputs and migration example](../../docs/reference/parameters.md#standard-host-pool-networking).

Use [Shared Services](../sharedServices/README.md) or the [FSLogix Storage add-on](../add-ons/fslogixStorage/README.md)
when a separate/shared owner lifecycle is wanted, not merely for advanced networking. Pass its Profile and
applicable Office account outputs to the matching `fslogixExistingLocal*StorageAccountResourceIds`
inputs; preserve shard order and supply remote arrays separately when using Cloud Cache.
Adopting storage does not modify its networking or add host subnets to its allowlists. Simple resources,
including eligible CMK resources, can still be created inline. Automated has no Disk Access
endpoint workflow; `disableManagedDiskPublicNetworkAccess` remains an independent policy setting.

Automated Host Pools do not show the VM-recovery networking InfoBox: their Azure Files snapshot
backup/restore does not require vault private endpoints, even when a Recovery Services vault is created.
See [Microsoft's workload-specific guidance](https://learn.microsoft.com/en-us/azure/backup/backup-azure-private-endpoints-concept#recommended-and-supported-scenarios).
Storage networking and authorization requirements still apply. Verify the actual backup and
restore workflow for your cloud and configuration.

AVD retains independent `hostPoolPrivateEndpointSubnetResourceId`,
`workspaceFeedPrivateEndpointSubnetResourceId`, `globalFeedPrivateEndpointSubnetResourceId`,
`avdPrivateDnsZoneResourceId`, and `globalFeedPrivateDnsZoneResourceId` inputs.
The separately overridable AVD DNS subscription defaults to active PaaS DNS, otherwise Basics.
Route choices, public-access controls and global-feed reuse are unchanged.

### Networking parameter migration

Remove experimental `paasNetworking`, `privateEndpointSubnetResourceIds`, and
`privateDnsZoneResourceIds` objects; the established flat names above are restored.
Use the flat service-endpoint subnet arrays for Restricted. For IP rules or independent service
policies, configure the resource owners through parameter files before deployment and adopt their outputs.
The former Auto public mode is not supported, and private defaults do not preserve former
implicit VM-subnet placement. Regenerate form exports or migrate a customer-owned copy.
See [networking inputs](../../docs/reference/parameters.md#standard-host-pool-networking) and copy the
[starter parameters](../../customer-examples/parameters/automatedHostPools/example.automatedHostPool.parameters.json)
into `customer\parameters\automatedHostPools\` before customization.

Every endpoint is deployed in the Azure region of its selected
subnet's parent virtual network, including when that region differs from the resource group's
location.

The form shows PaaS Private DNS integration only when PaaS private endpoints are enabled and
this deployment creates an Azure Files storage account, credentials Key Vault, or encryption
Key Vault. Zone selectors appear only for their consumers: Azure Files for new file storage,
Key Vault for new vaults, and Backup/Blob/Queue for a new Recovery Services vault. Adopting
existing resources does not expose DNS controls for endpoints this deployment does not create.
Disabling storage deployment or selecting a profile solution other than FSLogix also removes
any DNS controls that would otherwise depend on a previously selected storage encryption setting.

AVD Private Link is configured separately from PaaS private endpoints. The automated deployment
supports the same route choices as the standard host pool:

- `HostPool`: private remote-session connections through the host-pool `connection` endpoint.
- `FeedAndHostPool`: adds the workspace `feed` endpoint for private feed download.
- `All`: adds or reuses the single global-feed workspace and its `global` endpoint for private
  initial feed discovery.

The separate **Enable AVD Private DNS Zone Integration** checkbox appears only when AVD Private
Link is enabled. The AVD **Private DNS zone subscription** selector defaults to the PaaS DNS
subscription (or the Basics subscription when PaaS DNS is inactive) and can select another accessible
subscription. Both AVD zone dropdowns use the AVD inventory and pass full zone
resource IDs to the deployment. Parameter-file zone IDs remain independently configurable. The deploying
identity must have permission to associate those zones with the private endpoints.
With integration enabled, **AVD Connection and Feed Private DNS Zone** is used for every route choice,
including `HostPool` (remote session connections only); workspace feed downloads
share that zone when selected. **Global Feed Private DNS Zone** appears only for `All` when no
existing global-feed workspace is detected and this deployment will create the global endpoint.
Disabling AVD DNS integration emits no AVD zone IDs. Disabling optional PaaS DNS integration
emits no File/Vault/Blob/Queue zone IDs, but new Backup endpoints still require their Backup zone.

When `existingFeedWorkspaceResourceId` is empty, the orchestrator creates a workspace and
control-plane resource group with shared, region-level production names. Before redeploying an
older environment that must retain its existing workspace, set `existingFeedWorkspaceResourceId`
to that workspace's resource ID.

When `existingFeedWorkspaceResourceId` is supplied, the workspace is treated as shared
infrastructure. The core preserves and appends its application-group reference. Shared Services
changes workspace public access or manages workspace-feed/global-feed endpoints only when those
options are explicitly selected in the orchestrator; otherwise the existing settings are
preserved.

The selected workspace's resource group also becomes the resource group for the host pool,
application group, and scaling plan, even if its name differs from the generated naming convention.
The deployment does not recreate or retag that existing resource group. Automated host pools
require the workspace to be in the deployment subscription; a mismatch fails explicitly. Keep
the selected control-plane region consistent with the workspace region.

Host-pool and workspace public network access remain explicit controls. Private DNS-zone groups are
created when DNS integration is enabled; otherwise DNS records must be managed separately.

The managed disk network-access control separately deploys policy that disables public network and
export access for session-host managed disks. It does not control FSLogix storage networking.

For persistent OS disks, the portal form exposes the same `diskSizeGB` choices as the standard
host-pool form. The automated deployment uses Azure Policy `Modify` to inject the selected OS disk
size into each VM creation request. The shared OS disk initiative deploys a separate partition
expansion Run Command, using the same script and policy as the standalone Session Host Policy
add-on. Initialization no longer expands the partition. Leave `diskSizeGB` at `0` to preserve
image capacity while still expanding available contiguous guest space, including on ephemeral
OS disks. A positive target adds a capacity-readiness check and size-specific completion marker.
Check both initialization and expansion success before admitting users. Existing successful
initialization commands are not forced to rerun by this change; the new expansion member is
evaluated independently and existing hosts require remediation as needed.

## Image Versions

Marketplace images require a concrete `imageVersion`. The Session Host Configuration API uses
`marketplaceInfo.exactVersion` and does not accept the `latest` sentinel supported by ordinary VM
image references. The portal form lists the versions available for the selected region, publisher,
offer, and SKU. Parameter-file deployments must provide one of those regional versions.

Compute Gallery images continue to use the selected gallery image-version resource ID.

## Image Updates

After an image build publishes a new version, run
[Update-AutomatedHostPoolImage.ps1](./Update-AutomatedHostPoolImage.ps1). Do not redeploy the
template. The script uses the host pool's native
[session host update](https://learn.microsoft.com/azure/virtual-desktop/session-host-update)
and runs these steps:

1. Confirms the host pool is automated and that no session host update is scheduled, running,
   paused, or in an error state.
2. Picks the target image:
   - Compute Gallery: the latest version of the current image definition. The version must be
     succeeded, published, not excluded from latest, targeted to the session host region, and fully
     replicated there.
   - Marketplace: the highest version available in the region.
   - You can override the target with `-ImageDefinitionResourceId` or `-ImageVersionResourceId`.
3. Exits without changes if that image is already configured, unless you pass `-Force`.
4. Updates the image in the Session Host Configuration with a PATCH that sends only `imageInfo`.
   Availability zones and Key Vault credential references are not sent, so the portal's zone and
   secret re-entry limitations do not apply.
5. Disables autoscale for this host pool on any assigned scaling plan, as Microsoft requires
   during an update. Other host pools on the same plan are not affected.
6. Starts the update immediately, or schedules it for `-ScheduledDateTime`. That time is wall-clock
   time in `-TimeZone`, which defaults to the host pool management time zone. A schedule must be in
   the future and no more than 14 days out.

`-MaxVmsRemoved`, `-LogOffDelayMinutes`, `-LogOffMessage`, and `-DeleteOriginalVm` override the
deployed batch settings for this update only. If you omit them, the update uses the host pool
management values. `-LogOffDelayMinutes` accepts values from 0 through 60, matching the Azure
portal limit.

The script doesn't wait for completion unless you pass `-WaitForCompletion`. With that switch, it
polls until the update finishes and re-enables autoscale only after the update succeeds. If you
don't wait, or the update fails or is cancelled, autoscale stays disabled. Run the script with
`-EnableScalingPlans` once the update is finished.

```powershell
# Preview without changing anything
.\deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1 -HostPoolName '<host-pool-name>' `
  -HostPoolResourceGroupName '<host-pool-resource-group>' -WhatIf

# Schedule tonight, two hosts per batch
.\deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1 -HostPoolName '<host-pool-name>' `
  -HostPoolResourceGroupName '<host-pool-resource-group>' `
    -ScheduledDateTime '2026-10-03 22:00' -TimeZone 'Eastern Standard Time' -MaxVmsRemoved 2

# Re-enable autoscale after a scheduled update completes
.\deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1 -HostPoolName '<host-pool-name>' `
  -HostPoolResourceGroupName '<host-pool-resource-group>' -EnableScalingPlans
```

Requirements:

- The Az.Accounts module, signed in to the host pool subscription. The script uses
  `Invoke-AzRestMethod`, so it works in every Azure cloud.
- `Desktop Virtualization Host Pool Contributor` (or `Contributor`) on the host pool, and
  `Desktop Virtualization Contributor` on any assigned scaling plan.
- Read access to the Compute Gallery image definition, or to the Marketplace image in the region.
- The image must be in the same subscription as the host pool, a service requirement for session
  host updates.
- Only one update can be scheduled or running per host pool, and Microsoft doesn't allow editing
  a scheduled update. To change one, cancel it in the portal and run the script again.

## Ephemeral OS Disks

Set `useEphemeralOsDisk` to `true` and select `CacheDisk` or `TempDisk` with
`ephemeralOsDiskPlacement`. The Compute SKU capability reports temporary-disk support as
`ResourceDisk`, but the AVD Session Host Configuration API requires `TempDisk`; the portal form
performs this translation. The template sends `diffDiskSettings.option: Local` through Session Host
Configuration. During the AVD preview, the portal form displays a read-only Standard SSD OS disk
type and submits `StandardSSD_LRS`; it ignores persistent-disk expansion by submitting
`diskSizeGB` as `0`. The source image OS disk size, plus the 1 GiB VM guest-state reservation for
Trusted Launch or Confidential VMs, must fit the selected VM size's cache or resource-disk
capacity. Data that must survive host replacement belongs in FSLogix or another durable service.

Ephemeral OS disk session hosts cannot be deallocated. Autoscaling is optional. This solution only
offers dynamic create/delete autoscaling and does not offer a power-management-only scaling-plan
selection. Do not attach a separate power-management-only scaling plan to the host pool. If dynamic
autoscaling is used, follow Microsoft's
[Dynamic Autoscaling recommendations for ephemeral OS disks](https://learn.microsoft.com/en-us/azure/virtual-desktop/deploy/session-hosts/ephemeral-os-disks?tabs=portal#dynamic-autoscaling-recommendations):
set `deployDynamicScalingPlan` to `true`, and set both `rampUpMinimumHostsPct` and
`rampDownMinimumHostsPct` to `100` in every `dynamicScalingSchedules` entry. Together, those two
schedule settings keep the minimum percentage of active hosts at 100% in every phase, making
autoscale create and delete hosts instead of attempting to start and deallocate them.

## Dynamic Autoscaling

Provide `avdServicePrincipalObjectId` for the Azure/Windows Virtual Desktop application (application
ID `9cdead84-a844-4324-93f2-b2e6bb768d07`) when `startVMOnConnect` or
`deployDynamicScalingPlan` is enabled. Start VM on Connect assigns Desktop Virtualization Power On
Contributor. Dynamic scaling assigns Desktop Virtualization Power On Off Contributor and Desktop
Virtualization Virtual Machine Contributor.

When Disk Encryption Set enforcement is enabled, the host pool permissions deployment assigns
Reader on the selected Disk Encryption Set to the automated host pool's system-assigned identity.
When dynamic scaling is also enabled, the current deployment additionally grants the same
resource-scoped role to the Azure Virtual Desktop enterprise application. These assignments
complete before Session Host Configuration and the later request that creates the initial VMs.

Subscription-scoped Azure Virtual Desktop roles remain conditional. If dynamic scaling is added
later, redeploy this template with `deployDynamicScalingPlan` enabled so its VM, power-management,
credential-secret, and optional Disk Encryption Set permissions are granted before the scaling plan
is created. Pregranting those subscription roles for an unused future feature would violate least
privilege.

Set `deployDynamicScalingPlan` to `true` to create a scaling plan. The deployment
creates preview pooled schedules with `scalingMethod: CreateDeletePowerManage`. Each
`dynamicScalingSchedules` entry is one complete schedule and owns its selected weekdays, phase
times, load-balancing algorithms, capacity thresholds, create/delete minimum and maximum host-pool
sizes, and ramp-down behavior. Schedule names are case-insensitively unique, and a weekday can
belong to only one schedule.

The `CreateDeletePowerManage` API method can perform both capacity and power operations. Setting
the minimum active-host percentage to 100% in every phase is what prevents the plan from trying to
deallocate ephemeral OS disk hosts and limits its capacity changes to creating and deleting hosts.

Ramp-down force logoff, wait time, notification message, and stop condition are schedule-specific
and apply during that schedule's ramp-down phase. The wait and notification fields are required in
the portal only when force logoff is enabled. Editable Grid placeholders do not populate row
properties, so the template normalizes intentionally omitted dropdown values to the displayed
behavior: `BreadthFirst` during ramp-up and peak, `DepthFirst` during ramp-down and off-peak, no
forced logoff, and `ZeroSessions` for the ramp-down stop condition. If force logoff is enabled and
its dependent fields are omitted in a direct deployment, the template uses a 30-minute wait and
"Save your work and sign out. This session host is being removed by autoscale." When force logoff
is disabled, the template submits a zero-minute wait and an empty notification message. The
template does not create a schedule; schedule names, weekdays, times, percentages, and host-count
limits remain required.

The deployment creates the scaling plan and schedules in a disabled state during control-plane setup,
then enables the host-pool assignment after the policy propagation wait. No separate initial
Session Host Management provisioning request is submitted when dynamic scaling is enabled. The
active schedule owns both initial and ongoing create, delete, start, and stop decisions.
`sessionHostCount` applies only when dynamic scaling is disabled. Do not run another scaling script
against the same host pool.

Session Host Management and the scaling plan update different parts of the automated host pool:

1. Session Host Management stores the VM configuration and performs initial provisioning, image
  updates, and configuration updates. The deployment first creates it without a `provisioning`
  block, which establishes the zero-host preparation state.
2. The scaling plan and its schedules are created with the host-pool reference disabled, so they
  cannot change capacity during policy setup or initial provisioning.
3. After the policy wait, the deployment enables the scaling-plan host-pool reference. The active
  schedule then establishes initial capacity and owns ongoing capacity within its configured minimum
  and maximum sizes.
4. When dynamic scaling is disabled, the deployment instead updates Session Host Management with
  `sessionHostCount` after the policy wait.

The deployment grants the Azure Virtual Desktop enterprise application Key Vault Secrets User on
the credentials vault before the scaling plan is activated. This allows schedule-driven create and
replacement operations to resolve the configured administrator and domain credential secret URIs.

## Policy Readiness

The deployment always creates a temporary deployment-helper VM. Before creating the Session Host
Configuration, a Run Command waits 90 seconds after the host-pool managed-identity role assignments
complete. This targeted delay reduces first-deployment validation failures caused by Azure RBAC
propagation. The helper also performs SessionDesktop friendly-name updates and optional FSLogix
storage operations. It uses the session-host subnet, which must allow outbound TCP 443 to the
`AzureResourceManager` service tag.

On **Operations and Monitoring**, the **Domain join deployment VM** checkbox appears beside the
deployment VM size for Active Directory Domain Services and Microsoft Entra Domain Services.
It is unchecked by default. Selecting it reuses the session-host domain name, organizational unit,
and domain-join credentials, including any existing Key Vault secret overrides. For parameter-file
deployments, set `domainJoinDeploymentVirtualMachine: true`; other identity solutions reject this
opt-in. When deploying Azure NetApp Files storage, the form hides the checkbox and submits `true`
because the helper must domain join. Parameter-file deployments also retain this automatic join.

The helper subnet needs domain-controller connectivity and DNS resolution when domain join is
enabled. Review the selected OU's policies for compatibility with the temporary Windows Server
helper and its Run Commands. Deleting the helper VM does not remove its AD computer account;
include that account in the customer's approved directory cleanup process.

When dynamic scaling is disabled, select the desired initial `sessionHostCount`. ARM first creates
Session Host Management without a provisioning request, which is the API's zero-host state. It then
deploys storage, policy assignments, and role assignments. Universal session-host configuration and
ownership assignments are always deployed. Optional policy definitions, assignments, and RBAC are
deployed only for the selected compute, encryption, networking, availability, monitoring, disk,
application, attestation, or customization capabilities.

A Run Command on the deployment helper VM waits five minutes for Azure Policy and role assignments
to propagate before ARM updates Session Host Management with the requested host count. When dynamic
scaling is enabled, the deployment activates the scaling plan after the same policy wait and the
active schedule determines initial capacity. Session Host Management uses `canaryPolicy: Auto` for
subsequent image and configuration updates.

Azure Policy assignment propagation is eventually consistent and ARM does not expose a separate
policy-readiness resource. The five-minute delay reduces the chance that initial hosts are created
before the assignments are effective, but it is not a policy-compliance probe. After deployment,
verify that the provisioned hosts received the required policy settings before placing the host pool
into production.

The optional VM Applications policy uses one assignment to own the complete ordered
`applicationProfile.galleryApplications` array. Updating the selected list can add, remove, reorder,
or replace application versions. It also replaces VM Applications added manually or by another
tool, so do not use another owner for this property in the dedicated session-host resource group.
The deployment does not publish applications. New hosts receive the array during creation; update
existing VMs separately to apply a changed list. Application installation remains asynchronous, so verify extension
state and application readiness before admitting users.

### Logon Availability And Asynchronous Configuration

> **Warning:** A successful automated-host-pool deployment, a successfully provisioned VM, or an
> AVD session host with status `Available` does not prove that post-provisioning Azure Policy has
> finished. `DeployIfNotExists` evaluation, identity attachment, Run Command creation, artifact
> download, and guest execution occur asynchronously for each host. A user can therefore be routed
> to a new host before its policy-deployed configuration and private customizations complete.

Private customizations run serially in the order supplied, but that ordering applies only after
Azure Policy starts the nested deployment on a host. It does not block AVD registration or user
logon, and hosts created together can reach the same customization at different times. ARM
deployment success confirms that the host-pool configuration and policy infrastructure were
submitted successfully; it is not a fleet-readiness signal.

Use private customizations for provisioning-time configuration, bootstrap actions, and documented
exceptions that cannot use a VM Application lifecycle. Do not use them as the default software
deployment mechanism. Independently installable software should provide meaningful install and
remove behavior and be published as a VM Application. Any remaining customization must tolerate a
short convergence window and have a clearly defined failure or retry procedure.

[Azure VM Applications](https://learn.microsoft.com/azure/virtual-machines/vm-applications) are
the preferred automated-host-pool mechanism for software that should remain outside the base image
and can be installed and removed independently. Publish a versioned package
to Azure Compute Gallery, then assign it to an existing VM through the VM's **Extensions +
applications** page, Azure CLI, PowerShell, REST, or ARM. VM Applications support install, update,
and remove commands, application ordering, regional package replication, and per-VM deployment
status. They provide explicit versioning and removal behavior without requiring a new image version.

Treat a direct VM Application assignment as instance-specific on an automated host pool. It does
not update Session Host Configuration, automatically target later autoscale hosts, or survive VM
replacement as an intended fleet declaration. Use Azure Policy or owned automation when every
current and future host must receive the VM Application, and validate that workflow against the
service-managed VM lifecycle. VM Application installation is also asynchronous. The optional
`treatFailureAsDeploymentFailure` field defaults to `true` and reports application lifecycle
failure through VM provisioning; set it to `false` for nonblocking apps. This setting does
not by itself prove that AVD will withhold the host from user routing. Apply the same readiness and
access controls used for private customizations when the application is required before logon.

### Publish and Assign FederalAVD Artifacts as VM Applications

FederalAVD can publish selected artifact ZIPs as Azure Compute Gallery VM Applications. Publication
remains separate from host-pool deployment so uploading an artifact cannot silently make it an
assigned application:

1. Run `Update-ImageArtifacts.ps1` to package and upload the artifact ZIP.
2. Declare the package, immutable version, lifecycle commands, and replication regions in
   `customer/parameters/imageManagement/vmApplications.json`.
3. Run `Publish-VMApplications.ps1`. It creates only the declared Gallery application definitions
   and versions, uses the Image Management identity for private blob access, waits for regional
   replication, and returns each application-version `packageReferenceId`.
4. Add those IDs to the automated host pool's ordered `sessionHostVmApplications` parameter and
  redeploy this solution. To track the newest eligible version, replace the final semantic version
  with `latest`, for example `<applicationResourceId>/versions/latest`. The portal form offers both
  specific versions and `latest` for each application.
5. Update existing VMs separately after changing the assignment. A newer `latest` version alone
  does not make an older resolved version noncompliant, so remediation alone does not force an
  upgrade. Future hosts receive the policy-owned declaration during creation.

```powershell
$publishedApplications = .\deployments\Publish-VMApplications.ps1 `
    -ManifestPath '.\customer\parameters\imageManagement\vmApplications.json' `
    -GalleryResourceId '<computeGalleryResourceId>' `
    -StorageAccountResourceId '<artifactsStorageAccountResourceId>'
```

The host-pool deployment does not run the publisher and the publisher does not update
`sessionHostVmApplications`. Keep these as distinct pipeline approval stages: package, publish,
then assign. See the [end-to-end automation guide](../../docs/operate/automation-pipelines.md#optional-step-3a-publish-vm-applications)
and [host-pool management strategy](../../docs/plan/host-pool-types.md#choose-application-delivery-separately)
for the complete operating model. See [when session hosts get apps](../../docs/vm-applications.md#when-session-hosts-get-apps).

Configuration-only artifacts and packages without meaningful uninstall behavior should remain
image-build or private-customization artifacts unless their VM Application lifecycle is explicitly
defined.

Do not make a critical logon prerequisite depend only on asynchronous customization unless another
control prevents user access until configuration is verified. Examples include profile-container
access, security controls required before user access, authentication dependencies, and software
without which the assigned workload cannot function.

FSLogix illustrates this boundary. This deployment provisions FSLogix storage before host creation,
but the session-host registry configuration is applied later by a policy-deployed Run Command. A
user who reaches a host before that command succeeds can encounter a blocked or inconsistent logon.
After the policy applies, this solution enables FSLogix `PreventLoginWithFailure` and
`PreventLoginWithTempProfile`, so a profile attachment failure blocks logon instead of falling back
to a temporary or local profile. Those settings protect profile integrity, but they do not prevent
an early connection attempt before asynchronous FSLogix configuration has converged.

For production environments, consider managing FSLogix and similarly critical settings through
Intune or another continuously enforced configuration-management platform. Bake stable
prerequisites into the image when practical. Intune is also asynchronous, so align device
enrollment, compliance, application assignment, and access controls with the organization's host
readiness process rather than assuming enrollment alone blocks logon.

Before enabling broad user access or treating newly created capacity as ready:

1. Confirm every expected session host is registered and healthy in AVD.
2. Confirm the relevant policy assignments report each host compliant.
3. Confirm `ConfigureSessionHost` and every required private-customization Run Command completed
  successfully on each host.
4. Review `C:\Windows\Logs\<customization-name>.log` for artifact or guest-configuration failures.
5. Define monitoring and an operational response for hosts that remain noncompliant, fail a Run
  Command, or become available before configuration converges.

The FSLogix storage template remains independently deployable. Automated session-host policy is an
internal part of this deployment and is not published or supported as a separate deployment.
