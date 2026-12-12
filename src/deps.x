/*  deps.x -- Make dependency output for x2c translation units

    Copyright (c) 2026 Gary William Flake.

    Translation collects the prerequisites. This module writes them in a
    stable Make spelling and publishes the file atomically.
*/

#pragma once
#pragma x2c strict-regions
#include "cli/cli.x"
#include "compiler/compiler.x"
#include "utils.x"

#include "collect/collect.x"

#include <stdio.h>
#include <string.h>

#include "buffer.x"

static macro Stmt $report.deps_write(Expr $path, Expr $error) =>
  Diagnostics.driver_report(
    %"cannot write dependency file: $($path)", strerror($error));

/** Publishes the Make depfile for one completed translation.
    `compiler.deps` must reflect the translated `input`, and the selected
    depfile's parent directory must exist. Disabled dependency output and
    inspection requests return one without writing. Otherwise prerequisites
    are unique and sorted; the target is `request.dep_target` or the generated
    C and header pair, followed by optional phony rules. An unpredictable,
    exclusively created sibling is written and closed before rename, so
    handled open, write, close, or rename failures preserve any existing
    depfile, report to stderr, and return zero. Cleanup attempts to unlink an
    opened sibling but does not report an unlink failure. Allocation failure
    transfers through ordinary runtime `Error` handling instead of returning
    zero.
*/
int Compiler.write_depfile(
  Compiler compiler, CliRequest request, String input, String output_dir,
  Path staged) {
  if (request.no_deps || request.inspects()) return 1;
  String path = staged ? staged.join(%"$(Path.stem(input)).d") :
    request.dep_file ? request.dep_file :
    %"$(output_dir.rstrip("/"))/$(Path.stem(input)).d";
  long error = 0;
  try {
    String text = _contents(request, compiler, input, output_dir);
    Path.publish_files($(path, text));
    return 1;
  }
  catch %((!or not-found io-fail) *failure): error = failure.assoc(<"errno">);
  $report.deps_write(path, error);
  return 0;
}

/** Parses prerequisite words after the first unescaped colon in `text`.
    Backslash escapes and doubled dollars are decoded in that region. A
    backslash-newline continues the rule; an ordinary newline ends it before
    any phony rules. Escaped target colons remain part of their words.
    A NULL input or no parsed prerequisites returns NULL.
    Returned cells and path `String`s follow the current canonical `List` and
    `String` pool lifetimes.
*/
List translation_depfile_parse(String text) {
  const char *ch = text;
  while (ch && *ch && *ch != '\n') {
    if (*ch == '\\' && ch[1]) { ch += 2; continue; }
    if (*ch == ':') break;
    ch++;
  }
  if (!ch || *ch != ':') return NULL;
  Array paths = [], Buffer word = Buffer.new();
  // The word before the newline is pushed once, after the loop.
  for (ch++; *ch && *ch != '\n'; ch++) {
    if (*ch == '\\' && ch[1]) {
      ch++;
      if (*ch != '\n') word.write_char(*ch);
      continue;
    }
    if (*ch == '$' && ch[1] == '$') ch++;
    if (*ch == ' ' || *ch == '\t' || *ch == '\r') _push_word(paths, word);
    else word.write_char(*ch);
  }
  _push_word(paths, word);
  word.free();
  return paths.list_free();
}

// dependency text

/* Collection and cached replay populate a Map with no publication order, so
   paths are sorted to write the same depfile from both routes. */
static String _contents(
  CliRequest request, Compiler compiler, String input, String output_dir) {
  auto Array paths = [], searches = [];
  foreach ((String path, Var content_hash) in compiler.deps) {
    if (content_hash is <string> && String.startswith(content_hash, "search:"))
      searches.push(path.startswith("cwd:") ? path[4:] : path);
    else paths.push(path);
  }
  if (!paths.len()) paths.push(input);
  paths.sort();
  Buffer out = auto Buffer.new();
  _write_targets(out, request, input, output_dir);
  out.write_char(':');
  foreach (String path in paths) {
    out.write_char(' ');
    _write_word(out, path);
  }
  out.write_char('\n');
  /* Keep the dependency rule first. `translation_depfile_parse` stops at this
     newline so build fingerprints never treat following phony targets as
     prerequisites. */
  if (!request.no_phony_deps) _write_phony(out, paths, Path.absolute(input));
  // Make sees files only; retained x2c builds also check include searches.
  if (searches.len()) {
    out.write("# x2c-search:");
    searches.sort();
    foreach (String path in searches) {
      out.write_char(' ');
      _write_word(out, path);
    }
    out.write_char('\n');
  }
  return out;
}

static void _write_targets(
  Buffer out, CliRequest request, String input, String output_dir) {
  if (request.dep_target) {
    _write_word(out, request.dep_target);
    return;
  }
  String base = %"$(output_dir.rstrip("/"))/$(Path.stem(input))";
  _write_word(out, %"$base.c");
  out.write_char(' ');
  _write_word(out, %"$base.h");
}

// Every prerequisite except the primary input gets an empty phony rule.
static void _write_phony(Buffer out, Array paths, String primary) {
  foreach (String path in paths)
    if (path != primary) {
      _write_word(out, path);
      out.write(":\n");
    }
}

/* Backslash-escape space, tab, '#', ':', and backslash as Make word bytes.
   Make expands a single dollar before matching dependencies, so dollars are
   doubled separately. */
static void _write_word(Buffer out, String word) {
  if (!word) out.write("\\ ");
  foreach (char ch in word) {
    if (ch == '$') out.write_char('$');
    else if (ch == ' ' || ch == '\t' || ch == '#' || ch == ':' || ch == '\\')
      out.write_char('\\');
    out.write_char(ch);
  }
}

static void _push_word(Array paths, Buffer word) {
  if (!word.len()) return;
  paths.push(word.str());
  word.clear();
}
