[FederalAVD](../../../README.md) › [Docs](../../README.md) › [Solutions](../README.md) › Image Management
[Overview](README.md) · [Plan](plan.md) · [Deploy](deploy.md) · [Operate](operate.md) · [Monitor](monitor.md) · [Troubleshoot](troubleshoot.md) · **Reference** · [Artifacts](artifacts.md) · [VM Applications](vm-applications.md)\
Reference pages: [Parameters](reference.md) · [Artifact contract](reference-artifact-contract.md) · [Artifact authoring](reference-artifact-authoring.md) · [Artifact helpers](reference-artifact-helpers.md) · [Artifact script](reference-artifact-script.md) · [Artifact downloads](reference-artifact-downloads.md) · **Artifact staging**

# Artifact staging

Stage complete artifact packages and required files before running the updater.

## Artifacts Directory Structure

> **Getting started quickly:** `customer-examples/artifacts/` contains ready-to-use packages for common software (Chrome, FSLogix, VS Code, STIGs, and more). Copy any folder directly into `customer/artifacts/` and run the script. See [`customer/README.md`](../../../customer/README.md) for the full list and copy commands.

The script stages `deployments/shared/artifacts/` first, then overlays `customer/artifacts/`.
The repository includes VC++, WebRTC, Edge policy CAB, and Office policy EXE snapshots.

> **Where to place pre-staged files:**
>
> - **Teams runtime installers:** VC++ and WebRTC snapshots are staged from repository artifacts. Put missing WebView2 or approved replacement installers directly in `customer/artifacts/` using the exact base-manifest filenames. Required installed runtimes can be reused without their blobs; see the [Teams runtime contract](../../../deployments/imageBuild/README.md#requireteamswebrtc).
> - **Optimizer policy packages:** The Edge CAB and Office EXE are staged from repository artifacts. Full optimization profiles use these loose files when artifact storage is configured.
> - **Custom application packages**: place the installer and any scripts in a named subdirectory, e.g., `customer/artifacts/Google-Chrome-Enterprise/`. The subdirectory name becomes the zip/package name.
> - **Prebuilt artifact ZIPs transferred from low**: place only selected approved ZIPs at the root of `customer/artifacts/`; they are uploaded unchanged. Do not copy the full local-package output, and do not also stage the same artifact's source folder.
> - If you use `-CustomerRootPath`, substitute `<CustomerRootPath>\artifacts\` for `customer/artifacts/` in both cases above.

```text
stagedArtifacts/
├── uploadedFileVersionInfo.txt        (auto-generated version log)
├── Google-Chrome-Enterprise/          → compressed to Google-Chrome-Enterprise.zip
│   ├── Install-Chrome.ps1
│   └── GoogleChromeEnterprise.msi
├── DoD-STIGs/                         → compressed to DoD-STIGs.zip
│   ├── Apply-STIGsAVD.ps1
│   ├── lgpo.zip
│   └── STIGs.zip
└── teamsbootstrapper.exe              → uploaded as-is (root file)
```

Customer files win the initial overlay, but a subsequent successful download to the same path can
replace the staged file. Use `-SkipDownloadingNewSources` to preserve pre-staged files after
verifying that all required sources are present.

Each subdirectory is compressed into a zip file and uploaded to the `artifacts` blob container.

**For full details on creating custom artifact packages:** [Artifacts and Image Management Guide](artifacts.md)

**Next:** [Overview](README.md).
