[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: [Parameters](reference.md) · [Artifact contract](reference-artifact-contract.md) · **Artifact authoring** · [Artifact helpers](reference-artifact-helpers.md) · [Artifact script](reference-artifact-script.md) · [Artifact downloads](reference-artifact-downloads.md) · [Artifact staging](reference-artifact-staging.md)

# Artifact authoring and maintenance

**For maintainers:** Use this Image Management reference to maintain bundled artifact templates and prerequisite snapshots.

See [Third-party notices](../../../THIRD-PARTY-NOTICES.md) for vendor ownership and licensing.
Inventory approval references record maintainer decisions, not independent proof of
redistribution rights; review the applicable terms for each package and distribution method.

See [artifact lifecycle contracts](reference-artifact-lifecycle.md) for PowerShell packaging and refresh ownership.

## Repository-managed templates and snapshots

### Bundled Teams prerequisites

Two unchanged Microsoft installers are approved repository snapshot exceptions for code-only
Git mirroring. They live at the root of `deployments/shared/artifacts/`, so the existing uploader
automatically stages them as loose base files; no new upload command or customer copy is needed.
Customer files with the same names override these snapshots during the initial overlay. Subsequent
connected downloads can replace them without changing the checked-in snapshots. In Secret/Top Secret, the existing
base manifest entries have no public download URL and retain the staged files.

| File | Purpose |
| --- | --- |
| `vc_redist.x64.exe` | x64 VC++ runtime for Teams media optimization |
| `MsRdcWebRTCSvc.msi` | Windows session-host redirector for supported WebRTC endpoints, including Linux thin clients |

[prerequisite-packages.json](../../../deployments/shared/data/prerequisite-packages.json) records source
and resolved URLs, versions, acquisition dates, lengths, SHA-256 values, Microsoft signature status,
and redistribution review notes. Both signatures were valid at acquisition. Keep the original signed
installers unchanged, including embedded terms. Microsoft licensing applies; maintainer inclusion
approval and a public download do not establish redistribution rights. VC++ redistribution is subject
to the licensed-user restrictions in Microsoft's linked guidance. Establish applicable rights before
public publication. This exception does not itself authorize other installer binaries.

Each snapshot is limited to 25 MiB. Use the [shared refresh script or workflow](#refresh-administrative-templates)
to refresh the installers and their inventory together. The script verifies Microsoft signatures,
reads installer versions without executing them, and rejects oversize or invalid replacements.
Review vendor terms and run `Invoke-Pester -Path tests/ImageBuild.Teams.Tests.ps1` with Pester 5.7.1.
The [scheduled refresh](#scheduled-artifact-refresh) prepares reviewed PRs rather than automatically
adopting new binaries on the default branch.

The WebView2 standalone installer remains outside ordinary Git. Transfer it only
when needed to install or service the actual image's runtime, using the
[prerequisite transfer publisher](../../reference/air-gapped-release.md#air-gapped-prerequisite-release-publisher)
or an approved source. Git mirroring does not carry GitHub release assets. See the
[Teams runtime and optional WebRTC contract](../image-build/reference.md#requireteamswebrtc).

### Policy artifact help standard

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

Check help coverage with the policy artifact help tests in
`tests/Artifacts.ConfigurePolicy.Tests.ps1`.

### Policy parameter values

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

Browser scripts use `-DeveloperTools Allowed|Blocked|Unchanged|NotConfigured`.
OneDrive uses `-RemoteAppShell Enabled|Disabled|Unchanged|NotConfigured`.

Use each artifact's `ResetPolicy` allowlist for targeted collection/scalar resets. A reset
does not undo application/profile state, remove domain/MDM settings, or suppress the artifact's
other image defaults. Policy-file tests cover reconciliation and malformed-file preservation;
only a representative deployed Windows/application test establishes effective behavior.

The embedded Registry.pol writers reject malformed headers and record boundaries instead
of discarding them and overwriting the remaining policy. If validation fails, preserve the
original file and investigate or restore it through the approved Local Group Policy recovery
process; do not delete the file just to make an image build pass. Set/remove operations
reconcile earlier deletion directives; list resets clear only the owned policy subkey.

### Bundled policy templates

Small administrative-template packages may be tracked with their owning example artifact to
support reproducible, offline policy configuration. This policy exception does not cover application
installers, security-tool executables, generated artifact ZIPs, or customer content; the two
[Teams prerequisite snapshots](#bundled-teams-prerequisites) have a separate explicit exception.
The AVD, Edge, Chrome, and Office example artifacts contain ready-to-copy `AdminTemplates`
folders. Only ADMX, matching English (`en-us`) ADML, and supplied vendor notices are retained.
The native Edge and Office packages separately used by Image Build are described below.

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
[`policy-packages.json`](../../../customer-examples/artifacts/policy-packages.json). The policy artifact
tests enforce the 25 MiB limit, recorded lengths and SHA-256 hashes, notices, and the tracked
binary allowlist. GitHub Actions runs those tests for artifact changes. Validate locally with:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path tests/Artifacts.ConfigurePolicy.Tests.ps1
```

#### Bundled template layout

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

#### Refresh administrative templates

The [Prepare bundled artifact refresh PR workflow](../../../.github/workflows/refresh-bundled-artifacts.yml)
runs every Monday at 06:23 UTC and can also be started manually. GitHub may delay scheduled runs.
It calls [Update-RepositoryArtifactSnapshots.ps1](../../../tools/Update-RepositoryArtifactSnapshots.ps1)
once to refresh AVD, Edge, Chrome, and Office templates, plus the bundled VC++ and WebRTC installers.
Vendor-specific downloads and extraction stay inside the script; every template family uses
[New-PolicyTemplateSnapshot.ps1](../../../tools/New-PolicyTemplateSnapshot.ps1) to build the English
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

The script updates [policy-packages.json](../../../customer-examples/artifacts/policy-packages.json)
for changed template packages and
[prerequisite-packages.json](../../../deployments/shared/data/prerequisite-packages.json) for changed
installers. These inventories, rather than this guide, identify the bundled versions, source
revisions, sizes, and hashes. Unchanged packages leave their inventory records untouched. The
workflow includes changed inventories and notices in the same review PR as the refreshed files.
Both inventories identify the publisher. Historical approval entries and refresh references do
not independently establish publisher authorization; unresolved rights remain for maintainer review.

For Image Build optimization, the refresh also retains the native signed Edge CAB and Office
EXE under `deployments/shared/artifacts/` and updates their public download URLs in the base
manifest. Their source hashes and lengths are recorded in the same policy inventory. These
native packages are separate from the extracted customer-example folders described above. The
workflow regenerates the Image Build ARM template with the pinned Bicep version because it embeds
the public URLs, and checks its Template Spec size budget.
Maintainer approval and public availability do not establish redistribution rights; review
the current publisher terms for the native packages as well.

The schedule becomes active after the workflow is merged into the default branch and Actions
is enabled. Manual runs are available from GitHub Actions as well.
Enable **Allow GitHub Actions to create and approve pull requests** in the repository's Actions
settings. The job requests content and PR write permissions only for its own execution. It runs
the policy, prerequisite and automation tests before pushing a uniquely named automation branch and opens a **draft PR**;
it never merges or writes directly to the default branch. Unchanged packages do not create PRs.
Do not depend on bot-created PR events for required checks; GitHub may require approval or suppress
dependent runs. For a separate required check, manually run **Validate bundled artifacts** on the
proposed PR branch. Review any Actions approval requests shown on the PR.

### Scheduled artifact refresh

Repository snapshots, offline transfer releases, and customer artifacts have different owners and
approval boundaries. None of these schedules deploys an image, promotes a gallery version, or
updates a customer host pool automatically.

| Workflow | UTC Schedule | Result |
| --- | --- | --- |
| [Prepare bundled artifact refresh PR](../../../.github/workflows/refresh-bundled-artifacts.yml) | Monday 06:23 | Review PR for changed AVD, Edge, Office, Chrome, x64 VC++, and WebRTC snapshots |
| [Prepare offline artifact release](../../../.github/workflows/refresh-offline-artifacts.yml) | Wednesday 07:41 | Dated draft when payload identity/source revision changes, or the first successful check of a new month; protected public publication follows approval |
| [Monitor artifact automation freshness](../../../.github/workflows/monitor-artifact-freshness.yml) | Daily 09:19 | One tracking issue for failed/disabled/stale checks, overdue reviews or missing publication |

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

#### Activate and operate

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
   Run the current workflow filename: the monitor checks that identity. Use scheduled emulation for
   the bundled refresh and ordinary dispatch without forcing a candidate for the offline builder.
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
[Test-ArtifactAutomationFreshness.ps1](../../../tools/Test-ArtifactAutomationFreshness.ps1), check its
`Healthy` result, and alert the owner; also monitor that external job's heartbeat. GitHub CLI read
access is sufficient for the standalone report. See GitHub's
[schedule limitations](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule).

#### Customer application refresh

Customer software manifests and payloads stay in private customer-controlled scheduling, not these
public workflows. Schedule the [artifact updater](reference-artifact-script.md) before each monthly
image cycle, with an additional approved emergency refresh path. Dynamic URLs/GitHub/WinGet sources
resolve on each run; pinned URLs and versions still need deliberate review and editing. Assign an
owner, alert on failed or missed runs, and retain an inventory of versions/hashes for each image cycle.

On a connected private preparation runner, use the existing private customer root and a unique
working directory:

```powershell
$work = Join-Path $env:TEMP "FederalAVD-Refresh-$([guid]::NewGuid().ToString('N'))"
& .\deployments\Update-ImageArtifacts.ps1 -PackageOnly -AirGapped `
   -CustomerRootPath '<customer-root-path>' `
    -OutputPath (Join-Path $work 'output') -TempDir (Join-Path $work 'temp')
```

This output is a working directory, **not an approved transfer bundle**. Select and verify only
approved packages. Native Edge and Office policy packages are distinct from the Office, OneDrive,
and Teams application installers that must be obtained from appropriate target-cloud sources.
Use the [monthly operations runbook](../../operate/monthly-image-release.md) for controlled transfer, upload,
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
anything. Review the diff before committing. The image-build scripts do not invoke the refresh
tools; the optimizer retrieves native policy packages from the configured artifact container or,
when no container is configured, from the pinned public URLs.

After reviewing a local refresh or merging a refresh PR, replace the customer artifact's entire
`AdminTemplates` folder and associated notice, then run `Update-ImageArtifacts.ps1` to package/upload
it. Customer copies are not updated automatically. Never raise the size budget just to accommodate
a larger installer. Keep obsolete administrative-template download entries out of customer manifests
so ordinary artifact updates do not overwrite the selected snapshot. Other connected download
entries can still replace their staged packages; exported runtime artifacts must be inventoried
separately from checked-in snapshots.

**Next:** [Artifact helpers](reference-artifact-helpers.md).
