# SessionHostReplacer Planning Module
# Contains session host planning and inventory functions

#Region Session Host Planning

function Get-ReplacementCapacityPolicy {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [int] $TargetSessionHostCount,
        [Parameter(Mandatory = $true)]
        [int] $MinimumCapacityPercentage,
        [Parameter()]
        $ScalingPlanTarget
    )

    $effectiveMinimumCapacityPct = $MinimumCapacityPercentage
    $capacitySource = 'Static configuration'
    $destructiveOperationsFrozen = $false

    if ($ScalingPlanTarget -and
        $ScalingPlanTarget.Source -eq 'ScalingPlan' -and
        $null -ne $ScalingPlanTarget.CapacityPercentage) {
        $scalingPlanPct = [int]$ScalingPlanTarget.CapacityPercentage
        $phase = [string]$ScalingPlanTarget.Phase
        $destructiveOperationsFrozen = $phase -in @('RampUp', 'Peak') -or $phase -like '*->RampUp*'

        if ($destructiveOperationsFrozen) {
            $effectiveMinimumCapacityPct = [Math]::Max($MinimumCapacityPercentage, $scalingPlanPct)
            $capacitySource = "Scaling plan ($($ScalingPlanTarget.ScalingPlanName), $phase phase) with configured minimum floor"
        }
        else {
            $effectiveMinimumCapacityPct = $scalingPlanPct
            $capacitySource = "Scaling plan ($($ScalingPlanTarget.ScalingPlanName), $phase phase)"
        }
    }

    if ($TargetSessionHostCount -le 0) {
        $minimumOnlineHealthyHosts = 0
    }
    elseif ($TargetSessionHostCount -eq 1) {
        $minimumOnlineHealthyHosts = 1
    }
    else {
        $percentageFloor = [Math]::Ceiling($TargetSessionHostCount * ($effectiveMinimumCapacityPct / 100.0))
        $minimumOnlineHealthyHosts = [Math]::Min(
            $TargetSessionHostCount - 1,
            [Math]::Max(1, $percentageFloor)
        )
    }

    return [PSCustomObject]@{
        EffectiveMinimumCapacityPercentage = $effectiveMinimumCapacityPct
        MinimumOnlineHealthyHosts = $minimumOnlineHealthyHosts
        CapacitySource = $capacitySource
        DestructiveOperationsFrozen = $destructiveOperationsFrozen
    }
}

function Update-ScalingPlanExclusionTag {
    param(
        [string] $ARMToken,
        $ScalingPlan,
        [string] $HostPoolResourceId,
        [string] $TagScalingPlanExclusionTag,
        [string] $ResourceManagerUri
    )

    $previousTag = [string]$ScalingPlan.properties.exclusionTag
    if (-not [string]::IsNullOrWhiteSpace($previousTag)) {
        $hostsUri = "$ResourceManagerUri$HostPoolResourceId/sessionHosts?api-version=2024-04-03"
        $hosts = @(Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $hostsUri -RequireCollection)
        $vmIds = @($hosts | ForEach-Object {
            $id = [string]$_.properties.resourceId
            if ($id -notmatch '^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\.Compute/virtualMachines/[^/]+$') {
                throw 'Cannot preserve scaling exclusions because a session host has no valid VM resource ID.'
            }
            $id
        } | Select-Object -Unique)
        foreach ($vmId in $vmIds) {
            $vmUri = "$ResourceManagerUri$vmId`?api-version=2024-07-01"
            $vm = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $vmUri
            if ($vm.id -ne $vmId) {
                throw "Cannot read VM '$vmId' to preserve its scaling exclusion."
            }
            $tags = if ($null -eq $vm.tags) { @{} } else { $vm.tags | ConvertTo-CaseInsensitiveHashtable }
            if ($tags.ContainsKey($previousTag) -and
                (-not $tags.ContainsKey($TagScalingPlanExclusionTag) -or
                    ($tags[$TagScalingPlanExclusionTag] -eq 'SessionHostReplacer' -and
                        $tags[$previousTag] -ne 'SessionHostReplacer'))) {
                $value = $tags[$previousTag]
                $body = @{
                    operation = 'Merge'
                    properties = @{ tags = @{ $TagScalingPlanExclusionTag = $value } }
                } | ConvertTo-Json -Depth 5
                $tagsUri = "$ResourceManagerUri$vmId/providers/Microsoft.Resources/tags/default?api-version=2021-04-01"
                Invoke-AzureRestMethod -ARMToken $ARMToken -Method Patch -Uri $tagsUri -Body $body | Out-Null
                $verifiedVm = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $vmUri
                $verifiedTags = if ($null -eq $verifiedVm.tags) { @{} } else { $verifiedVm.tags | ConvertTo-CaseInsensitiveHashtable }
                if ($verifiedVm.id -ne $vmId -or
                    -not $verifiedTags.ContainsKey($TagScalingPlanExclusionTag) -or
                    $verifiedTags[$TagScalingPlanExclusionTag] -ne $value) {
                    throw "Could not verify the preserved scaling exclusion on VM '$vmId'; the plan was not updated."
                }
            }
        }
    }

    # Recheck full membership after tag preservation; use conditional writes when the API supplies an ETag.
    $planUri = "$ResourceManagerUri$($ScalingPlan.id)?api-version=2024-04-03"
    $currentPlan = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $planUri
    $references = @($currentPlan.properties.hostPoolReferences | Where-Object { $null -ne $_ })
    if ($currentPlan.id -ne $ScalingPlan.id -or $references.Count -ne 1 -or
        $references[0].hostPoolArmPath -ne $HostPoolResourceId -or
        $references[0].scalingPlanEnabled -ne $true) {
        throw 'Scaling plan membership changed or is shared; automatic exclusion-tag repair is blocked.'
    }
    if ($currentPlan.properties.exclusionTag -eq $TagScalingPlanExclusionTag) {
        Write-LogEntry -Message "SCALING_PLAN_REPAIR | Status: Completed | Verified unshared scaling plan '$($currentPlan.name)' already uses exclusion tag '$TagScalingPlanExclusionTag'."
        return $currentPlan
    }
    if ([string]$currentPlan.properties.exclusionTag -ne $previousTag) {
        throw 'Scaling plan exclusion tag changed concurrently; retry after reviewing its configuration.'
    }
    $headers = @{}
    if ($currentPlan.etag) { $headers['If-Match'] = $currentPlan.etag }
    $body = @{ properties = @{ exclusionTag = $TagScalingPlanExclusionTag } } | ConvertTo-Json -Depth 3
    Invoke-AzureRestMethod -ARMToken $ARMToken -Method Patch -Uri $planUri -Body $body -AdditionalHeaders $headers | Out-Null
    $verifiedPlan = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $planUri
    $references = @($verifiedPlan.properties.hostPoolReferences | Where-Object { $null -ne $_ })
    if ($verifiedPlan.id -ne $ScalingPlan.id -or
        $verifiedPlan.properties.exclusionTag -ne $TagScalingPlanExclusionTag -or
        $references.Count -ne 1 -or $references[0].hostPoolArmPath -ne $HostPoolResourceId -or
        $references[0].scalingPlanEnabled -ne $true) {
        throw 'Scaling plan exclusion-tag repair could not be verified; replacement is blocked.'
    }
    Write-LogEntry -Message "SCALING_PLAN_REPAIR | Status: Completed | Updated unshared scaling plan '$($verifiedPlan.name)' exclusion tag to '$TagScalingPlanExclusionTag' and verified the result."
    return $verifiedPlan
}

