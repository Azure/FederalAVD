metadata name = 'FSLogix Azure Files orchestration'
metadata description = 'Composes FSLogix Azure Files storage and helper-based configuration.'

// Creates indexed storage accounts, SMB shares, optional private endpoints,
// administrator RBAC, and identity-dependent configuration through an existing helper.

import { servicePublicNetworkAccessMode, resolveNetworkAccess, serviceEndpointSubnetIds } from '../../networking/functions.bicep'
import { resolveFilesConfiguration } from '../../../resourceModules/storage/storageAccounts/deploy.bicep'

@description('Required. Resource ID of the storage application update identity attached to the helper VM; empty skips application manifest and consent commands.')
param appUpdateUserAssignedIdentityResourceId string

@description('Required. Resource ID of an existing Azure Files private DNS zone; empty omits the private endpoint DNS zone group.')
param filePrivateDnsZoneResourceId string
@description('Required. Client ID of the identity attached to the helper VM and authorized for storage configuration.')
param deploymentUserAssignedIdentityClientId string
@description('Required. Name of the existing deployment helper VM used to execute storage or cleanup Run Commands.')
param deploymentVirtualMachineName string
@secure()
@description('Required. Domain account password used when domain operations are selected; otherwise pass an empty string.')
param domainJoinUserPassword string
@secure()
@description('Required. Domain account UPN used when domain operations are selected; otherwise pass an empty string.')
param domainJoinUserPrincipalName string
@description('Required. DNS domain name for selected domain operations; otherwise pass an empty string.')
param domainName string
@description('Required. Key name pattern containing ## for the two-digit storage account index; used with customer-managed encryption.')
param fslogixProfileEncryptionKeyNameConv string
@description('Required. URI of the existing encryption Key Vault, including the trailing slash; used for customer-managed storage keys.')
param encryptionKeyVaultUri string
@description('Required. Resource ID of the existing identity authorized to use the storage encryption keys; unused for PlatformManaged encryption.')
param encryptionUserAssignedIdentityResourceId string
@minLength(1)
@maxLength(2)
@description('Required. Share names derived by the FSLogix parent in Profile-then-Office order.')
param fileShares string[]
@description('Optional. Resource ID of the associated AVD host pool, used for resource ownership tags.')
param hostPoolResourceId string = ''
@description('Required. Selected session-host or SMB identity mode used to choose domain, Entra, and storage configuration paths.')
param identitySolution string
@description('Optional. Enables shared-key access on Profile accounts for Azure Files backup.')
param enableProfileBackup bool = false
@description('Required. Storage encryption mode; PlatformManaged omits customer-managed key configuration.')
param keyManagementStorageAccounts string
@description('Required. Azure region for the resources deployed by this module.')
param location string
@description('Required. Resource ID of an existing Log Analytics workspace; empty omits storage and file-service diagnostics.')
param logAnalyticsWorkspaceId string
@description('Required. Distinguished name of the target organizational unit for selected domain operations; empty uses the domain default.')
param ouPath string
@description('Required. Whether to create Azure Files private endpoints. Public access is controlled separately by storagePublicNetworkAccess.')
param storagePrivateEndpoint bool
@description('Required. Private endpoint name pattern using RESOURCE, SUBRESOURCE, and VNETID substitution tokens.')
param privateEndpointNameConv string
@description('Required. Private endpoint NIC name pattern using RESOURCE, SUBRESOURCE, and VNETID substitution tokens.')
param privateEndpointNICNameConv string
@description('Required. Resource ID of the existing subnet for private endpoints; required when endpoint creation is selected.')
param storagePrivateEndpointSubnetResourceId string
@description('Required. Name of the existing helper VM resource group for storage configuration Run Commands.')
param deploymentResourceGroupName string
@description('Required. Name of the existing storage resource group in this subscription.')
param resourceGroupStorage string
@description('Required. Sharding selection forwarded to the permissions command; None disables Azure Files sharding.')
param shardingOptions string
@description('Required. Array of administrator group objects with id and name for Azure Files RBAC or NetApp/domain permissions.')
param shareAdminGroups array
@description('Required. Profile share quota in GiB.')
param profileShareSizeInGB int
@description('Required. Array of user group objects with id and name; the selected identity mode determines which field is forwarded.')
param shareUserGroups array
@description('Required. Prefix for storage account names, followed by a two-digit index starting at storageIndex.')
param profileStorageAccountNamePrefix string
@description('Required. Distinct Office account prefix; Office accounts use the same shard indices as Profile accounts.')
@minLength(3)
@maxLength(13)
param officeStorageAccountNamePrefix string
@description('Required. Office encryption-key name pattern containing ##; unused with platform-managed encryption.')
param officeEncryptionKeyNameConv string
@description('Required. Number of indexed Azure Files storage accounts to create.')
param storageCount int
@description('Required. Starting numeric index for storage account and encryption-key names.')
param storageIndex int
@description('Required. Profile Azure Files media: Standard (HDD) or Premium (SSD).')
param profileStorageTier string
@description('Optional. Office Azure Files tier; defaults to the Profile tier.')
param officeStorageTier string = profileStorageTier
@description('Optional. Office share quota in GiB; defaults to the Profile quota.')
param officeShareSizeInGB int = profileShareSizeInGB
@description('Required. Azure Files redundancy selection; ZoneRedundant selects ZRS and other values select LRS.')
param profileStorageRedundancy string
@description('Optional. Office Azure Files redundancy; defaults to the Profile redundancy.')
param officeStorageRedundancy string = profileStorageRedundancy
@allowed(['Legacy', 'ProvisionedV2'])
@description('Optional. Profile billing model; Legacy preserves existing deployments.')
param profileStorageBillingModel string = 'Legacy'
@allowed(['Legacy', 'ProvisionedV2'])
@description('Optional. Office billing model; defaults to the Profile model.')
param officeStorageBillingModel string = profileStorageBillingModel
@description('Optional. Profile v2 IOPS; zero selects the capacity-based recommendation.')
param profileProvisionedIops int = 0
@description('Optional. Profile v2 throughput in MiB/s; zero selects the capacity-based recommendation.')
param profileProvisionedThroughputMiBps int = 0
@description('Optional. Office v2 IOPS; zero selects the recommendation for Office capacity.')
param officeProvisionedIops int = 0
@description('Optional. Office v2 throughput in MiB/s; zero selects the recommendation for Office capacity.')
param officeProvisionedThroughputMiBps int = 0
@description('Required. Tag bags keyed by Azure resource type; each bag is applied to resources of that type.')
param tags object
@description('Optional. Array of permitted IP addresses or CIDR blocks for the FSLogix storage account firewall.')
param storagePermittedIPs array = []

