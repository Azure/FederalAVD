[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Session Host Policy

Update the selected policy capabilities and manage application assignments for the dedicated
session-host resource group. Coordinate changes with the resource group's policy owner.

## Change VM Applications

`vmApplications` is the authoritative ordered list for the VM application profile. Review the
complete list, including install order and applications being removed, before redeploying; do not
independently manage the same VM property through another policy or automation. Publish and
replicate application versions separately. An updated assignment does not immediately converge
existing VMs: use an intentional VM update or an appropriate Azure Policy remediation, then
verify application readiness.

An empty `vmApplications` list omits the capability from the deployment; incremental deployment
does not delete an existing assignment. Intentionally retire an assignment through the approved
policy-management process when relinquishing enforcement. Removing an assignment is not evidence
that applications have been removed from hosts.

See [VM Application lifecycle](plan.md#vm-application-lifecycle),
[application delivery](../../solutions/image-management/vm-applications.md#when-session-hosts-get-apps), and Microsoft's
[remediation guidance](https://learn.microsoft.com/azure/governance/policy/how-to/remediate-resources).

**Next:** [Monitor](monitor.md).
