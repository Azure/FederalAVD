[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Build
**Overview** · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Image Build

## Overview

FederalAVD provisions a Windows build VM, applies selected software and optimizations, generalizes Windows, and publishes a version to Azure Compute Gallery. Bicep orchestrates provisioning and cleanup; VM customizations run through Azure VM Run Commands. The workflow does not use Azure VM Image Builder service. For a tool comparison with Packer and AIB, see [Image build approach](../../plan/architecture.md#image-build-approach).

[Image Management](../image-management/README.md) can provide the gallery, artifact and log storage, identity, and build resource group.

## In this guide

- [Overview](README.md) - Image build lifecycle and resources.
- [Plan](plan.md) - Prerequisites, choices, and security.
- [Deploy](deploy.md) - Deploy using the portal.
- [Operate](operate.md) - Validate and rebuild images.
- [Monitor](monitor.md) - Build progress and logs.
- [Troubleshoot](troubleshoot.md) - Build and storage failures.
- [Reference](reference.md) - Template parameters and settings.
- [VDI optimization](reference-vdi-optimization.md) - Profiles and verification.

**Next:** [Plan](plan.md).
