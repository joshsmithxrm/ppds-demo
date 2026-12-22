using System;
using Microsoft.Xrm.Sdk;
using Microsoft.Xrm.Sdk.Query;
using PPDS.Plugins;

namespace PPDSDemo.PluginPackage
{
    /// <summary>
    /// Fills in the city and state of a store from its ZIP code, and refuses a ZIP code that doesn't exist.
    /// </summary>
    /// <remarks>
    /// The Update step runs only when the ZIP code itself is written, so a correction of the city or state alone is
    /// stored as given.
    /// </remarks>
    [PluginStep(
        Message = "Create",
        EntityLogicalName = StoreTable,
        Stage = PluginStage.PreOperation,
        Mode = PluginMode.Synchronous)]
    [PluginStep(
        Message = "Update",
        EntityLogicalName = StoreTable,
        Stage = PluginStage.PreOperation,
        Mode = PluginMode.Synchronous,
        FilteringAttributes = Zip)]
    public class StoreAddressPlugin : PluginBase
    {
        private const string StoreTable = "ppds_storelocation";
        private const string Zip = "ppds_zip";
        private const string City = "ppds_city";
        private const string State = "ppds_state";

        public StoreAddressPlugin(string unsecureConfiguration, string secureConfiguration)
            : base(typeof(StoreAddressPlugin))
        {
        }

        protected override void ExecuteDataversePlugin(ILocalPluginContext localPluginContext)
        {
            var target = (Entity)localPluginContext.PluginExecutionContext.InputParameters["Target"];
            var zip = target.GetAttributeValue<string>(Zip)?.Trim();
            if (string.IsNullOrEmpty(zip))
            {
                throw new InvalidPluginExecutionException("A store needs a ZIP code.");
            }

            var address = FindAddress(localPluginContext.PluginUserService, zip!);
            if (address == null)
            {
                localPluginContext.Trace($"No ppds_zipcode row has the code '{zip}'.");
                throw new InvalidPluginExecutionException($"ZIP code {zip} doesn't exist. Check the store's address.");
            }

            target[Zip] = zip;
            target[City] = address.Item1;
            target[State] = address.Item2;
            localPluginContext.Trace($"ZIP code {zip} is {address.Item1}, {address.Item2}.");
        }

        private static Tuple<string, string>? FindAddress(IOrganizationService service, string zip)
        {
            var query = new QueryExpression("ppds_zipcode") { TopCount = 1, NoLock = true };
            query.Criteria.AddCondition("ppds_code", ConditionOperator.Equal, zip);

            var city = query.AddLink("ppds_city", "ppds_cityid", "ppds_cityid");
            city.EntityAlias = "city";
            city.Columns = new ColumnSet("ppds_name");

            var state = query.AddLink("ppds_state", "ppds_stateid", "ppds_stateid");
            state.EntityAlias = "state";
            state.Columns = new ColumnSet("ppds_abbreviation");

            var rows = service.RetrieveMultiple(query).Entities;
            return rows.Count == 0
                ? null
                : Tuple.Create(Text(rows[0], "city.ppds_name"), Text(rows[0], "state.ppds_abbreviation"));
        }

        private static string Text(Entity row, string column)
            => (string)row.GetAttributeValue<AliasedValue>(column).Value;
    }
}
