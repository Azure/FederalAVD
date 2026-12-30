[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Session Host Policy

Use this add-on to apply selected FederalAVD session-host policies to a dedicated resource group
without deploying an automated host pool. Assign the policies before adding hosts, then verify policy
and guest state; existing resources need deliberate updates or remediation.

This add-on is the supported path for delivering Compute Gallery VM Applications to standard
host pools. The standard host-pool deployment, Session Hosts add-on, and Session Host Replacer
do not expose VM Application parameters. Automated host pools have their own
`sessionHostVmApplications` input and are supported only in Azure Commercial.
See the [VM Applications guide](../../vm-applications.md).

Capabilities include an authoritative ordered application list, Azure Monitor Agent and DCR
associations, Guest Attestation, managed-disk isolation, host encryption, an existing Disk
Encryption Set, Availability Set placement, Accelerated Networking, and OS disk sizing and
Windows partition expansion. General guest configuration, FSLogix, time zones, ownership-tag
inheritance, and private customizations are outside this add-on.

## Deploy

Publish the add-on as a Template Spec and use its guided Portal form for a first deployment;
retain the exported parameter file for repeat deployments. For direct subscription-scope
deployment, copy `customer-examples/parameters/add-ons/sessionHostPolicy.parameters.json` to
the git-ignored `customer/parameters/` tree, replace the example resource IDs, and deploy
`deployments/add-ons/sessionHostPolicy/main.bicep`.

The deployer needs permissions to create subscription policy definitions, resource-group policy
assignments and managed identities, and role assignments on the target resource group and the
referenced Compute Gallery, DCR, and optional DCE. Select at least one capability.
See [planning and ownership](plan.md), [deployment steps](deploy.md), and the [reference](reference.md).

## Cloud support

Application versions must exist and be replicated to the VM region. This implementation does not
support Azure Monitor Agent in air-gapped clouds. Before enabling a capability in Azure Government
Secret or Top Secret, verify provider, extension, API version, and regional availability. Transfer
and publish packages separately. See the [air-gapped guide](../../plan/air-gapped-clouds.md).

Azure Policy evaluates resources and may deploy related resources asynchronously. Review
[Microsoft's Azure Policy overview](https://learn.microsoft.com/azure/governance/policy/overview)
and verify guest state before admitting users.

**For maintainers:** See [policy authoring](../../../deployments/shared/modules/orchestration/sessionHostPolicy/docs/AUTHORING.md).

**Next:** [Plan](plan.md).
