/* The Computer Language Benchmarks Game: regex-redux.
   PCRE2's ordinary Regexp API performs the prescribed searches and ordered
   substitutions. Independent pattern counts use ordinary Threads. */

import "pcre2" with Regexp;
#include <stdio.h>

int main(void) {
  String input = Stdin.string();
  Regexp strip = auto Regexp.compile(">.*\\n|\\n", 0);
  strip.jit_compile(PCRE2_JIT_COMPLETE);
  String sequence = strip.replace_all(input, "");
  Array jobs = [];
  int parallel = sequence.len() >= 65536;
  List patterns = %(
    "agggtaaa|tttaccct"
    "[cgt]gggtaaa|tttaccc[acg]"
    "a[act]ggtaaa|tttacc[agt]t"
    "ag[act]gtaaa|tttac[agt]ct"
    "agg[act]taaa|ttta[agt]cct"
    "aggg[acg]aaa|ttt[cgt]ccct"
    "agggt[cgt]aa|tt[acg]accct"
    "agggta[cgt]a|t[acg]taccct"
    "agggtaa[cgt]|[acg]ttaccct");
  ulong counts[9];
  int i = 0;
  foreach (String pattern in patterns) {
    ulong *count = &counts[i++];
    if (parallel) jobs.push(%!() => { *count = _count(pattern, sequence); });
    else *count = _count(pattern, sequence);
  }
  size_t replaced = 0;
  if (parallel) {
    jobs.push(%!() using &replaced => { replaced = _substitute(sequence).len(); });
    Thread.run(jobs);
  }
  else replaced = _substitute(sequence).len();
  i = 0;
  foreach (String pattern in patterns)
    printf("%s %lu\n", pattern, counts[i++]);
  printf("\n%lu\n%lu\n%lu\n",
    (ulong) input.len(), (ulong) sequence.len(), (ulong) replaced);
  return 0;
}

static ulong _count(String pattern, String sequence) {
  Regexp regexp = auto Regexp.compile(pattern, 0);
  regexp.jit_compile(PCRE2_JIT_COMPLETE);
  return regexp.find_all(sequence).len();
}

static String _substitute(String sequence) {
  String replaced = sequence;
  foreach (List substitution in %(
    ("tHa[Nt]" "<4>")
    ("aND|caN|Ha[DS]|WaS" "<3>")
    ("a[NSt]|BY" "<2>")
    ("<[^>]*>" "|")
    ("\\|[^|][^|]*\\|" "-"))) {
    String (pattern, replacement) = substitution;
    Regexp regexp = auto Regexp.compile(pattern, 0);
    regexp.jit_compile(PCRE2_JIT_COMPLETE);
    replaced = regexp.replace_all(replaced, replacement);
  }
  return replaced;
}
