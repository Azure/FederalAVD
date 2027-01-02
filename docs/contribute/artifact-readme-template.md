[FederalAVD](../../README.md) › [Docs](../README.md) › [For maintainers](README.md) › Artifact README template
**Template** · [How artifacts work](../solutions/image-management/artifacts.md)

# Artifact README template

**For maintainers:** Use this format for the [artifact catalog](../../customer-examples/artifacts/README.md).
Read the entry script and its validated parameter contract before documenting examples.
Keep artifact READMEs beside their package. New pages stay at or below 300 lines; an existing
page above 300 lines must not grow. Preserve accurate operational requirements and tested strings.

## Page skeleton

Use these sections in order. Substitute paths relative to the artifact README:

1. Navigation: `[FederalAVD](../../../README.md) › [Artifacts](../README.md) › <Artifact name>`.
   Second line: `[How artifacts work](../../../docs/solutions/image-management/artifacts.md)`.
2. H1: the plain artifact name. In 2–4 sentences say what changes, where it runs,
   the recommended delivery choice, and whether staging or runtime needs internet.
   Tell admins to copy the folder to `customer/artifacts/` before customization.
3. **Parameters:** `Parameter | Default | Accepted values | Example value | Notes`.
   Include every public parameter, every exact ValidateSet choice, and a copyable example
   value. State ranges, mandatory inputs and companion constraints. Explain `Unchanged`
   (no write) and `NotConfigured` (the actual removal behavior) once, when applicable.
4. **Examples:** default and customized VM calls, image-build parameter JSON using the
   correct array, `sessionHostCustomizations` JSON, and exact Portal labels.
   Add a “Use when …” sentence per scenario, one example per non-trivial parameter,
   and a combined example. Example values must bind to the script, not just parse.
5. **Verify:** user/SYSTEM context, effective registry values, log/files and application UI.
   Keep registry paths here, including policy provenance and intentional deviations.
   Static checks do not establish application behavior; identify required live checks.
6. **Troubleshoot:** at most five artifact-specific symptom → cause → fix entries.
7. **Air-gapped and offline:** when payloads download or templates are bundled.
   Give the source, filename, exact staging command, transfer and required dependencies.
   Distinguish offline configuration from runtime cloud connectivity.
8. **Reference:** one-line Microsoft Learn links and refresh/maintainer notes.
   End with one **Next:** link. Omit internal function tables and generic support/benefits.

## Quoting arguments

The shared runner parses and validates literal PowerShell syntax, then builds a script block
that invokes `& $artifactPath <arguments>`. It does **not** space-split or hashtable-splat
PowerShell artifact arguments. Commands, arbitrary variables, comments and expressions fail
before execution. Local examples can use variables, but Portal/JSON arguments must be literals.

| Value | Arguments syntax |
| --- | --- |
| String with spaces | `-EmailCacheTime '1 month'` or `-MaxIdleTime '6 Hours'`, only if the target accepts that value |
| String array | `-Names @('a','b')` |
| Integer | `-Days 3` |
| Boolean | `-DisableUpdates $false` |
| Switch | `-OfflineOnly`, or `-OfflineOnly:$false` |
| Array of objects | `-OutlookManagedAddins @(@{'TeamsAddin.FastConnect'=1})` |
| JSON as a string | `-Settings '{"name":"value"}'` |

The names above illustrate types, not a universal parameter set. In JSON, escape `"` as `\"`
and `\` as `\\`; single quotes need no escaping. In Portal **Arguments**, enter PowerShell
syntax directly without the outer JSON quotes. Never put credentials or secrets in arguments.
For installer files, follow native process syntax instead.

## Worked example: Chrome

Use when documenting an installer that should retain the default Install action:

```powershell
.\Deploy-GoogleChromeEnterprise.ps1
.\Deploy-GoogleChromeEnterprise.ps1 -DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)
```

Image-build parameter excerpt; merge into the existing ARM parameter file:

```json
{
  "customizations": {
    "value": [
      {
        "name": "Chrome",
        "blobNameOrUri": "Google-Chrome-Enterprise.zip",
        "arguments": "-DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)"
      }
    ]
  }
}
```

Session-host parameter excerpt:

```json
{
  "sessionHostCustomizations": {
    "value": [
      {
        "name": "Chrome",
        "blobNameOrUri": "Google-Chrome-Enterprise.zip",
        "arguments": "-DeploymentType Install -DisableUpdates $false -SuccessExitCodes @(0,3010)"
      }
    ]
  }
}
```

Image Build: enable **Add Custom Software**, then **Custom Scripts and Software** →
**Name** `Chrome`, **Blob Name (or URI)** `Google-Chrome-Enterprise.zip`,
**Arguments** as above. Host Pool / Session Hosts: **Customizations** →
**Name**, **Blob Name or URI**, **Arguments**. Policy artifacts can instead use
Image Build **Add VDI Custom Software**; that array runs after Windows Update but before
optimization. Verify overlapping writes before claiming final precedence.

## Review before publication

Check parameter names, defaults, validation and every example against the current script.
Run a throwaway stub with the same param block through `ConvertTo-ArtifactInvocation`;
do not execute installers or policy changes just to validate binding. Record synthetic IDs
and placeholders that must be replaced. Preserve independently required policy evidence.
Run `tools/Invoke-DocsChecks.ps1` for a docs-only PR; do not modify runtime/tests to fit prose.

**Next:** [Artifact execution contract](../solutions/image-management/reference-artifact-contract.md).
