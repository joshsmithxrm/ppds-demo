# Store import

A small C# program that brings a store list from another system into Dataverse with the
[PPDS.Dataverse](https://www.nuget.org/packages/PPDS.Dataverse) package. `data/incoming-stores.csv` stands in for that
system.

It signs in as an application, matches stores by their store number, and writes them in parallel batches over a pool of
connections. The plug-in fills in each city and state.

## Settings

Give them as user secrets, as below, or as environment variables with `__` in place of `:`. Run every command on this
page from the root of the repository.

```powershell
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:Url" "https://yourorg.crm.dynamics.com"
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:TenantId" "<tenant id>"
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:Connections:0:Name" "StoreImport"
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:Connections:0:ClientId" "<application id>"
```

Then one of these:

```powershell
# A client secret
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:Connections:0:ClientSecret" "<secret>"

# A certificate in your personal Windows certificate store
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:Connections:0:AuthType" "Certificate"
dotnet user-secrets set --project src/Console/StoreImport "Dataverse:Connections:0:CertificateThumbprint" "<thumbprint>"
```

## Run it

```powershell
dotnet run --project src/Console/StoreImport -- data/incoming-stores.csv
```

After `tools/Setup-Demo.ps1`, the result is:

```text
Refused S0651: ZIP code 00000 doesn't exist. Check the store's address.
1000 read, 999 saved, 1 refused, 17.9 s
```

The exit code is 1, because one store was refused. The environment then holds 1,149 stores. Running it again gives the
same result and no duplicates.
