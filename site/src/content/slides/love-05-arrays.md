---
slug: arrays
home: false
section: love
tab: arrays
---

```x2c
#include <assert.h>

~int main(void) {
  // Grow and update a sequence in place.
  Array scores = [7, 3, 9];
  scores.push(5); scores[1] += 1;

  // Sorting mutates; copy first to keep the original order.
  Array ranked = scores.copy().sort().reverse();
  assert(scores == [7, 4, 9, 5] && scores !== ranked);

  // Slices and map create new Arrays.
  Array top = ranked[:2];
  Array boosted = top.map(%!(score) => score + 1);
  Var total = boosted.foldl(0, %!(a, b) => a + b);
  printf("scores: %s; ranked: %s\n", scores.repr(), ranked.repr());

  // Use indexed access or iterate over the resulting values.
  foreach (int score in boosted)
    printf("%d ", score);
  printf("=> total %s, best %s\n", total, boosted[0]);
~  return 0;
~}
```

Assign an Array to another variable and both names refer to the same object. Sort or reverse it through either name and you'll see the change through both. Use `Array.copy` for a separate sequence. Copies and slices still share nested objects. Compare contents with `==` and identity with `===`.
