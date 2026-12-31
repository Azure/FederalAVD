[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Run Commands on VMs
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Run Commands on VMs

## Requirements

- **Deployment user or service principal**
  - **Virtual Machine Contributor** on the resource group containing the target VMs. This permits the deployment to create Run Command resources and update the VMs when managed identities are attached.
  - **Managed Identity Operator** on each user-assigned managed identity supplied for scripts or logging. The deployment attaches those identities to the target VMs. This role is not needed when no user-assigned identity is supplied.
- **Managed identities used by the deployment** (these are runtime permissions, not permissions for the deployment user)
  - **Storage Blob Data Reader** on the scripts container for an identity used to download scripts from private Blob Storage.
  - **Storage Blob Data Contributor** on the logs container for an identity used to write Run Command output and error logs.
- **Azure portal form users**
  - The form queries storage accounts and containers to populate its selectors. Portal users need read access to the selected storage account and its container resources, and read access to any selected user-assigned identity. This is Azure Resource Manager access for the form; it does not grant blob data access.

> **Note:** No subscription-level role is required when the deployment and target VMs are in the specified resource group. If a supplied identity or storage account is in another resource group, grant the required permissions at that resource's scope. VMs in different Azure regions within the target resource group are supported.

## Select targets and scripts

The Portal offers a VM list or a name prefix and inclusive index range. Its list is limited to
50 VMs; a pattern can target larger groups. When `vmPrefix` is not empty, the template uses
the pattern instead of `vmNames`. VMs can be in different regions in the same resource group.

Choose a single inline script or URI, or a list of scripts. Use reachable, approved script
and logging sources in restricted networks. Review the [managed Run Command guidance](https://learn.microsoft.com/azure/virtual-machines/windows/run-command-managed)
and verify script effects before applying them broadly.

**Next:** [Deploy](deploy.md)
