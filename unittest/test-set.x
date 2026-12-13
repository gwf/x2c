/*  test-set.x -- set storage and ownership tests */

#include "test-support.x"
#include "test-macros.x"

$set.of(IntSet, int);
$set.of(TextSet, String, tag: <textset>);
$set.of(FloatSet, float);

static void set_readers_distinguish_empty_from_absent(void) {
  $test.scoped();
  auto TextSet empty = TextSet.new();
  Var boxed = empty;
  TextSet copy = boxed;
  EXPECT_FALSE(copy.truth());
  EXPECT_NOT_NULL(copy);
  EXPECT_PTR_EQ(copy, empty);
  EXPECT_PTR_EQ(boxed.textset(), empty);
  copy.insert("first");
  EXPECT_TRUE("first" in empty);

  Var other = [];
  TextSet absent = other;
  EXPECT_NULL(absent);
  EXPECT_NULL(other.textset_payload());
  Var missing = void;
  absent = missing;
  EXPECT_NULL(absent);
  int caught = 0;
  try other.textset();
  catch %(no-convert (source array) (target "TextSet")): caught++;
  EXPECT_INT_EQ(caught, 1);
}

static void set_float_keys_preserve_nan_identity(void) {
  auto FloatSet values = FloatSet.new();
  float a = __builtin_nanf("1"), b = __builtin_nanf("2");
  EXPECT_TRUE(values.insert(a));
  EXPECT_FALSE(values.insert(a));
  EXPECT_TRUE(values.insert(b));
  EXPECT_TRUE(values.insert(0.0f));
  EXPECT_FALSE(values.insert(-0.0f));
  auto FloatSet copy = values.copy();
  EXPECT_TRUE(copy.equal(values));
  EXPECT_TRUE(copy.del(a) && copy.contains(b));
}

static void set_storage_and_ownership(void) {
  EXPECT_TRUE(sizeof(struct IntSetEntry) == sizeof(int));
  auto IntSet a = IntSet.new(), b = IntSet.new_capacity(64);
  for (int i = 0; i < 128; i++) {
    EXPECT_TRUE(a.insert(i));
    EXPECT_TRUE(!a.insert(i));
    if (i & 1) b.insert(i);
  }
  EXPECT_TRUE(b.is_subset(a));
  EXPECT_TRUE(!a.is_subset(b));
  EXPECT_TRUE(31 in b);
  auto IntSet common = a.intersect(b), even = a.difference(b);
  EXPECT_TRUE(common == b && even.len() == 64 && !(31 in even));
  EXPECT_TRUE(32 in even && even.unite(b) == a);
  auto IntSet copy = even.copy();
  EXPECT_TRUE(copy.del(63) && !copy.del(63) && (63 in a));
  unsigned traversed = 0;
  foreach (int n in copy) {
    EXPECT_TRUE(n in a);
    traversed++;
  }
  EXPECT_TRUE(traversed == 127);
  b.clear();
  EXPECT_TRUE(!b && b.insert(511) && b.len() == 1);
  EXPECT_TRUE((void *) a.unite(a) == (void *) a);

  Context source = Context.open_isolated();
  TextSet words = TextSet.new();
  words.insert(String.new("from private pool"));
  Var boxed = words;
  EXPECT_TRUE(boxed is <textset>);
  TextSet copy_words = words.copy();
  Var alias = words, other = copy_words;
  EXPECT_TRUE(words.equal(copy_words));
  EXPECT_TRUE(boxed.equal(alias) && boxed.hash() == alias.hash());
  EXPECT_TRUE(!boxed.equal(other) && boxed.compare(other) != 0);
  EXPECT_TRUE(boxed.compare(alias) == 0);
  copy_words.cleanup();
  struct Iter cursor;
  Var word;
  EXPECT_TRUE(boxed.iter(&cursor).try_next(word));
  EXPECT_TRUE(word.string() == "from private pool");
  words = source.export(boxed);
  source.close();
  EXPECT_TRUE(String.new("from private pool") in words);
  words.cleanup();
}

void set_suite(void) {
  $test.run(set_readers_distinguish_empty_from_absent);
  $test.run(set_float_keys_preserve_nan_identity);
  $test.run(set_storage_and_ownership);
}
