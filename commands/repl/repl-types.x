/*  repl-types.x -- native playground session contracts

    Copyright (c) 2026 Gary William Flake.
*/
#pragma once
#include "frontend.x"
#include "ast-rewrite.x"
#include "emit/emit.x"
#include "format.x"

/** One retained native program and the declarations compiled with it. */
typedef struct ReplProgram {
  String directory, module, header;
  List roots, exports, cc_args, ld_args;
  Map symbols, addresses, descriptions, sources, dependencies, macros;
  void *handle;
} *ReplProgram;

/** Live native bindings and immutable source descriptions in one worker. */
typedef struct ReplSession {
  Compiler compiler;
  Frontend frontend;
  ReplProgram program;
  String artifact;  // the worker's program directory; removed after it
  Map names, addresses, descriptions, internal;
  Array declarations, cleanups;
  Scope storage;
  Func before_run;
  int inspect_depth, inspect_limit;
} *ReplSession;

/** A submission result; native values are rendered before leaving their
    entry.
*/
typedef struct ReplResult {
  Symbol status;
  String name, message, source, formatted, artifact;
  List diagnostics, cause, syntax;
} ReplResult;

/** Sorted completion candidates replacing one byte range. */
typedef struct ReplCompletion {
  size_t start, end;
  List candidates;
} ReplCompletion;

/* Public signatures show the parameter names from the template. A private
   parameter with no source spelling stays unnamed. */
String repl_function_declaration(Compiler c, List spec, List bound) {
  Map names = auto {};
  List node;
  $ast.walk(bound, node)
    if (node ~= %(param ? (bind ?binding ?)) &&
        Compiler.generated_scope(Ast.binding_spelling(binding))) {
      String name = c.source_binding_name(binding);
      names[(void *) binding.list()] = name ? $(name) : %();
    }
  if (names.len()) bound = Ast.replace_nodes(bound, names);
  return String.new(c.code_pretty_string(
    c.emit(%((declare $spec (bindings $bound))), NULL), NULL)).strip();
}
