# Configure-PointAndPrintPolicy

Stages Computer Point and Print, approved-server and driver-isolation policies through
Local Group Policy without LGPO.exe. Copy to `customer/artifacts/` before use.

## Parameters and States

Run on the target VM from the artifact folder; image builds and session-host customizations run it automatically.

```powershell
Get-Help .\Configure-PointAndPrintPolicy.ps1 -Full
.\Configure-PointAndPrintPolicy.ps1 -PointAndPrintRestrictions Enabled -ApprovedServers 'print.corp.example.com'
```

Policy selectors accept Enabled, Disabled and NotConfigured. Omitted selectors leave their
policies alone; NotConfigured requests removal rather than promising a feature is off.
Use full parameter help for companion requirements and the exact options for connection
and driver-update prompts. Review prompt choices and administrator-only installation
together; server approval is not a universal printer allowlist or permission to bypass
driver-installation security.

`ApprovedServers` and `PackageServers` accept arrays or semicolon-separated FQDNs. Entries
are trimmed, deduplicated and validated; IP addresses, UNC paths, ports, wildcards, blanks
and paths are rejected. The serialized list is limited to 8192 characters. Package and
non-package approved-server policies are separate controls.

Other selectors are `PackageApprovedServers`, `PackagePointAndPrintOnly`,
`RestrictDriverInstallationToAdministrators`, `PrintDriverIsolation` and
`ApplicationDriverIsolation`. They are not substitutes for printer deployment or service
configuration. Repeated removal/list-replacement behavior requires the lifecycle checks below.

## Policy Evidence and Mapping

All controls target Computer Configuration > Administrative Templates > Printers.
Evidence: target-image `PolicyDefinitions/Printing.admx` and matching
`en-US/Printing.adml`, policy explanations, `PointAndPrint_Restrictions` presentation and
dropdown labels. Similarly named User policies are not interchangeable with these controls.

Registry root: `HKLM\Software\Policies\Microsoft\Windows NT\Printers`.

| Location | Values and Types |
| --- | --- |
| `PointAndPrint` | DWORD `Restricted`, `TrustedServers`, `InForest`, `NoWarningNoElevationOnInstall`, `UpdatePromptSettings`, `RestrictDriverInstallationToAdministrators`; REG_SZ `ServerList` |
| `PackagePointAndPrint` | DWORD `PackagePointAndPrintServerList`, `PackagePointAndPrintOnly`; `ListofServers` named REG_SZ entries |
| Printers root | DWORD `PrintDriverIsolationExecutionPolicy`, `ApplicationDriverIsolation` |

Binary policies encode Enabled=1, Disabled=0; prompt selectors have their own encodings
described in script help. Removal must not be confused with explicit Disabled values.

Reviewed ADMX support labels are Vista+ for approved-server/package-only policies, Windows 7+
for administrator-only installation/spooler isolation, and Windows 8+ for application isolation.
Microsoft Learn lists Pro, Enterprise, Education and IoT Enterprise. CSP delivery minimums
differ: Windows 10 1703 for Point and Print Restrictions, Windows 10 2004 with KB5005101
for ADMX_Printing entries, and Windows 11 22H2 for administrator-only installation CSP.
These historical labels do not establish current support or Server behavior. Test the
actual serviced AVD image, including multi-session editions.

## Deployment and Validation

Requires elevation/SYSTEM. Writes Machine Registry.pol and gpt.ini only: no downloads,
`gpupdate`, driver installation, printer creation or service restart. Does not alter AVD/RDP
printer redirection, spooler service state, RPC transports, firewall or Windows protected
print mode. Domain Group Policy/MDM can override Local Group Policy.

After startup/Computer policy processing (or `gpupdate /target:computer /force`), inspect
gpresult and effective registry policy. As a standard user, test approved/unapproved
connections, initial driver installation and driver updates. Relaunch applications for
application-isolation tests. No live Windows behavior is claimed here.

Offline serialized-policy tests cover set/remove/set, list replacement/clear, preservation
of unrelated policy and failure without overwrite for malformed headers/records. Before
production use, validate shorter approved-server lists and removed policy with Windows
policy processing and real printer connections. Offline checks do not prove live behavior.

## References

- [ADMX_Printing policies](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-printing)
- [Point and Print Restrictions](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-printers#pointandprintrestrictions)
- [Administrator-only driver installation](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-printers#restrictdriverinstallationtoadministrators)
