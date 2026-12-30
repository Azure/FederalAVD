# Session Hosts add-on

The Session Hosts add-on deploys additional VMs into an existing standard-management Azure Virtual
Desktop host pool without changing its infrastructure. It can also be published as the session-host
Template Spec consumed by Session Host Replacer.

Use it to add capacity to a standard pool; use the full host-pool deployment to create the pool.
Automated host pools own their host lifecycle and do not use this add-on. The host pool must have a
registration token valid for the entire deployment; the add-on reads but does not create it.

For a first deployment, publish the add-on Template Spec and deploy **AVD Session Hosts** using the
Portal form. Save the exported parameter file for subsequent resource-group deployments. See the
[deployment guide](../../../docs/add-ons/session-hosts/deploy.md).

- [Overview](../../../docs/add-ons/session-hosts/README.md)
- [Plan](../../../docs/add-ons/session-hosts/plan.md)
- [Deploy](../../../docs/add-ons/session-hosts/deploy.md)
- [Operate](../../../docs/add-ons/session-hosts/operate.md)
- [Monitor](../../../docs/add-ons/session-hosts/monitor.md)
- [Troubleshoot](../../../docs/add-ons/session-hosts/troubleshoot.md)
- [Reference](../../../docs/add-ons/session-hosts/reference.md)

**Next:** [Plan Session Hosts](../../../docs/add-ons/session-hosts/plan.md).
