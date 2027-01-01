[FederalAVD](../../README.md) › [Docs](../README.md) › [Plan](README.md) › Credentials
[Plan overview](README.md) · **Credentials**

# Credentials

## Secure deployment credential boundaries

Credentials must remain secure across every nested deployment, not just at the entry parameter or
final VM resource. The shared Run Command module accepts protected parameters as a secure object
with an `items` array. The shared VM module uses the same envelope for extensions, and the NetApp
account module accepts Active Directory settings as a secure object. ARM emits these contracts as
`secureObject`; arrays containing passwords must not be passed through ordinary deployment
parameters, even when their eventual resource field is named `protectedParameters` or
`protectedSettings`.

Callers unwrap these envelopes only at the final resource boundary. Public deployment parameters,
secret names, script arguments, and resource protected-field formats remain unchanged. Scripts and
customizations must still avoid printing credentials into stdout, stderr, or diagnostic logs.
Template updates protect future deployments; exposed values require credential rotation
and deployment-history remediation through the approved operator process.

The standard and automated host-pool deployment helpers use the same local administrator
credentials as their session hosts. The standalone FSLogix Storage helper uses the add-on's
manual administrator credentials or its existing credentials vault; direct deployments generate
credentials when those parameters are omitted. See the [FSLogix Storage guidance](../add-ons/fslogix-storage/deploy.md)
for vault prerequisites and redeployment behavior.

The helper receives security-resource-group RBAC Administrator permissions only when it also
receives Key Vault Crypto Officer for confidential VM disk encryption; the former lets cleanup
remove both assignments. Ordinary disk and storage CMK use separate encryption identities and
do not require these helper permissions. Other helper roles can still apply when resource groups
overlap. Earlier deployments may have left helper role assignments behind; inspect and remove
unneeded assignments through the approved operator process.

## Existing and newly created Key Vaults

The standard host-pool entry declares one conditional existing credentials vault for secure
`getSecret()` parameter references. Encryption vault IDs are passed to separately scoped CMK
modules; the encryption URI is constructed from the effective vault name and
`environment().suffixes.keyvaultDns`, matching the automated host-pool approach. The same existing
vault can serve both roles without duplicate vault declarations in the entry template.

No deduplicated vault collection or indexed dependency is needed. The former collection caused
Bicep to emit `existingKeyVaults[-1]` dependencies when no existing vault IDs were supplied.
References to shared-module outputs still establish implicit dependencies for newly created vaults.

Shared Services and both host-pool entries create at most one new Premium AVD vault and one
vault private endpoint. Existing credentials and encryption vault IDs remain independent and
take precedence for their roles; they may identify the same vault or different vaults. Any role
without an explicit existing ID uses the new combined vault when one is created.

Existing vault roles can be selected from separate accessible subscriptions. Disk CMKs require
the encryption vault to be in the session-host/Disk Encryption Set region; storage-only CMKs
can use a vault in another region. Shared Services does not impose a region restriction because
the consuming workload determines that requirement. Existing Standard vaults remain selectable
for software-backed keys; RSA-HSM keys require Premium. Selection does not grant vault access,
remove CMK prerequisites, or add Managed HSM support.

Standard host pools request creation with `deployKeyVault`; automated host pools create the
vault when `credentialsKeyVaultResourceId` is empty. Requested customer-managed encryption also
triggers creation when no applicable existing encryption vault is supplied. New CMK vaults
require soft delete and purge protection. There is one retention setting, `keyVaultRetentionInDays`,
and one complete-name override, `keyVaultNameOverride`. The generated name is hash-qualified,
for example `kv-avd-a1b2c3-use2`, without a secrets, encryption, or core token.
Existing vaults are not renamed, upgraded, merged, or populated with submitted credentials.
Neither host-pool entry
requires a standalone Shared Services deployment unless an upstream consumer needs its resources
first or shared resources have a separately owned lifecycle.

For customer-managed key parameters, see [Encryption keys](security-keys.md).

**Next:** [Plan overview](README.md).
