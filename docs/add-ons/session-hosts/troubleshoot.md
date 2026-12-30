[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Session Hosts

Use deployment and initialization evidence to diagnose hosts created by the Session Hosts
add-on before retrying a batch.

- **Registration:** The add-on reads an existing token and cannot create one. If initialization
  fails, check its lifetime and follow [registration-token troubleshooting](../../troubleshoot/README.md#session-host-deployment-fails-at-initialize-sessionhost-registration-token).
- **FSLogix inputs:** Check Profile and Office account IDs and their shard order in the exported
  parameters. Review the [FSLogix reference](reference.md#fslogix) and
  [initialization troubleshooting](../../troubleshoot/README.md#fslogix-initialization-fails-with-a-null-valued-expression-for-separate-office-accounts).
- **Deployment or join:** Inspect the failed deployment operation and extension error, then check
  the selected identity, credentials vault, subnet, and image against the
  [prerequisites](plan.md#prerequisites). Use the [central troubleshooting guide](../../troubleshoot/README.md)
  and Microsoft's [domain-join guidance](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/active-directory-domain-join-troubleshooting-guidance)
  for the observed failure.

**Next:** [Reference](reference.md).
