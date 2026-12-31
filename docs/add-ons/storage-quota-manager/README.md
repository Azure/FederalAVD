[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Storage Quota Manager

## When to use it

- Keep FSLogix Profile and Office shares from filling up without manual quota changes, and reclaim unused provisioned capacity on a schedule.
- Manage 1–20 storage resource groups with one quota policy.
- Do not use it when you need per-share exclusions, per-role thresholds, or automatic IOPS or bandwidth scaling. See [limitations](plan.md#limitations).

## How it works

1. A timer starts the function every 15 minutes by default, using UTC.
2. The function uses its managed identity and Azure Resource Manager to list supported SMB shares in each target resource group.
3. It grows or shrinks each share's quota according to the [thresholds](operate.md#how-quota-changes-are-decided), service limits, and cooldowns.
4. With monitoring and detailed logging enabled, it logs snapshots and confirmed changes to Application Insights for the [workbook](monitor.md).

## Overview

The FSLogix Storage Quota Manager is a timer-triggered PowerShell Function App that monitors supported Azure Files SMB shares in an explicit array of storage resource groups and automatically increases or decreases capacity quotas. It supports provisioned v1 SSD, provisioned v2 HDD/SSD, and legacy StorageV2 pay-as-you-go accounts. Use it to manage share capacity across 1–20 resource groups with one scaling policy. See [quota decisions](operate.md#how-quota-changes-are-decided).

## Features

It uses the same shared Function App infrastructure as the Session Host Replacer (SHR) add-on.

- **Automated Quota Management**: Discovers supported accounts across every target storage resource group and adjusts SMB share capacity; unsupported kinds, SKUs, and protocols are explicitly logged and skipped
- **Smart Tiered Scaling**:
  - **Small shares (< 500 GiB)**: Increases by 100 GiB when fewer than 50 GiB remain
  - **Large shares (>= 500 GiB)**: Increases by 500 GiB when fewer than 500 GiB remain
  - **Decrease**: Reclaims 100 GiB on small shares with more than 200 GiB free, or 500 GiB on large shares with more than 1,000 GiB free, subject to cooldowns and limits
  - **Zero usage**: No action taken on unused shares
- **Capacity Only**: Preserves independently provisioned v2 IOPS and bandwidth; no performance auto-scaling
- **SHR Infrastructure Parity**: New or existing App Service Plan, independently scoped plan
  resource group, zone redundancy, region-supported PowerShell worker selection, shared naming,
  resource-name overrides, private endpoints, VNet integration, public firewall controls,
  runtime storage CMK, Application Insights, and optional Azure Monitor Private Link Scope
- **RBAC-Based Security**: System-assigned or existing same-region user-assigned managed identity
  with a new least-privilege custom role, Storage Account Contributor, or an existing custom role
  assigned separately to each target resource group; no stored credentials
- **Workbook-Ready Logging**: Versioned JSON share quota/usage snapshots, confirmed quota-change
  events and run/group status in workspace-based Application Insights
- **Quota and Usage Workbook**: Optional deployed dashboard with account capacity bars, hourly
  quota/usage trends, resource-group and account selectors, share details and scan health
- **Cloud-Aware Endpoint**: Uses the configured ARM endpoint; API, SKU, and regional availability must be verified in each cloud, including Government and air-gapped clouds

## What it deploys

| Resource | Purpose |
| --- | --- |
| **Function App** | Windows PowerShell Functions v4 runtime and system-assigned or existing user-assigned identity |
| **App Service Plan** | Caller-owned new or existing plan, scoped independently like SHR |
| **Runtime Storage** | Identity-based Blob host storage; shared key disabled; no Queue or Table endpoint configuration |
| **Timer Function** | `storage-quota-manager`, with embedded script, host configuration, and `%TimerSchedule%` trigger |
| **Optional CMK / Private Endpoints / Monitoring** | Same shared modules and sequencing as SHR |
| **Custom Role (Default)** | Four explicit storage management actions, available only on the target RGs |
| **Role Assignments** | Selected role assigned to the app identity separately on each target storage RG |

## Design notes

Account discovery is resource-group-wide, not restricted to a legacy FSLogix prefix.
Separate Profile (`fslpc`) and Office (`fsloc`) accounts in all selected resource groups are both
discovered, and each share is evaluated against its own usage and current quota. The function
uses one configured scaling policy for every target group, not independent per-role
thresholds. Initial Office tier and quota overrides do not create a separate scaling policy.
Quota management does not enroll shares in backup; Office backup exclusion remains unchanged.

The entry template composes SHR's shared naming, networking, CMK, hosting-plan, Function App,
RBAC, and native function-code modules. It does not duplicate infrastructure orchestration.
Quota operations use only the cloud's ARM endpoint; private runtime storage still requires
outbound VNet integration and DNS. App inbound access is independently configurable.
The Blob Data Owner runtime role follows SHR; there is no quota-specific Table Data Contributor
role because SQM has no table-based operation state. Unlike SHR, SQM disables Table host settings
and private endpoints and does not request Table DNS. The timer uses Blob Storage for host
coordination. SHR's replacement workbook and session-host
configuration are not part of quota management. Sharing an existing plan avoids creating another
plan, but operators must verify available capacity, Windows compatibility, region and SKU.

## Related Documentation

- [Azure Functions PowerShell](https://learn.microsoft.com/azure/azure-functions/functions-reference-powershell)
- [Azure Files storage planning](https://learn.microsoft.com/azure/storage/files/storage-files-planning#premium-tier)
- [FSLogix Profile Containers](https://learn.microsoft.com/fslogix/profile-container-configuration-reference)
- [Azure Managed Identities](https://learn.microsoft.com/azure/active-directory/managed-identities-azure-resources/overview)

**Next:** [Plan](plan.md)
