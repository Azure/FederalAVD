**For maintainers:** See the [architecture and design guide](../../../docs/plan/architecture.md).

# Shared Deployment PowerShell Scripts

This directory contains PowerShell implementation scripts reused by more than one deployment
solution or by shared orchestration modules. Bicep templates embed these scripts with
`loadTextContent()` and execute them through Azure VM Run Command.

Solution-specific scripts are documented with their owning solutions:

- [Image Build scripts](../../imageBuild/scripts/README.md)
- [Standard Host Pool scripts](../../hostpools/scripts/README.md)
- [Automated Host Pool scripts](../../automatedHostPools/scripts/README.md)
- Add-on scripts remain under their individual `deployments/add-ons/<name>/` folders.

## Session Host Provisioning

### [Initialize-SessionHost.ps1](Initialize-SessionHost.ps1)

Initializes directly managed session hosts and installs the AVD agent in one Run Command.

- **Used by:** Shared standard session-host orchestration
- **Parameters:** `ApiVersion`, `StorageSuffix`, `RegistrationToken`, `AgentBootLoaderUrl`,
  `AgentUrl`, `AADJoin`, `MdmId`, `UserAssignedIdentityClientId`, `TimeZone`, `EnableIPv6`, GPU flags,
  `EnableCloudKerberosTicketRetrieval`, and FSLogix storage settings
