[**Home**](../README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Artifacts**](artifacts-guide.md) | [**Features**](features.md) | [**Parameters**](parameters.md) | [**Compliance**](compliance.md) | [**BCDR**](bcdr.md)

> **🔧 Technical References:**
>
> - [Image Management Template Documentation](../deployments/imageManagement/README.md) - Artifacts storage infrastructure
> - [Image Build Template Documentation](../deployments/imageBuild/README.md) - Using artifacts in image builds
> - [Update-ImageArtifacts.ps1 Script Guide](update-image-artifacts.md) - Script parameters, download methods, usage examples, and troubleshooting
> - [VM Applications Guide](vm-applications.md) - Publishing and assigning independently versioned applications
>

# Artifacts, Image Builds, and VM Applications Guide

## Overview

The artifacts system in this AVD solution provides a flexible, Zero Trust-compliant method for
delivering software and configurations to custom images and session hosts. An artifact folder can
be packaged once and used in either or both of these delivery models:

1. **Image-build or session-host customization** - `Invoke-Customization.ps1` downloads the ZIP
   and runs its root script during provisioning. This path installs or configures content once.
2. **Azure Compute Gallery VM Application** - `Publish-VMApplications.ps1` publishes the ZIP with
   explicit install and remove commands. Azure then applies the published version to assigned VMs.

Packages can be prepared locally, uploaded to Image Management artifact storage, or accessed via
other supported artifact URIs. Publishing is a separate, explicit step: uploading a ZIP does not
create a VM Application, and publishing one does not assign it to a host pool.

### Key Concepts

| Concept | Description |
| --- | --- |
| **Artifact** | A folder containing a PowerShell script and supporting files (installers, configuration files, etc.) |
| **Artifact Package** | The zipped version of an artifact folder, uploaded to Azure Blob Storage |
| **Invoke-Customization.ps1** | The orchestration script (`deployments/shared/scripts/Invoke-Customization.ps1`) that downloads and executes a single artifact |
| **Customization** | A reference to an artifact package with optional arguments, defined in deployment parameters |
| **Run Command** | Azure VM Run Command that executes `Invoke-Customization.ps1` for each artifact |
| **VM Application manifest** | Customer-owned `vmApplications.json` that selects ZIPs and defines immutable versions, lifecycle commands, and replication regions |
| **Package reference ID** | Gallery application-version resource ID returned by `Publish-VMApplications.ps1` and assigned to VMs |

### Bundled Teams Prerequisites

Two unchanged Microsoft installers are approved repository snapshot exceptions for code-only
Git mirroring. They live at the root of `deployments/shared/artifacts/`, so the existing uploader
automatically stages them as loose base files; no new upload command or customer copy is needed.
Customer files with the same names override these snapshots. Connected base downloads can refresh
them during staging without changing the checked-in snapshots. In Secret/Top Secret, the existing
base manifest entries have no public download URL and retain the staged files.

| File | Purpose |
| --- | --- |
| `vc_redist.x64.exe` | x64 VC++ runtime for Teams media optimization |
| `MsRdcWebRTCSvc.msi` | Windows session-host redirector for supported WebRTC endpoints, including Linux thin clients |

[prerequisite-packages.json](../deployments/shared/data/prerequisite-packages.json) records source
and resolved URLs, versions, acquisition dates, lengths, SHA-256 values, Microsoft signature status,
and redistribution review notes. Both signatures were valid at acquisition. Keep the original signed
installers unchanged, including embedded terms. Microsoft licensing applies; maintainer inclusion
approval and a public download do not establish redistribution rights. VC++ redistribution is subject
to the licensed-user restrictions in Microsoft's linked guidance. Establish applicable rights before
public publication. This exception does not authorize other installer binaries.

