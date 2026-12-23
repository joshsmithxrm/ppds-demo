<#
.SYNOPSIS
    Sets up the demo in a Dataverse environment, or puts it back to its starting point.
.DESCRIPTION
    Runs the same steps every time, so it can be repeated safely:
      1. Checks that ppds is new enough.
      2. Imports the solution and publishes it, when -SolutionZip is given (needed once, in an empty environment).
      3. Builds the plug-in package from this source and deploys it.
      4. Turns on plug-in trace logging for errors, when it is off, so that a refused store leaves a trace.
      5. Removes the Phone column that the Deliver demonstration adds, from the form and from the table.
      6. Loads the states, cities and ZIP codes, when rows are missing.
      7. Deletes all stores and loads data/stores.csv, with its wrong addresses.
      8. Checks that exactly the stores in data/wrong-stores.csv have a wrong address. If not, it loads the ZIP codes
         again, which undoes changes to them, and checks once more.

    It never opens a sign-in page: it stops with an error instead. For an environment that isn't a sandbox, developer or
    trial environment, ppds asks for its address before the first write.
    It deletes every row of ppds_storelocation, and no other row, and the column ppds_phone with its values.

    Two things reach further than the demo. Trace logging is a setting of the whole environment. With -SolutionZip the
    script publishes every unpublished change in the environment, because ppds can't publish one app on its own.
.EXAMPLE
    ./tools/Setup-Demo.ps1 -ProfileName my-dev -Environment https://yourorg.crm.dynamics.com -SolutionZip PPDSDemo.zip

    The first time, in an environment that doesn't have the solution.
.EXAMPLE
    ./tools/Setup-Demo.ps1 -ProfileName my-dev -Environment https://yourorg.crm.dynamics.com

    Every time after that.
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

function Assert-PpdsVersion {
    if (-not (Get-Command ppds -ErrorAction SilentlyContinue)) { throw 'ppds is not on the PATH. The README says how to install it.' }
    $version = "$(ppds --version)"
    # A build from source has a version such as 0.0.0-alpha.0.92, which says nothing about its age.
    if ($version -match '^(\d+)\.\d+\.\d+(-alpha\.0\.\d+)?' -and ([int]$Matches[1] -ge 2 -or $Matches[2])) { return }
    throw "The demo needs ppds 2.0 or later, and this is '$version'. The README says how to install it."
}

function Get-RowCount([string]$Table) {
    $fetch = "<fetch aggregate='true'><entity name='$Table'><attribute name='${Table}id' alias='n' aggregate='count'/></entity></fetch>"
    $row = Invoke-Ppds query fetch $fetch --output-format Csv | ConvertFrom-Csv
    return [int](@($row.PSObject.Properties)[0].Value -replace '\D')
}

function Test-ZipDataMissing {
    $missing = $false
    foreach ($table in $zipData.Keys) {
        $count = Get-RowCount $table
        if ($count -gt $zipData[$table]) {
            throw "$table has $count rows, not $($zipData[$table]). This script doesn't delete rows from it: delete the extra ones, then run it again."
        }
        if ($count -lt $zipData[$table]) { $missing = $true }
    }
    return $missing
}

function Import-ZipData {
    Write-Host 'Loading the ZIP codes. This takes a while.'
    Invoke-Ppds data import --data (Join-Path $data 'zip-codes.zip') --mode Upsert
}

function Get-StoreDifferences {
    # The same comparison as in the notebook: each store's address against the ZIP code tables.
    $fetch = "<fetch><entity name='ppds_storelocation'>" +
        "<attribute name='ppds_storenumber'/><attribute name='ppds_city'/><attribute name='ppds_state'/>" +
        "<link-entity name='ppds_zipcode' from='ppds_code' to='ppds_zip' alias='zip'>" +
        "<link-entity name='ppds_city' from='ppds_cityid' to='ppds_cityid' alias='city'><attribute name='ppds_name' alias='right_city'/></link-entity>" +
        "<link-entity name='ppds_state' from='ppds_stateid' to='ppds_stateid' alias='state'><attribute name='ppds_abbreviation' alias='right_state'/></link-entity>" +
        "</link-entity></entity></fetch>"
    $stores = @(Invoke-Ppds query fetch $fetch --output-format Csv | ConvertFrom-Csv)
    if ($stores.Count -ne 200) { "$($stores.Count) stores have a known ZIP code, not 200" }

    $format = { "$($_.ppds_storenumber): $($_.ppds_city), $($_.ppds_state) should be $($_.right_city), $($_.right_state)" }
    $found = @($stores | Where-Object { $_.ppds_city -cne $_.right_city -or $_.ppds_state -cne $_.right_state } | ForEach-Object $format)
    $planted = @(Import-Csv (Join-Path $data 'wrong-stores.csv') | ForEach-Object $format)
    $found | Where-Object { $_ -cnotin $planted } | ForEach-Object { "not expected: $_" }
    $planted | Where-Object { $_ -cnotin $found } | ForEach-Object { "missing: $_" }
}

