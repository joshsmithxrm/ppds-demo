<#
.SYNOPSIS
    Extract plugin registrations from Release build artifacts using the PPDS CLI.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('PPDSDemo.Plugins', 'PPDSDemo.PluginPackage')]
    [string]$Project,
    [switch]$Build
)

$ErrorActionPreference = 'Stop'
$cli = Get-Command ppds -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $cli) {
    throw "Could not find ppds on PATH. Run 'dotnet tool install --global PPDS.Cli'."
}

$repoRoot = Split-Path -Parent $PSScriptRoot
if ($Build) {
    dotnet build $repoRoot -c Release --nologo -v q
    if ($LASTEXITCODE -ne 0) { throw "Build failed with exit code $LASTEXITCODE." }
}

$projects = [ordered]@{
    'PPDSDemo.Plugins' = 'src/Plugins/PPDSDemo.Plugins'
    'PPDSDemo.PluginPackage' = 'src/PluginPackages/PPDSDemo.PluginPackage'
}

foreach ($name in $projects.Keys) {
    if ($Project -and $name -ne $Project) { continue }
    $directory = Join-Path $repoRoot $projects[$name]
    $release = Join-Path $directory 'bin/Release'
    if ($name -eq 'PPDSDemo.PluginPackage') {
        $artifact = Get-ChildItem -Path "$release/*.nupkg" -File -ErrorAction SilentlyContinue |
            Where-Object Name -NotLike '*.symbols.nupkg' |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
    } else {
        $artifact = Join-Path $release "net462/$name.dll"
    }
    if (-not $artifact -or -not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
        Write-Warning "Skipping $name. Release artifact missing. Build the project first."
        continue
    }
    $outputPath = Join-Path $directory 'registrations.json'
    & $cli.Source plugins extract --input $artifact --output $outputPath --solution PPDSDemo --force
    if ($LASTEXITCODE -ne 0) { throw "Extraction failed for $name (ppds exit code $LASTEXITCODE)." }
    Write-Host "Extracted $outputPath"
}
