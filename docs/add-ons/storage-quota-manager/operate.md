[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Storage Quota Manager

## How quota changes are decided

The function runs on its configured schedule and applies the following
quota scaling logic to supported SMB shares in every target storage resource group. All capacity
values below are GiB (the older descriptions used "GB" for the same binary units).
Thresholds and increments are unchanged:

| Current Quota | Remaining Capacity | Action | New Quota |
| --- | --- | --- | --- |
| Any | 0 GiB used | None | Unchanged |
| < 500 GiB | < 50 GiB remaining | Increase | Quota + 100 GiB |
| < 500 GiB | > 200 GiB remaining | Decrease, if allowed | Quota - 100 GiB |
| >= 500 GiB | < 500 GiB remaining | Increase | Quota + 500 GiB |
| >= 500 GiB | > 1,000 GiB remaining | Decrease, if allowed | Quota - 500 GiB |
| Any | Between thresholds, including equality | None | Unchanged |

## Decreases, performance preservation, and failure handling

- The service's `nextAllowedQuotaDowngradeTime`, when returned, is authoritative for
  decreases, including cooldowns triggered by **increases**. Provisioned v2 documentation
  requires 24 hours after the last increase. The existing local policy of at most one
  decrease per 24 hours is retained using `sqmLastDecreased`, even after a service cooldown
  expires. Either active deadline blocks shrinkage, not growth.
- Decreases cannot go below the account/billing minimum or `ceil(used GiB) + 1`.
  Existing share metadata is merged when recording the decrease, rather than replaced.
  Malformed cooldown timestamps now fail closed instead of allowing an unsafe decrease.
- PATCH sends only `shareQuota` and, on decrease, merged metadata. It omits independently
  provisioned IOPS/bandwidth, access tier, bursting settings, and all other properties.
  It does not apply the portal's recommended-performance formulas. The returned quota
  and v2 IOPS/bandwidth are checked before logging a confirmed update.
- Missing/invalid quota, usage, v2 performance, service limits, or update responses fail
  the invocation, not silently convert to zero or report a successful update. REST failures stop
  processing that group and preserve the original service error; remaining target groups are
  still checked. Earlier confirmed updates aren't rolled back if a later share fails.
- Usage statistics are approximate. Concurrent changes, account capacity, performance
  constraints, and cloud-specific restrictions may still cause Azure to reject a PATCH.
  Such errors fail the invocation explicitly; the function does not lower performance to make
  a capacity change fit. Provisioned v1 performance remains coupled to capacity by Azure.

Authoritative references (reviewed for this implementation):
[stable 2024-01-01 file schema](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/storage/resource-manager/Microsoft.Storage/Storage/stable/2024-01-01/file.json),
[SKU schema](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/storage/resource-manager/Microsoft.Storage/Storage/stable/2024-01-01/common.json),
[scale targets](https://learn.microsoft.com/azure/storage/files/storage-files-scale-targets),
[billing](https://learn.microsoft.com/azure/storage/files/understanding-billing), and
[modifying shares](https://learn.microsoft.com/azure/storage/files/modify-file-share).

Offline regression coverage: `Invoke-Pester -Path tests\StorageQuotaManager.Tests.ps1`.
Before production use, validate target-cloud API/SKU/region support and live grow/shrink,
post-increase cooldown, account-limit errors, metadata retention, and unchanged v2 performance
in an isolated account. Mocked tests do not establish service acceptance or air-gap support.

## Redeploy

Redeploy the Function App using the exported parameter file. Changes to roles or targets do not
automatically remove existing role assignments; manage those separately through your approved
operator process.

**Next:** [Monitor](monitor.md)
