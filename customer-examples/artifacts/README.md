[FederalAVD](../../README.md) › Example artifacts
[How artifacts work](../../docs/solutions/image-management/artifacts.md)

# Example artifacts

Copy only selected folders into `customer/artifacts/`, customize them there, stage their
payloads, and run `deployments/Update-ImageArtifacts.ps1`. They are **not applied automatically**.
Do not copy all packages or transfer an unreviewed installer bundle.
See [the execution contract](../../docs/solutions/image-management/reference-artifact-contract.md)
for literal PowerShell `arguments`, success codes and identity requirements.

“Image” below means an image-build customization; “Host” means session-host customization.
“Staged” means no public runtime download is needed when the complete approved package is present,
not that the application can operate without cloud connectivity. See each package's prerequisites.
Use VM Applications only for independently installable/removable software, not policy packages.

## Policy and configuration

| Artifact | What it does | Runs in | Internet needed | Key parameters |
| --- | --- | --- | --- | --- |
| [Configure-AVDSessionHostPolicy](Configure-AVDSessionHostPolicy/) | Session, redirection, security and graphics policy | Image / Host | No; bundled templates | `MaxIdleTime`, `RemoteAppShell` |
| [Configure-ChromePolicy](Configure-ChromePolicy/) | Chrome policies and client-certificate selection | Image / Host | No; staged templates | `DeveloperTools`, `ResetPolicy`, `AutoSelectCertificateForUrls` |
| [Configure-DesktopBackground](Configure-DesktopBackground/) | Default desktop wallpaper | Image / Host | No; staged image | `ImageFile` |
| [Configure-DNSClientPolicy](Configure-DNSClientPolicy/) | DNS suffix policies | Image / Host | No | `SuffixSearchList`, `Suffixes` |
| [Configure-DotNetStrongNameValidation](Configure-DotNetStrongNameValidation/) | .NET strong-name validation configuration | Image / Host | No | None |
| [Configure-EdgePolicy](Configure-EdgePolicy/) | Edge policies and client-certificate selection | Image / Host | No; staged templates | `ManagedSearchEngines`, `ResetPolicy` |
| [Configure-LocalServiceAccount](Configure-LocalServiceAccount/) | Local account using a Key Vault secret | Host preferred | Key Vault connectivity | `AccountName`, `KeyVaultUri`, `SecretName` |
| [Configure-Office365Policy](Configure-Office365Policy/) | Office image defaults and optional classic Outlook COM add-in management | Image VDI / Host | No; bundled templates | `EmailCacheTime`, `OutlookManagedAddins`, `OutlookBlockUnmanagedAddins` |
| [Configure-OneDrivePinnedFolders](Configure-OneDrivePinnedFolders/) | Per-user folder-pinning task | Image / Host | OneDrive runtime connectivity | `Folders`, `WaitTimeoutSeconds` |
| [Configure-OneDrivePolicy](Configure-OneDrivePolicy/) | KFM, tenant allowlist and disk thresholds | Image VDI / Host | No to configure; OneDrive at runtime | `TenantId`, `RemoteAppShell`, `ResetPolicy` |
| [Configure-PointAndPrintPolicy](Configure-PointAndPrintPolicy/) | Print-driver and approved-server policy | Image / Host | No | `ApprovedServers`, `RestrictDriverInstallationToAdministrators` |
| Configure-SecureNetworkProtocols | Legacy-protocol and cipher configuration; README coming (PR-9c) | Image / Host | Review before use | `EnableFipsMode`, `ConfigureCipherSuites` |
| [Configure-WindowsTimePolicy](Configure-WindowsTimePolicy/) | NTP client policy | Image / Host | Approved time-source connectivity | `Peers`, `Reset` |
| [Configure-WindowsUpdatePolicy](Configure-WindowsUpdatePolicy/) | Windows Update policy | Image / Host | Approved update-source connectivity | `DisableUpdates`, `ScheduledInstallDay` |

## Applications

