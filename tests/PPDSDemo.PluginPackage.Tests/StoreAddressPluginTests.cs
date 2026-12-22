using System;
using System.Reflection;
using Microsoft.Xrm.Sdk;
using Microsoft.Xrm.Sdk.Query;
using Xunit;

namespace PPDSDemo.PluginPackage.Tests;

public class StoreAddressPluginTests
{
    [Theory]
    [InlineData("98052")]
    [InlineData(" 98052 ")]
    public void Fills_in_city_and_state(string zip)
    {
        var store = Run(new Entity("ppds_storelocation") { ["ppds_zip"] = zip });

        Assert.Equal("98052", store["ppds_zip"]);
        Assert.Equal("Redmond", store["ppds_city"]);
        Assert.Equal("WA", store["ppds_state"]);
    }

    [Fact]
    public void Replaces_a_wrong_city_and_state()
    {
        var store = Run(new Entity("ppds_storelocation")
        {
            ["ppds_zip"] = "98052",
            ["ppds_city"] = "Portland",
            ["ppds_state"] = "OR",
        });

        Assert.Equal("Redmond", store["ppds_city"]);
        Assert.Equal("WA", store["ppds_state"]);
    }

    [Fact]
    public void Refuses_a_zip_code_that_does_not_exist()
    {
        var error = Assert.Throws<InvalidPluginExecutionException>(
            () => Run(new Entity("ppds_storelocation") { ["ppds_zip"] = "00000" }));

        Assert.Contains("00000 doesn't exist", error.Message);
    }

    [Fact]
    public void Refuses_a_store_without_a_zip_code()
    {
        var error = Assert.Throws<InvalidPluginExecutionException>(
            () => Run(new Entity("ppds_storelocation") { ["ppds_name"] = "Store" }));

        Assert.Contains("needs a ZIP code", error.Message);
    }

    private static Entity Run(Entity store)
    {
        var context = Fake.Of<IPluginExecutionContext>((method, _) => method.Name switch
        {
            "get_InputParameters" => new ParameterCollection { ["Target"] = store },
            _ => Fake.Default(method),
        });
        var service = Fake.Of<IOrganizationService>((method, args) => method.Name == nameof(IOrganizationService.RetrieveMultiple)
            ? FindZip((QueryExpression)args[0]!)
            : throw new InvalidOperationException($"The plug-in must not call {method.Name}."));
        var factory = Fake.Of<IOrganizationServiceFactory>((_, _) => service);
        var trace = Fake.Of<ITracingService>((_, _) => null);
        var provider = Fake.Of<IServiceProvider>((_, args) => (Type)args[0]! switch
        {
            var t when t == typeof(IPluginExecutionContext) || t == typeof(IExecutionContext) => context,
            var t when t == typeof(IOrganizationServiceFactory) => factory,
            var t when t == typeof(ITracingService) => trace,
            _ => null,
        });

        new StoreAddressPlugin("", "").Execute(provider);
        return store;
    }

    private static EntityCollection FindZip(QueryExpression query)
    {
        Assert.Equal("ppds_zipcode", query.EntityName);
        var condition = Assert.Single(query.Criteria.Conditions);
        Assert.Equal("ppds_code", condition.AttributeName);
        Assert.Equal(ConditionOperator.Equal, condition.Operator);
        Assert.Collection(query.LinkEntities,
            link => AssertLink(link, "ppds_cityid", "ppds_city", "city", "ppds_name"),
            link => AssertLink(link, "ppds_stateid", "ppds_state", "state", "ppds_abbreviation"));

        var rows = new EntityCollection();
        if (Assert.Single(condition.Values) is "98052")
        {
            rows.Entities.Add(new Entity("ppds_zipcode")
            {
                ["city.ppds_name"] = new AliasedValue("ppds_city", "ppds_name", "Redmond"),
                ["state.ppds_abbreviation"] = new AliasedValue("ppds_state", "ppds_abbreviation", "WA"),
            });
        }

        return rows;
    }

    private static void AssertLink(LinkEntity link, string lookup, string table, string alias, string column)
    {
        Assert.Equal(lookup, link.LinkFromAttributeName);
        Assert.Equal(table, link.LinkToEntityName);
        Assert.Equal(table + "id", link.LinkToAttributeName);
        Assert.Equal(alias, link.EntityAlias);
        Assert.Equal(column, Assert.Single(link.Columns.Columns));
    }
}

/// <summary>Implements an interface with one function, so the tests need no mocking package.</summary>
public class Fake : DispatchProxy
{
    private Func<MethodInfo, object?[], object?> _answer = (_, _) => null;

    public static T Of<T>(Func<MethodInfo, object?[], object?> answer) where T : class
    {
        var proxy = Create<T, Fake>();
        ((Fake)(object)proxy)._answer = answer;
        return proxy;
    }

    public static object? Default(MethodInfo method)
        => method.ReturnType.IsValueType && method.ReturnType != typeof(void)
            ? Activator.CreateInstance(method.ReturnType)
            : null;

    protected override object? Invoke(MethodInfo? method, object?[]? args) => _answer(method!, args ?? []);
}
