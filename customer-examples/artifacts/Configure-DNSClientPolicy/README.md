# Configure-DNSClientPolicy

Configures the Computer **DNS suffix search list** through Local Group Policy without
LGPO.exe. Copy this artifact to `customer/artifacts/` before customization or use.

## Invocation and States

Run on the target VM from the artifact folder; image builds and session-host customizations run it automatically.

```powershell
.\Configure-DNSClientPolicy.ps1 -Suffixes 'corp.example.com','example.com'
Get-Help .\Configure-DNSClientPolicy.ps1 -Full
```

`SuffixSearchList` accepts Enabled, Disabled and NotConfigured; its default is Enabled.
Supplying `Suffixes` alone applies the ordered list. No arguments is a no-op. Explicit
Enabled requires a nonempty valid list. Suffixes may be array elements or comma-separated
strings; they are trimmed, validated and serialized in order. Supplying suffixes with
Disabled/NotConfigured is rejected.

Disabled and NotConfigured both request removal of `SearchList`; there is no separate
enable DWORD. Neither means "disable all suffix searching": Windows can resume primary
and connection-specific suffix behavior. Removal is not an assertion that another policy
source cannot supply a list. Validate effective behavior on the intended Windows build.

## Policy Evidence and Mapping

Source: the target image's `PolicyDefinitions/DnsClient.admx` and matching
`en-US/DnsClient.adml`, policy `DNS_SearchList` / `DNS_SearchList_Help`.
Location: Computer Configuration > Administrative Templates > Network > DNS Client >
DNS suffix search list.

The ordered comma-separated string maps to `SearchList` (REG_SZ) at
`HKLM\Software\Policies\Microsoft\Windows NT\DNSClient`.
This is a global search list, not DNS servers, DNS registration, a primary suffix or an
adapter suffix. An explicit global list suppresses primary-suffix devolution. Include
every suffix the workload requires and test how changed fallback affects resolution.

Microsoft lists Pro, Enterprise, Education and IoT Enterprise. The CSP reference lists
Windows 10 2004 with KB5005101 and later supported versions, and Windows 11 21H2 and later.
These are CSP delivery requirements, not the age of the inbox GPO (ADMX labels Windows XP).
Review the actual image templates and supported Windows lifecycle, including AVD editions.

## Deployment and Validation

Requires elevation/SYSTEM. Stages Machine Registry.pol and gpt.ini; no downloads,
`gpupdate`, restart or live DNS validation are performed. Domain Group Policy/MDM can
override local settings. On a representative deployed host, process Computer policy at
startup or with `gpupdate /target:computer /force`, inspect effective policy, and test
single-label resolution with expected positive and negative suffix matches.

Offline serialized-policy tests cover repeated set/remove/set, preservation of unrelated
policy and failure without overwrite for malformed headers/records. These tests do not
establish live resolution or Windows policy-processing behavior. Validate both configured
and removed states on a representative deployed host before production use.

## References

- [DNS_SearchList](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-dnsclient#dns_searchlist)
- [DNS_UseDomainNameDevolution](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-dnsclient#dns_usedomainnamedevolution)
