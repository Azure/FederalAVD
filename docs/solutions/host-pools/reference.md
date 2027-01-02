[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**

# Host pools: Reference

## Identity

Choose the session-host join and authentication method that matches your identity, DNS, and FSLogix
design. The standard deployment supports AD DS, Microsoft Entra Domain Services, Entra ID, and
Entra Kerberos cloud-only or hybrid configurations. Select the Entra security groups that should
receive desktop access, and prepare the appropriate credentials or existing credentials vault.
See [identity parameters](../../../deployments/hostpools/README.md#identity--authentication) and the
[identity solutions overview](../../plan/identity.md#identity-solutions).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/identity-profile-storage-dark.png">
  <img alt="Identity picker: Active Directory Domain Services and Entra Domain Services use domain-joined hosts; Entra Kerberos hybrid, Entra Kerberos cloud-only and Entra ID storage keys use Entra-joined hosts. AD DS is the only option for Azure NetApp Files, cloud-only Entra Kerberos is Azure Commercial only, and with storage keys every host can open every profile." src="../../images/identity-profile-storage.png">
</picture>

In the Portal form, choose **Session Host Join Type** under **Session Hosts > Virtual Machine Identity**. For **Microsoft Entra joined** hosts that use FSLogix, also choose **FSLogix Authentication Method** on **User Profiles**. The form sets `identitySolution` from those choices.

The Portal form's **Session Hosts** step shows **Enable Microsoft Entra single sign-on**, checked by default, for Entra ID and AD DS; it is hidden for unsupported Entra Domain Services hosts. It adds `enablerdsaadauth:i:1;` unless **Custom RDP properties** contains an `enablerdsaadauth` value, which takes precedence; use `enablerdsaadauth:i:0` to opt out explicitly. AD DS hosts must be Microsoft Entra hybrid joined and have a Kerberos server object; otherwise clear the checkbox to avoid user connection errors. Complete [Entra single sign-on tenant setup](https://learn.microsoft.com/azure/virtual-desktop/configure-single-sign-on) and align Conditional Access and sign-in frequency for Windows Cloud Login and Azure Virtual Desktop; see [MFA guidance](https://learn.microsoft.com/azure/virtual-desktop/set-up-mfa). Parameter-file and CLI deployments use exactly the `hostPoolRDPProperties` value you set; the template doesn't add it. Users must refresh their client resources after changes.

For Entra-joined session hosts, choose the sign-in role assigned to the desktop groups on the hosts resource group:

| Session Host Sign-in Role | Behavior |
| --- | --- |
| Virtual Machine User Login (built-in) | Default. Includes VM sign-in plus read access to the VMs and their network resources. |
| Create Session Host Login role | Creates a subscription-scoped custom role named `Session Host User Login (<subscription ID>)` with only `Microsoft.Compute/virtualMachines/login/action`. |
| Use an existing custom role | Selects a custom role available at the hosts subscription that includes the VM sign-in permission. |

Session host configuration pools don't need this role; the standard host pool does.

Switching an existing pool to a custom role leaves its Virtual Machine User Login assignment in place; remove it manually.

To share one role across subscriptions, create it once with the subscriptions or one management group in its assignable scopes, then choose Use an existing custom role.

Create Session Host Login role requires `Microsoft.Authorization/roleDefinitions/write` (Owner or User Access Administrator). See [Microsoft Learn](https://learn.microsoft.com/en-us/azure/role-based-access-control/custom-roles#who-can-create-delete-update-or-view-a-custom-role).

## Image

Choose a region-available marketplace image or an existing Azure Compute Gallery image definition or version.
A nonempty `customImageResourceId` selects a gallery image instead of marketplace inputs. To build
your own image, deploy Image Management, upload the required artifacts, and run Image Build first;
Image Management can also host runtime customization artifacts without an image build.
Use `sessionHostCustomizations` to run selected artifacts from Image Management storage at host deployment; see the [Artifacts Guide](../image-management/artifacts.md).
See [image parameters](../../../deployments/hostpools/README.md#extended-parameter-guidance) and the
[Image Build guide](../image-build/README.md).

If you build a custom image, select the [VDI optimization profile](../image-build/plan.md#choose-a-vdi-optimization-profile) that matches this pool type: Persistent for personal, NonPersistent for pooled.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/match-image-to-pool-dark.png">
  <img alt="Match your image to your pool: Persistent for personal hosts patched in place, NonPersistent for pooled hosts replaced from a new image; do not put a NonPersistent image on personal hosts." src="../../images/match-image-to-pool.png">
</picture>

| Parameter | Use |
| --- | --- |
| `imagePublisher`, `imageOffer`, `imageSku` | Marketplace image, for example `MicrosoftWindowsDesktop`, `office-365`, `win11-25h2-avd-m365` |
| `customImageResourceId` | Compute Gallery image definition ID (uses its latest version) or image-version ID (pins that version) |
| `customImageLicenseType` | `Windows_Client` or `Windows_Server` for a gallery image |

## GPU drivers and VM security

For recognized NVIDIA A10, AMD NVv4, and AMD V710 VM sizes, the session-host orchestration deploys
the corresponding GPU driver extension and passes the GPU type to initialization. Verify size and
extension availability in the target cloud and region; see [GPU acceleration](https://learn.microsoft.com/azure/virtual-desktop/configure-vm-gpu).
For NVv4, review Microsoft's [retirement and migration guidance](https://learn.microsoft.com/azure/virtual-machines/sizes/lifecycle/retirement/nvv4-retirement).

The standard host-pool template defaults `startVMOnConnect` to `true`; disable it when on-demand
power-on is not wanted. See [Start VM on Connect](https://learn.microsoft.com/azure/virtual-desktop/start-virtual-machine-connect).

The standard template defaults `securityType` to `TrustedLaunch`, with `secureBootEnabled` and
`vTpmEnabled` both `true`. Choose supported images and sizes; these are configurable inputs rather
than automatic image detection. A guest attestation extension is deployed when applicable.
See [Trusted Launch](https://learn.microsoft.com/azure/virtual-machines/trusted-launch).

Choose `ConfidentialVM` as `securityType` only with a supported size and image. Confidential OS
disk encryption is optional and requires additional key and orchestrator setup; see
[confidential VM guidance](https://learn.microsoft.com/azure/confidential-computing/confidential-vm-overview)
and [host-pool planning](plan.md#domain-and-feature-prerequisites).

## FSLogix storage

For pooled hosts, choose Azure Files or Azure NetApp Files, or use approved existing storage where
supported. For a separately owned or shared profile-storage lifecycle, deploy the
[FSLogix Storage add-on](../../../deployments/add-ons/fslogixStorage/README.md) first and supply its
Profile and applicable Office Azure Files account outputs in role/shard order, or its NetApp
volume outputs in Profile-then-Office order. For new NetApp volumes, the Portal
defaults to restricting NTFS access to selected AD DS security groups
synchronized to Microsoft Entra ID. Desktop assignment groups are separate.
Verify that selected user and optional administrator group names resolve to the
intended AD DS groups; the helper does not compare the selected Entra object IDs
with AD SIDs. You can explicitly select standard access to use Authenticated
Users and Creator Owner instead. NetApp group restrictions do not shard volumes.
Existing storage keeps its own networking and access configuration; validate DNS, permissions,
and session-host access.
See [storage parameters](../../../deployments/hostpools/README.md#storage) and the
[Entra Kerberos cloud-only](../../plan/entra-kerberos-cloud-only.md) or [hybrid](../../plan/entra-kerberos-hybrid.md) guides.

When configuring session hosts for Azure Files, the Portal form and parameter-file guards both
exclude `ShardOSS` for Entra Kerberos and `ShardPerms` with Cloud Cache. See the
[OSS identity boundary](../../plan/fslogix-architecture.md#object-specific-settings-and-session-host-identity).

## Security and Zero Trust

Choose encryption, private connectivity, and public-access settings independently for the services
your deployment creates. The full host-pool orchestrator can create or adopt shared Key Vaults and
other shared services; deploy standalone Shared Services when resources must preexist and no
approved resource is available, or when they need separate ownership. Private endpoints require
appropriate subnets, DNS, and authorized access paths; a private DNS zone alone does not establish a
security boundary.
See [standard host-pool networking](../../reference/parameters.md#standard-host-pool-networking) and
[data-plane roles and CMK](#data-plane-roles-and-cmk).

## Reuse shared resources

Select existing resources in the form or supply the corresponding parameters:

| Resource | Portal control | Host-pool parameter |
| --- | --- | --- |
| AVD workspace | **Workspace Creation Option → Update an existing Workspace** | `existingFeedWorkspaceResourceId` |
| Monitoring (LAW, DCR, DCE) | **Use Existing Monitoring Resources** | `existingLogAnalyticsWorkspaceResourceId`, `existingAVDInsightsDataCollectionRuleResourceId`, `existingDataCollectionEndpointResourceId` |
| Credentials Key Vault | **Credentials source → Key Vault** | `existingCredentialsKeyVaultResourceId` |
| Encryption Key Vault | **Key Vault for Encryption Keys → Use an existing Key Vault** | `existingEncryptionKeyVaultResourceId` |
| Recovery Services vault | **Use Existing Recovery Services Vault** | `existingVmBackupVaultResourceId` (personal) or `existingFilesBackupVaultResourceId` (pooled) |

For later host pools, retain the deployment outputs `workspaceResourceId`,
`credentialsKeyVaultResourceId`, `encryptionKeyVaultResourceId`, `logAnalyticsWorkspaceResourceId`,
`avdInsightsDataCollectionRuleResourceId`, `dataCollectionEndpointResourceId`,
`fslogixBackupVaultResourceId`, `fslogixBackupPolicyName`, and `fslogixBackupPolicyResourceId`.
Conditional outputs can be empty. For a pooled existing vault, select its policy name in the form
or set `existingFilesBackupPolicyName` in the parameter file.

## Desktop and application-group friendly names

When `desktopFriendlyName` is supplied, the standard deployment uses it for both
the desktop application group's friendly name and the published `SessionDesktop`
friendly name, matching the automated host-pool behavior. This does not change
the application group's Azure resource name or ID. An empty value leaves the
application-group friendly name unset and skips the desktop-name update.

## Backup

Choose backup according to the host-pool type and your recovery objectives. Personal-host backups
protect VMs; pooled Azure Files FSLogix backup protects eligible Profile shares, not pooled VMs.
Office shares are excluded from FSLogix backup enrollment, and Azure NetApp Files uses its own
recovery capabilities. See [backup parameters](../../../deployments/hostpools/README.md#backup) and
[business continuity and recovery](../../plan/bcdr.md).

On **Operations and Monitoring**, the Portal defaults Profile backup on for newly deployed pooled
FSLogix Azure Files storage. Clear the checkbox to opt out. Existing storage and Azure NetApp Files
need separate backup. Backup enables storage account key access and can incur costs. Direct template
deployments still default backup off.

| Host pool | `recoveryServices` | Use existing vault in form? | Result |
| --- | --- | --- | --- |
| Personal | `true` | No | Create a vault and back up VM OS disks |
| Personal | `true` | Yes | Use `existingVmBackupVaultResourceId` and back up VM OS disks |
| Pooled | `true` | No | For newly deployed Azure Files FSLogix storage, create a shared vault and back up Profile shares |
| Pooled | `true` | Yes | For newly deployed Azure Files FSLogix storage, use `existingFilesBackupVaultResourceId` and its policy to back up Profile shares |
| Either | `false` | Not applicable | Do not configure backup for that pool |

**Soft-delete fallback:** New Azure Files FSLogix accounts enable share soft delete whether or not a
Recovery Services vault is configured. `fslogixSoftDeleteRetentionDays` controls the separate
share-deletion retention window; it does not replace backup snapshots. Existing accounts retain
their own settings. The form's **Use Existing Recovery Services Vault** control is not a
`useExistingRSV` template parameter.

## Advanced PaaS networking

For IP/CIDR rules, independent Storage/Key Vault/Backup policies, or endpoint placement overrides,
export and edit the host-pool parameters, then redeploy the same template. The form exposes Private,
Restricted subnet-only, and discouraged unrestricted Public presets; it does not reconfigure adopted
resource ACLs. New restricted Storage accounts require an allowed service-endpoint subnet; enable
the endpoint first and retain the host subnet when applicable. Restricted Backup uses public access
because a new Recovery Services vault does not support subnet or IP allowlists.

The host-pool and workspace feed have separate AVD Private Link settings. Default public client
access does not change Storage, Key Vault, Backup, or monitoring access. See
[networking parameters](../../reference/parameters.md#standard-host-pool-networking),
[service-endpoint allowlists](../../reference/parameters.md#service-endpoint-subnet-allowlists), and
[AVD client connectivity](../../plan/architecture.md#avd-client-connectivity-defaults).

## Data-plane roles and CMK

Standalone [AVD Shared Services](../shared-services/README.md) is optional when the
standard host pool can create or use a vault inline. Use an approved existing vault or deploy Shared
Services first when a vault must preexist for Image Management CMK or a CMK-enabled FSLogix Storage
add-on; deploy Shared Services independently when the vault needs separate ownership.
Multiple pools can use an approved existing vault or reuse one created by the first standard pool.
Pass the appropriate `existingCredentialsKeyVaultResourceId` and
`existingEncryptionKeyVaultResourceId` to later consumers.

Control-plane Owner or Contributor roles do not grant Blob or Key Vault data access. Artifact upload
requires **Storage Blob Data Contributor** on the artifacts account. For disk or FSLogix storage CMK,
the deployment creates the key through Azure Resource Manager and assigns **Key Vault Crypto Service Encryption User** on that key to the disk encryption set or storage encryption identity. The deployer needs no Key Vault data-plane role to deploy, but must be able to create role assignments (Owner, or Contributor + User Access Administrator).
For confidential VM disk CMK with `CustomerManagedHSM`, the
deployment VM's user-assigned identity receives Crypto Officer; the deployer needs permission to
assign that role.

For administrator roles, vault connectivity, and key rotation, see [Key Vault roles](../../reference/custom-roles.md#key-vault-roles).

See [CMK troubleshooting](../../troubleshoot/deployment-permissions.md#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden)
and [custom roles](../../reference/custom-roles.md).

## FSLogix antivirus exclusions

Session-host initialization intentionally omits the broad `%SystemRoot%\Temp\*\*.vhdx` and
`%SystemDrive%\Users\*\AppData\Local\Temp\*\*.vhdx` Defender exclusions. Existing exclusions for
FSLogix directories, services, and configured share locations remain; omitting the broad patterns
does not prove temporary VHDX files never exist. Review actual disk locations and
[Microsoft's recommendations](https://learn.microsoft.com/fslogix/overview-prerequisites#configure-antivirus-file-and-folder-exclusions)
when using differencing disks, and validate profile attachment and reconnect on representative hosts.
Rerunning initialization does not remove existing configured exclusions; the owning policy must
remove them.
