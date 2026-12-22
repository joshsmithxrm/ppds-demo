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

## Where the project is today

The project is being rebuilt around a store locator: State, City and ZIP Code tables, a Store Location table, one plug-in and one form. The Store Location parts and the demonstrations are not here yet. Until they are, the repository still holds some older samples that they will replace.

| Path | Contents | Future |
|------|----------|--------|
| `solutions/PPDSDemo/` | Unpacked solution: State, City and ZIP Code tables, Demo Record table, plug-in steps | Stays; Demo Record is replaced by Store Location |
| `src/PluginPackages/PPDSDemo.PluginPackage/` | Plug-in package (NuGet) | Stays; its plug-in moves to Store Location |
| `src/Plugins/PPDSDemo.Plugins/` | Classic plug-in assembly on Account and Contact | Replaced |
| `src/Console/PPDS.Dataverse.Demo/` | Console app that uses the PPDS .NET packages | Replaced by the SDK demonstration |
| `src/Shared/PPDSDemo.Entities/` | Generated early-bound classes | Stays, cut to the tables in use |
| `src/WebResources/` | Account form script | Replaced |
| `notebooks/`, `scratchpad/`, `scripts/` | Older data samples | Replaced |
| `tools/` | Extract and deploy plug-in registrations, generate classes | Stays |

## Build

You need the [.NET SDK](https://dotnet.microsoft.com/download) 10. The plug-in projects target .NET Framework 4.6.2 and also build on Linux and macOS.

```bash
git clone https://github.com/joshsmithxrm/ppds-demo.git
cd ppds-demo
dotnet build PPDSDemo.sln -c Release
```

## Register the plug-ins

Each plug-in declares its steps in code with `[PluginStep]` and `[PluginImage]` from the [PPDS.Plugins](https://www.nuget.org/packages/PPDS.Plugins) package. The PPDS CLI reads those attributes into a `registrations.json` file, which is committed, and deploys from that file.

The scripts need PowerShell and the CLI (`dotnet tool install --global PPDS.Cli`). Use a development environment that you can change freely: the current plug-ins run on Account and Contact.

```powershell
# Once: create the profile and sign in through the browser
ppds auth create --name ppds-demo-dev --environment https://yourorg.crm.dynamics.com

./tools/Extract-PluginRegistrations.ps1 -Project PPDSDemo.Plugins -Build
./tools/Deploy-Plugins.ps1 -Project PPDSDemo.Plugins -WhatIf   # preview
./tools/Deploy-Plugins.ps1 -Project PPDSDemo.Plugins
```

If the environment already has an older `PPDSDemo.Plugins` assembly with `ProcessAccountPlugin`, remove that plug-in type first. This source no longer contains it, and Dataverse is expected to refuse an update that drops a registered type.

Extracting `PPDSDemo.PluginPackage` with the script fails until [power-platform-developer-suite#2290](https://github.com/joshsmithxrm/power-platform-developer-suite/issues/2290) is fixed.

## Workflows

| Workflow | Runs |
|----------|------|
| `pr-validate.yml` | On every pull request. Builds the code and packs the solution when either changed |
| `codeql.yml` | Security scan on code changes and weekly |
| `ci-build.yml` | By hand. Builds and packs the solution, and deploys nothing |
| `ci-export.yml`, `cd-qa.yml`, `cd-prod.yml` | Never. They are turned off in GitHub Actions |

Working rules for contributors and agents are in [CLAUDE.md](CLAUDE.md).

## License

MIT. See [LICENSE](LICENSE).
