[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · **Plan** · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Plan Image Build

Choose the source image, network, credentials, and build options for the host lifecycle.

## Before you start

Deployed Image Management? You already have the gallery, artifact storage, identity and build resource group this needs. Select its outputs in the form.

- [ ] If not using Image Management, provide an existing Azure Compute Gallery; see [Advanced: resource-group paths and permissions](#resource-group-paths-and-permissions).
- [ ] Provide artifacts storage if selected customizations use blob-backed packages or staged built-in installers. Full artifact URIs and supported download options can avoid some blob dependencies.
- [ ] Choose a build subnet and allow outbound `AzureResourceManager` service-tag traffic on TCP 443. No inbound management path to the build VM is required. See [Azure service tags](https://learn.microsoft.com/azure/virtual-network/service-tags-overview).
- [ ] Confirm the deployment identity has the permissions for the selected resource-group path.
- [ ] Prepare dedicated build VM administrator credentials, or an existing Key Vault containing
  `VirtualMachineAdminUserName` and `VirtualMachineAdminPassword`. Enable template deployment
  on the vault and grant the deployment identity `Microsoft.KeyVault/vaults/deploy/action`.
- [ ] Review [Image hygiene](#image-hygiene), including MDE onboarding and encrypted OS disks, before using a captured image.

### Optional Resources

1. **Private DNS Zones** (Private Endpoints)

   - `privatelink.blob.core.windows.net` (Azure Commercial)
   - `privatelink.blob.core.usgovcloudapi.net` (Azure Government)

2. **Remote Compute Gallery** (Disaster Recovery)

   - Second gallery in different region
   - For multi-region image distribution

## Common choices

Custom images help standardize desktop environments, preinstall large software packages, apply Windows updates or security baselines, optimize the OS, and prepare builds for restricted networks. Preinstalled software can reduce repeated per-host setup and improve consistency.

### Build VM credentials

Under **Virtual Machine Properties > Administrator credentials**, choose **Manual Entry** or
**Key Vault** for the build VM administrator.
Both VMs use the selected credentials, and Sysprep uses the same account on the image VM.
For automated builds, set `existingCredentialsKeyVaultResourceId`, or securely supply both
`virtualMachineAdminUserName` and `virtualMachineAdminPassword`. The vault takes precedence;
do not rotate its secrets during a build. Parameter-file deployments can omit both credentials
to generate new values that are not stored for later retrieval. Do not store plaintext
credentials in parameter files or source control.

Use credentials dedicated to image building: the account may remain in the captured image.
Review the image and credential lifecycle before distributing it. See the
[credential reference](reference.md#build-vm-credentials).

### Image Management inputs

| Parameter | Description | Example |
| --- | --- | --- |
| **computeGalleryResourceId** | Required Azure Compute Gallery resource ID. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}` |
| **artifactsContainerUri** | Blob container URI for artifacts, when needed. | `https://{storage-account}.blob.core.usgovcloudapi.net/artifacts` |
| **userAssignedIdentityResourceId** | Identity for storage access and existing-resource-group build VMs. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.ManagedIdentity/userAssignedIdentities/{identity}` |

### Base image and gallery version

The form's marketplace SKU default is `win11-25h2-avd`. Choose a Microsoft 365 SKU only when the image is specifically intended to include Microsoft 365 Apps.

| Parameter | Description | Example |
| --- | --- | --- |
| **customImageDefinitionName** | Optional name for a new definition; empty derives a name from publisher, offer, and SKU. | `win11-25h2-avd` |
| **imageDefinitionResourceId** | Existing gallery image definition resource ID; omit to create a new definition. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/win11-25h2-avd` |
| **mpPublisher** | Marketplace image publisher. | `MicrosoftWindowsDesktop` |
| **mpOffer** | Marketplace image offer. | `windows-11` |
| **mpSku** | Marketplace image SKU. | `win11-25h2-avd` |
| **imageMajorVersion**, **imageMinorVersion**, **imagePatch** | Leave all at `-1` for generated timestamp versioning; set all three for a custom version. | `1`, `0`, `0` creates `1.0.0` |
| **imageVersionExcludeFromLatest** | Exclude the primary gallery version from `latest`; does not configure regional exclusions. | `false` |
| **imageVersionDefaultReplicaCount** | Default number of replicas per image-version region. | `1` |
| **imageVersionTargetRegions** | Additional primary-gallery target regions and optional per-region settings; source/build region is added automatically. | `[ { "name": "usgovarizona", "regionalReplicaCount": 1 } ]` |

The selected publisher, offer, and SKU are stamped as `sourceImagePublisher`, `sourceImageOffer`, and `sourceImageSku` tags on a newly created gallery definition. Host-pool forms read these tags to help default marketplace licensing.

### Built-in Microsoft content

| Parameter | Description | Example |
| --- | --- | --- |
| **installFsLogix** | Install FSLogix Apps. | `true` |
| **office365AppsToInstall** | Microsoft 365 Apps to install; `Outlook` is classic Outlook and `OutlookForWindows` is new Outlook. | `["Excel","Outlook","PowerPoint","Word"]` |
| **installOneDrive** | Install OneDrive per-machine for VDI. | `true` |
| **installTeams** | Install New Teams for VDI. | `true` |
| **requireTeamsWebRtc** | Require WebRTC optimization for supported Linux thin clients or other approved endpoints. | `false` |
| **teamsCloudType** | Teams cloud variant. | `GCCH` (default: `Commercial`) |
| **downloadLatestMicrosoftContent** | Download supported Microsoft content rather than use staged storage. | `false` |

Teams attempts to install or update its prerequisites during image builds. Missing required
components fail the build; WebRTC is optional unless selected above. See the
[runtime checks and staging guidance](reference.md#requireteamswebrtc).
The form selects Outlook Classic by default and removes `Microsoft.OutlookForWindows` by default.
For new Outlook, use `OutlookForWindows` in a parameter file and review the AppX removal selection.

### Customizations array

Use the exported ARM parameter-file structure. `blobNameOrUri` accepts a blob name or full URI; arguments, success codes, and restart are optional for ordinary customizations. `vdiCustomizations` run after Windows Update, before the optimization profile and cleanup, and do not support restart:

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "customizations": { "value": [
      { "name": "InstallLineOfBusinessApp", "blobNameOrUri": "LineOfBusinessApp.zip", "arguments": "-InstallMode Silent" }
    ] }
  }
}
```

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "vdiCustomizations": { "value": [
      { "name": "MonitoringAgent", "blobNameOrUri": "MonitoringAgent.zip", "arguments": "-Mode VDI" }
    ] }
  }
}
```

Arguments for ZIP and PS1 artifacts are PowerShell named parameters parsed by `Invoke-Customization.ps1`; native installer switches apply only to EXE, MSI, and BAT artifacts. Each customization runs as a separate VM Run Command. See [Understanding Artifacts](../image-management/artifacts.md) and [Creating Custom Artifacts](../image-management/artifacts.md#create-an-artifact).

| Parameter | Description | Example |
| --- | --- | --- |
| **appsToRemove** | AppX package names to remove. | `["Microsoft.BingWeather","Microsoft.XboxApp"]` |
| **customizations** | Artifacts run after the built-in Microsoft apps and before Windows Update; supports requested restarts. | See example above. |
| **vdiCustomizations** | Artifacts run after Windows Update and before the optimization profile and cleanup; no restart. | See example above. |
| **vdiOptimizationProfile** | Select the optimization profile below. | `NonPersistent` |
| **vdiOptimizationAirGapped** | Apply selected Windows settings for restricted networks. | `true` |
| **cleanupDesktop** | Remove common-desktop shortcuts. | `false` |

### Choose a VDI optimization profile

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/match-image-to-pool-dark.png">
  <img alt="Match your image to your pool: Persistent for personal hosts patched in place, NonPersistent for pooled hosts replaced from a new image; do not put a NonPersistent image on personal hosts." src="../../images/match-image-to-pool.png">
</picture>

| Host pool | How hosts get updates | Profile |
| --- | --- | --- |
| Personal | In place (Intune, or Configuration Manager/WSUS) | `Persistent` |
| Pooled, automated (session host configuration) | Native Session Host Update from a new image | `NonPersistent` |
| Pooled, standard management | Session Host Replacer or your pipeline from a new image | `NonPersistent` |

> **Warning:** Do not deploy a `NonPersistent` image to personal or in-place-serviced hosts. It turns off Windows Update and application self-updates, so those hosts stop patching, and it disables Volume Shadow Copy (`VSS`), so [Azure VM Backup](https://learn.microsoft.com/en-us/azure/backup/backup-azure-vms-introduction#backup-process) cannot take application-consistent recovery points. Hosts built from this image are updated only by replacing them from a new image.

The form and template default to `None`; select a profile that matches how session hosts receive updates. `NonPersistent` is for image-managed pooled hosts, while `Persistent` leaves the profile-specific update-channel lockdown out for hosts serviced in place. Do not use `NonPersistent` for personal or in-place-serviced hosts: it disables Windows Update and selected application updates, and disables VSS, changing application-consistent Azure VM Backup behavior.

`vdiOptimizationAirGapped` is independent of the profile, including when it is `None`; it is not an outbound firewall. The optimizer does not install or configure OneDrive or FSLogix. See the [VDI optimization guide](reference-vdi-optimization.md) for the settings, profile differences, download caveats, commands, and verification steps, and [OneDrive, FSLogix, and Storage Sense](../../add-ons/fslogix-storage/plan.md#onedrive-fslogix-and-storage-sense) for related configuration guidance.

Full profiles obtain Edge and Office policy templates from configured artifact storage, or
public Microsoft URLs when no container is configured and the air-gapped switch is off. With the
switch on and no storage, the templates are skipped. The packages overwrite existing templates.
Stage the native files and configure reachable
storage for disconnected builds; see
[VDI optimization](reference-vdi-optimization.md#how-image-build-runs-it).

Maintain a tested image-refresh and security-signature update process for image-managed hosts,
including disconnected hosts.

### Windows updates

| Parameter | Description | Example |
| --- | --- | --- |
| **installUpdates** | Install Windows Updates during the build. | `true` |
| **updateService** | Update source: `MU` or `WSUS`. With updates enabled, `MU` is rejected in Secret and Top Secret. | `MU` |
| **wsusServer** | WSUS server URL; required when `updateService` is `WSUS`. | `https://<wsus-server>:<port>` |

## Advanced

### Resource-group paths and permissions

| Resource-group path | How it works | Use when |
| --- | --- | --- |
| **Recommended: existing resource group (pre-staged by Image Management)** | Set `imageBuildResourceGroupId`. Image Management can create a persistent build resource group, managed identity, gallery, artifact storage, and build-log storage. | Production builds, least privilege, and repeated refreshes. |
| **Quick: temporary resource group** | Leave `imageBuildResourceGroupId` empty. Each deployment creates a unique build resource group and initiates deletion after capture. The compute gallery remains an existing prerequisite. Supply artifact storage and an authorized user-assigned identity if selected features need them. | A short-lived build without a pre-staged build resource group. |

For a temporary resource group, the orchestration VM uses its system-assigned
identity for ARM operations. The image VM uses the supplied user-assigned
identity for artifact access and log uploads. If log collection is enabled,
that user-assigned identity is also attached to the orchestration VM for its
log uploads; grant it Storage Blob Data Contributor on the log storage account.

Image Management commonly provides these image-build resources:

| Resource | Purpose |
| --- | --- |
| Azure Compute Gallery | Stores captured image versions for distribution; required for either path. |
| Artifacts storage account and container | Holds scripts, installers, and other build artifacts. |
| Build-logs storage account and container | Persists customization logs when collection is enabled. |
| Managed identity | Accesses storage and is attached to the VMs that need it. |
| Image-build resource group | Persistent workspace reused between builds on the recommended path. |

The Azure identity running the subscription deployment needs:

| Path | Required role | Why |
| --- | --- | --- |
| **Quick: temporary resource group** | Owner, or Contributor plus User Access Administrator at subscription scope | Creates the temporary resource group and assigns Contributor to the orchestration VM identity. |
| **Recommended: existing resource group** | `Microsoft.Resources/deployments/write` at subscription scope, Contributor on the build resource group, and Contributor on the gallery resource group | The template is subscription-scoped, deploys VMs to the existing group, and creates the image version in the gallery. No role assignments are created in this path. |

The existing-resource-group path avoids subscription-level role-assignment rights. The supplied managed identity needs Contributor on the build resource group, Storage Blob Data Reader on artifact storage when used, and Storage Blob Data Contributor on log storage when collection is enabled. Image Management can grant these roles when corresponding resources are enabled. See [Storage Blob Data Access Fails with 403](../../troubleshoot/deployment-permissions.md#storage-blob-data-access-fails-with-403) for data-plane access details.

### Build architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../images/image-build-steps-dark.png">
  <img alt="Inside one image build, six steps on the build VM: 1 Prepare, marketplace image and remove unwanted apps; 2 Microsoft apps (FSLogix, Microsoft 365 Apps, OneDrive, Teams), then restart; 3 your customizations artifacts, then restart; 4 Windows Update from Microsoft Update or WSUS, then restart; 5 Finalize with vdiCustomizations, then optimization profile and cleanup, no restarts; 6 Publish: Sysprep, capture to Compute Gallery, replicate to regions. Typical build: 45-90 minutes." src="../../images/image-build-steps.png">
</picture>

The source can also be an existing image selected with `customSourceImageResourceId`. Microsoft app installation, customizations, Windows Update, and their associated restarts run only when selected.

What the picture does not show:

- **Two VMs.** The deployment uses the build resource group you selected, or creates a temporary one, and provisions the build VM (the one captured) and an orchestration VM. Customizations run as Run Commands on the build VM; the orchestration VM restarts it and removes finished Run Commands.
- **Servicing checks.** The build checks for pending Windows servicing before any customization, after Windows Update when enabled, and, when there are no `vdiCustomizations`, before Sysprep. These checks restart the build VM only when servicing is pending.
- **Windows Update script failures do not fail the build.** If the script fails, the build continues. Check the `Install-Updates` log. A failed restart after Windows Update still fails the build.
- **Image manifest.** After cleanup and before Sysprep, the build records installed apps and Windows patches. With `collectCustomizationLogs` and a configured log identity, it uploads local policy evidence without refreshing Group Policy. See [customization logs](monitor.md#customization-logs) for archive contents, limitations, and retention.
- **Cleanup after capture is asynchronous.** On the temporary path the resource group is deleted; on the existing-resource-group path the build resources are removed from the persistent group.

### Customer-managed key encryption

Gallery image versions support platform-managed keys, customer-managed keys, and double encryption. The Template Spec form filters regional Disk Encryption Set (DES) choices by the selected immutable `properties.encryptionType`. DES resources are regional and must be in the same subscription as the image. Pass the source/build-region DES through `diskEncryptionSetResourceId`; supply matching regional DES IDs for additional target regions and the remote gallery where applicable.

| Parameter | Description | Example |
| --- | --- | --- |
| **diskEncryptionSetResourceId** | Standard DES for the source/build region; empty uses platform-managed encryption. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/diskEncryptionSets/{des}` |
| **imageVersionTargetRegions[].diskEncryptionSetResourceId** | Standard DES for an additional primary-gallery region. | `/subscriptions/{sub}/resourceGroups/{regional-rg}/providers/Microsoft.Compute/diskEncryptionSets/{regional-des}` |
| **remoteDiskEncryptionSetResourceId** | Standard DES for a remote gallery region when remote gallery CMK is enabled. | `/subscriptions/{sub}/resourceGroups/{remote-rg}/providers/Microsoft.Compute/diskEncryptionSets/{remote-des}` |
| **confidentialVMDiskEncryptionSetResourceId** | Confidential VM DES for the source/build region when guest-state encryption uses CMK. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/diskEncryptionSets/{cvm-des}` |
| **imageVersionTargetRegions[].confidentialVMDiskEncryptionSetResourceId** | Confidential VM DES for an additional target region. | `/subscriptions/{sub}/resourceGroups/{regional-rg}/providers/Microsoft.Compute/diskEncryptionSets/{regional-cvm-des}` |
| **remoteConfidentialVMDiskEncryptionSetResourceId** | Confidential VM DES for the remote region when guest-state encryption uses CMK. | `/subscriptions/{sub}/resourceGroups/{remote-rg}/providers/Microsoft.Compute/diskEncryptionSets/{remote-cvm-des}` |

The primary and remote galleries have independent target lists. Selecting a remote gallery does not replicate the primary gallery version there. To add that region as a primary-gallery replica, list it explicitly in `imageVersionTargetRegions`. The deployment captures again from the same generalized VM because Azure does not support a CMK-encrypted gallery version as another version's source. The remote version includes its source/build region and remote region. Primary defaults use `imageVersionDefaultReplicaCount`, `imageVersionDefaultStorageAccountType`, and `imageVersionExcludeFromLatest`; `imageVersionTargetRegions` supplies regional overrides and additional replicas. Remote defaults use `remoteImageVersionDefaultReplicaCount`, `remoteImageVersionStorageAccountType`, and `remoteImageVersionExcludeFromLatest`. Image Build does not accept regional `excludeFromLatest`; use the image-level exclusion parameters. Existing gallery versions may still have regional exclusions that require separate inspection or correction. See the [publishing parameter contract](reference.md#imageversiontargetregions).

### Image versioning

If `imageMajorVersion`, `imageMinorVersion`, and `imagePatch` remain `-1`, the template generates a sortable `YYYY.MMDD.HHMM` version from the build timestamp (for example, `2026.0210.1435`). Set all three to nonnegative integers for a custom semantic version such as `1.0.0`. Timestamp versions distinguish build times; concurrent builds publishing to one definition still need unique versions. The `timeStamp` parameter defaults to `utcNow()` and should not be retained in exported parameter files; remove it before reuse.

### Concurrent builds

Use distinct parameter-file prefixes for concurrent helper launches and distinct version numbers when builds publish to the same image definition. Customizer deployment names use a readable name plus a 13-character hash of resource group, build VM, customization phase, batch, and full customizer name. The `custom` or `vdi` context is included in the hash rather than appended as a suffix; the readable prefix is truncated to 50 characters to keep Azure deployment names within 64 characters. This isolates deployment records but does not prevent duplicate gallery image versions.

### Image hygiene

#### Prevent image-builder MDE onboarding

Microsoft recommends that template VMs used for non-persistent VDI cloning are not onboarded to Microsoft Defender for Endpoint (MDE); otherwise deployed hosts can inherit the template's `senseGuid`. Defender for Cloud's **Can be onboarded** inventory state is not proof of onboarding. On the image VM, active onboarding requires `OnboardingState` value `1` and a running `Sense` service:

```powershell
Get-ItemPropertyValue `
  -Path 'HKLM:\SOFTWARE\Microsoft\Windows Advanced Threat Protection\Status' `
  -Name OnboardingState `
  -ErrorAction SilentlyContinue
Get-Service -Name Sense -ErrorAction SilentlyContinue
```

Choose the exclusion method that owns onboarding:

- **Native Defender for Cloud Endpoint protection:** It is configured at subscription scope; Microsoft does not document a resource-group exclusion. For strict separation, use a dedicated build subscription where **Defender for Cloud > Environment settings > Settings and monitoring > Endpoint protection** is disabled, keeping workload subscriptions protected.
- **Azure Policy MDE configuration or extensions:** Exclude the persistent build group with `notScopes` or a narrowly scoped exemption for only the MDE-deploying definitions. Do not exempt unrelated controls.
- **Intune, Group Policy, Configuration Manager, or another tool:** Exclude the build naming pattern, device group, OU, collection, or equivalent targeting rule; target deployed session hosts instead.

The FederalAVD Sysprep script warns about active MDE onboarding or retained device identity but does not block capture or perform tenant-specific offboarding. Review `C:\Windows\Logs\Invoke-Sysprep.log` before production use.

#### BitLocker and Sysprep diagnostics

Windows 11 automatic device encryption can encrypt the OS volume on an eligible Trusted Launch build VM even when BitLocker protection is suspended; encryption at host does not disable this guest behavior. Before finalization, the Sysprep script records volume protection, encryption percentage, method, and protector types. If encrypted, it starts decryption and waits up to 60 minutes for `FullyDecrypted` and zero percent encryption, verifies again before Sysprep, and fails rather than capturing an encrypted image.

During Sysprep, a one-minute heartbeat records process CPU, threads, handles, working set, and Panther-log activity. On success, failure, wait errors, or the 30-minute timeout, the script returns registry state, direct child processes, full Sysprep Panther logs, and the last 500 lines of general Windows Panther logs through the image-build Run Command output. Compare heartbeat and `setupact.log` / `setuperr.log` changes to identify stalled work.

References: [BitLocker automatic device encryption](https://learn.microsoft.com/windows-hardware/design/device-experiences/oem-bitlocker), [generalize a Windows VM](https://learn.microsoft.com/azure/virtual-machines/generalize), [Defender for Endpoint integration](https://learn.microsoft.com/azure/defender-for-cloud/enable-defender-for-endpoint) and its [architecture](https://learn.microsoft.com/azure/defender-for-cloud/integration-defender-for-endpoint), [Azure Policy exclusions](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure#excluded-scopes) and [exemptions](https://learn.microsoft.com/azure/governance/policy/concepts/exemption-structure), and [MDE for non-persistent VDI](https://learn.microsoft.com/defender-endpoint/configure-endpoints-vdi).

### Operating practices

Restrict the build subnet with an NSG and use private endpoints and private DNS for artifact
storage where required. Restrict gallery publishing and artifact access with RBAC, keep secrets
out of artifacts, and scan the captured image before release. See [image hygiene](#image-hygiene)
and [Azure security guidance](https://learn.microsoft.com/azure/security/fundamentals/best-practices-and-patterns).

Build VMs, storage, and gallery replicas incur charges; choose the number of replica regions and
build frequency for the workload, and review estimates with the
[Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/).

- **Image management:** use generated timestamp versions or one consistent custom version scheme, test in dev/test, document image changes, retain previous versions for rollback, and automate rebuilds when artifacts change.
- **Artifacts:** keep packages focused and modular, make scripts idempotent with error handling and detailed logs, and document dependencies and execution order.
- **Security:** use managed identities, private endpoints where appropriate, least-privilege RBAC, securely stored installers, and approved compliance settings.
- **Performance:** choose a recent base image, parallelize independent builds, build near artifact storage, minimize package sizes, and balance update frequency against build time.

## Image build approach

Reference samples for HashiCorp Packer and Azure VM Image Builder are provided under
`customer-examples/packer/` and `customer-examples/azure-image-builder/` for teams that have an
independent reason to use one of those tools. For everyone else, `imageBuild.bicep` is the
recommended default — not because Packer or AIB are poorly implemented, but because of
**documented, unconfigurable characteristics of those tools** that conflict with a Zero
Trust/policy-governed posture:

| Concern | `imageBuild.bicep` | Packer (`azure-arm` builder) | Azure VM Image Builder (AIB) |
| --- | --- | --- | --- |
| How customization is executed | `Microsoft.Compute/virtualMachines/runCommands` — an outbound-only ARM API call, no inbound network path to the build VM ever required | WinRM (port 5986) from wherever `packer build` runs, to the build VM | WinRM (Windows) / SSH (Linux) between an AIB-managed process and the build VM — documented as **not optional**: "Don't disable these settings as part of the build" |
| Extra service-managed resource group | None — deploys directly into the image build resource group you already control | None (Packer deploys into the resource group you specify, or a temporary one it manages itself) | A separate **staging resource group** (ephemeral `IT_*` by default) that AIB creates per build |
| Storage account network security inside that extra resource group | N/A | N/A | AIB's own staging storage account is created **without a firewall** — a documented prerequisite, not a bug ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-troubleshoot#prerequisites)) |
| Key Vault public network access | Never required | Not required by the build tool itself | **Required everywhere in AIB's build path** — a Key Vault with public network access disabled causes a documented `RequestDisallowedByPolicy` failure, and Microsoft's own fix is "you must create the key vault with public access enabled" ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-troubleshoot#template-deployment-failed-because-of-a-policy-violation)) — a direct conflict with a FedRAMP High/IL4/IL5 policy requiring Key Vaults to disable public network access |
| Live network path from the operator/control-plane during a build | None — the deployment is fire-and-forget via ARM | Required — `packer build` needs live WinRM reachability to the build VM for the whole build duration (a bastion/tunnel/agent with network line-of-sight) | None from the operator, but the AIB service itself needs the WinRM/SSH path above |
| Air-gapped cloud (Azure Government Secret / Top Secret) support | This repo's documented, supported path — see [air-gapped-clouds.md](../../plan/air-gapped-clouds.md) | Not documented or validated in this repo for air-gapped clouds | Not listed among AIB's published supported regions as of this writing ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-json#location)) |
| Extra RBAC scopes needed | Only the roles already documented in [Before you start](#before-you-start) | An extra `Microsoft.Network/virtualNetworks/subnets/join/action` grant scoped to the VNet's own resource group when it differs from the build resource group | The same VNet-resource-group join permission, **plus** a separate Contributor/Owner grant on the staging resource group if you supply your own (to avoid the ephemeral, unfirewalled default) |

See `customer-examples/azure-image-builder/README.md` ("Zero Trust Considerations" and "Policy
Considerations") and `customer-examples/packer/README.md` ("Required RBAC") for the full detail
and citations behind this table.

**Next:** [Deploy](deploy.md).
