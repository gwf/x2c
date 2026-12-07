/*  frontend.x -- configured compiler sessions and source units

    Copyright (c) 2025 Gary William Flake.

    Shares source setup, collection, parsing, and unit lifetimes between the
    command-line compiler and internal tools. Adapters own printing and exit.
*/

#pragma once
#pragma x2c strict-regions
#include "cli/cli.x"
#include "compiler/compiler.x"
#include "toolchain.x"

/** Receives borrowed native-preprocessor stderr synchronously during
    collect.
*/
typedef void (*FrontendErrorSink)(String text);

/** Borrows a configured request and owns shared native-preprocessor setup.
    Nested units close in reverse order; process caches outlive the session.
    The optional stderr sink runs synchronously; units also retain that text.
*/
typedef struct Frontend {
  CliRequest request;
  List include_dirs;
  Map package_includes;  // source path -> published include dirs
  Toolchain toolchain;
  FrontendErrorSink preprocessor_errors;
} *Frontend;

/** Owns one isolated source lifetime, including unsuccessful diagnostics.
    Results remain borrowed until close; export values that must survive it.
*/
typedef struct ParsedUnit {
  Context context;
  Compiler compiler, preprocessor;
  Map globals, enclosing_var_tags;
  List ast;
  String preprocessor_output, preprocessor_errors;
  int source_lines, generated_symbols;
} ParsedUnit;

#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "collect/collect.x"
#include "deps.x"
#include "utils.x"

// diagnostics

static macro Stmt $fail.frontend_input_read(
  Expr $c, Expr $site, Expr $filename, Expr $reason) =>
  $c.report_error(
    <driver>,
    %"cannot read input file '$($filename)': $($reason)",
    $site);

static macro Stmt $fail.frontend_script_symbols(Expr $c, Expr $site) =>
  $c.report_error(
    <driver>,
    "script units use the default symbol collection",
    $site, "the host preprocessor reads the #! line as C, so --cpp-symbols,",
    "--live-symbols, and the --dump-cpp modes cannot read a script");

static macro Stmt $fail.frontend_indent_symbols(Expr $c, Expr $site) =>
  $c.report_error(
    <driver>,
    "indented units use the default symbol collection",
    $site, "the host preprocessor does not keep the indentation, so",
    "--cpp-symbols, --live-symbols, and the --dump-cpp modes cannot read",
    "an indented unit");

static macro Stmt $fail.frontend_module_symbols(Expr $c, Expr $site) =>
  $c.report_error(
    <driver>,
    "module units use the default symbol collection",
    $site, "the host preprocessor reads a module block as C, so",
    "--cpp-symbols, --live-symbols, and the --dump-cpp modes cannot read a",
    "module");

static macro Stmt $fail.frontend_cpp_failed(
  Expr $c, Expr $site, Expr $status) =>
  $c.report_error(
    <driver>,
    "failed to run C preprocessor",
    $site, "stage: preprocess", %"status: $($status)");

// symbol collection

static const SymbolSet cpp_dumps = %<dump-cpp cpp-tokens dump-csym>;

// source units

/** Runs the source stages. On either result, the caller must close the
    unit.
*/
int Frontend.open(Frontend f, String filename, ParsedUnit &unit) =>
  f.start(filename, unit) && unit.collect(f) && unit.parse();

/** Runs the source stages for a command that reports to stderr. Collection
    and parsing print each diagnostic as it is reported; a tokenizing
    failure prints its diagnostics afterward. A failed unit is closed; the
    caller must close a successful one.
*/
int Frontend.open_reporting(Frontend f, String filename, ParsedUnit &unit) {
  if (f.start(filename, unit)) {
    unit.compiler.own_diagnostics();
    if (unit.collect(f) && unit.parse()) return 1;
  }
  else foreach (List entry in unit.compiler.diagnostics())
    unit.compiler.print_diagnostic(entry);
  unit.close();
  return 0;
}

