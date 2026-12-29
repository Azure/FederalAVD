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

FSLogix `ShardOSS` requires supported AD-domain-joined session hosts. Current
`EntraKerberos-Hybrid` describes synchronized users on Entra-only joined hosts; use `ShardPerms`,
not OSS. Entra Domain Services OSS is eligible in the forms and backend but is untested in a live deployment.
Cloud Cache with `ShardPerms` is rejected; use `None` or supported OSS configuration instead.
Entry-template, policy-assignment, and remediation guards reject unsupported requests.
These guards do not force a previously successful configuration Run Command to execute again.

The automated host-pool implementation automatically uses per-share Azure RBAC for Entra Kerberos
group restrictions. For `EntraKerberos-Hybrid`, its deployment VM does not resolve AD group SIDs
and does not require domain-controller line-of-sight or lookup credentials. Azure Files with AD DS
applies selected groups through per-share Azure RBAC; Entra Domain Services applies group NTFS ACLs;
Azure NetApp Files uses its NTFS workflow.

See [the OSS identity boundary](../../reference/features.md#object-specific-settings-and-session-host-identity).

This subscription-scoped deployment creates a pooled Azure Virtual Desktop host pool that uses
Session Host Configuration (`managementType: Automated`). Azure Virtual Desktop owns creation,
update, and replacement of the session-host virtual machines.

`automatedHostPool.bicep` is the published entry template. It composes AVD Shared Services and
directly deploys the pool-specific resources in one flattened template. The published ARM
template is `deployments/automatedHostPools/automatedHostPool.json`.

For Entra-joined hosts, **Enable Microsoft Entra Kerberos ticket retrieval** sets the client policy
independently of FSLogix. It supports Entra Kerberos workloads and the partial-TGT exchange for
synchronized users accessing on-premises AD resources. It does not create or publish the Entra
Kerberos server object; the domain must already have that object, supported domain-controller
updates, synchronized identity attributes, and network line-of-sight. `LoadCredKeyFromProfile`
remains separate and is applied only when FSLogix profile roaming is configured, so Entra credential
and software private-key material follows the loaded profile.

This is not a more automated edition of the standard template; it selects a different, immutable
Azure Virtual Desktop management approach. Use the
[host pool management decision guide](../../plan/host-pool-types.md) to compare lifecycle
ownership, supported scenarios, scaling, image updates, and the Session Host Replacer alternative.

Don't use Session Host Replacer, the standalone Session Hosts add-on, or external VM lifecycle
automation with this host pool. Change Session Host Configuration and use native Session Host
Update and autoscale instead.

See [Automated Host Pool PowerShell Scripts](../../../deployments/automatedHostPools/scripts/README.md) for solution-owned scripts and the
distinction between automated and directly managed session-host initialization.

> Automated host pools currently require Azure Commercial and the
> `Microsoft.DesktopVirtualization/hostPools@2025-11-01-preview` API. Use the standard
> `deployments/hostpools` solution for sovereign clouds, personal host pools, and directly managed
> session-host VMs.
>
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
