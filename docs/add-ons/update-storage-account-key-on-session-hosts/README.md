[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Update Storage Account Key on Session Hosts
**Overview**

# Update Storage Account Key on Session Hosts

This add-on distributes a selected existing Azure Files storage account key to session hosts using
Entra ID storage-key authentication. It does not generate or rotate the key. Run it after an
operator changes a key, and verify every affected host and storage account.

## Deploy and operate

Publish and deploy the add-on through Template Specs. Select the storage account, key 1 or 2,
and the target VMs in the deployment resource group. For prerequisites, permissions, parameter
details, rotation safety, and validation, see the
[key distribution guide](../fslogix-storage/key-distribution.md).

**Next:** [Key distribution](../fslogix-storage/key-distribution.md).
