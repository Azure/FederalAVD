[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Host Pools
[**Home**](../../../README.md) | [**Quick Start**](../../get-started/README.md) | [**Host Pool Deployment**](README.md) | [**Image Build**](../../image-build.md) | [**Artifacts**](../../artifacts-guide.md) | [**Features**](../../reference/features.md) | [**Parameters**](../../reference/parameters.md) | [**Compliance**](../../plan/compliance/README.md) | [**BCDR**](../../plan/bcdr.md)

# Host Pool Deployment Guide

Use this guide to deploy a **standard-management** Azure Virtual Desktop (AVD) host pool. You own
the session-host VM lifecycle; the separate automated option uses a different management model.
For detailed template inputs and examples, see the [Host Pool Template Reference](../../../deployments/hostpools/README.md).

## Before you start

- [ ] Complete the [quick-start prerequisites](../../get-started/README.md#2-check-prerequisites), including permissions and licensing.
- [ ] Choose pooled or personal hosts and review [host-pool management approaches](../../plan/host-pool-types.md). The management approach cannot be changed after creation.
- [ ] Identify the subscription, regions, VNet, subnet, DNS, and required outbound connectivity.
- [ ] Decide whether to use a marketplace image, an existing gallery image, or a new custom image.
- [ ] Decide how identity, user access, FSLogix, encryption, monitoring, and backup will be managed.
- [ ] Keeping the form's default AD DS join? Prepare the domain-join account, OU permissions and DNS in [Domain and feature prerequisites](#domain-and-feature-prerequisites).
- [ ] Identify any resources that must preexist or have separately owned lifecycles; see [deployment dependencies](../../get-started/README.md#path-c--build-and-customize).

For Secret or Top Secret, use a standard host pool and the [air-gapped deployment checklist](../../plan/air-gapped-clouds.md#deploy-step-by-step).
For a disposable demonstration instead, use the [Standard PoC](../../get-started/README.md#path-a--try-federalavd).

## Recommended first production choices

| Form area | Form default | Change it when |
| --- | --- | --- |
| Identity | AD DS join with manual credential entry | Use Entra ID for cloud-only joined hosts, or Entra Domain Services for a managed-domain design. AD DS requires domain-controller connectivity and domain-join credentials. |
| Image | Marketplace Windows 11 multi-session Microsoft 365 image for pooled hosts | Use a gallery image when reusing an existing image, or build a custom image for a managed image lifecycle. Personal pools default to the Windows 11 Enterprise offer and SKU. |
| FSLogix | Deploy storage; Premium Azure Files with Provisioned v2 | Clear deployment if profiles aren't needed. Choose Standard/Legacy when your workload and cost model favor HDD/pay-as-you-go, and validate SKU availability. |
| Security: public access and private endpoints | Private connectivity; public access disabled and private endpoints enabled for newly created PaaS resources | Use restricted service endpoints when private endpoints are unavailable and the subnet and DNS design is approved. Unrestricted public access needs an explicit approved design. |
| Disk encryption keys | HSM-backed double encryption | Use `PlatformManaged` or another CMK mode when policy allows. Confidential VMs do not support double-encryption modes. |
| Monitoring | Enable AVD Insights and create monitoring resources | Reuse approved workspace, DCR, and DCE resources; disable only when permitted by the monitoring and policy design. |
| Backup | Enable Azure Backup and create a Recovery Services vault as needed | Reuse an approved vault or disable backup when the recovery design does not require it. |

**Portal baseline and Bicep minimal defaults:** The Portal form defaults to HSM-backed disk double encryption and backup and collects the inputs those settings need. Direct Bicep uses minimal defaults (`PlatformManaged`, `recoveryServices: false`) to reduce required parameters; download and reuse Portal-generated parameters to keep those selections in code. The form also defaults new Profile Azure Files to Premium/Provisioned v2; direct Bicep defaults to Standard/Legacy.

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
[Session Hosts add-on](../../../deployments/add-ons/sessionHosts/README.md). Some selected features can
still create a temporary deployment-helper VM.

## Common choices

### Identity

Choose the session-host join and authentication method that matches your identity, DNS, and FSLogix
design. The standard deployment supports AD DS, Microsoft Entra Domain Services, Entra ID, and
Entra Kerberos cloud-only or hybrid configurations. Select the Entra security groups that should
receive desktop access, and prepare the appropriate credentials or existing credentials vault.
See [identity parameters](../../../deployments/hostpools/README.md#identity--authentication) and the
[identity solutions overview](../../reference/features.md#identity-solutions).

![Identity picker: Active Directory Domain Services and Entra Domain Services use domain-joined hosts; Entra Kerberos hybrid, Entra Kerberos cloud-only and Entra ID storage keys use Entra-joined hosts. AD DS is the only option for Azure NetApp Files, cloud-only Entra Kerberos is Azure Commercial only, and with storage keys every host can open every profile.](../../images/identity-profile-storage.png)

In the Portal form, choose **Session Host Join Type** under **Session Hosts > Virtual Machine Identity**. For **Microsoft Entra joined** hosts that use FSLogix, also choose **FSLogix Authentication Method** on **User Profiles**. The form sets `identitySolution` from those choices.

For Microsoft Entra joined hosts, the standard form does not turn on single sign-on: add `enablerdsaadauth:i:1` to **Custom RDP properties** and configure [Entra single sign-on](https://learn.microsoft.com/en-us/azure/virtual-desktop/configure-single-sign-on).

For Entra-joined session hosts, choose the sign-in role assigned to the desktop groups on the hosts resource group:

| Session Host Sign-in Role | Behavior |
| --- | --- |
| Virtual Machine User Login (built-in) | Default. Includes VM sign-in plus read access to the VMs and their network resources. |
| Create Session Host Login role | Creates a subscription-scoped custom role named `Session Host User Login (<subscription ID>)` with only `Microsoft.Compute/virtualMachines/login/action`. |
| Use an existing custom role | Selects a custom role available at the hosts subscription that includes the VM sign-in permission. |

Session host configuration pools don't need this role; the standard host pool does.

Switching an existing pool to a custom role leaves its Virtual Machine User Login assignment in place; remove it manually.

To share one role across subscriptions, create it once with the subscriptions or one management group in its assignable scopes, then choose Use an existing custom role.

Create Session Host Login role requires `Microsoft.Authorization/roleDefinitions/write` (Owner or User Access Administrator). See [Microsoft Learn](https://learn.microsoft.com/en-us/azure/role-based-access-control/custom-roles#who-can-create-delete-update-or-view-a-custom-role).

### Image

Choose a region-available marketplace image or an existing Azure Compute Gallery image definition or version.
A nonempty `customImageResourceId` selects a gallery image instead of marketplace inputs. To build
your own image, deploy Image Management, upload the required artifacts, and run Image Build first;
Image Management can also host runtime customization artifacts without an image build.
Use `sessionHostCustomizations` to run selected artifacts from Image Management storage at host deployment; see the [Artifacts Guide](../../artifacts-guide.md).
See [image parameters](../../../deployments/hostpools/README.md#extended-parameter-guidance) and the
[Image Build guide](../../image-build.md).

If you build a custom image, select the [VDI optimization profile](../../image-build.md#choose-a-vdi-optimization-profile) that matches this pool type: Persistent for personal, NonPersistent for pooled.

![Match your image to your pool: Persistent for personal hosts patched in place, NonPersistent for pooled hosts replaced from a new image; do not put a NonPersistent image on personal hosts.](../../images/match-image-to-pool.png)

| Parameter | Use |
| --- | --- |
| `imagePublisher`, `imageOffer`, `imageSku` | Marketplace image, for example `MicrosoftWindowsDesktop`, `office-365`, `win11-25h2-avd-m365` |
| `customImageResourceId` | Compute Gallery image definition ID (uses its latest version) or image-version ID (pins that version) |
| `customImageLicenseType` | `Windows_Client` or `Windows_Server` for a gallery image |

### FSLogix storage

For pooled hosts, choose Azure Files or Azure NetApp Files, or use approved existing storage where
supported. For a separately owned or shared profile-storage lifecycle, deploy the
[FSLogix Storage add-on](../../../deployments/add-ons/fslogixStorage/README.md) first and supply its
Profile and applicable Office Azure Files account outputs in role/shard order, or its NetApp
volume outputs in Profile-then-Office order. For new NetApp volumes, the Portal
defaults to restricting NTFS access to selected AD DS security groups
synchronized to Microsoft Entra ID. Desktop assignment groups are separate.
Verify that selected user and optional administrator group names resolve to the
intended AD DS groups; the helper does not compare the selected Entra object IDs
with AD SIDs. You can explicitly select standard access to use Authenticated
Users and Creator Owner instead. NetApp group restrictions do not shard volumes.
Existing storage keeps its own networking and access configuration; validate DNS, permissions,
and session-host access.
See [storage parameters](../../../deployments/hostpools/README.md#storage) and the
[Entra Kerberos cloud-only](../../entra-kerberos-cloud-only.md) or [hybrid](../../entra-kerberos-hybrid.md) guides.

### Security and Zero Trust

Choose encryption, private connectivity, and public-access settings independently for the services
your deployment creates. The full host-pool orchestrator can create or adopt shared Key Vaults and
other shared services; deploy standalone Shared Services when resources must preexist and no
approved resource is available, or when they need separate ownership. Private endpoints require
appropriate subnets, DNS, and authorized access paths; a private DNS zone alone does not establish a
security boundary.
See [standard host-pool networking](../../reference/parameters.md#standard-host-pool-networking) and
[data-plane roles and CMK](#data-plane-roles-and-cmk).

### Monitoring

Enable monitoring when required, or select approved existing Log Analytics, data collection rule
(DCR), and data collection endpoint (DCE) resources. Policy-governed subscriptions may require the
workspace before other resources are deployed. Validate ingestion and alerts after deployment.
See [monitoring parameters](../../../deployments/hostpools/README.md#monitoring) and [AVD Alerts](../../avd-alerts.md).

### Reuse shared resources

Select existing resources in the form or supply the corresponding parameters:

| Resource | Portal control | Host-pool parameter |
| --- | --- | --- |
| AVD workspace | **Workspace Creation Option → Update an existing Workspace** | `existingFeedWorkspaceResourceId` |
| Monitoring (LAW, DCR, DCE) | **Use Existing Monitoring Resources** | `existingLogAnalyticsWorkspaceResourceId`, `existingAVDInsightsDataCollectionRuleResourceId`, `existingDataCollectionEndpointResourceId` |
| Credentials Key Vault | **Credentials source → Key Vault** | `existingCredentialsKeyVaultResourceId` |
| Encryption Key Vault | **Key Vault for Encryption Keys → Use an existing Key Vault** | `existingEncryptionKeyVaultResourceId` |
| Recovery Services vault | **Use Existing Recovery Services Vault** | `existingVmBackupVaultResourceId` (personal) or `existingFilesBackupVaultResourceId` (pooled) |

For later host pools, retain the deployment outputs `workspaceResourceId`,
`credentialsKeyVaultResourceId`, `encryptionKeyVaultResourceId`, `logAnalyticsWorkspaceResourceId`,
`avdInsightsDataCollectionRuleResourceId`, `dataCollectionEndpointResourceId`,
`fslogixBackupVaultResourceId`, `fslogixBackupPolicyName`, and `fslogixBackupPolicyResourceId`.
Conditional outputs can be empty. For a pooled existing vault, select its policy name in the form
or set `existingFilesBackupPolicyName` in the parameter file.

### Backup

Choose backup according to the host-pool type and your recovery objectives. Personal-host backups
protect VMs; pooled Azure Files FSLogix backup protects eligible Profile shares, not pooled VMs.
Office shares are excluded from FSLogix backup enrollment, and Azure NetApp Files uses its own
recovery capabilities. See [backup parameters](../../../deployments/hostpools/README.md#backup) and
[business continuity and recovery](../../plan/bcdr.md).

On **Operations and Monitoring**, the Portal defaults Profile backup on for newly deployed pooled
FSLogix Azure Files storage. Clear the checkbox to opt out. Existing storage and Azure NetApp Files
need separate backup. Backup enables storage account key access and can incur costs. Direct template
deployments still default backup off.

| Host pool | `recoveryServices` | Use existing vault in form? | Result |
| --- | --- | --- | --- |
| Personal | `true` | No | Create a vault and back up VM OS disks |
| Personal | `true` | Yes | Use `existingVmBackupVaultResourceId` and back up VM OS disks |
| Pooled | `true` | No | For newly deployed Azure Files FSLogix storage, create a shared vault and back up Profile shares |
| Pooled | `true` | Yes | For newly deployed Azure Files FSLogix storage, use `existingFilesBackupVaultResourceId` and its policy to back up Profile shares |
| Either | `false` | Not applicable | Do not configure backup for that pool |

**Soft-delete fallback:** New Azure Files FSLogix accounts enable share soft delete whether or not a
Recovery Services vault is configured. `fslogixSoftDeleteRetentionDays` controls the separate
share-deletion retention window; it does not replace backup snapshots. Existing accounts retain
their own settings. The form's **Use Existing Recovery Services Vault** control is not a
`useExistingRSV` template parameter.

## After deployment

1. Follow [Validate your deployment](../../get-started/README.md#5-validate-your-deployment): check deployment
   operations, registered hosts, and a real user connection.
2. Verify that the intended users belong to the selected group and have access to the desktop
   application group. If assigning additional users, grant **Desktop Virtualization User** at the
   application-group scope.
3. If FSLogix is configured, verify storage access and that a test profile attaches and persists
   across sign-out and sign-in.
4. If monitoring is enabled, verify expected Log Analytics data and diagnostics, then configure the
   required [alerts](../../avd-alerts.md).
5. If backup is enabled, verify the policy and protected items and test the recovery procedure.

For failures, see [Troubleshooting](../../troubleshoot/README.md#session-host-and-connection-troubleshooting).

## Scale and update

### Scaling plans

Set `deployScalingPlan` to `true` and configure the Pooled or Personal schedules shown by the form.
Standard-management pools use power-management autoscale. Review capacity, scaling-plan exclusion
tags, and force-logoff settings before enabling a plan; autoscale can alter drain mode and a forced
sign-out can discard unsaved work.

Each pool type supports up to seven named schedules. Schedule names are case-insensitively unique,
and a weekday can belong to only one schedule; unassigned days continue the preceding off-peak
behavior until another schedule enters ramp-up. Each row defines its own phases and settings; the
template does not create a default schedule.

Pooled ramp-down has separate force-logoff, wait, notification, and stop-host settings. When force
logoff is enabled and a direct deployment omits the wait and message, the template uses 30 minutes
and the message "Save your work and sign out. This session host is being removed by autoscale.";
when disabled, it ignores the supplied wait and submits zero wait and no message. When force logoff
is enabled, pooled ramp-down waits must be 0–120 minutes.
Personal schedules instead set disconnect and logoff actions per phase. Use strict `HH:mm` times;
personal waits are 0–360 minutes and actions are `None`, `Deallocate`, or `Hibernate`.
`rampUpAutoStartHosts` accepts `None`, `WithAssignedUser`, or `All`. Hibernate requires a compatible
image and VM size, and is not supported with FSLogix or App Attach.

For scripted deployments, supply a complete `scalingPlanPooledSchedules` or
`scalingPlanPersonalSchedules` array when scaling is enabled. For example:

```json
{
  "deployScalingPlan": { "value": true },
  "scalingPlanExclusionTag": { "value": "ScalingPlanExclusion" },
  "scalingPlanPersonalSchedules": {
    "value": [{
      "name": "Weekdays",
      "daysOfWeek": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"],
      "rampUpStartTime": "08:00",
      "rampUpAutoStartHosts": "WithAssignedUser",
      "rampUpStartVMOnConnect": "Enable",
      "rampUpMinutesToWaitOnDisconnect": "0",
      "rampUpActionOnDisconnect": "None",
      "rampUpMinutesToWaitOnLogoff": "0",
      "rampUpActionOnLogoff": "None",
      "peakStartTime": "09:00",
      "peakStartVMOnConnect": "Enable",
      "peakMinutesToWaitOnDisconnect": "0",
      "peakActionOnDisconnect": "None",
      "peakMinutesToWaitOnLogoff": "0",
      "peakActionOnLogoff": "None",
      "rampDownStartTime": "17:00",
      "rampDownStartVMOnConnect": "Disable",
      "rampDownMinutesToWaitOnDisconnect": "30",
      "rampDownActionOnDisconnect": "Deallocate",
      "rampDownMinutesToWaitOnLogoff": "30",
      "rampDownActionOnLogoff": "Deallocate",
      "offPeakStartTime": "20:00",
      "offPeakStartVMOnConnect": "Disable",
      "offPeakMinutesToWaitOnDisconnect": "30",
      "offPeakActionOnDisconnect": "Deallocate",
      "offPeakMinutesToWaitOnLogoff": "30",
      "offPeakActionOnLogoff": "Deallocate"
    }]
  }
}
```

Session time limits are separate Windows policies; choose a policy owner such as GPO, Intune, or the
[session-host policy artifact](../../../customer-examples/artifacts/Configure-AVDSessionHostPolicy/README.md).
The host pool's maximum session limit and load-balancing algorithm are capacity settings, not timeouts.
See [host-pool management](../../plan/host-pool-types.md) and [autoscale documentation](https://learn.microsoft.com/azure/virtual-desktop/autoscale-scenarios).

### Add and remove hosts

Use the [Session Hosts add-on](../../../deployments/add-ons/sessionHosts/README.md) to add hosts to an
existing standard-management pool. Publish and deploy its Template Spec form first, then export its
own parameter file; do not use the host-pool parameter file. Verify its registration token and other
prerequisites, and select names or indexes that do not overlap existing hosts.

For example, with convention-based names and an empty `sessionHostNames` array:

```powershell
New-AzResourceGroupDeployment `
  -ResourceGroupName '<session-host-resource-group>' `
  -TemplateFile '.\deployments\add-ons\sessionHosts\main.json' `
  -TemplateParameterFile '.\customer\parameters\sessionHosts\my-session-hosts.parameters.json' `
  -sessionHostCount 2 `
  -sessionHostIndex 5
```

To remove hosts, drain their sessions, delete their VMs, and remove their host-pool registrations.
Use [Set-SessionHostMaintenanceMode.ps1](../../../deployments/Set-SessionHostMaintenanceMode.ps1) to drain
a numeric range and follow your approved VM removal process.

### Update images and configuration

Updating a gallery image does not redeploy the host pool or replace its VMs. For pooled standard
hosts, [Session Host Replacer](../../add-ons/session-host-replacer/README.md) supports controlled rolling replacement;
otherwise use your documented drain-and-replace workflow. Validate a candidate image in a pilot
pool before production rollout; see [monthly image operations](../../operate/monthly-image-release.md).

To change host-pool settings, update the exported parameters and redeploy the host-pool template.
Review changes to VM parameters and shared resources before submitting the deployment.
For storage quota management, storage-key updates, and VM Run Commands, see [Add-ons](../../add-ons/README.md).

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

## Advanced

### Explicit deployment locations

`controlPlaneLocation` defaults to the subscription deployment location; `virtualMachinesLocation`
defaults to the control-plane location and controls hosts, storage, deployment helpers, shared
monitoring, Key Vaults, and backup. Only AVD control-plane resources use `controlPlaneLocation`.
Existing resource IDs retain their placement. The form defaults the VM location to the control-plane
location and filters VNets to that selection.

Set both locations explicitly for split-location deployments. The VM location must match the VNet
containing the selected host subnet; empty strings are invalid. See the
[location and naming contract](../../../deployments/shared/modules/orchestration/naming/README.md#explicit-locations-and-naming-bundles).

For scripted deployments, verify the VNet location against the selected VM location:

```powershell
$vnetResourceId = $virtualMachineSubnetResourceId -replace '/subnets/[^/]+$', ''
$vnetLocation = az resource show --ids $vnetResourceId --query location --output tsv
if ($LASTEXITCODE -ne 0) { throw 'Unable to read the session-host VNet location.' }
if ($vnetLocation -ne $virtualMachinesLocation) { throw 'VM and VNet locations do not match.' }
```

### Advanced PaaS networking

For IP/CIDR rules, independent Storage/Key Vault/Backup policies, or endpoint placement overrides,
export and edit the host-pool parameters, then redeploy the same template. The form exposes Private,
Restricted subnet-only, and discouraged unrestricted Public presets; it does not reconfigure adopted
resource ACLs. New restricted Storage accounts require an allowed service-endpoint subnet; enable
the endpoint first and retain the host subnet when applicable. Restricted Backup uses public access
because a new Recovery Services vault does not support subnet or IP allowlists.

The host-pool and workspace feed have separate AVD Private Link settings. Default public client
access does not change Storage, Key Vault, Backup, or monitoring access. See
[networking parameters](../../reference/parameters.md#standard-host-pool-networking),
[service-endpoint allowlists](../../reference/parameters.md#service-endpoint-subnet-allowlists), and
[AVD client connectivity](../../plan/architecture.md#avd-client-connectivity-defaults).

### Data-plane roles and CMK

Standalone [AVD Shared Services](../../../deployments/sharedServices/README.md) is optional when the
standard host pool can create or use a vault inline. Use an approved existing vault or deploy Shared
Services first when a vault must preexist for Image Management CMK or a CMK-enabled FSLogix Storage
add-on; deploy Shared Services independently when the vault needs separate ownership.
Multiple pools can use an approved existing vault or reuse one created by the first standard pool.
Pass the appropriate `existingCredentialsKeyVaultResourceId` and
`existingEncryptionKeyVaultResourceId` to later consumers.

Control-plane Owner or Contributor roles do not grant Blob or Key Vault data access. Artifact upload
requires **Storage Blob Data Contributor** on the artifacts account. For disk or FSLogix storage CMK,
the deployment creates the key through Azure Resource Manager and assigns **Key Vault Crypto Service Encryption User** on that key to the disk encryption set or storage encryption identity. The deployer needs no Key Vault data-plane role to deploy, but must be able to create role assignments (Owner, or Contributor + User Access Administrator).
For confidential VM disk CMK with `CustomerManagedHSM`, the
deployment VM's user-assigned identity receives Crypto Officer; the deployer needs permission to
assign that role.

For administrator roles, vault connectivity, and key rotation, see [Key Vault roles](../../reference/custom-roles.md#key-vault-roles).

See [CMK troubleshooting](../../troubleshoot/README.md#key-vault-crypto-officer-missing--cmk-deployment-fails-with-forbidden)
and [custom roles](../../reference/custom-roles.md).

### Backup verification

For enabled Azure Backup, inspect the policy and the relevant protected items:

```powershell
Get-AzRecoveryServicesBackupProtectionPolicy -VaultId $vaultId
Get-AzRecoveryServicesBackupItem -WorkloadType AzureVM -VaultId $vaultId
Get-AzRecoveryServicesBackupItem -WorkloadType AzureStorage -VaultId $vaultId
```

### Deployment inputs and resources

![What to deploy before your host pool: 1. Disposable demo? Use the Standard PoC instead. 2. Need a new VNet and subnets? Deploy Networking. 3. Using CMK for images or FSLogix, or need separate owners? Deploy AVD Shared Services or select an approved existing Key Vault. 4. FSLogix storage owned separately? Deploy FSLogix Storage. 5. Need image infrastructure or a custom image? Deploy Image Management; for a custom image, upload artifacts, then build. Then deploy your host pool.](../../images/deploy-before-host-pool.png)

The host-pool orchestrator composes shared workspace, Key Vault, monitoring, and backup capabilities
with the pool-specific resources; standalone components are not mandatory unless their resources
must preexist or have separate ownership. See [deployment dependencies](../../get-started/README.md#path-c--build-and-customize).

#### Why some deployments come first

- **Customer-managed keys (CMK) before the host pool:** With CMK, Image Management and the FSLogix Storage add-on need a Key Vault but never create one. The host pool can create its own vault, but it deploys last. Deploy AVD Shared Services first or select an approved existing vault.
- **Separate ownership:** A central team owns the workspace, vaults, or monitoring that many host pools share.
- **Policy-required monitoring:** Some subscriptions require the Log Analytics workspace before other resources are deployed.

### Shared workspace serialization

Deploy host pools that register with the same workspace **serially**: concurrent read-modify-write
updates can lose an application-group reference. Existing feed and global networking remains under
Shared Services ownership unless explicitly selected for management. `FeedAndHostPool` or `All`
private routes can update an existing workspace's feed settings and affect every registered pool.

### DNS and required endpoints

Create or reuse and link the private DNS zones needed by selected private endpoints. Common
Commercial/Government examples include `privatelink.wvd.microsoft.com` /
`privatelink.wvd.azure.us`, `privatelink.blob.core.windows.net` /
`privatelink.blob.core.usgovcloudapi.net`, `privatelink.file.core.windows.net` /
`privatelink.file.core.usgovcloudapi.net`, and `privatelink.vaultcore.azure.net` /
`privatelink.vaultcore.usgovcloudapi.net`. Global feed, Backup, Queue, Table, and Web Apps have
additional service-specific zones. See [private DNS namespaces](../../plan/architecture.md#private-dns-namespaces)
and [private DNS parameter names](../../reference/parameters.md#private-dns-parameter-names). Verify the complete
[cloud-specific zone values](https://learn.microsoft.com/azure/private-link/private-endpoint-dns).

For domain-joined hosts, configure VNet DNS to resolve domain controllers and SRV records. Permit
the [required AVD endpoints](https://learn.microsoft.com/azure/virtual-desktop/required-fqdn-endpoint?tabs=azure)
and outbound HTTPS to the `AzureResourceManager` service tag from the deployment VM and session-host
subnet when required by Run Command orchestration. The Azure Files helper stays in a workgroup by
default but can be domain-joined explicitly; the Azure NetApp Files helper joins automatically.
See [deployment VM domain join](../../../deployments/hostpools/README.md#deployment-vm-domain-join).

### Restricted-cloud dependencies

For Secret and Top Secret, use approved cloud-specific endpoints, DNS zones, management tools, and
pre-staged artifacts; do not assume public-cloud URLs work. See the
[air-gapped guide](../../plan/air-gapped-clouds.md), including its target-cloud DNS references and agent staging.

The AVD Agent first uses `agentDownloadUrl` or the cloud default; if download or installation fails,
it falls back to host-pool endpoint discovery. MSI exit code `3010` counts as success. The Boot Loader
uses `agentBootLoaderDownloadUrl` or its cloud default and does not use that agent fallback. A custom
agent URL is therefore preferred, not an exclusive source or guaranteed version pin.

### FSLogix antivirus exclusions

Session-host initialization intentionally omits the broad `%SystemRoot%\Temp\*\*.vhdx` and
`%SystemDrive%\Users\*\AppData\Local\Temp\*\*.vhdx` Defender exclusions. Existing exclusions for
FSLogix directories, services, and configured share locations remain; omitting the broad patterns
does not prove temporary VHDX files never exist. Review actual disk locations and
[Microsoft's recommendations](https://learn.microsoft.com/fslogix/overview-prerequisites#configure-antivirus-file-and-folder-exclusions)
when using differencing disks, and validate profile attachment and reconnect on representative hosts.
Rerunning initialization does not remove previously configured exclusions; the owning policy must
remove them.

### Domain and feature prerequisites

For AD DS joins, prepare a service account and delegate the required computer-object permissions on
the target OU. The original host-pool procedure grants create/delete computer objects on the OU and
read/write properties, read/modify permissions, change/reset password, and validated DNS hostname
and service-principal-name writes on descendant computer objects. Follow your directory team's
approved account and credential lifecycle. For Entra Domain Services, use a managed-domain account
with the permissions required by your join and OU configuration; membership in `AAD DC Administrators`
is not universally required. See [Microsoft's domain-join guidance](https://learn.microsoft.com/entra/identity/domain-services/join-windows-vm).

<details>
<summary>AD DS OU delegation steps</summary>

1. In **Active Directory Users and Computers**, create or select a dedicated domain-join account.
  Apply your organization's credential lifecycle; a nonexpiring password is not required by these steps.
2. Select **View → Advanced Features**, then create the target computer OU if needed.
3. Open the OU's **Properties → Security → Advanced**, then select **Add**.
4. Choose the domain-join account as principal. Set **Applies to** to **This object and all
  descendant objects**, then grant **Create Computer Objects** and **Delete Computer Objects**.
5. Add a second entry for the same account, applying it to **Descendant Computer objects**. Grant
  **Read all properties**, **Write all properties**, **Read permissions**, **Modify permissions**,
  **Change password**, **Reset password**, **Validated write to DNS host name**, and **Validated
  write to service principal name**.
6. Confirm the entries and close the dialogs. These are the original broad example permissions;
  have the directory owner review and constrain them for your provisioning and reuse workflow.

</details>

Register `Microsoft.DesktopVirtualization` in the subscription and enable `EncryptionAtHost` when
required by the chosen VM settings; see [encryption-at-host troubleshooting](../../troubleshoot/README.md#encryption-at-host-not-enabled).
For AVD Private Link, follow Microsoft's [provider registration and setup](https://learn.microsoft.com/azure/virtual-desktop/private-link-setup).
For Azure NetApp Files, register `Microsoft.NetApp` and, when needed for shared AD, the
`ANFSharedAD` feature; see [NetApp provider registration](https://learn.microsoft.com/azure/azure-netapp-files/azure-netapp-files-register)
and [shared AD](https://learn.microsoft.com/azure/azure-netapp-files/create-active-directory-connections#shared_ad).
Use the [Networking guide](../../../deployments/networking/README.md) for VNets, routing, peering, and DNS.

For confidential VM customer-managed keys, provision the Confidential VM Orchestrator enterprise
application and pass its tenant-specific object ID as `confidentialVMOrchestratorObjectId`:

```powershell
Connect-MgGraph -Environment '<authorized-graph-environment-name>' `
  -TenantId '<tenant-id>' -Scopes 'Application.ReadWrite.All'
Get-MgContext | Select-Object Account, TenantId, Environment, Scopes
$orchestratorAppId = 'bf7b6499-ff71-4aa2-97a4-f372087be7f0'
$orchestrator = Get-MgServicePrincipal -Filter "appId eq '$orchestratorAppId'"
if (-not $orchestrator) {
  $orchestrator = New-MgServicePrincipal -AppId $orchestratorAppId `
    -DisplayName 'Confidential VM Orchestrator'
}
$orchestrator | Select-Object Id, DisplayName
```

Install the Microsoft Graph module first. In Secret or Top Secret, use the authorized Graph
environment and endpoints for that cloud; do not infer them from public-cloud values.

### Marketplace image discovery

Use the target subscription and region to check available image offers and SKUs before deployment:

```powershell
$location = '<region>'
$publisher = 'MicrosoftWindowsDesktop'
$offer = 'office-365'
Get-AzVMImageOffer -Location $location -PublisherName $publisher
Get-AzVMImageSku -Location $location -PublisherName $publisher -Offer $offer
Get-AzVMImage -Location $location -PublisherName $publisher -Offer $offer -Skus 'win11-25h2-avd-m365'
```

Availability differs by cloud and region. Other examples include `win11-25h2-avd` and
`win11-25h2-avd-m365`; verify the correct offer and licensing for the target region.
