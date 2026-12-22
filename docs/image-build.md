[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

> **🔧 Technical Reference:** [Image Build Template Documentation](../deployments/imageBuild/README.md) - Complete parameter reference and CI/CD examples

# 🎨 Custom Image Build Guide

## Overview

The Federal AVD solution includes an automated custom image building capability. This Zero Trust-compliant solution creates custom Windows images with pre-installed software, configurations, and optimizations for Azure Virtual Desktop deployments without requiring Azure Image Builder service.

### Why Build Custom Images?

**Benefits:**

- ⚡ **Faster Deployments** - Pre-installed software reduces session host deployment time
- 🎯 **Consistency** - Ensures all session hosts start with identical configurations
- 🔒 **Security** - Bake security hardening and policies into the base image
- 💰 **Cost Savings** - Reduces compute time for customizations during VM deployment
- 🚀 **Scale** - Deploy hundreds of session hosts from a known-good image

**When to Use Custom Images:**

- Deploying standardized desktop environments
- Installing large or complex software packages
- Applying Windows Updates and OS optimizations
- Implementing security baselines and compliance requirements
- Supporting air-gapped or restricted network environments

### Why `imageBuild.bicep` Instead of Packer or Azure VM Image Builder (AIB)?

Reference samples for both HashiCorp Packer and Azure VM Image Builder are provided under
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
| Air-gapped cloud (Azure Government Secret / Top Secret) support | This repo's documented, supported path — see [air-gapped-clouds.md](air-gapped-clouds.md) | Not documented or validated in this repo for air-gapped clouds | Not listed among AIB's published supported regions as of this writing ([source](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/image-builder-json#location)) |
| Extra RBAC scopes needed | Only the roles already documented in [Prerequisites](#prerequisites) below | An extra `Microsoft.Network/virtualNetworks/subnets/join/action` grant scoped to the VNet's own resource group when it differs from the build resource group | The same VNet-resource-group join permission, **plus** a separate Contributor/Owner grant on the staging resource group if you supply your own (to avoid the ephemeral, unfirewalled default) |

See `customer-examples/azure-image-builder/README.md` ("Zero Trust Considerations" and "Policy
Considerations") and `customer-examples/packer/README.md` ("Required RBAC") for the full detail
and citations behind this table.

---

## Prerequisites

### Required Deployer Permissions

The Azure identity running this deployment (user, service principal, or managed identity) needs different rights depending on which resource group path you use:

| Path | Required role | Why |
| --- | --- | --- |
| **New RG** (`imageBuildResourceGroupId` empty) | Owner **or** Contributor + User Access Administrator at **subscription** scope | Deployment creates a temporary resource group and assigns **Contributor** to the orchestration VM's system-assigned identity on that RG |
| **Existing RG** (`imageBuildResourceGroupId` set) | `Microsoft.Resources/deployments/write` at **subscription** scope + **Contributor** on the image build resource group + **Contributor** on the compute gallery resource group | `imageBuild.bicep` uses `targetScope = 'subscription'` — subscription deployment write is unavoidable. No resource group creation or role assignments; deploys VMs into the pre-existing build RG; creates the image version (and image definition if not pre-existing) in the compute gallery RG. |

> **Least-privilege recommendation:** Use the existing RG path (pre-stage with imageManagement). Your image build principal only needs `Microsoft.Resources/deployments/write` at subscription scope (unavoidable due to `targetScope = 'subscription'`) plus Contributor on the build and gallery resource groups — no subscription-level role assignment rights required. See [Custom RBAC Roles](custom-roles.md#3-imagebuild-operator--existing-rg-path) for a ready-to-use role definition.

### Required - Image Management Resources

Both resource group paths require an existing Azure Compute Gallery. Image Management is the recommended way to create it and other supporting resources, but those resources can also be supplied independently. Artifacts storage is required when the selected customizations use blobs from that storage; it is not required for every build. See [troubleshooting](troubleshooting.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services) for the Image Management CMK sequencing variant (Key Vaults → imageManagement → imageBuild).

**📦 [Deploy Image Management Resources](artifacts-guide.md#step-1-deploy-infrastructure-and-upload-artifacts)**

The Image Management deployment creates and pre-configures everything imageBuild needs when using an **existing resource group** (the recommended production path):

| Resource | Purpose |
| --- | --- |
| Azure Compute Gallery | Stores captured image versions for distribution |
| Artifacts storage account + container | Holds scripts and installers used during the build |
| Build logs storage account + container | Persists customization logs from each image build |
| Managed Identity | Attached to build VMs; pre-granted all required roles (see below) |
| Image build resource group | Pre-created persistent workspace; imageBuild deploys VMs into it each run |

> **New resource group path:** If you leave `imageBuildResourceGroupId` empty, imageBuild creates a **temporary, uniquely-named resource group** on every deployment and initiates deletion of the entire group after capture. The orchestration VM's system-assigned identity is granted Contributor on that group automatically. An existing compute gallery is still required; supply artifacts storage and a suitably authorized user-assigned identity when the selected storage-backed customizations or logging need them. Image Management can provide these resources, but is not mandatory.

**Identity requirements for the existing RG path:**

The imageBuild deployment grants **no RBAC roles** when using an existing resource group. The managed identity you supply must already have:

- **Contributor** on the image build resource group
- **Storage Blob Data Reader** on the artifacts storage account when accessing artifacts there
- **Storage Blob Data Contributor** on the build logs storage account when collecting logs

imageManagement can create and grant these roles when the corresponding resources are enabled.

> **⚠️ Common mistake — Storage 403 during artifact download or log upload:** `Owner` and `Contributor` grant control-plane access only. If the storage account has shared key access disabled (the default), blob data-plane operations require an explicit data-plane role. If you supply these resources manually instead of via imageManagement, ensure the managed identity has **Storage Blob Data Reader** on artifacts storage and **Storage Blob Data Contributor** on build-logs storage before running imageBuild. See [troubleshooting](troubleshooting.md#storage-blob-data-access-fails-with-403).

- Private endpoints (optional, for Zero Trust)

### Artifacts

Custom images can be built by executing **artifacts** during the image build process. Artifacts are packages containing PowerShell scripts and installers; blob-backed packages must be available to the build VM.

**📚 [Understanding Artifacts](artifacts-guide.md)**

**Example artifacts included:**

- Windows Updates and optimizations
- FSLogix installation
- Microsoft 365 Apps installation
- Microsoft Teams installation
- OneDrive installation
- Custom software packages

**📝 [Creating Custom Artifacts](artifacts-guide.md#creating-custom-artifact-packages)**

### Required - Parameter Files

Export the working parameter file from the Template Spec UI and store it under
`customer/parameters/imageBuild/`. Remove the generated `timeStamp` parameter before reuse.

> **Fallback:** If the Template Spec UI is unavailable, copy a sample from
> `deployments/imageBuild/parameters/` to `customer/parameters/imageBuild/` before editing it. Never
> edit shared samples directly because repository updates overwrite them. See
> [troubleshooting](troubleshooting.md#editing-customer-examples-instead-of-customer--changes-missing-or-overwritten).

**One parameter file is required per image build:**

- **`<prefix>.imageBuild.parameters.json`** - Contains the complete image build configuration including compute gallery reference, artifacts location, source image details, and customizations

**Example structure:**

```text
customer/parameters/imageBuild/
├── demo.imageBuild.parameters.json
├── dev.imageBuild.parameters.json
└── prod.imageBuild.parameters.json
```

**Prefix naming:** The `<prefix>` allows you to maintain multiple image build configurations (e.g., `demo`, `dev`, `prod`). For the helper script, supply the full filename prefix before `.parameters.json`, such as `demo.imageBuild`.

---

### Required - Network Connectivity

The image build VMs make direct calls to the **Azure Resource Manager (ARM) API** during the build process. The orchestration VM uses Run Commands and a system-assigned managed identity to call ARM for VM generalization, restart, and cleanup operations. These calls originate from the image build subnet.

**Required outbound access from the image build subnet:**

| Service Tag | Port | Protocol | Purpose |
| --- | --- | --- | --- |
| `AzureResourceManager` | 443 | HTTPS | VM generalization, restart, and resource cleanup via ARM API |

> **Air-gapped / restricted networks:** If your firewall or NSG blocks outbound internet and you use service tags to limit traffic, ensure the `AzureResourceManager` service tag is allowed outbound on port 443 from the image build subnet. Without this, the Run Command scripts that call ARM (sysprep, restart, generalize) will time out and the build will fail.

📖 **[Azure service tags overview](https://learn.microsoft.com/azure/virtual-network/service-tags-overview)** — explains how to use service tags in NSG rules and Azure Firewall policies.

### Prevent image-builder MDE onboarding

Microsoft recommends that template VMs used for non-persistent VDI cloning are not onboarded to
Microsoft Defender for Endpoint (MDE). An onboarded image can cause deployed session hosts to
inherit the template's `senseGuid` instead of creating the intended non-persistent VDI identity.

First confirm whether the image VM is actually onboarded. Defender for Cloud can discover an Azure
VM and show it in Defender inventory with **Can be onboarded** status before the MDE sensor is
installed or reporting. That discovery record is not proof of onboarding. On the image VM, active
onboarding is indicated by both of these conditions:

```powershell
Get-ItemPropertyValue `
  -Path 'HKLM:\SOFTWARE\Microsoft\Windows Advanced Threat Protection\Status' `
  -Name OnboardingState `
  -ErrorAction SilentlyContinue

Get-Service -Name Sense -ErrorAction SilentlyContinue
```

`OnboardingState` value `1` with a running `Sense` service indicates active MDE onboarding.

Choose the exclusion method that owns onboarding in your environment:

- **Native Defender for Cloud Endpoint protection:** This integration is configured at subscription
  scope and Microsoft does not document a resource-group exclusion for it. For strict separation,
  place the image-build resource group in a dedicated build subscription where **Defender for
  Cloud** > **Environment settings** > **Settings and monitoring** > **Endpoint protection** is
  disabled. Keep workload subscriptions protected.
- **Azure Policy-deployed MDE configuration or extensions:** Exclude the persistent image-build
  resource group from the policy assignment with `notScopes`, or create a documented policy
  exemption on that resource group for only the definitions that deploy MDE. Do not exempt the
  resource group from unrelated security controls in a broader initiative.
- **Intune, Group Policy, Configuration Manager, or another onboarding tool:** Exclude the temporary
  image-builder naming pattern, device group, organizational unit, collection, or equivalent
  targeting rule. Ensure onboarding is targeted to deployed session hosts instead.

The FederalAVD Sysprep script records a warning in `C:\Windows\Logs\Invoke-Sysprep.log` when it
detects active MDE onboarding or retained device identity, but it does not block capture or attempt
tenant-specific offboarding. Review this log after image builds and correct the responsible
onboarding scope before using the image in production.

Windows 11 automatic device encryption can encrypt the operating system volume on an eligible
Trusted Launch build VM while leaving BitLocker protection suspended. Encryption at host does not
disable this guest behavior. At the start of finalization, the Sysprep script records the BitLocker
volume, protection, encryption percentage, method, and protector types. If the operating system
volume is encrypted, it starts decryption and waits up to 60 minutes for `FullyDecrypted` and zero
percent encryption. It verifies that state again immediately before launching Sysprep and fails
rather than capturing an encrypted image.

While Sysprep is running, the script writes a heartbeat every minute with process CPU, thread,
handle, working-set, and Panther-log activity. On success, failure, wait errors, or the 30-minute
timeout, it writes the Sysprep registry state, direct child processes, the complete Sysprep Panther
logs, and the last 500 lines of the general Windows Panther logs to the image-build Run Command
output. Use the heartbeat to distinguish an active process from one whose CPU and logs have stopped
changing, then inspect `setupact.log` and `setuperr.log` for the operation where progress stopped.

References:

- [BitLocker automatic device encryption requirements](https://learn.microsoft.com/windows-hardware/design/device-experiences/oem-bitlocker)
- [Generalize a Windows VM before creating an image](https://learn.microsoft.com/azure/virtual-machines/generalize)
- [Enable Defender for Endpoint integration in Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/enable-defender-for-endpoint)
- [Defender for Endpoint integration architecture](https://learn.microsoft.com/azure/defender-for-cloud/integration-defender-for-endpoint)
- [Azure Policy excluded scopes](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure#excluded-scopes)
- [Azure Policy exemptions](https://learn.microsoft.com/azure/governance/policy/concepts/exemption-structure)
- [Onboard non-persistent VDI devices](https://learn.microsoft.com/defender-endpoint/configure-endpoints-vdi)

---

## Image Build Architecture

### How Image Building Works

```mermaid
graph TD
  A[Template Spec form or parameter file] --> B[Deploy image build template]
  B --> C[Provision build and orchestration VMs]
  C --> D[Run built-in and custom artifact customizations]
  D --> E[Run Windows Update if enabled]
  E --> F[Run VDI customizations and finalize image]
  F --> G[Sysprep and capture to Compute Gallery]
  G --> H[Replicate to target regions]
  H --> I[Ready for host pool deployment]
```

### Build Process Steps

1. **Provision Build Resource Group** - A uniquely-named temporary resource group is created (new RG path) or an existing resource group is used
2. **Provision VMs** - Bicep creates image and orchestration VMs in the build resource group
3. **Execute Customizations** - Built-in customizations and then custom artifacts run via VM Run Commands; each artifact is downloaded as it runs
4. **Apply Updates** - Windows Update runs if enabled, followed by a restart
5. **Finalize Customizations** - VDI customizations run, followed by optional optimization and cleanup
6. **Sysprep** - Image is generalized for deployment
7. **Capture and Distribute** - The image version is captured in Compute Gallery and replicated to target regions
8. **Cleanup** - Cleanup is initiated asynchronously: the temporary resource group is deleted on the new RG path; build resources are removed from the existing RG path.

### Customizations Array

The Template Spec exports customizations in the ARM parameter-file structure. `blobNameOrUri` is
the required artifact blob name or full URI; `arguments`, `successExitCodes`, and `restart` are
optional:

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "customizations": {
      "value": [
        {
          "name": "InstallFsLogix",
          "blobNameOrUri": "FSLogixInstallation.zip",
          "arguments": ""
        },
        {
          "name": "InstallOffice",
          "blobNameOrUri": "Office365Install.zip",
          "arguments": ""
        }
      ]
    }
  }
}
```

The `vdiCustomizations` array uses the same exported parameter-file structure and the same
`blobNameOrUri` field. It does not support the `restart` property:

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "vdiCustomizations": {
      "value": [
        {
          "name": "MonitoringAgent",
          "blobNameOrUri": "MonitoringAgent.zip",
          "arguments": "/quiet MODE=VDI"
        }
      ]
    }
  }
}
```

**Each customization runs as a separate VM Run Command**, executing `Invoke-Customization.ps1` with the specified artifact.

---

## Parameter Configuration

### Image Build Parameters

Key parameters in `<prefix>.imageBuild.parameters.json`:

**Image identity & distribution:**

| Parameter | Description | Example |
| --- | --- | --- |
| **customImageDefinitionName** | Optional name for a new image definition; if empty, the template derives one from publisher, offer, and SKU | `win11-25h2-avd` |
| **imageDefinitionResourceId** | Resource ID of an existing Compute Gallery image definition; omit to create a new definition | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/win11-25h2-avd` |
| **mpPublisher** | Base marketplace image publisher | `MicrosoftWindowsDesktop` |
| **mpOffer** | Base marketplace image offer | `windows-11` |
| **mpSku** | Base marketplace image SKU | `win11-25h2-avd` |
| **imageMajorVersion**, **imageMinorVersion**, **imagePatch** | Set all three to `-1` for automatic timestamp-based versioning; set all three to nonnegative integers for a custom version | `1`, `0`, `0` creates version `1.0.0` |
| **imageVersionExcludeFromLatest** | Exclude the primary gallery version from 'latest'; does not configure regional exclusions | `false` |
| **imageVersionDefaultReplicaCount** | Default number of replicas per image-version region | `1` |
| **imageVersionTargetRegions** | Additional primary-gallery target regions and optional per-region settings; the source/build region is added automatically | `[{"name":"usgovarizona","regionalReplicaCount":1}]` |

> `mpPublisher`/`mpOffer`/`mpSku` are also stamped as `sourceImagePublisher`/`sourceImageOffer`/`sourceImageSku` tags on the resulting Compute Gallery image definition, regardless of any `imageDefinitionPublisher`/`imageDefinitionOffer`/`imageDefinitionSku` override used to customize the definition's `identifier` fields. Downstream tooling (host pool and session host add-on portal forms) reads these tags to default session host licensing (`customImageLicenseType`) and the marketplace image publisher.

**Built-in Microsoft content:**

| Parameter | Description | Example |
| --- | --- | --- |
| **installFsLogix** | Install FSLogix Apps agent | `true` |
| **office365AppsToInstall** | M365 Apps to install; `Outlook` is classic Outlook and `OutlookForWindows` is new Outlook | `["Excel", "Outlook", "PowerPoint", "Word"]` |
| **installOneDrive** | Install OneDrive per-machine (VDI) | `true` |
| **installTeams** | Install New Teams for VDI | `true` |
| **requireTeamsWebRtc** | Require WebRTC optimization for supported Linux thin clients or other approved WebRTC endpoints, independently of cloud | `false` |
| **teamsCloudType** | Teams government cloud variant | `GCCH` (default: `Commercial`) |
| **downloadLatestMicrosoftContent** | Download latest FSLogix/M365/Teams from web instead of storage | `false` |

Teams reuses installed machine-wide WebView2 and x64 VC++ runtimes. Their installer blobs are
not mandatory when the runtime checks pass. Missing required runtimes still fail the build;
optional WebRTC absence warns and continues. Enable **Require Teams WebRTC optimization** for
supported Linux thin clients. See the [runtime baselines and endpoint requirements](../deployments/imageBuild/README.md#requireteamswebrtc).

The portal selects Outlook (Classic) and leaves new Outlook unchecked by default. When
`OutlookForWindows` is not selected, Microsoft 365 Apps setup receives an
`OutlookForWindows` exclusion. The default Appx removal selection also removes
`Microsoft.OutlookForWindows` before Microsoft 365 Apps installation.

**Built-in image customizations:**

| Parameter | Description | Example |
| --- | --- | --- |
| **appsToRemove** | AppX package names to remove | `["Microsoft.BingWeather", "Microsoft.XboxApp"]` |
| **customizations** | Array of artifacts to run during build (supports restarts) | See [Customizations Array](#customizations-array) above |
| **vdiCustomizations** | Artifact array run last before sysprep (no restart; for software that generates unique IDs on first boot) | Same structure as `customizations` |
| **vdiOptimizationProfile** | VDI optimization profile — see subsection below | `NonPersistent-Full` |
| **vdiOptimizationAirGapped** | Apply Windows settings for air-gapped or internet-restricted environments | `true` for air-gapped clouds |
| **cleanupDesktop** | Remove all shortcuts from common desktop | `false` |

**Windows Updates:**

| Parameter | Description | Example |
| --- | --- | --- |
| **installUpdates** | Install Windows Updates during build | `true` |
| **updateService** | Update source: `MU`, `WU`, `WSUS`, `DCAT`, `STORE`, or `OTHER` | `MU` |
| **wsusServer** | WSUS server URL; required when `updateService` is `WSUS` | `https://wsus.example.com:8531` |

**Logging:**

| Parameter | Description | Example |
| --- | --- | --- |
| **collectCustomizationLogs** | Save customization logs to an existing blob storage container | `true` (optional, default: `false`) |
| **logStorageAccountResourceId** | Resource ID of the storage account to receive build logs (deploy imageManagement with `deployBuildLogsStorageAccount = true`) | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Storage/storageAccounts/{name}` |
| **logContainerName** | Blob container name to write logs into | `image-customization-logs` (default) |

### VDI Optimization

The `vdiOptimizationProfile` parameter controls which optimization sections `Optimize-AVDImage.ps1` applies to the image. The `vdiOptimizationAirGapped` parameter operates independently and can be combined with any profile.

| Profile | What it does | When to use |
| --- | --- | --- |
| `NonPersistent-Full` **(default)** | Full VDI optimization: disables services, scheduled tasks, registry policies, autologgers, and optional Windows features with no VDI value. Also locks down all software update channels. | Pooled host pools replaced on a monthly cadence |
| `NonPersistent-UpdatesOnly` | Locks down software update channels only (OS, M365, Teams, OneDrive, Edge, WebView2, Store). Skips all other service/task/registry changes. | When you manage other VDI hardening via a separate tool (e.g., LGPO, CIS tooling) |
| `Persistent` | Full optimization minus update-channel lockdown. Update channels remain intact for SCCM/Intune. | Personal (persistent) host pools |
| `None` | No optimization applied. Only `vdiOptimizationAirGapped` takes effect. | When optimization is handled entirely outside this template |

**`vdiOptimizationAirGapped`:** When `true`, disables Windows components that make outbound calls to Microsoft cloud services: SmartScreen (Explorer + Edge), Defender cloud protection (MAPS/BAFS), online font providers, Teredo IPv6, WER uploads, DiagTrack telemetry, OneSettings downloads, cross-device clipboard, News and Interests widgets, settings sync, activity history uploads, and the Connected Devices Platform (CDP). Recommended for air-gapped or proxy-only government deployments. Applies regardless of the selected profile.

This option applies a targeted subset of Microsoft's [Manage connections from Windows operating system components to Microsoft services](https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services) guidance, not the complete Windows Restricted Traffic Limited Functionality Baseline. It intentionally leaves Network Connection Status Indicator (NCSI) configuration unchanged because disabling passive polling can break Windows network-awareness APIs. Enforce complete outbound restrictions with network-layer controls; this image option reduces unnecessary operating-system calls but is not an outbound firewall.

> For the full list of settings, deliberate deviations from the Microsoft VDI guide, and rationale, see [`Optimize-AVDImage.ps1`](../deployments/imageBuild/scripts/README.md#optimize-avdimageps1).

Ref: [Optimizing Windows configuration for VDI desktops](https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/remote-desktop-services-vdi-optimize-configuration)

### OneDrive, FSLogix, and Storage Sense

The optimization profile describes how the session-host operating system is serviced. It does not
install OneDrive, enable Known Folder Move (KFM), or configure FSLogix. Treat these as related but
separate choices:

- Set `installOneDrive` to `true` to install OneDrive per-machine. Per-machine installation is
  required for supported OneDrive use on nonpersistent virtual desktops.
- Use the
  [Configure-OneDrivePolicy example](../customer-examples/artifacts/Configure-OneDrivePolicy/README.md)
  after OneDrive installation to enable silent account configuration, Files On-Demand, silent KFM,
  prevention of KFM opt-out, and configurable low-free-space warning and download-blocking
  thresholds. Copy the example to `customer/artifacts/` before customization.
- Use the latest FSLogix release for nonpersistent OneDrive deployments. A Profile Container is
  the recommended default when the complete Windows profile and Microsoft 365 state should roam.
  Do not allow the same user's container to be used concurrently by multiple sessions.
- Ensure the session hosts can reach the required OneDrive and Microsoft 365 endpoints. KFM and
  Files On-Demand are not offline or air-gapped data services; an online-only file needs cloud
  connectivity when it is opened.

| Host-pool scenario | Recommended configuration |
| --- | --- |
| **Pooled, image-managed** | `NonPersistent-Full`; per-machine OneDrive; current FSLogix Profile Container; Files On-Demand enabled; KFM where OneDrive endpoints and licensing are available. Storage Sense runs daily and dehydrates eligible cloud content after 30 days. |
| **Pooled with external hardening** | `NonPersistent-UpdatesOnly`; apply equivalent profile, OneDrive, Storage Sense, and FSLogix settings in the external management baseline. |
| **Personal, persistent** | `Persistent`; per-machine OneDrive; KFM and Files On-Demand recommended based on organizational data policy. Storage Sense runs monthly and dehydrates eligible cloud content after 30 days. FSLogix remains optional based on the profile architecture. |
| **RemoteApp** | Test the complete published-app sign-in and sign-out flow. Use the KFM artifact's `-RemoteAppShell Enabled` when OneDrive must remain active with RemoteApp sessions. |
| **Air-gapped or disconnected** | Do not configure KFM or rely on online-only files unless all required OneDrive endpoints are reachable through the approved network path. Pre-stage the OneDrive installer only when the service itself will be reachable at runtime. |

#### How Profile Space Is Reclaimed

The default OneDrive sync root is under `%UserProfile%`. With an FSLogix Profile Container, the
OneDrive placeholders, metadata, cache, and hydrated file content therefore occupy space inside
the VHDX. OneDrive content is not automatically stored outside the profile container.

1. Files On-Demand makes new synchronized files online-only by default and downloads content when
  a user opens it.
2. Storage Sense returns eligible cloud-backed content that has not been opened for 30 days to
  online-only state. It also cleans eligible temporary files and Recycle Bin content. It does not
  delete Downloads content in this solution.
3. Dehydration creates free space inside the container, but does not shrink the physical VHDX.
4. FSLogix evaluates a dynamically expanding container for VHD disk compaction at sign-out and can
  reclaim the physical space when its compaction threshold is met. The Optimize Drives service
  (`defragsvc`) must remain Manual or Automatic for this evaluation, so the image optimizer sets
  it to Manual rather than disabling it.

Storage Sense can make infrequently used content require a new download. Validate the 30-day
threshold against offline-access requirements, network capacity, profile-container size, and user
sign-out times. Size storage for actual hydrated content and application data rather than assuming
Files On-Demand keeps profile containers small.

#### KFM Rollout Checklist

Before enabling silent KFM broadly:

1. Verify OneDrive licensing, user provisioning, Microsoft Entra device join, and required endpoint
  connectivity. Silent account configuration relies on a Microsoft Entra credential available to
  the user session.
2. Resolve existing Windows Folder Redirection and KFM mappings to other Microsoft 365 tenants.
3. Pilot with representative users and data sets, then stage the deployment to control initial
  upload traffic. Microsoft recommends pairing silent KFM with the prompt policy so users can
  remediate silent-move failures.
4. Confirm Desktop, Documents, and Pictures complete synchronization before relying on image or
  profile replacement. Discarding a nonpersistent local profile can lose unsynchronized local
  changes even though content already synchronized to OneDrive remains in the service.
5. Monitor OneDrive sync health, FSLogix attach/compact events, VHDX growth, and sign-out duration.

References:

- [Use the OneDrive sync app on virtual desktops](https://learn.microsoft.com/en-us/sharepoint/sync-vdi-support)
- [Redirect and move Windows known folders to OneDrive](https://learn.microsoft.com/en-us/sharepoint/redirect-known-folders)
- [Use OneDrive policies to control sync settings](https://learn.microsoft.com/en-us/sharepoint/use-group-policy)
- [Configure Storage Sense](https://learn.microsoft.com/en-us/windows/configuration/storage/storage-sense)
- [FSLogix VHD disk compaction](https://learn.microsoft.com/en-us/fslogix/concepts-vhd-disk-compaction)

### CMK Encryption Reference

Gallery image version encryption can use platform-managed keys, customer-managed keys, or platform-managed and customer-managed keys (double encryption). The Template Spec form selects one encryption type and filters every regional DES picker to Disk Encryption Sets whose immutable `properties.encryptionType` exactly matches it. Deploy imageManagement with the corresponding key-management option to create a matching DES for each target region. A DES is regional, and Azure requires it to be in the same subscription as the image. Pass the source/build region's DES through `diskEncryptionSetResourceId`; put each additional primary-gallery region's DES in its corresponding `imageVersionTargetRegions` object. When using a remote Compute Gallery, continue to pass its matching DES through `remoteDiskEncryptionSetResourceId`.

| Parameter | Description | Example |
| --- | --- | --- |
| **diskEncryptionSetResourceId** | Resource ID of the standard DES for the image-version source/build region. Leave empty for platform-managed key encryption. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/diskEncryptionSets/{des}` |
| **imageVersionTargetRegions[].diskEncryptionSetResourceId** | Resource ID of the matching standard DES for an additional primary-gallery target region. | `/subscriptions/{sub}/resourceGroups/{regional-rg}/providers/Microsoft.Compute/diskEncryptionSets/{regional-des}` |
| **remoteDiskEncryptionSetResourceId** | Resource ID of a standard DES in the remote Compute Gallery region. Required by the form when remote Gallery CMK is enabled. | `/subscriptions/{sub}/resourceGroups/{remote-rg}/providers/Microsoft.Compute/diskEncryptionSets/{remote-des}` |
| **confidentialVMDiskEncryptionSetResourceId** | Resource ID of the Confidential VM DES for the source/build region when guest-state encryption uses CMK. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/diskEncryptionSets/{cvm-des}` |
| **imageVersionTargetRegions[].confidentialVMDiskEncryptionSetResourceId** | Resource ID of the matching Confidential VM DES for an additional target region. | `/subscriptions/{sub}/resourceGroups/{regional-rg}/providers/Microsoft.Compute/diskEncryptionSets/{regional-cvm-des}` |
| **remoteConfidentialVMDiskEncryptionSetResourceId** | Resource ID of the remote-region Confidential VM DES when a remote Gallery is configured and guest-state encryption uses CMK. | `/subscriptions/{sub}/resourceGroups/{remote-rg}/providers/Microsoft.Compute/diskEncryptionSets/{remote-cvm-des}` |

The primary and remote galleries have independent target lists. Selecting a remote gallery does not add a replica of the primary gallery version in the remote region. The deployment performs a second capture from the same generalized build source because Azure does not support using a CMK-encrypted Compute Gallery image version as another image version's source. The remote gallery version therefore includes the required source/build-region target plus the remote-region target, with each target using its regional DES.

> **Parameter model:** `imageVersionDefaultReplicaCount`,
> `imageVersionDefaultStorageAccountType`, and `imageVersionExcludeFromLatest` map to Azure's
> publishing-profile defaults. The source/build region is added to Azure's target list automatically.
> `imageVersionTargetRegions` contains regional overrides and additional persistent primary-gallery
> replicas. To create a primary-gallery replica in the remote region, include that region explicitly
> in `imageVersionTargetRegions`. The remote gallery selection controls only the separate
> disaster-recovery gallery copy.

Image Build omits `excludeFromLatest` from all target-region objects, including remote-gallery
replicas. Use `imageVersionExcludeFromLatest` for the primary version and
`remoteImageVersionExcludeFromLatest` for the remote version. Remove legacy
`imageVersionTargetRegions[].excludeFromLatest` inputs; they are no longer accepted. Existing gallery
versions may still have regional exclusions that must be inspected and corrected separately.
See the [publishing parameter contract](../deployments/imageBuild/README.md#imageversiontargetregions)
for migration details.

### Image Management Resource References

These parameters reference Image Management outputs and belong in the same `<prefix>.imageBuild.parameters.json` file:

| Parameter | Description | Example |
| --- | --- | --- |
| **computeGalleryResourceId** | Resource ID of the Azure Compute Gallery | `/subscriptions/{sub-id}/resourceGroups/{rg-name}/providers/Microsoft.Compute/galleries/{gallery-name}` |
| **artifactsContainerUri** | URI of the blob container with artifacts | `https://{storage-account}.blob.core.usgovcloudapi.net/artifacts` |
| **userAssignedIdentityResourceId** | Managed identity to attach to the build VMs. **Required when using an existing resource group** — must be pre-granted **Contributor** on the build RG, **Storage Blob Data Reader** on artifacts storage (if enabled), and **Storage Blob Data Contributor** on log storage (if enabled). This deployment grants no roles on the existing RG path — use imageManagement to pre-stage the identity. Optional when creating a new resource group (the orchestration VM uses its system-assigned identity; the image VM runs without a UAI unless storage features are enabled). | `/subscriptions/{sub-id}/resourceGroups/{rg-name}/providers/Microsoft.ManagedIdentity/userAssignedIdentities/{identity-name}` |

### Automatic Image Versioning

The image build process generates an automatic timestamp-based version unless all three numeric
version parameters are explicitly set:

#### How Automatic Versioning Works

- Leave `imageMajorVersion`, `imageMinorVersion`, and `imagePatch` at their default value of `-1` to generate a version automatically
- Version format: `YYYY.MMDD.HHMM` (e.g., `2026.0210.1435` for February 10, 2026 at 2:35 PM)
- Each build gets a unique, sortable version number based on build time
- Versions are chronologically sortable in the Compute Gallery

#### Automatic Versioning Benefits

- ✅ No manual version management required
- ✅ Multiple builds per day automatically get unique versions
- ✅ Build time is captured in the version number
- ✅ Easy to identify when an image was built

#### Custom Versioning

- Set `imageMajorVersion`, `imageMinorVersion`, and `imagePatch` to nonnegative integers (for example, `1`, `0`, and `0` for version `1.0.0`) to use a custom version
- Useful for release milestones or semantic versioning requirements

#### Note About the `timeStamp` Parameter

- The Bicep template uses a `timeStamp` parameter to generate automatic versions
- This parameter has a default value of `utcNow()` and should **never be included in parameter files**
- When downloading parameters from Template Spec UI, remove the `timeStamp` parameter
- Each deployment automatically generates a fresh timestamp for unique versioning

---

## Building Custom Images

### Method 1: Template Spec Portal Form (First Deployment)

Use the Template Spec portal form for the first deployment so the guided selections and validation
produce a working image-build parameter file:

```powershell
.\tools\New-TemplateSpecs.ps1 `
  -Location '<region>' `
  -createSharedServices $false `
  -createNetwork $false `
  -createImageManagement $false `
  -createCustomImage $true `
  -createHostPool $false `
  -createAutomatedHostPool $false `
  -CreateAddOns $false
```

In the Azure portal, open **Template Specs**, select **AVD Custom Image**, and choose **Deploy**.
On **Review + create**, select **Create**. After the deployment is submitted, select **Download
template and parameters** and store the working parameter file under
`customer\parameters\imageBuild\` for subsequent builds. Remove the generated `timeStamp` parameter
before reusing the file.

### Method 2: Azure Portal Blue Button (Alternative)

**Best for:** Portal deployment when publishing a Template Spec is not practical

Click the button for your target cloud to open the deployment UI in Azure Portal:

[![Deploy to Azure](images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FimageBuild.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FuiFormDefinition.json) [![Deploy to Azure Gov](images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FimageBuild.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2FimageBuild%2FuiFormDefinition.json)

**⚠️ Note:** Blue Button is unavailable in air-gapped clouds. Use the Template Spec method above.

### Method 3: Using the PowerShell Helper Script

**Best for:** Repeatable builds using a parameter file exported from the Template Spec UI

The `deployments/Invoke-ImageBuilds.ps1` script automates the image build deployment process. It resolves its template and default customer paths relative to the script, so it can run from any working directory. Run the examples below from the repository root.

#### Basic Usage

```powershell
# Connect to Azure
Connect-AzAccount -Environment AzureUSGovernment
Set-AzContext -Subscription "your-subscription-id"

# Build image using demo parameter files
.\deployments\Invoke-ImageBuilds.ps1 -Location "usgovvirginia" -ParameterFilePrefixes @('demo.imageBuild')
```

#### Multiple Builds

Build multiple images simultaneously:

```powershell
.\deployments\Invoke-ImageBuilds.ps1 -Location "usgovvirginia" -ParameterFilePrefixes @('dev.imageBuild', 'test.imageBuild', 'prod.imageBuild')
```

The parameter files can reuse the same `customizations[].name` and `vdiCustomizations[].name`
values. Each customizer's nested ARM deployment name uses the format `<customizer-name>-<hash>`,
for example `windows-11-rsat-k3m6p2n8q4r7s` (illustrative hash). The 13-character hash includes the
resource group, build VM, customization phase, batch, and full customizer name, so simultaneous
builds in the same pre-staged build resource group do not share those deployment records. The
`custom` or `vdi` context is included in the hash rather than appended as a suffix. Only the
readable prefix is truncated to 50 characters to keep deployment names within Azure's
64-character limit.

Use distinct parameter-file prefixes for concurrent launches. When reusing exported parameter
files, remove a fixed `timeStamp` so each build receives a fresh value. Builds publishing to the
same gallery image definition must also use distinct image version numbers; customizer-name
isolation does not prevent two builds from trying to publish the same image version.

#### Script Parameters

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| **Location** | String | Yes | Subscription deployment location; build compute uses the subnet's region |
| **ParameterFilePrefixes** | Array | No | Parameter file names without `.parameters.json`; defaults to an empty array, so supply at least one build to process |
| **CustomerRootPath** | String | No | Customer root directory; defaults to the repository's `customer` directory |

Select the target subscription in the current Azure context before running the script. It checks the customer directory first, then `deployments/imageBuild/parameters/` for each supplied name.

### Method 4: Manual Deployment with Azure CLI or PowerShell

**Best for:** CI/CD pipelines and advanced automation

Deploy using Azure CLI or PowerShell directly:

#### Azure PowerShell

```powershell
New-AzSubscriptionDeployment `
    -Location "usgovvirginia" `
    -TemplateFile "deployments\imageBuild\imageBuild.json" `
    -TemplateParameterFile "customer\parameters\imageBuild\demo.imageBuild.parameters.json" `
    -Name "avd-image-build-$(Get-Date -Format 'yyyyMMddHHmm')"
```

#### Azure CLI

Run from the repository root.

```bash
az deployment sub create \
    --location usgovvirginia \
    --template-file deployments/imageBuild/imageBuild.json \
    --parameters @customer/parameters/imageBuild/demo.imageBuild.parameters.json \
    --name "avd-image-build-$(date +%Y%m%d%H%M)"
```

---

## Monitoring Image Builds

### Deployment Status

Monitor the deployment in Azure Portal:

1. Navigate to **Subscriptions** > **Deployments**
2. Find your deployment (e.g., `avd-image-build-202602091530`)
3. Check deployment status and any errors

### Build VM Status

Check the build VM and its Run Command executions:

1. Navigate to the image build resource group (`<build-resource-group>`)
2. Find the image build VM (`<build-vm-name>`)
3. View **Run Commands** to see execution progress
4. Check Run Command output logs for detailed artifact execution results

### Customization Logs in Blob Storage

The image build solution includes an optional feature to automatically save all customization logs to an existing Azure Blob Storage account. This is controlled by the `collectCustomizationLogs` parameter (or the "Collect customization logs in a storage container" checkbox in the Azure Portal UI).

**Prerequisites:**

Before enabling log collection, deploy the imageManagement solution with `deployBuildLogsStorageAccount = true`. This creates a dedicated storage account and container in the imageManagement resource group for build logs. The imageManagement UAI is automatically granted **Storage Blob Data Contributor** access to it.

**When enabled:**

- All Run Command output and error logs are uploaded to the specified blob container
- The `logStorageAccountResourceId` and `logContainerName` parameters (or Portal selectors) identify where logs are written
- The `userAssignedIdentityResourceId` must reference an identity with **Storage Blob Data Contributor** on the log storage account — this role must be pre-granted (the imageManagement deployment grants it automatically when `deployBuildLogsStorageAccount = true`)
- Logs from the imageManagement-deployed storage account are automatically retained per the lifecycle policy configured there

**Log File Naming Convention:**

- Custom artifacts: `{vm-name}-{artifact-name}-output-{timestamp}.log` and `{vm-name}-{artifact-name}-error-{timestamp}.log`
- Built-in customizations:
  - `{vm-name}-Remove-AppxPackages-output-{timestamp}.log`
  - `{vm-name}-FSLogix-output-{timestamp}.log`
  - `{vm-name}-Office-output-{timestamp}.log`
  - `{vm-name}-OneDrive-output-{timestamp}.log`
  - `{vm-name}-Teams-output-{timestamp}.log`

**To access logs:**

1. Navigate to the imageManagement resource group
2. Find the logs storage account
3. Open **Storage Browser** > **Blob containers** > your container (default: `image-customization-logs`)
4. Download or view log files directly in the portal

### Build Timeline

Typical build duration: **45-90 minutes** depending on:

- Number of customizations
- Software installation complexity
- Windows Update installation (if enabled)
- Network speed for downloads

---

## Troubleshooting

### Common Issues

#### Issue: Build Fails During Artifact Execution

**Symptoms**: Build fails with error during customization step

**Solutions**:

- Check artifact PowerShell script for errors
- Verify blob storage access (managed identity permissions)
- Review Run Command output logs on the build VM
- Test artifact locally on a test VM first

#### Issue: Windows Updates Timeout

**Symptoms**: Build fails during Windows Update phase

**Solutions**:

- Reduce Windows Update categories
- Use a more recent base image (fewer updates needed)
- Set `installUpdates = false` and manage updates separately

#### Issue: Image Not Available in Target Region

**Symptoms**: Image build succeeds but not visible in host pool region

**Solutions**:

- Check `imageVersionTargetRegions` includes the target region
- Wait for replication to complete (check Compute Gallery)
- Verify replica count is sufficient

#### Issue: Access Denied to Artifacts

**Symptoms**: Build fails with 403/401 errors downloading artifacts

**Solutions**:

- Verify managed identity has **Storage Blob Data Reader** role
- Check storage account firewall rules allow Azure services
- Ensure artifact container name matches parameter

### Getting Detailed Logs

#### Option 1: Blob Storage Logs (Recommended)

If you enabled the `collectCustomizationLogs` parameter during deployment, logs are written to the existing storage account you specified:

```powershell
# Get the log storage account (the one you specified as logStorageAccountResourceId)
$logStorageAccountId = "/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Storage/storageAccounts/{name}"
$parts = $logStorageAccountId.Split('/')
$storageAccount = Get-AzStorageAccount -ResourceGroupName $parts[4] -Name $parts[8]
$ctx = $storageAccount.Context

# List all logs in the container (default container name: image-customization-logs)
Get-AzStorageBlob -Container "image-customization-logs" -Context $ctx | Select-Object Name, LastModified, Length

# Download a specific log
Get-AzStorageBlob -Container "image-customization-logs" -Blob "<build-vm-name>-Install-MyApp-output-<timestamp>.log" -Context $ctx | Get-AzStorageBlobContent -Destination "."

# View log content directly
$blob = Get-AzStorageBlob -Container "image-customization-logs" -Blob "<build-vm-name>-FSLogix-<timestamp>.log" -Context $ctx
$blob.ICloudBlob.DownloadText()
```

#### Option 2: Build VM Run Command Logs

```powershell
# View Run Commands on the build VM
$buildRg = "<build-resource-group>"
$buildVm = Get-AzVM -ResourceGroupName $buildRg -Name "<build-vm-name>"

# Get Run Command execution results
Get-AzVMRunCommand -ResourceGroupName $buildRg -VMName $buildVm.Name
```

**Artifacts Storage Account Logs:**

- Enable diagnostic logs on the artifacts storage account
- Check for blob download activity
- Verify managed identity access attempts

---

## Best Practices

### Image Management

1. **Version Control** - Use semantic versioning (e.g., 1.0.0, 1.1.0, 2.0.0)
2. **Testing** - Test new images in dev/test before production
3. **Documentation** - Document changes in each image version
4. **Retention** - Keep previous image versions for rollback capability
5. **Automation** - Use CI/CD pipelines to automate builds on artifact changes

### Artifact Organization

1. **Modular Artifacts** - Keep artifacts focused on single tasks
2. **Idempotency** - Ensure artifacts can run multiple times safely
3. **Error Handling** - Include proper error handling in PowerShell scripts
4. **Logging** - Write detailed logs for troubleshooting
5. **Dependencies** - Document artifact dependencies and execution order

### Security

1. **Managed Identities** - Use managed identities instead of storage account keys
2. **Private Endpoints** - Enable private endpoints for storage accounts
3. **Least Privilege** - Grant minimal RBAC permissions required
4. **Secure Artifacts** - Store software installers securely in blob storage
5. **Compliance** - Bake compliance requirements into base image

### Performance

1. **Base Image Selection** - Choose the most recent base image to minimize updates
2. **Parallel Builds** - Build multiple images simultaneously if needed
3. **Regional Proximity** - Build in the same region as artifact storage
4. **Artifact Size** - Minimize artifact package sizes for faster downloads
5. **Update Strategy** - Balance update frequency with build time

---

## Using Custom Images

### In Host Pool Deployments

Once the image build completes and replicates to your target region, reference it in host pool deployments:

Set the host-pool `customImageResourceId` parameter to a Compute Gallery image-version resource ID;
the parameter-file contract is not an `imageReference` object or a bare image-definition ID.
Repository parameter examples use the image definition's `/versions/latest` alias, and a specific
version ID is also supported:

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "customImageResourceId": {
      "value": "/subscriptions/<subscription-id>/resourceGroups/<gallery-resource-group>/providers/Microsoft.Compute/galleries/<gallery-name>/images/win11-25h2-avd/versions/latest"
    }
  }
}
```

To pin deployments to a specific image version, use its version number instead of `latest`:

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2015-01-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "customImageResourceId": {
      "value": "/subscriptions/<subscription-id>/resourceGroups/<gallery-resource-group>/providers/Microsoft.Compute/galleries/<gallery-name>/images/win11-25h2-avd/versions/1.0.0"
    }
  }
}
```

**Portal form discrepancy:** The current host-pool form lists image definitions and maps the
selected definition ID directly to `customImageResourceId`, without adding a version segment. That
does not match the image-version parameter contract above. Use a valid version ID in the parameter
file; the form mapping needs separate correction and validation.

### With Session Host Replacer

The Session Host Replacer add-on detects eligible image versions and replaces standard-management
session hosts in bounded batches. Readiness and capacity gates protect the rollout; pilot
acceptance testing and appropriate session-grace settings remain operator responsibilities.

**[Session Host Replacer Design Overview](session-host-replacer.md)**

---

## Next Steps

- **[Deploy Host Pool](hostpool-deployment.md)** - Deploy AVD host pool using your custom image
- **[Create Custom Artifacts](artifacts-guide.md#creating-custom-artifact-packages)** - Build your own software packages
- **[Session Host Replacer](../deployments/add-ons/sessionHostReplacer/README.md)** - Automate host replacements on image updates

---

## Related Documentation

- 📦 [Artifacts & Image Management Guide](artifacts-guide.md)
- 🔧 [Update-ImageArtifacts Script](update-image-artifacts.md)
- 🏢 [Host Pool Deployment Guide](hostpool-deployment.md)
- 📖 [Quick Start Guide](quick-start.md)
- ⚙️ [Parameters Reference](parameters.md)
