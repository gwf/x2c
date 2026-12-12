---
slug: decorators
section: magic
home: true
order: 3
tab: decorators
title: Highly decorated.
---

```x2c
~#include <assert.h>
macro Decorator $trace(Function $function) {
  printf("enter %s\n", $Code.name($function));
  defer printf("leave %s\n", $Code.name($function));
  @Code.body($function)
}

$trace()
int answer(void) => 42;

~int main(void) {
  // Prints "enter answer", then "leave answer".
  int result = answer();
~  assert(result == 42);
~  return 0;
~}
```

A decorator is a macro that takes the declaration, statement, or expression that follows it. Put `$trace()` before the definition of `answer` and every call prints a message on entry and another on exit. You still call `answer()` the same way.