@description('Optional. Allowed Azure Files subnet IDs with existing Microsoft.Storage or Microsoft.Storage.Global service endpoints. Does not modify subnets.')
param storageServiceEndpointSubnetResourceIds string[] = []

@description('Optional. Explicit Storage public-access policy. IP/subnet rules and AzureServices bypass remain configured in all modes.')
param storagePublicNetworkAccess servicePublicNetworkAccessMode = 'Disabled'

@description('Optional. Number of days to retain deleted file shares (1–365).')
@minValue(1)
@maxValue(365)
param softDeleteRetentionDays int = 14

var adminRoleDefinitionId = '69566ab7-960f-475b-8e7c-b3118f30c6bd' // Storage File Data Privileged Contributor
var shareContributorRoleDefinitionId = '0c867c2a-1d8c-454a-a3db-ab2ea1bdc8bb' // Storage File Data SMB Share Contributor

// Selected-group authorization is enforced by data-plane file-share RBAC for AD DS and Entra Kerberos.
// Entra Domain Services keeps the standard share permission and restricts the share-root NTFS ACL.
// With no selected groups, every identity path retains the standard Authenticated Users/Creator Owner policy.
var useShareRbac = (identitySolution == 'ActiveDirectoryDomainServices' || contains(identitySolution, 'EntraKerberos')) && !empty(shareUserGroups)

