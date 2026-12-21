<#
.SYNOPSIS
    Deploy plugin registrations using the PPDS CLI.
.DESCRIPTION
    Deploy to the environment saved in the named profile. Use -WhatIf to preview changes.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('Dev', 'QA', 'Prod')]
    [string]$Environment = 'Dev',
    [ValidateSet('PPDSDemo.Plugins', 'PPDSDemo.PluginPackage')]
    [string]$Project,
    [switch]$Force,
    [switch]$Build,
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$Profile = "ppds-demo-$($Environment.ToLowerInvariant())"
)

$ErrorActionPreference = 'Stop'
if ($Profile.Contains(',')) { throw '-Profile must be a single name without commas.' }
foreach ($key in 'PPDS_CLIENT_ID', 'PPDS_CLIENT_SECRET', 'PPDS_TENANT_ID', 'PPDS_ENVIRONMENT_URL') {
    if (Test-Path -LiteralPath "Env:$key") { throw "Unset $key before deploying with a named profile." }
}

$cli = Get-Command ppds -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $cli) {
    throw "Could not find ppds on PATH. Run 'dotnet tool install --global PPDS.Cli'."
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$projects = [ordered]@{
    'PPDSDemo.Plugins' = 'src/Plugins/PPDSDemo.Plugins'
    'PPDSDemo.PluginPackage' = 'src/PluginPackages/PPDSDemo.PluginPackage'
}

if ($Build) {
    dotnet build $repoRoot -c Release --nologo -v q
    if ($LASTEXITCODE -ne 0) { throw "Build failed with exit code $LASTEXITCODE." }
}

$configs = foreach ($name in $projects.Keys) {
    if ($Project -and $name -ne $Project) { continue }
    $config = Join-Path $repoRoot "$($projects[$name])/registrations.json"
    if (-not (Test-Path -LiteralPath $config -PathType Leaf)) {
        Write-Warning "Skipping $name. Run Extract-PluginRegistrations.ps1 to generate $config."
        continue
    }

    $registration = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    if ($registration.assemblies -isnot [array] -or $registration.assemblies.Count -eq 0) {
        throw "Missing assemblies in $config. Run Extract-PluginRegistrations.ps1 first."
    }
    foreach ($assembly in $registration.assemblies) {
        if ($assembly.types -isnot [array]) {
            throw "Missing types array for an assembly in $config. Re-extract registrations and review them before deployment."
        }
        if ($assembly.types.Count -eq 0) {
            throw "Empty types array for an assembly in $config. Every demo assembly must have plug-in steps."
        }
    }
    $config
}

$options = @()
if ($WhatIfPreference) { $options += '--dry-run' }
if ($Force) { $options += '--clean' }

Write-Host "Environment label: $Environment. Deploy target: environment saved in profile '$Profile'."
foreach ($config in $configs) {
    & $cli.Source plugins deploy --config $config --profile $Profile @options
    if ($LASTEXITCODE -ne 0) {
        throw "Deployment failed for $config (ppds exit code $LASTEXITCODE). If the profile is missing, run: ppds auth create --name `"$Profile`" --environment <url>"
    }
    if ($WhatIfPreference) { Write-Host "Previewed $config" } else { Write-Host "Deployed $config" }
}
