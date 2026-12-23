/*  test-derive.x -- generated record mappings */

#include "derive.x"
#include "test-support.x"
#include "test-macros.x"

typedef struct DerivePoint { int x, y; } DerivePoint;
typedef enum DeriveColor { DERIVE_RED, DERIVE_BLUE } DeriveColor;
typedef struct DerivePerson {
  int age;
  String name;
  double score;
  DerivePoint home;
  Array tags;
} DerivePerson;
typedef struct DeriveValues {
  DeriveColor color;
  Symbol kind;
  Map attributes;
  List items;
} DeriveValues;
typedef struct DeriveOptions {
  int count;
  long limit;
  double scale;
  String name;
  Symbol mode;
  DeriveColor color;
} DeriveOptions;

$derive(DerivePoint, <map>, <equal>, <repr>);
$derive(DerivePerson, <json>, <equal>, <repr>);
$derive(DeriveValues, <json>, <row>, <equal>, <repr>);
$derive(DeriveOptions, <args>, <row>, <equal>, <repr>);

static void derive_nested_records_round_trip(void) {
  $test.scoped();
  DerivePerson person = { 42, "Ada", 1.5, { 3, 4 }, ["x", 2] };
  Map map = person.to_map();
  EXPECT_INT_EQ(map["home"].map()["y"].integer(), 4);
  DerivePerson copy = DerivePerson.from_map(map);
  EXPECT_TRUE(person.equal(copy));
  copy = DerivePerson.from_json(person.json());
  EXPECT_TRUE(person.equal(copy));
  EXPECT_STR_EQ(copy.repr(),
    "DerivePerson{ age: 42, name: \"Ada\", score: 1.5, "
    "home: DerivePoint{ x: 3, y: 4 }, tags: [ \"x\", 2 ] }");
  copy.home.y = 9;
  EXPECT_FALSE(person.equal(copy));
  map.del("name");
  int caught = 0;
  try DerivePerson.from_map(map);
  catch %(bad-arg (operation "from_map") (field "name") (reason "missing")):
    caught++;
  EXPECT_INT_EQ(caught, 1);
}

static void derive_values_keep_their_types(void) {
  $test.scoped();
  DeriveValues value = { DERIVE_BLUE, <reading>, {"unit": "ms"}, %(1 "a") };
  DeriveValues copy = DeriveValues.from_map(value.to_map());
  EXPECT_TRUE(value.equal(copy));
  EXPECT_TRUE(copy.kind == <reading>);
  EXPECT_STR_EQ(copy.attributes["unit"].string(), "ms");
  EXPECT_LIST_EQ(copy.items, %(1 "a"));
  EXPECT_TRUE("color: 1" in copy.repr());
  copy = DeriveValues.from_row(value.row());
  EXPECT_TRUE(value.equal(copy));
  EXPECT_LIST_EQ(DeriveValues.columns(), %("color" "kind" "attributes" "items"));
  Map parsed = Json.parse(value.json()).map();
  EXPECT_TRUE(parsed["kind"] is <string>);
  EXPECT_TRUE(parsed["items"] is <array>);
  int caught = 0;
  try DeriveValues.from_json(value.json());
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 1);
}

static void derive_json_releases_mapping_scratch(void) {
  $test.scoped();
  DerivePerson person = { 42, "Ada", 1.5, { 3, 4 }, ["x", 2] };
  String text = person.json();
  ScopeStats before = Scope.stats();
  for (int i = 0; i < 20; i++) EXPECT_STR_EQ(person.json(), text);
  EXPECT_INT_EQ(Scope.stats().live_allocations, before.live_allocations);
  EXPECT_INT_EQ(
    Scope.stats().live_requested_bytes, before.live_requested_bytes);
  EXPECT_INT_EQ(person.tags.len(), 2);
  EXPECT_STR_EQ(person.tags[0].string(), "x");
  Map map = person.to_map();
  EXPECT_INT_EQ(map["home"].map()["y"].int(), 4);
  EXPECT_TRUE((void *) map["tags"].array() == (void *) person.tags);
  DerivePerson copy = DerivePerson.from_json(text);
  EXPECT_TRUE(person.equal(copy));
  EXPECT_TRUE((void *) copy.tags != (void *) person.tags);
}

