[**Home**](../../../../README.md) | [**Quick Start**](../../../../docs/quick-start.md) | [**Session Host Replacer**](../README.md) | [**Operator guide**](operator-guide.md)

# Session Host Replacer networking guide

This guide describes the network paths needed by Session Host Replacer (SHR) and by its operators. Use it to plan access before deployment; it does not configure or validate customer DNS, routes, firewalls, or network security groups.

## Network paths

SHR uses Azure Functions timers to start and continue replacement work. Timer execution does not require inbound requests to the Function App, but the Function App still needs its outbound dependencies and an operator needs an approved way to reach the app, its SCM endpoint, and runtime state when those tasks require it.

Private endpoints control inbound access to a service; they do not provide outbound connectivity from the Function App. VNet integration controls the app's outbound path; it does not create private endpoints, DNS, firewall rules, or access to Storage by itself. Private endpoints are recommended, not required. Public endpoints must use the approved public access and firewall rules for the target environment.

## Function App outbound dependencies

The Function App must reach the services used by the selected deployment and cleanup settings. Validate DNS resolution, routes, NSGs, firewalls/NAT, and any route-all policy from the app's actual subnet in the target cloud.

| Destination | Used for |
| --- | --- |
| Azure Resource Manager and the AVD resource provider | Reading and updating the host pool, session hosts, VMs, deployments, images, and scaling plans. |
| Managed identity endpoint and cloud authentication endpoints | Acquiring tokens for Azure and Microsoft Graph. |
| Runtime Storage Blob and Table endpoints | Functions host storage, locks, durable operation state, and recovery state. Both data paths must remain reachable. |
| Microsoft Graph | Entra device cleanup, and Intune cleanup when enabled and available in the target cloud. |
| Application Insights and monitoring endpoints | Invocation telemetry and workbook data when monitoring is configured. |
| Microsoft 365 or other software endpoints | Only when a configured artifact or deployment-time process needs them; these are not a general SHR runtime dependency. |

The Function App's managed identity permissions and network reachability are separate requirements. Network access does not grant RBAC or Graph application permissions. The [deployment guide](deployment-guide.md#managed-identity-prerequisites) covers identity and role setup; the [configuration reference](../../../../docs/add-ons/session-host-replacer/reference.md#device-cleanup) covers cleanup settings.

Disabling app or Storage public access does not make Application Insights private. Without an
Azure Monitor Private Link Scope (AMPLS), a new Application Insights component uses public
ingestion and query endpoints. Selecting an AMPLS associates the component and disables its
public ingestion/query access, but does not create an AMPLS private endpoint, configure DNS, or
change the existing workspace's network. The networking owner must provide connectivity for both
the Function App and query clients. See [Azure Monitor Private Link configuration](https://learn.microsoft.com/azure/azure-monitor/fundamentals/private-link-configure).

## Function App and operator network access

The Function App and SCM/Kudu endpoints share the app's access restrictions. Portal sign-in and Azure RBAC do not bypass those restrictions. Operators who need code/file access or runtime-backed management operations need a reachable app and SCM path, plus the required Azure permissions.

A private app endpoint requires private routing and DNS for both app and SCM names. Azure Private DNS zone groups add both records; customer-managed DNS must provide both. Public access can instead be restricted to approved sources. An empty or overly narrow allowlist can block the operator even when the Function App is running.

Keep the operator workstation's path separate from the Function App's outbound path. Recovery and configuration tools may need the Storage Table endpoint and Table data permissions in addition to app access. App/SCM access alone does not provide access to durable operation state. See the [operator guide](operator-guide.md#operator-access-at-a-glance) and [deployment guide](deployment-guide.md#operator-rbac-and-access-setup).

## Runtime Storage access

SHR uses Blob host storage and Table state. For private Storage, the Function App and approved operator machines need private DNS and routing to the relevant Blob and Table endpoints. For restricted public Storage, the source rules must permit the Function App's outbound subnet and the approved operator/recovery sources. An operator that can read Azure resource metadata can still lack Entra-authenticated Table data access.

Azure service exceptions or trusted-service bypasses do not make the explicitly configured operator list the only possible network source. Do not assume arbitrary Function App traffic is covered by a trusted-service exception. Keep any required Key Vault networking and access owner-managed; template secret references are not a reason to open general runtime access to a vault.

Storage retains its existing `AzureServices` bypass, and app/SCM retains the existing `AzureCloud`
allowance. Authentication is still required. These exceptions are not a substitute for the app's
normal outbound dependencies or an approved operator path. Credentials are resolved through ARM
template secret references; Storage CMK uses its dedicated encryption identity. Verify the
selected Key Vault's template-deployment, authorization, and trusted-service prerequisites rather
than adding mandatory Key Vault subnet rules solely because a vault is selected.

## Deployment networking inputs

The deployment separates Function App access, runtime Storage access, and endpoint placement. The main inputs include `infrastructureNetworkingConfig`, `privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds`. Use the [configuration reference](../../../../docs/add-ons/session-host-replacer/reference.md#networking-inputs) for the accepted object shape and the [deployment guide](deployment-guide.md#upgrading-an-existing-deployment) for renamed parameters and migration steps.

A private-endpoint subnet must be eligible for private endpoint placement and must not be the delegated outbound integration subnet. App and Storage endpoint placement can use one shared nondelegated subnet or separate subnets. The Storage service endpoint source list and private endpoint placement are separate choices; selecting one does not implicitly authorize the other.

Backend resolution does not add private-endpoint, session-host, integration, operator, or recovery
subnets to runtime allowlists. Review each Storage and Function App source list explicitly; the
form's eligible outbound-subnet default is a convenience, not proof that every required source is
authorized.

## Verify before production

1. Confirm the Function App can reach runtime Blob and Table Storage, ARM, authentication, and Microsoft Graph when cleanup is enabled.
2. Confirm operators can reach both the app and SCM paths they need, and can reach Table Storage for state inspection or recovery.
3. Verify private DNS, public access restrictions, UDRs, NSGs, firewalls/NAT, and service-endpoint rules from each actual source network.
4. Validate the chosen path in an isolated deployment in every target cloud. A template build or offline check does not prove DNS, route, firewall, identity, or runtime connectivity.

For Azure Government Secret and Top Secret, follow the authorized cloud's internal endpoint and network guidance. This public repository does not infer or publish restricted endpoint values. See [Session Host Replacer in air-gapped clouds](../../../../docs/air-gapped-clouds.md#session-host-replacer-in-air-gapped-clouds).