- **Behavior:**
  - Configures time zone, GPU settings, FSLogix Profile and ODFC containers, Cloud Cache, Object
    Specific Settings, Defender exclusions, and Entra Kerberos policy as selected. Cloud Kerberos
    ticket retrieval is independent of FSLogix and supports the explicit opt-in or an existing
    `EntraKerberos-*` identity mode. `LoadCredKeyFromProfile` remains inside the FSLogix path because
    it controls roaming of Entra credential and software private-key material with the user profile.
  - Resizes the OS partition to the available disk size.
  - When `EnableIPv6` is `'true'`, prefers IPv4 while keeping IPv6 enabled using the
    [Microsoft-documented non-ADMX machine setting](https://learn.microsoft.com/troubleshoot/windows-server/networking/configure-ipv6-in-windows):
    `HKLM\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\DisabledComponents`
    (`REG_DWORD`, `0x20`). This replaces any existing value, including IPv6-disabling bits.
    A restart is required; initialization logs that requirement but does not restart the VM.
    The default `'false'` leaves the existing Windows preference untouched and does not disable
    IPv6 in the OS. Domain or device-management configuration can override this setting.
    The existing deployment `enableIPv6` input supplies this argument for standard host pools,
    standalone session hosts, and Session Host Replacer deployments, independently of image
    optimization, FSLogix, or cloud. Automated host pools do not expose this NIC option and use
    their separate initializer unchanged.
  - Downloads and installs the AVD agent and boot loader, then waits for the service to start.
    MSI exit codes `0` and `3010` are accepted; `1618` is retried up to 20 total attempts.
    Other MSI failures stop initialization and fail the deployment, with the installer name,
    exit code, and MSI log path reported.
- **Output:** `C:\Windows\Logs\Initialize-SessionHost.log`

The automated host pool policy workflow uses a different, solution-owned implementation that
configures the host but does not install the AVD agent. See the
[Automated Host Pool scripts reference](../../automatedHostPools/scripts/README.md).

## Customization Execution

### [Invoke-Customization.ps1](Invoke-Customization.ps1)

Downloads and executes an artifact during image or session-host provisioning.

- **Used by:** Image Build, standard host pools, and automated host pool policy orchestration
- **Parameters:** `APIVersion`, `Arguments`, `BlobStorageSuffix`, `BuildDir`, `Name`, `Uri`,
  `UserAssignedIdentityClientId`
- **Behavior:** Downloads public or managed-identity-protected content, extracts ZIP packages,
  discovers the package entry point, binds the arguments string to PowerShell artifacts using native
  PowerShell syntax (literal values only), executes the customization, and reports actionable errors.
- **Output:** Customization output and logs named for the supplied customization `Name`

## FSLogix Storage Configuration

The storage helpers omit routine progress banners, configuration dumps, and success summaries
to limit embedded template size. Exceptions, contextual failure messages, retry/fallback
diagnostics, and existing transcript logging remain. This does not change Run Command sequencing.

### [Configure-StorageAccountforADDS.ps1](Configure-StorageAccountforADDS.ps1)

Configures Azure Files storage accounts for Active Directory Domain Services authentication.

- **Used by:** Shared FSLogix orchestration consumed by host pools and the FSLogix Storage add-on
- **Parameters:** Domain join credentials and domain information, `KerberosEncryptionType` (accepts
  only `AES256`, also the default),
  storage account naming and indexing values, Azure endpoint values, subscription ID, and managed
  identity client ID
- **Behavior:** Discovers an AD Web Services-capable domain controller, creates or updates storage
  account computer objects, and configures AES256 Kerberos encryption and service principal names.
  Direct script callers requesting `RC4` are no longer supported; existing Bicep callers already
  pass `AES256`.

The helper obtains or creates `kerb1` for the initial computer password, removes any existing
computer object, creates its replacement in the requested OU (or the domain's default computer
container), and patches the storage account's AD information. It then enables AES256 on the
computer, regenerates **both** Kerberos keys, retrieves the new `kerb1`, and resets the computer
password to that key. The initial key lookup and later rotation are different stages, not redundant
requests. Preserve their order and failure propagation.

[AD DS lifecycle tests](../../../tests/FSLogix.ADDSAuthentication.Tests.ps1) mock domain and Azure
operations to check those stages, missing keys, existing accounts, indexed Profile/Office accounts,
and failures. They do not prove live domain permissions, replication, or Azure Files authentication;
validate those with a representative AD DS deployment.

### [Configure-StorageAccountforEntraHybrid.ps1](Configure-StorageAccountforEntraHybrid.ps1)

Configures Azure Files storage accounts for Microsoft Entra Kerberos hybrid authentication.

- **Used by:** Shared FSLogix orchestration consumed by host pools and the FSLogix Storage add-on
- **Parameters:** `DefaultSharePermission`, domain join credentials and domain name, storage account
  naming and indexing values, Azure endpoint values, subscription ID, and managed identity client ID
- **Behavior:** Discovers an AD Web Services-capable domain controller and configures Azure Files
  identity-based authentication with domain information.
  `StorageSuffix` remains accepted for caller compatibility but is not needed by this ARM operation.

### [Update-StorageAccountApplicationManifest.ps1](Update-StorageAccountApplicationManifest.ps1)

Updates the Microsoft Entra application objects created for Azure Files Kerberos authentication.

- **Used by:** Shared Azure Files orchestration for private-endpoint Entra Kerberos hybrid and Entra
  Kerberos cloud-only configurations
- **Parameters:** `AppDisplayNamePrefix`, `StorageCount`, `StorageIndex`, `ClientId`, `GraphEndpoint`, `PrivateEndpoint`,
  `EnableCloudGroupSids`
- **Behavior:** Uses Microsoft Graph with managed identity, adds private-link identifier URIs when
  required, and applies the `kdc_enable_cloud_group_sids` tag for cloud-only group authorization.
- **Output:** `C:\Windows\Logs\Update-StorageAccountApplicationManifest-<timestamp>.log`

### [Grant-StorageAccountApplicationConsent.ps1](Grant-StorageAccountApplicationConsent.ps1)

Grants the delegated permissions required by Azure Files Kerberos enterprise applications.

- **Used by:** Shared Azure Files orchestration after NTFS permissions are configured
- **Parameters:** `AppDisplayNamePrefix`, `StorageCount`, `StorageIndex`, `ClientId`, `GraphEndpoint`
- **Behavior:** Finds matching storage account application and service principal objects through
  Microsoft Graph, then creates or updates their delegated permission grants.
- **Output:** `C:\Windows\Logs\Grant-StorageAccountApplicationConsent-<timestamp>.log`

Both scripts require every indexed account application, retrying missing objects up to 12 times
with 10 seconds between attempts. A missing or ambiguous application fails the Run Command rather
than reporting success for a partial shard set. Consent also waits for each service principal and
fails if it never appears. Private Link updates preserve existing identifiers and add counterparts
for all file endpoint identifiers, including bare `HOST/`, `CIFS/`, and `HTTP/` entries.

Both Graph scripts above request a managed identity token for the supplied `GraphEndpoint`. When that
endpoint is `https://graph.microsoft.us` and Graph returns 401 or 403, they request a separate token
for `https://dod-graph.microsoft.us` and retry against the DoD endpoint. Graph tokens are not
interchangeable between the GCC High and DoD Graph deployments.

### [Set-NtfsPermissionsAzureFiles.ps1](Set-NtfsPermissionsAzureFiles.ps1)

Sets NTFS permissions on Azure Files shares used by FSLogix.

- **Used by:** Shared FSLogix orchestration consumed by host pools and the FSLogix Storage add-on
- **Parameters:** Domain credentials and domain name, shares, sharding settings, storage account
  naming and indexing values, storage suffix, managed identity client ID, and user groups
- **Behavior:** Resolves AD groups through an explicitly selected domain controller or converts
  Microsoft Entra object IDs to SIDs for cloud-only identity, then applies share-root permissions
  through the Azure Files REST API. The function-local HTTPS endpoint remains the managed-identity
  token audience and REST base URL; a UNC path is not required.

### [Set-NtfsPermissionsNetApp.ps1](Set-NtfsPermissionsNetApp.ps1)

Sets NTFS permissions on Azure NetApp Files volumes used by FSLogix.

- **Used by:** Shared FSLogix orchestration for host pool deployments
- **Parameters:** `AdminGroupNames`, `Shares`, domain join credentials, `NetAppServers`,
  `UserGroupNames`
- **Behavior:** Mounts the SMB volumes and applies the requested administrator and user ACLs.

### Offline validation

Run from the repository root:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
$result = Invoke-Pester -Path tests\FSLogix.ADDSAuthentication.Tests.ps1,tests\FSLogix.StorageHelperScripts.Tests.ps1,tests\FSLogix.StorageApplicationShards.Tests.ps1,tests\FSLogix.ContainerConfiguration.Tests.ps1,tests\FSLogix.RunCommandSequencing.Tests.ps1 -Output Normal -PassThru
if ($result.Result -ne 'Passed') { throw 'Storage helper regression tests failed.' }
```

These six storage scripts are embedded in all four entries below. After editing a shared script,
regenerate and check each consumer; this is generated-only synchronization, not permission to
change its source contracts or Portal form:

```powershell
$entries = @(
    'deployments\hostpools\hostpool.bicep'
    'deployments\automatedHostPools\automatedHostPool.bicep'
    'deployments\add-ons\fslogixStorage\main.bicep'
    'deployments\hostpoolPoc\hostpoolPoc.bicep'
)
foreach ($entry in $entries) {
    az bicep build --file $entry --outfile ([IO.Path]::ChangeExtension($entry, '.json')) --only-show-errors
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $entry" }
    & .github\skills\federalavd-bicep-maintenance\scripts\Test-BicepArmSync.ps1 -BicepPath $entry
}
$result = Invoke-Pester -Path tests\TemplateSpecs.Tests.ps1,tests\HostPool.OrchestratorSize.Tests.ps1 -Output Normal -PassThru
if ($result.Result -ne 'Passed') { throw 'Template packaging or size tests failed.' }
git diff --check
```

## Deployment Helper Cleanup

### [Remove-RunCommands.ps1](Remove-RunCommands.ps1)

Removes Azure VM Run Command resources from one or more deployment VMs.

- **Used by:** Shared deployment-helper cleanup orchestration
- **Parameters:** `ResourceManagerUri`, `SubscriptionId`, `UserAssignedIdentityClientId`,
  `VirtualMachineNames`, `VirtualMachinesResourceGroup`
- **Behavior:** Authenticates with managed identity, deletes each Run Command, and waits for removal.

### [Remove-RoleAssignments.ps1](Remove-RoleAssignments.ps1)

Removes temporary Azure role assignments created for deployment orchestration.

- **Used by:** Shared deployment-helper cleanup orchestration
- **Parameters:** `ResourceManagerUri`, `RoleAssignmentIds`, `UserAssignedIdentityClientId`

### [Remove-ResourceGroup.ps1](Remove-ResourceGroup.ps1)

Deletes the temporary deployment-helper resource group.

- **Used by:** Shared deployment-helper cleanup orchestration
- **Parameters:** `ResourceManagerUri`, `UserAssignedIdentityClientId`, `ResourceGroupResourceId`

## AVD Control Plane

### [Update-AvdSessionDesktopName.ps1](Update-AvdSessionDesktopName.ps1)

Updates the friendly name of the session desktop in an AVD desktop application group.

- **Used by:** Standard and automated host pool control-plane modules
- **Parameters:** `ApplicationGroupResourceId`, `FriendlyName`, `ResourceManagerUri`,
  `UserAssignedIdentityClientId`

## Execution and Security Conventions

- Scripts are embedded by Bicep and aren't intended as interactive operator utilities.
- Azure REST and Microsoft Graph operations use managed identity rather than stored credentials.
- Cloud endpoints and DNS suffixes are passed by the calling template where required.
- Protected Run Command parameters are used for domain credentials and other sensitive values.
- Every PowerShell file in this directory must remain ASCII-only because scripts are embedded in
  generated ARM JSON.
- Callers treat script failures as deployment failures where a failed operation would leave the
  deployment incomplete or insecure.
