[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md)

# FSLogix Storage plan

## Overview

Use the FSLogix Storage add-on when Profile or Office storage needs a lifecycle separate from a
host pool, or when a storage deployment must be reused by one or more standard or automated host
pool deployments.

The add-on supports Azure Files and Azure NetApp Files. Azure Files can use private endpoints,
restricted or unrestricted public access, IP or subnet rules, customer-managed encryption,
Microsoft Entra Kerberos, and snapshot backup. Azure NetApp Files remains independent of Azure Files
public-network and private-endpoint controls.

The storage deployment does not create host-pool policy assignments or session hosts.

## Capabilities

| Capability | Azure Files | Azure NetApp Files |
| --- | --- | --- |
| AD DS and Entra Domain Services | Supported | Supported |
| Entra Kerberos hybrid or cloud-only; Entra ID storage keys | Supported | Not supported |
| Share permissions | Default SMB share permission and administrator Azure RBAC | Volume configuration |
| NTFS permissions | Helper Run Command for identity-based authentication; skipped for storage keys | Helper Run Command |
| Private networking | Private endpoint | Delegated subnet |
| Customer-managed keys | Existing Key Vault; keys and identity created | Managed by NetApp account path |
| Diagnostics | Existing Log Analytics workspace | Not configured by shared module |
| Backup | Profile snapshots using existing or new vault and policy | Not configured by shared module |

## Prerequisites

### Deployment permissions

The deployment principal must create and delete resource groups and deploy compute, managed identity,
storage, network, Azure NetApp Files, monitoring, and backup resources. It must create role
assignments at the temporary resource group, storage resource group, and selected Key Vault scopes.
Use Owner on the subscription, or Contributor plus Role Based Access Control Administrator at every
affected scope.

Azure Policy assignments must permit the resources, managed identities, role assignments, VM Run
Commands, and cleanup operations.

The signed-in user must read the subscriptions, resource groups, virtual networks, subnets,
Key Vaults, workspaces, Recovery Services vaults, managed identities, and Microsoft Entra groups
selected in the portal form.

Register `Microsoft.Compute`, `Microsoft.ManagedIdentity`, `Microsoft.Network`, `Microsoft.Storage`,
and `Microsoft.KeyVault`. Register `Microsoft.NetApp`, `Microsoft.OperationalInsights`, and
`Microsoft.RecoveryServices` when the corresponding features are used.

### Temporary deployment environment

When a deployment VM is required, use a dedicated temporary resource group that differs from the
storage resource group. Cleanup deletes the entire temporary group. A group left by a failed run
can be reused for the same deployment only if it contains no unrelated resources.

The VM subnet must reach private storage endpoints, domain controllers, Key Vault private endpoints,
Azure NetApp Files volumes, and any other services selected for the deployment.

### Credentials

When credentials are supplied through a Key Vault, the vault must contain
`VirtualMachineAdminUserName` and `VirtualMachineAdminPassword`. Domain-backed selections also require
`DomainJoinUserPrincipalName` and `DomainJoinUserPassword`. The deployment principal must have
`Microsoft.KeyVault/vaults/deploy/action` on the vault, and the vault must allow Azure Resource
Manager template deployment.

Parameter files that already supply a domain-credentials vault must add the two VM administrator
secrets to it. Explicit empty VM credentials without a vault are rejected when the helper is required.
See [secure deployment credential boundaries](../../plan/architecture.md#secure-deployment-credential-boundaries).

The public template generates secure temporary values when they are omitted. For key precedence,
the configured Key Vault wins over direct template values.
"Rotate any credentials that were exposed in deployment parameters, and remediate those deployment records through the approved security process."

### Identity

AD DS or Microsoft Entra Domain Services requires DNS reachability and domain-controller access.
The supplied account must be able to create or join storage computer objects in the selected OU.
Azure Files AD operations need Active Directory Web Services on TCP 9389.

Entra Kerberos automation requires the application-update identity to have
`Application.ReadWrite.All` and `DelegatedPermissionGrant.ReadWrite.All`, with tenant admin consent,
where the portal or deployment requires Graph updates.

External Citrix or VDI Object Specific Settings require hybrid identities, synchronized AD groups,
and successful Entra Kerberos SMB access. See [identity options](identity.md).

### Networking and encryption

Private storage endpoints require a nondelegated subnet and, when DNS integration is selected,
Azure Files private DNS zones resolvable from the temporary VM and session-host networks.

Customer-managed keys require an existing encryption Key Vault, key creation rights, key rotation
configuration access, and key-scoped role assignments. RSA-HSM keys require a Premium Key Vault.

Azure NetApp Files requires subscription enablement and a subnet delegated to
`Microsoft.NetApp/volumes`.
A reused account must already have a valid AD connection, and a reused capacity pool must match the
selected service level.

For Cloud Cache, remote Azure Files accounts and NetApp volumes must be writable and reachable from
the session hosts. NetApp cross-region replication and replica promotion are external responsibilities.
Microsoft recommends SSD file shares for Cloud Cache because of latency and IOPS. This is guidance,
not a deployment restriction; size and load-test Profile and Office storage for representative
concurrency. See [virtual desktop workloads](https://learn.microsoft.com/azure/storage/files/virtual-desktop-workloads#fslogix-profile-containers).

The Log Analytics workspace must already exist and accept diagnostic settings.

For backup, an existing vault and policy must be usable by the storage accounts. Never place a vault
in the temporary deployment resource group. An enforced policy that denies shared-key access needs an
approved exception before backup is enabled. The vault and storage accounts must be in the same
subscription and region.

## Deployment choices

Choose Private, Restricted public, Unrestricted public, or Advanced networking for Azure Files.
Private access is the secure default for the template. Restricted public access requires at least
one IP/CIDR rule or eligible service-endpoint subnet.

Choose snapshot backup only when Azure Files account-key access is permitted. Office containers are
never enrolled by the shared backup module. Existing Office protection requires approved operator
cleanup.

Choose existing storage in a host-pool deployment to adopt storage and preserve its owner-managed
networking. The standalone add-on template is separate from the standard and automated host-pool
entry points.

## Outputs

The add-on returns the `fslogixConfiguration` object for the automated host-pool policy stage,
Azure Files account IDs, Azure NetApp Files volume IDs and server names, and optional snapshot
backup vault and policy outputs.

Live deployment and restore behavior must be validated in the target cloud. Offline checks do not
prove that storage access, backup, or cleanup works.
