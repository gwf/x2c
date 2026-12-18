---
slug: fields
section: magic
home: true
order: 6
tab: meta
title: It takes one to code one.
---

```x2c
~#include "meta.x"

typedef struct Reading { int celsius; String station; int gusts; } Reading;

// The compiler hands a meta function the fields of a struct type.
meta static List show_fields(List receiver, TypeInfo type) {
  Array lines = [];
  foreach (List field in type.assoc(<fields>)) {
    String name = field.car();
    List label = $!String{ $name };
    List value = $!Expr{ (Var) $receiver.$name };
    lines.push($!Stmt{ printf("%s = %s\n", $label, $value); });
  }
  return $!Stmt{ { @(lines.list_free()) } };
}

// The macro captures the expression; the meta function writes the code.
macro Stmt $show(Expr $value) => $show_fields($value, $value);

~int main(void) {
  Reading noon = { 21, "roof", 12 };
  $show(noon);
~  return 0;
~}
```

What will `$show(noon)` print if you add a field to `Reading`? During translation, the macro passes the expression and its type information to `show_fields`. This `meta` function runs ordinary x2c code to generate a `printf` statement for each field, including the new one.
