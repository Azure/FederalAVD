[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Run Commands on VMs
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Troubleshoot Run Commands on VMs

## Troubleshooting

### Run Commands Stuck or Causing Deployment Conflicts

Run Command resources are persistent ARM objects that remain on the VM after execution. If a deployment fails or is interrupted, orphaned run commands can block redeployment (name conflict) or accumulate toward the per-VM limit (~25).

See [Run Commands Stuck or Blocking Redeployment](../../troubleshoot/deployment.md#run-commands-stuck-or-blocking-redeployment) in the troubleshooting guide for PowerShell, CLI, and portal removal steps.

**Next:** [Reference](reference.md)