/** Opens an empty submission unit with the ordinary runtime prelude. The
    caller must close the unit on either result; submissions and inspection
    results borrow its Context.
*/
int Frontend.open_session(Frontend frontend, ParsedUnit &unit) =>
  (Compiler.stage_meta_in_process(), 1) && _start(
    frontend, NULL, unit, _unit_context(),
    $dedent(%"
      void print(String text);
      void println(String text);
      int printf(const char *format, ...);
      int puts(const char *text);
    ")) &&
  unit.collect(frontend) && unit.parse();

/** Scans one input into a fresh unit with its own isolated `Context`;
    collection preprocesses its tokens. The caller must close the unit on
    either result.
*/
int Frontend.start(Frontend frontend, String filename, ParsedUnit &unit) =>
  _start(frontend, filename, unit, _unit_context(), NULL);

/** Parses a collected unit, retaining both its AST and unsuccessful
    reports.
*/
int ParsedUnit.parse(ParsedUnit &p) {
  Compiler c = p.compiler;
  if (c.error_count()) return 0;
  try p.ast = c.full_parse(p.globals, p.generated_symbols);
  catch %(malformed *): return 0;
  return !c.error_count();
}

// prelude

/** Collects the preludes once, in a Context that shares the caller's pool,
    before any unit opens. Units, and the workers a translation forks, then
    replay them from the process cache. The collection runs as an empty
    unit in the expansion mode of the request's units, whatever dump or
    symbol mode the request selects. Returns zero after reporting a
    failure.
*/
int Frontend.load_prelude(Frontend frontend) {
  struct CliRequest request = *frontend.request;
  request.dump = 0;
  request.cpp_expansion = _expands_cpp(&request);
  request.no_cpp = request.live_symbols = request.cpp_symbols = 0;
  struct Frontend session = *frontend;
  session.request = &request;
  ParsedUnit unit;
  int loaded = _start(
    &session, NULL, unit, Context.open_named("prelude"), "") &&
    unit.collect(&session);
  if (!loaded)
    foreach (List entry in unit.compiler.diagnostics())
      unit.compiler.print_diagnostic(entry);
  unit.close();
  Compiler.forget_provisional_entries();
  return loaded;
}

/** Collects symbols, retains preprocessor outputs for adapter inspection,
    and preprocesses the unit's tokens for parsing.
*/
int ParsedUnit.collect(ParsedUnit &unit, Frontend frontend) {
  Compiler c = unit.compiler;
  /* Collection's origins locate only its own parses, and exported syntax
     freezes its locations, so the full parse numbers origins from where
     collection began, whether the includes replayed or walked cold. */
  size_t origins = c.origins.len();
  defer c.origins.resize(origins);
  try {
    unit.globals = _preprocess_input(frontend, unit);
    if (unit.preprocessor) c.take_diagnostics(unit.preprocessor);
    c.sym.seed_var_tags(unit.globals);
  }
  catch %(malformed *): {
    if (unit.preprocessor) c.close_child(unit.preprocessor);
    unit.preprocessor = NULL;
    _preprocess(c);
    return 0;
  }
  return _preprocess(c) && !c.error_count();
}

/** Collects a C source or header through the configured host preprocessor.
    Unlike x2c collection, this does not walk native headers as x2c-owned
    declarations. The preprocessed tokens and line markers stay in the unit;
    original source text remains available in `source_texts`, and
    `command_macros` holds every macro the host defined. Call
    `Compiler.full_parse_native` for its typed source projection.
*/
int ParsedUnit.collect_native(ParsedUnit &unit, Frontend frontend) {
  Compiler c = unit.compiler;
  if (!c.source_texts) c.source_texts = {};
  c.source_texts[Path.absolute(c.filename)] = c.text;
  struct Toolchain native = *frontend.toolchain;
  native.keep_system_includes = -1;
  native.cpp_args = %(@(native.cc_args) @(native.cpp_args));
  struct Frontend configured = *frontend;
  configured.toolchain = &native;
  try {
    Compiler cpp = _run_cpp(&configured, unit);
    if (!unit.preprocessor_output) return 0;
    _tokenize_cpp(cpp, unit.preprocessor_output);
    unit.globals = {};
    cpp.shallow_parse(unit.globals);
    unit.globals = cpp.sym.global_symbols();
    c.sym.seed_var_tags(unit.globals);
    c.text = unit.preprocessor_output;
    c.line_markers = cpp.line_markers;
    c.source_facts = 0;
    c.source_private = -1;
    c.cpp = Cpp.isolated({});
    c.tokenize(c.text);
    c.preprocess_tokens();
    String definitions = NULL, errors = NULL, dependencies = NULL;
    native.cpp_args = native.cpp_args.append(%("-dD"));
    List includes = _unit_includes(
      frontend, c.filename, frontend.request.include_dirs);
    int status = Toolchain.preprocess(
      &native, c.filename, includes, NULL, definitions, errors, dependencies);
    if (status) $fail.frontend_cpp_failed(c, _first_directive(c), status);
    Compiler macros = Compiler.new_shared(c);
    defer c.close_child(macros);
    macros.filename = "<command-line>";
    macros.source_facts = 1;
    definitions = _take_line_markers(macros, definitions);
    Cpp state = Cpp.isolated({});
    macros.cpp = state;
    macros.tokenize(definitions);
    macros.preprocess_tokens();
    c.command_macros = state.changes({}).sort();
  }
  catch %(malformed *): return 0;
  return !c.error_count();
}

/* Collection supplies the macros of the unit's includes, so the unit's
   tokens are preprocessed after it, and after a failed collection too,
   because a caller may still parse what it can. */
static int _preprocess(Compiler c) {
  try c.preprocess_tokens();
  catch %(malformed *): return 0;
  return 1;
}

/** Releases the unit after its caller has inspected or exported its
    results.
*/
void ParsedUnit.close(ParsedUnit &unit) {
  if (!unit.context) return;
  Compiler c = unit.compiler;
  if (unit.preprocessor) c.close_child(unit.preprocessor);
  c.free_bindings();
  Type.end_unit(unit.enclosing_var_tags);
  unit.context.close();
  unit = (ParsedUnit) { 0 };
}

// lifecycle

/** Borrows a configured request for sequential units. The request and this
    session must outlive its units. Initialize process support above any
    temporary command Context before creating a session inside that Context.
*/
Frontend Frontend.new(CliRequest request) {
  Frontend.load_support(request);
  Frontend f = xcalloc(1, sizeof(struct Frontend));
  f.request = request;
  f.include_dirs =
    request.include_dirs.append(Compiler.default_include_dirs());
  f.toolchain = Toolchain.new(request);
  Compiler.use_meta_toolchain(
    Toolchain.meta_cc(request.meta_cc), f.toolchain.include_dir);
  return f;
}

/** Loads process-owned collection support and the native modules `request`
    names before units, and selects those modules, in order, for its
    compile-time calls.
*/
void Frontend.load_support(CliRequest request) {
  Compiler.configure_interfaces(request.out_dir, request.no_interfaces);
  Compiler.select_native_modules(
    request.native_modules.map(
      %!(String path) => Compiler.load_native_module(path)));
}

// starting a unit

/* Opens and tokenizes a source unit in `context` without printing
   diagnostics: the file `filename`, or the session text `source` when
   `filename` is NULL. A failed unit remains open so its diagnostics can be
   inspected. A nested unit restores the enclosing unit's type registrations
   when it closes. */
static int _start(
  Frontend frontend, String filename, ParsedUnit &unit, Context context,
  String source) {
  Compiler c = _begin_unit(frontend, unit, context);
  try {
    if (!filename) _tokenize_session(frontend, c, source);
    else {
      c.package_dirs = frontend.request.package_roots();
      c.configure_package(c.package_source_dirs, filename);
      _tokenize_input(frontend, unit, filename);
      c.begin_meta_unit(c.filename);
    }
  }
  catch %(malformed *): return 0;
  return !c.error_count();
}

static Context _unit_context(void) =>
  Context.open_isolated_named("translation unit");

/* The unit's compiler takes the request's error limit and source options,
   and records source facts when the request asks for them. */
static Compiler _begin_unit(
  Frontend frontend, ParsedUnit &unit, Context context) {
  CliRequest request = frontend.request;
  unit = (ParsedUnit) { 0 };
  unit.generated_symbols = !request.no_cpp &&
    (!request.dump || request.dump == <dump-defs>);
  unit.context = context;
  unit.enclosing_var_tags = Type.begin_unit();
  unit.compiler = Compiler.new();
  Compiler c = unit.compiler;
  c.diagnostics.limit = request.max_errors;
  c.source_map = request.source_map;
  c.strict_regions = request.strict_regions;
  c.sources = request.sources;
  c.package_source_dirs = request.package_dirs;
  c.cpp_expansion = _expands_cpp(request);
  if (c.cpp_expansion)
    c.command_macros = Compiler.command_macros(request.cpp_args);
  c.source_facts = request.source_facts;
  c.source_primary = 1;
  if (c.source_facts) {
    c.source_occurrences = [];
    c.source_definitions = {};
    c.source_declarations = {};
    c.source_texts = {};
  }
  c.recovery_depth++;
  return c;
}

// `--no-cpp` turns off the expansion that `--cpp` requests.
static int _expands_cpp(CliRequest request) =>
  request.cpp_expansion && !request.no_cpp;

static void _tokenize_session(Frontend frontend, Compiler c, String source) {
  c.filename = "<repl>";
  c.prelude = c.runtime_inc = 1;
  c.include_dirs = frontend.include_dirs;
  c.scan_source(source ? source : "");
}

static void _tokenize_input(
  Frontend frontend, ParsedUnit &unit, String filename) {
  Compiler c = unit.compiler;
  c.filename = _input_name(c, filename);
  char source[PATH_MAX];
  int resolved = realpath(c.filename, source) != NULL;
  _runtime_roles(c, resolved ? source : NULL);
  String text = _read_input(c);
  if (text && text.startswith("#!"))
    text = _script(c, text, resolved ? String.new(source) : c.filename);
  c.text = text;
  c.include_dirs = _unit_includes(frontend, filename, frontend.include_dirs);
  c.unit_source = c.module_source(c.filename, text);
  if (c.unit_source) {
    text = c.unit_source.text;
    c.line_markers = c.unit_source.markers;
  }
  unit.source_lines = _source_lines(text);
  c.scan_source(text);
  if (c.script) c.script.defines_main = c.defines_main();
}

/* Use one search list throughout a unit's collection and cache replay. */
static List _unit_includes(Frontend frontend, String path, List configured) {
  Var extra;
  if (frontend.package_includes &&
      frontend.package_includes.try_get(Path.absolute(path), extra))
    return configured.append(extra);
  return configured;
}

/* An absolute spelling of a home source resolves its directory as
   collection resolves an includer's, so the file shares the home-relative
   identity of the prelude's copy and keeps its own name. */
static String _input_name(Compiler c, String filename) {
  if (!filename.startswith("/")) return filename;
  String canonical = %"$(c.canonical_path(Path.dirname(filename)))/$(
    Path.basename(filename))";
  return Compiler.portable_path(canonical) != canonical ? canonical : filename;
}

/* A unit reads the runtime prelude unless it is `lib/x2c.x`, and the
   runtime headers unless it lies under `lib/`. `source` is the unit's
   resolved path, or NULL. */
static void _runtime_roles(Compiler c, const char *source) {
  char runtime[PATH_MAX];
  String prelude = %"$(x2c_get_root())/lib/x2c.x";
  c.prelude =
    !(source && realpath(prelude, runtime) && !strcmp(source, runtime));
  c.runtime_inc =
    !(source && Compiler.in_runtime_library(String.new(source)));
}

static String _read_input(Compiler c) {
  String filename = c.filename;
  try return c.read_source_text(filename);
  catch %((!set ?cause (!or not-found io-fail bad-arg size-limit)) *detail):
    return _unreadable(c, filename, cause, detail);
}

/* Reports a failed read with the Error's own reason, the String limit, or
   the system's text for its errno. */
static String _unreadable(
  Compiler c, String filename, Symbol cause, List detail) {
  String reason = detail.assoc(<reason>);
  if (!reason && cause == <size-limit>) reason = "too large for a String";
  // Quoted, the key survives a host preprocessor that expands `errno`.
  long error = reason ? 0 : detail.assoc(<"errno">);
  if (!reason) reason = String.new(strerror((int) error));
  $fail.frontend_input_read(c, NULL, filename, reason);
}

/* A `#!` first line makes the file a script unit, and that line reads as an
   include of `scripting.x`. Only the first line changes, so every later
   line number stays in place. */
static String _script(Compiler c, String text, String path) {
  int end = text.find("\n");
  ScriptUnit script = xcalloc(1, sizeof(struct ScriptUnit));
  script.path = path;
  script.shebang = end < 0 ? text : text[:end];
  c.unit_script = script;
  return %"#include \"scripting.x\"$(end < 0 ? "" : text[end:])";
}

static int _source_lines(String text) {
  if (!text) return 0;
  int lines = text[text.len() - 1] == '\n' ? 0 : 1;
  for (char *ch = text; *ch; ch++) if (*ch == '\n') lines++;
  return lines;
}

/* Without a host-preprocessor mode, a unit collects only its own
   declarations. With one, a child compiler that shares the unit's package
   and name state also parses the preprocessed text, unless a dump of that
   text or its tokens stops first. */
static Map _preprocess_input(Frontend frontend, ParsedUnit &unit) {
  Compiler c = unit.compiler;
  CliRequest request = frontend.request;
  if (request.no_cpp) return NULL;
  int use_cpp = request.cpp_symbols || request.live_symbols ||
                request.dump in cpp_dumps;
  if (!use_cpp) return _collect_input(frontend, unit);
  _check_cpp_unit(c);
  Compiler cpp = _run_cpp(frontend, unit);
  String text = unit.preprocessor_output;
  if (!text || request.dump == <dump-cpp>) return NULL;
  _tokenize_cpp(cpp, text);
  if (request.dump == <cpp-tokens>) return NULL;
  if (request.live_symbols) c.runtime_hdrs = 1;
  Map globs = _collect_input(frontend, unit);
  List private_rows = _unit_private_rows(c, globs);
  _share_session(cpp, c);
  /* Owning-source collection already counted declaration names. CPP adds
     host declarations without counting the same source's names again. */
  if (request.live_symbols) cpp.shallow_parse(globs);
  else with (c.names.counters = c.names.counters.copy()) {
    cpp.shallow_parse(globs);
  }
  Map symbols = cpp.sym.global_symbols();
  foreach (List row in private_rows) {
    if (row.len() == 1) symbols.del(row.car());
    else symbols[row.car()] = row.cadr();
  }
  return symbols;
}

/* Host preprocessing sees included function bodies, but source collection
   already established which unit owns each static function. */
static List _unit_private_rows(Compiler c, Map globs) {
  Array rows = [];
  String unit = c.canonical_path(c.filename);
  foreach (Var (key, owner) in globs)
    if (key ~= %("unit-static" ?name)) {
      String path = Compiler.absolute_home_path(owner.list().car());
      if (c.canonical_path(path) == unit) continue;
      rows.push(_unit_private_row(globs, $(name)));
      rows.push(_unit_private_row(globs, %(self $name)));
      rows.push(_unit_private_row(globs, %("source-node" (arg-names $name))));
    }
  return rows.list_free();
}

static List _unit_private_row(Map globs, List key) {
  Var value = globs[key];
  return value is void ? $(key) : $(key, value);
}

/* A helper parse continues after a declaration producer fails before its
   helper exists. Keep the collected prefix for that recovery parse. */
static Map _collect_input(Frontend frontend, ParsedUnit &unit) {
  Compiler c = unit.compiler;
  unit.globals = {};
  with (c.package = c.package) {
    _enter_package(frontend, c);
    return c.collect_symbols(unit.globals);
  }
}

/* A generated registration unit collects as a member of the package it
   registers. */
static void _enter_package(Frontend frontend, Compiler c) {
  Map packages = frontend.request.collection_packages;
  if (packages == NULL) return;
  Var root = packages[Path.absolute(c.filename)];
  if (root is void) return;
  c.package = Path.basename(root);
  c.package_roots[c.package] = root;
}

/* The host preprocessor keeps neither a unit's indentation nor its `#!`
   line, and it cannot splice a module. */
static void _check_cpp_unit(Compiler c) {
  if (c.layout)
    $fail.frontend_indent_symbols(c, _first_directive(c));
  if (c.script)
    $fail.frontend_script_symbols(c, _first_directive(c));
  if (c.unit_source)
    $fail.frontend_module_symbols(c, _first_directive(c));
}

/* Runs the host preprocessor for a child compiler that shares the unit's
   package and name state. The unit keeps the output and the errors, which
   the frontend's sink also receives, and the unit depends on every file
   the preprocessor read. */
static Compiler _run_cpp(Frontend frontend, ParsedUnit &unit) {
  Compiler c = unit.compiler, cpp = Compiler.new_shared(c);
  unit.preprocessor = cpp;
  cpp.filename = c.filename;
  String text = NULL, errors = NULL, dependency_text = NULL;
  String runtime = c.prelude ? %"$(x2c_get_root())/lib/x2c.x" : NULL;
  List includes = _unit_includes(
    frontend, c.filename, frontend.request.include_dirs);
  int status = frontend.toolchain.preprocess(
    c.filename, includes, runtime, text, errors, dependency_text);
  unit.preprocessor_output = text ? _take_line_markers(cpp, text) : NULL;
  unit.preprocessor_errors = errors;
  if (errors && frontend.preprocessor_errors)
    frontend.preprocessor_errors(errors);
  if (status)
    $fail.frontend_cpp_failed(c, _first_directive(c), status);
  foreach (String dependency in translation_depfile_parse(dependency_text))
    c.add_translation_dependency(dependency);
  return cpp;
}

static Token _first_directive(Compiler c) {
  for (Token token = c.tokenizer.tokens; token.type != <eof>; token++)
    if (token.type == <preproc>) return token;
  return c.token;
}

/* The host's line markers leave the text the compiler reads, since one can
   fall inside a multi-line literal. Each becomes the row
   `(position text-line file line)`: the text from byte `position`, which
   begins its line `text-line`, came from line `line` of `file`. */
static String _take_line_markers(Compiler cpp, String text) {
  Array kept = [], markers = [];
  int position = 0, text_line = 1;
  foreach (String line in text.split("\n")) {
    int number = 0;
    String file = line.startswith("#")
                ? Compiler.preproc_marker_file(line, number) : NULL;
    if (!file) {
      kept.push(line);
      position += line.len() + 1;
      text_line++;
    }
    else if (!file.startswith("<"))
      markers.push($(position, text_line, file, number));
  }
  cpp.line_markers = markers;
  return "\n".join(kept.list_free());
}

static void _tokenize_cpp(Compiler cpp, String text) {
  cpp.tokenize(text);
  // Expanded CPP offsets cannot describe the physical input files.
  cpp.source_facts = 0;
  cpp.source_private = -1;
  cpp.collect_protocols = 0;
}

// The child parses with the unit's compile-time bindings.
static void _share_session(Compiler cpp, Compiler c) {
  cpp.meta_bindings = c.meta_bindings;
  cpp.borrowed_bindings = cpp.meta_bindings != NULL;
  cpp.share_meta_group(c);
}
