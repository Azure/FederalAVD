[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Session Hosts

Use deployment and initialization evidence to diagnose hosts created by the Session Hosts
add-on before retrying a batch.

- **FSLogix inputs:** Check Profile and Office account IDs and their shard order in the exported
  parameters. Review the [FSLogix reference](reference.md#fslogix) and
  [initialization troubleshooting](../fslogix-storage/troubleshoot.md#fslogix-initialization-fails-with-a-null-valued-expression-for-separate-office-accounts).
- **Deployment or join:** Inspect the failed deployment operation and extension error, then check
  the selected identity, credentials vault, subnet, and image against the
  [prerequisites](plan.md#prerequisites). Use the [central troubleshooting guide](../../troubleshoot/README.md)
  and Microsoft's [domain-join guidance](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/active-directory-domain-join-troubleshooting-guidance)
  for the observed failure.

## Session host deployment fails at Initialize-SessionHost (registration token)

### Symptom

The Session Hosts add-on deployment fails at the `initializeSessionHost` Run Command with an error similar to:

```text
Unable to process template language expressions for resource
'/subscriptions/<subscription-id>/resourceGroups/<hosts-resource-group>/providers/Microsoft.Compute/virtualMachines/<vm-name>/runCommands/initializeSessionHost'
at line '1' and column '<n>'. 'The language expression property 'token' can't be evaluated.'
```

The key phrase is **`The language expression property 'token' can't be evaluated`**.

### Cause

The host pool registration token is missing or expired. The add-on reads the existing token; it
does not generate one.

### Solution

Generate a new host-pool registration token that remains valid for the entire deployment using
[Microsoft's registration-key instructions](https://learn.microsoft.com/azure/virtual-desktop/add-session-hosts-host-pool#generate-a-registration-key),
then redeploy the Session Hosts add-on. See the [add-on prerequisites](plan.md#prerequisites).
Do not copy the token into deployment parameters.

**Next:** [Reference](reference.md).
