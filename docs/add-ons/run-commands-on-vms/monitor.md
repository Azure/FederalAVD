[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Run Commands on VMs
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Run Commands on VMs

## Review results

Review the deployment and each VM's managed Run Command status and output. When logging is
configured, the template writes separate output and error blobs named with the VM, command,
and deployment timestamp. The logging identity needs Storage Blob Data Contributor on the
logs container. The template exposes no outputs.

Do not put secrets in command output or ordinary script parameters; use protected parameters
where applicable and follow the approved secret-handling process.

**Next:** [Troubleshoot](troubleshoot.md)
