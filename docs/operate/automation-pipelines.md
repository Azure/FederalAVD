[FederalAVD](../../README.md) › [Docs](../README.md) › [Operate](README.md) › End-to-End Automation Guide
[**Home**](../../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Artifacts**](../solutions/image-management/artifacts.md) | [**Features**](../reference/features.md) | [**Parameters**](../reference/parameters.md) | [**Compliance**](../plan/compliance/README.md) | [**BCDR**](../plan/bcdr.md)

# End-to-End Automation Guide

This guide describes how to chain the FederalAVD deployment steps together in an automated or scripted workflow. It focuses on **which outputs feed which inputs** at each step — not on any specific pipeline tool or CI/CD platform.

Each step maps to an existing script or ARM/Bicep deployment. You can wire them together in whatever automation tool you use (Azure DevOps, GitHub Actions, a shell script, a runbook, etc.).

The standard and automated host-pool entry templates are orchestrators. They compose Shared
Services directly with their pool-specific modules.

Standalone Step 1 is conditional, not an unconditional prerequisite for a production host pool.
Deploy it independently when Image Management, policy, an add-on, or another consumer needs its
outputs before the host pool, or when workspace, Key Vault, monitoring, and backup resources have a
separate enterprise ownership lifecycle. Otherwise, the full standard or automated host-pool entry
orchestrator can create or adopt those same Shared Services resources during the host-pool
deployment. Arrows from Step 1 below apply only when Step 1 is deployed independently.

