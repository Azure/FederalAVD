[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Automated Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md)

# Automated host pools: Troubleshoot

Start with the symptom and check the detailed entries below.

| Symptom | Start here |
| --- | --- |
| First-deployment RBAC propagation | [RBAC propagation delay](../../troubleshoot/deployment-permissions.md#rbac-propagation-delay) |
| Run Commands stuck | [Run Commands stuck](../../troubleshoot/deployment.md#run-commands-stuck-or-blocking-redeployment) |
| Image update blocked or autoscale left disabled | [Image updates](operate.md#image-updates) |
| Profile/Office pairing errors | [Paired Profile and Office accounts](reference.md#paired-profile-and-office-azure-files-accounts) |
| Secret picker can't reach the vault | [First deployment](deploy.md#first-deployment-template-spec-portal-forms) |
| SKU unavailable | [FSLogix SKU availability](../host-pools/plan.md#fslogix-sku-availability-in-the-portal) |

## Automated Hosts Remain Non-Compliant After Creation

### Symptom

New dynamically created session hosts appear in the host pool, but one or more expected settings
are temporarily absent, including monitoring associations, private customizations, managed-disk
network restrictions, or other automated-host policy settings.

### Problem

Automated host-pool policies use `AfterProvisioningSuccess` evaluation delay. Azure first completes
VM provisioning, then evaluates DeployIfNotExists or Modify assignments. Policy evaluation,
managed-identity role propagation, and remediation deployments are asynchronous, so the VM can be
visible before all settings are applied.

### Solution

In the Azure portal, open **Policy > Compliance**, select the assignment scoped to the automated
session-host resource group, and inspect the component policy state and latest deployment. Allow an
initial evaluation interval before treating the host as failed.

If the resource remains non-compliant, trigger a resource-group compliance scan:

```powershell
Start-AzPolicyComplianceScan -ResourceGroupName '<session-host-resource-group>'
```

After the scan completes, use an authorized Azure Policy or VM update workflow for non-compliant assignments.
Inspect the nested remediation deployment before retrying; an authorization, identity attachment,
artifact download, or VM provisioning error requires correcting that cause rather than repeatedly
starting remediation.

## Dynamic Scaling Cannot Create Session Hosts

### Symptom

An automated host pool deploys successfully, but its dynamic scaling plan cannot create new session
hosts or retrieve the domain-join credentials.

### Problem

The tested create/delete autoscale path submits Compute VM creation as the host-pool managed
identity, not as the deployment operator or policy identity. The Azure Virtual Desktop enterprise
application separately needs subscription-level scaling-plan orchestration roles and Key Vault
secret access. Its application ID is `9cdead84-a844-4324-93f2-b2e6bb768d07`; its object ID is
tenant-specific and must not be copied from another tenant.

### Solution

Resolve the enterprise application's object ID in the deployment tenant:

```powershell
$avdServicePrincipalObjectId = az ad sp list `
    --filter "appId eq '9cdead84-a844-4324-93f2-b2e6bb768d07'" `
    --query '[0].id' `
    --output tsv
```

Supply that value as `avdServicePrincipalObjectId` and redeploy. For create/delete dynamic scaling,
the template assigns **Desktop Virtualization Power On Off Contributor** and **Desktop
Virtualization Virtual Machine Contributor** at subscription scope, plus **Key Vault Secrets User**
on the credentials Key Vault. Verify those assignments if host creation still fails.
Also verify that the host-pool managed identity has its resource-scoped VM, network, image, host
pool, credentials Key Vault, and optional Disk Encryption Set roles.

---

**Next:** [Reference](reference.md).
