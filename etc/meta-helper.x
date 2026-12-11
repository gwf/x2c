/*  meta-helper.x -- the main loop of a project's compile-time helper

    Copyright (c) 2026 Gary William Flake.

    The compiler builds a project's bodied `meta` functions into one helper
    program with this unit and calls them through it, one request at a
    time. Each message is a frame: its length in decimal and a newline,
    then that many bytes of one datum (`lib/datum.x`). Requests arrive on
    descriptor 3 and replies leave on descriptor 4, so a body that prints
    still reaches the terminal.

      (reset)               begin a unit, whose first call of each table
                            runs its `meta static` initializers; no reply
      (call K NAME (ARG ...) (GLOBAL ...))
                            call NAME in table K; each GLOBAL is
                            `(SPELLING BINDING)`, the unit's binding that a
                            macro value's free reference recognizes
      (answer V)            the compiler's answer to the call's last query
      (quit)

    A call replies with a `(warning MESSAGE (NOTE ...))` frame for each
    warning it made and a `(dependency PATH HASH)` frame for each file it
    embedded, then `(value V)`, `(void)` for no value, `(error
    MESSAGE (NOTE ...))` for a failure the body reported or the compiler
    would report, `(error MESSAGE (NOTE ...) (at NODE CATEGORY))` for one
    the body reported at a node, or `(failure CAUSE)` for an Error the body
    raised, or `(missing)` when the table has no such function. A body that
    crashes or exits ends the helper, which the compiler reports at the
    call.

    An operation that reads compiler state, such as `Type.resolve`,
    replies `(query OPERATION (ARG ...))` in the middle of its call and
    waits for the `(answer V)` request. The compiler applies its own
    OPERATION at the call's site, so the answer is the one the call site's
    state gives. The operations this unit defines, such as
    `Code.binding_spelling` and `Type.parts`, compute what the compiler
    would from the value alone. A template
    call returns `("x2c.template" STORED VALUES)`, which the compiler
    replaces by the invocation after the call returns.
*/

#include "x2c.x"
#include "meta.x"
#include "datum.x"
#include "path.x"
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <errno.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>

/* The generated table unit supplies each module's name-to-`Func` Map. */
Map x2c_meta_helper_table(int index);
int x2c_meta_helper_count(void);

/* The replies' stream, the request bytes read so far, the reusable reply
   buffer, the call's notices, and the per-call read-only query cache. */
static FILE *helper_out = NULL;
static Buffer helper_input = NULL, helper_body = NULL;
static size_t helper_input_pos = 0;
static Array helper_notices = NULL;
static Map helper_query_cache = NULL;

/* The handle of each native module loaded, by path, which `main` makes,
   and the Scope of what a module's constructors allocate. A module's code
   stays loaded for the helper's lifetime, so both outlast the call that
   loaded it. */
static Map helper_modules = NULL;
static Scope helper_module_scope = NULL;

/* What the unit's `meta static` initializers allocate, a Job one starts
   included, which lasts until the next unit's reset or the helper's end,
   and each table whose initializers ran in the unit, with the failure its
   calls reply with when they raised. */
static Scope helper_unit_scope = NULL;
static Map helper_started = NULL;
static Map helper_tables = NULL;

/* Raises the failure a body reports, which the call replies with. */
static void _fail(String message, List @notes) {
  raise %(meta-fail (message $message) (notes $notes));
}

static void _unavailable(String name) {
  _fail(
    %"$name is not available to project meta code",
    "reason: it reads compiler state; pass what it answers as an", "argument");
}

/* The compiler checked and selected this module before building the group.
   Its code remains loaded for the helper's lifetime. */
void *x2c_meta_native_symbol(String path, String name) {
  Var loaded;
  void *handle;
  if (helper_modules.try_get(path, loaded)) handle = loaded.pointer();
  else {
    auto (&helper_module_scope) handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!handle)
      _fail(
        "cannot load native module in project meta helper",
        %"module: $path", %"reason: $(String.new(dlerror()))");
    helper_modules[path] = handle;
  }
  void *target = dlsym(handle, name);
  if (!target)
    _fail(
      "native module has no C target for project meta code",
      %"module: $path", %"function: $name");
  return target;
}

