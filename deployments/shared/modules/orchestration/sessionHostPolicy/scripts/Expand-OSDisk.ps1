<#
.SYNOPSIS
Expands the Windows system partition after the Azure managed OS disk has grown.
.DESCRIPTION
Uses DiskPart because Get-PartitionSupportedSize has failed during first-boot deployments.
Runs independently of full session-host initialization. An optional positive MinimumDiskSizeGB guards disk readiness;
DiskPart extends into available contiguous space, not to that minimum size.
Never resizes the Azure disk, shrinks a partition, or moves/deletes recovery partitions.
#>
[CmdletBinding()]
param(
    [ValidateRange(0, 4095)]
    [int]$MinimumDiskSizeGB = 0
)

$ErrorActionPreference = 'Stop'
$driveLetter = $env:SystemDrive.TrimEnd(':')
Update-HostStorageCache -ErrorAction Stop
$partition = Get-Partition -DriveLetter $driveLetter -ErrorAction Stop
$disk = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
if ($MinimumDiskSizeGB -gt 0 -and $disk.Size -lt ([long]$MinimumDiskSizeGB * 1GB)) {
    throw "OS disk is smaller than $MinimumDiskSizeGB GiB. Deallocate the VM and grow its Azure OS disk, then start the VM and remediate again."
}

Write-Output "System drive ${driveLetter}: on disk $($partition.DiskNumber), partition $($partition.PartitionNumber); current partition size $($partition.Size) bytes."
if ($disk.LargestFreeExtent -le 1MB) {
    Write-Output 'OS disk has no significant unallocated space. No partition expansion is needed.'
    return
}

$scriptPath = Join-Path $env:TEMP ("FederalAVD-ExpandOSDisk-{0}.txt" -f [guid]::NewGuid())
try {
    $diskpartScript = "select disk $($partition.DiskNumber)`r`nselect partition $($partition.PartitionNumber)`r`nextend`r`n"
    [IO.File]::WriteAllText($scriptPath, $diskpartScript, [Text.Encoding]::ASCII)
    $diskpartOutput = & diskpart.exe /s $scriptPath 2>&1
    $diskpartExitCode = $LASTEXITCODE
    Write-Output "Diskpart result: $($diskpartOutput -join ' | ')"
    if ($diskpartExitCode -ne 0) {
        throw "Diskpart failed with exit code $diskpartExitCode."
    }
} finally {
    Remove-Item -LiteralPath $scriptPath -Force -ErrorAction Stop
}

Update-HostStorageCache -ErrorAction Stop
$partitionAfter = Get-Partition -DriveLetter $driveLetter -ErrorAction Stop
$diskAfter = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
if ($partitionAfter.Size -le $partition.Size -or $diskAfter.LargestFreeExtent -gt 1MB) {
    throw 'OS partition expansion did not consume the unallocated space. A recovery partition or unsupported layout may block expansion. Resolve the layout manually and remediate again; no partitions were moved or deleted.'
}
Write-Output "OS partition expanded from $($partition.Size) to $($partitionAfter.Size) bytes."