function Get-ScalingPlanCurrentTarget {
    <#
    .SYNOPSIS
    Queries the scaling plan associated with a host pool and determines the current capacity target percentage based on active schedules.
    
    .DESCRIPTION
    This function retrieves the scaling plan configuration for a host pool and evaluates the current schedule
    to determine what capacity percentage is currently targeted. This can be used as a dynamic minimum capacity
    floor for replacement operations, allowing more aggressive replacements during off-peak hours and more
    conservative behavior during peak hours.
    
    .PARAMETER ARMToken
    ARM access token for Azure API calls
    
    .PARAMETER HostPoolResourceId
    Full resource ID of the host pool
    
    .PARAMETER CurrentDateTime
    Current date/time in UTC (defaults to Get-Date -AsUTC). Used for schedule evaluation.

    .PARAMETER RepairExclusionTag
    Allow the leased worker to repair an unshared plan. Discovery remains read-only by default.
    
    .RETURNS
    PSCustomObject with properties:
    - CapacityPercentage: Current target capacity percentage (0-100), or $null if no scaling plan found
    - ScalingPlanName: Name of the scaling plan, or $null if not found
    - ScheduleName: Name of the active schedule, or $null if not in a scheduled period
    - Phase: Current phase (RampUp, Peak, RampDown, OffPeak), or $null if not in a scheduled period
    - Source: 'ScalingPlan' if from active schedule, 'LoadBalancing' if from load balancing config, or $null
    
    .EXAMPLE
    $scalingTarget = Get-ScalingPlanCurrentTarget -ARMToken $token -HostPoolResourceId $hostPoolId
    if ($null -ne $scalingTarget.CapacityPercentage) {
        Write-LogEntry -Message "Current scaling plan target: {0}%" -StringValues $scalingTarget.CapacityPercentage
    }
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string] $ARMToken,
        [Parameter(Mandatory = $true)]
        [string] $HostPoolResourceId,
        [Parameter()]
        [datetime] $CurrentDateTime = (Get-Date -AsUTC),
        [Parameter()]
        [string] $ResourceManagerUri = (Get-ResourceManagerUri),
        [Parameter()]
        [string] $TagScalingPlanExclusionTag = (Read-FunctionAppSetting Tag_ScalingPlanExclusionTag),
        [Parameter()]
        [switch] $RepairExclusionTag
    )
    
    $repairAttempted = $false
    try {
        Write-LogEntry -Message "Querying scaling plan assigned to host pool" -Level Trace
        
        # Query scaling plans assigned to this host pool - returns scaling plan details directly
        $scalingPlansUri = "$ResourceManagerUri$HostPoolResourceId/scalingPlans?api-version=2024-04-03"
        $scalingPlansResponse = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $scalingPlansUri -RequireCollection
        
        if (-not $scalingPlansResponse -or $scalingPlansResponse.Count -eq 0) {
            Write-LogEntry -Message "No scaling plan assigned to this host pool" -Level Trace
            return [PSCustomObject]@{
                CapacityPercentage = $null
                ScalingPlanName = $null
                ScheduleName = $null
                Phase = $null
                Source = $null
            }
        }
        if (@($scalingPlansResponse).Count -ne 1) {
            throw 'Cannot safely evaluate more than one scaling plan for the host pool.'
        }
        
        # Get the first (should be only one) scaling plan
        $scalingPlan = $scalingPlansResponse[0]
        $scalingPlanName = $scalingPlan.name
        
        # Check if scaling plan is enabled for this host pool
        $hostPoolReference = $scalingPlan.properties.hostPoolReferences | Where-Object { 
            $_.hostPoolArmPath -eq $HostPoolResourceId 
        } | Select-Object -First 1
        
        if (-not $hostPoolReference -or $hostPoolReference.scalingPlanEnabled -ne $true) {
            Write-LogEntry -Message "Scaling plan '$scalingPlanName' is assigned but NOT enabled for this host pool (scalingPlanEnabled: $($hostPoolReference.scalingPlanEnabled))" -Level Trace
            return [PSCustomObject]@{
                CapacityPercentage = $null
                ScalingPlanName = $scalingPlanName
                ScheduleName = $null
                Phase = $null
                Source = 'Disabled'
            }
        }
        
        Write-LogEntry -Message "Found enabled scaling plan: $scalingPlanName" -Level Trace

        $planExclusionTag = [string]$scalingPlan.properties.exclusionTag
        if ([string]::IsNullOrWhiteSpace($TagScalingPlanExclusionTag) -or
            [string]::IsNullOrWhiteSpace($planExclusionTag) -or
            $planExclusionTag -ne $TagScalingPlanExclusionTag) {
            $canRepair = $false
            if (-not [string]::IsNullOrWhiteSpace($TagScalingPlanExclusionTag) -and
                $scalingPlan.id -match '^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\.DesktopVirtualization/scalingPlans/[^/]+$') {
                # The host-pool-scoped list is not proof that the full plan is unshared.
                $planId = $scalingPlan.id
                $scalingPlan = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri "$ResourceManagerUri$planId`?api-version=2024-04-03"
                if ($scalingPlan.id -ne $planId) { throw 'Cannot read the full scaling plan configuration.' }
                $references = @($scalingPlan.properties.hostPoolReferences | Where-Object { $null -ne $_ })
                if (@($references | Where-Object {
                    $_.hostPoolArmPath -eq $HostPoolResourceId -and $_.scalingPlanEnabled -eq $true
                }).Count -ne 1) {
                    throw 'Scaling plan membership changed; the host pool is no longer uniquely enabled in this plan.'
                }
                $canRepair = $references.Count -eq 1 -and
                    $references[0].hostPoolArmPath -eq $HostPoolResourceId -and
                    $references[0].scalingPlanEnabled -eq $true
                if ($canRepair -and $RepairExclusionTag -and
                    $scalingPlan.properties.exclusionTag -ne $TagScalingPlanExclusionTag) {
                    $repairAttempted = $true
                    $scalingPlan = Update-ScalingPlanExclusionTag -ARMToken $ARMToken -ScalingPlan $scalingPlan `
                        -HostPoolResourceId $HostPoolResourceId -TagScalingPlanExclusionTag $TagScalingPlanExclusionTag `
                        -ResourceManagerUri $ResourceManagerUri
                }
            }
            if ([string]::IsNullOrWhiteSpace($TagScalingPlanExclusionTag) -or
                $scalingPlan.properties.exclusionTag -ne $TagScalingPlanExclusionTag) {
                $message = "Enabled scaling plan '$scalingPlanName' has exclusionTag '$($scalingPlan.properties.exclusionTag)', but SHR uses '$TagScalingPlanExclusionTag'."
                if ($canRepair -and -not $RepairExclusionTag -and -not (Get-ShrWorkerState)) {
                    $message += ' Discovery is read-only. Automatic repair is pending an authorized, leased worker invocation; discovery has not changed the plan or VM tags.'
                    Write-LogEntry -Message "SCALING_PLAN_REPAIR | Status: Pending | $message"
                }
                else {
                    $reason = if ([string]::IsNullOrWhiteSpace($TagScalingPlanExclusionTag)) { 'The SHR exclusion tag name is empty.' }
                        elseif ($canRepair) { 'Automatic repair is not authorized in this worker invocation.' }
                        else { 'The scaling plan is shared or its exclusive ownership could not be verified.' }
                    $message += " $reason Configure the scaling plan Exclusion tag and SHR Tag_ScalingPlanExclusionTag to the same nonempty tag name before retrying. Replacement is blocked."
                    Write-LogEntry -Message "SCALING_PLAN_REPAIR | Status: Blocked | $message" -Level Warning
                }
                return [PSCustomObject]@{
                    CapacityPercentage = $null
                    ScalingPlanName = $scalingPlanName
                    ScheduleName = $null
                    Phase = $null
                    Source = 'InvalidExclusionTag'
                    CanRepairExclusionTag = $canRepair
                    ErrorMessage = $message
                }
            }
        }
        
        # Get scaling plan time zone and convert current time from UTC
        $scalingPlanTimeZone = $scalingPlan.properties.timeZone
        if (-not $scalingPlanTimeZone) {
            Write-LogEntry -Message "Scaling plan does not have a time zone configured - cannot evaluate schedules" -Level Warning
            return [PSCustomObject]@{
                CapacityPercentage = $null
                ScalingPlanName = $scalingPlanName
                ScheduleName = $null
                Phase = $null
                Source = 'NoTimeZone'
            }
        }
        
        Write-LogEntry -Message "Scaling plan time zone: $scalingPlanTimeZone" -Level Trace
        
        # Convert current UTC time to scaling plan's time zone
        try {
            $timeZoneInfo = [System.TimeZoneInfo]::FindSystemTimeZoneById($scalingPlanTimeZone)
            $currentLocalTime = [System.TimeZoneInfo]::ConvertTimeFromUtc($CurrentDateTime, $timeZoneInfo)
            Write-LogEntry -Message "Current time: UTC=$($CurrentDateTime.ToString('yyyy-MM-dd HH:mm:ss')), Local($scalingPlanTimeZone)=$($currentLocalTime.ToString('yyyy-MM-dd HH:mm:ss'))" -Level Trace
        }
        catch {
            Write-LogEntry -Message "Failed to convert time zone '$scalingPlanTimeZone': $($_.Exception.Message)" -Level Warning
            return [PSCustomObject]@{
                CapacityPercentage = $null
                ScalingPlanName = $scalingPlanName
                ScheduleName = $null
                Phase = $null
                Source = 'TimeZoneError'
            }
        }
        
        # Get current day of week and time for schedule matching (in scaling plan's time zone)
        $currentDayOfWeek = $currentLocalTime.DayOfWeek.ToString()
        $currentTimeSpan = $currentLocalTime.TimeOfDay
        
        # Format current time as HH:mm for display
        $currentTimeDisplay = "{0:D2}:{1:D2}" -f $currentTimeSpan.Hours, $currentTimeSpan.Minutes
        
        Write-LogEntry -Message "Evaluating schedules for: $currentDayOfWeek at $currentTimeDisplay ($scalingPlanTimeZone)" -Level Trace
        
        # Evaluate schedules to find active one
        $schedules = $scalingPlan.properties.schedules
        $activeSchedule = $null
        $activePhase = $null
        $capacityPercentage = $null
        $lookAheadMinutes = 60
        
        foreach ($schedule in $schedules) {
            $rampUpStart = New-TimeSpan -Hours $schedule.rampUpStartTime.hour -Minutes $schedule.rampUpStartTime.minute

            # Check if current day is in schedule's days of week
            if ($schedule.daysOfWeek -notcontains $currentDayOfWeek) {
                continue
            }

            # A schedule day begins at RampUp, not midnight. Before today's RampUp,
            # the most recent selected day's OffPeak settings are still active.
            if ($currentTimeSpan -lt $rampUpStart) {
                Write-LogEntry -Message "Schedule '$($schedule.name)' has not reached RampUp at $($rampUpStart.ToString('hh\:mm')); retaining the previous schedule's OffPeak settings" -Level Trace
                continue
            }
            
            Write-LogEntry -Message "Checking schedule: $($schedule.name)" -Level Trace
            
            # Determine which phase we're in based on time
            # Phases: RampUp -> Peak -> RampDown -> OffPeak (wraps to next day's RampUp)
            # Times are returned as objects with hour/minute properties, not strings
            $peakStart = New-TimeSpan -Hours $schedule.peakStartTime.hour -Minutes $schedule.peakStartTime.minute
            $rampDownStart = New-TimeSpan -Hours $schedule.rampDownStartTime.hour -Minutes $schedule.rampDownStartTime.minute
            $offPeakStart = New-TimeSpan -Hours $schedule.offPeakStartTime.hour -Minutes $schedule.offPeakStartTime.minute
            
            # Format TimeSpan as HH:mm for display (TimeSpan.ToString doesn't support custom format strings the same way)
            $rampUpDisplay = "{0:D2}:{1:D2}" -f $rampUpStart.Hours, $rampUpStart.Minutes
            $peakDisplay = "{0:D2}:{1:D2}" -f $peakStart.Hours, $peakStart.Minutes
            $rampDownDisplay = "{0:D2}:{1:D2}" -f $rampDownStart.Hours, $rampDownStart.Minutes
            $offPeakDisplay = "{0:D2}:{1:D2}" -f $offPeakStart.Hours, $offPeakStart.Minutes
            $currentDisplay = "{0:D2}:{1:D2}" -f $currentTimeSpan.Hours, $currentTimeSpan.Minutes
            
            Write-LogEntry -Message "Phase times for schedule '$($schedule.name)': RampUp=$rampUpDisplay, Peak=$peakDisplay, RampDown=$rampDownDisplay, OffPeak=$offPeakDisplay, Current=$currentDisplay" -Level Trace
            
            # Determine current phase and capacity
            if ($currentTimeSpan -ge $rampUpStart -and $currentTimeSpan -lt $peakStart) {
                $activePhase = 'RampUp'
                # During ramp-up, target is minimum healthy host percentage
                $capacityPercentage = $schedule.rampUpMinimumHostsPct
                Write-LogEntry -Message "Matched phase: RampUp (current $currentDisplay >= $rampUpDisplay AND < $peakDisplay)" -Level Trace
            }
            elseif ($currentTimeSpan -ge $peakStart -and $currentTimeSpan -lt $rampDownStart) {
                $activePhase = 'Peak'
                # During peak, maintain same conservative floor as ramp-up (highest usage period)
                $capacityPercentage = $schedule.rampUpMinimumHostsPct
                Write-LogEntry -Message "Matched phase: Peak (current $currentDisplay >= $peakDisplay AND < $rampDownDisplay)" -Level Trace
            }
            elseif ($currentTimeSpan -ge $rampDownStart -and $currentTimeSpan -lt $offPeakStart) {
                $activePhase = 'RampDown'
                # During ramp-down, target is minimum healthy host percentage
                $capacityPercentage = $schedule.rampDownMinimumHostsPct
                Write-LogEntry -Message "Matched phase: RampDown (current $currentDisplay >= $rampDownDisplay AND < $offPeakDisplay)" -Level Trace
            }
            elseif ($currentTimeSpan -ge $offPeakStart -or $currentTimeSpan -lt $rampUpStart) {
                $activePhase = 'OffPeak'
                # During off-peak, use same floor as ramp-down (lowest usage period)
                $capacityPercentage = $schedule.rampDownMinimumHostsPct
                Write-LogEntry -Message "Matched phase: OffPeak (current $currentDisplay >= $offPeakDisplay OR < $rampUpDisplay)" -Level Trace
            }
            
            # Freeze destructive work before RampUp so autoscale can prepare user capacity.
            $lookAheadTime = $currentTimeSpan.Add([TimeSpan]::FromMinutes($lookAheadMinutes))
            $nextPhaseCapacity = $null
            $nextPhaseName = $null
            
            # Check if look-ahead time crosses into a different phase (within same day)
            # For transitions that cross midnight (OffPeak->RampUp), we need to handle day boundary
            if ($activePhase -eq 'RampUp' -and $lookAheadTime -ge $peakStart) {
                # We're in RampUp but about to transition to Peak (same capacity, no action needed)
                $nextPhaseCapacity = $schedule.rampUpMinimumHostsPct
                $nextPhaseName = 'Peak'
            }
            elseif ($activePhase -eq 'Peak' -and $lookAheadTime -ge $rampDownStart) {
                # We're in Peak but about to transition to RampDown (lower capacity, okay to use current)
                # No adjustment needed - we're moving to lower capacity requirement
            }
            elseif ($activePhase -eq 'RampDown' -and $lookAheadTime -ge $offPeakStart -and $lookAheadTime.TotalHours -lt 24) {
                # We're in RampDown but about to transition to OffPeak (same capacity, no action needed)
                # No adjustment needed - same capacity requirement
                # Only check if look-ahead doesn't cross midnight (stays within current day)
            }
            elseif ($activePhase -eq 'OffPeak' -and $lookAheadTime.TotalHours -lt 24 -and $lookAheadTime -ge $rampUpStart -and $rampUpStart -gt $offPeakStart) {
                # We're in OffPeak but about to transition to RampUp (SAME DAY only)
                # Only applies if RampUp is later in the day than OffPeak (unusual schedule)
                # Most schedules have RampUp early morning and OffPeak late night (crosses midnight)
                $nextPhaseCapacity = $schedule.rampUpMinimumHostsPct
                $nextPhaseName = 'RampUp'
            }
            
            # Apply more conservative (higher) percentage if next phase requires more capacity
            if ($null -ne $nextPhaseCapacity -and $nextPhaseCapacity -gt $capacityPercentage) {
                Write-LogEntry -Message "Safety look-ahead: Transitioning from $activePhase to $nextPhaseName in <$lookAheadMinutes min. Using more conservative $nextPhaseCapacity% instead of $capacityPercentage%" -Level Trace
                $capacityPercentage = $nextPhaseCapacity
                $activePhase = "$activePhase->$nextPhaseName (look-ahead)"
            }
            
            if ($activePhase) {
                $activeSchedule = $schedule
                Write-LogEntry -Message "Active schedule found: $($schedule.name), Phase: $activePhase, Target capacity: $capacityPercentage%" -Level Trace
                break
            }
        }
        
        if ($activeSchedule -and $null -ne $capacityPercentage) {
            return [PSCustomObject]@{
                CapacityPercentage = $capacityPercentage
                ScalingPlanName = $scalingPlanName
                ScheduleName = $activeSchedule.name
                Phase = $activePhase
                Source = 'ScalingPlan'
            }
        }
        else {
            # No schedule found for current day - find most recent scheduled day and use its ramp-down percentage
            Write-LogEntry -Message "No schedule found for $currentDayOfWeek - searching for most recent scheduled day" -Level Trace
            
            # Day of week ordering: Sunday=0, Monday=1, ..., Saturday=6
            $dayOrder = @{
                'Sunday' = 0
                'Monday' = 1
                'Tuesday' = 2
                'Wednesday' = 3
                'Thursday' = 4
                'Friday' = 5
                'Saturday' = 6
            }
            
            $currentDayIndex = $dayOrder[$currentDayOfWeek]
            $fallbackCapacityPct = $null
            $fallbackScheduleName = $null
            $fallbackPhase = 'OffPeak (no schedule)'
            
            # Search backwards through days to find most recent scheduled day
            for ($i = 1; $i -le 7; $i++) {
                $checkDayIndex = ($currentDayIndex - $i + 7) % 7
                $checkDayName = $dayOrder.GetEnumerator() | Where-Object { $_.Value -eq $checkDayIndex } | Select-Object -ExpandProperty Key
                
                # Check if any schedule covers this day
                foreach ($schedule in $schedules) {
                    if ($schedule.daysOfWeek -contains $checkDayName) {
                        $fallbackCapacityPct = $schedule.rampDownMinimumHostsPct
                        $fallbackScheduleName = $schedule.name
                        Write-LogEntry -Message "Found most recent scheduled day: $checkDayName (schedule: $fallbackScheduleName, using rampDown: $fallbackCapacityPct%)" -Level Trace
                        break
                    }
                }
                
                if ($null -ne $fallbackCapacityPct) {
                    break
                }
            }

            # The previous schedule owns OffPeak until today's RampUp. Preserve the
            # 60-minute higher-capacity look-ahead when that transition crosses days.
            $nextSchedule = $schedules | Where-Object {
                $_.daysOfWeek -contains $currentDayOfWeek
            } | Select-Object -First 1
            if ($nextSchedule) {
                $nextRampUpStart = New-TimeSpan -Hours $nextSchedule.rampUpStartTime.hour -Minutes $nextSchedule.rampUpStartTime.minute
                $minutesUntilRampUp = ($nextRampUpStart - $currentTimeSpan).TotalMinutes
                if ($minutesUntilRampUp -ge 0 -and
                    $minutesUntilRampUp -le $lookAheadMinutes -and
                    $nextSchedule.rampUpMinimumHostsPct -gt $fallbackCapacityPct) {
                    Write-LogEntry -Message "Safety look-ahead: Transitioning from carried OffPeak to RampUp in <$lookAheadMinutes min. Using more conservative $($nextSchedule.rampUpMinimumHostsPct)% instead of $fallbackCapacityPct%" -Level Trace
                    $fallbackCapacityPct = $nextSchedule.rampUpMinimumHostsPct
                    $fallbackPhase = 'OffPeak->RampUp (look-ahead)'
                }
            }
            
            if ($null -ne $fallbackCapacityPct) {
                return [PSCustomObject]@{
                    CapacityPercentage = $fallbackCapacityPct
                    ScalingPlanName = $scalingPlanName
                    ScheduleName = "$fallbackScheduleName (fallback)"
                    Phase = $fallbackPhase
                    Source = 'ScalingPlan'
                }
            }
            else {
                Write-LogEntry -Message "No schedules found in scaling plan at all" -Level Trace
                return [PSCustomObject]@{
                    CapacityPercentage = $null
                    ScalingPlanName = $scalingPlanName
                    ScheduleName = $null
                    Phase = $null
                    Source = $null
                }
            }
        }
    }
    catch {
        $repairStatus = if ($repairAttempted) { 'Failed' } else { 'Blocked' }
        Write-LogEntry -Message "SCALING_PLAN_REPAIR | Status: $repairStatus | Error querying scaling plan: $($_.Exception.Message) Replacement is blocked until the configuration can be verified." -Level Warning
        Write-LogEntry -Message "Stack trace: $($_.ScriptStackTrace)" -Level Trace
        if ((Get-ShrWorkerState) -and (Test-ShrTransientFailure -ErrorRecord $_)) { throw }
        return [PSCustomObject]@{
            CapacityPercentage = $null
            ScalingPlanName = $null
            ScheduleName = $null
            Phase = $null
            Source = 'Error'
            ErrorMessage = "Cannot verify the scaling plan configuration: $($_.Exception.Message)"
        }
    }
}

