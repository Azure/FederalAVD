# Third-Party Software and Administrative Templates

FederalAVD is an open-source Azure Virtual Desktop deployment and automation solution developed by Microsoft Cloud Solution Architects to support deployments across Azure Commercial and supported US Government clouds, including disconnected and air-gapped environments.

To simplify deployment and support environments with restricted internet connectivity, FederalAVD may include or distribute original software installers, administrative templates, supporting dependencies, and other deployment prerequisites from Microsoft and third-party vendors.

These components may be provided directly within the repository, downloaded from official vendor sources during artifact preparation, or included in offline packages published through GitHub Releases.

## Ownership and Licensing

Third-party software and administrative templates remain the property of their respective owners and are subject to their applicable license terms.

FederalAVD does not relicense or claim ownership of vendor-provided components. Some
administrative-template snapshots select and repackage unchanged vendor files into a smaller
English-language subset; their inventories identify the source and retained files.

The repository's MIT License applies to FederalAVD-developed content covered by that license. It does not replace, supersede, or grant additional rights under the licenses applicable to separately distributed vendor software.

Distribution of a component through FederalAVD does not independently establish permission to redistribute that component. Redistribution must be authorized under the applicable license terms or other valid permission.

Maintainer approval, public availability, checksums, and valid signatures do not themselves
establish redistribution authorization. Maintainers should review applicable terms and record
unresolved questions for each component and distribution method.

Users must comply with the applicable licensing, deployment, and usage requirements for each component.

## Software Integrity and Provenance

FederalAVD's artifact management processes are designed to preserve the integrity and traceability of distributed software.

Depending on the component and distribution method, these processes may include:

- Acquisition from official vendor distribution sources.
- Preservation of original installers and individual administrative-template files, including
  selected files repackaged as a subset.
- Recording software versions, source locations, and acquisition information.
- SHA-256 checksums and file inventories.
- Digital signature verification where supported.
- Controlled artifact updates and publication workflows.

These measures support software integrity and traceability but do not replace vendor licensing requirements or constitute a guarantee of software suitability.

## Offline and Air-Gapped Distribution

FederalAVD supports packaging selected software prerequisites for deployment into environments without direct internet connectivity.

Offline packages may include Microsoft runtime components, Azure Virtual Desktop prerequisites, administrative templates, and other supporting software.

The inclusion of a component in an offline package does not change its licensing requirements.

Organizations deploying these packages are responsible for validating applicable software licenses, reviewing package contents, and following their approved software transfer and security procedures.

## Support and Responsibility

FederalAVD provides deployment automation and configuration guidance but does not replace the licensing, support, or servicing arrangements provided by individual software vendors.

Microsoft and third-party components remain subject to their respective vendor support policies.

FederalAVD's custom automation is maintained through its GitHub project and is not a separately supported Microsoft product.
