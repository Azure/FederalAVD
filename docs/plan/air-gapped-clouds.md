[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Air-gapped cloud deployment
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](../reference/features.md) | [**Parameters**](../reference/parameters.md) | [**Compliance**](compliance/README.md) | [**BCDR**](bcdr.md)

# Air-gapped cloud deployment

Use this guide to prepare and deploy FederalAVD in Azure Government Secret or Azure Government
Top Secret. Follow the checklist in order, using the later sections for each task. Confirm your
target enclave's approved services, licenses, and network dependencies before deployment.

## What is different in air-gapped clouds

- Use a **standard host pool**. The automated host pool is an Azure Commercial-only preview.
  See [host pool management](host-pool-types.md).
- Blue Button is unavailable. Publish Template Specs in the target cloud for the first
  deployment; retain exported parameters for PowerShell or CI/CD.
- Transfer only approved, complete packages. The workstation, build VM, and session hosts can
  have different access to target-cloud endpoints.
- Image builds use staged content, but built-in Office installation still requires the
  target-cloud Office content endpoint.
- Session Host Replacer is validated in Azure Secret and Azure Top Secret, in both SideBySide
  and DeleteFirst modes, with Entra device cleanup enabled. Intune is not available in those
  clouds, so set `removeIntuneDevice = false`.

