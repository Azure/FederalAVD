[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Solution Limitations
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](../reference/features.md) | [**Parameters**](../reference/parameters.md) | [**Compliance**](compliance/README.md) | [**BCDR**](bcdr.md)

# Solution Limitations

This document outlines the known limitations and considerations when deploying the Azure Virtual Desktop (AVD) solution in this repository.

## Automated Host Pool Limitations

FederalAVD automated host pools use Azure Virtual Desktop Session Host Configuration and the
`Microsoft.DesktopVirtualization/hostPools@2025-11-01-preview` API.

- Automated host pools are available only for pooled deployments in Azure Commercial.
- The management approach is selected when the host pool is created and can't be changed later.
    Moving between standard and automated management requires a new host pool and migration.
- Azure Virtual Desktop exclusively owns VM creation, update, scaling, and deletion. Session Host
    Replacer, the Session Hosts add-on, registration-token deployments, and other external VM
    lifecycle automation aren't supported with automated pools.
- Session Host Management accepts a VM name prefix but owns the resulting session-host VM, OS disk,
    and NIC names. The standard deployment's `SHNAME` patterns, starting index, and index padding
    therefore don't apply. Supporting resources created by FederalAVD use the shared naming module.
- Dynamic create/delete autoscale requires the Azure Virtual Desktop service principal roles and
    outbound access to the service's current session-host agent download endpoint.
- Preview APIs can change and might not meet an organization's production support requirements.

See [Choose a Host Pool Management Approach](host-pool-types.md) for the full comparison and
[Automated Host Pool Deployment](../../deployments/automatedHostPools/README.md) for prerequisites.

## Identity Solution Limitations

### FSLogix Sharding Limitations

- Azure NetApp Files uses no sharding. Selected-group restrictions do not create profile shards.
- `ShardPerms` does not work for Cloud Cache; Cloud Cache uses `CCDLocations` as full profile replicas rather than alternative `VHDLocations` shards.
- Entra-only hosts do not support `ShardOSS`. FederalAVD uses `ShardPerms` or no sharding for Entra Kerberos hosts.
- Entra Domain Services exposes `ShardOSS` in the form and backend, but managed-domain SID and profile routing must be validated in a live deployment. Microsoft has not published support for this, and FederalAVD has not tested it in a live deployment.

### Active Directory Domain Services and Entra Kerberos

#### Active Directory Group Requirements

When using the **Active Directory Domain Services or Entra Kerberos** identity solution, security groups must meet specific requirements:

- Groups must be created in **Active Directory** (on-premises)
- Groups must be synchronized to **Entra ID** through Azure AD Connect or equivalent synchronization method
- Groups cannot be cloud-only Entra ID groups
- Groups must be resolvable by **group name** to an actual on-premises Active Directory group

#### Multi-Domain Forest Considerations

> [!IMPORTANT]
> In multi-domain forest scenarios, group name resolution follows specific precedence rules that can impact permissions assignment.

**Group Name Resolution Logic:**

When multiple groups exist with the same name across different domains in the forest

1. The group will resolve to the group located in the **same domain as the virtual machines**
2. Groups in other domains with identical names will be ignored during resolution

**Example Scenario:**

```text
Forest: contoso.com
├── Domain A: us.contoso.com (where AVD VMs are joined)
│   └── Group: "Sales Team" (SID: S-1-5-21-111111...)
└── Domain B: europe.contoso.com  
    └── Group: "Sales Team" (SID: S-1-5-21-222222...)

Result: AVD will resolve "Sales Team" to the group in us.contoso.com
```

**Mitigation Strategies:**

- Ensure unique group names across domains within the forest
- Create groups in the same domain where AVD virtual machines will be joined

**Impact:**

- Incorrect group resolution can result in users being granted or denied access unexpectedly
- Permission assignments may not work as intended if groups are resolved from the wrong domain
- FSLogix profile access may fail if the wrong domain group is resolved

### Entra Kerberos Identity Solution

When configuring **Entra Kerberos** as the identity solution, the following limitations apply:

#### MFA and Azure Files Enterprise Application Permissions

> [!IMPORTANT]
> The solution does **not** automatically configure Multi-Factor Authentication (MFA) or grant permissions to the Azure Files storage account enterprise application when using Entra Kerberos identity.

**Manual Configuration Required:**

- **Grant Admin Consent to the new service principal**: You must manually grant admin consent to the service principals representing the Azure storage account(s) for FSLogix. See [Grant admin consent to the new service principal](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune)
- **Disable MFA on the storage account**: You must exclude the Microsoft Entra App representing your storage account from your MFA conditional access policies. See [Disable multifactor authentication on the storage account](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable?tabs=azure-portal%2Cintune#disable-multifactor-authentication-on-the-storage-account)

**Impact:**

- Users may experience authentication failures to FSLogix file shares if Azure Files enterprise application permissions are not properly configured
- Security policies requiring MFA will not be automatically enforced and must be configured separately

## Related Documentation

- [Quick Start Guide - Security Groups](../get-started/README.md#2-check-prerequisites)
- [Quick Start Guide - Domain Services](../get-started/README.md#2-check-prerequisites)
- [Azure Virtual Desktop Identity Options](https://learn.microsoft.com/en-us/azure/virtual-desktop/authentication)
- [FSLogix Profile Management](https://learn.microsoft.com/en-us/fslogix/overview)
