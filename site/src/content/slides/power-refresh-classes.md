---
slug: classes
aliases: [methods]
section: power
home: true
order: 0
tab: classes
title: A class act.
---

```x2c
~#include <assert.h>

class Color { int red, green, blue; };

~int main(void) {
  // Construction follows field order; equality compares every field.
  Color coral = Color.new(255, 127, 80);
  Color same = Color.new(255, 127, 80);
  assert(coral == same);

  // Generated hashing and equality let equal colors share a Map entry.
  Map names = {(coral): "coral"};
  assert(names[same] == "coral");

  // Colors also work as Array elements.
  Array palette = [Color.new(255, 127, 80), Color.new(70, 130, 180)];
  assert(palette[0] == coral);

  // Printing includes the class name and each named field.
  printf("%s: %s\n", names[same], coral.repr());
~  return 0;
~}
```

Declare the three fields of `Color` and the compiler generates a constructor, equality tests, hashing, and a printable representation. Make two colors with the same red, green, and blue values. You can store a name under one color in a Map and retrieve it with the other.
