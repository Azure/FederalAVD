[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md)

# FSLogix Storage overview

## Overview

The FSLogix Storage add-on deploys Profile and Office storage outside the lifecycle of a host pool.
Use it for Azure Files or Azure NetApp Files that will be shared by host pools or reused for storage
expansion.

It supports Azure Files private or public network access, Azure NetApp Files delegated volumes,
identity and NTFS configuration, customer-managed keys, diagnostics, and optional Azure Files
snapshot backup. Office container shares are excluded from shared backup enrollment.

The standalone add-on, standard host pools, and automated host pools compose the same shared
FSLogix orchestration module. Existing storage can be adopted while preserving owner-managed
networking and access controls.

**Next:** [Plan FSLogix Storage](plan.md)
