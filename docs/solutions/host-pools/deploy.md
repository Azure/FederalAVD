[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[Overview](README.md) · [Plan](plan.md) · **Deploy** · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Host pools: Deploy

## Deploy with the portal form

Use the **AVD Host Pool** Template Spec form for every first deployment; [publish deployment forms](../../get-started/README.md#3-prepare-the-repository-and-publish-deployment-forms) first.

1. In the target subscription, open **Template Specs**, select **AVD Host Pool**, its version, and **Deploy**.
2. Complete the form using the choices below; select existing resources or create supported resources.
3. Select **Review + create**, validate, and select **Create**.
4. After submission, select **Download template and parameters**. Keep the parameters under
   `customer/parameters/hostpools/` for subsequent deployments; do not store plaintext secrets there.
5. Review the deployment and its nested operations, then complete [After deployment](#after-deployment).

**Infrastructure-only option:** The form requires at least one VM. To deploy infrastructure without
hosts, set `sessionHostCount` to `0` in an exported or sample parameter file and deploy it using
[PowerShell or Azure CLI](#redeploy-with-powershell-or-azure-cli), then add hosts with the
[Session Hosts add-on](../../add-ons/session-hosts/README.md). Some selected features can
still create a temporary deployment-helper VM.

## Redeploy with PowerShell or Azure CLI

Run these examples from the repository root after signing in to the appropriate cloud and selecting
the subscription. Use the validated parameter file exported from the Template Spec form. If the
form is unavailable, copy and customize the [minimal Entra ID sample](../../../deployments/hostpools/parameters/sample-minimal-entraid.hostpool.parameters.json)
under `customer/parameters/hostpools/`; never edit the tracked sample directly.

```powershell
$paramFile = 'mycompany.hostpool.parameters.json'
$deploymentName = [System.IO.Path]::GetFileNameWithoutExtension($paramFile)
New-AzSubscriptionDeployment `
  -Location '<region>' `
  -TemplateFile '.\deployments\hostpools\hostpool.json' `
  -TemplateParameterFile ".\customer\parameters\hostpools\$paramFile" `
  -Name $deploymentName
Get-AzSubscriptionDeployment -Name $deploymentName
```

```bash
PARAM_FILE="mycompany.hostpool.parameters.json"
DEPLOYMENT_NAME="${PARAM_FILE%.json}"
az deployment sub create \
  --location '<region>' \
  --template-file ./deployments/hostpools/hostpool.json \
  --parameters @./customer/parameters/hostpools/$PARAM_FILE \
  --name "$DEPLOYMENT_NAME"
```

Provide required secure credentials through the chosen deployment method or an approved existing
Key Vault, not plaintext parameter files. For example, to update an existing credentials vault:

```powershell
$keyVaultName = '<credentials-key-vault>'
Set-AzKeyVaultSecret -VaultName $keyVaultName -Name 'VirtualMachineAdminPassword' `
  -SecretValue (Read-Host 'Session host local administrator password' -AsSecureString)
Set-AzKeyVaultSecret -VaultName $keyVaultName -Name 'VirtualMachineAdminUserName' `
  -SecretValue (Read-Host 'Session host local administrator username' -AsSecureString)
```

Domain-joined deployments can also require the `DomainJoinUserPrincipalName` and
`DomainJoinUserPassword` secrets. See [host-pool parameters](../../reference/parameters.md) and the
[Template Spec reference](https://learn.microsoft.com/azure/azure-resource-manager/templates/template-specs).

## Shared workspace serialization

Deploy host pools that register with the same workspace **serially**: concurrent read-modify-write
updates can lose an application-group reference. Existing feed and global networking remains under
Shared Services ownership unless explicitly selected for management. `FeedAndHostPool` or `All`
private routes can update an existing workspace's feed settings and affect every registered pool.

## After deployment

1. Follow [Validate your deployment](../../get-started/README.md#5-validate-your-deployment): check deployment
   operations, registered hosts, and a real user connection.
2. Verify that the intended users belong to the selected group and have access to the desktop
   application group. If assigning additional users, grant **Desktop Virtualization User** at the
   application-group scope.
3. If FSLogix is configured, verify storage access and that a test profile attaches and persists
   across sign-out and sign-in.
4. If monitoring is enabled, verify expected Log Analytics data and diagnostics, then configure the
   required [alerts](../../add-ons/avd-alerts/README.md).
5. If backup is enabled, verify the policy and protected items and test the recovery procedure.

For failures, see [Troubleshooting](../../troubleshoot/README.md#session-host-and-connection-troubleshooting).

**Next:** [Operate](operate.md).
