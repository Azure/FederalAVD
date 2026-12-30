[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: [Parameters](reference.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · **Artifact helpers** · [Artifact script](reference-artifact-script.md) · [Artifact downloads](reference-artifact-downloads.md) · [Artifact staging](reference-artifact-staging.md)

# Artifact helper reference

**For maintainers:** Use this Image Management reference for reusable application helpers and script patterns. The [artifact contract](reference-artifact-contract.md#execution-flow) owns customization execution details.

## Artifact delivery paths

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

VM Applications have a separate publication and assignment lifecycle; see the [VM Applications guide](vm-applications.md).

## Reusable application helpers

Keep application artifacts self-contained: reusable functions are embedded in the root script,
not imported from another artifact or downloaded module. The main script supplies product names,
publisher patterns, registry roots, installer/uninstaller arguments, timeouts, and success codes.
Helpers should not read product-specific outer-scope variables such as `$SoftwareName`,
`$DownloadUrls`, or `$PSScriptRoot`.

All 23 software installer examples use the same framework. The canonical authoring source is
[`tools/ArtifactFramework.ps1`](../../../tools/ArtifactFramework.ps1); each installer embeds only the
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
[`Artifacts.Framework.Tests.ps1`](../../../tests/Artifacts.Framework.Tests.ps1) enforces canonical helper
parity across all 23 examples, standalone execution, and synchronization idempotence.
Run the affected lifecycle tests and package validator as well; offline checks do not prove
successful installation under image-build SYSTEM or VM Application execution.

## Advanced script patterns

### Pattern 1: Download an installer from the internet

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

### Pattern 2: Configure the registry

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

### Pattern 3: Execute conditionally from parameters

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

### Pattern 4: Install multiple files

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

### Script requirements checklist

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

**Next:** [Artifact script](reference-artifact-script.md).
