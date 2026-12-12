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

The next step removes another set of chores: managing a growable line buffer, checking how the read loop ended, and remembering to close the file. We ask the library to read the text instead:

<!-- ignore: excerpt from examples/c2x2c/words-v2.x; it needs that program's declarations. -->
```x2c,ignore
auto File input = File.open(argv[1], "r");
count_words(counts, input.string());
```

`auto` closes the file when execution leaves the surrounding block, including when an error leaves it. Reading failures raise an error instead of requiring a separate end-of-file check. Inside `count_words`, the library also handles removing punctuation, lowercasing, and finding each word:

<!-- ignore: excerpt from examples/c2x2c/words-v2.x; it needs that program's declarations. -->
```x2c,ignore
text = text.reject("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~").lower();
foreach (Substr word in text)
  count_word(counts, word);
```

We also stop allocating a separate copy of each word. A `Substr` identifies where a word begins and ends in the text we already read. The table stores that small view; hashing and comparison read the original bytes. Keeping the original text alive and unchanged makes those copies unnecessary.

The manual token scanner, normalization loop, and hash function disappear. The explicit hash table remains. The program is now 108 lines.

This changes the storage tradeoff: the program reads and normalizes the whole file instead of streaming one line at a time. It also uses a fixed ASCII punctuation set; the C baseline uses `ispunct` in the current locale.

<h2 id="v3">V3: Rank only the candidates we need</h2>

We want ten results, but the previous versions allocate a sorting array for every distinct word. V3 replaces that array and its comparator with a min-heap of `(count word)` pairs:

<!-- ignore: excerpt from examples/c2x2c/words-v3.x; it needs that program's declarations. -->
```x2c,ignore
if (ranked.len() == 10 && entry.count < ranked[0][0]) continue;
ranked.heap_push($(entry.count, entry.word.str()));
if (ranked.len() > 10) ranked.heap_pop();
```

The smallest retained pair is at the front. Lower counts cannot qualify once ten candidates exist. The heap retains ten pairs and briefly holds eleven.

Only the retained pairs are sorted for output:

<!-- ignore: excerpt from examples/c2x2c/words-v3.x; it needs that program's declarations. -->
```x2c,ignore
foreach ((int count, String word) in ranked.sort())
  printf("%d\t%s\n", count, word);
```

The count table still contains every distinct word; only ranking storage is bounded. The source is now 101 lines.

This step deliberately changes ordering. V0-V2 print descending counts with ascending word ties. V3 onward retain the largest `(count word)` pairs and print them in ascending order. A tie at the tenth-place boundary can therefore select different words.

<h2 id="v4">V4: Remove the application's hash table</h2>

Our custom hash table is now doing a standard job: associate each word with a count. A library map can do that job, so we no longer need to maintain bucket sizes, resolve collisions, or move entries when the table grows:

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

The `Entry` and `Counts` structures disappear, along with table growth and collision handling. The map uses the runtime's existing table operations. The program drops from 101 to 44 lines.

<h2 id="v5">V5: Make counting one operation</h2>

This brings us to `count_words`, the function in the [opening example](#overview). V5 gathers file reading, normalization, and counting into one operation that takes a filename and returns a map of word counts. The caller no longer needs to arrange those steps or manage the intermediate text.

The driver can now say `print_top_ten(count_words(argv[1]))`: count, then print. Separating counting from ranking lets us reuse the same function for each file when we add directory support in V6. The one-line forwarding helper disappears, and output uses interpolation: `puts(%"$count\t$word")`.

At 42 lines, V5 is the shortest complete program in this sequence. It still reads one file and prints ten results. Next, we extend what it can do.

<h2 id="v6">V6: Count a directory</h2>

We already know how to count one file. To count a directory, we can reuse that function for each file and add the results. The library handles walking the directory and passing files through those steps, so we do not need to write a recursive directory walker:

<!-- ignore: excerpt from examples/c2x2c/words-v6.x; it needs that program's declarations. -->
```x2c,ignore
return root.walk().filter(Path.is_file).map(count_words)
  .foldl(MapStringInt.new(), accumulate);
```

The per-file maps keep their borrowed word views. The total uses String keys, because its words must remain usable after each per-file table is released:

<!-- ignore: excerpt from examples/c2x2c/words-v6.x; it needs that program's declarations. -->
```x2c,ignore
foreach ((Substr word, int count) in counts) total.add_substr(word, count);
counts.cleanup();
return total;
```

`add_substr` looks up the borrowed bytes and creates a String only when the total needs a new key. A single-file argument takes a direct path through the same count-and-merge operations. Directory traversal adds 17 lines, bringing the program to 59.

Traversal follows file symlinks, skips unreadable child directories, and does not descend through child directory symlinks. Unreadable files raise errors.

<h2 id="v7">V7: Run file counting in parallel</h2>

Files can be counted independently. We can keep the counting function and the merging step, and ask the library to run up to four file counts at once:

<!-- ignore: excerpt from examples/c2x2c/words-v7.x; it needs that program's declarations. -->
```x2c,ignore
return root.walk().filter(Path.is_file).parallel_map(count_words, 4)
  .foldl(MapStringInt.new(), accumulate);
```

The consuming fold starts up to four worker threads and reuses them across files. Each worker counts into its own map. The caller merges results as they become ready, while each worker keeps its result alive until the merge finishes.

The library handles starting and joining workers, handing out files, and keeping results alive until they have been merged. We do not write a work queue or thread-management code. The callback adopts the `Var` signature required by `parallel_map`; single-file input still runs directly. The program remains 59 lines.

Four workers do not promise a fourfold speedup. Directory size, file sizes, merging, and shared String storage all affect the result. We will measure elapsed time and total CPU time separately.

<h2 id="v8">V8: Return a result another program can use</h2>

So far, counting ends by printing to the terminal. Another program might instead want to display the results, save them, or ask for a different number of words. The final rewrite returns a usable result and lets the caller decide what happens next:

```x2c
~#include "typed-map.x"
class Frequencies MapStringInt;
```

`Path.frequencies()` counts a file or directory. `Frequencies.top(k)` returns up to `k` pairs instead of printing them. The driver shown at the start can choose ten results, format them, and report errors.

This step grows the code: a 27-line driver plus a 76-line module. A reusable operation cannot keep all of its temporary file contents until program shutdown. The module now releases that working storage before returning, while keeping the final counts and words available to its caller. Invalid paths report an error to the caller instead of terminating the process.

The extra lines define a reusable operation and its result lifetime, rather than relying on program shutdown for cleanup.
