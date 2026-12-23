# Indentation Syntax

To write x2c without braces or semicolons, use the `.xp` extension or put
`#pragma indent` at the top of a `.x` file. End a block header with `:` and
indent the statements in the block. A line break normally ends a statement.

Both forms have the same meaning. You can include, import, and call code
written in either form from the other.

Here is a small program in brace form:

```x2c
typedef enum Shape { CIRCLE, SQUARE } Shape;

double area(Shape shape, double size) {
  switch (shape) {
    case CIRCLE: return 3.14159 * size * size;
    default: return size * size;
  }
}

int main(void) {
  double total = 0;
  for (int i = 1; i <= 3; i++) {
    if (i == 2) continue;
    total += area(i == 1 ? CIRCLE : SQUARE, i);
  }
  printf("%.2f\n", total);
  return 0;
}
```

```text
12.14
```

The same program in the indentation syntax:

```x2c
#pragma indent

typedef enum Shape:
  CIRCLE,
  SQUARE
Shape

double area(Shape shape, double size):
  switch shape:
    case CIRCLE: return 3.14159 * size * size
    default: return size * size

int main(void):
  double total = 0
  for (int i = 1; i <= 3; i++):
    if i == 2: continue
    total += area(i == 1 ? CIRCLE : SQUARE, i)
  printf("%.2f\n", total)
  return 0
```

```text
12.14
```

You can omit parentheses around conditions. Keep them around the three
clauses in a `for` header. A short body can follow the colon on the same
line.

In `foreach`, use `in` between the declaration and the collection, just as
you would with braces. In the enum, keep the commas and put the typedef name
back at the original indentation level.

## Long lines

A line break inside parentheses, brackets, or braces never ends a
statement. Outside them, a line indented deeper than the one before it
continues that line. A line that starts with `.` continues a method chain:

```x2c
#pragma indent

int main(void):
  List words = %("indentation" "groups" "blocks")
  int letters = 0
  foreach String word in words:
    letters += word.len()
  String report = %"$(words.len()) words, " +
    %"$letters letters"
  List lengths = words
    .map(%!(Var word) => word.str().len())
  printf("%s: %s\n", report, lengths.str())
  return 0
```

```text
3 words, 23 letters: ( 11 6 6 )
```

## Scopes and decorators

`do:` opens a bare scope when its block is not followed by a `while` line,
which is how an indented macro keeps its temporaries to itself. In
indentation syntax a decorator line starts with `@`, so the layout wraps the
next statement instead of ending the line with `;`. Brace form writes the
decorator without `@`:

```x2c
#pragma indent
#include "system-macros.x"
#include <time.h>

int main(void):
  int total = 0
  do:
    int step = 2
    total += step
  @$time("sum")
  for (int i = 0; i < 1000; i++):
    total += i
  printf("%d\n", total)
  return 0
```

## Converting a file

In a source checkout, run `tools/indent-convert --check FILE...` to check
the conversion without changing files. Omit `--check` to rewrite brace-form
files in place.

The converter adds `#pragma indent` so files keep their names and executable
scripts remain runnable by name. It ends each block header with a colon,
even if the original body had no braces.

The converter compares the compiler's ASTs before and after conversion. If
they differ, it leaves the file alone. This can happen when the indentation
would attach an `else` or a body to a different statement.

The AST names a macro definition without its body. A change inside a macro
body is found only where the same file uses the macro.

A `.xp` file writes macros the same way. The
[language reference](../reference/language.md#indentation-syntax) lists
every layout rule. The complete programs above show the notation in use.

## Where to go next

- [Programming Idioms](idioms.md) shows how the features combine.
