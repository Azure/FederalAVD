# Restrict System Drive Root

Run the artifact elevated or as SYSTEM during image customization:

Run on the target VM from the artifact folder; image builds and session-host customizations run it automatically.

```powershell
.\Restrict-SystemDriveRoot.ps1
```

Removes only the explicit Authenticated Users (`S-1-5-11`) Allow entry for
`CreateDirectories`, applying to the system drive root only (normally `C:\`).
Preserves all other ACL entries, including subfolder/file permissions. Subsequent
runs do nothing when the entry is absent. No parameters or downloads are required;
the package also works offline.

This is additional hardening, not a STIG requirement or an ADMX-backed policy.
Existing folders and other write grants are unchanged. Standard-user applications
that create folders directly in the drive root may be affected.

Validation against an in-memory copy of the development system's root ACL confirmed
exact removal and repeat-run behavior without changing the system's permissions.
Before production use, test on a representative session host: standard users
should be unable to create root folders while profile access, applications,
administrative operations, and servicing remain functional.

## References

- [Microsoft FileSystemRights documentation](https://learn.microsoft.com/en-us/dotnet/api/system.security.accesscontrol.filesystemrights)
- [Microsoft RemoveAccessRuleSpecific documentation](https://learn.microsoft.com/en-us/dotnet/api/system.security.accesscontrol.filesystemsecurity.removeaccessrulespecific)
