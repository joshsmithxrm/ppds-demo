<#
.SYNOPSIS
    Fails when the committed registrations.json of the plug-in package doesn't match the attributes in its code.
.DESCRIPTION
    Needs a Release build and no environment. Parts that change with every build or every version of ppds are ignored.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$package = Join-Path (Split-Path -Parent $PSScriptRoot) 'src/PluginPackages/PPDSDemo.PluginPackage'
$committed = Join-Path $package 'registrations.json'
$extracted = Join-Path $package 'bin/Release/registrations.check.json'

ppds plugins extract --input (Join-Path $package 'bin/Release/ppds_PPDSDemo.PluginPackage.1.0.0.nupkg') --output $extracted --solution PPDSDemo --force
if ($LASTEXITCODE -ne 0) { throw "'ppds plugins extract' failed with exit code $LASTEXITCODE." }

function Get-Registration([string]$Path) {
    $registration = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    foreach ($assembly in $registration.assemblies) {
        $assembly.PSObject.Properties.Remove('packagePath')
        $assembly.PSObject.Properties.Remove('packageContentSha256')
    }
    ConvertTo-Json $registration.assemblies -Depth 20
}

$difference = Compare-Object ((Get-Registration $committed) -split '\r?\n') ((Get-Registration $extracted) -split '\r?\n')
if ($difference) {
    $difference | ForEach-Object { Write-Host "$(if ($_.SideIndicator -eq '=>') { 'code:     ' } else { 'committed:' }) $($_.InputObject.Trim())" }
    throw 'registrations.json is out of date. Run tools/Extract-PluginRegistrations.ps1 -Project PPDSDemo.PluginPackage -Build and commit the result.'
}
Write-Host 'registrations.json matches the code.'
