/*  test-substring.x -- borrowed views and native word-count maps */

#include "substring-map.x"
#include "typed-map.x"
#include "test-support.x"
#include "test-macros.x"

static void substring_ranges_and_canonical_strings(void) {
  String source = "prefix word suffix";
  Substr view = source.substring(7, 4);
  EXPECT_INT_EQ(view.len(), 4);
  EXPECT_TRUE(view.source === source);
  EXPECT_STR_EQ(view.str(), "word");
  EXPECT_PTR_EQ(view.str(), view.string());
  EXPECT_PTR_EQ(source.substring(0, source.len()).str(), source);
  EXPECT_NULL(source.substring(source.len(), 0).str());
  EXPECT_NULL(Substring.new(NULL, 0, 0).str());
  EXPECT_TRUE(view.equal("word".substring(0, 4)));
  EXPECT_INT_EQ(view.hash(), "word".hash());
  EXPECT_TRUE(view.compare("work".substring(0, 4)) < 0);
  EXPECT_TRUE(view.compare("wor".substring(0, 3)) > 0);
  int caught = 0;
  try source.substring(-1, 1);
  catch %(bad-arg *): caught++;
  try source.substring(0, -1);
  catch %(bad-arg *): caught++;
  try source.substring(source.len(), 1);
  catch %(bad-arg *): caught++;
  EXPECT_INT_EQ(caught, 3);
  EXPECT_STR_EQ(String.new_len("ab\0cd", 5), "ab");
}

/* Text of 64 bytes or more is hashed in lanes of 32 bytes. A view and the
   String with its content must agree at each length, and each byte counts. */
static void substring_hash_agrees_with_string_at_lane_boundaries(void) {
  String source = "abcdefghijklmnopqrstuvwxyz".repeat(8);
  for (int length = 1; length <= 200; length++) {
    Substr view = source.substring(3, length);
    EXPECT_INT_EQ(view.hash(), view.str().hash());
    EXPECT_TRUE(view.hash() != source.substring(4, length).hash());
    EXPECT_TRUE(view.hash() != source.substring(3, length + 1).hash());
  }
  String text = source.getslice(0, 131, 1);
  for (int at = 0; at < text.len(); at++)
    EXPECT_TRUE(text.withindex(at, '-').hash() != text.hash());
}

static void substring_foreach_borrows_without_allocating(void) {
  String source = " \talpha  beta\ngamma\r\n";
  ScopeStats scope = Scope.stats();
  PoolStats pool = Pool.current().stats();
  int words = 0, bytes = 0;
  foreach (Substr word in source) {
    EXPECT_PTR_EQ(word.source, source);
    ++words;
    bytes += word.len();
  }
  EXPECT_INT_EQ(words, 3);
  EXPECT_INT_EQ(bytes, 14);
  int empty = 0;
  foreach (Substr word in (String) NULL) ++empty;
  EXPECT_INT_EQ(empty, 0);
  EXPECT_INT_EQ(Scope.stats().allocation_calls, scope.allocation_calls);
  EXPECT_INT_EQ(Pool.current().stats().allocation_calls, pool.allocation_calls);
}

static void substring_map_exports_sources_and_grows(void) {
  $test.scoped();
  Context work = Context.open_isolated();
  MapSubInt counts = MapSubInt.new();
  foreach (Substr word in String.new("alpha beta alpha")) counts.increment(word);
  foreach (Substr word in String.new("gamma beta")) counts.increment(word);
  MapSubInt result = work.export(counts);
  EXPECT_PTR_EQ(result, counts);
  work.close();
  EXPECT_PTR_EQ(Scope.owner(result), *Scope.top());
  Map words = result.strings();
  EXPECT_INT_EQ(words["alpha"].int(), 2);
  EXPECT_INT_EQ(words["beta"].int(), 2);
  EXPECT_INT_EQ(words["gamma"].int(), 1);
  for (int i = 0; i < 100; ++i) {
    String text = i.str();
    result.increment(text.substring(0, text.len()));
  }
  int keys = 0, total = 0;
  foreach ((Substr word, int count) in result) {
    ++keys;
    total += count;
    EXPECT_TRUE(word.len() > 0);
  }
  EXPECT_INT_EQ(keys, 103);
  EXPECT_INT_EQ(total, 105);
  result.cleanup();
  work = Context.open_isolated();
  result = work.export(MapSubInt.new());
  work.close();
  EXPECT_INT_EQ(result.used, 0);
  result.cleanup();
}

static void substring_string_map_updates_only_materialize_misses(void) {
  $test.scoped();
  MapStringInt counts = MapStringInt.new();
  String first = "__alpha__", second = "beta alpha gamma";
  EXPECT_INT_EQ(counts.add_substr(first.substring(2, 5), 2), 2);
  PoolStats pool = Pool.current().stats();
  ScopeStats scope = Scope.stats();
  EXPECT_INT_EQ(counts.add_substr(second.substring(5, 5), 3), 5);
  EXPECT_INT_EQ(Pool.current().stats().allocation_calls, pool.allocation_calls);
  EXPECT_INT_EQ(Scope.stats().allocation_calls, scope.allocation_calls);
  EXPECT_INT_EQ(counts["alpha"], 5);
  EXPECT_INT_EQ(counts.add_substr(first.substring(0, 0), 7), 7);
  EXPECT_INT_EQ(counts.add_substr(second.substring(second.len(), 0), -2), 5);
  EXPECT_INT_EQ(counts[""], 5);
  for (int i = 0; i < 100; ++i) {
    String text = %"__key$(i)__";
    Substr word = text.substring(2, text.len() - 4);
    counts.add_substr(word, i);
    counts.add_substr(word, 1);
  }
  for (int i = 0; i < 100; ++i) EXPECT_INT_EQ(counts[%"key$(i)"], i + 1);
  EXPECT_INT_EQ(counts.len(), 102);
  MapStringInt expected = MapStringInt.new();
  expected["alpha"] += INT_MAX;
  expected["alpha"] += 1;
  counts.set("alpha", INT_MAX);
  EXPECT_INT_EQ(counts.add_substr(first.substring(2, 5), 1), expected["alpha"]);
  int caught = 0;
  try ((MapStringInt) NULL).add_substr(first.substring(2, 5), 1);
  catch %(bad-arg *): caught++;
  EXPECT_INT_EQ(caught, 1);
}

