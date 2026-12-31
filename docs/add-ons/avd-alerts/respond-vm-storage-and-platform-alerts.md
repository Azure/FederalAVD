[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › AVD Alerts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md) · [Host and profile response](respond-host-and-profile-alerts.md) · **VM, storage and platform response**

# Respond to VM, storage, and platform alerts

Use these responses for local disk, VM performance, Azure Files, ANF, and Service Health alerts. Service Health activity-log rules do not declare a severity.

## Session Host Local Disk

> Controlled by `enableLocalDiskAlerts`. Disable if using ephemeral OS disks.

### AVD - VM Local Disk Space Low - 10pct — Sev 2

**Trigger:** A session host C: drive has 10% or less free space remaining.

**Meaning:** The OS disk is filling up. When it reaches 0%, the session host will become unstable and AVD services may fail.

**Response:**

- Identify the affected `ComputerName` from the alert dimensions.
- Check what is consuming disk space. Common culprits:
  - Windows temp files (`%TEMP%`, `C:\Windows\Temp`)
  - Local FSLogix profile cache (if using `IsDynamic` VHDs without cloud cache)
  - Application logs or crash dumps
  - Windows Update cache
- Run `cleanmgr` or a disk cleanup script. For a fleet-wide issue, use Run Commands on VMs.
- Consider increasing the OS disk size or switching to ephemeral OS disks if this recurs.

---

### AVD - VM Local Disk Space Low - 5pct — Sev 1

**Trigger:** A session host C: drive has 5% or less free space.

**Meaning:** Critical. The session host is at risk of becoming unresponsive imminently.

**Response:**

- **Immediate:** Put the host in drain mode (Host Pool → Session Hosts → Allow New Sessions: off).
- Connect to the host and free disk space immediately.
- If you cannot free enough space, drain active sessions and reimage the host.
- After resolution, investigate root cause to prevent recurrence.

---

## VM Performance

> Controlled by `enableCpuAlerts`, `enableMemoryAlerts`, `enableOsDiskAlerts`. Metric alerts scoped to the VM resource group.

### AVD - Session Host CPU > 85% — Sev 2

**Trigger:** Average CPU utilization on a session host exceeded 85% over a 15-minute window.

**Meaning:** The host is under heavy CPU load. Users on this host may notice application sluggishness.

**Response:**

- Identify the affected VM from the alert resource metadata.
- Check which processes are consuming CPU (Process Explorer, `Get-Process`).
- Drain new connections to this host while investigating.
- If caused by a runaway process, kill it. If the load is legitimate (too many users), drain users and redistribute.
- Review the scaling plan to ensure load distribution is balanced across the pool.

---

### AVD - Session Host CPU > 95% — Sev 1

**Trigger:** Average CPU exceeded 95% over 15 minutes.

**Meaning:** The host is saturated. Users are experiencing severe performance degradation.

**Response:**

- **Immediate:** Set AllowNewSessions = false on this host.
- If there are active sessions, gracefully log off or migrate users.
- Investigate and resolve the CPU cause. If a user process is responsible, terminate it.
- After remediation, re-enable the host and monitor.

---

### AVD - Available Memory < 2 GB — Sev 2 / < 1 GB — Sev 1

**Trigger:** Available memory dropped below 2 GB (Sev 2) or 1 GB (Sev 1).

**Meaning:** The session host is running low on memory. Application crashes and paging to disk will follow.

**Response:**

- Drain new connections to the affected host.
- Identify high-memory processes. Common culprits: browser tabs, Teams, Office applications with large documents.
- For < 1 GB: log off users immediately to prevent crashes.
- Long-term: review the VM SKU for memory-to-user ratio. Add a memory-scaling trigger to the scaling plan.

---

### AVD - OS Disk Bandwidth > 85% / > 95% — Sev 2 / 1

**Trigger:** OS disk bandwidth consumed percentage at or above 85% (Sev 2) or 95% (Sev 1).

**Meaning:** The session host is near or at its disk I/O limit. This causes I/O queuing and latency spikes for all users on the host.

**Response:**

- Check if FSLogix profile I/O is the driver — large profiles with heavy write activity.
- Check for antivirus scanning the OS disk during peak hours.
- Consider upgrading the OS disk tier (Standard HDD → Standard SSD → Premium SSD → Ultra Disk).
- Ephemeral OS disks eliminate OS disk bandwidth limits for read/write by using local NVMe — consider this if the VM SKU supports it.
- For Sev 1: drain the host immediately and upgrade before re-enabling.

---

## Storage (Azure Files)

> Controlled by `enableStorageLatencyAlerts`, `enableStorageAvailabilityAlerts`, `enableStorageThrottlingAlerts`. Applies when `storageAccountResourceIds` is provided.

### AVD - AzFiles Server Latency Warning / Critical — Sev 2 / 1

**Trigger:** Server-side latency on the storage account has deviated above a dynamically learned
baseline. The Sev 2 (Warning) rule uses medium sensitivity with 3 of 4 evaluation periods
exceeding the baseline; the Sev 1 (Critical) rule uses low sensitivity with all 4 of 4 periods
exceeding the baseline. Dynamic thresholds learn from historical patterns including peak vs.
off-peak, so idle-period spikes from background maintenance operations do not generate alerts.

> **Note:** Dynamic thresholds require approximately 3 days of metric history to establish a
> reliable baseline. On fresh storage accounts, expect a brief warm-up period during which
> the alert may be less accurate.

