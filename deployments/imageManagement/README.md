# AVD Image Management Infrastructure Template

> **📖 User Guides:**
>
> - [Artifacts & Image Management Guide](../../docs/artifacts-guide.md) - Getting started with artifacts
> - [Image Build Guide](../../docs/image-build.md) - Building custom images
> - [Update-ImageArtifacts Script](../../docs/update-image-artifacts.md) - Uploading artifacts to storage

## Overview

This Azure Bicep template deploys the prerequisite infrastructure required for AVD custom image builds and artifact management. It creates a centralized storage location for build artifacts (scripts, installers) and Azure Compute Galleries for storing custom images.

## Purpose

Provide foundational resources for AVD image management:

- **Azure Compute Gallery** - Store and distribute custom AVD images (always deployed)
- **Storage Account** - Host build artifacts (scripts, installers, packages) (optional, default on)
- **Build Logs Storage Account** - Persist image customization logs from image builds (optional, default on)
- **Managed Identity** - Authenticate to storage without credentials (deployed when either storage account is enabled)
- **Image Build Resource Group** - Pre-created persistent RG for image build operators who lack subscription-level RG creation rights (optional, default on)
- **Remote Gallery (Optional)** - Disaster recovery in secondary region
- **Private Endpoint (Optional)** - Zero Trust network isolation

### Portal resource selection

The Portal uses the main-branch layout: select artifacts storage and build-log storage independently
on **Storage Accounts**, and the image-build resource group on **Image Build Resource Group**.
All three default on; the gallery is always deployed. There is no deployment-pattern selector.
Networking and storage encryption appear only when either storage account is selected.

## Architecture

### Deployed Resources

```text
Subscription
├── Image Management Resource Group (Primary Region)
│   ├── Azure Compute Gallery (always deployed)
│   │   ├── Image Definitions (created during image builds)
│   │   └── Shared managed identity (when artifacts storage is deployed)
│   ├── Storage Account (deployArtifactsStorageAccount = true, default)
│   │   └── Artifacts Blob Container
│   ├── Build Logs Storage Account (deployBuildLogsStorageAccount = true)
│   │   ├── image-customization-logs Blob Container
│   │   └── Lifecycle Policy (auto-delete blobs after 7 days)
│   ├── User-Assigned Managed Identity (deployArtifactsStorageAccount = true OR deployBuildLogsStorageAccount = true)
│   │   ├── RBAC: Storage Blob Data Contributor on artifacts storage account
│   │   └── RBAC: Storage Blob Data Contributor on build logs storage account
│   ├── CMK Encryption Identity (keyManagementStorageAccounts != PlatformManaged)
│   │   └── RBAC: Key Vault Crypto Service Encryption User on storage encryption keys
│   ├── Gallery Disk Encryption Set (keyManagementGalleryImageVersions != PlatformManaged)
│   ├── Gallery Confidential VM Disk Encryption Set (createConfidentialVmGalleryDes = true)
│   └── Private Endpoint(s) (optional, one per storage account)
│       └── Network Interface
├── Image Build Resource Group (deployImageBuildResourceGroup = true)
│   └── RBAC: Managed Identity → Contributor
```

### Identity & Access

The managed identity is automatically assigned:

- **Storage Blob Data Contributor** on the artifacts storage account (when `deployArtifactsStorageAccount = true`)
- **Storage Blob Data Contributor** on the build logs storage account (when `deployBuildLogsStorageAccount = true`)
- Attached to the Compute Gallery for VM Application package ingestion without SAS tokens
- Used by image build VMs to download artifacts and write customization logs without storage account keys

Image Management also enables the storage account's `AzureServices` network bypass. Azure Compute
Gallery is a trusted Microsoft service and requires this exception to ingest a private VM
Application package through the Gallery identity. Storage remains deny-by-default when network
restrictions are configured; the exception does not enable anonymous blob access or shared keys.

## Prerequisites

### Required Deployer Permissions

The Azure identity running this deployment needs:

| Role | Scope | Why |
| --- | --- | --- |
| Owner **or** Contributor + User Access Administrator | Subscription | Creates resource groups; assigns Contributor to the managed identity on the image build RG and Storage Blob Data Contributor on artifact and build-log storage accounts. The artifact role supports both image-build reads and managed-identity-backed Gallery VM Application publication. |

### Required Information

