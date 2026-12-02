function Set-ShrFormNetworking {
    param(
        [hashtable]$State,
        [ValidateSet('Disabled', 'EnabledWithRestrictions', 'Enabled')]
        [string]$StorageMode = 'Disabled',
        [bool]$AppPublic = $false,
        [bool]$AppPrivateEndpoint = $true,
        [bool]$RestrictedApp = $true,
        [bool]$Integration = $true
    )
    $scenario = switch ($StorageMode) {
        Disabled { 'Private' }
        EnabledWithRestrictions { 'Restricted' }
        Enabled { 'Public' }
    }
    Set-CuiValue $State "steps('infrastructure').storageServiceEndpointAccess.scenario" $scenario
    Set-CuiValue $State "steps('infrastructure').functionAppAccess.enablePublicAccess" $AppPublic
    Set-CuiValue $State "steps('infrastructure').functionAppAccess.restrictPublicAccess" $RestrictedApp
    Set-CuiValue $State "steps('infrastructure').inboundAccess.enablePrivateEndpoint" $AppPrivateEndpoint
    Set-CuiValue $State "steps('infrastructure').outboundAccess.enableVnetIntegration" $Integration
}
