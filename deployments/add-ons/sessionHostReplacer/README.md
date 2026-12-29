# AVD Session Host Replacer

> **Part of the [Federal AVD Solution](../../../README.md)** | See also: [Features Overview](../../../docs/features.md) | [Quick Start Guide](../../../docs/quick-start.md)

Use Session Host Replacer (SHR) to replace standard-management AVD session-host VMs after a newer desktop image has been built and tested. SHR does not build images, patch existing VMs, or rebuild the host pool. Use one SHR deployment per host pool; do not use it with automated host pools that have Session Host Configuration.

## What it is / when to use it

SHR replaces eligible hosts in limited batches, checks replacement registration and health, drains old hosts, and tracks cleanup and recovery. Choose it when you need a controlled image rollout to an existing standard host pool; it is not an image-acceptance test or a guarantee of uninterrupted sessions. Start with the [design overview](../../../docs/add-ons/session-host-replacer/README.md) for the lifecycle and safeguards.

Optional deployment features include private network access, customer-managed keys for Function App storage, workspace-based monitoring and a workbook, and dedicated-host reuse in DeleteFirst. Workbook deployment requires a Log Analytics workspace.

## Choose a mode

**SideBySide** deploys and validates replacements before retiring old hosts; the pool can temporarily reach twice its target, so plan for extra capacity. **DeleteFirst** removes a capacity-safe batch first and reuses its names, temporarily reducing capacity; normal replacement drains and notifies users and honors the configured grace period, which can expire and interrupt active sessions. Neither mode guarantees uninterrupted sessions or application correctness.

![SideBySide deploys new hosts before draining and removing old ones; DeleteFirst drains a capacity-safe batch, deletes it, and redeploys with the same names.](../../../docs/images/shr-replacement-modes.png)

