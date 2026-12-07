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
    Set-CuiValue $State "steps('networking').storageServiceEndpointAccess.scenario" $scenario
    Set-CuiValue $State "steps('networking').enablePublicAccess" $AppPublic
    Set-CuiValue $State "steps('networking').inboundAccess.restrictPublicAccess" $RestrictedApp
    Set-CuiValue $State "steps('networking').inboundAccess.enablePrivateEndpoint" $AppPrivateEndpoint
    Set-CuiValue $State "steps('networking').enableVnetIntegration" $Integration
}
