**For maintainers:** This guide covers the shared Session Host Policy implementation.
[Session Host Policy overview](../../../../../../docs/add-ons/session-host-policy/README.md) · [Reference](../../../../../../docs/add-ons/session-host-policy/reference.md)

# Session Host Policy Authoring

This guide defines the source-of-truth and validation workflow for FederalAVD session-host Azure
Policy. All policy definitions, initiatives, assignment helpers, and nested
policy deployment templates live in the parent `sessionHostPolicy` directory, even when a capability currently has only one
consumer.

Deployment entry points remain responsible for adapting their public inputs and sequencing shared
policy capabilities. The Automated Host Pool adapter is
`deployments/automatedHostPools/policy/main.bicep`; the standalone selective adapter is
`deployments/add-ons/sessionHostPolicy/main.bicep`.

## Deployment Model

Policy definitions and initiatives are authored as Bicep resources under `sessionHostPolicy/modules/` and deployed
directly by a consuming orchestration. They are not compiled to standalone ARM files and then
loaded by another Bicep deployment.

Some `DeployIfNotExists` definitions embed an ARM deployment template in
`policyRule.then.details.deployment`. Those nested templates follow this path:

```text
Nested policy deployment Bicep
  -> adjacent generated ARM JSON
  -> loadJsonContent() in a policy-definition module
  -> embedded in the policy definition
  -> executed by Azure Policy when remediation is required
```

The complete automated-host-pool chain is:

```text
automatedHostPool.bicep
  -> automatedHostPools/policy/main.bicep
    -> shared sessionHostPolicy definitions and initiatives
    -> shared policyAssignment.bicep
    -> shared capability orchestration where applicable
    -> policy identity and required role assignments
```

## Directory Layout

```text
sessionHostPolicy/
  docs/
    AUTHORING.md
  vmApplications.bicep
  monitoring.bicep
  guestAttestation.bicep
  managedDiskNetworkAccess.bicep
  creationSettings.bicep
  scripts/
    Expand-OSDisk.ps1
  modules/
    *.policyDefinition.bicep
    *.policySetDefinition.bicep
    policyAssignment.bicep
    templates/
      AssignUAI/
      Associations/
      Extensions/
      RunCommand/
```

Top-level capability modules provide reusable composition. Files under `modules/` provide the
canonical definitions, initiatives, assignments, RBAC helpers, and nested
policy templates. A capability does not need multiple current consumers to belong here; policy
ownership is organized by the session-host governance domain rather than consumer count.

## Source Of Truth

`creationSettings.bicep` is shared by Automated Host Pools and the standalone add-on. It preserves
the deterministic `avd-sh-compute`, `avd-sh-disk-encryption`, `avd-sh-availability-set`, and
`avd-sh-accelerated-network` assignments. Both consumers use dedicated partition expansion;
Automated Host Pools retain initialization for their other guest configuration only. Both consumers
assign the `avd-sh-os-disk-sizing` initiative when sizing or expansion is selected. Its
`configureVmOsDiskSize` member reuses the compute definition with Encryption at Host disabled;
`expandWindowsOsPartition` uses DINE. Automated pools always enable expansion, including for a
zero target, preserving the previous initialization behavior without duplicating execution. The separate
`avd-sh-compute` assignment handles only Encryption at Host with disk sizing disabled. VM-request
sizing preserves larger disks. There is no separate managed-disk growth policy. Modify operation
conditions must not use `field()`. The disk operation uses the integer parameter directly, matching
the deployed automated-host-pool policy. Grow-only behavior relies on the sizing
assignment setting Encryption at Host to false and the encryption assignment setting disk size to
zero; never combine both settings in one assignment. Before updating this definition, review any
legacy combined `avd-sh-compute` assignment and set its disk size to zero or retire it, then use
the sizing initiative for the disk target. Assignments
share the dedicated resource-group scope and policy identity; initiatives do not sequence
guest execution or manage VM power state.

Both callers grant VM Contributor before invoking `creationSettings.bicep`; the shared
module still grants Network Contributor when accelerated networking is selected.
The accelerated-networking Modify policy matches NIC requests unless a private-endpoint ID is
present. It does not require a VM association, which may be absent during host NIC creation. Since
Modify evaluates request payloads, an omitted private-endpoint ID can defeat the exclusion, and
other NICs in the resource group remain in scope. Validate host and private-endpoint requests in
Azure.
Policy assignments apply to new matching requests and can be followed by separate Azure Policy
operations or VM updates for existing hosts.

