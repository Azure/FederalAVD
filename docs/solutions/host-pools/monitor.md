[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Host pools: Monitor

## Monitoring

Enable monitoring when required, or select approved existing Log Analytics, data collection rule
(DCR), and data collection endpoint (DCE) resources. Policy-governed subscriptions may require the
workspace before other resources are deployed. Validate ingestion and alerts after deployment.
See [monitoring parameters](../../../deployments/hostpools/README.md#monitoring) and [AVD Alerts](../../add-ons/avd-alerts/README.md).

## Backup verification

For enabled Azure Backup, inspect the policy and the relevant protected items:

```powershell
Get-AzRecoveryServicesBackupProtectionPolicy -VaultId $vaultId
Get-AzRecoveryServicesBackupItem -WorkloadType AzureVM -VaultId $vaultId
Get-AzRecoveryServicesBackupItem -WorkloadType AzureStorage -VaultId $vaultId
```

**Next:** [Troubleshoot](troubleshoot.md).
