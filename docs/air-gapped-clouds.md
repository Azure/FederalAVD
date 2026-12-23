[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

↩ **Back to:** [Quick Start](quick-start.md)

# Air-Gapped Cloud Considerations

Use this guide for Azure Government Secret and Azure Government Top Secret. Begin by choosing the
deployment path, then inventory every build-time and session-host runtime dependency. Software and
service endpoints available in one enclave might not be reachable from another.

Use a **standard host pool** in these clouds. FederalAVD's automated host pool uses a Commercial-only
preview service. See [Choose a Host Pool Management Approach](host-pool-management.md) before
deploying Step 4.

The control-layer and replacement model remains the same across cloud boundaries, but available
services and authorized dependencies differ. See
[Secure Endpoint Architecture](secure-endpoint-architecture.md#cloud-boundary-portability) for the
conceptual model.

For an already deployed image-managed fleet, follow the
[Monthly Image Operations operator's guide](monthly-image-operations.md) for low-to-high transfer,
artifact refresh, builds, pilot validation, and an approval-gated production SHR rollout.

## AVD Session Host Policy Templates

The AVD, Office, Edge, and Chrome policy examples include ready-to-copy ADMX and matching English
ADML in `AdminTemplates`, with their associated notices. Copy each complete selected example folder
into `customer/artifacts/` and use the normal packaging workflow; no template download or archive
extraction runs on the image VM. See the [bundled template layout](artifact-authoring-reference.md#bundled-template-layout)
for package details and the [unified template refresh](artifact-authoring-reference.md#refresh-administrative-templates)
for connected preparation and approval. Transfer complete reviewed updates through the approved
process. Product installers remain separate dependencies. Windows inbox and installed OneDrive
templates are not bundled. AVD always copies its bundled templates before configuring policies; see
[template installation](../customer-examples/artifacts/Configure-AVDSessionHostPolicy/README.md#template-installation).

## Storage Quota Manager Code Staging

Storage Quota Manager now uses SHR's shared Function App infrastructure. Transfer its generated
ARM template and Portal form, or the Bicep source, shared modules and `functions/run.ps1` when
compiling inside the enclave. The script and host configuration are embedded in ARM; no public
GitHub runbook URI or runtime Az module download is required. Verify Functions v4, PowerShell
worker, plan SKU, runtime storage private DNS, identity and ARM Storage API availability inside
the target enclave. This staging change alone does not establish air-gapped readiness. See the
[SQM deployment guide](../deployments/add-ons/storageQuotaManager/README.md#air-gapped-deployment).

## Choose the Image Path

A custom image is not universally required. Choose the smallest path that meets the workload:

| Workload | Image path | Required FederalAVD steps |
| --- | --- | --- |
| Windows only; suitable marketplace SKU is available; no additional software or image-time configuration | Verified marketplace image | Standard Host Pool; add Networking and Shared Services when the architecture requires them |
| Microsoft 365 Apps, Teams, OneDrive, software unavailable in the target cloud, or substantial preconfiguration | Custom Compute Gallery image | Image Management, Image Build, then Standard Host Pool |

Marketplace-image suitability does not prove session-host readiness. In either path, verify the
target enclave can reach the authoritative AVD service endpoints and can obtain the AVD Agent and
Boot Loader from cloud-native or internally hosted sources. Verify the exact marketplace publisher,
offer, and SKU in the target cloud before selecting the shorter path.

## Configure and Connect With Azure PowerShell

Before publishing Template Specs, configure Azure PowerShell for the target cloud and connect to the
deployment subscription. The cloud-specific Microsoft Learn articles provide the authorized values
and commands required to register the environment with `Add-AzEnvironment`, connect with
`Connect-AzAccount`, and select the subscription:

- **[Connect to Azure Government Secret using PowerShell](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/quick-starts/documentation-government-secret-get-started-azure-powershell-connect?branch=live)**
- **[Connect to Azure Government Top Secret using PowerShell](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/quickstarts/documentation-government-top-secret-get-started-powershell-connect?branch=live)**

> **Access note:** These PowerShell connection references are available only to authorized Microsoft
> employees. This public repository intentionally does not reproduce environment names, endpoints,
> or locations. If you cannot access the links, use the Microsoft Learn content available inside the
> target environment or contact the environment support team.

### Microsoft Graph Connection for Session Host Replacer

Microsoft Graph configuration is separate from the Azure PowerShell context. It is needed only when
the Session Host Replacer is configured to remove Entra ID or Intune device records.

Before granting Graph permissions in Azure Government Secret or Azure Government Top Secret,
follow the Microsoft Graph PowerShell connection instructions available inside the target
environment or from the environment support team. Do not substitute public labels for the
restricted Graph environment name, and do not infer Graph endpoints from the Azure PowerShell
environment. Authorized operators can start with the restricted
[Azure Government Secret differences guidance](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/overview/azure-government-secret-differences-from-global-azure?branch=live)
or
[Azure Government Top Secret differences guidance](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/overview/azure-government-top-secret-differences-from-global-azure?branch=live).

After connecting with the environment-authorized values and the
`Application.Read.All` and `AppRoleAssignment.ReadWrite.All` scopes, verify the active context:

```powershell
Get-MgContext |
    Select-Object Account, TenantId, Environment, Scopes
```

Then use the Session Host Replacer
[Graph permission procedure](../deployments/add-ons/sessionHostReplacer/README.md#2-grant-graph-api-permissions-to-managed-identity).
The helper uses the existing Graph context and does not contain restricted environment names or
endpoints. Intune is not currently available in these environments, so select only Entra device
cleanup when running the helper and set `removeIntuneDevice` to `false`. If Intune becomes available,
enable it only after your environment support team confirms availability and the required Microsoft
Graph application role is advertised in that environment.

Entra Kerberos automation for Azure Files has a separate application-update identity requiring
`Application.ReadWrite.All` and `DelegatedPermissionGrant.ReadWrite.All`. After connecting to the
authorized Graph environment, use
`tools/Set-EntraKerberosManagedIdentityPermissions.ps1` and
`tools/Test-EntraKerberosManagedIdentityPermissions.ps1`. These helpers also use only the existing
Graph context and discover role IDs from that environment. If either required application role is
unavailable, do not use the automated Entra Kerberos application-update path; complete the
environment-approved manual configuration instead.

## Prepare the Low-to-High Transfer Bundle

**Do not transfer the entire `-PackageOnly` output directory. Do not copy the connected-side
customer `downloads.json` to high.** Local package mode uses the public base downloads manifest
and can produce public-cloud Microsoft installers alongside the customer artifact ZIPs you need.
The output directory is a low-side working area, not an approved transfer bundle.

### Decide What Crosses the Boundary

Select the target cloud, Windows version, applications, policy artifacts, and patching method
before collecting files. Record a disposition for every dependency:

| Disposition | What belongs here | Action |
| --- | --- | --- |
| **Transfer from low** | Repository release; missing management tools; selected customer application or policy packages; offline patches; complete UWP artifact ZIP; Teams prerequisites listed below | Transfer only explicitly selected, approved files through the authorized low-to-high process |
| **Obtain within high** | Target-cloud AVD Agent, Boot Loader, FSLogix, Office Deployment Tool, OneDrive, Teams bootstrapper, and Teams MSIX | Use the repository's Secret or Top Secret base manifest on high, after verifying management-workstation reachability |
| **Optionally transfer from low** | AVD Agent, AVD Boot Loader, FSLogix, and `teamsbootstrapper.exe` | Already available within high, so transfer is normally unnecessary; a newer low-side installer may be useful for troubleshooting or testing whether a recent release resolves an issue |
| **Stage from an approved internal source** | Required target-cloud files whose normal distribution endpoints are unavailable to the high-side workstation | Obtain the correct cloud versions through the environment's approved distribution process; stage locally or host internally; do not substitute public package-mode outputs |
| **Unresolved** | Missing payloads, dependencies, licensing, or unverified management/build/runtime endpoints | Resolve before requesting transfer or starting the affected deployment |

Prepare an approved management workstation on high. If not already installed, include approved
PowerShell and Azure PowerShell Az packages with their module dependencies in the transfer.
Include Microsoft Graph modules only when using the Graph-dependent helpers. Azure CLI or Bicep
tooling is needed only for workflows that use it; publishing the tracked ARM JSON with
`New-TemplateSpecs.ps1` does not require compiling Bicep on high.

The following four installers are available within high, so transferring them from low is
normally unnecessary. They can nevertheless be transferred when desired, including when a
low-side source offers a newer version than the high-side distribution link:

| Optional low-to-high installer | High-side source |
| --- | --- |
| `Microsoft.RDInfra.RDAgent.Installer-x64.msi` | Target-cloud AVD Agent distribution |
| `Microsoft.RDInfra.RDAgentBootLoader.Installer-x64.msi` | Target-cloud AVD Boot Loader distribution |
| `FSLogix.zip` | Target-cloud FSLogix distribution |
| `teamsbootstrapper.exe` | Target-cloud Teams bootstrapper distribution |

This is an alternative source for those installers, not a requirement to transfer them or a
guarantee that the low-side release is newer. Record the version and verify signatures and hashes
so troubleshooting results can be tied to the exact installer used. The Teams bootstrapper is
separate from the Teams MSIX and its prerequisites; transferring it does not supply those files.

Keep these **public-source local-package outputs on low**; obtain their target-cloud equivalents
within high instead:

| Do not select from the public package output | High-side source |
| --- | --- |
| `Office365DeploymentTool.exe` | Target-cloud Office distribution |
| `OneDriveSetup.exe` | Target-cloud OneDrive distribution |
| `MSTeams-x64.msix` | Target-cloud Teams distribution |

Apply this rule to content **inside customer ZIPs** as well. Packaging public Office, OneDrive,
or Teams MSIX payloads as customer artifacts does not make them target-cloud equivalents.

### Release Mirror Staging

A code-only GitLab repository mirror carries committed files, branches, and tags, not GitHub
Releases or their attached assets. Use the approved mirrored revision and verify included payloads
against their inventories. The bundled VC++ and WebRTC snapshots travel with code and are staged
automatically by the existing uploader; see [bundled Teams prerequisites](artifact-authoring-reference.md#bundled-teams-prerequisites).
For other prerequisites, download the approved prerequisite bundle from the
[FederalAVD Releases page](https://github.com/Azure/FederalAVD/releases) on low, verify it,
and transfer it through the authorized low-to-high process. A separately configured release-asset
mirror can replace that transport step, but must be verified explicitly.

- Copy complete selected example artifacts, including bundled policy packages and notices, into
   the high-side customer artifact folder. Do not copy connected-side customer configuration.
- Obtain `WebView2.exe` when the image needs it installed or serviced. VC++ and WebRTC snapshots
   are already in `deployments/shared/artifacts/`; no manual copy is needed for those versions.
   Place approved replacements with the same loose filenames in `customer/artifacts/` to override
   snapshots. WebView2 is not bundled in Git because of its size.
- Use the standalone WinGet or UWP artifact builders when those complete packages are needed.
   Preserve matching dependencies and applicable offline licenses; the repository source alone
   does not include those vendor payloads. Installing WinGet does not enable public sources on high.
- Continue obtaining target-cloud Microsoft application and agent packages through the existing
   high-side workflow. Public packages in a mirrored release are not automatically target-cloud
   equivalents. Redistribution and deployment approvals still apply.

Follow [Stage and Upload on High](#stage-and-upload-on-high) for destinations and upload commands.

**WebRTC is an endpoint requirement, not an air-gapped requirement.** Set
`requireTeamsWebRtc = true` for supported Linux thin clients or other approved WebRTC endpoints,
in any cloud. Secret/Top Secret builds do not force this parameter. The Windows session host
accepts an existing suitable WebRTC Redirector Service installation or its staged MSI; the MSI
is not installed on the Linux endpoint. Otherwise a missing or failed optional WebRTC installation
warns and continues. Omitting the MSI does not validate or configure Windows App/SlimCore support.
Validate the approved endpoint, host components and service connectivity separately; general
[Teams VDI guidance](https://learn.microsoft.com/en-us/microsoftteams/teams-client-vdi-requirements-deploy)
does not establish target-cloud support. See the [runtime checks](../deployments/imageBuild/README.md#requireteamswebrtc).

### Air-Gapped Prerequisite Release Publisher

The manual [Build approved air-gapped artifact bundle workflow](../.github/workflows/release-airgap-artifacts.yml)
attaches an inventoried transfer package to an existing, published FederalAVD release. It does not
commit vendor binaries into Git or deploy Azure resources. The package includes:

| Payload | Included Content | Destination After Extracting the Outer ZIP |
| --- | --- | --- |
| `Microsoft-WinGet.zip` | Complete App Installer MSIX bundle, matching dependency archive, dependency metadata, offline license, runtime installer, and inventory from one stable winget-cli release | `customer/artifacts/Microsoft-WinGet.zip`; keep this inner ZIP intact |
| `WebView2.exe` | Evergreen standalone x64 offline installer, not the online bootstrapper | `customer/artifacts/WebView2.exe` |
| `vc_redist.x64.exe` | Complete x64 Visual C++ Redistributable installer | `customer/artifacts/vc_redist.x64.exe` |
| `MsRdcWebRTCSvc.msi` | Complete WebRTC Redirector Service MSI, included by default | `customer/artifacts/MsRdcWebRTCSvc.msi` |

WinGet is not just a dependency bundle. The publisher checks that all four upstream assets
are present and match the inner inventory's lengths and SHA-256 values before packaging.
The standalone WinGet builder verifies publisher-provided release digests when available;
this does not independently validate every inner package's signature. Loose prerequisite installers
must have valid Microsoft signatures. No installer is executed during collection.

Store/UWP apps and codecs, Teams MSIX, Office, OneDrive, AVD agents, Boot Loader, and FSLogix
are not included. Continue obtaining target-cloud packages from approved high-side sources.
The VC++ installer here is x64; applications requiring the x86 runtime need it staged separately.
WinGet installation supplies the package manager, not an offline catalog of application installers.

`release_tag` must identify a release that is already published, not a proposed name or today's
date unless that release exists. Dashed date input also tries the dotted form, but does not
create a tag or release. To build from the current default branch without first publishing a
code release, run [Prepare offline artifact release](../.github/workflows/refresh-offline-artifacts.yml)
instead. That workflow requires the `ARTIFACT_REDISTRIBUTION_APPROVAL` Actions variable, creates
its own dated draft candidate, and waits for protected-environment approval before publication.
See [scheduled artifact refresh](artifact-authoring-reference.md#scheduled-artifact-refresh) for setup.

#### Publish for Transfer

1. Merge the workflow, builders, and joiner into the default branch and publish a release whose
   commit includes those tools. Manual dispatch uses that release's immutable commit, not whatever
   happens to be on the default branch when the build starts.
2. Establish redistribution rights for every selected vendor payload. The workflow checkbox and
   repository license do not grant those rights. Configure the GitHub environment
   `airgap-artifact-publication` with required maintainer reviewers and appropriate default-branch
   restrictions; naming the environment in YAML alone does not configure protection.
3. Confirm Actions policy permits the Windows runner and the job's `contents: write` permission.
   Run **Build approved air-gapped artifact bundle** from Actions, select the existing release tag,
   optionally pin the stable WinGet tag, and attest redistribution approval. Include WebRTC when
   the destination serves supported Linux thin clients or other approved WebRTC endpoints.
4. Approve the environment job, review and download the resulting assets and inventory on low,
   then transfer them through the approved low-to-high process. A code-only GitLab mirror will
   not carry these assets. If an independently configured release-asset mirror is used instead,
   synchronize it after the workflow finishes attaching assets to the existing release.

This manual publisher does not run automatically on releases, pushes, or tags. The separate
[scheduled artifact refresh](artifact-authoring-reference.md#scheduled-artifact-refresh) prepares dated offline
draft releases weekly when payload identity changes, with a monthly checkpoint and protected
publication approval. Configure the standing redistribution approval and environment protections
before enabling publication. Release assets still require a separate transfer from a code-only mirror.

The manual publisher records the repository
revision, resolved versions, sizes, sources, hashes, destinations, and unresolved approvals/support
checks in `transfer-manifest.json`. Evergreen URLs and an unpinned WinGet tag resolve at build time;
retain the approved assets and inventory rather than assuming a source tag reproduces their bytes.
Existing release assets are never overwritten. For partial upload, explicitly inspect and remove
incomplete assets before retrying. When public redistribution is not approved, use the local builder
with an approved private publication process instead.

For connected-side local collection with PowerShell 7.2+ on Windows:

```powershell
.\tools\New-AirGappedArtifactPackage.ps1 `
   -OutputPath 'C:\AirGapTransfer\FederalAVD-AirGapPrerequisites.zip' `
   -SourceRevision '<repository-release-tag-or-commit>' `
   -WinGetReleaseTag '<approved-stable-winget-tag>'
```

Omit `-WinGetReleaseTag` to select the latest stable WinGet release. WebRTC is included by default;
`-IncludeWebRtc:$false` omits it when the destination does not need WebRTC endpoints and produces an informational warning. Existing
local outputs require `-Force`. Failed final publication can leave incomplete output sets; inspect
and discard them before retrying.

#### Verify and Stage on High

Small packages publish the ZIP and `.zip.sha256`. Packages larger than 1.5 GiB publish numbered
parts, `.zip.parts.json`, and the complete ZIP's `.zip.sha256`, keeping each asset below 2 GiB.
Preserve every part and both manifests together; parts are not separately extractable ZIPs.
Use the matching mirrored release's joiner when reassembly is required:

```powershell
.\tools\Join-AirGappedArtifactPackage.ps1 `
   -PartsManifest 'C:\MirroredRelease\FederalAVD-AirGapPrerequisites.zip.parts.json'
```

The joiner verifies each part and the assembled ZIP. Independently compare the checksum with the
approved record; files and hashes received together do not establish provenance by themselves.
Before staging an ordinary or reassembled ZIP, verify its contents against the inventory:

```powershell
$zip = 'C:\MirroredRelease\FederalAVD-AirGapPrerequisites.zip'
$expected = ((Get-Content -LiteralPath "$zip.sha256" -Raw).Trim() -split '\s+')[0]
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) {
   throw 'Prerequisite ZIP checksum mismatch.'
}
Expand-Archive -LiteralPath $zip -DestinationPath 'C:\VerifiedPrerequisites'
$manifest = Get-Content 'C:\VerifiedPrerequisites\transfer-manifest.json' -Raw | ConvertFrom-Json
foreach ($item in $manifest.artifacts) {
   $path = Join-Path 'C:\VerifiedPrerequisites\artifacts' $item.fileName
   if ((Get-Item -LiteralPath $path).Length -ne $item.sizeBytes -or
      (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $item.sha256) {
      throw "Prerequisite integrity check failed: $($item.fileName)"
   }
}
```

After all checks pass, copy the four explicitly listed payloads into a clean customer artifact
root and follow [Stage and Upload on High](#stage-and-upload-on-high). Do not upload the outer ZIP,
unpack `Microsoft-WinGet.zip`, or add a combined customization. This is packaging validation, not
proof of successful target-cloud deployment or service support.

#### Other Release Candidates

Keep these separate and optional; they are not added to the prerequisite publisher:

| Candidate | Value and Review Boundary |
| --- | --- |
| Management-workstation tools | PowerShell 7, Az modules, optional Graph modules, and CLI/Bicep where used; include complete offline dependencies and record tested versions. |
| Hardening tools and content | LGPO and explicitly selected, approved STIG/baseline versions; keep OS applicability and baseline review separate from runtime prerequisites. |
| OS-specific servicing packages | Approved cumulative updates and their required servicing/checkpoint prerequisites; separate by Windows build and architecture rather than offering a universal patch bundle. |

Existing bundled policy templates already travel with repository source releases. Do not duplicate
target-cloud application or agent distribution merely to increase the contents of the transfer ZIP.

### Prepare and Select Files on Low

1. Copy only the required examples into the connected-side `customer/artifacts/` folder. Use a
   connected-side `customer/parameters/imageManagement/downloads.json` containing the selected
   download entries. Include each artifact's installer, configuration, policy templates, and
   dependencies before packaging. A folder containing only its installation script is not a
   complete application package. Follow the individual artifact READMEs.
2. From the repository root on low, package into a fresh working directory:

   ```powershell
   .\deployments\Update-ImageArtifacts.ps1 `
       -PackageOnly `
       -OutputPath 'C:\FederalAVD-PackageOutput'
   ```

   This can also download the public base Microsoft files listed above. Select the four optional
   installers only when you intend to transfer them; otherwise leave the base outputs on low.
   Downloaded sources are staged temporarily; do not assume they were saved back into
   `customer/artifacts/`. Select the completed outputs, not the low-side customer tree.
3. Create a **separate, fresh approved-transfer directory** and copy an explicit allowlist into
   it. For example, when the selected workload includes Teams and built-in UWP applications:

   ```powershell
   New-Item -Path 'C:\FederalAVD-ApprovedTransfer\artifacts' -ItemType Directory -Force
   Copy-Item -LiteralPath @(
       'C:\FederalAVD-PackageOutput\BuiltIn-UWP-Apps.zip'
       'C:\FederalAVD-PackageOutput\WebView2.exe'
       'C:\FederalAVD-PackageOutput\vc_redist.x64.exe'
       'C:\FederalAVD-PackageOutput\MsRdcWebRTCSvc.msi'
   ) -Destination 'C:\FederalAVD-ApprovedTransfer\artifacts\' -ErrorAction Stop
   ```

   This is an example selection, not a universal inventory. Remove unused items and explicitly
   add the other approved customer packages. Never copy the whole output folder or use
   `*.zip`: select `FSLogix.zip` explicitly only if you intend to transfer that optional installer.
   Include patches or other manually collected payloads in their complete artifact package.
4. Record each approved item's source, version, exact filename, SHA-256, high-side destination,
   and consuming artifact or deployment parameter. Retain licensing/approval evidence and verify
   publisher signatures where applicable. Include the repository release/commit and any
   transferred management-tool dependencies in this inventory. Do not include credentials or
   connected-side customer configuration in the repository transfer.
5. Transfer only the approved bundle through the authorized process. On high, verify the received
   files against the approved inventory and SHA-256 values before staging or uploading.

### Stage and Upload on High

Use a clean high-side customer root; do not mirror the low-side customer directory.
The package layout determines its destination:

| Transferred content | High-side destination | Upload behavior |
| --- | --- | --- |
| Selected prebuilt artifact ZIP, such as `BuiltIn-UWP-Apps.zip` or `Configure-EdgePolicy.zip` | `customer/artifacts/` root | Uploaded unchanged; do not wrap it in another artifact folder |
| Optional WebView2 installer and approved VC++/WebRTC replacements | `customer/artifacts/` root | Uploaded as loose files; customer VC++/WebRTC files override the bundled repository snapshots |
| Optional transferred AVD Agent MSI, Boot Loader MSI, `FSLogix.zip`, or `teamsbootstrapper.exe` | `customer/artifacts/` root, using the exact filenames above | Stage as individual base files; use the download-skipping workflow below to retain the selected versions |
| Complete unpackaged customer artifact, including its root script and all payloads | `customer/artifacts/<ArtifactName>/` | Compressed to `<ArtifactName>.zip` |

Choose either a prebuilt ZIP or its source folder for a given artifact, not both.
With `-CustomerRootPath`, substitute `<CustomerRootPath>\artifacts\` for `customer/artifacts/`.

**No customer `downloads.json` is needed on high for this workflow.** The repository's cloud-selected
base manifest provides the target-cloud Microsoft download sources; transferred customer packages
are already complete. Keep those base manifests in the repository. After deploying Image Management
and connecting to the target cloud, run from the repository root:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId '<artifactsStorageAccountResourceId>' `
    -CustomerDownloadsMode None
```

`-CustomerDownloadsMode None` defensively ignores any customer download overlay while retaining
customer artifact packages and the cloud-selected base downloads. It does **not** disable the
target-cloud base downloads.

Only add `-SkipDownloadingNewSources` after obtaining and staging every required base
file, using high-side sources or the optional low-to-high installers described above as applicable.
Use it when retaining transferred installer versions rather than downloading the cloud-linked
versions again. That switch skips **all** downloads; it does not obtain
missing files or validate that the selected workload is complete. A separately authored high-side
customer download overlay is an optional advanced mechanism for approved internal source
overrides, not a transfer requirement. Using one requires explicitly enabling customer merging
instead of `-CustomerDownloadsMode None`; never reuse the connected-side manifest.

Before building, confirm every selected artifact contains its required payloads, every referenced
blob is present, and required build/runtime endpoints are reachable. In particular, the built-in
Office installation still needs the target-cloud Office content endpoint; staging ODT alone is
not a complete offline Office installation. See
[Microsoft 365 Apps, Teams, and OneDrive](#microsoft-365-apps-teams-and-onedrive-air-gapped).

## First Deployment Checklist

Use this sequence for the first deployment. The sections later in this guide provide the package
inventories and parameter details for each step.

1. **Prepare the deployment workstation and approved transfer bundle.** Follow
   [Prepare the Low-to-High Transfer Bundle](#prepare-the-low-to-high-transfer-bundle).
   Transfer the repository, missing management tools, and only the selected complete customer
   packages and manual prerequisites. Do not transfer the entire local-package output or the
   connected-side customer `downloads.json`. Do not edit files under `customer-examples/`.
2. **Configure and connect with Azure PowerShell.** Follow the applicable
   [PowerShell connection article](#configure-and-connect-with-azure-powershell) to register the
   target cloud with `Add-AzEnvironment` and connect with `Connect-AzAccount`. Select the deployment
   subscription and verify the context before continuing. The placeholders below intentionally do
   not reproduce restricted environment values:

   ```powershell
   Get-AzEnvironment | Select-Object Name, ResourceManagerUrl
   Connect-AzAccount -Environment '<environment-name>'
   Set-AzContext -Subscription '<subscription-id>'
   Get-AzContext | Select-Object Name, Subscription, Environment
   ```

3. **Publish the guided portal forms.** After the PowerShell context shows the intended environment
   and subscription, run the publishing script from the repository root. It uses that active context
   to publish the core Template Specs into the target subscription. Publishing creates the forms; it
   does not deploy the workloads:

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

   Set `-createImageManagement` and `-createCustomImage` to `$false` when the verified marketplace
   image path meets the workload. Automated host pools are not supported in these clouds.

   Optionally publish `-createHostPoolPoc $true` for a disposable first-step validation. This
   publishes the **AVD Standard PoC** Template Spec inside the target cloud; it does not use Blue
   Button or another public portal link. Use this option only when the target region offers a
   `MicrosoftWindowsDesktop` / `office-365` SKU starting with `win11`, containing `avd` and `m365`,
   and excluding `entn` and `ltsc`, and the required AVD dependencies are available. The form
   selects the first match in reverse name order; the Bicep default is `win11-25h2-avd-m365`.
   After validating portal form publication, connectivity, Entra join, profile roaming, or SSO,
   delete the consolidated PoC resource group and clean up related directory or device records.
   Do not reuse or promote the PoC into a pilot or production environment. Return to this checklist
   and deploy a new environment through the full **AVD Host Pool** Template Spec.

   The standard [Template Spec publisher](design.md#deduplicated-template-spec-publisher)
   prefers self-contained templates and uses bundled linked artifacts only when size requires them.
   Both formats remain inside the target-cloud Template Spec without public downloads.
   Use `-WhatIf` and a separate test-name suffix first, and verify publication and actual
   deployments in the target enclave.

4. **Deploy prerequisites through Template Specs.** Deploy Networking only when an existing VNet
   and subnet are unavailable. For IL6 and IL7, deploy AVD Shared Services by default to
   establish centralized audit collection, operational monitoring, secrets protection, and key
   management before workload resources are created. Omit it only when the approved architecture
   already provides equivalent Key Vault, Log Analytics Workspace, DCR, DCE, diagnostic-settings,
   and key-management capabilities, and the control owners have documented how those shared
   services satisfy the applicable requirements. AVD Shared Services is a hard sequencing
   dependency before Image Management when artifact/build-log storage or gallery image versions
   use CMK, or when policy requires an existing Log Analytics Workspace.
   At **Review + create**, select **Create**. After each deployment is submitted, select **Download
   template and parameters** and save the generated parameter file under the matching
   `customer/parameters/` folder as described in the
   [Quick Start workflow](quick-start.md#3-prepare-the-repository-and-publish-deployment-forms).
5. **Deploy Image Management when a custom image is required.** Retain its
   `artifactsStorageAccountResourceId` output along with
   these output-to-input values required by Image Build:

   | Image Management output | Image Build parameter |
   | --- | --- |
   | `computeGalleryResourceId` | `computeGalleryResourceId` |
   | `artifactsBlobContainerUrl` | `artifactsContainerUri` |
   | `managedIdentityResourceId` | `userAssignedIdentityResourceId` |
   | `buildLogsStorageAccountResourceId` | `logStorageAccountResourceId` |
   | `imageBuildResourceGroupResourceId` | `imageBuildResourceGroupId` |

   The optional `Deploy-ImageManagement.ps1 -UpdateArtifacts` wrapper runs the updater without `-SkipDownloadingNewSources`, and it does not forward that option. In disconnected environments, upload with `Update-ImageArtifacts.ps1 -SkipDownloadingNewSources` after staging all required approved files; use `-PackageOnly` on a connected preparation machine when creating a local package.

6. **For a custom image, complete the artifact inventory and upload.** Review the
   [runtime prerequisites](#runtime-prerequisite-staging), the
   [air-gapped URL items](#items-downloaded-automatically-from-air-gapped-network-urls), and any
   copied customer-example artifacts. Upload the staged content:

   ```powershell
   .\deployments\Update-ImageArtifacts.ps1 `
       -StorageAccountResourceId '<artifactsStorageAccountResourceId>' `
       -CustomerDownloadsMode None
   ```

   If the management workstation cannot reach the approved air-gapped software distribution
   endpoints, obtain and stage the required target-cloud files first, then add
   `-SkipDownloadingNewSources`. Do not use public low-side substitutes.
   To deploy selected packages after VM creation, verify that Compute Gallery VM Applications are
   available in the target cloud and continue with the
   [VM Application publishing guide](vm-applications.md). The publisher uses only pre-staged blobs,
   managed identity, and the active cloud's storage endpoint suffix.
7. **Build the custom image when required.** In the Custom Image Template Spec form, use the outputs from Image
   Management. On **Image Customizations**, set **Download Microsoft Sources from Web** to **No**
   (`downloadLatestMicrosoftContent = false`). Under **VDI Optimizations**, select **Air-gapped /
   restricted network** (`vdiOptimizationAirGapped = true`). Use the uploaded installers and verify
   any remaining in-cloud content dependencies, including the Office payload source described
   below. Save the generated parameters under `customer/parameters/imageBuild/`, and retain
   `customImageResourceId`.
8. **Deploy the standard host pool.** Select either the verified marketplace image or the custom
   gallery image. Provide internally hosted
   `agentDownloadUrl` and `agentBootLoaderDownloadUrl` values when the default cloud endpoints are
   unavailable as described under [Session Host Deployment](#session-host-deployment), save the
   generated parameters under `customer/parameters/hostpools/`, and deploy.
9. **Verify without public dependencies.** Confirm session hosts report **Available**, users can
   launch the required applications, and no image-build or session-host step attempted to reach a
   public internet endpoint.

Blue Button links are not available in Secret or Top Secret. Use Template Specs for the guided
first deployment and the saved parameter files for later PowerShell or CI/CD deployments.

> **Compliance posture:** The templates do not grant an authorization or certification. Step 1 is
> the recommended IL6/IL7 baseline because its logging, monitoring, secrets, and key-management
> capabilities provide implementation evidence for controls including AU-2, AU-3, AU-12, SI-4,
> IA-5, and SC-12. An authorizing official or control owner must validate any equivalent shared
> services and residual gaps. See [Compliance](compliance.md).

## Network Requirements & Documentation

Use the references below when designing routing, firewall rules, private endpoints, DNS, and service
connectivity. They are grouped by purpose so the PowerShell connection articles above remain focused
on configuring the Az environment and publishing Template Specs.

### General Cloud Environment Differences

These cloud-wide references document service availability and differences from global Azure,
including cloud-specific portals, endpoints, and service behavior:

> **Access note:** These Microsoft documentation links require authorized Microsoft access.

- **[Azure Government Secret differences from global Azure](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/overview/azure-government-secret-differences-from-global-azure?branch=live)**
- **[Azure Government Top Secret differences from global Azure](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/overview/azure-government-top-secret-differences-from-global-azure?branch=live)**

### Azure Virtual Desktop Service Requirements

Session hosts require access to Azure Virtual Desktop service endpoints, including the AVD Agent
installer sources and service FQDNs. Use the cloud-specific AVD references for the authoritative
network requirements, required URLs, and installer permalinks:

> **Access note:** These Microsoft documentation links require authorized Microsoft access.

- **[Azure Government Secret AVD Service Documentation](https://review.learn.microsoft.com/en-us/microsoft-government-secret/azure/azure-government-secret/services/virtual-desktop-infrastructure/virtual-desktop?branch=live)** - Includes required endpoints and AVD Agent installer download URLs
- **[Azure Government Top Secret AVD Service Documentation](https://review.learn.microsoft.com/en-us/microsoft-government-topsecret/azure/azure-government-top-secret/services/virtual-desktop-infrastructure/virtual-desktop?branch=live)** - Includes required endpoints and AVD Agent installer download URLs

### SHR Two-Timer Prerequisites

SHR uses native initiation and reconciliation timers. The
[Functions runtime natively supports timer triggers](https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-register);
SHR no longer needs a Queue binding, Queue endpoint/private DNS, extension bundle download or
prebuilt queue-extension package. This removes that transport dependency, not the underlying
Functions, identity, Blob/Table or management-plane dependencies.
Do not infer Secret or Top Secret availability from a successful Commercial deployment.

| Inventory group | Required content or local verification |
| --- | --- |
| Manually staged | Matching repository/template release, generated ARM, Portal form and complete SHR shared code/modules; no separate queue-extension ZIP or NuGet restore is required |
| Internally deployed | Full Template Spec or PowerShell deployment using approved management endpoints; preserve both timer bindings and the exact code release |
| Platform/runtime | Confirm the enclave supports the selected Functions/PowerShell version, native timer indexing and Blob-backed timer coordination |
| Identity and private connectivity | Verify managed identity, approved Azure management/Graph/Key Vault endpoints, private Blob/Table DNS/routing and data-plane roles |
| Durable state | Verify conditional Table writes, retained operation/recovery rows and Blob host locks; do not delete state during migration |
| Unresolved until tested locally | Cold restart, worker interruption/lease expiry, sparse-schedule progression, idle lookup behavior, safe cleanup and Portal rendering |

These are platform/code-transfer prerequisites, separate from image-management `downloads.json`.
The current SHR PowerShell requirements file is empty; future managed dependencies require their
own approved offline sourcing. Do not deploy until unresolved target-cloud checks are completed.
See [upgrade and live validation](../deployments/add-ons/sessionHostReplacer/docs/deployment-guide.md#upgrading-an-existing-deployment).

### Private Endpoint DNS

The FederalAVD Networking Template Spec is the supported way to create missing private DNS zones.
Its Bicep derives cloud-specific names from the connected Azure environment and maintained mappings,
so operators do not need to reproduce protected Secret or Top Secret values. In the form, select
existing enterprise zones or choose **Deploy any missing Private DNS Zones**, link them to the new
or existing VNet, and retain the `privateDnsZoneResourceIds` output for later deployments.

Create or select only the zones required by enabled features:

| Networking parameter | Required when |
| --- | --- |
| `createAzureBackupZone` | Azure Backup uses a private endpoint |
| `createAzureBlobZone` | Blob storage uses a private endpoint |
| `createAzureFilesZone` | Azure Files, including FSLogix storage, uses a private endpoint |
| `createAzureQueueZone` | Queue storage uses a private endpoint |
| `createAzureTableZone` | Table storage uses a private endpoint |
| `createAzureKeyVaultZone` | Key Vault uses a private endpoint |
| `createAvdFeedZone` | AVD Private Link is enabled for the workspace feed or connections |
| `createAvdGlobalFeedZone` | AVD Private Link is enabled for global feed discovery |
| `createAzureWebAppZone` | Function Apps or Web Apps use a private endpoint |

Every private endpoint needs a matching zone linked to the workload VNet or to the DNS resolver
serving that VNet. Private endpoints are not a substitute for DNS configuration.

The employee-only Microsoft references below remain authoritative for validating the resulting
zone values and target-cloud behavior. Do not reuse Azure Commercial or Azure Government zone names
in Secret or Top Secret:

- **[Azure Government Secret private endpoint DNS](https://review.learn.microsoft.com/microsoft-government-secret/azure/azure-government-secret/services/networking/private-link/private-endpoint-dns)**
- **[Azure Government Top Secret private endpoint DNS](https://review.learn.microsoft.com/microsoft-government-topsecret/azure/azure-government-top-secret/services/networking/private-link/private-endpoint-dns)**

> **Access note:** These references are available only to authorized Microsoft employees. This
> repository intentionally does not reproduce restricted endpoints, required URL lists, private DNS
> zone values, or locations. If you cannot access the links, use Microsoft Learn inside the target
> environment or contact the environment support team.

## Session Host Deployment

During session host deployment (host pool creation and Session Host Replacer operations), the AVD Agent and Boot Loader must be installed on each session host.

**Download Behavior:**

**AVD Agent Boot Loader:**

- If `agentBootLoaderDownloadUrl` parameter is provided → uses the custom URL
- If `agentBootLoaderDownloadUrl` is empty (default) → uses the `https://aka.<cloudsuffix>/RdAgentBootLoader_latest` permalink (see network requirements documentation above)

**AVD Agent:**

1. Downloads and installs from `agentDownloadUrl` first, or the cloud-specific default URL when no override is supplied.
2. If the URL download or installation fails, discovers an installer through the host pool API endpoint and tries to download and install it. If both sources fail, deployment stops. MSI exit code `3010` (restart required) counts as success.

A successful install from an internally hosted URL avoids broker download discovery. The URL is not
an exclusive-source setting: failures still trigger endpoint access, which must remain within the
target cloud's approved network boundary. Boot Loader failures do not trigger agent-source fallback.

| Component | Storage Account</br>Provided | Instructions |
| :-- | :--: | :-- |
| **AVD Agent &</br>Boot Loader** | Yes | Running `Update-ImageArtifacts.ps1` automatically downloads the AVD Agent and Bootloader from the air-gapped cloud URLs and uploads them to the artifacts storage account — no manual steps required. After running the script, set `agentBootLoaderDownloadUrl` and `agentDownloadUrl` to the corresponding blob storage URLs (e.g., `https://<storageAccount>.blob.<env-suffix>/artifacts/Microsoft.RDInfra.RDAgentBootLoader.Installer-x64.msi`) to override the default permalinks.<br/><br/>If the air-gapped URLs are not reachable from the management system, download both MSI files manually, place them in `customer/artifacts/`, and run `Update-ImageArtifacts.ps1 -SkipDownloadingNewSources`.<br/><br/>**Note:** The Agent uses your configured URL first. Download or installation failure triggers host pool API endpoint discovery and another installation attempt. See [Parameters](parameters.md) for details. |
| **AVD Agent &</br>Boot Loader** | No | The deployment uses the default cloud-specific permalinks (see network requirements above) for both components. For the Agent, download or installation failure triggers host pool API endpoint discovery and another installation attempt. |

📖 **Parameter Reference:** See
[Host Pool Deployment - Air-Gapped Cloud Support](hostpool-deployment.md#restricted-cloud-dependencies).

---

## Custom Image Build

> **Use this section when the workload requires a custom image.** Microsoft 365 Apps, Teams,
> OneDrive, software unavailable in the target cloud, and substantial preconfiguration should be
> installed in the golden image because public internet downloads are unavailable at session-host
> runtime. A plain Windows workload may instead use a marketplace image after its SKU and AVD
> bootstrap dependencies are verified in the target cloud. For M365-specific requirements, see
> [Microsoft 365 Apps, Teams, and OneDrive](#microsoft-365-apps-teams-and-onedrive-air-gapped).

### How the Downloads Configuration Works

The `Update-ImageArtifacts.ps1` script automatically selects the correct downloads configuration file from `deployments/shared/data/` based on the connected Azure environment:

| Azure Environment | Base File |
| --- | --- |
| AzureCloud / AzureUSGovernment | `deployments/shared/data/public.downloads.parameters.json` |
| Azure Government Secret (IL6) | `deployments/shared/data/secret.downloads.parameters.json` |
| Azure Government Top Secret (IL7) | `deployments/shared/data/topsecret.downloads.parameters.json` |

The secret and top secret files are already in the repository. Each entry either has a
target-cloud URL (downloaded when reachable) or an **empty `DownloadUrl`** (stage the file manually
when its feature is selected). Verify reachability rather than assuming an endpoint is available.

**Do not create or transfer a customer `downloads.json` for the standard high-side workflow.**
Download and package optional customer software on low, transfer only approved complete packages,
and use `-CustomerDownloadsMode None` on high. The cloud-selected base manifest remains active.
See [Prepare the Low-to-High Transfer Bundle](#prepare-the-low-to-high-transfer-bundle).

> **WingetId entries require public network access and must not execute on high.** Resolve them on
> low and transfer complete approved packages, including dependencies. A deliberately maintained
> high-side overlay for approved internal sources is optional and separate from this workflow;
> never copy the example or low-side customer manifest into the high-side customer location.

---

### Customer-Example Artifacts With Public Download Sources

`customer-examples/parameters/imageManagement/downloads.json` (a separate, optional overlay
file — distinct from the repo's built-in `secret`/`topsecret` base files above) contains
download entries pointing at public internet endpoints (GitHub, vendor CDNs, Microsoft/Google
update services, the Store, etc.). Use it only on low to prepare selected customer artifacts;
do not transfer it into the high-side customer location. For example:

| Artifact | What to pre-stage | Public source (download on a connected system) |
| --- | --- | --- |
| [Adobe-Acrobat-Reader-DC](../customer-examples/artifacts/Adobe-Acrobat-Reader-DC/README.md) | Full x64 installer as `AcrobatRdrDCx64.exe`, not the Store download bootstrapper | WinGet `Adobe.Acrobat.Reader.64-bit` from source `winget`, resolving to Adobe's versioned CDN installer; see the artifact README for direct download and transfer instructions |
| [Configure-AVDSessionHostPolicy](../customer-examples/artifacts/Configure-AVDSessionHostPolicy/README.md) | Complete artifact with `AdminTemplates` ADMX, English ADML, and MIT notice | Already bundled from Microsoft Azure/RDS-Templates; no runtime CAB download |
| [Configure-EdgePolicy](../customer-examples/artifacts/Configure-EdgePolicy/README.md) | Complete artifact with `AdminTemplates` ADMX, English ADML, and provenance notice | Already bundled; reviewed refresh resolves and validates Microsoft's CAB on a connected system |
| [Configure-ChromePolicy](../customer-examples/artifacts/Configure-ChromePolicy/README.md) | Complete artifact with `AdminTemplates` ADMX, English ADML, and provenance notice | Already bundled, including `google.admx`; reviewed refresh selects English Windows files from Google's ZIP |
| [Configure-Office365Policy](../customer-examples/artifacts/Configure-Office365Policy/README.md) | Complete artifact with `AdminTemplates` ADMX, English ADML, and provenance notice | Already bundled; reviewed refresh self-extracts Microsoft's signed EXE on a connected system |
| [Microsoft-WSL2](../customer-examples/artifacts/Microsoft-WSL2/README.md) | `WSL-x64.msi` and exactly one distribution package; Rocky Linux 9 uses `Rocky-9-WSL-Base.latest.x86_64.wsl` | Microsoft WSL GitHub release plus the selected distribution's Microsoft or Rocky Linux source; use the artifact README's exact staging and checksum instructions |

The example `downloads.json` is the maintained inventory of optional public download sources and destination
filenames; the four bundled policy folders need no download entries. On a connected management system, it can download and package other selected items
automatically on low. Bundle the downloaded payload beside its artifact script before packaging,
then transfer only the selected complete artifact ZIP, or the complete source folder. Place ZIPs
at the high-side artifact root and source folders under their artifact names. Run
`Update-ImageArtifacts.ps1 -CustomerDownloadsMode None` with the required storage-account parameter
so cloud-specific base downloads still run. The four listed policy scripts only copy their bundled
ADMX and English ADML; they never download or extract a source package on the image VM. Missing
required files fail the artifact. See [bundled policy templates](artifact-authoring-reference.md#bundled-policy-templates)
for refresh and migration requirements.

The other Configure policy examples do not require a separately downloaded template package:

| Artifact | Template source |
| --- | --- |
| [Configure-OneDrivePolicy](../customer-examples/artifacts/Configure-OneDrivePolicy/README.md) | Copies `OneDrive.admx` and its ADML files from the installed OneDrive client |
| [Configure-WindowsUpdatePolicy](../customer-examples/artifacts/Configure-WindowsUpdatePolicy/README.md) | Uses Windows Update policy definitions included with Windows |

For other customer-example artifacts, prepare the complete selected package on low using its README.
Review its payload for target-cloud suitability before transfer. Add `-SkipDownloadingNewSources`
on high only after all required target-cloud base files are also staged; pre-staging one customer
artifact is not a reason to suppress the remaining base downloads.

---

### Runtime Prerequisite Staging

These entries have empty `DownloadUrl` values in the Secret and Top Secret base manifests; no
public download is attempted there. VC++ and WebRTC snapshots are already staged from repository
artifacts. Add approved replacements or missing WebView2 to `customer/artifacts/` before running
`Update-ImageArtifacts.ps1` when the source image requires them.

| Software | Destination Filename | Place In | Notes |
| --- | --- | --- | --- |
| **WebView2 Runtime** | `WebView2.exe` | `customer/artifacts/` | Required runtime, not a mandatory blob when already installed. Use the [standalone x64 offline installer](https://go.microsoft.com/fwlink/?linkid=2124701), not the online bootstrapper, when installation or servicing is needed. |
| **Visual Studio Redistributables** | `vc_redist.x64.exe` | Repository snapshot; optional override in `customer/artifacts/` | Required x64 runtime. Installed 14.x runtimes are reused. [Official refresh source](https://aka.ms/vs/17/release/vc_redist.x64.exe). |
| **Remote Desktop WebRTC Service** | `MsRdcWebRTCSvc.msi` | Repository snapshot; optional override in `customer/artifacts/` | Required when explicitly selected for supported Linux thin clients or other approved WebRTC endpoints, independently of cloud. [Official refresh source](https://aka.ms/msrdcwebrtcsvc/msi). |

See the [prerequisite inventory](../deployments/shared/data/prerequisite-packages.json) for the
bundled installer versions, sizes, and hashes. The shared refresh script updates that inventory
with the installers; the guide does not duplicate changing snapshot details.

> **Transfer tip:** Verify the actual image's runtime versions first. Transfer missing installers or
> approved servicing replacements only; bundled VC++ and WebRTC snapshots already follow the code
> mirror. Runtime presence does not prove that the image meets the latest servicing baseline.

---

### Items Downloaded Automatically from Air-Gapped Network URLs

The following artifacts have working URLs in the secret and top secret downloads files (using air-gapped cloud endpoints). `Update-ImageArtifacts.ps1` downloads them automatically when the URLs are reachable from the management system:

| Software | Destination Filename | Air-Gapped URL Pattern |
| --- | --- | --- |
| **AVD Agent** | `Microsoft.RDInfra.RDAgent.Installer-x64.msi` | `aka.<env-suffix>/RdAgent_latest` |
| **AVD Agent Bootloader** | `Microsoft.RDInfra.RDAgentBootloader.Installer-x64.msi` | `aka.<env-suffix>/RdAgentBootLoader_latest` |
| **Office 365 Deployment Tool** | `Office365DeploymentTool.exe` | `officexo.azurefd.<env-suffix>/...` |
| **OneDrive** | `OneDriveSetup.exe` | `update.azure.odsync.<env-suffix>/...` |
| **Teams Bootstrapper** | `teamsbootstrapper.exe` | `statics.teams.<env-suffix>/...` |
| **Teams 64-bit MSIX** | `MSTeams-x64.msix` | `statics.teams.<env-suffix>/...` |
| **FSLogix** | `FSLogix.zip` | `aka.<env-suffix>/FSLogix_latest` |

> **Note:** The AVD Agent and Bootloader are not used during custom image builds — they are included in this upload so that `agentDownloadUrl` and `agentBootLoaderDownloadUrl` host pool parameters can reference them from the artifacts storage account instead of relying on the permalink.

If these URLs are not reachable from your management system, download the files manually from the appropriate air-gapped cloud software distribution site and place them in `customer/artifacts/` before running with `-SkipDownloadingNewSources`.

The AVD Agent, Boot Loader, FSLogix, and Teams bootstrapper can also be transferred from low
when desired. Their availability within high means transfer is normally unnecessary, but a
newer low-side release may help troubleshoot a new issue or test a potential fix. See
[Prepare the Low-to-High Transfer Bundle](#prepare-the-low-to-high-transfer-bundle) for filenames
and staging requirements. To retain those selected versions, stage all required base files
before using `-SkipDownloadingNewSources`; transferring one installer is not a reason to skip
downloads for missing dependencies.

---

### Upload Artifacts to Storage

After placing manual files and (optionally) allowing the script to download air-gapped-URL items:

```powershell
Connect-AzAccount -Environment '<environment-name>'
Set-AzContext -Subscription "<subscription-id>"

.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId "<artifactsStorageAccountResourceId>" `
    -CustomerDownloadsMode None
```

The script automatically detects the connected environment and selects the correct base downloads file (`secret` or `topsecret`). Items with working air-gapped cloud URLs (AVD Agent, FSLogix, Teams, OneDrive, Office ODT) are downloaded automatically. Items with empty `DownloadUrl` (WebView2, vc_redist, MsRdcWebRTCSvc) and manually staged files in `customer/artifacts/` are packaged and uploaded as-is without a download attempt.

> **If air-gapped network URLs are not reachable** from your management system, first obtain and
> stage the required files from high-side distribution or the optional low-to-high sources
> described above, then add `-SkipDownloadingNewSources`. The optional transfer guidance applies
> only to the AVD Agent, Boot Loader, FSLogix, and Teams bootstrapper; obtain Office, OneDrive,
> and Teams MSIX from target-cloud sources.

The `artifactsStorageAccountResourceId` is an output of the imageManagement deployment. See [Quick Start — Build and customize](quick-start.md#path-c--build-and-customize).

---

### Image Build Parameter Notes

In air-gapped environments, set `downloadLatestMicrosoftContent = false` (default) and provide
`artifactsContainerUri` for the populated storage container. This selects staged Microsoft
installers, not an entirely network-independent installation. Verify remaining approved in-cloud
dependencies, especially the Office content endpoint described in
[Microsoft 365 Apps, Teams, and OneDrive](#microsoft-365-apps-teams-and-onedrive-air-gapped).

---

### Windows Updates (air-gapped)

Air-gapped environments have two options for patching the golden image during an image build:

#### Option 1 - WSUS (Recommended When Available)

The image build template has native WSUS support. Set the following parameters in your image build parameter file:

```json
"updateService": { "value": "WSUS" },
"wsusServer":    { "value": "https://wsus.corp.contoso.com:8531" }
```

During the build, the image VM will contact your WSUS server and install all approved updates for its hardware group — no pre-staging or manual file handling required. This is the preferred path for organizations that already operate a WSUS server in the air-gapped enclave.

> **Note:** `installUpdates` defaults to `true`. Set it to `false` only if you want to skip the Windows Update step entirely (e.g., the image is already fully patched).

**Note:** WSUS patches OS components and Win32 applications but does **not** update built-in UWP apps (Calculator, Notepad, Snipping Tool, etc.). See [Built-in UWP apps and codec extensions](#built-in-uwp-apps-and-codec-extensions) below for the separate update workflow required regardless of which patching option you use.

#### Option 2 - Offline Artifacts (No WSUS)

When a WSUS server is not available, each security component is pre-staged manually on a machine
with internet access, transferred to the air-gapped network, and installed via its artifact during
the image build. No internet access is needed at image build time.

##### Monthly Update Checklist - No WSUS

On or after Patch Tuesday (second Tuesday of each month), refresh each of the following
components. Detailed steps for each are in the sub-sections below.

| Component | Artifact | Source |
| --- | --- | --- |
| **Windows Cumulative Update** | `Windows-Catalog-Updates` | [Microsoft Update Catalog](https://www.catalog.update.microsoft.com/) |
| **.NET Framework Cumulative Update** | `Windows-Catalog-Updates` | Microsoft Update Catalog |
| **.NET 8 / .NET 9 / .NET 10** *(if installed on image)* | `Windows-Catalog-Updates` | Microsoft Update Catalog |
| **Visual C++ Redistributable** | `Microsoft-VCRedistributable` | [`aka.ms` permalink](https://aka.ms/vs/17/release/vc_redist.x64.exe) — no KB, always re-download |
| **Microsoft Edge Enterprise** | `Microsoft-Edge-Enterprise` | [Edge Enterprise download page](https://www.microsoft.com/en-us/edge/business/download) — see [Microsoft Edge section](#microsoft-edge-air-gapped) below |

> **Office, Teams, OneDrive, FSLogix** are not part of this monthly rotation — they are installed
> from pre-staged installers and updated on their own schedules. See the sections below.

#### Windows, .NET Framework, and .NET runtime patches

Use the `Windows-Catalog-Updates` example artifact to install `.msu` patch files downloaded from
the [Microsoft Update Catalog](https://www.catalog.update.microsoft.com/). No internet access is
required at image build time.

📖 **Artifact reference:** [Windows-Catalog-Updates README](../customer-examples/artifacts/Windows-Catalog-Updates/README.md) — includes full instructions for finding KB numbers and downloading from the Catalog.

Download the following from a system with internet access and stage them in
`customer/artifacts/Windows-Catalog-Updates/` using numeric prefixes to control installation
order:

| Prefix | What to download | How to find it |
| --- | --- | --- |
| `01-CU-KB#####-x64.msu` | **Cumulative Update** for your Windows version | Search the Catalog for your OS (e.g., `windows 11, version 24H2 for x64`). Pick the current-month `B`-channel row from the [Windows 11 release health page](https://learn.microsoft.com/en-us/windows/release-health/windows11-release-information). |
| `02-dotNETFW-KB#####-x64.msu` | **.NET Framework Cumulative Update** | Open any recent KB article for your OS — e.g., [KB5101001 for Windows 11 24H2 (July 2026)](https://support.microsoft.com/en-us/servicing/dotnetframework/windows-11/24h2/2026/07/july-14-2026-kb5101001-cumulative-update-for-net-framework-3-5-and-4-8-1-for-windows-11-version-24h2) — then use the left-hand navigation to select the latest non-preview month. Search the Catalog for that KB number. |
| `03-dotNET8-KB#####-x64.msu` *(if applicable)* | **.NET 8 / .NET 9 / .NET 10 runtime security update** | Search the Catalog for `YYYY-MM .net` (e.g., `2026-08 .net`). Only include if that runtime version is installed on the image — run `dotnet --list-runtimes` on the current image to check. |

> **Servicing Stack Update (SSU):** Windows 11 24H2 and Windows 10 21H2+ bundle the SSU inside
> the monthly CU — a separate SSU file is not required unless the Windows release health page
> lists a standalone SSU with a release date newer than the CU. See the
> [Windows-Catalog-Updates README](../customer-examples/artifacts/Windows-Catalog-Updates/README.md)
> for full SSU guidance.

**Folder layout example:**

```text
customer\artifacts\Windows-Catalog-Updates\
    Install-WindowsCatalogUpdates.ps1
    01-CU-KB5058411-x64.msu
    02-dotNETFW-KB5058413-x64.msu
    03-dotNET8-KB5058414-x64.msu        <- only if .NET 8 is installed on the image
```

**To stage and upload each month:**

1. Download the required `.msu` files from the Catalog (see table above).
2. Copy the `Windows-Catalog-Updates` folder to the air-gapped network under `customer/artifacts/`.
3. Upload to the artifacts storage account:

   ```powershell
   .\deployments\Update-ImageArtifacts.ps1 `
       -StorageAccountResourceId "<artifactsStorageAccountResourceId>" `
       -CustomerDownloadsMode None
   ```

   > **If base download endpoints are unreachable,** stage all required target-cloud files through
   > approved internal sources before adding `-SkipDownloadingNewSources`. The transferred patch
   > package alone does not supply those base files.

> **Reboot required after patch installation:** Windows cumulative updates almost always
> require a reboot to finish applying. Set **`"restart": true`** on the
> `Windows-Catalog-Updates` entry in your image build `customizations` parameter so the
> build VM reboots before subsequent steps run:
>
> ```json
> {
>   "name": "Windows-Catalog-Updates",
>   "blobNameOrUri": "Windows-Catalog-Updates.zip",
>   "restart": true
> }
> ```

**Refresh cadence:** Replace patch files each month. The script installs all files present in the
folder and skips already-installed patches via exit code — including a superseded patch is harmless.

#### Visual C++ Redistributable

The `Microsoft-VCRedistributable` example artifact installs the Visual C++ Redistributable during
an image build. Unlike Windows patches, there is no KB number or fixed Patch Tuesday cadence —
Microsoft does not publish a version number or changelog on the
[download page](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist?view=msvc-170).
The `aka.ms` permalink always serves the latest release, so the correct approach is to
re-download before every image build.

📖 **Artifact reference:** [Microsoft-VCRedistributable README](../customer-examples/artifacts/Microsoft-VCRedistributable/README.md)

**To pre-stage and upload before each image build:**

1. On a machine with internet access, download the latest installer:

   ```text
   https://aka.ms/vs/17/release/vc_redist.x64.exe
   ```

   Also download `https://aka.ms/vs/17/release/vc_redist.x86.exe` if 32-bit applications on
   the image require it.

2. Place the file(s) in the artifact folder:

   ```text
   customer\artifacts\Microsoft-VCRedistributable\
       Install-MicrosoftVCRedistributable.ps1
       vc_redist.x64.exe
   ```

3. Copy the folder to the air-gapped network under `customer/artifacts/`.

4. Upload to the artifacts storage account:

   ```powershell
   .\deployments\Update-ImageArtifacts.ps1 `
       -StorageAccountResourceId "<artifactsStorageAccountResourceId>" `
       -CustomerDownloadsMode None
   ```

   > **If base download endpoints are unreachable,** stage all required target-cloud files through
   > approved internal sources before adding `-SkipDownloadingNewSources`. The transferred
   > redistributable package alone does not supply those base files.

> **Refresh cadence:** Re-download before every image build. If the image already has a newer
> release installed, the installer exits with code `1638` (already current) and no change is
> made — re-downloading every build is safe and ensures you are never behind.

#### Built-in UWP apps and codec extensions

> **WSUS does not update built-in UWP apps.** Windows Update and WSUS patch OS components and
> Win32 applications but do not update Store-distributed UWP apps such as Calculator, Notepad,
> Snipping Tool, Clipchamp, or codec extensions. Keeping these apps current — for new
> functionality or to mitigate Store-app vulnerabilities — requires the workflow below,
> regardless of which patching option above you use.

The `BuiltIn-UWP-Apps` artifact (Calculator, Paint, Snipping Tool, Notepad, Clipchamp, Photos,
Sticky Notes, Windows Terminal, and codec extensions) uses `WingetId` entries that require
internet access. The recommended approach is to build the artifact zip on a connected machine,
transfer only the zip to the air-gapped side, and upload it directly.
The runtime installer upgrades only apps already provisioned in the image by default.
To add absent apps intentionally, pass `-InstallMissing` in the customization arguments.
This is image-baseline selection, not enforcement of individual users' uninstall choices;
see the [artifact instructions](../customer-examples/artifacts/BuiltIn-UWP-Apps/README.md).

##### Step 1 - Build the Zip on a Connected Machine

1. On low, copy the artifact folder into the connected-side customer folder:

   ```powershell
   Copy-Item -Recurse -Path "customer-examples\artifacts\BuiltIn-UWP-Apps" `
       -Destination "customer\artifacts\" -Force

   ```

   The artifact folder supplies `Install-BuiltinUwpApps.ps1`. Create or merge a connected-side
   `customer/parameters/imageManagement/downloads.json` containing only the selected
   `BuiltIn-UWP-Apps` entries from the example downloads file. Those entries supply the
   `WingetId` and `WingetPreserveLayout` settings. This customer manifest stays on low.

2. Run `Update-ImageArtifacts.ps1` in local package mode. This does not require an Azure login,
   subscription, or storage account:

   ```powershell
   .\deployments\Update-ImageArtifacts.ps1 `
       -PackageOnly `
       -OutputPath "C:\FederalAVD-PackageOutput"
   ```

   Run from the repository root. The script downloads the selected UWP packages, deduplicates
   shared dependencies, and writes `C:\FederalAVD-PackageOutput\BuiltIn-UWP-Apps.zip`.
   It also processes the public base downloads; do not transfer the entire output directory.

   To use a connected Azure storage account instead, run the script with
   `-StorageAccountResourceId "<connectedStorageAccountResourceId>"`, then download
   `BuiltIn-UWP-Apps.zip` from its `artifacts` blob container.

##### Step 2 - Transfer to the Air-Gapped Network

Select only `BuiltIn-UWP-Apps.zip` from the working output for this artifact's transfer.
The full folder structure with all MSIX packages and shared dependencies is already inside it.
Add it to the [approved transfer inventory](#prepare-the-low-to-high-transfer-bundle), verify its
hash after transfer, and leave the customer download manifest and unrelated public base outputs
on low. Other workload dependencies need their own explicit inventory entries.

##### Step 3 - Upload to the Air-Gapped Storage Account

###### Option A - Script Upload (Recommended)

Place `BuiltIn-UWP-Apps.zip` in the **root** of `customer/artifacts/` on the air-gapped machine
(not inside a sub-folder):

```text
customer\artifacts\
    BuiltIn-UWP-Apps.zip    <- transferred zip, placed at root level
    Windows-Catalog-Updates\
    Microsoft-VCRedistributable\
    ...other folders...
```

Then run `Update-ImageArtifacts.ps1` without a customer downloads manifest on high:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId "<artifactsStorageAccountResourceId>" `
    -CustomerDownloadsMode None
```

Because `BuiltIn-UWP-Apps.zip` is a root-level file (not a sub-folder), the script copies it
directly to the upload staging area without re-zipping and uploads it to the air-gapped storage
account. Customer download entries are ignored, so no winget lookup is attempted. The cloud-selected
base downloads still run. Add `-SkipDownloadingNewSources` only after the required target-cloud
base files have also been obtained and staged through approved internal sources.

###### Option B - Manual Portal Upload

In the Azure Portal, navigate to the air-gapped artifacts storage account →
**Storage browser → Blob containers → artifacts** and upload `BuiltIn-UWP-Apps.zip` directly.

> **Refresh cadence:** Repeat steps 1-3 periodically to pick up updated app versions. The
> connected-side script run always pulls the latest versions available from the Store at the
> time it runs. MSIX packages include the app version in the filename.

---

### Microsoft Edge (air-gapped)

The `Microsoft-Edge-Enterprise` example artifact installs the Edge Enterprise MSI during an image build. In connected environments, `Update-ImageArtifacts.ps1` downloads the installer automatically from Microsoft. In air-gapped environments, you pre-stage the installer manually.

> **WSUS alternative:** If your WSUS server has the **Microsoft Edge** product category enabled and approved, Edge updates will be installed automatically during the Windows Update step of the image build — no artifact needed. Check WSUS → Products and Classifications → Products → Microsoft Edge to confirm. If Edge is not synced through WSUS, use the artifact below.

📖 **Artifact reference:** [Microsoft-Edge-Enterprise README](../customer-examples/artifacts/Microsoft-Edge-Enterprise/README.md)

**To use in an air-gapped image build:**

1. On any system with internet access, download the Edge Enterprise MSI from the [Microsoft Edge Enterprise download page](https://www.microsoft.com/en-us/edge/business/download):
   - Architecture: **x64**
   - Channel: **Stable**
   - File type: **MSI**

2. Place the MSI in the artifact folder alongside the install script:

   ```text
   customer\artifacts\Microsoft-Edge-Enterprise\
      Deploy-MicrosoftEdgeEnterprise.ps1
       MicrosoftEdgeEnterpriseX64.msi
   ```

3. Copy the folder to the air-gapped network and place it under `customer/artifacts/`.

4. Upload to the artifacts storage account:

   ```powershell
   .\deployments\Update-ImageArtifacts.ps1 `
       -StorageAccountResourceId "<artifactsStorageAccountResourceId>" `
       -CustomerDownloadsMode None
   ```

   > **If base download endpoints are unreachable,** stage all required target-cloud files through
   > approved internal sources before adding `-SkipDownloadingNewSources`. The transferred Edge
   > package alone does not supply those base files.

> **Refresh cadence:** Replace the MSI with the latest stable release monthly, then repeat steps 3-4. The script detects the installed version and skips installation if Edge is already up to date.

---

### Microsoft 365 Apps, Teams, and OneDrive (air-gapped)

> **Custom image is required.** In air-gapped clouds, Microsoft 365 Apps (Office), New Teams for VDI, and OneDrive cannot be reliably installed at session host runtime — AGC has specific offline installation requirements for these products, and the runtime environment on a session host does not satisfy them. **Baking these into a custom image is the correct and supported approach.** This solution handles the offline installation automatically once you stage the installers.

#### Why a custom image is required

The Microsoft documentation for Microsoft 365 Apps in Azure Government Classified (AGC) environments calls out specific installation methods, channel configurations, and activation endpoints that differ from commercial and unclassified government deployments. Installing Office at session host runtime (post-image) is not a supported path in these environments. The same applies to New Teams (which requires WebView2, Visual C++ Redistributables, and the RTC service to be present before Teams is installed) and OneDrive (which must be installed per-machine for VDI).

> For the authoritative Microsoft guidance, refer to the Microsoft 365 Apps documentation available on your air-gapped cloud's internal Microsoft Docs site or through your Microsoft account team.

#### How this solution handles it

The image build template has first-class support for M365 Apps, Teams, and OneDrive via dedicated parameters:

| Parameter | Description | Typical Value (air-gapped) |
| --- | --- | --- |
| `office365AppsToInstall` | M365 apps to install (Excel, Outlook, Word, etc.) | `["Excel", "Outlook", "PowerPoint", "Word"]` |
| `installOneDrive` | Install OneDrive per-machine for VDI | `true` |
| `installTeams` | Install New Teams for VDI | `true` |
| `requireTeamsWebRtc` | Require WebRTC optimization for supported Linux thin clients or other approved WebRTC endpoints, independently of cloud | `false`; set `true` when required by the client endpoints |
| `teamsCloudType` | Teams cloud variant | `GovSecret` for Azure Government Secret (IL6); `GovTopSecret` for Azure Government Top Secret (IL7) |
| `downloadLatestMicrosoftContent` | Download from web instead of storage account | `false` — **do not change this** in air-gapped environments |

When `downloadLatestMicrosoftContent` is `false` (the default), with `artifactsContainerUri` set,
the image build obtains the staged Microsoft installers from artifact storage. On high,
`Update-ImageArtifacts.ps1` can obtain the target-cloud Office Deployment Tool, Teams bootstrapper,
Teams MSIX, and OneDrive setup from the selected cloud's distribution endpoints when reachable.
Do not transfer their public local-package counterparts from low.

**ODT is not the Office installation payload.** The built-in Office script downloads the staged
deployment tool, then runs `/configure` with the target-cloud Office content source and CDN fallback.
Setting `downloadLatestMicrosoftContent = false` does not make that payload come from artifact
storage or eliminate Office content-endpoint access. Verify that the **build VM**, not just the
management workstation, can reach the approved target-cloud Office content endpoint. If it cannot,
stop the built-in Office path and obtain an environment-approved offline installation procedure;
the current built-in path does not expose a local Office payload source parameter.

#### Artifacts to stage

The following files are fetched automatically by `Update-ImageArtifacts.ps1` from air-gapped cloud endpoints:

| File | Auto-downloaded | Notes |
| --- | :---: | --- |
| `Office365DeploymentTool.exe` | Yes | ODT; drives M365 Apps install |
| `OneDriveSetup.exe` | Yes | Per-machine OneDrive for VDI |
| `teamsbootstrapper.exe` | Yes | New Teams bootstrapper |
| `MSTeams-x64.msix` | Yes | New Teams MSIX package |

The following runtime installers are used only when their machine-wide component is missing.
WebRTC is required only when selected for the client endpoints, not because this is a classified cloud. See the
[runtime baseline checks](../deployments/imageBuild/README.md#requireteamswebrtc).

| File | Place In | Source |
| --- | --- | --- |
| `WebView2.exe` | `customer/artifacts/` | [Evergreen Standalone x64 offline installer](https://go.microsoft.com/fwlink/?linkid=2124701) |
| `vc_redist.x64.exe` | Already bundled; optional override in `customer/artifacts/` | [aka.ms/vs/17/release/vc_redist.x64.exe](https://aka.ms/vs/17/release/vc_redist.x64.exe) |
| `MsRdcWebRTCSvc.msi` | Already bundled; optional override in `customer/artifacts/` | [aka.ms/msrdcwebrtcsvc/msi](https://aka.ms/msrdcwebrtcsvc/msi) |

Transfer WebView2 or approved replacement installers from low only when needed. The uploader stages
the repository VC++ and WebRTC snapshots automatically, with customer replacements taking precedence.
Missing blobs do not fail a Teams build if the required runtimes are already installed. Missing
required runtimes still fail; no public fallback download is introduced for a failed storage source.

#### Image build parameter notes

```json
"office365AppsToInstall":          { "value": ["Excel", "Outlook", "PowerPoint", "Word"] },
"installOneDrive":                 { "value": true },
"installTeams":                    { "value": true },
"teamsCloudType":                  { "value": "GovSecret" },    // GovTopSecret for Azure Government Top Secret (IL7)
"downloadLatestMicrosoftContent":  { "value": false }
```

> **`vdiOptimizationAirGapped`** — set this to `true` in air-gapped image builds to apply the selected Windows settings that reduce outbound calls to Microsoft services. This is independent of `vdiOptimizationProfile`. To lock down software update channels for M365, Teams, OneDrive, Edge, WebView2, and the Windows Store, select `NonPersistent-Full` or `NonPersistent-UpdatesOnly` for `vdiOptimizationProfile`.

📖 **Image build parameter reference:** [Built-in Microsoft content](image-build.md#built-in-microsoft-content)

---

📖 **Full script reference:** [Update-ImageArtifacts.ps1 Script Guide](update-image-artifacts.md)