See [the capacity trade-off](../../../docs/add-ons/session-host-replacer/README.md#choose-the-capacity-trade-off) for the full comparison and safety details.

## Before you deploy

- **Host pool:** use an existing standard-management host pool. Automated pools with Session Host Configuration use native Session Host Update instead.
- **Identity and Azure roles:** choose system-assigned or pre-created user-assigned identity and review required scopes in [managed identity prerequisites](docs/deployment-guide.md#managed-identity-prerequisites).
- **Graph permissions:** native Entra-joined hosts require Entra cleanup; Intune-enrolled native Entra hosts also require Intune cleanup. Prefer granting permissions to a user-assigned identity before deployment. See [Graph permission setup](docs/deployment-guide.md#grant-graph-api-permissions-to-managed-identity).
- **Scaling plan:** if assigned, its Exclusion tag must match `tagScalingPlanExclusion` (default `ScalingPlanExclusion`). See the [configuration reference](../../../docs/add-ons/session-host-replacer/reference.md#scaling-plan-exclusion-contract).
- **Network:** plan Function App outbound access, Storage access, and operator access separately. Start with the [networking guide](docs/networking-guide.md).
- **Image source:** use a tested marketplace image or the intended Compute Gallery definition/version. Review image eligibility and pilot promotion before enabling production replacement.
- **Template Spec:** use the guided Template Spec form for the first deployment. Keep its exported parameter file for repeat deployments.
- **Monitoring (optional):** a workbook requires `logAnalyticsWorkspaceResourceId`; `deployWorkbook` defaults to `true`, but no workbook is deployed without a workspace ID.

## Deploy

### First deployment: Template Spec form

Publish the add-on Template Spec from the repository root, then deploy it from **Template Specs** in Azure Portal:

```powershell
.\tools\New-TemplateSpecs.ps1 `
    -ResourceGroupName '<template-spec-resource-group>' `
    -Location '<template-spec-location>' `
    -createCustomImage $false `
    -createImageManagement $false `
    -createHostPool $false `
    -CreateAddOns $true
```

Select **AVD Session Host Replacer**, choose **Deploy**, complete the form, and create the deployment. After submission, download and retain the exported parameter file. The form covers identity, host pool, session hosts, networking, infrastructure, and monitoring choices.

### Subsequent deployments: PowerShell

Use the exported parameter file for repeat deployments. Run from the repository root in PowerShell 7.4 or later **on your workstation**:

```powershell
New-AzResourceGroupDeployment `
    -ResourceGroupName '<operations-resource-group>' `
    -TemplateSpecId '<template-spec-version-resource-id>' `
    -TemplateParameterFile '<exported-parameters.json>'
```

Review [redeployment and upgrade guidance](docs/deployment-guide.md#upgrading-an-existing-deployment) before changing code, bindings, or parameter contracts.

### Deploy to Azure buttons

[![Deploy to Azure](../../../docs/images/deploytoazurebutton.png)](https://portal.azure.com/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2FuiFormDefinition.json) [![Deploy to Azure Government](../../../docs/images/deploytoazuregovbutton.png)](https://portal.azure.us/#blade/Microsoft_Azure_CreateUIDef/CustomDeploymentBlade/uri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2Fmain.json/uiFormDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2FAzure%2FFederalAVD%2Fmain%2Fdeployments%2Fadd-ons%2FsessionHostReplacer%2FuiFormDefinition.json)

Blue Button is unavailable in Secret and Top Secret. Use Template Specs or PowerShell in those clouds.

## After deploying

### Confirm first execution

Check the Function App is running, both timer functions are enabled, and the first scheduled invocation can reach ARM and runtime Blob/Table Storage. If monitoring is configured, use the workbook's timer and cycle views; see the [logging guide](docs/logging-guide.md#workbook-and-dashboard). For a stopped or failed operation, use the [operator guide](docs/operator-guide.md#1-find-the-blocker-before-changing-anything).

### Graph permissions for a system-assigned identity

Prefer a user-assigned identity granted before deployment. For a system-assigned identity, keep initiation held until the required Graph permissions are effective; follow the [permission propagation procedure](docs/deployment-guide.md#wait-for-system-assigned-identity-permissions). Restarting the app does not guarantee new permissions apply.

### Tag hosts for automation

Hosts must opt in unless `includePreExistingSessionHosts` is enabled. For manual opt-in, merge the required tags:

```powershell
Update-AzTag -ResourceId '<session-host-vm-resource-id>' -Operation Merge -Tag @{
    IncludeInAutoReplace = 'true'
    AutoReplaceDeployTimestamp = (Get-Date).ToString('o')
}
```

Use the names and values from the [tag reference](../../../docs/add-ons/session-host-replacer/reference.md#session-host-tags). Do not remove drain, recovery, or administrator-owned exclusions to force a rollout.

## Where to go next

- [Operator guide](docs/operator-guide.md) for waits, blockers, recovery, image changes, rollback, and maintenance requests.
- [Canonical replacement flow](../../../docs/add-ons/session-host-replacer/how-it-works.md) for lifecycle, capacity, cleanup, and recovery rules.
- [Deployment guide](docs/deployment-guide.md) for permissions, Template Specs, brownfield naming, schedule behavior, and upgrades.
- [Networking guide](docs/networking-guide.md) for app, Storage, and operator network paths.
- [Configuration reference](../../../docs/add-ons/session-host-replacer/reference.md) for parameters, tags, and defaults.
- [Logging guide](docs/logging-guide.md) for telemetry, workbook use, and diagnostic queries.
- [Monthly Image Operations](../../../docs/monthly-image-operations.md) for pilot validation and image promotion.
- For a maintenance window, use [`Start-SessionHostMaintenanceReplacement.ps1`](docs/operator-guide.md#schedule-a-one-time-maintenance-override); for manual drain/restore, use [`Set-SessionHostMaintenanceMode.ps1`](../../../deployments/Set-SessionHostMaintenanceMode.ps1).

## License

See the repository root [LICENSE](../../../LICENSE).
