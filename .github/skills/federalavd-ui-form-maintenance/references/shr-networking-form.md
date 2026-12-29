# Session Host Replacer networking form notes

This reference records the implementation behavior and maintenance constraints of the Session Host Replacer Networking page. It is for form authors; customer-facing network choices and prerequisites belong in `deployments/add-ons/sessionHostReplacer/docs/networking-guide.md`.

## Parameter contract

The networking form emits three sealed object parameters, each defaulting to `{}`:

- `infrastructureNetworkingConfig`: common public-access/private-endpoint settings with independent `storage` and `functionApp` overrides. Each family has its own `permittedIPs` and `serviceEndpointSubnetResourceIds`; do not merge the lists.
- `privateEndpointSubnetResourceIds.storage` and `.functionApp`: independent existing nondelegated subnets for Storage and app private endpoints.
- `privateDnsZoneResourceIds`: only `blob`, `table`, and `websites` are supported. Queue Storage is disabled.

`privateEndpointSubnetResourceIds` uses `storage` and `functionApp` keys, not the former `sharedResources` key. A prior shared placement maps the same subnet ID to both keys. There is no legacy alias. Inactive endpoint families need no subnet ID.

## Page and control dependencies

The Networking page follows Infrastructure and separates network access from Storage encryption. It begins with **Enable public access** (unchecked) and **Enable virtual network integration** (checked). Use checkboxes for binary settings and dropdowns for scoped choices.

- **Function App public access**: when enabled, show public scope and operator subnet choices. Selected-subnet access requires eligible `Microsoft.Web` sources. An empty selection fails closed. All networks exposes the public SCM path and a warning. Keep the control at the top of the page; show its scope/subnet choices under Inbound Access.
- **VNet integration**: the top-level switch reveals one existing same-region VNet selector for placement. Selecting a VNet scopes endpoint subnet choices; it does not configure outbound integration without the delegated subnet. Service-endpoint allowlists remain subscription-wide.
- **Inbound Access**: show public scope/subnet choices when public access is on. Show the Function App private-endpoint toggle when integration is on and public access is off. The app private endpoint has its own subnet and optional DNS integration. Public access off plus app private endpoint off is a valid headless configuration; it removes direct app/SCM access. The source README describes the private endpoint as on by default; verify that default against the current form before changing it.
- **Outbound Access**: show when integration is on. Select the delegated subnet in the shared VNet. There is no second VNet selector or integration toggle. The delegated subnet must differ from active private-endpoint subnets.
- **Connected Storage Network Access**: availability follows the integration toggle independently of app inbound access. With integration on, offer Public - all networks, Public restricted - service endpoints, and Private - private endpoints. With integration off, only Public - all networks is available and selected.

For Public restricted Storage, require an eligible source-subnet list including the outbound integration subnet. Default to that subnet only after subscription-wide inventory confirms a compatible Storage service endpoint. Display `VNet | subnet` and preserve full subnet IDs. Allow approved operator/recovery subnets from other VNets in this subscription-wide selector. Regional `Microsoft.Storage` endpoints must match the Storage region; `Microsoft.Storage.Global` permits supported cross-region choices. If the outbound subnet is ineligible, leave the default empty and retain the missing-outbound validation error.

For Private Storage, public access is disabled and Blob/Table private endpoints use their own subnet and optional DNS configuration. When integration is turned off, outputs enforce Public Storage and clear Storage endpoint placement, DNS bindings, and subnet allowlists. They also clear app endpoint placement and DNS. Show a warning; do not require the operator to change Storage before disabling integration.

## Inventory and DNS selectors

Use an existing same-region VNet and filter endpoint placement to nondelegated subnets. App and Storage endpoints have independent subnet selectors and independent DNS integration/subscription choices. They may share one nondelegated subnet or use separate subnets.

