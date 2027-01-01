metadata name = 'PaaS public network access policy'
metadata description = 'Resolves explicit public-access modes independently of private endpoints. Service-specific rules and exceptions remain caller-owned.'

@export()
@description('Explicit service-family public endpoint policy. Independent of private endpoints and allowlists.')
type servicePublicNetworkAccessMode = 'Disabled' | 'EnabledWithRestrictions' | 'Enabled'

@export()
@description('Validates subnet resource IDs and deduplicates them case-insensitively. Does not enable service endpoints or change subnets.')
func serviceEndpointSubnetIds(ids string[]) string[] => union(map(ids, id => length(split(trim(id), '/')) == 11 && startsWith(toLower(trim(id)), '/subscriptions/') && toLower(split(trim(id), '/')[?3] ?? '') == 'resourcegroups' && toLower(split(trim(id), '/')[?5] ?? '') == 'providers' && toLower(split(trim(id), '/')[?6] ?? '') == 'microsoft.network' && toLower(split(trim(id), '/')[?7] ?? '') == 'virtualnetworks' && toLower(split(trim(id), '/')[?9] ?? '') == 'subnets' && !empty(split(trim(id), '/')[?2] ?? '') && !empty(split(trim(id), '/')[?4] ?? '') && !empty(split(trim(id), '/')[?8] ?? '') && !empty(split(trim(id), '/')[?10] ?? '')
  ? toLower(trim(id))
  : fail('Service endpoint allowlists require complete Microsoft.Network/virtualNetworks/subnets resource IDs.')
), [])

// Disabled retains firewall rules but does not use their presence to enable the public endpoint.
// Enabled uses Allow even when rules remain configured. This is a network setting, not authorization.
// Trusted-service bypasses and App Service restriction lists must be handled by each service.
@export()
@description('Resolves publicNetworkAccess and firewall defaultAction without modifying configured rules or service exceptions.')
func resolveNetworkAccess(mode servicePublicNetworkAccessMode) object => {
  publicNetworkAccess: mode == 'Disabled' ? 'Disabled' : 'Enabled'
  defaultAction: mode == 'Enabled' ? 'Allow' : 'Deny'
}