static void _check_notes(String operation, List notes) {
  foreach (Var note, notes)
    if (note is not <string>)
      _fail(%"$operation notes must be Strings", %"value: $(note.repr())");
}

/* --- the operations a body may call ------------------------------------- */

List x2c_ident(String spelling) {
  if (!spelling.is_identifier())
    _fail(
      "x2c_ident requires an identifier spelling",
      %"value: $(spelling.repr())");
  return $("x2c.ident", spelling);
}

void x2c_diagnostic_fail(String message, List @notes) {
  _check_notes("x2c_diagnostic_fail", notes);
  _fail(message, @notes);
}

/* The failure carries the node, whose position the compiler reports. */
void x2c_diagnostic_fail_at(
  Var node, Symbol category, String message, List @notes) {
  _check_notes("x2c_diagnostic_fail_at", notes);
  raise %(meta-fail
    (message $message) (notes $notes) (at $node) (category $category));
}

void x2c_diagnostic_warn(String message, List @notes) {
  _check_notes("x2c_diagnostic_warn", notes);
  helper_notices.push(%(warning $message $notes));
}

String Code.binding_spelling(Var syntax) {
  if (syntax is <string>) return syntax;
  List value = syntax;
  match (value) case %(expr ? (? *)): value = value.caddr();
  match (value) {
    case %(ident (*)):  value = value.cadr();
    case %(bind (*) ?): value = value.cadr();
  }
  match (value) {
    case %((!is ?name type string)):          return name;
    case %(binding ? (!is ?name type string)): return name;
  }
  _fail(
    "Code.binding_spelling requires an identifier or binding",
    %"value: $(syntax.repr())");
}

String Code.name(Code function) {
  List identity = function.match_replace(
    %(function ? (bind ?binding ?) ?), <?binding>);
  return Code.binding_spelling(identity);
}

List x2c_template_call(Var stored, List values) =>
  $("x2c.template", stored, values);

/* A type's declaration parts are read from the type alone. */
List Type.parts(Type type) => type_declaration_parts(type);

/* A `Source` parameter's description carries its text. */
String Code.source_text(Var syntax) {
  match (syntax)
    case %((text ?(String text)) (file ?) (syntax ?)): return text;
  _unavailable("Code.source_text");
}

/* The operations that read compiler state ask the compiler through the
   forwarders in `etc/meta-queries.x`, which the helper compiles after this
   file as part of the same unit.

   A `Source` holding a String literal is read beside its file; a String
   must be absolute, since the helper has no definition-file path.
   The compiler records each file read as a translation dependency. */
String x2c_embed_text(Var path) {
  String file = NULL, spelling = NULL;
  if (path is <string>) {
    if (((String) path).startswith("/")) spelling = path;
  }
  else
    match (path)
      case %((text ?) (file ?(String source))
             (syntax (expr ? (literal ? ?(String literal))))):
        if (literal.startswith("\"") || literal.startswith("%\"")) {
          file = source;
          spelling = literal.parse();
        }
  if (!spelling)
    _fail(
      "x2c_embed_text requires a captured String literal or an "
      "absolute path", %"value: $(path.repr())");
  if (!spelling.len())
    _fail("x2c_embed_text requires a non-empty path");
  if (file && !spelling.startswith("/"))
    spelling = %"$(Path.dirname(file))/$spelling";
  String target = Path.absolute(spelling), text = NULL;
  try text = Path.read_text(target);
  catch %((!or not-found io-fail) *):
    _fail("cannot read embedded text", %"path: $target");
  helper_notices.push(%(dependency $target $("%08x".printf(text.hash()))));
  return text;
}

/* --- the protocol ------------------------------------------------------- */

