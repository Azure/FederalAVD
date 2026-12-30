[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference**\
Reference pages: **Parameters** · [VDI optimization](reference-vdi-optimization.md)

# Image Build reference

The subscription-scoped `deployments/imageBuild/imageBuild.bicep` builds and publishes a Compute Gallery image. These tables describe its parameter-file interface; the Portal form can impose additional constraints.

## Parameters

### Deployment and source

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `timeStamp` | string | `utcNow('yyyyMMddHHmmss')` | Deployment-time expression | Suffix for deployment names. Remove the exported value before another build. |
| `location` | string | Deployment location | Azure region | Subscription deployment location; compute uses the subnet region. |
| `deploymentPrefix` | string | `''` | Maximum 6 characters | Prefix for deployment names. |
| `computeGalleryResourceId` | string | Required | Resource ID | Existing Compute Gallery. |
| `subnetResourceId` | string | Required | Resource ID | Subnet for the build VM. |
| `customSourceImageResourceId` | string | `''` | Gallery definition or version ID | Optional source image; otherwise use the Marketplace inputs. |
| `mpPublisher` | string | Required | Marketplace publisher | Publisher of the base image. |
| `mpOffer` | string | Required | Marketplace offer | Offer of the base image. |
| `mpSku` | string | Required | Marketplace SKU | SKU of the base image. |
| `imageBuildResourceGroupId` | string | `''` | Resource group ID | Existing build workspace; empty creates a temporary resource group. |
| `customBuildResourceGroupName` | string | `''` | Maximum 68 characters | Temporary build resource group base name; a unique build suffix is appended. |
| `artifactsContainerUri` | string | `''` | Blob container URI | Container holding scripts, installers and other artifacts. |
| `userAssignedIdentityResourceId` | string | `''` | Managed identity resource ID | Identity used for artifact access and other selected build operations. |

`mpPublisher`, `mpOffer`, and `mpSku` are required template inputs even when selecting a custom source. The form defaults to `MicrosoftWindowsDesktop`, `windows-11`, and `win11-25h2-avd`. New definitions retain the source publisher, offer, and SKU in tags used by host-pool forms. See [source choices](plan.md#base-image-and-gallery-version).

For an existing build resource group, pre-grant the managed identity Contributor on the group. Grant Storage Blob Data Reader on artifact storage and Storage Blob Data Contributor on log storage when those features are used. See [resource-group paths and permissions](plan.md#resource-group-paths-and-permissions).

### Build VM and credentials

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `virtualMachineAdminUserName` | secure string | Generated | Nonempty without a vault | Local administrator for both build VMs. |
| `virtualMachineAdminPassword` | secure string | Generated | Nonempty without a vault | Local administrator password for both build VMs. |
| `existingCredentialsKeyVaultResourceId` | string | `''` | Key Vault resource ID | Vault containing both build VM credential secrets; takes precedence. |
| `vmSize` | string | `Standard_D4as_v6` | Minimum length 1 | Size of the image and orchestration VMs. |
| `diskSizeGB` | int | `0` | `0`, `128`, `256`, `512`, `1024`, `2048` | Image VM OS disk size; `0` uses the image size. |
| `encryptionAtHost` | bool | `true` | `true`, `false` | Enable encryption at host for the VMs. |

### Build VM credentials

`virtualMachineAdminUserName` and `virtualMachineAdminPassword` are secure strings used by
both build VMs and by Sysprep on the image VM. When omitted, each parameter generates a new
value for the deployment. A generated username is 20 characters, and the password uses a
complexity prefix and a new GUID. These generated values are not stored for later retrieval.
Explicitly empty values without a vault are rejected. Set both through a secure deployment
mechanism, or set `existingCredentialsKeyVaultResourceId` to a vault containing
`VirtualMachineAdminUserName` and `VirtualMachineAdminPassword`. A nonempty vault ID takes
precedence over the parameter values. The portal form requires manual entries or a vault.
Avoid storing credentials as plaintext in parameter files or source control. For vault
permissions, see [Use Azure Key Vault to pass a secret as a parameter](https://learn.microsoft.com/azure/azure-resource-manager/bicep/key-vault-parameter).

The Portal VM-size selector filters for four-vCPU, x64, Generation 2 SKUs with the selected security, controller, hibernation and networking capabilities. An empty list requires different features or region, or a compatible parameter-file size. The Bicep parameter does not enforce four CPUs. Existing definitions use their stored features. Validate quota, availability, OS support, and capture separately.

### Microsoft content and customizations

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `appsToRemove` | string array | `[]` | AppX package names | Packages to remove. |
| `downloadLatestMicrosoftContent` | bool | `false` | `true`, `false` | Download supported Microsoft content from the web instead of staged storage. |
| `installFsLogix` | bool | `false` | `true`, `false` | Install FSLogix. |
| `office365AppsToInstall` | string array | `[]` | App names | Microsoft 365 Apps; `Outlook` is classic and `OutlookForWindows` is new Outlook. |
| `installOneDrive` | bool | `false` | `true`, `false` | Install OneDrive per machine. |
| `installTeams` | bool | `false` | `true`, `false` | Install Teams. |
| `requireTeamsWebRtc` | bool | `false` | `true`, `false` | Require WebRTC optimization for supported endpoints. |
| `teamsCloudType` | string | `Commercial` | `Commercial`, `GCC`, `GCCH`, `DoD`, `GovSecret`, `GovTopSecret`, `Gallatin` | Teams cloud variant. |
| `customizations` | object array | `[]` | Name and blob name or URI required; optional arguments, success codes, restart | Run after Microsoft content and before Windows Update. |
| `vdiCustomizations` | object array | `[]` | Name and blob name or URI required; optional arguments and success codes; no restart | Run after Windows Update and before optimization and cleanup. |
| `cleanupDesktop` | bool | `false` | `true`, `false` | Remove common desktop shortcuts. |

The form defaults to Access, Excel, OneNote, Outlook Classic, PowerPoint and Word, and also offers Project, Publisher, SkypeForBusiness and Visio. It does not offer `OutlookForWindows`; specify that value through a parameter file for new Outlook. The form outputs an empty app list for Microsoft 365 source SKUs and selects `Microsoft.OutlookForWindows` for AppX removal by default.

The form defaults `installOneDrive` and `installTeams` to true where shown, while the template defaults both to false. Its download choice defaults to No with artifact storage enabled and Yes without it; the template default is false. Use approved staging in restricted networks. See [customizations](plan.md#customizations-array) for ordering and argument handling.

#### `requireTeamsWebRtc`

- **Type:** Boolean
- **Default:** `false`
- **Description:** Require the WebRTC Redirector Service for supported Linux thin clients or
  other approved WebRTC endpoints. Enable **Require Teams WebRTC optimization** in the Template
  Spec form, then export its parameter file for subsequent PowerShell or CI/CD deployments.
  This requirement depends on client endpoints, not the Azure cloud or whether it is air-gapped.

Teams requires machine-wide WebView2 and the x64 VC++ 14.x runtime. WebRTC is required only
when `requireTeamsWebRtc` is `true`. For disconnected builds, stage an approved
`WebView2.exe` standalone installer. VC++ and WebRTC installers are bundled; you can stage
approved replacements. See [bundled Teams prerequisites](../image-management/reference-artifact-authoring.md#bundled-teams-prerequisites).

| Component | What the image build does |
| --- | --- |
| WebView2 | Attempts installation even when present. Its EXE file version is not used as the runtime version. |
| VC++ | Installs a newer package; skips an equal or older version. |
| WebRTC | Installs a newer MSI; skips an equal or older version. No fixed minimum version is imposed. |

If a required component is missing and cannot be installed or detected, the build fails.
If an update fails but the component remains detected, the build logs a warning and continues.
Missing or failed optional WebRTC also warns and continues. Teams bootstrapper and MSIX download
or installation failures stop the build.

Check `C:\Windows\Logs\Install-Teams.log` for detected versions and warnings. If the VC++ or
WebRTC installer version cannot be read, the build skips its update when the component is already
present to avoid a downgrade. If the component is missing, installation is still attempted.
Windows Installer ignores the fourth WebRTC version field for upgrades, so a change only in that
field may not take effect. Check the logged version after installation.

Detection checks registration, not whether the image is current or the endpoint is compatible.
WebView2 must report a valid version above `0.0.0.0`; VC++ must report `Installed = 1` and a valid
14.x version. Successful installer code `3010` is accepted; the existing post-Microsoft-software
restart handles the pending restart. Validate endpoint support and service approved updates
separately.

Microsoft's
[AVD prerequisites](https://learn.microsoft.com/en-us/azure/virtual-desktop/teams-on-avd#prerequisites),
[VDI endpoint requirements](https://learn.microsoft.com/en-us/microsoftteams/teams-client-vdi-requirements-deploy),
[WebView2 detection](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/distribution#detect-if-a-webview2-runtime-is-already-installed),
[VC++ version guidance](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist),
[WebRTC release notes](https://learn.microsoft.com/en-us/azure/virtual-desktop/whats-new-webrtc),
and [Windows Installer version guidance](https://learn.microsoft.com/en-us/windows/win32/msi/productversion)
provide upstream requirements and version details.

#### `teamsCloudType`

- **Type:** String
- **Default:** `Commercial`
- **Allowed Values:** `Commercial`, `GCC`, `GCCH`, `DoD`, `GovSecret`, `GovTopSecret`, `Gallatin`

### VDI optimization

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `vdiOptimizationProfile` | string | `None` | `None`, `NonPersistent`, `NonPersistent-Full`, `Persistent` | Select lifecycle optimization. |
| `vdiOptimizationAirGapped` | bool | `false` | `true`, `false` | Apply restricted-network settings independently of the profile. |

Image Build offers `NonPersistent`, `Persistent`, and `None` through `vdiOptimizationProfile`; the independent `vdiOptimizationAirGapped` option can add restricted-network settings even with `None`. The optimizer is embedded from `scripts/Optimize-AVDImage.ps1` and runs after image customizations when either option requests work. See the [VDI optimization guide](reference-vdi-optimization.md) for the settings, trade-offs, commands, and verification.

Full profiles obtain Edge and Office policy templates from artifact storage
when configured, otherwise from public Microsoft URLs unless the air-gapped
option is enabled, in which case they are skipped. The configured packages overwrite existing
Edge and Office templates. Stage the native packages for disconnected builds as described in the guide.

### Updates

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `installUpdates` | bool | `false` | `true`, `false` | Install updates during the build. |
| `updateService` | string | `MU` | `MU`, `WSUS` | Update source. |
| `wsusServer` | string | `''` | Server URL | Required when selecting WSUS. |

- **Air-gapped clouds:** When updates are enabled, `MU` is rejected in Azure Government Secret and Top Secret; use `WSUS` with an approved server URL or turn updates off.

### Logging

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `collectCustomizationLogs` | bool | `false` | `true`, `false` | Collect configured Run Command output and policy evidence. |
| `logStorageAccountResourceId` | string | `''` | Storage account resource ID | Existing account for logs; required when collection is enabled. |
| `logContainerName` | string | `image-customization-logs` | Blob container name | Destination container. |

See [customization logs](monitor.md#customization-logs) for required identity access, evidence scope and retention. Image Management can provision log storage.

### Image definition

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `imageDefinitionResourceId` | string | `''` | Resource ID | Existing image definition; empty creates one. |
| `customImageDefinitionName` | string | `''` | Maximum 80 characters | Name for a new definition; empty derives a name. |
| `imageDefinitionPublisher` | string | `''` | Maximum 128 characters | New definition publisher override. |
| `imageDefinitionOffer` | string | `''` | Maximum 64 characters | New definition offer override. |
| `imageDefinitionSku` | string | `''` | Maximum 64 characters | New definition SKU override. |
| `imageDefinitionIsAcceleratedNetworkSupported` | bool | `true` | `true`, `false` | Enable accelerated networking support on the definition. |
| `imageDefinitionIsHibernateSupported` | bool | `false` | `true`, `false` | Enable hibernation support on the definition. |
| `imageDefinitionIsHigherStoragePerformanceSupported` | bool | `true` | `true`, `false` | Enable NVMe disk controller support on the definition. |
| `imageDefinitionSecurityType` | string | `TrustedLaunch` | `Standard`, `TrustedLaunch`, `TrustedLaunchSupported`, `ConfidentialVM`, `ConfidentialVMSupported`, `TrustedLaunchAndConfidentialVmSupported` | Image definition security type. |

`TrustedLaunchAndConfidentialVMSupported` is also accepted as a casing alias for `TrustedLaunchAndConfidentialVmSupported`. Exact `ConfidentialVM` builds use a Confidential VM; supported variants use a Standard-security Gen2 build VM. The form does not combine Confidential VM with NVMe, accelerated networking or hibernation; hibernation uses SCSI. Validate source image and size capabilities before deployment. See [Trusted Launch](https://learn.microsoft.com/azure/virtual-machines/trusted-launch-portal) and [Confidential VM images](https://learn.microsoft.com/azure/confidential-computing/create-confidential-vm-from-compute-gallery).

### Image version and replication

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `imageMajorVersion` | int | `-1` | `-1` to `9999` | Major version; set all three components together. |
| `imageMinorVersion` | int | `-1` | `-1` to `9999` | Minor version. |
| `imagePatch` | int | `-1` | `-1` to `9999` | Patch version. |
| `imageVersionEOLinDays` | int | `0` | Integer | Days until end of life. |
| `imageVersionDefaultReplicaCount` | int | `1` | `1` to `100` | Default primary-gallery replicas per region. |
| `imageVersionDefaultStorageAccountType` | string | `Standard_LRS` | `Standard_LRS`, `Standard_ZRS`, `Premium_LRS` | Default primary-gallery replica storage type. |
| `imageVersionExcludeFromLatest` | bool | `false` | `true`, `false` | Exclude the primary version from latest. |
| `imageVersionTargetRegions` | object array | `[]` | See regional fields below | Additional primary-gallery regions and overrides. |
| `remoteComputeGalleryResourceId` | string | `''` | Resource ID | Remote Compute Gallery. |
| `remoteImageVersionExcludeFromLatest` | bool | `false` | `true`, `false` | Exclude the remote version from latest. |
| `remoteImageVersionDefaultReplicaCount` | int | `1` | No entry-template range decorator | Default remote region replica count. |
| `remoteImageVersionStorageAccountType` | string | `Standard_LRS` | `Standard_LRS`, `Standard_ZRS`, `Premium_LRS` | Remote version storage type. |

Set all version components to `-1` for the generated timestamp version, or specify all three. See [image versioning](plan.md#image-versioning).

### imageVersionTargetRegions

Each object requires `name` and optionally accepts `storageAccountType` (`Standard_LRS`, `Standard_ZRS`, `Premium_LRS`, or `PremiumV2_LRS`), `regionalReplicaCount`, `diskEncryptionSetResourceId`, and `confidentialVMDiskEncryptionSetResourceId`. Regional storage and replica-count properties override their top-level defaults. The source/build region is added automatically when omitted; the remote gallery is separate.

Image Build deliberately omits `excludeFromLatest` from every local and remote target-region object.
Use `imageVersionExcludeFromLatest` and `remoteImageVersionExcludeFromLatest` to manage the
version-level release gates instead. This avoids creating separate regional exclusions that cannot
be managed through the version-level Portal checkbox, particularly in air-gapped clouds.
The input schema rejects `imageVersionTargetRegions[].excludeFromLatest`; ensure parameter files
do not include it and use the version-level parameters instead.

Existing versions can retain regional flags.
Inspect those versions through the target cloud's approved CLI, PowerShell, or
ARM API workflow and clear any unintended regional exclusions separately. Do not assume that omitting
the property during an update clears an existing `true` value.

Selecting a remote gallery does not add a persistent primary-gallery replica in that region.
Add the remote region explicitly
to `imageVersionTargetRegions` when both a separate remote-gallery copy and a persistent replica in
the primary gallery are required.

### Encryption and tags

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `diskEncryptionSetResourceId` | string | `''` | DES resource ID | Standard DES for the source/build region. |
| `remoteDiskEncryptionSetResourceId` | string | `''` | DES resource ID | Standard DES for remote gallery CMK. |
| `galleryImageVersionConfidentialVMEncryptionType` | string | `''` | `''`, `EncryptedWithPmk`, `EncryptedWithCmk`, `EncryptedVMGuestStateOnlyWithPmk` | Confidential VM image-version guest-state encryption. |
| `confidentialVMDiskEncryptionSetResourceId` | string | `''` | DES resource ID | Confidential VM DES for source/build region with CMK. |
| `remoteConfidentialVMDiskEncryptionSetResourceId` | string | `''` | DES resource ID | Confidential VM DES for remote region with CMK. |
| `tags` | object | `{}` | Object | Tags for deployed resources. |

Use region-matched DES resources of the correct encryption type for each CMK target. See [customer-managed key encryption](plan.md#customer-managed-key-encryption).

## Outputs

| Output | Type | Description |
| --- | --- | --- |
| `imageDefinitionId` | string | Resource ID of the new or existing image definition. |

**Next:** [VDI optimization](reference-vdi-optimization.md).
