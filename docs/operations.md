[**Home**](../README.md) | [**Documentation**](README.md) | [**Quick Start**](quick-start.md) | [**Host Pool Deployment**](hostpool-deployment.md) | [**Image Build**](image-build.md) | [**Add-Ons**](add-ons.md)

# Run FederalAVD after day 1

After the first deployment, keep the host pool as the serving platform and treat
the gallery image as the release artifact. Refresh the image, validate the exact
version, and update session hosts through the lifecycle model selected at deployment
time. Routine image updates do not require redeploying the host-pool infrastructure.

![Day 2 operations at a glance](images/day2-operations.png)

## Operating model

Change the image version, not the host-pool definition. Build and publish a new
gallery version, test that exact version, and then replace or update session hosts
through the management model selected for the pool.

These are three operating tracks, not three peer management modes: personal versus
pooled describes pool type, while Standard management and Session Host Configuration
describe who owns the VM lifecycle.

- **Personal host pools:** use Standard management and service hosts in place with
   your endpoint-management tools.
- **Pooled, automated:** AVD owns the host lifecycle through Session Host
   Configuration and uses native Session Host Update for image changes.
- **Pooled, standard-management:** you own the VM lifecycle. Use SHR or your own
   pipeline for image-managed fleets; service persistent hosts in place.

Keep a previous gallery version available for the rollback strategy supported
by your rollout mode.

## Separate publication from rollout

Uploading artifacts prepares inputs, and an image build publishes a gallery
version; neither operation updates running session hosts by itself. Record the
exact image version, pilot result, and target production pools with the change so
the rollout stays tied to the version that was tested.

## Routine chores

| Chore | Use | Guide |
| --- | --- | --- |
| Monthly updates | Custom Image plus Session Host Replacer for pooled standard-management image-managed fleets, or your own pipeline. | [Image Build](image-build.md), [Session Host Replacer](session-host-replacer.md), [Automation](automation-guide.md) |
| Right-size capacity | Schedule power management and review capacity settings for standard pools. | [Scaling plans](hostpool-deployment.md#scaling-plans) |
| Alerting | Monitor host-pool capacity, session-host health, profiles, storage, and service health. | [AVD Alerts](avd-alerts.md) |
| Profile share capacity | Adjust supported Azure Files SMB profile-share quotas; Azure Files only. | [Storage Quota Manager](storage-quota-manager.md) |
| Add hosts | Deploy additional VMs into an existing standard-management pool; standard pools only. | [Session Hosts add-on](../deployments/add-ons/sessionHosts/README.md) |
| Force-tunneled Microsoft 365 routes | Keep Microsoft 365 route prefixes current in the route table. | [M365 Route Table Updater](m365-route-table-updater.md) |

## Your monthly image routine (connected clouds)

Use this release loop for standard-management pools that consume a custom gallery
image. Automated host pools use native Session Host Update instead of this SHR path.

1. **Refresh artifacts.** Run `Update-ImageArtifacts.ps1` to stage current software
   sources, package artifacts, and upload them to Image Management storage. See the
   [Update-ImageArtifacts guide](update-image-artifacts.md).

2. **Build a new image version.** Use [Image Build](image-build.md) to publish a
   gallery version. For repeat builds, [`Invoke-ImageBuilds.ps1`](../deployments/Invoke-ImageBuilds.ps1)
   submits builds for the parameter-file prefixes you provide and waits for them.

3. **Validate on a pilot host pool.** Test the exact gallery version with representative
   applications, sign-in, profiles, and user workflows before production promotion.
   See the [pilot validation guidance](session-host-replacer.md#why-the-rollout-is-guarded).

4. **Roll out the same version.** Use [Session Host Replacer](session-host-replacer.md)
   to replace eligible standard-pool hosts in controlled batches. SHR performs rollout;
   it does not build the image or redeploy the host-pool infrastructure.

5. **Watch alerts and recover.** Monitor [AVD Alerts](avd-alerts.md) and rollout status.
   If rollback is needed, use the [SHR operator guide](../deployments/add-ons/sessionHostReplacer/docs/operator-guide.md);
   rollback is operator-initiated, and retained-host rollback is optional in SideBySide
   and unavailable in DeleteFirst.

This routine covers connected clouds. For Secret and Top Secret, use the
[Monthly Image Operations guide](monthly-image-operations.md) for the air-gapped
release workflow.

## Persistent or personal hosts

Service persistent or personal hosts in place with your normal operating-system
and application-management tools. The `Persistent` VDI optimization profile leaves
software update channels and Windows Update tasks intact; see [Choose a VDI
optimization profile](image-build.md#choose-a-vdi-optimization-profile).

## Image attribution

Visual in this file was generated with Microsoft Copilot.
