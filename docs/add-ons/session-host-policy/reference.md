[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy reference
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Session Host Policy reference

## Deployment

### General and capability parameters

| Parameter | Default | Behavior |
| --- | --- | --- |
| `location` | Required | Region for the policy assignment identity. |
| `targetResourceGroupName` | Required | Dedicated resource group containing the session hosts. |
| `namingConvention` | `{}` | Shared naming convention for generated resource names. |
| `policyIdentityName` | `''` | Overrides the generated policy identity name. |
| `ownerId` | `FederalAVD-StandaloneSessionHostPolicy` | Stable policy ownership label. |
| `vmApplications` | `[]` | Authoritative ordered VM Application list, up to 25 entries. |
| `enableMonitoring` | `false` | Deploys Azure Monitor Agent and associations. |
| `dataCollectionRuleResourceId` | `''` | Existing DCR; required when monitoring is enabled. |
| `dataCollectionEndpointResourceId` | `''` | Optional DCE for monitoring. |
| `enableGuestAttestation` | `false` | Deploys Guest Attestation to eligible VMs. |
| `enableManagedDiskNetworkAccess` | `false` | Disables public network and export access on managed disks. |

### Compute And Placement Parameters

Capabilities default to off. Omitting a capability does not remove an existing
assignment under ARM incremental deployment; intentionally retire assignments before relinquishing
their enforcement.

| Parameter | Default | Behavior |
| --- | --- | --- |
| `encryptionAtHost` | `false` | Enforces host encryption; false leaves it unmanaged rather than disabling encryption. |
| `diskEncryptionSetResourceId` | `''` | Assigns an existing DES to VM OS disks during creation/update; does not create a DES or configure key permissions. |
| `availabilitySetResourceId` | `''` | Assigns new VMs to one existing managed (`Aligned`) Availability Set. No placement remediation is created. |
| `enableAcceleratedNetworking` | `false` | Targets NIC requests in the target resource group unless the request identifies a private endpoint. |
| `diskSizeGB` | `0` | Zero leaves sizing unmanaged; 1-4095 specifies the minimum OS disk size in GiB and enables Windows partition expansion. |
| `enableOsDiskExpansion` | `false` | Expands available Windows system-partition space even when `diskSizeGB` is omitted or zero. |

Use the **Compute and Placement** form step or set these parameters in the reference parameter file.
The example leaves them disabled to avoid changing existing-host configuration unintentionally.
VMs, NICs, and managed OS disks must be in the dedicated target resource group for their respective
policies to apply.

Encryption at Host requires supported VM sizes, subscription feature registration, and compatibility
with the VM's encryption history; Azure Disk Encryption is incompatible. Existing hosts require
deallocation. Accelerated Networking requires supported VM sizes and drivers; follow Azure's
deallocation requirements for individual hosts and Availability Set members.
The accelerated-networking policy excludes a NIC when its request includes a private-endpoint ID;
it does not require a VM association. Azure Policy evaluates request payloads, and an omitted
private-endpoint ID may prevent that exclusion. Other NICs in the target resource group are also
in scope. Validate new host and private-endpoint NIC requests in Azure. This policy does not stop or
start VMs.

Supply a DES compatible with the VM disks' subscription, region and encryption configuration, with
its identity already authorized to use the Key Vault key. This policy reuses the automated-host-pool
VM OS-disk assignment contract; it is not an existing-disk encryption-conversion workflow.
Perform existing-disk encryption conversions separately through Azure's supported disk operations.

Availability Sets must be in the VM resource group and region and cannot be combined with
availability zones. Existing VMs cannot change Availability Set in place. The assignment preserves
the shared policy's deny-on-conflict behavior: it can block updates to hosts with conflicting
placement. Target compatible hosts or a resource group reserved for new hosts; this add-on never
deletes or recreates VMs.

### OS Disk Sizing And Partition Expansion

A positive `diskSizeGB` or `enableOsDiskExpansion: true` assigns one `avd-sh-os-disk-sizing`
initiative with two members. In the form, select partition expansion and optionally enter capacity;
leave capacity blank to expand only the available space without selecting an Azure disk size.

1. `configureVmOsDiskSize` reuses the shared VM compute `Modify` definition to set a minimum
   OS disk capacity on VM creation/update requests. Larger disks are preserved. Encryption at Host
   is managed by its separate assignment, not this initiative member. Zero leaves capacity unmanaged.
2. `expandWindowsOsPartition` uses `DeployIfNotExists` to deploy
   [Expand-OSDisk.ps1](../../../deployments/shared/modules/orchestration/sessionHostPolicy/scripts/Expand-OSDisk.ps1)
   through a managed Run Command. A positive target waits until the VM reports at least that disk
   capacity; zero has no minimum-capacity requirement.

The initiative does not separately resize `Microsoft.Compute/disks` resources. Both consumers use
the same sizing and dedicated expansion members. Automated Host Pools always enable expansion,
including when `diskSizeGB` is zero; expansion runs separately from their initialization command.
Initialization and expansion have separate completion states; validate both before admitting users.

<details>
<summary><b>Expansion implementation and verification details</b></summary>

The script selects the actual system drive, disk, and partition, uses the automated-host-pool
DiskPart extension approach, and verifies that the partition grew and significant unallocated
space was consumed. It fails on undersized disks, DiskPart errors, or blocked layouts instead of
reporting success. It never moves/deletes a recovery partition or modifies FSLogix, time zones,
or other guest configuration. DiskPart is retained because `Get-PartitionSupportedSize` has failed
during first-boot deployments. When supplied, the minimum-size argument verifies that disk growth
is visible before recording success; DiskPart itself consumes available contiguous space. The VM
agent and managed Run Command must be available.

</details>

For **new hosts**, assign the initiative first, then add hosts through the portal or the existing
deployment process. Verify the resulting Azure disk size, successful expansion command, and Windows
system-volume capacity before admitting users. Policy assignment activation is asynchronous.

For **existing hosts**, use an approved maintenance window rather than treating policy deployment
as a live resize operation:

1. Back up the disk and drain user sessions.
2. Deallocate the VM and apply supported Azure OS disk growth as needed. Verify the Azure disk
   has reached the requested capacity.
3. Start the VM and allow policy evaluation to continue.
4. Verify the Run Command succeeded and Windows reports the intended system-volume capacity before
   restoring user access.

The add-on does not drain, stop, start, or recreate hosts. An expansion attempt against a stopped
VM may fail. A recovery partition between the system volume and free
space requires separate operator intervention; the script leaves that partition intact.

The entry template grants VM Contributor before deploying compute policies.

The completion marker is `ExpandOSDisk-<diskSizeGB>` with successful provisioning; omitted or zero
targets use `ExpandOSDisk-0`. Changing the
requested size intentionally creates a new marker so later growth can expand again. Repeating the
same size does not force an already-successful command to rerun. Script updates alone do not force
reruns, and policy compliance is not continuous measurement of the guest volume. A later manual disk
resize at the same requested minimum requires explicitly rerunning the expansion command.
Without a target, a successful no-op is also final for that marker. If capacity is increased later,
supply a positive target or explicitly rerun the command; periodic evaluation alone does not rerun
a successful command.

See Microsoft's documentation for [OS disk expansion](https://learn.microsoft.com/azure/virtual-machines/windows/expand-disks),
[blocked recovery partitions](https://learn.microsoft.com/troubleshoot/azure/virtual-machines/windows/cannot-extend-volume-recovery-partition),
[Encryption at Host](https://learn.microsoft.com/azure/virtual-machines/windows/disks-enable-host-based-encryption-powershell),
[customer-managed disk encryption](https://learn.microsoft.com/azure/virtual-machines/windows/disks-enable-customer-managed-keys-powershell),
[Availability Set changes](https://learn.microsoft.com/azure/virtual-machines/windows/change-availability-set),
and [Accelerated Networking](https://learn.microsoft.com/azure/virtual-network/manage-accelerated-networking).

## Outputs

The identity and target resource-group IDs are always returned. Capability outputs are empty
when the corresponding capability is not selected.

| Output | Resource |
| --- | --- |
| `policyIdentityResourceId` | Policy managed identity |
| `targetResourceGroupResourceId` | Target resource group |
| `vmApplicationPolicyDefinitionResourceId` | VM Application policy definition |
| `vmApplicationPolicyAssignmentResourceId` | VM Application policy assignment |
| `monitoringPolicyAssignmentResourceId` | Monitoring policy assignment |
| `guestAttestationPolicyAssignmentResourceId` | Guest Attestation policy assignment |
| `managedDiskNetworkAccessPolicyAssignmentResourceId` | Managed-disk isolation policy assignment |
| `sessionHostComputePolicyAssignmentResourceId` | Encryption at Host policy assignment |
| `diskEncryptionSetPolicyAssignmentResourceId` | Disk Encryption Set policy assignment |
| `availabilitySetPolicyAssignmentResourceId` | Availability Set policy assignment |
| `acceleratedNetworkingPolicyAssignmentResourceId` | Accelerated Networking policy assignment |
| `osDiskSizingPolicyAssignmentResourceId` | OS disk sizing initiative assignment |

**Next:** [Add-ons](../README.md).
