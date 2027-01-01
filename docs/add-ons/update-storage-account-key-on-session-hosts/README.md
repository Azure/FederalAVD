[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Update Storage Account Key on Session Hosts
**Overview**

# Update Storage Account Key on Session Hosts

## Overview

This add-on distributes a selected existing Azure Files storage account key to session hosts using
Entra ID storage-key authentication. It does not generate or rotate the key. Run it after an
operator changes a key, and verify every affected host and storage account.

## Plan

Identify every affected host and storage account, including Office and Cloud Cache accounts. Review
the [prerequisites and permissions](../fslogix-storage/key-distribution.md#prerequisites-and-permissions).

## Deploy

Publish and deploy the add-on through Template Specs. Select the storage account, key 1 or 2,
and the target VMs in the deployment resource group. See the [deployment steps](../fslogix-storage/key-distribution.md#deploy).

## Operate

Use the [two-key process and rotation safety guidance](../fslogix-storage/key-distribution.md#credential-storage-and-rotation-safety)
before regenerating a storage account key.

## Monitor

Check Run Command results for each selected session host and validate profile attachment. See
[validation guidance](../fslogix-storage/key-distribution.md#validate-and-troubleshoot).

## Troubleshoot

For credential-write failures, check host policy and Run Command error details using the
[troubleshooting guidance](../fslogix-storage/key-distribution.md#validate-and-troubleshoot).

## Reference

See [parameters](../fslogix-storage/key-distribution.md#parameters) for the VM, storage account,
and key-selection inputs. The template has no outputs.

**Next:** [Key distribution](../fslogix-storage/key-distribution.md).
