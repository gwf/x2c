---
slug: strings
section: love
home: true
order: 2
tab: text
title: Text me, maybe.
---

```x2c
~#include <assert.h>
~#include <string.h>

~int main(void) {
  // Compare text with ==, whether literal or built at runtime.
  String padded = "  hello  ", prefix = "hel";
  String word = padded.strip(), same = prefix + "lo";
  if (word == "hello" && word == same)
    puts("same text");

  // Transformations produce new values; the original stays untouched.
  String loud = word.upper();
  String first = word[:1];
~  assert(padded == "  hello  " && word == "hello" && loud == "HELLO");

  // Interpolate text and expressions directly.
  puts(%"$first: $loud ($(word.len()) bytes)");

  // Read-only C functions accept nonempty Strings directly.
  printf("C sees %zu bytes\n", strlen(word));
~  return 0;
~}
```

Use `==` to compare strings by content. Here, trimming `"  hello  "` and joining `"hel"` to `"lo"` give you the same string. Changing case or taking a slice leaves the original intact. You can interpolate both values and expressions into a string.

You can pass a nonempty String to a C function such as `strlen` that only reads the bytes. An empty String is `NULL`, so check whether the function accepts a null pointer. Never pass a String to a function that writes to the buffer.
