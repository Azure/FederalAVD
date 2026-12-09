# Image Validation Add-On

![Graphic highlighting image validation process](../../../docs/images/imageValidation.png)

[main.bicep](./main.bicep) deploys infrastructure for a scheduled validation VM
into a new or existing resource group: Windows PowerShell Function App, runtime storage, encryption
keys in a new or existing encryption Key Vault, storage encryption identity, VM NIC,
and VM Template Spec.
It creates a Windows Dedicated App Service plan unless an existing plan is
selected. Disk encryption and disk-access infrastructure are optional.

The timer deploys a VM from the latest image version in the selected Compute
Gallery image definition. Security teams can scan this VM before approving an
image. The add-on does not perform security approval or promote an image itself.

## Parameters

Infrastructure uses the [shared naming convention](../../../docs/naming-convention.md),
like Session Host Replacer and Storage Quota Manager. Empty name parameters
generate names; nonempty values remain complete overrides under the original
parameter names. The resource group and VM names remain explicit. Changing a
name can create a different resource; it does not migrate an existing deployment.

| Parameter | Default / requirement |
| --- | --- |
| `resourceGroupName` | Required target resource group name |
| `createResourceGroup` | `true` preserves the legacy create/update behavior; `false` requires an existing group and leaves its location and tags untouched. The Portal derives this from the New/Existing selection |
| `namingConvention` | Shared CAF-aligned defaults: `resourceType`, `workload`, `purpose`, `location`, hyphen delimiter, `avd` workload; accepts the shared typed convention |
| `identifier` | Empty uses the resource group name; per-app purposes append `-imgv`. Choose a short identifier if a generated name exceeds its Azure limit |
| `namingResourceTypeCodes` | `{}`; partial resource-type abbreviation overrides, with unspecified keys retaining shared defaults |
| `functionAppName`, `storageAccountName` | Empty generates globally unique names with the shared scope hash and Storage compaction; otherwise complete overrides |
| `applicationInsightsName` | Empty generates a name; Insights is created only when a workspace is supplied |
| `keyVaultName` | Empty generates a new encryption vault name using the `imgv` purpose and owning-scope hash; ignored when `encryptionKeyVaultResourceId` is supplied |
| `encryptionKeyVaultResourceId` | Empty creates an encryption vault; otherwise reuse an existing Premium, RBAC-enabled vault without changing its settings or networking; still creates solution keys and key-scoped role assignments |
| `userAssignedIdentityName` | Empty generates the storage encryption identity name; the Function runtime uses a separate system-assigned identity |
| `templateSpecName` | Empty generates the VM deployment Template Spec name |
| `virtualMachineName` | Required explicit validation VM name, limited to 15 characters |
| `diskName`, `networkInterfaceName` | Empty uses `<virtualMachineName>-osdisk` and `<virtualMachineName>-nic`; otherwise complete overrides |
| `location` | Defaults to the subscription deployment location; used for infrastructure, the VM, and a newly created resource group. An adopted group's location is independent |
| `appServicePlanName` | Empty generates a name using the `imgv` purpose; otherwise a complete override for a new plan |
| `appServicePlanResourceId` | Empty creates a plan; otherwise use an existing same-region Windows Dedicated plan supporting Always On and the selected networking |
| `appServicePlanSku` | `P0v3`; also accepts `P1v3`, `P2v3`, `P3v3`; ignored for an existing plan |
| `imageVersionResourceId` | Required existing Compute Gallery image version ID; the timer derives its image definition from this ID |
| `imageLicenseType` | `Windows_Client`; also accepts `Windows_Server` |
| `virtualMachineSize` | Required VM size compatible with the image, security settings, and region |
| `keyVaultResourceId` | Required existing credentials vault ID containing `LocalAdminUsername` and `LocalAdminPassword`; enable template deployment and authorize deployment principals |
| `virtualMachineSubnetResourceId` | Required existing validation-VM subnet; independent of infrastructure endpoint placement and firewall allowlists |
| `privateIPAddress` | Required available static IPv4 address in the VM subnet |
| `functionAppNetworkingConfig` | `{}`; SQM's typed independent `storage` and `functionApp` policies, each defaulting to disabled public access and private endpoints |
| `keyVaultNetworkingConfig` | `{}`; independent policy for a new encryption vault, with the same secure defaults; ignored for a reused encryption vault; never changes the existing credentials vault |
| `functionAppDelegatedSubnetResourceId` | Empty; required for private runtime Storage; same-region `Microsoft.Web/serverFarms`-delegated outbound subnet, separate from endpoint placement |
| `privateEndpointSubnetResourceIds.storage` | Required for runtime Storage or new encryption-vault private endpoints; existing nondelegated subnet; never inferred from the VM subnet |
| `privateEndpointSubnetResourceIds.functionApp` | Required for the Function App private endpoint; independent of Storage endpoint placement |
| `privateDnsZoneResourceIds` | `{}`; optional `blob`, `websites`, and `vault` existing zone IDs; omitted values require approved external DNS |
| `diskEncryptionSetName` | Empty disables the disk encryption set; otherwise creates a set and its encryption key |
| `diskEncryptionType` | `EncryptionAtRestWithPlatformAndCustomerKeys`; also accepts `EncryptionAtRestWithCustomerKey` and `ConfidentialVmEncryptedWithCustomerKey`; used only when a disk encryption set is created |
| `diskAccessName` | Empty; supply a name when selecting `diskNetworkAccess: AllowPrivate` |
| `diskNetworkAccess` | `DenyAll`; also accepts `AllowAll`, `AllowPrivate`; currently not enforced on the managed disk, as described under [limitations](#current-limitations) |
| `diskControllerType` | `SCSI`; also accepts `NVMe` |
| `securityType` | `TrustedLaunch`; also accepts `Standard`, `ConfidentialVM`; verify image/VM-size compatibility |
| `acceleratedNetworking`, `bootDiagnostics`, `encryptionAtHost`, `secureBoot`, `vTpm`, `integrityMonitoring` | Each defaults to `true`; integrity monitoring deploys the Guest Attestation extension |
| `artifactsContainerUri` | Empty; container URI for relative artifact blob names |
| `artifactsUserAssignedIdentityResourceId` | Empty; existing artifact identity attached to the VM when supplied |
| `virtualMachineCustomizations` | `[]`; artifact customizations, described below |
| `schedule` | `0 0 21 * * *`; six-field Functions NCRONTAB expression or supported app-setting reference |
| `timeZone` | `UTC`; also accepts Eastern, Central, Mountain, and Pacific Windows Standard Time identifiers |
| `logAnalyticsWorkspaceResourceId` | Empty disables Insights and Function logs; otherwise uses the existing workspace |
| `privateLinkScopeResourceId` | Empty uses public Insights ingestion/query when monitoring is enabled; supply an existing configured AMPLS for private monitoring |
| `tags` | `{}`; resource-type-keyed tag objects, described below |

There is no public `functionAppAppSettings` or `runCommandSettings` parameter.
The entry template builds the runtime settings and packages the repository timer.
The `generatedNames` output reports resolved names, including explicit overrides.
Infrastructure naming uses the deployment subscription, explicit resource group,
location, and cloud, not the gallery or credentials vault's owning scope.
The hosting plan and encryption vault use the short `imgv` purpose; the vault's
scope hash distinguishes resource groups without exhausting its 24-character budget.
For vault reuse, `generatedNames.keyVaultName` instead reports the selected existing name.

### Resource group ownership

The Portal uses `Microsoft.Common.ResourceGroupSelector` with both existing and new
groups enabled in the selected subscription. It remains a subscription-scoped
deployment and passes the selected name through the existing `resourceGroupName`
parameter. New selects `createResourceGroup: true`; Existing selects `false`.

For an existing group, the template skips the resource-group create/update operation
entirely. Its location and tags are not modified, including when its location differs
from the selected resource region. Resource-group tag entries are ignored in this
mode; newly deployed resources still receive their selected tags. For a new group,
creation precedes the resource-group-scoped modules.

Parameter-file callers must explicitly set `createResourceGroup: false` to adopt a
group without managing it. Omission retains the original create/update behavior;
`true` can update an existing group's tags and requires its existing location.

## Runtime behavior

[run.ps1](./scripts/run.ps1) authenticates with the Function's managed identity
and then:

1. Lists image versions under the definition derived from `imageVersionResourceId`
   and selects the numerically highest version returned.
2. Requests replication status and waits for aggregate replication `Completed`
   and provisioning `Succeeded`. Polls are 30 seconds apart, with a 60-attempt limit.
3. Looks up the named validation VM. HTTP 404 means no existing VM; other lookup
   errors terminate the run.
4. If the VM's image version name differs, requests force deletion and polls until
   the VM lookup returns 404, with the same polling interval and attempt limit.
5. Submits an incremental deployment using the VM Template Spec and the latest
   image version, forwarding typed Boolean settings, VM tags, and customizations.

The timer still submits a deployment when the VM already uses the latest version;
it skips deletion in that case. It logs **deployment submitted**, not deployment
succeeded. Check ARM deployment status and artifact results separately.

The [VM wrapper](./modules/validationVirtualMachine.bicep) reads credentials from
the existing credentials vault, reuses the named NIC, and composes the shared VM,
Guest Attestation, and artifact customization modules. The NIC is retained on VM
deletion; the shared VM module configures OS-disk deletion.

### Artifact customizations

Customizations use the shared
[artifact input type](../../shared/modules/orchestration/customizations/types.bicep),
not inline Run Command scripts:

```json
{
  "artifactsContainerUri": "https://<storage-account>.blob.<cloud-storage-suffix>/artifacts",
  "artifactsUserAssignedIdentityResourceId": "/subscriptions/<subscription>/resourceGroups/<image-management-group>/providers/Microsoft.ManagedIdentity/userAssignedIdentities/<identity>",
  "virtualMachineCustomizations": [
    {
      "name": "Example",
      "blobNameOrUri": "Example.zip",
      "arguments": "-Mode Test",
      "successExitCodes": "0,3010"
    }
  ]
}
```

Each entry requires `name` and `blobNameOrUri`; `arguments` and comma-separated
`successExitCodes` are optional. Blob names are relative to the container; full
HTTP/HTTPS URIs are also supported by the shared workflow. Copy and package
artifacts following the [artifacts guide](../../../docs/artifacts-guide.md).
Do not put secrets in arguments.

The wrapper runs customizations only when **both** the artifact identity ID and
customization array are nonempty, including when using full URIs. Provision the
identity's Storage Blob Data Reader access and VM-to-artifact network connectivity
before deployment; this add-on grants identity assignment rights, not blob read
access on the artifact store.

## Encryption vault creation or reuse

The credentials vault (`keyVaultResourceId`) and encryption vault serve separate
purposes. By default, the add-on creates an encryption vault. To reuse one, select
**Function App > Encryption Key Vault > Use existing**, or supply
`encryptionKeyVaultResourceId` in a parameter file:

```json
{
  "encryptionKeyVaultResourceId": {
    "value": "/subscriptions/<security-subscription>/resourceGroups/<shared-group>/providers/Microsoft.KeyVault/vaults/<encryption-vault>"
  }
}
```

Reuse supports another resource group or subscription in the same tenant.
The deployment does **not** redeploy the adopted vault, change its RBAC permission
model, tags, firewall, private endpoints, or DNS. New-vault name overrides,
`keyVaultNetworkingConfig`, and `privateDnsZoneResourceIds.vault` are ignored.
The form hides those controls and clears their outputs. A reused vault does not
create an endpoint or contribute a shared endpoint-subnet requirement.
Selecting **Create new** clears a previously selected existing-vault ID.

The add-on still owns its solution keys: a key named after the resolved runtime
Storage account, plus a key named after `diskEncryptionSetName` when selected.
The shared CMK module creates/updates those keys and their rotation policies,
creates the storage encryption identity, and grants key-scoped encryption access.
The optional disk encryption set receives access scoped to its own key, in the
vault's owning subscription and resource group. Use solution-unique key names;
do not select names of keys managed by another deployment.

Before reuse, the operator must verify:

- The vault is **Premium** (this solution creates RSA-HSM keys), uses **Azure RBAC**,
  and has **soft delete and purge protection** enabled.
- The vault is in the workload region and tenant; this also satisfies the
  optional disk-encryption-set region requirement.
- Encryption services can reach/use the vault through its existing approved
  networking and trusted-service configuration. Reuse will not repair connectivity.
- The deployment principal has permission to deploy keys/rotation policies and
  assign roles at the destination vault/key scopes, including cross-subscription
  deployment permissions when applicable.

These are prerequisites, not configuration changes or guarantees made by the
resource picker. Validate the selected vault before deployment. See Microsoft's
[Storage CMK requirements](https://learn.microsoft.com/azure/storage/common/customer-managed-keys-configure-existing-account)
and [managed-disk CMK restrictions](https://learn.microsoft.com/azure/virtual-machines/disk-encryption).
When switching an existing deployment to reuse its current vault, retain all
other names and supply that vault's full ID. This is not a key/data migration;
use an approved migration process before pointing existing encrypted resources
at a different vault.
Older deployments may retain a vault-scoped disk-encryption role assignment:
incremental deployments do not remove it when adding the key-scoped assignment.
Review and remove obsolete permissions through the approved operator process.

## Networking

The validation VM uses required `virtualMachineSubnetResourceId`, independently
of infrastructure networking. The deployment parameters follow
[Storage Quota Manager's networking model](../storageQuotaManager/README.md):
Storage, Function App inbound/SCM, and the new encryption vault each have
independent public-access modes, private endpoints, IP/CIDR rules, and
service-endpoint subnet rules. Reused encryption vaults and the existing
credentials vault are not reconfigured.

The Portal uses SQM's Networking step, with the same controls, labels, and defaults:

- **Enable public access** defaults off and controls Function inbound/SCM access.
- **Enable virtual network integration** defaults on.
- **Inbound Access** selects approved public-access subnets or the Function private
  endpoint and its optional Azure Private DNS integration.
- **Outbound Access** selects the separately delegated Function integration subnet.
- **Connected Storage Network Access** selects **Public - all networks**,
  **Public restricted - service endpoints**, or **Private - private endpoints**
  (the default with integration enabled), together with the corresponding Storage
  endpoint, DNS, or approved Storage subnets. Disabling integration forces public
  runtime Storage and clears endpoint, DNS, and subnet selections.

The only additional Networking control is **Encryption Key Vault private DNS zone**.
A newly created vault follows Connected Storage's policy and endpoint subnet;
an adopted vault is not reconfigured. For restricted Storage access, every selected
Storage access subnet must also have `Microsoft.KeyVault` service endpoints when
creating a vault. Configure those endpoints beforehand; the deployment does not
modify subnets. IP/CIDR allowlists and independent vault policies remain available
through deployment parameters.

Each service policy accepts `publicNetworkAccess` (`Disabled`,
`EnabledWithRestrictions`, or `Enabled`), `privateEndpoint`, `permittedIPs`, and
`serviceEndpointSubnetResourceIds`. Function/Storage policies live under
`functionAppNetworkingConfig.storage` and `.functionApp`; common defaults can
also be set on that object. Vault policy is `keyVaultNetworkingConfig`.
Omitted fields use disabled public access, private endpoints, and empty allowlists.
Restricted public access requires explicit rules or a private endpoint. With a
Function App private endpoint, restricted public access requires IP/CIDR rules;
App Service does not support service-endpoint restrictions in that combination.

Storage and new-vault endpoints require `privateEndpointSubnetResourceIds.storage`;
Function inbound endpoints require `privateEndpointSubnetResourceIds.functionApp`.
The slots may select the same eligible subnet or different ones.
Outbound integration uses the separate `functionAppDelegatedSubnetResourceId`
and is required for private or subnet-restricted runtime Storage. It cannot share
either selected endpoint subnet. When runtime Storage is restricted
without a private endpoint and outbound integration is selected, explicitly include
the outbound subnet in the Storage service-endpoint allowlist. It is not injected
into any allowlist automatically. VM-subnet selection grants no PaaS access.

Subnets and service endpoints remain customer-managed. Preconfigure
`Microsoft.Storage` (same region) or `Microsoft.Storage.Global` where supported,
`Microsoft.Web` for Function inbound rules, and `Microsoft.KeyVault` for vault
rules. The form inventories existing eligible subnets and warns about unloaded
or paginated inventories; parameter-file deployments can supply other approved
full IDs. It never enables service endpoints or modifies existing subnets.
VM, outbound, private-endpoint, and service-endpoint subnet pickers exclude
Bastion, Firewall, Gateway, and Route Server reserved subnets. Endpoint placement
also excludes delegated subnets and the selected outbound integration subnet.
Azure Private DNS integration is optional per the SQM workflow; when disabled,
the operator must provide working approved external DNS.

### Parameter-file compatibility

**Breaking networking migration:** the legacy combined topology inputs are removed,
not retained as aliases. Resource-name parameters remain compatible optional
overrides, and the naming configuration from this PR is unchanged.

**For redeployment, retain every existing name.** In the Portal, enable
**Tags + Naming > Optional Generated-Name Overrides > Override generated resource names** and supply the
existing app, storage, vault, identity, plan, Insights, Template Spec, disk, and
NIC names. Selecting an existing plan still takes precedence over its name override.
Selecting an existing encryption vault likewise takes precedence over a new-vault
name override and leaves that vault's networking unchanged.
Turning overrides off deliberately clears them and opts into generated names.
When both Function App and Storage names are explicit, their original private
endpoint/NIC patterns are retained; generated deployments use the shared
endpoint patterns. The encryption vault endpoint retains `pe-<vault-name>` in
both cases. Existing resources are not automatically discovered or migrated.

Update existing parameter files explicitly:

| Removed input | Replacement |
| --- | --- |
| `subnetResourceId` | `virtualMachineSubnetResourceId`; also supply `.storage` and/or `.functionApp` under `privateEndpointSubnetResourceIds` for selected endpoints |
| `endpointType: private` | Default empty service policies; supply endpoint placement, outbound integration, and working Azure/private external DNS |
| `endpointType: service` | Set both Function/Storage and vault policies to `publicNetworkAccess: EnabledWithRestrictions`, `privateEndpoint: false`; explicitly supply each allowlist |
| `endpointType: public` | Set both Function/Storage and vault policies to `publicNetworkAccess: Enabled`, `privateEndpoint: false` |
| `azureBlobPrivateDnsZoneResourceId` | `privateDnsZoneResourceIds.blob` |
| `azureFunctionAppPrivateDnsZoneResourceId` | `privateDnsZoneResourceIds.websites` |
| `azureKeyVaultPrivateDnsZoneResourceId` | `privateDnsZoneResourceIds.vault` |

To reproduce the former service topology, explicitly allow both VM and outbound
subnets for runtime Storage and Function inbound access, and only the VM subnet for
the encryption vault. Review whether each rule is actually needed instead of
automatically carrying forward this coupling. Older independent flat per-service
parameters must also be moved into the corresponding typed policy object.

There are no compatibility aliases or automatic customer-file changes.
The earlier draft's `privateEndpointSubnetResourceIds.sharedResources` is replaced
by explicit `.storage` and `.functionApp` slots. The existing
`functionAppNetworkingConfig` parameter name is retained; the Portal supplies the
same Storage/Function policy shape as SQM's `infrastructureNetworkingConfig`.

Storage and Key Vault retain `AzureServices` bypass; app/SCM retains `AzureCloud`.
Network access does not replace managed-identity authorization. Pre-create selected
private DNS zones and VNet links, then verify DNS, routing, NSGs, delegation, available
addresses, runtime Storage connectivity, and any required SCM access. Monitoring remains
independent.

## Encryption and permissions

The entry creates a Premium, RBAC-enabled, soft-delete/purge-protected encryption
vault. The shared CMK module provisions a storage-named HSM key, rotation policy,
and dedicated encryption identity with key access before Function infrastructure.
When `diskEncryptionSetName` is nonempty, it also provisions that key, the disk
encryption set, and its vault access. The existing `keyVaultResourceId` remains
the VM credentials vault and is not replaced by this encryption vault.

The Function runtime uses a system-assigned identity. The entry grants it:

- Virtual Machine Contributor on the validation resource group.
- A custom subnet-join role on the VM's virtual network.
- A custom Key Vault template-deployment role on the credentials vault.
- Reader on the selected gallery and, when created, the disk encryption set.
- Template Spec Reader on the VM Template Spec.
- Managed Identity Operator on the artifact identity, only when supplied,
  using that identity's resource group/subscription.

The shared Function module assigns runtime host-storage roles. The native timer
uses blob storage; queue/table configuration is disabled by this entry.
The deployment principal needs permissions to create resources/custom roles,
assign roles, join subnets, configure endpoints/DNS, provision keys, and retrieve
deployment credentials. ARM resource ordering does not prove RBAC propagation.
Validate initial deployment, redeployment, runtime startup, and key access in
the target cloud.

## Tags

The Portal uses `Microsoft.Common.TagsByResource`. Parameter files should supply
objects keyed by Azure resource type:

```json
{
  "tags": {
    "Microsoft.Resources/resourceGroups": { "Environment": "Test" },
    "Microsoft.Web/sites": { "Environment": "Test" },
    "Microsoft.Storage/storageAccounts": { "Environment": "Test" },
    "Microsoft.Compute/virtualMachines": {
      "Environment": "Test",
      "Purpose": "ImageValidation"
    }
  }
}
```

The entry selects the resource group (when created), NIC, vault, and disk-encryption-set tag objects
directly, and passes the resource-type map to other shared modules. Only
`Microsoft.Compute/virtualMachines` tags are serialized into the timer's `tags`
setting and forwarded to VM deployments. A flat tag object is not a uniform
tagging contract for this add-on. For ARM parameter files, wrap the map inside
the parameter's `value` object.
The Portal offers only categories consumed by deployed resources, not role
assignments, disk accesses, diagnostic settings, or existing Private Link Scopes.

## Deploy with PowerShell

Save a plain input object under the git-ignored
[customer area](../../../customer/README.md), for example
`customer\parameters\imageValidation\infrastructure.json`. Replace explicit names,
resource IDs, and DNS zones for your cloud before using this private-mode example:

```json
{
  "resourceGroupName": "rg-test-imgv",
  "identifier": "test",
  "virtualMachineName": "vm-test-imgv",
  "imageVersionResourceId": "/subscriptions/<subscription>/resourceGroups/<image-group>/providers/Microsoft.Compute/galleries/<gallery>/images/<definition>/versions/1.0.0",
  "keyVaultResourceId": "/subscriptions/<subscription>/resourceGroups/<credentials-group>/providers/Microsoft.KeyVault/vaults/<credentials-vault>",
  "virtualMachineSubnetResourceId": "/subscriptions/<subscription>/resourceGroups/<network-group>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<vm-subnet>",
  "privateIPAddress": "10.0.0.4",
  "virtualMachineSize": "Standard_D4s_v5",
  "functionAppDelegatedSubnetResourceId": "/subscriptions/<subscription>/resourceGroups/<network-group>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<integration-subnet>",
  "privateEndpointSubnetResourceIds": {
    "storage": "/subscriptions/<subscription>/resourceGroups/<network-group>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<storage-endpoint-subnet>",
    "functionApp": "/subscriptions/<subscription>/resourceGroups/<network-group>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<app-endpoint-subnet>"
  },
  "privateDnsZoneResourceIds": {
    "blob": "/subscriptions/<subscription>/resourceGroups/<dns-group>/providers/Microsoft.Network/privateDnsZones/<cloud-blob-zone>",
    "websites": "/subscriptions/<subscription>/resourceGroups/<dns-group>/providers/Microsoft.Network/privateDnsZones/<cloud-app-zone>",
    "vault": "/subscriptions/<subscription>/resourceGroups/<dns-group>/providers/Microsoft.Network/privateDnsZones/<cloud-vault-zone>"
  }
}
```

From the repository root, after selecting an authorized subscription and cloud:

```powershell
$inputs = Get-Content customer\parameters\imageValidation\infrastructure.json -Raw |
    ConvertFrom-Json -AsHashtable
New-AzSubscriptionDeployment -Name image-validation -Location eastus `
    -TemplateFile deployments\add-ons\imageValidation\main.bicep `
    -TemplateParameterObject $inputs
```

## Portal form and Template Specs

The [form](./uiFormDefinition.json) contains five steps:

1. **Basics:** subscription, resource region, and an existing/new resource-group
   selector. Existing groups retain their location and tags.
2. **Virtual Machine:** size, gallery/image, credentials, VM subnet/IP,
   security, disk settings, and artifact customizations.
3. **Function App:** new/existing plan, schedule/time zone, new/existing encryption
   vault, and monitoring.
   Monitoring defaults to enabled in the form, whereas parameter-file deployments omit
   monitoring by default. AMPLS selection is independent of service networking.
4. **Networking:** SQM's public-access and VNet-integration checkboxes, Inbound
   Access, Outbound Access, and Connected Storage Network Access, plus vault DNS
   for a new encryption vault. Function and Storage endpoint placement and DNS
   integration are independent.
5. **Tags + Naming:** explicit VM and disk encryption set names, infrastructure
   identifier, opt-in custom resource-type abbreviations, opt-in complete name overrides,
   and resource-type tags. All resource-name inputs except the Basics resource group
   are centralized here. Supporting names are generated unless overridden, as with
   SHR/SQM; this affects only this Image Validation deployment, not other solutions
   or existing deployments automatically. Parameter files can supply a customized convention.

Override availability checks run only for nonempty explicit Function App, Storage,
and Key Vault names. They accept globally available names or the same existing
resource in the deployment subscription and resource group. Generated names are
validated during deployment, not previewed or availability-checked in the Portal.
The naming checkboxes omit the schema-unsupported `defaultValue` property used
by the reference add-ons; unchecked or uninitialized toggles submit no overrides.
Networking deliberately preserves SQM's checkbox controls and defaults rather
than substituting different switches. Microsoft's published Form View schema
rejects those checkbox `defaultValue` properties, including SQM's. This inherited
schema exception remains; schema-normalized diagnostics are not a pass for the
actual form. Verify the defaults and transitions in the live Portal sandbox.

The form clears disabled plan, artifact, DNS, integration, and monitoring inputs.
It binds integrity monitoring to the entry parameter. Selecting platform-managed
disk encryption clears `diskEncryptionSetName`. Schedule validation checks field
count, not NCRONTAB ranges or runtime acceptance. Confirm an existing plan's
Windows OS, region, Always On, and networking support.

The [publisher](../../../tools/New-TemplateSpecs.ps1) includes this add-on when
`-CreateAddOns $true`, packaging [main.json](./main.json) and the form as
**AVD Image Validation**. Its publishing purpose is `image-validation`.
Publishing the entry package does not deploy the Function or validation VM.
Use `-WhatIf` and an isolated `-TemplateSpecNameSuffix` before authorized publication.

Rebuild [validationVirtualMachine.json](./modules/validationVirtualMachine.json)
before the entry JSON, because the entry loads that generated file. Regenerate
consuming entry templates after changes to shared modules. Do not hand-edit ARM.

## Current limitations

- `diskNetworkAccess` is not applied by the VM wrapper, and passing `diskAccessId`
  does not configure disk network restrictions in the current shared VM module.
  Creating disk-access infrastructure does not establish `AllowPrivate` or `DenyAll`
  enforcement on the actual OS disk.
- Image enumeration does not handle an empty list explicitly. Aggregate replication
  completion does not establish availability in the selected VM region.
- VM disappearance does not prove OS-disk cleanup or NIC detachment has completed.
  VM input JSON/Boolean parsing occurs after deletion, so invalid runtime settings
  can fail after removing the previous VM.
- Deployment submission is asynchronous; artifact completion, scan results, and
  image acceptance require separate checks.
- Verify PowerShell 7.6, Functions v4, .NET 10, plan SKUs, security/attestation
  settings, and networking availability in each target cloud/region. Pre-stage
  dependencies for restricted environments. Offline tests do not establish
  runtime availability, cross-cloud support, or successful deployment.

## Validation

From the repository root:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path tests\ImageValidation*.Tests.ps1,tests\TemplateSpecs.Tests.ps1 -Output Normal
```

These tests compile the entry Bicep, check current module contracts and Portal
bindings, evaluate shared naming in four cloud contexts, explicit-override compatibility,
independent network defaults and mixed modes, resource-group creation/adoption,
vault creation/reuse and key-scoped
cross-subscription permissions, subnet ownership, restricted-access guards,
exercise timer 404/non-404 handling with mocked HTTP requests, execute
deployment-body construction for Boolean/tag/customization serialization, and
measure the entry Template Spec package including its form and publishing allowance.
They require PowerShell 7, Azure CLI/Bicep, compatible Pester, and Az.Resources
for packaging. Node.js is no longer required for tag tests.

For generated-template changes, rebuild first:

```powershell
az bicep build --file deployments\add-ons\imageValidation\modules\validationVirtualMachine.bicep `
    --outfile deployments\add-ons\imageValidation\modules\validationVirtualMachine.json
az bicep build --file deployments\add-ons\imageValidation\main.bicep `
    --outfile deployments\add-ons\imageValidation\main.json
& .github\skills\federalavd-bicep-maintenance\scripts\Test-BicepArmSync.ps1 `
    -BicepPath deployments\add-ons\imageValidation\main.bicep
Invoke-Pester -Path tests\TemplateSpecs.Tests.ps1
git diff --check
```

Live validation remains necessary: first deploy/redeploy, scheduled runtime
startup, missing/existing/outdated VM paths, final deployment and customization
results, identity permissions, encryption key access, and private/restricted network
connectivity. Smoke-test all Portal steps, new/existing-group selection (including
an existing group in a different location with tags), public-access and integration toggles,
inbound restrictions/endpoints, all three Connected Storage choices, DNS toggles,
new/adopted encryption vaults,
new/existing-plan, artifact, and monitoring transitions. Offline checks do not
prove Portal expression evaluation, publication, or Azure deployment success.
