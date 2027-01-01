[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Multi-subscription deployments
[Plan overview](README.md) · **Multi-subscription deployments**

# Multi-subscription deployments

Plan subscription boundaries and permissions before deploying resources across subscriptions.

## Multi-Subscription Support

This solution supports deploying Azure Virtual Desktop resources across multiple Azure subscriptions, enabling flexible resource organization, cost management, and adherence to organizational governance policies. You can separate the control plane, monitoring infrastructure, and compute resources into different subscriptions based on your requirements.

### Supported Deployment Patterns

**Control Plane and Monitoring in Separate Subscriptions:**

- AVD workspace, host pools, and application groups deployed to a control plane subscription
- Log Analytics workspace and monitoring resources deployed to a monitoring subscription
- Session hosts, storage accounts, and associated compute resources deployed to the current deployment subscription
- Ideal for centralized AVD control plane management with separate monitoring infrastructure

**Control Plane in Separate Subscription:**

- AVD control plane resources in one subscription
- Monitoring, session hosts, storage, and compute resources in the deployment subscription
- Useful for organizations with dedicated subscriptions for AVD management resources

### Configuration Parameters

Use the following subscription ID parameters in your parameter files or through the deployment UI:

| Parameter | Purpose | Default Behavior |
| --- | --- | --- |
| `controlPlaneSubscriptionId` | Subscription for AVD control plane resources (workspace, host pools, application groups) | Current deployment subscription if not specified |
| `monitoringSubscriptionId` | Subscription for Log Analytics workspace and monitoring resources | Current deployment subscription if not specified |

**Note:** Session hosts, storage accounts, and all other resources are deployed to the current deployment subscription context. To deploy these resources to a different subscription, you must run the deployment from that target subscription.

### Prerequisites for Multi-Subscription Deployments

1. **Service Principal or User Permissions**: The identity deploying the solution must have appropriate permissions (Contributor or equivalent) in all target subscriptions
2. **Network Connectivity**: If resources are in different subscriptions, ensure proper virtual network connectivity (peering, hub-spoke, or vWAN)
3. **Resource Provider Registration**: Required Azure resource providers must be registered in each subscription
4. **Azure Policy Compliance**: Ensure any subscription-level policies allow the required resource deployments

### Example Configuration

**Bicep Parameter File:**

```bicep
controlPlaneSubscriptionId = '11111111-1111-1111-1111-111111111111'   // Control plane subscription
monitoringSubscriptionId = '22222222-2222-2222-2222-222222222222'     // Monitoring subscription
// Session hosts and storage deploy to the current deployment subscription (where you run the deployment)
```

**Benefits:**

- **Cost Management**: Separate billing and cost tracking per workload or department
- **Governance**: Apply different Azure Policies and compliance requirements per subscription
- **Quota Management**: Distribute resources across subscriptions to avoid quota limitations
- **Security Boundaries**: Implement subscription-level isolation for sensitive workloads
- **Scale**: Overcome subscription-level resource limits by distributing components

**Considerations:**

- Cross-subscription resource references require proper RBAC assignments
- Networking between subscriptions requires virtual network peering or connectivity through a hub
- Private endpoints work across subscriptions but require proper network line-of-sight
- Managed identity assignments may need to span subscription boundaries
- To deploy session hosts and storage to a different subscription than monitoring/control plane, run the deployment from that target subscription context


**Next:** [Host pool planning](../solutions/host-pools/plan.md).
