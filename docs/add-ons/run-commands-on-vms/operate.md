[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Add-ons](../README.md) › Run Commands on VMs
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · **Operate** · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · [Reference](reference.md)

# Operate Run Commands on VMs

## Execute scripts

Choose VM names or a prefix and index range, then select an inline script, URI, or multiple
scripts. For multiple scripts, each object contains `name`, `blobNameOrUri`, and optional
`arguments`. The shared customization wrapper parses the documented named-argument syntax;
it does not evaluate arbitrary PowerShell expressions. EXE, MSI, and BAT execution uses the
wrapper's exit-code handling, accepting `0` and `3010` by default.

Supply identities with the data-plane permissions described in [Plan](plan.md). The same
identity may be used for scripts and logs if it has both permissions. Confirm effects and
execution order on representative hosts before targeting a larger group.

**Next:** [Monitor](monitor.md)
