<#
.SYNOPSIS
    Sets up the demo in a Dataverse environment, or puts it back to its starting point.
.DESCRIPTION
    Runs the same steps every time, so it can be repeated safely:
      1. Imports the solution, when -SolutionZip is given (needed once, in an empty environment).
      2. Builds the plug-in package from this source and deploys it.
      3. Loads the states, cities and ZIP codes, when their counts are wrong.
      4. Deletes all stores and loads data/stores.csv, with its wrong addresses.
      5. Checks the counts.

    It never opens a sign-in page and never asks a question: it stops with an error instead.
    It deletes every row of ppds_storelocation. It changes no other data.
.EXAMPLE
    ./tools/Setup-Demo.ps1 -ProfileName my-dev -Environment https://yourorg.crm.dynamics.com
#>
[CmdletBinding()]
param(
    [string]$ProfileName,
    [string]$Environment,
    [string]$SolutionZip
)

$ErrorActionPreference = 'Stop'
if (-not $ProfileName -or -not $Environment) {
    throw 'Name the target: both -ProfileName and -Environment are required. There is no default.'
}
if ($Environment -notmatch '^https://[^/]+/?$') { throw "-Environment must be an address such as https://yourorg.crm.dynamics.com, not '$Environment'." }

$env:PPDS_NO_INTERACTIVE_SIGN_IN = '1'
$target = @('--profile', $ProfileName, '--environment', $Environment)
$repoRoot = Split-Path -Parent $PSScriptRoot
$data = Join-Path $repoRoot 'data'
$package = Join-Path $repoRoot 'src/PluginPackages/PPDSDemo.PluginPackage'

function Invoke-Ppds {
    & ppds @args @target
    if ($LASTEXITCODE -ne 0) { throw "'ppds $($args[0]) $($args[1])' failed with exit code $LASTEXITCODE." }
}

function Get-RowCount([string]$Table) {
    $fetch = "<fetch aggregate='true'><entity name='$Table'><attribute name='${Table}id' alias='n' aggregate='count'/></entity></fetch>"
    $row = Invoke-Ppds query fetch $fetch --output-format Csv | ConvertFrom-Csv
    return [int](@($row.PSObject.Properties)[0].Value -replace '\D')
}

function Get-WrongCounts([System.Collections.IDictionary]$Expected) {
    foreach ($table in $Expected.Keys) {
        $count = Get-RowCount $table
        if ($count -ne $Expected[$table]) { "$table has $count rows, not $($Expected[$table])" }
    }
}

if ($SolutionZip) {
    Write-Host 'Importing the solution'
    Invoke-Ppds solutions import $SolutionZip
}

Write-Host 'Deploying the plug-in'
dotnet build $package -c Release --nologo -v q
if ($LASTEXITCODE -ne 0) { throw "The build failed with exit code $LASTEXITCODE." }
$nupkg = Join-Path $package 'bin/Release/ppds_PPDSDemo.PluginPackage.1.0.0.nupkg'
# Written next to the package, not over the committed file, because the package's hash changes with every build.
$registrations = Join-Path $package 'bin/Release/registrations.json'
ppds plugins extract --input $nupkg --output $registrations --solution PPDSDemo
if ($LASTEXITCODE -ne 0) { throw "'ppds plugins extract' failed with exit code $LASTEXITCODE." }
Invoke-Ppds plugins deploy --config $registrations

$zipData = [ordered]@{ ppds_state = 51; ppds_city = 30076; ppds_zipcode = 42366 }
if (Get-WrongCounts $zipData) {
    Write-Host 'Loading the ZIP codes. This takes a while.'
    Invoke-Ppds data import --data (Join-Path $data 'zip-codes.zip') --mode Upsert
}

Write-Host 'Loading the stores'
Invoke-Ppds data truncate --entity ppds_storelocation --force
# Without the plug-in, which would correct the wrong addresses.
Invoke-Ppds data load --entity ppds_storelocation --file (Join-Path $data 'stores.csv') --key ppds_storenumber --bypass-plugins sync

$zipData['ppds_storelocation'] = 200
$wrong = @(Get-WrongCounts $zipData)
if ($wrong) { throw "The demo isn't ready: $($wrong -join '; ')." }
Write-Host 'The demo is ready: 200 stores, 12 of them with a wrong address.'
