---
slug: match
section: power
home: true
order: 4
tab: matching
title: Match ado about nothing.
---

```x2c
~#include <assert.h>

// Recognize a nested condition and exchange its branches.
List simplify(List node) {
  match (node) {
    case %(if (not ?condition) ?yes ?no):
      return simplify(%(if $condition $no $yes));
    case %(if true ?yes ?): return simplify(yes);
    case %(if false ? ?no): return simplify(no);
    case %(if ?condition ?yes ?no):
      return %(if $condition $(simplify(yes)) $(simplify(no)));
    // Capture a whole block, transform it, splice it back in.
    case %(block *body):
      return %(block @(body.map(%!(List item) => simplify(item))));
    default: return node;
  }
}

~int main(void) {
  List code = %(block
    (if (not ready) (call wait) (call start))
    (if true (call save) (call discard)));
  puts(simplify(code).repr());
  // (block (if ready (call start) (call wait)) (call save))
~  assert(simplify(code) ==
~         %(block (if ready (call start) (call wait)) (call save)));
~  assert(simplify(%(if false (call wrong) (call right))) == %(call right));
~  assert(simplify(%(if (not true) (call wrong) (call right))) == %(call right));
~  assert(simplify(%(if ready (if true (call yes) (call wrong))
~                            (if false (call wrong) (call no)))) ==
~         %(if ready (call yes) (call no)));
~  assert(simplify(%(block)) == %(block));
~  assert(simplify(%(call untouched)) == %(call untouched));
~  return 0;
~}
```

The first pattern matches an `if` with a negated condition. It binds the condition and both branches to names. We can now drop the negation and swap the branches. In the new List, `$` inserts a single value and `@` splices in a sequence.
