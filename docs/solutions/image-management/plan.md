[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Artifacts](artifacts.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md)

# Plan Image Management

Choose the Image Management resources, access controls, and connectivity before deployment. The
gallery is always created; artifacts storage, build-log storage, and the build resource group are
selected independently and default to enabled.

## Prerequisites

- Deploy at subscription scope with permission to create resource groups, resources, and the
  required role assignments. The existing template guidance uses Owner, or Contributor plus User
  Access Administrator, at subscription scope.
- Select the subscription and region. For private endpoints, supply an existing endpoint subnet
  and, if using DNS integration, an existing Blob private DNS zone.
- For storage diagnostics, supply an existing Log Analytics workspace. For customer-managed keys,
  use an existing RBAC-enabled Key Vault with soft delete and purge protection; use the required
  HSM-capable vault for HSM keys.
- The identity running the artifact uploader needs **Storage Blob Data Contributor** on the
  artifacts account; ARM Contributor alone does not grant blob data access.

The deployment creates a user-assigned identity if either storage account or the Image Build
resource group is enabled. It grants the identity Storage Blob Data Contributor on each created
account and Contributor on the build resource group when selected. The gallery receives this
identity when artifacts storage is enabled for VM Application package ingestion.

## Storage networking

The Portal defaults to **Private connectivity**. Other choices allow restricted public access,
unrestricted public access, or advanced independent private-endpoint and public-access settings.
Restricted access requires at least one approved IP/CIDR or eligible existing service-endpoint
subnet in the form. The form accepts up to five IP/CIDR entries and does not change subnets.

For direct deployments the Bicep defaults to `storageNetworkAccess: PublicEndpoint` and
`storagePublicNetworkAccess: Auto`; without allowlist rules, this permits public network access.
Select an explicit restricted or private posture appropriate to your environment. Storage shared
key access defaults to `false`; the configured `AzureServices` bypass supports Compute Gallery
ingestion and does not itself grant anonymous access.

Private endpoint placement is independent of public-access policy. For existing service-endpoint
subnets, use an allowlist and `EnabledWithRestrictions`; the deployment does not enable service
endpoints on those subnets. See [Image Management networking](../../reference/parameters.md#image-management-networking)
and [Azure Storage network security](https://learn.microsoft.com/azure/storage/common/storage-network-security).

## Encryption and costs

Storage and gallery image encryption have separate key-management selections. The Confidential VM
gallery disk encryption set requires the CVM Orchestrator object ID and an HSM-backed Key Vault;
its key release policy is immutable, so the template warns that creating the same key again fails.
Review the [parameter reference](reference.md#parameters) and deploy Shared Services first when
you need it to create the Key Vault.

Budget for the optional storage accounts, stored images, and replication selected in Image Build.
Use [Azure cost management](https://learn.microsoft.com/azure/cost-management-billing/costs/overview-cost-management)
and your approved pricing estimates for the selected cloud and regions.

**Next:** [Deploy](deploy.md).
