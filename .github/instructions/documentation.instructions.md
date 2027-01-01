---
description: "Use when creating, moving, reviewing, or maintaining FederalAVD documentation."
applyTo: "**/*.md"
---

# Documentation guidance

## Documentation homes

- The root [README](../../README.md) is the front door, about 150 lines.
- The [documentation library](../../docs/README.md) lives under `docs/`:
  `get-started`, `plan`, `solutions`, `add-ons`, `operate`, `troubleshoot`,
  `reference`, and `images`. Create a folder when its first real page is ready.
- A `README.md` next to deployment code is a cover page, at most 80 lines.
  Link to the library instead of duplicating detailed guidance.
- Maintainer pages remain next to code, including `scripts/`, `shared/modules/`,
  and policy `AUTHORING.md`. Start them with a **For maintainers** line linking
  to the relevant component page. Artifact READMEs remain under
  `customer-examples/artifacts/<name>/`.

## Page sets and navigation

- Use this component page order: `README.md` (overview), `plan.md`, `deploy.md`,
  `operate.md`, `monitor.md`, `troubleshoot.md`, `reference.md`, and optional
  `how-it-works.md`. Small components can use a single `README.md` with these
  headings in the same order. Do not create empty placeholder pages.
- Start every library page with a breadcrumb line followed by a page-set bar.
  Bold the current page; link only to pages that exist. For example:

  ```markdown
  [FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Host Replacer
  **Overview** · [Plan](plan.md) · [Deploy](deploy.md)
  ```

- End every page with one **Next:** link. Use relative links and plain
  GitHub-flavored Markdown that renders in GitHub and GitLab without a site
  generator. Do not use MkDocs-only syntax. Store pictures under `docs/images/`.
- When moving a page, leave no stub. In the same change, rewrite every reference
  throughout the repository, including Markdown, portal form URLs, Bicep, ARM,
  PowerShell, instructions, and tests. List every old and new path in the PR.
  Use `tools/Move-DocPage.ps1` and validate links and anchors.
- When moving and rewriting pages, use separate commits: move, redistribute,
  then trim.
- Image Validation and FSLogix Profile Management belong to Jason Masten.
  Any docs PR may change .md files in those folders. Do not change the way the functionality works, but template regeneration is permitted.

## Scope: write for the busy admin

- Write for an admin or AVD implementer deploying and running FederalAVD, not
  for someone learning Azure from scratch.
- Keep FederalAVD-specific content: what a feature does and when to use it;
  form choices and defaults and why; Azure Government, GCC High, DoD, and
  air-gapped differences; prerequisites, steps, gotchas, limits, and pictures.
- Do not repeat Microsoft Learn. Summarize general Azure, AVD, FSLogix, or
  Entra concepts in one to three actionable sentences or a plain statement,
  then link to the official `https://learn.microsoft.com/<path>` page without a
  locale. The summary must be useful to air-gapped operators without the link.
- Do not copy tables of SKUs, limits, ports, or roles maintained by Learn.
  State what FederalAVD needs and link to the official documentation.
- Ask for each section: "Would this be wrong or missing if someone only read
  Learn?" If not, summarize and link.
- Never drop FederalAVD-specific details. Generic material may be replaced by a
  summary and a Learn link.

## Writing

- Write plain language for a first-time user; lead with what to do, then why.
- Recommend Template Spec portal forms for first deployments and exported
  parameter files for repeats. Link to existing prerequisites instead of
  repeating them.
- Name deployment paths exactly: Path A — Try FederalAVD (AVD Standard PoC,
  disposable); Path B — Deploy a host pool (production-ready); Path C — Build
  and customize (Path B plus prerequisites built first).
- Never delete accurate reference details without placing them elsewhere.

## Accuracy

- Verify every parameter name, default, output, and file path against its Bicep, `uiFormDefinition.json`, or script before documenting it. When form and Bicep defaults differ, state both.
- Write commands to run from the repository root; use paths such as `.\deployments\...`, `.\tools\...`, and `customer\parameters\...`.
- Exception: artifact entry scripts in `customer-examples/artifacts` and `customer/artifacts` run on the target VM from the artifact folder; show them as `.\<ScriptName>.ps1`.
- Use `New-AzSubscriptionDeployment` or `az deployment sub create` for subscription-scoped templates.
- Use current image examples: pooled `win11-25h2-avd-m365` (`office-365`) or `win11-25h2-avd` (`windows-11`); verify SKU values against the relevant form.
- Use `<angle-bracket>` placeholders in new or edited examples. Existing {curly} placeholders in unchanged reference sections may remain until that section is revised.
- Never show literal passwords or secrets. Use `Read-Host -AsSecureString` or Key Vault references.
- Do not publish restricted Secret/Top Secret endpoints, environment names, DNS zone values, or locations. Links to access-controlled Microsoft documentation are allowed when labeled as requiring authorized access.
- Do not claim compliance is achieved by deploying a template.
- State "untested in a live deployment" wherever applicable; offline checks do
  not establish deployment success.
- Report internal code defects through GitHub issues, not user-facing documentation.

## Formatting

- Use sentence case for new or edited headings. Do not rename existing headings solely for case; that can break inbound links.
- Link to generated heading anchors. Do not add `<a id>` compatibility markers or `{#custom-id}` syntax. When renaming a heading, update every repository link to it.
- Leave a blank line before and after headings, lists, tables, and code blocks.
- Prefer tables for comparisons and parameter lists. Avoid emoji in headings.
- Store images under `docs/images/`, use descriptive alt text, and keep graphic labels consistent with the headings they represent.

## Validation before finishing

- Run `./tools/Invoke-DocsChecks.ps1` only. Never run the full Pester suite for a
  docs PR.
- If it reports `NOT A DOCS-ONLY CHANGE`, stop and report it; that change belongs
  in a separate code PR.
- Non-documentation files may change only when every added and removed line is
  a Markdown-reference rewrite. Backslash paths are normalized before the
  path-only comparison.
- Bicep edits are allowed only for comment changes verified by byte-identical
  compiled output. Compiled deployment JSON, parameter files, and non-Markdown
  files in the two owner-controlled add-ons remain prohibited.
- Report what changed, contradictions found in code, and anything not verified.
- Do not commit, push, merge, or open a pull request unless explicitly asked.