var defaultSharePermission = useShareRbac ? 'None' : 'StorageFileDataSmbShareContributor'

var privateEndpointVnetName = !empty(storagePrivateEndpointSubnetResourceId) && storagePrivateEndpoint
  ? split(storagePrivateEndpointSubnetResourceId, '/')[8]
  : ''

import { privateEndpointName } from '../../naming/internal.bicep'

resource privateEndpointVirtualNetwork 'Microsoft.Network/virtualNetworks@2024-05-01' existing = if (storagePrivateEndpoint && !empty(storagePrivateEndpointSubnetResourceId)) {
  name: privateEndpointVnetName
  scope: resourceGroup(split(storagePrivateEndpointSubnetResourceId, '/')[2], split(storagePrivateEndpointSubnetResourceId, '/')[4])
}

var smbSettingsValues = {
  versions: 'SMB3.1.1;'
  authenticationMethods: identitySolution == 'EntraId' ? 'NTLMv2;' : 'Kerberos;'
  kerberosTicketEncryption: 'AES-256;'
  channelEncryption: 'AES-128-GCM;AES-256-GCM;'
  encryptionInTransit: {
    required: true
  }
}

// One template contains both roles so scripts are not duplicated in generated ARM.
// Each role owns one share and its own capacity/performance settings. storageCount is per role:
// two shards with Office enabled create two Profile accounts and two separate Office accounts.
var storageRoles = concat(
  [
    {
      prefix: profileStorageAccountNamePrefix
      keyPattern: fslogixProfileEncryptionKeyNameConv
      sku: profileStorageTier
      configuration: resolveFilesConfiguration(profileStorageTier, profileStorageRedundancy, profileStorageBillingModel, profileShareSizeInGB, profileProvisionedIops, profileProvisionedThroughputMiBps)
      shareName: fileShares[0]
      shareSizeInGB: profileShareSizeInGB
      roleName: 'Profile'
    }
  ],
  length(fileShares) > 1
    ? [
        {
          prefix: toLower(officeStorageAccountNamePrefix) != toLower(profileStorageAccountNamePrefix)
            ? officeStorageAccountNamePrefix
            : fail('Profile and Office Azure Files storage account prefixes must differ.')
          keyPattern: keyManagementStorageAccounts == 'PlatformManaged' || toLower(officeEncryptionKeyNameConv) != toLower(fslogixProfileEncryptionKeyNameConv)
            ? officeEncryptionKeyNameConv
            : fail('Profile and Office customer-managed encryption keys must use different name patterns.')
          sku: officeStorageTier
          configuration: resolveFilesConfiguration(officeStorageTier, officeStorageRedundancy, officeStorageBillingModel, officeShareSizeInGB, officeProvisionedIops, officeProvisionedThroughputMiBps)
          shareName: fileShares[1]
          shareSizeInGB: officeShareSizeInGB
          roleName: 'Office'
        }
      ]
    : []
)

// Flatten in role-major order: all Profile shards, then all Office shards.
// Both roles reuse the same index + storageIndex suffix, pairing accounts without sharing them.
// The flattened ARM loop index is not the account suffix; outputs below rely on this ordering.
var accountConfigurations = flatten(map(
  storageRoles,
  role =>
    map(
      range(0, storageCount),
      index =>
        union(role, {
          name: '${role.prefix}${padLeft(index + storageIndex, 2, '0')}'
          keyName: replace(role.keyPattern, '##', padLeft(index + storageIndex, 2, '0'))
        })
    )
))