- Blob and Table DNS belong to Storage; websites DNS belongs to the app. No Queue endpoint is required.
- Show each DNS subscription/zone selector only when that resource has an active private endpoint and Azure Private DNS integration is enabled.
- The Storage DNS subscription dropdown reuses Host Pool subscription inventory and defaults to the Deployment Basics subscription. It may select another listed subscription for existing Blob/Table zones. Include subscription IDs in duplicate display names.
- App/Storage endpoint placement and outbound integration use inventory from the selected VNet. Restricted-public service-endpoint sources use their separate subscription-wide inventory and may include other VNets.
- Filtering a returned inventory does not stop API paging. Preserve partial-inventory warnings and direct users to parameter files when a required subscription/subnet is not listed.

The Portal should offer valid dependency choices, but the entry template remains responsible for rejecting disabled Storage without a private endpoint, missing integration for private/restricted Storage, and reuse of the delegated integration subnet for a private endpoint. These checks do not prove DNS, routes, firewall rules, or runtime connectivity.

## App Service constraints and form rationale

App Service permits public access alongside an app private endpoint, but `Microsoft.Web` service-endpoint access restrictions cannot be combined with an app private endpoint. To match the Azure Portal creation wizard, enabling any app public access makes the app private endpoint unavailable, including All networks. Hide the app private-endpoint controls while public access is on; clear hidden endpoint placement and DNS outputs. Turning public access off makes the optional app private endpoint available again.

The entry template rejects the unsupported Microsoft.Web subnet-rule combination. IP-based public restrictions alongside an app endpoint remain supported through parameter files, not a Portal IP grid. Advanced mixed-network policies and endpoint placement outside the form's selected VNet remain supported by the entry template; do not imply that re-exporting the simplified form preserves those advanced edits.

The form follows the Function App creation walkthrough without copying its separate master-networking switch or advanced mixed-Storage controls. Storage has no independent private-endpoint toggle in this form. Use a dropdown for dependency-limited Storage choices because Form View supports expression-valued allowed lists there, but not on OptionsGroup radio controls.

## Brownfield naming controls

The form's **Custom Naming (Advanced)** step is for brownfield host pools whose resource names do
not follow the shared convention. The Infrastructure Naming > Override resource names control
exposes Function App, Storage Account, and CMK identity overrides. The Session Host Resource
Naming section exposes the VM (`SHNAME`), OS disk (`SHNAME`), NIC (`SHNAME`), and availability-set
(`##`) patterns. The patterns must match existing VM/resource names where names are reused.

For tagged host pools, the Portal can prefill `namingConvention` and `identifier` from the host-pool
`hpNamingConvention` and `hpIdentifier` tags and prefill session-host resource patterns from tags
on the hosts resource group. For untagged pools, the form emits an empty convention object and
the shared naming library applies its canonical defaults. Do not add another hidden naming-policy
control; the existing defaults/fallback patterns are literal form values covered by tests.

The form validates global uniqueness for Function App and Storage names, validates `SHNAME` and
`##` tokens, and includes examples/warnings. Application Insights naming is generated and is not
changed by a custom Function App name. These are Portal implementation details; customer-facing
resource naming behavior belongs in the deployment guide.

For the custom naming step, the Function App name override is optional, globally unique, 2-60
alphanumeric/hyphen characters. The Storage override is optional unless the generated name is too
long, globally unique, 3-24 lowercase alphanumeric characters. Application Insights is generated
when monitoring is enabled; changing the Function App name does not change it. Each VM, OS disk,
and NIC pattern requires `SHNAME`; availability-set patterns require `##`. Session-host patterns
must match existing VM names when adopting hosts. The form validates tokens and uniqueness and
offers examples/warnings. Custom naming is unnecessary when host-pool and VM names already follow
the shared conventions.

The Infrastructure step contains the Function App managed-identity type and optional
user-assigned identity controls. Their device-cleanup visibility and permission requirements are
unchanged. Session-host identity and artifact-access identity choices remain with their respective
Session Hosts controls.

See [UI form rules](ui-form-rules.md) for repository-specific Form View constraints. These notes do not replace validation of the form output against the Bicep parameter contract or a live Portal render test when form controls change.