The [secure endpoint architecture](secure-endpoint-architecture.md#cloud-boundary-portability)
describes the control and replacement model across cloud boundaries. For an existing
image-managed fleet, use [monthly image operations](../operate/monthly-image-release.md) for refresh,
pilot validation, and an approval-gated production rollout.

## Choose an image path

| Workload | Image path | FederalAVD deployments |
| --- | --- | --- |
| Windows only, a suitable marketplace SKU, and no additional software or image-time configuration | Verified marketplace image | Standard Host Pool; add Networking and Shared Services when required |
| Microsoft 365 Apps, Teams, OneDrive, unavailable software, or substantial preconfiguration | Custom Compute Gallery image | Image Management, Image Build, then Standard Host Pool |

Verify the marketplace publisher, offer, and SKU in the target cloud. Either path also requires
working AVD service and installer access; image availability alone does not establish host readiness.

## Deploy step by step

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/air-gapped-deployment-path-dark.png">
  <img alt="Air-gapped deployment path: prepare selected packages and a SHA-256 inventory on the low side, move them through the approved transfer, verify hashes on the high side, then connect, publish Template Specs, deploy Networking and Shared Services, build a custom image when required, deploy the standard host pool, and validate that nothing reaches a public endpoint." src="../images/air-gapped-deployment-path.png">
</picture>

1. **Prepare the workstation and transfer bundle.** Follow
   [prepare the low-to-high transfer bundle](#prepare-the-low-to-high-transfer-bundle) through
   high-side verification. Transfer the repository, missing management tools, and selected
   complete customer packages; upload them in step 6, after Image Management is deployed in step 5.
2. **Connect to the target cloud.** Register and select the target environment and subscription;
   connect to Graph separately if using either Graph-dependent identity.
3. **Publish the guided forms.** From the repository root, after connecting:

   ```powershell
   .\tools\New-TemplateSpecs.ps1 `
     -Location '<region>' `
     -createNetwork $true `
     -createSharedServices $true `
     -createImageManagement $true `
     -createCustomImage $true `
     -createHostPool $true `
     -CreateAddOns $false
   ```

   This publishes Networking, Shared Services, Image Management, Custom Image, and Host Pool;
   it does not deploy them. Image Management, Custom Image, and Host Pool are already enabled
   by default. Set the image options to `$false` for a suitable marketplace image. Use `-WhatIf`
   and `-TemplateSpecNameSuffix '<test-suffix>'` to preview isolated Template Spec names; the
   suffix does not change the publishing resource group. Verify actual publication and deployment
   in the target enclave. The publisher keeps inline or linked artifacts in the Template Spec.

   Optionally add `-createHostPoolPoc $true` for a disposable **AVD Standard PoC** when the
   region has the required `MicrosoftWindowsDesktop` / `office-365` Windows 11 AVD M365 SKU and
   AVD dependencies. The form selects the first matching SKU in reverse name order; the Bicep
   default is `win11-25h2-avd-m365`. After testing, delete its resource group and clean up
   directory/device records. Do not promote the PoC: deploy a new full Host Pool instead.
4. **Deploy Networking and Shared Services.** Use an existing approved VNet and subnet or
   deploy Networking. For Secret (IL6) and Top Secret (ICD 503), deploy AVD Shared Services by default for centralized
   audit, monitoring, secrets, and key management. Omit it only when the approved architecture
   supplies equivalent Key Vault, Log Analytics, DCR, DCE, diagnostic settings, and key-management
   capabilities, with control-owner evidence. Shared Services must precede Image Management
   when its CMK or policy-required Log Analytics resources must exist first.

   After each Portal submission, select **Download template and parameters** and save the file
   under the matching `customer/parameters/` directory. AVD Shared Services is the recommended
   Secret/Top Secret baseline; its logging, monitoring, secrets, and key-management capabilities provide
   implementation evidence for controls including AU-2, AU-3, AU-12, SI-4, IA-5, and SC-12.
   Deployment alone does not grant an ATO; control owners assess evidence and residual
   gaps. See [compliance](compliance/README.md).
5. **Deploy Image Management for a custom image or artifact hosting.** Use the
   [Image Management form or direct deployment](../solutions/image-management/deploy.md).
   Retain `artifactsStorageAccountResourceId` for the uploader. For Image Build, the only required
   Image Management output in this table is the gallery ID; other outputs depend on the selected
   resources and build features:

   | Image Management output | Image Build input | When used |
   | --- | --- | --- |
   | `computeGalleryResourceId` | `computeGalleryResourceId` | Required for image capture |
   | `artifactsBlobContainerUrl` | `artifactsContainerUri` | Staged artifacts or installers |
   | `managedIdentityResourceId` | `userAssignedIdentityResourceId` | Identity for selected artifact or log storage |
   | `buildLogsStorageAccountResourceId` | `logStorageAccountResourceId` | Build log storage |
   | `imageBuildResourceGroupResourceId` | `imageBuildResourceGroupId` | Reuse the deployed build resource group |

   These are not the only Image Build inputs: provide the build subnet and source image settings.
6. **Stage and upload artifacts.** Follow [stage and upload on high](#stage-and-upload-on-high).
   Verify each selected package and referenced blob. For post-creation packages, confirm Compute
   Gallery VM Applications are supported, then follow the [VM Application guide](../solutions/image-management/vm-applications.md).
7. **Build the custom image**, if selected. Set `downloadLatestMicrosoftContent = false` and
   `vdiOptimizationAirGapped = true`, and review the [custom image build](#custom-image-build)
   settings and Office dependency. Save parameters under `customer/parameters/imageBuild/` and
   retain `customImageResourceId`.
8. **Deploy the standard host pool** with the verified marketplace image or gallery image.
   Review [session host deployment](#session-host-deployment), including the Agent and Boot
   Loader sources. Save parameters under `customer/parameters/hostpools/`.
9. **Validate.** Confirm hosts report **Available**, users can launch required applications,
   and image-build and session-host steps do not attempt public internet endpoints.

## Connect to the target cloud

Use the authorized instructions for
[Secret PowerShell connection](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/quick-starts/documentation-government-secret-get-started-azure-powershell-connect?branch=live)
or
[Top Secret PowerShell connection](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/quickstarts/documentation-government-top-secret-get-started-powershell-connect?branch=live)
to register the environment with `Add-AzEnvironment`. These links require authorized Microsoft
access; otherwise use documentation inside the enclave or contact its support team.

```powershell
Get-AzEnvironment | Select-Object Name, ResourceManagerUrl
Connect-AzAccount -Environment '<environment-name>'
Set-AzContext -Subscription '<subscription-id>'
Get-AzContext | Select-Object Name, Subscription, Environment
```

### Microsoft Graph operator connection

Graph is separate from the Az context. If using either identity below, connect to the
environment-authorized Graph endpoint with the operator's delegated scopes
`Application.Read.All` and `AppRoleAssignment.ReadWrite.All`. Do not infer the Graph
environment from the Az environment. Use the authorized
[Secret differences](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/overview/azure-government-secret-differences-from-global-azure?branch=live)
or
[Top Secret differences](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/overview/azure-government-top-secret-differences-from-global-azure?branch=live)
guidance, or contact the environment support team.

```powershell
Get-MgContext | Select-Object Account, TenantId, Environment, Scopes
```

#### Session Host Replacer identity

The SHR managed identity deletes Entra device records when SHR removes hosts. Grant it the Graph
**application role** `Device.ReadWrite.All` using the
[SHR Graph permission procedure](../add-ons/session-host-replacer/deploy.md#grant-graph-api-permissions-to-managed-identity)
and choose the `Entra` cleanup target. This role is separate from the operator's delegated
scopes above. Set `removeIntuneDevice = false` and `intuneEnrollment = false`; enrolled
Entra-joined hosts otherwise force Intune cleanup. See
[Session Host Replacer](#session-host-replacer-in-air-gapped-clouds).

#### Entra Kerberos identity

A separate user-assigned identity automates storage-account Entra Kerberos application updates
and consent. The Host Pool input is `fslogixAppUpdateUserAssignedIdentityResourceId`; the
standalone FSLogix Storage input is `appUpdateUserAssignedIdentityResourceId`. Grant this
identity the Graph **application roles** `Application.ReadWrite.All` and
`DelegatedPermissionGrant.ReadWrite.All`, not the operator delegated scopes above. Use
[`Set-EntraKerberosManagedIdentityPermissions.ps1`](../../tools/Set-EntraKerberosManagedIdentityPermissions.ps1)
and [`Test-EntraKerberosManagedIdentityPermissions.ps1`](../../tools/Test-EntraKerberosManagedIdentityPermissions.ps1).
They use the active Graph context and discover roles in that environment. If either role is
unavailable, use the environment-approved manual configuration instead.

## Prepare the low-to-high transfer bundle

### Decide what to transfer

Inventory each selected dependency by source, version, exact filename, SHA-256, destination,
consumer, and approval; verify signatures where applicable. Include the repository revision,
missing management tools and dependencies, Windows version, selected software, policy templates,
and patching method. Resolve missing payloads, licenses, and build/runtime endpoint access before
the affected deployment.

| Disposition | Examples |
| --- | --- |
| Transfer approved files from low | Repository release, missing PowerShell/Az tools and optional Graph or CLI/Bicep dependencies, complete customer artifact ZIPs, offline patches, WinGet/UWP packages, and required Teams prerequisites |
| Obtain within high | Target-cloud AVD Agent, Boot Loader, FSLogix, Office Deployment Tool, OneDrive, Teams bootstrapper, and Teams MSIX when their endpoints are reachable |
| Optional low transfer | `Microsoft.RDInfra.RDAgent.Installer-x64.msi`, `Microsoft.RDInfra.RDAgentBootLoader.Installer-x64.msi`, `FSLogix.zip`, and `teamsbootstrapper.exe`; record versions and verify hashes and signatures |
| Stage from approved internal sources | Correct target-cloud files unavailable to the high-side workstation |

**Do not transfer the entire `-PackageOnly` output or copy the connected-side customer
`downloads.json` to high.** Use `-AirGapped` on low to skip base downloads available in both
target clouds. Inspect customer ZIPs and leave public `Office365DeploymentTool.exe`,
`OneDriveSetup.exe`, and `MSTeams-x64.msix` on low; customer content is not filtered.
Obtain target-cloud equivalents on high.

The optional low-transfer installers in the table are skipped by `-AirGapped`. Run without it
or download them separately only when deliberately selecting a newer low-side version.
Low-side packaging uses the public downloads list, so it re-downloads the Edge and Office policy
packages from their pinned URLs, the same versions as the repository snapshots. Use
`-SkipDownloadingNewSources` to keep the reviewed snapshots unchanged. On high, these entries have
no URL and the staged files are used. Verify that all required inputs are present.

### Build on low

Copy selected complete example artifacts to `customer/artifacts/` in the repository checkout;
do not edit `customer-examples/`. On low, use a customer
`customer/parameters/imageManagement/downloads.json` containing only selected entries. Include
the installers, configuration, policy files, dependencies, and applicable offline licenses;
a script alone is not a complete package. For UWP apps, use the selected `WingetId` and
`WingetPreserveLayout` entries on low; never execute public WinGet sources on high.

For example, copy the UWP artifact before preparing its selected download entries:

```powershell
Copy-Item -Recurse -Path '.\customer-examples\artifacts\BuiltIn-UWP-Apps' `
  -Destination '.\customer\artifacts\' -Force
```

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
  -PackageOnly -AirGapped `
  -OutputPath '<package-output-directory>'
```

Downloaded sources are staged temporarily and are not necessarily saved to `customer/artifacts/`.
Select completed outputs into a separate fresh approved-transfer directory; never use `*.zip`
to select everything. For example, select only the applicable items below, and add other approved
packages and patches explicitly:

```powershell
New-Item -Path '<approved-transfer-directory>\artifacts' -ItemType Directory -Force
Copy-Item -LiteralPath @(
  '<package-output-directory>\BuiltIn-UWP-Apps.zip'
  '<package-output-directory>\WebView2.exe'
  '<package-output-directory>\vc_redist.x64.exe'
  '<package-output-directory>\MsRdcWebRTCSvc.msi'
) -Destination '<approved-transfer-directory>\artifacts\' -ErrorAction Stop
```

Use standalone WinGet/UWP builders when needed and preserve complete dependency layouts. Installing
WinGet does not enable public sources on high. Include credentials in neither the inventory nor
the transfer.

For a full optimization profile, also inventory and transfer the approved
`MicrosoftEdgePolicyTemplates.cab` and `MicrosoftOfficeAdminTemplates_x64.exe` from the matching repository
revision or selected package output. Verify their hashes and source before transfer; the
prerequisite release ZIP does not include them.

### Release mirror staging

A code-only GitLab mirror carries committed files, branches, and tags, not GitHub Release assets.
Use an approved mirrored revision and verify included payloads. Bundled VC++ and WebRTC
snapshots travel with code and are staged by the uploader. If needed, obtain the approved
prerequisite bundle from [FederalAVD Releases](https://github.com/Azure/FederalAVD/releases)
on low and transfer it, or use a separately verified release-asset mirror. Maintainers can use
the [release reference](../reference/air-gapped-release.md) to publish it.

### Verify on high

Transfer only approved files through the authorized process and compare them with the approved
inventory and independently obtained hashes. Small prerequisite packages have a ZIP and
`.zip.sha256`; packages over 1.5 GiB have numbered parts, `.zip.parts.json`, and the complete
ZIP checksum. Preserve all parts and manifests together. With the matching mirrored release,
reassemble a split package:

```powershell
.\tools\Join-AirGappedArtifactPackage.ps1 `
  -PartsManifest '<mirrored-release-directory>\FederalAVD-AirGapPrerequisites.zip.parts.json'
```

The joiner verifies parts and the assembled ZIP. Independently compare the checksum with the
approved record; files and hashes received together do not establish provenance. Verify an
ordinary or reassembled ZIP and each inventoried payload before staging:

```powershell
$zip = '<mirrored-release-directory>\FederalAVD-AirGapPrerequisites.zip'
$expected = ((Get-Content -LiteralPath "$zip.sha256" -Raw).Trim() -split '\s+')[0]
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) {
  throw 'Prerequisite ZIP checksum mismatch.'
}
Expand-Archive -LiteralPath $zip -DestinationPath '<verified-prerequisites-directory>'
$manifest = Get-Content '<verified-prerequisites-directory>\transfer-manifest.json' -Raw | ConvertFrom-Json
foreach ($item in $manifest.artifacts) {
  $path = Join-Path '<verified-prerequisites-directory>\artifacts' $item.fileName
  if ((Get-Item -LiteralPath $path).Length -ne $item.sizeBytes -or
      (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $item.sha256) {
    throw "Prerequisite integrity check failed: $($item.fileName)"
  }
}
```

These are integrity checks, not proof of provenance, deployment, or service support.

### Stage and upload on high

Use `customer/` in the high-side repository checkout, not a mirrored low-side customer tree.
An external customer root is optional via `-CustomerRootPath`.

| Content | Destination | Upload behavior |
| --- | --- | --- |
| Complete prebuilt artifact ZIP, including `Microsoft-WinGet.zip` or `BuiltIn-UWP-Apps.zip` | `customer/artifacts/` | Upload unchanged; do not extract the inner ZIP or wrap it in another folder |
| WebView2 or approved VC++/WebRTC replacements | `customer/artifacts/` | Loose files; customer files override snapshots during the initial overlay |
| Edge and Office optimizer policy packages | Repository `deployments/shared/artifacts/`, or approved replacements in `customer/artifacts/` | Loose `MicrosoftEdgePolicyTemplates.cab` and `MicrosoftOfficeAdminTemplates_x64.exe`; upload to artifact storage |
| Optional transferred Agent MSI, Boot Loader MSI, `FSLogix.zip`, or `teamsbootstrapper.exe` | `customer/artifacts/` | Loose files with exact names |
| Complete unpackaged customer artifact | `customer/artifacts/<artifact-name>/` | Compressed to `<artifact-name>.zip` |

Choose either a prebuilt ZIP or its source folder for each artifact. Do not upload the outer
prerequisite ZIP or create a combined customization.

For example, a high-side artifact root with one prebuilt ZIP and two source folders:

```text
customer\artifacts\
    BuiltIn-UWP-Apps.zip
    Windows-Catalog-Updates\
    Microsoft-VCRedistributable\
```

After [Image Management deployment](../solutions/image-management/deploy.md), upload using its
`artifactsStorageAccountResourceId` output:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
  -StorageAccountResourceId '<artifacts-storage-account-resource-id>' `
  -CustomerDownloadsMode None
```

`-CustomerDownloadsMode None` ignores a customer overlay but keeps customer artifacts and
downloads from the cloud-selected base manifest. Add `-SkipDownloadingNewSources` **only after
all required base files have been obtained and staged**: it skips every download, does not fill
missing files, and is useful for retaining selected transferred versions. A separately authored
high-side overlay for approved internal sources is an advanced alternative requiring customer
merge to be enabled. Check every selected payload and endpoint before building.

## Artifact inventory reference

The updater automatically selects the public manifest for Azure Commercial/Government, the
Top Secret manifest for an environment matching `USN`, and the Secret manifest otherwise,
including `USS`. Image Build selects Top Secret for an environment name starting `USN`, Secret
for one starting `USS`, and public otherwise. The manifests are
`deployments/shared/data/public.downloads.parameters.json`,
`deployments/shared/data/secret.downloads.parameters.json`, and
`deployments/shared/data/topsecret.downloads.parameters.json`. Empty download URLs require
staging; reachable nonempty target-cloud URLs can download on high.

| Dependency | File and staging guidance |
| --- | --- |
| WebView2 | Stage `WebView2.exe` in `customer/artifacts/` to install or update the runtime; use the [standalone x64 offline installer](https://go.microsoft.com/fwlink/?linkid=2124701), not the online bootstrapper. A missing installer is tolerated only if the runtime is present. |
| Visual C++ | `vc_redist.x64.exe` is bundled; the build installs it when newer than the installed 14.x runtime. An approved customer file overrides the snapshot during staging. Applications needing x86 require it separately. |
| WebRTC | `MsRdcWebRTCSvc.msi` is bundled; an approved customer file overrides the snapshot during staging. A newer staged version is attempted even when installed. Required for selected supported Linux thin clients or other approved WebRTC endpoints, not because of the cloud. |
| Optimizer policy templates | `MicrosoftEdgePolicyTemplates.cab` and `MicrosoftOfficeAdminTemplates_x64.exe` are bundled for full optimization profiles; stage them in artifact storage. |
| AVD Agent and Boot Loader | Stage exact filenames listed in the [transfer inventory](#decide-what-to-transfer) if required; they are used for session hosts, not image build |
| Office, OneDrive, Teams, FSLogix | Use target-cloud sources and the filenames in [network requirements](#network-requirements); Office content is a separate build-VM dependency |

See the [prerequisite inventory](../../deployments/shared/data/prerequisite-packages.json) for
snapshot versions, lengths, and hashes. The WebRTC MSI is installed on the Windows host, not
the Linux endpoint. `requireTeamsWebRtc` defaults to `false`; set it to `true` when supported
endpoints require it. Otherwise a missing or failed optional installation warns and continues.
Validate the endpoint, host components, and connectivity separately; omitting the MSI does not
validate Windows App/SlimCore. See [runtime checks](../solutions/image-build/reference.md#requireteamswebrtc).

Copy selected complete AVD, Office, Edge, or Chrome policy example folders, including bundled
ADMX, English ADML, and notices. These example artifacts copy staged templates without downloading
or extracting their source packages on the image VM. Windows inbox and installed OneDrive
templates are not bundled. The OneDrive policy artifact uses the installed client's templates;
Windows Update policy uses inbox definitions. See
[bundled template layout](../solutions/image-management/reference-artifact-authoring.md#bundled-template-layout) and
[template refresh](../solutions/image-management/reference-artifact-authoring.md#refresh-administrative-templates).

The optional [customer downloads example](../../customer-examples/parameters/imageManagement/downloads.json)
is a public-source inventory for low-side preparation, not a high-side base manifest.
Examples requiring complete payloads include
[Adobe Reader](../../customer-examples/artifacts/Adobe-Acrobat-Reader-DC/README.md) and
[WSL](../../customer-examples/artifacts/Microsoft-WSL2/README.md). Follow each artifact README for
filenames, dependencies, and checksums. Missing required files fail the artifact.

## Custom image build

`downloadLatestMicrosoftContent` defaults to `false`, selecting staged Microsoft installers
when configured; leave it false on high. `vdiOptimizationProfile` defaults to `None`, which
skips profile optimization. `vdiOptimizationAirGapped` defaults to `false`; set it true for
restricted-network settings independently of the profile. See
[Choose a VDI optimization profile](../solutions/image-build/plan.md#choose-a-vdi-optimization-profile).

For `NonPersistent` or `Persistent`, stage the bundled native Edge and Office policy packages
and configure reachable `artifactsContainerUri` with an identity authorized to read blobs. The
optimizer downloads and extracts them on the build VM, overwriting existing Edge and Office templates. Without a
configured container, the air-gapped switch skips the downloads rather than using public URLs.
Failures are logged and nonfatal; they do not trigger a public retry when storage was selected.
When build logging is configured, the image manifest uploads a local policy evidence ZIP to the
configured reachable log storage using the image VM identity. The ZIP also includes
`ProvisionedUWPApps.csv` for provisioned apps available to new user profiles. Collection uses
Windows tools and does not refresh Group Policy or download software. See [customization logs](../solutions/image-build/monitor.md#customization-logs)
for scope, retention, and failure handling.

### Windows updates

`installUpdates` defaults to `false`. `updateService` accepts `MU` (default) or `WSUS`, and
`wsusServer` supplies the WSUS URL. On high, `MU` installs nothing; the deployment rejects it
when updates are enabled. Either set `installUpdates = true`, `updateService = WSUS`, and an
approved `wsusServer` URL, or leave `installUpdates` off.

```json
{
  "installUpdates": { "value": true },
  "updateService": { "value": "WSUS" },
  "wsusServer": { "value": "https://<wsus-server>:<port>" }
}
```

WSUS installs approved OS and Win32 updates, not Store-distributed UWP apps. For offline updates,
copy [Windows-Catalog-Updates](../../customer-examples/artifacts/Windows-Catalog-Updates/README.md)
to `customer/artifacts/Windows-Catalog-Updates/`, stage approved matching `.msu` and `.cab`
packages, and upload using the [high-side workflow](#stage-and-upload-on-high). The script
installs all `.msu` files first, sorted by filename, then all `.cab` files sorted by filename;
it installs no other file types. Prefix names to order files within each type. It skips already
installed or inapplicable updates and reports failures. Set `restart: true` on the customization
when a reboot is needed before subsequent steps.

```json
{
  "name": "Windows-Catalog-Updates",
  "blobNameOrUri": "Windows-Catalog-Updates.zip",
  "restart": true
}
```

```text
customer\artifacts\Windows-Catalog-Updates\
    Install-WindowsCatalogUpdates.ps1
    01-<windows-update>.msu
    02-<dotnet-update>.msu
    03-<update>.cab
```

Review current Windows cumulative, .NET Framework and installed .NET runtime updates monthly,
including servicing-stack prerequisites. The artifact README links the Microsoft Update Catalog
and release health guidance. Refresh the VC++ installer as needed, including x86 when required;
the [VC++ artifact](../../customer-examples/artifacts/Microsoft-VCRedistributable/README.md)
documents installation and already-current behavior. The x64 refresh source is:

```text
https://aka.ms/vs/17/release/vc_redist.x64.exe
```

Stage it with the installer script:

```text
customer\artifacts\Microsoft-VCRedistributable\
    Install-MicrosoftVCRedistributable.ps1
    vc_redist.x64.exe
```

For Store apps and codecs, prepare
[BuiltIn-UWP-Apps](../../customer-examples/artifacts/BuiltIn-UWP-Apps/README.md) on low with
complete app packages, dependencies, and licenses, then transfer its ZIP using the same workflow.
By default the artifact updates only provisioned apps; use `-InstallMissing` to add absent apps.
Refresh periodically. The ZIP can alternatively be uploaded directly to the artifacts blob
container in the Portal.

### Microsoft Edge

If approved WSUS synchronizes the Microsoft Edge product category, it can install approved Edge
updates during the Windows update step. Otherwise stage the x64 Stable Enterprise MSI beside
the script in `customer/artifacts/Microsoft-Edge-Enterprise/`, transfer it, and follow the
[high-side upload](#stage-and-upload-on-high). Refresh the MSI monthly; the
[Edge artifact README](../../customer-examples/artifacts/Microsoft-Edge-Enterprise/README.md)
documents version detection and staging.

```text
customer\artifacts\Microsoft-Edge-Enterprise\
    Deploy-MicrosoftEdgeEnterprise.ps1
    MicrosoftEdgeEnterpriseX64.msi
```

### Microsoft 365, Office, Teams, and OneDrive

Use a custom image for these workloads and the target environment's approved configuration and
activation guidance. The built-in image parameters include `office365AppsToInstall`,
`installOneDrive`, `installTeams`, `teamsCloudType` (`GovSecret` or `GovTopSecret`),
`requireTeamsWebRtc`, and `downloadLatestMicrosoftContent`.

For example, select the appropriate cloud and applications in the parameter file:

```json
{
  "office365AppsToInstall": { "value": ["Excel", "Outlook", "PowerPoint", "Word"] },
  "installOneDrive": { "value": true },
  "installTeams": { "value": true },
  "teamsCloudType": { "value": "GovSecret" },
  "downloadLatestMicrosoftContent": { "value": false }
}
```

Staging the Office Deployment Tool is not enough: built-in Office installation still needs the
target cloud's Office content endpoint from the build VM. If it is unavailable, use your
environment's approved offline procedure; the built-in path does not expose a local Office
payload source. Teams needs its bootstrapper, MSIX, and required runtime components; OneDrive
uses the per-machine installer. See [built-in Microsoft content](../solutions/image-build/plan.md#built-in-microsoft-content).

## Session host deployment

Session hosts require the AVD Agent and Boot Loader. Set `agentDownloadUrl` and
`agentBootLoaderDownloadUrl` to approved reachable sources when the cloud defaults are
unavailable; uploaded artifacts can supply blob URLs. The AVD Agent falls back to the host
pool's service address if its configured download or installation fails; the Boot Loader has
no fallback. A configured Agent URL does not disable that fallback; keep the host pool's service
endpoints reachable within the approved network boundary.

See [restricted cloud dependencies](../solutions/host-pools/plan.md#restricted-cloud-dependencies).

## Network requirements

Verify routing, firewalls, private endpoints, DNS, and management, build VM, host, and Graph
connectivity using the authorized
[Secret AVD service documentation](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/services/virtual-desktop-infrastructure/virtual-desktop?branch=live)
and
[Top Secret AVD service documentation](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/services/virtual-desktop-infrastructure/virtual-desktop?branch=live).
These links require authorized Microsoft access; otherwise use enclave documentation or contact
support. The following patterns identify cloud-specific download sources, not a complete allowlist:

| Software | Destination filename | Target-cloud URL pattern |
| --- | --- | --- |
| AVD Agent | `Microsoft.RDInfra.RDAgent.Installer-x64.msi` | `aka.<env-suffix>/RdAgent_latest` |
| AVD Boot Loader | `Microsoft.RDInfra.RDAgentBootLoader.Installer-x64.msi` | `aka.<env-suffix>/RdAgentBootLoader_latest` |
| Office Deployment Tool | `Office365DeploymentTool.exe` | `officexo.azurefd.<env-suffix>/...` |
| OneDrive | `OneDriveSetup.exe` | `update.azure.odsync.<env-suffix>/...` |
| Teams bootstrapper | `teamsbootstrapper.exe` | `statics.teams.<env-suffix>/...` |
| Teams MSIX | `MSTeams-x64.msix` | `statics.teams.<env-suffix>/...` |
| FSLogix | `FSLogix.zip` | `aka.<env-suffix>/FSLogix_latest` |

Use the Networking Template Spec to select existing enterprise private DNS zones or deploy
missing zones and link them to the VNet. Retain `privateDnsZoneResourceIds`. Enable the
appropriate zone inputs for selected private endpoints:

| Networking parameter | Feature |
| --- | --- |
| `createAzureBackupZone` | Backup |
| `createAzureBlobZone` | Blob storage |
| `createAzureFilesZone` | Azure Files |
| `createAzureQueueZone` | Queue storage |
| `createAzureTableZone` | Table storage |
| `createAzureKeyVaultZone` | Key Vault |
| `createAvdFeedZone` | AVD workspace feed or connections |
| `createAvdGlobalFeedZone` | AVD global feed discovery |
| `createAzureWebAppZone` | Function Apps or Web Apps |

Each private endpoint needs the correct zone linked to the workload VNet or its DNS resolver.
Validate using the authorized
[Secret private DNS guidance](https://review.learn.microsoft.com/microsoft-government-secret/azure/azure-government-secret/services/networking/private-link/private-endpoint-dns)
or
[Top Secret private DNS guidance](https://review.learn.microsoft.com/microsoft-government-topsecret/azure/azure-government-top-secret/services/networking/private-link/private-endpoint-dns);
do not reuse Commercial or Government zone names.

## Session Host Replacer in air-gapped clouds

Session Host Replacer is validated in Azure Secret and Azure Top Secret, in both SideBySide and
DeleteFirst modes, with Entra device cleanup enabled. Intune is not available in those clouds,
so set `removeIntuneDevice = false` and `intuneEnrollment = false`. Set `removeEntraDevice = true`
and grant the [SHR identity's Graph role](#session-host-replacer-identity). Select the existing
standard host pool, hosts resource group, and image reference; `computeGalleryResourceId` is
derived from the image reference rather than a separate SHR input.

SHR uses native initiation and reconciliation timers, not Queue bindings, Queue endpoints,
extension bundle downloads, or a queue-extension ZIP. Transfer the matching repository/template
release, ARM, Portal form, and shared code/modules. Verify Functions/PowerShell runtime, native
timer indexing and Blob coordination, identity, management/Graph/Key Vault connectivity, private
Blob/Table DNS and data-plane roles. Preserve conditional Table writes, operation/recovery rows,
and Blob host locks. The current PowerShell requirements file is empty; future managed
dependencies need approved offline sourcing. See the
[deployment and upgrade guide](../add-ons/session-host-replacer/upgrade.md#upgrading-an-existing-deployment)
and validate cold restarts, worker interruption, schedules, cleanup, and Portal rendering in the
target environment.

## Related guides

- [Quick Start](../get-started/README.md) and [host pool deployment](../solutions/host-pools/README.md)
- [Image Management](../solutions/image-management/README.md), [image build](../solutions/image-build/README.md),
  and [artifact uploader](../solutions/image-management/reference-artifact-script.md)
- [Session Host Replacer](../add-ons/session-host-replacer/README.md) and [monthly image operations](../operate/monthly-image-release.md)
- [Storage Quota Manager](../add-ons/storage-quota-manager/plan.md#air-gapped-deployment)
- [Air-gapped release reference for maintainers](../reference/air-gapped-release.md)