// Network ACLs for FSLogix storage accounts.
// AzureServices bypass is required for Azure Files backup and monitoring.
var effectivePermittedIPs = filter(storagePermittedIPs, ip => !empty(trim(ip)))
var storageSubnetIds = serviceEndpointSubnetIds(storageServiceEndpointSubnetResourceIds)
var networkAccess = resolveNetworkAccess(storagePublicNetworkAccess, storagePrivateEndpoint, !empty(effectivePermittedIPs) || !empty(storageSubnetIds))
var storageIpRules = [for ip in effectivePermittedIPs: { value: ip, action: 'Allow' }]
var storageVnetRules = [for id in storageSubnetIds: { id: id, action: 'Allow' }]
var storageNetworkAcls = {
  bypass: 'AzureServices'
  defaultAction: networkAccess.defaultAction
  ipRules: storageIpRules
  virtualNetworkRules: storageVnetRules
}

var parentResourceTags = !empty(hostPoolResourceId) ? { 'cm-resource-parent': hostPoolResourceId } : {}

// Explicit deployment names identify accounts or full role ranges, not flattened loop positions.
// Include the storage scope because the configuration deployments target a shared helper VM group.
var deploymentNameSuffix = uniqueString(resourceGroup().id, deployment().name)
var shardRange = 'shards${padLeft(storageIndex, 2, '0')}-${padLeft(storageIndex + storageCount - 1, 2, '0')}'

var graphEndpoint = environment().name == 'AzureUSGovernment'
  ? 'https://graph.microsoft.us'
  : startsWith(environment().name, 'us')
      ? 'https://graph${replace(environment().suffixes.storage, 'core', '')}'
      : 'https://graph.microsoft.com'

resource appUpdateUai 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' existing = if (!empty(appUpdateUserAssignedIdentityResourceId)) {
  name: last(split(appUpdateUserAssignedIdentityResourceId, '/'))!
  scope: resourceGroup(
    split(appUpdateUserAssignedIdentityResourceId, '/')[2],
    split(appUpdateUserAssignedIdentityResourceId, '/')[4]
  )
}

// ─── Storage Accounts ──────────────────────────────────────────────────────────
module storageAccounts '../../../resourceModules/storage/storageAccounts/deploy.bicep' = [
  for (account, i) in accountConfigurations: {
    name: 'fslogix-${toLower(account.roleName)}-${account.name}-storage-${deploymentNameSuffix}'
    params: {
      name: account.name
      location: location
      kind: account.configuration.kind
      skuName: account.configuration.skuName
      tags: union(parentResourceTags, tags[?'Microsoft.Storage/storageAccounts'] ?? {})
      allowedCopyScope: storagePrivateEndpoint ? 'PrivateLink' : 'AAD'
      allowSharedKeyAccess: identitySolution == 'EntraId' || (enableProfileBackup && account.roleName == 'Profile')
      supportsHttpsTrafficOnly: true
      minimumTlsVersion: 'TLS1_2'
      requireInfrastructureEncryption: true
      largeFileSharesState: account.configuration.largeFileSharesState
      sasExpirationPeriod: '180.00:00:00'
      networkAcls: storageNetworkAcls
      publicNetworkAccess: networkAccess.publicNetworkAccess
      azureFilesIdentityBasedAuthentication: identitySolution != 'EntraId'
        ? {
            defaultSharePermission: defaultSharePermission
            directoryServiceOptions: contains(identitySolution, 'EntraKerberos')
              ? 'AADKERB'
              : identitySolution == 'EntraDomainServices' ? 'AADDS' : 'None'
          }
        : {}
      cmkKeyUri: keyManagementStorageAccounts != 'PlatformManaged'
        ? '${encryptionKeyVaultUri}keys/${account.keyName}'
        : ''
      cmkUserAssignedIdentityResourceId: keyManagementStorageAccounts != 'PlatformManaged'
        ? encryptionUserAssignedIdentityResourceId
        : ''
      diagnosticSettings: !empty(logAnalyticsWorkspaceId) ? { workspaceId: logAnalyticsWorkspaceId } : null
    }
  }
]

