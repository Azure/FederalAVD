# Session Host Policy Add-On

This subscription-scoped add-on applies reusable FederalAVD Azure Policy capabilities to session
hosts without deploying an automated host pool. Each deployment can independently enable:

- An authoritative ordered Azure Compute Gallery VM Application list.
- Azure Monitor Agent with an AVD Insights Data Collection Rule and optional Data Collection Endpoint.
- Guest Attestation on eligible Trusted Launch and Confidential VMs.
- Managed-disk isolation with public network access disabled and network access set to `DenyAll`.
- Encryption at Host.
- An existing Disk Encryption Set for VM OS disks.
- An existing managed Availability Set for new VMs.
- Accelerated Networking on session-host NICs.
- Grow-only OS disk sizing with dedicated Windows system-partition expansion.

General session-host guest configuration, FSLogix, and private customizations are intentionally
not exposed. Disk expansion uses a separate embedded script, not the initialization Run Command.

Assign these policies before adding hosts through the Azure portal or another existing deployment
process. They supply the same selected provisioning capabilities used by Automated Host Pools:
Modify policies apply to matching resource requests, and DINE policies deploy related resources
after provisioning. Existing resources remain in scope; remediation is an explicit operator action.

## Scope And Ownership

Select one dedicated resource group containing only the session host VMs that should receive the
policy. The assignment evaluates every VM in that resource group. Do not target a resource group
that contains unrelated VMs.

Both this add-on and Automated Host Pools consume the same shared policy definitions and assignment
orchestration. Assignments and remediations use deterministic `avd-sh-*` names. The first
deployment records its `ownerId` in the `FederalAVD-SessionHostPolicy-Owner` resource-group tag.
Later deployments using the same owner are idempotent and update those assignments. A deployment
using a different owner fails before replacing the assignment, preventing two workflows from
silently competing for the same policy boundary. Remove the existing policy deployment and ownership
tag intentionally before transferring ownership.

The add-on creates a user-assigned policy identity in the target resource group for policy
assignments and enforcement; the selected policy identity region controls its Azure region. Its name
is generated with the shared FederalAVD naming convention by default. Pass `namingConvention` to
use a custom shared convention, or set `policyIdentityName` to override the generated name. The
identity is required even when remediation task creation is not selected; that option controls
creating remediation tasks for existing resources, not deployment-time policy assignments. When
upgrading from the earlier resource-group-based generated name, incremental deployment leaves the
old identity in place; remove it only after confirming no assignments still reference it.

The VM Application assignment owns the complete ordered
`Microsoft.Compute/virtualMachines/applicationProfile.galleryApplications` array. Do not manage
that VM property independently through another policy, the portal, or external automation.

The policy boundary includes every applicable VM, NIC, or managed disk in the target resource group.
Use only a dedicated session-host resource group. Managed-disk isolation changes disk export and
public network behavior and does not deploy a Disk Access resource.

## VM Application Lifecycle

Publish immutable application versions separately with `Publish-VMApplications.ps1`, then provide
the returned Gallery application-version resource IDs in `vmApplications`. Each item requires:

- `packageReferenceId`: an immutable `/versions/Major.Minor.Patch` ID or `/versions/latest`.
- `order`: a unique operational installation order from 1 through 25.
- `treatFailureAsDeploymentFailure`: whether lifecycle failure marks VM provisioning failed.

When an assignment uses `/versions/latest`, Azure persists the resolved concrete version on the VM.
The policy treats that concrete version as compliant only when it belongs to the same Gallery
application definition. An assignment that names a specific version continues to require that exact
version.

Publishing a version does not change the policy assignment. New or updated VMs receive the policy
through Azure Policy `Modify`. Existing noncompliant VMs change only after an intentional VM update
or remediation.

Set `createRemediation` to `true` to create or update the deterministic
remediations for every enabled capability with `ReEvaluateCompliance`. Policy evaluation,
extension deployment, associations, and application installation are asynchronous. Verify the
required guest state and policy compliance before admitting users.

