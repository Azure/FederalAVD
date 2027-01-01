[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: **Parameters** · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md) · [Artifact script](reference-artifact-script.md) · [Artifact downloads](reference-artifact-downloads.md) · [Artifact staging](reference-artifact-staging.md)

# Image Management reference

This reference lists the Image Management Bicep parameters and subscription deployment outputs.
Defaults below apply to direct deployments; the Portal form can select different values.

## VM Applications

Artifact upload, VM Application publication, assignment, and convergence are separate steps.
Published versions are immutable and can be assigned in order to supported session hosts.
See [VM Applications](vm-applications.md) for versioning, managed identities, assignment,
failure handling, and air-gapped considerations.

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `location` | string | `deployment().location` | Azure region | Region for the deployed resources. |
| `storageAllowSharedKeyAccess` | bool | `false` | `true`, `false` | Permit storage requests authorized with an account key when enabled. |
| `azureBlobPrivateDnsZoneResourceId` | string | `''` | Existing resource ID or empty | Blob private DNS zone for both private endpoints; empty omits DNS integration. |
| `storageNetworkAccess` | string | `PublicEndpoint` | `PublicEndpoint`, `PrivateEndpoint`, `ServiceEndpoint` | Storage endpoint topology; only `PrivateEndpoint` creates private endpoints. |
| `privateEndpointSubnetResourceId` | string | `''` | Existing subnet resource ID or empty | Required for private endpoints when either storage account is created. |
| `storagePermittedIPs` | string[] | `[]` | IP addresses or CIDR ranges | Public endpoint IP allowlist for both created accounts. |
| `storagePublicNetworkAccess` | string | `Disabled` | `Disabled`, `EnabledWithRestrictions`, `Enabled` | Public-access mode independent of endpoint placement. |
| `storageServiceEndpointSubnetResourceIds` | string[] | `[]` | Existing subnet resource IDs | Storage public endpoint subnet allowlist; subnets are not modified. |
| `tags` | object | `{}` | Resource-type keyed object | Tags applied to resources created by the deployment. |
| `deployArtifactsStorageAccount` | bool | `true` | `true`, `false` | Create the artifacts storage account and container. |
| `keyManagementStorageAccounts` | string | `PlatformManaged` | `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM` | Select storage-account encryption key management. |
| `keyManagementGalleryImageVersions` | string | `PlatformManaged` | `PlatformManaged`, `CustomerManaged`, `CustomerManagedHSM`, `PlatformManagedAndCustomerManaged`, `PlatformManagedAndCustomerManagedHSM` | Select gallery image and build-disk key management; customer-managed modes create a standard disk encryption set. |
| `encryptionKeyVaultResourceId` | string | `''` | Existing Key Vault resource ID or empty | Vault for customer-managed keys; required when a CMK mode or Confidential VM DES is selected. |
| `logAnalyticsWorkspaceResourceId` | string | `''` | Existing workspace resource ID or empty | Configure diagnostic settings for created storage accounts; empty skips them. |
| `keyExpirationInDays` | int | `180` | Minimum `7` | Days before customer-managed key expiry and rotation. |
| `createConfidentialVmGalleryDes` | bool | `false` | `true`, `false` | Create a separate HSM-backed Confidential VM disk encryption set. |
| `confidentialVMOrchestratorObjectId` | string | `''` | Enterprise application object ID or empty | Required when creating the Confidential VM disk encryption set. |
| `deployBuildLogsStorageAccount` | bool | `true` | `true`, `false` | Create the build-log storage account and container. |
| `deployImageBuildResourceGroup` | bool | `true` | `true`, `false` | Create a persistent build resource group and grant its identity Contributor. |
| `namingConvention` | object | See note below | Shared naming convention object | Control names and optional Image Management storage prefix. |

### Networking and storage notes

The Portal form defaults to private connectivity. Direct deployments default to `PublicEndpoint`
and public access `Disabled`; this does not create a private endpoint. Select a network path for
authorized clients. See [planning](plan.md#storage-networking) and the
[common Portal connectivity model](../../reference/parameters.md#secure-first-portal-connectivity).

Both storage accounts use `Standard_LRS` and Hot tier. The artifacts container has no public
access, blob and container soft delete are enabled for seven days, and blob versioning is disabled.
The deployment uses a 180-day SAS expiration policy; it is not an input parameter.

### Encryption and naming notes

Storage CMK creates an encryption identity and a key shared by both selected accounts.
Gallery customer-managed modes create a standard disk encryption set; the double-encryption
variants add a platform-managed layer. The Confidential VM DES is independently selected and
requires an HSM-backed vault and the Confidential VM Orchestrator enterprise application's
object ID. Its application ID is `bf7b6499-ff71-4aa2-97a4-f372087be7f0`:

```powershell
Get-AzADServicePrincipal -ApplicationId 'bf7b6499-ff71-4aa2-97a4-f372087be7f0' |
  Select-Object -ExpandProperty Id
```

The Confidential VM key release policy is immutable: creating the same key again fails. Plan the
one-time creation per region and subsequent deployment accordingly. The Bicep minimum for key
expiry is seven days; the Portal slider has its own bounds.

The default `namingConvention` uses components `resourceType`, `workload`, `purpose`, and
`location`, delimiter `-`, and workload `avd`. Keep `purpose` to distinguish resources of the
same type. The optional `imageManagementStoragePrefix` is up to five lowercase letters or digits;
with it, a custom location abbreviation cannot exceed four characters. See the
[naming convention reference](../../reference/naming-convention.md).

## Parameter files

Use the exported Portal parameter file or copy a sample from
`deployments\imageManagement\parameters\` to `customer\parameters\imageManagement\` before
customizing it. The basic, private-endpoint, service-endpoint, and production samples illustrate
different configurations. See [deployment](deploy.md#parameter-file-deployment).

## Outputs

All outputs are strings. An optional resource's output is an empty string when that resource is
not created.

| Output | Type | Description |
| --- | --- | --- |
| `artifactsStorageAccountResourceId` | string | Artifacts storage account resource ID. |
| `artifactsBlobContainerName` | string | Artifacts container name, `artifacts`. |
| `artifactsBlobContainerUrl` | string | Artifacts container URL using the current cloud's storage suffix. |
| `managedIdentityResourceId` | string | User-assigned identity ID; empty only when both storage accounts and the build resource group are disabled. |
| `computeGalleryResourceId` | string | Resource ID of the created gallery. |
| `buildLogsStorageAccountResourceId` | string | Build-log storage account ID; pass as Image Build `logStorageAccountResourceId`. |
| `buildLogsContainerUri` | string | URI of the `image-customization-logs` container. |
| `diskEncryptionSetResourceId` | string | Standard gallery/build disk encryption set ID; pass as Image Build `diskEncryptionSetResourceId`. |
| `confidentialVmDiskEncryptionSetResourceId` | string | Confidential VM disk encryption set ID; pass as Image Build `confidentialVMDiskEncryptionSetResourceId`. |
| `imageBuildResourceGroupResourceId` | string | Persistent build resource group ID; pass as Image Build `imageBuildResourceGroupId`. |

**Next:** [Artifacts](artifacts.md).
