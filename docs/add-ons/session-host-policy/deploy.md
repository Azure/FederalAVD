[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Session Host Policy

Deploy this subscription-scoped add-on to assign selected policies to a dedicated session-host
resource group. Assign policies before creating hosts and verify their effect before admitting users.

1. Review [scope, ownership, and monitoring prerequisites](plan.md). The deployer needs permission
   for subscription policy definitions, resource-group assignments and managed identities, and
   role assignments at the target and referenced Gallery, DCR, and optional DCE scopes.
2. Publish the add-on Template Spec with
   [New-TemplateSpecs.ps1](../../../tools/New-TemplateSpecs.ps1), open it in Azure Portal, and
   select at least one capability. Save the exported parameter file for repeat deployment.
3. For a direct deployment, copy
   `customer-examples/parameters/add-ons/sessionHostPolicy.parameters.json` into the git-ignored
   `customer/parameters/` tree and set the target resources and capabilities. Deploy
   `deployments/add-ons/sessionHostPolicy/main.bicep` at subscription scope.
4. Confirm the selected assignment and managed identity, then check policy and guest state.
   Existing hosts require an intentional update or separate remediation where applicable.

Verify service and extension availability in each target cloud; Azure Monitor Agent is not
supported by this implementation in air-gapped clouds. See [cloud support](README.md#cloud-support)
and Microsoft's [Template Specs overview](https://learn.microsoft.com/azure/azure-resource-manager/templates/template-specs).

**Next:** [Operate](operate.md).
