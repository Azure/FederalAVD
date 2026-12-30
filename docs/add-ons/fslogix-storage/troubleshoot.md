[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md) · [Key distribution](key-distribution.md)

# Troubleshoot FSLogix Storage

## Common failures

Verify resource-provider registration, the selected subscription and region, DNS from the temporary
VM and session hosts, and private or public network access in that order.

| Symptom | Possible cause | Action |
| --- | --- | --- |
| Private networking cannot be submitted | Required subnet or DNS inputs are missing. | Supply the selected private endpoint and DNS inputs; required inputs block submission or deployment. |
| Storage access subnet is not listed | The subnet lacks an eligible Storage service endpoint. | Enable `Microsoft.Storage` in the storage region or `Microsoft.Storage.Global`, then refresh inventory. |
| File DNS zone is absent or wrong | The selected subscription has no matching zone or multiple zones. | Select the correct DNS subscription, zone, and resource group; verify resolution. |
| Account tags are missing | The parameter or published Template Spec version is outdated. | Inspect submitted per-resource-type tags and the published version; local source changes do not update a published spec. |
| Service-endpoint-only retry creates a private endpoint | A historical deployment uses its original template. | Republish the template and explicitly set `storagePrivateEndpoint` to false for the retry. |
| Credential or domain join failure | Missing vault settings, secrets, DNS, OU permissions, or ADWS. | Verify vault deployment access and secrets, domain credentials, DNS, OU access, and ADWS TCP 9389 reachability. |
| Entra Kerberos automation fails | Graph application permissions or consent are missing. | Connect to the correct Graph environment and run `.\tools\Test-EntraKerberosManagedIdentityPermissions.ps1`. |
| Backup registration or restore fails | Key access, policy exception, region, DNS, or registration order is incorrect. | Verify shared-key access, vault subscription and region, DNS, and endpoint creation before protected-item registration. |

Live storage access, backup, restore, and external VDI behavior require validation in the target
cloud. Offline template and form checks do not prove those outcomes.

**Next:** [FSLogix Storage reference](reference.md)
