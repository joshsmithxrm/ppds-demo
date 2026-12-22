# Data

| File | Contents |
|------|----------|
| `zip-codes.zip` | 51 states (with DC), 30,076 cities and 42,366 ZIP codes, as an archive for `ppds data import` |
| `stores.csv` | 200 stores. 12 have a city or state that doesn't match their ZIP code |
| `wrong-stores.csv` | Those 12 stores, with the right city and state. This is the answer that Investigate and Correct are checked against |
| `incoming-stores.csv` | 1,000 stores from "another system" for the SDK program: 50 existing stores with a new name, 949 new stores, and 1 store whose ZIP code doesn't exist |

`tools/Build-DemoData.cs` writes all of these files. The stores are made up. The ZIP codes come from
[free_zipcode_data](https://github.com/midwire/free_zipcode_data) by Midwire Technologies, licensed under
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) and based on [GeoNames](https://www.geonames.org). They were changed: the states, cities and ZIP codes are
split into tables, the area codes are left out, and state names are added.
