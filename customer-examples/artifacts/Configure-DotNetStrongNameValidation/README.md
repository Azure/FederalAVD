# Configure .NET Framework strong-name validation

Use this optional, configuration-only artifact to disable the .NET Framework full-trust
strong-name bypass. Copy this folder to `customer/artifacts/Configure-DotNetStrongNameValidation`
before packaging. It requires no downloads and is suitable for a pre-staged offline image build.

Run on the target VM from the artifact folder:

```powershell
.\Configure-DotNetStrongNameValidation.ps1
```

Add the artifact to an image-build customization only when this setting is intended;
no arguments are required. `-WhatIf` previews the writes. Run elevated or as SYSTEM.

The script sets `AllowStrongNameBypass` to REG_DWORD `0` in the 64-bit and 32-bit HKLM
registry views on 64-bit Windows. The respective paths are
`SOFTWARE\Microsoft\.NETFramework` and `SOFTWARE\Wow6432Node\Microsoft\.NETFramework`.
On 32-bit Windows only the 32-bit view is written. Other registry values are untouched.
This direct machine configuration is not an ADMX policy and takes effect without a
Registry.pol entry. A failure in either view stops the script; a preceding view may already
have been changed.

This setting applies to .NET Framework, not .NET Core or .NET 5 and later. It disables
the documented full-trust bypass; it does not install software, validate a publisher's
Authenticode certificate, or make a strong name a security boundary. Applications need
read access to the keys. Validation can increase startup time and expose application
compatibility problems. A machine-wide setting cannot be bypassed for an individual
application; other configuration management can change the registry afterward.

This artifact intentionally has no reset: omitting it from a later build does not undo earlier
writes. Record the original value and type in each view before applying, and restore them
through the organization's approved configuration process if needed. Validate both
registry views and representative 32-bit and 64-bit .NET Framework workloads on a test
image; live application behavior is untested.

References: [Disable the strong-name bypass](https://learn.microsoft.com/dotnet/standard/assembly/disable-strong-name-bypass-feature)
and [Strong-named assemblies](https://learn.microsoft.com/dotnet/standard/assembly/strong-named).
