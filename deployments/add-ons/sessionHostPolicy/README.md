# Session Host Policy add-on

Session Host Policy applies selected FederalAVD Azure Policy capabilities to session hosts in a
dedicated resource group. Use it to govern standard or externally managed hosts, including
delivering Compute Gallery VM Applications, without deploying an automated host pool.

Assign policies before creating hosts and review the dedicated resource-group ownership boundary.
Existing resources require deliberate updates or remediation; assignment alone does not establish
guest convergence.

For a first deployment, publish the add-on Template Spec and use its Portal form. For repeat
deployments, use an exported parameter file or copy
`customer-examples/parameters/add-ons/sessionHostPolicy.parameters.json` into
`customer/parameters/` and deploy at subscription scope.

- [Overview and deployment](../../../docs/add-ons/session-host-policy/README.md)
- [Plan and ownership](../../../docs/add-ons/session-host-policy/plan.md)
- [Parameter reference](../../../docs/add-ons/session-host-policy/reference.md)

**For maintainers:** See [Session Host Policy authoring](../../shared/modules/orchestration/sessionHostPolicy/docs/AUTHORING.md).

**Next:** [Plan Session Host Policy](../../../docs/add-ons/session-host-policy/plan.md).