function Get-SessionHostReplacementPlan {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string] $ARMToken,
        [Parameter()]
        [array] $SessionHosts = @(),
        [Parameter()]
        $RunningDeployments,
        [Parameter()]
        [string] $HostPoolName = (Read-FunctionAppSetting HostPoolName),
        [Parameter()]
        [int] $TargetSessionHostCount = (Read-FunctionAppSetting TargetSessionHostCount),
        [Parameter()]
        [PSCustomObject] $LatestImageVersion,
        [Parameter()]
        [int] $ReplaceSessionHostOnNewImageVersionDelayDays = (Read-FunctionAppSetting ReplaceSessionHostOnNewImageVersionDelayDays),
        [Parameter()]
        [bool] $AllowImageVersionRollback = $false,
        [Parameter()]
        [bool] $EnableProgressiveScaleUp = (Read-FunctionAppSetting EnableProgressiveScaleUp -AsBoolean),
        [Parameter()]
        [int] $InitialDeploymentPercentage = (Read-FunctionAppSetting InitialDeploymentPercentage),
        [Parameter()]
        [int] $ScaleUpIncrementPercentage = (Read-FunctionAppSetting ScaleUpIncrementPercentage),
        [Parameter()]
        [int] $MaxDeploymentBatchSize = $(
            $setting = Read-FunctionAppSetting MaxDeploymentBatchSize
            if ([string]::IsNullOrEmpty($setting)) { 100 } else { $setting }
        ),
        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int] $ImageReplicaDeploymentLimit = [int]::MaxValue,
        [Parameter()]
        [int] $SuccessfulRunsBeforeScaleUp = (Read-FunctionAppSetting SuccessfulRunsBeforeScaleUp),
        [Parameter()]
        [string] $ReplacementMode = (Read-FunctionAppSetting ReplacementMode),
        [Parameter()]
        [int] $DrainGracePeriodHours = (Read-FunctionAppSetting DrainGracePeriodHours),
        [Parameter()]
        [int] $MinimumCapacityPercentage = $(
            $setting = Read-FunctionAppSetting MinimumCapacityPercentage
            if ([string]::IsNullOrEmpty($setting)) { 50 } else { $setting }
        ),
        [Parameter()]
        [int] $MaxDeletionsPerCycle = $(
            $setting = Read-FunctionAppSetting MaxDeletionsPerCycle
            if ([string]::IsNullOrEmpty($setting)) { 50 } else { $setting }
        ),
        [Parameter()]
        [int] $MaintenanceMaxVmsRemoved = 1,
        [Parameter()]
        [bool] $MaintenanceAllowFullPoolOutage = $false,
        [Parameter()]
        [PSCustomObject] $ScalingPlanTarget = $null,
        [Parameter()]
        [switch] $ReadOnly,
        [Parameter()]
        [string] $GraphToken,
        [Parameter()]
        [bool] $RemoveEntraDevice = (Read-FunctionAppSetting RemoveEntraDevice -AsBoolean),
        [Parameter()]
        [bool] $RemoveIntuneDevice = (Read-FunctionAppSetting RemoveIntuneDevice -AsBoolean),
        [Parameter()]
        [string] $HostPoolSubscriptionId = (Read-FunctionAppSetting HostPoolSubscriptionId),
        [Parameter()]
        [string] $HostPoolResourceGroupName = (Read-FunctionAppSetting HostPoolResourceGroupName),
        [Parameter()]
        [string] $ResourceManagerUri = (Get-ResourceManagerUri)
    )
    
    $isDeleteBeforeDeployMode = $ReplacementMode -in @('DeleteFirst', 'MaintenanceWindow')
    Write-LogEntry -Message "We have $($SessionHosts.Count) session hosts (included in Automation)" -Level Trace
    
    $continuation = if (Get-Command Get-ShrWorkerState -ErrorAction SilentlyContinue) { Get-ShrWorkerState }
    if ($continuation -and $TargetSessionHostCount -eq 0) {
        if ($continuation.TargetCount -gt 0) {
            $TargetSessionHostCount = [int]$continuation.TargetCount
        }
        elseif ($continuation.ConfigurationTargetCount -gt 0) {
            $TargetSessionHostCount = [int]$continuation.ConfigurationTargetCount
        }
    }
    $captureOperationTarget = $continuation -and
        $continuation.ContainsKey('ConfigurationTargetCount') -and
        [int]$continuation.ConfigurationTargetCount -eq 0 -and
        $null -eq $continuation.BatchHostNames -and
        -not ($continuation.TargetCount -gt 0)

    # Auto-detect target count if not specified (TargetSessionHostCount = 0)
    if ($TargetSessionHostCount -eq 0) {
        # Get deployment state to check for stored target
        try {
            $deploymentState = Get-DeploymentState -HostPoolName $HostPoolName -ReadOnly:$ReadOnly
            
            if ($deploymentState.TargetSessionHostCount -gt 0 -and -not $captureOperationTarget) {
                # Use previously stored target from ongoing replacement cycle
                $TargetSessionHostCount = $deploymentState.TargetSessionHostCount
                Write-LogEntry -Message "Auto-detect mode: Using stored target count of $TargetSessionHostCount from current replacement cycle" -Level Trace
            } else {
                $pendingHostNames = @()
                if ($deploymentState.PendingHostMappings -and $deploymentState.PendingHostMappings -ne '{}') {
                    $pendingMappings = $deploymentState.PendingHostMappings | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                    $pendingHostNames = @($pendingMappings.Keys)
                }

                $registeredHostNames = @($SessionHosts | Where-Object { -not $_.IsUnavailable } | ForEach-Object { $_.SessionHostName })
                $unresolvedPendingCount = @($pendingHostNames | Where-Object { $_ -notin $registeredHostNames }).Count
                $TargetSessionHostCount = $registeredHostNames.Count + $unresolvedPendingCount
                if ($TargetSessionHostCount -le 0) {
                    throw "Auto-detect mode cannot establish a positive target from an empty host pool"
                }

                # First run of a new replacement cycle - store current and recoverable count as target
                $deploymentState.TargetSessionHostCount = $TargetSessionHostCount
                if (-not $ReadOnly) {
                    Save-DeploymentState -DeploymentState $deploymentState -HostPoolName $HostPoolName -RequireSuccess
                    if ($captureOperationTarget) { $continuation.TargetCount = $TargetSessionHostCount }
                }
                Write-LogEntry -Message "Auto-detect mode: Detected target of $TargetSessionHostCount session hosts, including $unresolvedPendingCount unresolved recovery host(s); read-only assessment: $ReadOnly"
            }
        }
        catch {
            Write-LogEntry -Message "Auto-detect mode cannot safely establish or persist the replacement target: $_" -Level Error
            throw
        }
    }
    
    # Determine which session hosts need replacement based on image version
    [array] $sessionHostsOldVersion = @()
    
    $latestImageAge = (New-TimeSpan -Start $LatestImageVersion.Date -End (Get-Date -AsUTC)).TotalDays
    Write-LogEntry -Message "Latest Image $($LatestImageVersion.Version) is $latestImageAge days old." -Level Trace
    if ($latestImageAge -ge $ReplaceSessionHostOnNewImageVersionDelayDays) {
            Write-LogEntry -Message "Latest Image age is older than (or equal) New Image Delay value $ReplaceSessionHostOnNewImageVersionDelayDays" -Level Trace
            
            # Log each session host's image version for debugging
            foreach ($sh in $sessionHosts) {
                Write-LogEntry -Message "Session host $($sh.SessionHostName) has image version: $($sh.ImageVersion)" -Level Trace
            }
            
            # Compare versions with rollback protection
            [array] $sessionHostsOldVersion = @()
            foreach ($sh in $sessionHosts) {
                # Skip version comparison for hosts without image version (unavailable/deleted VMs)
                if ([string]::IsNullOrEmpty($sh.ImageVersion)) {
                    Write-LogEntry -Message "Session host $($sh.SessionHostName) has no image version (likely unavailable) - skipping version comparison" -Level Trace
                    continue
                }
                
                if ($sh.ImageVersion -ne $LatestImageVersion.Version) {
                    # Check if image definition has changed
                    $imageDefinitionChanged = $false
                    if ($sh.ImageDefinition -and $LatestImageVersion.Definition) {
                        $imageDefinitionChanged = ($sh.ImageDefinition -ne $LatestImageVersion.Definition)
                        if ($imageDefinitionChanged) {
                            Write-LogEntry -Message "Session host $($sh.SessionHostName) has different image definition - VM: '$($sh.ImageDefinition)', Latest: '$($LatestImageVersion.Definition)'" -Level Trace
                        }
                    }
                    
                    if ($imageDefinitionChanged) {
                        # Image definition changed - this is a legitimate upgrade, not a rollback
                        $sessionHostsOldVersion += $sh
                    }
                    else {
                        # Same image definition, different version - check for rollback
                        $versionComparison = Compare-ImageVersion -Version1 $sh.ImageVersion -Version2 $LatestImageVersion.Version
                        
                        if ($versionComparison -lt 0) {
                            # VM version is older than latest - safe to replace
                            $sessionHostsOldVersion += $sh
                        }
                        elseif ($versionComparison -gt 0) {
                            # VM version is NEWER than "latest" - potential rollback scenario
                            if ($AllowImageVersionRollback) {
                                Write-LogEntry -Message "Session host $($sh.SessionHostName) has NEWER version '$($sh.ImageVersion)' than latest '$($LatestImageVersion.Version)' - will replace (AllowImageVersionRollback=true)" -Level Warning
                                $sessionHostsOldVersion += $sh
                            }
                            else {
                                Write-LogEntry -Message "Session host $($sh.SessionHostName) has NEWER version '$($sh.ImageVersion)' than latest '$($LatestImageVersion.Version)' - skipping replacement (AllowImageVersionRollback=false)" -Level Warning
                            }
                        }
                        else {
                            # Versions are functionally equal but string representation differs (shouldn't happen)
                        }
                    }
                }
            }
            
            Write-LogEntry -Message "Found $($sessionHostsOldVersion.Count) session hosts to replace due to image version. $($($sessionHostsOldVersion.SessionHostName) -Join ',')" -Level Trace
    }
    else {
        Write-LogEntry -Message "Latest Image age is less than New Image Delay value $ReplaceSessionHostOnNewImageVersionDelayDays - no session hosts will be replaced based on image version" -Level Trace
    }

    # Detect and handle unavailable session hosts (VMs deleted but host pool registration remains)
    $unavailableHosts = $SessionHosts | Where-Object { $_.IsUnavailable -eq $true }
    if ($unavailableHosts.Count -gt 0) {
        $unavailableHostNames = $unavailableHosts.SessionHostName -join ','
        Write-LogEntry -Message "CRITICAL: Detected $($unavailableHosts.Count) unavailable session hosts (VMs deleted): $unavailableHostNames" -Level Error
        Write-LogEntry -Message "Missing hosts require verified predeployment cleanup; planning will not remove identities or registrations." -Level Warning
    }
    
    [array] $sessionHostsToReplace = $sessionHostsOldVersion | Select-Object -Property * -Unique
    $totalFleetHostsToReplace = $sessionHostsToReplace.Count
    if ($continuation -and $null -ne $continuation.BatchHostNames) {
        if (-not (($ReplacementMode -eq 'SideBySide' -or $continuation.AwaitingImageBatch) -and $continuation.NextBatchAuthorized)) {
            $sessionHostsToReplace = @($sessionHostsToReplace | Where-Object {
                $_.SessionHostName -in $continuation.BatchHostNames
            })
            $TargetSessionHostCount = $continuation.TargetCount
        }
    }

    # Up-to-date hosts = not needing replacement AND not shutdown (shutdown VMs are deallocated and unavailable) AND not unavailable (VM deleted)
    $goodSessionHosts = $SessionHosts | Where-Object { 
        $_.SessionHostName -notin $sessionHostsToReplace.SessionHostName -and 
        -not $_.ShutdownTimestamp -and
        -not $_.IsUnavailable
    }
    
    # Count shutdown hosts for logging
    $shutdownHostsCount = ($SessionHosts | Where-Object { $_.ShutdownTimestamp }).Count
    if ($shutdownHostsCount -gt 0) {
        $shutdownHostNames = ($SessionHosts | Where-Object { $_.ShutdownTimestamp }).SessionHostName -join ','
        Write-LogEntry -Message "Excluding $shutdownHostsCount shutdown session hosts from available capacity: $shutdownHostNames" -Level Debug
    }
    
    # Count running deployment VMs - handle both ARM deployments (with SessionHostNames) and state-tracked deployments (with VirtualCount)
    $runningDeploymentVMCount = 0
    $runningDeploymentVMNames = @()
    foreach ($deployment in $runningDeployments) {
        if ($deployment.SessionHostNames -and $deployment.SessionHostNames.Count -gt 0) {
            $runningDeploymentVMCount += $deployment.SessionHostNames.Count
            $runningDeploymentVMNames += $deployment.SessionHostNames
        }
        elseif ($deployment.VirtualCount) {
            # Synthetic deployment from state - use virtual count
            $runningDeploymentVMCount += $deployment.VirtualCount
        }
    }
    
    $sessionHostsCurrentTotal = ([array]$goodSessionHosts.SessionHostName + [array]$runningDeploymentVMNames) | Select-Object -Unique
    Write-LogEntry -Message "We have $($sessionHostsCurrentTotal.Count) up-to-date session hosts including $runningDeploymentVMCount session hosts being deployed" -Level Trace
    Write-LogEntry -Message "We target having $TargetSessionHostCount up-to-date session hosts" -Level Trace
    
    # Check if there are any running or recently submitted deployments - if so, skip deployment and capacity calculations
    if ($runningDeployments -and $runningDeployments.Count -gt 0) {
        Write-LogEntry -Message "Found $($runningDeployments.Count) running or recently submitted deployment(s). Will not submit new deployments until these complete." -Level Trace
        $canDeploy = 0
        # In DeleteFirst mode, deletions are aligned with deployments (1:1), so also skip deletion calculations
        $canDelete = if ($isDeleteBeforeDeployMode) { 0 } else { $SessionHosts.Count - $TargetSessionHostCount }
    }
    else {
        # In DeleteFirst mode, calculate deployments based on what needs replacement (we'll delete first to make room)
        # In SideBySide mode, calculate based on buffer space (pool can temporarily double)
        if ($isDeleteBeforeDeployMode) {
            # DeleteFirst: We can deploy as many as we need since we delete first
            # Note: Unavailable hosts are already excluded from $sessionHostsCurrentTotal, so they're 
            # automatically counted in the deficit calculation. No need to add them separately.
            $weNeedToDeploy = $TargetSessionHostCount - $sessionHostsCurrentTotal.Count
            
            if ($weNeedToDeploy -gt 0) {
                Write-LogEntry -Message "We need to deploy $weNeedToDeploy new session hosts" -Level Trace
                $canDeploy = $weNeedToDeploy
                Write-LogEntry -Message "DeleteFirst mode allows deploying $canDeploy session hosts (will delete first to make room)" -Level Trace
            }
            else {
                $canDeploy = 0
                Write-LogEntry -Message "We have enough up-to-date session hosts." -Level Trace
            }
        }
        else {
            # SideBySide: Use buffer to allow pool to double
            # Note: Unavailable hosts are already excluded from $sessionHostsCurrentTotal.Count,
            # so they will naturally be counted as needing replacement without special handling
            $effectiveBuffer = $TargetSessionHostCount
            Write-LogEntry -Message "Automatic buffer: $effectiveBuffer session hosts (allows pool to double during rolling updates)" -Level Trace
            
            $canDeployUpTo = $TargetSessionHostCount + $effectiveBuffer - $SessionHosts.count - $runningDeploymentVMCount
            
            if ($canDeployUpTo -ge 0) {
                Write-LogEntry -Message "We can deploy up to $canDeployUpTo session hosts" -Level Trace
                $weNeedToDeploy = $TargetSessionHostCount - $sessionHostsCurrentTotal.Count
                
                if ($weNeedToDeploy -gt 0) {
                    Write-LogEntry -Message "We need to deploy $weNeedToDeploy new session hosts" -Level Trace
                    $canDeploy = if ($weNeedToDeploy -gt $canDeployUpTo) { $canDeployUpTo } else { $weNeedToDeploy }
                    Write-LogEntry -Message "Buffer allows deploying $canDeploy session hosts" -Level Trace
                }
                else {
                    $canDeploy = 0
                    Write-LogEntry -Message "We have enough up-to-date session hosts." -Level Trace
                }
            }
            else {
                Write-LogEntry -Message "Buffer is full. We can not deploy more session hosts" -Level Trace
                $canDeploy = 0
            }
        }
            
        # Apply progressive scale-up to both modes (if enabled)
        if ($EnableProgressiveScaleUp -and $canDeploy -gt 0) {
            Write-LogEntry -Message "Progressive scale-up is enabled" -Level Trace
            $deploymentState = Get-DeploymentState -ReadOnly:$ReadOnly
            $currentPercentage = $InitialDeploymentPercentage
            
            if ($deploymentState.ConsecutiveSuccesses -ge $SuccessfulRunsBeforeScaleUp) {
                $scaleUpMultiplier = [Math]::Floor($deploymentState.ConsecutiveSuccesses / $SuccessfulRunsBeforeScaleUp)
                $currentPercentage = $InitialDeploymentPercentage + ($scaleUpMultiplier * $ScaleUpIncrementPercentage)
            }
            
            $currentPercentage = [Math]::Min($currentPercentage, 100)
            $percentageBasedCount = [Math]::Ceiling($canDeploy * ($currentPercentage / 100.0))
            $batchSizeLimit = if ($ReplacementMode -eq 'MaintenanceWindow') {
                $MaintenanceMaxVmsRemoved
            }
            elseif ($ReplacementMode -eq 'DeleteFirst') {
                $MaxDeletionsPerCycle
            }
            else {
                $MaxDeploymentBatchSize
            }
            $actualDeployCount = [Math]::Min($percentageBasedCount, $batchSizeLimit)
            $actualDeployCount = [Math]::Min($actualDeployCount, $canDeploy)
            
            Write-LogEntry -Message "Progressive scale-up: Using $currentPercentage% of $canDeploy needed = $actualDeployCount hosts (ConsecutiveSuccesses: $($deploymentState.ConsecutiveSuccesses), Max: $batchSizeLimit)"
            $canDeploy = $actualDeployCount
        }
        if ($ReplacementMode -eq 'SideBySide') {
            $canDeploy = [Math]::Min($canDeploy, $MaxDeploymentBatchSize)
        }
        $requestedDeployCount = $canDeploy
        $canDeploy = [Math]::Min($canDeploy, $ImageReplicaDeploymentLimit)
        if ($ImageReplicaDeploymentLimit -lt [int]::MaxValue) {
            Write-LogEntry -Message "IMAGE_REPLICA_BATCH | Mode: {0} | ExistingPolicyLimit: {1} | ReplicaCeiling: {2} | PlannedBatch: {3}" `
                -StringValues $ReplacementMode, $requestedDeployCount, $ImageReplicaDeploymentLimit, $canDeploy
        }
    }
        
    # Calculate deletion details (only if not already determined by running deployments check)
    if (-not ($runningDeployments -and $runningDeployments.Count -gt 0)) {
        if ($isDeleteBeforeDeployMode) {
            # DeleteFirst mode: Calculate deletions based on hosts that need replacing (not net-new)
            # When growing the pool (e.g., 8->10), we deploy net-new + replacements, but only delete replacements
            # Example: Current=8, Target=10, Need 1 replacement -> Deploy 3 (1 replacement + 2 net-new), Delete 1 (only the old one)
            
            # Calculate how many hosts to delete (only replace existing hosts, not net-new ones)
            $hostsToReplace = $sessionHostsToReplace.Count  # Hosts with old image or other issues
            
            # Only delete hosts that are being replaced, not the net-new ones
            $canDelete = [Math]::Min($canDeploy, $hostsToReplace)
            if ($ReplacementMode -eq 'MaintenanceWindow') {
                $canDelete = [Math]::Min($canDelete, $MaintenanceMaxVmsRemoved)
            }
            
        $capacityPolicy = Get-ReplacementCapacityPolicy `
            -TargetSessionHostCount $TargetSessionHostCount `
            -MinimumCapacityPercentage $MinimumCapacityPercentage `
            -ScalingPlanTarget $ScalingPlanTarget
        $effectiveMinimumCapacityPct = $capacityPolicy.EffectiveMinimumCapacityPercentage
        $capacitySource = $capacityPolicy.CapacitySource
        Write-LogEntry -Message "Replacement capacity policy: minimum online healthy hosts=$($capacityPolicy.MinimumOnlineHealthyHosts), effective percentage=$effectiveMinimumCapacityPct%, destructive freeze=$($capacityPolicy.DestructiveOperationsFrozen) [Source: $capacitySource]" -Level Trace
        
        # Safety floor: Ensure that after deletion, we maintain minimum capacity relative to target
        # The minimum is calculated as a percentage of the TARGET pool size
        # After deletion, remaining hosts must meet: RemainingTotal >= Ceiling(Target * MinPct)
        
        # Count hosts by drain status
        $availableHostsCount = ($SessionHosts | Where-Object { $_.AllowNewSession }).Count
        $drainingHostsCount = ($SessionHosts | Where-Object { -not $_.AllowNewSession }).Count
        $totalHostsCount = $SessionHosts.Count
        
        # Calculate minimum required hosts based on target (starting pool size)
        $minimumAbsoluteHosts = if ($ReplacementMode -eq 'MaintenanceWindow') {
            if ($MaintenanceAllowFullPoolOutage) { 0 } else { 1 }
        }
        else {
            $capacityPolicy.MinimumOnlineHealthyHosts
        }
        
        if ($drainingHostsCount -gt 0) {
            Write-LogEntry -Message "DeleteFirst mode: $drainingHostsCount host(s) currently draining (not accepting new sessions), $availableHostsCount available, $totalHostsCount total" -Level Trace
        }
        
        $canDelete = [Math]::Max($canDelete, 0)  # Ensure non-negative
        
        Write-LogEntry -Message "Delete-First mode: Will delete $canDelete hosts (aligned with $canDeploy deployments, available capacity: $availableHostsCount, minimum: $minimumAbsoluteHosts at $effectiveMinimumCapacityPct%, draining: $drainingHostsCount, max per cycle: $MaxDeletionsPerCycle) [Capacity source: $capacitySource]" -Level Trace
        }
        else {
            # SideBySide mode: Only delete when overpopulated (more hosts than target)
            $canDelete = [Math]::Max($SessionHosts.Count - $TargetSessionHostCount, 0)
        }
    }
    
    if ($canDelete -gt 0) {
        Write-LogEntry -Message "We need to delete $canDelete session hosts" -Level Trace
        if ($canDelete -gt $sessionHostsToReplace.Count) {
            Write-LogEntry -Message "Host pool is over populated" -Level Trace
            $goodSessionHostsToDeleteCount = $canDelete - $sessionHostsToReplace.Count
            Write-LogEntry -Message "We will delete $goodSessionHostsToDeleteCount up-to-date session hosts (pool is over-populated)" -Level Trace
            
            # Lazy load power states for up-to-date hosts being considered for deletion
            $goodHostResourceIds = $goodSessionHosts | ForEach-Object { $_.ResourceId }
            $powerStates = Get-VMPowerStates -ARMToken $ARMToken -VMResourceIds $goodHostResourceIds
            
            # Enrich up-to-date hosts with power state
            foreach ($sh in $goodSessionHosts) {
                $sh | Add-Member -NotePropertyName PoweredOff -NotePropertyValue $powerStates[$sh.ResourceId] -Force
            }
            
            # Sort by power state (prioritize powered-off VMs), then session count (idle hosts), then drain status, then name
            $selectedGoodHostsTotDelete = [array] ($goodSessionHosts | Sort-Object -Property @{Expression={-not $_.PoweredOff}; Ascending=$true}, @{Expression={$_.Sessions}; Ascending=$true}, @{Expression={$_.AllowNewSession}; Ascending=$true}, SessionHostName | Select-Object -First $goodSessionHostsToDeleteCount)
            Write-LogEntry -Message "Selected the following up-to-date session hosts to delete: $($($selectedGoodHostsTotDelete.VMName) -join ',')" -Level Trace
        }
        else {
            $selectedGoodHostsTotDelete = @()
            Write-LogEntry -Message "Host pool is not over populated" -Level Trace
        }
        
        # Lazy load power states for hosts to replace being considered for deletion
        # Filter out unavailable hosts (already deleted) before querying power state
        $sessionHostsAvailableForReplace = $sessionHostsToReplace | Where-Object { 
            -not $_.IsUnavailable
        }
        
        if ($sessionHostsAvailableForReplace.Count -lt $sessionHostsToReplace.Count) {
            $unavailableCount = $sessionHostsToReplace.Count - $sessionHostsAvailableForReplace.Count
            Write-LogEntry -Message "Filtered out $unavailableCount unavailable host(s) from deletion candidates (VMs already deleted)" -Level Warning
        }
        
        $replaceHostResourceIds = $sessionHostsAvailableForReplace | ForEach-Object { $_.ResourceId }
        Write-LogEntry -Message "Querying power state for $($replaceHostResourceIds.Count) replacement candidate(s): $($sessionHostsAvailableForReplace.VMName -join ',')" -Level Trace
        $powerStates = Get-VMPowerStates -ARMToken $ARMToken -VMResourceIds $replaceHostResourceIds
        
        # Enrich hosts to replace with power state
        foreach ($sh in $sessionHostsAvailableForReplace) {
            $sh | Add-Member -NotePropertyName PoweredOff -NotePropertyValue $powerStates[$sh.ResourceId] -Force
        }
        
        # Log power state results for visibility
        $poweredOffHosts = $sessionHostsAvailableForReplace | Where-Object { $_.PoweredOff }
        if ($poweredOffHosts) {
            Write-LogEntry -Message "Found $($poweredOffHosts.Count) powered-off host(s) among replacement candidates: $($poweredOffHosts.VMName -join ',')" -Level Trace
        }
        
        # Prioritize hosts for deletion: powered-off first, then idle, then draining, then fewest sessions
        # This ensures VMs that are already powered off are replaced before active ones
        $sortedHostsToReplace = $sessionHostsAvailableForReplace | Sort-Object -Property @{Expression={-not $_.PoweredOff}; Ascending=$true}, @{Expression={$_.Sessions}; Ascending=$true}, @{Expression={$_.AllowNewSession}; Ascending=$true}, SessionHostName
        $orderedDeletionCandidates = @($sortedHostsToReplace) + @($selectedGoodHostsTotDelete)
        $sessionHostsPendingDelete = $orderedDeletionCandidates | Select-Object -First $canDelete

        if ($isDeleteBeforeDeployMode) {
            $onlineHealthyHostsCount = @($SessionHosts | Where-Object {
                $failedHealthChecks = @($_.SessionHostHealthCheckResults | Where-Object {
                    $_.healthCheckResult -eq 'HealthCheckFailed'
                })
                $_.Status -eq 'Available' -and
                    $_.AllowNewSession -and
                    -not $_.IsUnavailable -and
                    $failedHealthChecks.Count -eq 0
            }).Count
            $maximumOnlineHealthyDeletions = [Math]::Max(0, $onlineHealthyHostsCount - $minimumAbsoluteHosts)
            $onlineHealthyDeletions = 0
            $capacitySafeCandidates = @()

            foreach ($candidate in $orderedDeletionCandidates) {
                if ($capacitySafeCandidates.Count -ge $canDelete) {
                    break
                }

                $failedHealthChecks = @($candidate.SessionHostHealthCheckResults | Where-Object {
                    $_.healthCheckResult -eq 'HealthCheckFailed'
                })
                $isOnlineHealthy = $candidate.Status -eq 'Available' -and
                    $candidate.AllowNewSession -and
                    -not $candidate.IsUnavailable -and
                    -not $candidate.PoweredOff -and
                    $failedHealthChecks.Count -eq 0

                if ($isOnlineHealthy -and $onlineHealthyDeletions -ge $maximumOnlineHealthyDeletions) {
                    continue
                }

                $capacitySafeCandidates += $candidate
                if ($isOnlineHealthy) {
                    $onlineHealthyDeletions++
                }
            }

            if ($capacitySafeCandidates.Count -lt $canDelete) {
                Write-LogEntry -Message "DeleteFirst mode: Online healthy capacity floor limited deletions from $canDelete to $($capacitySafeCandidates.Count). Current online healthy: $onlineHealthyHostsCount, required after deletion: $minimumAbsoluteHosts at $effectiveMinimumCapacityPct% [Source: $capacitySource]" -Level Warning
            }

            $sessionHostsPendingDelete = $capacitySafeCandidates
            $canDelete = $sessionHostsPendingDelete.Count
        }
        
        # In SideBySide mode, apply progressive scale-up to deletions
        # In DeleteFirst mode, skip this - deletions are already controlled by deployment progressive scale-up (they're aligned 1:1)
        if ($ReplacementMode -ne 'DeleteFirst' -and $EnableProgressiveScaleUp -and $sessionHostsPendingDelete.Count -gt 0) {
            Write-LogEntry -Message "Progressive scale-up is enabled for deletions" -Level Trace
            $deploymentState = Get-DeploymentState -ReadOnly:$ReadOnly
            $currentPercentage = $InitialDeploymentPercentage
            
            if ($deploymentState.ConsecutiveSuccesses -ge $SuccessfulRunsBeforeScaleUp) {
                $scaleUpMultiplier = [Math]::Floor($deploymentState.ConsecutiveSuccesses / $SuccessfulRunsBeforeScaleUp)
                $currentPercentage = $InitialDeploymentPercentage + ($scaleUpMultiplier * $ScaleUpIncrementPercentage)
            }
            
            $currentPercentage = [Math]::Min($currentPercentage, 100)
            $percentageBasedCount = [Math]::Ceiling($sessionHostsPendingDelete.Count * ($currentPercentage / 100.0))
            $batchSizeLimit = $MaxDeploymentBatchSize
            $actualDeleteCount = [Math]::Min($percentageBasedCount, $batchSizeLimit)
            $actualDeleteCount = [Math]::Min($actualDeleteCount, $sessionHostsPendingDelete.Count)
            
            Write-LogEntry -Message "Progressive scale-up for deletions: Using $currentPercentage% of $($sessionHostsPendingDelete.Count) pending = $actualDeleteCount hosts (ConsecutiveSuccesses: $($deploymentState.ConsecutiveSuccesses), Max: $batchSizeLimit)"
            $sessionHostsPendingDelete = $sessionHostsPendingDelete | Select-Object -First $actualDeleteCount
        }
        
        if ($enableShutdownRetention) {
            Write-LogEntry -Message "The following session hosts will be shut down for $shutdownRetentionDays day(s) before deletion: $($($SessionHostsPendingDelete.SessionHostName) -join ',')" -Level Trace
        }
        else {
            Write-LogEntry -Message "The following session hosts are pending deletion: $($($SessionHostsPendingDelete.SessionHostName) -join ',')" -Level Trace
        }
    }
    elseif ($sessionHostsToReplace.Count -gt 0) {
        Write-LogEntry -Message "$($sessionHostsToReplace.Count) session host(s) still require replacement, but none can be removed this cycle until replacement capacity is available." -Level Trace
    }
    else {
        Write-LogEntry -Message "We do not need to delete any session hosts" -Level Trace
    }
    
    # Auto-detect mode: Clear stored target when replacement cycle is complete
    $configuredTarget = Read-FunctionAppSetting TargetSessionHostCount
    if (-not $ReadOnly -and $configuredTarget -eq 0 -and $canDeploy -eq 0 -and $unavailableHosts.Count -eq 0 -and $totalFleetHostsToReplace -eq 0 -and $sessionHostsPendingDelete.Count -eq 0) {
        # All hosts are up to date and nothing pending - clear stored target for next cycle
        try {
            $deploymentState = Get-DeploymentState -HostPoolName $HostPoolName
            if ($deploymentState.TargetSessionHostCount -gt 0) {
                Write-LogEntry -Message "Auto-detect mode: All session hosts are up to date - clearing stored target count for next replacement cycle"
                $deploymentState.TargetSessionHostCount = 0
                Save-DeploymentState -DeploymentState $deploymentState -HostPoolName $HostPoolName
            }
        }
        catch {
            Write-LogEntry -Message "Auto-detect mode: Unable to clear stored target count - will retry on next run. Error: $_" -Level Warning
        }
    }

    return [PSCustomObject]@{
        PossibleDeploymentsCount       = $canDeploy
        PossibleSessionHostDeleteCount = $canDelete
        SessionHostsPendingDelete      = $sessionHostsPendingDelete
        ExistingSessionHostNames       = (@($SessionHosts | Where-Object { -not $_.IsUnavailable } | ForEach-Object { $_.SessionHostName }) + [array]$runningDeploymentVMNames) | Select-Object -Unique
        TargetSessionHostCount         = $TargetSessionHostCount
        TotalSessionHostsToReplace     = $sessionHostsToReplace.Count
        ReplacementCandidates         = @($sessionHostsToReplace | Sort-Object AllowNewSession, Sessions, SessionHostName)
        TotalFleetSessionHostsToReplace = $totalFleetHostsToReplace
    }
}

