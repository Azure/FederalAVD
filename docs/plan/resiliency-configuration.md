[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Resiliency configuration
[Plan overview](README.md) · **Resiliency configuration**

# Resiliency configuration

These FederalAVD parameters configure zone, storage, and multi-region resiliency. See [business continuity and disaster recovery](bcdr.md) for recovery strategy and operating trade-offs.

## Resiliency parameters

### Availability Zones and Availability Sets

Deploy session hosts across Availability Zones or Availability Sets to provide infrastructure-level redundancy and higher SLAs. This feature is available for both **pooled** and **personal** host pools. For pooled pools, the benefit is that a failure event does not affect all users simultaneously. For personal pools, the benefit is the same at the organizational level — not all users' VMs are taken offline at once — though individual users are still tied to their assigned VM.

**Availability Options:**

- **Availability Zones**: Physically separate datacenters within an Azure region (SLA: 99.99%)
- **Availability Sets**: Logical grouping to protect against rack-level failures (SLA: 99.95%)
- **No Redundancy**: Single virtual machine deployment (SLA: 99.9% with Premium SSD)

**Reference:** [Availability options for Azure Virtual Machines](https://docs.microsoft.com/en-us/azure/virtual-machines/availability)

**Parameter Configuration:**

```bicep
availability = 'AvailabilityZones'         // Deploy across availability zones
availabilityZones = ['1', '2', '3']        // Use zones 1, 2, and 3
// OR
availability = 'AvailabilitySets'          // Deploy to availability sets
// OR
availability = 'None'                      // No infrastructure redundancy
```

**Deployed Resources:**

- Availability Set(s) (when using availability sets)
- Virtual machines distributed across zones or availability sets

### Zone Redundant Storage

Azure Files storage accounts for FSLogix can be configured with Zone-Redundant Storage (ZRS) using the `fslogixProfileStorageRedundancy` parameter. ZRS replicates data synchronously across three availability zones within a region, protecting user profile data against a datacenter-level failure without any operator action or failover.

**`fslogixProfileStorageRedundancy` remains an independently configurable parameter.** In the standard and
automated host-pool Portal forms, it defaults to `ZoneRedundant` when session hosts use Availability
Zones and warns if `LocallyRedundant` is selected instead. Direct Bicep and parameter-file
deployments retain the `LocallyRedundant` parameter default; set it to `ZoneRedundant` to align
storage resilience with zonal compute resilience.

> **Azure Files Premium and GRS:** Azure Files Premium does not support Geo-Redundant Storage (GRS). ZRS is the highest redundancy tier available for production-grade (Premium) FSLogix storage. This is a platform constraint — cross-region profile redundancy requires FSLogix Cloud Cache or an accepted per-region profile strategy. See [BCDR — Profile Strategy](../plan/bcdr.md#profile-strategy-for-cross-region-deployments).

<!-- Separate related callouts to satisfy Markdown blockquote parsing. -->

> **Compliance guidance:** Environments aligning to [NIST SP 800-53 Rev 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final) CP-9 (Information System Backup) should use ZRS for FSLogix storage in zone-enabled regions. ZRS satisfies the expectation that primary profile storage can survive a datacenter-level failure without data loss. It does not substitute for CP-6 (Alternate Storage Site), which requires geographic separation — addressable through Cloud Cache or per-region profiles with OneDrive Known Folder Move. Microsoft's [Secure Future Initiative (SFI)](https://www.microsoft.com/en-us/security/blog/2024/05/03/security-above-all-else-expanding-microsofts-secure-future-initiative/) similarly emphasizes resilience of data at every layer as a core security principle.

**Storage Service Options:**

- **Azure Files / Premium media**: Recommended for production. ZRS or LRS. Does not support GRS.
- **Azure Files / Standard media**: This solution offers LRS and ZRS.
- **Azure NetApp Files / Premium service level**: Redundancy managed through ANF capacity pool SKU and Cross-Region Replication.
- **Azure NetApp Files / Standard service level**: Standard service level.

See [Azure Files scale targets](https://learn.microsoft.com/azure/storage/files/storage-files-scale-targets) for Azure Files performance limits.

**Reference:** [Azure Storage redundancy](https://learn.microsoft.com/en-us/azure/storage/common/storage-redundancy)

**Parameter Configuration:**

```bicep
fslogixProfileStorageRedundancy = 'ZoneRedundant'      // Recommended for zone-deployed hosts
fslogixStorageService = 'AzureFiles'
fslogixProfileStorageTier = 'Premium'          // Production-grade storage
```

**Benefits:**

- Automatic failover between availability zones
- No data loss during zone failures
- Zone-redundant storage keeps profile shares available if a single zone fails.
- Complements availability zones for session hosts

### Multi-Region Redundancy

Configure FSLogix to use storage accounts in multiple Azure regions, providing geographic redundancy and disaster recovery capabilities. This is achieved through the FSLogix Cloud Cache feature combined with multi-region storage account deployments.

**Two regions.** Deploy a host pool and storage in each region. Each region's hosts list their own storage first and the other region's second, so every profile has a copy in both. Assign each user to one region's host pool at a time; Cloud Cache copies profiles, it doesn't balance users between regions. To fail over, assign users to the surviving region's host pool. See Microsoft's [primary/failover and multi-region examples](https://learn.microsoft.com/en-us/fslogix/concepts-configuration-examples).

**Reference:** [Multi-region FSLogix configuration](https://learn.microsoft.com/en-us/fslogix/concepts-container-storage-options)

**Implementation Approach:**

1. **Create both regions' storage**: Deploy the [FSLogix Storage add-on](../../deployments/add-ons/fslogixStorage/README.md) in each region with the host pools' identity solution and container type. For sharding, use the same `fslogixShardOptions` and ordered `fslogixUserGroups` in both regions and host pools. Both deployments create the same Profile share name, and the same Office share name when enabled. Record each `profileStorageAccountResourceIds` output.
2. **Deploy each host pool**: Set `deployFSLogixStorage = false`, `fslogixConfigureSessionHosts = true`, and a Cloud Cache `fslogixContainerType`. Pass that region's Profile account output to `fslogixExistingLocalProfileStorageAccountResourceIds` and the other region's output to `fslogixExistingRemoteProfileStorageAccountResourceIds`. No host pool redeployment is needed.
3. **Pair Office accounts when enabled**: For `CloudCacheProfileOfficeContainer`, also pass each add-on's `officeStorageAccountResourceIds` output to the matching `fslogixExistingLocalOfficeStorageAccountResourceIds` and `fslogixExistingRemoteOfficeStorageAccountResourceIds`, in the same shard order as the Profile accounts.
4. **Verify network and failover**: Ensure both regions have SMB reachability and test the full profile failover from the surviving host pool.

**Example Multi-Region Deployment:**

**Region 1 (Primary) - USGov Virginia:**

```bicep
identifier = '<host-pool-identifier>'
availability = 'availabilityZones'
availabilityZones = ['1', '2', '3']
fslogixContainerType = 'CloudCacheProfileContainer'
fslogixStorageService = 'AzureFiles'
deployFSLogixStorage = false
fslogixConfigureSessionHosts = true
fslogixExistingLocalProfileStorageAccountResourceIds = [ // Region 1 add-on Profile output
  '<region-1-profile-storage-account-resource-id>'
]
fslogixExistingRemoteProfileStorageAccountResourceIds = [ // Region 2 add-on Profile output
  '<region-2-profile-storage-account-resource-id>'
]
controlPlaneLocation = 'usgovvirginia'
```

**Region 2 (Secondary) - USGov Arizona:**

```bicep
identifier = '<host-pool-identifier>'
availability = 'availabilityZones'
availabilityZones = ['1', '2', '3']
fslogixContainerType = 'CloudCacheProfileContainer'
fslogixStorageService = 'AzureFiles'
deployFSLogixStorage = false
fslogixConfigureSessionHosts = true
fslogixExistingLocalProfileStorageAccountResourceIds = [ // Region 2 add-on Profile output
  '<region-2-profile-storage-account-resource-id>'
]
fslogixExistingRemoteProfileStorageAccountResourceIds = [ // Region 1 add-on Profile output
  '<region-1-profile-storage-account-resource-id>'
]
controlPlaneLocation = 'usgovvirginia'
```

**Session Host Configuration:**
FSLogix session hosts in each region are configured via registry to use both local and remote storage locations. The Cloud Cache type automatically handles synchronization and failover between the locations. The `fslogixExistingRemoteProfileStorageAccountResourceIds` parameter adds the remote region's storage account to the FSLogix configuration.

**Deployment Considerations:**

- Plan for network latency between regions when accessing remote storage
- Consider costs of cross-region data transfer and storage replication
- Implement monitoring for failover detection and alerting
- Test disaster recovery procedures regularly
- Ensure adequate bandwidth between regions for Cloud Cache synchronization

### Resiliency Best Practices

**Compute Layer:**

1. Use availability zones for production workloads when available in your region
2. Deploy sufficient session hosts per zone to handle zone failure (N+1 or N+2)
3. Use Azure Site Recovery for disaster recovery of personal host pools

**Storage Layer:**

1. Enable Zone-Redundant Storage (ZRS) for FSLogix storage accounts
2. Use Cloud Cache when profiles must survive a regional outage
3. Implement multi-region storage for critical workloads
4. Enable backup for Azure Files shares using Azure Backup

**Network Layer:**

1. Use redundant connectivity paths between on-premises and Azure
2. Deploy Azure Firewall or Network Virtual Appliances in HA configuration
3. Configure DNS for failover between regions

**Monitoring:**

1. Set up Azure Monitor alerts for zone failures
2. Monitor FSLogix Cloud Cache sync status
3. Track storage account availability metrics
4. Implement health probes for session hosts

**Next:** [Business continuity and disaster recovery](bcdr.md).