// ─── File Services ─────────────────────────────────────────────────────────────
module fileServices '../../../resourceModules/storage/storageAccounts/fileServices/deploy.bicep' = [
  for (account, i) in accountConfigurations: {
    name: 'fslogix-${toLower(account.roleName)}-${account.name}-files-${deploymentNameSuffix}'
    params: {
      storageAccountName: account.name
      smbSettings: union(smbSettingsValues, { multichannel: account.sku != 'Standard' ? { enabled: true } : null })
      shareDeleteRetentionPolicyEnabled: true
      shareDeleteRetentionPolicyDays: softDeleteRetentionDays
      diagnosticSettings: !empty(logAnalyticsWorkspaceId)
        ? {
            workspaceId: logAnalyticsWorkspaceId
            logCategories: [{ category: 'StorageDelete', enabled: true }]
          }
        : null
    }
    dependsOn: [storageAccounts]
  }
]

// ─── File Shares ───────────────────────────────────────────────────────────────
module shares '../../../resourceModules/storage/storageAccounts/fileServices/shares/deploy.bicep' = [
  for (account, i) in accountConfigurations: {
    name: 'fslogix-${toLower(account.roleName)}-${account.name}-share-${deploymentNameSuffix}'
    params: {
      name: account.shareName
      shareQuota: account.shareSizeInGB
      storageAccountName: account.name
      accessTier: account.configuration.accessTier
      provisionedIops: account.configuration.provisionedIops
      provisionedThroughputMiBps: account.configuration.provisionedThroughputMiBps
    }
    dependsOn: [storageAccounts, fileServices]
  }
]

var shareRbacAssignments = useShareRbac
  ? flatten(map(range(0, length(accountConfigurations)), accountIndex =>
      map(range(0, shardingOptions == 'None' ? length(shareUserGroups) : 1), groupPosition => {
        accountIndex: accountIndex
        groupIndex: shardingOptions == 'None' ? groupPosition : accountIndex % storageCount
      })))
  : []

resource shardStorageAccounts 'Microsoft.Storage/storageAccounts@2024-01-01' existing = [
  for account in accountConfigurations: if (useShareRbac) {
    name: account.name
  }
]
resource shardFileServices 'Microsoft.Storage/storageAccounts/fileServices@2024-01-01' existing = [
  for (account, i) in accountConfigurations: if (useShareRbac) {
    parent: shardStorageAccounts[i]
    name: 'default'
  }
]
// Azure Files data RBAC uses the fileshares scope, which is not an ARM resource type with a Bicep schema.
#disable-next-line BCP081
resource shardFileShares 'Microsoft.Storage/storageAccounts/fileServices/fileshares@2024-01-01' existing = [
  for (account, i) in accountConfigurations: if (useShareRbac) {
    parent: shardFileServices[i]
    name: account.shareName
  }
]
resource shardUserRoleAssignments 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for assignment in shareRbacAssignments: {
    name: guid(shardFileShares[assignment.accountIndex].id, shareUserGroups[assignment.groupIndex].id, shareContributorRoleDefinitionId)
    scope: shardFileShares[assignment.accountIndex]
    properties: {
      principalId: shareUserGroups[assignment.groupIndex].id
      principalType: 'Group'
      roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', shareContributorRoleDefinitionId)
      description: 'FSLogix ${accountConfigurations[assignment.accountIndex].roleName} share access for ${shareUserGroups[assignment.groupIndex].name}.'
    }
    dependsOn: [shares]
  }
]

// ─── Private Endpoints ─────────────────────────────────────────────────────────
module privateEndpoints '../../../resourceModules/network/privateEndpoints/deploy.bicep' = [
  for (account, i) in accountConfigurations: if (storagePrivateEndpoint) {
    name: 'fslogix-${toLower(account.roleName)}-${account.name}-endpoint-${deploymentNameSuffix}'
    params: {
      name: privateEndpointName(privateEndpointNameConv, account.name, 'file', privateEndpointVnetName)
      customNetworkInterfaceName: privateEndpointName(
        privateEndpointNICNameConv,
        account.name,
        'file',
        privateEndpointVnetName
      )
      tags: union(parentResourceTags, tags[?'Microsoft.Network/privateEndpoints'] ?? {})
      location: privateEndpointVirtualNetwork!.location
      subnetResourceId: storagePrivateEndpointSubnetResourceId
      privateLinkServiceId: storageAccounts[i].outputs.resourceId
      groupId: 'file'
      privateDNSZoneIds: !empty(filePrivateDnsZoneResourceId) ? [filePrivateDnsZoneResourceId] : []
    }
    // File service config and share creation both mutate the storage account; private endpoint
    // creation also acquires an exclusive lock on it. Serialise by waiting for all storage
    // configuration to complete before creating the endpoints.
    dependsOn: [fileServices, shares]
  }
]

