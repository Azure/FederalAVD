[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Session Host Policy

Investigate the assignment, remediation task, and affected host when a Session Host Policy
capability does not converge. Policy evaluation and guest installation are asynchronous.

- **Noncompliance or remediation failure:** Confirm the affected resource is in the dedicated
  target resource group, inspect assignment and task details, and check the policy identity's
  required role assignments. Use Microsoft's [remediation troubleshooting](https://learn.microsoft.com/azure/governance/policy/how-to/remediate-resources).
- **VM Application failure:** Verify the version is replicated to the VM region and inspect
  provisioning and application status. `treatFailureAsDeploymentFailure` defaults to `true`;
  verify the guest is ready before admitting users. See
  [VM Application failure handling](../../solutions/image-management/vm-applications.md#failure-handling).
- **Disk expansion:** Inspect the size-specific Run Command and the guest volume, not compliance
  alone. The add-on does not start, stop, or drain hosts; use the
  [disk expansion procedure](reference.md#os-disk-sizing-and-partition-expansion).

For shared issues see [central troubleshooting](../../troubleshoot/README.md). Maintainers can
inspect the [policy authoring guide](../../../deployments/shared/modules/orchestration/sessionHostPolicy/docs/AUTHORING.md)
for definitions, identity responsibilities, and validation.

**Next:** [Reference](reference.md).