/* The next request frame on descriptor `in`, reading into `input`, or
   void at the end of `in`. */
static Var _request(int in, Buffer input, size_t &pos) {
  for (;;) {
    Var request = void;
    if (input.read_datum_frame(pos, request)) return request;
    char bytes[65536];
    ssize_t n = read(in, bytes, sizeof bytes);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return void;
    input.write_len(bytes, (size_t) n);
  }
}

/* Writes one reply frame, or returns 0 for a message with no datum. */
static int _reply(List message) {
  helper_body.clear();
  if (!helper_body.write_datum(message, 1)) return 0;
  fprintf(helper_out, "%zu\n", helper_body.len());
  fwrite(helper_body.content.bytes, 1, helper_body.len(), helper_out);
  fflush(helper_out);
  return 1;
}

/* Queries that mutate compiler state or allocate fresh per-call bindings
   must not reuse or preserve earlier read-only answers. */
static int _mutates_compiler(String operation) =>
  operation == "x2c_place" || operation == "Code_register_rewrite" ||
  operation == "Code_register_after_initialization" ||
  operation == "x2c_binding_fresh" || operation == "x2c_binding_for" ||
  operation == "x2c_diagnostic_error_at" ||
  operation == "Code_call_in_order" || operation == "Code_convert" ||
  operation == "Code_func_parameters";

static void _clear_query_cache(void) {
  if (!helper_query_cache || !helper_query_cache.len()) return;
  Array keys = auto [];
  foreach (Var key in helper_query_cache.keys()) keys.push(key);
  foreach (Var key in keys) helper_query_cache.del(key);
}

/* The compiler's answer to its own `operation` applied to `arguments`. A
   call the compiler makes while it answers is served first. Pure read-only
   queries memoize within one call. */
static Var _ask(String operation, List arguments) {
  int mutates = _mutates_compiler(operation);
  List key = NULL;
  if (helper_query_cache) {
    if (mutates) _clear_query_cache();
    else {
      key = $(operation, arguments);
      Var cached;
      if (helper_query_cache.try_get(key, cached)) return cached;
    }
  }
  if (!_reply(%(query $operation $arguments)))
    _fail(
      %"$operation requires arguments the compiler can read",
      %"value: $(arguments.repr())");
  int nested = 0;
  for (;;) {
    Var request = _request(3, helper_input, helper_input_pos);
    match (request) case %(answer ?answer): {
      if (helper_query_cache) {
        if (nested) _clear_query_cache();
        else if (!mutates && answer is not <array> && answer is not <map>)
          helper_query_cache[key] = answer;
      }
      return answer;
    }
    nested = 1;
    _serve(request);
  }
}

/* Serves one request; the end of the requests, or `(quit)`, ends the
   helper. */
static void _serve(Var request) {
  Var found;
  match (request) {
    case %(reset): _reset();
    case %(call ?(int index) ?(String name) ?(List arguments)
           ?(List globals)): {
      Macro.use_subject(globals);
      Map table = helper_tables.try_get(index, found) ? found : NULL;
      List failure = _start(index, table);
      if (failure) _reply(failure);
      else _call(table, name, arguments);
    }
    default: {
      helper_unit_scope.destroy();
      _exit(0);
    }
  }
}

static void _call(Map table, String name, List arguments) {
  Var target;
  auto Array notices = [];
  auto Map cache = {};
  with (helper_notices = notices, helper_query_cache = cache) {
    if (!table || !table.try_get(name, target)) _reply(%(missing));
    else _apply(target, name, arguments);
  }
}

/* Calls `target` and writes its replies. The call has a Scope of its own
   that ends after them, so what the body allocates ends with the call when
   it returns or raises, and a Job it started is terminated and reaped. */
