# AVD Networking

Networking optionally deploys a VNet, subnets, routing and private DNS zones for FederalAVD.
It can also create or link private DNS zones without creating a VNet.

## First deployment

Publish the Template Spec and deploy Networking through its Portal form. Use the Template Spec
or a parameter file in Azure Government Secret and Top Secret; see the [deployment guide](../../docs/solutions/networking/deploy.md).
This deployment does not provide a Blue Button link.

## Repeat deployment

Reuse the exported parameter file with PowerShell or Azure CLI. Review subnet and routing changes
before redeployment; see [operating guidance](../../docs/solutions/networking/operate.md).

## Networking documentation

- [Overview](../../docs/solutions/networking/README.md)
- [Plan](../../docs/solutions/networking/plan.md)
- [Deploy](../../docs/solutions/networking/deploy.md)
- [Operate](../../docs/solutions/networking/operate.md)
- [Monitor](../../docs/solutions/networking/monitor.md)
- [Troubleshoot](../../docs/solutions/networking/troubleshoot.md)
- [Reference](../../docs/solutions/networking/reference.md)

For support, see [GitHub Issues](https://github.com/Azure/FederalAVD/issues). The project is
licensed under the [MIT License](../../LICENSE).

**Next:** [Networking overview](../../docs/solutions/networking/README.md).
