<#
.SYNOPSIS
    Deploy plugin registrations using the PPDS CLI.
.DESCRIPTION
    Use a named profile, the active profile (-Interactive), or credentials
    from the selected environment file. Use -WhatIf to preview changes.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('Dev', 'QA', 'Prod')]
    [string]$Environment = 'Dev',
    [ValidateSet('PPDSDemo.Plugins', 'PPDSDemo.PluginPackage')]
    [string]$Project,
    [switch]$Force,
    [switch]$Build,
    [switch]$Interactive,
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$Profile
)

$ErrorActionPreference = 'Stop'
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
    }
    $config
}

$options = @()
if ($WhatIfPreference) { $options += '--dry-run' }
if ($Force) { $options += '--clean' }

$authKeys = @{
    DATAVERSE_URL = 'PPDS_ENVIRONMENT_URL'
    SP_APPLICATION_ID = 'PPDS_CLIENT_ID'
    SP_CLIENT_SECRET = 'PPDS_CLIENT_SECRET'
    SP_TENANT_ID = 'PPDS_TENANT_ID'
}
$authValues = @{}
if ($Profile) {
    $options += '--profile', $Profile
} elseif ($Interactive) {
    Write-Host "Using the active profile. Run 'ppds auth create' once to set it up."
} else {
    $envFile = Join-Path $repoRoot ".env.$($Environment.ToLowerInvariant())"
    if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
        throw "Missing $envFile. Configure credentials for $Environment or explicitly use -Profile or -Interactive."
    }
    foreach ($line in Get-Content -LiteralPath $envFile) {
        if ($line -match '^\s*(\w+)\s*=(.*)$' -and $authKeys.ContainsKey($Matches[1])) {
            $key = $authKeys[$Matches[1]]
            $value = $Matches[2].Trim()
            if ($value -match '^([''"])(.*)\1$') { $value = $Matches[2] }
            $authValues[$key] = $value
        }
    }
    foreach ($key in $authKeys.Keys) {
        if ([string]::IsNullOrWhiteSpace($authValues[$authKeys[$key]])) {
            throw "Missing $key in $envFile."
        }
    }
}

# Environment authentication takes precedence even over an explicit --profile.
$previous = @{}
try {
    foreach ($key in (@($authKeys.Values) + 'PPDS_CLOUD')) {
        $previous[$key] = [Environment]::GetEnvironmentVariable($key)
        if ($authValues.ContainsKey($key)) {
            [Environment]::SetEnvironmentVariable($key, $authValues[$key])
        } else {
            [Environment]::SetEnvironmentVariable($key, [NullString]::Value)
        }
    }
    foreach ($config in $configs) {
        & $cli.Source plugins deploy --config $config @options
        if ($LASTEXITCODE -ne 0) { throw "Deployment failed for $config (ppds exit code $LASTEXITCODE)." }
        if ($WhatIfPreference) { Write-Host "Previewed $config" } else { Write-Host "Deployed $config" }
    }
} finally {
    foreach ($key in $previous.Keys) {
        if ($null -ne $previous[$key]) {
            [Environment]::SetEnvironmentVariable($key, $previous[$key])
        } else {
            [Environment]::SetEnvironmentVariable($key, [NullString]::Value)
        }
    }
}
