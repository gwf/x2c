Which ten words occur most often in a file?

Our C program answers that question in 183 lines. By the fifth step of the rewrite, the whole program fits in 42 lines of x2c. Both counts include comments and blank lines.

Here is the entire counting function from version 5.

```x2c
~#include "substring-map.x"
static MapSubInt count_words(String filename) {
  String text = filename.open("r").string_close()
    .reject("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~").lower();
  MapSubInt counts = MapSubInt.new();
  foreach (Substr word in text)
    counts.increment(word);
  return counts;
}
```

After stripping out punctuation and converting the text to lowercase, we use each word as a key in a map. A separate function takes the map, picks the ten most frequent words, and prints them.

We'll rewrite the C program in eight steps. The first five take us as far as the function above. In the last three we'll count words across a directory, process files in parallel, and turn the counter into a library.

<h2 id="baseline">V0: Start with a working program</h2>

[The C program](https://github.com/gwf/x2c/blob/main/examples/c2x2c/words-v0.c) reads one line at a time with `getline`. It splits the line at whitespace, removes punctuation from each word, and converts the remaining letters to lowercase. So `don't` and `dont` count as the same word, and `well-known` counts as `wellknown`.

For each distinct word, we keep a copy of the word and a count in a chained hash table. Each count must fit in an `int`, even when we combine counts from several files. To rank the words, we collect pointers to all the entries in an array, sort it with `qsort`, and print up to ten results.

The C program defines two structs and ten helper functions. One of those functions does nothing but take the hash table apart.

<h2 id="v1">V1: Free the table in one operation</h2>

After we print the answer, `free_counts` visits every bucket again. It walks each chain, frees each word and its entry, then frees the bucket array. If a read fails halfway through the file, we have to call `free_counts` on the partial table, too.

Since we finish with the words and the table at the same time, we can put all those allocations in one **Scope** and release them together. Here's how we allocate an entry and copy its word in V1.

<!-- ignore: excerpt from examples/c2x2c/words-v1.x; it needs that program's declarations. -->
```x2c,ignore
Entry *entry = xcalloc(1, sizeof(*entry));
entry.word = xmemdup(word, strlen(word) + 1);
```

The runtime records each allocation we make with `xcalloc`, `xmemdup`, or `xmalloc` in the active scope. If `xrealloc` resizes or moves a block, the runtime updates that record.

V1 uses the default scope. At shutdown the runtime frees the table, the words, and the array we used for sorting. We can delete `free_counts` and the separate call to free the sorting array.

We still call `xfree` when the table grows. That releases the old bucket array immediately and removes it from the scope.

In a longer-running program, we might want to release all the counts before we start the next file. We could open a scope with `Scope.open()` and close it with `Scope.close()`. The shorter spelling, `auto { ... }`, also closes the scope if we leave the block early with a return or an error.

We still need the C library's `free` for the buffer that `getline` allocates. In V1 we put the call right beside the declaration.

```x2c
char *line = NULL;
defer free(line);
```

`defer` runs `free(line)` when we leave the block. By then `getline` may have resized the buffer several times. We free whatever pointer `line` holds at the end.

V1 uses the same hash table and counting algorithm as V0. The program has gone from **183 lines to 143**. Some of the savings come from simpler declarations and error reporting. We also dropped our allocation wrapper because the x2c allocators already raise an error on failure.

<h2 id="v2">V2: Read once, borrow the words</h2>

In V1 we read a line, count its words, then reuse the buffer for the next
line. That explains why we needed a copy of each word. What if we kept the
whole file in memory?

<!-- ignore: excerpt from examples/c2x2c/words-v2.x; it needs that program's declarations. -->
```x2c,ignore
auto File input = File.open(argv[1], "r");
count_words(counts, input.string());
```

A read failure raises an error, so we can drop the separate check for end of
file. On either success or failure, `auto` closes the file when we leave the
block. Inside `count_words` we strip punctuation and convert the text to
lowercase before splitting it into words.

<!-- ignore: excerpt from examples/c2x2c/words-v2.x; it needs that program's declarations. -->
```x2c,ignore
text = text.reject("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~").lower();
foreach (Substr word in text)
  count_word(counts, word);
```

A `Substr` records where a word begins and ends in the normalized text. We
store that view in the table and read the bytes in place for hashing and
comparison. As long as the text stays alive and unchanged, we never have to
copy a word.

We still have our hash table. With the scanner, normalization loop, and hash
function gone, the program is down to 108 lines.

V2 now needs room for the whole file. The definition of punctuation has
changed too. V2 removes a fixed set of ASCII characters, whereas the C
program uses `ispunct` in the current locale.

<h2 id="v3">V3: Rank only the candidates we need</h2>

A file with a million distinct words costs us a million pointers just to
sort the results. We only print ten. In V3 we replace the sorting array and
its comparator with a min-heap of `(count word)` pairs.

<!-- ignore: excerpt from examples/c2x2c/words-v3.x; it needs that program's declarations. -->
```x2c,ignore
if (ranked.len() == 10 && entry.count < ranked[0][0]) continue;
ranked.heap_push($(entry.count, entry.word.str()));
if (ranked.len() > 10) ranked.heap_pop();
```

Once the heap holds ten pairs, the smallest pair at the front tells us which
words we can skip. If a word has a lower count, it cannot make the top ten.
Otherwise we insert the pair and remove the smallest of the eleven. At the
end we sort just the pairs we kept.

<!-- ignore: excerpt from examples/c2x2c/words-v3.x; it needs that program's declarations. -->
```x2c,ignore
foreach ((int count, String word) in ranked.sort())
  printf("%d\t%s\n", count, word);
```

The count table still needs an entry for every distinct word. Only the space
we use for ranking has a fixed limit. The program now takes 101 lines.

The order changes here. V0 through V2 print the highest count first and
break ties alphabetically. Starting with V3, we keep the largest `(count
word)` pairs and print them in ascending order. If several words tie for
tenth place, a different word can make the cut.

<h2 id="v4">V4: Remove the application's hash table</h2>

Each time we see a word, we look it up in the table and add one to its
count. A library map can do both in one call.

```x2c
~#include "substring-map.x"
~int main(void) {
  MapSubInt counts = MapSubInt.new();
~  return 0;
~}
```

`MapSubInt` stores borrowed `Substr` keys and integer counts. Its `increment` operation replaces our insertion and lookup code. Its typed traversal replaces the nested bucket and entry loops:

<!-- ignore: excerpt from examples/c2x2c/words-v4.x; it needs that program's declarations. -->
```x2c,ignore
foreach ((Substr word, int count) in counts) {
  if (ranked.len() == 10 && count < ranked[0][0]) continue;
  ranked.heap_push($(count, word.str()));
  if (ranked.len() > 10) ranked.heap_pop();
}
```

We can delete `Entry`, `Counts`, and the code that resolves collisions and
grows the table. The runtime already does that work. V4 takes 44 lines, down
from 101.

<h2 id="v5">V5: Make counting one operation</h2>

We can now write the [opening example](#overview). Give `count_words` a
filename and it returns a map of counts. Reading the file, normalizing the
text, and counting the words all happen inside the function.

For one file, the driver needs only `print_top_ten(count_words(argv[1]))`.
We can drop a one-line forwarding function and print each result with string
interpolation, `puts(%"$count\t$word")`.

At 42 lines, V5 is the shortest complete program in the series. Keeping the
ranking code out of `count_words` will pay off when we count more than one
file.

<h2 id="v6">V6: Count a directory</h2>

To count a directory, walk the tree, call `count_words` on each file, and
add the counts. The library handles the recursion.

<!-- ignore: excerpt from examples/c2x2c/words-v6.x; it needs that program's declarations. -->
```x2c,ignore
return root.walk().filter(Path.is_file).map(count_words)
  .foldl(MapStringInt.new(), accumulate);
```

Each per-file map borrows its keys from the file's text. The totals must
survive after we release that map, so we use String keys for the totals.

<!-- ignore: excerpt from examples/c2x2c/words-v6.x; it needs that program's declarations. -->
```x2c,ignore
foreach ((Substr word, int count) in counts) total.add_substr(word, count);
counts.cleanup();
return total;
```

`add_substr` looks up the borrowed bytes and creates a String only when the total needs a new key. A single-file argument takes a direct path through the same count-and-merge operations. Directory traversal adds 17 lines, bringing the program to 59.

Traversal follows file symlinks, skips unreadable child directories, and does not descend through child directory symlinks. Unreadable files raise errors.

<h2 id="v7">V7: Run file counting in parallel</h2>

We can count up to four files at a time with one change to the way we
traverse the directory.

<!-- ignore: excerpt from examples/c2x2c/words-v7.x; it needs that program's declarations. -->
```x2c,ignore
return root.walk().filter(Path.is_file).parallel_map(count_words, 4)
  .foldl(MapStringInt.new(), accumulate);
```

When we call `foldl`, the library starts up to four worker threads and
reuses them across files. Each worker counts into its own map. As results
arrive, the caller merges them into the total. Each worker keeps its map
alive until the caller finishes merging it.

The library distributes the files and joins the workers. We adapt the
callback to the `Var` signature that `parallel_map` requires. A single file
still takes the direct route. V7 is the same length as V6, 59 lines.

How much time does that save? It depends on how many files we have, how
large they are, and how much time goes into merging and shared String
storage. We'll measure both elapsed time and total CPU time.

<h2 id="v8">V8: Return a result another program can use</h2>

Suppose another program wants the top twenty words, or wants to save the
results in a database. Let's return the counts and let the caller decide
what to do with them.

```x2c
~#include "typed-map.x"
class Frequencies MapStringInt;
```

`Path.frequencies()` counts a file or directory. `Frequencies.top(k)`
returns up to `k` pairs. Our driver asks for ten, formats them, and reports
any errors.

V8 has a 27-line driver and a 76-line module. The extra code lets a caller
count files repeatedly in a long-running program. Before returning, the
module releases the temporary file contents and preserves the words and
counts the caller needs. An invalid path returns control to the caller with
an error.
