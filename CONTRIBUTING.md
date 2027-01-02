# Contributing to FederalAVD

Use this guide for contributions made manually or with GitHub Copilot. Repository
documentation and checks, not a previous chat or a contributor's personal Copilot
configuration, should provide enough context to reproduce and review a change.

## Get ready

1. Read the [README](README.md), [design](docs/plan/architecture.md), and the documentation
   for the component you intend to change.
2. Clone the repository and open its root folder in your editor. Create a focused
   branch and check `git status` before editing; preserve unrelated local changes.
3. Have Git and PowerShell available. Bicep changes and compilation checks require
   the standalone Bicep CLI or Azure CLI with Bicep; see
   [Bicep version](#bicep-version). PowerShell tests use Pester;
   Template Spec packaging checks also require Az.Resources. Use a Pester version
   compatible with the selected tests and their documented invocation.
4. Azure sign-in is not needed for offline compilation and packaging checks.
   Publication and deployment tests require authorized access to an isolated test
   environment. Confirm the active cloud, subscription, resource group, and expected
   cost before any Azure writes.

Do not put credentials, customer identifiers, or deployment-specific data in
source, examples, logs, or PR attachments. Keep customer configurations under the
git-ignored [customer folder](customer/README.md). Copy reference packages and
parameters from [customer-examples](customer-examples/) for deployment use; change
tracked examples only when the contribution intentionally updates those examples.
Report vulnerabilities through the [security policy](SECURITY.md), not a public issue.

## Bicep version

The supported version is pinned in [tools/bicep-version.txt](tools/bicep-version.txt).
Install the
[standalone Bicep CLI](https://learn.microsoft.com/azure/azure-resource-manager/bicep/install#install-manually)
or run `az bicep install --version v0.50.24`. On Windows, prefer the standalone
`bicep` CLI on `PATH` over `az bicep` to avoid local console-encoding errors on
UTF-8 Bicep output. After changing Bicep,
regenerate affected ARM JSON with `bicep build <file>.bicep --outfile <file>.json`,
building generated dependencies first. Run `./tools/Test-BicepBuild.ps1` before opening a PR;
its default exclusions are the Image Validation and FSLogix Profile Management add-ons.
Automated offline validation runs in the
[Validate Contributions](.github/workflows/validate-contributions.yml) workflow and
locally via `pwsh -File tools/Invoke-ContributionValidation.ps1`; see
[Validate the change](#validate-the-change) and
[Automated CI validation](#automated-ci-validation).

## Working with Copilot

The repository-wide entry point is
[.github/copilot-instructions.md](.github/copilot-instructions.md). Specialized
workflows live in [.github/skills](.github/skills/).

- Enable repository custom instructions in your Copilot client where supported.
  Check its instruction/context references or diagnostics to confirm that this
  repository's instructions are loaded; support and visibility vary by client.
- For a task, have Copilot read this guide, the applicable skill, and the affected
  source before proposing edits. If automatic skill discovery is unavailable,
  explicitly attach or reference the relevant `SKILL.md`.
- Include the desired outcome, affected component, target cloud, and acceptance
  criteria. Do not assume a new chat has context from another contributor's session.
- Ask for the exact validation commands, results, and remaining live checks.
  Review generated changes yourself: instructions guide the assistant but do not
  guarantee correctness or replace tests and maintainer review.

For example:

> Read CONTRIBUTING.md, the repository Copilot instructions, and the Bicep
> maintenance skill. Update the specified host-pool behavior without changing
> public parameter names. Trace affected module callers, Portal forms, examples,
> and documentation. Run the relevant offline checks and list any live validation
> that remains.

Keep reusable decisions in repository documentation, not only in chat. Link from
the relevant skill or repository instructions instead of duplicating detailed
rules across multiple files.

## Choose the applicable workflow

Read every skill that applies to the change, including overlapping workflows.

| Change | Workflow |
| --- | --- |
| Bicep, generated ARM, module contracts, Template Specs | [Bicep maintenance](.github/skills/federalavd-bicep-maintenance/SKILL.md) |
| Portal forms, defaults, constraints, parameter bindings | [UI form maintenance](.github/skills/federalavd-ui-form-maintenance/SKILL.md) |
| Session-host Azure Policy and remediation | [Policy authoring](.github/skills/federalavd-policy-authoring/SKILL.md) |
| Windows policy scripts or artifacts | [Windows policy validation](.github/skills/federalavd-windows-policy-validation/SKILL.md) |
| Software artifacts and download definitions | [Artifact authoring](.github/skills/federalavd-artifact-authoring/SKILL.md) |
| Restricted-network dependencies and transfer inventories | [Air-gapped readiness](.github/skills/federalavd-air-gapped-readiness/SKILL.md) |
| Deployment ordering and resource ID wiring | [Dependency review](.github/skills/federalavd-deployment-dependency-review/SKILL.md) |
| AVD alert queries | [KQL validation](.github/skills/avd-alert-kql-validation/SKILL.md) |
| Compliance evidence and control mappings | [Compliance review](.github/skills/federalavd-compliance-review/SKILL.md) |

## Make a focused change

For a new add-on, start with the [shared naming quick start](docs/reference/naming-convention.md#add-on-developer-quick-start).
Its expandable Automation Account and Function App examples include the typed convention
parameter, target context, optional name overrides and complete resource-module calls.

1. Trace the entry point, shared modules, callers, parameters, and outputs before
   editing. Prefer shared-module reuse for capabilities used by multiple solutions.
2. Edit Bicep sources, not generated ARM JSON. Rebuild affected tracked ARM files,
   including generated-template dependencies in the order specified by the
   [Bicep skill](.github/skills/federalavd-bicep-maintenance/SKILL.md); see [Bicep version](#bicep-version).
   Keep existing file-level `metadata` declarations together at the top, before
   `targetScope`, imports, and other declarations. This is a repository convention,
   not a language requirement; [Bicep declaration order](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/file#bicep-format)
   does not affect deployment behavior.
3. Keep public contracts stable unless a breaking change is intentional and
   documented. Update affected Portal forms, reference parameters, tests, and
   deployment documentation together.
   Keep each deployment solution's overview and entry links in its `README.md`;
   place detailed guides in its local `docs/` folder. Module and script-folder
   READMEs remain beside their code. Cross-solution guidance stays in the repository
   `docs/` folder. Rebase inbound and outbound links whenever a guide moves.
4. Keep PowerShell scripts ASCII-only. Follow the authoritative-source and live
   behavior verification requirements in the relevant Windows policy or KQL skill;
   an existing registry value or query is not proof of correctness.
5. Explain architectural decisions in the relevant documentation, starting with
   the [design documentation](docs/plan/architecture.md). Keep publication-only packaging
   transformations separate from Bicep deployment logic and tracked ARM output.

## Validate the change

Run checks from the repository root. Before opening a PR, run the full offline
contribution validation entry point:

```powershell
pwsh -File tools/Invoke-ContributionValidation.ps1
```

This script runs five read-only gates without modifying repository files or
rewriting generated ARM JSON: PowerShell syntax, raw-byte ASCII, and `customer/`
hygiene; Bicep-to-ARM synchronization via `./tools/Test-BicepBuild.ps1`; the
Pester 5.7.1 suite (which can be narrowed with `-PesterPath`, auto-scoped to
changed files with `-TestScope Auto -BaseRef origin/main`, or sharded with
`-ShardIndex` and `-ShardCount`); offline Template Spec size-budget checks; and
offline Markdown relative link and anchor checks via `tools/Test-DocsLinks.cjs`
(plus an informational `tools/Test-DocsStructure.ps1` summary on the repository
root). If Bicep-to-ARM drift is reported, rebuild the affected `.bicep` files in
dependency order with `bicep build` and re-run validation.

On Windows, both `tools/Invoke-ContributionValidation.ps1` and
`tools/Test-BicepBuild.ps1` prefer the standalone `bicep` CLI over `az bicep`
for UTF-8 compatibility. If `bicep` is not on `PATH`, `Invoke-ContributionValidation.ps1`
also checks standard Azure CLI install locations (`$env:AZURE_CONFIG_DIR\bin` and
`~\.azure\bin`) before running child checks.

During iterative work, start with the smallest relevant test files; add regression
coverage for changed behavior and broaden the selection when shared dependencies
are affected. Read the selected tests for additional prerequisites.

For example, after following the Bicep skill's build and synchronization steps:

```powershell
Import-Module Pester -RequiredVersion 5.7.1

# Select the component test relevant to your change.
Invoke-Pester -Path tests\HostPool.Tests.ps1

# For changes affecting generated templates and publication size:
Invoke-Pester -Path tests\TemplateSpecs.Tests.ps1,tests\HostPool.OrchestratorSize.Tests.ps1

git diff --check
```

### Pester tests in VS Code

Name focused suites `Component.Area.Tests.ps1` (for example,
`HostPool.Networking.Tests.ps1` or `FSLogix.Backup.Tests.ps1`) and broad component
suites `Component.Tests.ps1`. Reuse the existing component prefix; cross-solution
contracts use `Deployments` or `SharedModules`, and artifact suites use `Artifacts`.
Keep acronyms uppercase (`VM`, `UI`, `UWP`, `URL`) and preserve product spelling
such as `FSLogix`. Shared helper scripts retain their `TestHelpers.ps1` suffix,
without `.Tests.ps1`, so Pester does not discover them as suites.

The repository test suite uses Pester 5.7.1. The validated local environment is
Windows with PowerShell 7.6. Tests that compile templates require Azure CLI and
Bicep; publishing-package checks require Az.Resources, and mocked Azure workflows
may also require Az.Accounts. Read individual tests for additional prerequisites.
No Azure sign-in is needed for these offline checks.

Naming tests validate the current centralized policy and bundle behavior, not
compatibility with the former naming implementation. Bundle scenario fixtures
contain inputs only; assert intended current behavior in the tests.

Install Pester for the PowerShell 7 account used by VS Code:

```powershell
Install-Module Pester -RequiredVersion 5.7.1 -Scope CurrentUser
```

Install the recommended **PowerShell** (`ms-vscode.powershell`) and **Pester Tests**
(`pspester.pester-test`) extensions. Use **PowerShell: Show Session Menu** to
select PowerShell 7.6. Reload the VS Code
window after installation, open **Testing**, and refresh the tests. Workspace
settings discover all `tests/**/*.Tests.ps1` files. Run or debug individual cases,
groups, files, or the entire suite from Testing. Identifier naming discovery
compiles a local naming-policy fixture to generate boundary cases, so Azure CLI
and Bicep must be available when refreshing the full test tree.

The equivalent CLI run from the repository root is:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path '.\tests' -Output Detailed

# Limit a run to Session Host Replacer tests.
Invoke-Pester -Path '.\tests\SessionHostReplacer*.Tests.ps1' -Output Detailed
```

Tests keep runtime setup and helpers in `BeforeAll` and use Pester 5 assertion
switches. Generate discovery data in `BeforeDiscovery` and use `-ForEach` or
`-TestCases` rather than closing over discovery-loop variables. Keep discovery
free of Azure requests and runtime side effects so both the Testing tree and
filtered individual runs work. Script-style regression checks are exposed as
`It` cases, not executed while discovering the test tree.
Use descriptive local names instead of PowerShell automatic variables such as
`$PROFILE`, `$Matches`, `$Error`, or `$Event`; intentional reads and native
exit-code simulation in mocks are different from accidental shadowing.
These are offline tests; passing them does not establish live Azure behavior.

### Deployment validation

Template Spec checks measure the complete serialized package, including linked
artifacts, the Portal form, and envelope allowance. Report remaining headroom;
source or ARM file size alone is insufficient. See the
[size-budget tests](tests/TemplateSpecs.Tests.ps1).

Offline parsing, compilation, restoration-equivalence, and size checks do not prove
Azure service acceptance or user-visible behavior. Follow the applicable skill's
live requirements: Portal text-binding changes need a render smoke test, and
publisher changes need publication and deployment validation. Identify the
tested cloud and scenarios; do not extrapolate success to other clouds.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/docs-library-layout-dark.png">
  <img alt="Where FederalAVD docs live: the front door README, the docs library, and cover pages next to the code" src="docs/images/docs-library-layout.png">
</picture>

See [For maintainers](docs/contribute/README.md) for documentation and implementation guidance.

Documentation-only changes need link and formatting checks, not deployment tests,
unless they change executable examples that require validation. If any required
check cannot run, state the blocker and remaining validation explicitly rather
than reporting the change as fully validated.

### Markdown lint

With Git, PowerShell 7, and Node.js 22 or later installed, run:

```powershell
npm ci --prefix tools/markdownlint --ignore-scripts
.\tools\Test-Markdown.ps1
```

The installation uses the checked-in dependency lock file. The script runs
the pinned `markdownlint-cli2` version using Node.js and
`docs/.markdownlint.json` against tracked Markdown, excluding `customer/`.
Installing dependencies requires access to the npm registry unless they are cached.
If direct access to the public npm registry is restricted, use an approved
npm-compatible registry or proxy configured for your environment. Check the
active registry with `npm config get registry`; the lock file's public registry
URLs allow npm to use that configured registry. Keep TLS certificate validation
enabled. An offline install with `npm ci --prefix tools/markdownlint --ignore-scripts --offline`
is possible only when the required packages are already cached.
The same command runs in the [Validate Markdown](.github/workflows/validate-markdown.yml)
GitHub Actions workflow for pull requests, pushes to `main`, and manual runs.
The configuration allows HTML `<b>` for bold text in expandable HTML summaries,
where Markdown emphasis may not render. `tools/Test-Markdown.ps1` validates formatting rules (`markdownlint-cli2`), while
`tools/Invoke-ContributionValidation.ps1` delegates Gate 5 link and anchor checks
to `node tools/Test-DocsLinks.cjs` (which uses `markdown-it` installed by
`npm ci --prefix tools/markdownlint --ignore-scripts`) and appends
`tools/Test-DocsStructure.ps1` counts as informational output; run both checks
when editing Markdown.

### Automated CI validation

The [Validate Contributions](.github/workflows/validate-contributions.yml) workflow
runs `tools/Invoke-ContributionValidation.ps1` across a `fast-checks` job (syntax,
ASCII, `customer/` hygiene, Bicep build sync, Template Spec headroom, and Markdown
links and anchors via `tools/Test-DocsLinks.cjs`) and a dynamic `pester` matrix
(1-4 shards for targeted pull requests or 6 shards for full runs), reporting
overall status through the `Validate Contributions` aggregator job.

- **Coexistence with other workflows:** `validate-contributions.yml` runs alongside
  [Validate Markdown](.github/workflows/validate-markdown.yml) (`./tools/Test-Markdown.ps1`)
  and [Validate bundled artifacts](.github/workflows/validate-bundled-artifacts.yml).
  The bundled-artifacts workflow remains separate for targeted artifact-path validation,
  with follow-up consolidation into `validate-contributions.yml` planned.
- **Required check and status badge:** The badge in [README.md](README.md) shows
  `main` workflow status only and does not provide merge protection. Configure
  repository branch protection or rulesets to require the exact check-run name
  `Validate Contributions` pinned to the **GitHub Actions** app (not individual
  shard checks, whose count varies by change scope).
- **Offline CI vs. live Azure validation:** CI runs strictly offline on GitHub-hosted
  runners with no Azure credentials. Passing CI does not establish deployment
  acceptance across Azure Commercial, Azure Government, Azure Government Secret,
  or Azure Government Top Secret; live multi-cloud validation remains required as
  described in [Deployment validation](#deployment-validation).
- **Triggers and fail-closed path-scoped Pester selection:**
  `validate-contributions.yml` triggers on `pull_request` and `push` targeting
  `main`, plus `workflow_dispatch` (PRs targeting non-`main` branches do not
  trigger it). On `pull_request` events targeting `main`, the `changes` job
  runs `tools/Invoke-ContributionValidation.ps1 -PlanOnly` to select matching
  component, documentation, reverse-referenced (via `git grep`), and
  cross-cutting suites (1-39 suites across 1-4 weight-balanced shards). Any
  change under `deployments/shared/`, `.github/`, shared helper scripts,
  `tests/**/*.md`, unknown paths, deleted tests, planner errors, empty diffs,
  or >39 matched suites fails closed to the full 6-shard run, as do `push` to
  `main` and `workflow_dispatch`. Run the same planner locally with
  `pwsh -File tools/Invoke-ContributionValidation.ps1 -TestScope Auto -BaseRef origin/main`.
- **Fork PR approvals, superseded runs, and private forks:** Fork PRs run with
  read-only `contents: read` permissions on `pull_request`. Requiring maintainer
  approval for all outside collaborators (rather than only first-time contributors)
  tightens runner gating at the cost of extra approval clicks. Concurrency cancels
  in-progress `pull_request` runs (`cancel-in-progress: true`), so pushing new
  commits can briefly show the canceled `Validate Contributions` check on the
  superseded commit in the PR UI until the latest run finishes. Private forks
  should note that a full run consumes 7 `windows-latest` jobs (`fast-checks`
  20m max plus 6 Pester shards 25m max) and 2 `ubuntu-latest` jobs (`changes`
  and aggregator, 5m max each); targeted PRs consume 2-5 `windows-latest` jobs
  plus 2 `ubuntu-latest` jobs.

## Submit a pull request

Include:

- The problem, intended behavior, and scope of the change.
- Affected components and clouds, compatibility considerations, and any migration
  steps or intentional deviations from documented behavior.
- Exact validation commands and outcomes, size headroom where applicable, and
  live-test evidence or checks still outstanding.
- Related documentation updates and any known limitations.

Review the final diff for unrelated changes, generated-file synchronization, and
sensitive data before submitting. Follow the CLA bot's instructions in this guide
and the [Code of Conduct](CODE_OF_CONDUCT.md).