function Wait-ForStoreKey {
    # Dataverse builds the index of a new key in the background, which takes a few minutes. Loading by key fails before that.
    $until = (Get-Date).AddMinutes(15)
    while ($true) {
        $keys = (Invoke-Ppds metadata keys ppds_storelocation --output-format Json | ConvertFrom-Json).data
        $status = ($keys | Where-Object logicalName -EQ 'ppds_ak_storenumber').entityKeyIndexStatus
        if ($status -eq 'Active') { return }
        if (-not $status -or $status -eq 'Failed') { throw "The key ppds_ak_storenumber can't be used: $(if ($status) { $status } else { 'it does not exist' })." }
        if ((Get-Date) -gt $until) { throw "The key ppds_ak_storenumber is still $status after 15 minutes." }
        Write-Host "Waiting for the store number key ($status)"
        Start-Sleep -Seconds 20
    }
}

Assert-PpdsVersion

if ($SolutionZip) {
    Write-Host 'Importing the solution'
    Invoke-Ppds solutions import $SolutionZip
    # An unmanaged import leaves its forms, views and app as drafts.
    Invoke-Ppds publish --all
}

Write-Host 'Deploying the plug-in'
# Written next to the package, not over the committed file, because the package's hash changes with every build.
$registrations = Join-Path $package 'bin/Release/registrations.json'
# The package's file name holds its version, so an earlier version would stay next to the new one.
Remove-Item (Join-Path $package 'bin/Release/*.nupkg'), $registrations -ErrorAction Ignore
dotnet build $package -c Release --nologo -v q
if ($LASTEXITCODE -ne 0) { throw "The build failed with exit code $LASTEXITCODE." }
$nupkg = @(Get-ChildItem (Join-Path $package 'bin/Release/ppds_PPDSDemo.PluginPackage.*.nupkg') -File)
if ($nupkg.Count -ne 1) { throw "Expected one plug-in package in $package/bin/Release, found $($nupkg.Count)." }
ppds plugins extract --input $nupkg[0].FullName --output $registrations --solution PPDSDemo
if ($LASTEXITCODE -ne 0) { throw "'ppds plugins extract' failed with exit code $LASTEXITCODE." }
Invoke-Ppds plugins deploy --config $registrations

$tracing = (Invoke-Ppds plugin-traces settings get --output-format Json | ConvertFrom-Json).data.setting
if ($tracing -notin 'exception', 'all') {
    Write-Host 'Turning on plug-in trace logging for errors'
    Invoke-Ppds plugin-traces settings set exception
}

$columns = (Invoke-Ppds metadata attributes ppds_storelocation --output-format Json | ConvertFrom-Json).data.logicalName
if ('ppds_phone' -in $columns) {
    Write-Host 'Removing the Phone column'
    # The column can't be deleted while a form still shows it.
    $forms = (Invoke-Ppds forms list --entity ppds_storelocation --output-format Json | ConvertFrom-Json).data
    $form = ($forms | Where-Object formTypeName -EQ 'Main').id
    $fields = Invoke-Ppds forms get --entity ppds_storelocation --form $form --raw --unpublished
    if ("$fields" -match 'datafieldname="ppds_phone"') {
        Invoke-Ppds forms remove-field --entity ppds_storelocation --form $form --field ppds_phone --solution PPDSDemo --publish
    }
    Invoke-Ppds metadata attribute delete --solution PPDSDemo --entity ppds_storelocation --column ppds_phone --force
}

$zipData = [ordered]@{ ppds_state = 51; ppds_city = 30076; ppds_zipcode = 42366 }
$loaded = Test-ZipDataMissing
if ($loaded) { Import-ZipData }

Wait-ForStoreKey
Write-Host 'Loading the stores'
Invoke-Ppds data truncate --entity ppds_storelocation --force
# Without the plug-in, which would correct the wrong addresses.
Invoke-Ppds data load --entity ppds_storelocation --file (Join-Path $data 'stores.csv') --key ppds_storenumber --bypass-plugins sync

$differences = @(Get-StoreDifferences)
if ($differences -and -not $loaded) {
    Write-Host 'The ZIP codes were changed.'
    Import-ZipData
    $loaded = $true
    $differences = @(Get-StoreDifferences)
}
# Counted again only after an import, which could have left rows out.
if ($loaded -and (Test-ZipDataMissing)) { $differences += 'rows are missing from the ZIP code tables' }
if ($differences) { throw "The demo isn't ready: $($differences -join '; ')." }
Write-Host 'The demo is ready: 200 stores, 12 of them with a wrong address.'