function Get-SessionHostDeletionSafety {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string] $ARMToken,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [array] $SessionHosts,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [array] $DeletionCandidates,
        [Parameter(Mandatory = $true)]
        [int] $TargetSessionHostCount,
        [Parameter(Mandatory = $true)]
        [int] $MinimumCapacityPercentage,
        [Parameter(Mandatory = $true)]
        [ValidateSet('DeleteFirst', 'SideBySide', 'MaintenanceWindow')]
        [string] $ReplacementMode,
        [Parameter()]
        $ScalingPlanTarget,
        [Parameter()]
        [bool] $MaintenanceAllowFullPoolOutage = $false
    )

    $capacityPolicy = Get-ReplacementCapacityPolicy `
        -TargetSessionHostCount $TargetSessionHostCount `
        -MinimumCapacityPercentage $MinimumCapacityPercentage `
        -ScalingPlanTarget $ScalingPlanTarget

    if ($ReplacementMode -eq 'DeleteFirst' -and $capacityPolicy.DestructiveOperationsFrozen) {
        return [PSCustomObject]@{
            SafeCandidates = @()
            OnlineHealthyHosts = 0
            MinimumOnlineHealthyHosts = $capacityPolicy.MinimumOnlineHealthyHosts
            DestructiveOperationsFrozen = $true
            Reason = "Destructive replacement is frozen during $($ScalingPlanTarget.Phase)"
        }
    }

    if ($ReplacementMode -eq 'DeleteFirst' -and $TargetSessionHostCount -le 1) {
        return [PSCustomObject]@{
            SafeCandidates = @()
            OnlineHealthyHosts = 0
            MinimumOnlineHealthyHosts = 1
            DestructiveOperationsFrozen = $false
            Reason = 'DeleteFirst exact-name replacement is blocked for a single-host target'
        }
    }

    $powerStates = Get-VMPowerStates -ARMToken $ARMToken -VMResourceIds @($SessionHosts.ResourceId)
    $onlineHealthyHostNames = @($SessionHosts | Where-Object {
        $failedHealthChecks = @($_.SessionHostHealthCheckResults | Where-Object {
            $_.healthCheckResult -eq 'HealthCheckFailed'
        })
        $_.Status -eq 'Available' -and
            $_.AllowNewSession -and
            -not $_.IsUnavailable -and
            -not $powerStates[$_.ResourceId] -and
            $failedHealthChecks.Count -eq 0
    } | ForEach-Object { $_.SessionHostName })

    $minimumOnlineHealthyHosts = if ($ReplacementMode -eq 'SideBySide' -and
        $ScalingPlanTarget -and
        $ScalingPlanTarget.Source -eq 'ScalingPlan' -and
        $null -ne $ScalingPlanTarget.CapacityPercentage) {
        if ($TargetSessionHostCount -gt 0) {
            [Math]::Min(
                $TargetSessionHostCount,
                [Math]::Max(
                    1,
                    [Math]::Ceiling(
                        $TargetSessionHostCount * ([int]$ScalingPlanTarget.CapacityPercentage / 100.0)
                    )
                )
            )
        }
        else {
            0
        }
    }
    elseif ($ReplacementMode -eq 'SideBySide') {
        if ($TargetSessionHostCount -gt 0) { 1 } else { 0 }
    }
    elseif ($ReplacementMode -eq 'MaintenanceWindow') {
        if ($MaintenanceAllowFullPoolOutage) { 0 } else { 1 }
    }
    else {
        $capacityPolicy.MinimumOnlineHealthyHosts
    }

    $maximumOnlineHealthyDeletions = [Math]::Max(0, $onlineHealthyHostNames.Count - $minimumOnlineHealthyHosts)
    $onlineHealthyDeletions = 0
    $safeCandidates = @()

    foreach ($candidate in $DeletionCandidates) {
        $currentHost = $SessionHosts | Where-Object {
            $_.SessionHostName -eq $candidate.SessionHostName
        } | Select-Object -First 1
        if (-not $currentHost) {
            Write-LogEntry -Message "Final safety check skipped stale deletion candidate $($candidate.SessionHostName)" -Level Warning
            continue
        }

        $isOnlineHealthy = $currentHost.SessionHostName -in $onlineHealthyHostNames
        if ($isOnlineHealthy -and $onlineHealthyDeletions -ge $maximumOnlineHealthyDeletions) {
            continue
        }

        $safeCandidates += $currentHost
        if ($isOnlineHealthy) {
            $onlineHealthyDeletions++
        }
    }

    $reason = if ($safeCandidates.Count -eq $DeletionCandidates.Count) {
        'All deletion candidates passed the final capacity check'
    }
    else {
        "Final capacity check reduced deletion candidates from $($DeletionCandidates.Count) to $($safeCandidates.Count)"
    }

    return [PSCustomObject]@{
        SafeCandidates = @($safeCandidates)
        OnlineHealthyHosts = $onlineHealthyHostNames.Count
        MinimumOnlineHealthyHosts = $minimumOnlineHealthyHosts
        DestructiveOperationsFrozen = $false
        Reason = $reason
    }
}

function Get-SessionHosts {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string] $ARMToken,
        [Parameter()]
        [array] $CachedVMs,
        [Parameter()]
        [string] $ResourceManagerUri = (Get-ResourceManagerUri),
        [Parameter()]
        [string] $HostPoolSubscriptionId = (Read-FunctionAppSetting HostPoolSubscriptionId),
        [Parameter()]
        [string] $ResourceGroupName = (Read-FunctionAppSetting HostPoolResourceGroupName),
        [Parameter()]
        [string] $HostPoolName = (Read-FunctionAppSetting HostPoolName),
        [Parameter()]
        [string] $TagIncludeInAutomation = (Read-FunctionAppSetting Tag_IncludeInAutomation),
        [Parameter()]
        [string] $TagDeployTimestamp = (Read-FunctionAppSetting Tag_DeployTimestamp),
        [Parameter()]
        [string] $TagPendingDrainTimeStamp = (Read-FunctionAppSetting Tag_PendingDrainTimestamp),
        [Parameter()]
        [string] $TagShutdownTimestamp = (Read-FunctionAppSetting Tag_ShutdownTimestamp),
        [Parameter()]
        [string] $TagScalingPlanExclusionTag = (Read-FunctionAppSetting Tag_ScalingPlanExclusionTag),
        [Parameter()]
        [switch] $FixSessionHostTags = (Read-FunctionAppSetting FixSessionHostTags -AsBoolean),
        [Parameter()]
        [bool] $IncludePreExistingSessionHosts = (Read-FunctionAppSetting IncludePreExistingSessionHosts -AsBoolean)
    )
    
    Write-LogEntry -Message "Getting current session hosts in host pool $HostPoolName" -Level Trace
    $Uri = "$ResourceManagerUri/subscriptions/$HostPoolSubscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.DesktopVirtualization/hostPools/$HostPoolName/sessionHosts?api-version=2024-04-03"
    $sessionHostsResponse = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $Uri -RequireCollection
    
    # Extract properties from nested structure
    $sessionHosts = $sessionHostsResponse | ForEach-Object {
        [PSCustomObject]@{
            Name                          = $_.name
            ResourceId                    = $_.properties.resourceId
            Sessions                      = $_.properties.sessions
            AllowNewSession               = $_.properties.allowNewSession
            Status                        = $_.properties.status
            LastHeartBeat                 = $_.properties.lastHeartBeat
            StatusTimestamp               = $_.properties.statusTimestamp
            SessionHostHealthCheckResults = $_.properties.sessionHostHealthCheckResults
        }
    }
    
    $result = foreach ($sh in $sessionHosts) {
        if ([string]::IsNullOrWhiteSpace($sh.ResourceId)) { throw "AVD registration '$($sh.Name)' has no VM resource ID." }
        # Look up VM from cache by resource ID
        $vmResponse = $null
        if ($CachedVMs -and $CachedVMs.Count -gt 0) {
            $vmResponse = $CachedVMs | Where-Object { $_.id -eq $sh.ResourceId } | Select-Object -First 1
            if ($vmResponse) {
                Write-LogEntry -Message "Using cached VM data for $($sh.Name)" -Level Trace
            }
        }
        
        # Fall back to individual query if not in cache (without instanceView - we'll get power state lazily if needed)
        if (-not $vmResponse) {
            $vmAbsent = $false
            Write-LogEntry -Message "VM not found in cache, querying individually: $($sh.ResourceId)" -Level Trace
            $Uri = "$ResourceManagerUri$($sh.ResourceId)?api-version=2024-07-01"
            try {
                $vmResponse = Invoke-AzureRestMethod -ARMToken $ARMToken -Method Get -Uri $Uri
            }
            catch {
                if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) {
                    $vmResponse = $null
                    $vmAbsent = $true
                }
                else {
                    Write-LogEntry -Message "Unable to determine VM existence for $($sh.ResourceId): $($_.Exception.Message)" -Level Error
                    throw
                }
            }
            if ($vmResponse.error) {
                if ($vmResponse.error.code -eq 'ResourceNotFound') { $vmResponse = $null; $vmAbsent = $true }
                else { throw "VM lookup failed for '$($sh.ResourceId)': $($vmResponse.error.code)" }
            }
            if ($null -eq $vmResponse -and -not $vmAbsent -and -not (Test-ReplacerResourceAbsent -ARMToken $ARMToken -ResourceId $sh.ResourceId)) {
                throw "Unable to establish VM absence for '$($sh.ResourceId)'."
            }
        }
        
        # Check if VM exists (will be null if deleted but host pool registration remains)
        if (-not $vmResponse) {
            # Ghost host - registered in host pool but VM deleted
            $fqdn = $sh.Name -replace ".+\/(.+)", '$1'
            $sessionHostName = $fqdn -replace '\..*$', ''
            Write-LogEntry -Message "Detected unavailable session host (VM deleted): $sessionHostName (Status=$($sh.Status))" -Level Warning
            
            # Return minimal object marking this as unavailable
            [PSCustomObject]@{
                VMName              = $null
                SessionHostName     = $sessionHostName
                FQDN                = $fqdn
                DeployTimestamp     = $null
                IncludeInAutomation = $true
                PendingDrainTimeStamp = $null
                ShutdownTimestamp   = $null
                ImageVersion        = $null
                ImageDefinition     = $null
                Tags                = @{}
                HostId              = $null
                HostGroupId         = $null
                Zones               = $null
                Name                = $sh.Name
                ResourceId          = $sh.ResourceId
                Sessions            = $sh.Sessions
                AllowNewSession     = $sh.AllowNewSession
                Status              = $sh.Status
                IsUnavailable       = $true
            }
            continue
        }
        
        # Extract properties from nested structure
        $vm = [PSCustomObject]@{
            Name           = $vmResponse.name
            TimeCreated    = $vmResponse.properties.timeCreated
            StorageProfile = $vmResponse.properties.storageProfile
            HostId         = $vmResponse.properties.host.id
            HostGroupId    = $vmResponse.properties.hostGroup.id
            Zones          = $vmResponse.zones
        }
        
        # Extract image version and definition - handle both ExactVersion (specific version) and id (image definition reference)
        $vmImageVersion = $null
        $vmImageDefinition = $null
        
        if ($vm.StorageProfile.ImageReference.id) {
            # Gallery image reference (either specific version or definition for "latest")
            $imageRef = $vm.StorageProfile.ImageReference.id
            
            # Extract the image definition path (without version)
            if ($imageRef -match '^(?<definition>.+)/versions/[^/]+$') {
                $vmImageDefinition = $Matches['definition']
            }
            elseif ($imageRef -match '^(?<definition>/subscriptions/.+/images/[^/]+)$') {
                $vmImageDefinition = $Matches['definition']
            }
            
            # Get version - prefer ExactVersion if available, otherwise extract from id
            if ($vm.StorageProfile.ImageReference.ExactVersion) {
                $vmImageVersion = $vm.StorageProfile.ImageReference.ExactVersion
            }
            elseif ($imageRef -match '/versions/(?<version>[^/]+)$') {
                $vmImageVersion = $Matches['version']
            }
        }
        elseif ($vm.StorageProfile.ImageReference.publisher) {
            $vmImageVersion = $vm.StorageProfile.ImageReference.ExactVersion
            $vmImageDefinition = "marketplace:$($vm.StorageProfile.ImageReference.publisher)/$($vm.StorageProfile.ImageReference.offer)/$($vm.StorageProfile.ImageReference.sku)"
        }
        else {
            Write-LogEntry -Message "Unable to determine VM image version from StorageProfile" -Level Warning
        }
        
        # Power state will be queried lazily only for deletion candidates to optimize performance
        # This avoids querying instanceView for all VMs when most are not being considered for deletion
        
        # Extract tags directly from VM response (no separate API call needed)
        $vmTags = @{}
        if ($vmResponse.tags) {
            $vmResponse.tags.PSObject.Properties | ForEach-Object {
                $vmTags[$_.Name] = $_.Value
            }
        }
        
        $vmDeployTimeStamp = $vmTags[$TagDeployTimestamp]
        
        try {
            $vmDeployTimeStamp = [DateTime]::Parse($vmDeployTimeStamp)
        }
        catch {
            $value = if ($null -eq $vmDeployTimeStamp) { 'null' } else { $vmDeployTimeStamp }
            Write-LogEntry -Message "VM tag $TagDeployTimestamp with value $value is not a valid date" -Level Trace
            if ($FixSessionHostTags) {
                $tagsUri = "$ResourceManagerUri$($sh.ResourceId)/providers/Microsoft.Resources/tags/default?api-version=2021-04-01"
                $Body = @{
                    properties = @{
                        tags = @{ $TagDeployTimestamp = $vm.TimeCreated.ToString('o') }
                    }
                    operation  = 'Merge'
                }
                Invoke-AzureRestMethod -ARMToken $ARMToken -Body ($Body | ConvertTo-Json -Depth 10) -Method PATCH -Uri $tagsUri | Out-Null
            }
            $vmDeployTimeStamp = $vm.TimeCreated
        }
        
        $vmIncludeInAutomation = $vmTags[$TagIncludeInAutomation]
        if ($vmIncludeInAutomation -eq "True") {
            $vmIncludeInAutomation = $true
        }
        elseif ($vmIncludeInAutomation -eq "False") {
            $vmIncludeInAutomation = $false
        }
        else {
            $value = if ($null -eq $vmIncludeInAutomation) { 'null' } else { $vmIncludeInAutomation }
            Write-LogEntry -Message "VM tag with $TagIncludeInAutomation value $value is not set to True/False" -Level Trace
            if ($FixSessionHostTags) {
                $tagsUri = "$ResourceManagerUri$($sh.ResourceId)/providers/Microsoft.Resources/tags/default?api-version=2021-04-01"
                $Body = @{
                    properties = @{
                        tags = @{ $TagIncludeInAutomation = $IncludePreExistingSessionHosts }
                    }
                    operation  = 'Merge'
                }
                $null = Invoke-AzureRestMethod -ARMToken $ARMToken -Body ($Body | ConvertTo-Json -Depth 10) -Method PATCH -Uri $tagsUri
            }
            $vmIncludeInAutomation = $IncludePreExistingSessionHosts
        }
        
        # Scaling exclusions are reconciled only for selected retirement hosts or new deployments.
        
        # Get drain timestamp tag
        $vmPendingDrainTimeStamp = $vmTags[$TagPendingDrainTimeStamp]
        if ($null -ne $vmPendingDrainTimeStamp) {
            try {
                # Parse as UTC time regardless of timezone indicator
                $vmPendingDrainTimeStamp = [DateTime]::Parse($vmPendingDrainTimeStamp, $null, [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal)
            }
            catch {
                Write-LogEntry -Message "VM tag $TagPendingDrainTimeStamp could not be parsed: '$vmPendingDrainTimeStamp'" -Level Warning
                $vmPendingDrainTimeStamp = $null
            }
        }
        
        # Get shutdown timestamp tag (for shutdown retention feature)
        $vmShutdownTimestamp = $vmTags[$TagShutdownTimestamp]
        if ($null -ne $vmShutdownTimestamp) {
            try {
                # Parse as UTC time regardless of timezone indicator
                $vmShutdownTimestamp = [DateTime]::Parse($vmShutdownTimestamp, $null, [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal)
            }
            catch {
                Write-LogEntry -Message "VM tag $TagShutdownTimestamp could not be parsed: '$vmShutdownTimestamp'" -Level Warning
                $vmShutdownTimestamp = $null
            }
        }

        $fqdn = $sh.Name -replace ".+\/(.+)", '$1'
        $sessionHostName = $fqdn -replace '\..*$', ''
        
        $hostOutput = @{
            VMName                = $vm.Name
            SessionHostName       = $sessionHostName
            FQDN                  = $fqdn
            DeployTimestamp       = $vmDeployTimeStamp
            IncludeInAutomation   = $vmIncludeInAutomation
            PendingDrainTimeStamp = $vmPendingDrainTimeStamp
            ShutdownTimestamp     = $vmShutdownTimestamp
            ImageVersion          = $vmImageVersion
            ImageDefinition       = $vmImageDefinition
            Tags                  = $vmTags
            HostId                = $vm.HostId
            HostGroupId           = $vm.HostGroupId
            Zones                 = $vm.Zones
        }
        $sh.PSObject.Properties.ForEach{ $hostOutput[$_.Name] = $_.Value }
        [PSCustomObject]$hostOutput
    }
    return $result
}

#EndRegion Session Host Planning

# Export functions
Export-ModuleMember -Function Get-SessionHostReplacementPlan, Get-SessionHosts, Get-ScalingPlanCurrentTarget, Get-SessionHostDeletionSafety
