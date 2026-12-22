# PPDS Demo

The one small, realistic Dataverse project (`PPDSDemo`, schema prefix `ppds_`) that the PPDS 2.0
demonstrations run against. It is not a starter template or an Azure sample. `README.md` says what is
here today and what will be replaced; add only what a demonstration uses.

## Build and test

CI builds through the `build-solution` action in `ppds-alm` and packs through its `pack-solution`
action; this repo does not show the exact commands those actions run. Local equivalents:

```
dotnet restore PPDSDemo.sln
dotnet build PPDSDemo.sln -c Release
dotnet test PPDSDemo.sln -c Release
```

`global.json` selects .NET SDK 10. SDK 11, and `dotnet pack` with any SDK, make a plug-in package without the plug-in;
the build then fails with NU5128. The cause is in the comment in the plug-in's project file.

`tests/PPDSDemo.PluginPackage.Tests` compiles the plug-in's source for .NET 10, so it runs without Dataverse.
Tests run in `pr-validate.yml` (`RUN_TESTS`, default true); `ci-build.yml` builds with tests off.

## Branches

- PRs to `develop` may come from any branch. `pr-validate.yml` rejects PRs to `main` unless the source
  is `develop` or `hotfix/*`, so feature and fix branches target `develop`.
- Both branches require the `Validation Status` check on an up-to-date branch and refuse force pushes.
  `pr-validate.yml` runs on every PR; do not add a `paths:` filter to its `pull_request` trigger, or the
  required check never reports on the PRs it filters out.
- A `hotfix/*` branch starts from `main`. After it merges, bring the same fix into `develop`.
- Nothing deploys automatically. `ci-build.yml` runs by hand only. `cd-qa.yml`, `cd-prod.yml` and
  `ci-export.yml` are disabled in GitHub Actions; do not re-enable them without the maintainer's yes.
  `cd-qa.yml` is a `workflow_run` workflow, so GitHub reads it from the default branch, not from `develop`.

## Rules specific to this repo

- `solutions/PPDSDemo/src/` is solution source exported from an environment. Make customizations there and export;
  do not hand-edit the XML.
- Plugin DLLs and `.nupkg` files under `solutions/**/PluginAssemblies` and `solutions/**/pluginpackages`
  are gitignored; CI builds and copies them in before packing.
- Each plug-in project's `registrations.json` comes from `tools/Extract-PluginRegistrations.ps1` and the
  `[PluginStep]` attributes. Change the attributes, then re-extract.
- `tools/Setup-Demo.ps1` sets up an environment and puts it back to its starting point. It deletes every store.
  Files in `data/` are written by `tools/Build-DemoData.cs`; do not hand-edit them.
- Never commit credentials. `.env.*`, `.mcp.json` and `appsettings.Development.json` are gitignored;
  copy `.env.example` or `.mcp.example.json`. The console app uses user secrets
  (id `ppds-dataverse-demo`).
- Schema objects use the `ppds_` prefix.
- Get an `IPooledClient` per operation with `await using var client = await pool.GetClientAsync()`; never
  keep one in a field. Disposal returns the connection to the pool.
- Read `client.RecommendedDegreesOfParallelism` rather than hardcoding parallelism; use
  `IBulkOperationExecutor` for large batches (`CleanGeoDataCommand`).

More detail: `README.md`, and `docs/guides/LOCAL_DEVELOPMENT_GUIDE.md` for the console app's user secrets.