// ─── Admin Role Assignments ────────────────────────────────────────────────────
module roleAssignmentsAdmins '../../../resourceModules/authorization/roleAssignments/resourceGroup/deploy.bicep' = [
  for (group, i) in shareAdminGroups: {
    params: {
      principalId: group.id
      roleDefinitionId: adminRoleDefinitionId
      principalType: 'Group'
    }
  }
]

// ─── ADDS Domain Join ──────────────────────────────────────────────────────────
// Configuration commands batch by role, not by account. The scripts process its prefix
// and shard range; Profile-/Office- derive from roleName rather than identifying a shard.
// Serialize roles on the shared helper VM; phase dependencies preserve command ordering.
@batchSize(1)
module configureADDSAuth '../../../resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = [
  for role in storageRoles: if (identitySolution == 'ActiveDirectoryDomainServices') {
    name: 'fslogix-${toLower(role.roleName)}-${shardRange}-domain-${deploymentNameSuffix}'
    scope: resourceGroup(deploymentResourceGroupName)
    params: {
      virtualMachineName: deploymentVirtualMachineName
      name: '${role.roleName}-Domain-Join'
      location: location
      script: loadTextContent('../../../../scripts/Configure-StorageAccountforADDS.ps1')
      parameters: [
        { name: 'DomainName', value: domainName }
        {
          name: 'HostPoolName'
          value: !empty(hostPoolResourceId) ? last(split(hostPoolResourceId, '/'))! : role.prefix
        }
        { name: 'KerberosEncryptionType', value: 'AES256' }
        { name: 'OuPath', value: ouPath }
        { name: 'ResourceManagerUri', value: environment().resourceManager }
        { name: 'StorageAccountPrefix', value: role.prefix }
        { name: 'StorageAccountResourceGroupName', value: resourceGroupStorage }
        { name: 'StorageCount', value: string(storageCount) }
        { name: 'StorageIndex', value: string(storageIndex) }
        { name: 'StorageSuffix', value: environment().suffixes.storage }
        { name: 'SubscriptionId', value: subscription().subscriptionId }
        { name: 'UserAssignedIdentityClientId', value: deploymentUserAssignedIdentityClientId }
      ]
      protectedParameters: {
        items: [
          // Parameter names are not secrets; keep the values independently linted.
          {
            #disable-next-line use-secure-value-for-secure-inputs
            name: 'DomainJoinUserPrincipalName'
            value: domainJoinUserPrincipalName
          }
          {
            #disable-next-line use-secure-value-for-secure-inputs
            name: 'DomainJoinUserPwd'
            value: domainJoinUserPassword
          }
        ]
      }
      treatFailureAsDeploymentFailure: true
    }
    dependsOn: [privateEndpoints, shares]
  }
]

