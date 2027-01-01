[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Host pools: Plan

## Before you start

- [ ] Complete the [quick-start prerequisites](../../get-started/README.md#2-check-prerequisites), including permissions and licensing.
- [ ] Choose pooled or personal hosts and review [host-pool management approaches](../../plan/host-pool-types.md). The management approach cannot be changed after creation.
- [ ] Identify the subscription, regions, VNet, subnet, DNS, and required outbound connectivity.
- [ ] Decide whether to use a marketplace image, an existing gallery image, or a new custom image.
- [ ] Decide how identity, user access, FSLogix, encryption, monitoring, and backup will be managed.
- [ ] Keeping the form's default AD DS join? Prepare the domain-join account, OU permissions and DNS in [Domain and feature prerequisites](#domain-and-feature-prerequisites).
- [ ] Identify any resources that must preexist or have separately owned lifecycles; see [deployment dependencies](../../get-started/README.md#path-c--build-and-customize).

For Secret or Top Secret, use a standard host pool and the [air-gapped deployment checklist](../../plan/air-gapped-clouds.md#deploy-step-by-step).
For a disposable demonstration instead, use the [Standard PoC](../../get-started/README.md#path-a--try-federalavd).
When a deployment-helper VM is required, it uses a separate temporary resource group that the
deployment removes during cleanup.

## Recommended first production choices

| Form area | Form default | Change it when |
| --- | --- | --- |
| Identity | AD DS join with manual credential entry | Use Entra ID for cloud-only joined hosts, or Entra Domain Services for a managed-domain design. AD DS requires domain-controller connectivity and domain-join credentials. |
| Image | Marketplace Windows 11 multi-session Microsoft 365 image for pooled hosts | Use a gallery image when reusing an existing image, or build a custom image for a managed image lifecycle. Personal pools default to the Windows 11 Enterprise offer and SKU. |
| FSLogix | Deploy storage; Premium Azure Files with Provisioned v2 | Clear deployment if profiles aren't needed. Choose Standard/Legacy when your workload and cost model favor HDD/pay-as-you-go, and validate SKU availability. |
| Security: public access and private endpoints | Private connectivity; public access disabled and private endpoints enabled for newly created PaaS resources | Use restricted service endpoints when private endpoints are unavailable and the subnet and DNS design is approved. Unrestricted public access needs an explicit approved design. |
| Disk encryption keys | HSM-backed double encryption | Use `PlatformManaged` or another CMK mode when policy allows. Confidential VMs do not support double-encryption modes. |
| Monitoring | Enable AVD Insights and create monitoring resources | Reuse approved workspace, DCR, and DCE resources; disable only when permitted by the monitoring and policy design. |
| Backup | Enable Azure Backup and create a Recovery Services vault as needed | Reuse an approved vault or disable backup when the recovery design does not require it. |

**Portal baseline and Bicep minimal defaults:** The Portal form defaults to HSM-backed disk double encryption and backup and collects the inputs those settings need. Direct Bicep uses minimal defaults (`PlatformManaged`, `recoveryServices: false`) to reduce required parameters; download and reuse Portal-generated parameters to keep those selections in code. The form also defaults new Profile Azure Files to Premium/Provisioned v2; direct Bicep defaults to Standard/Legacy.

For standard pools, plan scheduled power management with an AVD scaling plan. Review
[scaling-plan operation](operate.md#scaling-plans) before enabling it.

## FSLogix SKU availability in the Portal

Both the standard and automated host-pool Portal forms use the same Azure Files SKU availability
checks for newly deployed FSLogix storage. The checks use the session-host subscription and region,
not the AVD control-plane region. Available SKUs must match the account kind, tier, billing model,
and redundancy. Location restrictions covering the host region, or restrictions without location
values, block the SKU. Office checks resolve inherited Profile tier, billing, and redundancy first.

Redundancy selectors show only available choices. Zonal hosts default to ZRS when available;
otherwise an available SKU is selected. Invalid Office inheritance requires an explicit choice.
Loading, empty, or failed inventory cannot silently switch billing to Legacy; required selectors
and existing quota-field validation block submission.

Existing storage and Azure NetApp Files bypass these Azure Files SKU checks. Personal host pools,
available only in the standard solution, also bypass these checks.

This is a Portal preflight check, not a capacity reservation or deployment guarantee. Scripted
deployments must verify availability separately.

## Explicit deployment locations

`controlPlaneLocation` defaults to the subscription deployment location; `virtualMachinesLocation`
defaults to the control-plane location and controls hosts, storage, deployment helpers, shared
monitoring, Key Vaults, and backup. Only AVD control-plane resources use `controlPlaneLocation`.
Existing resource IDs retain their placement. The form defaults the VM location to the control-plane
location and filters VNets to that selection.

Set both locations explicitly for split-location deployments. The VM location must match the VNet
containing the selected host subnet; empty strings are invalid. See the
[location and naming contract](../../../deployments/shared/modules/orchestration/naming/README.md#explicit-locations-and-naming-bundles).

For scripted deployments, verify the VNet location against the selected VM location:

```powershell
$vnetResourceId = $virtualMachineSubnetResourceId -replace '/subnets/[^/]+$', ''
$vnetLocation = az resource show --ids $vnetResourceId --query location --output tsv
if ($LASTEXITCODE -ne 0) { throw 'Unable to read the session-host VNet location.' }
if ($vnetLocation -ne $virtualMachinesLocation) { throw 'VM and VNet locations do not match.' }
```

## DNS and required endpoints

Create or reuse and link the private DNS zones needed by selected private endpoints. Common
Commercial/Government examples include `privatelink.wvd.microsoft.com` /
`privatelink.wvd.azure.us`, `privatelink.blob.core.windows.net` /
`privatelink.blob.core.usgovcloudapi.net`, `privatelink.file.core.windows.net` /
`privatelink.file.core.usgovcloudapi.net`, and `privatelink.vaultcore.azure.net` /
`privatelink.vaultcore.usgovcloudapi.net`. Global feed, Backup, Queue, Table, and Web Apps have
additional service-specific zones. See [private DNS namespaces](../../contribute/shared-module-contracts.md#private-dns-namespaces)
and [private DNS parameter names](../../reference/parameters.md#private-dns-parameter-names). Verify the complete
[cloud-specific zone values](https://learn.microsoft.com/azure/private-link/private-endpoint-dns).

For domain-joined hosts, configure VNet DNS to resolve domain controllers and SRV records. Permit
the [required AVD endpoints](https://learn.microsoft.com/azure/virtual-desktop/required-fqdn-endpoint?tabs=azure)
and outbound HTTPS to the `AzureResourceManager` service tag from the deployment VM and session-host
subnet when required by Run Command orchestration. The Azure Files helper stays in a workgroup by
default but can be domain-joined explicitly; the Azure NetApp Files helper joins automatically.
See [deployment VM domain join](#deployment-vm-domain-join).

## Restricted-cloud dependencies

For Secret and Top Secret, use approved cloud-specific endpoints, DNS zones, management tools, and
pre-staged artifacts; do not assume public-cloud URLs work. See the
[air-gapped guide](../../plan/air-gapped-clouds.md), including its target-cloud DNS references and agent staging.

The AVD Agent first uses `agentDownloadUrl` or the cloud default; if download or installation fails,
it falls back to host-pool endpoint discovery. MSI exit code `3010` counts as success. The Boot Loader
uses `agentBootLoaderDownloadUrl` or its cloud default and does not use that agent fallback. A custom
agent URL is therefore preferred, not an exclusive source or guaranteed version pin.

## Domain and feature prerequisites

For AD DS joins, prepare a service account and delegate the required computer-object permissions on
the target OU. The original host-pool procedure grants create/delete computer objects on the OU and
read/write properties, read/modify permissions, change/reset password, and validated DNS hostname
and service-principal-name writes on descendant computer objects. Follow your directory team's
approved account and credential lifecycle. For Entra Domain Services, use a managed-domain account
with the permissions required by your join and OU configuration; membership in `AAD DC Administrators`
is not universally required. See [Microsoft's domain-join guidance](https://learn.microsoft.com/entra/identity/domain-services/join-windows-vm).

<details>
<summary>AD DS OU delegation steps</summary>

1. In **Active Directory Users and Computers**, create or select a dedicated domain-join account.
  Apply your organization's credential lifecycle; a nonexpiring password is not required by these steps.
2. Select **View → Advanced Features**, then create the target computer OU if needed.
3. Open the OU's **Properties → Security → Advanced**, then select **Add**.
4. Choose the domain-join account as principal. Set **Applies to** to **This object and all
  descendant objects**, then grant **Create Computer Objects** and **Delete Computer Objects**.
5. Add a second entry for the same account, applying it to **Descendant Computer objects**. Grant
  **Read all properties**, **Write all properties**, **Read permissions**, **Modify permissions**,
  **Change password**, **Reset password**, **Validated write to DNS host name**, and **Validated
  write to service principal name**.
6. Confirm the entries and close the dialogs. These are the original broad example permissions;
  have the directory owner review and constrain them for your provisioning and reuse workflow.

</details>

Register `Microsoft.DesktopVirtualization` in the subscription and enable `EncryptionAtHost` when
required by the chosen VM settings; see [encryption-at-host troubleshooting](../../troubleshoot/deployment.md#encryption-at-host-not-enabled).
For AVD Private Link, follow Microsoft's [provider registration and setup](https://learn.microsoft.com/azure/virtual-desktop/private-link-setup).
For Azure NetApp Files, register `Microsoft.NetApp` and, when needed for shared AD, the
`ANFSharedAD` feature; see [NetApp provider registration](https://learn.microsoft.com/azure/azure-netapp-files/azure-netapp-files-register)
and [shared AD](https://learn.microsoft.com/azure/azure-netapp-files/create-active-directory-connections#shared_ad).
Use the [Networking guide](../networking/plan.md) for VNets, routing, peering, and DNS.

For confidential VM customer-managed keys, provision the Confidential VM Orchestrator enterprise
application and pass its tenant-specific object ID as `confidentialVMOrchestratorObjectId`:

```powershell
Connect-MgGraph -Environment '<authorized-graph-environment-name>' `
  -TenantId '<tenant-id>' -Scopes 'Application.ReadWrite.All'
Get-MgContext | Select-Object Account, TenantId, Environment, Scopes
$orchestratorAppId = 'bf7b6499-ff71-4aa2-97a4-f372087be7f0'
$orchestrator = Get-MgServicePrincipal -Filter "appId eq '$orchestratorAppId'"
if (-not $orchestrator) {
  $orchestrator = New-MgServicePrincipal -AppId $orchestratorAppId `
    -DisplayName 'Confidential VM Orchestrator'
}
$orchestrator | Select-Object Id, DisplayName
```

Install the Microsoft Graph module first. In Secret or Top Secret, use the authorized Graph
environment and endpoints for that cloud; do not infer them from public-cloud values.

## Deployment VM domain join

When a temporary helper is required, **Operations and Monitoring > Deployment Virtual Machine**
offers **Domain join deployment VM** immediately after the size selector. It is unchecked by
default and appears only for AD DS and Microsoft Entra Domain Services when domain join is optional.
When deploying Azure NetApp Files storage, the form hides the checkbox and submits `true` because
the helper must domain join. The equivalent parameter,
`domainJoinDeploymentVirtualMachine`, defaults to `false`; it does not create an otherwise
unnecessary helper. An explicit opt-in requires a helper, domain name, and the existing manual
domain credentials or credentials Key Vault. No new credential fields or secret names are used.
The helper uses the same local administrator username and password as the
session hosts, from the selected manual inputs or credentials Key Vault.

The helper reuses `vmOUPath`. Azure NetApp Files retains its existing automatic helper domain join
for parameter-file deployments as well. Ensure domain-controller connectivity and DNS resolution,
and verify the OU's policies are compatible with the temporary Windows Server helper and its
Run Commands. Azure cleanup does not delete the AD computer account; include it in the approved
directory cleanup process.

## Marketplace image discovery

Use the target subscription and region to check available image offers and SKUs before deployment:

```powershell
$location = '<region>'
$publisher = 'MicrosoftWindowsDesktop'
$offer = 'office-365'
Get-AzVMImageOffer -Location $location -PublisherName $publisher
Get-AzVMImageSku -Location $location -PublisherName $publisher -Offer $offer
Get-AzVMImage -Location $location -PublisherName $publisher -Offer $offer -Skus 'win11-25h2-avd-m365'
```

Availability differs by cloud and region. Other examples include `win11-25h2-avd` and
`win11-25h2-avd-m365`; verify the correct offer and licensing for the target region.

**Next:** [Deploy](deploy.md).
