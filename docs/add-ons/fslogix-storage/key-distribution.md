[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › FSLogix Storage
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Identity](identity.md) · [Backup](backup.md) · **Key distribution**

# Distribute a storage account key to session hosts

The Update Storage Account Key on Session Hosts add-on pushes a selected **existing** Azure Files
storage account key to session hosts through VM Run Command. It does not generate, regenerate, or
rotate storage account keys. Use it after an operator changes or rotates a key used by the
Entra ID-only FSLogix Azure Files storage-key authentication path. Identity-based SMB
authentication does not use this key-distribution path.

## Prerequisites and permissions

- Identify every running session host that needs the credential. The selected VMs must be in the
  compute resource group where the template is deployed; an empty VM list updates no hosts.
- Identify each Azure Files storage account, including separate Profile, Office, and Cloud Cache
  remote accounts where applicable. The storage account may be in a different resource group or
  subscription accessible to the deployment.
- The deployment principal needs permission to deploy in the compute resource group, execute
  VM Run Commands, and list the selected storage account's keys. Virtual Machine Contributor and
  Reader and Data Access are the documented role choices for VM and key access, respectively.
  An operator who separately regenerates a key needs appropriate key-management permissions,
  such as Storage Account Key Operator Service Role.
- PowerShell on the hosts must allow `Add-Type`, and effective local, domain, and MDM policy must
  permit Credential Manager storage, including any required restart.

## Deploy

1. Publish the Template Spec with [`New-TemplateSpecs.ps1`](../../../tools/New-TemplateSpecs.ps1).
   `-CreateAddOns $true` is the default; `-AddOns` can narrow publication to the catalog purpose
   `update-storage-account-key-on-session-hosts`.
2. In **Template Specs**, open **AVD Update Storage Account Key on Session Hosts**, choose the
   compute resource group and session hosts, the storage account, and key 1 or 2. Submit the
   deployment. The Portal form defaults to key 1.
3. Export the working template and parameters for repeat deployments, or use a parameter file:

   ```powershell
   New-AzResourceGroupDeployment `
       -ResourceGroupName '<compute-resource-group>' `
       -TemplateFile '.\deployments\add-ons\updateStorageAccountKeyOnSessionHosts\main.json' `
       -TemplateParameterFile '<parameter-file>'
   ```

The [add-on cover](../../../deployments/add-ons/updateStorageAccountKeyOnSessionHosts/README.md)
also provides Blue Buttons for Azure Commercial and Government.

## Parameters

| Parameter | Type | Default | Allowed / limits | Description |
| --- | --- | --- | --- | --- |
| `vmNames` | array | `[]` | VM names in the deployment resource group | Session hosts that receive the credential; an empty list runs no commands. |
| `location` | string | Deployment resource group's location | Azure location | Location for the VM Run Command resources. |
| `storageAccountResourceId` | string | Required | Existing storage account resource ID | Account whose key is retrieved and distributed. |
| `storageAccountKey` | int | Required | `1` or `2`; Portal defaults to `1` | Selects the existing account key to distribute. |

The template has no outputs.

## Credential storage and rotation safety

With separate Profile and Office accounts, run the add-on for each account whose key must be
distributed, including remote accounts used for failover. The account FQDN identifies the
credential: updating Profile does not update Office. Use the same target session-host scope
and verify both container types after the key change.

Follow the [two-key process](https://learn.microsoft.com/en-us/azure/storage/common/storage-account-keys-manage):
distribute and verify an alternate key on every consumer before an operator regenerates the old
key. Regeneration can disrupt other clients and invalidate SAS tokens signed with that key.
Session-host initialization selects key 1; this add-on can distribute either key.

The embedded, self-contained script uses native `CredWriteW`, not a password-bearing `cmdkey`
command line. It writes a domain-password credential for `<account>.file.<cloud storage suffix>`
with user `localhost\<account>` and local-machine persistence under SYSTEM. Keys beginning with
`/` and other valid Base64 characters are credential data, not switches. A credential-write
failure fails Run Command. The script is embedded through `loadTextContent()`; it does not
download a helper from the internet. Session-host initialization uses an aligned native writer.

## Validate and troubleshoot

Use an isolated session host and run the native credential function through Azure Run Command
under SYSTEM, not interactively as an administrator, which writes that administrator's
credential set. First use a unique dummy target ending in `.invalid` and dummy passwords with
a leading slash, a middle slash, and no slash. Write the same target twice to test replacement;
confirm every write completes without a prompt, then remove only the dummy target with
`cmdkey /delete:<dummy-target>`. Copy only `Set-StorageAccountCredential` from
[`Update-StorageAccountCredential.ps1`](../../../deployments/shared/scripts/Update-StorageAccountCredential.ps1)
into the test script. Never put real keys in test script literals or diagnostic output.

Then test a fresh Entra ID/Azure Files host deployment and profile attachment using an actual
leading-slash key, including Cloud Cache remote storage when used. Verify registration, attachment
after reboot and policy refresh, and selected-key redistribution to existing hosts. On a
disposable VM whose credential-storage policy disallows the operation, confirm that native
errors fail Run Command clearly. Review process-creation telemetry using dummy values only.

If a credential write fails, check the Run Command identity, `Add-Type`, effective credential
storage policy, any required restart, and Run Command error details. Offline tests do not prove
effective Windows policy, SMB authentication, or deployment success. Live deployment and
validation remain necessary in the target environment.

**Next:** [FSLogix Storage reference](reference.md)