static void derive_arguments_and_rows_follow_field_order(void) {
  $test.scoped();
  List words = %("--count" "3" "--limit" "4000000000" "--scale" "1.25"
    "--name" "sample" "--mode" "fast" "--color" "1");
  Map options = Args.parse(words, DeriveOptions.args_spec());
  EXPECT_STR_EQ(options["count"].string(), "3");
  DeriveOptions value = DeriveOptions.from_args(words);
  EXPECT_INT_EQ(value.count, 3);
  EXPECT_TRUE(value.limit == 4000000000L);
  EXPECT_TRUE(value.scale == 1.25);
  EXPECT_STR_EQ(value.name, "sample");
  EXPECT_TRUE(value.mode == <fast>);
  EXPECT_TRUE(value.color == DERIVE_BLUE);
  EXPECT_LIST_EQ(DeriveOptions.columns(),
    %("count" "limit" "scale" "name" "mode" "color"));
  EXPECT_STR_EQ(value.row().repr(),
    "(3 4000000000l 1.25 \"sample\" fast 1)");
  DeriveOptions copy = DeriveOptions.from_row(value.row());
  EXPECT_TRUE(value.equal(copy));
  int caught = 0;
  try DeriveOptions.from_args(%("--count" "3"));
  catch %(bad-arg *): caught++;
  EXPECT_INT_EQ(caught, 1);
}

static void derive_map_and_row_reject_wrong_value_types(void) {
  $test.scoped();
  DeriveValues value = { DERIVE_RED, <reading>, {}, %(1) };
  Map map = value.to_map();
  int caught = 0;
  map["kind"] = "reading";
  try DeriveValues.from_map(map);
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 1);
  map["kind"] = <reading>;
  map["attributes"] = %(1);
  try DeriveValues.from_map(map);
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 2);
  map["attributes"] = (Map) {};
  map["color"] = "red";
  try DeriveValues.from_map(map);
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 3);
  try DeriveValues.from_row(%(0 <reading> 3 (1)));
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 4);
  try DeriveValues.from_row(%(0 <reading>));
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 5);
  DerivePerson person = { 1, "Ada", 1, {1, 2}, [] };
  map = person.to_map();
  map["name"] = 9;
  try DerivePerson.from_map(map);
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 6);
  map["name"] = "Ada";
  map["home"] = 9;
  try DerivePerson.from_map(map);
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 7);
  map["home"] = {"x": 1, "y": 2};
  map["tags"] = %(1);
  try DerivePerson.from_map(map);
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 8);
  try DerivePerson.from_json("[]");
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 9);
}

typedef struct DerivedReading {
  String unit;
  double value;
} DerivedReading;
typedef struct DerivedEnvelope { DerivedReading reading; Array data; } DerivedEnvelope;

$derive(DerivedReading, <json>, <args>, <var>, <compare>, <export>,
  defaults: {unit: "mm", value: 2.0});
$derive(DerivedEnvelope, <json>);

typedef struct CollectionKey { Array items; Map values; Var discriminator; } CollectionKey;
$derive(CollectionKey, <var>, <compare>, <export>);

static void derived_record_readers_require_the_record_tag(void) {
  $test.scoped();
  DerivedReading zero = {"", 0.0};
  Var boxed = zero;
  DerivedReading copy = boxed;
  EXPECT_TRUE(copy.equal(zero));
  EXPECT_TRUE(boxed.derivedreading().equal(zero));

  int caught = 0;
  Var other = 0;
  try copy = other;
  catch %(no-convert (source i32) (target "DerivedReading")): caught++;
  other = [];
  try other.derivedreading();
  catch %(no-convert (source array) (target "DerivedReading")): caught++;
  EXPECT_INT_EQ(caught, 2);
  EXPECT_TRUE(copy.equal(zero));
}