Each snapshot is limited to 25 MiB. Use the [shared refresh script or workflow](#refresh-administrative-templates)
to refresh the installers and their inventory together. The script verifies Microsoft signatures,
reads installer versions without executing them, and rejects oversize or invalid replacements.
Review vendor terms and run `Invoke-Pester -Path tests/ImageBuild.Teams.Tests.ps1` with Pester 5.7.1.
The [scheduled refresh](#scheduled-artifact-refresh) prepares reviewed PRs rather than automatically
adopting new binaries on the default branch.

The WebView2 standalone installer remains outside ordinary Git. Transfer it only
when needed to install or service the actual image's runtime, using the
[prerequisite transfer publisher](air-gapped-clouds.md#air-gapped-prerequisite-release-publisher)
or an approved source. Git mirroring does not carry GitHub release assets. See the
[Teams runtime and optional WebRTC contract](../deployments/imageBuild/README.md#requireteamswebrtc).

### Policy Artifact Help Standard

Every `Configure-*Policy` artifact, including the Office policy entry script, must
provide PowerShell comment-based help accessible through `Get-Help <script> -Full`.
Keep the help with the script so it travels with the customer package.

- Add `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER` for every public parameter,
   runnable `.EXAMPLE` blocks, `.NOTES`, and official-source `.LINK` entries.
- Ground policy names, option labels, scope, encodings and effects in the applicable
   ADMX and matching locale ADML, corroborated by official product documentation.
   State which template package or installed-product templates supply that evidence.
- Explain every accepted choice, actual script default, omission behavior, required
   companion parameter, list format and ordering, and `Disabled` versus
   `NotConfigured` behavior. Do not equate omission with `NotConfigured` unless the
   implementation does so. Distinguish wrapper parameter names from ADMX labels.
- Keep `.NOTES` to roughly 8-12 nonblank lines: essential prerequisites, scope,
   source provenance, material safety limitations and a pointer to the artifact README.
   Include a README `.LINK`; do not turn notes into a second parameter reference.
- Keep detailed ADMX/ADML identities, policy locations, registry mappings and unusual
   encodings, supported-version limitations, precedence, restart/sign-in requirements,
   side effects and verification steps in the owning README. Retain self-contained
   parameter descriptions in the script so accepted choices and removal behavior travel
   with `Get-Help`, even when the README is not open.
- Explain non-policy helper parameters separately, including template installation,
   source requirements and whether they select policy or only modify another setting.
- Distinguish emitted configuration from validated live behavior. Do not claim that
   a successful image build establishes effective policy on a deployed session host.
- Keep PowerShell help ASCII-only. Do not change runtime behavior merely to make
   implementation match a preferred description; document the actual contract and
   raise discrepancies separately.

Check help coverage with `Invoke-Pester -Path tests/Artifacts.PolicyHelp.Tests.ps1`.

### Policy Parameter Values

Prefer short, stable semantic tokens for script choices, not full ADML display sentences.
For example, `-DeveloperTools Blocked` is easier to quote, review and automate than a
sentence copied from the policy editor. Keep the exact Microsoft/Google friendly label
and registry encoding in parameter help and the README. Change established values only
when the interface change is intentional. Readable AVD duration choices remain unchanged.

Spaces are not inherently wrong: Office's `-EmailCacheTime "1 month"` is concise and
unambiguous. For numeric settings use numeric values; do not make `0` mean removal unless
the policy contract explicitly requires it. Distinguish `Unchanged` (no write/delete),
`NotConfigured` (remove local policy) and `Disabled` (the policy's documented disabled
encoding). Some policies intentionally map Disabled and NotConfigured to the same removal.

Browser scripts now use `-DeveloperTools Allowed|Blocked|Unchanged|NotConfigured` instead
of `AllowDeveloperTools`. OneDrive uses `-RemoteAppShell Enabled|Disabled|Unchanged|NotConfigured`
instead of `EnableRemoteApp`. These are intentional interface changes with no aliases:
migrate old Boolean false to Unchanged to preserve the old skip behavior, not to Blocked.
For old true use Allowed; for the old RemoteApp switch use RemoteAppShell Enabled.

Use each artifact's `ResetPolicy` allowlist for targeted collection/scalar resets. A reset
does not undo application/profile state, remove domain/MDM settings, or suppress the artifact's
other image defaults. Policy-file tests cover reconciliation and malformed-file preservation;
only a representative deployed Windows/application test establishes effective behavior.

The embedded Registry.pol writers reject malformed headers and record boundaries instead
of discarding them and overwriting the remaining policy. If validation fails, preserve the
original file and investigate or restore it through the approved Local Group Policy recovery
process; do not delete the file just to make an image build pass. Set/remove operations
reconcile earlier deletion directives; list resets clear only the owned policy subkey.

### Bundled Policy Templates

Small administrative-template packages may be tracked with their owning example artifact to
support reproducible, offline policy configuration. This policy exception does not cover application
installers, security-tool executables, generated artifact ZIPs, or customer content; the two
[Teams prerequisite snapshots](#bundled-teams-prerequisites) have a separate explicit exception.
AVD, Edge, Chrome, and Office are staged as ready-to-copy `AdminTemplates` folders, not CAB,
ZIP, or self-extracting EXE files. Only ADMX, matching English (`en-us`) ADML, and supplied
vendor notices are retained. The source archives are used only during connected refreshes.

- Limit each approved policy package to 25 MiB. Keep larger vendor packages outside Git.
- Record the authoritative source, upstream version or revision, acquisition date, byte length,
   SHA-256, redistribution terms, and any repackaging in the package inventory.
- Preserve applicable license and copyright notices, vendor terms, and the maintainer's approval
   record. A public download URL, this repository's license, and a workflow checkbox do not grant
   redistribution rights. Maintainers must establish those rights before public publication.
- If redistributable templates are repackaged, retain the required ADMX dependencies, matching
   ADML files, notices, and the folder layout expected by the consuming script. Do not silently
   replace a vendor package with an incomplete template folder.
- Update packages deliberately and validate their hashes, contents, size, and staged-package
   behavior before merging. Connected refresh tools acquire vendor sources; the four artifact
   scripts only copy staged templates and fail if required files or English resources are missing.
- Use Windows inbox templates for Windows policies and installed-product templates where the
   artifact requires a matching build, such as OneDrive. Do not bundle those files merely because
   they are small.

Copy the complete example folder, including its approved policy package and notices, into
`customer/artifacts/` before customization. Bundling templates does not install the application,
validate operating-system support, or establish that a policy takes effect on a live host.

The allowlist and provenance are maintained in
[`policy-packages.json`](../customer-examples/artifacts/policy-packages.json). The policy artifact
tests enforce the 25 MiB limit, recorded lengths and SHA-256 hashes, notices, and the tracked
binary allowlist. GitHub Actions runs those tests for artifact changes. Validate locally with:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path tests/Artifacts.ConfigurePolicy.Tests.ps1
```

#### Bundled Template Layout

| Policy source | Checked-in payload | Repository treatment |
| --- | --- | --- |
| Azure Virtual Desktop | `AdminTemplates` | English templates from Azure/RDS-Templates; upstream source revision recorded and MIT notice retained. |
| Microsoft Office | `AdminTemplates` | ADMX and English ADML; no EXE, OCT files, DLLs, spreadsheets, or other languages. Publisher terms apply. |
| Microsoft Edge | `AdminTemplates` | ADMX and English ADML from the signed CAB; source URL and publisher SHA-256 recorded. Publisher terms apply. |
| Google Chrome | `AdminTemplates` | Windows ADMX and English ADML, including `google.admx`, plus supplied notices. Source VERSION is recorded in provenance, not copied into the artifact. |
| Windows Remote Desktop Services and Windows Update | No separate package | Use the target Windows image's inbox templates; do not redistribute a second Windows template set. |
| OneDrive | No separate package | Keep the artifact's installed-build ADMX/ADML prerequisite rather than freezing templates independently. |
| FSLogix, LGPO, and DoD STIG packages | Not standalone template-only archives | Keep existing download/staging workflows. Installer/tool and baseline bundles are outside this small-template exception. |

Office, Edge, and Chrome are included at the maintainer's request. Their inventory records and
notices describe the applicable vendor terms without asserting any additional license grant.
The 25 MiB limit is a project budget, not GitHub's limit: GitHub warns above 50 MiB and blocks
files above 100 MiB in regular Git. All four folders omit source archives, other languages,
unrelated platforms, binaries, and general documentation. The inventory records source and
folder hashes separately, with a length and SHA-256 for every retained file.

Replace the customer artifact's entire `AdminTemplates` folder and associated notices after a
reviewed refresh; do not merge files over an old snapshot. Remove legacy CAB/ZIP/EXE files and
the obsolete `AVDAdministrativeTemplates`, `EdgeEnterpriseAdministrativeTemplates`,
`ChromeEnterpriseAdministrativeTemplates`, and `Office365AdministrativeTemplates` download
entries from customer manifests. Already-installed templates do not substitute for the staged
folder. The scripts always copy the bundled templates before configuring policies.

#### Refresh Administrative Templates

The [Prepare bundled artifact refresh PR workflow](../.github/workflows/refresh-bundled-artifacts.yml)
runs every Monday at 06:23 UTC and can also be started manually. GitHub may delay scheduled runs.
It calls [Update-RepositoryArtifactSnapshots.ps1](../tools/Update-RepositoryArtifactSnapshots.ps1)
once to refresh AVD, Edge, Chrome, and Office templates, plus the bundled VC++ and WebRTC installers.
Vendor-specific downloads and extraction stay inside the script; every template family uses
[New-PolicyTemplateSnapshot.ps1](../tools/New-PolicyTemplateSnapshot.ps1) to build the English
ADMX/ADML folder.
Scheduled runs require the administrator-configured `ARTIFACT_REDISTRIBUTION_APPROVAL` repository
variable covering every selected vendor package. A historical inclusion request in an inventory is
not used as standing redistribution approval. Maintainers must keep the approval and rights current.
Manual runs still require explicit redistribution/repackaging approval and an approval record or
issue reference. To exercise the scheduled path immediately, dispatch the workflow on the default
branch with `emulate_schedule: true`. This uses the configured standing approval instead of manual
approval inputs; it still downloads and validates all sources and can open a draft refresh PR.
It is a real refresh, not a dry run, and does not merge changes or publish release assets.
Neither the recorded approval nor the schedule grants a license.

The shared builder validates template XML, required dependencies and matching English ADML,
rejects unsafe archive paths, retains only English Windows templates and supplied vendor notices,
and produces a folder within 25 MiB. Source and folder SHA-256 hashes, per-file hashes and lengths,
and upstream revisions are recorded separately. All selected packages are validated before the
script replaces checked-in snapshots or updates their inventories.

The script updates [policy-packages.json](../customer-examples/artifacts/policy-packages.json)
for changed template packages and
[prerequisite-packages.json](../deployments/shared/data/prerequisite-packages.json) for changed
installers. These inventories, rather than this guide, identify the bundled versions, source
revisions, sizes, and hashes. Unchanged packages leave their inventory records untouched. The
workflow includes changed inventories and notices in the same review PR as the refreshed files.

The schedule becomes active after the workflow is merged into the default branch and Actions
is enabled. Manual runs are available from GitHub Actions as well.
Enable **Allow GitHub Actions to create and approve pull requests** in the repository's Actions
settings. The job requests content and PR write permissions only for its own execution. It runs
the policy, prerequisite and automation tests before pushing a uniquely named automation branch and opens a **draft PR**;
it never merges or writes directly to the default branch. Unchanged packages do not create PRs.
Do not depend on bot-created PR events for required checks; GitHub may require approval or suppress
dependent runs. For a separate required check, manually run **Validate bundled artifacts** on the
proposed PR branch. Review any Actions approval requests shown on the PR.

### Scheduled Artifact Refresh

Repository snapshots, offline transfer releases, and customer artifacts have different owners and
approval boundaries. None of these schedules deploys an image, promotes a gallery version, or
updates a customer host pool automatically.

| Workflow | UTC Schedule | Result |
| --- | --- | --- |
| [Prepare bundled artifact refresh PR](../.github/workflows/refresh-bundled-artifacts.yml) | Monday 06:23 | Review PR for changed AVD, Edge, Office, Chrome, x64 VC++, and WebRTC snapshots |
| [Prepare offline artifact release](../.github/workflows/refresh-offline-artifacts.yml) | Wednesday 07:41 | Dated draft when payload identity/source revision changes, or the first successful check of a new month; protected public publication follows approval |
| [Monitor artifact automation freshness](../.github/workflows/monitor-artifact-freshness.yml) | Daily 09:19 | One tracking issue for failed/disabled/stale checks, overdue reviews or missing publication |

The snapshot refresh resolves official sources, verifies Microsoft signatures for Edge, Office,
VC++ and WebRTC, checks Edge's vendor SHA-256, pins AVD to an upstream commit with its MIT notice,
and refreshes inventories and notices together. After Microsoft signature validation, Office's
templates are extracted using its EXE's `/extract:<directory> /quiet` switch; 7-Zip is not required.
AVD and Edge use native CAB expansion; Chrome uses ZIP APIs. Only ADMX, matching English ADML,
and supplied vendor notices are selected. No standalone Office license filename is assumed.
Source-resolution failures, missing dependencies or English resources, invalid XML or signatures,
version downgrades and packages above 25 MiB fail the refresh rather than accepting stale,
incomplete, or oversized replacements. Existing Windows policy mappings are not
automatically changed. Validate actual application and policy behavior before merging a refresh.

Unchanged bytes do not create inventory-only commits. The workflow retains an existing open
**Update bundled artifact snapshots** PR instead of creating duplicates or force-pushing reviewed
commits. A successful newer check does not update that old PR: merge or close it after review, then
rerun to propose subsequent changes. Copy approved example-folder updates into customer-owned
artifacts deliberately; a repository update never overwrites `customer/`.

#### Activate and Operate

1. Merge the workflows, tools and tests onto the default branch; enable Actions and its Windows
   runners. Permit Actions to create PRs. All checkout actions are pinned and credentials are not
   persisted in the checkout.
2. Establish redistribution and any repackaging rights for all selected vendor payloads. Set the
   repository Actions variable `ARTIFACT_REDISTRIBUTION_APPROVAL` to the approval record/reference.
   This is a nonsecret, single-line audit reference, not a license grant. Remove it if approval is
   revoked; scheduled preparation fails closed without it. Manual snapshot refresh also supports
   explicit approval inputs.
3. Before enabling offline publication, configure `airgap-artifact-publication` with required
   reviewers, prevent self-review where appropriate, restrict it to the default branch, and disable
   bypass if required by policy. Merely naming an environment in YAML does **not** configure these
   protections. Draft assets are available to repository-authorized maintainers before publication.
4. Set `ARTIFACT_MAINTAINER` to an owning GitHub user/team mention, such as `@organization/team`.
   Enable Issues and workflow-failure notifications. Perform the first manual source check and
   candidate run, inspect inventories and signatures, approve a candidate, and verify downloading,
   joining and unpacking its assets. The monitor reports missing initial successful runs/releases
   until bootstrap is complete.
   After renaming a workflow, run its new filename as well: GitHub retains successful history under
   the old workflow identity, while the monitor checks the current filename. Use scheduled emulation
   for the bundled refresh and ordinary dispatch without forcing a candidate for the offline builder.
5. Review and merge snapshot PRs, approve offline publication after review, and perform the
   environment-approved low-to-high transfer and pilot image validation. The workflows are not
   considered operational merely because offline tests pass.

The scheduled offline builder uses the exact default-branch commit and the existing complete
WinGet/WebView2/VC++/WebRTC builder. It compares normalized source revision and payload identities,
including individual WinGet asset hashes, not timestamp-sensitive outer ZIP hashes. Even with no
changes, a new calendar month triggers a candidate. Manual dispatch can force another candidate.
Tags use `offline-<date>-<run-id>-<attempt>`; reserve this prefix for the scheduled publisher. Assets
are never overwritten and offline releases do not replace the repository's latest code release.
`refresh-state.json` records the successful acquisition check, payload identity and approval reference;
the transfer ZIP still contains its full inventory. Waiting for environment approval holds subsequent
runs in the workflow concurrency group; reviewers must clear the backlog. Failed uploads can leave
a partial draft: inspect or delete it before retrying. Do not publish a partial draft manually.

The daily monitor reports no successful default-branch check within 10 days, the latest failed check,
review PRs/drafts older than 14 days, disabled workflows, or no published offline snapshot within
40 days. It updates one issue instead of posting daily duplicate issues and closes it when healthy.
Package acquisition age is not used as a freshness failure: unchanged upstream content can be current.
API or notification failures fail the monitoring job and require workflow-failure notification handling.

GitHub schedules are best-effort, run only from the default branch, and can be disabled after public
repository inactivity. A monitor hosted in the same repository cannot detect its own complete loss
of scheduling. Configure an independent organizational scheduler to run
[Test-ArtifactAutomationFreshness.ps1](../tools/Test-ArtifactAutomationFreshness.ps1), check its
`Healthy` result, and alert the owner; also monitor that external job's heartbeat. GitHub CLI read
access is sufficient for the standalone report. See GitHub's
[schedule limitations](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule).

#### Customer Application Refresh

Customer software manifests and payloads stay in private customer-controlled scheduling, not these
public workflows. Schedule the [artifact updater](update-image-artifacts.md) before each monthly
image cycle, with an additional approved emergency refresh path. Dynamic URLs/GitHub/WinGet sources
resolve on each run; pinned URLs and versions still need deliberate review and editing. Assign an
owner, alert on failed or missed runs, and retain an inventory of versions/hashes for each image cycle.

On a connected private preparation runner, use the existing private customer root and a unique
working directory:

```powershell
$work = Join-Path $env:TEMP "FederalAVD-Refresh-$([guid]::NewGuid().ToString('N'))"
& .\deployments\Update-ImageArtifacts.ps1 -PackageOnly `
   -CustomerRootPath '<customer-root-path>' `
    -OutputPath (Join-Path $work 'output') -TempDir (Join-Path $work 'temp')
```

This output is a working directory, **not an approved transfer bundle**. Select and verify approved
customer packages only; do not transfer public base Microsoft packages as classified-cloud packages.
Use the [monthly operations runbook](monthly-image-operations.md) for controlled transfer, upload,
image build, pilot and promotion. Git-only mirrors carry merged snapshot files, not release assets.

On an authorized high-side runner with a managed identity and required storage data-plane RBAC,
authenticate to the correct cloud and subscription, then stage approved files and run:

```powershell
Connect-AzAccount -Identity -Environment '<authorized-Azure-environment>'
Set-AzContext -SubscriptionId '<approved-subscription-id>'
& .\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId '<artifacts-storage-resource-id>' `
   -CustomerRootPath '<customer-root-path>' -CustomerDownloadsMode None
```

High-side scheduling, network access, identity/RBAC, and private manifests require customer setup;
no customer job or Azure deployment is enabled by merging these repository workflows.

To refresh all four template families locally, run from the repository root on a connected
Windows system after establishing redistribution/repackaging rights:

```powershell
& .\tools\Update-RepositoryArtifactSnapshots.ps1 -PackageNames AVD,Edge,Chrome,Office `
   -ApprovalReference '<redistribution-approval-reference>'
```

Use a single `-PackageNames` value to refresh only that family, or omit `-PackageNames` to refresh
all bundled templates and installers. The script updates the repository's template folders,
installers, associated notices, and inventories together; it does not create a branch or publish
anything. Review the diff before committing. The image-build scripts only consume staged templates
and do not invoke the refresh tools.

After reviewing a local refresh or merging a refresh PR, replace the customer artifact's entire
`AdminTemplates` folder and associated notice, then run `Update-ImageArtifacts.ps1` to package/upload
it. Customer copies are not updated automatically. Never raise the size budget just to accommodate
a larger installer. Keep obsolete administrative-template download entries out of customer manifests
so ordinary artifact updates do not overwrite the selected snapshot. Other connected download
entries can still replace their staged packages; exported runtime artifacts must be inventoried
separately from checked-in snapshots.

### How It Works

**Image builds and standard session-host customizations use the same provisioning mechanism:**

1. **Bicep/ARM deployment** loops through the customizations array
2. For **each** customization, a separate VM Run Command is created
3. Each Run Command executes `Invoke-Customization.ps1` with parameters:
   - `Name` - The customization name
   - `Uri` - The blob storage URL to the artifact
   - `Arguments` - Optional arguments string
   - Authentication parameters for blob storage access
4. `Invoke-Customization.ps1` downloads the artifact and executes it
5. The `@batchSize(1)` decorator ensures customizations execute sequentially

**VM Applications use a separate lifecycle mechanism:**

1. `Update-ImageArtifacts.ps1` creates and uploads the same artifact ZIP.
2. A customer-owned manifest defines install, remove, optional update, and target-region settings.
3. `Publish-VMApplications.ps1` creates an immutable Gallery application version and returns its
   `packageReferenceId`.
4. The version is assigned through automated-host-pool parameters, the Session Host Policy add-on,
   direct assignment, or customer automation.
5. Azure executes the manifest lifecycle command asynchronously on each assigned VM.

### When Artifacts Are Used

```mermaid
graph TD
   A[Artifact ZIPs in Blob Storage] --> B[Image Build Process]
   A --> C[Standard Session Host Customization]
   A --> L[Publish VM Application Version]
    B --> D[Bicep loops through customizations array]
    C --> E[Bicep loops through sessionHostCustomizations array]
    D --> F[Creates Run Command per customization]
    E --> G[Creates Run Command per customization]
    F --> H[Each runs Invoke-Customization.ps1]
    G --> I[Each runs Invoke-Customization.ps1]
    H --> J[Custom Image Created]
    I --> K[Session Hosts Configured]
   L --> M[Assign packageReferenceId]
   M --> N[Azure runs install or remove command]
```

**Image Build Process:**

- Uses `customizations` parameter array
- Bicep creates a Run Command for each item
- Each Run Command executes `Invoke-Customization.ps1` once
- Sequential execution via `@batchSize(1)`

**Session Host Deployment:**

- Uses `sessionHostCustomizations` parameter array
- Bicep creates a Run Command for each item
- Each Run Command executes `Invoke-Customization.ps1` once
- Sequential execution via `@batchSize(1)`

**VM Application Publication and Assignment:**

- Uses `imageManagement/vmApplications.json` to select uploaded ZIPs
- Publishes immutable semantic versions to the Image Management Compute Gallery
- Assigns ordered `packageReferenceId` values to target VMs
- Supports install, remove, and optional update behavior independent of the OS image
- Runs asynchronously after VM creation; application readiness must be monitored separately

### Choose the Delivery Model

| Content type or requirement | Image build | Session-host customization | VM Application |
| --- | --- | --- | --- |
| Software must be ready before first logon | Preferred | Possible, but increases provisioning time | Not sufficient by itself because installation is asynchronous |
| Independently versioned application with meaningful removal | Supported | Supported | Preferred |
| Registry, policy, STIG, security onboarding, or bootstrap configuration | Preferred | Supported | Do not publish |
| Environment-specific configuration | Avoid when possible | Preferred | Only when it is part of the application's lifecycle |
| Automated host pool application delivery | Bake into image | Reserve private customizations for exceptions | Preferred for independently manageable software |

Publish only software that installs and removes silently, synchronously, and independently. Keep
`Configure-*`, `Set-*`, policy, security-baseline, and shared host-prerequisite packages as image or
provisioning customizations unless they have a real, tested removal lifecycle.

Choose one delivery model for each application on a given host. Do not both bake an application
into the image and assign it as a VM Application unless its upgrade and removal logic explicitly
supports that starting state. Otherwise, VM Application removal can remove software the image is
expected to provide.

## Architecture

### Workflow Diagram

```text
┌────────────────────────────────────────────────────────────────┐
│ 1. Preparation Phase (Update-ImageArtifacts.ps1)               │
├────────────────────────────────────────────────────────────────┤
│ • Download software from internet (optional)                   │
│ • Compress each artifact folder → ZIP files                    │
│ • Upload to Azure Blob Storage                                 │
└──────────────────────────────┬─────────────────────────────────┘
                               │
                               ▼
┌────────────────────────────────────────────────────────────────┐
│ 2. Customization Deployment (Bicep/ARM Looping Logic)          │
├────────────────────────────────────────────────────────────────┤
│                                                                │
│ Image Build:                    Session Host Deployment:       │
│ ┌──────────────────────────┐    ┌────────────────────────────┐ │
│ │ imageBuild.bicep         │    │ invokeCustomizations.bicep │ │
│ ├──────────────────────────┤    ├────────────────────────────┤ │
│ │ for each customization:  │    │ for each customization:    │ │
│ │   Create Run Command     │    │   Create Run Command       │ │
│ │   @batchSize(1)          │    │   @batchSize(1)            │ │
│ └──────────┬───────────────┘    └───────────┬────────────────┘ │
│            │                                │                  │
│            ▼                                ▼                  │
│ ┌──────────────────────────┐    ┌────────────────────────────┐ │
│ │ VM Run Command #1        │    │ VM Run Command #1          │ │
│ │ Invoke-Customization.ps1 │    │ Invoke-Customization.ps1   │ │
│ │ -Name "FSLogix"          │    │ -Name "Configure-Office"   │ │
│ │ -Uri "https://..."       │    │ -Uri "https://..."         │ │
│ │ Arguments omitted        │    │ -Arguments "-param value"  │ │
│ └──────────┬───────────────┘    └───────────┬────────────────┘ │
│            │                                │                  │
│            ▼                                ▼                  │
│ ┌──────────────────────────┐    ┌────────────────────────────┐ │
│ │ VM Run Command #2        │    │ VM Run Command #2          │ │
│ │ Invoke-Customization.ps1 │    │ Invoke-Customization.ps1   │ │
│ └──────────┬───────────────┘    └───────────┬────────────────┘ │
│            │                                │                  │
│            ▼                                ▼                  │
│        (continues...)                  (continues...)          │
│                                                                │
└──────────────────────────────┬─────────────────────────────────┘
                               │
                               ▼
┌────────────────────────────────────────────────────────────────┐
│ 3. Execution Phase (Invoke-Customization.ps1)                  │
├────────────────────────────────────────────────────────────────┤
│ • Download artifact from blob storage (with managed identity)  │
│ • Determine file type (.zip, .ps1, .exe, .msi, .bat)           │
│ • Extract if ZIP, find PS1 script inside                       │
│ • Execute with optional Arguments parameter                    │
│ • Log wrapper messages and PowerShell output                   │
│ • Return exit code to Run Command                              │
└────────────────────────────────────────────────────────────────┘
```

The text diagram details the customization path. The VM Application path branches after upload:
`vmApplications.json` -> `Publish-VMApplications.ps1` -> Gallery application version -> VM
assignment -> Azure-managed install, update, or removal.

### Key Implementation Details

**Customization looping is handled by Bicep/ARM:**

- Image builds: `deployments/imageBuild/modules/applyCustomizationsBatch.bicep`
- Session hosts: `deployments/shared/modules/orchestration/sessionHosts/invokeCustomizations.bicep`

**Each artifact execution is independent:**

- Separate Run Command resource for each customization
- `@batchSize(1)` ensures sequential execution
- Each Run Command imports and executes `Invoke-Customization.ps1`
- Script is embedded inline via `loadTextContent()` function

**Parameters support:**

Arguments are passed as a single string to `Invoke-Customization.ps1`, which parses them into named parameters before calling your script. Supported forms include:

| Type | Script declaration | Arguments string syntax |
| --- | --- | --- |
| **String** | `[string]$Mode = 'Full'` | `-Mode Minimal` or `-Mode "my value"` |
| **Bool** | `[bool]$Enable = $true` | `-Enable $true` or `-Enable $false` |
| **Switch** | `[switch]$SkipShortcuts` | `-SkipShortcuts` (no value = `$true`) |
| **String array** | `[string[]]$Domains` | `-Domains @('a.com','b.com')` |

**Array syntax rules (JSON parameter files):**

- Use `@()` with single quotes — no JSON escaping needed: `"arguments": "-Domains @('a.com','b.com')"`
- Spaces after commas are fine: `@('a.com', 'b.com')` works
- Comma-separated quoted values also work: `"a.com", "b.com"` (requires `\"` escaping in JSON)
- Values with internal spaces must be quoted in the array: `@('Adobe Acrobat Pro','Google Chrome')`

## Artifacts Directory Structure

Repo-provided artifacts live at `deployments/shared/artifacts/`, including the
[bundled VC++ and WebRTC installers](#bundled-teams-prerequisites). Customer-provided artifacts
and overrides belong at `customer/artifacts/`.

> **Ready-to-use examples:** `customer-examples/artifacts/` contains example packages for common software (Chrome, FSLogix, LGPO, STIG tooling, VS Code, built-in UWP apps, and more). On a connected preparation system, copy the folders you want into `customer/artifacts/` and pair them with the matching entries in `customer-examples/parameters/imageManagement/downloads.json`. For air-gapped deployments, prepare complete approved packages on low; do not copy the connected-side customer manifest to high. See [`customer/README.md`](../customer/README.md) for copy commands.

**Note:** The orchestration script `Invoke-Customization.ps1` is at `deployments/shared/scripts/Invoke-Customization.ps1`, not in the artifacts directory. It is embedded into ARM/Bicep deployments using `loadTextContent()`.

### Getting Software Into Artifact Folders

`Update-ImageArtifacts.ps1` can automatically download software before packaging. Place a `downloads.json` file at `customer/parameters/imageManagement/downloads.json` (a ready-to-use example is at `customer-examples/parameters/imageManagement/downloads.json`) to define what to download and where to place it. Supported download methods include direct URL, web scraping, configurable JSON GET/POST APIs, the Edge Updates API, GitHub Releases API, winget, and winget preserve-layout for MSIX/UWP packages.

The updater selects `deployments/shared/data/public.downloads.parameters.json` for Commercial,
Government, and `-PackageOnly`; Top Secret uses `topsecret.downloads.parameters.json`, and the
other cloud environments use `secret.downloads.parameters.json`. The customer file is a top-level
map of named download entries, not an ARM parameter file. With the default `-CustomerDownloadsMode
Merge`, a customer entry replaces the entire base entry with the same name; `None` disables the
customer overlay. Source selectors include `DownloadUrl`, `JsonApi`, `WebSiteUrl` with
`SearchString`, legacy Edge `APIUrl` with optional `APIArtifact`, `GitHubRepo` with its filename
pattern field(s), and `WingetId`. `DestinationFolders` controls placement, and
`DestinationFileName` supplies the filename where the selected method uses one. Use the exact
source-specific fields in [the updater reference](update-image-artifacts.md#supported-download-methods).

For a complete reference of all download methods, `downloads.json` fields, pipeline usage with `-CustomerRootPath`, and the full script parameter reference, see the **[Update-ImageArtifacts.ps1 Script Guide](update-image-artifacts.md)**.

### Air-Gapped Low-to-High Handoff

Use `downloads.json` on **low** to collect selected customer software and build complete artifacts.
The standard high-side workflow does **not** need a customer `downloads.json`: the repository's
Secret or Top Secret base manifest supplies the target-cloud Microsoft sources, while approved
customer packages arrive with their payloads already included.

`-PackageOnly` uses the **public base manifest**. Its output can include public OneDrive, Teams,
Office Deployment Tool, AVD Agent/Boot Loader, and FSLogix files in addition to your customer ZIPs.
**Do not transfer the whole output directory or select `*.zip`.** Explicitly select approved
customer artifacts and manual prerequisites into a separate transfer bundle; leave public base
Microsoft outputs on low. Also inspect customer ZIPs for unsuitable embedded public installers.
Obtain target-cloud Microsoft packages within high through approved distribution.

| Selected content | Place on high | Result |
| --- | --- | --- |
| Complete prebuilt artifact ZIP | `customer/artifacts/` root | Uploaded unchanged |
| Complete source artifact folder, including script and payloads | `customer/artifacts/<ArtifactName>/` | Compressed to `<ArtifactName>.zip` with folder contents at the ZIP root |
| Built-in Teams prerequisites: `WebView2.exe`, `vc_redist.x64.exe`, `MsRdcWebRTCSvc.msi` | `customer/artifacts/` root | Uploaded as individual files |

Choose a prebuilt ZIP or its source folder for a given artifact, not both: a root-level ZIP
overwrites the generated ZIP of the same name during staging. Do not nest a ZIP in another artifact
folder. The ZIP must contain the script and all required installers, policy templates, and
dependencies; scripts alone do not make an offline application package. In this recommended
workflow, run WinGet and public API lookups on low and use complete packages on high; custom
download entries and artifact scripts can otherwise initiate network requests.

From the repository root on high, after connecting to the target cloud:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
   -StorageAccountResourceId '<artifactsStorageAccountResourceId>' `
   -CustomerDownloadsMode None
```

This ignores customer download overlays but still includes customer artifacts and downloads the
cloud-selected base Microsoft sources. Add `-SkipDownloadingNewSources` only after every required
target-cloud file is staged through approved internal sources; it skips all downloads and does not
check package completeness.

Follow [Prepare the Low-to-High Transfer Bundle](air-gapped-clouds.md#prepare-the-low-to-high-transfer-bundle)
for the explicit file allowlist, excluded public outputs, management tools, transfer hashes,
high-side staging, and required network checks. A customer manifest authored specifically for
approved internal source overrides is optional, not part of this standard handoff.

### Execution Rules (Invoke-Customization.ps1)

When `Invoke-Customization.ps1` downloads and executes an artifact during deployment:

| File Extension | Execution Behavior | Arguments Handling |
| --- | --- | --- |
| **.ps1** | Executed directly with PowerShell | Arguments string parsed into named parameters and splatted |
| **.exe** | Executed with `Start-Process` | Arguments string is split into tokens before being passed to the executable |
| **.msi** | Executed with `msiexec.exe /i` | Arguments are tokenized; quiet and no-restart options are added when absent. Package-operation and forced/prompted restart switches are rejected. |
| **.bat** | Executed with `cmd.exe` | Arguments string is split into tokens before being passed to the batch file |
| **.zip** | Extracted, then finds a root-level `.ps1` and executes it | Arguments string parsed into named parameters and splatted to the PS1 |

ZIP artifacts must contain exactly one root-level PowerShell script. The runtime does not use a
declared entry point and does not guarantee which script is selected when multiple root scripts
exist. Put helper scripts in a subdirectory and invoke them explicitly from the root script.

Each supported artifact type validates its result against the optional `successExitCodes` customization
property. Supply a comma-separated string of integer exit codes, such as `"0,1641,3010"`. When
omitted or blank, the Run Command does not submit that parameter, so the script default of
`"0,3010"` applies: `0` is normal success and `3010` is success with a reboot required. Exit code
`1641` is not accepted by default because it indicates that the installer initiated a restart;
add it only when that behavior is intentional.

```json
{
   "name": "Install-CustomApp",
   "blobNameOrUri": "CustomApp.zip",
   "arguments": "-DeploymentType Install",
   "successExitCodes": "0,1641,3010",
   "restart": true
}
```

The orchestrator captures the process exit code for EXE, MSI, and BAT artifacts and uses
`$LASTEXITCODE` for direct PowerShell and ZIP-contained PowerShell scripts. It logs accepted reboot
codes but does not restart the VM automatically; the image-build `restart` property controls the
subsequent restart. An exit code not in `successExitCodes` fails the customization.

The optional `arguments` property follows the same omission behavior. When it is omitted or blank,
the Run Command does not submit the parameter and the script's empty-string default applies.
Only image-build `customizations` accepts `restart`; `vdiCustomizations` and session-host
`sessionHostCustomizations` do not. A restart occurs after that customization succeeds.

The Bicep contract is shared in `deployments/shared/modules/orchestration/customizations/types.bicep`:
`name` and `blobNameOrUri` are required strings; `arguments` and comma-separated
`successExitCodes` are optional strings. `restart` is an optional boolean only on
`restartableArtifactCustomizationType`, used by image-build `customizations`. Image Build declares
`customizations` and `vdiCustomizations` as arrays of these distinct types. Host pools and the
session-host add-on declare `sessionHostCustomizations` as `artifactCustomizationType[]`. Their
artifact identity parameter is named `artifactsUserAssignedIdentityResourceId`; Image Build uses
`userAssignedIdentityResourceId`.

For application artifacts that can also be published as VM Applications, use the same root script
for both lifecycle actions:

```powershell
param(
   [ValidateSet('Install', 'Uninstall')]
   [string]$DeploymentType = 'Install'
)

if ($DeploymentType -eq 'Install') {
   # Silent, synchronous installation.
}
else {
   # Silent, synchronous removal.
}
```

Image-build and session-host customizations use the default `Install` action when the caller omits
`DeploymentType`.
The VM Application manifest calls the same script with `-DeploymentType 'Install'` or
`-DeploymentType 'Uninstall'`. Do not add a separate root-level `Uninstall-Application.ps1` because
`Invoke-Customization.ps1` might select it as the ZIP entry point.

### Reusable application helpers

Keep application artifacts self-contained: reusable functions are embedded in the root script,
not imported from another artifact or downloaded module. The main script supplies product names,
publisher patterns, registry roots, installer/uninstaller arguments, timeouts, and success codes.
Helpers should not read product-specific outer-scope variables such as `$SoftwareName`,
`$DownloadUrls`, or `$PSScriptRoot`.

All 23 software installer examples use the same framework. The canonical authoring source is
[`tools/ArtifactFramework.ps1`](../tools/ArtifactFramework.ps1); each installer embeds only the
helpers it uses. Neither that source nor the synchronization tool is a runtime dependency.
Product-specific provisioning, capability installation, host requirements, and lifecycle logic
remain in the artifact.

Use `Get-InstalledApplications` for parameterized registry discovery and `Remove-MsiApplications`
for MSI removal. MSI discovery requires `WindowsInstaller=1` and the selected ProductCode
subkey pattern; GUID-named EXE bundles do not receive MSI ProductCodes. Discovery also returns
the native installer flag, registered quiet uninstall command, and `BundleCachePath` for
caller-owned bundle handling. Removal rejects multiple registrations by default. The PowerShell ZIP artifact
explicitly supplies `-AllowMultiple -VerifyRemoval` for stable/preview cleanup. Do not widen
matching rules or discard ambiguity guards during a structural refactor. `-ArgumentListFormat`
preserves product-specific MSI syntax and must contain the `{0}` ProductCode placeholder.
Discovery and execution errors must surface rather than appear to mean "not installed".
PowerShell removes matching EXE bundles through their registered native quiet uninstaller
before rediscovering remaining MSIs. This avoids passing a bundle GUID to `msiexec` or attempting
to remove an underlying MSI twice. Missing cached uninstallers and surviving registrations fail explicitly.

`Invoke-ApplicationProcess` provides common native execution; `Invoke-MsiProcess` additionally
retries MSI contention (1618). Retain the child process handle before waiting so Windows
PowerShell 5.1 can retrieve its exit code. An unavailable exit code is an error, never success.
Main supplies timeouts and success codes. An explicitly empty
`-SuccessExitCodes @()` returns raw exit status for existing caller-owned validation, not assumed
success. WSL retains its 30-minute timeout, VS Code five minutes, and FSLogix its unlimited
wait (`-TimeoutMs -1`). Shared logging writes informational output to the host stream so it
cannot contaminate returned file or metadata objects. VC++ retains its pre-staged-first download
fallback and architecture-specific failure reporting.

After editing canonical helpers, synchronize the selected software packages from the repository root:

```powershell
$packages = @(
    'customer-examples\artifacts\Microsoft-PowerShell-7'
    'customer-examples\artifacts\PuTTY'
)
& .\tools\Sync-ArtifactFramework.ps1 -ArtifactPath $packages
Invoke-Pester -Path tests\Artifacts.Framework.Tests.ps1,tests\Artifacts.Helpers.Tests.ps1
```

Repeat synchronization for every installer embedding the changed helper. The AST-based tool
replaces framework definitions and legacy helper calls without replacing product configuration;
it preserves UTF-8 BOM presence and validates syntax/ASCII before writing. Review any necessary
main-call parameter changes explicitly. Use it on customized customer scripts rather than
overwriting them with examples. Keep customized READMEs and staged payloads unchanged.
[`Artifacts.Framework.Tests.ps1`](../tests/Artifacts.Framework.Tests.ps1) enforces canonical helper
parity across all 23 examples, standalone execution, and synchronization idempotence.
Run the affected lifecycle tests and package validator as well; offline checks do not prove
successful installation under image-build SYSTEM or VM Application execution.

### Special Files

#### uploadedFileVersionInfo.txt

When the download phase runs and the selected base manifest exists, `Update-ImageArtifacts.ps1`
creates this file to track downloaded software versions. `-SkipDownloadingNewSources` does not
generate a fresh inventory:

```text
SoftwareName = Visual Studio Code
DownloadUrl = https://code.visualstudio.com/sha/download?build=stable&os=win32-x64
Download File = VSCodeUserSetup-x64-1.85.1.exe
ProductVersion = 1.85.1
FileVersion = 1.85.1.23348
Downloaded on = 12/15/2024 10:30:45 AM
--------------------------------------------------
SoftwareName = FSLogix
DownloadUrl = https://aka.ms/fslogix_download
Download File = FSLogix_Apps_2.9.8884.27471.zip
ProductVersion = 2.9.8884.27471
FileVersion = 2.9.8884.27471
Downloaded on = 12/15/2024 10:31:12 AM
--------------------------------------------------
```

> For the full packaging and staging details (rules, directory layout, `-CustomerRootPath` usage, air-gapped file placement), see [Update-ImageArtifacts.ps1 Script Guide — Artifacts Directory Structure](update-image-artifacts.md#artifacts-directory-structure).

## Creating Custom Artifact Packages

### Step-by-Step Guide

#### Step 1: Create the Artifact Folder

Create a new folder in `customer/artifacts/` with a descriptive name:

```powershell
# Example: Creating an artifact for Google Chrome
New-Item -Path ".\customer\artifacts\Chrome" -ItemType Directory
```

**Naming Conventions:**

- Use PascalCase (e.g., `MyApp`, `Configure-Setting`)
- Be descriptive but concise
- Avoid spaces and special characters

#### Step 2: Create the Main PowerShell Script

Every artifact package **must** contain exactly one root-level PowerShell script that performs the
installation or configuration. Supporting PowerShell scripts are allowed only in subdirectories.

**Important:** If you need parameters, use standard PowerShell named parameters. The `Invoke-Customization.ps1` orchestrator will parse the `Arguments` string and pass them to your script as named parameters.

**Dual-use application script template:**

Use `Deploy-[Name].ps1` for software that may also become a VM Application. The default
`DeploymentType` must remain `Install` because image builds and session-host customizations do not
pass that parameter. VM Application lifecycle commands pass it explicitly.

```powershell
param(
   [ValidateSet('Install', 'Uninstall')]
   [string]$DeploymentType = 'Install',
    [int[]]$SuccessExitCodes = @(0, 3010)
)

$SoftwareName = 'MyApplication'
$Script:Name = 'Deploy-MyApplication'
$LogPath = Join-Path -Path $env:SystemRoot -ChildPath 'Logs\Software'

function New-Log {
   param([Parameter(Mandatory = $true)][string]$Path)

   if (-not (Test-Path -LiteralPath $Path)) {
      New-Item -Path $Path -ItemType Directory -Force | Out-Null
   }
   $script:Log = Join-Path -Path $Path -ChildPath "$Script:Name-$(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss').log"
}

function Write-Log {
   param(
      [ValidateSet('Info', 'Warning', 'Error')]
        $Category = 'Info',
      [Parameter(Mandatory = $true)][string]$Message
    )

   $Content = "[$(Get-Date -Format 'MM/dd/yyyy HH:mm:ss')]`t$Category`t$Message"
   Add-Content -LiteralPath $script:Log -Value $Content -ErrorAction Stop
    Write-Host $Content
}

function Invoke-MsiProcess {
   param(
      [Parameter(Mandatory = $true)][string]$ArgumentList,
      [Parameter(Mandatory = $true)][string]$Action,
      [int]$TimeoutMilliseconds = 600000
   )

   $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $ArgumentList -PassThru
   $null = $process.Handle
   if (-not $process.WaitForExit($TimeoutMilliseconds)) {
      $process.Kill()
      throw "$Action timed out after $($TimeoutMilliseconds / 60000) minutes."
    }
   if ($null -eq $process.ExitCode -or $process.ExitCode -notin $SuccessExitCodes) {
      throw "$Action failed with exit code $($process.ExitCode)."
   }

   Write-Log -Message "$Action completed with exit code $($process.ExitCode)."
}

function Get-InstalledProductCode {
   param([Parameter(Mandatory = $true)][string]$DisplayName)

   $uninstallPaths = @(
      'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
      'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
   )

   foreach ($path in $uninstallPaths) {
      if (-not (Test-Path -LiteralPath $path)) {
         continue
      }
      foreach ($key in Get-ChildItem -LiteralPath $path -ErrorAction SilentlyContinue) {
         $application = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
         if ($application.DisplayName -eq $DisplayName -and
            $key.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$') {
            $key.PSChildName
         }
      }
   }
}

New-Log -Path $LogPath
try {
   Write-Log -Message "Starting $DeploymentType for $SoftwareName."

   if ($DeploymentType -eq 'Install') {
      $installerFiles = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.msi' -File)
      if ($installerFiles.Count -ne 1) {
         throw "Expected exactly one MSI in '$PSScriptRoot'; found $($installerFiles.Count)."
      }

      $arguments = "/i `"$($installerFiles[0].FullName)`" /qn /norestart"
      Invoke-MsiProcess -ArgumentList $arguments -Action "$SoftwareName installation"
    }
   else {
      $productCodes = @(Get-InstalledProductCode -DisplayName $SoftwareName)
      if ($productCodes.Count -eq 0) {
         Write-Log -Message "$SoftwareName is not installed; removal is already complete."
      }
      foreach ($productCode in $productCodes) {
         Invoke-MsiProcess -ArgumentList "/x $productCode /qn /norestart" `
            -Action "$SoftwareName removal"
      }
    }

   Write-Log -Message "$DeploymentType completed successfully for $SoftwareName."
   exit 0
}
catch {
   Write-Log -Category Error -Message $_.Exception.Message
    exit 1
}
```

This example waits for MSI completion, accepts `0` and `3010`, fails on timeout or an unavailable
or unexpected exit code, and treats removal of an absent application as success. Verify repeated
installation behavior for the selected MSI. Match `$SoftwareName` to the installed application's exact display name,
or adapt discovery to a stable MSI ProductCode. The
[`Microsoft-AzCLI`](../customer-examples/artifacts/Microsoft-AzCLI/) example contains a complete,
tested implementation with Windows Installer serialization handling.

For configuration-only content, keep a single `Configure-[Name].ps1` root script and omit
`DeploymentType`; such packages remain image-build or session-host customizations rather than VM
Applications.

**How the two callers invoke the script:**

For an image build or standard session-host customization, reference the ZIP normally and omit
`DeploymentType`:

```json
{
   "name": "MyApplication",
   "blobNameOrUri": "MyApplication.zip",
   "arguments": ""
}
```

The `Invoke-Customization.ps1` script will:

1. Download and extract `MyApplication.zip`.
2. Find `Deploy-MyApplication.ps1` in the ZIP root.
3. Call the script without `DeploymentType`.
4. Use the script's default `DeploymentType = 'Install'`.

For a VM Application, the manifest command extracts the same ZIP and explicitly calls either
`-DeploymentType 'Install'` or `-DeploymentType 'Uninstall'`. Azure does not use
`Invoke-Customization.ps1` for this path.

Add other named parameters to the root script when the customization needs them. For example:

```jsonc
[
// Choice - stable semantic token
{ "arguments": "-DeveloperTools Allowed" },

// Switch — no value means $true; omitting the parameter uses the script default
{ "arguments": "-SearchForApplications -AllowLocalUserRemoteInteractiveLogon" },

// String array — @() with single quotes, spaces after commas are fine
{ "arguments": "-Domains @('portal.azure.com', 'core.windows.net')" },

// String array — values with internal spaces
{ "arguments": "-Apps @('Adobe Acrobat Pro', 'Google Chrome')" },

// Mixed
{ "arguments": "-Domains @('portal.azure.us','agency.gov') -SearchForApplications" }
]
```

#### Step 3: Add Supporting Files

Place any required files in the same directory:

```text
Chrome/
|-- Deploy-Chrome.ps1
`-- GoogleChromeEnterpriseBundle64.msi
```

**Best Practices for Supporting Files:**

- Keep installers in the same directory as the script
- Use relative paths to locate files
- Include any configuration files needed
- Document file requirements in a readme.md

#### Step 4: Test Locally

Before uploading, test the entry script on a representative target VM from its artifact folder:

```powershell
# Image-build/customization behavior: no DeploymentType is passed
.\Deploy-Chrome.ps1

# VM Application install and remove behavior
.\Deploy-Chrome.ps1 -DeploymentType Install
.\Deploy-Chrome.ps1 -DeploymentType Uninstall
```

#### Step 5: Upload with Update-ImageArtifacts.ps1

Once tested, upload the artifact to blob storage:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
   -StorageAccountResourceId '<artifacts-storage-account-resource-id>'
```

The script creates `Chrome.zip` for image builds, session-host customizations, and VM Application
publication. Add `-DeleteExistingBlobs` only when intentionally replacing the complete contents of
the artifacts container; omit it for a normal incremental upload.

For local packaging on a connected preparation system without Azure access:

```powershell
.\deployments\Update-ImageArtifacts.ps1 `
      -PackageOnly `
      -OutputPath '<package-output-path>'
```

For air-gapped transfer, select only the approved complete customer ZIPs and manual prerequisites
from that working output. Do not transfer the entire directory, public base Microsoft installers,
or the connected-side customer download manifest. Continue with
[Air-Gapped Low-to-High Handoff](#air-gapped-low-to-high-handoff).

#### Step 6: Hand Off a Dual-Use Package for VM Application Publication

Stop here for image-build and session-host customization packages. A dual-use application is ready
for the separate publication workflow when all of these are true:

- Its uploaded package name is known, such as `Chrome.zip`.
- The ZIP contains exactly one root script, such as `Deploy-Chrome.ps1`.
- Running the root script without `DeploymentType` installs the application.
- Explicit `Install` and `Uninstall` modes are silent, synchronous, idempotent, and tested.
- The package does not retrieve mutable application content from the internet at runtime.

Continue with the [VM Applications Guide](vm-applications.md). It owns the operational procedure
for Image Management prerequisites, `vmApplications.json`, lifecycle command construction,
semantic versioning, validation, Gallery publication, host assignment, remediation, and air-gapped
publication. The
[`Microsoft-AzCLI`](../customer-examples/artifacts/Microsoft-AzCLI/) package and
[example manifest](../customer-examples/parameters/imageManagement/vmApplications.json) are the
tested reference implementation.

Uploading the ZIP is the boundary between these guides. It does not publish or assign a VM
Application.

### Advanced Script Patterns

#### Pattern 1: Download Installer from Internet

Prefer staging installers with `downloads.json` so the artifact ZIP is deterministic and portable.
Use a runtime download only as a documented customization exception when the endpoint is reachable
from the build or session-host network. Do not publish a VM Application whose immutable version
depends on mutable internet content.

```powershell
Param(
    [Parameter(Mandatory = $false)]
   [string]$InstallerUrl = "<installer-url>"
)

# Download the installer
$InstallerPath = Join-Path $env:TEMP "installer.exe"

Write-Log -Category Info -Message "Downloading installer from $InstallerUrl"
Invoke-WebRequest -Uri $InstallerUrl -OutFile $InstallerPath -UseBasicParsing

# Verify download
if (-not (Test-Path $InstallerPath)) {
    throw "Failed to download installer"
}

# Install
Start-Process -FilePath $InstallerPath -ArgumentList "/S" -Wait
```

#### Pattern 2: Registry Configuration

For configuration-only artifacts (no installer):

```powershell
Function Set-RegistryValue {
    Param (
        [Parameter(Mandatory = $true)]
        [string]$Key,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $true)]
        $Value,
        [Parameter(Mandatory = $false)]
        [Microsoft.Win32.RegistryValueKind]$Type = 'String'
    )
    
    if (-not (Test-Path -LiteralPath $Key)) {
        New-Item -Path $Key -Force | Out-Null
        Write-Log -Category Info -Message "Created registry key: $Key"
    }
    
    New-ItemProperty -LiteralPath $Key -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    Write-Log -Category Info -Message "Set registry value: $Key\$Name = $Value"
}

# Example usage
Set-RegistryValue -Key "HKLM:\SOFTWARE\MyApp" -Name "Setting1" -Value "Enabled" -Type String
```

#### Pattern 3: Conditional Execution Based on Parameters

```powershell
Param(
    [Parameter(Mandatory = $false)]
    [ValidateSet('Full', 'Minimal', 'Custom')]
    [string]$InstallMode = 'Full',
    
    [Parameter(Mandatory = $false)]
    [switch]$SkipShortcuts
)

Write-Log -Category Info -Message "InstallMode: $InstallMode"
Write-Log -Category Info -Message "SkipShortcuts: $SkipShortcuts"

# Conditional logic
switch ($InstallMode) {
    'Full' {
        Write-Log -Category Info -Message "Performing full installation"
        # Full installation code
    }
    'Minimal' {
        Write-Log -Category Info -Message "Performing minimal installation"
        # Minimal installation code
    }
    'Custom' {
        Write-Log -Category Info -Message "Performing custom installation"
        # Custom installation code
    }
}

if (-not $SkipShortcuts) {
    # Create shortcuts
    Write-Log -Category Info -Message "Creating shortcuts"
}
```

#### Pattern 4: Multi-File Installation

For artifacts with multiple installers:

```powershell
# Locate all installers
$ScriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$Installers = Get-ChildItem -Path $ScriptPath -Filter "*.exe"

foreach ($Installer in $Installers) {
    Write-Log -Category Info -Message "Installing: $($Installer.Name)"
    
   $Process = Start-Process -FilePath $Installer.FullName -ArgumentList "/S" -PassThru -ErrorAction Stop
   $null = $Process.Handle
   if (-not $Process.WaitForExit(600000)) {
      $Process.Kill()
      throw "$($Installer.Name) timed out."
   }
   if ($null -eq $Process.ExitCode) {
      throw "$($Installer.Name) did not report an exit code."
   }
    
    if ($Process.ExitCode -in $SuccessExitCodes) {
        Write-Log -Category Info -Message "$($Installer.Name) completed successfully"
    }
    else {
        Write-Log -Category Error -Message "$($Installer.Name) failed with exit code: $($Process.ExitCode)"
        exit $Process.ExitCode
    }
}
```

### Script Requirements Checklist

- [ ] Script uses standard PowerShell named parameters
- [ ] Script includes logging functionality
- [ ] Script handles errors gracefully
- [ ] Script exits non-zero when the installer fails (any exit code other than 0 or 3010)
- [ ] Installer and uninstaller are silent, synchronous, and bounded by a timeout
- [ ] Script uses relative paths for file access (`$PSScriptRoot` or `Split-Path`)
- [ ] Script includes header comments explaining purpose
- [ ] Script contains ASCII characters only (U+0000 through U+007F)
- [ ] Script name follows convention: `Deploy-[Name].ps1` for dual-use applications or
   `Configure-[Name].ps1` for customization-only packages

Before publishing the package as a VM Application, also verify:

- [ ] `DeploymentType` accepts `Install` and `Uninstall`, with `Install` as the default
- [ ] Running the script with no arguments performs the image-build install path
- [ ] Explicit install and uninstall modes both work when run repeatedly
- [ ] Uninstalling an absent application succeeds
- [ ] The ZIP contains exactly one root-level PowerShell script
- [ ] `vmApplications.json` references the exact ZIP filename and root script
- [ ] The manifest passes `Publish-VMApplications.ps1 -ValidateOnly`

## The Invoke-Customization.ps1 Orchestrator

### Overview

The `Invoke-Customization.ps1` script (`deployments/shared/scripts/Invoke-Customization.ps1`) is the
core orchestration script used by image builds and standard session-host customizations. It handles
**one** customization at a time. VM Applications do not use this orchestrator; Azure runs their
manifest lifecycle commands.

**Key Points:**

- **Location:** `deployments/shared/scripts/Invoke-Customization.ps1`
- **Usage:** Embedded into Bicep/ARM via `loadTextContent()` function
- **Execution:** One instance per customization via VM Run Commands
- **Looping:** Handled by Bicep/ARM deployment, NOT by the script
- **Parameters:** Standard PowerShell parameters, NOT DynParameters

### Parameters

| Parameter | Type | Required | Description |
| --- | --- | --- | --- |
| `APIVersion` | string | No | IMDS API version; the deployment modules supply a cloud-appropriate value |
| `Arguments` | string | No | Arguments string passed to the artifact (default: empty) |
| `BlobStorageSuffix` | string | No | Blob storage endpoint suffix supplied by the deployment modules for managed identity detection |
| `BuildDir` | string | No | Build directory for temporary files; defaults to an empty string, which uses `$env:TEMP` |
| `Name` | string | No | Customization name used for logging and the temporary directory; supplied by deployment modules |
| `SuccessExitCodes` | string | No | Comma-separated accepted exit codes; defaults to `0,3010` |
| `Uri` | string | No | Full HTTP or HTTPS artifact URI; supplied by deployment modules |
| `UserAssignedIdentityClientId` | string | No | Client ID for managed identity authentication |

### How It Works

**Execution Flow:**

```text
1. START: Invoke-Customization.ps1 receives parameters from Run Command
   ↓
2. Log wrapper messages and supplied parameters to C:\Windows\Logs\[Name].log
   ↓
3. Create temp directory ($env:TEMP\[Name] or BuildDir\[Name])
   ↓
4. Authentication check:
   - If Uri is in blob storage AND UserAssignedIdentityClientId provided:
     → Get OAuth token from Azure Instance Metadata Service (IMDS)
     → Add Bearer token to download headers
   - Else:
     → Download without a managed identity authorization header
   ↓
5. Download artifact from Uri to temp directory
   ↓
6. Determine file extension and handle accordingly:
   ├─ .EXE:
   │  └─ Split Arguments into tokens and execute with Start-Process
   ├─ .MSI:
   │  └─ Tokenize Arguments and execute msiexec.exe /i [file] with quiet/no-restart defaults
   ├─ .BAT:
   │  └─ Split Arguments into tokens and execute with cmd.exe
   ├─ .PS1:
   │  ├─ If Arguments provided:
   │  │  ├─ Parse Arguments string into parameter hashtable
   │  │  └─ Call script with splatted parameters: & $Script @params
   │  └─ Else: & $Script
   └─ .ZIP:
      ├─ Extract to subfolder in temp directory
      ├─ Find first .ps1 file in root of extracted content
      ├─ If Arguments provided:
      │  ├─ Parse Arguments into parameter hashtable
      │  └─ Call script with splatted parameters: & $Script @params
      └─ Else: & $Script
   ↓
7. On success, clean up the temp directory if its parent is $env:TEMP
   ↓
8. END: Report success or failure to Run Command
```

### Argument Parsing

**For PowerShell Scripts (.ps1 or .ps1 inside .zip):**

The `Arguments` string is parsed into named parameters using the `ConvertTo-ParametersSplat` function:

**Input Format:**

```text
-ParameterName Value -SwitchParameter -AnotherParam "Value with spaces"
```

**Parsing Rules:**

1. Parameters start with `-` followed by parameter name
2. Switch parameters have no value (set to `$true`)
3. Boolean values: `true` → `$true`, `false` → `$false`
4. Both single (`'`) and double (`"`) quotes are treated as string delimiters and stripped from the value
5. Result is hashtable splatted to the PowerShell script

**Example:**

Deployment configuration:

```json
{
  "name": "MyApp",
  "blobNameOrUri": "MyApp.zip",
  "arguments": "-InstallMode Full -SkipShortcuts -LogPath C:\\Logs"
}
```

Parsed to hashtable:

```powershell
@{
  InstallMode = "Full"
  SkipShortcuts = $true
  LogPath = "C:\Logs"
}
```

Called as:

```powershell
& Deploy-MyApp.ps1 @params
# Equivalent to: & Deploy-MyApp.ps1 -InstallMode "Full" -SkipShortcuts -LogPath "C:\Logs"
```

**For EXE/MSI/BAT files:**

EXE and BAT arguments are split into tokens before `Start-Process`. MSI arguments use a separate
tokenizer: the wrapper adds `/i`, adds `/quiet` and `/norestart` when absent, and rejects package
operation switches and `/forcerestart` or `/promptrestart`. Use appropriate syntax for the executable:

```json
{
  "name": "TeamsBootstrapper",
  "blobNameOrUri": "teamsbootstrapper.exe",
   "arguments": "-p"
}
```

### File Type Handling

| Extension | Handler | Arguments Usage |
| --- | --- | --- |
| **.exe** | `Start-Process -FilePath $file -ArgumentList $args` | Tokenized arguments |
| **.msi** | `msiexec.exe /i $file $args` | Tokenized arguments with quiet/no-restart defaults |
| **.bat** | `cmd.exe $file $args` | Tokenized arguments |
| **.ps1** | `& $script @parsedParams` | Parsed into parameters |
| **.zip** | Extract → Find .ps1 → `& $script @parsedParams` | Parsed into parameters |

### Logging

The wrapper writes its messages to a log file and forwards PowerShell artifact output to both the
log and Run Command output. It does not start a PowerShell transcript or capture all native-process
output in that file.

**Log Location:** `$env:SystemRoot\Logs\<Name>.log`

**Log Content:**

- Supplied parameter values, including the arguments and URI
- Download progress
- Execution commands
- Exit codes
- Any errors

Do not pass secrets in arguments or artifact URIs: the wrapper logs supplied parameter values.

**Example Log:**

```text
[12/22/2024 10:30:15] Starting 'MyApp' customization.
[12/22/2024 10:30:15] Accepted success exit codes: 0, 3010.
[12/22/2024 10:30:16] Downloading '<artifact-uri>' to '<temporary-directory>'.
[12/22/2024 10:30:20] Download complete.
[12/22/2024 10:30:21] Extracting '<downloaded-zip>' to '<extracted-directory>'.
[12/22/2024 10:30:22] Finding PowerShell script in '<extracted-directory>'.
[12/22/2024 10:30:22] Calling '<entry-script>' with arguments '-InstallMode Full'
[12/22/2024 10:32:45] 'MyApp' customization complete.
```

### Bicep Integration

**How Invoke-Customization.ps1 is Called:**

**Image Builds:**
File: `deployments/imageBuild/modules/applyCustomization.bicep`. The module loads the shared
script and supplies common parameters, the customization name and URI, and nonempty optional
arguments and success codes. The excerpt below shows the actual script-loading expression:

```bicep
var customizationScript = loadTextContent('../../shared/scripts/Invoke-Customization.ps1')
```

**Session Hosts:**
File: `deployments/shared/modules/orchestration/sessionHosts/invokeCustomizations.bicep`. This
module omits blank optional arguments and success codes, and loads the script in its Run Command:

```bicep
source: {
   script: loadTextContent('../../../scripts/Invoke-Customization.ps1')
}
```

**Key Points:**

- `loadTextContent()` embeds the entire script inline
- `@batchSize(1)` ensures sequential execution
- Bicep loops through customizations array
- Each customization gets its own Run Command resource
- Run Commands execute independently

## Integration with Deployments

### Image Build Integration

#### Step 1: Deploy Infrastructure and Upload Artifacts

After deploying Image Management, run the artifact updater separately. The helper's
`-UpdateArtifacts` switch prints the suggested updater command when artifacts storage exists;
it does not run the updater.

```powershell
.\deployments\Deploy-ImageManagement.ps1 `
   -Location "<region>" `
   -ParameterFilePrefix "<image-management-prefix>"

# Upload artifacts or refresh them after adding software
.\deployments\Update-ImageArtifacts.ps1 `
   -StorageAccountResourceId "<artifacts-storage-account-resource-id>"
```

Run these workstation commands from the repository root.

The deployment helper's parameters are `Location` (mandatory string), `ParameterFilePrefix`
(mandatory string), `UpdateArtifacts` (optional switch), and `CustomerRootPath` (optional string,
default empty/repository customer folder). `-UpdateArtifacts` only prints the next-step command.
The updater has three parameter sets: mandatory `StorageAccountResourceId` (string); mandatory
`StorageAccountName` and `ResourceGroupName` (strings); or mandatory `PackageOnly` (switch) and
`OutputPath` (string). Optional `DeleteExistingBlobs`, `SkipDownloadingNewSources`, and
`CopyDownloadsToCustomerArtifacts` switches default off. `CustomerRootPath` defaults empty,
`CustomerArtifactsMode` defaults to `Overlay`, `CustomerDownloadsMode` defaults to `Merge`, and
`TempDir` defaults to `[System.IO.Path]::GetTempPath()` and cannot be empty. Both mode parameters
also accept `None`.

#### Step 2: Reference Artifacts in Image Build

Edit your image build parameters file:

Copy and stage the referenced example artifact folders and their required payloads first. Avoid
installing the same application through both a customization and an enabled built-in installer.

```json
{
   "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
   "contentVersion": "1.0.0.0",
   "parameters": {
      "artifactsContainerUri": {
         "value": "<artifacts-container-uri>"
      },
      "userAssignedIdentityResourceId": {
         "value": "<artifacts-managed-identity-resource-id>"
      },
      "customizations": {
         "value": [
            {
               "name": "Office365",
               "blobNameOrUri": "Configure-Office365Policy.zip",
               "arguments": ""
            },
            {
               "name": "Google-Chrome-Enterprise",
               "blobNameOrUri": "Google-Chrome-Enterprise.zip",
               "arguments": "-DeploymentType Install"
            },
            {
               "name": "Configure-EdgePolicy",
               "blobNameOrUri": "Configure-EdgePolicy.zip",
               "arguments": "-DeveloperTools Allowed"
            }
         ]
      }
   }
}
```

**What Happens:**

1. Bicep loops through the `customizations` array
2. For each item, creates a VM Run Command
3. Each Run Command executes `Invoke-Customization.ps1` with:
   - `Name` = customization name
   - `Uri` = constructed full URL (artifactsContainerUri + blobNameOrUri)
   - `Arguments` = arguments string
4. Run Commands execute sequentially (`@batchSize(1)`)

#### Step 3: Deploy Image Build

```powershell
New-AzSubscriptionDeployment `
   -Location "<region>" `
    -TemplateFile ".\deployments\imageBuild\imageBuild.json" `
   -TemplateParameterFile ".\customer\parameters\imageBuild\<image-build-parameters>.json"
```

### Standard Session Host Customization Integration

#### Step 1: Prepare Artifacts

Same as image build - artifacts must be uploaded to blob storage.

#### Step 2: Reference Artifacts in Host Pool Deployment

Edit your host pool parameters file:

```jsonc
{
   "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
   "contentVersion": "1.0.0.0",
   "parameters": {
      "artifactsContainerUri": {
         "value": "<artifacts-container-uri>"
      },
      "artifactsUserAssignedIdentityResourceId": {
         "value": "<artifacts-managed-identity-resource-id>"
      },
      "sessionHostCustomizations": {
         "value": [
            {
               // Configure-OneDrivePolicy: -TenantId is mandatory.
               // Add -RemoteAppShell Enabled for RemoteApp (not full-desktop) host pools.
               "name": "Configure-OneDrivePolicy",
               "blobNameOrUri": "Configure-OneDrivePolicy.zip",
               "arguments": "-TenantId <tenant-id> -WarningMinDiskSpaceLimitInMB 10240 -MinDiskSpaceLimitInMB 5120"
            },
            {
               // Specify only the policies to manage. Use -RemoteAppShell Enabled for RemoteApp pools.
               "name": "Configure-AVDSessionHostPolicy",
               "blobNameOrUri": "Configure-AVDSessionHostPolicy.zip",
               "arguments": "-MaxIdleTime '6 Hours' -MaxDisconnectionTime '6 Hours' -TimeZoneRedirection Enabled"
            },
            {
               "name": "Install-LineOfBusinessApp",
               "blobNameOrUri": "LOBApp.zip",
               "arguments": "-InstallMode Full -SkipShortcuts"
            },
            {
               "name": "Configure-EdgePolicy",
               "blobNameOrUri": "Configure-EdgePolicy.zip",
               "arguments": ""
            }
         ]
      }
  }
}
```

**What Happens:**

1. Bicep loops through the `sessionHostCustomizations` array
2. For each session host VM, creates Run Commands for all customizations
3. Each Run Command executes `Invoke-Customization.ps1` with appropriate parameters
4. Run Commands execute sequentially per VM (`@batchSize(1)`)

#### Step 3: Deploy Host Pool

```powershell
New-AzSubscriptionDeployment `
   -Location "<region>" `
    -TemplateFile ".\deployments\hostpools\hostpool.json" `
   -TemplateParameterFile ".\customer\parameters\hostpools\<host-pool-parameters>.json"
```

## Best Practices

### Script Development

1. **Always Use Logging**
   - Include comprehensive logging in every script
   - Log to `C:\Windows\Logs` for consistency
   - Include timestamps and categories (Info/Warning/Error)

2. **Handle Errors Gracefully**
   - Use try/catch blocks
   - Return meaningful exit codes
   - Log errors before exiting

3. **Make Scripts Idempotent**
   - Check if software is already installed
   - Skip if already configured correctly
   - Allow re-running without issues

4. **Use Relative Paths**
   - Never hardcode paths
   - Use `$PSScriptRoot` or `Split-Path -Parent $MyInvocation.MyCommand.Path`
   - Assume files are in the same directory as the script

5. **Document Your Scripts**
   - Include header comments explaining purpose
   - Document parameters and expected behavior
   - Create a readme.md for complex artifacts

### Artifact Organization

1. **One Script Per Package**
   - Each artifact folder should have exactly one main .ps1 script
   - Use clear, descriptive names
   - Use `Deploy-[Name].ps1` for dual-use applications or `Configure-[Name].ps1` for
     customization-only packages

2. **Keep Packages Small**
   - Don't include unnecessary files
   - For restricted networks, bundle required installers and dependencies before transfer;
     runtime downloads are an exception only when the endpoint is approved and reachable
   - Use separate packages for unrelated functionality

3. **Version Control**
   - Use Update-ImageArtifacts.ps1 to download and package the selected versions
   - Check uploadedFileVersionInfo.txt for current versions
   - Test with new versions before production deployment

### Deployment Strategy

1. **Test in Development First**
   - Test locally before uploading
   - Deploy to dev environment before production
   - Use different parameter file prefixes for environments

2. **Use Image Layers**
   - Install common software in base image
   - Apply environment-specific configs on session hosts
   - Minimize session host customizations for faster provisioning

3. **Parameter Management**
   - Use arguments parameter for environment-specific values
   - Don't hardcode tenant IDs or configuration values
   - Store sensitive data in Key Vault, not in scripts
   - Retrieve sensitive values inside the artifact using an authorized identity; do not pass them
     in customization arguments or URIs because the runner logs those values

### Security

1. **Avoid Hardcoded Credentials**
   - Never store credentials in scripts
   - Use managed identities for authentication
   - Retrieve secrets from Key Vault if needed

2. **Validate Downloads**
   - Verify file hashes for critical downloads
   - Use HTTPS for all downloads
   - Check file signatures where applicable

3. **Minimize Permissions**
   - Scripts run with system privileges - be careful
   - Don't install software that runs with unnecessary permissions
   - Follow principle of least privilege

## Troubleshooting

### Common Issues

#### Issue: Artifact Script Not Executing

**Symptoms:**

- Run Command completes but artifact script doesn't execute
- No errors in Invoke-Customization.ps1 log

**Solutions:**

1. **Check script exists in ZIP:**

   ```powershell
   # Extract and check contents
   Expand-Archive -Path ".\MyApp.zip" -DestinationPath ".\temp" -Force
   Get-ChildItem .\temp\ -Recurse
   # Must see .ps1 file in ROOT of extracted content
   ```

2. **Verify ZIP structure:**
   - ✅ Correct: `MyApp.zip\Deploy-MyApp.ps1`
   - ❌ Wrong: `MyApp.zip\MyApp\Deploy-MyApp.ps1` (extra folder level)

3. **Check Invoke-Customization log:**

   ```powershell
   # On the VM, check the log
   Get-Content "C:\Windows\Logs\MyApp.log"
   # Look for "Finding PowerShell script in"
   ```

#### Issue: Script Fails with "File Not Found"

**Symptoms:**

- Script runs but can't find installer or supporting files
- Error: "Cannot find path..."

**Solutions:**

1. **Use correct path resolution:**

   ```powershell
   # Wrong - don't use hardcoded paths
   $Installer = "C:\Installers\app.msi"
   
   # Correct - use script location
   $ScriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
   $Installer = Get-ChildItem -Path $ScriptPath -Filter "*.msi" | Select-Object -First 1
   
   # Alternative
   $ScriptPath = $PSScriptRoot
   ```

2. **Verify files are in artifact:**

   ```powershell
   # Check artifact folder contents before zipping
   Get-ChildItem .\customer\artifacts\MyApp\ -Recurse
   ```

#### Issue: Parameters Not Being Received

**Symptoms:**

- Script receives wrong parameter values or no parameters
- Parameters show as empty or default values

**Solutions:**

1. **Verify parameter declaration:**

   ```powershell
   # Script must use standard named parameters
   Param(
       [Parameter(Mandatory = $false)]
       [string]$InstallMode = 'Full',
       
       [Parameter(Mandatory = $false)]
       [switch]$SkipShortcuts
   )
   ```

2. **Check arguments format:**

   ```json
   // Correct format in deployment
   {
     "name": "MyScript",
     "blobNameOrUri": "MyScript.zip",
     "arguments": "-InstallMode Minimal -SkipShortcuts"
   }
   
   // Not: "arguments": "InstallMode=Minimal;SkipShortcuts=True"
   ```

3. **Test locally with same syntax:**

   ```powershell
   # Test exactly as Invoke-Customization will call it
   & .\Deploy-MyApp.ps1 -InstallMode Minimal -SkipShortcuts
   ```

4. **Add debug logging:**

   ```powershell
   # At start of script
   Write-Host "Received parameters:"
   Write-Host "  InstallMode: $InstallMode"
   Write-Host "  SkipShortcuts: $SkipShortcuts"
   ```

#### Issue: Installation Returns Non-Zero Exit Code

**Symptoms:**

- Installer executes but returns error code
- Common codes: 1603, 1619, 1641, 3010

**Solutions:**

1. **Accept common success codes:**

   ```powershell
   $Process = Start-Process -FilePath $Installer -ArgumentList $Arguments -Wait -PassThru
   $ExitCode = $Process.ExitCode
   
   # 3010 = reboot required (still success)
   # 1641 = reboot initiated; accept it only when that behavior is intentional
   if ($ExitCode -eq 0 -or $ExitCode -eq 3010) {
       Write-Log "Installation successful (exit code: $ExitCode)"
       exit 0
   }
   else {
       Write-Log -Category Error -Message "Installation failed with exit code: $ExitCode"
       exit $ExitCode
   }
   ```

2. **Enable detailed logging:**

   ```powershell
   # For MSI
   $LogFile = Join-Path $env:TEMP "installer.log"
   $Arguments = "/i `"$Installer`" /qn /norestart /l*v `"$LogFile`""
   
   # For EXE (if supported)
   $Arguments = "/silent /log:`"$LogFile`""
   ```

3. **Verify prerequisites:**
   - Check if installer requires specific OS version
   - Verify architecture matches (x86 vs x64)
   - Ensure .NET Framework or VC++ redistributables are installed

### Diagnostic Tools

#### View Artifact Versions

```powershell
# Check what's currently deployed
$StorageAccount = "<storage-account-name>"
$Container = "<container-name>"
$Context = (Get-AzStorageAccount -ResourceGroupName "<resource-group-name>" -Name $StorageAccount).Context

Get-AzStorageBlob -Container $Container -Context $Context | 
    Select-Object Name, LastModified, Length |
    Format-Table -AutoSize
```

#### Download and Inspect Artifact

```powershell
# Download artifact for inspection
$BlobName = "MyApp.zip"
$LocalPath = ".\temp\$BlobName"

Get-AzStorageBlobContent -Container $Container -Blob $BlobName -Destination $LocalPath -Context $Context

# Extract and inspect
Expand-Archive -Path $LocalPath -DestinationPath ".\temp\extracted" -Force
Get-ChildItem .\temp\extracted\ -Recurse
```

#### Check Run Command Logs

**Image Build:**

When `collectCustomizationLogs` is enabled and a logs storage account is supplied, supported Run
Commands send output to blob storage. The container defaults to `image-customization-logs` and can
be changed with `logContainerName`. See the [Image Build logs troubleshooting guide](troubleshooting.md#image-build-logs) for details on accessing them.

Alternatively, check logs directly on the build VM while it is available, before build cleanup:

```powershell
# On build VM during image build
# Each customization creates its own log file
Get-Content (Join-Path $env:SystemRoot 'Logs\<customization-name>.log')

# List all customization logs
Get-ChildItem (Join-Path $env:SystemRoot 'Logs') -Filter '*.log' |
    Sort-Object LastWriteTime
```

**Session Host:**

```powershell
# On session host, check individual customization logs
Get-Content (Join-Path $env:SystemRoot 'Logs\<customization-name>.log')

# View all customization logs sorted by execution time
Get-ChildItem (Join-Path $env:SystemRoot 'Logs') -Filter '*.log' |
    Sort-Object LastWriteTime |
    ForEach-Object {
        Write-Host "`n=== $($_.Name) (Last Modified: $($_.LastWriteTime)) ===" -ForegroundColor Cyan
        Get-Content $_.FullName -Tail 20
    }

# Check VM Run Command execution status
Get-Content "C:\WindowsAzure\Logs\Plugins\Microsoft.CPlat.Core.RunCommandWindows\*\*\RunCommand.log" -Tail 100
```

### Getting Help

If you encounter issues not covered here:

1. **Check existing documentation:**
   - [Update-ImageArtifacts Script Guide](update-image-artifacts.md)
   - [Troubleshooting Guide](troubleshooting.md)
   - [Quick Start Guide](quick-start.md)

2. **Review example artifacts:**
   - `customer-examples/artifacts/Microsoft-VSCode/` - Simple installer example
   - `customer-examples/artifacts/Configure-Office365Policy/` - Configuration example
   - `customer-examples/artifacts/Microsoft-FSLogix/` - Download and install example

3. **Search GitHub issues:**
   - [FederalAVD Issues](https://github.com/Azure/FederalAVD/issues)
   - Search for error messages or similar problems

4. **Create a new issue:**
   - Include artifact script code
   - Include relevant log excerpts
   - Describe expected vs. actual behavior
   - Mention Azure environment (Commercial, Government, etc.)

## Related Documentation

- [Update-ImageArtifacts Script Guide](update-image-artifacts.md) - Detailed script documentation
- [VM Applications Guide](vm-applications.md) - Manifest, publication, assignment, and remediation
- [Quick Start Guide](quick-start.md) - Complete deployment walkthrough
- [Parameters Reference](parameters.md) - All deployment parameters
- [Air-Gapped Cloud Guide](air-gapped-clouds.md) - Special considerations for air-gapped environments

---

**Last Updated:** September 2026
