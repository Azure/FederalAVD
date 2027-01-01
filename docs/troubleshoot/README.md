[FederalAVD](../../README.md) › [Docs](../README.md) › Troubleshoot
**Triage index** · [Deployment errors](deployment.md)

# Troubleshooting

Find the matching symptom, then follow the component troubleshooting steps.

## Top 5 First-Deployment Mistakes

The most common errors on a first FederalAVD deployment. Each links to a full symptom → problem → fix troubleshooting entry.

> **Pre-flight tip:** Run `tools/Test-AvdVmSize.ps1 -Location <your-region>` before deploying to catch VM size availability and vCPU quota issues before they fail a 20-minute deployment. See [vCPU Quota Exhaustion](../solutions/host-pools/troubleshoot.md#vcpu-quota-exhaustion).

1. [Storage data-plane RBAC — 403 when uploading artifacts](deployment-permissions.md#storage-blob-data-access-fails-with-403)
2. [Key Vault Crypto Officer missing — CMK deployment fails with Forbidden](deployment-permissions.md#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden)
3. [timeStamp in parameter file causes stale versions or naming conflicts](../solutions/image-build/troubleshoot.md#timestamp-in-parameter-file-causes-stale-image-versions)
4. [Editing `customer-examples/` instead of `customer/parameters/` — changes disappear on git pull](deployment.md#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten)
5. [Image Management deployed before AVD Shared Services — CMK encryption fails](deployment.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services)

### Deploying

| Symptom or error text you see | Go to |
| --- | --- |
| Role Assignment Failure | [Troubleshoot](deployment-permissions.md#role-assignment-failure) |
| Credentials Are Visible in Nested Deployment Parameters | [Troubleshoot](deployment.md#credentials-are-visible-in-nested-deployment-parameters) |
| Existing Key Vault Is Defined More Than Once | [Troubleshoot](deployment.md#existing-key-vault-is-defined-more-than-once) |
| Redeployment | [Troubleshoot](deployment.md#redeployment) |
| WinError 193 | [Troubleshoot](deployment.md#winerror-193) |
| Encryption at Host Not Enabled | [Troubleshoot](deployment.md#encryption-at-host-not-enabled) |
| Key Vault Name Conflict After Cleanup | [Troubleshoot](deployment.md#key-vault-name-conflict-after-cleanup) |
| RBAC Propagation Delay | [Troubleshoot](deployment-permissions.md#rbac-propagation-delay) |
| Managed Identity Token Request Fails with HTTP 400 | [Troubleshoot](deployment-permissions.md#managed-identity-token-request-fails-with-http-400) |
| LinkedAuthorizationFailed for DES, DCR, or DCE | [Troubleshoot](deployment-permissions.md#linkedauthorizationfailed-for-des-dcr-or-dce) |
| Run Commands Stuck or Blocking Redeployment | [Troubleshoot](deployment.md#run-commands-stuck-or-blocking-redeployment) |
| Storage Blob Data Access Fails with 403 | [Troubleshoot](deployment-permissions.md#storage-blob-data-access-fails-with-403) |
| Key Vault Crypto Officer Missing — CMK Deployment Fails with Forbidden | [Troubleshoot](deployment-permissions.md#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden) |
| Editing customer-examples/ Instead of customer/ — Changes Missing or Overwritten | [Troubleshoot](deployment.md#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten) |
| CMK Deployment Fails — Image Management Deployed Before AVD Shared Services | [Troubleshoot](deployment.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services) |

### Host pools & session hosts

| Symptom or error text you see | Go to |
| --- | --- |
| Session host and connection troubleshooting | [Troubleshoot](../solutions/host-pools/troubleshoot.md#session-host-and-connection-troubleshooting) |
| vCPU Quota Exhaustion | [Troubleshoot](../solutions/host-pools/troubleshoot.md#vcpu-quota-exhaustion) |
| Host Pool Registration Token Expired | [Troubleshoot](../solutions/host-pools/troubleshoot.md#host-pool-registration-token-expired) |
| Automated Hosts Remain Non-Compliant After Creation | [Troubleshoot](../solutions/automated-host-pools/troubleshoot.md#automated-hosts-remain-non-compliant-after-creation) |
| Dynamic Scaling Cannot Create Session Hosts | [Troubleshoot](../solutions/automated-host-pools/troubleshoot.md#dynamic-scaling-cannot-create-session-hosts) |
| Session host deployment fails at Initialize-SessionHost (registration token) | [Troubleshoot](../add-ons/session-hosts/troubleshoot.md#session-host-deployment-fails-at-initialize-sessionhost-registration-token) |

### FSLogix

| Symptom or error text you see | Go to |
| --- | --- |
| FSLogix Initialization Rejects Permission-Based Sharding as Object Specific Settings | [Troubleshoot](../add-ons/fslogix-storage/troubleshoot.md#fslogix-initialization-rejects-permission-based-sharding-as-object-specific-settings) |
| FSLogix Initialization Fails With a Null-Valued Expression for Separate Office Accounts | [Troubleshoot](../add-ons/fslogix-storage/troubleshoot.md#fslogix-initialization-fails-with-a-null-valued-expression-for-separate-office-accounts) |
| FSLogix Initialization Hangs When a Storage Key Starts With a Slash | [Troubleshoot](../add-ons/fslogix-storage/troubleshoot.md#fslogix-initialization-hangs-when-a-storage-key-starts-with-a-slash) |
| Entra Kerberos Private-Endpoint Configuration Fails with HTTP 404 | [Troubleshoot](../add-ons/fslogix-storage/troubleshoot.md#entra-kerberos-private-endpoint-configuration-fails-with-http-404) |

### Images & artifacts

| Symptom or error text you see | Go to |
| --- | --- |
| timeStamp in Parameter File Causes Stale Image Versions | [Troubleshoot](../solutions/image-build/troubleshoot.md#timestamp-in-parameter-file-causes-stale-image-versions) |
| Image Build Troubleshooting | [Troubleshoot](../solutions/image-build/troubleshoot.md#image-build-troubleshooting) |
| Artifacts | [Troubleshoot](../solutions/image-management/troubleshoot.md#artifacts) |

### Monitoring

| Symptom or error text you see | Go to |
| --- | --- |
| AVD Insights DCR reports missing Perf or Event tables | [Troubleshoot](../solutions/shared-services/troubleshoot.md#avd-insights-dcr-reports-missing-perf-or-event-tables) |

## Getting help

If you encounter issues not covered here:

1. **Check existing documentation:**
   - [Update-ImageArtifacts Script Guide](../solutions/image-management/reference-artifact-script.md)
   - [Troubleshooting Guide](README.md)
   - [Quick Start Guide](../get-started/README.md)

2. **Review example artifacts:**
   - `customer-examples/artifacts/Microsoft-VSCode/` - Simple installer example
   - `customer-examples/artifacts/Configure-Office365Policy/` - Configuration example
   - `customer-examples/artifacts/Microsoft-FSLogix/` - Download and install example

3. **Search GitHub issues:**
   - [FederalAVD Issues](https://github.com/Azure/FederalAVD/issues)
   - Search for error messages or similar problems

4. **Create a new issue:**
   - Include artifact script code
   - Include relevant log excerpts
   - Describe expected vs. actual behavior
   - Mention Azure environment (Commercial, Government, etc.)

**Next:** [Deployment errors](deployment.md).
