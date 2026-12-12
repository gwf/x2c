---
slug: lists
home: false
section: love
tab: lists
---

```x2c
#include <assert.h>

~int main(void) {
  // Prepend in constant time, sharing the original tail.
  List prices = %(3 5 8), extended = cons(2, prices);
  assert(extended.cdr() == prices && extended == %(2 3 5 8));

  // Compose transformations without changing either input.
  List totals = extended.map(%!(price) => price * 2);
  List selected = totals.filter(%!(total) => total >= 10);

  // Unpack values, then fold them into a single result.
  Var (first, second) = selected;
  Var sum = selected.foldl(0, %!(a, b) => a + b);
  printf("selected: %s + %s = %s\n", first, second, sum);

  // A literal can combine names, computed values, and nested Lists.
  puts(%(total $sum items $selected).repr());
  puts(%"original: $(prices.repr()); extended: $(extended.repr())");

  // car gets the first value; cdr gets the rest, spliced with @.
  List parts = %((first $(selected.car())) (rest @(selected.cdr())));
  puts(parts.repr());
~  return 0;
~}
```

`cons` adds one cell at the front of a List. The rest of the new List is the original List. Equal Lists share the same cells, so the runtime can test equality by comparing pointers. You can chain `map`, `filter`, and `foldl` without changing the input.
