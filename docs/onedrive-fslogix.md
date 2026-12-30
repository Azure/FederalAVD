[**Home**](../README.md) | [**Quick Start**](get-started/README.md) | [**Host Pool Deployment**](solutions/host-pools/README.md) | [**Image Build**](solutions/image-build/README.md) | [**Artifacts**](solutions/image-management/artifacts.md) | [**Features**](reference/features.md) | [**Parameters**](reference/parameters.md) | [**Compliance**](plan/compliance/README.md) | [**BCDR**](plan/bcdr.md)

# OneDrive, FSLogix, and Storage Sense

This guide covers how OneDrive, FSLogix profile containers, and Storage Sense interact on AVD session hosts.

## Configuration choices

The image optimization profile describes how the session-host operating system is serviced. It does not
install OneDrive, enable Known Folder Move (KFM), or configure FSLogix. Treat these as related but
separate choices:

- **OneDrive is available in every cloud FederalAVD supports** (Commercial, Government, Secret, and Top Secret). Each cloud has its own OneDrive endpoints and service backend. The OneDrive, Known Folder Move, and Files On-Demand configuration is the same in every cloud.
- Set `installOneDrive` to `true` to install OneDrive per-machine. Per-machine installation is
  required for supported OneDrive use on nonpersistent virtual desktops.
- Use the
  [Configure-OneDrivePolicy example](../customer-examples/artifacts/Configure-OneDrivePolicy/README.md)
  after OneDrive installation to enable silent account configuration, Files On-Demand, silent KFM,
  prevention of KFM opt-out, and configurable low-free-space warning and download-blocking
  thresholds. Copy the example to `customer/artifacts/` before customization.
- Use the latest FSLogix release for nonpersistent OneDrive deployments. A Profile Container is
  the recommended default when the complete Windows profile and Microsoft 365 state should roam.
  Do not allow the same user's container to be used concurrently by multiple sessions.
- Ensure the session hosts can reach their cloud's OneDrive and Microsoft 365 endpoints through the approved network path. KFM and Files On-Demand are not offline data services; an online-only file needs that connectivity when it is opened.

| Host-pool scenario | Recommended configuration |
| --- | --- |
| **Pooled, image-managed** | `NonPersistent`; per-machine OneDrive; current FSLogix Profile Container; Files On-Demand enabled; KFM where OneDrive endpoints and licensing are available. Storage Sense runs daily and dehydrates eligible cloud content after 30 days. |
| **Pooled with external hardening** | `None`; manage update channels, OneDrive, Storage Sense, and FSLogix settings in the external management baseline. |
| **Personal, persistent** | `Persistent`; per-machine OneDrive; KFM and Files On-Demand recommended based on organizational data policy. Storage Sense runs monthly and dehydrates eligible cloud content after 30 days. FSLogix remains optional based on the profile architecture. |
| **RemoteApp** | Test the complete published-app sign-in and sign-out flow. Use the KFM artifact's `-RemoteAppShell Enabled` when OneDrive must remain active with RemoteApp sessions. |
| **Air-gapped clouds (Secret and Top Secret)** | Same OneDrive configuration as the other clouds, using the cloud's own OneDrive endpoints and service. Install OneDrive per-machine in the custom image from the target cloud's installer; see the [air-gapped guide](plan/air-gapped-clouds.md#microsoft-365-office-teams-and-onedrive). |

## How Profile Space Is Reclaimed

The default OneDrive sync root is under `%UserProfile%`. With an FSLogix Profile Container, the
OneDrive placeholders, metadata, cache, and hydrated file content therefore occupy space inside
the VHDX. OneDrive content is not automatically stored outside the profile container.

1. Files On-Demand makes new synchronized files online-only by default and downloads content when
   a user opens it.
2. Storage Sense returns eligible cloud-backed content that has not been opened for 30 days to
   online-only state. It also cleans eligible temporary files and Recycle Bin content. It does not
   delete Downloads content in this solution.
3. Dehydration creates free space inside the container, but does not shrink the physical VHDX.
4. FSLogix evaluates a dynamically expanding container for VHD disk compaction at sign-out and can
   reclaim physical space when its compaction threshold is met. The Optimize Drives service
   (`defragsvc`) must remain Manual or Automatic for this evaluation, so the image optimizer sets
   it to Manual rather than disabling it.

Storage Sense can make infrequently used content require a new download. Validate the 30-day
threshold against offline-access requirements, network capacity, profile-container size, and user
sign-out times. Size storage for actual hydrated content and application data rather than assuming
Files On-Demand keeps profile containers small.

## KFM Rollout Checklist

Before enabling silent KFM broadly:

1. Verify OneDrive licensing, user provisioning, Microsoft Entra device join, and required endpoint
   connectivity. Silent account configuration relies on a Microsoft Entra credential available to
   the user session.
2. Resolve existing Windows Folder Redirection and KFM mappings to other Microsoft 365 tenants.
3. Pilot with representative users and data sets, then stage the deployment to control initial
   upload traffic. Microsoft recommends pairing silent KFM with the prompt policy so users can
   remediate silent-move failures.
4. Confirm Desktop, Documents, and Pictures complete synchronization before relying on image or
   profile replacement. Discarding a nonpersistent local profile can lose unsynchronized local
   changes even though content already synchronized to OneDrive remains in the service.
5. Monitor OneDrive sync health, FSLogix attach/compact events, VHDX growth, and sign-out duration.

References:

- [Use the OneDrive sync app on virtual desktops](https://learn.microsoft.com/en-us/sharepoint/sync-vdi-support)
- [Redirect and move Windows known folders to OneDrive](https://learn.microsoft.com/en-us/sharepoint/redirect-known-folders)
- [Use OneDrive policies to control sync settings](https://learn.microsoft.com/en-us/sharepoint/use-group-policy)
- [Configure Storage Sense](https://learn.microsoft.com/en-us/windows/configuration/storage/storage-sense)
- [FSLogix VHD disk compaction](https://learn.microsoft.com/en-us/fslogix/concepts-vhd-disk-compaction)
