---
slug: keywords
section: magic
home: true
order: 4
tab: keywords
title: One good term deserves another.
---

```x2c
~#include <assert.h>
macro Decorator $control.with_lock(Stmt $body, Expr $lock) { {
    Mutex held = $lock;
    held.lock();
    defer held.unlock();
    $body
  } }

keyword with_lock $control.with_lock;

~int main(void) {
  auto Mutex mutex = Mutex.new();
  try with_lock(mutex) { raise %(oops); }
  catch %(oops):
~  {
~    assert(mutex.try_lock());
~    mutex.unlock();
    puts("caught, and the lock is already free");
~  }
~  return 0;
~}
```

By the time the `catch` block runs, the mutex is already unlocked. The decorator locks it before executing the body and uses `defer` to release it on every exit.

The `keyword` declaration lets you write `with_lock` in place of the macro name. The prelude uses the same mechanism, with help from the compiler, to define `class` and `foreach`.
