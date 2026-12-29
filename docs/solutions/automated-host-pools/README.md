[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Automated Host Pools
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Automated host pools

An automated Azure Virtual Desktop (AVD) host pool uses Session Host Configuration to manage its
session-host VMs. This deployment creates the pooled host pool and supporting resources; it deploys
FSLogix storage by default.

Use an automated host pool when you want:

- AVD to replace session hosts when you update their image or configuration.
- Supported session-host settings applied through Azure Policy.
- Optional autoscaling that can create and remove session hosts.
- Session-host credentials read from Key Vault secrets instead of passed to each host.

Choose the host pool type that fits your needs:

| Need | Choose |
| --- | --- |
| Azure Government, Azure Government Secret, or Azure Government Top Secret | [Standard host pool](../host-pools/README.md) |
| Entra ID–joined session hosts with the `EntraId` identity solution | [Standard host pool](../host-pools/README.md) |
| AVD creates, updates, and replaces the session-host VMs for you | Automated host pool |
| You keep managing the session-host VMs, with image-based replacement through Session Host Replacer | [Standard host pool](../host-pools/README.md) |
| Personal host pool | [Standard host pool](../host-pools/README.md) |

> [!IMPORTANT]
> Automated host pools are supported only in Azure Commercial.

**Next steps:** Compare options in the [host pool management decision guide](../../plan/host-pool-types.md),
then see the [planning and deployment pages](#pages), [prerequisites](plan.md#prerequisites), and
[Automated Host Pool Template Reference](../../../deployments/automatedHostPools/README.md).

Automated host pools use a different, immutable Azure Virtual Desktop management approach, not a
more automated edition of the standard template. See the
[host pool management decision guide](../../plan/host-pool-types.md) to compare lifecycle ownership,
supported scenarios, scaling, image updates, and the Session Host Replacer alternative.

> [!WARNING]
> Don't use Session Host Replacer, the standalone Session Hosts add-on, or external VM lifecycle
> automation with an automated host pool. Change Session Host Configuration and use native Session
> Host Update and autoscale instead.

---

> [!TIP]
> **First deployment:** Use the Automated Host Pool Template Spec portal form. The guided form
> explains conditional settings, validates compatible choices, and shows how the deployment inputs
> fit together. On **Review + create**, select **Create**. After the deployment is submitted, select
> **Download template and parameters** and save the generated parameter file for repeatable
> PowerShell or CI/CD deployments.

## Pages

- [Plan](plan.md) - Prerequisites, placement, availability, and feature boundaries.
- [Deploy](deploy.md) - Portal and repeat deployment workflows.
- [Operate](operate.md) - Image updates, autoscaling, and readiness.
- [Monitor](monitor.md) - Shared monitoring and backup checks.
- [Troubleshoot](troubleshoot.md) - Routes for common issues.
- [Reference](reference.md) - Storage, identity, networking, and template behavior.

**Next:** [Plan](plan.md).