- **Subscription ID** - Where to deploy resources
- **Location** - Primary Azure region (e.g., `usgovvirginia`, `eastus2`)

### Optional Prerequisites

- **Private Endpoint Subnet** - For Zero Trust deployments
- **Azure Blob Private DNS Zone** - For private endpoint DNS resolution
- **Log Analytics Workspace** - For storage account diagnostic logs
- **Remote Location** - Secondary region for disaster recovery gallery

## Parameters

### Core Settings

#### `location`

- **Type:** String
- **Default:** `deployment().location`
- **Description:** Azure region for primary resources

#### `namingConvention`

- **Type:** Object
- **Default:** CAF-aligned (`resourceType-workload-purpose-location`)
- **Description:** Controls how every resource in the deployment is named. Leave at its default for CAF-compliant names. Pass the same object to all solutions (sharedServices, imageManagement, hostpool) for a consistent enterprise naming convention. Set the optional `imageManagementStoragePrefix` property to a shared prefix of up to 5 lowercase letters or numbers when storage account names must begin with an organization-specific token. The resulting names append `imgassets` or `imglogs`, a deterministic 6-character uniqueness token, and the location abbreviation. When this prefix is used, a custom location abbreviation cannot exceed 4 characters. Moving the hash before the location changes generated account names; existing accounts are not renamed or migrated. See the **[Naming Convention guide](../../docs/naming-convention.md)** for the full parameter schema, migration warning, segment descriptions, and cross-solution examples.

### Storage Configuration

#### `deployArtifactsStorageAccount`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Deploy the artifacts storage account, blob container, and managed identity. Set to `false` when only the gallery is needed.

#### `keyManagementStorageAccounts`

- **Type:** String
- **Default:** `PlatformManaged`
- **Allowed Values:** `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM`
- **Description:** Encryption key management for the storage accounts in this deployment. When `CustomerManaged` or `CustomerManagedHSM`, a shared encryption UAI and per-account keys are created in the specified Key Vault.

#### `keyManagementGalleryImageVersions`

- **Type:** String
- **Default:** `PlatformManaged`
- **Allowed Values:** `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM`, `PlatformManagedAndCustomerManaged`, `PlatformManagedAndCustomerManagedHSM`
- **Description:** Encryption key management for gallery image versions. When any customer-managed option is selected, a standard Disk Encryption Set (DES) is always created. `PlatformManagedAndCustomerManaged*` variants add a second platform-key layer for double encryption at rest. Pass the `diskEncryptionSetResourceId` output to each imageBuild deployment as `diskEncryptionSetResourceId`.

#### `createConfidentialVmGalleryDes`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Deploy a second DES of type `ConfidentialVmEncryptedWithCustomerKey` for gallery image versions intended for ConfidentialVM session host deployments. Requires a Premium Key Vault and the CVM Orchestrator enterprise application to be registered in the tenant. The CVM DES always uses an RSA-HSM key regardless of the `keyManagementGalleryImageVersions` selection. A standard gallery DES is always created alongside it. **WARNING:** The Confidential VM key release policy is immutable once set — re-deploying with this option enabled will fail if the key already exists. Enable only on the first deployment per region.

#### `confidentialVMOrchestratorObjectId`

- **Type:** String
- **Optional**
- **Description:** Object ID of the Confidential VM Orchestrator enterprise application in the tenant (app ID: `bf7b6499-ff71-4aa2-97a4-f372087be7f0`). Required when `createConfidentialVmGalleryDes = true`. Retrieve with: `Get-AzADServicePrincipal -ApplicationId 'bf7b6499-ff71-4aa2-97a4-f372087be7f0' | Select-Object -ExpandProperty Id`

### Networking & Security

Image Management uses the flat networking parameter names from `main`:

| Parameter | Default | Purpose |
| --- | --- | --- |
| `storageNetworkAccess` | `PublicEndpoint` | `PublicEndpoint`, `PrivateEndpoint`, or `ServiceEndpoint`; only `PrivateEndpoint` creates private endpoints |
| `storagePublicNetworkAccess` | `Auto` | `Auto`, `Disabled`, `EnabledWithRestrictions`, or `Enabled`; controls public access for both new Storage accounts independently of private endpoints |
| `storagePermittedIPs` | `[]` | IP/CIDR allowlist for both created accounts |
| `storageServiceEndpointSubnetResourceIds` | `[]` | Existing service-endpoint subnet allowlist for both created accounts |
| `privateEndpointSubnetResourceId` | `''` | One existing subnet for both private endpoints; required when either account is created with `PrivateEndpoint` |
| `azureBlobPrivateDnsZoneResourceId` | `''` | Existing Blob private DNS zone; empty omits DNS integration |