auto static void _apply(Var target, String name, List arguments) {
  unsigned count = arguments.len(), i = 0;
  FuncArg *argv = xcalloc(count ? count : 1, sizeof(FuncArg));
  Var result = void;
  List failure = NULL;
  try {
    foreach (Var argument, arguments)
      argv[i++] = FuncArg.value(argument);
    result = ((Func) target.pointer()).apply(count, argv);
  }
  catch %(meta-fail (message ?message) (notes ?notes)):
    failure = Error.snapshot(%(error $message $notes));
  catch %(meta-fail
           (message ?message) (notes ?notes) (at ?node) (category ?category)):
    failure = Error.snapshot(%(error $message $notes (at $node $category)));
  /* A catch binding is borrowed by the arm; the reply is written after. */
  catch %(?code *detail):
    failure = %(failure $(Error.snapshot(cons(code, detail))));
  fflush(stdout);
  fflush(stderr);
  foreach (List notice, helper_notices) _reply(notice);
  if (failure) {
    _reply(failure);
    return;
  }
  List problem = Var.independent_data_problem(result, {});
  if (problem) {
    _reply(cons(<error>, problem));
    return;
  }
  // A List cannot hold `void`, so no value has a reply of its own.
  if (result is void) {
    _reply(%(void));
    return;
  }
  if (!_reply(%(value $result)))
    _reply(
      %(error "compile-time result has no value the compiler can read"
        ("function: $name")));
}

/* Ends the last unit's Scope and begins the next unit's. */
static void _reset(void) {
  helper_unit_scope.destroy();
  helper_unit_scope = NULL;
  auto (&helper_unit_scope) helper_started = {};
}

/* Runs the `meta static` initializers of table `index` once per unit, in
   the unit's Scope. Returns the failure that its calls reply with, or
   NULL. */
static List _start(int index, Map table) {
  Var state;
  if (!helper_started.try_get(index, state)) {
    helper_started[index] = 0;
    List failure = _initialize(table);
    if (failure) state = failure;
    else state = 0;
    helper_started[index] = state;
  }
  return state is <list> ? state.list() : NULL;
}

/* Native calls between providers use the same unit initialization as a
   call through the protocol. Recursive provider dependencies start once. */
void x2c_meta_helper_start(String name) {
  foreach (Var (index, value), helper_tables) {
    Map table = value;
    Var functions;
    if (!table.try_get(<functions>, functions) ||
        !(name in functions.list())) continue;
    List failure = _start(index, table);
    match (failure) case %(failure (?code *detail)): Error.raise(code, detail);
    return;
  }
}

static List _initialize(Map table) {
  Var reset;
  if (!table || !table.try_get("x2c_module_reset", reset)) return NULL;
  auto (&helper_unit_scope) {
    try ((Func) reset.pointer()).apply(0, NULL);
    catch %(?code *detail):
      return %(failure $(Error.snapshot(cons(code, detail))));
  }
  return NULL;
}

/* Ends the helper and every process it started once the process that
   started it has gone. The helper leads its own process group, which a
   signal to the compiler's group, such as Ctrl-C, does not reach. */
static void *_watch(void *parent) {
  while (getppid() == (pid_t) (long) parent) usleep(100000);
  killpg(getpid(), SIGKILL);
  return NULL;
}

int main(void) {
  helper_out = fdopen(4, "wb");
  if (!helper_out) _exit(2);
  /* A process that a body starts inherits neither end of the protocol, so
     the compiler reads the end of the replies as soon as the helper ends. */
  fcntl(3, F_SETFD, FD_CLOEXEC);
  fcntl(4, F_SETFD, FD_CLOEXEC);
  pthread_t watcher;
  pthread_create(&watcher, NULL, _watch, (void *) (long) getppid());
  helper_modules = {};
  helper_input = Buffer.new();
  helper_body = Buffer.new();
  helper_tables = {};
  for (int i = 0; i < x2c_meta_helper_count(); i++) {
    Map table = x2c_meta_helper_table(i);
    if (table) helper_tables[i] = table;
  }
  _reset();
  for (;;) _serve(_request(3, helper_input, helper_input_pos));
}