**Meaning:** The Azure Files service itself is responding slowly. Elevated server latency will
degrade FSLogix profile attach times and any I/O-intensive profile operations.

**Response:**

- Check Azure Status for Azure Files in the affected region.
- Review the share's provisioned IOPS vs. consumed IOPS — if IOPS-limited, increase provisioned capacity.
- Check for large concurrent profile loads (morning logon storm) and stagger logon times if possible.
- For Critical (Sev 1): open an Azure support ticket referencing the storage account and time window.

---

### AVD - AzFiles E2E Latency Warning / Critical — Sev 2 / 1

**Trigger:** End-to-end latency from session host to storage has deviated above a dynamically
learned baseline. Same dynamic threshold behavior as the Server Latency alert above — medium
sensitivity (3 of 4 periods) for Warning, low sensitivity (4 of 4 periods) for Critical.

**Meaning:** The total round-trip including the network path is elevated. E2E latency above the
baseline when server latency is normal implies a network path problem between session hosts and
the storage private endpoint.

**Response:**

- Compare against the Server Latency alerts. If server latency is at baseline but E2E is elevated,
  the issue is the network path, not the storage service.
- Verify the UDR on the session host subnet does not force-tunnel storage traffic through an on-premises appliance.
- Check NSG flow logs for dropped packets on port 445.
- Verify private DNS zone `privatelink.file.core.windows.net` (or cloud equivalent) resolves to the private endpoint IP.

---

### AVD - Storage Availability < 99% — Sev 1

**Trigger:** Storage account availability metric dropped below 99%.

**Meaning:** The Azure Files service is experiencing errors for a meaningful percentage of requests. Profile loads and saves are failing.

**Response:**

- Check Azure Service Health for Azure Files incidents in the region.
- If no platform incident, investigate whether the share is full (check Share Capacity alerts).
- Check for throttling (see Storage Throttling alert below).
- Open an Azure support ticket if availability does not recover within 15 minutes and no platform issue is identified.

---

### AVD - Storage Throttling — Sev 2

**Trigger:** Azure Files file share IOPS are being throttled.

**Meaning:** The share's provisioned IOPS limit has been reached. Requests are being queued or failed with throttle responses.

**Response:**

- Increase the file share's provisioned capacity. For Azure Files Premium, IOPS scale with provisioned capacity (1 IOPS per GiB, minimum 400 IOPS).
- Review whether the share is overprovisioned with users — reduce the concurrent session count or distribute profiles across multiple shares.
- Check whether a compaction operation or large file transfer is causing a burst.

---

### AVD - Azure Files Share Low Space - 15% Remaining / 5% Remaining — Sev 2 / 1

**Trigger:** An Azure Files share has 15% (Sev 2) or 5% (Sev 1) or less free space remaining.

**Meaning:** The share is filling up. When it reaches 100%, new profile VHDs cannot be created and existing ones cannot grow.

**Response:**

- Identify the affected share from the alert dimensions.
- Increase the share's provisioned size: Storage Account → File Shares → {share} → Quota → Edit.
- Review whether old or orphaned VHDs exist in the share (profiles for users who have left).
- Long-term: enable the FSLogix Storage Quota Manager add-on to automate quota increases.

---

## Azure NetApp Files

> Controlled by `enableAnfCapacityAlerts`. Applies when `anfVolumeResourceIds` is provided.

### AVD - ANF Volume Capacity >= 85% — Sev 2 / >= 95% — Sev 1

**Trigger:** ANF volume consumed capacity reached 85% (Sev 2) or 95% (Sev 1).

**Meaning:** The ANF volume is filling up. At 100%, profile VHDs cannot grow and FSLogix will fail.

**Response:**

- Increase the ANF volume size: NetApp Account → Capacity Pool → Volume → Resize.
- Check whether volume auto-grow is configured — ANF supports automatic capacity expansion.
- Review orphaned profile VHDs from departed users.

---

## Azure Service Health

> Controlled by `enableServiceHealthAlerts`. Subscription-scoped.

### AVD - ServiceHealth: Incident

**Trigger:** An active Azure service incident affecting this subscription is detected.

**Response:**

- Open the Azure Service Health blade to review the incident scope and estimated resolution time.
- Communicate the incident to users if AVD-affecting services are listed (Azure Virtual Desktop, Microsoft Entra ID, Azure Files, Azure Automation).
- Check the [Azure Status page](https://azure.status.microsoft) for broader visibility.
- No operational action is required until Microsoft resolves the platform incident.

---

### AVD - ServiceHealth: Maintenance

**Trigger:** Azure has scheduled planned maintenance affecting services in this subscription.

**Response:**

- Review the maintenance window and affected services in Azure Service Health.
- Notify users if maintenance falls during business hours.
- For maintenance affecting session host VMs, consider a proactive reimage or drain before the window.

---

### AVD - ServiceHealth: Advisory

**Trigger:** An Azure health advisory has been issued (feature deprecations, required configuration changes, service behavior changes).

**Response:**

- Review the advisory text. Determine if any action is required for your AVD environment.
- Common advisories: TLS version requirements, storage API changes, networking endpoint changes.
- Track action items in your change management backlog.

---

### AVD - ServiceHealth: Security

**Trigger:** A security advisory has been issued for services in this subscription.

**Response:**

- **Immediate review required.** Treat as a potential vulnerability disclosure.
- Review the advisory in Azure Service Health for affected services and recommended actions.
- If the advisory relates to session host operating system components, accelerate the image refresh cycle.
- Coordinate with your security team per your incident response process.

**Next:** [Overview](README.md)
