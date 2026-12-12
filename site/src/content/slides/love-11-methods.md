---
slug: methods
home: false
section: love
tab: methods
---

```x2c
~#include <assert.h>
// Define a type with its own named methods.
typedef struct Point { int x, y; } *Point;

// Allocate a Point in the current Scope.
Point Point.new(int x, int y) {
  Point point = xmalloc(sizeof(struct Point));
  point.x = x; point.y = y;
  return point;
}

// Fields and methods both use dot notation.
void Point.move(Point point, int dx, int dy) {
  point.x += dx; point.y += dy;
}

~int main(void) {
  // Create and move a Point with compact dot calls.
  Point point = Point.new(1, 2);
~  assert(point.x == 1 && point.y == 2);
~  printf("start: (%d, %d)\n", point.x, point.y);
  point.move(3, 4);
~  assert(point.x == 4 && point.y == 6);
~  printf("moved: (%d, %d)\n", point.x, point.y);
~  return 0;
~}
```

Several types can have a `new` method. Write `Point.new(1, 2)` to say which one you want. In `point.move(3, 4)`, the compiler uses the type of `point` to find `Point.move` and passes `point` as its first argument.
