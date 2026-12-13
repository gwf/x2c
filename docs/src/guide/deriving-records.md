# Deriving Record Mappings

Include `derive.x` to generate conversions and operations from a struct's
fields. `$derive` uses the declared field order and writes ordinary public
methods in the unit that invokes the macro.

<div class="reading-wide">

```x2c
#include "derive.x"

typedef struct Point { int x, y; } Point;
typedef struct Person {
  int age;
  String name;
  double score;
  Point home;
  Array tags;
} Person;

$derive(Point, <map>, <equal>, <repr>);
$derive(Person, <json>, <equal>, <repr>);

int main(void) {
  Person person = { 42, "Ada", 1.5, { 3, 4 }, ["x", 2] };
  printf("%s\n", person.to_map().repr());
  Person copy = Person.from_json(person.json());
  printf("%s\n", copy.repr());
  printf("equal %d\n", person.equal(copy));
  copy.home.y = 9;
  printf("equal %d %s\n", person.equal(copy), copy.repr());
  return 0;
}
```

```text
{ "age": 42, "name": "Ada", "score": 1.5, "home": { "x": 3, "y": 4 }, "tags": [ "x", 2 ] }
Person{ age: 42, name: "Ada", score: 1.5, home: Point{ x: 3, y: 4 }, tags: [ "x", 2 ] }
equal 1
equal 0 Person{ age: 42, name: "Ada", score: 1.5, home: Point{ x: 3, y: 9 }, tags: [ "x", 2 ] }
```

</div>

