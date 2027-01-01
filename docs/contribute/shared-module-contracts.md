[FederalAVD](../../README.md) › [Docs](../README.md) › [For maintainers](README.md) › Shared module contracts
[For maintainers](README.md) · **Shared module contracts**
**For maintainers.** This page explains FederalAVD internals for people changing the code.

# Shared module implementation

## Shared module contracts

### Service-family PaaS networking

Standard and Automated Host Pools offer Private (default), Restricted using explicit
service-endpoint subnets, and unrestricted Public as a discouraged last resort. Both entries use
established flat parameter names. Private selects one PaaS subnet
and one DNS subscription with namespace-specific zones. AVD routing, public access, subnet
placement and DNS remain independent. Existing/adopted resource networking stays owner-managed.

**Architectural decision:** host pools forward independent Storage/Key Vault service-endpoint
subnet arrays to existing shared composers, rather than duplicating firewall implementation.
Selectors and outputs are gated by actual resource ownership; adopted resources are not changed.
Each form requires Azure Files client subnet selection and defaults to the session-host
subnet when eligible; additional clients may be selected. An empty selection is invalid, but the
host-omission infobox is advisory when another subnet is selected. The Standard form automatically includes
the session-host subnet for a new vault used by confidential VM disk encryption. Error infoboxes
identify missing service endpoints but do not block deployment. The deployment VM
needs an authorized Key Vault path; existing vaults are unchanged.
The standalone Shared Services
form accepts IP/CIDR rules, eligible Key Vault client subnets, or both in Restricted; it requires a
subnet when no IP rule supplies a client path. Its Custom mode also permits independent endpoint
and public-access policies. The Host Pool entry
templates pass explicit policies and IP/subnet arrays through without preset inference.
Shared Services' entry adapter honors nonblank parameter-file IP rules and maps Restricted
with no client allowances to Disabled. Storage still requires explicitly allowed sources. Trusted-service access is not
a substitute for a direct key/secret management network path.
Shared Services names its public-access input `keyVaultPublicNetworkAccess` because it applies
only to newly created Key Vaults, not Backup, monitoring or AVD resources. Its effective-mode
adapter retains fail-closed handling.
Both Host Pool entry templates expose independent policies and endpoint placement directly
and reuse existing shared module contracts; the generic `paasPublicNetworkAccess` input is removed.
Both forms derive Backup connectivity from the PaaS preset. Existing common
endpoint/subnet inputs remain defaults, while per-service overrides take precedence.
Operators can export, edit and redeploy the same Host Pool template without predeploying owners.
Use standalone [Shared Services](../solutions/shared-services/README.md) or
[FSLogix Storage](../../deployments/add-ons/fslogixStorage/README.md) only when a separate/shared
resource lifecycle is wanted. Adoption preserves the owner's networking.
Conditional adoption alone does not reduce embedded ARM module size; publication budgets must
still be measured.

Host-pool Portal forms keep purpose and selection guidance concise. Detailed explanations belong
in the linked deployment guides; permissions, prerequisites, unsupported combinations, and
operational consequences remain visible beside the affected settings.

