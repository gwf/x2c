/*  diff.x -- line differences between two texts

    Copyright (c) 2026 Gary William Flake.

    `Diff` trims the common lines at each end of two texts, then uses the Myers
    algorithm to search for a shortest edit script. It can render the script
    as a unified diff. Each search step keeps only its
    frontier, so the cost is the square of the edit distance; past `_LIMIT`
    edits the middle becomes one deletion run and one insertion run.
*/

#pragma once
#include "x2c.x"
#include "system-macros.x"

/** Provides line-by-line comparisons of two texts. Call these operations
    without a receiver.
*/
typedef Symbol Diff;

// private representation

static const int _LIMIT = 2000;

/* The lines of both texts and the edits so far, in output order. The texts
   differ only in old[lo..lo + n) and new[lo..lo + m). */
static typedef struct Script {
  Array old, new, edits, int lo, n, m;
} Script;

/* The frontiers of every step in one buffer: step `s` starts at `s * s`
   and has `2s + 1` entries, indexed by `k + s`. */
static typedef int *Trace;

static const int _CONTEXT = 3;

/* One hunk's bounds in the edits, where it starts in each text, and how
   many lines of each text it covers. */
static typedef struct Hunk {
  int start, end, old_start, old_count, new_start, new_count;
} Hunk;