## Monitoring And Attestation

Monitoring requires an existing AVD Insights Data Collection Rule. A Data Collection Endpoint is
optional. The add-on enables a VM system-assigned identity, deploys Azure Monitor Agent, creates the
DCR association, and creates the DCE association when supplied. The policy identity receives the
roles declared by those policies at the narrowest required scopes.

In the Portal form, select the session-host region and the subscription containing the DCR and DCE;
the monitoring subscription can differ from the session-host subscription. The lists filter to the
selected session-host region, and DCR names must contain `avdi`.

Guest Attestation applies only to eligible Trusted Launch and Confidential VMs. Enabling the policy
does not change a VM security type or enable Secure Boot or vTPM.

## Deployment

### Compute And Placement Parameters

All new capabilities default to off. Omitting a capability does not remove a previously deployed
assignment under ARM incremental deployment; intentionally retire assignments and outstanding
remediations before relinquishing their enforcement.

| Parameter | Default | Behavior |
| --- | --- | --- |
| `encryptionAtHost` | `false` | Enforces host encryption; false leaves it unmanaged rather than disabling encryption. |
| `diskEncryptionSetResourceId` | `''` | Assigns an existing DES to VM OS disks during creation/update; does not create a DES or configure key permissions. |
| `availabilitySetResourceId` | `''` | Assigns new VMs to one existing managed (`Aligned`) Availability Set. No placement remediation is created. |
| `enableAcceleratedNetworking` | `false` | Enforces accelerated networking on every NIC in the target resource group. |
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
   [Expand-OSDisk.ps1](../../shared/modules/orchestration/sessionHostPolicy/scripts/Expand-OSDisk.ps1)
   through a managed Run Command. A positive target waits until the VM reports at least that disk
   capacity; zero has no minimum-capacity requirement.

The initiative does not separately resize `Microsoft.Compute/disks` resources. Both consumers use
the same sizing and dedicated expansion members. Automated Host Pools always enable expansion,
including when `diskSizeGB` is zero, and no longer expand inside their full initialization command.
Initialization and expansion have separate completion states; validate both before admitting users.

The script selects the actual system drive, disk, and partition, uses the automated-host-pool
DiskPart extension approach, and verifies that the partition grew and significant unallocated
space was consumed. It fails on undersized disks, DiskPart errors, or blocked layouts instead of
reporting success. It never moves/deletes a recovery partition or modifies FSLogix, time zones,
or other guest configuration. DiskPart is retained because `Get-PartitionSupportedSize` has failed
during first-boot deployments. When supplied, the minimum-size argument verifies that disk growth
is visible before recording success; DiskPart itself consumes available contiguous space. The VM
agent and managed Run Command must be available.

For **new hosts**, assign the initiative first, then add hosts through the portal or the existing
deployment process. Verify the resulting Azure disk size, successful expansion command, and Windows
system-volume capacity before admitting users. Policy assignment activation is asynchronous.

For **existing hosts**, use an approved maintenance window rather than treating policy deployment
as a live resize operation:

1. Back up the disk and drain user sessions.
2. Deallocate the VM and apply supported Azure OS disk growth as needed. If using the initiative's
   VM-size remediation member, validate that path for the VM configuration; this add-on provides no
   separate managed-disk growth task. Verify the Azure disk has reached the requested capacity.
3. Start the VM, reevaluate compliance, and remediate the initiative's `expandWindowsOsPartition`
   member if needed.
4. Verify the Run Command succeeded and Windows reports the intended system-volume capacity before
   restoring user access.

The add-on does not drain, stop, start, or recreate hosts. Remediation tasks are asynchronous and
do not provide this maintenance sequencing; setting `createRemediation: true` is not a one-click
live-host resize. An expansion attempt against a stopped VM may fail and must be remediated again
after startup. A recovery partition between the system volume and free space requires separate
operator intervention; the script leaves that partition intact.

