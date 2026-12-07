/*  actions.x -- lint hints and proven edits for the current document */

#pragma x2c strict-regions
#pragma once
#include "analysis.x"
#include "../lint/declarations.x"
#include "../lint/tokens.x"
#include "../lint/idioms.x"
#include "../lint/fix.x"

/** Checks the resident parse with the language and fixable idiom rules. */
Lint LspWorkspace.check_lint(LspWorkspace w) {
  Map selected = {};
  Rule.select_family(selected, <language>);
  foreach (String rule in $("member-arrow", "contains-in", "expression-body",
                            "plain-string")) selected[rule] = 1;
  Lint lint = Lint.new(w.path, w.document(w.path), selected);
  lint.language_tokens();
  lint.idiom_rules();
  Compiler c = w.unit.compiler;
  lint.check_parsed(c, w.unit.ast, c.definition_rows(w.unit.ast));
  lint.suppression_rules();
  return lint;
}

/** Appends hints at their physical source lines. */
void lsp_lint_hints(Lint lint, Array diagnostics) {
  foreach (List finding in lint.findings) {
    int line = finding[0].int() - 1;
    Map start = {line: line, character: 0};
    diagnostics.push({source: "x2c lint", severity: 4, code: finding[1],
      message: finding[2], range: {start: start, end: start}});
  }
}

/** Returns only individual edits that preserve the generated C and header. */
Array LspWorkspace.actions(LspWorkspace w, String path, Map range) {
  if (!path || !w.analyze(path) || !w.current_lint) return [];
  Array actions = [];
  Lint lint = w.current_lint;
  int first = lsp_offset(lint.text, range["start"]);
  int last = lsp_offset(lint.text, range["end"]);
  foreach (List edit in lint.edits) {
    int start = edit[0], end = edit[1];
    int line = edit[4].int() - 1;
    if ((end < first || start > last) &&
        (line < range["start"].map()["line"].int() ||
         line > range["end"].map()["line"].int())) continue;
    if (!lint.prove_overlay(w.frontend.request, edit)) continue;
    Map change = {range: lsp_range(lint.text, start, end), newText: edit[2]};
    actions.push({title: edit[5], kind: "quickfix",
      edit: {changes: {(lsp_uri(path)): [change]}}});
  }
  return actions;
}