The standalone expansion command is intentionally named `ExpandOSDisk-<diskSizeGB>`. A changed
size is a new requested growth operation; script/version changes alone do not force reruns.
The target is optional at every expansion boundary and defaults to zero. `ExpandOSDisk-0` expands
only existing space; a positive target adds a capacity-readiness check and a size-specific marker.
Zero does not change Azure disk capacity. Existing hosts require explicit remediation as needed;
an assignment update or periodic evaluation alone does not execute DINE on existing resources.
Compliance checks successful provisioning of that size-specific command, not the live guest volume.
Never apply Availability Set placement to existing VMs: they require recreation.
See the [standalone provisioning and maintenance contract](../../../../../../docs/add-ons/session-host-policy/reference.md#os-disk-sizing-and-partition-expansion).

- Policy definitions and initiatives under `modules/` directly declare
  `Microsoft.Authorization/policyDefinitions` or
  `Microsoft.Authorization/policySetDefinitions` and are the only source for those resources.
- A nested deployment template with both Bicep and JSON uses Bicep as its source. Regenerate the
  adjacent JSON after every Bicep change.
- `modules/policyAssignment.bicep` is the assignment wrapper for every custom or built-in policy
  assignment in this domain. It records deterministic ownership metadata.
- Top-level capability modules own reusable assignment, RBAC, ownership, and policy lifecycle behavior.
- Consumer adapters own input translation and consumer-specific sequencing. They must not contain
  duplicate policy definitions or nested policy templates.

## Choosing A Policy Effect

Use `Modify` when policy must alter fields on the evaluated VM, NIC, identity, or disk request.
Use `DeployIfNotExists` when compliance requires a related resource such as an extension, Run
Command, or data-collection association. Use an initiative only when member policies share a
lifecycle, assignment scope, policy identity, and sequencing.

## Adding Or Changing A Policy

1. Add or update `<capability>.policyDefinition.bicep` under `modules/`.
2. Declare `targetScope = 'subscription'` and use the current policy-definition API version.
3. Use the `Azure Virtual Desktop` category and the established session-host governance metadata.
4. Include `Disabled` when a definition can remain in an initiative while its behavior is off.
5. Output `policyDefinitionResourceId`.
6. For `DeployIfNotExists`, maintain the nested deployment under `modules/templates/`, regenerate
   its adjacent JSON, and keep definition, nested-template, initiative, and assignment parameters
   aligned.
7. For `Modify`, verify every operation uses an available modifiable alias and an appropriate
   conflict effect.
8. Wire the definition output into its intended initiative or assignment; do not reconstruct a
   definition resource ID when a module exposes it.
9. Grant every role listed in `roleDefinitionIds` to the policy identity at the narrowest
   workable scope.
10. Preserve deterministic definition, initiative, assignment, and remediation names unless a
    reviewed replacement is intended.

## Assignments And Ownership

Assignments are scoped to a dedicated session-host resource group. This scope is a security and
correctness boundary because several definitions intentionally use broad resource-type predicates.
Do not assign them to a resource group containing unrelated VMs, NICs, or managed disks.

Use `modules/policyAssignment.bicep` for assignments. Pass a stable `ownerId` so assignment metadata
identifies the owning deployment. Optional definitions, assignments, and RBAC must use
the same feature condition so disabled capabilities do not add subscription policy definitions or
resource-group assignments. Use a top-level capability module when definition, assignment, RBAC,
and remediation form a reusable lifecycle.

The standalone add-on also protects its resource-group boundary with the
`FederalAVD-SessionHostPolicy-Owner` tag. Use explicit dependencies when enforcement relies on RBAC
propagation or another assignment being present first.

## Nested Templates And Build Order

Build changed nested templates before any definition that loads their JSON. Current generated pairs
are:

| Bicep source | Generated ARM JSON |
| --- | --- |
| `modules/templates/RunCommand/ConfigureSessionHost.bicep` | Adjacent `ConfigureSessionHost.json` |
| `modules/templates/RunCommand/PrivateCustomization.bicep` | Adjacent `PrivateCustomization.json` |
| `modules/templates/RunCommand/ExpandOSDisk.bicep` | Adjacent `ExpandOSDisk.json` |
| `modules/templates/Extensions/AzureMonitorWindowsAgent.bicep` | Adjacent `AzureMonitorWindowsAgent.json` |
| `modules/templates/Extensions/GuestAttestation.bicep` | Adjacent `GuestAttestation.json` |
| `modules/templates/Associations/DataCollectionAssociation.bicep` | Adjacent `DataCollectionAssociation.json` |

After building nested templates, compile each affected adapter. Regenerate a tracked entry-point ARM
JSON whenever its Bicep source or a transitive module changes. See [Bicep version](../../../../../../CONTRIBUTING.md#bicep-version).

For Automated Host Pools:

```powershell
az bicep build `
  --file deployments/shared/modules/orchestration/sessionHostPolicy/modules/templates/RunCommand/PrivateCustomization.bicep `
  --outfile deployments/shared/modules/orchestration/sessionHostPolicy/modules/templates/RunCommand/PrivateCustomization.json

az bicep build `
  --file deployments/automatedHostPools/policy/main.bicep `
  --stdout | Out-Null

az bicep build `
  --file deployments/automatedHostPools/automatedHostPool.bicep `
  --outfile deployments/automatedHostPools/automatedHostPool.json
```

For the standalone add-on, regenerate `deployments/add-ons/sessionHostPolicy/main.json` from its
Bicep entry point.

## Managed Identity Responsibilities

FSLogix initialization uses `fslogixContainerType` as the source for fixed share names and Cloud
Cache. The canonical policy contract omits the obsolete `fslogixFileShareNames`
parameter and uses `fslogixLocalProfileStorageAccountResourceIds` and
`fslogixRemoteProfileStorageAccountResourceIds` at both boundaries.

This breaking contract uses definition
`avdSessionHostConfiguration-ProfileAccounts-DeployIfNotExists` (metadata version `2.0.0`) and
resource-group assignment `avd-sh-config-profile`. Do not reuse the old definition or assignment
identity: Azure Policy does not support removing definition parameters in place. Existing
deployments must retire the old `avd-sh-config` assignment through the approved operator process,
then redeploy the automated host pool. Delete the old subscription definition only after all its
assignments have migrated. See [consumer contract](../../../../../../docs/plan/fslogix-storage-design.md#consumer-contract-and-consistency).
The named `ConfigureSessionHost` Run Command and successful-provisioning compliance condition
remain unchanged; this contract migration does not force already-compliant hosts to rerun.

Keep these identities distinct:

- The policy assignment identity deploys remediation resources.
- The artifact user-assigned identity retrieves private customization artifacts.
- The VM system-assigned identity authenticates Azure Monitor Agent.

Private customization receives Managed Identity Operator only on the artifact identity. Its nested
VM update unions the artifact identity with existing VM identities so the system-assigned identity
and any other user-assigned identities remain intact.

## Validation Checklist

Before submitting a policy change:

1. Build every changed nested-template Bicep file to its adjacent JSON.
2. Build every affected shared capability and consumer adapter.
3. Regenerate tracked entry-point ARM JSON files.
4. Run the Bicep/ARM synchronization checks.
5. Confirm each definition output is consumed by the intended initiative or assignment.
6. Confirm every `roleDefinitionIds` entry has a matching role assignment.
7. Confirm conditional definitions, assignments, and RBAC use compatible conditions.
8. Confirm no policy definitions or nested templates remain under consumer-specific directories.
9. Run focused Pester tests, PowerShell parser and ASCII checks, Markdown checks, and
   `git diff --check`.

PowerShell loaded with `loadTextContent()` must remain ASCII-only.

## Common Mistakes

- Adding a policy implementation under a consumer adapter instead of this domain directory.
- Loading a policy nested-deployment Bicep file with `loadJsonContent()` instead of its generated JSON.
- Editing generated nested-template JSON directly.
- Building a consumer before rebuilding a changed nested template.
- Adding a role to `roleDefinitionIds` without granting it to the assignment identity.
- Using a broad policy predicate outside a dedicated session-host resource group.
- Treating asynchronous policy deployment as proof that guest configuration has converged.

**Back to [Session Host Policy](../../../../../../docs/add-ons/session-host-policy/README.md).**
