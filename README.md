# PPDS Demo

The one small, realistic Dataverse project that the [Power Platform Developer Suite](https://github.com/joshsmithxrm/power-platform-developer-suite) (PPDS) 2.0 demonstrations run against. If a demonstration works here, from this source, PPDS does what it says.

It is not a starter template or an Azure sample.

## The demonstrations

| Demonstration | What it shows |
|---------------|---------------|
| Deliver a change | Change a plug-in, register it from its attributes, deploy it and prove it works |
| Investigate | Find records with wrong data in a notebook |
| Correct | Fix those records safely and check the result |
| Migrate | Move the project's data with its relationships intact |
| Develop with the SDK | A C# program that signs in as an application and loads a file into Dataverse |

## What is in it

A company keeps a list of store locations, and each address must agree with its ZIP code. Of the 200 stores, 12 have a wrong city or state on purpose, so every demonstration has a known right answer.

| Path | Contents |
|------|----------|
| `solutions/PPDSDemo/` | Unpacked solution: State, City, ZIP Code and Store Location tables, an app that shows the stores, and the plug-in's steps |
| `src/PluginPackages/PPDSDemo.PluginPackage/` | Plug-in package: fills in a store's city and state from its ZIP code, and refuses a ZIP code that doesn't exist |
| `tests/` | Tests for the plug-in |
| `data/` | The ZIP codes, the stores and the list of wrong ones |
| `notebooks/` | A notebook for VS Code that finds the stores with a wrong address |
| `tools/` | Set up and reset the demo, extract, check and deploy the plug-in registrations |
| `src/Console/PPDS.Dataverse.Demo/`, `scratchpad/`, `docs/guides/` | An older console app and its guide. A small program for the SDK demonstration will replace them |

## Build

You need the [.NET SDK](https://dotnet.microsoft.com/download) 10. The plug-in targets .NET Framework 4.6.2 and also builds on Linux and macOS.

```bash
git clone https://github.com/joshsmithxrm/ppds-demo.git
cd ppds-demo
dotnet build PPDSDemo.sln -c Release
```

`global.json` selects SDK 10 even when a newer one is installed. With SDK 11 the build leaves the plug-in out of its own package.

## Set up the demo the first time

You need:

- a development environment that you can change freely. Importing the solution into a second environment has not been tested yet. It depends on Microsoft's default app icon, from the solution `AppModuleWebResources` 2.5 or later
- [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell)
- the [Power Platform CLI](https://aka.ms/PowerPlatformCLI) (`pac`), to pack the solution
- the PPDS CLI (`ppds`) 2.0 or later

Until `ppds` 2.0 is released, build it from the `main` branch of PPDS. That needs [.NET SDK](https://dotnet.microsoft.com/download/dotnet/10.0) 10.0.115 or a later 10.0.1xx. A higher band, such as 10.0.4xx, builds this demo but not `ppds`. Clone PPDS next to this repository and run its script from its own folder, so that the right SDK is used. The script replaces a `ppds` that is already installed.

```powershell
git clone https://github.com/joshsmithxrm/power-platform-developer-suite.git ../power-platform-developer-suite
Push-Location ../power-platform-developer-suite
./scripts/Install-LocalCli.ps1
Pop-Location
ppds --version
```

Sign in, pack the solution with its plug-in, and run the setup script:

```powershell
ppds auth create --name ppds-demo-dev --environment https://yourorg.crm.dynamics.com

dotnet build PPDSDemo.sln -c Release
$package = 'solutions/PPDSDemo/src/pluginpackages/ppds_PPDSDemo.PluginPackage/package'
New-Item $package -ItemType Directory -Force
Copy-Item src/PluginPackages/PPDSDemo.PluginPackage/bin/Release/ppds_PPDSDemo.PluginPackage.1.0.0.nupkg $package/ppds_PPDSDemo.PluginPackage.nupkg
pac solution pack --zipfile PPDSDemo.zip --folder solutions/PPDSDemo/src --packagetype Unmanaged

./tools/Setup-Demo.ps1 -ProfileName ppds-demo-dev -Environment https://yourorg.crm.dynamics.com -SolutionZip PPDSDemo.zip
```

This takes several minutes. The script imports the solution, deploys the plug-in, and loads the ZIP codes and the stores. It never opens a sign-in page and never asks a question.

Two things it does reach the whole environment: it publishes all unpublished changes after the import, and it turns on plug-in trace logging for errors if that is off.

## Reset the demo

Run the script again without the solution, as often as you like:

```powershell
./tools/Setup-Demo.ps1 -ProfileName ppds-demo-dev -Environment https://yourorg.crm.dynamics.com
```

It replaces all stores with the ones in `data/stores.csv` and checks that exactly the 12 stores in `data/wrong-stores.csv` have a wrong address. It loads the ZIP codes again only when rows are missing or that check fails.

The demonstrations read the trace of a refused store. A trace appears about 15 to 30 seconds after the error, so wait half a minute before you list traces.

## Change the plug-in

The plug-in declares its steps in code with `[PluginStep]` from the [PPDS.Plugins](https://www.nuget.org/packages/PPDS.Plugins) package. The CLI reads them into `registrations.json`, which is committed, and deploys from that file. The pull request check fails when the two don't match.

```powershell
./tools/Extract-PluginRegistrations.ps1 -Build
./tools/Deploy-Plugins.ps1 -Profile ppds-demo-dev -WhatIf   # preview
./tools/Deploy-Plugins.ps1 -Profile ppds-demo-dev
```

## Workflows

| Workflow | Runs |
|----------|------|
| `pr-validate.yml` | On every pull request. Builds and tests the code, checks that `registrations.json` matches it, and packs the solution, when either changed |
| `codeql.yml` | Security scan on code changes and weekly |
| `ci-build.yml` | By hand. Builds and packs the solution, and deploys nothing |
| `ci-export.yml`, `cd-qa.yml`, `cd-prod.yml` | Never. They are turned off in GitHub Actions |

Working rules for contributors and agents are in [CLAUDE.md](CLAUDE.md).

## License

MIT. See [LICENSE](LICENSE).
