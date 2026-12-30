[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Policy
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Session Host Policy

## Scope And Ownership

Select one dedicated resource group containing only the session host VMs that should receive the
policy. The assignment evaluates every VM in that resource group. Do not target a resource group
that contains unrelated VMs.

Both this add-on and Automated Host Pools consume the same shared policy definitions and assignment
orchestration. Assignments use deterministic `avd-sh-*` names. The first
deployment records its `ownerId` in the `FederalAVD-SessionHostPolicy-Owner` resource-group tag.
Later deployments using the same owner are idempotent and update those assignments. A deployment
using a different owner fails before replacing the assignment, preventing two workflows from
silently competing for the same policy boundary. Remove the existing policy deployment and ownership
tag intentionally before transferring ownership.

The add-on creates a user-assigned policy identity in the target resource group for policy
assignments and enforcement; the selected policy identity region controls its Azure region. Its name
is generated with the shared FederalAVD naming convention by default. Pass `namingConvention` to
use a custom shared convention, or set `policyIdentityName` to override the generated name. The
identity is required for policy assignments and enforcement.

The VM Application assignment owns the complete ordered
`Microsoft.Compute/virtualMachines/applicationProfile.galleryApplications` array. Do not manage
that VM property independently through another policy, the portal, or external automation.

The policy boundary includes every applicable VM, NIC, or managed disk in the target resource group.
Use only a dedicated session-host resource group. Managed-disk isolation changes disk export and
public network behavior and does not deploy a Disk Access resource.

## VM Application Lifecycle

Publish immutable application versions separately with `Publish-VMApplications.ps1`, then provide
the returned Gallery application-version resource IDs in `vmApplications`. Each item includes:

- `packageReferenceId`: an immutable `/versions/Major.Minor.Patch` ID or `/versions/latest`.
- `order`: a unique operational installation order from 1 through 25.
- `treatFailureAsDeploymentFailure`: optional; defaults to `true` so lifecycle failure marks VM provisioning failed. Set `false` for nonblocking apps.

When an assignment uses `/versions/latest`, Azure persists the resolved concrete version on the VM.
The policy treats that concrete version as compliant only when it belongs to the same Gallery
application definition. An assignment that names a specific version continues to require that exact
version.

Publishing a version does not change the policy assignment. New or updated VMs receive the policy
through Azure Policy `Modify`. Existing noncompliant VMs change only after an intentional VM update
or a separate Azure Policy operation. Policy evaluation, extension deployment, associations, and
application installation are asynchronous. Verify guest state and policy compliance before admitting
users. See [when session hosts get apps](../../solutions/image-management/vm-applications.md#when-session-hosts-get-apps).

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

**Next:** [Deploy](deploy.md).
