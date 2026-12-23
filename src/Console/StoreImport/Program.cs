// Loads a store list from another system into Dataverse. A CSV file stands in for that system.
//
//   dotnet run --project src/Console/StoreImport -- data/incoming-stores.csv
//
// It signs in as an application. README.md in this folder lists the settings.

using System.Diagnostics;
using System.Globalization;
using CsvHelper;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Xrm.Sdk;
using PPDS.Dataverse.BulkOperations;
using PPDS.Dataverse.DependencyInjection;
using PPDS.Dataverse.Security;

const string Table = "ppds_storelocation";
const string Key = "ppds_storenumber";

if (args is not [var file])
{
    Console.Error.WriteLine("Usage: StoreImport <stores.csv>");
    return 2;
}

var configuration = new ConfigurationBuilder()
    .AddUserSecrets<Program>()
    .AddEnvironmentVariables()
    .Build();

if (string.IsNullOrEmpty(configuration["Dataverse:Url"]) || string.IsNullOrEmpty(configuration["Dataverse:Connections:0:ClientId"]))
{
    Console.Error.WriteLine("Set Dataverse:Url and Dataverse:Connections:0:ClientId first. See src/Console/StoreImport/README.md.");
    return 2;
}

List<Store> stores;
using (var reader = new CsvReader(new StreamReader(file), CultureInfo.InvariantCulture))
{
    stores = reader.GetRecords<Store>().ToList();
}

using var stop = new CancellationTokenSource();
Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };

await using var services = new ServiceCollection()
    .AddLogging(logging => logging
        .AddConsole(console => console.LogToStandardErrorThreshold = LogLevel.Trace)
        .SetMinimumLevel(LogLevel.Critical))
    .AddDataverseConnectionPool(configuration)
    .BuildServiceProvider();
var bulk = services.GetRequiredService<IBulkOperationExecutor>();

// The store number identifies a store in both systems, so a row updates the store when it exists and creates it
// otherwise. Running the import again is safe.
var rows = stores.Select(store => new Entity(Table, Key, store.ppds_storenumber)
{
    ["ppds_name"] = store.ppds_name,
    ["ppds_zip"] = store.ppds_zip,
}).ToList();

var clock = Stopwatch.StartNew();
BulkOperationResult result;
try
{
    result = await bulk.UpsertMultipleAsync(Table, rows, new BulkOperationOptions { BatchSize = 100 }, cancellationToken: stop.Token);
}
catch (DataverseConnectionException error)
{
    Console.Error.WriteLine($"Could not sign in. Nothing was saved. {error.GetBaseException().Message}");
    return 1;
}

// Only the bad rows are left out: the package saves the other rows of their batches.
foreach (var error in result.Errors)
{
    Console.Error.WriteLine($"Refused {stores[error.Index].ppds_storenumber}: {error.Message}");
}

Console.WriteLine($"{stores.Count} read, {result.SuccessCount} saved, {result.Errors.Count} refused, {clock.Elapsed.TotalSeconds:F1} s");
return result.SuccessCount == stores.Count ? 0 : 1;

record Store(string ppds_storenumber, string ppds_name, string ppds_zip);
