[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Alerts](alerts.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [How it works](how-it-works.md)

# Upgrade Session Host Replacer

## Upgrading an Existing Deployment

This is a breaking contract change: remove `enableQueueContinuation` and the SHR-specific
`queuePrivateDnsZoneResourceId` from existing SHR parameter files. Do not remove similarly named
parameters from other solutions. There is no supported switch back to direct timer execution.

### Parameter and networking migrations

Replace `paasNetworking` or `functionAppNetworkingConfig` with
`infrastructureNetworkingConfig`. Move policy and source fields into the `storage` and
`functionApp` families. `privateEndpointSubnetResourceIds` now uses `storage` and `functionApp`
keys instead of `sharedResources`; for a former shared placement, put the same subnet ID in both
keys. `privateDnsZoneResourceIds` remains the DNS object. The former ten scalar network inputs and
three DNS inputs are removed (118 to 108 root parameters); old names are not accepted. Explicitly
retain former false private-endpoint defaults when needed because an omitted value now defaults to
true. Regenerate and review Portal exports or migrate a copy of parameter files; customer files
are not changed automatically. These input renames do not change runtime app settings or active
continuation/recovery state. See the [networking guide](plan.md#deployment-networking-inputs).

Other renamed inputs are `zoneRedundant` to `appServicePlanZoneRedundant`,
`privateLinkScopeResourceId` to `azureMonitorPrivateLinkScopeResourceId`, and
`tagScalingPlanExclusionTag` to `tagScalingPlanExclusion`. Types, defaults, and behavior are
unchanged; old names are not accepted. The runtime setting remains
`Tag_ScalingPlanExclusionTag`, and shared-module input names are unchanged.

### Naming changes

The SHR-specific naming adapter and hashed Application Insights recipe were removed; this is not
an automatic migration. Compare resolved names and explicitly retain app, Storage, identity, and
plan IDs where required. Application Insights now follows the application identifier; there is no
compatibility path for retaining its former hashed name. The deployment-operation prefix and
session-host VM naming patterns are unchanged. See [brownfield deployments and naming](deploy.md#brownfield-deployments-and-naming).

### FSLogix consumer input changes

Portal exports and replacement deployments use `fslogixLocalProfileStorageAccountResourceIds`
and `fslogixRemoteProfileStorageAccountResourceIds`; Office containers use the separate
`fslogixLocalOfficeStorageAccountResourceIds` and
`fslogixRemoteOfficeStorageAccountResourceIds`. Each Office array contains separate accounts
paired with its Profile array in identical shard-group order. Existing shared-account Office data
is not moved; complete the storage/data transition before upgrading SHR. Replacements receive both
role mappings. See [separate Profile and Office accounts](../../plan/architecture.md#separate-profile-and-office-azure-files-accounts).

Before upgrading, hold new initiations, republish the additional-host Template Spec, and update
SHR together. Update any external `sessionHostTemplateSpecResourceId`, rename old generic account
keys to their explicit Profile counterparts, and regenerate/review the Portal parameter export.
Resource-group tag names and shard order are unchanged. This does not migrate data, resize
accounts, or convert legacy/v2 storage.

Generic local/remote account aliases and legacy container labels are not accepted. Use
`ProfileContainer`, `ProfileOfficeContainer`, `CloudCacheProfileContainer`, or
`CloudCacheProfileOfficeContainer`. `fslogixOSSGroups` contains ordered group names, not Entra
object IDs. With session-host FSLogix configuration enabled, nonempty OSS groups require
`ActiveDirectoryDomainServices` or `EntraDomainServices`; `EntraKerberos-Hybrid` creates Entra-only
joined hosts and rejects OSS. Set `fslogixShardOptions` to the existing Azure Files mode in
parameter files; its compatibility default is `None`. This does not migrate data, resize accounts,
or convert legacy/v2 storage. See [Cloud Cache and sharding](../../plan/architecture.md#cloud-cache-and-sharding),
[the OSS identity boundary](../../reference/features.md#object-specific-settings-and-session-host-identity),
and [consumer contract migration](../../plan/architecture.md#consumer-contract-migration-and-consistency).

The FSLogix container-size default is 30,000 MB, but the Portal preserves an existing
container-size tag rather than replacing it. Integrity monitoring defaults on. `diskSizeGB`
accepts `0`, `32`, `64`, `128`, `256`, `512`, `1024`, or `2048`; zero inherits the image default,
and explicit sizes must accommodate the image.

Before restarting an upgraded app, verify the [scaling plan exclusion contract](reference.md#scaling-plan-exclusion-contract).
An enabled plan's Exclusion tag must match SHR's configured tag name (default
`ScalingPlanExclusion`). The worker repairs blank/mismatched names on verified unshared
plans; shared mismatches still block work. Deploy the new scaling-plan custom role and
assignment, and allow RBAC propagation before testing repair.

1. Hold new batches with `InitiationEnabled=false` and persist `initiationEnabled=false` in the
   upgrade parameters. Record the current operation ID, image, deadline, accepted deployments and
   outstanding cleanup. Protect this information; saved operation state can contain credentials.
2. Stop the Function App using the approved operator process. Verify it is stopped and no live
   operation lease remains before updating code. An interrupted invocation may retain its lease
   for up to 30 minutes. Do not clear the lease or delete state to accelerate an upgrade.
3. If the previous app used a prebuilt ZIP, remove any run-from-package mount and obsolete SHR
   queue-extension binaries/registration through the approved code-deployment process first.
   Use the previous package manifest to identify its files. Do not broadly delete app content,
   host-storage blobs or Table entities.
4. Deploy the complete template and shared code while the app is stopped. The existing
   `session-host-replacer-worker` function is updated **in place** from queue to timer; a second
   worker name is not created. Its disabled setting is explicitly reset to `false`.
   The scheduled function is now `session-host-replacer-initiator`. The template explicitly
   enables it and sets `AzureWebJobs.session-host-replacer.Disabled=true` so the previous
   scheduled function cannot remain a second active initiator. Incremental deployment does
   not delete the old child function: verify it is disabled, then remove only that legacy
   function through the approved operator process while the app is stopped. Do not remove
   shared engine/modules or operation state.
   These settings use Microsoft's [function enable/disable mechanism](https://learn.microsoft.com/azure/azure-functions/disable-function)
   and are enforced on redeployment. Use `InitiationEnabled=false` to hold new batches,
   not a function's `Disabled` setting; the reconciliation timer must remain enabled to finish
   authorized work.
5. Before starting the app, verify both bindings, the shared engine/modules and the new native-timer
   host configuration are installed. Check that the app remained stopped throughout the update.
   Start it only after the code deployment is complete.
6. With initiation still held, verify the reconciliation timer resumes any authorized operation with the
   same ID, pinned image, intent, target and deadline. Existing `shrContinuation` rows, companion
   authorizations and recovery tables remain valid; obsolete generation metadata is ignored.
   A `NeedsAttention` operation remains stopped until checked recovery.
   Existing operations without `RecoveryPolicyVersion=1` retain their original fixed deadline.
   New operations use the configured no-progress window (default 168 hours); preserve an explicitly
   selected value during deployment. Checked `-ExtendDeadlineHours 168` recovery opts an eligible
   legacy operation into the new policy. Do not edit its deadline or clear state manually.
   Deploy the updated worker before using image-change requests; an older worker will not consume them.
7. Complete the live checks below, then resume initiation and persist the matching parameter value.

A former direct-timer app has no durable operation row. The reconciler does not invent an
authorization; the next enabled initiation tick assesses inventory and persisted deployment recovery
state before authorizing work. Previously accepted deployments and name mappings are not discarded.

**Historical queue cleanup is separate and explicit.** Incremental ARM deployment does not delete
old queue private endpoints, DNS zone groups, queue-only role assignments, queues or queued messages
merely because their declarations were removed. The new worker does not consume those messages.
After a successful pilot, inventory dependencies and use the approved cleanup process for resources
owned exclusively by the retired SHR queue transport. Never remove shared DNS zones, generic storage
roles, Blob/Table endpoints or durable operation state indiscriminately.

The shared Function App module now gates its automatic **Storage Queue Data Contributor**
assignment on `enableQueueStorage`. SHR passes `false`, so new SHR deployments receive host Blob
and deployment-state Table permissions without the queue role. Queue-enabled module callers keep
their existing queue access. Upgrading an existing SHR deployment does **not** revoke an earlier
queue-role assignment; remove that assignment explicitly only after confirming the identity and
storage-account scope are exclusive to the retired queue transport. An explicitly supplied
additional role remains caller-owned and is not filtered out by the capability switch.

**Next:** [Operate](operate.md).
