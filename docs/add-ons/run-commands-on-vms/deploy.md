[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Run Commands on VMs
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Deploy Run Commands on VMs

## Template Spec Portal form

Publish using `New-TemplateSpecs.ps1`; add-ons are published by default with `-CreateAddOns $true`.
Use `-AddOns` to select `run-commands-on-vms`. Open **Run Commands on VMs** in Template Specs,
complete the form, select **Review + create**, then **Create**. Export the deployment template and
parameters for repeat runs. The [cover](../../../deployments/add-ons/runCommandsOnVms/README.md)
also offers Azure Commercial and Government Blue Buttons.

### PowerShell (Subsequent Deployments)

### Example 1: Single Script from URI

Run a single PowerShell script from a public URI on selected VMs. This is the simplest approach when your script is hosted at an accessible URL.

```powershell
New-AzResourceGroupDeployment `
    -ResourceGroupName '<session-host-resource-group>' `
    -TemplateFile '.\deployments\add-ons\runCommandsOnVms\main.json' `
    -vmNames @('<first-vm-name>', '<second-vm-name>', '<third-vm-name>') `
    -runCommandName '<run-command-name>' `
    -scriptUri '<script-uri>' `
    -Verbose
```

### Example 2: Multiple Scripts from Storage Account

Run multiple scripts stored in an Azure Storage Account blob container on selected VMs. Ideal for orchestrating complex configurations or software installations in sequence.

**Required format for scripts parameter:**
Each script object must contain:

- `name` - Unique identifier for the run command (alphanumeric, no spaces)
- `blobNameOrUri` - Blob name (if in container) or full URI
- `arguments` (optional) - Space-separated arguments to pass to the script

The storage-account path uses the shared `Invoke-Customization.ps1` wrapper, just like
image builds and standard session-host customizations. For `.ps1` files and scripts
inside ZIP artifacts, it parses named arguments into a parameter hashtable and splats
them into the script. Strings, booleans, switches, and string arrays use the same
[artifact argument contract](../../solutions/image-management/reference-artifact-contract.md#powershell-argument-syntax).
EXE, MSI, and BAT files also use the shared wrapper's execution and exit-code handling;
the default accepted success exit codes are `0` and `3010`. Inline content and direct
URI deployments do not use this wrapper and are unchanged.

For example, enter this directly into the Portal **Arguments** field:

```powershell
-Folders @('Documents\cspid', 'Shared Documents\Reports')
```

In a JSON parameter file, escape each backslash for JSON:

```json
"arguments": "-Folders @('Documents\\cspid', 'Shared Documents\\Reports')"
```

Do not paste the doubled JSON backslashes into the Portal field or a PowerShell
string. The wrapper parses the documented argument syntax; it does not evaluate
arbitrary PowerShell expressions.

```powershell
# Define multiple scripts to run in sequence
$scripts = @(
    @{
        name = 'ConfigureFirewall'
        blobNameOrUri = 'Configure-Firewall.ps1'
        arguments = '-AllowRDP $true -AllowHTTPS $true'
    },
    @{
        name = 'InstallAVDAgents'
        blobNameOrUri = 'Install-AVDAgents.ps1'
        arguments = '-HostPoolToken "YOUR_TOKEN_HERE"'
    },
    @{
        name = 'ApplyGroupPolicies'
        blobNameOrUri = 'Apply-GPO.ps1'
        arguments = ''
    }
)

# Deploy with storage account and managed identity
New-AzResourceGroupDeployment `
    -ResourceGroupName '<session-host-resource-group>' `
    -TemplateFile '.\deployments\add-ons\runCommandsOnVms\main.json' `
    -vmNames @('<first-vm-name>', '<second-vm-name>', '<third-vm-name>') `
    -scripts $scripts `
    -scriptsStorageAccountName '<scripts-storage-account-name>' `
    -scriptsContainerName '<scripts-container-name>' `
    -scriptsUserAssignedIdentityResourceId '<scripts-managed-identity-resource-id>' `
    -Verbose
```

**Note:** The identity used to download scripts needs **Storage Blob Data Reader** on the scripts
container. If logging is enabled, the identity used for logs needs **Storage Blob Data Contributor**
on the logs container. The same identity can be used for both when it has the required read and
write data-plane permissions. When either identity is supplied, the deployment user also needs
**Managed Identity Operator** on that identity so it can be attached to the VMs.

### Example 3: Inline Script Content

Provide PowerShell script content directly in the deployment without needing external files. Perfect for quick one-off commands or when you want to keep everything in your deployment code.

```powershell
# Define your PowerShell script as a multi-line string
$scriptContent = @'
# Configure Windows Defender exclusions for FSLogix
$exclusionPaths = @(
    'C:\Program Files\FSLogix\Apps\frxdrv.sys',
    'C:\Program Files\FSLogix\Apps\frxdrvvt.sys',
    'C:\Program Files\FSLogix\Apps\frxccd.sys',
    '%ProgramData%\FSLogix\Cache\*.VHD',
    '%ProgramData%\FSLogix\Cache\*.VHDX'
)

foreach ($path in $exclusionPaths) {
    Add-MpPreference -ExclusionPath $path
    Write-Host "Added exclusion: $path"
}

# Restart Windows Defender service
Restart-Service -Name WinDefend -Force
Write-Host "Windows Defender configured successfully"
'@

# Deploy with inline script content
New-AzResourceGroupDeployment `
    -ResourceGroupName '<session-host-resource-group>' `
    -TemplateFile '.\deployments\add-ons\runCommandsOnVms\main.json' `
    -vmNames @('<first-vm-name>', '<second-vm-name>', '<third-vm-name>') `
    -runCommandName '<run-command-name>' `
    -scriptContent $scriptContent `
    -timeoutInSeconds 300 `
    -Verbose
```

**Script content limits:**

- Maximum size: **256KB** of inline script content
- Supports multi-line scripts with special characters
- Line endings are automatically normalized

**Next:** [Operate](operate.md)