// ─── EntraKerberos Hybrid (with domain info) ───────────────────────────────────
// Configure Entra Kerberos Hybrid with Domain Info if domainName, domainJoinUserPrincipalName and domainJoinUserPassword are provided.
// The workgroup deployment helper VM uses these credentials for explicit ADWS operations; it is not domain joined.
@batchSize(1)
module configureEntraKerberosWithDomainInfo '../../../resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = [
  for role in storageRoles: if (identitySolution == 'EntraKerberos-Hybrid' && !empty(domainName) && !empty(domainJoinUserPassword) && !empty(domainJoinUserPrincipalName)) {
    name: 'fslogix-${toLower(role.roleName)}-${shardRange}-hybrid-${deploymentNameSuffix}'
    scope: resourceGroup(deploymentResourceGroupName)
    params: {
      virtualMachineName: deploymentVirtualMachineName
      name: '${role.roleName}-Configure-StorageAccountsforEntraHybrid'
      location: location
      script: loadTextContent('../../../../scripts/Configure-StorageAccountforEntraHybrid.ps1')
      parameters: [
        { name: 'DefaultSharePermission', value: defaultSharePermission }
        { name: 'DomainName', value: domainName }
        { name: 'ResourceManagerUri', value: environment().resourceManager }
        { name: 'StorageAccountPrefix', value: role.prefix }
        { name: 'StorageAccountResourceGroupName', value: resourceGroupStorage }
        { name: 'StorageCount', value: string(storageCount) }
        { name: 'StorageIndex', value: string(storageIndex) }
        { name: 'StorageSuffix', value: environment().suffixes.storage }
        { name: 'SubscriptionId', value: subscription().subscriptionId }
        { name: 'UserAssignedIdentityClientId', value: deploymentUserAssignedIdentityClientId }
      ]
      protectedParameters: {
        items: [
          // Parameter names are not secrets; keep the values independently linted.
          {
            #disable-next-line use-secure-value-for-secure-inputs
            name: 'DomainJoinUserPrincipalName'
            value: domainJoinUserPrincipalName
          }
          {
            #disable-next-line use-secure-value-for-secure-inputs
            name: 'DomainJoinUserPwd'
            value: domainJoinUserPassword
          }
        ]
      }
      treatFailureAsDeploymentFailure: true
    }
    dependsOn: [privateEndpoints, shares]
  }
]

// PHASE 1: Update application manifest with privatelink FQDNs and tags
// This must happen BEFORE NTFS permissions are set so authentication works through private endpoints
@batchSize(1)
module updateStorageApplicationsManifest '../../../resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = [
  for role in storageRoles: if (((identitySolution == 'EntraKerberos-Hybrid' && storagePrivateEndpoint) || (identitySolution == 'EntraKerberos-CloudOnly')) && !empty(appUpdateUserAssignedIdentityResourceId)) {
    name: 'fslogix-${toLower(role.roleName)}-${shardRange}-manifest-${deploymentNameSuffix}'
    scope: resourceGroup(deploymentResourceGroupName)
    params: {
      virtualMachineName: deploymentVirtualMachineName
      name: '${role.roleName}-Update-Storage-Account-Application-Manifest'
      location: location
      script: loadTextContent('../../../../scripts/Update-StorageAccountApplicationManifest.ps1')
      parameters: [
        { name: 'AppDisplayNamePrefix', value: '[Storage Account] ${role.prefix}' }
        { name: 'StorageCount', value: string(storageCount) }
        { name: 'StorageIndex', value: string(storageIndex) }
        { name: 'ClientId', value: appUpdateUai!.properties.clientId }
        { name: 'GraphEndpoint', value: graphEndpoint }
        { name: 'PrivateEndpoint', value: string(storagePrivateEndpoint) }
        { name: 'EnableCloudGroupSids', value: string(identitySolution == 'EntraKerberos-CloudOnly') }
      ]
      treatFailureAsDeploymentFailure: true
    }
    dependsOn: [
      privateEndpoints
      shares
      configureEntraKerberosWithDomainInfo
    ]
  }
]

