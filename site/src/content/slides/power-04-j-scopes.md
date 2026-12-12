---
slug: scopes
section: love
home: true
order: 8
tab: memory
title: Let byte-gones be bygones.
---

```x2c
~#pragma x2c strict-regions
auto int item_count(void) { // Reclaim on return.
  return ["red", "green", "blue"].len();
}

~int main(void) {
  auto Array owned = [1, 2]; // Clean up the value held on exit.
  Map counts = auto {files: 2}; // Clean up the acquired value.
~  printf("items: %zu, files: %d\n",
~         owned.length, (int) counts[<files>]);

  {
    Scope.open_arena(); // Keep temporary allocations in one arena.
    defer Scope.close();
    Array temporary = [1, 2, 3];
~    printf("region: %zu\n", temporary.length);
  }

  auto for (int i = 0; i < 2; i++) // One region.
    Array.new().push(i);
  for (int i = 0; i < 2; i++) auto { // Per iteration.
    Array.new().push(i);
  }

  auto Scope work = NULL; // Destroy this Scope at block exit.
  Array items;
  auto (&work) items = [1, 2, 3]; // Select a destination.
  printf("destination: %zu\n", items.length); // Still alive.
~  printf("function: %d\n", item_count());
~  return 0;
~}
```

Where you write `auto` matters. Before a declaration, as in `auto name = value`, it cleans up whatever the variable holds at block exit. After `=`, it saves the initial value for cleanup, just like `$auto(value)`. A raw pointer needs a cleanup operation of its own.

Before a block, statement, or function, `auto` opens a region and releases its allocations on exit. For a temporary arena, pair `Scope.open_arena()` with `defer Scope.close()`. In the last example, `auto (&work)` directs allocations to `work`. You can still use `items` after the assignment. The program destroys `work` when it leaves the enclosing block.
