/*  test-set.x -- optional grouped set storage and ownership probe */

#include <assert.h>

$set.of(IntSet, int);
$set.of(TextSet, String, tag: <textset>);

int main(void) {
  assert(sizeof(struct IntSetEntry) == sizeof(int));
  auto IntSet a = IntSet.new(), b = IntSet.new_capacity(64);
  for (int i = 0; i < 128; i++) {
    assert(a.insert(i));
    assert(!a.insert(i));
    if (i & 1) b.insert(i);
  }
  assert(b.is_subset(a));
  assert(!a.is_subset(b));
  assert(31 in b);
  auto IntSet common = a.intersect(b), even = a.difference(b);
  assert(common == b && even.len() == 64 && !(31 in even));
  assert(32 in even && even.unite(b) == a);
  auto IntSet copy = even.copy();
  assert(copy.del(63) && !copy.del(63) && (63 in a));
  unsigned traversed = 0;
  foreach (int n in copy) {
    assert(n in a);
    traversed++;
  }
  assert(traversed == 127);
  b.clear();
  assert(!b && b.insert(511) && b.len() == 1);
  assert((void *) a.unite(a) == (void *) a);

  Context source = Context.open_isolated();
  TextSet words = TextSet.new();
  words.insert(String.new("from private pool"));
  Var boxed = words;
  assert(boxed is <textset>);
  TextSet copy_words = words.copy();
  Var alias = words, other = copy_words;
  assert(words.equal(copy_words));
  assert(boxed.equal(alias) && boxed.hash() == alias.hash());
  assert(!boxed.equal(other) && boxed.compare(other) != 0);
  assert(boxed.compare(alias) == 0);
  copy_words.cleanup();
  struct Iter cursor;
  Var word;
  assert(boxed.iter(&cursor).try_next(word));
  assert(word.string() == "from private pool");
  words = source.export(boxed);
  source.close();
  assert(String.new("from private pool") in words);
  words.cleanup();
  puts("set membership, algebra, key-only layout, and export passed");
  return 0;
}
