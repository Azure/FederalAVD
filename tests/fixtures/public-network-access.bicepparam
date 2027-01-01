using './public-network-access.bicep'

// Each explicit policy covers every PE/IP/Storage-subnet combination.
var modes = ['Disabled', 'EnabledWithRestrictions', 'Enabled']

param cases = concat(map(range(0, 24), i => {
  mode: modes[i / 8]
  privateEndpoint: i % 8 >= 4
  ipRules: i % 4 >= 2
  vnetRules: i % 2 == 1
}), [
  { mode: 'EnabledWithRestrictions', functionAppMode: 'Enabled', privateEndpoint: false, ipRules: false, vnetRules: true, functionAppVnetRules: false }
  { mode: 'Enabled', functionAppMode: 'EnabledWithRestrictions', privateEndpoint: false, ipRules: false, vnetRules: false, functionAppVnetRules: true }
])
