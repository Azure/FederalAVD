[FederalAVD](../../README.md) › [Docs](../README.md) › [For maintainers](README.md) › Template Spec packaging
[For maintainers](README.md) · **Template Spec packaging**
**For maintainers.** This page explains FederalAVD internals for people changing the code.

# Template Spec packaging

## Publication contracts

### Generated-template size budgets

Check size after changing shared modules: their content can appear in multiple
nested deployments in the transpiled ARM. Microsoft documents an
[ARM template limit of 4 MB](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/best-practices#template-limits)
and a separate [Template Spec content limit of approximately 2 MB](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/template-specs).
The Template Spec budget must include the main template, attached Portal form,
any packaged linked templates, and publishing metadata/envelope.

Conditional nested templates still occupy serialized package space when their deployment
condition is false. Keep deployment-time task creation out of consumers that never request
it. For example, automated pools and the standalone add-on share session-host compute policies
without embedding `creationSettingsRemediation.bicep`. Callers grant VM Contributor before the
shared compute-policy stage, avoiding a second unused conditional role template.

`tools/New-TemplateSpecs.ps1` keeps the full documentation in Bicep source and
tracked ARM files. Only the temporary publication copy omits nested-template
parameter/output/type descriptions and Bicep compiler provenance. It retains
top-level interface descriptions (including linked-template entry points),
module names and summaries, other interface metadata and validation constraints,
resource/policy metadata, and the entire Portal form. Developers and Copilot
should use the repository sources to understand and reuse module contracts, not
reconstruct them from a published Template Spec.

Compiler provenance removal includes `__bicep_imported_from!` on ARM function
definitions. Function namespaces (such as `__bicep`), member names, parameters,
bodies, descriptions, and call expressions remain intact: they are not disposable
provenance. Filtering is limited to recognized template/schema locations, not
similarly named properties in literal application data, and runs before hashing
and deduplication.

The publisher prefers a self-contained, annotation-filtered template with inline
nested templates. It selects linked-artifact deduplication only when the filtered
inline package exceeds the size budget or Azure rejects inline publication as too
large. It publishes the complete package with the Template Spec REST API.
It does not depend on input minification or change SDK serialization settings.
Before any resource creation or publication, every selected package is measured
using the installed Az.Resources SDK's normal version-request serializer, including
the main template, linked artifacts, Portal form, and location envelope. A
16,384-byte (16 KiB) safety margin reserves room for additional publishing metadata;
it is not data appended to the template. Each publication result reports the
Template Spec name/version, actual packaging, total checked size (including the
reserve), and remaining headroom together on one line. Sizes use decimal kilobytes
(KB; 1 KB = 1,000 bytes), rounded for display only; all budget checks remain byte-exact.
An opening message appears before Azure module loading and package preparation.
Preview results use the same
format with `-WhatIf`; full resource IDs and repeated reserve explanations are
omitted. Use `-Verbose` for inline/deduplicated candidate sizes and potential savings.
Packages with 200,000 bytes (10%) or less remaining after the safety reserve
produce a verbose notice when inline and a warning when deduplicated.
If inline content exceeds the budget, the
publisher selects the deduplicated candidate; if that also exceeds the budget,
publication stops before any Azure writes. Publication packaging is performed in memory.

Run `Invoke-Pester -Path tests\TemplateSpecs.Tests.ps1,tests\TemplateSpecs.Deduplication.Tests.ps1,tests\HostPool.OrchestratorSize.Tests.ps1`
after changes affecting publication. These offline checks require Az.Resources,
cover all current template/form pairs, enforce the publication budget and a
4,000,000-byte tracked ARM file budget, and verify annotation filtering preserves
deployment content. They do not require Azure sign-in and do not prove service
acceptance. ARM also applies expanded-template and per-resource limits that raw
file measurements cannot prove.

### Deduplicated Template Spec publisher

#### Why packaging happens after Bicep compilation

Bicep remains the source of truth for deployment resources, module contracts and
dependencies. Its normal compiler output embeds modules as nested ARM templates;
there is no documented build option that emits those modules as separate files
with `templateLink.relativePath` references for a single Template Spec package.
Referencing separately published Template Specs from Bicep is a different model:
it introduces independently published resources and version dependencies rather
than bundling child templates into one version.

For this approach, keep the existing Bicep module structure and compiler-generated
ARM files. Treat extraction and deduplication as a publication-only transformation
of an in-memory copy, not as a second hand-maintained ARM implementation. Do not
hand-edit tracked ARM output or duplicate Bicep deployment logic to reduce package
size. The generated package must preserve deployment behavior, including parameter
passing, outputs, dependencies, conditions, loops, scope and relative-link origin.

Microsoft documents the linked-template packaging mechanism, but the automatic
extraction, SHA-256 naming and deduplication algorithm are FederalAVD-specific.
The authoritative references are:

- [Bicep modules](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/modules):
  normal compilation produces a single ARM template with nested templates.
- [Create a template spec with linked templates](https://learn.microsoft.com/en-us/azure/azure-resource-manager/templates/template-specs-create-linked):
  `templateLink.relativePath` is relative to the template declaring the link.
  A root template references `artifacts/<hash>.json`; a linked artifact in that
  directory references its sibling as `<hash>.json`.
- [Template Spec version resource schema](https://learn.microsoft.com/en-us/azure/templates/microsoft.resources/2021-05-01/templatespecs/versions):
  a version contains `mainTemplate`, `linkedTemplates` entries with `path` and
  `template`, and an optional `uiFormDefinition`.

#### Implementation and validation

`tools/New-TemplateSpecs.ps1` uses inline-first REST publication and supports
`-TemplateSpecNameSuffix` for isolated test names and `-WhatIf` for preflight without
Azure writes. Without a suffix it targets the existing standard names.
Only `-Location` is mandatory. The resource-group name defaults to the naming convention
with purpose `operations`; `-ResourceGroupName` remains an optional override. After package
preflight, the publisher reuses the resolved group or creates it if missing, subject to
`ShouldProcess`. The redundant `-createResourceGroup` parameter has been removed; callers
that supplied it must omit it.
Before any writes, it prepares both the filtered inline payload and the
deduplicated candidate for each selected entry. A complete inline request plus
the 16,384-byte reserve at or below 2,000,000 bytes is selected without linked
artifacts. Otherwise, the deduplicated candidate must fit the same budget.
Selection is per template and size-based, not a hard-coded list of solutions.

An inline publication can still exceed Azure's service-side accounting. When the
version PUT returns `TemplateSpecTooLarge` or HTTP 413, or throws an exception
carrying that code/status, the publisher warns and retries the same version once
with the preflighted deduplicated payload. This retry is available only when the
candidate contains linked artifacts, is smaller, and fits the offline budget.
Parent Template Spec failures, unrelated version errors, and a failed deduplicated
retry stop publication; they do not trigger another attempt. The retry remains
inside the original `ShouldProcess` approval, and `-WhatIf` sends no PUT requests.
See Microsoft's [Template Spec size limitation](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/template-specs-known-issues).

Linked-artifact versions can fail when replayed through deployment history's
Portal **Redeploy** action because the extracted template can lose its artifact
context. Deploy again from the original Template Spec version in that case.
Inline-first selection avoids introducing that dependency when unnecessary; it
does not repair deployment records created from older linked versions.
Offline checks do not establish live publication, Portal Redeploy, or deployment compatibility.
Version incrementing remains enabled by default;
disabling it overwrites the highest existing numeric version, not the most recently
modified version. New specs, or specs without versions, start at `1.0.0`.
Reset and overwrite modes emit one upfront mode warning per run, not per spec.
Linked-artifact warnings remain separate because they describe deployment limitations.
Use `-ResetVersions` only for an intentional catalog reset: it deletes each selected
existing spec and all its versions in one removal call, then recreates the spec at
`1.0.0`. New specs are published without a deletion attempt. The default `Publish` parameter
set accepts `-incrementVersion`; the separate `Reset` set requires `-ResetVersions`
and rejects `-incrementVersion`. All selection and naming parameters work in both sets.
Captured tags are reapplied, and unselected specs are untouched. The parent resource
is recreated; resource-scoped access assignments are not restored by the publisher.
Inherited resource-group and subscription access still applies.
References to old versions can break; references to
`1.0.0` resolve to the replacement content once publication succeeds. Export needed
versions first. Reset is not transactional: deletion or publication failures stop
the command without restoring versions already removed. Package size checks still
finish before any writes. Preview with
`./tools/New-TemplateSpecs.ps1 -Location <region> -ResetVersions -WhatIf`;
the preview does not delete or publish anything. Removing `-WhatIf` performs the reset.
The publisher retrieves existing versions by omitting `-Version`
from `Get-AzTemplateSpec`, reads each version's `Name` from the returned
`.Versions` collection, and increments the largest numeric major version.
Resource-group listing results are enumerated into individual Template Specs
before matching names, checking locations, or preserving tags; Az.Resources can
return a collection as a single pipeline object.
`-Version '*'` is not a supported version-listing operation. Non-numeric version
names and version-read failures stop publication rather than silently selecting
`1.0.0`.

For the deduplicated candidate, the publisher filters the same publication-only
annotations, identifies byte-identical JSON bodies with SHA-256, and extracts only static deployment
templates with explicitly declared inner expression scope. It traverses both
symbolic resource objects and resource arrays, including nested deployments, but
does not rewrite templates carried as variable/default/output data for later
runtime use. Unique inner-scope ancestors of extracted duplicates are also linked
artifacts: a relative link must be declared directly in the main template or a
linked artifact, never beneath an inline deployment boundary. Otherwise ARM loses
the template origin and deployment fails with `InvalidTemplateSpec`, even when
started from the Portal using the Template Spec version.

Outer/default-scope templates and their complete descendant subtrees remain
inline, because extracting those ancestors would change expression scope.
Pre-existing relative
template links are rejected explicitly; the current tracked inputs are
self-contained. URI/Template Spec ID links are passed through as supplied.

Generated linked artifacts are stored once inside the same Template Spec version,
not on a public URL. The complete request includes the main template, every linked
artifact and the unmodified Portal form. It is serialized with the normal SDK
settings, checked against the same budget and reserve, then submitted using the
documented Template Spec REST API through `Invoke-AzRestMethod -Path`. This avoids
the native packager's failure to discover links in symbolic resource objects.
The active Azure context selects the management endpoint; no Commercial endpoint,
public artifact download or separate template-storage account is introduced.

For an isolated standard host-pool test, sign in to the intended cloud and run:

```powershell
$test = @{
    ResourceGroupName = '<template-spec-resource-group>'
    Location = '<region>'
    TemplateSpecNameSuffix = 'dedup-test'
    createHostPool = $true
    createCustomImage = $false
    createImageManagement = $false
    CreateAddOns = $false
}
.\tools\New-TemplateSpecs.ps1 @test -WhatIf
# After reviewing the context, names and complete-request size:
.\tools\New-TemplateSpecs.ps1 @test
```

Run `Invoke-Pester -Script tests\TemplateSpecs.Deduplication.Tests.ps1` for offline
artifact-resolution (including link-origin boundaries), restoration-equivalence
and request-budget tests. These do
not prove Azure service acceptance. Test publication, Portal rendering and actual
deployments (including cross-scope, optional-feature and CMK paths) before adopting
the publisher in production. These tests target the standard entry point.
Confirm API and linked-artifact availability in the
target Secret/Top Secret enclave; do not substitute public hosting if unavailable.

After updating the publisher, publish a new version and deploy that version by
Template Spec ID (or its Portal Deploy action). Existing published versions are
not repaired by updating the local script. Do not deploy the packaged main
template as local JSON; its relative links require the complete Template Spec.
See Microsoft's [linked Template Spec guidance](https://learn.microsoft.com/azure/azure-resource-manager/templates/template-specs-create-linked)
for relative-path resolution.

**Next:** [For maintainers](README.md).
