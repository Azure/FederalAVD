[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Shared Services
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Shared Services

Inspect subscription deployment operations and submitted parameters first. A missing output can
mean its associated resource was not selected or created.

| Symptom | Check |
| --- | --- |
| Private endpoint deployment fails | Supply the Operations subnet for a new selected vault endpoint; Backup DNS integration also needs Backup, Blob, and Queue zone IDs. |
| Key Vault inaccessible | Verify the public-access mode, approved rules, DNS, endpoint, and authorized client path. Trusted-service bypass does not authorize arbitrary clients. |
| Workspace update fails | `Update` requires the existing workspace ID; global workspace management also requires its endpoint subnet. |
| Monitoring deployment fails | Check the target subscription, AMPLS permissions, and workspace tables write permission. |
| No protected FSLogix shares | The vault and policy do not register shares; the consumer registers eligible shares. |

See [FederalAVD troubleshooting](../../troubleshoot/README.md) for broader deployment failures.

**Next:** [Shared Services reference](reference.md).
