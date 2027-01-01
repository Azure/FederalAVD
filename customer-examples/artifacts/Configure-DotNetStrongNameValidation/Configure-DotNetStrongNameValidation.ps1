<#
.SYNOPSIS
    Disables the .NET Framework full-trust strong-name bypass.
.DESCRIPTION
    Writes AllowStrongNameBypass=0 in each applicable machine registry view.
    This is a .NET Framework setting, not a modern .NET configuration.
    Writes a REG_DWORD zero in both 64-bit and 32-bit HKLM registry views on a
    64-bit operating system, or the 32-bit view on a 32-bit operating system.
.EXAMPLE
    .\Configure-DotNetStrongNameValidation.ps1
    Disable the full-trust strong-name bypass for .NET Framework applications.
.EXAMPLE
    .\Configure-DotNetStrongNameValidation.ps1 -WhatIf
    Preview the registry changes without modifying the machine.
.NOTES
    Requires elevation or SYSTEM. No downloads or group policy are required.
    Applications must be able to read the .NETFramework registry keys.
    Validation may increase startup time or expose incompatible applications.
    Strong names are not a security boundary or an Authenticode trust check.
    Test target applications and registry views on a representative image.
    See README.md for scope, precedence, recovery and operational details.
.LINK
    README.md
.LINK
    https://learn.microsoft.com/en-us/dotnet/standard/assembly/disable-strong-name-bypass-feature
.LINK
    https://learn.microsoft.com/en-us/dotnet/standard/assembly/strong-named
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'

function Open-MachineRegistryView {
    param ([Microsoft.Win32.RegistryView]$View)

    [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $View)
}

function Set-StrongNameBypassDisabled {
    param ([Microsoft.Win32.RegistryView]$View)

    $baseKey = Open-MachineRegistryView -View $View
    try {
        $key = $baseKey.CreateSubKey('SOFTWARE\Microsoft\.NETFramework', $true)
        if ($null -eq $key) {
            throw "Could not open the .NET Framework registry key in the $View view."
        }
        try {
            $key.SetValue('AllowStrongNameBypass', 0, [Microsoft.Win32.RegistryValueKind]::DWord)
        }
        finally {
            $key.Dispose()
        }
    }
    finally {
        $baseKey.Dispose()
    }
}

$views = if ([Environment]::Is64BitOperatingSystem) {
    @([Microsoft.Win32.RegistryView]::Registry64, [Microsoft.Win32.RegistryView]::Registry32)
}
else {
    @([Microsoft.Win32.RegistryView]::Registry32)
}
foreach ($view in $views) {
    if ($PSCmdlet.ShouldProcess("HKLM .NETFramework ($view)", 'Disable the strong-name bypass')) {
        Set-StrongNameBypassDisabled -View $view
        Write-Output "Disabled the .NET Framework strong-name bypass in the $view registry view."
    }
}
