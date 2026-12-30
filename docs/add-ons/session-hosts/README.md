[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Session Hosts

Deploy additional VMs into an existing standard-management Azure Virtual Desktop host pool without
changing the pool infrastructure. For the first deployment, publish the add-on Template Spec and
select **AVD Session Hosts** in the Portal. Save the exported parameters for repeat deployments.

Use the [full host-pool deployment](../../solutions/host-pools/README.md) to create the host pool.
Use this add-on for manually adding capacity, or publish its Template Spec for
[Session Host Replacer](../session-host-replacer/README.md) to deploy rolling replacements.
Do not use it with an [automated host pool](../../solutions/automated-host-pools/README.md):
Azure Virtual Desktop owns that pool's session-host lifecycle.

The pool must have a registration token valid throughout deployment. The add-on reads the token
but does not create it; a missing or expired token causes initialization to fail. Check the
[prerequisites](plan.md#prerequisites) and required resource-group and Key Vault permissions.
For registration-key procedures, see [Microsoft Learn](https://learn.microsoft.com/azure/virtual-desktop/add-session-hosts-host-pool#generate-a-registration-key).

The shared session-host orchestration supports the documented image, identity, availability,
FSLogix, monitoring, customization, backup, security, and naming options. For Secret and Top
Secret environments, provide approved staged agent sources as needed; see the
[air-gapped guide](../../plan/air-gapped-clouds.md) and [reference](reference.md).

## In this guide

- [Plan](plan.md): prerequisites and permissions.
- [Deploy](deploy.md): Portal and parameter-file deployment.
- [Operate](operate.md): add, drain, and replace hosts.
- [Monitor](monitor.md): check host monitoring.
- [Troubleshoot](troubleshoot.md): diagnose deployment and initialization.
- [Reference](reference.md): parameters, naming, credentials, and Replacer integration.

**Next:** [Plan](plan.md).
