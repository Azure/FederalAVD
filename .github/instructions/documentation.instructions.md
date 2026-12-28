---
applyTo: "**/*.md"
---

# Documentation guidance

## Audience and structure

- Write for a first-time user. Lead with what to do, then why.
- Structure task guides as: Before you start -> Deploy with the portal form -> Common choices -> After deployment -> Redeploy with PowerShell/CLI -> Advanced -> Troubleshooting. Keep Troubleshooting short and link to `docs/troubleshooting.md`.
- Recommend Template Spec portal forms for first deployments; use exported parameter files for repeat deployments.
- Link to existing guidance instead of repeating it. Prerequisites belong in [Quick Start](../../docs/quick-start.md#2-check-prerequisites).
- Name deployment paths exactly: Path A — Try FederalAVD (AVD Standard PoC, disposable); Path B — Deploy a host pool (production-ready); Path C — Build and customize (Path B plus prerequisites built first). Never describe Path B as non-production.
- Move reference detail to Advanced, but never delete accurate reference tables, parameter tables, or outputs without placing them elsewhere.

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
- Report internal code defects through GitHub issues, not user-facing documentation.

## Formatting

- Use sentence case for new or edited headings. Do not rename existing headings solely for case; that can break inbound links.
- Link to generated heading anchors. Do not add `<a id>` compatibility markers or `{#custom-id}` syntax. When renaming a heading, update every repository link to it.
- Leave a blank line before and after headings, lists, tables, and code blocks.
- Start every page under `docs/` with the standard navigation bar.
- Prefer tables for comparisons and parameter lists. Avoid emoji in headings.
- Store images under `docs/images/`, use descriptive alt text, and keep graphic labels consistent with the headings they represent.

## Validation before finishing

- Run markdownlint and a local link/anchor check on changed files. Parse any changed JSON and PowerShell examples.
- Report what changed, contradictions found in code, and anything not verified.
- Do not commit, push, merge, or open a pull request unless explicitly asked.
