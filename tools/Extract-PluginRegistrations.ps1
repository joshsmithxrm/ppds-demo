<#
.SYNOPSIS
    Extract plugin registrations from Release build artifacts using the PPDS CLI.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('PPDSDemo.PluginPackage')]
    [string]$Project,
    [switch]$Build
)

$ErrorActionPreference = 'Stop'
$cli = Get-Command ppds -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $cli) {
    throw "Could not find ppds on PATH. Run 'dotnet tool install --global PPDS.Cli'."
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$projects = [ordered]@{
    'PPDSDemo.PluginPackage' = 'src/PluginPackages/PPDSDemo.PluginPackage'
}

if ($Build) {
    # The package's file name holds its version, so an earlier version would stay next to the new one.
    foreach ($directory in $projects.Values) { Remove-Item (Join-Path $repoRoot "$directory/bin/Release/*.nupkg") -ErrorAction Ignore }
    dotnet build $repoRoot -c Release --nologo -v q
    if ($LASTEXITCODE -ne 0) { throw "Build failed with exit code $LASTEXITCODE." }
}

foreach ($name in $projects.Keys) {
    if ($Project -and $name -ne $Project) { continue }
    $directory = Join-Path $repoRoot $projects[$name]
    $release = Join-Path $directory 'bin/Release'
    $artifact = Get-ChildItem -Path "$release/*.nupkg" -File -ErrorAction SilentlyContinue |
        Where-Object Name -NotLike '*.symbols.nupkg' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $artifact -or -not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
        Write-Warning "Skipping $name. Release artifact missing. Build the project first."
        continue
    }
    $outputPath = Join-Path $directory 'registrations.json'
    $tempPath = Join-Path $directory ([System.IO.Path]::GetRandomFileName())
    try {
        & $cli.Source plugins extract --input $artifact --output $tempPath --solution PPDSDemo
        if ($LASTEXITCODE -ne 0) { throw "Extraction failed for $name (ppds exit code $LASTEXITCODE)." }

        $registration = Get-Content -LiteralPath $tempPath -Raw | ConvertFrom-Json
        $noSteps = "No plug-in steps were found for one or more assemblies in $name. The project may need PPDS.Plugins 3.x."
        if ($registration.assemblies -isnot [array] -or $registration.assemblies.Count -eq 0) {
            throw $noSteps
        }
        foreach ($assembly in $registration.assemblies) {
            if ($assembly.types -isnot [array] -or $assembly.types.Count -eq 0) { throw $noSteps }
        }

        if ([System.IO.File]::Exists($outputPath)) {
            [System.IO.File]::Replace($tempPath, $outputPath, [System.Management.Automation.Language.NullString]::Value)
        } else {
            [System.IO.File]::Move($tempPath, $outputPath)
        }
    } finally {
        [System.IO.File]::Delete($tempPath)
    }
    Write-Host "Extracted $outputPath"
}