Focused infrastructure-owner forms use progressive disclosure without removing advanced
contracts. Shared Services keeps capability choices beside their settings in Operations,
Monitoring, and AVD Control Plane, with one shared Key Vault for credentials and encryption.
Image Management derives component flags from its deployment pattern rather than relying on
hidden checkbox defaults to refresh. Shared Services Key Vaults, Image Management, and FSLogix Storage
offer Private (default), Restricted with IP/CIDR and/or existing service-endpoint subnet rules,
and unrestricted Public as a last resort. Advanced configuration (`Custom`) restores independent
private-endpoint and public-access controls in these infrastructure-owner forms. Shared Services
also offers Custom for its Recovery Services vault, without IP/subnet firewall controls.
Image Management Custom requires an IP/CIDR or eligible subnet for restricted public access,
independently of private endpoints, and exposes only explicit public-access modes.
The forms retain service-specific entry parameters and DNS/ownership guards. Export configured
parameters for repeatable deployments; use parameter files for advanced inputs not exposed in a form.
Do not deploy permissively first and tighten access afterward.
Recovery Services has no service-endpoint subnet firewall. All new vault forms default to
private endpoints with public access disabled, retaining deliberate Public and Advanced choices.
Azure Files snapshots remain in Storage; the vault endpoint is a security boundary, not their
data path. This default does not claim every workload requires an endpoint. Validate registration,
scheduled backup, and individual file/share restore in the target cloud. See the
[networking reference](../reference/parameters.md#standard-host-pool-networking).
Shared Services and standalone FSLogix Storage now also permit external Backup DNS through an
explicit integration flag; their Backup endpoint defaults are independent of Key Vault/Storage.
The Host Pool PaaS DNS checkbox controls all zone selectors, including Backup, independently
of AVD DNS integration. Unchecking clears zone outputs but retains endpoints and requires external
DNS. An explicit `backupPrivateDnsZoneIntegration` flag defaults true throughout the adapters,
preserving existing standalone and PoC behavior. Opt-out does not remove existing zone groups
on incremental redeployment; see the [external DNS requirements](../reference/parameters.md#standard-host-pool-networking).

New monitoring in Shared Services and both full host-pool forms defaults to an existing AMPLS.
Attachment disables workspace ingestion/query and DCE public access; clearing the choice selects
public monitoring. Adopted monitoring remains owner-managed. The platform owns AMPLS endpoints,
DNS, access modes and reachability. PoC monitoring retains its explicit public path.
New AVD host pools default to private connections and feeds; adopted feed workspaces are not
managed unless selected. Global discovery retains Microsoft's public-access exception.

#### Private-first parity validation

Offline validation covered 573 tests in the affected suites below. The combined run passed
572; its remaining old Shared Services feed-default assertion was corrected and that entire
20-test suite passed on rerun. The 27-test owner-form suite also passed after aligning Image
Management Advanced defaults. Bicep compilation and ARM synchronization passed for all five
affected entries. Inline Template Spec headroom, including the 16 KiB envelope allowance, was
1,341 bytes for Standard Host Pools and 7,881 bytes for Automated Host Pools: both are tight.

For current compiler requirements, see [Bicep version](../../CONTRIBUTING.md#bicep-version).

```powershell
$suites = @(
  'HostPool.ScenarioForms', 'Monitoring', 'FSLogix.Backup', 'SharedServices.Networking',
  'Deployments.AdvancedNetworkingForms', 'SharedServices', 'Backup.Orchestration',
  'HostPool.Networking', 'AutomatedHostPool.Networking', 'FSLogix.Networking',
  'HostPool', 'AutomatedHostPool', 'KeyVault.Reuse', 'TemplateSpecs', 'HostPool.OrchestratorSize'
)
Invoke-Pester -Path @($suites | ForEach-Object { "tests/$_.Tests.ps1" }) -Output Normal
Invoke-Pester -Path tests/SharedServices.Networking.Tests.ps1 -Output Normal
Invoke-Pester -Path tests/Deployments.AdvancedNetworkingForms.Tests.ps1 -Output Normal
$entries = @(
  'deployments/hostpools/hostpool', 'deployments/automatedHostPools/automatedHostPool',
  'deployments/sharedServices/sharedServices', 'deployments/add-ons/fslogixStorage/main',
  'deployments/hostpoolPoc/hostpoolPoc'
)
foreach ($entry in $entries) {
  az bicep build --file "$entry.bicep" --outfile "$entry.json"
  & .github/skills/federalavd-bicep-maintenance/scripts/Test-BicepArmSync.ps1 -BicepPath "$entry.bicep"
}
git diff --check
```

The separate `Deployments.ServiceEndpointForms.Tests.ps1` run retains an unchanged FSLogix
inventory assertion failure (`uses only explicit transformed inventory, including pagination`);
its changed copy-budget and Backup-warning cases passed in a focused rerun.
JSON parsing and output contracts passed. Strict `Test-Json` against the published Form View
schema rejects existing form conventions, including checkbox defaults and other established
controls; it is not a clean verification gate. Shared Services' editor also refuses the schema
URL as untrusted. These limitations were not bypassed by changing source behavior or editor trust.

No live Portal or Azure writes were performed. Required live checks remain: publish/render the
affected forms in each target cloud, switch all scenarios and resource-ownership choices,
verify private DNS/reachability and public denial, register Backup before protection, run
scheduled snapshots and individual file/share restores, and validate Personal VM recovery,
AVD feed/session access, and AMPLS ingestion/query. Offline checks do not prove these workflows.
FSLogix Storage retains opt-in Office/performance overrides. Hidden overrides must not affect
emitted values or effective SKU/quota validation. These form-only selectors do not change ARM defaults.
Detail settings stay within the existing tabs; the Form View schema does not support step visibility.

FSLogix Profile Management preserves its pre-networking-refactor Portal layout and
24-parameter interface for existing operators. Its entry template translates the
single `endpointType`, common subnet and `azure*` DNS inputs into the current shared
Function App modules; shared/backend contracts remain unchanged. Service mode
explicitly preserves the original two-subnet runtime Storage/app allowlists at
this compatibility boundary, rather than adding topology inference back to shared
modules. See the [add-on compatibility reference](../../deployments/add-ons/fslogixProfileManagement/readme.md#configuration-and-permissions).

Image Validation follows the same compatibility boundary: its original Portal form
and 43 parent parameters are restored, including `endpointType`, `subnetResourceId`
and the three `azure*` DNS inputs. The VM subnet also hosts private endpoints in
private mode. Service mode explicitly passes the VM and integration subnets to
runtime Storage/app rules, while the encryption vault retains only the VM subnet.
Only the entry point adapts these inputs; shared modules and timer behavior remain
unchanged. See its [networking reference](../../deployments/add-ons/imageValidation/README.md#networking).

Image Management uses resource-specific flat networking names and explicit CLI defaults, while its
Portal form keeps Private as the default and emits explicit public-access policy.
Both created Storage accounts share independent IP/subnet allowlists, one private endpoint subnet,
and one optional Blob DNS zone. The [networking reference](../reference/parameters.md#image-management-networking)
documents the PublicEndpoint/Disabled CLI defaults.
Shared network-access and subnet-validation helpers remain reused; resource modules are unchanged.
Its `storagePublicNetworkAccess` input applies to both new artifacts and build-log accounts,
not the gallery or existing encryption Key Vault. No generic PaaS alias is exposed.

Session Host Replacer uses sealed `infrastructureNetworkingConfig`,
`privateEndpointSubnetResourceIds`, and `privateDnsZoneResourceIds` contracts. Its form separates
app public access, an optional inbound private endpoint, outbound VNet integration, and runtime
Storage connectivity rather than imposing a global preset. App public access defaults Off;
its private endpoint, outbound integration and Private Storage default On. With integration Off,
the form limits Storage to unrestricted Public. Restricted Storage requires eligible sources
including the outbound subnet; the form defaults to that subnet only after confirming eligibility.
Operator inbound sources remain independent, and additional Storage operator/recovery sources
can be selected from other VNets. Scheduled timers do not require inbound requests; direct
app/SCM operations do require an approved operator path. Advanced files retain supported
independent policies and allowlists, subject to the entry-template dependency checks. The
[networking reference](../reference/parameters.md#typed-networking-solution-rollout) describes its subset.
The [scenario library](../../deployments/shared/modules/orchestration/networking/scenarios.bicep)
owns normalization; native resource modules retain Azure-shaped interfaces.

The `infrastructureNetworkingConfig` object does not configure consumed FSLogix accounts.
DNS and outbound integration remain
separate inputs.

Replacer keeps runtime Storage and app/SCM access independent. Private Storage requires separate
outbound integration; backend resolution does not implicitly authorize the subnet in runtime Storage. Other
add-ons and Host Pool PoC retain their service-specific flat networking capabilities.
Infrastructure presets do not configure monitoring privacy. Without AMPLS the new Application
Insights component uses public ingestion/query; selecting AMPLS associates it and disables
public access but relies on platform-owned endpoints, DNS and routing. Runtime Storage recovery
also requires a separate operator Storage network/data-permission path, not just app/SCM access.
See [SHR network prerequisites](../add-ons/session-host-replacer/plan.md#function-app-and-operator-network-access).

#### Deployment intent and Azure-shaped inputs

"Azure-shaped" is descriptive shorthand used here, not an official Microsoft term.
It means resource-level inputs whose names, accepted values, and object structures
reflect the Azure resource API rather than deployment-level intent. Resource modules
can still provide convenience inputs and validation; not every input is a literal
ARM property.

The shared FSLogix composer and Azure Files adapter keep separate Storage-prefixed inputs: `storagePublicNetworkAccess`,
`storagePermittedIPs`, `storageServiceEndpointSubnetResourceIds`,
`storagePrivateEndpoint`, and `storagePrivateEndpointSubnetResourceId`.
These settings govern Azure Files, not NetApp Files or Recovery Services vaults. No networking
object parameter is required.

The Key Vault composer similarly keeps `keyVaultPublicNetworkAccess`,
`keyVaultPermittedIPs`, `keyVaultServiceEndpointSubnetResourceIds`,
`keyVaultPrivateEndpoint`, and `keyVaultPrivateEndpointSubnetResourceId` aligned
for both newly created vaults. Host Pool and Shared Services callers map their ownership
subnet inputs into the composers' service-specific subnet inputs; other deployments retain
service-specific subnet contracts. Its resource modules retain
`publicNetworkAccess`, `networkAcls`, and `subnetResourceId` inputs.

The Azure Files adapter translates that intent into the Storage resource module's
`publicNetworkAccess` and `networkAcls` inputs. For example,
`EnabledWithRestrictions` is a deployment mode, not an Azure Storage
`publicNetworkAccess` value: it becomes `publicNetworkAccess: 'Enabled'` plus
`networkAcls.defaultAction: 'Deny'`, with explicit IP and virtual-network rules.
The resource module writes these into the account's corresponding ARM properties.
Similarly, the private endpoint module accepts `subnetResourceId` and writes it to
`properties.subnet.id`; its resource-level interface does not need a Storage prefix.
See the [Storage account API](https://learn.microsoft.com/azure/templates/microsoft.storage/2024-01-01/storageaccounts)
and the [parameter map](../reference/parameters.md#fslogix-module-parameter-alignment).

#### Private DNS namespaces

DNS parameter prefixes identify namespaces, independently of service-family
networking policies: `file`, `blob`, `queue`, `table`, `vault`, `websites`, and
`backup`, each ending in `PrivateDnsZoneResourceId`. File is singular; Vault
identifies Key Vault DNS, and Websites identifies the App Service namespace used
by Function Apps. Blob and Queue can also serve Recovery Services, and Blob can
serve managed-disk access. Each deployment accepts one zone ID per applicable
namespace, reused by its consumers. Selecting that zone does not couple their
public-access policies or private endpoint switches.

Networking uses the same namespace-based existing-zone inputs and returns matching
keys in `privateDnsZoneResourceIds`. These are explicit resource IDs, not derived
zone names, cloud suffixes, regions, or subscriptions; actual Azure zone names
are unchanged. If future requirements need multiple zones for one namespace in
one deployment, add purpose/region-qualified inputs then. Different namespaces,
such as managed HSM or Storage DFS, require their own inputs rather than overloading
Vault or Blob.
See Microsoft's [Private Endpoint DNS zone values](https://learn.microsoft.com/azure/private-link/private-endpoint-dns).

The standard host pool uses `deployPrivateEndpoints` for new PaaS endpoints, including eligible
Backup and Disk Access. Automated uses it for Key Vault/Backup and `fslogixPrivateEndpoint` for
new Azure Files. Shared Services uses independent flat Backup controls. Automated has no
Disk Access endpoint workflow; its managed-disk deny-export policy remains separate.
Disk Access still requires a Personal pool with backup enabled, including adopted Recovery Services vaults.

Host-pool forms keep the connectivity preset and its conditional private subnet/DNS controls
in one **PaaS connectivity** section, without a separate placement section. They populate their
established operations and Storage/Disk subnet inputs from one common PaaS selection.
Backup and Disk Access reuse the Blob zone input. Advanced independent
PaaS placement is supported by service-specific subnet overrides in the same entry template.
Common subnet inputs remain defaults, not mandatory shared placement. AVD retains
independent connection, feed and global-feed subnet inputs, and a separately overridable DNS
subscription defaulting to the active PaaS selection. Global-feed placement is not region-filtered.
See [host-pool placement](../reference/parameters.md#host-pool-subnet-placement).

Shared Services retains main's flat, resource-oriented contract. Operations shares
`privateEndpointSubnetResourceId` between selected Key Vault and Backup endpoints; AVD keeps
independent workspace-feed and global-feed subnet inputs beside its workspace settings.
Key Vault IP and service-endpoint subnet allowlists do not authorize private endpoint placement.
Backup public access and endpoint enablement are independent; omitted controls default private:
Key Vault and Backup endpoints are enabled independently, with public access Disabled. The Portal uses the same
defaults; explicit public deployments must opt in. Existing/adopted resources are unchanged.
See [Shared Services subnet placement](../reference/parameters.md#shared-services-subnet-placement-by-ownership).
Monitoring's existing AMPLS endpoint remains owned by the networking platform.
Image Management uses one flat `privateEndpointSubnetResourceId` for both created Storage accounts.
See [Shared Services subnet placement](../reference/parameters.md#shared-services-subnet-placement-by-ownership).

Image Management and FSLogix Storage use one Storage Network Access section with connectivity
first and conditional private placement, DNS, public access and allowlists below it. Shared
Services uses separate Key Vault and Backup network-access sections with shared private-endpoint
placement/DNS. Replacer follows independent inbound and outbound decisions before connected
Storage, with independent app/Storage endpoint placement and DNS. Its Storage DNS subscription
dropdown reuses the Basics subscription inventory and defaults to the earlier Host Pool subscription.
These forms avoid redundant private/public/allowlist section headers. The
[Portal connectivity model](../reference/parameters.md#secure-first-portal-connectivity) defines the UI/advanced
parameter-file boundary, owner-resource adoption workflow, and redeployment precautions.
Subnet inventory is shared within a step, uses named transformed completion,
and filters the correct preconfigured service endpoint. Multiline service-endpoint
options use `VNETName | SubnetName` labels and descriptions identifying resource group and parent
VNet region. Private DNS dropdowns support search and label-based first-match defaults,
with namespace filtering and no-matching-zone guidance. API request conditions gate
prerequisites; dropdown lists map or filter API collections directly rather than adding
empty-array loading wrappers. Keep eligibility rules, no-results messages, and valid-default
checks. Offline list tests use completed responses, including loaded-empty inventories;
loading and failure notifications are checked separately without assuming that the bounded
evaluator reproduces Portal initialization. Submitted resource IDs and
endpoint/public-access choices remain independent. Offline schema
and expression checks are not a Portal emulator; each adapted form needs a live
render, populated inventory, and isolated target-cloud connectivity validation.
See the [networking parameter contract](../reference/parameters.md#paas-public-network-access)
for applicable inputs, breaking changes, exceptions, and operator checks.

**Next:** [For maintainers](README.md).
