[FederalAVD](../../README.md) › [Docs](../README.md) › [Reference](README.md) › Air-gapped release reference
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](../plan/compliance/README.md) | [**BCDR**](../plan/bcdr.md)

# Air-gapped release reference

This maintainer reference describes building and publishing prerequisite release assets.
Operators should follow the [air-gapped deployment guide](../plan/air-gapped-clouds.md) for transfer
selection, high-side integrity checks, staging, and deployment.
Vendor ownership and licensing are described in [Third-party notices](../../THIRD-PARTY-NOTICES.md).
An approval checkbox or valid signature does not itself establish redistribution rights.

## Air-gapped prerequisite release publisher

The manual [Build approved air-gapped artifact bundle workflow](../../.github/workflows/release-airgap-artifacts.yml)
attaches an inventoried transfer package to an existing published FederalAVD release. It does not
commit vendor binaries or deploy Azure resources.

| Payload | Included content | Destination after extracting the outer ZIP |
| --- | --- | --- |
| `Microsoft-WinGet.zip` | App Installer MSIX bundle, matching dependencies, metadata, offline license, runtime installer, and inventory from one stable winget-cli release | `customer/artifacts/Microsoft-WinGet.zip`; keep the inner ZIP intact |
| `WebView2.exe` | Evergreen standalone x64 offline installer, not the online bootstrapper | `customer/artifacts/WebView2.exe` |
| `vc_redist.x64.exe` | Complete x64 Visual C++ Redistributable | `customer/artifacts/vc_redist.x64.exe` |
| `MsRdcWebRTCSvc.msi` | WebRTC Redirector Service MSI, included by default | `customer/artifacts/MsRdcWebRTCSvc.msi` |

The publisher checks all four upstream WinGet assets and validates lengths and SHA-256 values
against the inner inventory. The standalone builder verifies publisher-provided release digests
when available; this does not independently validate every inner package's signature. Loose
installers must have valid Microsoft signatures. No installer is executed during collection.
WinGet supplies the package manager, not an offline catalog. The VC++ installer is x64; obtain an
x86 runtime separately when needed.

Store/UWP apps and codecs, Teams MSIX, Office, OneDrive, AVD agents, Boot Loader, and FSLogix
are excluded. Obtain target-cloud packages from approved high-side sources.
The native Edge and Office optimizer policy packages are also excluded from this ZIP; they are
carried by the corresponding repository revision instead.

## Publish for transfer

1. Merge the workflow, builders, and joiner into the default branch and publish a release
   containing them. Manual dispatch builds from that release's immutable commit.
2. Establish redistribution rights for each payload. The workflow checkbox and repository
   license do not grant rights. Configure the `airgap-artifact-publication` environment with
   required reviewers and appropriate default-branch restrictions.
3. Confirm Actions permits the Windows runner and job `contents: write` permission. Dispatch
   **Build approved air-gapped artifact bundle** using the exact workflow inputs:
   `release_tag` for an existing published release, optional `winget_release_tag`,
   `include_webrtc` when needed, and `redistribution_approved` after obtaining approval.
   `include_webrtc` defaults to true. A dashed date also tries its dotted form; it does not
   create a release.
4. Approve the environment job, review the assets and inventory, and transfer through the
   approved process. A code-only mirror does not carry release assets; synchronize a separately
   configured asset mirror after publication if used.

This workflow does not run automatically on releases, pushes, or tags. The separate
[scheduled artifact refresh](../solutions/image-management/reference-artifact-authoring.md#scheduled-artifact-refresh) prepares
dated drafts weekly when payload identity changes, with a monthly checkpoint and protected
publication approval. To build from the current default branch before a code release, run
[Prepare offline artifact release](../../.github/workflows/refresh-offline-artifacts.yml); it
requires the `ARTIFACT_REDISTRIBUTION_APPROVAL` Actions variable, creates a dated draft, and
requires protected-environment approval before publication.

`transfer-manifest.json` records the repository revision, resolved versions, sizes, sources,
hashes, destinations, and unresolved approvals and support checks. Evergreen URLs and an
unpinned WinGet tag resolve at build time; retain the approved assets and inventory. Existing
release assets are not overwritten. Inspect and remove incomplete uploads before retrying.
When public redistribution is not approved, use local collection and an approved private
publication process.

## Build locally

On a connected Windows system with PowerShell 7.2 or later, from the repository root:

```powershell
.\tools\New-AirGappedArtifactPackage.ps1 `
  -OutputPath '<output-directory>\FederalAVD-AirGapPrerequisites.zip' `
  -SourceRevision '<repository-release-tag-or-commit>' `
  -WinGetReleaseTag '<approved-stable-winget-tag>'
```

Omit `-WinGetReleaseTag` for the latest stable release. WebRTC is included by default;
`-IncludeWebRtc:$false` omits it and produces an informational warning. Existing local outputs
require `-Force`. Failed final publication can leave incomplete output sets; inspect and discard
them before retrying.

## Other release candidates

These are optional and are not included in the prerequisite publisher:

| Candidate | Review boundary |
| --- | --- |
| Management-workstation tools | PowerShell 7, Az, optional Graph, and CLI/Bicep where used; include offline dependencies and record tested versions. |
| Hardening tools and content | LGPO and selected approved STIG/baseline versions; review OS applicability separately. |
| OS-specific servicing packages | Approved cumulative updates and servicing/checkpoint prerequisites, separated by Windows build and architecture. |

Bundled policy templates already travel with repository source releases. Do not duplicate
target-cloud application or agent distribution merely to increase the transfer ZIP.

## Air-gapped release staging

Code-only GitLab mirrors carry committed repository files, not GitHub release assets. Approved
unchanged VC++ and WebRTC snapshots are staged automatically from shared artifacts, with a
[separate inventory and 25 MiB per-file budget](../solutions/image-management/reference-artifact-authoring.md#bundled-teams-prerequisites).
Customer files override snapshots; connected downloads may refresh the staging copy. The optional
[prerequisite release publisher](#air-gapped-prerequisite-release-publisher)
collects complete offline WebView2, VC++, WebRTC, and WinGet installers into an inventoried transfer
envelope attached to an existing release; separately download and transfer it through the approved
low-to-high process when needed. The
[release mirror staging guide](../plan/air-gapped-clouds.md#release-mirror-staging) distinguishes included
repository payloads from prerequisites that must still be obtained separately. Mirroring source
does not download missing vendor packages or establish redistribution rights or target-cloud support.
The publisher reuses the standalone WinGet builder and requires its App Installer bundle, matching
dependency archive and metadata, and offline license with verified inventory hashes. UWP application
payloads remain separate. Teams prerequisites retain the loose filenames consumed by existing
deployments. Existing-release publication is manually triggered and approval-gated; large ZIPs are split for release
transport and verified by the matching joiner. A separately configured release-asset mirror must
synchronize after publication completes; it is not implied by a Git repository mirror.
The linked guide owns offline staging and target-cloud validation requirements.
Teams attempts to service installed prerequisites during image builds. WebRTC remains optional
unless required for supported endpoints. See the
[runtime contract](../solutions/image-build/reference.md#requireteamswebrtc) for staging and failure behavior.
The UWP runtime defaults to upgrading existing image-provisioned apps; adding missing apps
requires an explicit `-InstallMissing` opt-in. This does not implement per-user update selection.
Package availability does not prove classified-cloud service support or offline application UX.

**Next:** [Air-gapped clouds](../plan/air-gapped-clouds.md).