static void substring_map_lookup_parity(void) {
  $test.scoped();
  MapSubInt counts = auto MapSubInt.new();
  MapSubInt missing = NULL;
  String first = "__alpha__beta__alpha__", second = "beta alpha gamma";
  Substr alpha1 = first.substring(2, 5);
  Substr beta1 = first.substring(9, 4);
  Substr alpha2 = second.substring(5, 5);
  Substr gamma = second.substring(11, 5);
  Substr empty1 = first.substring(0, 0);
  Substr empty2 = Substring.new(NULL, 0, 0);

  EXPECT_INT_EQ(counts.len(), 0);
  EXPECT_INT_EQ(missing.len(), 0);
  EXPECT_FALSE(counts.contains(alpha2));
  EXPECT_FALSE(missing.contains(alpha2));
  EXPECT_INT_EQ(counts.getdefault(alpha2, 99), 99);
  EXPECT_INT_EQ(missing.getdefault(alpha2, -1), -1);

  int out = 77;
  EXPECT_FALSE(counts.try_get(alpha2, out));
  EXPECT_INT_EQ(out, 77);
  EXPECT_FALSE(missing.try_get(alpha2, out));
  EXPECT_INT_EQ(out, 77);

  int caught = 0;
  try counts.get(alpha2);
  catch %(bad-arg (operation "MapSubInt")): caught++;
  try (void) counts[alpha2];
  catch %(bad-arg (operation "MapSubInt")): caught++;
  try missing.get(alpha2);
  catch %(bad-arg (operation "MapSubInt")): caught++;
  try (void) missing[alpha2];
  catch %(bad-arg (operation "MapSubInt")): caught++;
  EXPECT_INT_EQ(caught, 4);

  counts.increment(alpha1);
  counts.increment(beta1);
  counts.increment(alpha1);
  EXPECT_INT_EQ(counts.len(), 2);

  PoolStats pool_before = Pool.current().stats();
  ScopeStats scope_before = Scope.stats();
  EXPECT_TRUE(counts.contains(alpha2));
  EXPECT_TRUE(alpha2 in counts);
  EXPECT_FALSE(counts.contains(gamma));
  EXPECT_FALSE(gamma in counts);
  EXPECT_TRUE(counts.try_get(alpha2, out));
  EXPECT_INT_EQ(out, 2);
  EXPECT_FALSE(counts.try_get(gamma, out));
  EXPECT_INT_EQ(out, 2);
  EXPECT_FALSE(counts.try_get(alpha2, *(int *) NULL));
  EXPECT_INT_EQ(counts.get(alpha2), 2);
  EXPECT_INT_EQ(counts[alpha2], 2);
  EXPECT_INT_EQ(counts.getdefault(alpha2, 99), 2);
  EXPECT_INT_EQ(counts.getdefault(gamma, 99), 99);
  EXPECT_INT_EQ(counts.len(), 2);
  EXPECT_INT_EQ(
    Pool.current().stats().allocation_calls, pool_before.allocation_calls);
  EXPECT_INT_EQ(
    Scope.stats().allocation_calls, scope_before.allocation_calls);

  try counts.get(gamma);
  catch %(bad-arg (operation "MapSubInt")): caught++;
  try (void) counts[gamma];
  catch %(bad-arg (operation "MapSubInt")): caught++;
  EXPECT_INT_EQ(caught, 6);

  EXPECT_FALSE(counts.contains(empty1));
  EXPECT_INT_EQ(counts.getdefault(empty2, -5), -5);
  counts.increment(empty1);
  counts.increment(empty2);
  EXPECT_INT_EQ(counts.len(), 3);
  EXPECT_TRUE(counts.contains(empty1));
  EXPECT_TRUE(counts.contains(empty2));
  EXPECT_INT_EQ(counts.get(empty1), 2);
  EXPECT_INT_EQ(counts[empty2], 2);
  EXPECT_INT_EQ(counts.getdefault(empty2, 0), 2);
  EXPECT_TRUE(counts.try_get(empty1, out));
  EXPECT_INT_EQ(out, 2);

  Var boxed = counts;
  EXPECT_TRUE("alpha" in boxed);
  EXPECT_FALSE("gamma" in boxed);
  EXPECT_INT_EQ(boxed["alpha"].int(), 2);
  try (void) boxed[123];
  catch %(no-convert *): caught++;
  EXPECT_INT_EQ(caught, 7);
}

void substring_suite(void) {
  $test.run(substring_ranges_and_canonical_strings);
  $test.run(substring_hash_agrees_with_string_at_lane_boundaries);
  $test.run(substring_foreach_borrows_without_allocating);
  $test.run(substring_map_exports_sources_and_grows);
  $test.run(substring_string_map_updates_only_materialize_misses);
  $test.run(substring_map_lookup_parity);
}
