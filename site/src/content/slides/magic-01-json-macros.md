---
slug: macros
section: magic
home: false
tab: json macros
title: Generate JSON methods.
---

```x2c
#include <derive.x>
#include <assert.h>

// One template generates both directions of JSON conversion.
macro Unit $json.record(Type $type, Expr $read) {
  using $value, $text;
  String $type.json($type $value) => ((Var) $value.to_map()).json();
  $type $type.from_json(String $text) =>
    $read(Json.parse($text).map());
}

// Apply the template to a type that already converts to and from Maps.
class Point { int x, y; };
$derive(Point, <map>);
$json.record(Point, Point.from_map);

int main(void) {
  Point start = Point.new(3, 4);
  String text = start.json();
  Point copy = Point.from_json(text);
  printf("%s\nequal: %d\n", copy.repr(), start == copy);
  assert(start == copy);
  return 0;
}
```

Once a record can convert to and from a Map, use `$json.record` to add JSON conversion. The program writes a point as JSON, reads it back, and checks that the two points are equal.
