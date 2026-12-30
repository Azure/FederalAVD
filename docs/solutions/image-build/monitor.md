[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · **Monitor** · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Monitor Image Build

Inspect deployment status, Run Command output, and collected build evidence.

## Logging

| Parameter | Description | Example |
| --- | --- | --- |
| **collectCustomizationLogs** | Upload configured build steps' Run Command output and local policy evidence to existing blob storage. | `true` (default `false`) |
| **logStorageAccountResourceId** | Existing storage account receiving build logs; deploy Image Management with `deployBuildLogsStorageAccount = true` to create one. | `/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Storage/storageAccounts/{name}` |
| **logContainerName** | Log container name. | `image-customization-logs` |

## Monitoring image builds

In **Subscriptions > Deployments**, inspect deployment status and nested errors. In the build resource group, inspect the build VM's **Run Commands** and their output.

## Customization logs

Log collection requires an existing log container and a user-assigned identity with Storage Blob Data Contributor on that account. Image Management can provision storage and grant the role when `deployBuildLogsStorageAccount = true`. Storage lifecycle settings control retention.

| Log source | File naming convention |
| --- | --- |
| Remove Appx packages | `{vm-name}-Remove-AppxPackages-{timestamp}.log` |
| FSLogix | `{vm-name}-FSLogix-{timestamp}.log` |
| Microsoft 365 Apps | `{vm-name}-Office-{timestamp}.log` |
| OneDrive | `{vm-name}-OneDrive-{timestamp}.log` |
| Teams | `{vm-name}-Teams-{timestamp}.log` |
| Custom and VDI artifacts | `{vm-name}-{artifact-name}-{timestamp}.log`; spaces in artifact names become hyphens. |
| Windows Update | `{vm-name}-Install-Updates-{timestamp}.log` |
| Optimization | `{vm-name}-Optimize-AVDImage-{timestamp}.log` |
| Image cleanup | `{vm-name}-Cleanup-Image-{timestamp}.log` |
| Image manifest | `{vm-name}-Image-Manifest-{timestamp}.log` |
| Image manifest package | `{vm-name}-Image-Manifest-{timestamp}.zip` |
| Servicing check | `{vm-name}-CbsCheck-{context}-{timestamp}.log` |
| Conditional restart | `{vm-name}-ConditionalRestart-{context}-{timestamp}.log` |
| Sysprep | `{vm-name}-Sysprep-{timestamp}.log` |

The servicing-check and conditional-restart contexts are `PreBuild`, `PostUpdates`, and `PostCleanup` when those checks run.

Only the output stream is uploaded. If a step fails, see [Monitoring image builds](#monitoring-image-builds).

The image manifest ZIP is collected on the build VM after cleanup and before Sysprep, but only when
a log storage container is configured. It is stored next to the image manifest `.log` in that container
and contains:

- `CollectionStatus.txt`: each file is listed as collected or FAILED. Failed files are omitted from
  the ZIP; check this file before relying on the archive.
- `OperatingSystem.csv`: `ProductName`, `EditionID`, `DisplayVersion`, `Build`, `InstallDateUtc`,
  and `CollectedUtc`
- `InstalledApplications.csv`: `DisplayName`, `DisplayVersion`, and `Publisher`
- `WindowsHotfixes.csv`: `HotFixID`, `Description`, and `InstalledOn`
- `ProvisionedUWPApps.csv`: `DisplayName`, `PackageName`, `Version`, `Architecture`, `ResourceId`,
  and `PublisherId`. Provisioned Microsoft Store (UWP) app packages available to new user profiles,
  from Get-AppxProvisionedPackage. Per-user installs are not included.
- `LocalPolicy/Machine-RegistryPolicy.csv` and `LocalPolicy/User-RegistryPolicy.csv`: configured values
  from the local machine and general local user `Registry.pol` files. Columns are `Path`, `ValueName`,
  `Value`, and `Type`. String and integer values are decoded; binary and unsupported data is shown
  as hex, and deletion directives are omitted. These are configured instructions, not effective
  policy; per-user local GPOs and direct registry settings are not included.
- `LocalPolicy/SecurityPolicy.inf`: a `secedit /export` of the live local security database for
  `SECURITYPOLICY`, `USER_RIGHTS`, `GROUP_MGMT`, `REGKEYS`, `FILESTORE`, and `SERVICES`. The export
  is not proof that every exported setting is enforced.
- `LocalPolicy/AuditPolicy.csv`: the `auditpol /backup` export of system audit policy, per-user audit
  policy, and audit options.

Every generated CSV uses UTF-8 without a BOM and starts with its header row on line 1. CollectionStatus.txt
also uses UTF-8 without a BOM. Collection does not refresh Group Policy or run a resultant-set report.
Individual export, archive, and upload failures are warnings; a manifest Run Command timeout can still
fail the build. The archive
can contain internal policy details, account names, and SIDs. Restrict access to the build VM's temporary
files and log storage, and choose an appropriate retention period. Temporary files are removed after the
upload attempt when possible. Image Management's default log lifecycle makes blobs eligible for deletion
after seven days; adjust it when build evidence must be retained longer.

See [detailed log and Run Command steps](../../troubleshoot/README.md#image-build-logs). Typical builds take 45-90 minutes depending on customizations, installer complexity, Windows Update, and network download speeds. For automatic replacement of eligible standard pooled session hosts, see [Session Host Replacer](../../add-ons/session-host-replacer/README.md).

**Next:** [Troubleshoot](troubleshoot.md).