Each requested kind is a Symbol literal. `<json>`, `<args>`, and `<row>`
also generate `<map>`, so the caller does not need to repeat it.
Request each kind once per type. For [record keys](#record-keys), request
`<hash>` and `<equal>` in the same call.

| Kind | Generated methods |
| --- | --- |
| `<map>` | `Map Type.to_map(Type value)`, `Type Type.from_map(Map map)` |
| `<json>` | `Buffer Type.write_json(Type value, Buffer out)`, `String Type.json(Type value)`, `Type Type.from_json(String text)` |
| `<equal>` | `int Type.equal(Type a, Type b)` |
| `<repr>` | `String Type.repr(Type value)` |
| `<args>` | `List Type.args_spec(void)`, `Type Type.from_args(List args)` |
| `<row>` | `List Type.columns(void)`, `List Type.row(Type value)`, `Type Type.from_row(List row)` |
| `<hash>` | `unsigned Type.hash(Type value)` |
| `<compare>` | `int Type.compare(Type left, Type right)` |
| `<var>` | `Type.var`, the reverse converter, and the `Var` adoption |
| `<export>` | `Type Type.export_context(Type value, Context source)` |

## Maps, JSON, and equality

`to_map` writes each field under its name. A nested struct becomes a nested
Map. `from_map` reads every field, raising `<bad-arg>` with
`(operation "from_map") (field NAME) (reason "missing")` for an absent key without a default.
Wrong value types raise the conversion's `<no-convert>` error.
Extra Map keys are ignored.

Use `write_json` to append compact JSON to a caller-owned `Buffer`, or
`json` to get the same bytes as a `String`. Field names appear in byte
order. A nested record with a JSON derivation writes its fields directly.
One with a map derivation supplies its map.

`from_json` parses the object with `Json.parse` and passes the resulting map
to `from_map`. The JSON methods write symbols as strings and lists as
arrays. Parsing gives you `String` and `Array` values, so use the map
methods if you need to recover the original `Symbol` and `List` fields.

`equal` compares numbers and Symbols with `==`, Strings with `String.equal`,
and Array, List, and Map fields with `Var.equal` when derived alone.
A nested struct uses its
own `equal`. `repr` writes the type name, field names, and field values in
declaration order. Nested structs use their own `repr`.

Supported fields are numeric scalars, enums, String, Symbol, Array, List,
Map, and nested structs. Derive a nested struct earlier in the same unit
with the methods its containing record uses. The generated `from_map`
calls the nested method's ordinary flat spelling, such as `Point_from_map`.
The compiler reports its usual diagnostic if that nested method is missing.

Pointer fields, including `char *`, fail at the invocation. For example,
`typedef struct Bad { int *raw; } Bad;` followed by `$derive(Bad, <map>);`
reports `derive: field 'raw' of Bad has pointer type int *`.

## Program arguments

Argument fields must be numeric scalars, enums, String, or Symbol.
Each field without a default has a required `--field` option and a `(value "FIELD")`
placeholder. Array, List, Map, and nested struct fields are rejected.

```x2c
#include "derive.x"
typedef struct Options { int count; String name; Symbol mode; } Options;
$derive(Options, <args>);
~int main(void) {
Options options = Options.from_args(
  %("--count" "3" "--name" "sample" "--mode" "fast"));
printf("%d %s %s\n", options.count, options.name, options.mode.str());
~return 0;
~}
```

```text
3 sample fast
```

`args_spec` returns an ordinary spec accepted by `Args.parse`. That parser
returns String values. `from_args` reads numeric fields as JSON numbers and
Symbol fields with `Symbol.parse`, then calls `from_map`. String fields
retain their original text. Invalid option syntax and missing required
options keep `Args.parse`'s `<bad-arg>` behavior.

## Positional rows

`columns` returns field names; `row` returns field values in the same
order. `from_row` reads those positional values using the same conversions
as `from_map`. Nested structs are rejected for `<row>`.

```x2c
#include "derive.x"
typedef struct Reading { String station; double value; } Reading;
$derive(Reading, <row>);
~int main(void) {
Reading reading = { "north", 1.5 };
printf("%s\n", Reading.columns().repr());
Reading copy = Reading.from_row(reading.row());
printf("%s %.1f\n", copy.station, copy.value);
~return 0;
~}
```

```text
("station" "value")
north 1.5
```

For example, `insert.bind(@(reading.row()))` binds each field to a separate
SQLite parameter. The `@(...)` splice supplies one argument per field. When
you read a row back, select the columns in declaration order before calling
`Reading.from_row`.

The row methods rely only on `List`, so database packages can use them
without making the runtime depend on a database.

## Boxing a record

Derivation adopts `Var` when you request `<var>`. For a record named
`Reading`, both `Reading copy = boxed;` and `boxed.reading()` check the
tag before copying the record. Both raise `<no-convert>` if the tag does
not match. A record whose fields are all zero is still a valid record.

To choose a different runtime tag or unboxing policy, derive the other
methods and define the `Var` conversion explicitly.

```x2c
~#include "derive.x"
~typedef struct Reading { int count; String label; } Reading;
~$derive(Reading, <map>, <equal>, <repr>);
Var Reading.var(Reading value) => Var.new(<reading>, value.to_map());
Reading Var.reading(Var value) {
  if (value is not <reading>)
    raise %(no-convert (source $(value.tag())) (target "Reading"));
  return Reading.from_map((Map) value.pointer());
}
protocol Var(Reading);
~int main(void) {
~Reading value = { 3, "ok" };
~Var boxed = value;
~Reading copy = boxed;
~return value.equal(copy) ? 0 : 1;
~}
```

This policy boxes a new Map snapshot and reads that Map when unboxing.
The [protocol chapter](protocols.md) describes descriptor behavior and
alternative representations.

## Defaults, comparison, and boxed records

```x2c
#include "derive.x"
typedef struct Reading { String unit; double value; } Reading;
$derive(Reading, <json>, <var>, <compare>, <export>,
  defaults: {unit: "mm", value: 0.0});
~int main(void) {
Reading reading = Reading.from_json("{\"value\":3}");
printf("%.0f %s\n", reading.value, reading.unit);
~return 0;
~}
```

```text
3 mm
```

The default expression runs when the key is missing or its value is JSON
`null`. Argument parsing also applies a default to an omitted option.
An explicit empty string keeps its value. An unknown field in `defaults:`
produces a compile-time diagnostic.

With `<export>`, `Context.export` exports the fields and allocates the
resulting box in the destination scope.

## Record keys

For a Map or Set key, generate `<hash>` and `<equal>` in one `$derive` call.
The `<var>` option boxes a record copy and supplies both methods.
To compare fields in declaration order, add `<compare>` to the same call.
For example, use `$derive(Key, <var>, <compare>);` for a boxed key.

Separate calls can compile. Only the call that requests `<hash>` or `<var>`
uses the key rules. A separate `<equal>` compares arrays and maps by
content. Equal records can then have different hashes, and a lookup can
miss a matching key. A separate `<compare>` can return zero for distinct
keys with Array, Map, or Var fields.

When several files use a key, derive its methods once in the file that
defines the record. Include that file in the other units.

```x2c
#include "derive.x"
typedef struct Key { Array tags; } Key;
$derive(Key, <hash>, <equal>, <compare>);
$set.of(Keys, Key);
~int main(void) {
Key a = { [1] }, b = { [1, 2] };
auto Keys keys = Keys.new();
keys.insert(a);
a.tags.push(2);
printf("%d %d\n", a in keys, b in keys);
~return 0;
~}
```

```text
1 0
```

Both arrays now contain `1` and `2`. Only `a` has the original handle.
Key comparisons use handle identity for Array and Map fields, so changing
their contents preserves the key. A Var field also uses identity for these
containers and for custom handles that hash by identity. For a numeric Var
field, the tag distinguishes `7` from `7.0`.

For `float` and `double` fields, key equality uses the
[same comparison as generated keys](collections.md#generate-a-native-map-or-set).
Two `float` NaNs with different payloads can distinguish records. All
`double` NaNs match because they have the same `Var` representation.
A separate `<equal>` keeps ordinary floating-point comparison. A key with a
NaN field can then fail to match itself immediately after insertion.

## Where to go next

- [Testing Your Project](testing.md) shows how to write and run tests.