The entry template grants VM Contributor before deploying compute policies. When requested,
it creates compute and disk remediation tasks through a separate shared module after the
assignments deploy. Automated pools share the same policies but omit this task-creation module;
their existing VM Contributor grant and Azure Policy remediation remain available.

The completion marker is `ExpandOSDisk-<diskSizeGB>` with successful provisioning; omitted or zero
targets use `ExpandOSDisk-0`. Changing the
requested size intentionally creates a new marker so later growth can expand again. Repeating the
same size does not force an already-successful command to rerun. Script updates alone do not force
reruns, and policy compliance is not continuous measurement of the guest volume. A later manual disk
resize at the same requested minimum requires explicitly rerunning the expansion command.
Without a target, a successful no-op is also final for that marker. If capacity is increased later,
supply a positive target or explicitly rerun the command; periodic evaluation alone does not rerun
a successful command. Updating an assignment can mark existing hosts noncompliant but does not
automatically create a new remediation task for them.

When upgrading an earlier deployment, intentionally retire the superseded individual
`avd-sh-os-disk-size` and `avd-sh-os-disk-expand` assignments and their outstanding remediation
tasks. The new initiative does not remove them under incremental deployment. Redeploy this version
to update `avd-sh-compute` to encryption-only when Encryption at Host remains selected; otherwise
retire that old assignment too, so its previous disk-size configuration does not keep enforcing.
Before updating the shared policy definition, set `diskSizeGB` to zero or retire any legacy
`avd-sh-compute` assignment that combines encryption and disk sizing. Otherwise an encryption
update can also apply the old disk-size target to a larger disk. The new sizing initiative manages
disk sizing separately.
The new output is `osDiskSizingPolicyAssignmentResourceId`, replacing the two individual disk
assignment outputs from the earlier implementation. No cleanup is needed for a first deployment.

See Microsoft's documentation for [OS disk expansion](https://learn.microsoft.com/azure/virtual-machines/windows/expand-disks),
[blocked recovery partitions](https://learn.microsoft.com/troubleshoot/azure/virtual-machines/windows/cannot-extend-volume-recovery-partition),
[Encryption at Host](https://learn.microsoft.com/azure/virtual-machines/windows/disks-enable-host-based-encryption-powershell),
[customer-managed disk encryption](https://learn.microsoft.com/azure/virtual-machines/windows/disks-enable-customer-managed-keys-powershell),
[Availability Set changes](https://learn.microsoft.com/azure/virtual-machines/windows/change-availability-set),
and [Accelerated Networking](https://learn.microsoft.com/azure/virtual-network/manage-accelerated-networking).

### Deploying The Add-On

For a first deployment, publish this add-on as a Template Spec and use its guided portal form. The
form produces a validated parameter file for subsequent repeatable PowerShell or CI/CD deployments.

For direct deployment, copy
`customer-examples/parameters/add-ons/sessionHostPolicy.parameters.json` into the git-ignored
`customer/parameters` tree, replace the example resource IDs, and deploy `main.bicep` at subscription
scope.

The deploying principal must be able to create subscription policy definitions and resource-group
policy assignments, managed identities, role assignments on the target resource group and each
referenced Compute Gallery, DCR, and optional DCE, and optional Policy Insights remediations.

## Cloud Support

The shared policies use Azure Policy, Compute Gallery, Azure Monitor, Guest Attestation, and Compute
resource types. Application versions must already exist and be replicated into the VM region.
Azure Monitor Agent is not supported in air-gapped clouds by this implementation. Before using any
capability in Azure Government Secret or Top Secret, verify its resource providers, extensions,
API versions, and regional availability. Package transfer and publication remain separate
air-gapped lifecycle steps.

## Standalone Boundary

This add-on intentionally does not expose general session-host guest configuration, time-zone
settings, FSLogix Run Command configuration, ownership-tag inheritance, or private customizations.
Those remain specific to Automated Host Pools or other established deployment paths.