// ─── Set NTFS Permissions ──────────────────────────────────────────────────────
@batchSize(1)
module SetNTFSPermissions '../../../resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = [
  for role in storageRoles: if (identitySolution != 'EntraId') {
    name: 'fslogix-${toLower(role.roleName)}-${shardRange}-ntfs-${deploymentNameSuffix}'
    scope: resourceGroup(deploymentResourceGroupName)
    params: {
      virtualMachineName: deploymentVirtualMachineName
      name: '${role.roleName}-Set-NTFS-Permissions'
      location: location
      script: loadTextContent('../../../../scripts/Set-NtfsPermissionsAzureFiles.ps1')
      parameters: [
        { name: 'DomainName', value: domainName }
        { name: 'ShareName', value: role.shareName }
        { name: 'ShardAzureFilesStorage', value: shardingOptions == 'None' ? 'false' : 'true' }
        { name: 'StorageAccountPrefix', value: role.prefix }
        { name: 'StorageCount', value: string(storageCount) }
        { name: 'StorageIndex', value: string(storageIndex) }
        { name: 'StorageSuffix', value: environment().suffixes.storage }
        { name: 'UserAssignedIdentityClientId', value: deploymentUserAssignedIdentityClientId }
        // AD DS and Entra Kerberos use per-share RBAC for selected groups. Entra Domain
        // Services retains domain-resolved group ACLs and standard profile isolation.
        {
          name: 'UserGroups'
          value: string(!useShareRbac && !empty(domainJoinUserPassword) && !empty(domainJoinUserPrincipalName)
            ? map(shareUserGroups, group => group.name)
            : [])
        }
      ]
      protectedParameters: {
        items: [
          // Parameter names are not secrets; keep the values independently linted.
          {
            #disable-next-line use-secure-value-for-secure-inputs
            name: 'DomainJoinUserPrincipalName'
            value: domainJoinUserPrincipalName
          }
          {
            #disable-next-line use-secure-value-for-secure-inputs
            name: 'DomainJoinUserPwd'
            value: domainJoinUserPassword
          }
        ]
      }
      treatFailureAsDeploymentFailure: true
    }
    dependsOn: [
      privateEndpoints
      shares
      configureEntraKerberosWithDomainInfo
      configureADDSAuth
      updateStorageApplicationsManifest
    ]
  }
]

// PHASE 2: Grant admin consent to storage account applications
// This must happen AFTER NTFS permissions are set
@batchSize(1)
module grantStorageApplicationsConsent '../../../resourceModules/compute/virtualMachines/runCommands/deploy.bicep' = [
  for role in storageRoles: if (((identitySolution == 'EntraKerberos-Hybrid' && storagePrivateEndpoint) || (identitySolution == 'EntraKerberos-CloudOnly')) && !empty(appUpdateUserAssignedIdentityResourceId)) {
    name: 'fslogix-${toLower(role.roleName)}-${shardRange}-consent-${deploymentNameSuffix}'
    scope: resourceGroup(deploymentResourceGroupName)
    params: {
      virtualMachineName: deploymentVirtualMachineName
      name: '${role.roleName}-Grant-Storage-Account-Application-Consent'
      location: location
      script: loadTextContent('../../../../scripts/Grant-StorageAccountApplicationConsent.ps1')
      parameters: [
        { name: 'AppDisplayNamePrefix', value: '[Storage Account] ${role.prefix}' }
        { name: 'StorageCount', value: string(storageCount) }
        { name: 'StorageIndex', value: string(storageIndex) }
        { name: 'ClientId', value: appUpdateUai!.properties.clientId }
        { name: 'GraphEndpoint', value: graphEndpoint }
      ]
      treatFailureAsDeploymentFailure: true
    }
    dependsOn: [
      SetNTFSPermissions
    ]
  }
]

// Profile accounts occupy the first storageCount entries; Office accounts start at that offset.
// Return separate arrays with identical shard ordering for downstream routing and Profile-only backup.
@description('Created storage account resource IDs in ascending index order starting at storageIndex.')
output profileStorageAccountResourceIds array = [for i in range(0, storageCount): storageAccounts[i].outputs.resourceId]
@description('Created Office account IDs paired by shard index with Profile accounts; empty when Office containers are disabled.')
output officeStorageAccountResourceIds array = [
  for i in range(0, length(fileShares) > 1 ? storageCount : 0): storageAccounts[i + storageCount].outputs.resourceId
]
