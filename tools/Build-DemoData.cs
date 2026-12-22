#!/usr/bin/env dotnet run
// Writes the files in data/ from the free ZIP code list. The files are committed; run this only to change them.
//
//   curl -sSLo free-zipcodes.csv https://raw.githubusercontent.com/midwire/free_zipcode_data/master/all_us_zipcodes.csv
//   dotnet run tools/Build-DemoData.cs -- free-zipcodes.csv data
//
// The same input always gives the same rows, ids and wrong stores.

#:package CsvHelper@33.1.0
#:property PublishAot=false

using System.Globalization;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Xml.Linq;
using CsvHelper;

const int StoreCount = 200;
const int WrongEvery = 16;
const int NewStoreCount = 1000;
const int RenamedStoreCount = 50;

if (args.Length != 2)
{
    Console.Error.WriteLine("Usage: dotnet run tools/Build-DemoData.cs -- <free-zipcodes.csv> <output folder>");
    return 1;
}

var stateNames = """
    AL Alabama|AK Alaska|AZ Arizona|AR Arkansas|CA California|CO Colorado|CT Connecticut|DE Delaware
    DC District of Columbia|FL Florida|GA Georgia|HI Hawaii|ID Idaho|IL Illinois|IN Indiana|IA Iowa|KS Kansas
    KY Kentucky|LA Louisiana|ME Maine|MD Maryland|MA Massachusetts|MI Michigan|MN Minnesota|MS Mississippi
    MO Missouri|MT Montana|NE Nebraska|NV Nevada|NH New Hampshire|NJ New Jersey|NM New Mexico|NY New York
    NC North Carolina|ND North Dakota|OH Ohio|OK Oklahoma|OR Oregon|PA Pennsylvania|RI Rhode Island
    SC South Carolina|SD South Dakota|TN Tennessee|TX Texas|UT Utah|VT Vermont|VA Virginia|WA Washington
    WV West Virginia|WI Wisconsin|WY Wyoming
    """
    .Split(['|', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
    .ToDictionary(line => line[..2], line => line[3..]);

List<Zip> zips;
using (var reader = new CsvReader(new StreamReader(args[0]), CultureInfo.InvariantCulture))
{
    zips = reader.GetRecords<Zip>().OrderBy(zip => zip.code, StringComparer.Ordinal).ToList();
}

var cities = zips.Select(zip => (zip.city, zip.state)).Distinct().Order().ToList();
var states = zips.Select(zip => zip.state).Distinct().Order(StringComparer.Ordinal).ToList();
Directory.CreateDirectory(args[1]);
WriteArchive(Path.Combine(args[1], "zip-codes.zip"));

// Spread the stores over the country in a fixed order. ZIP codes without a position are left out: they are not places.
var places = zips.Where(zip => zip.lat != "").OrderBy(zip => Hash("store:" + zip.code), StringComparer.Ordinal).ToList();
var stores = places.Take(StoreCount)
    .Select((zip, i) => new Store($"S{i + 1:0000}", $"Contoso Store {i + 1}", zip.code, zip.city, zip.state))
    .ToList();

var wrong = new List<WrongStore>();
for (var i = WrongEvery - 1; i < stores.Count; i += WrongEvery)
{
    var right = stores[i];
    // By turns: a wrong city, a wrong state, and both, each taken from another store's address.
    var other = stores.Skip(i + 1).Concat(stores).First(store => store.ppds_state != right.ppds_state && store.ppds_city != right.ppds_city);
    stores[i] = (wrong.Count % 3) switch
    {
        0 => right with { ppds_city = other.ppds_city },
        1 => right with { ppds_state = other.ppds_state },
        _ => right with { ppds_city = other.ppds_city, ppds_state = other.ppds_state },
    };
    wrong.Add(new WrongStore(right.ppds_storenumber, right.ppds_zip, stores[i].ppds_city, stores[i].ppds_state, right.ppds_city, right.ppds_state));
}

WriteCsv("stores.csv", stores);
WriteCsv("wrong-stores.csv", wrong);

// The list from "another system" that the SDK program loads: existing stores with a new name, new stores, and one
// store whose ZIP code doesn't exist. It has no city or state, because the plug-in fills them in.
var wrongNumbers = wrong.Select(store => store.ppds_storenumber).ToHashSet();
var incoming = stores.Where(store => !wrongNumbers.Contains(store.ppds_storenumber)).Take(RenamedStoreCount)
    .Select(store => new IncomingStore(store.ppds_storenumber, store.ppds_name + " (renamed)", store.ppds_zip))
    .Concat(places.Skip(StoreCount).Take(NewStoreCount - RenamedStoreCount)
        .Select((zip, i) => new IncomingStore($"S{StoreCount + i + 1:0000}", $"Contoso Store {StoreCount + i + 1}", zip.code)))
    .ToList();
incoming[NewStoreCount / 2] = incoming[NewStoreCount / 2] with { ppds_zip = "00000" };
WriteCsv("incoming-stores.csv", incoming);

Console.WriteLine($"{states.Count} states, {cities.Count} cities, {zips.Count} ZIP codes, {stores.Count} stores ({wrong.Count} wrong), {incoming.Count} incoming");
return 0;

void WriteArchive(string path)
{
    var schema = new XElement("entities",
        Table("ppds_state", "State", "ppds_stateid", "ppds_name",
            Column("State", "ppds_stateid", "guid", isKey: true),
            Column("Name", "ppds_name", "string"),
            Column("Abbreviation", "ppds_abbreviation", "string")),
        Table("ppds_city", "City", "ppds_cityid", "ppds_name",
            Column("City", "ppds_cityid", "guid", isKey: true),
            Column("Name", "ppds_name", "string"),
            Column("State", "ppds_stateid", "entityreference", lookup: "ppds_state")),
        Table("ppds_zipcode", "ZIP Code", "ppds_zipcodeid", "ppds_code",
            Column("ZIP Code", "ppds_zipcodeid", "guid", isKey: true),
            Column("Code", "ppds_code", "string"),
            Column("City", "ppds_cityid", "entityreference", lookup: "ppds_city"),
            Column("State", "ppds_stateid", "entityreference", lookup: "ppds_state"),
            Column("County", "ppds_county", "string"),
            Column("Latitude", "ppds_latitude", "decimal"),
            Column("Longitude", "ppds_longitude", "decimal")));

    var data = new XElement("entities",
        new XAttribute("timestamp", "2026-12-22T00:00:00.0000000Z"),
        Rows("ppds_state", "State", states.Select(state => Row(StateId(state),
            ("ppds_name", stateNames[state], null),
            ("ppds_abbreviation", state, null)))),
        Rows("ppds_city", "City", cities.Select(city => Row(CityId(city),
            ("ppds_name", city.city, null),
            ("ppds_stateid", StateId(city.state), "ppds_state")))),
        Rows("ppds_zipcode", "ZIP Code", zips.Select(zip => Row(Id("ppds_zipcode:" + zip.code),
            ("ppds_code", zip.code, null),
            ("ppds_cityid", CityId((zip.city, zip.state)), "ppds_city"),
            ("ppds_stateid", StateId(zip.state), "ppds_state"),
            ("ppds_county", zip.county, null),
            ("ppds_latitude", zip.lat, null),
            ("ppds_longitude", zip.lon, null)))));

    XNamespace types = "http://schemas.openxmlformats.org/package/2006/content-types";
    var contentTypes = new XElement(types + "Types",
        new XElement(types + "Default", new XAttribute("Extension", "xml"), new XAttribute("ContentType", "application/octet-stream")));

    using var archive = new ZipArchive(File.Create(path), ZipArchiveMode.Create);
    foreach (var (name, content) in new[] { ("[Content_Types].xml", contentTypes), ("data.xml", data), ("data_schema.xml", schema) })
    {
        var entry = archive.CreateEntry(name, CompressionLevel.SmallestSize);
        entry.LastWriteTime = new DateTimeOffset(2026, 12, 22, 0, 0, 0, TimeSpan.Zero);
        using var stream = entry.Open();
        content.Save(stream, SaveOptions.DisableFormatting);
    }
}

static XElement Table(string name, string displayName, string id, string primaryName, params XElement[] columns)
    => new("entity", new XAttribute("name", name), new XAttribute("displayname", displayName),
        new XAttribute("primaryidfield", id), new XAttribute("primarynamefield", primaryName),
        new XAttribute("disableplugins", "false"), new XElement("fields", columns));

static XElement Column(string displayName, string name, string type, bool isKey = false, string? lookup = null)
{
    var column = new XElement("field", new XAttribute("displayname", displayName), new XAttribute("name", name), new XAttribute("type", type));
    if (isKey) column.Add(new XAttribute("primaryKey", "true"));
    if (lookup != null) column.Add(new XAttribute("lookupType", lookup));
    return column;
}

static XElement Rows(string table, string displayName, IEnumerable<XElement> rows)
    => new("entity", new XAttribute("name", table), new XAttribute("displayname", displayName),
        new XElement("records", rows), new XElement("m2mrelationships"));

static XElement Row(string id, params (string Name, string Value, string? Lookup)[] fields)
    => new("record", new XAttribute("id", id), fields.Where(field => field.Value != "").Select(field =>
    {
        var element = new XElement("field", new XAttribute("name", field.Name), new XAttribute("value", field.Value));
        if (field.Lookup != null) element.Add(new XAttribute("lookupentity", field.Lookup));
        return element;
    }));

static string StateId(string state) => Id("ppds_state:" + state);
static string CityId((string city, string state) city) => Id($"ppds_city:{city.city}, {city.state}");

// An id made from the row's natural key, marked as a name-based (version 8) id.
static string Id(string key)
{
    var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(key))[..16];
    bytes[6] = (byte)((bytes[6] & 0x0F) | 0x80);
    bytes[8] = (byte)((bytes[8] & 0x3F) | 0x80);
    return new Guid(bytes, bigEndian: true).ToString();
}

static string Hash(string value) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));

void WriteCsv<T>(string name, IEnumerable<T> rows)
{
    using var writer = new CsvWriter(new StreamWriter(Path.Combine(args[1], name)) { NewLine = "\n" },
        new CsvHelper.Configuration.CsvConfiguration(CultureInfo.InvariantCulture) { NewLine = "\n" });
    writer.WriteRecords(rows);
}

record Zip(string code, string city, string state, string county, string lat, string lon);
record Store(string ppds_storenumber, string ppds_name, string ppds_zip, string ppds_city, string ppds_state);
record WrongStore(string ppds_storenumber, string ppds_zip, string ppds_city, string ppds_state, string right_city, string right_state);
record IncomingStore(string ppds_storenumber, string ppds_name, string ppds_zip);
