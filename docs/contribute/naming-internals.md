[FederalAVD](../../README.md) › [Docs](../README.md) › [For maintainers](README.md) › Naming internals
[For maintainers](README.md) · **Naming internals**
**For maintainers.** This page explains FederalAVD internals for people changing the code.

# Naming internals

## Naming Convention Internals

> **Audience:** contributors extending or debugging the naming logic. Operators deploying the template only need the parameter descriptions and the table above. For the full naming reference, see [Naming Convention](../reference/naming-convention.md).

All resource names are assembled from an ordered array of **components** — named slots that the engine fills with resource-type abbreviations, location abbreviations, static labels, and per-resource differentiators. The active convention is controlled by the `namingConvention` parameter object.

### Key concepts

| Concept | Description |
| --- | --- |
| components array | Ordered list of component names (esourceType\, `purpose`, \location\, \workload\, \nvironment\, \reeform1\, \reeform2\, one\) |
| purpose | Per-resource differentiator (e.g., \vd-01\, \sec\, \control-plane\) — set automatically by the engine for each resource; no direct CAF equivalent |
| RT-first | esourceType\ is the first non-one\ component — produces \dpool-avd-use\ style names |
| RT-last | esourceType\ is the last non-one\ component — produces \vd-use-vdpool\ style names |

### CAF-aligned default

The default `namingConvention` value produces names following `{resourceType}-avd-{purpose}-{location}` via the same `cnv()` user-defined function used for all resources. This is CAF-aligned but not a strict CAF implementation: CAF does not define a `purpose` component.

### Custom naming path

The `cnv()` user-defined function maps each component name to its value, filters out empty values, and joins with the configured delimiter. The same function is called for every resource, with only the `purpose` argument varying per resource.

### Add-on convention inference

Session Host Replacer and Session Hosts consume the shared naming convention. Their forms read
the existing host pool's `hpNamingConvention` and `hpIdentifier` tags rather than inferring
component order from the resource name. Storage Quota Manager is independent of host pools:
its form uses shared CAF-aligned defaults and explicit naming controls. Its identifier defaults
to the Function App resource group name, and it adds no automatic host-pool parent tags.

### Implementation location

The public naming interface lives in [naming.bicep](../../deployments/shared/modules/orchestration/naming/naming.bicep);
its implementation lives in [internal.bicep](../../deployments/shared/modules/orchestration/naming/internal.bicep).
Standard and automated host pools and the dedicated PoC import `hostPoolNames`;
standalone FSLogix storage imports the focused `fslogixNames` bundle.
AVD Shared Services, Image Management and other deployment families consume the
same canonical library and convention. See the
[location and bundle contract](../../deployments/shared/modules/orchestration/naming/README.md#explicit-locations-and-naming-bundles).

See the [shared naming maintainer guide](../../deployments/shared/modules/orchestration/naming/README.md).

**Next:** [For maintainers](README.md).
