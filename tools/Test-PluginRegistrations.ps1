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

# The file name holds the version. An older package left by an earlier build would be checked in place of the new one.
$packages = @(Get-ChildItem -Path (Join-Path $package 'bin/Release/ppds_PPDSDemo.PluginPackage.*.nupkg') -File)
if ($packages.Count -ne 1) {
    throw "Expected one plug-in package in $package/bin/Release, found $($packages.Count): $($packages.Name -join ', '). Delete the old ones and build again."
}

# 'ppds plugins deploy' opens the package that registrations.json names, so a new version needs a new extract.
$named = Split-Path -Leaf (Get-Content -LiteralPath $committed -Raw | ConvertFrom-Json).assemblies[0].packagePath
if ($named -ne $packages[0].Name) {
    throw "registrations.json names $named, but the build made $($packages[0].Name). Run tools/Extract-PluginRegistrations.ps1 -Project PPDSDemo.PluginPackage -Build and commit the result."
}

# An existing file would pass its registration version on to the new one.
Remove-Item $extracted -ErrorAction Ignore
ppds plugins extract --input $packages[0].FullName --output $extracted --solution PPDSDemo
if ($LASTEXITCODE -ne 0) { throw "'ppds plugins extract' failed with exit code $LASTEXITCODE." }

function Get-Registration([string]$Path) {
    $registration = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    foreach ($assembly in $registration.assemblies) {
        $assembly.PSObject.Properties.Remove('packagePath')
        $assembly.PSObject.Properties.Remove('packageContentSha256')
    }
    # The registration version decides whether a deploy resets the settings that the file leaves out.
    $registration | Select-Object version, assemblies | ConvertTo-Json -Depth 20
}

# SyncWindow 0 compares line by line. Without it, a setting that moved to another step would not be noticed.
$difference = Compare-Object ((Get-Registration $committed) -split '\r?\n') ((Get-Registration $extracted) -split '\r?\n') -CaseSensitive -SyncWindow 0
if ($difference) {
    $difference | ForEach-Object { Write-Host "$(if ($_.SideIndicator -eq '=>') { 'code:     ' } else { 'committed:' }) $($_.InputObject.Trim())" }
    throw 'registrations.json is out of date. Run tools/Extract-PluginRegistrations.ps1 -Project PPDSDemo.PluginPackage -Build and commit the result.'
}
Write-Host 'registrations.json matches the code.'
