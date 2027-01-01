# FSLogix Form Parity Notes

Use these notes when changing the standard host-pool or standalone FSLogix Storage forms.

## Current Decisions

- All Azure Files callers use fixed AES256 Kerberos ticket encryption. See the
  [security guidance](../../../../docs/plan/fslogix-storage-design.md#azure-files-security-and-client-compatibility).
- The add-on can consume an existing Recovery Services vault/policy or create a shared regional
  vault in the operations resource group or a dedicated vault in the storage resource group.
  All FSLogix callers exclude Office container shares from backup enrollment. See the
  [add-on backup contract](../../../../docs/add-ons/fslogix-storage/backup.md#azure-files-snapshot-backup).

## Remaining Differences

The add-on can create Azure NetApp Files volumes beneath a new or existing account and capacity
pool. The host-pool form creates the account, pool, and volumes together, or configures session
hosts to use entirely existing volumes. It cannot create new volumes beneath an existing account
or capacity pool.

The add-on can deploy storage into an existing resource group. The host-pool workflow owns and
creates its generated storage resource group.

Treat these as ownership-model decisions, not automatic parity defects. Before adding either
capability to the host-pool form, confirm that the host-pool deployment should own resources below
an existing parent or inside an externally managed resource group.

## Workflow Boundaries

| Difference | Reason |
| --- | --- |
| Add-on selects an existing or future host-pool association | Storage deployment is independent of host-pool creation. |
| Add-on selects storage subscription, location, resource group, VNet, and subnet | It has no parent host-pool deployment from which to derive them. |
| Host pool reuses the session-host subnet for its temporary deployment VM | The subnet is already selected and must reach the same identity and storage endpoints. |
| Add-on selects storage authentication independently of external host join | It provisions storage, not consumer hosts; Entra Kerberos hybrid OSS can serve separately managed hybrid-Entra joined Citrix/VDI hosts. See the [external-host guidance](../../../../docs/add-ons/fslogix-storage/identity.md#external-citrix-or-vdi-hosts-with-entra-kerberos-and-oss). |
| Host pool derives compatible identity choices from session-host identity | Session-host identity is already known. |
| Host pool can configure existing storage without deploying it | It also owns session-host registry configuration. |
| Add-on does not configure session hosts | It only deploys and initializes storage. |

## Notes moved from the FSLogix Storage README

### Introduction

The Portal emits empty strings for unselected private endpoint subnet and DNS IDs, never placeholder
labels or null strings.

### Portal Form Behavior

The VNet inventory loads for private-endpoint placement as well as restricted public access.
Inactive or uninitialized Azure Files selections do not export retained storage networking values.

Redundancy dropdowns list only available SKUs, with an inline warning when the selected
Profile or Office SKU is unavailable. The existing Profile quota field blocks unavailable
SKUs, including inherited Office settings; dropdowns do not support custom validation rules.
There is no separate read-only validation textbox.

Options are sorted by VNet name. Each multiline option uses `VNETName | SubnetName` as its label,
with `Resource Group: ResourceGroupName | Region: VNetRegion` in its description. Different subnets in the same VNet remain
separate choices identified by their full subnet resource IDs.
Inventory, regional filtering, and pagination use explicit API transforms rather
than depending on raw response fields also being exposed. Publish the updated
form in a new Template Spec version before retesting in the Portal.

Region matching compares each subnet's parent VNet ID with the same-region VNet
ID list. Keep subnet variables outside nested VNet lambdas: the Portal runtime
does not resolve the outer `snet` variable there, causing a `startsWith` argument
type error and preventing input controls from rendering. Offline expression
tests include this observed lambda-scope limitation; live rendering is still required.
See the [common Portal connectivity model](../../../../docs/reference/parameters.md#secure-first-portal-connectivity).

Read named API transform outputs such as `.transformed.subnets`, not the bare
`.transformed` container. The Portal API-control resolver treats that bare name
as a raw response property. A constant `loaded` transform marks successful
inventory completion, including a successfully returned empty inventory.

When host-pool naming is not selected or no naming tag is available, the Portal emits an empty
convention object and the shared naming library applies the canonical defaults. The output must
not read defaults from the hidden naming-policy control before it initializes; doing so can leave
the initial form page blank and break step navigation.
The editable shared-storage identifier uses a literal default checked against the canonical
policy by Pester, rather than a runtime hidden-control lookup.

Internal control IDs and deployment parameter names are unchanged.

After publishing an updated Template Spec, smoke-test the form in Azure Portal. Confirm that the
storage-key path can advance past this step without VM selections, then switch to AD DS, Entra
Domain Services, and both Entra Kerberos options and verify the VM controls are required. Also test
switching back to storage keys after filling the controls: downloaded parameters must not retain
the hidden subnet or temporary-resource overrides. For Azure NetApp Files, verify the VM OU control
is still shown and required.
