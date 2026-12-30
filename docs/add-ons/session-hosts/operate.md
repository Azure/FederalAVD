[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Session Hosts
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Session Hosts

Use the Session Hosts add-on to add capacity to a standard-management pool, and use your
approved host lifecycle process to drain and remove hosts.

## Add or replace hosts

For another batch, use the add-on's exported parameter file, a valid host-pool registration token,
and names or indexes that do not overlap existing hosts. `sessionHostNames`, when nonempty,
overrides the convention-based count and starting index. See the
[host-pool add and remove procedure](../../solutions/host-pools/operate.md#add-and-remove-hosts).

Select the intended image in `imageReference` for newly deployed hosts. Publishing a new image
does not replace existing VMs. Validate the candidate, then use a controlled drain-and-replace
process or [Session Host Replacer](../session-host-replacer/README.md) for rolling replacement.
Drain user sessions before removing hosts and follow the approved VM and registration cleanup
process.

**Next:** [Monitor](monitor.md).