Omitted CLI networking restores `main`'s **PublicEndpoint / Auto** behavior: no private endpoints,
and public access is unrestricted without IP/subnet rules. With rules, Auto restricts access;
with a private endpoint and no rules, Auto disables public access. Prefer explicit policy for production.
`ServiceEndpoint` never enables endpoints on existing subnets; supply an allowlist and explicit
`EnabledWithRestrictions` for that pattern.

The form defaults to **Private connectivity**. Its next choices are **Public endpoint - restricted
access** and **Public endpoint - unrestricted access** (last resort, not recommended).
The Restricted preset accepts IP/CIDR rules, eligible service-endpoint subnets, or both; at least one
allowance is required. **Advanced configuration** (`Custom`) independently selects private
endpoints and public access, including private endpoints combined with restricted public access.
Advanced offers explicit Disabled, Enabled with restrictions, and Enabled public access, not Auto.
Enabled with restrictions requires at least one IP/CIDR or eligible subnet, even with private
endpoints. Select Disabled to turn off public access rather than leaving its restricted allowlist empty.
The **Deploy private endpoints** checkbox defaults to checked and appears directly above the
virtual network selector in Advanced configuration.
The form exports the existing `storagePublicNetworkAccess` contract. Export the configured
parameters for repeatable deployments; parameter files remain available for other advanced inputs.
All storage networking controls share one **Storage Network Access** section. The connectivity
selector appears first, followed by private-endpoint placement and DNS integration, then public
access settings. Restricted public access lists eligible subnets before the IP/CIDR grid, which
allows up to five entries. The connectivity selection controls which settings are visible.
Restricted-access explanatory text appears directly above the subnet selector. Other conditional
public-access notices and subnet inventory messages follow the subnet/IP controls.
The subscription-wide searchable subnet list is sorted by VNet name and shows the resource group
and parent VNet region. It lists existing `Microsoft.Storage` endpoints in the storage region and
`Microsoft.Storage.Global` endpoints across regions. No subnet is changed or automatically added.
Inactive allowlists emit empty arrays, and no storage selection suppresses both allowlists.
Existing `AzureServices` bypass is retained for Compute Gallery integration; authentication is
still required. The gallery and existing encryption Key Vault are not reconfigured.
See the [common Portal connectivity model](../../docs/parameters.md#secure-first-portal-connectivity).

**Migration from the experimental nested contract:** remove `paasNetworking`,
`privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds`. Move effective Storage public
mode, IPs, and subnet allowlists to the flat parameters above. Map effective `privateEndpoint: true`
to `storageNetworkAccess: PrivateEndpoint`; otherwise use `ServiceEndpoint` for restricted sources
or `PublicEndpoint`. Move `.sharedResources` placement to `privateEndpointSubnetResourceId`, and
`.blob` DNS to `azureBlobPrivateDnsZoneResourceId`. Preserve effective values explicitly before
redeploying; nested defaults were private/disabled, unlike the restored CLI defaults. There are
no nested aliases. Parameter files already using `main`'s names do not need renaming.
See [Image Management networking](../../docs/parameters.md#image-management-networking).

### Disaster Recovery

Image version replication to a remote region is configured per imageBuild deployment via the `remoteComputeGalleryResourceId` parameter. No remote gallery is deployed by imageManagement.

### Monitoring & Tagging

#### `tags`

- **Type:** Object
- **Optional**
- **Description:** Tags to apply to resources

### Encryption (Customer-Managed Keys)

#### `encryptionKeyVaultResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of the Key Vault used for CMK encryption. Required when `keyManagement` is not `PlatformManaged`. Vault must have soft delete and purge protection enabled. The same vault is used for both storage accounts and gallery image version encryption.
- **Example:** `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.KeyVault/vaults/{vault}`

#### `keyExpirationInDays`

- **Type:** Integer
- **Default:** `180`
- **Description:** Days before the CMK key version is automatically rotated. Applies to all encrypted resources.

### Monitoring

#### `logAnalyticsWorkspaceResourceId`

- **Type:** String
- **Optional**
- **Description:** Resource ID of an existing Log Analytics Workspace for storage account diagnostic logs. When provided, diagnostic settings are enabled on both the artifacts and build logs storage accounts. Leave empty to skip diagnostic settings. See the [AVD Shared Services deployment](../sharedServices/) for an option to deploy a new shared workspace (`deployMonitoring`), then pass its `logAnalyticsWorkspaceResourceId` output here.
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-monitoring-va/providers/Microsoft.OperationalInsights/workspaces/law-avd-va`

### Build Logs Storage Account

#### `deployBuildLogsStorageAccount`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Deploy a dedicated storage account for persisting image build customization logs. When enabled, pass the `buildLogsStorageAccountResourceId` output to imageBuild deployments as `logStorageAccountResourceId`. The managed identity is automatically granted **Storage Blob Data Contributor** on this account.

### Image Build Resource Group

#### `deployImageBuildResourceGroup`

- **Type:** Boolean
- **Default:** `true`
- **Description:** Pre-creates a persistent resource group dedicated to image builds and grants the imageManagement managed identity **Contributor** on it. The primary purpose is **delegation**: image build operators who do not have subscription-level permissions to create resource groups can run image builds by pointing imageBuild to this pre-created resource group via the `imageBuildResourceGroupId` parameter. Disable only if all image build operators have sufficient permissions to create resource groups at the subscription level. Pass the `imageBuildResourceGroupResourceId` output directly to imageBuild as `imageBuildResourceGroupId`. The name is derived automatically from the `namingConvention` parameter (purpose: `image-builds`).

## Parameter Files

For the first deployment, export the working parameter file from the Template Spec portal form and
store it under `customer\parameters\imageManagement\`. Example files in the `parameters\` directory
are references and a fallback when the Template Spec UI is unavailable.

| File | Description |
| :--- | :---------- |
| `sample-basic.imageManagement.parameters.json` | Artifacts storage only, public endpoint |
| `sample-privateEndpoint.imageManagement.parameters.json` | Artifacts + logs storage, private endpoints, fully private |
| `sample-serviceEndpoint.imageManagement.parameters.json` | Artifacts + logs storage, service endpoint subnet access |
| `sample-production.imageManagement.parameters.json` | Full production: CMK, remote gallery, IP restrictions, tags |

Naming convention for custom files: `<prefix>.imageManagement.parameters.json`

## Deployment

### Template Spec Portal Form (First Deployment)

Publish the Image Management Template Spec from the repository root:

```powershell
.\tools\New-TemplateSpecs.ps1 `
    -Location '<region>' `
    -createSharedServices $false `
    -createNetwork $false `
    -createImageManagement $true `
    -createCustomImage $false `
    -createHostPool $false `
    -createAutomatedHostPool $false `
    -CreateAddOns $false
```

In the Azure portal, open **Template Specs**, select **AVD Image Management**, and choose **Deploy**.
On **Review + create**, select **Create**. After the deployment is submitted, select **Download
template and parameters** and store the working file under
`customer\parameters\imageManagement\`.

### Azure Portal Blue Button (Alternative)

Commercial and Government clouds only:

[![Deploy to Azure](../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FimageManagement.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FuiFormDefinition.json)
[![Deploy to Azure Gov](../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FimageManagement.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageManagement%2FuiFormDefinition.json)

> **Air-gapped clouds (Azure Secret/Top Secret):** Blue Button is unavailable. Use the Template
> Spec portal form above.

### Deploy-ImageManagement.ps1 (Subsequent Deployments)

Use the provided `Deploy-ImageManagement.ps1` script in the `deployments\` folder. It prefers customer-owned parameter files in `customer\parameters\imageManagement\<Prefix>.imageManagement.parameters.json` and falls back to the repo examples in `imageManagement\parameters\<Prefix>.imageManagement.parameters.json`.

If you keep customer overrides outside the extracted repo zip, pass `-CustomerRootPath <path>` so the script reads parameters from your external customer folder.

```powershell
cd deployments

# Basic deployment
.\Deploy-ImageManagement.ps1 -Location usgovvirginia -ParameterFilePrefix basic

# Use an external customer folder
.\Deploy-ImageManagement.ps1 -Location usgovvirginia -ParameterFilePrefix basic -CustomerRootPath D:\FederalAVD\customer

# Private endpoint deployment
.\Deploy-ImageManagement.ps1 -Location usgovvirginia -ParameterFilePrefix privateEndpoint

# Production deployment
.\Deploy-ImageManagement.ps1 -Location usgovvirginia -ParameterFilePrefix production

# Deploy infrastructure AND immediately upload artifacts in one step
.\Deploy-ImageManagement.ps1 -Location usgovvirginia -ParameterFilePrefix basic -UpdateArtifacts
```

The script prints all deployment outputs. Use `-UpdateArtifacts` to automatically invoke `Update-ImageArtifacts.ps1` immediately after deployment using the storage account resource ID from the deployment outputs — useful for first-time setup when you want everything ready in one command.

### PowerShell (Direct)

```powershell
New-AzDeployment `
  -Location 'usgovvirginia' `
  -TemplateFile '.\imageManagement\imageManagement.json' `
    -TemplateParameterFile '..\customer\parameters\imageManagement\basic.imageManagement.parameters.json' `
  -Name "ImageManagement-$(Get-Date -Format 'yyyyMMddHHmmss')"
```

### Azure CLI

```bash
az deployment sub create \
  --location usgovvirginia \
  --template-file ./imageManagement/imageManagement.json \
    --parameters @../customer/parameters/imageManagement/basic.imageManagement.parameters.json \
  --name "ImageManagement-$(date +%Y%m%d%H%M%S)"
```

## Outputs

### `computeGalleryResourceId`

- **Type:** String
- **Description:** Resource ID of the Azure Compute Gallery
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/galleries/gal_avd_image_management_use2`
- **Used by:** Image build deployments

### `artifactsStorageAccountResourceId`

- **Type:** String
- **Description:** Resource ID of the artifacts storage account. Empty string when `deployArtifactsStorageAccount = false`.
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Storage/storageAccounts/saimgassetsabc123use2`

### `artifactsBlobContainerUrl`

- **Type:** String
- **Description:** Full URL of the artifacts blob container. Empty string when `deployArtifactsStorageAccount = false`.
- **Example:** `https://saimgassetsabc123use2.blob.core.usgovcloudapi.net/artifacts/`
- **Used by:** Image build deployments to download artifacts

### `managedIdentityResourceId`

- **Type:** String
- **Description:** Resource ID of the managed identity. Empty string when both `deployArtifactsStorageAccount` and `deployBuildLogsStorageAccount` are `false`.
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai-avd-image-management-use2`
- **Used by:** Image build VMs to authenticate to storage

### `buildLogsStorageAccountResourceId`

- **Type:** String
- **Description:** Resource ID of the build logs storage account (empty string if `deployBuildLogsStorageAccount = false`)
- **Used by:** Pass as `logStorageAccountResourceId` in imageBuild deployments
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Storage/storageAccounts/stbuildlogsuse2abc123`

### `buildLogsContainerUri`

- **Type:** String
- **Description:** Full URI of the build logs blob container (empty string if `deployBuildLogsStorageAccount = false`)
- **Example:** `https://stbuildlogsuse2abc123.blob.core.usgovcloudapi.net/image-customization-logs`

### `diskEncryptionSetResourceId`

- **Type:** String
- **Description:** Resource ID of the standard Disk Encryption Set used for gallery image version encryption and build VM OS disks. Empty string when `keyManagementGalleryImageVersions = PlatformManaged`.
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/diskEncryptionSets/des-image-management-gallery-customer-keys-use2`
- **Used by:** Pass as `diskEncryptionSetResourceId` in every imageBuild deployment when CMK is enabled.

### `confidentialVmDiskEncryptionSetResourceId`

- **Type:** String
- **Description:** Resource ID of the Confidential VM Disk Encryption Set (`ConfidentialVmEncryptedWithCustomerKey`). Empty string when `createConfidentialVmGalleryDes = false`.
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-management-use2/providers/Microsoft.Compute/diskEncryptionSets/des-image-management-gallery-confidential-vm-keys-use2`
- **Used by:** Pass as `confidentialVMDiskEncryptionSetResourceId` in imageBuild deployments targeting ConfidentialVM image definitions.

### `imageBuildResourceGroupResourceId`

- **Type:** String
- **Description:** Full resource ID of the pre-created image build resource group. Empty string when `deployImageBuildResourceGroup = false`.
- **Example:** `/subscriptions/{sub}/resourceGroups/rg-avd-image-builds-use2`
- **Used by:** Pass directly to imageBuild as `imageBuildResourceGroupId`.

## Next Steps

After deploying imageManagement, complete the following before running an image build:

### 1. Upload Artifacts to Storage

After deployment, use the `Update-ImageArtifacts.ps1` script to download, package, and upload artifacts:

```powershell
cd deployments
.\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId "<artifactsStorageAccountResourceId from deployment output>"
```

> See [Update-ImageArtifacts Script](../../docs/update-image-artifacts.md) for all options and air-gapped usage

### 2. Note Output Values

Save the following output values for image build deployments:

- **Note:** When `deployArtifactsStorageAccount = false`, outputs `artifactsStorageAccountResourceId`, `artifactsBlobContainerName`, `artifactsBlobContainerUrl`, and `managedIdentityResourceId` return empty strings.

### 3. Deploy Image Builds

Use these resources to build custom images:

```powershell
New-AzSubscriptionDeployment `
  -Location "usgovvirginia" `
  -TemplateFile "..\imageBuild\imageBuild.json" `
  -computeGalleryResourceId $computeGalleryResourceId `
  -artifactsContainerUri $artifactsContainerUri `
  -userAssignedIdentityResourceId $managedIdentityResourceId `
  -Name "avd-image-build-$(Get-Date -Format 'yyyyMMddHHmm')"
```

> See [Image Build Guide](../../docs/image-build.md) for details

## Examples

### Minimal — Gallery + Artifacts Storage (Public Endpoint)

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {}
}
```

With Storage creation enabled, omitted CLI policy restores `main`'s PublicEndpoint/Auto defaults:
public access is enabled without firewall rules. Use explicit restricted or private settings for production.
For a gallery-only deployment, disable both Storage accounts; no endpoint subnet is required.

### Private Endpoint (Zero Trust)

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "storageNetworkAccess": { "value": "PrivateEndpoint" },
        "storagePublicNetworkAccess": { "value": "Disabled" },
        "privateEndpointSubnetResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/privateEndpoints"
        },
        "azureBlobPrivateDnsZoneResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-networking-use2/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"
        },
        "deployBuildLogsStorageAccount": { "value": true }
    }
}
```

### Service Endpoint (Semi-Private)

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "storageNetworkAccess": { "value": "ServiceEndpoint" },
        "storagePublicNetworkAccess": { "value": "EnabledWithRestrictions" },
        "storageServiceEndpointSubnetResourceIds": {
            "value": [
                "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/hosts"
            ]
        },
        "storagePermittedIPs": { "value": ["203.0.113.0/24"] }
    }
}
```

### Production — CMK, Build Logs, Remote Gallery, Tags

```json
{
    "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
    "contentVersion": "1.0.0.0",
    "parameters": {
        "storageNetworkAccess": { "value": "PrivateEndpoint" },
        "storagePublicNetworkAccess": { "value": "Disabled" },
        "privateEndpointSubnetResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-networking-use2/providers/Microsoft.Network/virtualNetworks/vnet-avd-use2/subnets/privateEndpoints"
        },
        "azureBlobPrivateDnsZoneResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-networking-use2/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"
        },
        "deployBuildLogsStorageAccount": { "value": true },
        "keyManagementStorageAccounts": { "value": "CustomerManaged" },
        "keyManagementGalleryImageVersions": { "value": "CustomerManaged" },
        "encryptionKeyVaultResourceId": {
            "value": "/subscriptions/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/resourceGroups/rg-avd-operations-use2/providers/Microsoft.KeyVault/vaults/kv-avd-abc123-use2"
        },
        "tags": {
            "value": {
                "Microsoft.Storage/storageAccounts": { "environment": "Production", "team": "ImageManagement" },
                "Microsoft.Compute/galleries": { "environment": "Production", "team": "ImageManagement" }
            }
        }
    }
}
```

## Security Considerations

### Storage Account Security

**Restricted Public Access (Explicit Choice)**

- Set `storagePublicNetworkAccess = EnabledWithRestrictions` and use `storagePermittedIPs` to permit approved public IPs
- In restricted mode, use `storageServiceEndpointSubnetResourceIds` to permit specific subnets with service endpoints already enabled
- Shared key access is disabled by default (`storageAllowSharedKeyAccess = false`)

**Private Endpoint (Portal Default)**

- Set `storageNetworkAccess = PrivateEndpoint` and `storagePublicNetworkAccess = Disabled`; entered IP/subnet rules do not enable public access with this explicit policy
- Supply `privateEndpointSubnetResourceId`
- Link the private DNS zone with `azureBlobPrivateDnsZoneResourceId`
- The Portal defaults to this private policy; omitted CLI parameters retain PublicEndpoint/Auto compatibility

**Private Endpoint + Public IP Allow-list**

- Set `storageNetworkAccess = PrivateEndpoint`, `storagePublicNetworkAccess = EnabledWithRestrictions`, and populate `storagePermittedIPs`
- Internal traffic uses the private endpoint; configured public rules and existing trusted-service exceptions remain allowed

### Identity-Based Access

- Managed identity uses **RBAC** (Role-Based Access Control)
- No storage account keys stored or transmitted
- Audit access through Azure Activity logs
- Storage data roles are scoped to the account that needs them; artifact storage uses Contributor
    because managed-identity-backed Gallery VM Application ingestion requires it

### Artifact Security

- Store sensitive installers/scripts in secured blob container
- Use managed identity for access (no credentials in code)
- Enable blob versioning for artifact change tracking
- Consider blob encryption with customer-managed keys (CMK)

## Cost Optimization

### Storage Costs

| SKU | Use Case | Cost |
| --- | --- | --- |
| **Standard_LRS** | Development, non-critical | Lowest |
| **Standard_ZRS** | Production, single region HA | Low |
| **Standard_GRS** | Multi-region replication | Medium |
| **Premium_LRS** | High-IOPS (rarely needed for artifacts) | High |

### Recommendations

- Use **Standard_ZRS** for production (balance cost/reliability)
- Use **Hot** access tier (artifacts accessed frequently during builds)
- Set `storageSASExpirationPeriod` appropriately (default 180 days)
- Delete old artifact versions periodically
- Use **remote gallery** only if multi-region replication needed

### Compute Gallery Costs

- **No cost** for gallery itself
- **Image storage** charged per region (GB/month)
- **Replication** charged per GB transferred
- Optimize by limiting `imageVersionTargetRegions` in image builds

## Troubleshooting

### Storage Account Access Issues

**"403 Forbidden" when accessing storage**
- Verify managed identity has **Storage Blob Data Contributor** on artifact storage
- Check firewall rules allow source IP or subnet
- Confirm private endpoint DNS resolution (if using private endpoint)

**Private endpoint not resolving**
- Verify private DNS zone is linked to VNet
- Check DNS resolution: `nslookup {storage-account}.blob.core.usgovcloudapi.net`
- Should resolve to private IP (10.x.x.x)

**Service endpoint not working**
- Verify subnet has service endpoint enabled: `Microsoft.Storage`
- Check storage firewall includes subnet resource ID
- NSG must allow outbound to Storage service tag

### Compute Gallery Issues

**Image definition creation fails**
- Gallery must be created first (by this template)
- Image definitions created by image build deployments
- Verify gallery resource ID is correct

**Remote gallery replication fails**
- Check `remoteLocation` is valid Azure region
- Verify subscription has quota in remote region
- Remote gallery created automatically by this template

## Additional Resources

- 📖 [Artifacts & Image Management Guide](../../docs/artifacts-guide.md) - Comprehensive artifact guide
- 📖 [Image Build Guide](../../docs/image-build.md) - Building custom images
- 📖 [Update-ImageArtifacts Script](../../docs/update-image-artifacts.md) - Script documentation
- 📖 [Deploy-ImageManagement Script](../Deploy-ImageManagement.ps1) - Deployment script
- 🔧 [Azure Compute Gallery Documentation](https://learn.microsoft.com/azure/virtual-machines/azure-compute-gallery)
- 🔧 [Azure Storage Security](https://learn.microsoft.com/azure/storage/common/storage-security-guide)
- 🔧 [Managed Identities Documentation](https://learn.microsoft.com/azure/active-directory/managed-identities-azure-resources/)

## Support

For issues, questions, or contributions:

- **GitHub Issues:** [Azure/FederalAVD/issues](https://github.com/Azure/FederalAVD/issues)
- **Documentation:** [docs/](../../docs/)

## License

This project is licensed under the MIT License - see the [LICENSE](../../LICENSE) file for details.
