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

## FSLogix Initialization Rejects Permission-Based Sharding as Object Specific Settings

If initialization reports that Object Specific Settings require AD-domain-joined hosts despite
selecting `ShardPerms`, inspect the failed Run Command's `OSSGroups` parameter. Permission-based
sharding must pass `[]`; its storage permission groups are not OSS routing groups.

An older initializer incorrectly counted that empty JSON array as one item under Windows
PowerShell 5.1, triggering a redundant runtime OSS identity guard. Standard and automated
initializers no longer repeat this check. Deployment templates retain OSS eligibility validation;
the shared VM deployment also waits for successful domain joining before initialization.

Rebuild and republish the affected host-pool, PoC, additional-session-host, Session Host Replacer,
or session-host policy template before retrying the failed deployment or remediation through the
approved operator process. Updating the repository script alone does not replace the script
embedded in an existing Template Spec or an already submitted Run Command. If `OSSGroups` is
nonempty, correct the deployment inputs rather than bypassing the identity guard.

## FSLogix Initialization Fails With a Null-Valued Expression for Separate Office Accounts

If the initializer log points to `ToLowerInvariant()` in the Office account uniqueness check,
older standard session-host templates may have converted empty remote-account arrays into null
entries. This affects local-only Profile and Office configurations, including Entra Kerberos
shards; it does not mean that remote storage or storage-account keys are required.

The corrected initializer normalizes empty JSON arrays to empty PowerShell collections. Rebuild
and republish the affected host-pool, PoC, additional-session-host, or Session Host Replacer
template, then retry the failed host deployment through the approved operator process. Updating
the repository script does not change a Run Command already submitted to Azure.

## FSLogix Initialization Hangs When a Storage Key Starts With a Slash

Older templates passed Azure Files keys to `cmdkey.exe` without quoting the password value.
A valid Base64 key beginning with `/` could trigger a password prompt under Run Command, leaving
fresh EntraId/AzureFiles session hosts waiting until the 900-second initialization timeout and
preventing subsequent agent registration.

Use regenerated templates containing the self-contained native `CredWriteW` credential writer. The
same correction is included in the storage-key update add-on. Updating repository scripts alone
does not update an already published Template Spec or an existing submitted deployment.
Rebuild/republish the affected template and retry through the approved host-deployment process.
Do not regenerate an active account key merely to avoid its first character; coordinate all
consumers using the [key-update add-on's rotation precautions](key-distribution.md#credential-storage-and-rotation-safety).

If the native write reports a Win32 error, verify the actual Run Command identity, permission to
use `Add-Type`, effective credential-storage policy and required restart. The
[credential-storage security option](https://learn.microsoft.com/en-us/windows/security/threat-protection/security-policy-settings/network-access-do-not-allow-storage-of-passwords-and-credentials-for-network-authentication)
can prohibit persistence, and local policy cannot guarantee overriding domain or MDM settings.
Never include storage keys in troubleshooting output.

## Entra Kerberos Private-Endpoint Configuration Fails with HTTP 404

### Symptom

Azure Files storage deployment reaches NTFS permission configuration but fails with HTTP 404 when
Entra ID Kerberos and a private endpoint are enabled.

### Problem

The storage account enterprise application's identifier URIs must include the private-link FQDN
before NTFS permission configuration authenticates through that endpoint. FederalAVD updates the
application manifest before setting NTFS permissions and grants application consent afterward.

### Solution

Confirm the managed Run Commands executed in this order:

1. Storage application manifest update
2. NTFS permission configuration
3. Storage application consent grant

Within each Azure Files configuration phase, Profile and Office Run Commands execute serially
on the shared helper VM (Profile first, then Office), with explicit `Profile-` and `Office-`
command-name prefixes. Existing unprefixed Profile Run Command resources from older deployments
are not automatically renamed or removed; remove them only through the approved operator process.
Storage account and private endpoint loops
retain their existing concurrency. This avoids overlapping role commands on that VM, but does
not guarantee recovery from a stalled guest-agent or Azure provisioning-status update. Updating
the template does not change Run Commands already submitted to Azure; validate the ordering in
a fresh deployment.

Review these logs on the temporary deployment VM:

```text
C:\Windows\Logs\Update-StorageAccountApplicationManifest-*.log
C:\Windows\Logs\Set-NtfsPermissionsAzureFiles-*.log
C:\Windows\Logs\Grant-StorageAccountApplicationConsent-*.log
```

If the manifest update failed, verify that the deployment identity has the documented Microsoft
Graph permissions and that the private endpoint FQDN resolves from the deployment VM. Correct that
failure and redeploy; do not run NTFS permission configuration before the manifest update succeeds.

**Next:** [FSLogix Storage reference](reference.md)
