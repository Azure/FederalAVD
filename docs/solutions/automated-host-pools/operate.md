[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Automated Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Automated host pools: Operate

## Image Updates

After an image build publishes a new version, run
[Update-AutomatedHostPoolImage.ps1](../../../deployments/automatedHostPools/Update-AutomatedHostPoolImage.ps1). Do not redeploy the
template. The script uses the host pool's native
[session host update](https://learn.microsoft.com/azure/virtual-desktop/session-host-update)
and runs these steps:

1. Confirms the host pool is automated and that no session host update is scheduled, running,
   paused, or in an error state.
2. Picks the target image:
   - Compute Gallery: the latest version of the current image definition. The version must be
     succeeded, published, not excluded from latest, targeted to the session host region, and fully
     replicated there.
   - Marketplace: the highest version available in the region.
   - You can override the target with `-ImageDefinitionResourceId` or `-ImageVersionResourceId`.
3. Exits without changes if that image is already configured, unless you pass `-Force`.
4. Updates the image in the Session Host Configuration with a PATCH that sends only `imageInfo`.
   Availability zones and Key Vault credential references are not sent, so the portal's zone and
   secret re-entry limitations do not apply.
5. Disables autoscale for this host pool on any assigned scaling plan, as Microsoft requires
   during an update. Other host pools on the same plan are not affected.
6. Starts the update immediately, or schedules it for `-ScheduledDateTime`. That time is wall-clock
   time in `-TimeZone`, which defaults to the host pool management time zone. A schedule must be in
   the future and no more than 14 days out.

`-MaxVmsRemoved`, `-LogOffDelayMinutes`, `-LogOffMessage`, and `-DeleteOriginalVm` override the
deployed batch settings for this update only. If you omit them, the update uses the host pool
management values. `-LogOffDelayMinutes` accepts values from 0 through 60, matching the Azure
portal limit.

The script doesn't wait for completion unless you pass `-WaitForCompletion`. With that switch, it
polls until the update finishes and re-enables autoscale only after the update succeeds. If you
don't wait, or the update fails or is cancelled, autoscale stays disabled. Run the script with
`-EnableScalingPlans` once the update is finished.

```powershell
# Preview without changing anything
.\deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1 -HostPoolName '<host-pool-name>' `
  -HostPoolResourceGroupName '<host-pool-resource-group>' -WhatIf

# Schedule tonight, two hosts per batch
.\deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1 -HostPoolName '<host-pool-name>' `
  -HostPoolResourceGroupName '<host-pool-resource-group>' `
    -ScheduledDateTime '<yyyy-MM-dd HH:mm>' -TimeZone 'Eastern Standard Time' -MaxVmsRemoved 2

# Re-enable autoscale after a scheduled update completes
.\deployments\automatedHostPools\Update-AutomatedHostPoolImage.ps1 -HostPoolName '<host-pool-name>' `
  -HostPoolResourceGroupName '<host-pool-resource-group>' -EnableScalingPlans
```

The scheduled time must be in the future.

Requirements:

- The Az.Accounts module, signed in to the host pool subscription. The script uses
  `Invoke-AzRestMethod`, so it works in every Azure cloud.
- `Desktop Virtualization Host Pool Contributor` (or `Contributor`) on the host pool, and
  `Desktop Virtualization Contributor` on any assigned scaling plan.
- Read access to the Compute Gallery image definition, or to the Marketplace image in the region.
- The image must be in the same subscription as the host pool, a service requirement for session
  host updates.
- Only one update can be scheduled or running per host pool, and Microsoft doesn't allow editing
  a scheduled update. To change one, cancel it in the portal and run the script again.

## Dynamic Autoscaling

Provide `avdServicePrincipalObjectId` for the Azure/Windows Virtual Desktop application (application
ID `9cdead84-a844-4324-93f2-b2e6bb768d07`) when `startVMOnConnect` or
`deployDynamicScalingPlan` is enabled. Start VM on Connect assigns Desktop Virtualization Power On
Contributor. Dynamic scaling assigns Desktop Virtualization Power On Off Contributor and Desktop
Virtualization Virtual Machine Contributor.

When Disk Encryption Set enforcement is enabled, the host pool permissions deployment assigns
Reader on the created Disk Encryption Set to the automated host pool's system-assigned identity.
When dynamic scaling is also enabled, the current deployment additionally grants the same
resource-scoped role to the Azure Virtual Desktop enterprise application. These assignments
complete before Session Host Configuration and the later request that creates the initial VMs.

Subscription-scoped Azure Virtual Desktop roles remain conditional. If dynamic scaling is added
later, redeploy this template with `deployDynamicScalingPlan` enabled so its VM, power-management,
credential-secret, and optional Disk Encryption Set permissions are granted before the scaling plan
is created. Pregranting those subscription roles for an unused future feature would violate least
privilege.

Set `deployDynamicScalingPlan` to `true` to create a scaling plan. The deployment
creates preview pooled schedules with `scalingMethod: CreateDeletePowerManage`. Each
`dynamicScalingSchedules` entry is one complete schedule and owns its selected weekdays, phase
times, load-balancing algorithms, capacity thresholds, create/delete minimum and maximum host-pool
sizes, and ramp-down behavior. Schedule names are case-insensitively unique, and a weekday can
belong to only one schedule.

The `CreateDeletePowerManage` API method can perform both capacity and power operations. Setting
the minimum active-host percentage to 100% in every phase is what prevents the plan from trying to
deallocate ephemeral OS disk hosts and limits its capacity changes to creating and deleting hosts.

Ramp-down force logoff, wait time, notification message, and stop condition are schedule-specific
and apply during that schedule's ramp-down phase. The wait and notification fields are required in
the portal only when force logoff is enabled. Editable Grid placeholders do not populate row
properties, so the template normalizes intentionally omitted dropdown values to the displayed
behavior: `BreadthFirst` during ramp-up and peak, `DepthFirst` during ramp-down and off-peak, no
forced logoff, and `ZeroSessions` for the ramp-down stop condition. If force logoff is enabled and
its dependent fields are omitted in a direct deployment, the template uses a 30-minute wait and
"Save your work and sign out. This session host is being removed by autoscale." When force logoff
is disabled, the template submits a zero-minute wait and an empty notification message. The
template does not create a schedule; schedule names, weekdays, times, percentages, and host-count
limits remain required.

The deployment creates the scaling plan and schedules in a disabled state during control-plane setup,
then enables the host-pool assignment after the policy propagation wait. No separate initial
Session Host Management provisioning request is submitted when dynamic scaling is enabled. The
active schedule owns both initial and ongoing create, delete, start, and stop decisions.
`sessionHostCount` applies only when dynamic scaling is disabled. Do not run another scaling script
against the same host pool.

Session Host Management and the scaling plan update different parts of the automated host pool:

1. Session Host Management stores the VM configuration and performs initial provisioning, image
  updates, and configuration updates. The deployment first creates it without a `provisioning`
  block, which establishes the zero-host preparation state.
2. The scaling plan and its schedules are created with the host-pool reference disabled, so they
  cannot change capacity during policy setup or initial provisioning.
3. After the policy wait, the deployment enables the scaling-plan host-pool reference. The active
  schedule then establishes initial capacity and owns ongoing capacity within its configured minimum
  and maximum sizes.
4. When dynamic scaling is disabled, the deployment instead updates Session Host Management with
  `sessionHostCount` after the policy wait.

The deployment grants the Azure Virtual Desktop enterprise application Key Vault Secrets User on
the credentials vault before the scaling plan is activated. This allows schedule-driven create and
replacement operations to resolve the configured administrator and domain credential secret URIs.

## Policy Readiness

The deployment always creates a temporary deployment-helper VM. Before creating the Session Host
Configuration, a Run Command waits 90 seconds after the host-pool managed-identity role assignments
complete. This targeted delay reduces first-deployment validation failures caused by Azure RBAC
propagation. The helper also performs SessionDesktop friendly-name updates and optional FSLogix
storage operations. It uses the session-host subnet, which must allow outbound TCP 443 to the
`AzureResourceManager` service tag.

On **Operations and Monitoring**, the **Domain join deployment VM** checkbox appears beside the
deployment VM size for Active Directory Domain Services and Microsoft Entra Domain Services.
It is unchecked by default. Selecting it reuses the session-host domain name, organizational unit,
and domain-join credentials, including any existing Key Vault secret overrides. For parameter-file
deployments, set `domainJoinDeploymentVirtualMachine: true`; other identity solutions reject this
opt-in. When deploying Azure NetApp Files storage, the form hides the checkbox and submits `true`
because the helper must domain join. Parameter-file deployments also retain this automatic join.

The helper subnet needs domain-controller connectivity and DNS resolution when domain join is
enabled. Review the selected OU's policies for compatibility with the temporary Windows Server
helper and its Run Commands. Deleting the helper VM does not remove its AD computer account;
include that account in the customer's approved directory cleanup process.

When dynamic scaling is disabled, select the desired initial `sessionHostCount`. ARM first creates
Session Host Management without a provisioning request, which is the API's zero-host state. It then
deploys storage, policy assignments, and role assignments. Universal session-host configuration and
ownership assignments are always deployed. Optional policy definitions, assignments, and RBAC are
deployed only for the selected compute, encryption, networking, availability, monitoring, disk,
application, attestation, or customization capabilities.

A Run Command on the deployment helper VM waits five minutes for Azure Policy and role assignments
to propagate before ARM updates Session Host Management with the requested host count. When dynamic
scaling is enabled, the deployment activates the scaling plan after the same policy wait and the
active schedule determines initial capacity. Session Host Management uses `canaryPolicy: Auto` for
subsequent image and configuration updates.

Azure Policy assignment propagation is eventually consistent and ARM does not expose a separate
policy-readiness resource. The five-minute delay reduces the chance that initial hosts are created
before the assignments are effective, but it is not a policy-compliance probe. After deployment,
verify that the provisioned hosts received the required policy settings before placing the host pool
into production.

The optional VM Applications policy uses one assignment to own the complete ordered
`applicationProfile.galleryApplications` array. Updating the selected list can add, remove, reorder,
or replace application versions. It also replaces VM Applications added manually or by another
tool, so do not use another owner for this property in the dedicated session-host resource group.
The deployment does not publish applications. New hosts receive the array during creation; update
existing VMs separately to apply a changed list. Application installation remains asynchronous, so verify extension
state and application readiness before admitting users.

## Logon Availability And Asynchronous Configuration

> **Warning:** A successful automated-host-pool deployment, a successfully provisioned VM, or an
> AVD session host with status `Available` does not prove that post-provisioning Azure Policy has
> finished. `DeployIfNotExists` evaluation, identity attachment, Run Command creation, artifact
> download, and guest execution occur asynchronously for each host. A user can therefore be routed
> to a new host before its policy-deployed configuration and private customizations complete.

Private customizations run serially in the order supplied, but that ordering applies only after
Azure Policy starts the nested deployment on a host. It does not block AVD registration or user
logon, and hosts created together can reach the same customization at different times. ARM
deployment success confirms that the host-pool configuration and policy infrastructure were
submitted successfully; it is not a fleet-readiness signal.

Use private customizations for provisioning-time configuration, bootstrap actions, and documented
exceptions that cannot use a VM Application lifecycle. Do not use them as the default software
deployment mechanism. Independently installable software should provide meaningful install and
remove behavior and be published as a VM Application. Any remaining customization must tolerate a
short convergence window and have a clearly defined failure or retry procedure.

[Azure VM Applications](https://learn.microsoft.com/azure/virtual-machines/vm-applications) are
the preferred automated-host-pool mechanism for software that should remain outside the base image
and can be installed and removed independently. Publish a versioned package
to Azure Compute Gallery, then assign it to an existing VM through the VM's **Extensions +
applications** page, Azure CLI, PowerShell, REST, or ARM. VM Applications support install, update,
and remove commands, application ordering, regional package replication, and per-VM deployment
status. They provide explicit versioning and removal behavior without requiring a new image version.

Treat a direct VM Application assignment as instance-specific on an automated host pool. It does
not update Session Host Configuration, automatically target later autoscale hosts, or survive VM
replacement as an intended fleet declaration. Use Azure Policy or owned automation when every
current and future host must receive the VM Application, and validate that workflow against the
service-managed VM lifecycle. VM Application installation is also asynchronous. The optional
`treatFailureAsDeploymentFailure` field defaults to `true` and reports application lifecycle
failure through VM provisioning; set it to `false` for nonblocking apps. This setting does
not by itself prove that AVD will withhold the host from user routing. Apply the same readiness and
access controls used for private customizations when the application is required before logon.

## Publish and Assign FederalAVD Artifacts as VM Applications

FederalAVD can publish selected artifact ZIPs as Azure Compute Gallery VM Applications. Publication
remains separate from host-pool deployment so uploading an artifact cannot silently make it an
assigned application:

1. Run `Update-ImageArtifacts.ps1` to package and upload the artifact ZIP.
2. Declare the package, immutable version, lifecycle commands, and replication regions in
   `customer/parameters/imageManagement/vmApplications.json`.
3. Run `Publish-VMApplications.ps1`. It creates only the declared Gallery application definitions
   and versions, uses the Image Management identity for private blob access, waits for regional
   replication, and returns each application-version `packageReferenceId`.
4. Add those IDs to the automated host pool's ordered `sessionHostVmApplications` parameter and
  redeploy this solution. To track the newest eligible version, replace the final semantic version
  with `latest`, for example `<applicationResourceId>/versions/latest`. The portal form offers both
  specific versions and `latest` for each application.
5. Update existing VMs separately after changing the assignment. A newer `latest` version alone
  does not make an older resolved version noncompliant, so remediation alone does not force an
  upgrade. Future hosts receive the policy-owned declaration during creation.

```powershell
$publishedApplications = .\deployments\Publish-VMApplications.ps1 `
    -ManifestPath '.\customer\parameters\imageManagement\vmApplications.json' `
    -GalleryResourceId '<computeGalleryResourceId>' `
    -StorageAccountResourceId '<artifactsStorageAccountResourceId>'
```

The host-pool deployment does not run the publisher and the publisher does not update
`sessionHostVmApplications`. Keep these as distinct pipeline approval stages: package, publish,
then assign. See the [end-to-end automation guide](../../operate/automation-pipelines.md#optional-step-3a-publish-vm-applications)
and [host-pool management strategy](../../plan/host-pool-types.md#choose-application-delivery-separately)
for the complete operating model. See [when session hosts get apps](../image-management/vm-applications.md#when-session-hosts-get-apps).

Configuration-only artifacts and packages without meaningful uninstall behavior should remain
image-build or private-customization artifacts unless their VM Application lifecycle is explicitly
defined.

Do not make a critical logon prerequisite depend only on asynchronous customization unless another
control prevents user access until configuration is verified. Examples include profile-container
access, security controls required before user access, authentication dependencies, and software
without which the assigned workload cannot function.

FSLogix illustrates this boundary. This deployment provisions FSLogix storage before host creation,
but the session-host registry configuration is applied later by a policy-deployed Run Command. A
user who reaches a host before that command succeeds can encounter a blocked or inconsistent logon.
After the policy applies, this solution enables FSLogix `PreventLoginWithFailure` and
`PreventLoginWithTempProfile`, so a profile attachment failure blocks logon instead of falling back
to a temporary or local profile. Those settings protect profile integrity, but they do not prevent
an early connection attempt before asynchronous FSLogix configuration has converged.

For production environments, consider managing FSLogix and similarly critical settings through
Intune or another continuously enforced configuration-management platform. Bake stable
prerequisites into the image when practical. Intune is also asynchronous, so align device
enrollment, compliance, application assignment, and access controls with the organization's host
readiness process rather than assuming enrollment alone blocks logon.

Before enabling broad user access or treating newly created capacity as ready:

1. Confirm every expected session host is registered and healthy in AVD.
2. Confirm the relevant policy assignments report each host compliant.
3. Confirm `ConfigureSessionHost` and every required private-customization Run Command completed
  successfully on each host.
4. Review `C:\Windows\Logs\<customization-name>.log` for artifact or guest-configuration failures.
5. Define monitoring and an operational response for hosts that remain noncompliant, fail a Run
  Command, or become available before configuration converges.

The FSLogix storage template remains independently deployable. Automated session-host policy is an
internal part of this deployment and is not published or supported as a separate deployment.

**Next:** [Monitor](monitor.md).
