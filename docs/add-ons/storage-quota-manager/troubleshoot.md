[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Storage Quota Manager
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Storage Quota Manager

## Troubleshooting

### Function not executing

- Verify the Function App is running and `storage-quota-manager` exists with a timer trigger.
- Confirm `TimerSchedule` is a valid six-field NCRONTAB expression; schedules use UTC.
- Check runtime Blob DNS and outbound connectivity from the integration subnet.
- Verify Blob Data Owner on runtime storage and allow time for RBAC propagation.

### Quota not increasing

1. **Permissions** — verify the managed identity has the selected quota-management role on each target storage resource group
  using `Get-AzRoleAssignment -ObjectId '<functionAppPrincipalId deployment output>'`.
2. **Threshold** — confirm shares have enough usage to trigger the logic (< 50 GiB or < 500 GiB remaining).
3. **App Settings** - check `StorageResourceGroupIds`, `EnableDetailedLogging`, and `ResourceManagerUri` in the Function App configuration.
4. **Limits / compatibility** — inspect explicit share/account-limit messages or failed API calls.
   Verify cloud API/SKU availability and v2 service usage responses. Do not retry with an older
   API that omits v2 fields or silently change performance provisioning.

### Authentication errors in invocation logs

- Confirm the configured managed identity is attached to the Function App and matches `functionAppPrincipalId`.
- Re-run the role assignment module or assign the selected quota-management role.

### Storage accounts not found

- Verify `storageResourceGroupIds` contains the correct full resource-group IDs (including subscriptions).
- Confirm the storage accounts exist in those resource groups.

**Next:** [Reference](reference.md)
