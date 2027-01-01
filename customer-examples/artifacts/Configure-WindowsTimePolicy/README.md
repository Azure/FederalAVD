# Configure Windows Time policy

Configure approved NTP peers on non-domain-joined Windows 11 session hosts. Copy this
artifact to `customer/artifacts/` and supply your organization's approved servers; the
example names below are placeholders, not approved DoD sources.

```powershell
.\Configure-WindowsTimePolicy.ps1 -Peers 'ntp1.example.com','ntp2.example.com'
Get-Help .\Configure-WindowsTimePolicy.ps1 -Full
```

Provide one DNS name or IPv4 address per array element. The artifact appends `,0x8`
to each unflagged peer, selecting client mode with dynamic polling. This is a fixed
default; the script does not infer a server's polling requirements. Existing inputs
with explicit `,0x8` or `,0x9` remain supported, including mixed lists. `0x9` selects
the special polling interval; the artifact preserves any existing
`SpecialPollInterval` policy and does not set one. Check the effective interval when
using `0x9`. No arguments, invalid entries, or combining `-Peers` with `-Reset` fail
without changing policy. IPv6 and other flag combinations are not accepted.

Run `.\Configure-WindowsTimePolicy.ps1 -Reset` to request removal of the three values
below when Computer policy next processes. Reset does not restore values previously
overwritten by this artifact or reset the remaining Windows Time settings.

## Policy mapping and applicability

Computer Configuration > Administrative Templates > System > Windows Time Service >
Time Providers:

| Policy | Registry.pol value | Written data |
| --- | --- | --- |
| Configure Windows NTP Client | `Software\Policies\Microsoft\W32time\Parameters\NtpServer` | REG_SZ, space-separated peers |
| Configure Windows NTP Client | `Software\Policies\Microsoft\W32time\Parameters\Type` | REG_SZ `NTP` |
| Enable Windows NTP Client | `Software\Policies\Microsoft\W32time\TimeProviders\NtpClient\Enabled` | REG_DWORD `1` |

Other NTP client options are left unchanged, including any previously configured
policy values. The artifact does not set a Windows Time service startup mode, enable
the NTP server, change the Azure host time provider, or select an optimization profile.
Use it only where manual NTP is appropriate: domain members normally use `NT5DS`
and the domain hierarchy, not this artifact.

The mappings were checked against the installed Windows 11 26H2 W32Time ADMX and
English ADML and Microsoft's Windows 11 24H2 administrative template package; both
files were byte-identical between those sources. The ADMX declares Windows XP or
later. Microsoft lists Windows 11 21H2 and later and Enterprise among supported
editions for the corresponding device CSP; that is a CSP delivery statement, not
proof of live operation on every build or multi-session SKU. This example targets
Windows 11 24H2 and later Enterprise and Enterprise multi-session; validate each
target image, including its Windows Time configuration.

## Deployment and verification

Run elevated or as SYSTEM during image build or session-host customization. The
artifact stages Computer Registry.pol and updates gpt.ini; it does not run `gpupdate`,
restart W32Time, or change running hosts immediately. Policy processing, W32Time
startup and any service restart must follow the organization's change procedure.
Domain Group Policy or MDM can override local policy. If a policy-file update fails,
investigate the error before continuing; a failure updating gpt.ini can occur after
Registry.pol has already changed.

No runtime download or external template is required. Transfer the complete artifact
using the approved process for an air-gapped environment. DNS and network access to
the approved peers, including UDP 123, must be available from the deployed host.

On a representative deployed host, process Computer policy and inspect
`w32tm /query /configuration`, `w32tm /query /peers`, `w32tm /query /source`, and
`w32tm /query /status`. Verify actual synchronization and the selected source against
your organization's approved list, including after host maintenance or resume.
Azure host time remains enabled or disabled as it was; Windows can select it rather
than an NTP peer. Setting a peer alone does **not** establish STIG compliance. The
artifact has not been validated in a live deployment.

## References

- [Windows Time policy mappings](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-admx-w32time)
- [Windows Time tools and settings](https://learn.microsoft.com/windows-server/networking/windows-time-service/windows-time-service-tools-and-settings)
- [Automatic and special polling intervals](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/w32time-sync-specialpollinterval-ignored)
- [Time synchronization for Windows VMs in Azure](https://learn.microsoft.com/azure/virtual-machines/windows/time-sync)
- [Windows 11 24H2 administrative templates](https://www.microsoft.com/download/details.aspx?id=106254)
