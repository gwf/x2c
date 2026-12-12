---
titleSubject: Programming
titleOpening: Is Dead.
titleEnding: Long Live
kicker: "x2c is a language for people who love to code."
---

In C, you can sit down to count words and spend a perfectly enjoyable
afternoon writing a hash table.

Some days that's exactly what you had in mind. On other days, four
lines of x2c will do.

x2c is a superset of C that compiles to C. If you know C, you already
write x2c. You keep your structs, pointers, libraries, and tools. You
also get a `Map`. If you think you can write a faster hash table, you
can try it alongside ours in the same program.

The nice thing about a choice like that is getting to make it again
tomorrow. You can mix static and dynamic types, use mutable and immutable
data, and free memory one allocation at a time or a whole scope at once.
You can even run ordinary x2c code at compile time.

All of that fits in one quirky little language. We used it to write the
compiler.

Ask us what we value in a programming language and we'll tell you
*love*, *power*, and *magic*. We know how that sounds. Here's what
we mean.

<!-- example: Love -->

Love is C made readable. Simple things are simple. For each word, add one
to its count. On the first occurrence, `+=` treats the missing count as
zero.

```x2c
~int main(void) {
List words = %("to" "be" "or" "not" "to" "be");
Map counts = {};
foreach (String word in words)
  counts[word] += 1;
~return 0;
~}
```

<!-- example: Power -->

Power is C made composable. Complex things are possible. Now count the words
in a whole directory. Write one function to count the words in a file and
another to add two sets of counts. Here `foldl` starts up to four worker
threads and combines the counts as the workers finish.

<!-- ignore: Illustrative pipeline; count_file and add_counts are application functions. -->
```x2c,ignore
Map totals = Path.new("src").walk().filter(Path.is_file)
  .parallel_map(count_file, 4).foldl({}, add_counts);
```

<!-- example: Magic -->

Magic is C made reflective. Patterns become primitives. Here we add a new
keyword to x2c. At compile time the macro wraps a statement in a block
that locks the mutex and defers the unlock. Even an early return releases
the lock.

<!-- ignore: Decorator usage assumes application-provided mutex, balance, and deposit. -->
```x2c,ignore
macro Decorator $do_with_lock(Stmt $body, Expr $lock) { {
  Mutex held = $lock; held.lock(); defer held.unlock();
  $body
} }
keyword with_lock $do_with_lock;

with_lock (mutex) balance += deposit;
```

<!-- closing -->

Why bother? Because **we think in code**. Long before the computer runs a
program, we use the language to figure out what the program ought to do.

Some users report heightened expressiveness, a sense of universality, and a
touch of transcendence. Be sure to drink plenty of water.