This workflow implements the build, deploy, observe, and replace phases of the
[Secure Endpoint Architecture](../plan/secure-endpoint-architecture.md#secure-endpoint-lifecycle).
Organizational validation and release approval remain explicit lifecycle steps.

---

## The Pipeline at a Glance

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/deployment-pipeline-steps-dark.png">
  <img alt="The deployment pipeline at a glance: 1 AVD Shared Services, if needed: Key Vault, monitoring, workspace. 2 Image Management: gallery, artifact storage, identity. 3 Upload Artifacts: installers and scripts in storage. 4 Image Build: custom image in the gallery. 5 Host Pool: session hosts from your image. Step 1 outputs also go to the host pool. Deploy Step 1 only when a Key Vault or shared resource must exist before the host pool or has its own owner." src="../images/deployment-pipeline-steps.png">
</picture>

Each subgraph shows a deployment step and its outputs (rounded nodes). Arrows between steps are labelled with the **target parameter name** in the receiving step.

```mermaid
flowchart TD
    subgraph KV["🔒 Step 1 · AVD Shared Services  (enterprise sharing or upstream prerequisites)"]
        KV_RUN["sharedServices.json"]
        KV_O1(["keyVaultResourceId"])
        KV_O3(["logAnalyticsWorkspaceResourceId"])
        KV_O4(["fslogixBackupVaultResourceId"])
        KV_O5(["fslogixBackupPolicyName"])
        KV_O6(["azureMonitorPrivateLinkScopeResourceId"])
        KV_O7(["avdWorkspaceResourceId"])
        KV_RUN --> KV_O1 & KV_O3 & KV_O4 & KV_O5 & KV_O6 & KV_O7
    end

    subgraph IM["📦 Step 2 · Image Management"]
        IM_RUN["imageManagement.json"]
        IM_O1(["computeGalleryResourceId"])
        IM_O2(["artifactsStorageAccountResourceId"])
        IM_O3(["artifactsBlobContainerUrl"])
        IM_O4(["managedIdentityResourceId"])
        IM_O5(["buildLogsStorageAccountResourceId"])
        IM_O6(["diskEncryptionSetResourceId"])
        IM_O7(["confidentialVmDiskEncryptionSetResourceId"])
        IM_O8(["imageBuildResourceGroupResourceId"])
        IM_RUN --> IM_O1 & IM_O2 & IM_O3 & IM_O4 & IM_O5 & IM_O6 & IM_O7 & IM_O8
    end

    subgraph UA["⬆️ Step 3 · Upload Artifacts"]
        UA_RUN["Update-ImageArtifacts.ps1"]
        UA_DONE(["artifacts in blob storage"])
        UA_RUN --> UA_DONE
    end

    subgraph IB["🎨 Step 4 · Image Build"]
        IB_RUN["Invoke-ImageBuilds.ps1"]
        IB_O1(["imageDefinitionId"])
        IB_RUN --> IB_O1
    end

    subgraph HP["🏢 Step 5 · Host Pool"]
        HP_RUN["hostpool.json"]
        HP_O1(["hostPoolResourceId"])
        HP_O2(["virtualMachineNames"])
        HP_RUN --> HP_O1 & HP_O2
    end

    %% AVD Shared Services → Image Management (CMK / diagnostics)
    KV_O1 -->|"→ encryptionKeyVaultResourceId"| IM_RUN
    KV_O3 -->|"→ logAnalyticsWorkspaceResourceId"| IM_RUN

    %% AVD Shared Services → Host Pool
    KV_O1 -->|"→ existingCredentialsKeyVaultResourceId (standard) or credentialsKeyVaultResourceId (automated)"| HP_RUN
    KV_O1 -->|"→ existingEncryptionKeyVaultResourceId"| HP_RUN
    KV_O3 -->|"→ existingLogAnalyticsWorkspaceResourceId"| HP_RUN
    KV_O4 -->|"→ existingFilesBackupVaultResourceId"| HP_RUN
    KV_O5 -->|"→ existingFilesBackupPolicyName"| HP_RUN
    KV_O7 -->|"→ existingFeedWorkspaceResourceId"| HP_RUN

    %% Image Management → Upload Artifacts
    IM_O2 -->|"→ StorageAccountResourceId"| UA_RUN

    %% Image Management → Image Build
    IM_O1 -->|"→ computeGalleryResourceId"| IB_RUN
    IM_O3 -->|"→ artifactsContainerUri"| IB_RUN
    IM_O4 -->|"→ userAssignedIdentityResourceId"| IB_RUN
    IM_O5 -->|"→ logStorageAccountResourceId"| IB_RUN
    IM_O6 -->|"→ diskEncryptionSetResourceId"| IB_RUN
    IM_O7 -->|"→ confidentialVMDiskEncryptionSetResourceId"| IB_RUN
    IM_O8 -->|"→ imageBuildResourceGroupId"| IB_RUN

    %% Upload Artifacts → Image Build (data dependency, no parameter)
    UA_DONE -.->|"artifacts ready"| IB_RUN

    %% Image Build → Host Pool
    IB_O1 -->|"→ customImageResourceId"| HP_RUN
```

---

## Step 1: Deploy AVD Shared Services

**Script/template:** `deployments/sharedServices/sharedServices.json`
**When required:** When using Customer Managed Keys (CMK) before Image Management, a
pre-provisioned credentials Key Vault, a shared Log Analytics
Workspace, a shared AVD workspace and feed/global Private Link, or a centrally managed FSLogix
Azure Files Recovery Services vault and policy.
The deployment uses the `sharedServices` path and parameter-file name.

### Key outputs

| Output | Used by |
| --- | --- |
| `keyVaultResourceId` | Credentials: standard host pool `existingCredentialsKeyVaultResourceId`; automated host pool and session-host add-ons `credentialsKeyVaultResourceId`. Encryption: Image Management `encryptionKeyVaultResourceId`; Host Pool `existingEncryptionKeyVaultResourceId`. Empty when no vault is created. |
| `logAnalyticsWorkspaceResourceId` | Image Management — `logAnalyticsWorkspaceResourceId`; Host Pool — `existingLogAnalyticsWorkspaceResourceId`. Only present when `deployMonitoring` was `true`. |
| `avdInsightsDataCollectionRuleResourceId` | Host Pool — `existingAVDInsightsDataCollectionRuleResourceId`. Only present when `deployMonitoring` was `true`. |
| `dataCollectionEndpointResourceId` | Host Pool — `existingDataCollectionEndpointResourceId`. Only present when `deployMonitoring` was `true`. |
| `azureMonitorPrivateLinkScopeResourceId` | Host Pool — `azureMonitorPrivateLinkScopeResourceId`; centralized monitoring/DNS automation. Empty when AMPLS integration is disabled. |
| `avdWorkspaceResourceId` | Standard and automated Host Pool — `existingFeedWorkspaceResourceId`. Consuming host pools append application groups but do not manage workspace feed/global networking. |
| `workspaceFeedPrivateEndpointResourceId` | Operational evidence for the Shared Services-owned workspace feed endpoint. |
| `globalFeedWorkspaceResourceId` | Operational evidence for the Shared Services-managed global-feed workspace. |
| `globalFeedPrivateEndpointResourceId` | Operational evidence for the Shared Services-owned global-feed endpoint. |
| `fslogixBackupVaultResourceId` | Pooled Host Pool — `existingFilesBackupVaultResourceId`; FSLogix Storage add-on — `recoveryServicesVaultResourceId`. Only present when `deployFSLogixBackupVault` was `true`. |
| `fslogixBackupPolicyName` | Pooled Host Pool — `existingFilesBackupPolicyName`; FSLogix Storage add-on — `fileSharePolicyName`. Only present when `deployFSLogixBackupVault` was `true`. |
| `fslogixBackupPolicyResourceId` | Available for validation and automation that needs the complete policy resource ID. |

### Notes

- For Key Vault deployment and administrator access, see [Key Vault roles](../reference/custom-roles.md#key-vault-roles).
- Key Vaults, the AVD workspace and feed/global networking, monitoring resources, and the FSLogix
  Recovery Services vault and policy are owned by Shared Services so they can be shared across multiple host
  pools and storage deployments.
- A separate Step 1 deployment is unnecessary when no resource must preexist and no independent
  ownership boundary is required. The full Step 4 entry orchestrators directly reuse Shared Services
  capability modules, not the standalone Shared Services entry template. The
  dedicated Standard PoC entry instead composes only the shared modules needed for its constrained,
  host-pool-specific, NAT-backed evaluation environment; full production forms use shared naming
  by default.
- Both full Host Pool forms support Private, Restricted with service-endpoint subnet allowlists,
  and unrestricted Public (discouraged). For new Azure Files accounts, each form requires
  a subnet selection and defaults to the session-host subnet when eligible. Keep that subnet
  selected and add other eligible clients as needed. Its omission warning is not blocking when
  another subnet is selected. For confidential VM disk encryption, the Standard form includes the
  host subnet for a new encryption vault. Enable required service endpoints first. Restricted enables
  unrestricted public network access for new Recovery Services vaults, which do not support subnet or IP
  allowlists. See [presets and Backup guidance](../reference/parameters.md#standard-host-pool-networking).
- For Standard or Automated Host Pools that need PaaS IP/CIDR rules or independent service policies,
  export the form's parameters and edit the entry's service-specific public-access, IP/subnet,
  endpoint and placement inputs. Deploy the same Host Pool template with that file; standalone
  predeployment is not required merely for advanced networking. Retain the edited file for
  redeployment because the simplified form re-emits its preset.
- Use Shared Services or the [FSLogix Storage add-on](../../deployments/add-ons/fslogixStorage/README.md)
  before Step 4 when resources need a separate/shared owner lifecycle. Adopt their outputs;
  Host Pool deployment does not modify existing resource ACLs. Prepare service endpoints, DNS
  and authorized deployment/session-host paths. Map the add-on's Profile and Office outputs to
  the host pool's corresponding local/remote role arrays, preserving shard order.
- Shared Services owns the FSLogix vault and policy settings. Each host pool or FSLogix Storage
  add-on owns registration of its storage accounts and shares as protected items.
- The AVD Insights DCR and DCE are region/workspace-scoped, not host-pool-specific — deploying them once here lets every host pool that reuses this workspace share the same DCR/DCE instead of the first host pool deployment creating its own.
- Deploy Shared Services from the workload subscription. By default its Log Analytics Workspace,
  DCR, and DCE use that subscription; set `logAnalyticsWorkspaceSubscriptionId` to place them in
  a centralized monitoring subscription.
- `azureMonitorPrivateLinkScopeResourceId` associates the shared Log Analytics Workspace and DCE
  with an existing AMPLS, matching the host-pool orchestrator's monitoring behavior. The networking platform
  must own the AMPLS, private endpoints, access modes, and cloud-specific private DNS configuration.
  The deploying identity must be able to add scoped resources to the selected AMPLS.
- The AVD Alerts add-on requires an existing same-subscription Action Group in the `global`
  location. AVD Shared Services intentionally does not create Action Groups because notification
  receivers, webhooks, and incident-routing ownership belong to the operations team.

---

## Step 2: Deploy Image Management

**Template:** `deployments/imageManagement/imageManagement.json`

Deploy directly using the [Image Management guide](../solutions/image-management/deploy.md), then
upload artifacts with [Update-ImageArtifacts.ps1](../solutions/image-management/reference-artifact-script.md).

```text
Inputs from Step 1 (if CMK):
  encryptionKeyVaultResourceId  →  imageManagement parameter: encryptionKeyVaultResourceId

```

```powershell
New-AzSubscriptionDeployment `
  -Name "ImageManagement-$(Get-Date -Format 'yyyyMMddHHmmss')" `
  -Location '<region>' `
  -TemplateFile '.\deployments\imageManagement\imageManagement.json' `
  -TemplateParameterFile '.\customer\parameters\imageManagement\<prefix>.imageManagement.parameters.json'

.\deployments\Update-ImageArtifacts.ps1 -StorageAccountResourceId '<storage-account-resource-id>'
```

Use the deployment's `artifactsStorageAccountResourceId` output for the updater. If customer
parameters are outside the repository, specify their full path with `-TemplateParameterFile`.

### Key outputs

| Output | Used by |
| --- | --- |
| `computeGalleryResourceId` | Image Build — `computeGalleryResourceId` parameter |
| `artifactsStorageAccountResourceId` | Update-ImageArtifacts.ps1 — `StorageAccountResourceId` |
| `artifactsBlobContainerUrl` | Image Build — `artifactsContainerUri` parameter |
| `managedIdentityResourceId` | Image Build — `userAssignedIdentityResourceId` parameter |
| `buildLogsStorageAccountResourceId` | Image Build — `logStorageAccountResourceId` parameter |
| `diskEncryptionSetResourceId` | Image Build — `diskEncryptionSetResourceId` (source/build region, only when CMK enabled) |
| `confidentialVmDiskEncryptionSetResourceId` | Image Build — `confidentialVMDiskEncryptionSetResourceId` (source/build region, only when Confidential VM encryption type is `EncryptedWithCmk`) |
| `imageBuildResourceGroupResourceId` | Image Build — `imageBuildResourceGroupId` parameter (existing RG path only) |

### Notes

- If `deployArtifactsStorageAccount = false` in the parameter file, the artifacts-related outputs will be empty strings — skip Step 3 and omit `artifactsContainerUri` / `userAssignedIdentityResourceId` in Step 4.
- The `managedIdentityResourceId` output (→ `userAssignedIdentityResourceId`) is only **required** when using the existing resource group path (`imageBuildResourceGroupId` is set), zero-trust artifacts storage, or log collection. Leave it empty to use the **temporary RG path** (see Step 4 notes).
- If customer files live outside the extracted repo zip, pass `-CustomerRootPath <path>` to `Update-ImageArtifacts.ps1` and `Invoke-ImageBuilds.ps1`; specify the external parameter file path directly for the Image Management deployment.

---

## Step 3: Upload Artifacts

**Script:** `deployments/Update-ImageArtifacts.ps1`\
**When required:** After deploying an artifacts storage account and every time software packages are added or updated. Skip this step when no artifacts storage account is deployed.

```text
Inputs from Step 2:
  artifactsStorageAccountResourceId  →  -StorageAccountResourceId
  (or pass -StorageAccountName / -ResourceGroupName instead)
```

This step has **no Azure deployment outputs** — it only writes blobs to storage. The artifact container URL produced by Step 2 (`artifactsBlobContainerUrl`) is what you pass to image builds.

### Notes

- For air-gapped environments, the script auto-detects the environment and uses the correct base downloads file (`secret` or `topsecret`). Items with working air-gapped URLs are downloaded automatically. Only add `-SkipDownloadingNewSources` if network downloads are not reachable from your management system. See the [Air-Gapped Cloud Guide](../plan/air-gapped-clouds.md).
- Use `-DeleteExistingBlobs` for a clean upload when removing old packages.
- To merge customer-owned optional downloads, place `downloads.json` in `customer/parameters/imageManagement/`; the script discovers it automatically.
- To keep customer content outside a freshly extracted repo zip, pass `-CustomerRootPath <path>` to `Update-ImageArtifacts.ps1`.

---

## Optional Step 3A: Publish VM Applications

**Script:** `deployments/Publish-VMApplications.ps1`

**When required:** After uploading an application artifact that should be versioned and assigned
independently from the session-host image.

`Update-ImageArtifacts.ps1` prepares and uploads ZIP packages. It does not publish VM Applications.
Publication is a separate, explicit release gate driven by
`customer/parameters/imageManagement/vmApplications.json`:

```powershell
$publishedApplications = .\deployments\Publish-VMApplications.ps1 `
  -ManifestPath '.\customer\parameters\imageManagement\vmApplications.json' `
  -GalleryResourceId $computeGalleryResourceId `
  -StorageAccountResourceId $artifactsStorageAccountResourceId
```

The publisher creates only the application definitions and immutable versions declared in the
manifest, waits for target-region replication, and returns each `packageReferenceId`. A pipeline
can validate the manifest first with `-ValidateOnly`.

For an automated host pool, copy the returned version IDs into the ordered
`sessionHostVmApplications` parameter and redeploy the automated host pool. Its policy assignment
owns the complete VM Application array for session hosts in the dedicated resource group. New
hosts receive the declaration during creation. After an assignment change, create an intentional
update existing VMs separately; publication alone does not install software.

For standard host pools, use direct VM assignment or customer-owned automation. FederalAVD does
not apply the automated-host-pool assignment policy to standard hosts.

See [Publish Artifact Packages as VM Applications](../solutions/image-management/vm-applications.md) for package eligibility,
lifecycle commands, versioning, and air-gapped publication.

---

## Step 4: Build Custom Image

**Script:** `deployments/Invoke-ImageBuilds.ps1`  
**Template:** `deployments/imageBuild/imageBuild.json`

```text
Inputs from Step 2:
  computeGalleryResourceId      →  imageBuild parameter: computeGalleryResourceId
  artifactsBlobContainerUrl     →  imageBuild parameter: artifactsContainerUri
  managedIdentityResourceId     →  imageBuild parameter: userAssignedIdentityResourceId
  buildLogsStorageAccountResourceId  →  imageBuild parameter: logStorageAccountResourceId (optional)
  diskEncryptionSetResourceId        →  imageBuild parameter: diskEncryptionSetResourceId (only when CMK enabled)
  confidentialVmDiskEncryptionSetResourceId  →  imageBuild parameter: confidentialVMDiskEncryptionSetResourceId (only when Confidential VM with CMK)
  imageBuildResourceGroupResourceId  →  imageBuild parameter: imageBuildResourceGroupId (existing RG path only)

Script invocation:
  .\deployments\Invoke-ImageBuilds.ps1 -Location <region> -ParameterFilePrefixes @('<prefix-1>','<prefix-2>')
```

These values are typically pre-populated in the image build parameter files after the first imageManagement deployment.

### Key outputs

| Output | Used by |
| --- | --- |
| `imageDefinitionId` | Host Pool — `customImageResourceId` parameter |

### Notes

- `Invoke-ImageBuilds.ps1` runs all prefixes **in parallel** as Azure deployment jobs and waits for all to complete.
- The `imageDefinitionId` output points at the gallery image definition. Pass it directly to host-pool `customImageResourceId` to follow its latest version. To pin a version, append `/versions/<version>`, for example `<imageDefinitionId>/versions/1.0.0`.
- Build time is typically 45–90 minutes. Factor this into pipeline timeouts.
- **Temporary RG path:** If `imageBuildResourceGroupId` is empty in your parameter file, each build creates a new uniquely-named temporary resource group and **deletes the entire resource group on completion**. Do not query or reference the build resource group after the deployment finishes — it will not exist. This path requires no pre-staging with imageManagement and no UAI unless storage features are enabled.
- **Existing RG path:** If `imageBuildResourceGroupId` is set, imageBuild deploys VMs into that resource group and deletes only the VMs on completion. The resource group persists and can be inspected after the build.

---

## Step 5: Deploy Host Pool

**Script:** None yet — deploy directly via ARM/PowerShell/CLI or the Azure Portal.  
**Templates:** `deployments/hostpools/hostpool.json` for standard management, or
`deployments/automatedHostPools/automatedHostPool.json` for automated management.

Both entry templates remain the published Template Spec paths. Each calls Shared Services and then
its pool-specific control-plane, storage, host-management, and policy modules. New workspaces use
shared production names. For production deployments, create shared resources or supply existing
Shared Services output IDs so the orchestrator adopts them. Use the separate **AVD Standard PoC**
entry template only for a disposable evaluation that ends in teardown.

```text
Inputs from Step 4:
  imageDefinitionId  →  hostpool parameter: customImageResourceId

Inputs from Step 1:
  keyVaultResourceId  ->  standard hostpool: existingCredentialsKeyVaultResourceId (when pre-provisioned)
  keyVaultResourceId  ->  automated hostpool: credentialsKeyVaultResourceId (when using this vault)
  keyVaultResourceId  ->  hostpool parameter: existingEncryptionKeyVaultResourceId

Example PowerShell invocation:
  $paramFile = "prod.hostpool.parameters.json"
  $deploymentName = [System.IO.Path]::GetFileNameWithoutExtension($paramFile)
  New-AzSubscriptionDeployment `
      -Location <region> `
      -TemplateFile ".\deployments\hostpools\hostpool.json" `
  -TemplateParameterFile ".\customer\parameters\hostpools\$paramFile" `
      -Name $deploymentName
```

### Key outputs

| Output | Description |
| --- | --- |
| `hostPoolResourceId` | Host pool resource ID — useful for Session Host Replacer add-on |
| `workspaceResourceId` | AVD workspace resource ID |
| `credentialsKeyVaultResourceId` | Effective Key Vault ID for the credentials role; identical to the encryption output when one combined vault is used |
| `encryptionKeyVaultResourceId` | Effective Key Vault ID for the encryption role; identical to the credentials output when one combined vault is used |
| `logAnalyticsWorkspaceResourceId` | Effective Log Analytics workspace ID |
| `avdInsightsDataCollectionRuleResourceId` | Effective AVD Insights DCR ID |
| `dataCollectionEndpointResourceId` | Effective Azure Monitor DCE ID |
| `fslogixBackupVaultResourceId` | Effective pooled FSLogix Recovery Services vault ID |
| `fslogixBackupPolicyName` | Effective pooled FSLogix Azure Files backup policy name |
| `fslogixBackupPolicyResourceId` | Effective pooled FSLogix backup policy resource ID |
| `virtualMachineNames` | Array of deployed session host VM names |
| `fslogixLocalProfileStorageAccountResourceIds` | Storage account(s) for FSLogix profiles |

When configuring SHR or the additional-host template, map the producer's local/remote storage
account outputs to `fslogixLocalProfileStorageAccountResourceIds` and
`fslogixRemoteProfileStorageAccountResourceIds`. Consumer generic input aliases are no longer
accepted. Republish the session-host Template Spec and update SHR together; see the
[consumer contract](../plan/fslogix-storage-design.md#consumer-contract-and-consistency).

### Notes

- If `customImageResourceId` is empty, the host pool uses the marketplace image defined by `imagePublisher` / `imageOffer` / `imageSku`.
- Use `existingFeedWorkspaceResourceId`, `existingLogAnalyticsWorkspaceResourceId`, `existingAVDInsightsDataCollectionRuleResourceId`, and `existingDataCollectionEndpointResourceId` to adopt enterprise Shared Services resources. Use `existingVmBackupVaultResourceId` (personal host pools) or `existingFilesBackupVaultResourceId` (pooled host pools) to reuse existing Recovery Services vaults, and `existingEncryptionKeyVaultResourceId` to reference a pre-deployed encryption Key Vault.
- Existing workspace public access and feed/global Private Link are managed only when explicitly selected through the orchestrator's Shared Services inputs. Otherwise those properties are preserved.
- Serialize host-pool deployments that register application groups to the same workspace. Each orchestrator appends to the current reference list with a read-modify-write update, so parallel deployments can overwrite one another.
- For repeatable redeployments, a definition ID can remain stable and use the latest version automatically. Update `customImageResourceId` only to switch definitions or pin a different version.

---

## Passing Outputs Between Steps

Because there is no single orchestration script today, outputs must be captured and passed manually between steps. Common approaches:

### Option A - Save Outputs to Variables in a Single Session

```powershell
# Step 2
$imgMgmt = New-AzSubscriptionDeployment -Name '<deployment-name>' -Location $location `
  -TemplateFile '.\deployments\imageManagement\imageManagement.json' `
  -TemplateParameterFile '.\customer\parameters\imageManagement\<prefix>.imageManagement.parameters.json'
$galleryId   = $imgMgmt.Outputs.computeGalleryResourceId.Value
$containerUrl = $imgMgmt.Outputs.artifactsBlobContainerUrl.Value
$identityId  = $imgMgmt.Outputs.managedIdentityResourceId.Value

# Step 3 (for this direct deployment path)
.\deployments\Update-ImageArtifacts.ps1 -StorageAccountResourceId $imgMgmt.Outputs.artifactsStorageAccountResourceId.Value

# Step 4 — pre-populate these values in your imageBuild parameter file, or pass inline
```

### Option B - Capture Outputs to a JSON File Between Steps

```powershell
$imgMgmt.Outputs | ConvertTo-Json | Set-Content ".\imageManagement.outputs.json"
# Load in a later step/session
$outputs = Get-Content ".\imageManagement.outputs.json" | ConvertFrom-Json
$galleryId = $outputs.computeGalleryResourceId.Value
```

### Option C - Store Outputs in Azure Key Vault or App Configuration

Suitable for pipeline automation where steps run in separate jobs with no shared memory.

**Option D — Read outputs from deployment history**  
Azure stores all deployment outputs in history. You can retrieve them any time:

```powershell
$imgMgmt = Get-AzDeployment -Name "ImageManagement-basic-20260507123000"
$galleryId = $imgMgmt.Outputs.computeGalleryResourceId.Value
```

---

## Suggested Parameter File Strategy

Keep one parameter file per component per environment. Update only the fields that change between runs; a definition ID can remain unchanged as new versions are published:

```text
customer/
  parameters/
    sharedServices/
      prod.sharedServices.parameters.json

    imageManagement/
      prod.imageManagement.parameters.json

    imageBuild/
      prod.imageBuild.parameters.json       ← update computeGalleryResourceId, artifactsContainerUri, etc. once
      win11-m365.imageBuild.parameters.json ← per image definition variant

    hostpools/
      prod-finance.hostpool.parameters.json ← definition ID follows latest; pin a version when needed
      prod-general.hostpool.parameters.json
```

---

## Ongoing Image Lifecycle

Steps 1–5 above are a **one-time setup**. Once a host pool is deployed and the Session Host Replacer is running, you do not redeploy the host pool to roll out new images. The repeating lifecycle looks like this:

**Pilot-first production release:** On upgraded SHR instances, enable
`includeExcludedImageVersions` only for the dedicated pilot pool. Build the candidate with
`imageVersionExcludeFromLatest=true`; production keeps honoring exclusions. Validate pilot user
workflows, explicitly approve that exact version, then clear its exclusion to promote it.
Use production Function App holds when releasing pools one at a time; clearing a global exclusion
otherwise releases it to every eligible consumer. A rollout delay is not an approval gate. Use the
[Monthly Image Operations operator's guide](monthly-image-release.md) for the complete
air-gapped runbook and release checks.

```mermaid
flowchart TD
    subgraph REFRESH["Recurring Image Refresh (triggered by schedule, patch cycle, or software change)"]
        direction TB
        PRE["Pilot includes excluded versions;\nproduction honors exclusions"] --> A
        A["1. Update artifacts\n(Update-ImageArtifacts.ps1)"] -->
        B["2. Build new image\n(Invoke-ImageBuilds.ps1)"] -->
        C["3. Candidate published excluded\nfrom latest to Compute Gallery"] -->
        D["4. Pilot SHR adopts image;\nvalidate user workloads"]
        D --> G{"Exact version\napproved?"}
        G -- No --> H["Keep candidate excluded;\ncorrect and retest"]
        G -- Yes --> E["5. Clear candidate exclusion;\nrelease production SHR"]
        E --> F["6. Replace fleet with\nnew-image hosts"]
        F --> N["Next cycle: publish next candidate\nexcluded from latest"]
    end
```

**Key point:** The host pool `customImageResourceId` parameter points at the gallery image *definition* (not a specific version). The Replacer compares each running session host's image version against the latest version in the gallery. When a new version exists, it triggers a replacement cycle automatically — no parameter file update and no host pool redeployment required.

### Automated approach: Session Host Replacer

The Session Host Replacer is an Azure Function add-on that monitors the Compute Gallery and
automates the replacement mechanics. Pilot acceptance and authorization to release a candidate to
production remain operator/change-control responsibilities.

**What triggers a new replacement cycle:**

- A new image version is published to the gallery (i.e., Step 2 above completes)
- The function detects that running hosts have an image version older than the gallery's latest

**What it handles automatically:**

- Marks outdated hosts as drain mode (no new sessions)
- Waits for configurable grace period before removing hosts with active sessions
- Deploys new hosts using the host pool's current configuration + latest gallery image
- SideBySide validates replacement hosts before removing old ones; DeleteFirst persists recovery
  state before removal and blocks further deletion until replacements register and become healthy
- Requires Entra device cleanup for DeleteFirst replacement of Microsoft Entra joined hosts;
  Intune cleanup remains optional but is highly recommended for enrolled Entra/hybrid hosts
- Supports SideBySide (capacity-first) and DeleteFirst (continuous cost-optimized), with a guarded
  one-time maintenance override that expedites configured DeleteFirst behavior for notified forced
  sign-out without changing the configured mode
- Restores selected SideBySide shutdown-retention hosts through the guarded
  [`Invoke-SessionHostRollback.ps1`](../../deployments/add-ons/sessionHostReplacer/tools/Invoke-SessionHostRollback.ps1) operator workflow
- Ringed rollout delay — configurable per-host-pool delay based on image publication time, useful
  for staging adoption but not a substitute for pilot approval or an explicit production hold

**Setup:** Deploy the add-on once per host pool. The `hostPoolResourceId` output from Step 5 is the primary input.

> See [Session Host Replacer Add-On](../add-ons/session-host-replacer/README.md) for the documentation map,
> [full add-on documentation](../../deployments/add-ons/sessionHostReplacer/README.md) for deployment
> and configuration, and the
> [canonical replacement flow](../add-ons/session-host-replacer/how-it-works.md) for
> detailed lifecycle and recovery behavior.

### Manual approach: Set-SessionHostMaintenanceMode.ps1

For teams that do not use the Session Host Replacer,
`deployments/Set-SessionHostMaintenanceMode.ps1` supports the controlled parts of a manual
drain-and-replace workflow:

1. Deploy replacement session hosts through the `deployments/add-ons/sessionHosts/` add-on.
2. Validate that the replacement hosts are registered, healthy, and ready for users.
3. Run the script in `Drain` mode for the selected old-host numeric range. It sets
  `AllowNewSession=false` and adds the selected scaling-plan exclusion tag.
4. Use an approved operator process to wait for or sign out remaining sessions, then delete the
  drained old VMs and their associated resources.
5. If rollback is required before deletion, run the script in `Restore` mode to set
  `AllowNewSession=true` and remove the exclusion tag.

This is appropriate for environments with strict change control windows or when the Session Host Replacer is not deployed.

### Pipeline integration

A typical image refresh pipeline stage (after initial setup) runs only Steps 3–4:

This upload/build snippet is not a complete release pipeline: publish candidates excluded from latest,
then require pilot validation and approval before clearing the exclusion. Use production holds when
per-pool release sequencing is required.

```powershell
# Step 3 — refresh artifacts (skip if no software changes this cycle)
.\deployments\Update-ImageArtifacts.ps1 `
    -StorageAccountResourceId $artifactsStorageAccountResourceId

# Step 4 — build new image
.\deployments\Invoke-ImageBuilds.ps1 `
    -Location $location `
    -ParameterFilePrefixes @('<image-build-prefix>')

# Step 5 is NOT required — Session Host Replacer picks up the new gallery version automatically.
# Monitor replacement progress via the Azure Monitor Workbook deployed with the add-on.
```

AVD Shared Services (Step 1), Image Management infrastructure (Step 2), and Host Pool (Step 5) are deployed once and not part of the recurring pipeline unless infrastructure is changing.

## Ongoing VM Application Lifecycle

Use this path for independently versioned applications that do not need to be baked into the image:

```mermaid
flowchart LR
  A["1. Update application artifact"] -->
  B["2. Package and upload ZIP"] -->
  C["3. Publish immutable VM Application version"] -->
  D["4. Update sessionHostVmApplications"] -->
  E["5. Redeploy assignment policy"] -->
  F["6. Remediate existing hosts intentionally"]
  E --> G["Future hosts receive assignment automatically"]
```

Package creation, Gallery publication, and fleet assignment are intentionally separate. This
prevents every uploaded script or configuration artifact from becoming deployable software and
keeps application release approval independent from host-pool infrastructure deployment.

When a selected application version changes, Azure VM Applications uses the published lifecycle
commands. If the application version has no explicit update command, Azure runs the old version's
remove command followed by the new version's install command. Keep policy and configuration
artifacts, security onboarding, OS servicing, and shared host dependencies in their existing image,
customization, or endpoint-management workflows.

---

## Related Resources

- [Quick Start Guide](../get-started/README.md) — Step-by-step walkthrough with portal options
- [Image Management reference](../solutions/image-management/reference.md) — Infrastructure parameters
- [Update-ImageArtifacts Script](../solutions/image-management/reference-artifact-script.md) — Artifact upload options
- [VM Application Publishing Guide](../solutions/image-management/vm-applications.md) — Explicit publication and assignment handoff
- [Image Build Guide](../solutions/image-build/README.md) — Image build parameters and monitoring
- [Host Pool Deployment Guide](../solutions/host-pools/README.md) — Full host pool parameter reference
- [Air-Gapped Cloud Guide](../plan/air-gapped-clouds.md) — Secret/Top Secret cloud considerations
