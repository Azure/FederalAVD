[FederalAVD](../../README.md) › [Docs](../README.md) › [Operate](README.md) › Run FederalAVD after day 1
[**Home**](../../README.md) | [**Documentation**](../README.md) | [**Quick Start**](../get-started/README.md) | [**Host Pool Deployment**](../solutions/host-pools/README.md) | [**Image Build**](../solutions/image-build/README.md) | [**Add-Ons**](../add-ons/README.md)

# Run FederalAVD after day 1

After the first deployment, keep the host pool as the serving platform and treat
the gallery image as the release artifact. Refresh the image, validate the exact
version, and update session hosts through the lifecycle model selected at deployment
time. Routine image updates do not require redeploying the host-pool infrastructure.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/day2-operations-dark.png">
  <img alt="Day 2 operations at a glance" src="../images/day2-operations.png">
</picture>

## Operating model

Pool type decides who owns the VMs and how they get updates.

| Pool type | Who owns the VMs | How hosts get updates | [Image profile](../solutions/image-build/plan.md#choose-a-vdi-optimization-profile) |
| --- | --- | --- | --- |
| Personal | You (standard management) | In place, with Intune where the cloud has it, or Configuration Manager or WSUS where it doesn't. | Persistent |
| Pooled, automated | AVD (session host configuration) | Native Session Host Update deploys hosts from the new image version. | NonPersistent |
| Pooled, standard management | You | Session Host Replacer (SHR) or your own pipeline replaces hosts from the new image version. | NonPersistent |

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
| Monthly updates | Custom Image plus Session Host Replacer for pooled standard-management image-managed fleets, or your own pipeline. | [Image Build](../solutions/image-build/README.md), [Session Host Replacer](../add-ons/session-host-replacer/README.md), [Automation](automation-pipelines.md) |
| Right-size capacity | Schedule power management and review capacity settings for standard pools. | [Scaling plans](../solutions/host-pools/operate.md#scaling-plans) |
| Alerting | Monitor host-pool capacity, session-host health, profiles, storage, and service health. | [AVD Alerts](../add-ons/avd-alerts/README.md) |
| Profile share capacity | Adjust supported Azure Files SMB profile-share quotas; Azure Files only. | [Storage Quota Manager](../add-ons/storage-quota-manager/operate.md) |
| Profile ACL repair | Repair existing FSLogix profile permissions for identity-based access. | [FSLogix profile ACL repair](repair-fslogix-profile-acl.md) |
| Add hosts | Deploy additional VMs into an existing standard-management pool; standard pools only. | [Session Hosts add-on](../add-ons/session-hosts/README.md) |
| Force-tunneled Microsoft 365 routes | Keep Microsoft 365 route prefixes current and choose direct or firewall-inspected egress. | [Keep Microsoft 365 off the forced tunnel](../add-ons/m365-route-table-updater/README.md) |

## Your monthly image routine (connected clouds)

Use this release loop for standard-management pools that consume a custom gallery
image. Automated host pools use native Session Host Update instead of this SHR path.

1. **Refresh artifacts.** Run `Update-ImageArtifacts.ps1` to stage current software
   sources, package artifacts, and upload them to Image Management storage. See the
   [Update-ImageArtifacts guide](../solutions/image-management/reference-artifact-script.md).

2. **Build a new image version.** Use [Image Build](../solutions/image-build/README.md) to publish a
   gallery version. For repeat builds, [`Invoke-ImageBuilds.ps1`](../../deployments/Invoke-ImageBuilds.ps1)
   submits builds for the parameter-file prefixes you provide and waits for them.

3. **Validate on a pilot host pool.** Test the exact gallery version with representative
   applications, sign-in, profiles, and user workflows before production promotion.
   See the [pilot validation guidance](../add-ons/session-host-replacer/README.md#why-the-rollout-is-guarded).

4. **Roll out the same version.** Use [Session Host Replacer](../add-ons/session-host-replacer/README.md)
   to replace eligible standard-pool hosts in controlled batches. SHR performs rollout;
   it does not build the image or redeploy the host-pool infrastructure.

5. **Watch alerts and recover.** Monitor [AVD Alerts](../add-ons/avd-alerts/README.md) and rollout status.
   If rollback is needed, use the [SHR operator guide](../add-ons/session-host-replacer/operate.md);
   rollback is operator-initiated, and retained-host rollback is optional in SideBySide
   and unavailable in DeleteFirst.

This routine covers connected clouds. For Secret and Top Secret, use the
[Monthly Image Operations guide](monthly-image-release.md) for the air-gapped
release workflow.

## Persistent or personal hosts

Service persistent or personal hosts in place with Intune where the cloud has it, or
Configuration Manager or WSUS where it doesn't. The `Persistent` VDI optimization profile leaves
software update channels and Windows Update tasks intact; see [Choose a VDI
optimization profile](../solutions/image-build/plan.md#choose-a-vdi-optimization-profile).