static void derived_record_keys_keep_container_identity(void) {
  $test.scoped();
  Array left = [7], right = [7];
  Map one = {}, two = {}, keys = {};
  CollectionKey a = {left, one, 7}, alias = {left, one, 7};
  CollectionKey b = {right, two, 7};
  keys[a] = "found";
  left.push(25);
  one[8] = "changed";
  EXPECT_TRUE(a.equal(alias) && a.hash() == alias.hash());
  EXPECT_TRUE(a.compare(alias) == 0 && a.compare(b) != 0);
  EXPECT_TRUE(!a.equal(b));
  EXPECT_STR_EQ(keys[alias].string(), "found");
  EXPECT_TRUE(!(b in keys));
  alias.discriminator = 7.0;
  EXPECT_TRUE(!a.equal(alias) && a.compare(alias) != 0);
  a.discriminator = left;
  alias.discriminator = right;
  EXPECT_TRUE(!a.equal(alias) && a.compare(alias) != 0);
  alias.discriminator = left;
  EXPECT_TRUE(a.equal(alias) && a.hash() == alias.hash());
  CollectionKey empty = {NULL, NULL, 1};
  keys[empty] = 4;
  EXPECT_INT_EQ(keys[empty].int(), 4);
}

static void derived_defaults_and_streamed_json(void) {
  $test.scoped();
  DerivedReading empty = DerivedReading.from_map({});
  EXPECT_STR_EQ(empty.unit, "mm");
  EXPECT_TRUE(empty.value == 2.0);
  DerivedReading supplied = DerivedReading.from_json(
    "{\"unit\":\"cm\",\"value\":null}");
  EXPECT_STR_EQ(supplied.unit, "cm");
  EXPECT_TRUE(supplied.value == 2.0);
  DerivedReading args = DerivedReading.from_args(%("--unit" ""));
  EXPECT_STR_EQ(args.unit, "");
  EXPECT_TRUE(args.value == 2.0);
  DerivedEnvelope package = {supplied, [3, 4]};
  auto Buffer out = Buffer.new();
  package.write_json(out.write("record "));
  EXPECT_STR_EQ(out.str(), "record " + ((Var) package.to_map()).json());
  EXPECT_TRUE(empty.compare(supplied) > 0);
  DerivedReading minus = {"mm", -0.0}, plus = {"mm", 0.0};
  EXPECT_TRUE(minus.equal(plus));
  EXPECT_TRUE(minus.hash() == plus.hash());
  Map readings = {};
  readings[minus] = 9;
  EXPECT_INT_EQ(readings[plus].int(), 9);

  DerivedReading nan = {"mm", 0.0 / 0.0};
  EXPECT_TRUE(nan.equal(nan));
  EXPECT_INT_EQ(nan.compare(nan), 0);
  readings[nan] = 1;
  readings[nan] = 2;
  EXPECT_INT_EQ(readings.len(), 2);
  EXPECT_INT_EQ(readings[nan].int(), 2);
  DeriveOptions plain = {.scale = nan.value};
  EXPECT_FALSE(plain.equal(plain));
}

static void derived_boxes_follow_export_destination(void) {
  $test.scoped();
  Context source = Context.open_isolated();
  DerivedReading original = {String.new("child unit"), 3.0};
  Var boxed = source.export(original);
  CollectionKey key = {[1], {}, [2]};
  CollectionKey copy = source.export(key);
  EXPECT_FALSE(source.owns(copy.items));
  EXPECT_FALSE(source.owns(copy.discriminator.array()));
  source.close();
  DerivedReading owned = boxed;
  EXPECT_STR_EQ(owned.unit, "child unit");
  EXPECT_TRUE(owned.value == 3.0);
}

static void derived_json_counts_the_enclosing_record(void) {
  $test.scoped();
  DerivedEnvelope value = {{"mm", 1.0}, []};
  for (int i = 1; i < 511; i++) value.data = [value.data];
  EXPECT_TRUE("[]" in value.json());
  value.data = [value.data];
  int caught = 0;
  try value.json();
  catch %(size-limit *): caught++;
  EXPECT_INT_EQ(caught, 1);
}

void derive_suite(void) {
  $test.run(derived_record_readers_require_the_record_tag);
  $test.run(derived_defaults_and_streamed_json);
  $test.run(derived_record_keys_keep_container_identity);
  $test.run(derived_boxes_follow_export_destination);
  $test.run(derived_json_counts_the_enclosing_record);
  $test.run(derive_nested_records_round_trip);
  $test.run(derive_values_keep_their_types);
  $test.run(derive_json_releases_mapping_scratch);
  $test.run(derive_arguments_and_rows_follow_field_order);
  $test.run(derive_map_and_row_reject_wrong_value_types);
}
