[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · **Troubleshoot** · [Reference](reference.md) · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)

# Troubleshoot Image Management

Use these checks for Image Management storage and gallery failures before retrying a deployment or
artifact upload. See [central troubleshooting](../../troubleshoot/README.md) for related deployment
and Image Build failures.

## Storage access

- **403 on upload:** Verify the uploading identity has Storage Blob Data Contributor on the
  artifacts account, then check the selected network rules and source network.
- **Private endpoint does not resolve:** Verify the Blob private DNS zone is linked to the client
  VNet and resolve the account's cloud-appropriate Blob hostname from the client.
- **Service endpoint does not work:** Verify the existing subnet has an eligible Storage service
  endpoint, is listed in `storageServiceEndpointSubnetResourceIds`, and has outbound connectivity.
  The Image Management deployment does not enable the subnet endpoint.

## Gallery and encryption

Image definitions are created by Image Build, not by Image Management. Verify the gallery output,
region access, quota, and image-build deployment errors when a definition or version fails.
Image Management does not create a remote gallery; verify the target gallery and replication
settings in Image Build.

For a customer-managed-key failure, confirm the existing vault, permissions, and required key
settings. The Confidential VM key release policy is immutable; creating an already-existing
Confidential VM key with this option enabled can fail. See
[CMK deployment troubleshooting](../../troubleshoot/deployment.md#cmk-deployment-fails--image-management-deployed-before-avd-shared-services).

## Artifact updater

### Storage access denied (403)

- Verify **Storage Blob Data Contributor** is assigned to your Entra identity on the storage account (not just at subscription/RG level)
- Confirm the storage account has not disabled public network access without a private endpoint or service endpoint configured for your client

### Download failures

- Check internet connectivity from the machine running the script
- Verify URLs in the downloads parameter file are still valid
- On high, use `-CustomerDownloadsMode None` to keep public customer entries out of the download phase. If base endpoints are unreachable, obtain the required target-cloud files through approved internal distribution before using `-SkipDownloadingNewSources`. Do not replace them with public low-side outputs. See the [Air-Gapped Cloud Guide](../../plan/air-gapped-clouds.md).

### Parameter file not found

- The base downloads files are in `deployments/shared/data/` and are included with the repository — they should always be present
- If you expect optional downloads to be merged, verify `customer/parameters/imageManagement/downloads.json` exists and contains valid JSON

For ZIP packaging, include exactly one root-level PowerShell entry script; see the
[artifact packaging rules](artifacts.md).

## Artifacts

### Common issues

#### Issue: Artifact script not executing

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

#### Issue: Script fails with "File not found"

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

#### Issue: Parameters not being received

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

#### Issue: Installation returns non-zero exit code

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

### Diagnostic tools

#### View artifact versions

```powershell
# Check what's currently deployed
$StorageAccount = "<storage-account-name>"
$Container = "<container-name>"
$Context = (Get-AzStorageAccount -ResourceGroupName "<resource-group-name>" -Name $StorageAccount).Context

Get-AzStorageBlob -Container $Container -Context $Context |
    Select-Object Name, LastModified, Length |
    Format-Table -AutoSize
```

#### Download and inspect artifact

```powershell
# Download artifact for inspection
$BlobName = "MyApp.zip"
$LocalPath = ".\temp\$BlobName"

Get-AzStorageBlobContent -Container $Container -Blob $BlobName -Destination $LocalPath -Context $Context

# Extract and inspect
Expand-Archive -Path $LocalPath -DestinationPath ".\temp\extracted" -Force
Get-ChildItem .\temp\extracted\ -Recurse
```

#### Check Run Command logs

**Image Build:**

When `collectCustomizationLogs` is enabled and a logs storage account is supplied, supported Run
Commands send output to blob storage. The container defaults to `image-customization-logs` and can
be changed with `logContainerName`. See [Image Build logs](../image-build/troubleshoot.md#image-build-logs) for details on accessing them.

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

### Getting help

If you encounter issues not covered here:

1. **Check existing documentation:**
   - [Update-ImageArtifacts Script Guide](reference-artifact-script.md)
   - [Troubleshooting Guide](../../troubleshoot/README.md)
   - [Quick Start Guide](../../get-started/README.md)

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

**Next:** [Reference](reference.md).