| Artifact | What it does | Runs in | Internet needed | Key parameters |
| --- | --- | --- | --- | --- |
| [7-Zip](7-Zip/) | Archiver | Image / Host / VM Application | Staged installer | `DeploymentType`, `SuccessExitCodes` |
| [Adobe-Acrobat-Reader-DC](Adobe-Acrobat-Reader-DC/) | PDF reader | Image / Host / VM Application | Staged installer | `DeploymentType`, `DisableUpdates` |
| [BuiltIn-UWP-Apps](BuiltIn-UWP-Apps/) | Provision selected Windows apps | Image / Host | Complete staged app/dependency set | `InstallMissing` |
| [Git-for-Windows](Git-for-Windows/) | Git client | Image / Host / VM Application | Staged installer | `DeploymentType` |
| [Google-Chrome-Enterprise](Google-Chrome-Enterprise/) | x64 Chrome MSI | Image / Host / VM Application | Staged installer | `DeploymentType`, `DisableUpdates`, `SuccessExitCodes` |
| [Microsoft-AVD-Multimedia-Redirection](Microsoft-AVD-Multimedia-Redirection/) | Redirection service/extensions; Azure Commercial only | Image / Host | Staged installer; service prerequisites | `InstallEdgeExtension`, `InstallChromeExtension` |
| [Microsoft-AzCLI](Microsoft-AzCLI/) | Azure CLI | Image / Host / VM Application | Staged installer | `DeploymentType` |
| [Microsoft-Edge-Enterprise](Microsoft-Edge-Enterprise/) | Edge MSI | Image / Host / VM Application | Staged installer | `DeploymentType`, `DisableUpdates` |
| [Microsoft-FSLogix](Microsoft-FSLogix/) | FSLogix Apps | Image / Host | Staged installer | `SuccessExitCodes` |
| [Microsoft-Power-BI-Desktop](Microsoft-Power-BI-Desktop/) | Power BI Desktop | Image / Host / VM Application | Staged installer | `DeploymentType` |
| [Microsoft-PowerShell-7](Microsoft-PowerShell-7/) | PowerShell 7 | Image / Host / VM Application | Staged installer | `DeploymentType` |
| [Microsoft-VCRedistributable](Microsoft-VCRedistributable/) | VC++ runtime | Image / Host | Staged installer | `Architecture`, `SuccessExitCodes` |
| [Microsoft-VSCode](Microsoft-VSCode/) | Visual Studio Code | Image / Host / VM Application | Staged installer | `DeploymentType`, `DisableUpdates` |
| [Microsoft-WinGet](Microsoft-WinGet/) | WinGet with dependencies | Image / Host | Complete staged package set | None |
| [Microsoft-WSL2](Microsoft-WSL2/) | WSL preparation and first-boot distribution setup | Image / Host | Staged distribution; see phased workflow | `Phase`, `Distribution` |
| [Notepad-PlusPlus](Notepad-PlusPlus/) | Text editor | Image / Host / VM Application | Staged installer | `DeploymentType` |
| [PuTTY](PuTTY/) | SSH client | Image / Host / VM Application | Staged installer | `DeploymentType` |

## Security and DoD

| Artifact | What it does | Runs in | Internet needed | Key parameters |
| --- | --- | --- | --- | --- |
| [DoD-InstallRoot](DoD-InstallRoot/) | InstallRoot certificate tool | Image / Host / VM Application | Staged installer | `DeploymentType` |
| [DoD-STIGs](DoD-STIGs/) | Reviewed STIG package application | Image / Host; profile-specific | Pre-stage package and LGPO | `ExecutionProfile`, `ApplicationsToSTIG` |
| [DoD-STIGs/azure-vm-image-builder](DoD-STIGs/azure-vm-image-builder/) | Final AIB deprovisioning override | AIB finalizer only | No | None |
| [DoD-STIGs/packer](DoD-STIGs/packer/) | Final Packer provisioner | Packer finalizer only | No | `IntendedDomainJoined` |
| DoD-Windows11-STIG-Intune-Delta | STIG delta; README coming (PR-9c) | Review before use | Review before use | None |
| Enable-CertPaddingCheck | Certificate-padding setting; README coming (PR-9c) | Image / Host | No | None |
| [Microsoft-Defender-VDI-Onboarding](Microsoft-Defender-VDI-Onboarding/) | Non-persistent VDI onboarding task | Image / Host | Defender service connectivity at runtime | `StartupDelayMinutes`, `RegistrationTimeoutMinutes` |
| [Restrict-SystemDriveRoot](Restrict-SystemDriveRoot/) | Root filesystem access configuration | Image / Host | No | None |

## Backup/restore and tools

| Artifact | What it does | Runs in | Internet needed | Key parameters |
| --- | --- | --- | --- | --- |
| [EdgeFavoritesBackupRestore](EdgeFavoritesBackupRestore/) | User favorites backup/restore shortcuts and task | Image / Host | Backup-destination connectivity | `BackupRoot`, `HistoryCount` |
| LGPO | Local Group Policy tool payload; README coming (PR-9c) | Dependency, not a standalone customization | Staged tool | None |
| [Use-KeyVault-Secret](Use-KeyVault-Secret/) | Secret-retrieval example | Host preferred | Key Vault connectivity | `VaultBaseUrl`, `SecretName` |
| [UserCertificateBackupRestore](UserCertificateBackupRestore/) | Per-user certificate backup/recovery | Image / Host | Destination connectivity | `DefaultInputPath`, `CertificateFolder` |
| [Windows-11-RSAT](Windows-11-RSAT/) | RSAT capabilities | Image / Host | Staged FoD source or approved Windows Update | `SourcePath`, `OfflineOnly` |
| [Windows-Catalog-Updates](Windows-Catalog-Updates/) | Apply staged updates | Image / Host | Staged update files | None |

For automatic installer staging, copy the example `downloads.json`, retain only entries for
selected packages, and match `DestinationFolders` to the copied folders. Some packages require
manual/tenant-specific payloads instead. Never pass secrets in customization arguments.
For disconnected transfer, explicitly select approved packages and dependencies; a code-only
Git mirror does not supply GitHub release assets.

**Next:** [Create and package artifacts](../../docs/solutions/image-management/artifacts.md#create-an-artifact).