/** Returns a unified diff of `old` and `new`, or NULL if all lines match. The
    output follows `diff -u` format with `old_name` and `new_name` in the
    header and three lines of context.
*/
meta native String Diff.unified(
  String old, String new, String old_name, String new_name) {
  Array edits = auto Diff.lines(old, new);
  Buffer out = auto Buffer.new();
  int count = edits.len(), at = 0, old_line = 0, new_line = 0;
  while (at < count) {
    if (_kind(edits, at) == <same>) {
      at++, old_line++, new_line++;
      continue;
    }
    if (!out.len()) out.printf(
      $dedent(%"
        --- %s
        +++ %s
      "), old_name, new_name);
    Hunk h = _hunk(edits, at, old_line, new_line);
    _write(h, edits, out);
    at = h.end;
    old_line = h.old_start + h.old_count;
    new_line = h.new_start + h.new_count;
  }
  return out;
}

/** Returns the line edits that turn `old` into `new`. The `List` contains
    `(same line)`, `(delete line)`, and `(insert line)` forms in order, with
    line endings removed. Equal texts produce only `same` forms. If the
    difference exceeds 2,000 edits, the differing middle becomes one run of
    deletions followed by one run of insertions.
*/
meta native List Diff.lines(String old, String new) {
  Array old_lines = auto old.split_lines();
  Array new_lines = auto new.split_lines();
  Array edits = auto [];
  Script s = {old_lines, new_lines, edits};
  _trim(s);
  if (_myers(s) < 0) _replace(s);
  for (int i = s.lo + s.n; i < s.old.len(); i++) _emit(s, <same>, s.old[i]);
  return edits;
}

// line edits

/* Emits the lines both texts start with and sets the middle to the lines
   before those both texts end with. */
static void _trim(Script &s) {
  int lo = 0, old_hi = s.old.len(), new_hi = s.new.len();
  for (; lo < old_hi && lo < new_hi && _same(s, lo, lo); lo++)
    _emit(s, <same>, s.old[lo]);
  while (old_hi > lo && new_hi > lo && _same(s, old_hi - 1, new_hi - 1))
    old_hi--, new_hi--;
  s.lo = lo, s.n = old_hi - lo, s.m = new_hi - lo;
}

/* frontier search

   Step `s` of the search holds, for each diagonal `k = x - y` in -s..s,
   the furthest old index `x` that `s` edits reach on it. A walk back
   through the frontiers from the end recovers the edits. */

/* Myers' greedy search over the middle. Returns the edit count after
   emitting the edits, or -1 past `_LIMIT`. */
static int _myers(Script &s) {
  int max = s.n + s.m < _LIMIT ? s.n + s.m : _LIMIT;
  Trace trace = xcalloc((max + 1) * (max + 1), sizeof(int));
  defer xfree(trace);
  int found = _forward(s, trace, max);
  if (found < 0) return -1;
  foreach (List step in _path(trace, found, s.n, s.m)) {
    (Symbol kind, int i, int j) = step;
    _emit(s, kind, kind == <insert> ? s.new[s.lo + j] : s.old[s.lo + i]);
  }
  return found;
}

/* Fills the frontier of each step up to `max` and returns the first step
   whose path reaches the end of both middles, or -1. */
static int _forward(Script &s, Trace trace, int max) {
  for (int step = 0; step <= max; step++)
    for (int k = -step; k <= step; k += 2) {
      int x = _snake(s, _entry(trace, step, k), k);
      trace[step * step + k + step] = x;
      if (x >= s.n && x - k >= s.m) return step;
    }
  return -1;
}

/* Follows diagonal `k` from old index `x` while the lines agree and
   returns the old index where it stops. */
static int _snake(Script &s, int x, int k) {
  int y = x - k;
  while (x < s.n && y < s.m && _same(s, s.lo + x, s.lo + y)) x++, y++;
  return x;
}

/* Where diagonal `k` starts at `step`: the end of diagonal `k + 1` after
   an insertion, or one past the end of diagonal `k - 1` after a
   deletion. */
static int _entry(Trace trace, int step, int k) {
  if (!step) return 0;
  int left = _at(trace, step - 1, k - 1), right = _at(trace, step - 1, k + 1);
  return _inserted(step, k, left, right) ? right : left + 1;
}

/* Walks back from the end of both middles and returns the path as
   `(same i j)`, `(delete i j)`, and `(insert i j)` steps in order, with
   indexes into the middles. */
static List _path(Trace trace, int found, int n, int m) {
  List path = NULL;
  int x = n, y = m;
  for (int step = found; step > 0; step--) {
    int k = x - y;
    int left = _at(trace, step - 1, k - 1),
      right = _at(trace, step - 1, k + 1);
    int inserted = _inserted(step, k, left, right);
    int prev_k = inserted ? k + 1 : k - 1, prev_x = inserted ? right : left;
    int prev_y = prev_x - prev_k;
    int mid_x = inserted ? prev_x : prev_x + 1;
    int mid_y = inserted ? prev_y + 1 : prev_y;
    path = _diagonal(path, x, y, mid_x, mid_y);
    path = cons(
      inserted ? %(insert $prev_x $prev_y) : %(delete $prev_x $prev_y),
      path);
    x = prev_x, y = prev_y;
  }
  return _diagonal(path, x, y, 0, 0);
}

/* Prepends to `path` the `same` steps that lead diagonally from
   (`to_x`, `to_y`) to (`x`, `y`). */
static List _diagonal(List path, int x, int y, int to_x, int to_y) {
  for (; x > to_x && y > to_y; x--, y--)
    path = cons(%(same $(x - 1) $(y - 1)), path);
  return path;
}

/* The furthest old index on diagonal `k` at `step`, or -1 off its
   frontier. */
static int _at(Trace trace, int step, int k) =>
  k < -step || k > step ? -1 : trace[step * step + k + step];

/* True when `step` reaches diagonal `k` by an insertion from diagonal
   `k + 1`, which reached old index `right` a step earlier, and false for a
   deletion from diagonal `k - 1`, which reached `left`. */
static int _inserted(int step, int k, int left, int right) =>
  k == -step || (k != step && left < right);

// edit construction

/* Past `_LIMIT`, the middle becomes one run of deletions and one run of
   insertions. */
static void _replace(Script &s) {
  for (int i = s.lo; i < s.lo + s.n; i++) _emit(s, <delete>, s.old[i]);
  for (int j = s.lo; j < s.lo + s.m; j++) _emit(s, <insert>, s.new[j]);
}

static void _emit(Script &s, Symbol kind, String line) =>
  s.edits.push($(kind, line));

static int _same(Script &s, int i, int j) =>
  s.old[i].string() == s.new[j].string();

// unified differences

/* The hunk around the change at `at`, which `old_line` lines of the old
   text and `new_line` of the new precede. */
static Hunk _hunk(Array edits, int at, int old_line, int new_line) {
  int start = at > _CONTEXT ? at - _CONTEXT : 0, lead = at - start;
  Hunk h = {start, _hunk_end(edits, at), old_line - lead, 0,
            new_line - lead, 0};
  for (int i = start; i < h.end; i++) {
    Symbol kind = _kind(edits, i);
    if (kind != <insert>) h.old_count++;
    if (kind != <delete>) h.new_count++;
  }
  return h;
}

/* A hunk runs on while its changes are at most `2 * _CONTEXT` unchanged
   lines apart, and keeps `_CONTEXT` unchanged lines after its last
   change. */
static int _hunk_end(Array edits, int at) {
  int count = edits.len(), end = at, quiet = 0;
  while (end < count && quiet <= 2 * _CONTEXT)
    quiet = _kind(edits, end++) == <same> ? quiet + 1 : 0;
  if (quiet > _CONTEXT) end -= quiet - _CONTEXT;
  return end;
}

/* An empty side of a hunk starts at the line before it, as `diff -u`
   prints it. */
static void _write(Hunk &h, Array edits, Buffer out) {
  out.printf(
    "@@ -%d,%d +%d,%d @@\n", h.old_count ? h.old_start + 1 : h.old_start,
    h.old_count, h.new_count ? h.new_start + 1 : h.new_start, h.new_count);
  for (int i = h.start; i < h.end; i++) {
    (Symbol kind, String text) = edits[i].list();
    out.write_char(_mark(kind));
    out.write_len(text, text.len());
    out.write_char('\n');
  }
}

static char _mark(Symbol kind) {
  switch (kind) {
    case <same>:   return ' ';
    case <delete>: return '-';
  }
  return '+';
}

static Symbol _kind(Array edits, int at) => edits[at].list().car();

$region.effect(Diff.lines, %(alloc pool));
$region.effect(Diff.unified, %(alloc pool));
